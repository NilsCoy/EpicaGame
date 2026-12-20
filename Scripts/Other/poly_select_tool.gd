class_name PolySelectTool
extends ToolPanel
## Инструмент выделения полигона.
## Точки задаются кликами по блокам; контур проецируется на XZ,
## а по Y выделение занимает диапазон от минимальной до максимальной точки.

signal points_changed(points: Array)

const LABEL_EDIT_SCENE: PackedScene = preload("res://Scenes/UI/label_edit.tscn")

@onready var content: DropdownContent = $DropdownContent
@onready var points_container: VBoxContainer = $DropdownContent/PointsContainer

## Точки полигона в мировых координатах блоков.
var _points: Array[Vector3i] = []
## Защита от повторного сигнала при синхронизации извне.
var _updating: bool = false

func get_tool() -> Dictionary:
	return {
		'tool_type': tool_type,
		'points': _points.duplicate()
	}

## Возвращает копию точек полигона.
func get_points() -> Array[Vector3i]:
	return _points.duplicate()

## Есть ли уже хотя бы одна точка.
func has_points() -> bool:
	return not _points.is_empty()

## Добавляет точку и перестраивает список.
func add_point(point: Vector3i) -> void:
	if not _points.is_empty() and _points[_points.size() - 1] == point:
		return
	_points.append(point)
	_rebuild_rows()
	if not _updating:
		points_changed.emit(_points.duplicate())

## Заменяет все точки (например, после /we expand).
func set_points(points: Array) -> void:
	_updating = true
	_points.clear()
	for point: Variant in points:
		if point is Vector3i:
			_points.append(point)
		elif point is Vector3:
			_points.append(Vector3i(point))
	_rebuild_rows()
	_updating = false

## Полностью очищает точки.
func clear_points() -> void:
	_updating = true
	_points.clear()
	_rebuild_rows()
	_updating = false
	points_changed.emit([])

## Пересоздаёт строки ввода для каждой точки.
func _rebuild_rows() -> void:
	for child: Node in points_container.get_children():
		points_container.remove_child(child)
		child.queue_free()

	for i: int in _points.size():
		var point: Vector3i = _points[i]
		var row: HBoxContainer = HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(_make_field("X", point.x, i, 0))
		row.add_child(_make_field("Y", point.y, i, 1))
		row.add_child(_make_field("Z", point.z, i, 2))

		var delete_button: Button = Button.new()
		delete_button.text = "X"
		delete_button.focus_mode = Control.FOCUS_NONE
		delete_button.pressed.connect(_on_delete_point.bind(i))
		row.add_child(delete_button)

		points_container.add_child(row)

## Создаёт поле ввода одной координаты точки.
func _make_field(title: String, value: int, index: int, axis: int) -> LableEdit:
	var field: LableEdit = LABEL_EDIT_SCENE.instantiate()
	field.text = title
	field.input_type = "int"
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.value = str(value)
	field.value_changed.connect(_on_field_changed.bind(index, axis))
	return field

func _on_field_changed(value: Variant, index: int, axis: int) -> void:
	if index < 0 or index >= _points.size():
		return
	var point: Vector3i = _points[index]
	match axis:
		0: point.x = int(value)
		1: point.y = int(value)
		2: point.z = int(value)
	_points[index] = point
	if not _updating:
		points_changed.emit(_points.duplicate())

func _on_delete_point(index: int) -> void:
	if index < 0 or index >= _points.size():
		return
	_points.remove_at(index)
	_rebuild_rows()
	if not _updating:
		points_changed.emit(_points.duplicate())
