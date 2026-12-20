extends Control
## Миниатюра схемы для браузера: изометрическая проекция блоков.
## Цвета берутся из средних цветов текстур BlockRegistry.

var _blocks: Array[Vector3i] = []
var _block_ids: Array[String] = []
var _size: Vector3i = Vector3i.ONE
var _pivot: Vector3i = Vector3i.ZERO
var _show_pivot: bool = false

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## Загружает данные схемы: {"size": [x,y,z], "blocks": [{"p":[x,y,z],"id":...}]}.
func set_preview(item: Dictionary) -> void:
	_blocks.clear()
	_block_ids.clear()
	var size_value: Variant = item.get("size", [1, 1, 1])
	_size = Vector3i.ONE
	if size_value is Array and (size_value as Array).size() >= 3:
		var size_array: Array = size_value
		_size = Vector3i(int(size_array[0]), int(size_array[1]), int(size_array[2]))
	var blocks_value: Variant = item.get("blocks", [])
	if blocks_value is Array:
		var blocks: Array = blocks_value
		for block_value: Variant in blocks:
			if not (block_value is Dictionary):
				continue
			var block: Dictionary = block_value
			var position_value: Variant = block.get("p", [])
			if not (position_value is Array):
				continue
			var position: Array = position_value
			if position.size() < 3:
				continue
			_blocks.append(Vector3i(int(position[0]), int(position[1]), int(position[2])))
			_block_ids.append(str(block.get("id", "")))
	_blocks.sort_custom(_block_sort)
	_pivot = Vector3i(int(_size.x / 2), 0, int(_size.z / 2))
	_show_pivot = false
	queue_redraw()

## Показывает/скрывает маркер точки привязки.
func set_pivot(pivot: Vector3i) -> void:
	_pivot = pivot
	_show_pivot = true
	queue_redraw()

func set_pivot_visible(visible_value: bool) -> void:
	_show_pivot = visible_value
	queue_redraw()

## Порядок отрисовки: дальние кубы (меньшая сумма координат) — раньше.
func _block_sort(a: Vector3i, b: Vector3i) -> bool:
	return (a.x + a.y + a.z) < (b.x + b.y + b.z)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.08, 0.10, 1.0))
	var font: Font = ThemeDB.fallback_font
	if _blocks.is_empty():
		draw_string(
			font,
			Vector2(0.0, size.y * 0.5),
			"Нет блоков",
			HORIZONTAL_ALIGNMENT_CENTER,
			size.x,
			16,
			Color(0.65, 0.65, 0.65, 1.0)
		)
		return

	# Экранные границы изометрии для подгонки масштаба.
	var px_min: float = 1.0e20
	var px_max: float = -1.0e20
	var py_min: float = 1.0e20
	var py_max: float = -1.0e20
	for block: Vector3i in _blocks:
		var px: float = float(block.x - block.z)
		var py: float = float(block.x + block.z) * 0.5 - float(block.y + 1)
		px_min = minf(px_min, px - 0.866)
		px_max = maxf(px_max, px + 0.866)
		py_min = minf(py_min, py)
		py_max = maxf(py_max, py + 2.0)
	var padding: float = 8.0
	var span_x: float = maxf(px_max - px_min, 0.001)
	var span_y: float = maxf(py_max - py_min, 0.001)
	var scale_x: float = maxf(size.x - padding * 2.0, 1.0) / span_x
	var scale_y: float = maxf(size.y - padding * 2.0, 1.0) / span_y
	var block_scale: float = minf(scale_x, scale_y)
	var offset_x: float = (size.x - span_x * block_scale) * 0.5 - px_min * block_scale
	var offset_y: float = (size.y - span_y * block_scale) * 0.5 - py_min * block_scale
	var half_width: float = 0.866 * block_scale
	var half_height: float = 0.5 * block_scale
	var edge: float = block_scale

	var color_cache: Dictionary = {}
	for index: int in range(_blocks.size()):
		var block: Vector3i = _blocks[index]
		var block_id: String = _block_ids[index]
		var top_color: Color = Color(0.55, 0.55, 0.58, 1.0)
		var side_color: Color = top_color
		if color_cache.has(block_id):
			var cached: Variant = color_cache[block_id]
			if cached is Array:
				var cached_colors: Array = cached
				top_color = cached_colors[0]
				side_color = cached_colors[1]
		else:
			top_color = WorldEdit.get_block_preview_color(block_id, "top")
			side_color = WorldEdit.get_block_preview_color(block_id, "side")
			color_cache[block_id] = [top_color, side_color]

		var center_x: float = (
			float(block.x - block.z) * block_scale + offset_x
		)
		var center_y: float = (
			(float(block.x + block.z) * 0.5 - float(block.y + 1)) * block_scale + offset_y
		)
		var left_color: Color = side_color.darkened(0.30)
		var right_color: Color = side_color.darkened(0.12)
		var top_points: PackedVector2Array = PackedVector2Array([
			Vector2(center_x, center_y),
			Vector2(center_x + half_width, center_y + half_height),
			Vector2(center_x, center_y + half_height * 2.0),
			Vector2(center_x - half_width, center_y + half_height),
		])
		draw_colored_polygon(top_points, top_color.lightened(0.06))
		var left_points: PackedVector2Array = PackedVector2Array([
			Vector2(center_x - half_width, center_y + half_height),
			Vector2(center_x, center_y + half_height * 2.0),
			Vector2(center_x, center_y + half_height * 2.0 + edge),
			Vector2(center_x - half_width, center_y + half_height + edge),
		])
		draw_colored_polygon(left_points, left_color)
		var right_points: PackedVector2Array = PackedVector2Array([
			Vector2(center_x, center_y + half_height * 2.0),
			Vector2(center_x + half_width, center_y + half_height),
			Vector2(center_x + half_width, center_y + half_height + edge),
			Vector2(center_x, center_y + half_height * 2.0 + edge),
		])
		draw_colored_polygon(right_points, right_color)

	if _show_pivot:
		var pivot_x: float = (
			float(_pivot.x - _pivot.z) * block_scale + offset_x
		)
		var pivot_y: float = (
			(float(_pivot.x + _pivot.z) * 0.5 - float(_pivot.y + 1)) * block_scale + offset_y
		)
		var pivot_pos: Vector2 = Vector2(pivot_x, pivot_y)
		draw_circle(pivot_pos, 5.0, Color(1.0, 0.25, 0.25, 1.0))
		draw_arc(
			pivot_pos, 9.0, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.85), 1.5
		)
