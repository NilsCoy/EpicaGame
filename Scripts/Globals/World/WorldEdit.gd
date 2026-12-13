extends Node
## Глобальный world-edit менеджер.
## Принимает RPC и считает фигуры в отдельных потоках (только данные, без нод).
## В главном потоке применяет готовые операции к чанкам и отправляет изменённые чанки на перестроение в ChunkLoader.
##
## Чанки лежат НЕ рядом с этим узлом, а в отдельном контейнере
## (по умолчанию "../Map/Chunks"). Путь можно задать явно через chunks_container.
##
## Требования к чанку:
##   - CHUNK_SIZE, blocks, generate_blocks(), rebuild(), _rebuild();
##   - чанк.tscn лежит по пути CHUNK_SCENE_PATH;
##   - загрузчик чанков (сосед контейнера) имеет метод rebuild_chunks(chunks: Array).

const CHUNK_SIZE: int = 16
const CHUNK_SCENE_PATH: String = "res://Scenes/MapSystem/chunk.tscn"
const DEFAULT_CHUNKS_PATH: String = "../Map/Chunks"  # относительно WorldEdit, если он в Main
const MAX_BLOCKS: int = 2_000_000                     # предохранитель от гигантских операций
const MAX_COORD: int = 1_000_000                      # защита от переполнения при округлении
const MAX_BRUSH_RADIUS: int = 64                      # предел радиуса кистей sculpt/rock
const MAX_SCULPT_RADIUS: int = 32                     # предел радиуса сварки-скульпта
const MAX_SCULPT_DEPTH: int = 32                      # предел высоты сварки-скульпта
const MAX_GRADIENT_BLOCKS: int = 500_000              # предел объёма градиента
## История отмен: сколько шагов хранить и сколько блоков максимум на шаг.
const MAX_HISTORY_STEPS: int = 50
const MAX_HISTORY_BLOCKS: int = 500_000
## Предел числа блоков, переносимых инструментом «двигать выделение».
const MAX_MOVE_BLOCKS: int = 500_000
## Схемы: расширение и предел числа блоков в схеме.
const SCHEM_EXTENSION: String = ".json"
const MAX_SCHEM_BLOCKS: int = 500_000
## Штамп схем (автоматическая расстановка): пределы радиуса, числа схем
## в наборе, числа точек и суммарного объёма записи.
const MAX_STAMP_RADIUS: int = 64
const MAX_STAMP_SCHEMS: int = 32
const MAX_STAMP_SITES: int = 512
const MAX_STAMP_BLOCKS: int = 500_000
## На сколько блоков вниз искать землю под точкой штампа.
const STAMP_SCAN_DEPTH: int = 128
## Высота светового столбика-маркера точки штампа.
const STAMP_MARKER_HEIGHT: float = 2.4
## Имя метода загрузчика чанков, который ставит меши в пул потоков.
const REBUILD_METHOD: String = "rebuild_chunks"

## Сигнал: активное выделение изменилось (создано, расширено, очищено).
signal selection_changed
## Сигнал: сообщение для интерфейса WorldEdit (сохранение/загрузка схем и т.п.).
signal status_message(text: String)
## Сигнал: сервер прислал список схем для браузера (имя, размер, превью).
signal schematic_library_received(items: Array)
## Сигнал: набор точек штампа изменился (добавлены, расставлены или очищены).
signal stamp_points_updated(points: Array)

var block_1: Vector3i
var block_2: Vector3i

var overlay: Node

## История изменений (только на сервере): массивы снимков обратных операций.
## Стек отмены и стек повтора. Ctrl+Z / Ctrl+Y вызывают undo()/redo().
var _undo_stack: Array = []
var _redo_stack: Array = []

## Активное выделение блоков. Пустое ({"type": "none"}) — ограничения нет.
## rect:   {"type", "min": Vector3i, "max": Vector3i}
## poly:   {"type", "points": Array[Vector3i], "y_min": int, "y_max": int}
## sphere: {"type", "center": Vector3i, "radius": float}
## blocks: {"type", "cells": {Vector3i: true}, "min": Vector3i, "max": Vector3i}
var selection: Dictionary = {"type": "none"}

## Фильтр операций (аналог Tool Masks из Axiom). Проверяется для каждой
## записываемой клетки и работает для всех инструментов, включая
## операции внутри выделения.
##   enabled      — включён ли фильтр
##   self         — id блока, который должен быть в целевой клетке ("" = любой)
##   above        — id блока сверху ("" = любой)
##   below        — id блока снизу ("" = любой)
##   neighbor     — id, который должен встречаться у любого из 6 соседей
##   surface_only — писать только в блоки, у которых есть воздушный сосед
var edit_filter: Dictionary = {
	"enabled": false,
	"self": "",
	"above": "",
	"below": "",
	"neighbor": "",
	"surface_only": false,
}

## Шумовая палитра: несколько блоков с весами, выбираемых по 3D-шуму.
## blocks: Array словарей {"id": String, "weight": float}
var noise_palette: Dictionary = {
	"enabled": false,
	"blocks": [],
	"scale": 8.0,
	"seed": 0,
	"octaves": 3,
}

## Шесть ортогональных соседей — используется фильтрами и magic select.
var _neighbor_dirs: Array[Vector3i] = [
	Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT,
	Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK,
]

## Контейнер, в котором лежат чанки (узел Chunks). Если не задан — ищется по пути.
@export var chunks_container: Node = null

## Потоки, которые сейчас считают фигуры (только главный поток).
var _compute_threads: Array[Thread] = []
## Кеш средних цветов текстур блоков для миниатюр схем.
var _preview_color_cache: Dictionary = {}
## Точки штампа, ожидающие подтверждения: id игрока -> Array[Vector3i].
var _stamp_pending: Dictionary = {}
## Точки штампа, показанные на этом клиенте (для счётчика и маркеров).
var _stamp_points: Array = []
## Маркеры точек штампа в мире (только на клиенте/хосте, не на выделенном сервере).
var _stamp_marker_root: Node3D
var _stamp_multimesh_instance: MultiMeshInstance3D
var _stamp_marker_mesh: BoxMesh

func _ready() -> void:
	if not(OS.has_feature("dedicated_server")):
		overlay = load("res://Scenes/Utilites/block_overlay.tscn").instantiate()
		add_child(overlay)
		_create_stamp_markers()
	multiplayer.peer_disconnected.connect(_on_multiplayer_peer_disconnected)

## Игрок отключился: его неподтверждённые точки штампа больше не нужны.
func _on_multiplayer_peer_disconnected(id: int) -> void:
	_stamp_pending.erase(id)

## Дожидается потоков расчёта перед выходом из дерева.
func _exit_tree() -> void:
	for thread: Thread in _compute_threads:
		thread.wait_to_finish()
	_compute_threads.clear()

# ============================================================
#  ВЫДЕЛЕНИЕ ОБЛАСТИ
# ============================================================

## Есть ли сейчас активное выделение.
func has_selection() -> bool:
	return str(selection.get("type", "none")) != "none"

## Снимок выделения для передачи вместе с RPC. Сервер фильтрует операции
## по этому снимку, поэтому выделение работает и на клиенте, и на сервере.
func get_selection_snapshot() -> Dictionary:
	return selection.duplicate(true)

## Полный снимок настроек редактирования для RPC:
## выделение + фильтр + шумовая палитра.
func get_edit_snapshot() -> Dictionary:
	return {
		"selection": selection.duplicate(true),
		"filter": edit_filter.duplicate(true),
		"palette": noise_palette.duplicate(true),
	}

## Полностью снимает выделение.
func clear_selection() -> void:
	if not has_selection():
		return
	selection = {"type": "none"}
	selection_changed.emit()

## Выделение куба по двум противоположным углам (мировые координаты блоков).
func set_rect_selection(point_a: Vector3i, point_b: Vector3i) -> void:
	selection = {
		"type": "rect",
		"min": Vector3i(
			mini(point_a.x, point_b.x),
			mini(point_a.y, point_b.y),
			mini(point_a.z, point_b.z)
		),
		"max": Vector3i(
			maxi(point_a.x, point_b.x),
			maxi(point_a.y, point_b.y),
			maxi(point_a.z, point_b.z)
		)
	}
	selection_changed.emit()

## Выделение полигона. Точки задают контур в плоскости XZ, вертикальный диапазон
## вычисляется по их Y. Если полигон уже был активен, вертикальный диапазон
## сохраняется (его меняет /we expand up/down).
## full_height — выделение по всей высоте (лассо): Y не ограничивается,
## поэтому кисти не обрезаются сверху/снизу.
func set_polygon_selection(points: Array, full_height: bool = false) -> void:
	var poly: Array = []
	for point: Variant in points:
		if point is Vector3i:
			poly.append(point)
		elif point is Vector3:
			poly.append(Vector3i(point))
	if poly.size() < 3:
		clear_selection()
		return

	var y_min: int
	var y_max: int
	var was_full_height: bool = (
		has_selection() and
		str(selection.get("type", "")) == "poly" and
		bool(selection.get("full_height", false))
	)
	if has_selection() and str(selection.get("type", "")) == "poly" and was_full_height == full_height:
		# Сохраняем уже расширенный вертикальный диапазон.
		y_min = int(selection.get("y_min", 0))
		y_max = int(selection.get("y_max", 0))
	else:
		var lowest: int = 1_000_000_000
		var highest: int = -1_000_000_000
		for point: Vector3i in poly:
			lowest = mini(lowest, point.y)
			highest = maxi(highest, point.y)
		y_min = lowest
		y_max = highest

	selection = {
		"type": "poly",
		"points": poly,
		"y_min": mini(y_min, y_max),
		"y_max": maxi(y_min, y_max),
		"full_height": full_height,
		"lasso": full_height,
	}
	selection_changed.emit()

## Выделение-сфера (аналог sphere select). Радиус задаётся в блоках.
func set_sphere_selection(center: Vector3i, radius: float) -> void:
	if radius <= 0.0:
		clear_selection()
		return
	selection = {
		"type": "sphere",
		"center": center,
		"radius": radius,
	}
	selection_changed.emit()

## Выделение по набору клеток (результат magic select).
## cells — Dictionary вида {Vector3i: true}.
func set_blocks_selection(cells: Dictionary) -> void:
	if cells.is_empty():
		clear_selection()
		return

	var min_pos: Vector3i = Vector3i(MAX_COORD, MAX_COORD, MAX_COORD)
	var max_pos: Vector3i = Vector3i(-MAX_COORD, -MAX_COORD, -MAX_COORD)
	for cell: Variant in cells.keys():
		var pos: Vector3i = Vector3i(cell)
		min_pos.x = mini(min_pos.x, pos.x)
		min_pos.y = mini(min_pos.y, pos.y)
		min_pos.z = mini(min_pos.z, pos.z)
		max_pos.x = maxi(max_pos.x, pos.x)
		max_pos.y = maxi(max_pos.y, pos.y)
		max_pos.z = maxi(max_pos.z, pos.z)

	selection = {
		"type": "blocks",
		"cells": cells.duplicate(),
		"min": min_pos,
		"max": max_pos,
	}
	selection_changed.emit()

## Возвращает клетки активного выделения-набора (пустой словарь, если тип другой).
func get_blocks_selection() -> Dictionary:
	if str(selection.get("type", "")) != "blocks":
		return {}
	return (selection.get("cells", {}) as Dictionary).duplicate()

## Возвращает точки активного полигона (пустой массив, если выделен не полигон).
func get_polygon_points() -> Array:
	if str(selection.get("type", "")) != "poly":
		return []
	return (selection.get("points", []) as Array).duplicate()

## Возвращает углы активного куба [min, max] или пустой массив.
func get_rect_points() -> Array:
	if str(selection.get("type", "")) != "rect":
		return []
	return [selection.get("min", Vector3i.ZERO), selection.get("max", Vector3i.ZERO)]

## Проверяет, попадает ли блок в переданное (или текущее) выделение.
## Пустое выделение не ограничивает запись.
func is_pos_in_selection(pos: Vector3i, sel: Dictionary = {}) -> bool:
	var active: Dictionary = selection if sel.is_empty() else sel
	var kind: String = str(active.get("type", "none"))
	if kind == "rect":
		var min_pos: Vector3i = active.get("min", Vector3i.ZERO)
		var max_pos: Vector3i = active.get("max", Vector3i.ZERO)
		return (
			pos.x >= min_pos.x and pos.x <= max_pos.x and
			pos.y >= min_pos.y and pos.y <= max_pos.y and
			pos.z >= min_pos.z and pos.z <= max_pos.z
		)
	if kind == "poly":
		if not bool(active.get("full_height", false)):
			var y_min: int = int(active.get("y_min", 0))
			var y_max: int = int(active.get("y_max", 0))
			if pos.y < mini(y_min, y_max) or pos.y > maxi(y_min, y_max):
				return false
		# Контур рисуется через центры блоков (+0.5), поэтому и клетку
		# проверяем по её центру — граница выделения совпадает с оверлеем.
		return _is_point_in_polygon(Vector2(float(pos.x) + 0.5, float(pos.z) + 0.5), active.get("points", []))
	if kind == "sphere":
		var center: Vector3i = active.get("center", Vector3i.ZERO)
		var radius: float = float(active.get("radius", 0.0))
		var offset: Vector3 = Vector3(pos) - Vector3(center)
		return offset.length_squared() <= radius * radius
	if kind == "blocks":
		var cells: Dictionary = active.get("cells", {})
		return cells.has(pos)
	return true

## Расширяет активное выделение на amount блоков в заданном направлении.
## direction_name: up/down/right/left/forward/backward (или пусто — взгляд камеры).
## Возвращает true, если выделение было изменено.
func expand_selection(amount: int, direction_name: String = "") -> bool:
	if not has_selection() or amount == 0:
		return false
	var direction: Vector3i = _resolve_direction(direction_name)
	if direction == Vector3i.ZERO:
		return false
	var kind: String = str(selection.get("type", "none"))
	if kind == "rect":
		var min_pos: Vector3i = selection.get("min", Vector3i.ZERO)
		var max_pos: Vector3i = selection.get("max", Vector3i.ZERO)
		if direction.x > 0:
			max_pos.x += amount
		elif direction.x < 0:
			min_pos.x -= amount
		if direction.y > 0:
			max_pos.y += amount
		elif direction.y < 0:
			min_pos.y -= amount
		if direction.z > 0:
			max_pos.z += amount
		elif direction.z < 0:
			min_pos.z -= amount
		# Не даём выделению «вывернуться» при отрицательном amount.
		if min_pos.x > max_pos.x:
			max_pos.x = min_pos.x
		if min_pos.y > max_pos.y:
			max_pos.y = min_pos.y
		if min_pos.z > max_pos.z:
			max_pos.z = min_pos.z
		selection["min"] = min_pos
		selection["max"] = max_pos
		selection_changed.emit()
		return true
	if kind == "poly":
		var points: Array = get_polygon_points()
		if points.size() < 3:
			return false
		var y_min: int = int(selection.get("y_min", 0))
		var y_max: int = int(selection.get("y_max", 0))
		if direction.y != 0:
			if bool(selection.get("full_height", false)):
				# Лассо было по всей высоте: вертикальное расширение
				# превращает его в обычный конечный призм.
				selection["full_height"] = false
			if direction.y > 0:
				y_max += amount
			else:
				y_min -= amount
			if y_min > y_max:
				var t: int = y_min
				y_min = y_max
				y_max = t
			selection["y_min"] = y_min
			selection["y_max"] = y_max
			selection_changed.emit()
			return true
		# Горизонтальное расширение: двигаем вершины на дальней стороне полигона.
		var axis: Vector2 = Vector2(float(direction.x), float(direction.z))
		var max_projection: float = -INF
		for point: Vector3i in points:
			max_projection = maxf(max_projection, Vector2(point.x, point.z).dot(axis))
		var moved: bool = false
		for i: int in points.size():
			var point: Vector3i = points[i]
			var projection: float = Vector2(point.x, point.z).dot(axis)
			if absf(projection - max_projection) > 0.001:
				continue
			points[i] = Vector3i(
				point.x + direction.x * amount,
				point.y,
				point.z + direction.z * amount
			)
			moved = true
		if moved:
			selection["points"] = points
			selection_changed.emit()
		return moved
	if kind == "sphere":
		var radius: float = float(selection.get("radius", 0.0)) + float(amount)
		if radius <= 0.0:
			clear_selection()
			return true
		selection["radius"] = radius
		selection_changed.emit()
		return true
	if kind == "blocks":
		# Для выделения по клеткам расширение не поддерживается:
		# его форма задаётся алгоритмом magic select.
		return false
	return false

## Краткая информация о выделении для чата/консоли.
func get_selection_summary() -> String:
	var kind: String = str(selection.get("type", "none"))
	if kind == "rect":
		var min_pos: Vector3i = selection.get("min", Vector3i.ZERO)
		var max_pos: Vector3i = selection.get("max", Vector3i.ZERO)
		var volume: int = (
			(max_pos.x - min_pos.x + 1) *
			(max_pos.y - min_pos.y + 1) *
			(max_pos.z - min_pos.z + 1)
		)
		return "Выделение-куб: {mn} .. {mx} ({n} блоков)".format({
			"mn": str(min_pos), "mx": str(max_pos), "n": volume
		})
	if kind == "poly":
		var points: Array = get_polygon_points()
		if bool(selection.get("full_height", false)):
			return "Выделение-лассо: {n} точек, по всей высоте".format({
				"n": points.size()
			})
		return "Выделение-полигон: {n} точек, Y {y0} .. {y1}".format({
			"n": points.size(),
			"y0": int(selection.get("y_min", 0)),
			"y1": int(selection.get("y_max", 0))
		})
	if kind == "sphere":
		return "Выделение-сфера: {c}, радиус {r}".format({
			"c": str(selection.get("center", Vector3i.ZERO)),
			"r": snappedf(float(selection.get("radius", 0.0)), 0.01)
		})
	if kind == "blocks":
		var cells: Dictionary = selection.get("cells", {})
		var mn: Vector3i = selection.get("min", Vector3i.ZERO)
		var mx: Vector3i = selection.get("max", Vector3i.ZERO)
		return "Выделение по блокам: {n} шт. ({mn} .. {mx})".format({
			"n": cells.size(), "mn": str(mn), "mx": str(mx)
		})
	return "Выделение не задано"

## Границы выделения в мировых координатах блоков.
## Возвращает {"min": Vector3i, "max": Vector3i} или пустой словарь.
## Если передан sel — используется он (снимок для RPC), иначе текущее выделение.
func get_selection_bounds(sel: Dictionary = {}) -> Dictionary:
	var active: Dictionary = selection if sel.is_empty() else sel
	var kind: String = str(active.get("type", "none"))
	if kind == "rect":
		return {
			"min": active.get("min", Vector3i.ZERO),
			"max": active.get("max", Vector3i.ZERO),
		}
	if kind == "poly":
		var points: Array = active.get("points", [])
		if points.is_empty():
			return {}
		var min_pos: Vector3i = Vector3i(int(points[0].x), int(points[0].y), int(points[0].z))
		var max_pos: Vector3i = min_pos
		for point: Vector3i in points:
			min_pos.x = mini(min_pos.x, point.x)
			min_pos.z = mini(min_pos.z, point.z)
			max_pos.x = maxi(max_pos.x, point.x)
			max_pos.z = maxi(max_pos.z, point.z)
		if bool(active.get("full_height", false)):
			# Для лассо вертикальный диапазон не важен при записи, но границы
			# нужны градиенту: берём окно вокруг нарисованного контура.
			min_pos.y = mini(int(active.get("y_min", 0)), int(active.get("y_max", 0))) - 64
			max_pos.y = maxi(int(active.get("y_min", 0)), int(active.get("y_max", 0))) + 64
		else:
			var y_min: int = mini(int(active.get("y_min", 0)), int(active.get("y_max", 0)))
			var y_max: int = maxi(int(active.get("y_min", 0)), int(active.get("y_max", 0)))
			min_pos.y = y_min
			max_pos.y = y_max
		return {"min": min_pos, "max": max_pos}
	if kind == "sphere":
		var center: Vector3i = active.get("center", Vector3i.ZERO)
		var radius: int = int(ceil(float(active.get("radius", 0.0))))
		return {
			"min": center - Vector3i(radius, radius, radius),
			"max": center + Vector3i(radius, radius, radius),
		}
	if kind == "blocks":
		return {
			"min": active.get("min", Vector3i.ZERO),
			"max": active.get("max", Vector3i.ZERO),
		}
	return {}

## Преобразует имя направления в целочисленный вектор. Пустое имя — взгляд камеры.
func _resolve_direction(direction_name: String) -> Vector3i:
	var name: String = direction_name.strip_edges().to_lower()
	match name:
		"up": return Vector3i.UP
		"down": return Vector3i.DOWN
		"right": return _vector_to_cardinal(_get_camera_right())
		"left": return _vector_to_cardinal(-_get_camera_right())
		"forward", "front": return _vector_to_cardinal(_get_camera_forward())
		"backward", "back": return _vector_to_cardinal(-_get_camera_forward())
		"north": return Vector3i(0, 0, -1)
		"south": return Vector3i(0, 0, 1)
		"east": return Vector3i(1, 0, 0)
		"west": return Vector3i(-1, 0, 0)
		"":
			return _vector_to_cardinal(_get_camera_forward_full())
	return Vector3i.ZERO

## Приводит произвольный вектор к ближайшей из шести осей.
func _vector_to_cardinal(vector: Vector3) -> Vector3i:
	if vector.length_squared() < 0.0001:
		return Vector3i.ZERO
	var ax: float = absf(vector.x)
	var ay: float = absf(vector.y)
	var az: float = absf(vector.z)
	if ax >= ay and ax >= az:
		return Vector3i(1 if vector.x > 0.0 else -1, 0, 0)
	if ay >= az:
		return Vector3i(0, 1 if vector.y > 0.0 else -1, 0)
	return Vector3i(0, 0, 1 if vector.z > 0.0 else -1)

## Возвращает базис камеры локального игрока. Если камеры нет — мировой базис.
func _get_camera_basis() -> Basis:
	var player: Node3D = _get_local_player()
	if player != null:
		var camera: Node = player.get_node_or_null("Character/Camera")
		if camera is Node3D:
			return (camera as Node3D).global_transform.basis
	return Basis.IDENTITY

## Горизонтальное «вправо» камеры.
func _get_camera_right() -> Vector3:
	var right: Vector3 = _get_camera_basis().x
	right.y = 0.0
	return right.normalized()

## Горизонтальное «вперёд» камеры.
func _get_camera_forward() -> Vector3:
	var forward: Vector3 = -_get_camera_basis().z
	forward.y = 0.0
	return forward.normalized()

## Полное направление взгляда камеры (включая наклон).
func _get_camera_forward_full() -> Vector3:
	return (-_get_camera_basis().z).normalized()

## Ищет локального игрока (нода под управлением этого клиента).
func _get_local_player() -> Node3D:
	for player: Node in get_tree().get_nodes_in_group("Players"):
		if player is Node3D and player.is_multiplayer_authority():
			return player as Node3D
	return null

## Точка внутри полигона (проекция XZ). Границы считаются входящими.
func _is_point_in_polygon(point: Vector2, points: Array) -> bool:
	var count: int = points.size()
	if count < 3:
		return false
	var inside: bool = false
	var j: int = count - 1
	for i: int in count:
		var pi: Vector2 = Vector2(points[i].x, points[i].z)
		var pj: Vector2 = Vector2(points[j].x, points[j].z)
		if _is_point_on_segment(point, pi, pj):
			return true
		if ((pi.y > point.y) != (pj.y > point.y)):
			var cross_x: float = (pj.x - pi.x) * (point.y - pi.y) / (pj.y - pi.y) + pi.x
			if point.x < cross_x:
				inside = not inside
		j = i
	return inside

## Лежит ли точка на отрезке (с небольшим допуском).
func _is_point_on_segment(point: Vector2, a: Vector2, b: Vector2) -> bool:
	var ab: Vector2 = b - a
	var ap: Vector2 = point - a
	if absf(ab.cross(ap)) > 0.001:
		return false
	var dot: float = ap.dot(ab)
	if dot < -0.001:
		return false
	return dot <= ab.length_squared() + 0.001

# ============================================================
#  ФИЛЬТРЫ И ШУМОВАЯ ПАЛИТРА (аналог Tool Masks / Noise Painter)
# ============================================================

## Приводит пустой id (незагруженный чанк) к "air".
func _normalize_id(block_id: String) -> String:
	if block_id == "":
		return "air"
	return block_id

## Проверяет id по фильтру. Пустой фильтр = любой блок,
## несколько id можно перечислить через запятую.
func _matches_block_filter(actual: String, filter_text: String) -> bool:
	var filter_value: String = filter_text.strip_edges()
	if filter_value == "":
		return true
	for part: String in filter_value.split(","):
		if actual == part.strip_edges():
			return true
	return false

## Проверяет, проходит ли клетка фильтр (снимок edit_filter).
## surface_op — инструмент сам работает по поверхности (sculpt/rock): тогда
## «только поверхность» не проверяется, иначе он не смог бы строить вверх.
func _passes_filter(pos: Vector3i, filter: Dictionary, surface_op: bool = false) -> bool:
	if not bool(filter.get("enabled", false)):
		return true

	var self_filter: String = str(filter.get("self", "")).strip_edges()
	if not _matches_block_filter(_normalize_id(_get_block_id_at(pos)), self_filter):
		return false

	var above_filter: String = str(filter.get("above", "")).strip_edges()
	if not _matches_block_filter(
			_normalize_id(_get_block_id_at(pos + Vector3i.UP)), above_filter):
		return false

	var below_filter: String = str(filter.get("below", "")).strip_edges()
	if not _matches_block_filter(
			_normalize_id(_get_block_id_at(pos + Vector3i.DOWN)), below_filter):
		return false

	var neighbor_filter: String = str(filter.get("neighbor", "")).strip_edges()
	if neighbor_filter != "":
		var found: bool = false
		for direction: Vector3i in _neighbor_dirs:
			if _matches_block_filter(
					_normalize_id(_get_block_id_at(pos + direction)), neighbor_filter):
				found = true
				break
		if not found:
			return false

	if bool(filter.get("surface_only", false)) and not surface_op:
		# «Только поверхность»: пишем лишь в существующие блоки, у которых
		# есть воздушный сосед. Воздух при этом не застраивается.
		if _normalize_id(_get_block_id_at(pos)) == "air":
			return false
		var surface: bool = false
		for direction: Vector3i in _neighbor_dirs:
			if _normalize_id(_get_block_id_at(pos + direction)) == "air":
				surface = true
				break
		if not surface:
			return false

	return true

## То же, что _passes_filter, но с кешем чанков (для массового перебора).
func _passes_filter_cached(pos: Vector3i, filter: Dictionary,
		container: Node, chunk_cache: Dictionary, surface_op: bool = false) -> bool:
	if not bool(filter.get("enabled", false)):
		return true

	var self_filter: String = str(filter.get("self", "")).strip_edges()
	if not _matches_block_filter(
			_get_block_id_cached(pos, container, chunk_cache), self_filter):
		return false

	var above_filter: String = str(filter.get("above", "")).strip_edges()
	if not _matches_block_filter(
			_get_block_id_cached(pos + Vector3i.UP, container, chunk_cache), above_filter):
		return false

	var below_filter: String = str(filter.get("below", "")).strip_edges()
	if not _matches_block_filter(
			_get_block_id_cached(pos + Vector3i.DOWN, container, chunk_cache), below_filter):
		return false

	var neighbor_filter: String = str(filter.get("neighbor", "")).strip_edges()
	if neighbor_filter != "":
		var found: bool = false
		for direction: Vector3i in _neighbor_dirs:
			if _matches_block_filter(
					_get_block_id_cached(pos + direction, container, chunk_cache),
					neighbor_filter):
				found = true
				break
		if not found:
			return false

	if bool(filter.get("surface_only", false)) and not surface_op:
		# «Только поверхность»: пишем лишь в существующие блоки, у которых
		# есть воздушный сосед. Воздух при этом не застраивается.
		if _get_block_id_cached(pos, container, chunk_cache) == "air":
			return false
		var surface: bool = false
		for direction: Vector3i in _neighbor_dirs:
			if _get_block_id_cached(pos + direction, container, chunk_cache) == "air":
				surface = true
				break
		if not surface:
			return false

	return true

## Выбирает id блока из шумовой палитры по координате.
func _pick_palette_block(pos: Vector3i, palette: Dictionary, fallback: String) -> String:
	var entries: Array = palette.get("blocks", [])
	if entries.is_empty():
		return fallback

	var total: float = 0.0
	for entry: Variant in entries:
		if entry is Dictionary:
			total += maxf(float((entry as Dictionary).get("weight", 1.0)), 0.0)
	if total <= 0.0:
		return fallback

	var scale: float = maxf(float(palette.get("scale", 8.0)), 0.001)
	var seed_value: int = int(palette.get("seed", 0))
	var octaves: int = maxi(int(palette.get("octaves", 3)), 1)
	var value: float = _fractal_noise(Vector3(pos) / scale, seed_value, octaves)

	var threshold: float = value * total
	var accumulated: float = 0.0
	for entry: Variant in entries:
		var dict: Dictionary = entry as Dictionary
		var weight: float = maxf(float(dict.get("weight", 1.0)), 0.0)
		accumulated += weight
		if threshold <= accumulated:
			return str(dict.get("id", fallback))

	var last: Dictionary = entries[entries.size() - 1] as Dictionary
	return str(last.get("id", fallback))

## Строит превью шумовой палитры (вид сверху) по текущим настройкам.
## Используется тот же выбор блока, что и при реальной записи, поэтому
## картинка совпадает с тем, что появится в мире.
func build_palette_preview(size: int = 64) -> Image:
	var side: int = clampi(size, 1, 256)
	var entries: Array = noise_palette.get("blocks", [])
	var image: Image = Image.create(side, side, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.12, 0.12, 0.12, 1.0))
	if entries.is_empty():
		return image

	var colors: Dictionary = {}
	for i: int in entries.size():
		var entry: Variant = entries[i]
		if not (entry is Dictionary):
			continue
		var dict: Dictionary = entry as Dictionary
		colors[str(dict.get("id", ""))] = _palette_preview_color(i)

	for y: int in side:
		for x: int in side:
			var picked: String = _pick_palette_block(Vector3i(x, 0, y), noise_palette, "")
			var color: Color = colors.get(picked, Color(0.3, 0.3, 0.3, 1.0))
			image.set_pixel(x, y, color)
	return image

## Стабильный различимый цвет для блока палитры по его индексу.
func _palette_preview_color(index: int) -> Color:
	var hue: float = fmod(float(index) * 0.61803398875, 1.0)
	return Color.from_hsv(hue, 0.65, 0.9, 1.0)

## Фрактальный value-noise (несколько октав). Чистая функция, безопасна в потоке.
func _fractal_noise(point: Vector3, seed_value: int, octaves: int) -> float:
	var total: float = 0.0
	var amplitude: float = 1.0
	var frequency: float = 1.0
	var norm: float = 0.0
	for i: int in maxi(octaves, 1):
		total += _value_noise(point * frequency, seed_value + i * 1013) * amplitude
		norm += amplitude
		amplitude *= 0.5
		frequency *= 2.0
	if norm <= 0.0:
		return 0.5
	return total / norm

## Трилинейный value-noise по целочисленной решётке.
func _value_noise(point: Vector3, seed_value: int) -> float:
	var x0: int = floori(point.x)
	var y0: int = floori(point.y)
	var z0: int = floori(point.z)
	var tx: float = _smooth_fraction(point.x - float(x0))
	var ty: float = _smooth_fraction(point.y - float(y0))
	var tz: float = _smooth_fraction(point.z - float(z0))

	var c000: float = _hash_noise(x0, y0, z0, seed_value)
	var c100: float = _hash_noise(x0 + 1, y0, z0, seed_value)
	var c010: float = _hash_noise(x0, y0 + 1, z0, seed_value)
	var c110: float = _hash_noise(x0 + 1, y0 + 1, z0, seed_value)
	var c001: float = _hash_noise(x0, y0, z0 + 1, seed_value)
	var c101: float = _hash_noise(x0 + 1, y0, z0 + 1, seed_value)
	var c011: float = _hash_noise(x0, y0 + 1, z0 + 1, seed_value)
	var c111: float = _hash_noise(x0 + 1, y0 + 1, z0 + 1, seed_value)

	var x00: float = lerpf(c000, c100, tx)
	var x10: float = lerpf(c010, c110, tx)
	var x01: float = lerpf(c001, c101, tx)
	var x11: float = lerpf(c011, c111, tx)
	var y0_value: float = lerpf(x00, x10, ty)
	var y1_value: float = lerpf(x01, x11, ty)
	return lerpf(y0_value, y1_value, tz)

func _smooth_fraction(value: float) -> float:
	return value * value * (3.0 - 2.0 * value)

## Детерминированный хеш целочисленной точки в [0, 1].
func _hash_noise(x: int, y: int, z: int, seed_value: int) -> float:
	var n: int = x * 374761393 + y * 668265263 + z * 1442695041 + seed_value * 2654435761
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0xFFFF) / 65535.0

# ============================================================
#  MAGIC SELECT (связное выделение блоков)
# ============================================================

## Выделяет связные блоки от точки (аналог Magic Select из Axiom).
## compare: "block" / "solid" / "any".
## surface_only: только блоки, у которых есть воздушный сосед.
## range_value: радиус перепрыгивания (1 = обычные 6 соседей).
## Возвращает сводку о выделении или пустой словарь, если ничего не найдено.
func select_magic(origin: Vector3i, compare: String = "block",
		limit: int = 32768, surface_only: bool = false,
		range_value: int = 1) -> Dictionary:
	var start_id: String = _normalize_id(_get_block_id_at(origin))
	if start_id == "air":
		return {}

	var mode_name: String = compare.strip_edges().to_lower()
	if mode_name == "":
		mode_name = "block"
	if mode_name != "block" and mode_name != "solid" and mode_name != "any":
		mode_name = "block"

	var max_cells: int = clampi(limit, 1, 32768)
	var reach: int = clampi(range_value, 1, 3)
	var offsets: Array[Vector3i] = _magic_offsets(reach)

	var container: Node = _get_chunks_container()
	if container == null:
		return {}

	var cells: Dictionary = {}
	var visited: Dictionary = {}
	var queue: Array[Vector3i] = [origin]
	var chunk_cache: Dictionary = {}

	while not queue.is_empty() and cells.size() < max_cells:
		var pos: Vector3i = queue.pop_back()
		if visited.has(pos):
			continue
		visited[pos] = true
		if not _magic_matches(pos, start_id, mode_name, surface_only, container, chunk_cache):
			continue
		cells[pos] = true
		for direction: Vector3i in offsets:
			var next: Vector3i = pos + direction
			if not visited.has(next):
				queue.append(next)

	if cells.is_empty():
		return {}

	set_blocks_selection(cells)
	return {
		"count": cells.size(),
		"min": selection.get("min", Vector3i.ZERO),
		"max": selection.get("max", Vector3i.ZERO),
	}

## Смещения соседей для magic select. При reach = 1 — только 6 ортогональных.
func _magic_offsets(reach: int) -> Array[Vector3i]:
	var offsets: Array[Vector3i] = []
	for ox: int in range(-reach, reach + 1):
		for oy: int in range(-reach, reach + 1):
			for oz: int in range(-reach, reach + 1):
				if ox == 0 and oy == 0 and oz == 0:
					continue
				if reach == 1 and absi(ox) + absi(oy) + absi(oz) != 1:
					continue
				offsets.append(Vector3i(ox, oy, oz))
	return offsets

## Подходит ли клетка под режим magic select (с учётом фильтра).
func _magic_matches(pos: Vector3i, start_id: String, mode_name: String,
		surface_only: bool, container: Node, chunk_cache: Dictionary) -> bool:
	var block_id: String = _get_block_id_cached(pos, container, chunk_cache)
	if block_id == "air":
		return false
	if mode_name == "block" and block_id != start_id:
		return false

	if surface_only:
		var surface: bool = false
		for direction: Vector3i in _neighbor_dirs:
			if _get_block_id_cached(pos + direction, container, chunk_cache) == "air":
				surface = true
				break
		if not surface:
			return false

	if bool(edit_filter.get("enabled", false)):
		if not _passes_filter_cached(pos, edit_filter, container, chunk_cache):
			return false

	return true

## Быстрое чтение id блока через кеш чанков (для mass-перебора).
func _get_block_id_cached(world_block: Vector3i, container: Node,
		chunk_cache: Dictionary) -> String:
	if container == null:
		return "air"
	if abs(world_block.x) > MAX_COORD or abs(world_block.y) > MAX_COORD or abs(world_block.z) > MAX_COORD:
		return "air"

	var cc: Vector3i = _chunk_coord_of(world_block, CHUNK_SIZE)
	var chunk: Node
	if chunk_cache.has(cc):
		chunk = chunk_cache[cc]
	else:
		chunk = container.get_node_or_null(_chunk_name(cc))
		chunk_cache[cc] = chunk
	if chunk == null:
		return "air"

	var lx: int = world_block.x - cc.x * CHUNK_SIZE
	var ly: int = world_block.y - cc.y * CHUNK_SIZE
	var lz: int = world_block.z - cc.z * CHUNK_SIZE
	if lx < 0 or ly < 0 or lz < 0 or lx >= CHUNK_SIZE or ly >= CHUNK_SIZE or lz >= CHUNK_SIZE:
		return "air"

	var data: Variant = chunk.blocks[lx][ly][lz]
	if data == null:
		return "air"
	if typeof(data) == TYPE_DICTIONARY:
		return _normalize_id(str(data.get("id", "")))
	return _normalize_id(str(data))

# ============================================================
#  ПУБЛИЧНОЕ API (вызывается с клиента/сервера)
# ============================================================

## Ставит один блок по мировым координатам. Отправляет один RPC на сервер.
## world_pos — мировые координаты блока (Vector3i или Vector3, дробная часть отбрасывается),
## block_id — id блока, rotation — поворот (для model-блоков; для обычных ZERO -> UP).
func set_block(world_pos: Vector3i, block_id: String = "stone",
		rotation: Vector3 = Vector3.ZERO) -> void:
	_set_block_rpc.rpc(world_pos, block_id, rotation, get_edit_snapshot())

## Заполненная или полая сфера. Отправляет один RPC на сервер.
## center — мировые координаты центра, radius — радиус в блоках,
## hollow — полая ли, thickness — толщина стенки в блоках.
func sphere(center: Vector3, radius: float, block_id: String = "stone",
		hollow: bool = false, thickness: int = 1, rotation: Vector3 = Vector3.ZERO) -> void:
	_sphere_rpc.rpc(center, radius, block_id, hollow, thickness, rotation, get_edit_snapshot())

## Кисть: перекрашивает существующие блоки в сфере вокруг курсора
## (аналог Brush из Axiom). Воздух не застраивается.
## Вызывается на каждом новом блоке под курсором, пока зажата ПКМ.
func brush(center: Vector3, radius: float, block_id: String = "stone") -> void:
	_brush_rpc.rpc(center, radius, block_id, get_edit_snapshot())

## Кисть с интерполяцией: за один кадр курсор может перескочить несколько
## клеток, поэтому дорисовываем «капсулу» между прошлой и новой точкой.
func brush_stroke(from_center: Vector3, to_center: Vector3, radius: float,
		block_id: String = "stone") -> void:
	if from_center.is_equal_approx(to_center):
		brush(to_center, radius, block_id)
		return
	_brush_stroke_rpc.rpc(from_center, to_center, radius, block_id, get_edit_snapshot())

## Заполненный или полый вертикальный цилиндр (ось Y).
## center — центр нижнего основания, height — высота в блоках.
func cylinder(center: Vector3, radius: float, height: int, block_id: String = "stone",
		hollow: bool = false, thickness: int = 1, rotation: Vector3 = Vector3.ZERO) -> void:
	_cylinder_rpc.rpc(center, radius, height, block_id, hollow, thickness, rotation, get_edit_snapshot())

## Заполненный или полый куб по двум противоположным углам (мировые координаты).
func cube(point_a: Vector3, point_b: Vector3, block_id: String = "stone",
		hollow: bool = false, thickness: int = 1, rotation: Vector3 = Vector3.ZERO) -> void:
	_cube_rpc.rpc(point_a, point_b, block_id, hollow, thickness, rotation, get_edit_snapshot())

## Куб по радиусу (X/Z) и высоте (Y).
## center — центр нижнего основания, radius — радиус в блоках, height — высота в блоках.
func cube_radius_height(center: Vector3, radius: float, height: int,
		block_id: String = "stone", hollow: bool = false, thickness: int = 1,
		rotation: Vector3 = Vector3.ZERO) -> void:
	if radius <= 0.0 or height <= 0:
		return
	# radius = 1 -> 1 блок по X/Z, radius = 2 -> 3 блока и т.д.
	var half: float = maxf(radius - 1.0, 0.0)
	var point_a: Vector3 = Vector3(center.x - half, center.y, center.z - half)
	var point_b: Vector3 = Vector3(center.x + half, center.y + float(height - 1), center.z + half)
	cube(point_a, point_b, block_id, hollow, thickness, rotation)

## Сглаживание внутри вертикального цилиндра (ось Y).
## strength — число проходов, radius_neighbors — радиус окна соседей (1 = 3x3x3).
func smooth_cylinder(center: Vector3, radius: float, height: int,
		strength: int = 1, radius_neighbors: int = 1) -> void:
	_smooth_cylinder_rpc.rpc(center, radius, height, strength, radius_neighbors, get_edit_snapshot())

## Скульптинг-сварка (аналог Weld в Axiom).
## Наращивает (или при invert срезает) массу вокруг точки клика по профилю
## поверхности, поэтому работает с любой стороны блока, а не только вверх.
## depth — высота наращивания в блоках, strength — мягкость/ширина массы.
func sculpt(center: Vector3, radius: float, depth: int, strength: int,
		invert: bool = false, normal: Vector3 = Vector3.UP) -> void:
	var safe_radius: float = minf(radius, float(MAX_SCULPT_RADIUS))
	var safe_depth: int = clampi(depth, 1, MAX_SCULPT_DEPTH)
	if safe_radius < radius:
		_emit_status("Радиус скульптинга ограничен %d блоками." % MAX_SCULPT_RADIUS)
	if safe_depth < depth:
		_emit_status("Высота скульптинга ограничена %d блоками." % MAX_SCULPT_DEPTH)
	_sculpt_rpc.rpc(
		center, safe_radius, safe_depth, strength, invert, normal, get_edit_snapshot()
	)

## Скальный/ландшафтный инструмент (аналог Rock).
## Меняет высоту поверхности по фрактальному шуму и сглаживает результат.
## amplitude — максимальное изменение высоты, scale — масштаб шума (больше = крупнее),
## smoothing — число проходов сглаживания, seed_value — сид узора.
func rock(center: Vector3, radius: float, amplitude: int, scale: float,
		smoothing: int, seed_value: int, block_id: String = "stone") -> void:
	_rock_rpc.rpc(center, radius, amplitude, scale, smoothing, seed_value, block_id, get_edit_snapshot())

## Градиент по нескольким блокам (аналог Gradient Painter).
## blocks — список id от начала к концу, mode — "plane"/"sphere",
## interpolation — "linear"/"nearest"/"bezier".
## Красит только существующие (не воздушные) блоки.
func gradient(point_a: Vector3, point_b: Vector3, blocks: Array,
		mode: String = "plane", interpolation: String = "linear") -> void:
	_gradient_rpc.rpc(point_a, point_b, blocks, mode, interpolation, get_edit_snapshot())

## Генерация ландшафта по фрактальному шуму (аналог Axiom Landscape).
## Область — куб: radius в плоскости XZ, height по Y от центра вверх.
## scale — масштаб шума, octaves — число октав, seed_value — сид.
## only_air — заполнять только воздух, не разрушая постройки.
func terrain(center: Vector3i, radius: int, height: int, scale: float,
		octaves: int, seed_value: int, block_id: String = "stone",
		only_air: bool = true) -> void:
	_terrain_rpc.rpc(center, radius, height, scale, octaves, seed_value,
		block_id, only_air, get_edit_snapshot())

## Двигает выделение вместе с содержимым на offset блоков.
## base_selection — исходное выделение (для предпросмотра в UI);
## если пусто, берётся текущее.
func move_selection(offset: Vector3i, base_selection: Dictionary = {}) -> void:
	if offset == Vector3i.ZERO:
		return
	var source: Dictionary = base_selection if not base_selection.is_empty() else selection
	if str(source.get("type", "none")) == "none":
		return
	_move_selection_rpc.rpc(offset, source.duplicate(true))

## Сдвигает только рамку/точки выделения, не трогая блоки (предпросмотр).
func preview_shift_selection(base_selection: Dictionary, offset: Vector3i) -> void:
	if base_selection.is_empty():
		return
	selection = _shifted_selection(base_selection, offset)
	selection_changed.emit()

# ============================================================
#  СХЕМЫ (сохранение/загрузка выделения)
# ============================================================

## Папка схем на сервере. На выделенном сервере — рядом с исполняемым
## файлом (./saves/schems), иначе — в пользовательских данных.
## Так же хранятся и сохранения игроков (см. SaveManager).
func get_schem_dir() -> String:
	if OS.has_feature("dedicated_server"):
		return "./saves/schems"
	return FileManager.get_file_path("saves/schems", false)

## Сохраняет выделение в файл схемы на сервере. Клиент отправляет только
## снимок выделения, блоки читает сервер — данные схемы не гоняются по сети.
func save_schematic(name: String) -> void:
	if not has_selection():
		_emit_status("Сначала создайте выделение.")
		return
	var clean_name: String = _sanitize_schematic_name(name)
	if clean_name == "":
		_emit_status("Введите название схемы.")
		return
	var snapshot: Dictionary = get_selection_snapshot()
	if multiplayer.is_server():
		_save_schematic_on_server(clean_name, snapshot, multiplayer.get_unique_id())
	else:
		_schem_save_rpc.rpc_id(1, clean_name, snapshot)

## Загружает схему по имени и вставляет её в origin (нижний угол схемы).
## Сервер читает файл и пишет блоки, клиент получает готовое выделение-куб.
func load_schematic(name: String, origin: Vector3i) -> void:
	var clean_name: String = _sanitize_schematic_name(name)
	if clean_name == "":
		_emit_status("Введите название схемы.")
		return
	if multiplayer.is_server():
		_load_schematic_on_server(clean_name, origin, multiplayer.get_unique_id())
	else:
		_schem_load_rpc.rpc_id(1, clean_name, origin)

## Имена всех схем в папке сервера (без расширения), по алфавиту.
func list_schematics() -> Array[String]:
	var names: Array[String] = []
	var dir: DirAccess = DirAccess.open(get_schem_dir())
	if dir == null:
		return names
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.to_lower().ends_with(SCHEM_EXTENSION):
			names.append(file_name.get_basename())
		file_name = dir.get_next()
	dir.list_dir_end()
	names.sort()
	return names

## Точка вставки схемы на клиенте: грань блока под курсором, иначе ноги игрока.
func get_schematic_origin() -> Vector3i:
	var player: Node3D = _get_local_player()
	if player == null:
		return Vector3i.ZERO
	if player.has_method("_get_select_block_pos"):
		var hit_value: Variant = player._get_select_block_pos()
		if hit_value != null:
			var hit: Vector3i = Vector3i(hit_value)
			if player.has_method("_get_select_block_normal"):
				var normal_value: Variant = player._get_select_block_normal()
				if normal_value is Vector3:
					return hit + Vector3i(Vector3(normal_value))
			return hit + Vector3i.UP
	var pos: Vector3 = player.global_position
	return Vector3i(roundi(pos.x), floori(pos.y), roundi(pos.z))

# ============================================================
#  ШТАМП СХЕМ (автоматическая расстановка, аналог Stamp из Axiom)
# ============================================================

## Добавляет область с точками штампа вокруг center. Схемы пока НЕ ставятся:
## точки копятся, несколько областей можно добавить подряд, а затем нажать
## «Расставить схемы» (stamp_confirm). Точки не пересекаются: минимальное
## расстояние учитывает размеры выбранных схем и настройку spacing.
## entries: [{"name": String, "pivot": Vector3i, "chance": float 0..1}]
## settings: spacing, density (0..1), random_yaw, random_flip, random_offset,
## snap_to_ground, keep_existing, seed.
func stamp_add_area(center: Vector3i, radius: int, entries: Array,
		settings: Dictionary) -> void:
	var clean_entries: Array = _clean_stamp_entries(entries)
	if clean_entries.is_empty():
		_emit_status("Не выбрано ни одной корректной схемы.")
		return
	var safe_radius: int = clampi(radius, 1, MAX_STAMP_RADIUS)
	if safe_radius < radius:
		_emit_status("Радиус штампа ограничен %d блоками." % MAX_STAMP_RADIUS)
	var snapshot: Dictionary = get_edit_snapshot()
	if multiplayer.is_server():
		_stamp_add_area_on_server(
			center, safe_radius, clean_entries, settings, snapshot,
			multiplayer.get_unique_id()
		)
	else:
		_stamp_add_rpc.rpc_id(1, center, safe_radius, clean_entries, settings, snapshot)

## Подтверждает штамп: расставляет схемы во всех накопленных точках.
## Блоки проходят через общий фильтр, шумовую палитру и ограничение выделением.
func stamp_confirm(entries: Array, settings: Dictionary) -> void:
	var clean_entries: Array = _clean_stamp_entries(entries)
	if clean_entries.is_empty():
		_emit_status("Не выбрано ни одной корректной схемы.")
		return
	var snapshot: Dictionary = get_edit_snapshot()
	if multiplayer.is_server():
		_stamp_confirm_on_server(
			clean_entries, settings, snapshot, multiplayer.get_unique_id()
		)
	else:
		_stamp_confirm_rpc.rpc_id(1, clean_entries, settings, snapshot)

## Убирает все неподтверждённые точки штампа.
func stamp_clear_points() -> void:
	if multiplayer.is_server():
		_stamp_clear_on_server(multiplayer.get_unique_id())
	else:
		_stamp_clear_rpc.rpc_id(1)

## Текущие точки штампа (для интерфейса).
func get_stamp_points() -> Array:
	return _stamp_points.duplicate()

## Прежний одноразовый вызов: добавить область и сразу расставить схемы.
func stamp_schematics(center: Vector3i, radius: int, entries: Array,
		settings: Dictionary) -> void:
	stamp_add_area(center, radius, entries, settings)
	stamp_confirm(entries, settings)

## Проверяет и нормализует набор схем для штампа.
func _clean_stamp_entries(entries: Array) -> Array:
	var clean_entries: Array = []
	var seen_names: Dictionary = {}
	for entry_value: Variant in entries:
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		var clean_name: String = _sanitize_schematic_name(str(entry.get("name", "")))
		if clean_name == "" or seen_names.has(clean_name):
			continue
		var pivot_value: Variant = entry.get("pivot", Vector3i.ZERO)
		var pivot: Vector3i = Vector3i.ZERO
		if pivot_value is Vector3i:
			pivot = pivot_value
		elif pivot_value is Vector3:
			pivot = Vector3i(pivot_value)
		clean_entries.append({
			"name": clean_name,
			"pivot": pivot,
			"chance": clampf(float(entry.get("chance", 1.0)), 0.0, 1.0),
		})
		seen_names[clean_name] = true
		if clean_entries.size() >= MAX_STAMP_SCHEMS:
			break
	return clean_entries

## Запрашивает у сервера список схем с размерами и миниатюрами для браузера.
## Ответ приходит сигналом schematic_library_received.
func request_schematic_library() -> void:
	if multiplayer.is_server():
		_send_schematic_library(multiplayer.get_unique_id())
	else:
		_schem_library_rpc.rpc_id(1)

## Средний цвет текстуры блока для миниатюр. Если текстуры нет (выделенный
## сервер без картинок), возвращается стабильный цвет по хешу имени блока.
func get_block_preview_color(block_id: String, face: String = "side") -> Color:
	var key: String = block_id + "|" + face
	if _preview_color_cache.has(key):
		var cached: Variant = _preview_color_cache[key]
		if cached is Color:
			return cached
	var color: Color = Color(0.55, 0.55, 0.58, 1.0)
	var data: Dictionary = BlockRegistry.blocks.get(block_id, {})
	if str(data.get("type", "")) == "block":
		var textures: Dictionary = data.get("textures", {})
		var texture_path: String = str(textures.get(face, textures.get("side", "")))
		if texture_path != "":
			var texture: Texture2D = load(texture_path) as Texture2D
			if texture != null:
				var image: Image = texture.get_image()
				if image != null:
					color = _average_image_color(image)
	if color == Color(0.55, 0.55, 0.58, 1.0):
		var hash_value: int = abs(block_id.hash())
		color = Color.from_hsv(
			float(hash_value % 360) / 360.0, 0.35, 0.62, 1.0
		)
	_preview_color_cache[key] = color
	return color

## Средний цвет непрозрачных пикселей картинки (для миниатюры схемы).
func _average_image_color(image: Image) -> Color:
	if image.is_compressed():
		image.decompress()
	var width: int = image.get_width()
	var height: int = image.get_height()
	if width <= 0 or height <= 0:
		return Color(0.55, 0.55, 0.58, 1.0)
	var step: int = maxi(1, int(maxi(width, height) / 8))
	var sum_r: float = 0.0
	var sum_g: float = 0.0
	var sum_b: float = 0.0
	var count: int = 0
	var x: int = 0
	while x < width:
		var y: int = 0
		while y < height:
			var pixel: Color = image.get_pixel(x, y)
			if pixel.a >= 0.1:
				sum_r += pixel.r
				sum_g += pixel.g
				sum_b += pixel.b
				count += 1
			y += step
		x += step
	if count <= 0:
		return Color(0.55, 0.55, 0.58, 1.0)
	return Color(sum_r / float(count), sum_g / float(count), sum_b / float(count), 1.0)

# ============================================================
#  ПОВОРОТ И ОТРАЖЕНИЕ ВЫДЕЛЕНИЯ
# ============================================================

## Поворачивает содержимое выделения на 90°/-90° вокруг вертикальной оси Y.
## Поворот выполняется внутри прямоугольника выделения, новый размер по X/Z
## меняется местами; выделение остаётся кубом с тем же нижним углом.
func rotate_selection(quarter_turns: int) -> void:
	if not has_selection():
		_emit_status("Сначала создайте выделение.")
		return
	var turns: int = 1 if quarter_turns >= 0 else -1
	var snapshot: Dictionary = get_selection_snapshot()
	if multiplayer.is_server():
		_apply_selection_transform_on_server(
			"rotate", turns, snapshot, multiplayer.get_unique_id()
		)
	else:
		_selection_transform_rpc.rpc_id(1, "rotate", turns, snapshot)

## Отражение содержимого выделения. axis: 0 = X, 1 = Y, 2 = Z.
func mirror_selection(axis: int) -> void:
	if not has_selection():
		_emit_status("Сначала создайте выделение.")
		return
	if axis < 0 or axis > 2:
		return
	var snapshot: Dictionary = get_selection_snapshot()
	if multiplayer.is_server():
		_apply_selection_transform_on_server(
			"mirror", axis, snapshot, multiplayer.get_unique_id()
		)
	else:
		_selection_transform_rpc.rpc_id(1, "mirror", axis, snapshot)


# ============================================================
#  ОТМЕНА / ПОВТОР (Ctrl+Z / Ctrl+Y)
# ============================================================

## Отменяет последний шаг редактирования. На клиенте запрос уходит серверу,
## сервер применяет обратные операции у всех.
func undo() -> void:
	if multiplayer.is_server():
		_perform_undo()
	else:
		_undo_rpc.rpc_id(1)

## Повторяет отменённый шаг.
func redo() -> void:
	if multiplayer.is_server():
		_perform_redo()
	else:
		_redo_rpc.rpc_id(1)

## Очищает историю (например, при загрузке другого мира).
func clear_history() -> void:
	_undo_stack.clear()
	_redo_stack.clear()

func _perform_undo() -> void:
	if not multiplayer.is_server() or _undo_stack.is_empty():
		return
	var step: Dictionary = _undo_stack.pop_back()
	_redo_stack.append(step)
	_apply_history_rpc.rpc(step.get("undo", []))

func _perform_redo() -> void:
	if not multiplayer.is_server() or _redo_stack.is_empty():
		return
	var step: Dictionary = _redo_stack.pop_back()
	_undo_stack.append(step)
	_apply_history_rpc.rpc(step.get("redo", []))

@rpc("any_peer", "call_local", "reliable")
func _undo_rpc() -> void:
	if multiplayer.is_server():
		_perform_undo()

@rpc("any_peer", "call_local", "reliable")
func _redo_rpc() -> void:
	if multiplayer.is_server():
		_perform_redo()

## Применяет готовые обратные операции на всех пирах. Флаг history в снимке
## запрещает записывать это применение в историю (иначе отмена отмены).
@rpc("any_peer", "call_local", "reliable")
func _apply_history_rpc(ops: Array) -> void:
	if ops.is_empty():
		return
	_dispatch(_ops_passthrough.bind(ops), {
		"selection": {"type": "none"},
		"filter": {},
		"palette": {},
		"history": true,
	})

## Возвращает операции без изменений (для применения истории в потоке).
func _ops_passthrough(ops: Array) -> Array:
	return ops

## Копия выделения, сдвинутая на offset блоков (для предпросмотра и переноса).
func _shifted_selection(base: Dictionary, offset: Vector3i) -> Dictionary:
	var shifted: Dictionary = base.duplicate(true)
	match str(base.get("type", "none")):
		"rect":
			shifted["min"] = Vector3i(base.get("min", Vector3i.ZERO)) + offset
			shifted["max"] = Vector3i(base.get("max", Vector3i.ZERO)) + offset
		"poly":
			var points: Array = []
			for point: Variant in base.get("points", []):
				points.append(Vector3i(point) + offset)
			shifted["points"] = points
			shifted["y_min"] = int(base.get("y_min", 0)) + offset.y
			shifted["y_max"] = int(base.get("y_max", 0)) + offset.y
		"sphere":
			shifted["center"] = Vector3i(base.get("center", Vector3i.ZERO)) + offset
		"blocks":
			var cells: Dictionary = {}
			var source_cells: Dictionary = base.get("cells", {})
			for cell: Variant in source_cells.keys():
				cells[Vector3i(cell) + offset] = source_cells[cell]
			shifted["cells"] = cells
			shifted["min"] = Vector3i(base.get("min", Vector3i.ZERO)) + offset
			shifted["max"] = Vector3i(base.get("max", Vector3i.ZERO)) + offset
	return shifted

## Перечисляет клетки выделения в мировых координатах. Слишком большие
## области не перечисляются (предохранитель от зависания).
func _selection_cells(sel: Dictionary) -> Array:
	var cells: Array = []
	var kind: String = str(sel.get("type", "none"))
	if kind == "blocks":
		for cell: Variant in (sel.get("cells", {}) as Dictionary).keys():
			cells.append(Vector3i(cell))
		return cells
	if kind == "none":
		return cells

	var bounds: Dictionary = get_selection_bounds(sel)
	if bounds.is_empty():
		return cells
	var min_pos: Vector3i = bounds.get("min", Vector3i.ZERO)
	var max_pos: Vector3i = bounds.get("max", Vector3i.ZERO)
	var size: Vector3i = max_pos - min_pos + Vector3i.ONE
	if size.x <= 0 or size.y <= 0 or size.z <= 0:
		return cells
	if int(size.x) * int(size.y) * int(size.z) > MAX_MOVE_BLOCKS * 2:
		push_warning("world_edit.move: selection too large, abort")
		return cells

	var center: Vector3i = sel.get("center", Vector3i.ZERO)
	var radius: float = float(sel.get("radius", 0.0))
	var radius2: float = radius * radius
	for x: int in range(min_pos.x, max_pos.x + 1):
		for y: int in range(min_pos.y, max_pos.y + 1):
			for z: int in range(min_pos.z, max_pos.z + 1):
				var block_pos: Vector3i = Vector3i(x, y, z)
				if kind == "sphere":
					var offset: Vector3 = Vector3(block_pos) - Vector3(center)
					if offset.length_squared() > radius2:
						continue
				elif kind == "poly":
					# Лассо: переносим только блоки внутри контура, а не весь
					# прямоугольник его границ.
					if not is_pos_in_selection(block_pos, sel):
						continue
				cells.append(block_pos)
	return cells

## Переносит содержимое выделения на offset блоков: читает блоки источника,
## очищает источник и записывает их в новые координаты. На сервере пишет
## шаг в историю, чтобы перенос отменялся через Ctrl+Z. Фильтры блоков сюда
## не применяются: переносятся уже существующие блоки, а не ставится новый тип.
func _apply_selection_move(offset: Vector3i, source: Dictionary) -> void:
	if offset == Vector3i.ZERO:
		return
	var cells: Array = _selection_cells(source)
	if cells.is_empty():
		return

	var moved: Dictionary = {}
	for pos: Vector3i in cells:
		var block_id: String = _normalize_id(_get_block_id_at(pos))
		if block_id == "air":
			continue
		moved[pos] = {"id": block_id, "rot": _get_block_rotation_at(pos)}
	if moved.is_empty():
		# Пустая область: двигаем только рамку, блоков для переноса нет.
		selection = _shifted_selection(source, offset)
		selection_changed.emit()
		return

	# Куда встанет каждый блок.
	var destination: Dictionary = {}
	for pos: Vector3i in moved.keys():
		destination[pos + offset] = moved[pos]

	# Старое состояние всех затронутых клеток — до любых записей.
	var previous: Dictionary = {}
	for pos: Vector3i in moved.keys():
		if not previous.has(pos):
			previous[pos] = {"id": _normalize_id(_get_block_id_at(pos)), "rot": _get_block_rotation_at(pos)}
	for pos: Vector3i in destination.keys():
		if not previous.has(pos):
			previous[pos] = {"id": _normalize_id(_get_block_id_at(pos)), "rot": _get_block_rotation_at(pos)}

	var record_history: bool = multiplayer.is_server() and previous.size() <= MAX_HISTORY_BLOCKS
	var cache: Dictionary = {}
	var written: Dictionary = {}

	# Сначала очищаем источник (кроме клеток, которые сразу получат блок).
	for pos: Vector3i in moved.keys():
		if destination.has(pos):
			continue
		_set_block_world(cache, pos, "air", Vector3.UP)
		written[pos] = {"id": "air", "rot": Vector3.UP}
	# Затем ставим перенесённые блоки в новые координаты.
	for pos: Vector3i in destination.keys():
		var data: Dictionary = destination[pos]
		var rotation: Vector3 = Vector3(data.get("rot", Vector3.UP))
		_set_block_world(cache, pos, str(data.get("id", "air")), rotation)
		written[pos] = {"id": str(data.get("id", "air")), "rot": rotation}

	if not multiplayer.is_server():
		_rebuild_all(cache)
	if record_history:
		_record_history_step(previous, written)

	# Рамка/точки едут вместе с содержимым.
	selection = _shifted_selection(source, offset)
	selection_changed.emit()

# ============================================================
#  СХЕМЫ И ПРЕОБРАЗОВАНИЯ (сервер)
# ============================================================

## Собирает непустые блоки выделения в словарь pos -> {"id", "rot"}.
## Возвращает {"ok", "message", "min", "max", "blocks"}.
func _collect_selection_blocks(source: Dictionary) -> Dictionary:
	if str(source.get("type", "none")) == "none":
		return {"ok": false, "message": "Сначала создайте выделение."}
	var cells: Array = _selection_cells(source)
	if cells.is_empty():
		return {"ok": false, "message": "Выделение пустое или слишком большое."}

	var blocks: Dictionary = {}
	var min_pos: Vector3i = Vector3i(2_147_483_647, 2_147_483_647, 2_147_483_647)
	var max_pos: Vector3i = Vector3i(-2_147_483_648, -2_147_483_648, -2_147_483_648)
	for pos: Vector3i in cells:
		var block_id: String = _normalize_id(_get_block_id_at(pos))
		if block_id == "air":
			continue
		if blocks.size() >= MAX_SCHEM_BLOCKS:
			return {
				"ok": false,
				"message": "В выделении слишком много блоков (макс. %d)." % MAX_SCHEM_BLOCKS,
			}
		blocks[pos] = {"id": block_id, "rot": _get_block_rotation_at(pos)}
		min_pos.x = mini(min_pos.x, pos.x)
		min_pos.y = mini(min_pos.y, pos.y)
		min_pos.z = mini(min_pos.z, pos.z)
		max_pos.x = maxi(max_pos.x, pos.x)
		max_pos.y = maxi(max_pos.y, pos.y)
		max_pos.z = maxi(max_pos.z, pos.z)

	if blocks.is_empty():
		return {"ok": false, "message": "В выделении нет блоков."}
	return {
		"ok": true,
		"message": "",
		"min": min_pos,
		"max": max_pos,
		"blocks": blocks,
	}

## Сохраняет выделение в JSON-схему на сервере.
func _save_schematic_on_server(name: String, source: Dictionary, requester: int) -> void:
	var collected: Dictionary = _collect_selection_blocks(source)
	if not bool(collected.get("ok", false)):
		_finish_world_edit_request(
			requester, false, str(collected.get("message", "Не удалось сохранить схему.")), {}
		)
		return

	var blocks: Dictionary = collected.get("blocks", {})
	var min_pos: Vector3i = Vector3i(collected.get("min", Vector3i.ZERO))
	var max_pos: Vector3i = Vector3i(collected.get("max", Vector3i.ZERO))
	var size: Vector3i = max_pos - min_pos + Vector3i.ONE
	var relative: Array = []
	for pos: Vector3i in blocks.keys():
		var data: Dictionary = blocks[pos]
		var rotation: Vector3 = Vector3(data.get("rot", Vector3.UP))
		relative.append({
			"p": [pos.x - min_pos.x, pos.y - min_pos.y, pos.z - min_pos.z],
			"id": str(data.get("id", "air")),
			"r": [rotation.x, rotation.y, rotation.z],
		})
	var payload: Dictionary = {
		"version": 1,
		"name": name,
		"size": [size.x, size.y, size.z],
		"blocks": relative,
	}
	var path: String = get_schem_dir().path_join(name + SCHEM_EXTENSION)
	if not _write_schematic_file(path, payload):
		_finish_world_edit_request(
			requester, false, "Не удалось записать файл схемы на сервере.", {}
		)
		return
	_finish_world_edit_request(
		requester,
		true,
		"Схема «%s» сохранена на сервере: %d блоков, %d×%d×%d. Папка: %s" % [
			name, relative.size(), size.x, size.y, size.z, get_schem_dir(),
		],
		{}
	)

## Пишет JSON-схему в файл, создавая папку при необходимости.
func _write_schematic_file(path: String, payload: Dictionary) -> bool:
	var dir_path: String = get_schem_dir()
	if DirAccess.make_dir_recursive_absolute(dir_path) != OK:
		if not DirAccess.dir_exists_absolute(dir_path):
			return false
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	return true

## Читает схему с сервера и проверяет её структуру.
## Возвращает {"ok", "name", "size": Vector3i, "blocks": Array} или ошибку.
func _read_schematic_payload(name: String) -> Dictionary:
	var clean_name: String = _sanitize_schematic_name(name)
	if clean_name == "":
		return {"ok": false, "message": "Некорректное имя схемы."}
	var path: String = get_schem_dir().path_join(clean_name + SCHEM_EXTENSION)
	if not FileAccess.file_exists(path):
		return {"ok": false, "message": "Схема «%s» не найдена." % clean_name}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "message": "Не удалось открыть схему «%s»." % clean_name}
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {"ok": false, "message": "Файл схемы «%s» повреждён." % clean_name}
	var payload: Dictionary = parsed
	var entries_value: Variant = payload.get("blocks", [])
	if not (entries_value is Array):
		return {"ok": false, "message": "В схеме «%s» нет списка блоков." % clean_name}
	var entries: Array = entries_value
	if entries.is_empty():
		return {"ok": false, "message": "Схема «%s» пустая." % clean_name}
	if entries.size() > MAX_SCHEM_BLOCKS:
		return {
			"ok": false,
			"message": "Схема «%s» слишком большая (макс. %d блоков)." % [
				clean_name, MAX_SCHEM_BLOCKS,
			],
		}
	var size: Vector3i = Vector3i.ONE
	var size_value: Variant = payload.get("size", [])
	if size_value is Array and (size_value as Array).size() >= 3:
		var size_array: Array = size_value
		size = Vector3i(int(size_array[0]), int(size_array[1]), int(size_array[2]))
	return {
		"ok": true,
		"name": clean_name,
		"size": size,
		"blocks": entries,
	}

## Сервер: собирает список схем для браузера и отправляет инициатору.
func _send_schematic_library(requester: int) -> void:
	var names: Array[String] = list_schematics()
	var items: Array = []
	for name: String in names:
		var payload: Dictionary = _read_schematic_payload(name)
		if not bool(payload.get("ok", false)):
			continue
		var size_value: Variant = payload.get("size", Vector3i.ONE)
		var size: Vector3i = Vector3i.ONE
		if size_value is Vector3i:
			size = size_value
		var entries: Array = payload.get("blocks", [])
		# Миниатюра не должна быть тяжёлой: берём не более 1500 блоков
		# равномерной выборкой по списку.
		var preview_limit: int = 1500
		var stride: int = maxi(1, int(ceil(float(entries.size()) / float(preview_limit))))
		var preview: Array = []
		var index: int = 0
		while index < entries.size():
			var entry_value: Variant = entries[index]
			index += stride
			if not (entry_value is Dictionary):
				continue
			var entry: Dictionary = entry_value
			var position_value: Variant = entry.get("p", [])
			if not (position_value is Array):
				continue
			var position: Array = position_value
			if position.size() < 3:
				continue
			preview.append({
				"p": [int(position[0]), int(position[1]), int(position[2])],
				"id": str(entry.get("id", "")),
			})
		items.append({
			"name": str(payload.get("name", name)),
			"size": [size.x, size.y, size.z],
			"count": entries.size(),
			"blocks": preview,
		})
	_deliver_schematic_library(requester, items)

## Отдаёт готовый список схем инициатору: локально или RPC.
func _deliver_schematic_library(requester: int, items: Array) -> void:
	if requester == multiplayer.get_unique_id():
		schematic_library_received.emit(items)
	else:
		_schem_library_result_rpc.rpc_id(requester, items)

## Сервер: читает схемы набора и возвращает готовые payload'ы.
func _stamp_load_payloads(entries: Array) -> Dictionary:
	var payloads: Array = []
	var missing: Array[String] = []
	for entry_value: Variant in entries:
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		var name: String = _sanitize_schematic_name(str(entry.get("name", "")))
		if name == "":
			continue
		var payload: Dictionary = _read_schematic_payload(name)
		if not bool(payload.get("ok", false)):
			missing.append(name)
			continue
		var size: Vector3i = Vector3i.ONE
		var size_value: Variant = payload.get("size", Vector3i.ONE)
		if size_value is Vector3i:
			size = size_value
		var pivot_value: Variant = entry.get("pivot", Vector3i.ZERO)
		var pivot: Vector3i = Vector3i(int(size.x / 2), 0, int(size.z / 2))
		if pivot_value is Vector3i:
			pivot = pivot_value
		elif pivot_value is Vector3:
			pivot = Vector3i(pivot_value)
		payload["size"] = size
		payload["pivot"] = pivot
		payload["chance"] = clampf(float(entry.get("chance", 1.0)), 0.0, 1.0)
		payloads.append(payload)
	return {"payloads": payloads, "missing": missing}

## Минимальное расстояние между точками: не меньше spacing и не меньше
## диаметра описанной окружности самой крупной схемы. Радиус считается от
## точки привязки до дальнего угла схемы, поэтому схемы с любым pivot и
## поворотом не пересекаются друг с другом.
func _stamp_min_distance(payloads: Array, spacing: float) -> float:
	var max_radius: float = 0.0
	for payload_value: Variant in payloads:
		if not (payload_value is Dictionary):
			continue
		var payload: Dictionary = payload_value
		var size: Vector3i = Vector3i(payload.get("size", Vector3i.ONE))
		var pivot: Vector3i = Vector3i(payload.get("pivot", Vector3i.ZERO))
		var max_x: int = maxi(size.x - 1, 1)
		var max_z: int = maxi(size.z - 1, 1)
		var corners: Array[Vector2i] = [
			Vector2i(0, 0),
			Vector2i(max_x, 0),
			Vector2i(0, max_z),
			Vector2i(max_x, max_z),
		]
		for corner: Vector2i in corners:
			var dx: float = float(corner.x - pivot.x)
			var dz: float = float(corner.y - pivot.z)
			max_radius = maxf(max_radius, sqrt(dx * dx + dz * dz))
	return maxf(spacing, ceil(max_radius * 2.0) + 1.0)

## Есть ли уже точка ближе min_squared по XZ (высота не важна: схемы
## не должны пересекаться в плане).
func _stamp_has_nearby(points: Array, point: Vector3i, min_squared: float) -> bool:
	for other_value: Variant in points:
		if not (other_value is Vector3i):
			continue
		var other: Vector3i = other_value
		var dx: float = float(point.x - other.x)
		var dz: float = float(point.z - other.z)
		if dx * dx + dz * dz < min_squared:
			return true
	return false

## Подбирает точку для ячейки сетки: пробует случайные смещения, затем базу.
## Возвращает Vector3i или null, если все варианты слишком близко к соседям.
func _stamp_make_site(center: Vector3i, base_x: float, base_z: float,
		cell: float, random_offset: bool, snap_to_ground: bool,
		accepted: Array, min_squared: float,
		rng: RandomNumberGenerator) -> Variant:
	var offsets: Array[Vector2] = []
	if random_offset:
		var jitter: float = cell * 0.22
		for i: int in 3:
			offsets.append(Vector2(
				rng.randf_range(-jitter, jitter),
				rng.randf_range(-jitter, jitter)
			))
	offsets.append(Vector2.ZERO)
	for offset: Vector2 in offsets:
		var block_x: int = roundi(base_x + offset.x)
		var block_z: int = roundi(base_z + offset.y)
		var surface_y: int = _stamp_surface_y(center, block_x, block_z, snap_to_ground)
		var candidate: Vector3i = Vector3i(block_x, surface_y, block_z)
		if not _stamp_has_nearby(accepted, candidate, min_squared):
			return candidate
	return null

## Сервер: добавляет точки в круге, пропуская близкие к уже стоящим.
## Сами схемы не ставятся — только копятся точки до подтверждения.
func _stamp_add_area_on_server(center: Vector3i, radius: int, entries: Array,
		settings: Dictionary, snapshot: Dictionary, requester: int) -> void:
	var loaded: Dictionary = _stamp_load_payloads(entries)
	var payloads: Array = loaded.get("payloads", [])
	var missing: Array[String] = loaded.get("missing", [])
	if payloads.is_empty():
		_deliver_stamp_points(
			requester, _stamp_pending.get(requester, []),
			"Схемы не найдены в серверной папке схем."
		)
		return
	var spacing: float = clampf(float(settings.get("spacing", 6)), 1.0, 256.0)
	var min_distance: float = _stamp_min_distance(payloads, spacing)
	# Ячейка сетки на 1 блок больше минимума: округление координат не должно
	# делать соседние точки ближе минимума.
	var cell: float = min_distance + 1.0
	var density: float = clampf(float(settings.get("density", 1.0)), 0.0, 1.0)
	var random_offset: bool = bool(settings.get("random_offset", true))
	var snap_to_ground: bool = bool(settings.get("snap_to_ground", true))
	var selection_snapshot: Dictionary = snapshot.get("selection", {"type": "none"})

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var seed_value: int = int(settings.get("seed", 0))
	if seed_value == 0:
		rng.randomize()
	else:
		rng.seed = seed_value

	var accepted: Array = []
	for point_value: Variant in _stamp_pending.get(requester, []):
		if point_value is Vector3i:
			accepted.append(point_value)
	var existing_count: int = accepted.size()
	var min_squared: float = min_distance * min_distance
	var start_x: float = float(center.x - radius)
	var start_z: float = float(center.z - radius)
	var steps: int = int(floor(float(radius * 2) / cell)) + 1
	var radius_squared: float = float(radius * radius)
	var added: int = 0

	var gx: int = 0
	while gx <= steps:
		var gz: int = 0
		while gz <= steps:
			if accepted.size() >= MAX_STAMP_SITES:
				break
			var base_x: float = start_x + cell * (float(gx) + 0.5)
			var base_z: float = start_z + cell * (float(gz) + 0.5)
			var base_dx: float = base_x - float(center.x)
			var base_dz: float = base_z - float(center.z)
			var inside: bool = base_dx * base_dx + base_dz * base_dz <= radius_squared + 0.25
			gz += 1
			if not inside:
				continue
			if density < 1.0 and rng.randf() > density:
				continue
			var candidate: Variant = _stamp_make_site(
				center, base_x, base_z, cell, random_offset, snap_to_ground,
				accepted, min_squared, rng
			)
			if not (candidate is Vector3i):
				continue
			if not is_pos_in_selection(candidate, selection_snapshot):
				continue
			accepted.append(candidate)
			added += 1
		gx += 1
		if accepted.size() >= MAX_STAMP_SITES:
			break

	# Радиус меньше шага сетки: сетка не даёт ни одной клетки, поэтому
	# пробуем одну точку в центре клика (если она не мешает старым точкам).
	if added == 0 and cell > float(radius * 2):
		var center_y: int = _stamp_surface_y(center, center.x, center.z, snap_to_ground)
		var center_point: Vector3i = Vector3i(center.x, center_y, center.z)
		if is_pos_in_selection(center_point, selection_snapshot):
			if not _stamp_has_nearby(accepted, center_point, min_squared):
				accepted.append(center_point)
				added = 1

	if accepted.is_empty():
		_stamp_pending.erase(requester)
	else:
		_stamp_pending[requester] = accepted

	var total: int = accepted.size()
	var message: String = ""
	if added <= 0:
		message = "Новых точек нет: область слишком близко к уже добавленным. Всего точек: %d." % total
	elif existing_count == 0:
		message = "Добавлено точек: %d." % total
	else:
		message = "Добавлено точек: %d. Всего точек: %d." % [added, total]
	if not missing.is_empty():
		message += " Не найдены: %s." % ", ".join(missing)
	_deliver_stamp_points(requester, accepted, message)

## Для штампа фильтр — это условие «можно ли поставить схему в этой точке»,
## а не маска отдельных блоков. Проверяем точку спавна и опорный блок под
## ней: так работают «Свой блок», «Снизу», «Рядом» и «Только поверхность».
func _stamp_filter_allows_site(site: Vector3i, filter: Dictionary) -> bool:
	if not bool(filter.get("enabled", false)):
		return true
	if _passes_filter(site, filter, false):
		return true
	return _passes_filter(site + Vector3i.DOWN, filter, false)

## Сервер: расставляет схемы во всех накопленных точках. Фильтр проверяется
## один раз на точку спавна: если условие выполнено, ставится вся схема
## целиком. Палитра и выделение продолжают действовать через _apply_ops,
## история отмены пишется там же.
func _stamp_confirm_on_server(entries: Array, settings: Dictionary,
		snapshot: Dictionary, requester: int) -> void:
	var sites: Array = _stamp_pending.get(requester, [])
	if sites.is_empty():
		_finish_world_edit_request(
			requester, false,
			"Нет точек штампа: сначала добавьте области ЛКМ.", {}
		)
		return
	var loaded: Dictionary = _stamp_load_payloads(entries)
	var payloads: Array = loaded.get("payloads", [])
	var missing: Array[String] = loaded.get("missing", [])
	if payloads.is_empty():
		_finish_world_edit_request(
			requester, false, "Схемы не найдены в серверной папке схем.", {}
		)
		return

	# Страховка: если набор схем или настройки изменились после добавления
	# областей, выкидываем точки, которые теперь стоят слишком близко.
	var spacing: float = clampf(float(settings.get("spacing", 6)), 1.0, 256.0)
	var min_distance: float = _stamp_min_distance(payloads, spacing)
	var min_squared: float = min_distance * min_distance
	var spaced_sites: Array = []
	for site_value: Variant in sites:
		if not (site_value is Vector3i):
			continue
		var site: Vector3i = site_value
		if _stamp_has_nearby(spaced_sites, site, min_squared):
			continue
		spaced_sites.append(site)
	if spaced_sites.is_empty():
		_finish_world_edit_request(
			requester, false,
			"Точки стоят слишком близко для выбранных схем. Увеличьте расстояние или добавьте области заново.",
			{}
		)
		return
	sites = spaced_sites

	var random_yaw: bool = bool(settings.get("random_yaw", true))
	var random_flip: bool = bool(settings.get("random_flip", false))
	var keep_existing: bool = bool(settings.get("keep_existing", true))
	var filter_snapshot: Dictionary = snapshot.get("filter", {})

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var seed_value: int = int(settings.get("seed", 0))
	if seed_value == 0:
		rng.randomize()
	else:
		rng.seed = seed_value

	var ops: Array = []
	var placed_cells: Dictionary = {}
	var placed_sites: int = 0
	var skipped_by_filter: int = 0
	for site_value: Variant in sites:
		if not (site_value is Vector3i):
			continue
		var site: Vector3i = site_value
		# Фильтр — разрешение поставить схему в этой точке, а не маска
		# отдельных блоков: при успехе ставится вся схема целиком.
		if not _stamp_filter_allows_site(site, filter_snapshot):
			skipped_by_filter += 1
			continue
		var payload: Dictionary = _pick_stamp_payload(payloads, rng)
		if payload.is_empty():
			continue
		var yaw: int = 0
		if random_yaw:
			var yaw_index: int = rng.randi_range(0, 3)
			yaw = yaw_index * 90
		var flip_x: bool = random_flip and rng.randi_range(0, 1) == 1
		var flip_z: bool = random_flip and rng.randi_range(0, 1) == 1
		var pivot: Vector3i = Vector3i(payload.get("pivot", Vector3i.ZERO))
		var entries_value: Variant = payload.get("blocks", [])
		if not (entries_value is Array):
			continue
		var schematic_entries: Array = entries_value
		var site_blocks: int = 0
		for block_value: Variant in schematic_entries:
			if not (block_value is Dictionary):
				continue
			var block: Dictionary = block_value
			var position_value: Variant = block.get("p", [])
			if not (position_value is Array):
				continue
			var position: Array = position_value
			if position.size() < 3:
				continue
			var local: Vector3i = Vector3i(
				int(position[0]), int(position[1]), int(position[2])
			)
			var block_id: String = _normalize_id(str(block.get("id", "")))
			if block_id == "air" or not BlockRegistry.blocks.has(block_id):
				continue
			var offset: Vector3i = _stamp_transform_local(
				local, pivot, yaw, flip_x, flip_z
			)
			var world_pos: Vector3i = site + offset
			if keep_existing:
				if placed_cells.has(world_pos):
					continue
				if _normalize_id(_get_block_id_at(world_pos)) != "air":
					continue
			var rotation: Vector3 = Vector3.UP
			var rotation_value: Variant = block.get("r", [])
			if rotation_value is Array and (rotation_value as Array).size() >= 3:
				var rotation_array: Array = rotation_value
				rotation = Vector3(
					float(rotation_array[0]),
					float(rotation_array[1]),
					float(rotation_array[2])
				)
			rotation = _stamp_rotate_rotation(
				_stamp_mirror_rotation(rotation, flip_x, flip_z), yaw
			)
			ops.append({
				"pos": world_pos,
				"id": block_id,
				"rot": rotation,
				"ignore_filter": true,
			})
			placed_cells[world_pos] = true
			site_blocks += 1
			if ops.size() > MAX_STAMP_BLOCKS:
				_finish_world_edit_request(
					requester, false,
					"Слишком много блоков для штампа (макс. %d)." % MAX_STAMP_BLOCKS, {}
				)
				return
		if site_blocks > 0:
			placed_sites += 1

	if ops.is_empty():
		var empty_message: String = "Схемы не поместились: все клетки уже заняты."
		if skipped_by_filter > 0:
			empty_message = "Фильтр не разрешил поставить схему ни в одной точке."
		_finish_world_edit_request(
			requester, false, empty_message + " Точки сохранены.", {}
		)
		return

	var written: int = _apply_ops(ops, snapshot)
	if written <= 0:
		_finish_world_edit_request(
			requester, false,
			"Штамп не поставил ни одного блока: проверьте выделение. Точки сохранены.", {}
		)
		return

	_stamp_pending.erase(requester)
	_deliver_stamp_points(requester, [], "")
	var message: String = "Штамп: схем — %d, блоков — %d." % [
		placed_sites, written,
	]
	if skipped_by_filter > 0:
		message += " Пропущено по фильтру: %d." % skipped_by_filter
	if not missing.is_empty():
		message += " Не найдены: %s." % ", ".join(missing)
	_finish_world_edit_request(requester, true, message, {})

## Сервер: очищает неподтверждённые точки игрока.
func _stamp_clear_on_server(requester: int) -> void:
	_stamp_pending.erase(requester)
	_deliver_stamp_points(requester, [], "Точки штампа очищены.")

## Отдаёт список точек инициатору: локально (хост) или RPC клиенту.
func _deliver_stamp_points(requester: int, points: Array, message: String) -> void:
	if requester == multiplayer.get_unique_id():
		_set_stamp_points(points)
		if message != "":
			_emit_status(message)
	else:
		_stamp_points_result_rpc.rpc_id(requester, points, message)

## Создаёт контейнер и общий меш-маркер для точек штампа.
## Маркеры видны сквозь блоки, поэтому точки легко найти на поверхности.
func _create_stamp_markers() -> void:
	_stamp_marker_root = Node3D.new()
	_stamp_marker_root.name = "StampPointMarkers"
	add_child(_stamp_marker_root)

	_stamp_marker_mesh = BoxMesh.new()
	_stamp_marker_mesh.size = Vector3(0.24, STAMP_MARKER_HEIGHT, 0.24)

	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.72, 0.12, 0.85)
	material.no_depth_test = true
	material.render_priority = 4
	material.cull_mode = BaseMaterial3D.CULL_DISABLED

	_stamp_multimesh_instance = MultiMeshInstance3D.new()
	_stamp_multimesh_instance.name = "StampPoints"
	_stamp_multimesh_instance.material_override = material
	_stamp_multimesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stamp_multimesh_instance.multimesh = MultiMesh.new()
	_stamp_marker_root.add_child(_stamp_multimesh_instance)
	_update_stamp_markers()

## Обновляет столбики-маркеры по текущему набору точек.
func _update_stamp_markers() -> void:
	if not is_instance_valid(_stamp_multimesh_instance):
		return
	var multimesh: MultiMesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _stamp_marker_mesh
	multimesh.instance_count = _stamp_points.size()
	for index: int in range(_stamp_points.size()):
		var point_value: Variant = _stamp_points[index]
		if not (point_value is Vector3i):
			continue
		var point: Vector3i = point_value
		var origin: Vector3 = Vector3(point) + Vector3(
			0.5, STAMP_MARKER_HEIGHT * 0.5 + 0.15, 0.5
		)
		multimesh.set_instance_transform(
			index, Transform3D(Basis.IDENTITY, origin)
		)
	_stamp_multimesh_instance.multimesh = multimesh
	_stamp_multimesh_instance.visible = _stamp_points.size() > 0

## Применяет новый набор точек на клиенте: маркеры + сигнал интерфейсу.
func _set_stamp_points(points: Array) -> void:
	_stamp_points = points.duplicate()
	_update_stamp_markers()
	stamp_points_updated.emit(_stamp_points.duplicate())

## Выбирает схему по весам (поле chance у каждой схемы).
func _pick_stamp_payload(payloads: Array, rng: RandomNumberGenerator) -> Dictionary:
	var total: float = 0.0
	for payload_value: Variant in payloads:
		if payload_value is Dictionary:
			var payload: Dictionary = payload_value
			total += maxf(float(payload.get("chance", 1.0)), 0.0)
	if total <= 0.0:
		return {}
	var roll: float = rng.randf() * total
	var accumulated: float = 0.0
	for payload_value: Variant in payloads:
		if not (payload_value is Dictionary):
			continue
		var payload: Dictionary = payload_value
		accumulated += maxf(float(payload.get("chance", 1.0)), 0.0)
		if roll <= accumulated:
			return payload
	var last_value: Variant = payloads[payloads.size() - 1]
	if last_value is Dictionary:
		var last: Dictionary = last_value
		return last
	return {}

## Смещение блока схемы относительно точки привязки: случайное отражение
## по X/Z вокруг точки привязки и поворот на 0/90/180/270° вокруг оси Y.
func _stamp_transform_local(local: Vector3i, pivot: Vector3i,
		yaw: int, flip_x: bool, flip_z: bool) -> Vector3i:
	var dx: int = local.x - pivot.x
	var dz: int = local.z - pivot.z
	if flip_x:
		dx = -dx
	if flip_z:
		dz = -dz
	var dy: int = local.y - pivot.y
	match yaw:
		90:
			return Vector3i(dz, dy, -dx)
		180:
			return Vector3i(-dx, dy, -dz)
		270:
			return Vector3i(-dz, dy, dx)
		_:
			return Vector3i(dx, dy, dz)

## Отражение вектора ориентации блока (лестницы, двери) вместе со схемой.
func _stamp_mirror_rotation(rotation: Vector3, flip_x: bool, flip_z: bool) -> Vector3:
	var result: Vector3 = rotation
	if flip_x:
		result.x = -result.x
	if flip_z:
		result.z = -result.z
	return result

## Поворот вектора ориентации блока вместе со схемой.
func _stamp_rotate_rotation(rotation: Vector3, yaw: int) -> Vector3:
	match yaw:
		90:
			return Vector3(rotation.z, rotation.y, -rotation.x)
		180:
			return Vector3(-rotation.x, rotation.y, -rotation.z)
		270:
			return Vector3(-rotation.z, rotation.y, rotation.x)
		_:
			return rotation

## Ищет поверхность под точкой штампа: поднимается над кликнутым блоком
## и опускается до первого твёрдого блока. Без snap возвращает Y клика.
func _stamp_surface_y(center: Vector3i, x: int, z: int, snap: bool) -> int:
	if not snap:
		return center.y
	var probe: int = center.y
	var guard: int = 0
	while guard < 16 and _stamp_is_solid(Vector3i(x, probe, z)):
		probe += 1
		guard += 1
	for depth: int in range(0, STAMP_SCAN_DEPTH):
		if _stamp_is_solid(Vector3i(x, probe - depth, z)):
			return probe - depth + 1
	return probe

## Есть ли в клетке твёрдый блок (учитывая незагруженные чанки как воздух).
func _stamp_is_solid(pos: Vector3i) -> bool:
	var block_id: String = _normalize_id(_get_block_id_at(pos))
	return block_id != "air"

## Загружает схему из файла сервера, ставит блоки в origin и возвращает
## клиенту готовое выделение-куб.
func _load_schematic_on_server(name: String, origin: Vector3i, requester: int) -> void:
	var path: String = get_schem_dir().path_join(name + SCHEM_EXTENSION)
	if not FileAccess.file_exists(path):
		_finish_world_edit_request(
			requester, false, "Схема «%s» не найдена." % name, {}
		)
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		_finish_world_edit_request(
			requester, false, "Не удалось открыть схему «%s»." % name, {}
		)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		_finish_world_edit_request(
			requester, false, "Файл схемы «%s» повреждён." % name, {}
		)
		return

	var payload: Dictionary = parsed
	var entries_value: Variant = payload.get("blocks", [])
	if not (entries_value is Array):
		_finish_world_edit_request(
			requester, false, "В схеме «%s» нет списка блоков." % name, {}
		)
		return
	var entries: Array = entries_value
	if entries.is_empty():
		_finish_world_edit_request(
			requester, false, "Схема «%s» пустая." % name, {}
		)
		return
	if entries.size() > MAX_SCHEM_BLOCKS:
		_finish_world_edit_request(
			requester, false, "Схема «%s» слишком большая (макс. %d блоков)." % [name, MAX_SCHEM_BLOCKS], {}
		)
		return

	var blocks: Dictionary = {}
	var min_pos: Vector3i = Vector3i(2_147_483_647, 2_147_483_647, 2_147_483_647)
	var max_pos: Vector3i = Vector3i(-2_147_483_648, -2_147_483_648, -2_147_483_648)
	for entry_value: Variant in entries:
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		var position_value: Variant = entry.get("p", [])
		if not (position_value is Array) or (position_value as Array).size() < 3:
			continue
		var position: Array = position_value
		var block_id: String = _normalize_id(str(entry.get("id", "")))
		if block_id == "air" or not BlockRegistry.blocks.has(block_id):
			continue
		var rotation: Vector3 = Vector3.UP
		var rotation_value: Variant = entry.get("r", [])
		if rotation_value is Array and (rotation_value as Array).size() >= 3:
			var rotation_array: Array = rotation_value
			rotation = Vector3(
				float(rotation_array[0]),
				float(rotation_array[1]),
				float(rotation_array[2])
			)
		var world_pos: Vector3i = origin + Vector3i(
			int(position[0]), int(position[1]), int(position[2])
		)
		blocks[world_pos] = {"id": block_id, "rot": rotation}
		min_pos.x = mini(min_pos.x, world_pos.x)
		min_pos.y = mini(min_pos.y, world_pos.y)
		min_pos.z = mini(min_pos.z, world_pos.z)
		max_pos.x = maxi(max_pos.x, world_pos.x)
		max_pos.y = maxi(max_pos.y, world_pos.y)
		max_pos.z = maxi(max_pos.z, world_pos.z)

	if blocks.is_empty():
		_finish_world_edit_request(
			requester, false, "В схеме «%s» нет допустимых блоков." % name, {}
		)
		return

	var previous: Dictionary = {}
	for pos: Vector3i in blocks.keys():
		previous[pos] = {
			"id": _normalize_id(_get_block_id_at(pos)),
			"rot": _get_block_rotation_at(pos),
		}
	var record_history: bool = previous.size() <= MAX_HISTORY_BLOCKS
	var cache: Dictionary = {}
	var written: Dictionary = {}
	for pos: Vector3i in blocks.keys():
		var data: Dictionary = blocks[pos]
		var rotation: Vector3 = Vector3(data.get("rot", Vector3.UP))
		var block_id: String = str(data.get("id", "air"))
		_set_block_world(cache, pos, block_id, rotation)
		written[pos] = {"id": block_id, "rot": rotation}
	_rebuild_all(cache)
	if record_history:
		_record_history_step(previous, written)

	var new_selection: Dictionary = {"type": "rect", "min": min_pos, "max": max_pos}
	_finish_world_edit_request(
		requester,
		true,
		"Схема «%s» загружена: %d блоков." % [name, blocks.size()],
		new_selection
	)

## Поворот/отражение: сервер читает блоки, применяет преобразование,
## пишет историю и возвращает инициатору новое выделение.
func _apply_selection_transform_on_server(action: String, param: int,
		source: Dictionary, requester: int) -> void:
	var collected: Dictionary = _collect_selection_blocks(source)
	if not bool(collected.get("ok", false)):
		_finish_world_edit_request(
			requester, false, str(collected.get("message", "Не удалось изменить выделение.")), {}
		)
		return

	var blocks: Dictionary = collected.get("blocks", {})
	var min_pos: Vector3i = Vector3i(collected.get("min", Vector3i.ZERO))
	var max_pos: Vector3i = Vector3i(collected.get("max", Vector3i.ZERO))
	# Поворот/отражение считаем в границах самого выделения, а не в тесных
	# границах непустых блоков: иначе разреженная постройка «сжималась» бы
	# и поворот шёл вокруг её собственного центра, а не вокруг выделения.
	var bounds: Dictionary = get_selection_bounds(source)
	if not bounds.is_empty():
		min_pos = Vector3i(bounds.get("min", min_pos))
		max_pos = Vector3i(bounds.get("max", max_pos))
		# У лассо-«драпировки» границы по Y намеренно раздуты; для
		# преобразования берём реальный диапазон блоков.
		if str(source.get("type", "")) == "poly" and bool(source.get("full_height", false)):
			var tight_min: Vector3i = Vector3i(collected.get("min", min_pos))
			var tight_max: Vector3i = Vector3i(collected.get("max", max_pos))
			min_pos.y = tight_min.y
			max_pos.y = tight_max.y
	var size: Vector3i = max_pos - min_pos + Vector3i.ONE

	var destination: Dictionary = {}
	for pos: Vector3i in blocks.keys():
		var data: Dictionary = blocks[pos]
		var dest: Vector3i = _transform_position(pos, action, param, min_pos, size)
		var rotation: Vector3 = _transform_rotation(
			Vector3(data.get("rot", Vector3.UP)), action, param
		)
		destination[dest] = {"id": str(data.get("id", "air")), "rot": rotation}

	var previous: Dictionary = {}
	for pos: Vector3i in blocks.keys():
		if not previous.has(pos):
			previous[pos] = {
				"id": _normalize_id(_get_block_id_at(pos)),
				"rot": _get_block_rotation_at(pos),
			}
	for pos: Vector3i in destination.keys():
		if not previous.has(pos):
			previous[pos] = {
				"id": _normalize_id(_get_block_id_at(pos)),
				"rot": _get_block_rotation_at(pos),
			}

	var record_history: bool = previous.size() <= MAX_HISTORY_BLOCKS
	var cache: Dictionary = {}
	var written: Dictionary = {}
	for pos: Vector3i in blocks.keys():
		if destination.has(pos):
			continue
		_set_block_world(cache, pos, "air", Vector3.UP)
		written[pos] = {"id": "air", "rot": Vector3.UP}
	for pos: Vector3i in destination.keys():
		var data: Dictionary = destination[pos]
		var rotation: Vector3 = Vector3(data.get("rot", Vector3.UP))
		var block_id: String = str(data.get("id", "air"))
		_set_block_world(cache, pos, block_id, rotation)
		written[pos] = {"id": block_id, "rot": rotation}
	_rebuild_all(cache)
	if record_history:
		_record_history_step(previous, written)

	var new_selection: Dictionary = {"type": "rect", "min": min_pos, "max": max_pos}
	var message: String
	if action == "rotate":
		new_selection["max"] = min_pos + Vector3i(size.z - 1, size.y - 1, size.x - 1)
		message = "Выделение повернуто на %+d° вокруг оси Y." % (90 if param > 0 else -90)
	else:
		var axis_name: String = "X"
		if param == 1:
			axis_name = "Y"
		elif param == 2:
			axis_name = "Z"
		message = "Выделение отражено по оси %s." % axis_name
	_finish_world_edit_request(requester, true, message, new_selection)

## Координата блока после поворота/отражения внутри прямоугольника выделения.
func _transform_position(pos: Vector3i, action: String, param: int,
		min_pos: Vector3i, size: Vector3i) -> Vector3i:
	var rel: Vector3i = pos - min_pos
	if action == "rotate":
		if param > 0:
			return min_pos + Vector3i(rel.z, rel.y, size.x - 1 - rel.x)
		return min_pos + Vector3i(size.z - 1 - rel.z, rel.y, rel.x)
	if action == "mirror":
		if param == 0:
			rel.x = size.x - 1 - rel.x
		elif param == 1:
			rel.y = size.y - 1 - rel.y
		else:
			rel.z = size.z - 1 - rel.z
		return min_pos + rel
	return pos

## Поворот/отражение ориентации блока (нормали или поворота model-блока).
func _transform_rotation(rotation: Vector3, action: String, param: int) -> Vector3:
	if rotation.length_squared() < 0.01:
		return rotation
	var result: Vector3 = rotation
	if action == "rotate":
		if param > 0:
			result = Vector3(rotation.z, rotation.y, -rotation.x)
		else:
			result = Vector3(-rotation.z, rotation.y, rotation.x)
	elif action == "mirror":
		if param == 0:
			result.x = -result.x
		elif param == 1:
			result.y = -result.y
		else:
			result.z = -result.z
	return Vector3(_vector_to_cardinal(result))

## Отправляет результат операции инициатору: локально или RPC.
func _finish_world_edit_request(requester: int, ok: bool, message: String,
		new_selection: Dictionary) -> void:
	if requester == multiplayer.get_unique_id():
		if not new_selection.is_empty():
			selection = new_selection.duplicate(true)
			selection_changed.emit()
		_emit_status(message)
		ChatManager._message(message)
	else:
		_schem_result_rpc.rpc_id(requester, ok, message, new_selection)

## Сообщение в интерфейс WorldEdit.
func _emit_status(text: String) -> void:
	status_message.emit(text)

## Приводит имя схемы к безопасному имени файла (без пути и расширения).
func _sanitize_schematic_name(name: String) -> String:
	var clean: String = name.strip_edges()
	if clean.to_lower().ends_with(SCHEM_EXTENSION):
		clean = clean.substr(0, clean.length() - SCHEM_EXTENSION.length()).strip_edges()
	for ch: String in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		clean = clean.replace(ch, "_")
	clean = clean.replace("..", "_").strip_edges()
	clean = clean.trim_suffix(".")
	if clean.length() > 80:
		clean = clean.substr(0, 80).strip_edges()
	if clean == "" or clean == ".":
		return ""
	return clean

## Результат операции со схемой/преобразованием на клиенте.
@rpc("authority", "reliable")
func _schem_result_rpc(ok: bool, message: String, new_selection: Dictionary) -> void:
	if not ok and message.is_empty():
		message = "Не удалось выполнить операцию."
	if not new_selection.is_empty():
		selection = new_selection.duplicate(true)
		selection_changed.emit()
	_emit_status(message)
	ChatManager._message(message)

## Ctrl+Z — отмена, Ctrl+Y — повтор. Не перехватываем, если фокус в поле
## ввода: тогда событие до нас не доходит.
func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null:
		return
	if not key.pressed or key.echo or not key.ctrl_pressed:
		return
	if key.keycode == KEY_Z or key.physical_keycode == KEY_Z:
		undo()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_Y or key.physical_keycode == KEY_Y:
		redo()
		get_viewport().set_input_as_handled()

# ============================================================
#  RPC-обёртки (сервер выполняет)
# ============================================================

## RPC установки одного блока. Выполняется только на сервере.
@rpc("any_peer", "call_local", "reliable")
func _set_block_rpc(world_pos: Vector3i, block_id: String, rotation: Vector3,
		sel: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	_dispatch(_ops_set_block.bind(world_pos, block_id, rotation), sel)

## RPC сферы. Расчёт идёт в потоке.
@rpc("any_peer", "call_local", "reliable")
func _sphere_rpc(center: Vector3, radius: float, block_id: String,
		hollow: bool, thickness: int, rotation: Vector3, sel: Dictionary) -> void:
	_dispatch(_ops_sphere.bind(center, radius, block_id, hollow, thickness, rotation), sel)

## RPC кисти. Пишет только существующие блоки (solid_only), воздух не трогает.
@rpc("any_peer", "call_local", "reliable")
func _brush_rpc(center: Vector3, radius: float, block_id: String,
		sel: Dictionary) -> void:
	if radius <= 0.0:
		return
	if radius > float(MAX_BRUSH_RADIUS):
		push_warning("world_edit.brush: radius too large (%d), abort" % int(radius))
		return
	_dispatch(_ops_brush_sphere.bind(center, radius, block_id), sel)

## RPC кисти с интерполяцией между двумя точками за кадр.
@rpc("any_peer", "call_local", "reliable")
func _brush_stroke_rpc(from_center: Vector3, to_center: Vector3, radius: float,
		block_id: String, sel: Dictionary) -> void:
	if radius <= 0.0:
		return
	if radius > float(MAX_BRUSH_RADIUS):
		push_warning("world_edit.brush_stroke: radius too large (%d), abort" % int(radius))
		return
	_dispatch(_ops_brush_stroke.bind(from_center, to_center, radius, block_id), sel)

## RPC цилиндра. Расчёт идёт в потоке.
@rpc("any_peer", "call_local", "reliable")
func _cylinder_rpc(center: Vector3, radius: float, height: int, block_id: String,
		hollow: bool, thickness: int, rotation: Vector3, sel: Dictionary) -> void:
	_dispatch(_ops_cylinder.bind(center, radius, height, block_id, hollow, thickness, rotation), sel)

## RPC куба. Расчёт идёт в потоке.
@rpc("any_peer", "call_local", "reliable")
func _cube_rpc(point_a: Vector3, point_b: Vector3, block_id: String,
		hollow: bool, thickness: int, rotation: Vector3, sel: Dictionary) -> void:
	_dispatch(_ops_cube.bind(point_a, point_b, block_id, hollow, thickness, rotation), sel)

## RPC сглаживания по цилиндру. Снимок соседей собирается в главном потоке, расчёт — в потоке.
@rpc("any_peer", "call_local", "reliable")
func _smooth_cylinder_rpc(center: Vector3, radius: float, height: int,
		strength: int, radius_neighbors: int, sel: Dictionary) -> void:
	_prepare_smooth(center, radius, height, strength, radius_neighbors, sel)

## RPC скульптинга. Поверхность собирается в главном потоке, расчёт — в потоке.
@rpc("any_peer", "call_local", "reliable")
func _sculpt_rpc(center: Vector3, radius: float, depth: int, strength: int,
		invert: bool, normal: Vector3, sel: Dictionary) -> void:
	_prepare_sculpt(center, radius, depth, strength, invert, normal, sel)

## RPC скального инструмента.
@rpc("any_peer", "call_local", "reliable")
func _rock_rpc(center: Vector3, radius: float, amplitude: int, scale: float,
		smoothing: int, seed_value: int, block_id: String, sel: Dictionary) -> void:
	_prepare_rock(center, radius, amplitude, scale, smoothing, seed_value, block_id, sel)

## RPC градиента.
@rpc("any_peer", "call_local", "reliable")
func _gradient_rpc(point_a: Vector3, point_b: Vector3, blocks: Array,
		mode: String, interpolation: String, sel: Dictionary) -> void:
	_prepare_gradient(point_a, point_b, blocks, mode, interpolation, sel)

## RPC генерации ландшафта. Расчёт идёт в потоке.
@rpc("any_peer", "call_local", "reliable")
func _terrain_rpc(center: Vector3i, radius: int, height: int, scale: float,
		octaves: int, seed_value: int, block_id: String, only_air: bool,
		sel: Dictionary) -> void:
	_dispatch(
		_ops_terrain.bind(center, radius, height, scale, octaves, seed_value,
			block_id, only_air),
		sel
	)

## RPC перемещения выделения. Каждый пир считает перенос по своему снимку
## чанков (данные синхронизированы), сервер при этом пишет историю.
@rpc("any_peer", "call_local", "reliable")
func _move_selection_rpc(offset: Vector3i, sel: Dictionary) -> void:
	_apply_selection_move(offset, sel)

## RPC сохранения схемы. Снимок выделения маленький, блоки читает сервер.
@rpc("any_peer", "reliable")
func _schem_save_rpc(name: String, source: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var requester: int = multiplayer.get_remote_sender_id()
	if requester == 0:
		requester = multiplayer.get_unique_id()
	_save_schematic_on_server(name, source, requester)

## RPC загрузки схемы: сервер читает файл и ставит блоки.
@rpc("any_peer", "reliable")
func _schem_load_rpc(name: String, origin: Vector3i) -> void:
	if not multiplayer.is_server():
		return
	var requester: int = multiplayer.get_remote_sender_id()
	if requester == 0:
		requester = multiplayer.get_unique_id()
	_load_schematic_on_server(name, origin, requester)

## RPC поворота/отражения выделения.
@rpc("any_peer", "reliable")
func _selection_transform_rpc(action: String, param: int, source: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var requester: int = multiplayer.get_remote_sender_id()
	if requester == 0:
		requester = multiplayer.get_unique_id()
	_apply_selection_transform_on_server(action, param, source, requester)

## RPC добавления области точек штампа: сервер копит точки, схемы пока не ставит.
@rpc("any_peer", "reliable")
func _stamp_add_rpc(center: Vector3i, radius: int, entries: Array,
		settings: Dictionary, snapshot: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var requester: int = multiplayer.get_remote_sender_id()
	if requester == 0:
		requester = multiplayer.get_unique_id()
	_stamp_add_area_on_server(center, radius, entries, settings, snapshot, requester)

## RPC подтверждения штампа: сервер расставляет схемы во всех накопленных точках.
@rpc("any_peer", "reliable")
func _stamp_confirm_rpc(entries: Array, settings: Dictionary,
		snapshot: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var requester: int = multiplayer.get_remote_sender_id()
	if requester == 0:
		requester = multiplayer.get_unique_id()
	_stamp_confirm_on_server(entries, settings, snapshot, requester)

## RPC очистки неподтверждённых точек штампа.
@rpc("any_peer", "reliable")
func _stamp_clear_rpc() -> void:
	if not multiplayer.is_server():
		return
	var requester: int = multiplayer.get_remote_sender_id()
	if requester == 0:
		requester = multiplayer.get_unique_id()
	_stamp_clear_on_server(requester)

## Клиент: сервер прислал набор точек штампа (и, возможно, сообщение).
@rpc("authority", "reliable")
func _stamp_points_result_rpc(points: Array, message: String) -> void:
	_set_stamp_points(points)
	if message != "":
		_emit_status(message)

## RPC запроса списка схем для браузера.
@rpc("any_peer", "reliable")
func _schem_library_rpc() -> void:
	if not multiplayer.is_server():
		return
	var requester: int = multiplayer.get_remote_sender_id()
	if requester == 0:
		requester = multiplayer.get_unique_id()
	_send_schematic_library(requester)

## Клиент: сервер прислал список схем.
@rpc("authority", "reliable")
func _schem_library_result_rpc(items: Array) -> void:
	schematic_library_received.emit(items)

# ============================================================
#  ПОТОКИ РАСЧЁТА
# ============================================================

## Главный поток: запускает расчёт операций в отдельном потоке.
## compute должен возвращать Array словарей {"pos": Vector3i, "id": String, "rot": Vector3}.
func _dispatch(compute: Callable, sel: Dictionary = {}) -> void:
	var thread: Thread = Thread.new()
	_compute_threads.append(thread)
	thread.start(_compute_worker.bind(thread, compute, sel))

## Тело потока: считает операции и возвращает их в главный поток.
func _compute_worker(thread: Thread, compute: Callable, sel: Dictionary) -> void:
	var ops: Array = compute.call()
	call_deferred("_on_compute_done", thread, ops, sel)

## Главный поток: применяет операции к чанкам и отправляет изменённые чанки на перестроение.
## Сервер только пишет блоки (перестроение у клиентов). Блоки вне выделения
## и не прошедшие фильтр пропускаются; палитра шума выбирает id по координате.
func _on_compute_done(thread: Thread, ops: Array, snapshot: Dictionary) -> void:
	thread.wait_to_finish()
	_compute_threads.erase(thread)
	_apply_ops(ops, snapshot)

## Применяет готовые операции. Возвращает число реально записанных блоков.
## Используется и фоновыми инструментами, и штампом схем. Все ограничения
## (выделение, фильтр, шумовая палитра) действуют здесь, в одном месте.
func _apply_ops(ops: Array, snapshot: Dictionary) -> int:
	var selection_snapshot: Dictionary = snapshot.get("selection", {"type": "none"})
	var filter_snapshot: Dictionary = snapshot.get("filter", {})
	var palette_snapshot: Dictionary = snapshot.get("palette", {})
	var palette_enabled: bool = bool(palette_snapshot.get("enabled", false))
	var record_history: bool = (
		multiplayer.is_server() and not bool(snapshot.get("history", false))
	)

	var cache: Dictionary = {}
	var previous: Dictionary = {}
	var written: Dictionary = {}
	var applied: int = 0
	for op: Dictionary in ops:
		var pos: Vector3i = op.get("pos", Vector3i.ZERO)
		if not is_pos_in_selection(pos, selection_snapshot):
			continue
		# Штамп проверяет фильтр один раз на точку спавна и ставит схему
		# целиком, поэтому его операции приходят с ignore_filter.
		if not bool(op.get("ignore_filter", false)):
			if not _passes_filter(pos, filter_snapshot, bool(op.get("surface_op", false))):
				continue
		if bool(op.get("solid_only", false)):
			if _normalize_id(_get_block_id_at(pos)) == "air":
				continue
		if bool(op.get("only_air", false)):
			if _normalize_id(_get_block_id_at(pos)) != "air":
				continue
		var block_id: String = str(op.get("id", "stone"))
		if bool(op.get("palette", true)) and palette_enabled:
			block_id = _pick_palette_block(pos, palette_snapshot, block_id)
		var rotation: Vector3 = Vector3(op.get("rot", Vector3.ZERO))
		if record_history and not previous.has(pos):
			previous[pos] = {
				"id": _normalize_id(_get_block_id_at(pos)),
				"rot": _get_block_rotation_at(pos),
			}
		_set_block_world(cache, pos, block_id, rotation)
		applied += 1
		if record_history:
			written[pos] = {"id": block_id, "rot": rotation}
	if not multiplayer.is_server():
		_rebuild_all(cache)

	if record_history:
		_record_history_step(previous, written)
	return applied

## Складывает шаг истории в стек отмены: обратные операции (undo) и прямые
## операции (redo). Шаги, где ничего не изменилось, не записываются;
## слишком большие шаги не запоминаются.
func _record_history_step(previous: Dictionary, written: Dictionary) -> void:
	var inverse: Array = []
	var forward: Array = []
	for pos: Vector3i in previous.keys():
		var old_data: Dictionary = previous[pos]
		var new_data: Dictionary = written.get(pos, {})
		var old_id: String = str(old_data.get("id", "air"))
		var new_id: String = str(new_data.get("id", ""))
		var old_rot: Vector3 = Vector3(old_data.get("rot", Vector3.UP))
		var new_rot: Vector3 = Vector3(new_data.get("rot", Vector3.ZERO))
		if old_id == new_id and old_rot == new_rot:
			continue
		inverse.append({
			"pos": pos,
			"id": old_id,
			"rot": old_rot,
			"palette": false,
		})
		forward.append({
			"pos": pos,
			"id": new_id,
			"rot": new_rot,
			"palette": false,
		})
	if inverse.is_empty() or inverse.size() > MAX_HISTORY_BLOCKS:
		return
	_undo_stack.append({"undo": inverse, "redo": forward})
	if _undo_stack.size() > MAX_HISTORY_STEPS:
		_undo_stack.pop_front()
	_redo_stack.clear()

## Формирует одну операцию записи блока.
## palette — можно ли подменять id шумовой палитрой.
## surface_op — операция сама работает по поверхности (sculpt/rock/smooth);
## для неё фильтр «только поверхность» не ограничивает запись в воздух.
func _make_op(pos: Vector3i, block_id: String, rotation: Vector3,
		palette: bool = true, surface_op: bool = false) -> Dictionary:
	return {
		"pos": pos,
		"id": block_id,
		"rot": rotation,
		"palette": palette,
		"surface_op": surface_op,
	}

# ============================================================
#  РАСЧЁТ ФИГУР (чистые данные, без нод; выполняется в потоках)
# ============================================================

## Операция для одного блока.
func _ops_set_block(world_pos: Vector3i, block_id: String, rotation: Vector3) -> Array:
	return [_make_op(world_pos, block_id, rotation)]

## Операции для сферы: куб вокруг центра, оставляем блоки внутри радиуса,
## при hollow отсекаем внутренность радиусом (r - thickness).
func _ops_sphere(center: Vector3, radius: float, block_id: String,
		hollow: bool, thickness: int, rotation: Vector3) -> Array:
	var ops: Array = []
	if radius <= 0.0:
		return ops

	var r: int = int(ceil(radius))
	var r2: float = radius * radius
	var inner_r: int = max(r - thickness, 0)
	var inner2: float = float(inner_r * inner_r)

	var cx: int = int(round(center.x))
	var cy: int = int(round(center.y))
	var cz: int = int(round(center.z))

	var volume: float = (4.0 / 3.0) * PI * pow(radius + 1.0, 3.0)
	if volume > float(MAX_BLOCKS):
		push_warning("world_edit.sphere: too many blocks (~%d), abort" % int(volume))
		return ops

	for dx: int in range(-r, r + 1):
		var dx2: int = dx * dx
		for dy: int in range(-r, r + 1):
			var dy2: int = dy * dy
			for dz: int in range(-r, r + 1):
				var d2: float = float(dx2 + dy2 + dz * dz)
				if d2 > r2:
					continue
				if hollow and d2 < inner2:
					continue
				ops.append(_make_op(Vector3i(cx + dx, cy + dy, cz + dz), block_id, rotation))
	return ops

## Операции кисти: только существующие блоки, воздух не застраивается.
func _ops_brush_sphere(center: Vector3, radius: float, block_id: String) -> Array:
	var ops: Array = _ops_sphere(center, radius, block_id, false, 1, Vector3.ZERO)
	for op: Dictionary in ops:
		op["solid_only"] = true
	return ops

## Операции кисти вдоль отрезка: объединение сфер без повторов клеток.
## Пишет только существующие блоки.
func _ops_brush_stroke(from_center: Vector3, to_center: Vector3, radius: float,
		block_id: String) -> Array:
	var ops: Array = []
	var delta: Vector3 = to_center - from_center
	var steps: int = mini(maxi(int(ceil(delta.length())), 1), 64)
	var seen: Dictionary = {}
	for step: int in range(steps + 1):
		var center: Vector3 = from_center + delta * (float(step) / float(steps))
		for op: Dictionary in _ops_brush_sphere(center, radius, block_id):
			var pos: Vector3i = op["pos"]
			if seen.has(pos):
				continue
			seen[pos] = true
			ops.append(op)
	return ops

## Операции для вертикального цилиндра: круг в плоскости XZ, столбец по Y.
## При hollow оставляем только кольцо толщиной thickness.
func _ops_cylinder(center: Vector3, radius: float, height: int, block_id: String,
		hollow: bool, thickness: int, rotation: Vector3) -> Array:
	var ops: Array = []
	if radius <= 0.0 or height <= 0:
		return ops

	var r: int = int(ceil(radius))
	var r2: float = radius * radius
	var inner_r: int = max(r - thickness, 0)
	var inner2: float = float(inner_r * inner_r)

	var cx: int = int(round(center.x))
	var base_y: int = int(round(center.y))
	var cz: int = int(round(center.z))

	var volume: float = PI * pow(radius + 1.0, 2.0) * float(height + 1)
	if volume > float(MAX_BLOCKS):
		push_warning("world_edit.cylinder: too many blocks (~%d), abort" % int(volume))
		return ops

	for dx: int in range(-r, r + 1):
		var dx2: int = dx * dx
		for dz: int in range(-r, r + 1):
			var d2: float = float(dx2 + dz * dz)
			if d2 > r2:
				continue
			if hollow and d2 < inner2:
				continue
			for dy: int in range(height):
				ops.append(_make_op(Vector3i(cx + dx, base_y + dy, cz + dz), block_id, rotation))
	return ops

## Операции для куба по двум углам. Нормализует min/max через floor.
## При hollow отсекаем блоки, отступающие от всех стенок на thickness.
func _ops_cube(point_a: Vector3, point_b: Vector3, block_id: String,
		hollow: bool, thickness: int, rotation: Vector3) -> Array:
	var ops: Array = []
	var min_x: int = int(floor(min(point_a.x, point_b.x)))
	var min_y: int = int(floor(min(point_a.y, point_b.y)))
	var min_z: int = int(floor(min(point_a.z, point_b.z)))
	var max_x: int = int(floor(max(point_a.x, point_b.x)))
	var max_y: int = int(floor(max(point_a.y, point_b.y)))
	var max_z: int = int(floor(max(point_a.z, point_b.z)))

	var volume: int = (max_x - min_x + 1) * (max_y - min_y + 1) * (max_z - min_z + 1)
	if volume > MAX_BLOCKS:
		push_warning("world_edit.cube: too many blocks (~%d), abort" % volume)
		return ops

	for x: int in range(min_x, max_x + 1):
		for y: int in range(min_y, max_y + 1):
			for z: int in range(min_z, max_z + 1):
				if hollow:
					var inside: bool = (
						x >= min_x + thickness and x <= max_x - thickness and
						y >= min_y + thickness and y <= max_y - thickness and
						z >= min_z + thickness and z <= max_z - thickness
					)
					if inside:
						continue
				ops.append(_make_op(Vector3i(x, y, z), block_id, rotation))
	return ops

## Главный поток: собирает список ячеек цилиндра и снимок id блоков (с окном соседей),
## затем запускает сглаживание в потоке. Чтение нод только здесь.
func _prepare_smooth(center: Vector3, radius: float, height: int,
		strength: int, radius_neighbors: int, sel: Dictionary = {}) -> void:
	if radius <= 0.0 or height <= 0 or strength <= 0:
		return

	var r: int = int(ceil(radius))
	var r2: float = radius * radius
	var nb: int = maxi(radius_neighbors, 1)

	var cx: int = int(round(center.x))
	var base_y: int = int(round(center.y))
	var cz: int = int(round(center.z))

	# предохранитель от гигантских операций (окно соседей тоже считаем)
	var volume: float = PI * pow(radius + 1.0, 2.0) * float(height + 1)
	if volume > float(MAX_BLOCKS):
		push_warning("world_edit.smooth_cylinder: too many blocks (~%d), abort" % int(volume))
		return

	# список блоков цилиндра считаем один раз
	var cells: Array = []
	for dx: int in range(-r, r + 1):
		var dx2: int = dx * dx
		for dz: int in range(-r, r + 1):
			var d2: float = float(dx2 + dz * dz)
			if d2 > r2:
				continue
			for dy: int in range(height):
				cells.append(Vector3i(cx + dx, base_y + dy, cz + dz))

	# снимок id блоков вокруг цилиндра, включая окно соседей
	var snapshot: Dictionary = {}
	for pos: Vector3i in cells:
		for ox: int in range(-nb, nb + 1):
			for oy: int in range(-nb, nb + 1):
				for oz: int in range(-nb, nb + 1):
					var np: Vector3i = pos + Vector3i(ox, oy, oz)
					if not snapshot.has(np):
						snapshot[np] = _get_block_id_at(np)

	_dispatch(_ops_smooth.bind(cells, snapshot, strength, nb), sel)

## Операции сглаживания: каждой ячейке ставим самый частый id из окружения.
## Проходы работают по копии снимка, поэтому результат не зависит от порядка обхода.
func _ops_smooth(cells: Array, snapshot: Dictionary, strength: int, nb: int) -> Array:
	var current: Dictionary = snapshot.duplicate()
	for _pass: int in range(strength):
		var before: Dictionary = current.duplicate()
		for pos: Vector3i in cells:
			var counts: Dictionary = {}
			for ox: int in range(-nb, nb + 1):
				for oy: int in range(-nb, nb + 1):
					for oz: int in range(-nb, nb + 1):
						var np: Vector3i = pos + Vector3i(ox, oy, oz)
						var nid: String = str(before.get(np, ""))
						if nid == "":
							continue
						counts[nid] = int(counts.get(nid, 0)) + 1
			if counts.is_empty():
				continue
			# самый частый id; при равенстве — стабильно по имени
			var best_id: String = ""
			var best_count: int = -1
			for key: String in counts.keys():
				var c: int = int(counts[key])
				if c > best_count or (c == best_count and key < best_id):
					best_count = c
					best_id = key
			if best_id != "":
				current[pos] = best_id

	var ops: Array = []
	for pos: Vector3i in cells:
		var id: String = str(current.get(pos, ""))
		if id != "":
			ops.append(_make_op(pos, id, Vector3.ZERO, false))
	return ops

# ============================================================
#  СКУЛЬПТИНГ, ROCK И ГРАДИЕНТ
# ============================================================

## Главный поток: собирает верхние блоки колонок вокруг точки.
## Возвращает Array словарей {"x", "z", "top", "id", "dist"}.
func _collect_surface_columns(center: Vector3, radius: float, scan: int) -> Array:
	var columns: Array = []
	var r: int = int(ceil(radius))
	var cx: int = int(round(center.x))
	var cy: int = int(round(center.y))
	var cz: int = int(round(center.z))
	var r2: float = radius * radius
	var safe_scan: int = maxi(scan, 1)

	for dx: int in range(-r, r + 1):
		for dz: int in range(-r, r + 1):
			var dist2: int = dx * dx + dz * dz
			if float(dist2) > r2:
				continue
			var x: int = cx + dx
			var z: int = cz + dz
			var top: int = cy - safe_scan
			var found_id: String = ""
			for y: int in range(cy + safe_scan, cy - safe_scan - 1, -1):
				var id: String = _normalize_id(_get_block_id_at(Vector3i(x, y, z)))
				if id != "air":
					top = y
					found_id = id
					break
			if found_id == "":
				continue
			columns.append({
				"x": x,
				"z": z,
				"top": top,
				"id": found_id,
				"dist": sqrt(float(dist2)),
			})
	return columns

## Снап нормали грани к ближайшей оси (нормали блоков всегда осевые).
func _snap_to_axis(normal: Vector3) -> Vector3i:
	var ax: float = absf(normal.x)
	var ay: float = absf(normal.y)
	var az: float = absf(normal.z)
	if ax >= ay and ax >= az and ax > 0.0001:
		return Vector3i.RIGHT if normal.x > 0.0 else Vector3i.LEFT
	if ay >= az and ay > 0.0001:
		return Vector3i.UP if normal.y > 0.0 else Vector3i.DOWN
	if az > 0.0001:
		return Vector3i.BACK if normal.z > 0.0 else Vector3i.FORWARD
	return Vector3i.UP

## Снимок мира вокруг точки сварки: твёрдые блоки в кубе, покрывающем
## сферу радиуса radius. Возвращает pos -> {"id", "rot"}.
## Мир читается в главном потоке, расчёт уходит в отдельный поток.
func _collect_sculpt_snapshot(surface_point: Vector3, radius: float) -> Dictionary:
	var solid: Dictionary = {}
	var container: Node = _get_chunks_container()
	if container == null:
		return solid
	var reach: int = int(ceil(radius)) + 1
	var base: Vector3i = Vector3i(
		floori(surface_point.x), floori(surface_point.y), floori(surface_point.z)
	)
	var chunk_cache: Dictionary = {}
	for x: int in range(base.x - reach, base.x + reach + 1):
		for y: int in range(base.y - reach, base.y + reach + 1):
			for z: int in range(base.z - reach, base.z + reach + 1):
				var pos: Vector3i = Vector3i(x, y, z)
				var id: String = _normalize_id(
					_get_block_id_cached(pos, container, chunk_cache)
				)
				if id == "air":
					continue
				solid[pos] = {
					"id": id,
					"rot": _get_block_rotation_cached(pos, container, chunk_cache),
				}
	return solid

## Профиль сварки: 1 в центре круга, 0 на краю. along — смещение вдоль
## нормали; wrap_limit позволяет массе немного заворачивать за ребро.
func _sculpt_profile(cell: Vector3, surface_point: Vector3, radius: float,
		axis: Vector3i, wrap_limit: float) -> float:
	var delta: Vector3 = cell - surface_point
	var along: float = delta.dot(Vector3(axis))
	if along < wrap_limit:
		return 0.0
	var perpendicular: Vector3 = delta - Vector3(axis) * along
	var d: float = perpendicular.length() / maxf(radius, 0.001)
	if d >= 1.0:
		return 0.0
	return sqrt(1.0 - d * d)

## Есть ли у блока сосед-воздух: только такие блоки лежат на поверхности
## и могут «свариваться» с новой массой.
func _sculpt_has_air_neighbor(pos: Vector3i, solid: Dictionary) -> bool:
	for direction: Vector3i in _neighbor_dirs:
		if not solid.has(pos + direction):
			return true
	return false

## Главный поток: готовит скульпт-сварку (чтение мира), расчёт уходит в поток.
## center — блок под прицелом, normal — нормаль его грани. Масса наращивается
## вокруг точки клика по всей видимой поверхности, поэтому инструмент работает
## с любой стороны блока (как Weld в Axiom), а не только вверх.
func _prepare_sculpt(center: Vector3, radius: float, depth: int, strength: int,
		invert: bool, normal: Vector3 = Vector3.UP, sel: Dictionary = {}) -> void:
	if radius <= 0.0 or strength <= 0:
		return
	if radius > float(MAX_SCULPT_RADIUS):
		push_warning("world_edit.sculpt: radius too large (%d), abort" % int(radius))
		return
	var axis: Vector3i = _snap_to_axis(normal)
	var surface_point: Vector3 = (
		Vector3(center) + Vector3(0.5, 0.5, 0.5) + Vector3(axis) * 0.5
	)
	var solid: Dictionary = _collect_sculpt_snapshot(surface_point, radius)
	if solid.is_empty():
		return
	_dispatch(
		_ops_sculpt.bind(
			surface_point, radius, clampi(depth, 1, MAX_SCULPT_DEPTH),
			strength, invert, axis, solid
		),
		sel
	)

## Сварка: наращивает массу слоями от поверхности (или врезается внутрь).
## Каждый слой растёт от блоков предыдущего, поэтому масса повторяет рельеф,
## заворачивает за рёбра и не появляется в воздухе без опоры.
func _ops_sculpt(surface_point: Vector3, radius: float, depth: int, strength: int,
		invert: bool, axis: Vector3i, solid: Dictionary) -> Array:
	var ops: Array = []
	var half: Vector3 = Vector3(0.5, 0.5, 0.5)
	var wrap_limit: float = -1.0      # наращивание: немного заворачиваем за ребро
	var carve_limit: float = -1.0e9   # врезание: глубина не ограничена
	var max_layers: int = maxi(depth, 1)
	var softness: float = maxf(float(strength), 1.0)

	# Затравка — только блоки на плоскости клика (±1.5 блока по нормали).
	# Иначе масса «приваривалась» бы к любой параллельной поверхности в радиусе,
	# даже если между ней и кликом есть пустота.
	var frontier: Array = []
	for pos_value: Variant in solid.keys():
		var pos: Vector3i = pos_value
		if not _sculpt_has_air_neighbor(pos, solid):
			continue
		var seed_along: float = (Vector3(pos) + half - surface_point).dot(Vector3(axis))
		if absf(seed_along) > 1.5:
			continue
		frontier.append(pos)

	if invert:
		# Врезание: убираем слои твёрдых блоков от поверхности вглубь.
		var removed: Dictionary = {}
		var layer: int = 1
		while layer <= max_layers and not frontier.is_empty():
			var next_frontier: Array = []
			for pos_value: Variant in frontier:
				var pos: Vector3i = pos_value
				if removed.has(pos):
					continue
				var profile: float = _sculpt_profile(
					Vector3(pos) + half, surface_point, radius, axis, carve_limit
				)
				if profile <= 0.0:
					continue
				var spread: float = pow(profile, 1.0 / softness)
				if layer > int(round(float(max_layers) * spread)):
					continue
				removed[pos] = true
				ops.append(_make_op(pos, "air", Vector3.ZERO, false, true))
				for direction: Vector3i in _neighbor_dirs:
					var neighbor: Vector3i = pos + direction
					if solid.has(neighbor) and not removed.has(neighbor):
						next_frontier.append(neighbor)
			frontier = next_frontier
			layer += 1
		return ops

	# Наращивание: каждый слой растёт от поверхности и предыдущих слоёв.
	# Блок и поворот берём у блока-опоры, чтобы масса совпадала с рельефом.
	var filled: Dictionary = {}
	var layer: int = 1
	while layer <= max_layers and not frontier.is_empty():
		var next_frontier: Array = []
		for pos_value: Variant in frontier:
			var pos: Vector3i = pos_value
			var source: Dictionary = filled.get(pos, solid.get(pos, {}))
			var block_id: String = str(source.get("id", "stone"))
			var rotation: Vector3 = Vector3(source.get("rot", Vector3.UP))
			for direction: Vector3i in _neighbor_dirs:
				var cell: Vector3i = pos + direction
				if solid.has(cell) or filled.has(cell):
					continue
				var profile: float = _sculpt_profile(
					Vector3(cell) + half, surface_point, radius, axis, wrap_limit
				)
				if profile <= 0.0:
					continue
				var spread: float = pow(profile, 1.0 / softness)
				if layer > int(round(float(max_layers) * spread)):
					continue
				filled[cell] = {"id": block_id, "rot": rotation}
				ops.append(_make_op(cell, block_id, rotation, false, true))
				next_frontier.append(cell)
		frontier = next_frontier
		layer += 1
	return ops

## Главный поток: готовит скальный инструмент, расчёт уходит в поток.
func _prepare_rock(center: Vector3, radius: float, amplitude: int, scale: float,
		smoothing: int, seed_value: int, block_id: String, sel: Dictionary = {}) -> void:
	if radius <= 0.0 or amplitude <= 0:
		return
	if radius > float(MAX_BRUSH_RADIUS):
		push_warning("world_edit.rock: radius too large (%d), abort" % int(radius))
		return
	var scan: int = maxi(maxi(amplitude + 2, int(ceil(radius))), 1)
	var columns: Array = _collect_surface_columns(center, radius, scan)
	if columns.is_empty():
		return
	_dispatch(_ops_rock.bind(columns, radius, amplitude, scale, smoothing, seed_value, block_id), sel)

## Операции Rock: шум двигает поверхность вверх/вниз, затем высоты сглаживаются.
func _ops_rock(columns: Array, radius: float, amplitude: int, scale: float,
		smoothing: int, seed_value: int, block_id: String) -> Array:
	var ops: Array = []
	var inv_radius: float = 1.0 / maxf(radius, 0.001)
	var safe_scale: float = maxf(scale, 0.001)

	var heights: Dictionary = {}
	var keys: Array[Vector2i] = []
	for column: Dictionary in columns:
		var x: int = int(column["x"])
		var z: int = int(column["z"])
		var d: float = float(column["dist"]) * inv_radius
		var falloff: float = maxf(1.0 - d * d, 0.0)
		var noise_value: float = _fractal_noise(
			Vector3(float(x), 0.0, float(z)) / safe_scale, seed_value, 3
		)
		# Небольшой положительный сдвиг: Rock в основном наращивает массу,
		# но шум всё равно может вырезать впадины.
		var raw_delta: float = (noise_value * 2.0 - 1.0 + 0.35) * falloff
		var delta: int = int(round(raw_delta * float(amplitude)))
		var key: Vector2i = Vector2i(x, z)
		heights[key] = int(column["top"]) + delta
		keys.append(key)

	var passes: int = clampi(smoothing, 0, 8)
	for _pass: int in passes:
		var next_heights: Dictionary = {}
		for key: Vector2i in keys:
			var sum: float = 0.0
			var count: int = 0
			for ox: int in range(-1, 2):
				for oz: int in range(-1, 2):
					var neighbor_key: Vector2i = Vector2i(key.x + ox, key.y + oz)
					if heights.has(neighbor_key):
						sum += float(heights[neighbor_key])
						count += 1
			next_heights[key] = int(round(sum / float(maxi(count, 1))))
		heights = next_heights

	for column: Dictionary in columns:
		var x: int = int(column["x"])
		var z: int = int(column["z"])
		var key: Vector2i = Vector2i(x, z)
		var top: int = int(column["top"])
		var target: int = int(heights.get(key, top))
		if target > top:
			var fill_id: String = block_id
			if fill_id == "":
				fill_id = str(column["id"])
			for y: int in range(top + 1, target + 1):
				ops.append(_make_op(Vector3i(x, y, z), fill_id, Vector3.ZERO, true, true))
		elif target < top:
			for y: int in range(target + 1, top + 1):
				ops.append(_make_op(Vector3i(x, y, z), "air", Vector3.ZERO, false, true))
	return ops

## Операции генерации ландшафта: кубическая область (2*radius+1) по XZ и
## height блоков по Y вверх от центра. Высота столбца задаётся фрактальным
## шумом; only_air не даёт инструменту разрушать существующие постройки.
func _ops_terrain(center: Vector3i, radius: int, height: int, scale: float,
		octaves: int, seed_value: int, block_id: String, only_air: bool) -> Array:
	var ops: Array = []
	var safe_radius: int = clampi(radius, 0, 256)
	var safe_height: int = clampi(height, 1, 512)
	if safe_radius <= 0:
		return ops

	var columns: int = (safe_radius * 2 + 1) * (safe_radius * 2 + 1)
	if columns * safe_height > MAX_BLOCKS:
		push_warning("world_edit.terrain: too many blocks, abort")
		return ops

	var safe_scale: float = maxf(scale, 0.001)
	var octave_count: int = maxi(octaves, 1)
	var fill_id: String = block_id
	if fill_id == "":
		fill_id = "stone"

	for dx: int in range(-safe_radius, safe_radius + 1):
		for dz: int in range(-safe_radius, safe_radius + 1):
			var noise_value: float = _fractal_noise(
				Vector3(float(center.x + dx), 0.0, float(center.z + dz)) / safe_scale,
				seed_value,
				octave_count
			)
			var column_height: int = int(round(noise_value * float(safe_height)))
			column_height = clampi(column_height, 1, safe_height)
			for dy: int in column_height:
				var op: Dictionary = _make_op(
					Vector3i(center.x + dx, center.y + dy, center.z + dz),
					fill_id,
					Vector3.ZERO,
					true,
					true
				)
				op["only_air"] = only_air
				ops.append(op)
	return ops

## Главный поток: готовит градиент. Область — активное выделение,
## иначе прямоугольник между точками.
func _prepare_gradient(point_a: Vector3, point_b: Vector3, blocks: Array,
		mode: String, interpolation: String, sel: Dictionary = {}) -> void:
	if blocks.is_empty():
		return

	var bounds: Dictionary = get_selection_bounds(sel.get("selection", {}))
	if bounds.is_empty():
		var min_pos: Vector3i = Vector3i(
			floori(minf(point_a.x, point_b.x)),
			floori(minf(point_a.y, point_b.y)),
			floori(minf(point_a.z, point_b.z))
		)
		var max_pos: Vector3i = Vector3i(
			floori(maxf(point_a.x, point_b.x)),
			floori(maxf(point_a.y, point_b.y)),
			floori(maxf(point_a.z, point_b.z))
		)
		bounds = {"min": min_pos, "max": max_pos}

	var min_bound: Vector3i = bounds.get("min", Vector3i.ZERO)
	var max_bound: Vector3i = bounds.get("max", Vector3i.ZERO)
	var volume: int = (
		(max_bound.x - min_bound.x + 1) *
		(max_bound.y - min_bound.y + 1) *
		(max_bound.z - min_bound.z + 1)
	)
	if volume > MAX_GRADIENT_BLOCKS:
		push_warning("world_edit.gradient: too many blocks (~%d), abort" % volume)
		return

	_dispatch(_ops_gradient.bind(
		point_a, point_b, min_bound, max_bound, blocks, mode, interpolation
	), sel)

## Операции градиента: только существующие блоки (solid_only).
func _ops_gradient(point_a: Vector3, point_b: Vector3, min_bound: Vector3i,
		max_bound: Vector3i, blocks: Array, mode: String,
		interpolation: String) -> Array:
	var ops: Array = []
	var count: int = blocks.size()
	if count == 0:
		return ops

	var direction: Vector3 = point_b - point_a
	var length_sq: float = direction.length_squared()
	var radius: float = sqrt(length_sq)

	for x: int in range(min_bound.x, max_bound.x + 1):
		for y: int in range(min_bound.y, max_bound.y + 1):
			for z: int in range(min_bound.z, max_bound.z + 1):
				var pos: Vector3i = Vector3i(x, y, z)
				var point: Vector3 = Vector3(pos)
				var t: float = 0.0
				if mode == "sphere":
					if radius > 0.0:
						t = (point - point_a).length() / radius
				else:
					if length_sq > 0.0:
						t = (point - point_a).dot(direction) / length_sq
				t = clampf(t, 0.0, 1.0)
				var smooth_t: float = t
				if interpolation == "bezier":
					smooth_t = t * t * (3.0 - 2.0 * t)

				var index: int = 0
				if interpolation == "nearest":
					index = clampi(int(round(smooth_t * float(count - 1))), 0, count - 1)
				else:
					index = clampi(int(floor(smooth_t * float(count))), 0, count - 1)

				ops.append({
					"pos": pos,
					"id": str(blocks[index]),
					"rot": Vector3.ZERO,
					"palette": false,
					"solid_only": true,
				})
	return ops

# ============================================================
#  РАБОТА С ЧАНКАМИ (только главный поток)
# ============================================================

## Возвращает id блока по мировым координатам или "", если блока/чанка нет.
func _get_block_id_at(world_block: Vector3i) -> String:
	if abs(world_block.x) > MAX_COORD or abs(world_block.y) > MAX_COORD or abs(world_block.z) > MAX_COORD:
		return ""

	var container: Node = _get_chunks_container()
	if container == null:
		return ""

	var cc: Vector3i = _chunk_coord_of(world_block, CHUNK_SIZE)
	var chunk: Node = container.get_node_or_null(_chunk_name(cc))
	if chunk == null:
		return ""

	var lx: int = world_block.x - cc.x * CHUNK_SIZE
	var ly: int = world_block.y - cc.y * CHUNK_SIZE
	var lz: int = world_block.z - cc.z * CHUNK_SIZE
	if lx < 0 or ly < 0 or lz < 0 or lx >= CHUNK_SIZE or ly >= CHUNK_SIZE or lz >= CHUNK_SIZE:
		return ""

	var data: Variant = chunk.blocks[lx][ly][lz]
	if data == null:
		return ""
	if typeof(data) == TYPE_DICTIONARY:
		return str(data.get("id", ""))
	return str(data)

## Возвращает поворот блока по мировым координатам (для истории отмены).
func _get_block_rotation_at(world_block: Vector3i) -> Vector3:
	if abs(world_block.x) > MAX_COORD or abs(world_block.y) > MAX_COORD or abs(world_block.z) > MAX_COORD:
		return Vector3.UP

	var container: Node = _get_chunks_container()
	if container == null:
		return Vector3.UP

	var cc: Vector3i = _chunk_coord_of(world_block, CHUNK_SIZE)
	var chunk: Node = container.get_node_or_null(_chunk_name(cc))
	if chunk == null:
		return Vector3.UP

	var lx: int = world_block.x - cc.x * CHUNK_SIZE
	var ly: int = world_block.y - cc.y * CHUNK_SIZE
	var lz: int = world_block.z - cc.z * CHUNK_SIZE
	if lx < 0 or ly < 0 or lz < 0 or lx >= CHUNK_SIZE or ly >= CHUNK_SIZE or lz >= CHUNK_SIZE:
		return Vector3.UP

	var data: Variant = chunk.blocks[lx][ly][lz]
	if typeof(data) == TYPE_DICTIONARY:
		return Vector3(data.get("rotation", Vector3.UP))
	return Vector3.UP

## Поворот блока с кешем чанков: используется снимком сварки-скульпта.
func _get_block_rotation_cached(world_block: Vector3i, container: Node,
		chunk_cache: Dictionary) -> Vector3:
	var cc: Vector3i = _chunk_coord_of(world_block, CHUNK_SIZE)
	var chunk: Node
	if chunk_cache.has(cc):
		chunk = chunk_cache[cc]
	else:
		chunk = container.get_node_or_null(_chunk_name(cc))
		chunk_cache[cc] = chunk
	if chunk == null:
		return Vector3.UP

	var lx: int = world_block.x - cc.x * CHUNK_SIZE
	var ly: int = world_block.y - cc.y * CHUNK_SIZE
	var lz: int = world_block.z - cc.z * CHUNK_SIZE
	if lx < 0 or ly < 0 or lz < 0 or lx >= CHUNK_SIZE or ly >= CHUNK_SIZE or lz >= CHUNK_SIZE:
		return Vector3.UP

	var data: Variant = chunk.blocks[lx][ly][lz]
	if typeof(data) == TYPE_DICTIONARY:
		return Vector3(data.get("rotation", Vector3.UP))
	return Vector3.UP

## Возвращает узел-контейнер чанков. Если ссылка не задана в инспекторе,
## ищет её по DEFAULT_CHUNKS_PATH, а затем по имени "Chunks" в текущей сцене.
func _get_chunks_container() -> Node:
	if chunks_container != null:
		return chunks_container

	# 1) путь относительно WorldEdit (напр. WorldEdit лежит в Main)
	var by_path: Node = get_node_or_null(DEFAULT_CHUNKS_PATH)
	if by_path != null:
		chunks_container = by_path
		return by_path

	# 2) ищем любой узел с именем "Chunks" в текущей сцене
	var scene: Node = get_tree().current_scene
	if scene != null:
		var found: Node = scene.find_child("Chunks", true, false)
		if found != null:
			chunks_container = found
			return found

	push_error("WorldEdit: не найден контейнер чанков (Chunks). Задай chunks_container в инспекторе.")
	return null

## Возвращает загрузчик чанков: сосед контейнера, у которого есть метод REBUILD_METHOD.
func _get_chunk_loader() -> Node:
	var container: Node = _get_chunks_container()
	if container == null or container.get_parent() == null:
		return null
	for child: Node in container.get_parent().get_children():
		if child.has_method(REBUILD_METHOD):
			return child
	return null

## Мировые координаты блока -> координаты чанка. floor-деление,
## поэтому корректно работает и для отрицательных координат.
func _chunk_coord_of(world_block: Vector3i, chunk_size: int) -> Vector3i:
	return Vector3i(
		int(floor(float(world_block.x) / float(chunk_size))),
		int(floor(float(world_block.y) / float(chunk_size))),
		int(floor(float(world_block.z) / float(chunk_size)))
	)

## Формирует имя узла чанка из его координат ("chunk_X_Y_Z").
func _chunk_name(c: Vector3i) -> String:
	return "chunk_" + str(c.x) + "_" + str(c.y) + "_" + str(c.z)

## Возвращает чанк по координатам, а если его нет — инстанцирует из сцены,
## добавляет в контейнер чанков и заполняет дефолтными блоками.
func _get_or_create_chunk(c: Vector3i) -> Node:
	var container: Node = _get_chunks_container()
	if container == null:
		return null

	var cname: String = _chunk_name(c)
	var chunk: Node = container.get_node_or_null(cname)
	if chunk != null:
		return chunk

	chunk = load(CHUNK_SCENE_PATH).instantiate()
	chunk.position = Vector3(c.x, c.y, c.z) * CHUNK_SIZE
	chunk.name = cname
	container.add_child(chunk)
	chunk.generate_blocks()
	return chunk

## Записывает один блок по мировым координатам в нужный чанк (без rebuild).
## Кеш cache: Vector3i -> Node, чтобы не искать чанк на каждый блок.
func _set_block_world(cache: Dictionary, world_block: Vector3i,
		block_id: String, rotation: Vector3) -> void:
	if abs(world_block.x) > MAX_COORD or abs(world_block.y) > MAX_COORD or abs(world_block.z) > MAX_COORD:
		return

	var cc: Vector3i = _chunk_coord_of(world_block, CHUNK_SIZE)

	var chunk: Node
	if cache.has(cc):
		chunk = cache[cc]
	else:
		chunk = _get_or_create_chunk(cc)
		if chunk == null:
			return
		cache[cc] = chunk

	var lx: int = world_block.x - cc.x * CHUNK_SIZE
	var ly: int = world_block.y - cc.y * CHUNK_SIZE
	var lz: int = world_block.z - cc.z * CHUNK_SIZE
	if lx < 0 or ly < 0 or lz < 0 or lx >= CHUNK_SIZE or ly >= CHUNK_SIZE or lz >= CHUNK_SIZE:
		return

	var rot: Vector3 = rotation
	if block_id == "air":
		rot = Vector3.UP
	elif not BlockRegistry.blocks.has(block_id):
		push_warning("world_edit: unknown block id '%s', skip" % block_id)
		return
	elif BlockRegistry.blocks[block_id]["type"] != "model" and rot == Vector3.ZERO:
		rot = Vector3.UP
	chunk.blocks[lx][ly][lz] = {"id": block_id, "rotation": rot}
	chunk.dirty = true

## Отправляет затронутые чанки загрузчику на перестроение мешей в пуле потоков.
## Если загрузчика нет — перестраивает чанки сразу (запасной вариант).
func _rebuild_all(cache: Dictionary) -> void:
	var chunks: Array = []
	for cc: Vector3i in cache.keys():
		var chunk: Node = cache[cc]
		if chunk != null and chunk.has_method("rebuild"):
			chunks.append(chunk)
	if chunks.is_empty():
		return

	var loader: Node = _get_chunk_loader()
	if loader == null:
		for chunk: Node in chunks:
			chunk.rebuild()
		return
	loader.rebuild_chunks(chunks)
