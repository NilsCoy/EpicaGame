extends Node

func send(from: Node, message: String) -> void:
	if from != null:
		if message[0] == "/":
			send_command(from.player_id, message.substr(1).split(" "))
		else:
			send_broadcast(from.name + ": " + message)
			MultiplayerManager.rpc_id(1, "send_log", from.name + ": " + message)

#func send_message(to: int , message: String) -> void:
	#rpc_id(1, "_send_message_to_server", to, message)
#
#@rpc("any_peer", "reliable")
#func _send_message_to_server(to: int, message: String) -> void:
	#if multiplayer.is_server():
		#for player: CharacterBody3D in get_tree().get_nodes_in_group("Players"):
			#if player.player_id == to:
				#rpc_id(player.player_id, "_message", message)

@rpc("authority", "reliable")
func _message(message: String) -> void:
	for player: CharacterBody3D in get_tree().get_nodes_in_group("Players"):
		if player.player_id == multiplayer.get_unique_id():
			player.user_interface.chat.add_text(message)

func send_broadcast(message: String) -> void:
	rpc_id(1, "_send_broadcast_to_server", message)

@rpc("any_peer", "reliable")
func _send_broadcast_to_server(message: String) -> void:
	if multiplayer.is_server():
		rpc("_broadcast", message)

@rpc("authority", "reliable")
func _broadcast(message: String) -> void:
	for player: CharacterBody3D in get_tree().get_nodes_in_group("Players"):
		player.user_interface.chat.add_text(message)

func send_command(from: int, command: Array) -> void:
	rpc_id(1, "_send_command_to_server", from, command)
	
	#match command[0]:
		#"help": _command_help(from, command)
		#"say": _command_say(from, command)
		#"summon": _command_summon(from, command)
		#"damage": _command_damage(from, command)
		#"gamemode": _command_gamemode(from, command)
		#"spawnpoint": _command_spawnpoint(from, command)
		#"setspawn": _command_setspawn(from, command)
		#"save": _command_save(from, command)
		#"restart": _command_restart(from, command)
		#"test": _command_test(from, command)
		#_:
			#send_message(from, 'Неправильная команда!')
			#send_message(from, 'Список команд: /help')

@rpc("any_peer", "reliable")
func _send_command_to_server(from: int, command: Array) -> void:
	if multiplayer.is_server():
		for player: CharacterBody3D in get_tree().get_nodes_in_group("Players"):
			if player.player_id == from:
				MultiplayerManager.send_log(str(player.name, " -> ", command))
				match command[0]:
					"help": _command_help(player, command)
					"broadcast": _command_broadcast(player, command)
					"say": _command_say(player, command)
					"msg": _command_msg(player, command)
					"gamemode": _command_gamemode(player, command)
					"save": _command_save(player, command)
					"setspawn": _command_setspawn(player, command)
					"spawnpoint": _command_spawnpoint(player, command)
					"summon": _command_summon(player, command)
					"time": _command_time(player, command)
					"setblock": _command_setblock(player, command)
					"we": _command_we(player, command)
					_:
						#send_message(player.player_id, 'Неправильная команда!')
						#send_message(player.player_id, 'Список команд: /help')
						rpc_id(player.player_id, "_message", 'Неправильная команда!')
						rpc_id(player.player_id, "_message", 'Список команд: /help')

func _command_help(from: Node, command: Array) -> void:
	rpc_id(from.player_id, '_message', '/help -> Просмотр списка команд')
	rpc_id(from.player_id, '_message', '/broadcast -> Отправить уведомление на весь сервер')
	rpc_id(from.player_id, '_message', '/say -> Отправить серверное сообщение игроку')
	rpc_id(from.player_id, '_message', '/msg -> Отправить личное сообщение игроку')
	rpc_id(from.player_id, '_message', '/save -> Сохранить мир')
	rpc_id(from.player_id, '_message', '/setspawn -> Установить начальную точку спавна')
	rpc_id(from.player_id, '_message', '/spawnpoint -> Установить точку спавна игрока')
	rpc_id(from.player_id, '_message', '/gamemode -> Смена режима пользователя')
	rpc_id(from.player_id, '_message', '/summon -> Призвать сущность')
	rpc_id(from.player_id, '_message', '/time -> Изменить время')
	rpc_id(from.player_id, '_message', '/setblock -> поставить блок')
	rpc_id(from.player_id, '_message', '/we -> команды WorldEdit (выделение, схемы, поворот)')

func _command_broadcast(from: Node, command: Array) -> void:
	if command.size() >= 2:
		var message: String = " ".join(command.slice(1))
		rpc('_message', message)
	else:
		rpc_id(from.player_id, '_message', 'Неправильная команда!')
		rpc_id(from.player_id, '_message', 'Используй: /broadcast <message>')

func _command_msg(from: Node, command: Array) -> void:
	if command.size() >= 3:
		var has_found: bool = false 
		for p: CharacterBody3D in Global.main_scene.map.players.get_children():
			if p.nickname == command[1]:
				has_found = true
				var message: String = " ".join(command.slice(2))
				rpc_id(p.player_id, '_message', '{n} -> you: {m}'.format({'n': from.nickname, 'm': message}))
				rpc_id(from.player_id, '_message', 'you -> {n}: {m}'.format({'n': p.nickname, 'm': message}))
				break
		if not(has_found):
			rpc_id(from.player_id, '_message', 'Этот игрок не найден!')
	else:
		rpc_id(from.player_id, '_message', 'Неправильная команда!')
		rpc_id(from.player_id, '_message', 'Используй: /msg <nickname> <message>')

func _command_setspawn(from: Node, command: Array) -> void:
	if command.size() == 1:
		rpc_id(from.player_id, "_message", 'Точка мирового спавна переопределена на координаты игрока')
		Settings.world['settings']['spawn_position'] = [from.position.x, from.position.y, from.position.z]
		Settings.world['settings']['spawn_rotation'] = [from.model.model.rotation.x, from.model.model.rotation.y, from.model.model.rotation.z]
		Settings.save_world_settings()
		Global.main_scene.map.update_spawn()

func _command_gamemode(from: Node, command: Array) -> void:
	if command.size() == 2:
		if int(command[1]) >= 0 and int(command[1]) <= 2:
			from.rpc('switch_gamemode', int(command[1]))
			from.switch_gamemode(int(command[1]))
			#from.switch_gamemode(int(command[1]))
			#from.rpc_id(from.player_id, 'switch_gamemode', int(command[1]))
			match command[1]:
				"0": rpc_id(from.player_id, '_message', 'Ваш режим сменен на survival')
				"1": rpc_id(from.player_id, '_message', 'Ваш режим сменен на creative')
				"2": rpc_id(from.player_id, '_message', 'Ваш режим сменен на spectator')
		else:
			rpc_id(from.player_id, '_message', 'Неправильная команда!')
			rpc_id(from.player_id, '_message', 'Используй: /gamemode <number>')
			rpc_id(from.player_id, '_message', '0: survival')
			rpc_id(from.player_id, '_message', '1: creative')
			rpc_id(from.player_id, '_message', '2: spectator')
	else:
		rpc_id(from.player_id, '_message', 'Неправильная команда!')
		rpc_id(from.player_id, '_message', 'Используй: /gamemode <number>')
		rpc_id(from.player_id, '_message', '0: survival')
		rpc_id(from.player_id, '_message', '1: creative')
		rpc_id(from.player_id, '_message', '2: spectator')

#func _command_restart(from: Node, command: Array) -> void:
	#if command.size() == 2:
		#match command[1]:
			#'game':
				#get_tree().reload_current_scene()
			#'server':
				#pass
			#_:
				#send_message(from.player_id, 'Неправильная команда!')
				#send_message(from.player_id, 'Используй: /restart <game/server>')
	#else:
		#send_message(from.player_id, 'Неправильная команда!')
		#send_message(from.player_id, 'Используй: /restart <game/server>')

func _command_save(from: Node, command: Array) -> void:
	rpc_id(from.player_id, '_message', 'Мир сохранен!')
	FileManager.call_save_on_all_nodes(get_tree().root)

func _command_spawnpoint(from: Node, command: Array) -> void:
	if command.size() == 1:
		rpc_id(from.player_id, '_message', 'Точка спавна переопределена на координаты игрока')
		from.spawn_position = from.position
		from.spawn_rotation = from.model.model.rotation
	elif command.size() == 4:
		rpc_id(from.player_id, '_message', 'Точка спавна переопределена на координаты: {x}, {y}, {z}'.format(
			{'x':command[1], 'y':command[2], 'z':command[3]}
			))
		from.spawn_position = Vector3(float(command[1]), float(command[2]), float(command[3]))
		from.spawn_rotation = Vector3.ZERO
	elif command.size() == 7:
		rpc_id(from.player_id, '_message', 'Точка спавна переопределена на координаты: {x}, {y}, {z} | {nx}, {ny}, {nz}'.format(
		{'x':command[1], 'y':command[2], 'z':command[3], 'nx':command[4], 'ny':command[5], 'nz':command[6]}
		))
		from.spawn_position = Vector3(float(command[1]), float(command[2]), float(command[3]))
		from.spawn_rotation = Vector3(float(command[4]), float(command[5]), float(command[6]))

#func _command_gamemode(from: Node, command: Array) -> void:
	#if command.size() == 2:
		#if int(command[1]) >= 0 and int(command[1]) <= 2:
			#from.switch_gamemode(int(command[1]))
			#match command[1]:
				#"0": send_message(from.player_id, "Ваш режим сменен на survival")
				#"1": send_message(from.player_id, "Ваш режим сменен на creative")
				#"2": send_message(from.player_id, "Ваш режим сменен на spectator")
		#else:
			#send_message(from.player_id, 'Неправильная команда!')
			#send_message(from.player_id, 'Используй: /gamemode <number>')
			#send_message(from.player_id, '0: survival')
			#send_message(from.player_id, '1: creative')
			#send_message(from.player_id, '2: spectator')
	#else:
		#send_message(from.player_id, 'Неправильная команда!')
		#send_message(from.player_id, 'Используй: /gamemode <number>')
		#send_message(from.player_id, '0: survival')
		#send_message(from.player_id, '1: creative')
		#send_message(from.player_id, '2: spectator')

func _command_say(from: Node, command: Array) -> void:
	if command.size() >= 3:
		var has_found: bool = false 
		for p: CharacterBody3D in Global.main_scene.map.players.get_children():
			if p.nickname == command[1]:
				has_found = true
				var message: String = " ".join(command.slice(1))
				rpc_id(p.player_id, '_message', message)
				rpc_id(from.player_id, '_message', 'Server -> {n}: {m}'.format({'n': p.nickname, 'm': message}))
				break
		if not(has_found):
			rpc_id(from.player_id, '_message', 'Этот игрок не найден!')
	else:
		rpc_id(from.player_id, '_message', 'Неправильная команда!')
		rpc_id(from.player_id, '_message', 'Используй: /say <nickname> <message>')

#func _command_damage(from: Node, command: Array) -> void:
	#if command.size() == 2:
		#var component: Node = from.components.get_component('HealthComponent')
		#if component != null:
			#component.take_damage(null, float(command[1]))
			#send_message(from.player_id, 'Вам нанесен урон: '+str(command[1]))
		#else:
			#send_message(from.player_id, 'Не найден компонент здоровья!')
	#else:
		#send_message(from.player_id, 'Неправильная команда!')
		#send_message(from.player_id, 'Используй: /damage <amount>')

func _command_summon(from: Node, command: Array) -> void:
	if command.size() == 3:
		for i: int in range(int(command[2])):
			var path: String = "res://Scenes/Entities/" + command[1] + ".tscn"
			var entity_res: Resource = load(path)
			var entity: CharacterBody3D = entity_res.instantiate()
			entity.position = from.position
			entity.rotation = from.model.model.rotation
			Global.main_scene.map.entities.add_child(entity)
			rpc_id(from.player_id, '_message', 'Сущность: {e} созданно x{a} раз'.format({'e':command[1], 'a':command[2]}))
	elif command.size() == 2:
		var path: String = "res://Scenes/Entities/" + command[1] + ".tscn"
		var entity_res: Resource = load(path)
		var entity: CharacterBody3D = entity_res.instantiate()
		entity.position = from.position
		entity.rotation = from.model.model.rotation
		Global.main_scene.map.entities.add_child(entity)
		rpc_id(from.player_id, '_message', 'Сущность: {e} созданно 1 раз'.format({'e':command[1]}))
	else:
		rpc_id(from.player_id, '_message', 'Неправильная команда!')
		rpc_id(from.player_id, '_message', 'Используй: /summon <type> <amount>')

func _command_time(from: Node, command: Array) -> void:
	if command.size() == 3:
		get_tree().root.get_node("Main/Sky3D").current_time = float(command[2])
		var current_time: float = get_tree().root.get_node("Main/Sky3D").current_time
		var game_date: String = get_tree().root.get_node("Main/Sky3D").game_date
		var game_time: String = get_tree().root.get_node("Main/Sky3D").game_time
		rpc_id(from.player_id, '_message', 'Установлено время: {date} {time} ({current_time})'.format({'date':game_date,'time':game_time,'current_time':str(current_time)}))
	elif command.size() == 2:
		var game_date: String = get_tree().root.get_node("Main/Sky3D").game_date
		var game_time: String = get_tree().root.get_node("Main/Sky3D").game_time
		var current_time: float = get_tree().root.get_node("Main/Sky3D").current_time
		rpc_id(from.player_id, '_message', 'Текущее время: {date} {time} ({current_time})'.format({'date':game_date,'time':game_time,'current_time':str(current_time)}))
	else:
		var game_date: String = get_tree().root.get_node("Main/Sky3D").game_date
		var game_time: String = get_tree().root.get_node("Main/Sky3D").game_time
		var current_time: float = get_tree().root.get_node("Main/Sky3D").current_time
		rpc_id(from.player_id, '_message', 'Текущее время: {date} {time} ({current_time})'.format({'date':game_date,'time':game_time,'current_time':str(current_time)}))
		rpc_id(from.player_id, '_message', '(Доп.) Используй: /time <get/set> <value>')

func _command_setblock(from: Node, command: Array) -> void:
	if command.size() == 2:
		from.rpc_id(from.player_id,'_place_block',100,command[1])
		rpc_id(from.player_id, '_message', 'Блок {id} был установлен по направлению взгляда'.format({'id':command[1]}))
	if command.size() == 5:
		WorldEdit.set_block(Vector3i(int(command[3]),int(command[4]),int(command[5])),command[2])
		rpc_id(from.player_id, '_message', 'Блок {id} был установлен на {x}, {y}, {z}'.format({'id':command[1],'x':command[3],'y':command[4],'z':command[5]}))
	else:
		rpc_id(from.player_id, '_message', 'Используй: /setblock <block_id> <x> <y> <z>')

## Направления, которые понимает /we expand.
const WE_DIRECTIONS: Array[String] = [
	"up", "down", "right", "left", "forward", "front", "backward", "back",
	"north", "south", "east", "west"
]

## /we expand <кол-во> [направление] — расширить выделение.
## Если направление не указано, клиент берёт направление взгляда камеры.
func _command_we(from: Node, command: Array) -> void:
	if command.size() < 2:
		_we_usage(from)
		return

	var action: String = str(command[1]).to_lower()
	match action:
		"expand", "shrink":
			var amount: int = 1
			var direction: String = ""
			var valid: bool = true
			for i: int in range(2, command.size()):
				var arg: String = str(command[i]).strip_edges().to_lower()
				if arg.is_valid_int():
					amount = int(arg)
				elif arg in WE_DIRECTIONS:
					direction = arg
				else:
					valid = false
			if not valid or amount == 0:
				_we_usage(from)
				return
			rpc_id(from.player_id, "_we_apply", action, amount, direction)
		"clear":
			rpc_id(from.player_id, "_we_apply", "clear", 0, "")
		"info":
			rpc_id(from.player_id, "_we_apply", "info", 0, "")
		"rotate":
			var angle: int = 90
			if command.size() >= 3 and str(command[2]).strip_edges().is_valid_int():
				angle = int(command[2])
			if angle != 90 and angle != -90:
				_we_usage(from)
				return
			rpc_id(from.player_id, "_we_apply", "rotate", angle, "")
		"mirror":
			var axis: int = -1
			if command.size() >= 3:
				match str(command[2]).strip_edges().to_lower():
					"x":
						axis = 0
					"y":
						axis = 1
					"z":
						axis = 2
			if axis < 0:
				_we_usage(from)
				return
			rpc_id(from.player_id, "_we_apply", "mirror", axis, "")
		"schem", "schematics", "schema":
			_command_we_schem(from, command)
		_:
			_we_usage(from)

## /we schem list|save <название>|load <название>.
func _command_we_schem(from: Node, command: Array) -> void:
	if command.size() < 3:
		_we_schem_usage(from)
		return
	var sub: String = str(command[2]).strip_edges().to_lower()
	match sub:
		"list":
			var names: Array[String] = WorldEdit.list_schematics()
			if names.is_empty():
				rpc_id(from.player_id, '_message', 'Схемы не найдены. Папка сервера: ' + WorldEdit.get_schem_dir())
				return
			rpc_id(from.player_id, '_message', 'Схемы (%d), папка сервера: %s' % [
				names.size(), WorldEdit.get_schem_dir()
			])
			for schem_name: String in names:
				rpc_id(from.player_id, '_message', '  ' + schem_name)
		"save":
			if command.size() < 4:
				_we_schem_usage(from)
				return
			var save_name: String = " ".join(command.slice(3)).strip_edges()
			if save_name == "":
				_we_schem_usage(from)
				return
			rpc_id(from.player_id, "_we_schem_apply", "save", save_name)
		"load":
			if command.size() < 4:
				_we_schem_usage(from)
				return
			var load_name: String = " ".join(command.slice(3)).strip_edges()
			if load_name == "":
				_we_schem_usage(from)
				return
			rpc_id(from.player_id, "_we_schem_apply", "load", load_name)
		_:
			_we_schem_usage(from)

## Подсказка по команде /we.
func _we_usage(from: Node) -> void:
	rpc_id(from.player_id, '_message', 'Команды WorldEdit:')
	rpc_id(from.player_id, '_message', '/we info — сведения о выделении')
	rpc_id(from.player_id, '_message', '/we clear — снять выделение')
	rpc_id(from.player_id, '_message', '/we expand <кол-во> [направление] — расширить')
	rpc_id(from.player_id, '_message', '/we shrink <кол-во> [направление] — уменьшить')
	rpc_id(from.player_id, '_message', '/we rotate <90|-90> — повернуть вокруг оси Y')
	rpc_id(from.player_id, '_message', '/we mirror <x|y|z> — отразить выделение')
	rpc_id(from.player_id, '_message', '/we schem — схемы: save/load/list')
	rpc_id(from.player_id, '_message', 'Штамп схем — панель «Штамп схем» и кнопка «Браузер схем»')
	rpc_id(from.player_id, '_message', 'Направления: up, down, right, left, forward, backward')

## Подсказка по команде /we schem.
func _we_schem_usage(from: Node) -> void:
	rpc_id(from.player_id, '_message', 'Команды схем:')
	rpc_id(from.player_id, '_message', '/we schem list — список схем на сервере')
	rpc_id(from.player_id, '_message', '/we schem save <название> — сохранить выделение')
	rpc_id(from.player_id, '_message', '/we schem load <название> — вставить и выделить')

## Клиентская часть команд схем: сохраняет/загружает на сервере.
@rpc("authority", "call_local", "reliable")
func _we_schem_apply(action: String, schem_name: String) -> void:
	match action:
		"save":
			WorldEdit.save_schematic(schem_name)
		"load":
			WorldEdit.load_schematic(schem_name, WorldEdit.get_schematic_origin())
		_:
			_message('Неизвестная команда схем: ' + action)

## Выполняется на клиенте: меняет локальное выделение (направление камеры доступно только там).
@rpc("authority", "call_local", "reliable")
func _we_apply(action: String, amount: int, direction: String) -> void:
	match action:
		"expand":
			if not WorldEdit.expand_selection(amount, direction):
				_message('Не удалось расширить выделение (оно не задано или направление нулевое)')
			else:
				_message(WorldEdit.get_selection_summary())
		"shrink":
			if not WorldEdit.expand_selection(-absi(amount), direction):
				_message('Не удалось уменьшить выделение (оно не задано или направление нулевое)')
			else:
				_message(WorldEdit.get_selection_summary())
		"clear":
			WorldEdit.clear_selection()
			_message('Выделение снято')
		"info":
			_message(WorldEdit.get_selection_summary())
		"rotate":
			WorldEdit.rotate_selection(amount)
		"mirror":
			WorldEdit.mirror_selection(amount)
