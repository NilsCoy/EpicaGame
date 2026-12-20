class_name RockTool
extends ToolPanel
## Панель скального инструмента (аналог Rock из Axiom).
## Высота поверхности задаётся шумом, затем сглаживается.

@onready var content: DropdownContent = $DropdownContent
@onready var radius: LableEdit = $DropdownContent/Radius
@onready var amplitude: LableEdit = $DropdownContent/Amplitude
@onready var noise_scale: LableEdit = $DropdownContent/NoiseScale
@onready var smoothing: LableEdit = $DropdownContent/Smoothing
@onready var seed: LableEdit = $DropdownContent/Seed

func get_tool() -> Dictionary:
	return {
		'tool_type': tool_type,
		'radius': int(radius.value),
		'amplitude': int(amplitude.value),
		'scale': float(noise_scale.value),
		'smoothing': int(smoothing.value),
		'seed': int(seed.value),
	}
