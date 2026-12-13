class_name GradientTool
extends ToolPanel
## Панель градиента (аналог Gradient Painter из Axiom).
## Список блоков через запятую, тип plane/sphere и интерполяция.

@onready var content: DropdownContent = $DropdownContent
@onready var blocks: LableEdit = $DropdownContent/Blocks
@onready var mode: LableEdit = $DropdownContent/Mode
@onready var interpolation: LableEdit = $DropdownContent/Interpolation

func get_tool() -> Dictionary:
	return {
		'tool_type': tool_type,
		'blocks': str(blocks.value).strip_edges(),
		'mode': str(mode.value).strip_edges().to_lower(),
		'interpolation': str(interpolation.value).strip_edges().to_lower(),
	}
