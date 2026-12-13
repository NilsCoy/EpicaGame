extends ToolPanel
## Панель кисти (аналог Brush из Axiom): перекраска существующих блоков
## сферой при зажатой ПКМ. Воздух не застраивается; фильтр и шумовая палитра
## применяются в WorldEdit так же, как для остальных инструментов.

@onready var content: DropdownContent = $DropdownContent
@onready var radius: LableEdit = $DropdownContent/Radius

func get_tool() -> Dictionary:
	return {
		'tool_type': tool_type,
		'radius': int(radius.value),
	}
