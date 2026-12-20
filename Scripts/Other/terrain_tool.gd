class_name TerrainTool
extends ToolPanel
## Панель генерации ландшафта по шуму (аналог Landscape из Axiom).
## Область — куб: размер по XZ, высота по Y.

@onready var content: DropdownContent = $DropdownContent
@onready var terrain_size: LableEdit = $DropdownContent/TerrainSize
@onready var height: LableEdit = $DropdownContent/Height
@onready var noise_scale: LableEdit = $DropdownContent/NoiseScale
@onready var octaves: LableEdit = $DropdownContent/Octaves
@onready var seed: LableEdit = $DropdownContent/Seed
@onready var only_air: LableEdit = $DropdownContent/OnlyAir

func get_tool() -> Dictionary:
	return {
		'tool_type': tool_type,
		'radius': int(terrain_size.value),
		'height': int(height.value),
		'scale': float(noise_scale.value),
		'octaves': int(octaves.value),
		'seed': int(seed.value),
		'only_air': only_air.check_box.button_pressed,
	}
