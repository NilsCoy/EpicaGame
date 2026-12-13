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

## Корень и элементы гизмо перемещения выделения (оси X/Y/Z).
var _gizmo_root: Node3D
var _gizmo_lines: Array[MeshInstance3D] = []
var _gizmo_handles: Array[MeshInstance3D] = []
var _gizmo_arrows: Array[MeshInstance3D] = []
var _gizmo_materials: Array[StandardMaterial3D] = []
var _gizmo_center: MeshInstance3D
## Какая ось сейчас подсвечена (-1 — никакая).
var _gizmo_hover: int = -1

## Цвета осей X/Y/Z. Храним отдельно, чтобы менять их при наведении.
var _gizmo_colors: Array[Color] = [
	Color(1.0, 0.25, 0.25),
	Color(0.3, 1.0, 0.35),
	Color(0.35, 0.55, 1.0),
]

## Толщина линий гизмо, размер кубика-ручки и конуса-стрелки.
const GIZMO_LINE_THICKNESS: float = 0.09
const GIZMO_HANDLE_SIZE: float = 0.4
const GIZMO_ARROW_HEIGHT: float = 0.62
const GIZMO_ARROW_RADIUS: float = 0.2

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
	_create_move_gizmo()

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

## Создаёт 3D-гизмо перемещения: три оси X (красная), Y (зелёная), Z (синяя)
## с кубиками-ручками и стрелками на концах. Видно сквозь блоки, как в редакторе.
func _create_move_gizmo() -> void:
	_gizmo_root = Node3D.new()
	_gizmo_root.name = "MoveGizmo"
	_gizmo_root.visible = false
	add_child(_gizmo_root)

	var line_mesh: BoxMesh = BoxMesh.new()
	line_mesh.size = Vector3(GIZMO_LINE_THICKNESS, GIZMO_LINE_THICKNESS, 1.0)
	var handle_mesh: BoxMesh = BoxMesh.new()
	handle_mesh.size = Vector3(GIZMO_HANDLE_SIZE, GIZMO_HANDLE_SIZE, GIZMO_HANDLE_SIZE)
	var arrow_mesh: CylinderMesh = CylinderMesh.new()
	arrow_mesh.top_radius = 0.0
	arrow_mesh.bottom_radius = GIZMO_ARROW_RADIUS
	arrow_mesh.height = GIZMO_ARROW_HEIGHT
	arrow_mesh.radial_segments = 12
	arrow_mesh.rings = 1

	for axis: int in 3:
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = _gizmo_colors[axis]
		material.no_depth_test = true
		material.render_priority = 3
		_gizmo_materials.append(material)

		var line: MeshInstance3D = MeshInstance3D.new()
		line.mesh = line_mesh
		line.material_override = material
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_gizmo_root.add_child(line)
		_gizmo_lines.append(line)

		var handle: MeshInstance3D = MeshInstance3D.new()
		handle.mesh = handle_mesh
		handle.material_override = material
		handle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_gizmo_root.add_child(handle)
		_gizmo_handles.append(handle)

		var arrow: MeshInstance3D = MeshInstance3D.new()
		arrow.mesh = arrow_mesh
		arrow.material_override = material
		arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_gizmo_root.add_child(arrow)
		_gizmo_arrows.append(arrow)

	# Белый кубик в центре — точка, из которой растут оси.
	var center_mesh: BoxMesh = BoxMesh.new()
	center_mesh.size = Vector3(0.26, 0.26, 0.26)
	var center_material: StandardMaterial3D = StandardMaterial3D.new()
	center_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	center_material.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	center_material.no_depth_test = true
	center_material.render_priority = 3
	_gizmo_center = MeshInstance3D.new()
	_gizmo_center.mesh = center_mesh
	_gizmo_center.material_override = center_material
	_gizmo_center.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gizmo_root.add_child(_gizmo_center)

## Направление оси по индексу 0/1/2 = X/Y/Z.
func _gizmo_direction(axis: int) -> Vector3:
	match axis:
		0:
			return Vector3.RIGHT
		1:
			return Vector3.UP
		_:
			return Vector3.BACK

## Базис, у которого локальная ось Z смотрит вдоль direction (для линии).
func _gizmo_basis_z(direction: Vector3) -> Basis:
	var helper: Vector3 = Vector3.UP
	if absf(direction.dot(Vector3.UP)) > 0.99:
		helper = Vector3.RIGHT
	var x_axis: Vector3 = helper.cross(direction).normalized()
	var y_axis: Vector3 = direction.cross(x_axis).normalized()
	return Basis(x_axis, y_axis, direction)

## Базис, у которого локальная ось Y смотрит вдоль direction (для конуса-стрелки).
func _gizmo_basis_y(direction: Vector3) -> Basis:
	var helper: Vector3 = Vector3.UP
	if absf(direction.dot(Vector3.UP)) > 0.99:
		helper = Vector3.RIGHT
	var x_axis: Vector3 = helper.cross(direction).normalized()
	var z_axis: Vector3 = x_axis.cross(direction).normalized()
	return Basis(x_axis, direction, z_axis)

## Показывает оси гизмо из центра выделения. length — длина оси в блоках.
func show_move_gizmo(center: Vector3, length: float) -> void:
	if not is_instance_valid(_gizmo_root) or _gizmo_lines.size() < 3:
		return
	var safe_length: float = maxf(length, 1.0)
	if is_instance_valid(_gizmo_center):
		_gizmo_center.global_position = center
	for axis: int in 3:
		var direction: Vector3 = _gizmo_direction(axis)
		var line_basis: Basis = _gizmo_basis_z(direction)
		var scaled_basis: Basis = line_basis * Basis.from_scale(
			Vector3(1.0, 1.0, safe_length)
		)

		_gizmo_lines[axis].global_transform = Transform3D(
			scaled_basis,
			center + direction * safe_length * 0.5
		)
		_gizmo_handles[axis].global_position = center + direction * safe_length
		_gizmo_arrows[axis].global_transform = Transform3D(
			_gizmo_basis_y(direction),
			center + direction * (safe_length + GIZMO_ARROW_HEIGHT * 0.5)
		)
	_gizmo_root.visible = true

## Подсвечивает ось под мышью: ось становится ярче, ручка — крупнее.
## axis = -1 снимает подсветку.
func set_move_gizmo_hover(axis: int) -> void:
	if _gizmo_hover == axis:
		return
	_gizmo_hover = axis
	for i: int in 3:
		if i >= _gizmo_materials.size() or i >= _gizmo_handles.size():
			continue
		var base: Color = _gizmo_colors[i]
		if i == axis:
			_gizmo_materials[i].albedo_color = base.lerp(Color.WHITE, 0.5)
			_gizmo_handles[i].scale = Vector3.ONE * 1.55
		else:
			_gizmo_materials[i].albedo_color = base
			_gizmo_handles[i].scale = Vector3.ONE

## Скрывает гизмо перемещения.
func hide_move_gizmo() -> void:
	if is_instance_valid(_gizmo_root):
		_gizmo_root.visible = false
	set_move_gizmo_hover(-1)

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
			int(active.get("y_max", 0)),
			bool(active.get("full_height", false))
		)
	elif kind == "sphere":
		block_pos_1_visible = false
		block_pos_2_visible = false
		block_area_visible = false
		_show_sphere(
			active.get("center", Vector3i.ZERO),
			float(active.get("radius", 0.0))
		)
	elif kind == "blocks":
		block_pos_1_visible = false
		block_pos_2_visible = false
		_clear_polygon()
		_show_bounds(
			active.get("min", Vector3i.ZERO),
			active.get("max", Vector3i.ZERO)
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
## Для лассо (full_height) рисует «драпировку» по точкам рельефа без призмы.
func _show_polygon(points: Array, y_min: int, y_max: int, full_height: bool = false) -> void:
	_clear_polygon()
	if points.size() < 2:
		return

	if full_height:
		var count_lasso: int = points.size()
		for i: int in count_lasso:
			var a: Vector3i = points[i]
			var b: Vector3i = points[(i + 1) % count_lasso]
			_add_polygon_edge(
				Vector3(a.x + POLY_CENTER_SHIFT, a.y + POLY_CENTER_SHIFT, a.z + POLY_CENTER_SHIFT),
				Vector3(b.x + POLY_CENTER_SHIFT, b.y + POLY_CENTER_SHIFT, b.z + POLY_CENTER_SHIFT)
			)
		_add_draped_fill(points)
		block_poly_visible = true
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

## Полупрозрачная заливка лассо, повторяющая высоту точек (драпировка).
func _add_draped_fill(points: Array) -> void:
	var contour: PackedVector2Array = PackedVector2Array()
	for point: Vector3i in points:
		contour.append(Vector2(point.x + POLY_CENTER_SHIFT, point.z + POLY_CENTER_SHIFT))
	var indices: PackedInt32Array = Geometry2D.triangulate_polygon(contour)
	if indices.is_empty():
		return

	var vertices: PackedVector3Array = PackedVector3Array()
	for point: Vector3i in points:
		vertices.append(Vector3(
			point.x + POLY_CENTER_SHIFT,
			point.y + POLY_CENTER_SHIFT,
			point.z + POLY_CENTER_SHIFT
		))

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

## Показывает выделение-сферу тремя окружностями (XY, XZ, YZ).
func _show_sphere(center: Vector3i, radius: float) -> void:
	_clear_polygon()
	if radius <= 0.0:
		return

	var center_pos: Vector3 = Vector3(center) + Vector3(POLY_CENTER_SHIFT, POLY_CENTER_SHIFT, POLY_CENTER_SHIFT)
	var segments: int = 48
	for axis: int in 3:
		for i: int in segments:
			var angle_a: float = TAU * float(i) / float(segments)
			var angle_b: float = TAU * float(i + 1) / float(segments)
			_add_polygon_edge(
				_sphere_point(center_pos, radius, axis, angle_a),
				_sphere_point(center_pos, radius, axis, angle_b)
			)
	block_poly_visible = true

## Точка на окружности сферы для одной из трёх плоскостей.
func _sphere_point(center: Vector3, radius: float, axis: int, angle: float) -> Vector3:
	var a: float = cos(angle) * radius
	var b: float = sin(angle) * radius
	match axis:
		0:
			return center + Vector3(a, b, 0.0)
		1:
			return center + Vector3(a, 0.0, b)
		_:
			return center + Vector3(0.0, a, b)

## Показывает рамку вокруг выделения по набору клеток (magic select).
func _show_bounds(min_pos: Vector3i, max_pos: Vector3i) -> void:
	if not is_instance_valid(block_area_overlay):
		return
	var size: Vector3i = Vector3i(
		maxi(max_pos.x - min_pos.x + 1, 1),
		maxi(max_pos.y - min_pos.y + 1, 1),
		maxi(max_pos.z - min_pos.z + 1, 1)
	)
	block_area_overlay.scale = Vector3(
		float(size.x) * BLOCK_SIZE + 0.1,
		float(size.y) * BLOCK_SIZE + 0.1,
		float(size.z) * BLOCK_SIZE + 0.1
	)
	block_area_overlay.global_position = Vector3(min_pos) + Vector3(size) * 0.5 * BLOCK_SIZE
	block_area_visible = true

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
