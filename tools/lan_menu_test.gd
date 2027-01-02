extends SceneTree
## Локальная проверка двух процессов. Запустить с -- menu lan_host, затем -- menu touch.
## В клиенте поиск ограничен компьютером проверки, чтобы не войти в постороннюю партию.

const Main := preload("res://scripts/main.gd")
const Mobile := preload("res://scripts/view/mobile_ui.gd")
const LOCAL := "127.0.0.1"


class LocalBeacon extends "res://scripts/net/lan_beacon.gd":
	func start_client(_destination := "255.255.255.255") -> bool:
		return super.start_client(LOCAL)


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		printerr("ОШИБКА ", what)
		quit(1)
	else:
		print("Проверено · ", what)


func _run() -> void:
	var host := "lan_host" in OS.get_cmdline_user_args()
	var slow := "lan_slow" in OS.get_cmdline_user_args()
	var main := Main.new()
	main.name = "Main"
	main._beacon = LocalBeacon.new()
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.content_scale_size = Vector2i(1600, 900)
	if Mobile.enabled:
		root.size = Vector2i(2340, 1080)
	root.add_child(main)
	await process_frame
	if host:
		main._open_pick("host")
		main._on_pick_wait("hero_meshy")
		if slow:
			# От входа в мир до отправки match_begin у ведущего нет сетевых кадров.
			main._game.entered.connect(func() -> void: OS.delay_msec(7500))
		await process_frame
		_check(main._lan_role == "host", "Ожидающий ведущий отвечает на поиск")
		print("LAN_WAIT")
	else:
		if Mobile.enabled:
			_check(main._lan_role.is_empty(), "До открытия сетевого меню поиск выключен")
			main._show_network()
			await process_frame
			main._leave_network()
			_check(main._lan_role.is_empty(), "При возврате поиск выключен")
			main._show_network()
		main._address.text = "192.0.2.1"
		main._show_hosts(PackedStringArray(["192.0.2.2", "192.0.2.3"]))
		main._next_host.pressed.emit()
		_check(main._selected_host == "192.0.2.3", "Можно выбрать другую найденную партию")
		var until := Time.get_ticks_msec() + 12000
		while main._selected_host != LOCAL and Time.get_ticks_msec() < until:
			await process_frame
		_check(main._selected_host == LOCAL and not main._nearby.disabled, "Открытая партия появилась в меню")
		_check(main._net == null and main._address.text == "192.0.2.1", "Поиск не подключает игрока и не затирает адрес")
		await process_frame
		await process_frame
		var bounds := root.get_visible_rect()
		var panel := main._network_page if Mobile.enabled else main._home
		_check(bounds.encloses(panel.get_global_rect()), "Меню с поиском в пределах экрана")
		if OS.has_environment("OSADA_LAN_SHOT"):
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OS.get_environment("OSADA_LAN_SHOT"))
		main._nearby.pressed.emit()
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if main._game != null and main._game.st.heroes.size() == 2 and main._lan_role.is_empty():
			_check(host or main._pick_role == "guest", "Два героя в партии, поиск остановлен")
			if slow:
				if not host:
					main._on_pick_go("hero_red")
				while not main._game._shown and Time.get_ticks_msec() < deadline:
					await process_frame
				_check(main._game._shown and main._game.st.heroes.size() == 2, "Оба вошли в день после долгой загрузки")
				print("LAN_DAY ok")
			print("LAN_MENU ok")
			# Хозяин ждёт выхода гостя, пока его выбор героя ещё строится.
			while host and main._game.st.heroes.size() == 2 and Time.get_ticks_msec() < deadline:
				await process_frame
			main._drop_pick()
			main._drop_game()
			main.queue_free()
			await create_timer(0.4).timeout
			quit(0)
			return
	_check(false, "Нет второго героя в лобби")
