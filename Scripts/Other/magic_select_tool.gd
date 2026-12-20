class_name MagicSelectTool
extends ToolPanel
## Панель magic select: связное выделение блоков того же типа.
## Сравнение block/solid/any, лимит клеток и радиус поиска.

@onready var content: DropdownContent = $DropdownContent
@onready var compare: LableEdit = $DropdownContent/Compare
@onready var limit: LableEdit = $DropdownContent/Limit
@onready var search_range: LableEdit = $DropdownContent/SearchRange
@onready var surface_only: LableEdit = $DropdownContent/SurfaceOnly

func get_tool() -> Dictionary:
	return {
		'tool_type': tool_type,
		'compare': str(compare.value).strip_edges().to_lower(),
		'limit': int(limit.value),
		'range': int(search_range.value),
		'surface_only': surface_only.check_box.button_pressed,
	}
