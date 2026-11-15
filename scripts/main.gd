extends Node
## Вход в игру: меню и запуск партии.
## Ключи запуска (после «--»): solo, host, join=адрес, server, seed=число.
## Для проверки: shot=путь at=секунды (снимок и выход), night (сразу ночь), day=N (начать с дня N),
## reveal (без тумана), cam=x,z,масштаб, hero=x,z,масштаб (поставить героя), auto=catapult|ballista|chop|mine|fight|keys|horn|die (сценарий без игрока),
## army (казармы мечников и лучников построены, склад полон, по шесть бойцов уже стоят),
## army2 (обе казармы построены и улучшены: два отряда мечников и десять лучников),
## workers (хижина построена, трое работяг готовы),
## crew (казарма лучников построена и полна, на обеих надвратных башнях расчёт уже стоит),
## train (казарма мечников, казарма лучников и хижина построены, людей нет, склад полон),
## northgate (средний сегмент северной стены уже прорублен воротами),
## nettest (клиент печатает полученное состояние и выходит).

var _game: Game
var _net: NetSession
var _menu: Control
var _status: Label
var _address: LineEdit
var _args := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if _args.has("server"):
		_start("server")
	elif _args.has("host"):
		_start("host")
	elif _args.has("join"):
		_join(_args["join"])
	elif _args.has("solo") or _args.has("shot"):
		_start("solo")
	else:
		_build_menu()


func _seed() -> int:
	return int(_args.get("seed", "7"))


func _make_net() -> void:
	_net = NetSession.new()
	_net.name = "Net"
	add_child(_net)


func _start(mode: String) -> void:
	if _menu != null:
		_menu.queue_free()
		_menu = null
	if mode == "host" or mode == "server":
		_make_net()
		var err := _net.host()
		if err != OK:
			push_error("Не удалось открыть порт %d" % NetSession.PORT)
			if _status != null:
				_status.text = "Не удалось открыть порт %d — возможно, игра уже запущена" % NetSession.PORT
			_net.queue_free()
			_net = null
			return
		print("Сервер слушает порт %d" % NetSession.PORT)
	_game = Game.new()
	_game.name = "Game"
	_game.args = _args
	_game.net = _net
	add_child(_game)
	if _net != null:
		_net.game = _game
	_game.finished.connect(_restart)
	_game.start(mode, _seed())


func _join(address: String) -> void:
	_make_net()
	if _net.join(address) != OK:
		if _status != null:
			_status.text = "Неверный адрес"
		_net.queue_free()
		_net = null
		return
	if _status != null:
		_status.text = "Подключаюсь к %s…" % address
	_net.welcomed.connect(_on_welcome)
	_net.failed.connect(_on_net_failed)


func _on_welcome(full: Dictionary, id: int) -> void:
	if _menu != null:
		_menu.queue_free()
		_menu = null
	_game = Game.new()
	_game.name = "Game"
	_game.args = _args
	_game.net = _net
	add_child(_game)
	_net.game = _game
	_game.finished.connect(_restart)
	_game.start_client(full, id)


func _on_net_failed(reason: String) -> void:
	if _game != null:
		_restart()
	elif _status != null:
		_status.text = reason
		_net.queue_free()
		_net = null


func _restart() -> void:
	if _net != null:
		_net.close()
	get_tree().reload_current_scene()


func _build_menu() -> void:
	_menu = Control.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_menu)
	var back := ColorRect.new()
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.color = Color(0.07, 0.08, 0.1)
	_menu.add_child(back)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override("separation", 14)
	_menu.add_child(box)
	var title := Label.new()
	title.text = "ОСАДА"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 72)
	title.add_theme_color_override("font_color", Color(0.96, 0.9, 0.76))
	box.add_child(title)
	var sub := Label.new()
	sub.text = "Защити камень души. Днём — вылазки и стройка, ночью — штурм."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", Color(0.7, 0.68, 0.62))
	box.add_child(sub)
	box.add_child(_button("Играть одному", func() -> void: _start("solo")))
	box.add_child(_button("Создать игру на двоих", func() -> void: _start("host")))
	_address = LineEdit.new()
	_address.placeholder_text = "адрес хоста, например 192.168.1.20"
	_address.text = "127.0.0.1"
	_address.add_theme_font_size_override("font_size", 18)
	box.add_child(_address)
	box.add_child(_button("Присоединиться", func() -> void: _join(_address.text.strip_edges())))
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", Color(1.0, 0.75, 0.45))
	box.add_child(_status)


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(action)
	return b
