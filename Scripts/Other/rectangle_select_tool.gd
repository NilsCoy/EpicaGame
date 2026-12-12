class_name RectangleSelectTool
extends ToolPanel
## Инструмент выделения куба: две противоположные точки.

@onready var content: DropdownContent = $DropdownContent

@onready var block_x1: LableEdit = $DropdownContent/BlockPos1/BlockX
@onready var block_y1: LableEdit = $DropdownContent/BlockPos1/BlockY
@onready var block_z1: LableEdit = $DropdownContent/BlockPos1/BlockZ

@onready var block_x2: LableEdit = $DropdownContent/BlockPos2/BlockX
@onready var block_y2: LableEdit = $DropdownContent/BlockPos2/BlockY
@onready var block_z2: LableEdit = $DropdownContent/BlockPos2/BlockZ

func get_tool() -> Dictionary:
	var tool_data: Dictionary = {}

	tool_data['tool_type'] = tool_type

	tool_data['block_x1'] = int(block_x1.value)
	tool_data['block_y1'] = int(block_y1.value)
	tool_data['block_z1'] = int(block_z1.value)

	tool_data['block_x2'] = int(block_x2.value)
	tool_data['block_y2'] = int(block_y2.value)
	tool_data['block_z2'] = int(block_z2.value)

	return tool_data

## Возвращает текущие точки полей [точка_1, точка_2].
func get_points() -> Array:
	return [
		Vector3i(int(block_x1.value), int(block_y1.value), int(block_z1.value)),
		Vector3i(int(block_x2.value), int(block_y2.value), int(block_z2.value))
	]

## Заполняет поля первой точки.
func set_point_1(point: Vector3i) -> void:
	block_x1.value = str(point.x)
	block_y1.value = str(point.y)
	block_z1.value = str(point.z)

## Заполняет поля второй точки.
func set_point_2(point: Vector3i) -> void:
	block_x2.value = str(point.x)
	block_y2.value = str(point.y)
	block_z2.value = str(point.z)

## Очищает оба поля.
func clear_points() -> void:
	block_x1.value = ""
	block_y1.value = ""
	block_z1.value = ""
	block_x2.value = ""
	block_y2.value = ""
	block_z2.value = ""
