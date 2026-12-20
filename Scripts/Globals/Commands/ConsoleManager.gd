extends Node

var thread: Thread = Thread.new()
var _stdin_running: bool = true
var _stdin_mutex: Mutex = Mutex.new()

func _ready() -> void:
	if OS.has_feature("dedicated_server"):
		print(r"""
 ███▀█▄  ███ █▄  ▄██▀█▄  ███     ▄██▀▄▀█▄       ███▀█▄                              
▀███▄▄   ███ ██  ███ ██ ▀███     ███ █ ██      ▀███▄▄  ▄█▀█▄ ▄█▀▀▄ ██ ▄▄ ▄█▀█▄ ▄█▀▀▄
 ▄▄▄ ██ ▀███▀█▄ ▀███▀██  ███ ▄▄ ▀███   ██       ▄▄▄ ██ ██▀▀  ██    ▐█ █▌ ██▀▀  ██   
 ▀▀▀▀▀▀  ▀▀▀ ▀▀  ▀▀▀ ▀▀   ▀▀▀▀▀  ▀▀▀    ▀       ▀▀▀▀▀▀  ▀▀▀  ▀▀     ▀▀▀   ▀▀▀  ▀▀                                                  
""")
		print("Console ready. Type commands in terminal.")
		thread.start(_stdin_thread)

func _stdin_thread() -> void:
	while true:
		# Проверяем флаг под защитой мьютекса
		_stdin_mutex.lock()
		if not _stdin_running:
			_stdin_mutex.unlock()
			return
		_stdin_mutex.unlock()
		
		var line: String = OS.read_string_from_stdin()
		if line != "":
			line = line.strip_edges()
			if line != "":
				call_deferred("execute", line)

func execute(line: String) -> void:
	var args: Array = line.split(" ", false)
	if args.is_empty():
		return
	match args[0]:
		"stop": _command_stop()
		"kick": _command_kick(args)
		"test": print("This is test message!")

## kick <ник|id> [причина] — отключить игрока от сервера.
## Возвращает true, если игрок найден и отключён.
func _command_kick(args: Array) -> bool:
	if not multiplayer.is_server():
		print("Команда kick доступна только на сервере")
		return false
	if args.size() < 2:
		print("Использование: kick <ник|id> [причина]")
		return false
	var target: String = str(args[1]).strip_edges()
	var reason: String = "кикнут администратором"
	if args.size() >= 3:
		reason = " ".join(args.slice(2))
	var players_node: Node = get_tree().root.get_node_or_null("Main/Map/Players")
	if players_node == null:
		print("Список игроков недоступен")
		return false
	for player: Node in players_node.get_children():
		var nickname: String = str(player.get("nickname"))
		var player_id: int = int(player.get("player_id"))
		if nickname == target or str(player_id) == target or str(player.name) == target:
			print("Кик игрока: ", nickname, " (", player_id, "). Причина: ", reason)
			MultiplayerManager.kick_player(player_id, reason)
			return true
	print("Игрок не найден: ", target)
	return false

#func _command_stop() -> void:
	#print('Server is stopping')
	#get_tree().root.get_node("Main/Map").save()
	#print('Map saved')
	#print('Server is stoped')
	#OS.kill(OS.get_process_id())
func _command_stop() -> void:
	print('Server is stopping')
	get_tree().root.get_node("Main/Map").save()
	print('Map saved')
	SaveManager.save_all()
	print('Players saved')
	
	# Даём потоку команду завершиться
	# (нужно добавить флаг или использовать Mutex)
	# ... ваш механизм остановки ...
	
	# Сигнализируем потоку, что пора завершаться
	_stdin_mutex.lock()
	_stdin_running = false
	_stdin_mutex.unlock()
	
	# Дожидаемся завершения потока (это критично!)
	if thread.is_started():
		thread.wait_to_finish()
	
	print('Server is stopped')
	#get_tree().quit()
	OS.kill(OS.get_process_id())
