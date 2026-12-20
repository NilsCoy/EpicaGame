class_name LassoSelectTool
extends ToolPanel
## Панель выделения лассо: контур рисуется свободно при зажатой ЛКМ.
## Сами точки хранит world_edit_ui.gd, панель только открывает инструмент.

@onready var content: DropdownContent = $DropdownContent

func get_tool() -> Dictionary:
	return {'tool_type': tool_type}
