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

var selected_tool: String:
	get():
		if rectangle_select.content.window_visible:
			var tool_data: Dictionary = rectangle_select.get_tool()
			return tool_data['tool_type']
		elif poly_select.content.window_visible:
			var tool_data: Dictionary = poly_select.get_tool()
			return tool_data['tool_type']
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

@onready var clear_select: Button = $ToolContainer/MarginContainer/ScrollContainer/MainContainer/ClearSelect

func _ready() -> void:
	clear_select.pressed.connect(_clear_selection)
	poly_select.points_changed.connect(_on_poly_points_changed)
	WorldEdit.selection_changed.connect(_on_selection_changed)
	_on_selection_changed()

func _physics_process(delta: float) -> void:
	if visible:
		if Input.is_action_just_pressed('alt'):
			if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			else:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			if Input.is_action_just_pressed('left_click'): _apply_tool('left')
			elif Input.is_action_just_pressed('right_click'): _apply_tool('right')

func connect_to_parent(p: Node) -> void:
	parent = p
	parent.current_block_update.connect(_current_block_update)
	block_id.change_value.connect(_change_value)

func _change_value(value: String) -> void:
	current_block = value

func _current_block_update(value: String) -> void:
	#current_block = value
	block_id.value = value

func _apply_tool(mouse_button: String) -> void:
	if selected_tool == 'rectangle_select':
		_apply_rectangle_select(mouse_button)
	if selected_tool == 'poly_select':
		_apply_poly_select(mouse_button)
	if selected_tool == 'sphere':
		var tool_data: Dictionary = sphere.get_tool()
		if parent._get_select_block_pos() != null and current_block != '':
			var hit: Vector3i = parent._get_select_block_pos()
			block_x.value = str(hit.x)
			block_y.value = str(hit.y)
			block_z.value = str(hit.z)
			WorldEdit.sphere(hit, tool_data.get('radius', 5), current_block,
				tool_data.get('hollow', false), tool_data.get('thickness', 1))
	if selected_tool == 'cylinder':
		var tool_data: Dictionary = cylinder.get_tool()
		if parent._get_select_block_pos() != null and current_block != '':
			var hit: Vector3i = parent._get_select_block_pos()
			block_x.value = str(hit.x)
			block_y.value = str(hit.y)
			block_z.value = str(hit.z)
			WorldEdit.cylinder(hit, tool_data.get('radius', 5), tool_data.get('height', 5),
				current_block, tool_data.get('hollow', false), tool_data.get('thickness', 1))
	if selected_tool == 'cube':
		var tool_data: Dictionary = cube.get_tool()
		if parent._get_select_block_pos() != null and current_block != '':
			var hit: Vector3i = parent._get_select_block_pos()
			block_x.value = str(hit.x)
			block_y.value = str(hit.y)
			block_z.value = str(hit.z)
			WorldEdit.cube_radius_height(hit, tool_data.get('radius', 5), tool_data.get('height', 5),
					current_block, tool_data.get('hollow', false), tool_data.get('thickness', 1))
	if selected_tool == 'smooth':
		var tool_data: Dictionary = smooth.get_tool()
		if parent._get_select_block_pos() != null and current_block != '':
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
			poly_select.clear_points()
			poly_building = true
		poly_select.add_point(hit)
		if poly_select.get_points().size() >= 3:
			WorldEdit.set_polygon_selection(poly_select.get_points())
	elif mouse_button == 'right':
		if poly_select.get_points().size() >= 3:
			WorldEdit.set_polygon_selection(poly_select.get_points())
			poly_building = false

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
	elif kind == "poly":
		var polygon_points: Array = WorldEdit.get_polygon_points()
		if polygon_points != poly_select.get_points():
			poly_select.set_points(polygon_points)
		rectangle_select.clear_points()
		rect_point_1_set = false
		rect_point_2_set = false
		poly_building = not polygon_points.is_empty()
	else:
		rectangle_select.clear_points()
		rect_point_1_set = false
		rect_point_2_set = false
		if not _poly_signal_guard and poly_select.has_points():
			poly_select.set_points([])
		if not _poly_signal_guard:
			poly_building = false

## Кнопка «Снять выделение».
func _clear_selection() -> void:
	WorldEdit.clear_selection()
	rectangle_select.clear_points()
	poly_select.set_points([])
	rect_point_1_set = false
	rect_point_2_set = false
	poly_building = false
