extends Control
## UI world edit: выбор инструмента, установка точек выделения и вызов
## операций WorldEdit. Сами операции фильтруются по активному выделению внутри WorldEdit.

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
	visibility_changed.connect(_on_visibility_changed)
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
	if not visible and move_mode:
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
