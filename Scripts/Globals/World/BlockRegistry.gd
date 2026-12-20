extends Node

const ERROR_TEXTURE_PATH: String = "res://Assets/Textures/error.png"
const ERROR_BLOCK: Dictionary = {
	"type": "block",
	"textures": {
		"top": ERROR_TEXTURE_PATH,
		"bottom": ERROR_TEXTURE_PATH,
		"side": ERROR_TEXTURE_PATH,
	},
	"collision": true,
	"rotate": ""
}

## Глобальный сид для рандома вариантов текстур/моделей и поворотов.
## Меняется — меняется вся картинка мира (варианты пересчитываются от позиции).
const VARIANT_SEED: int = 1337

## Оси для случайных поворотов кубических блоков (они умеют только одну ось).
const AXES_Y: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]
const AXES_X_Y: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN]
const AXES_X_Y_Z: Array[Vector3] = [
	Vector3.RIGHT, Vector3.LEFT, Vector3.UP,
	Vector3.DOWN, Vector3.FORWARD, Vector3.BACK
]

var blocks: Dictionary
var atlas_texture: Texture2D
var block_uv_map: Dictionary = {}

var ATLAS_SIZE: int = 0
var TILE_SIZE: float = 0.0

var texture_uv_lookup: Dictionary = {}

func _ready() -> void:
	blocks = get_blocks()
	
	#if OS.has_feature("dedicated_server"):
		#return
	generate_texture_atlas()

# ============================================================
#  ЧТЕНИЕ И ВАЛИДАЦИЯ JSON
# ============================================================

func get_blocks() -> Dictionary:
	var result: Dictionary = {}
	var files: Array = FileManager.get_files_in_directory(FileManager.get_file_path('Resources/Blocks/Data/', true))
	if files != []:
		for file: String in files:
			var block: Dictionary = FileManager.read_json(FileManager.get_file_path('Resources/Blocks/Data/'+file, true))
			var block_id: String = file.split(".")[0]
			if block.has("type"):
				_normalize_block(block)
			if block.get("type", "") == "block":
				if _has_valid_face_textures(block):
					result[block_id] = block
				else: result[block_id] = ERROR_BLOCK
			elif block.get("type", "") == "model":
				if _has_valid_assets(block):
					result[block_id] = block
				else: result[block_id] = ERROR_BLOCK
			else:
				result[block_id] = ERROR_BLOCK
	result['error_block'] = ERROR_BLOCK
	return result

## Приводит необязательные поля к дефолтам: collision, rotate.
func _normalize_block(block: Dictionary) -> void:
	block["collision"] = bool(block.get("collision", true))
	block["rotate"] = str(block.get("rotate", ""))

## Пути текстур одной грани: строка -> [строка], массив -> массив строк.
func _texture_paths(block: Dictionary, face: String) -> Array:
	var textures: Dictionary = block.get("textures", {})
	return _as_string_array(textures.get(face, ""))

## Все пути ассетов модели: строка -> [строка], массив -> массив строк.
func _asset_paths(block: Dictionary) -> Array:
	return _as_string_array(block.get("asset", ""))

func _as_string_array(value: Variant) -> Array:
	var result: Array = []
	if value is String:
		if value != "":
			result.append(value)
	elif value is Array:
		for item: Variant in value:
			var path: String = str(item)
			if path != "" and not result.has(path):
				result.append(path)
	return result

func _has_valid_face_textures(block: Dictionary) -> bool:
	for face: String in ["top", "bottom", "side"]:
		var paths: Array = _texture_paths(block, face)
		if paths.is_empty():
			return false
		for path: String in paths:
			if load(path) == null:
				return false
	return true

func _has_valid_assets(block: Dictionary) -> bool:
	var paths: Array = _asset_paths(block)
	if paths.is_empty():
		return false
	for path: String in paths:
		if load(path) == null:
			return false
	return true

# ============================================================
#  АТЛАС ТЕКСТУР
# ============================================================

func generate_texture_atlas() -> void:
	var unique_paths: Array = []

	for block_id: String in blocks:
		if blocks[block_id]['type'] == 'block':
			for face: String in blocks[block_id]['textures']:
				for path: String in _texture_paths(blocks[block_id], face):
					if not unique_paths.has(path):
						unique_paths.append(path)

	var texture_count: int = unique_paths.size()
	if texture_count == 0:
		return
	var first_tex: Texture2D = load(unique_paths[0])
	var tile_px_size: int = 32 #first_tex.get_width() if first_tex != null else 16

	ATLAS_SIZE = int(ceil(sqrt(texture_count)))
	TILE_SIZE = 1.0 / ATLAS_SIZE

	var atlas_px_size: int = ATLAS_SIZE * tile_px_size
	var atlas_image: Image = Image.create(atlas_px_size, atlas_px_size, false, Image.FORMAT_RGBA8)
	atlas_image.fill(Color(0,0,0,0))

	for i: int in texture_count:
		var tex: Texture2D = load(unique_paths[i])
		var img: Image = tex.get_image() if tex != null else null

		var x: int = i % ATLAS_SIZE
		var y: int = i / ATLAS_SIZE
		texture_uv_lookup[unique_paths[i]] = Vector2i(x, y)

		# На выделенном сервере картинок текстур нет: UV нужны для меша и коллизии,
		# а сам атлас не рисуется
		if img == null:
			continue

		if img.is_compressed():
			img.decompress()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)

		atlas_image.blit_rect(
			img,
			Rect2i(0, 0, tile_px_size, tile_px_size),
			Vector2i(x * tile_px_size, y * tile_px_size)
		)

	# Теперь собираем UV для блоков: на каждую грань — массив вариантов
	for block_id: String in blocks:
		if blocks[block_id]["type"] == "block":
			var face_uvs: Dictionary = {}
			for face: String in ["top", "bottom", "side"]:
				var uvs: Array = []
				for path: String in _texture_paths(blocks[block_id], face):
					uvs.append(texture_uv_lookup.get(path, Vector2i.ZERO))
				face_uvs[face] = uvs
			block_uv_map[block_id] = face_uvs

	atlas_texture = ImageTexture.create_from_image(atlas_image)

# ============================================================
#  ДОСТУП К БЛОКАМ
# ============================================================

## Возвращает данные блока или fallback error_block
func get_block(block_id: String) -> Dictionary:
	return blocks.get(block_id, ERROR_BLOCK)

## Проверяет существование блока
func has_block(block_id: String) -> bool:
	return blocks.has(block_id) and block_id != "air"

## Безопасный UV: первый вариант текстуры грани (для UI, превью и т.п.)
func get_uv(block_id: String, face: String, variant_index: int = 0) -> Vector2i:
	var uvs: Array = block_uv_map.get(block_id, {}).get(face, [])
	if uvs.is_empty():
		uvs = block_uv_map.get("error_block", {}).get(face, [])
	if uvs.is_empty():
		return Vector2i.ZERO
	return uvs[variant_index % uvs.size()]

## Количество вариантов текстуры для грани.
func get_uv_variant_count(block_id: String, face: String) -> int:
	return block_uv_map.get(block_id, {}).get(face, []).size()

## Первый путь текстуры грани (для инвентаря/превью).
func get_first_texture_path(block_id: String, face: String = "side") -> String:
	var paths: Array = _texture_paths(get_block(block_id), face)
	if paths.is_empty():
		paths = _texture_paths(ERROR_BLOCK, face)
	return str(paths[0]) if not paths.is_empty() else ""

## Все пути ассетов модели.
func get_asset_paths(block_id: String) -> Array:
	var paths: Array = _asset_paths(get_block(block_id))
	if paths.is_empty():
		paths = _asset_paths(ERROR_BLOCK)
	return paths

## Первый путь ассета модели (для инвентаря/превью).
func get_first_asset_path(block_id: String) -> String:
	var paths: Array = get_asset_paths(block_id)
	return str(paths[0]) if not paths.is_empty() else ""

## Тип блока ("block"/"model"), либо "error" для неизвестного
func get_type(block_id: String) -> String:
	return get_block(block_id).get("type", "error")

## Есть ли у блока точная коллизия (по умолчанию true).
## false отключает только trimesh-коллизию модели; сетка блоков (слой 2) остаётся.
func has_collision(block_id: String) -> bool:
	return bool(get_block(block_id).get("collision", true))

## Режим поворота при установке: "", y, x_y, x_y_z, random_y, random_x_y, random_x_y_z.
func get_rotate_mode(block_id: String) -> String:
	return str(get_block(block_id).get("rotate", ""))

## Умеет ли кубический блок ориентировать текстуры по оси (top/bottom/side).
## Это все блоки с непустым "rotate" — они поворачиваются при установке.
func is_axis_rotated(block_id: String) -> bool:
	return get_rotate_mode(block_id) != ""

# ============================================================
#  ДЕТЕРМИНИРОВАННЫЙ РАНДОМ ОТ ПОЗИЦИИ БЛОКА
# ============================================================

## Стабильный хеш мировой позиции блока. Одинаковый для одного и того же
## блока на клиенте и сервере, поэтому варианты не «прыгают» после перезагрузки.
static func get_variant_index(world_pos: Vector3i, salt: int = 0) -> int:
	var h: int = world_pos.x * 73856093
	h ^= world_pos.y * 19349663
	h ^= world_pos.z * 83492791
	h ^= VARIANT_SEED + salt
	# Перемешивание, чтобы младшие биты (по ним берётся %) не зависели от чётности координат
	h = h ^ (h >> 16)
	h = h * 73244475
	h = h ^ (h >> 16)
	h = h * 73244475
	h = h ^ (h >> 16)
	# Сбрасываем знаковый бит, чтобы не получить отрицательный индекс варианта
	return h & 0x7FFFFFFFFFFFFFFF

## Индекс варианта текстуры/модели для конкретного блока (от позиции и id).
static func get_block_variant_index(block_id: String, world_pos: Vector3i) -> int:
	return get_variant_index(world_pos, block_id.hash())

# ============================================================
#  ПОВОРОТЫ ПРИ УСТАНОВКЕ
# ============================================================

## Поворот, который нужно сохранить в blocks[x][y][z]["rotation"].
## look_direction — направление взгляда камеры (полное, с наклоном).
## normal — нормаль грани, по которой кликнули.
## world_pos — целевая клетка в мировых координатах (для сида рандома).
func get_place_rotation(block_id: String, look_direction: Vector3,
		normal: Vector3, world_pos: Vector3i) -> Vector3:
	var block: Dictionary = get_block(block_id)
	var mode: String = str(block.get("rotate", ""))
	if str(block.get("type", "")) == "model":
		return _model_place_rotation(mode, look_direction, world_pos)
	return _block_place_rotation(mode, look_direction, normal, world_pos)

## Модель: Euler-градусы относительно камеры/позиции.
static func _model_place_rotation(mode: String, look: Vector3, world_pos: Vector3i) -> Vector3:
	var yaw: float = _snap_yaw_from_look(look)
	match mode:
		"y":
			return Vector3(0, yaw, 0)
		"x_y":
			return Vector3(_snap_pitch_from_look(look), yaw, 0)
		"x_y_z":
			# Крен камеры у нас не используется, поэтому Z остаётся 0.
			return Vector3(_snap_pitch_from_look(look), yaw, 0)
		"random_y":
			return Vector3(0, _random_degrees(world_pos, 21), 0)
		"random_x_y":
			return Vector3(_random_degrees(world_pos, 22), _random_degrees(world_pos, 23), 0)
		"random_x_y_z":
			return Vector3(
				_random_degrees(world_pos, 24),
				_random_degrees(world_pos, 25),
				_random_degrees(world_pos, 26)
			)
		_:
			return Vector3.ZERO

## Кубический блок: одна ось (его текстуры умеют только ось).
static func _block_place_rotation(mode: String, look: Vector3, normal: Vector3,
		world_pos: Vector3i) -> Vector3:
	match mode:
		"":
			# Поворот не нужен: текстуры граней стандартные, ось не используется.
			return Vector3.ZERO
		"y":
			# Для куба поворот вокруг Y не меняет верх/низ, поэтому ось берём по
			# кликнутой грани (как у брёвен): сверху/снизу — вертикально, сбоку — лёжа.
			return normal
		"x_y":
			return _axis_from_look_x_y(look)
		"x_y_z":
			return _axis_from_look_x_y_z(look)
		"random_y":
			return AXES_Y[get_variant_index(world_pos, 31) % AXES_Y.size()]
		"random_x_y":
			return AXES_X_Y[get_variant_index(world_pos, 32) % AXES_X_Y.size()]
		"random_x_y_z":
			return AXES_X_Y_Z[get_variant_index(world_pos, 33) % AXES_X_Y_Z.size()]
		_:
			return Vector3.ZERO

## Старое поведение моделей: только горизонтальный поворот по камере.
static func _snap_yaw_from_look(look: Vector3) -> float:
	if absf(look.x) > absf(look.z):
		return -90.0 if look.x > 0.0 else 90.0
	return 180.0 if look.z > 0.0 else 0.0

## Наклон по X: смотрим вниз -> -90, вверх -> 90, иначе 0.
static func _snap_pitch_from_look(look: Vector3) -> float:
	if look.y < -0.5:
		return -90.0
	if look.y > 0.5:
		return 90.0
	return 0.0

static func _axis_from_look_x_y(look: Vector3) -> Vector3:
	if absf(look.x) >= absf(look.y):
		return Vector3.RIGHT if look.x > 0.0 else Vector3.LEFT
	return Vector3.UP if look.y > 0.0 else Vector3.DOWN

static func _axis_from_look_x_y_z(look: Vector3) -> Vector3:
	var ax: float = absf(look.x)
	var ay: float = absf(look.y)
	var az: float = absf(look.z)
	if ax >= ay and ax >= az:
		return Vector3.RIGHT if look.x > 0.0 else Vector3.LEFT
	if ay >= az:
		return Vector3.UP if look.y > 0.0 else Vector3.DOWN
	return Vector3.BACK if look.z > 0.0 else Vector3.FORWARD

## Случайный угол, кратный 90 (0/90/180/270).
static func _random_degrees(world_pos: Vector3i, salt: int) -> float:
	return 90.0 * float(get_variant_index(world_pos, salt) % 4)

# ============================================================
#  ПРЕОБРАЗОВАНИЕ ФОРМАТА ПОВОРОТА
# ============================================================

## Старый формат хранил ось (Vector3.UP/RIGHT/...), новый — Euler-градусы.
static func _is_legacy_axis(rotation: Vector3) -> bool:
	return absf(rotation.x) <= 1.0 and absf(rotation.y) <= 1.0 and absf(rotation.z) <= 1.0

## Euler-градусы для модели (поддержка старых сохранений с осью).
static func get_model_rotation_degrees(rotation: Vector3) -> Vector3:
	if not _is_legacy_axis(rotation):
		return rotation
	if rotation == Vector3.RIGHT:
		return Vector3(0, -90, 0)
	if rotation == Vector3.LEFT:
		return Vector3(0, 90, 0)
	if rotation == Vector3.BACK:
		return Vector3(0, 180, 0)
	return Vector3.ZERO

## Ось для текстур кубического блока (поддержка старых и новых данных).
static func get_texture_axis(rotation: Vector3) -> Vector3:
	if _is_legacy_axis(rotation):
		return rotation
	var ax: float = absf(rotation.x)
	var ay: float = absf(rotation.y)
	var az: float = absf(rotation.z)
	if ax >= ay and ax >= az and ax > 0.0:
		return Vector3.RIGHT if rotation.x > 0.0 else Vector3.LEFT
	if ay >= az and ay > 0.0:
		return Vector3.UP if rotation.y > 0.0 else Vector3.DOWN
	if az > 0.0:
		return Vector3.BACK if rotation.z > 0.0 else Vector3.FORWARD
	return Vector3.ZERO
