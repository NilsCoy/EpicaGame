extends Control
## UI world edit: выбор инструмента, установка точек выделения и вызов
## операций WorldEdit. Сами операции фильтруются по активному выделению внутри WorldEdit.

const SCHEMATIC_PREVIEW_SCRIPT: GDScript = preload(
	"res://Scripts/Other/schematic_preview.gd"
)

var current_block: String = ""
var parent: Node

## Установлены ли точки кубического выделения.
var rect_point_1_set: bool = false
var rect_point_2_set: bool = false
## Идёт ли сейчас построение полигона (следующий ЛКМ начнёт новый).
var poly_building: bool = false
## Защита: сигнал пришёл от редактирования полигона, не сбрасываем его точки.
var _poly_signal_guard: bool = false

## Sphere select: центр сферы и флаг установки.
var sphere_center_set: bool = false
var sphere_center: Vector3i = Vector3i.ZERO

## Gradient: первая точка градиента.
var gradient_point_1_set: bool = false
var gradient_point_1: Vector3i = Vector3i.ZERO

## Lasso: точки свободной траектории.
var lasso_points: Array[Vector3i] = []
var lasso_building: bool = false

## Перемещение выделения: режим гизмо и состояние перетаскивания оси.
var move_mode: bool = false
var _move_previous_mouse_mode: int = Input.MOUSE_MODE_CAPTURED
var _move_drag_axis: int = -1
var _move_drag_start_mouse: Vector2 = Vector2.ZERO
var _move_drag_screen_dir: Vector2 = Vector2.RIGHT
var _move_drag_screen_per_block: float = 4.0
var _move_drag_base_selection: Dictionary = {}
var _move_drag_offset: Vector3i = Vector3i.ZERO
## Ось гизмо, подсвеченная под мышью (-1 — никакая).
var _move_hover_axis: int = -1

## Сигнатура последнего превью палитры, чтобы не пересчитывать шум зря.
var _palette_preview_signature: String = ""

## Кисть: последняя обработанная клетка, чтобы не рисовать её каждый кадр.
var _last_brush_pos: Variant = null
var _last_brush_button: String = ""

## Лассо: ограничение частоты обновления контура (перестроение мешей).
var _last_lasso_update_ms: int = 0

## Штамп схем: выбранные схемы [{"name", "pivot", "chance"}] и данные браузера.
var _stamp_entries: Array = []
var _schem_library: Array = []
var _schem_browser: Control
var _schem_grid: GridContainer
var _schem_selected_label: Label
var _schem_status_label: Label
var _schem_config_panel: PanelContainer
var _schem_config_name: Label
var _schem_config_size: Label
var _schem_pivot_x: LineEdit
var _schem_pivot_y: LineEdit
var _schem_pivot_z: LineEdit
var _schem_chance: LineEdit
var _config_schem_name: String = ""
## Карточки браузера: имя схемы -> {"panel", "status", "preview"}.
var _schem_cards: Dictionary = {}

var selected_tool: String:
	get():
		if rectangle_select.content.window_visible:
			var tool_data: Dictionary = rectangle_select.get_tool()
			return tool_data['tool_type']
		elif poly_select.content.window_visible:
			var tool_data: Dictionary = poly_select.get_tool()
			return tool_data['tool_type']
		elif lasso_select_panel.content.window_visible:
			return 'lasso_select'
		elif sphere_select_panel.content.window_visible:
			return 'sphere_select'
		elif magic_select_panel.content.window_visible:
			return 'magic_select'
		elif gradient_panel.content.window_visible:
			return 'gradient'
		elif terrain_panel.content.window_visible:
			return 'terrain'
		elif stamp_content.window_visible:
			return 'stamp'
		elif rock_panel.content.window_visible:
			return 'rock'
		elif sculpt_content.window_visible:
			return 'sculpt'
		elif brush_content.window_visible:
			return 'brush'
		elif sphere.content.window_visible:
			var tool_data: Dictionary = sphere.get_tool()
			return tool_data['tool_type']
		elif cylinder.content.window_visible:
			var tool_data: Dictionary = cylinder.get_tool()
			return tool_data['tool_type']
		elif cube.content.window_visible:
			var tool_data: Dictionary = cube.get_tool()
			return tool_data['tool_type']
		elif smooth.content.window_visible:
			var tool_data: Dictionary = smooth.get_tool()
			return tool_data['tool_type']
		return ''

@onready var block_id: HBoxContainer = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/BlockID
@onready var block_x: HBoxContainer = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/BlockPosContainer/BlockX
@onready var block_y: HBoxContainer = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/BlockPosContainer/BlockY
@onready var block_z: HBoxContainer = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/BlockPosContainer/BlockZ

@onready var rectangle_select: RectangleSelectTool = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/RectangleSelect
@onready var poly_select: PolySelectTool = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/PolySelect

@onready var sphere: PanelContainer = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Sphere
@onready var cylinder: PanelContainer = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Cylinder
@onready var cube: PanelContainer = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Cube
@onready var smooth: PanelContainer = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Smooth
@onready var sculpt_panel: PanelContainer = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Sculpt
@onready var sculpt_content: DropdownContent = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Sculpt/DropdownContent
@onready var brush_panel: ToolPanel = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Brush
@onready var brush_content: DropdownContent = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Brush/DropdownContent

@onready var lasso_select_panel: LassoSelectTool = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/LassoSelect
@onready var sphere_select_panel: SphereSelectTool = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/SphereSelect
@onready var magic_select_panel: MagicSelectTool = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/MagicSelect
@onready var rock_panel: RockTool = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Rock
@onready var gradient_panel: GradientTool = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Gradient
@onready var terrain_panel: TerrainTool = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Terrain
@onready var stamp_panel: ToolPanel = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Stamp
@onready var stamp_content: DropdownContent = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Stamp/DropdownContent
@onready var stamp_browser_button: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Stamp/DropdownContent/BrowserButton
@onready var stamp_confirm_button: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Stamp/DropdownContent/ConfirmButton
@onready var stamp_clear_button: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Stamp/DropdownContent/ClearPointsButton
@onready var stamp_points_label: Label = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Stamp/DropdownContent/PointsLabel
@onready var stamp_selected_label: Label = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/Stamp/DropdownContent/SelectedLabel

@onready var filter_enabled: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/FilterEnabled
@onready var filter_self: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/FilterSelf
@onready var filter_above: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/FilterAbove
@onready var filter_below: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/FilterBelow
@onready var filter_neighbor: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/FilterNeighbor
@onready var filter_surface_only: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/FilterSurfaceOnly

@onready var palette_enabled: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/PaletteEnabled
@onready var palette_blocks: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/PaletteBlocks
@onready var palette_scale: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/PaletteScale
@onready var palette_seed: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/PaletteSeed
@onready var palette_octaves: LableEdit = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/PaletteOctaves

@onready var clear_select: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/ClearSelect
@onready var move_select: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/MoveSelect
@onready var move_hint: Label = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/MoveSelectHint
@onready var move_banner: PanelContainer = $MoveBanner
@onready var move_banner_title: Label = $MoveBanner/MarginContainer/VBoxContainer/MoveBannerTitle
@onready var move_banner_text: Label = $MoveBanner/MarginContainer/VBoxContainer/MoveBannerText
@onready var palette_preview: TextureRect = $ManageContainer/MarginContainer/ScrollContainer/MainContainer/PalettePreview

@onready var rotate_left: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/RotateContainer/RotateLeft
@onready var rotate_right: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/RotateContainer/RotateRight
@onready var mirror_x: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/MirrorContainer/MirrorX
@onready var mirror_y: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/MirrorContainer/MirrorY
@onready var mirror_z: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/MirrorContainer/MirrorZ
@onready var schem_name: LableEdit = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/SchematicName
@onready var schem_save: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/SchematicButtons/SchemSave
@onready var schem_load: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/SchematicButtons/SchemLoad

func _ready() -> void:
	clear_select.pressed.connect(_clear_selection)
	move_select.pressed.connect(_toggle_move_mode)
	rotate_left.pressed.connect(_rotate_selection_left)
	rotate_right.pressed.connect(_rotate_selection_right)
	mirror_x.pressed.connect(_mirror_selection_x)
	mirror_y.pressed.connect(_mirror_selection_y)
	mirror_z.pressed.connect(_mirror_selection_z)
	schem_save.pressed.connect(_save_schematic)
	schem_load.pressed.connect(_load_schematic)
	poly_select.points_changed.connect(_on_poly_points_changed)
	WorldEdit.selection_changed.connect(_on_selection_changed)
	WorldEdit.status_message.connect(_on_status_message)
	WorldEdit.schematic_library_received.connect(_on_schematic_library_received)
	WorldEdit.stamp_points_updated.connect(_on_stamp_points_updated)
	visibility_changed.connect(_on_visibility_changed)
	stamp_browser_button.pressed.connect(_open_schem_browser)
	stamp_confirm_button.pressed.connect(_confirm_stamp)
	stamp_clear_button.pressed.connect(_clear_stamp_points)
	_build_schem_browser()
	_update_stamp_selected_label()
	_on_stamp_points_updated(WorldEdit.get_stamp_points())
	_on_selection_changed()
	_connect_manage_fields()

func _physics_process(_delta: float) -> void:
	if not visible:
		return
	# Alt работает всегда: в режиме перемещения он выходит из него и возвращает
	# управление камерой, иначе — переключает захват мыши.
	if Input.is_action_just_pressed('alt'):
		if move_mode:
			# Выходим из перемещения и сразу возвращаем захват мыши,
			# как обычный Alt из свободного курсора.
			_set_move_mode(false)
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		elif Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		else:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		return
	if move_mode:
		_update_move_mode()
		return

	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		if selected_tool == 'lasso_select':
			_update_lasso()
		elif selected_tool == 'brush':
			_update_brush()
		else:
			if Input.is_action_just_pressed('left_click'): _apply_tool('left')
			elif Input.is_action_just_pressed('right_click'): _apply_tool('right')

func connect_to_parent(p: Node) -> void:
	parent = p
	parent.current_block_update.connect(_current_block_update)
	block_id.change_value.connect(_change_value)
	current_block = _edit_block()

func _change_value(value: String) -> void:
	current_block = value

func _current_block_update(value: String) -> void:
	current_block = value
	block_id.value = value

## Блок, которым сейчас работают инструменты: значение поля Block ID
## (оно же обновляется из хотбара игрока).
func _edit_block() -> String:
	var typed: String = str(block_id.value).strip_edges()
	if typed != "":
		return typed
	return current_block

func _apply_tool(mouse_button: String) -> void:
	if selected_tool == 'rectangle_select':
		_apply_rectangle_select(mouse_button)
	if selected_tool == 'poly_select':
		_apply_poly_select(mouse_button)
	if selected_tool == 'sphere_select':
		_apply_sphere_select(mouse_button)
	if selected_tool == 'magic_select':
		_apply_magic_select(mouse_button)
	if selected_tool == 'gradient':
		_apply_gradient(mouse_button)
	if selected_tool == 'terrain':
		_apply_terrain(mouse_button)
	if selected_tool == 'stamp':
		_apply_stamp(mouse_button)
	if selected_tool == 'sculpt':
		_apply_sculpt(mouse_button)
	if selected_tool == 'rock':
		_apply_rock(mouse_button)
	if selected_tool == 'sphere':
		var tool_data: Dictionary = sphere.get_tool()
		if parent._get_select_block_pos() != null and _edit_block() != '':
			var hit: Vector3i = parent._get_select_block_pos()
			block_x.value = str(hit.x)
			block_y.value = str(hit.y)
			block_z.value = str(hit.z)
			WorldEdit.sphere(hit, tool_data.get('radius', 5), _edit_block(),
				tool_data.get('hollow', false), tool_data.get('thickness', 1))
	if selected_tool == 'cylinder':
		var tool_data: Dictionary = cylinder.get_tool()
		if parent._get_select_block_pos() != null and _edit_block() != '':
			var hit: Vector3i = parent._get_select_block_pos()
			block_x.value = str(hit.x)
			block_y.value = str(hit.y)
			block_z.value = str(hit.z)
			WorldEdit.cylinder(hit, tool_data.get('radius', 5), tool_data.get('height', 5),
				_edit_block(), tool_data.get('hollow', false), tool_data.get('thickness', 1))
	if selected_tool == 'cube':
		var tool_data: Dictionary = cube.get_tool()
		if parent._get_select_block_pos() != null and _edit_block() != '':
			var hit: Vector3i = parent._get_select_block_pos()
			block_x.value = str(hit.x)
			block_y.value = str(hit.y)
			block_z.value = str(hit.z)
			WorldEdit.cube_radius_height(hit, tool_data.get('radius', 5), tool_data.get('height', 5),
					_edit_block(), tool_data.get('hollow', false), tool_data.get('thickness', 1))
	if selected_tool == 'smooth':
		var tool_data: Dictionary = smooth.get_tool()
		if parent._get_select_block_pos() != null:
			var hit: Vector3i = parent._get_select_block_pos()
			block_x.value = str(hit.x)
			block_y.value = str(hit.y)
			block_z.value = str(hit.z)
			WorldEdit.smooth_cylinder(hit, tool_data.get('radius', 5), tool_data.get('height', 5),
				tool_data.get('strength', 1))

## Кубическое выделение: ЛКМ — первая точка, ПКМ — вторая.
func _apply_rectangle_select(mouse_button: String) -> void:
	if parent._get_select_block_on_global_pos() == Vector3.INF or parent._get_select_block_pos() == null:
		return
	var hit: Vector3i = parent._get_select_block_pos()
	var pos: Vector3 = parent._get_select_block_on_global_pos()
	if mouse_button == 'left':
		rectangle_select.set_point_1(hit)
		rect_point_1_set = true
		if not rect_point_2_set:
			WorldEdit.overlay.block_pos_1_overlay.global_position = pos
			WorldEdit.overlay.block_pos_1_visible = true
	elif mouse_button == 'right':
		rectangle_select.set_point_2(hit)
		rect_point_2_set = true
		if not rect_point_1_set:
			WorldEdit.overlay.block_pos_2_overlay.global_position = pos
			WorldEdit.overlay.block_pos_2_visible = true
	_sync_rect_selection()

## Полигональное выделение: ЛКМ — добавить точку, ПКМ — завершить.
func _apply_poly_select(mouse_button: String) -> void:
	if parent._get_select_block_pos() == null:
		return
	var hit: Vector3i = parent._get_select_block_pos()

	if mouse_button == 'left':
		if not poly_building:
			# Начинаем новый полигон — прошлые точки и старое выделение сбрасываются.
			WorldEdit.clear_selection()
			poly_select.clear_points()
			poly_building = true
		poly_select.add_point(hit)
		if poly_select.get_points().size() >= 3:
			WorldEdit.set_polygon_selection(poly_select.get_points())
	elif mouse_button == 'right':
		if poly_select.get_points().size() >= 3:
			WorldEdit.set_polygon_selection(poly_select.get_points())
			poly_building = false

## Лассо: пока ЛКМ зажата, добавляем точки под курсором; отпускание завершает контур.
## Выделение идёт по всей высоте, чтобы кисти не обрезались по Y.
func _update_lasso() -> void:
	if Input.is_action_just_pressed('left_click'):
		lasso_points.clear()
		# Сначала сбрасываем старое выделение: его сигнал сам гасит lasso_building,
		# поэтому флаг ставим уже после clear_selection().
		WorldEdit.clear_selection()
		lasso_building = true
		_last_lasso_update_ms = 0

	if lasso_building and Input.is_action_pressed('left_click'):
		if parent._get_select_block_pos() != null:
			var hit: Vector3i = parent._get_select_block_pos()
			_append_lasso_point(hit)
			if lasso_points.size() >= 3:
				var now_ms: int = Time.get_ticks_msec()
				if now_ms - _last_lasso_update_ms >= 50:
					_last_lasso_update_ms = now_ms
					WorldEdit.set_polygon_selection(lasso_points, true)

	if Input.is_action_just_released('left_click') and lasso_building:
		lasso_building = false
		if lasso_points.size() >= 3:
			WorldEdit.set_polygon_selection(lasso_points, true)

## Добавляет точку лассо, дорисовывая промежуточные клетки между кадрами,
## чтобы контур не «перескакивал» через область при быстром движении мыши.
func _append_lasso_point(hit: Vector3i) -> void:
	if not lasso_points.is_empty() and lasso_points[lasso_points.size() - 1] == hit:
		return
	if lasso_points.is_empty():
		lasso_points.append(hit)
		return

	var previous: Vector3i = lasso_points[lasso_points.size() - 1]
	var delta: Vector3i = hit - previous
	var steps: int = maxi(absi(delta.x), absi(delta.z))
	if steps <= 1:
		lasso_points.append(hit)
		return

	for step: int in range(1, steps + 1):
		var t: float = float(step) / float(steps)
		var point: Vector3i = Vector3i(
			int(round(float(previous.x) + float(delta.x) * t)),
			int(round(float(previous.y) + float(delta.y) * t)),
			int(round(float(previous.z) + float(delta.z) * t))
		)
		if lasso_points[lasso_points.size() - 1] != point:
			lasso_points.append(point)

## Выделение-сфера: ЛКМ — центр, ПКМ — точка на радиусе.
func _apply_sphere_select(mouse_button: String) -> void:
	if parent._get_select_block_pos() == null:
		return
	var hit: Vector3i = parent._get_select_block_pos()
	var pos: Vector3 = parent._get_select_block_on_global_pos()

	if mouse_button == 'left':
		sphere_center = hit
		sphere_center_set = true
		WorldEdit.overlay.block_pos_1_overlay.global_position = pos
		WorldEdit.overlay.block_pos_1_visible = true
	elif mouse_button == 'right' and sphere_center_set:
		WorldEdit.overlay.block_pos_2_overlay.global_position = pos
		WorldEdit.overlay.block_pos_2_visible = true
		var radius: float = Vector3(hit - sphere_center).length()
		if radius <= 0.0:
			radius = 1.0
		WorldEdit.set_sphere_selection(sphere_center, radius)

## Magic select: ЛКМ — выделить связные блоки того же типа.
func _apply_magic_select(mouse_button: String) -> void:
	if mouse_button != 'left':
		return
	if parent._get_select_block_pos() == null:
		return
	var tool_data: Dictionary = magic_select_panel.get_tool()
	var hit: Vector3i = parent._get_select_block_pos()
	WorldEdit.select_magic(
		hit,
		str(tool_data.get('compare', 'block')),
		int(tool_data.get('limit', 32768)),
		bool(tool_data.get('surface_only', false)),
		int(tool_data.get('range', 1))
	)

## Градиент: ЛКМ — начало, ПКМ — конец и применение.
func _apply_gradient(mouse_button: String) -> void:
	if parent._get_select_block_pos() == null:
		return
	var hit: Vector3i = parent._get_select_block_pos()
	var pos: Vector3 = parent._get_select_block_on_global_pos()

	if mouse_button == 'left':
		gradient_point_1 = hit
		gradient_point_1_set = true
		# Точки градиента дублируются в поля «Выделение куба».
		rectangle_select.set_point_1(hit)
		rect_point_1_set = true
		WorldEdit.overlay.block_pos_1_overlay.global_position = pos
		WorldEdit.overlay.block_pos_1_visible = true
	elif mouse_button == 'right' and gradient_point_1_set:
		WorldEdit.overlay.block_pos_2_overlay.global_position = pos
		WorldEdit.overlay.block_pos_2_visible = true
		rectangle_select.set_point_2(hit)
		rect_point_2_set = true
		# Показываем куб градиента, если не активно другое выделение
		# (лассо/полигон/сфера): в этом случае градиент идёт по нему.
		_sync_gradient_rect_selection()
		var tool_data: Dictionary = gradient_panel.get_tool()
		var blocks: Array = _parse_block_list(str(tool_data.get('blocks', '')))
		if blocks.is_empty() and _edit_block() != '':
			blocks = [_edit_block()]
		WorldEdit.gradient(
			Vector3(gradient_point_1),
			Vector3(hit),
			blocks,
			str(tool_data.get('mode', 'plane')),
			str(tool_data.get('interpolation', 'linear'))
		)

## Ландшафт: ЛКМ — сгенерировать шумовую область в кубе от точки клика.
func _apply_terrain(mouse_button: String) -> void:
	if mouse_button != 'left':
		return
	if parent._get_select_block_pos() == null or _edit_block() == '':
		return
	var hit: Vector3i = parent._get_select_block_pos()
	var tool_data: Dictionary = terrain_panel.get_tool()
	var seed_value: int = int(tool_data.get('seed', 0))
	if seed_value == 0:
		seed_value = randi()
	WorldEdit.terrain(
		hit,
		int(tool_data.get('radius', 16)),
		int(tool_data.get('height', 16)),
		float(tool_data.get('scale', 12.0)),
		int(tool_data.get('octaves', 3)),
		seed_value,
		_edit_block(),
		bool(tool_data.get('only_air', true))
	)

## Штамп схем: ЛКМ — добавить область с точками (схемы пока не ставятся).
## Несколько кликов подряд добавляют несколько областей; точки не пересекаются.
## Кнопка «Расставить схемы» подтверждает и ставит схемы во всех точках.
func _apply_stamp(mouse_button: String) -> void:
	if mouse_button != 'left':
		return
	if _stamp_entries.is_empty():
		_on_status_message("Сначала выберите схемы в браузере (кнопка «Браузер схем»).")
		return
	if parent._get_select_block_pos() == null:
		return
	var hit: Vector3i = parent._get_select_block_pos()
	var normal: Vector3 = Vector3.UP
	if parent.has_method("_get_select_block_normal"):
		var normal_value: Variant = parent._get_select_block_normal()
		if normal_value is Vector3:
			normal = normal_value
	var origin: Vector3i = hit + Vector3i(normal)
	var tool_data: Dictionary = stamp_panel.get_tool()
	WorldEdit.stamp_add_area(
		origin,
		int(tool_data.get("radius", 12)),
		_stamp_entries_payload(),
		_stamp_settings_payload()
	)

## Набор схем для сервера: имя, точка привязки, шанс 0..1.
func _stamp_entries_payload() -> Array:
	var entries: Array = []
	for entry_value: Variant in _stamp_entries:
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		entries.append({
			"name": str(entry.get("name", "")),
			"pivot": Vector3i(entry.get("pivot", Vector3i.ZERO)),
			"chance": clampf(float(entry.get("chance", 100.0)) / 100.0, 0.0, 1.0),
		})
	return entries

## Настройки штампа из полей панели.
func _stamp_settings_payload() -> Dictionary:
	var tool_data: Dictionary = stamp_panel.get_tool()
	return {
		"spacing": int(tool_data.get("spacing", 6)),
		"density": clampf(float(tool_data.get("density", 100)) / 100.0, 0.0, 1.0),
		"random_yaw": bool(tool_data.get("random_yaw", true)),
		"random_flip": bool(tool_data.get("random_flip", false)),
		"random_offset": bool(tool_data.get("random_offset", true)),
		"snap_to_ground": bool(tool_data.get("snap_to_ground", true)),
		"keep_existing": bool(tool_data.get("keep_existing", true)),
		"seed": randi(),
	}

## Подтверждение: расставить схемы во всех накопленных точках.
func _confirm_stamp() -> void:
	if _stamp_entries.is_empty():
		_on_status_message("Сначала выберите схемы в браузере (кнопка «Браузер схем»).")
		return
	WorldEdit.stamp_confirm(_stamp_entries_payload(), _stamp_settings_payload())

## Очистка неподтверждённых точек.
func _clear_stamp_points() -> void:
	WorldEdit.stamp_clear_points()

## Сервер обновил набор точек штампа.
func _on_stamp_points_updated(points: Array) -> void:
	if is_instance_valid(stamp_points_label):
		stamp_points_label.text = "Точек: %d" % points.size()

## Прямоугольник градиента показываем как выделение куба, только если не
## выбрано лассо/полигон/сфера — иначе градиент должен идти по ним.
func _sync_gradient_rect_selection() -> void:
	if not rect_point_1_set or not rect_point_2_set:
		return
	var kind: String = str(WorldEdit.selection.get("type", "none"))
	if kind == "none" or kind == "rect":
		_sync_rect_selection()

## Скульптинг: ЛКМ — поднять поверхность, ПКМ — врезаться.
## Направление берётся по нормали грани под курсором, поэтому скульпт
## работает не только вверх, но и в стены, потолки и т.д.
func _apply_sculpt(mouse_button: String) -> void:
	if parent._get_select_block_pos() == null:
		return
	var hit: Vector3i = parent._get_select_block_pos()
	var normal: Vector3 = Vector3.UP
	if parent.has_method("_get_select_block_normal"):
		var normal_value: Variant = parent._get_select_block_normal()
		if normal_value != null:
			normal = normal_value
	var radius: float = float(sculpt_panel.get_node("DropdownContent/Raduis").value)
	var depth: int = int(sculpt_panel.get_node("DropdownContent/Height").value)
	var strength: int = int(sculpt_panel.get_node("DropdownContent/Strenght").value)
	WorldEdit.sculpt(hit, radius, depth, strength, mouse_button == 'right', normal)

## Rock: ЛКМ — добавить скальную поверхность.
func _apply_rock(mouse_button: String) -> void:
	if mouse_button != 'left':
		return
	if parent._get_select_block_pos() == null:
		return
	var hit: Vector3i = parent._get_select_block_pos()
	var tool_data: Dictionary = rock_panel.get_tool()
	var seed_value: int = int(tool_data.get('seed', 0))
	if seed_value == 0:
		seed_value = randi()
	WorldEdit.rock(
		hit,
		float(tool_data.get('radius', 6)),
		int(tool_data.get('amplitude', 3)),
		float(tool_data.get('scale', 8.0)),
		int(tool_data.get('smoothing', 1)),
		seed_value,
		_edit_block()
	)

## Кисть: работает только по ПКМ (ЛКМ не используется) и только по
## существующим блокам — воздух кисть не застраивает.
func _update_brush() -> void:
	if not Input.is_action_pressed('right_click'):
		_last_brush_pos = null
		_last_brush_button = ""
		return
	var mouse_button: String = 'right'
	if parent._get_select_block_pos() == null:
		return
	var hit: Vector3i = parent._get_select_block_pos()
	if _last_brush_pos != null and _last_brush_pos == hit and _last_brush_button == mouse_button:
		return
	var previous: Variant = _last_brush_pos if _last_brush_button == mouse_button else null
	_last_brush_pos = hit
	_last_brush_button = mouse_button
	if previous != null:
		var previous_pos: Vector3i = previous
		_apply_brush_stroke(previous_pos, hit)
	else:
		_apply_brush(hit)

## Один «мазок» кистью: перекрашивает существующие блоки в сфере.
func _apply_brush(hit: Vector3i) -> void:
	var tool_data: Dictionary = brush_panel.get_tool()
	var radius: float = float(tool_data.get('radius', 3))
	var target_block: String = _edit_block()
	if target_block == '':
		return
	var center: Vector3 = Vector3(hit)
	WorldEdit.brush(center, radius, target_block)

## Мазок с интерполяцией между клетками, чтобы при быстром движении
## кисть не оставляла разрывов.
func _apply_brush_stroke(from_pos: Vector3i, to_pos: Vector3i) -> void:
	var tool_data: Dictionary = brush_panel.get_tool()
	var radius: float = float(tool_data.get('radius', 3))
	var target_block: String = _edit_block()
	if target_block == '':
		return
	WorldEdit.brush_stroke(Vector3(from_pos), Vector3(to_pos), radius, target_block)

## Разбирает список блоков вида "stone,cobblestone,gravel".
func _parse_block_list(text: String) -> Array:
	var result: Array = []
	for part: String in text.split(","):
		var item: String = part.strip_edges()
		if item != "":
			result.append(item)
	return result

## Применяет кубическое выделение, когда заданы обе точки.
func _sync_rect_selection() -> void:
	if not rect_point_1_set or not rect_point_2_set:
		return
	var points: Array = rectangle_select.get_points()
	WorldEdit.set_rect_selection(points[0], points[1])

## Сигнал из PolySelect: пользователь добавил/изменил/удалил точку.
func _on_poly_points_changed(points: Array) -> void:
	_poly_signal_guard = true
	if points.size() >= 3:
		WorldEdit.set_polygon_selection(points)
	elif str(WorldEdit.selection.get("type", "none")) == "poly":
		WorldEdit.clear_selection()
	_poly_signal_guard = false

## UI скрыли (Esc/TAB) — выходим из режима перемещения, чтобы гизмо не осталось.
func _on_visibility_changed() -> void:
	if not visible:
		if _schem_browser != null:
			_schem_browser.visible = false
		if move_mode:
			_set_move_mode(false)

## Синхронизирует UI с активным выделением (в т.ч. после /we expand).
func _on_selection_changed() -> void:
	var world_selection: Dictionary = WorldEdit.selection
	var kind: String = str(world_selection.get("type", "none"))

	if kind == "rect":
		var rect_points: Array = WorldEdit.get_rect_points()
		if rect_points.size() >= 2:
			rectangle_select.set_point_1(rect_points[0])
			rectangle_select.set_point_2(rect_points[1])
			rect_point_1_set = true
			rect_point_2_set = true
		if poly_select.has_points():
			poly_select.set_points([])
		poly_building = false
		sphere_center_set = false
		lasso_points.clear()
		lasso_building = false
	elif kind == "poly":
		var polygon_points: Array = WorldEdit.get_polygon_points()
		if bool(world_selection.get("lasso", false)):
			# Лассо рисует много точек; не перестраиваем ими панель полигона
			# и не даём ей перезаписать выделение (в т.ч. после /we expand).
			poly_building = false
		else:
			if polygon_points != poly_select.get_points():
				poly_select.set_points(polygon_points)
			poly_building = not polygon_points.is_empty()
		rectangle_select.clear_points()
		rect_point_1_set = false
		rect_point_2_set = false
		sphere_center_set = false
	elif kind == "sphere":
		sphere_center = world_selection.get("center", Vector3i.ZERO)
		sphere_center_set = true
		rectangle_select.clear_points()
		rect_point_1_set = false
		rect_point_2_set = false
		poly_building = false
		lasso_points.clear()
		lasso_building = false
		if not _poly_signal_guard and poly_select.has_points():
			poly_select.set_points([])
	else:
		rectangle_select.clear_points()
		rect_point_1_set = false
		rect_point_2_set = false
		sphere_center_set = false
		lasso_points.clear()
		lasso_building = false
		gradient_point_1_set = false
		if not _poly_signal_guard and poly_select.has_points():
			poly_select.set_points([])
		if not _poly_signal_guard:
			poly_building = false

	if move_mode:
		if not WorldEdit.has_selection():
			_set_move_mode(false)
		else:
			_update_move_gizmo()

## Кнопка «Снять выделение».
func _clear_selection() -> void:
	_set_move_mode(false)
	WorldEdit.clear_selection()
	rectangle_select.clear_points()
	poly_select.set_points([])
	rect_point_1_set = false
	rect_point_2_set = false
	poly_building = false
	lasso_points.clear()
	lasso_building = false
	sphere_center_set = false
	gradient_point_1_set = false
	_last_brush_pos = null
	_last_brush_button = ""

## Подключает поля фильтра и шумовой палитры (они лежат в сцене) и
## переносит их начальные значения в WorldEdit.
func _connect_manage_fields() -> void:
	filter_enabled.value_changed.connect(_on_manage_field_changed)
	for field: LableEdit in [
		filter_self, filter_above, filter_below,
		filter_neighbor, filter_surface_only,
	]:
		field.value_changed.connect(_on_filter_condition_changed)

	palette_enabled.value_changed.connect(_on_manage_field_changed)
	palette_blocks.value_changed.connect(_on_palette_blocks_changed)
	for field: LableEdit in [palette_scale, palette_seed, palette_octaves]:
		field.value_changed.connect(_on_manage_field_changed)
	_sync_manage_to_world()

func _on_manage_field_changed(_value: Variant) -> void:
	_sync_manage_to_world()

## Любое условие фильтра автоматически включает фильтр, чтобы
## «Только поверхность» работала без отдельного мастер-переключателя.
func _on_filter_condition_changed(_value: Variant) -> void:
	if _filter_has_conditions():
		filter_enabled.check_box.set_pressed_no_signal(true)
	else:
		filter_enabled.check_box.set_pressed_no_signal(false)
	_sync_manage_to_world()

## Изменение списка блоков включает шумовую палитру; очистка — выключает.
func _on_palette_blocks_changed(_value: Variant) -> void:
	var entries: Array = _parse_palette_blocks(str(palette_blocks.value))
	palette_enabled.check_box.set_pressed_no_signal(not entries.is_empty())
	_sync_manage_to_world()

## Есть ли заполненное условие фильтра или включён режим «только поверхность».
func _filter_has_conditions() -> bool:
	return (
		str(filter_self.value).strip_edges() != "" or
		str(filter_above.value).strip_edges() != "" or
		str(filter_below.value).strip_edges() != "" or
		str(filter_neighbor.value).strip_edges() != "" or
		filter_surface_only.check_box.button_pressed
	)

## Переносит значения полей правой панели в WorldEdit.
func _sync_manage_to_world() -> void:
	WorldEdit.edit_filter = {
		"enabled": filter_enabled.check_box.button_pressed,
		"self": str(filter_self.value).strip_edges(),
		"above": str(filter_above.value).strip_edges(),
		"below": str(filter_below.value).strip_edges(),
		"neighbor": str(filter_neighbor.value).strip_edges(),
		"surface_only": filter_surface_only.check_box.button_pressed,
	}

	WorldEdit.noise_palette = {
		"enabled": palette_enabled.check_box.button_pressed,
		"blocks": _parse_palette_blocks(str(palette_blocks.value)),
		"scale": maxf(str(palette_scale.value).to_float(), 0.001),
		"seed": str(palette_seed.value).to_int(),
		"octaves": maxi(str(palette_octaves.value).to_int(), 1),
	}

	# Превью пересчитываем только когда изменились настройки самой палитры.
	var signature: String = str(WorldEdit.noise_palette)
	if signature != _palette_preview_signature:
		_palette_preview_signature = signature
		_refresh_palette_preview()

## Рисует превью шумовой палитры тем же алгоритмом, что и запись блоков.
func _refresh_palette_preview() -> void:
	if not is_instance_valid(palette_preview):
		return
	var image: Image = WorldEdit.build_palette_preview(64)
	palette_preview.texture = ImageTexture.create_from_image(image)

## Разбирает палитру вида "stone:3,dirt:2" в массив {"id", "weight"}.
func _parse_palette_blocks(text: String) -> Array:
	var result: Array = []
	for part: String in text.split(","):
		var item: String = part.strip_edges()
		if item == "":
			continue
		var block_id: String = item
		var weight: float = 1.0
		var pieces: PackedStringArray = item.split(":")
		if pieces.size() >= 2:
			block_id = pieces[0].strip_edges()
			var weight_text: String = pieces[1].strip_edges()
			if weight_text.is_valid_float():
				weight = float(weight_text)
		if block_id != "":
			result.append({"id": block_id, "weight": maxf(weight, 0.0)})
	return result

# ============================================================
#  ПЕРЕМЕЩЕНИЕ ВЫДЕЛЕНИЯ (ГИЗМО ОСЕЙ X/Y/Z)
# ============================================================

## Кнопка «Двигать выделение»: включает/выключает режим гизмо.
func _toggle_move_mode() -> void:
	if move_mode:
		_set_move_mode(false)
	elif WorldEdit.has_selection():
		_set_move_mode(true)
	else:
		move_select.button_pressed = false
		_show_move_message(
			"Сначала создайте выделение: куб, лассо или сферу.",
			"Перемещение недоступно",
			2.5
		)

## Включает режим перемещения, освобождает мышь и показывает оси.
func _set_move_mode(enabled: bool) -> void:
	if move_mode == enabled:
		move_select.button_pressed = enabled
		return
	move_mode = enabled
	move_select.button_pressed = enabled
	move_hint.visible = enabled
	if enabled:
		_move_previous_mouse_mode = Input.get_mouse_mode()
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_move_hover_axis = -1
		_show_move_message(
			"Зажми ЛКМ на стрелке оси и тяни мышь.\nAlt — выйти и вернуть камеру",
			"Перемещение выделения"
		)
		_update_move_gizmo()
	else:
		_cancel_move_drag(WorldEdit.has_selection())
		_hide_move_gizmo()
		_move_hover_axis = -1
		move_banner.visible = false
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		Input.set_mouse_mode(_move_previous_mouse_mode)

## Показывает плашку-подсказку вверху экрана. seconds = 0 — не скрывать.
func _show_move_message(text: String, title: String = "Перемещение выделения", seconds: float = 0.0) -> void:
	move_banner.visible = true
	move_banner_title.text = title
	move_banner_text.text = text
	if seconds > 0.0:
		get_tree().create_timer(seconds).timeout.connect(_hide_move_banner)

## Скрывает плашку, если режим перемещения уже выключен.
func _hide_move_banner() -> void:
	if not move_mode:
		move_banner.visible = false

## Центр активного выделения в мировых координатах (или null).
func _move_gizmo_center() -> Variant:
	var bounds: Dictionary = WorldEdit.get_selection_bounds()
	if bounds.is_empty():
		return null
	var min_pos: Vector3i = Vector3i(bounds.get("min", Vector3i.ZERO))
	var max_pos: Vector3i = Vector3i(bounds.get("max", Vector3i.ZERO))
	return (Vector3(min_pos) + Vector3(max_pos)) * 0.5 + Vector3(0.5, 0.5, 0.5)

## Длина осей гизмо в блоках — зависит от размера выделения.
func _move_gizmo_length() -> float:
	var bounds: Dictionary = WorldEdit.get_selection_bounds()
	if bounds.is_empty():
		return 4.0
	var size: Vector3i = (
		Vector3i(bounds.get("max", Vector3i.ZERO)) -
		Vector3i(bounds.get("min", Vector3i.ZERO)) +
		Vector3i.ONE
	)
	var longest: int = maxi(maxi(size.x, size.y), size.z)
	return clampf(float(longest) * 0.5 + 3.0, 4.0, 24.0)

## Направление оси по индексу 0/1/2 = X/Y/Z.
func _axis_vector(axis: int) -> Vector3:
	match axis:
		0:
			return Vector3.RIGHT
		1:
			return Vector3.UP
		_:
			return Vector3.BACK

## Обновляет 3D-оси поверх выделения.
func _update_move_gizmo() -> void:
	if WorldEdit.overlay == null:
		return
	var center_value: Variant = _move_gizmo_center()
	if center_value == null:
		return
	var center: Vector3 = center_value
	WorldEdit.overlay.show_move_gizmo(center, _move_gizmo_length())

## Скрывает оси гизмо.
func _hide_move_gizmo() -> void:
	if WorldEdit.overlay == null:
		return
	WorldEdit.overlay.hide_move_gizmo()

## Каждый кадр в режиме перемещения: подсветка оси и перетаскивание.
func _update_move_mode() -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or WorldEdit.overlay == null:
		return
	var center_value: Variant = _move_gizmo_center()
	if center_value == null:
		_set_move_mode(false)
		return
	var center: Vector3 = center_value
	_update_move_gizmo()

	# ПКМ во время перетаскивания отменяет перенос и возвращает рамку.
	if _move_drag_axis >= 0 and Input.is_action_just_pressed('right_click'):
		_cancel_move_drag(true)
		_move_hover_axis = -1
		WorldEdit.overlay.set_move_gizmo_hover(-1)
		_show_move_message(
			"Перенос отменён. Выбери ось и тяни снова.",
			"Перемещение выделения"
		)
		return

	if _move_drag_axis < 0:
		# Не начинаем тянуть, если курсор над панелью интерфейса.
		var hovered: Control = get_viewport().gui_get_hovered_control()
		var over_ui: bool = hovered != null and hovered != self
		var hover: int = -1
		if not over_ui:
			hover = _pick_move_axis(camera, center)
		if hover != _move_hover_axis:
			_move_hover_axis = hover
			WorldEdit.overlay.set_move_gizmo_hover(hover)
		Input.set_default_cursor_shape(
			Input.CURSOR_POINTING_HAND if hover >= 0 else Input.CURSOR_ARROW
		)
		if hover >= 0 and Input.is_action_just_pressed('left_click'):
			_begin_move_drag(camera, center, hover)
			_show_move_message(
				"Тяни мышь вдоль оси %s. ПКМ — отмена." % _axis_name(hover),
				"Перемещение выделения"
			)
		return

	Input.set_default_cursor_shape(Input.CURSOR_DRAG)
	if Input.is_action_pressed('left_click'):
		var mouse_delta: Vector2 = get_viewport().get_mouse_position() - _move_drag_start_mouse
		var blocks: int = int(round(
			mouse_delta.dot(_move_drag_screen_dir) / maxf(_move_drag_screen_per_block, 0.5)
		))
		var offset: Vector3i = _move_offset_for_axis(_move_drag_axis, blocks)
		if offset != _move_drag_offset:
			_move_drag_offset = offset
			WorldEdit.preview_shift_selection(_move_drag_base_selection, offset)
			_show_move_message(
				"Сдвиг: %s %+d  (отпусти ЛКМ, чтобы применить)" % [
					_axis_name(_move_drag_axis),
					_offset_component(offset, _move_drag_axis),
				],
				"Перемещение выделения"
			)
	else:
		var final_offset: Vector3i = _move_drag_offset
		var base: Dictionary = _move_drag_base_selection
		var final_axis: int = _move_drag_axis
		_reset_move_drag()
		_move_hover_axis = -1
		WorldEdit.overlay.set_move_gizmo_hover(-1)
		if final_offset != Vector3i.ZERO:
			WorldEdit.move_selection(final_offset, base)
			_show_move_message(
				"Готово: %s %+d. Ctrl+Z — отменить." % [
					_axis_name(final_axis),
					_offset_component(final_offset, final_axis),
				],
				"Перемещение выделения"
			)
		else:
			_show_move_message(
				"Сдвиг 0 — блоки остались на месте.",
				"Перемещение выделения"
			)

## Имя оси для подсказок.
func _axis_name(axis: int) -> String:
	match axis:
		0:
			return "X"
		1:
			return "Y"
		_:
			return "Z"

## Компонента сдвига по конкретной оси.
func _offset_component(offset: Vector3i, axis: int) -> int:
	match axis:
		0:
			return offset.x
		1:
			return offset.y
		_:
			return offset.z

## Вектор сдвига по одной оси (без масштабирования остальных компонент).
func _move_offset_for_axis(axis: int, blocks: int) -> Vector3i:
	match axis:
		0:
			return Vector3i(blocks, 0, 0)
		1:
			return Vector3i(0, blocks, 0)
		_:
			return Vector3i(0, 0, blocks)

## Ищет ось гизмо под мышью (в экранных координатах). Возвращает 0..2 или -1.
func _pick_move_axis(camera: Camera3D, center: Vector3) -> int:
	var mouse: Vector2 = get_viewport().get_mouse_position()
	var length: float = _move_gizmo_length()
	var best_axis: int = -1
	var best_distance: float = 26.0
	for axis: int in 3:
		var end: Vector3 = center + _axis_vector(axis) * length
		if camera.is_position_behind(center) or camera.is_position_behind(end):
			continue
		var a: Vector2 = camera.unproject_position(center)
		var b: Vector2 = camera.unproject_position(end)
		var distance: float = _distance_to_segment(mouse, a, b)
		if distance < best_distance:
			best_distance = distance
			best_axis = axis
	return best_axis

## Расстояние от точки до экранного отрезка.
func _distance_to_segment(point: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var length_squared: float = ab.length_squared()
	if length_squared < 0.0001:
		return point.distance_to(a)
	var t: float = clampf((point - a).dot(ab) / length_squared, 0.0, 1.0)
	return point.distance_to(a + ab * t)

## Начинает перетаскивание выбранной оси.
func _begin_move_drag(camera: Camera3D, center: Vector3, axis: int) -> void:
	var length: float = _move_gizmo_length()
	var a: Vector2 = camera.unproject_position(center)
	var b: Vector2 = camera.unproject_position(center + _axis_vector(axis) * length)
	var axis_px: Vector2 = b - a
	_move_drag_axis = axis
	_move_drag_start_mouse = get_viewport().get_mouse_position()
	_move_drag_base_selection = WorldEdit.selection.duplicate(true)
	_move_drag_offset = Vector3i.ZERO
	if axis_px.length() < 0.001:
		_move_drag_screen_dir = Vector2.RIGHT
		_move_drag_screen_per_block = 4.0
	else:
		_move_drag_screen_dir = axis_px.normalized()
		_move_drag_screen_per_block = axis_px.length() / length

## Сбрасывает состояние перетаскивания (при отпускании или отмене).
func _reset_move_drag() -> void:
	_move_drag_axis = -1
	_move_drag_offset = Vector3i.ZERO
	_move_drag_base_selection = {}

## Отменяет перетаскивание. restore — вернуть выделение на исходное место.
func _cancel_move_drag(restore: bool) -> void:
	if _move_drag_axis < 0:
		return
	var base: Dictionary = _move_drag_base_selection
	_reset_move_drag()
	if restore and not base.is_empty():
		WorldEdit.preview_shift_selection(base, Vector3i.ZERO)

# ============================================================
#  ПОВОРОТ/ОТРАЖЕНИЕ И СХЕМЫ
# ============================================================

## Сообщение из WorldEdit (схемы, поворот и т.п.) показываем той же плашкой.
func _on_status_message(text: String) -> void:
	if text.strip_edges() == "":
		return
	_show_move_message(text, "WorldEdit", 3.5)

func _rotate_selection_left() -> void:
	_set_move_mode(false)
	WorldEdit.rotate_selection(-90)

func _rotate_selection_right() -> void:
	_set_move_mode(false)
	WorldEdit.rotate_selection(90)

func _mirror_selection_x() -> void:
	_set_move_mode(false)
	WorldEdit.mirror_selection(0)

func _mirror_selection_y() -> void:
	_set_move_mode(false)
	WorldEdit.mirror_selection(1)

func _mirror_selection_z() -> void:
	_set_move_mode(false)
	WorldEdit.mirror_selection(2)

## Сохранить выделение в схему с именем из поля.
func _save_schematic() -> void:
	_set_move_mode(false)
	WorldEdit.save_schematic(str(schem_name.value))

## Загрузить схему с именем из поля к блоку под курсором и выделить её.
func _load_schematic() -> void:
	_set_move_mode(false)
	var name: String = str(schem_name.value).strip_edges()
	if name == "":
		_on_status_message("Введите название схемы для загрузки.")
		return
	WorldEdit.load_schematic(name, WorldEdit.get_schematic_origin())

# ============================================================
#  БРАУЗЕР СХЕМ И ШТАМП
# ============================================================

## Создаёт окно браузера схем программно, чтобы не менять вручную
## отредактированное дерево основной сцены.
func _build_schem_browser() -> void:
	var root: Control = Control.new()
	root.name = "SchematicBrowser"
	root.visible = false
	root.z_index = 50
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	_schem_browser = root

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)

	var window: PanelContainer = PanelContainer.new()
	window.anchor_left = 0.1
	window.anchor_top = 0.06
	window.anchor_right = 0.9
	window.anchor_bottom = 0.94
	window.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(window)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 12)
	window.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	column.add_child(header)

	var title: Label = Label.new()
	title.text = "Браузер схем"
	title.add_theme_font_size_override("font_size", 30)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var refresh: Button = Button.new()
	refresh.text = "Обновить"
	refresh.pressed.connect(_request_schem_library)
	header.add_child(refresh)

	var close: Button = Button.new()
	close.text = "Закрыть"
	close.pressed.connect(_close_schem_browser)
	header.add_child(close)

	var hint: Label = Label.new()
	hint.text = "Клик по карточке — выбрать или убрать схему. «Настроить» — точка привязки и шанс."
	hint.add_theme_font_size_override("font_size", 18)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)

	var body: HBoxContainer = HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)

	_schem_grid = GridContainer.new()
	_schem_grid.columns = 3
	_schem_grid.add_theme_constant_override("h_separation", 10)
	_schem_grid.add_theme_constant_override("v_separation", 10)
	_schem_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_schem_grid)

	_build_schem_config_panel(body)

	_schem_status_label = Label.new()
	_schem_status_label.text = "Откройте браузер, чтобы загрузить схемы с сервера."
	_schem_status_label.add_theme_font_size_override("font_size", 18)
	_schem_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_schem_status_label)

## Правая панель браузера: точка привязки и шанс выбранной схемы.
func _build_schem_config_panel(parent: Node) -> void:
	_schem_config_panel = PanelContainer.new()
	_schem_config_panel.custom_minimum_size = Vector2(310, 0)
	_schem_config_panel.visible = false
	parent.add_child(_schem_config_panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_schem_config_panel.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	_schem_config_name = Label.new()
	_schem_config_name.text = "Настройка схемы"
	_schem_config_name.add_theme_font_size_override("font_size", 22)
	_schem_config_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_schem_config_name)

	_schem_config_size = Label.new()
	_schem_config_size.text = ""
	_schem_config_size.add_theme_font_size_override("font_size", 17)
	column.add_child(_schem_config_size)

	var pivot_label: Label = Label.new()
	pivot_label.text = "Точка привязки (X / Y / Z):"
	pivot_label.add_theme_font_size_override("font_size", 18)
	column.add_child(pivot_label)

	var pivot_row: HBoxContainer = HBoxContainer.new()
	pivot_row.add_theme_constant_override("separation", 6)
	column.add_child(pivot_row)
	_schem_pivot_x = _make_small_line_edit()
	_schem_pivot_y = _make_small_line_edit()
	_schem_pivot_z = _make_small_line_edit()
	pivot_row.add_child(_schem_pivot_x)
	pivot_row.add_child(_schem_pivot_y)
	pivot_row.add_child(_schem_pivot_z)

	var chance_label: Label = Label.new()
	chance_label.text = "Шанс (вес), %:"
	chance_label.add_theme_font_size_override("font_size", 18)
	column.add_child(chance_label)
	_schem_chance = _make_small_line_edit()
	column.add_child(_schem_chance)

	var pivot_hint: Label = Label.new()
	pivot_hint.text = "0 по Y — низ схемы стоит на земле. X/Z по умолчанию — центр."
	pivot_hint.add_theme_font_size_override("font_size", 15)
	pivot_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(pivot_hint)

	var chance_hint: Label = Label.new()
	chance_hint.text = "Шанс — вес схемы: чем больше, тем чаще она выбирается."
	chance_hint.add_theme_font_size_override("font_size", 15)
	chance_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(chance_hint)

	var reset: Button = Button.new()
	reset.text = "Сбросить точку в центр"
	reset.pressed.connect(_reset_schem_config_pivot)
	column.add_child(reset)

	var apply: Button = Button.new()
	apply.text = "Применить"
	apply.pressed.connect(_apply_schem_config)
	column.add_child(apply)

## Маленькое поле ввода для панели настроек.
func _make_small_line_edit() -> LineEdit:
	var edit: LineEdit = LineEdit.new()
	edit.custom_minimum_size = Vector2(64, 0)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", 18)
	return edit

## Открывает браузер и обновляет список схем с сервера.
func _open_schem_browser() -> void:
	if _schem_browser == null:
		return
	_schem_browser.visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_request_schem_library()

func _close_schem_browser() -> void:
	if _schem_browser != null:
		_schem_browser.visible = false

func _request_schem_library() -> void:
	if _schem_status_label != null:
		_schem_status_label.text = "Загрузка списка схем с сервера..."
	WorldEdit.request_schematic_library()

## Сервер прислал список схем: обновляем сетку и чистим исчезнувшие схемы.
func _on_schematic_library_received(items: Array) -> void:
	_schem_library = items
	var available: Dictionary = {}
	for item_value: Variant in items:
		if item_value is Dictionary:
			var item: Dictionary = item_value
			available[str(item.get("name", ""))] = true
	for index: int in range(_stamp_entries.size() - 1, -1, -1):
		var entry_value: Variant = _stamp_entries[index]
		if not (entry_value is Dictionary):
			_stamp_entries.remove_at(index)
			continue
		var entry: Dictionary = entry_value
		if not available.has(str(entry.get("name", ""))):
			_stamp_entries.remove_at(index)
	if _config_schem_name != "" and not available.has(_config_schem_name):
		_config_schem_name = ""
		if _schem_config_panel != null:
			_schem_config_panel.visible = false
	_rebuild_schem_cards()
	_update_stamp_selected_label()
	if _schem_status_label != null:
		_schem_status_label.text = "Найдено схем: %d." % items.size()

## Перестраивает сетку карточек по данным сервера.
func _rebuild_schem_cards() -> void:
	if _schem_grid == null:
		return
	for child: Node in _schem_grid.get_children():
		_schem_grid.remove_child(child)
		child.queue_free()
	_schem_cards.clear()
	if _schem_library.is_empty():
		var empty: Label = Label.new()
		empty.text = "Схем пока нет.\nСохраните выделение кнопкой «Сохранить» в панели схем."
		empty.add_theme_font_size_override("font_size", 20)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.custom_minimum_size = Vector2(620, 80)
		_schem_grid.add_child(empty)
		return
	for item_value: Variant in _schem_library:
		if not (item_value is Dictionary):
			continue
		var item: Dictionary = item_value
		_make_schem_card(item)
	_refresh_schem_cards()

## Карточка схемы: миниатюра, название, кнопка настройки и статус выбора.
func _make_schem_card(item: Dictionary) -> void:
	var name: String = str(item.get("name", ""))
	if name == "":
		return
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(188, 236)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_schem_card_gui_input.bind(name))
	_schem_grid.add_child(card)

	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	column.mouse_filter = Control.MOUSE_FILTER_PASS
	margin.add_child(column)

	var preview: Control = SCHEMATIC_PREVIEW_SCRIPT.new() as Control
	preview.custom_minimum_size = Vector2(170, 140)
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.call("set_preview", item)
	column.add_child(preview)

	var title: Label = Label.new()
	title.text = name
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(title)

	var count_label: Label = Label.new()
	count_label.text = "%d блоков" % int(item.get("count", 0))
	count_label.add_theme_font_size_override("font_size", 14)
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count_label.modulate = Color(0.7, 0.7, 0.72)
	count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(count_label)

	var config_button: Button = Button.new()
	config_button.text = "Настроить"
	config_button.pressed.connect(_open_schem_config.bind(name))
	column.add_child(config_button)

	var status: Label = Label.new()
	status.text = "Не выбрана"
	status.add_theme_font_size_override("font_size", 15)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(status)

	_schem_cards[name] = {
		"panel": card,
		"status": status,
		"preview": preview,
	}

## Клик по карточке выбирает или убирает схему из набора штампа.
func _on_schem_card_gui_input(event: InputEvent, name: String) -> void:
	var mouse_event: InputEventMouseButton = event as InputEventMouseButton
	if mouse_event == null:
		return
	if not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	_toggle_stamp_entry(name)
	accept_event()

## Находит схему в списке сервера.
func _find_schem_library_item(name: String) -> Dictionary:
	for item_value: Variant in _schem_library:
		if not (item_value is Dictionary):
			continue
		var item: Dictionary = item_value
		if str(item.get("name", "")) == name:
			return item
	return {}

## Размер схемы из ответа сервера.
func _schem_item_size(item: Dictionary) -> Vector3i:
	var size_value: Variant = item.get("size", [1, 1, 1])
	if size_value is Vector3i:
		return size_value
	if size_value is Array:
		var size_array: Array = size_value
		if size_array.size() >= 3:
			return Vector3i(
				int(size_array[0]), int(size_array[1]), int(size_array[2])
			)
	return Vector3i.ONE

## Схема по умолчанию: низ на земле, центр по X/Z, шанс 100%.
func _make_default_stamp_entry(item: Dictionary) -> Dictionary:
	var size: Vector3i = _schem_item_size(item)
	return {
		"name": str(item.get("name", "")),
		"pivot": Vector3i(int(size.x / 2), 0, int(size.z / 2)),
		"chance": 100.0,
	}

## Выбранная схема по имени или пустой словарь.
func _get_stamp_entry(name: String) -> Dictionary:
	for entry_value: Variant in _stamp_entries:
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		if str(entry.get("name", "")) == name:
			return entry
	return {}

func _remove_stamp_entry(name: String) -> void:
	for index: int in range(_stamp_entries.size() - 1, -1, -1):
		var entry_value: Variant = _stamp_entries[index]
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		if str(entry.get("name", "")) == name:
			_stamp_entries.remove_at(index)

## Добавляет/убирает схему из набора штампа.
func _toggle_stamp_entry(name: String) -> void:
	var existing: Dictionary = _get_stamp_entry(name)
	if not existing.is_empty():
		_remove_stamp_entry(name)
		if _schem_status_label != null:
			_schem_status_label.text = "Схема «%s» убрана из набора." % name
	else:
		var item: Dictionary = _find_schem_library_item(name)
		if item.is_empty():
			return
		_stamp_entries.append(_make_default_stamp_entry(item))
		if _schem_status_label != null:
			_schem_status_label.text = "Схема «%s» добавлена в набор." % name
	_refresh_schem_cards()

## Обновляет подсветку карточек и счётчик выбранных схем.
func _refresh_schem_cards() -> void:
	for name_value: Variant in _schem_cards.keys():
		_apply_schem_card_style(str(name_value))
	_update_stamp_selected_label()

func _apply_schem_card_style(name: String) -> void:
	var card_info_value: Variant = _schem_cards.get(name, {})
	if not (card_info_value is Dictionary):
		return
	var card_info: Dictionary = card_info_value
	if card_info.is_empty():
		return
	var selected: bool = not _get_stamp_entry(name).is_empty()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.13, 0.16, 1.0)
	style.border_color = (
		Color(0.36, 0.86, 0.46, 1.0) if selected else Color(0.28, 0.30, 0.34, 1.0)
	)
	style.set_border_width_all(3 if selected else 1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(6)
	var panel_value: Variant = card_info.get("panel", null)
	if panel_value is PanelContainer:
		var panel: PanelContainer = panel_value
		panel.add_theme_stylebox_override("panel", style)
	var status_value: Variant = card_info.get("status", null)
	if status_value is Label:
		var status: Label = status_value
		status.text = "Выбрана" if selected else "Не выбрана"
		status.modulate = (
			Color(0.62, 1.0, 0.62, 1.0) if selected else Color(0.65, 0.65, 0.68, 1.0)
		)
	var preview_value: Variant = card_info.get("preview", null)
	if preview_value is Control:
		var preview: Control = preview_value
		var entry: Dictionary = _get_stamp_entry(name)
		if entry.is_empty():
			preview.call("set_pivot_visible", false)
		else:
			preview.call("set_pivot", Vector3i(entry.get("pivot", Vector3i.ZERO)))

func _update_stamp_selected_label() -> void:
	if is_instance_valid(stamp_selected_label):
		stamp_selected_label.text = "Выбрано схем: %d" % _stamp_entries.size()

## Открывает настройки схемы в правой панели браузера.
func _open_schem_config(name: String) -> void:
	var item: Dictionary = _find_schem_library_item(name)
	if item.is_empty():
		return
	_config_schem_name = name
	var size: Vector3i = _schem_item_size(item)
	var entry: Dictionary = _get_stamp_entry(name)
	if entry.is_empty():
		entry = _make_default_stamp_entry(item)
	var pivot: Vector3i = Vector3i(entry.get("pivot", Vector3i.ZERO))
	var chance: float = float(entry.get("chance", 100.0))
	_schem_config_name.text = "Настройка: " + name
	_schem_config_size.text = "Размер: %d×%d×%d" % [size.x, size.y, size.z]
	_schem_pivot_x.text = str(pivot.x)
	_schem_pivot_y.text = str(pivot.y)
	_schem_pivot_z.text = str(pivot.z)
	_schem_chance.text = str(int(round(chance)))
	_schem_config_panel.visible = true

## Сохраняет точку привязки и шанс; если схема ещё не выбрана, добавляет её.
func _apply_schem_config() -> void:
	if _config_schem_name == "":
		return
	var item: Dictionary = _find_schem_library_item(_config_schem_name)
	if item.is_empty():
		return
	var size: Vector3i = _schem_item_size(item)
	var pivot_x: int = clampi(
		str(_schem_pivot_x.text).to_int(), -size.x, size.x
	)
	var pivot_y: int = clampi(
		str(_schem_pivot_y.text).to_int(), -size.y, size.y
	)
	var pivot_z: int = clampi(
		str(_schem_pivot_z.text).to_int(), -size.z, size.z
	)
	var chance: float = clampf(str(_schem_chance.text).to_float(), 0.0, 100.0)
	var entry: Dictionary = _get_stamp_entry(_config_schem_name)
	if entry.is_empty():
		entry = _make_default_stamp_entry(item)
		_stamp_entries.append(entry)
	entry["pivot"] = Vector3i(pivot_x, pivot_y, pivot_z)
	entry["chance"] = chance
	if _schem_status_label != null:
		_schem_status_label.text = "Схема «%s»: точка (%d, %d, %d), шанс %d%%." % [
			_config_schem_name, pivot_x, pivot_y, pivot_z, int(round(chance)),
		]
	_refresh_schem_cards()

func _reset_schem_config_pivot() -> void:
	if _config_schem_name == "":
		return
	var item: Dictionary = _find_schem_library_item(_config_schem_name)
	if item.is_empty():
		return
	var size: Vector3i = _schem_item_size(item)
	_schem_pivot_x.text = str(int(size.x / 2))
	_schem_pivot_y.text = "0"
	_schem_pivot_z.text = str(int(size.z / 2))

## Esc закрывает браузер, не закрывая остальной интерфейс.
func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode != KEY_ESCAPE:
		return
	if _schem_browser != null and _schem_browser.visible:
		_close_schem_browser()
		get_viewport().set_input_as_handled()
