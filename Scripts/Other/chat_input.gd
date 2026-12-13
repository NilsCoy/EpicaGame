extends LineEdit
## Поле ввода чата: история отправленных сообщений и команд.
## Стрелка вверх — предыдущее сообщение, вниз — следующее (до пустой строки).

const MAX_HISTORY: int = 100

var _history: Array[String] = []
var _history_index: int = 0
var _draft: String = ""

func _ready() -> void:
	text_submitted.connect(_on_text_submitted)

func _on_text_submitted(new_text: String) -> void:
	var message: String = new_text.strip_edges()
	if message != "" and (
			_history.is_empty() or _history[_history.size() - 1] != message):
		_history.append(message)
		if _history.size() > MAX_HISTORY:
			_history.pop_front()
	_history_index = _history.size()
	_draft = ""

func _gui_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var code: int = key.keycode
	if code == KEY_UP:
		_navigate_history(-1)
		accept_event()
	elif code == KEY_DOWN:
		_navigate_history(1)
		accept_event()

## Перемещает по истории: -1 — старее, +1 — новее. На границе возвращает
## недописанный текст, который был в поле до первого нажатия стрелки.
func _navigate_history(direction: int) -> void:
	if _history.is_empty():
		return
	if _history_index >= _history.size() and direction < 0:
		_draft = text
	var new_index: int = clampi(
		_history_index + direction, 0, _history.size()
	)
	if new_index == _history_index:
		return
	_history_index = new_index
	if _history_index >= _history.size():
		text = _draft
	else:
		text = _history[_history_index]
	caret_column = text.length()
