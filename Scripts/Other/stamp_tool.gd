extends ToolPanel
## Штамп схем (аналог Stamp из Axiom): автоматическая расстановка нескольких
## схем в круге с настраиваемым расстоянием, случайным поворотом и привязкой
## к земле. Сами схемы выбираются в браузере.

@onready var content: DropdownContent = $DropdownContent
@onready var radius: LableEdit = $DropdownContent/Radius
@onready var spacing: LableEdit = $DropdownContent/Spacing
@onready var density: LableEdit = $DropdownContent/Density
@onready var random_yaw: LableEdit = $DropdownContent/RandomYaw
@onready var random_flip: LableEdit = $DropdownContent/RandomFlip
@onready var random_offset: LableEdit = $DropdownContent/RandomOffset
@onready var snap_to_ground: LableEdit = $DropdownContent/SnapToGround
@onready var keep_existing: LableEdit = $DropdownContent/KeepExisting

func get_tool() -> Dictionary:
	return {
		'tool_type': tool_type,
		'radius': int(radius.value),
		'spacing': int(spacing.value),
		'density': int(density.value),
		'random_yaw': random_yaw.check_box.button_pressed,
		'random_flip': random_flip.check_box.button_pressed,
		'random_offset': random_offset.check_box.button_pressed,
		'snap_to_ground': snap_to_ground.check_box.button_pressed,
		'keep_existing': keep_existing.check_box.button_pressed,
	}
