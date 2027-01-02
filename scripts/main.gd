extends Node
## Вход в игру: меню и запуск партии.
## Ключи запуска (после «--»): solo, host, join=адрес, server, seed=число.
## touch (сенсорная раскладка), также на компьютере для проверки.
## Для проверки: shot=путь at=секунды (снимок и выход), night (сразу ночь), day=N (начать с дня N, от 1 до числа ночей),
## reveal (без тумана), cam=x,z,масштаб, hero=x,z,масштаб (поставить героя), auto=catapult|ballista|chop|mine|fight|keys|horn|die (сценарий без игрока),
## army (казармы мечников и лучников построены, склад полон, по шесть бойцов уже стоят),
## army2 (обе казармы построены и улучшены: два отряда мечников и десять лучников),
## workers (хижина построена, трое работяг готовы),
## workers6 (хижина построена и улучшена, шестеро работяг готовы),
## knives (кузница построена, ножи работягам уже куплены),
## forge_arms или forge_arms=меч,лук,мушкет (кузница стоит, уровни веток 0..2; без числа — все по 1),
## crew (казарма лучников построена и полна, на обеих надвратных башнях расчёт уже стоит),
## watch (южная дозорная вышка построена, казарма лучников полна, лучник уже на площадке),
## train (казарма мечников, казарма лучников и хижина построены, людей нет, склад полон),
## quarry (каменоломня построена; вместе с workers работяги идут за камнем),
## mine (шахта построена, мост цел; вместе с workers хижина сразу в режиме «железо»),
## northgate (средний сегмент северной стены уже прорублен воротами),
## pitch (все сегменты наружной стены со вторым ярусом, казарма лучников улучшена: жаровни со смолой горят),
## nettest (клиент печатает полученное состояние и выходит).
## menu versions (показать встроенные заметки без сети).
## menu (показать меню даже вместе с shot= и at=, снять кадр и выйти).
## victory (сразу сцена победы без партии; вместе с shot= и at= снимает кадр и выходит).
## victory ranger (следопытка), victory duo (оба героя). Без партии уровни и здоровье не показываем.
## pick (экран выбора героя без партии; вместе с shot= и at= снимает кадр и выходит).
## plan (открыть план двора, как при удержании Tab, для снимка).
## pause (в одиночной партии сразу меню паузы; вместе с shot= и at= снимает кадр и выходит).
## settings (в главном меню сразу панель графики; вместе с menu, shot= и at= снимает кадр и выходит).
## gfx=low|med|high (уровень графики на этот запуск, в настройках не запоминается).
## tip=gate (подсказка южных ворот без мыши), tip=enemy (вместе с night — подсказка первого живого врага в обзоре).
## yaw=45 (камера повёрнута, как после нажатия X/C в обзоре: проверка вида поворота кадром).
## perf (раз в секунду статистика длины кадра, кадры длиннее 33 мс — строкой сразу).
## models (просмотр моделей из assets/models без партии: ряд копий, обзор, свет, анимации; model=имя ставит её сразу; вместе с shot= и at= снимает кадр и выходит).

const _Mobile := preload("res://scripts/view/mobile_ui.gd")
const _TitleScene := preload("res://scripts/view/title_scene.gd")
const _TitleAudio := preload("res://scripts/view/title_audio.gd")
const _LanBeacon := preload("res://scripts/net/lan_beacon.gd")
const _LAN_SEARCH := "Поиск игры в локальной сети…"
const _HeroPick := preload("res://scripts/view/hero_pick.gd")
const _VictoryScene := preload("res://scripts/view/victory_scene.gd")
const _ModelAdmin := preload("res://scripts/view/model_admin.gd")
const _SoloSave := preload("res://scripts/core/solo_save.gd")
const _GameUpdate := preload("res://scripts/game_update.gd")

var _game: Game
var _net: NetSession
var _menu: Control
var _status: Label
var _address: LineEdit
var _beacon := _LanBeacon.new()
var _lan_role := ""
var _nearby: Button
var _next_host: Button
var _servers := PackedStringArray()
var _selected_host := ""
var _args := {}
var _menu_time := 0.0
var _menu_shot := false
var _victory: Node
var _victory_time := 0.0
var _victory_shot := false
var _pause: CanvasLayer
var _home: Control
var _network_page: Control
var _settings_back: Button
var _versions_back: Button
var _offer: Control
var _offer_text: Label
var _offer_update: Button
var _versions_panel: Control
var _update: Node
var _updating := false
# Игрок уже ушёл из пустого меню: вопрос на партию и на «Подключаюсь…» не кладём.
var _left_menu := false
var _pick: Node
var _pick_role := ""
var _pick_time := 0.0
var _pick_shot := false
## Пусто — ключи запуска. Экран выбора записывает сюда модель перед стартом партии.
var _chosen_look := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if OS.has_feature("android"):
		get_tree().quit_on_go_back = false
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE)
	GfxSettings.load_from_disk()
	if _args.has("gfx"):
		GfxSettings.set_level_key(String(_args["gfx"]))
	GfxSettings.apply_viewport(get_viewport())
	GfxSettings.apply_render()
	# Раньше меню и партии: просмотр не поднимает карту и симуляцию.
	if _args.has("models"):
		_open_models()
	elif _args.has("victory"):
		var preview := _VictoryScene.Result.new()
		if _args.has("duo") or not _args.has("ranger"):
			preview.levels["hero_meshy"] = 0
		if _args.has("duo") or _args.has("ranger"):
			preview.levels["hero_red"] = 0
		_open_victory(preview)
	elif _args.has("pick"):
		_open_pick("solo")
	elif _args.has("menu"):
		_build_menu()
	elif _args.has("server"):
		_start("server")
	elif _args.has("host"):
		_start("host")
	elif _args.has("join"):
		_join(_args["join"])
	elif _args.has("solo") or _args.has("shot"):
		_start("solo")
	else:
		_build_menu()
		_maybe_offer_update()


func _open_models() -> void:
	# Без class_name: новый скрипт подключаем через preload, не через кэш классов.
	var admin: Node3D = _ModelAdmin.new() as Node3D
	admin.name = "ModelAdmin"
	add_child(admin)


func _seed() -> int:
	return int(_args.get("seed", "7"))


func _make_net() -> void:
	_net = NetSession.new()
	_net.name = "Net"
	add_child(_net)


func _continue_solo() -> void:
	if _net != null or _game != null:
		return
	var save := _SoloSave.new()
	var dawn := save.read()
	if dawn.is_empty():
		_status.text = save.error
		return
	_chosen_look = dawn.sim.st.heroes[1].look
	_start("solo", dawn)


func _start(mode: String, dawn: Dictionary = {}) -> void:
	_left_menu = true
	if _menu != null:
		_drop_menu()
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
	_game.chosen_look = _chosen_look
	add_child(_game)
	if _net != null:
		_net.game = _game
	_game.finished.connect(_restart)
	_game.pause_requested.connect(_open_pause.bind(true))
	if dawn.is_empty():
		_game.start(mode, _seed())
	else:
		_game.resume_solo(dawn.sim, dawn.local)
	if mode == "solo" and OS.has_feature("android"):
		_report_solo(_game)
	if mode == "solo" and _args.has("pause"):
		_game.ready_view()
		_open_pause()


func _report_solo(game: Game) -> void:
	while is_instance_valid(game) and game == _game and not game._shown:
		await get_tree().process_frame
	if is_instance_valid(game) and game == _game:
		await RenderingServer.frame_post_draw
		if not is_instance_valid(game) or game != _game:
			return
		var pad := game.hud.touch
		if pad != null:
			for id: String in ["plan", "pause"]:
				if pad.rects.has(id):
					var point: Vector2 = pad.get_viewport().get_screen_transform() * pad.get_global_transform_with_canvas() * pad.rects[id].get_center()
					print("OSADA_TAP_", id.to_upper(), " ", roundi(point.x), " ", roundi(point.y))
		print("OSADA_SOLO_READY ", Defs.VERSION)


func _notification(what: int) -> void:
	if not OS.has_feature("android") or not is_inside_tree():
		return
	if what == NOTIFICATION_APPLICATION_PAUSED:
		if _game != null and _game.st != null and _game._shown:
			# При рассылке уведомления дерево временно запрещает добавлять окно.
			_open_pause.call_deferred()
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_android_back.call_deferred()


func _android_back() -> void:
	for back in [_versions_back, _settings_back]:
		if is_instance_valid(back) and back.is_visible_in_tree():
			back.pressed.emit()
			return
	if _pause != null:
		_close_pause()
	elif _pick != null:
		_on_pick_back()
	elif _offer != null:
		if not _updating:
			_dismiss_update()
	elif is_instance_valid(_network_page) and _network_page.visible:
		_leave_network()
	elif _game != null:
		if _game.has_method("touch_back") and _game.call("touch_back"):
			return
		if _game.mode == "solo" and _game.st != null and _game._shown:
			_open_pause()
	elif _menu != null:
		_quit()


func _join(address: String) -> void:
	if _net != null:
		return
	_left_menu = true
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


func _open_pick(role: String, taken: String = "", mine: String = "") -> void:
	_left_menu = true
	_pick_role = role
	if _menu != null:
		_drop_menu()
	_drop_pick()
	var pick: Node3D = _HeroPick.new() as Node3D
	pick.name = "HeroPick"
	pick.call("setup", role, taken, mine)
	add_child(pick)
	_pick = pick
	pick.connect("go", _on_pick_go)
	pick.connect("wait_friend", _on_pick_wait)
	pick.connect("cancelled", _on_pick_back)


func _drop_pick() -> void:
	if _pick == null:
		return
	var old := _pick
	_pick = null
	if is_instance_valid(old):
		old.call("release")
		old.queue_free()


func _on_pick_go(look: String) -> void:
	if _pick_role == "guest":
		if _net != null:
			_net.ready_to_play()
		if _pick != null:
			_pick.call("hold_button")
		return
	_chosen_look = look
	_drop_pick()
	_start("solo")


func _on_pick_wait(look: String) -> void:
	if _net != null or _pick_role != "host":
		return
	_make_net()
	var err := _net.host()
	if err != OK:
		if _pick != null:
			_pick.call("show_error", "Не удалось открыть порт %d — возможно, игра уже запущена" % NetSession.PORT)
		_net.queue_free()
		_net = null
		return
	print("Сервер слушает порт %d" % NetSession.PORT)
	_chosen_look = look
	_game = Game.new()
	_game.name = "Game"
	_game.args = _args
	_game.net = _net
	_game.chosen_look = look
	add_child(_game)
	_net.game = _game
	_game.finished.connect(_restart)
	_game.pause_requested.connect(_open_pause.bind(true))
	_game.entered.connect(_drop_pick)
	# Порт слушает, день не идёт, пока друг не нажмёт «В бой».
	_game.start("host", _seed(), true)
	if _pick != null:
		_pick.call("lock", _lan_address())


func _on_pick_back() -> void:
	_drop_pick()
	# Свой обрыв не показываем как потерю связи: меню и так открывается.
	if _net != null and _net.failed.is_connected(_on_net_failed):
		_net.failed.disconnect(_on_net_failed)
	_drop_game()
	_left_menu = false
	_chosen_look = ""
	_pick_role = ""
	_build_menu()


## Запасной адрес на случай, если роутер не пропускает запросы поиска.
func _lan_address() -> String:
	var other := ""
	for raw in IP.get_local_addresses():
		var addr := String(raw)
		if not addr.is_valid_ip_address() or addr.contains(":"):
			continue
		if addr.begins_with("127."):
			continue
		if addr.begins_with("192.168.") or addr.begins_with("10.") or _private_172(addr):
			return addr
		if other == "":
			other = addr
	return other if other != "" else "127.0.0.1"


func _private_172(addr: String) -> bool:
	if not addr.begins_with("172."):
		return false
	var parts := addr.split(".")
	if parts.size() < 2:
		return false
	var n := int(parts[1])
	return n >= 16 and n <= 31


func _on_welcome(full: Dictionary, id: int) -> void:
	# Ключ join= входит в партию сразу. Из меню друг сначала видит выбор героя.
	if _args.has("join"):
		if _menu != null:
			_drop_menu()
		_game = Game.new()
		_game.name = "Game"
		_game.args = _args
		_game.net = _net
		add_child(_game)
		_net.game = _game
		_game.finished.connect(_restart)
		_game.pause_requested.connect(_open_pause.bind(true))
		_game.start_client(full, id)
		return
	if _menu != null:
		_drop_menu()
	_game = Game.new()
	_game.name = "Game"
	_game.args = _args
	_game.net = _net
	add_child(_game)
	_net.game = _game
	_game.finished.connect(_restart)
	_game.pause_requested.connect(_open_pause.bind(true))
	_game.entered.connect(_drop_pick)
	_game.start_client(full, id, true)
	var taken := ""
	var mine := ""
	for hid in _game.st.heroes:
		var h: GameState.Hero = _game.st.heroes[hid]
		if int(hid) == id:
			mine = h.look
		elif taken == "":
			taken = h.look
	_open_pick("guest", taken, mine)


func _on_net_failed(reason: String) -> void:
	if _game != null:
		_restart()
	elif _status != null:
		_status.text = reason
		_net.queue_free()
		_net = null


func _restart() -> void:
	# Перезагрузка сцены не снимает паузу дерева сама.
	get_tree().paused = false
	if _net != null:
		_net.close()
	get_tree().reload_current_scene()


func _process(dt: float) -> void:
	if _pause != null and _game != null and _game.st.over != "":
		_close_pause()
	_poll_lan()
	if _pick != null and not _pick_shot and _args.has("pick") and _args.has("shot"):
		_pick_time += dt
		if _pick_time >= float(_args.get("at", "3")):
			_pick_shot = true
			await Game.save_shot(self, String(_args["shot"]))
			return
	if _menu != null and not _menu_shot and _args.has("menu") and _args.has("shot"):
		_menu_time += dt
		if _menu_time >= float(_args.get("at", "3")):
			_menu_shot = true
			await Game.save_shot(self, String(_args["shot"]))
			return
	if _victory != null and not _victory_shot and _args.has("victory") and _args.has("shot"):
		_victory_time += dt
		if _victory_time < float(_args.get("at", "3")):
			return
		_victory_shot = true
		await Game.save_shot(self, String(_args["shot"]))


func _unhandled_input(event: InputEvent) -> void:
	if _pause != null or _game == null or _victory != null or _game.mode != "solo":
		return
	if event is InputEventKey:
		var key: InputEventKey = event
		if key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_open_pause()


## В одиночной игре останавливаем партию, свет суток, ролики и ввод.
## Само меню — PROCESS_MODE_ALWAYS, иначе кнопки тоже замрут.
func _open_pause(from_touch := false) -> void:
	if _pause != null or _game == null or _victory != null or _game.st == null or _game.st.over != "":
		return
	if _game.mode != "solo" and not from_touch:
		return
	if _game.hud.touch:
		_game.hud.touch.reset()
		_game.touch_menu_open = true
	var menu := PauseMenu.new()
	menu.name = "Pause"
	menu.on_resume = _close_pause
	menu.args = _args
	_pause = menu
	add_child(menu)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.process_mode = Node.PROCESS_MODE_ALWAYS
	menu.add_child(root)
	root.add_child(_menu_veil())
	var hold := CenterContainer.new()
	hold.set_anchors_preset(Control.PRESET_FULL_RECT)
	hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hold)
	# В сети останавливаем только ввод этого игрока. Симуляция и обмен идут дальше.
	if _game.mode != "solo":
		_game.drop_look()
		_open_settings(hold, null)
		return
	var panel := _menu_panel()
	hold.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var title := Label.new()
	title.text = "Пауза"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(0.96, 0.9, 0.76))
	_menu_outline(title, 10)
	box.add_child(title)
	var resume := _button("Продолжить", _close_pause)
	box.add_child(resume)
	_Mobile.log_button(resume, "RESUME")
	var settings := _button("Настройки", func() -> void: _open_settings(hold, panel))
	box.add_child(settings)
	_Mobile.log_button(settings, "PAUSE_SETTINGS")
	box.add_child(_button("Заново", _replay))
	box.add_child(_button("В главное меню", _to_menu))
	box.add_child(_button("Выйти", _quit))
	# Обзор (зажатый Z) держит курсор захваченным — меню мышью нужен видимый курсор.
	_game.drop_look()
	get_tree().paused = true


func _close_pause() -> void:
	get_tree().paused = false
	if _pause == null:
		return
	if _game != null:
		_game.touch_menu_open = false
	_versions_panel = null
	_pause.set_process(false)
	_pause.set_process_input(false)
	_pause.queue_free()
	_pause = null
	if OS.has_feature("android"):
		print("OSADA_RESUMED")


## Та же одиночная партия с тем же зерном и теми же ключами запуска.
func _replay() -> void:
	_close_pause()
	_drop_game()
	_start("solo")


func _to_menu() -> void:
	_close_pause()
	_drop_game()
	_build_menu()


## Закрывает приложение. Паузу снимать не нужно: меню уже PROCESS_MODE_ALWAYS.
func _quit() -> void:
	get_tree().quit()


func _drop_game() -> void:
	_stop_lan()
	if _net != null:
		# Иначе обрыв в том же кадре ещё зовёт sim, который уже уходит.
		_net.game = null
		_net.close()
		if _net.get_parent() == self:
			remove_child(_net)
		_net.queue_free()
		_net = null
	if _game == null:
		return
	var old := _game
	_game = null
	if old.get_parent() == self:
		remove_child(old)
	old.queue_free()


func _drop_menu() -> void:
	_stop_lan()
	_nearby = null
	_next_host = null
	_network_page = null
	_home = null
	_offer = null
	_offer_text = null
	_offer_update = null
	_versions_panel = null
	_updating = false
	if _menu != null:
		_menu.queue_free()
		_menu = null


## Вопрос только у собранной игры и только в главном меню без ключей запуска.
## Редактор здесь true: tools/check.sh и tools/run.sh не должны ждать сеть.
func _maybe_offer_update() -> void:
	if OS.has_feature("editor") or not OS.has_feature("template"):
		return
	if not _args.is_empty():
		return
	var updater: Node = _GameUpdate.new()
	updater.name = "GameUpdate"
	add_child(updater)
	_update = updater
	updater.connect("offer", _on_update_offer)
	updater.connect("failed", _on_update_failed)
	updater.connect("download_ready", _on_update_ready)
	updater.connect("releases_ready", _on_releases_ready)
	updater.call("start_check")


func _on_update_offer(version: String, url: String) -> void:
	if _left_menu or _menu == null or _home == null or not _home.visible or _game != null:
		return
	_open_update_offer(version, url)


func _open_update_offer(version: String, url: String) -> void:
	_home.visible = false
	var panel := _menu_panel()
	_offer = panel
	_menu.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(440, 0)
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var title := Label.new()
	title.text = "Обновление"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(0.96, 0.9, 0.76))
	_menu_outline(title, 10)
	box.add_child(title)
	var sub := Label.new()
	sub.text = "Установить версию %s через Android?" % version if _Mobile.enabled else "Есть версия %s." % version
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(440, 0)
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", Color(0.86, 0.82, 0.74))
	_menu_outline(sub, 5)
	if _Mobile.enabled:
		sub.add_theme_font_size_override("font_size", 27)
		sub.custom_minimum_size.x = 760
	box.add_child(sub)
	_offer_text = sub
	var notes := ""
	if _update != null:
		notes = String(_update.call("notes_text"))
	# Длинный текст уходит в прокрутку: кнопки остаются под ним.
	if notes != "":
		box.add_child(_notes_scroll(notes, 820, 370))
	_offer_update = _button("Обновить", func() -> void: _begin_update(url))
	box.add_child(_offer_update)
	box.add_child(_button("Позже", _dismiss_update))


func _begin_update(url: String) -> void:
	if _updating or _update == null:
		return
	_updating = true
	if _offer_update != null:
		_offer_update.disabled = true
	_update.call("start_download", url)
	# Отказ бывает сразу (папка только для чтения). Подпись тогда уже снята.
	if _updating and _offer_text != null:
		_offer_text.text = "Скачиваю обновление…"


func _dismiss_update() -> void:
	_close_offer()


func _on_update_failed(reason: String) -> void:
	_close_offer()
	if _status != null:
		_status.text = reason


func _on_update_ready() -> void:
	if OS.has_feature("android"):
		# При отмене системного диалога вернёмся в прежнюю игру.
		_close_offer()
		return
	get_tree().quit()


func _close_offer() -> void:
	if _update != null and bool(_update.call("is_closing")):
		return
	if _update != null:
		_update.call("cancel_download")
	_updating = false
	_offer_text = null
	_offer_update = null
	if _offer != null:
		_offer.queue_free()
		_offer = null
	if _home != null:
		_home.visible = true


func _build_menu() -> void:
	_home = null
	_offer = null
	_offer_text = null
	_offer_update = null
	_versions_panel = null
	_updating = false
	_menu = Control.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_menu)
	# Сцена — дочерняя меню: _drop_menu забирает её вместе с кнопками.
	# _restart перезагружает сцену целиком, заставка собирается заново.
	var scene: Node3D = _TitleScene.new()
	scene.name = "TitleScene"
	_menu.add_child(scene)
	scene.add_child(_TitleAudio.new())
	_menu.add_child(_menu_veil())
	var version := Label.new()
	version.text = "Версия %s" % Defs.VERSION
	version.mouse_filter = Control.MOUSE_FILTER_IGNORE
	version.add_theme_font_size_override("font_size", 30 if _Mobile.enabled else 18)
	version.add_theme_color_override("font_color", Color(0.96, 0.9, 0.76))
	_menu_outline(version, 5)
	_menu.add_child(version)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 20)
	var panel := _menu_panel()
	_home = panel
	_menu.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(440, 0)
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var title := Label.new()
	title.text = "ОСАДА"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 72)
	title.add_theme_color_override("font_color", Color(0.96, 0.9, 0.76))
	_menu_outline(title, 10)
	box.add_child(title)
	var sub := Label.new()
	sub.text = "Защити камень души. Днём — вылазки и стройка, ночью — штурм."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(440, 0)
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", Color(0.86, 0.82, 0.74))
	_menu_outline(sub, 5)
	box.add_child(sub)
	if _Mobile.enabled:
		_touch_home(box, sub)
		return
	if FileAccess.file_exists(_SoloSave.PATH):
		box.add_child(_button("Продолжить с рассвета", _continue_solo))
	box.add_child(_button("Играть одному", func() -> void: _open_pick("solo")))
	box.add_child(_button("Создать игру на двоих", func() -> void: _open_pick("host")))
	_add_lan_row(box)
	_address = LineEdit.new()
	_address.placeholder_text = "адрес хоста, например 192.168.1.20"
	_address.text = "127.0.0.1"
	_address.add_theme_font_size_override("font_size", 18)
	box.add_child(_address)
	box.add_child(_button("Войти по адресу", func() -> void: _join(_address.text.strip_edges())))
	box.add_child(_button("Настройки", func() -> void: _open_settings(_menu, panel)))
	box.add_child(_button("Выйти", _quit))
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", Color(1.0, 0.75, 0.45))
	_menu_outline(_status, 4)
	box.add_child(_status)
	if _args.has("versions"):
		_open_versions(_menu, panel)
	elif _args.has("settings"):
		_open_settings(_menu, panel)


func _touch_home(box: VBoxContainer, sub: Label) -> void:
	var small := _Mobile.compact()
	box.custom_minimum_size.x = 750 if small else 650
	box.add_theme_constant_override("separation", 16)
	sub.add_theme_font_size_override("font_size", 28 if small else 25)
	sub.custom_minimum_size.x = box.custom_minimum_size.x
	if FileAccess.file_exists(_SoloSave.PATH):
		var dawn := _button("Продолжить с рассвета", _continue_solo)
		box.add_child(_Mobile.emblem(dawn, _Mobile.KeyArt.Icon.DAWN))
	var solo := _button("Играть одному", func() -> void: _open_pick("solo"))
	_Mobile.button(solo, true)
	box.add_child(_Mobile.emblem(solo, _Mobile.KeyArt.Icon.SOLO))
	var duo := _button("Играть вдвоём", _show_network)
	box.add_child(_Mobile.emblem(duo, _Mobile.KeyArt.Icon.DUO))
	var settings := _button("Настройки", func() -> void: _open_settings(_menu, _home))
	box.add_child(_Mobile.emblem(settings, _Mobile.KeyArt.Icon.SETTINGS))
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 26)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("#ffb273"))
	box.add_child(_status)
	_Mobile.log_button(solo, "SOLO")
	if _args.has("versions"):
		_open_versions(_menu, _home)
	elif _args.has("settings"):
		_open_settings(_menu, _home)


## Отдельная строка поиска не трогает адрес, который игрок вводит вручную.
func _add_lan_row(box: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	_nearby = _button(_LAN_SEARCH, _join_nearby)
	if _Mobile.enabled:
		_Mobile.button(_nearby, true)
	_nearby.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nearby.disabled = true
	row.add_child(_nearby)
	_next_host = _button("Ещё", _cycle_host)
	_next_host.hide()
	row.add_child(_next_host)


func _stop_lan() -> void:
	_beacon.stop()
	_lan_role = ""
	_servers.clear()
	_selected_host = ""
	if is_instance_valid(_nearby):
		_nearby.disabled = true
		_nearby.text = _LAN_SEARCH
		_next_host.hide()


func _poll_lan() -> void:
	var role := ""
	if _net == null and _nearby != null and _nearby.is_visible_in_tree():
		role = "client"
	elif _game != null and _game.mode in ["host", "server"] and _game.st != null:
		if _game.st.heroes.size() < 2 and _game.st.over.is_empty():
			role = "host"
	if role != _lan_role:
		_stop_lan()
		_lan_role = role
		if role == "host":
			_beacon.start_host()
		elif role == "client" and not _beacon.start_client():
			_nearby.text = "Поиск недоступен · введите адрес"
	if role.is_empty():
		return
	var live := _beacon.poll()
	# Не подменяем партию под пальцем, даже если за это время ответил второй ведущий.
	if role == "client" and live != _servers and not _nearby.button_pressed:
		_show_hosts(live)


func _show_hosts(live: PackedStringArray) -> void:
	_servers = live
	if _selected_host not in live:
		_selected_host = "" if live.is_empty() else live[0]
	_nearby.disabled = live.is_empty()
	_nearby.text = _LAN_SEARCH if live.is_empty() else "Войти · " + _selected_host
	_next_host.visible = live.size() > 1


func _cycle_host() -> void:
	if _servers.size() > 1:
		_selected_host = _servers[(_servers.find(_selected_host) + 1) % _servers.size()]
		_show_hosts(_servers)


func _join_nearby() -> void:
	if _selected_host.is_empty() or _net != null:
		return
	var address := _selected_host
	if _Mobile.enabled:
		_leave_network()
	_join(address)


func _show_network() -> void:
	_home.hide()
	if is_instance_valid(_network_page):
		_network_page.show()
		return
	_network_page = _menu_panel()
	_menu.add_child(_network_page)
	var stack := VBoxContainer.new()
	stack.custom_minimum_size.x = 740
	stack.add_theme_constant_override("separation", 20)
	_network_page.add_child(stack)
	stack.add_child(_button("Создать игру", func() -> void: _open_pick("host")))
	_add_lan_row(stack)
	_address = LineEdit.new()
	_address.placeholder_text = "Адрес ведущего, например 192.168.1.20"
	_address.add_theme_font_size_override("font_size", 29)
	_address.custom_minimum_size.y = _Mobile.height()
	_address.text_submitted.connect(func(_text: String) -> void: _address.release_focus())
	stack.add_child(_address)
	stack.add_child(_button("Войти по адресу", func() -> void:
		var ip := _address.text.strip_edges()
		if not ip.is_empty():
			_leave_network()
			_join(ip)
		else:
			_address.grab_focus()
	))
	stack.add_child(_button("Назад", _leave_network))


func _leave_network() -> void:
	_stop_lan()
	_network_page.hide()
	_home.show()


func _menu_outline(label: Label, size: int) -> void:
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.025, 0.02, 0.92))
	label.add_theme_constant_override("outline_size", size)


func _menu_veil() -> TextureRect:
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (float(x) + 0.5) / float(n) * 2.0 - 1.0
			var v := (float(y) + 0.5) / float(n) * 2.0 - 1.0
			var d := sqrt(u * u * 0.7 + v * v)
			var a := lerpf(0.52, 0.06, smoothstep(0.02, 1.12, d))
			img.set_pixel(x, y, Color(0.015, 0.018, 0.028, a))
	var rect := TextureRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.texture = ImageTexture.create_from_image(img)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _menu_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.045, 0.06, 0.84 if _Mobile.enabled else 0.58)
	style.set_corner_radius_all(12)
	style.content_margin_left = 32
	style.content_margin_right = 32
	style.content_margin_top = 20
	style.content_margin_bottom = 22
	style.border_color = Color(0.8, 0.68, 0.42, 0.4)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(action)
	if _Mobile.enabled:
		_Mobile.button(b)
	return b


## Панель настроек поверх меню или паузы: графика и громкость музыки.
## Старую панель прячем, «Назад» возвращает. Смена действует сразу.
func _open_settings(host: Control, back_to: Control) -> void:
	if back_to != null:
		back_to.visible = false
	var panel := _menu_panel()
	host.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var title := Label.new()
	title.text = "Настройки"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(0.96, 0.9, 0.76))
	_menu_outline(title, 10)
	box.add_child(title)
	var sub := Label.new()
	sub.text = "Густота травы, тени, дальность прорисовки,\nсглаживание и масштаб картинки."
	if back_to == null:
		sub.text = "Сетевая игра продолжается.\nИзменения видны только вам."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", Color(0.86, 0.82, 0.74))
	_menu_outline(sub, 5)
	box.add_child(sub)
	var choices: Container = box
	if _Mobile.enabled:
		choices = HBoxContainer.new()
		choices.add_theme_constant_override("separation", 12)
		box.add_child(choices)
		sub.add_theme_font_size_override("font_size", 27)
	for lvl in [GfxSettings.HIGH, GfxSettings.MED, GfxSettings.LOW]:
		var choice := _button(_gfx_label(lvl), func() -> void: _pick_gfx(lvl, host, panel, back_to))
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choices.add_child(choice)
	var music_label := Label.new()
	music_label.text = "Музыка"
	music_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	music_label.add_theme_font_size_override("font_size", 22)
	music_label.add_theme_color_override("font_color", Color(0.96, 0.9, 0.76))
	_menu_outline(music_label, 6)
	box.add_child(music_label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = GfxSettings.music_volume
	slider.custom_minimum_size = Vector2(0, 86 if _Mobile.enabled else 28)
	slider.value_changed.connect(_on_music_volume)
	box.add_child(slider)
	box.add_child(_button("Версии", func() -> void: _open_versions(host, panel)))
	_settings_back = _button("Вернуться в бой" if back_to == null else "Назад", func() -> void:
		if back_to == null:
			_close_pause()
			return
		panel.queue_free()
		back_to.visible = true
	)
	box.add_child(_settings_back)
	if _pause != null:
		_Mobile.log_button(_settings_back, "SETTINGS_BACK")


## Три последние выкладки на той же панели, что и графика. Назад — снова настройки.
func _open_versions(host: Control, back_to: Control) -> void:
	if _versions_panel != null and is_instance_valid(_versions_panel):
		return
	back_to.visible = false
	var panel := _menu_panel()
	var paper := panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	paper.bg_color = Color(0.055, 0.057, 0.068, 0.93)
	panel.add_theme_stylebox_override("panel", paper)
	_versions_panel = panel
	host.add_child(panel)
	var box := VBoxContainer.new()
	box.name = "VersionsBox"
	box.custom_minimum_size = Vector2(840, 0)
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var title := Label.new()
	title.text = "Что нового в «Осаде»"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", Color(0.96, 0.9, 0.76))
	_menu_outline(title, 10)
	box.add_child(title)
	var slot := VBoxContainer.new()
	slot.name = "Slot"
	box.add_child(slot)
	_fill_version_slot(slot)
	_versions_back = _button("Назад", func() -> void:
		_versions_panel = null
		panel.queue_free()
		if is_instance_valid(back_to):
			back_to.visible = true
	)
	box.add_child(_versions_back)


func _on_releases_ready() -> void:
	if _versions_panel == null:
		return
	if not is_instance_valid(_versions_panel):
		_versions_panel = null
		return
	var slot := _versions_panel.get_node_or_null("VersionsBox/Slot")
	if slot == null:
		return
	# Список из сети может прийти, пока игрок читает встроенную заметку.
	var current := slot.get_child(0) as ScrollContainer if slot.get_child_count() else null
	var offset := current.scroll_vertical if current != null else 0
	for child in slot.get_children():
		slot.remove_child(child)
		child.free()
	_fill_version_slot(slot)
	slot.get_child(0).set_deferred("scroll_vertical", offset)


func _fill_version_slot(slot: Node) -> void:
	var items: Array = []
	if _update != null and bool(_update.call("list_ok")):
		var got: Variant = _update.call("release_items")
		if got is Array:
			items = got
	slot.add_child(_notes_scroll(_GameUpdate.installed_history(items), 840, 546))


## Прокрутка фиксированной высоты: длинное описание не выталкивает кнопки.
func _notes_scroll(text: String, width: float, height: float) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(width, height)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var paper := VBoxContainer.new()
	paper.add_theme_constant_override("separation", 10)
	scroll.add_child(paper)
	for paragraph in text.split("\n\n", false):
		var lines := paragraph.split("\n", false)
		for i in lines.size():
			var line := lines[i]
			var title := line.begins_with("✓ ") or (line.length() < 39 and not line.ends_with("."))
			var label := _note_label(line, width - 24.0, false)
			if title:
				label.add_theme_font_size_override("font_size", 24)
				label.add_theme_color_override("font_color", Color("ffcd7a"))
			paper.add_child(label)
	return scroll


func _note_label(text: String, width: float, center: bool) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(width, 0)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if center:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", Color(0.86, 0.82, 0.74))
	_menu_outline(label, 5)
	return label


func _on_music_volume(value: float) -> void:
	GfxSettings.set_music_volume(value)
	if _game != null and _game.music != null:
		_game.music.apply_volume()


func _pick_gfx(lvl: int, host: Control, panel: Control, back_to: Control) -> void:
	GfxSettings.set_level(lvl)
	GfxSettings.apply_viewport(get_viewport())
	if _game != null:
		_game.apply_gfx()
	elif _menu != null:
		var title := _menu.get_node_or_null("TitleScene")
		if title != null and title.has_method("apply_gfx"):
			title.apply_gfx()
	# Пересобираем панель: галочка переезжает на выбранный уровень.
	panel.queue_free()
	_open_settings(host, back_to)


func _gfx_label(lvl: int) -> String:
	var name: String = {GfxSettings.HIGH: "Высокая", GfxSettings.MED: "Средняя", GfxSettings.LOW: "Низкая"}[lvl]
	return "✓ " + name if lvl == GfxSettings.level else name


## При запуске с victory перезагрузка снова открыла бы тот же финал.
func _close_victory_preview() -> void:
	remove_child(_victory)
	_victory.queue_free()
	_victory = null
	_args.erase("victory")
	_build_menu()


## Затемнение уходит, когда сцена уже собрана.
func _open_victory(result: _VictoryScene.Result, veil: Node = null) -> void:
	if _victory != null:
		return
	var scene := _VictoryScene.new()
	scene.result = result
	scene.name = "VictoryScene"
	scene.menu_pressed.connect(_close_victory_preview if veil == null else _restart)
	if result.can_continue:
		scene.continue_pressed.connect(_game.continue_siege, CONNECT_DEFERRED)
	add_child(scene)
	_victory = scene
	if veil == null:
		return
	var rect := veil.get_node_or_null("Veil") as ColorRect
	if rect == null:
		veil.queue_free()
		return
	var tw := create_tween()
	tw.tween_property(rect, "color:a", 0.0, 0.9)
	tw.tween_callback(veil.queue_free)


func _leave_victory() -> void:
	if _victory != null:
		remove_child(_victory)
		_victory.queue_free()
		_victory = null


## Слой поверх партии. process_mode ALWAYS: кнопки, Esc и снимок живут, пока дерево на паузе.
class PauseMenu extends CanvasLayer:
	var on_resume: Callable = Callable()
	var args: Dictionary = {}
	var _time := 0.0
	var _shot := false

	func _init() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		layer = 80

	func _input(event: InputEvent) -> void:
		if event is InputEventKey:
			var key: InputEventKey = event
			if key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				if on_resume.is_valid():
					on_resume.call()

	func _process(dt: float) -> void:
		if _shot or not args.has("pause") or not args.has("shot"):
			return
		_time += dt
		if _time < float(args.get("at", "3")):
			return
		_shot = true
		await Game.save_shot(self, String(args["shot"]))
