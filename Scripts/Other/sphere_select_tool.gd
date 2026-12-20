class_name SphereSelectTool
extends ToolPanel
## Панель выделения сферой: ЛКМ задаёт центр, ПКМ — точку на радиусе.
## Само выделение хранит WorldEdit (тип "sphere").

@onready var content: DropdownContent = $DropdownContent

func get_tool() -> Dictionary:
	return {'tool_type': tool_type}
