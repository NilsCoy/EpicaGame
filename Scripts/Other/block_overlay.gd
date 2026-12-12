extends Node
## Оверлеи world edit: подсветка блока под курсором, точки кубического
## выделения и контур полигонального выделения.

@export var block_look_visible: bool = false:
	set(new_value):
		block_look_visible = new_value
		if is_instance_valid(block_look_overlay):
			block_look_overlay.visible = new_value

@export var block_pos_1_visible: bool = false:
	set(new_value):
		block_pos_1_visible = new_value
		if is_instance_valid(block_pos_1_overlay):
			block_pos_1_overlay.visible = new_value
			update_area_overlay()

@export var block_pos_2_visible: bool = false:
	set(new_value):
		block_pos_2_visible = new_value
		if is_instance_valid(block_pos_2_overlay):
			block_pos_2_overlay.visible = new_value
			update_area_overlay()

@export var block_area_visible: bool = false:
	set(new_value):
		block_area_visible = new_value
		if is_instance_valid(block_area_overlay):
			block_area_overlay.visible = new_value

@export var block_poly_visible: bool = false:
	set(new_value):
		block_poly_visible = new_value
		if is_instance_valid(_poly_root):
			_poly_root.visible = new_value

@onready var block_look_overlay: MeshInstance3D = $BlockLookOverlay
@onready var block_pos_1_overlay: MeshInstance3D = $BlockPos1Overlay
@onready var block_pos_2_overlay: MeshInstance3D = $BlockPos2Overlay
@onready var block_area_overlay: MeshInstance3D = $BlockAreaOverlay

## Размер одной блочной клетки по всем осям.
const BLOCK_SIZE: float = 1.0
## Толщина линий контура полигона.
const POLY_LINE_THICKNESS: float = 0.07
## Смещение контура полигона: точки заданы блоками, линии идут через их центры.
const POLY_CENTER_SHIFT: float = 0.5

## Корень мешей контура полигона.
var _poly_root: Node3D
## Общий меш одной линии (кубик, растягивается по длине).
var _poly_edge_mesh: BoxMesh
## Общий материал линий.
var _poly_material: StandardMaterial3D
## Материал полупрозрачной заливки основания полигона.
var _poly_fill_material: StandardMaterial3D

## Возвращает блочную координату (int) объекта block_pos_1_overlay.
var point_1: Vector3i:
	get():
		return _node_position_to_block(block_pos_1_overlay)
## Возвращает блочную координату (int) объекта block_pos_2_overlay.
var point_2: Vector3i:
	get():
		return _node_position_to_block(block_pos_2_overlay)

func _ready() -> void:
	_create_polygon_nodes()

	var world: Node = get_parent()
	if world != null and world.has_signal("selection_changed"):
		world.selection_changed.connect(_refresh_selection)
	_refresh_selection()

## Создаёт контейнер и материалы для контура полигона.
func _create_polygon_nodes() -> void:
	_poly_root = Node3D.new()
	_poly_root.name = "PolySelectOverlay"
	_poly_root.visible = false
	add_child(_poly_root)

	_poly_material = StandardMaterial3D.new()
	_poly_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_poly_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_poly_material.albedo_color = Color(0.15, 1.0, 0.25, 0.95)
	_poly_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	_poly_edge_mesh = BoxMesh.new()
	_poly_edge_mesh.size = Vector3(POLY_LINE_THICKNESS, POLY_LINE_THICKNESS, 1.0)

	_poly_fill_material = StandardMaterial3D.new()
	_poly_fill_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_poly_fill_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_poly_fill_material.albedo_color = Color(0.15, 1.0, 0.25, 0.16)
	_poly_fill_material.cull_mode = BaseMaterial3D.CULL_DISABLED

## Обновляет оверлеи по активному выделению WorldEdit.
func _refresh_selection() -> void:
	var world: Node = get_parent()
	var active: Dictionary = {}
	if world != null:
		active = world.selection

	var kind: String = str(active.get("type", "none"))
	if kind == "rect":
		var min_pos: Vector3i = active.get("min", Vector3i.ZERO)
		var max_pos: Vector3i = active.get("max", Vector3i.ZERO)
		block_pos_1_overlay.global_position = Vector3(min_pos) + Vector3(0.5, 0.5, 0.5)
		block_pos_2_overlay.global_position = Vector3(max_pos) + Vector3(0.5, 0.5, 0.5)
		block_pos_1_visible = true
		block_pos_2_visible = true
		block_area_visible = true
		_clear_polygon()
	elif kind == "poly":
		block_pos_1_visible = false
		block_pos_2_visible = false
		block_area_visible = false
		_show_polygon(
			active.get("points", []),
			int(active.get("y_min", 0)),
			int(active.get("y_max", 0))
		)
	else:
		block_pos_1_visible = false
		block_pos_2_visible = false
		block_area_visible = false
		_clear_polygon()

## Обновляет block_area_overlay: масштаб и позицию так, чтобы он покрывал область от point_1 до point_2.
func update_area_overlay() -> void:
	if block_pos_1_visible and block_pos_2_visible:
		block_area_visible = true

	if not is_instance_valid(block_area_overlay):
		return

	# Границы области в блочных координатах (включительно).
	var min_block: Vector3i = Vector3i(
		mini(point_1.x, point_2.x),
		mini(point_1.y, point_2.y),
		mini(point_1.z, point_2.z)
	)
	var max_block: Vector3i = Vector3i(
		maxi(point_1.x, point_2.x),
		maxi(point_1.y, point_2.y),
		maxi(point_1.z, point_2.z)
	)

	# Размер области в блоках (минимум 1 по каждой оси).
	var block_size: Vector3i = Vector3i(
		max_block.x - min_block.x + 1,
		max_block.y - min_block.y + 1,
		max_block.z - min_block.z + 1
	)

	# Масштаб: базовый меш area_overlay — куб 1x1x1.
	block_area_overlay.scale = Vector3(
		block_size.x * BLOCK_SIZE + 0.1,
		block_size.y * BLOCK_SIZE + 0.1,
		block_size.z * BLOCK_SIZE + 0.1
	)

	# Центр области = середина между минимальной и максимальной точками.
	var area_center: Vector3 = (Vector3(min_block) + Vector3(block_size) * 0.5) * BLOCK_SIZE
	block_area_overlay.position = area_center

## Преобразует позицию ноды (оверлея точки) в блочную координату.
## Оверлей точки стоит в центре клетки, поэтому сначала смещаем на полблока назад.
func _node_position_to_block(node: Node3D) -> Vector3i:
	if node == null:
		return Vector3i.ZERO
	var block_position: Vector3 = node.global_position / BLOCK_SIZE - Vector3.ONE * 0.5
	return Vector3i(
		floori(block_position.x),
		floori(block_position.y),
		floori(block_position.z)
	)

## Строит контур полигона: нижний и верхний контур плюс вертикальные рёбра.
func _show_polygon(points: Array, y_min: int, y_max: int) -> void:
	_clear_polygon()
	if points.size() < 2:
		return

	# Точки полигона — координаты блоков, поэтому линия идёт через центры
	# граничных блоков (смещение на полблока).
	var bottom: float = float(mini(y_min, y_max))
	var top: float = float(maxi(y_min, y_max) + 1)
	var count: int = points.size()
	for i: int in count:
		var a: Vector3i = points[i]
		var b: Vector3i = points[(i + 1) % count]
		var a_pos: Vector3 = Vector3(a.x + POLY_CENTER_SHIFT, 0.0, a.z + POLY_CENTER_SHIFT)
		var b_pos: Vector3 = Vector3(b.x + POLY_CENTER_SHIFT, 0.0, b.z + POLY_CENTER_SHIFT)
		_add_polygon_edge(a_pos + Vector3(0, bottom, 0), b_pos + Vector3(0, bottom, 0))
		_add_polygon_edge(a_pos + Vector3(0, top, 0), b_pos + Vector3(0, top, 0))
	for point: Vector3i in points:
		var p: Vector3 = Vector3(
			point.x + POLY_CENTER_SHIFT, 0.0, point.z + POLY_CENTER_SHIFT
		)
		_add_polygon_edge(p + Vector3(0, bottom, 0), p + Vector3(0, top, 0))

	_add_polygon_fill(points, bottom)

	block_poly_visible = true

## Полупрозрачная заливка основания полигона (показывает саму область).
func _add_polygon_fill(points: Array, y: float) -> void:
	var contour: PackedVector2Array = PackedVector2Array()
	for point: Vector3i in points:
		contour.append(Vector2(point.x + POLY_CENTER_SHIFT, point.z + POLY_CENTER_SHIFT))
	var indices: PackedInt32Array = Geometry2D.triangulate_polygon(contour)
	if indices.is_empty():
		return

	var vertices: PackedVector3Array = PackedVector3Array()
	for corner: Vector2 in contour:
		vertices.append(Vector3(corner.x, y, corner.y))

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _poly_fill_material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_poly_root.add_child(instance)

## Добавляет один отрезок контура как тонкий вытянутый куб.
func _add_polygon_edge(from: Vector3, to: Vector3) -> void:
	var direction: Vector3 = to - from
	var length: float = direction.length()
	if length < 0.001:
		return

	var z_axis: Vector3 = direction / length
	# Если отрезок вертикальный, берём любой перпендикулярный вектор.
	var up_hint: Vector3 = Vector3.UP
	if absf(z_axis.dot(Vector3.UP)) > 0.99:
		up_hint = Vector3.RIGHT
	var x_axis: Vector3 = up_hint.cross(z_axis).normalized()
	var y_axis: Vector3 = z_axis.cross(x_axis).normalized()

	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = _poly_edge_mesh
	instance.material_override = _poly_material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.transform = Transform3D(
		Basis(x_axis, y_axis, z_axis * length),
		(from + to) * 0.5
	)
	_poly_root.add_child(instance)

## Удаляет старые меши контура.
func _clear_polygon() -> void:
	if not is_instance_valid(_poly_root):
		return
	for child: Node in _poly_root.get_children():
		_poly_root.remove_child(child)
		child.queue_free()
	block_poly_visible = false
