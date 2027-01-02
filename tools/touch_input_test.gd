extends SceneTree
## После импорта: -s tools/touch_input_test.gd [-- каталог_кадров].
## Два пальца проходят через Viewport, команды исполняет настоящая одиночная партия.

const Art := preload("res://scripts/view/touch_key.gd")

class Shell extends "res://scripts/main.gd":
	func _ready() -> void:
		pass


class Match extends Game:
	var log: Array[Array] = []

	func _cmd(cmd: Array) -> void:
		log.append(cmd)
		super._cmd(cmd)

var game := Match.new()
var t: Hud.TouchControls
var h: GameState.Hero
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _assert(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("ОШИБКА ", what)
	else:
		print("Проверено · ", what)


func _finger(index: int, at: Vector2, down: bool, cancel := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = down
	event.canceled = cancel
	root.push_input(event, true)


func _drag(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	root.push_input(event, true)


func _click(point: Vector2) -> void:
	for down: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.device = InputEvent.DEVICE_ID_EMULATION
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = point
		mouse.pressed = down
		root.push_input(mouse, true)


func _tap(id: String) -> void:
	if not t.rects.has(id):
		_assert(false, "Не найдена кнопка " + id)
		return
	var at := t.rects[id].get_center()
	_finger(1, at, true)
	_finger(1, at, false)
	_tick()


func _tick() -> void:
	game._input_frame(0.016)
	t.next_frame()
	game.hud._process(0.016)


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		var path := args[0].path_join(name + ".png")
		var im := root.get_texture().get_image()
		_assert(im.save_png(path) == OK, "Кадр %s %s" % [name, im.get_size()])


func _layout(screen: String) -> void:
	var fits := true
	for id in t.rects:
		if not t.safe.encloses(t.rects[id]):
			fits = false
		for other in t.rects:
			if id != other and t.rects[id].intersects(t.rects[other]):
				fits = false
				printerr("Пересечение ", id, " и ", other)
	_assert(fits, "%s %s · все кнопки в пределах экрана и без пересечений" % [screen, t.safe.size])


func _skills(icons: Array, who: String) -> void:
	var fit := true
	for i in icons.size():
		var key := t._buttons[str(i + 1)]
		var label := key._caption
		var font := label.get_theme_font("font")
		var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
		fit = fit and key.icon == icons[i] and label.visible and width <= label.size.x and label.get_line_count() == 1
	_assert(fit, who + " · четыре значка и полные подписи в одну строку")


## Между нажатием и отпусканием меню успевает обновить доступность покупок и фокус.
func _press_button(b: Button) -> void:
	var area := b.get_global_rect()
	_assert(b.is_visible_in_tree() and not b.disabled and t.safe.encloses(area), "Доступна кнопка «" + b.text.get_slice("\n", 0) + "»")
	for down: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.device = InputEvent.DEVICE_ID_EMULATION
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = area.get_center()
		mouse.pressed = down
		root.push_input(mouse, true)
		await process_frame
		await process_frame
	_tick()


func _close_sites(screen: String) -> void:
	var start := h.pos
	var stock := game.st.stock.duplicate()
	var before := game.log.size()
	for kind: String in ["forge", "workshop", "barracks_bow"]:
		for s in game.st.structs:
			if s.kind != kind:
				continue
			var built := s.built
			var hp := s.hp
			s.built = true
			s.hp = s.max_hp
			h.pos = s.pos + Vector3.FORWARD
			for resource in stock:
				game.st.stock[resource] = 0
			var panel: Control = game.hud._gear if kind == "forge" else game.hud._army
			var tabs := game.hud._gear._tabs if kind == "forge" else game.hud._army._tabs
			var close := game.hud._gear._close if kind == "forge" else game.hud._army._close
			var count := 1 if kind == "workshop" else tabs.get_child_count()
			for tab in count:
				_tick()
				_tap("E")
				_assert(panel.visible, "Открыто " + kind)
				if not panel.visible:
					break
				await process_frame
				await process_frame
				if tab != 0:
					await _press_button(tabs.get_child(tab))
				await _shot("%s-%s-%d" % [screen, kind, tab])
				await _press_button(close)
				_assert(not game.hud.choice_open() and game.log.size() == before, "Выход без покупки · %s · %s · %d" % [screen, kind, tab])
				if game.hud.choice_open():
					game.touch_back()
			if kind == "workshop":
				game.st.stock.merge(Defs.WORKSHOP_PATH_COST, true)
				_tick()
				_tap("E")
				var army := game.hud._army
				await process_frame
				await process_frame
				await _press_button(army._paths[0])
				_assert(army._dialog.visible, "Мастерская · подтверждение выбора")
				await _shot(screen + "-подтверждение")
				await _press_button(army._back)
				_assert(army._main.visible and not army._dialog.visible, "Назад из подтверждения без покупки")
				await _press_button(close)
				_assert(not game.hud.choice_open() and game.log.size() == before, "Выход из мастерской после отмены")
			s.built = built
			s.hp = hp
			break
	h.pos = start
	game.st.stock.merge(stock, true)
	_tick()


func _close_tower(screen: String) -> void:
	var tower: GameState.Struct
	var workshop: GameState.Struct
	for s in game.st.structs:
		if s.kind == "workshop":
			workshop = s
		if s.kind == "tower" and s.weapon == "":
			tower = s
	if not tower or not workshop:
		_assert(false, "Нет пустой башни или мастерской")
		return
	var start := h.pos
	var built := workshop.built
	var hp := workshop.hp
	var iron: int = game.st.stock.iron
	workshop.built = true
	workshop.hp = workshop.max_hp
	game.st.stock.iron = 0
	h.pos = tower.pos
	_tick()
	var before := game.log.size()
	_tap("E")
	var hud := game.hud
	_assert(hud.choosing_weapon(), screen + " · выбор орудия открыт")
	if hud.choosing_weapon():
		await _shot("выбор-орудия-" + screen)
		for kind: String in hud._weapons:
			_assert(game.st.weapon_blocked(kind) == "Не хватает ресурсов", "Недоступно · " + kind)
			_click(hud._weapons[kind].get_global_rect().get_center())
			_tick()
		_assert(hud.choosing_weapon() and game.log.size() == before, "Без железа списания и установки нет")
		var close := hud._choice.find_child("CloseChoice", true, false) as Button
		_assert(close != null and close.is_visible_in_tree() and not close.disabled, screen + " · доступно закрытие без системной кнопки")
		if close != null:
			var area := close.get_global_rect()
			_assert(t.safe.encloses(area) and area.size.y >= 88 and area.end.y <= hud._weapons.ballista.get_global_rect().position.y, "Кнопка в шапке помещается на экране")
			await _press_button(close)
		else:
			game.touch_back()
			_tick()
		_assert(not hud.choice_open(), "Меню орудий закрылось после удержания")
		_assert(hud.minimap.weapon_kind == "" and t.rects.has("attack"), "Закрытие снимает радиус и возвращает управление")
		_assert(tower.weapon.is_empty() and game.log.size() == before and game.st.stock.iron == 0, "Касание не уходит в бой или покупку")
		_tap("E")
		_assert(hud.choosing_weapon() and game.touch_back(), "Повторный вход и системная отмена")
	h.pos = start
	workshop.built = built
	workshop.hp = hp
	game.st.stock.iron = iron
	_tick()


func _pause_menu(network: bool) -> void:
	var shell := Shell.new()
	shell._game = game
	root.add_child(shell)
	shell.set_process(false)
	game.pause_requested.connect(shell._open_pause.bind(true))
	game.mode = "host" if network else "solo"
	t.network_game = network
	_tick()
	var ok := t.rects.has("pause") and not t.rects.pause.intersects(game.hud.minimap.get_rect())
	_assert(ok, "Кнопка меню рядом с миникартой")
	if ok:
		_finger(0, t.rects.move.get_center() + Vector2.RIGHT * 75, true)
		_tap("pause")
		await _shot("сеть-настройки" if network else "пауза")
		_assert(paused != network and game.touch_menu_open and t.move_dir == Vector2.ZERO, "Пауза только в одиночной игре, стик отпущен")
		_finger(0, t.rects.attack.get_center(), false)
		if shell._pause != null:
			if network:
				var before := game.log.size()
				_tap("attack")
				_assert(game.log.size() == before, "Касание настроек не проходит в бой")
				await _press_button(shell._settings_back)
			else:
				for b: Button in shell._pause.find_children("*", "Button", true, false):
					if b.text == "Настройки":
						await _press_button(b)
						break
				await _shot("пауза-настройки")
				if is_instance_valid(shell._settings_back):
					await _press_button(shell._settings_back)
				else:
					_assert(false, "Настройки открылись из паузы")
				for b: Button in shell._pause.find_children("*", "Button", true, false):
					if b.text == "Продолжить":
						await _press_button(b)
						break
		_assert(not paused and not game.touch_menu_open and shell._pause == null, "Возврат в бой касанием")
		if shell._pause != null:
			shell._close_pause()
	game.mode = "solo"
	t.network_game = false
	shell.free()
	_tick()


func _run() -> void:
	preload("res://scripts/view/mobile_ui.gd").enabled = true
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.content_scale_size = Vector2i(1600, 900)
	root.size = Vector2i(2340, 1080)
	root.add_child(game)
	game.args = {"touch": "1"}
	game.start("solo", 7)
	t = game.hud.touch
	h = game.st.heroes[1]
	for i in 5:
		await process_frame
	game.set_process(false)
	_tick()
	await _shot("телефон")
	_layout("Телефон")
	await _pause_menu(false)
	for id: String in ["book", "plan", "shoot", "dodge"]:
		var button := t._buttons[id]
		_assert(button.icon != Art.Icon.NONE and not button._caption.visible and not button.accessibility_name.is_empty(), id + " · значок с названием")
	_assert(t._buttons.horn._caption.text == "Закат", "Подпись предупреждает о смене дня")
	var knight := t._buttons["1"].icon
	game.st.heroes[2] = GameState.Hero.new()
	for proposer: int in [1, 2]:
		game.st.horn_by = proposer
		t.refresh(game.hud, h)
		var caption := t._buttons.horn._caption
		_assert(caption.text == ("Отмена" if proposer == 1 else "Принять") and caption.get_line_count() == 1, "Рог · " + caption.text)
	game.st.heroes.erase(2)
	game.st.horn_by = 0
	t.refresh(game.hud, h)
	var left := t.rects.move.get_center()
	var right := t.rects.attack.get_center()
	var center := root.get_visible_rect().get_center()
	game._cam_yaw = PI / 2
	_finger(0, left, true)
	_drag(0, left + Vector2.UP * 70)
	_finger(4, right, true)
	_drag(4, right + Vector2.RIGHT * 70)
	_tick()
	_assert(game._movement_input().is_equal_approx(Vector3.LEFT), "Направление шага при повороте камеры на 90°")
	_assert(game.log.size() == 1 and game.log[0][0] == "atk" and game.log[0][1].is_equal_approx(Vector3.FORWARD), "Второй палец бьёт вправо от шага")
	_finger(4, right, false, true)
	_tick()
	_assert(t.move_dir != Vector2.ZERO and not t.held(KEY_P), "Отмена атаки не отпускает левый стик")
	_finger(0, t.rects.horn.get_center(), false)
	_assert(t.move_dir == Vector2.ZERO and game.log.size() == 1, "Отпускание стика над рогом не меняет день")
	game.log.clear()
	game._cam_yaw = 0
	for down: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.device = InputEvent.DEVICE_ID_EMULATION
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = right
		mouse.pressed = down
		root.push_input(mouse, true)
	_tick()
	_assert(game.log.is_empty() and not t.held(KEY_P), "Эмулированная мышь не создаёт вторую атаку")
	_tap("swap")
	_assert(game.hud.ranged_primary and game.log.is_empty(), "Смена оружия без выстрела")
	_assert(t._buttons.swap._caption.text == "Меч" and t._buttons.shoot.icon == Art.Icon.BOLT, "Быстрый выстрел и возврат к мечу различаются")
	await _shot("арбалет")
	_tap("attack")
	_assert(game.log.size() == 1 and game.log[0][0] == "shoot", "Короткий тап арбалета между кадрами")
	_tap("swap")
	_tap("dodge")
	_assert(game.log.back()[0] == "dodge", "Рывок")
	_assert(t._buttons.dodge._timer != "" and t._buttons.shoot._timer != "", "Время до рывка и выстрела видно на значках")
	game._dodge = 0
	game.sim._tick_heroes(1.0)
	game.log.clear()
	_finger(0, left + Vector2.RIGHT * 75, true)
	_finger(4, right + Vector2.DOWN * 75, true)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_tick()
	_assert(t.move_dir == Vector2.ZERO and not t.held(KEY_P) and not t.held(KEY_O), "Потеря фокуса сбрасывает оба стика")
	_finger(7, center, true)
	_drag(7, center + Vector2.RIGHT * 65)
	_finger(7, center + Vector2.RIGHT * 65, false)
	_assert(game._look_back > 0 and game.touch_back(), "Обзор и возврат к герою")
	var zoom := game._zoom
	_finger(0, center, true)
	_finger(1, center + Vector2.RIGHT * 100, true)
	_drag(1, center + Vector2.RIGHT * 137)
	_finger(1, center + Vector2.RIGHT * 137, false)
	_finger(0, center, false)
	_assert(game._zoom < zoom and game.log.is_empty(), "Масштаб пальцами без удара")
	_tap("plan")
	await _shot("план")
	var plan := game.hud.plan
	var house := game.st.yards.houses[0]
	_click(plan.position + plan._button(0).get_center())
	await process_frame
	await process_frame
	_assert(plan._hover == house and plan.target == null, "Касание показывает дом до подтверждения")
	_click(plan._tap_buttons.goal.get_global_rect().get_center())
	_assert(plan.target == house, "Выбранное строение отмечено")
	_click(plan.position + CastlePlan.ORIGIN + Vector2(house.pos.x, house.pos.z) * CastlePlan.SCALE)
	await _shot("выбор-места")
	_click(plan._tap_buttons.place.get_global_rect().get_center())
	_assert(plan._site.is_finite(), "Поставлен флажок")
	_click(plan._tap_buttons.goal.get_global_rect().get_center())
	_assert(plan.target == null, "Снята цель стройки")
	_finger(0, right, true)
	_tick()
	_finger(0, right, false)
	_assert(game.hud.plan.visible and game.log.is_empty() and game.touch_back(), "План закрывается без атаки")
	_tick()
	_tap("plan")
	await process_frame
	await process_frame
	await _press_button(plan._tap_buttons.close)
	_assert(not plan.visible, "Возврат в бой с плана касанием")
	_tap("book")
	await _shot("дневник")
	var book := game.hud.journal
	_click(book._origin() + book._exit.get_center() * book._zoom())
	_tick()
	_assert(not book.visible, "Дневник закрывается касанием")
	_tap("book")
	_assert(game.hud.journal.visible and game.touch_back(), "Дневник и возврат")
	_tick()
	_tap("E")
	await _shot("камень")
	await _press_button(game.hud._gear._close)
	_assert(not game.hud.choice_open(), "Камень души закрывается касанием")
	_tap("E")
	_assert(game.hud.choice_open() and game.log.is_empty() and game.touch_back(), "Контекст Камня души и возврат")
	_tick()
	await _close_tower("телефон")
	await _close_sites("телефон")
	game.sim._hero_xp(h, Defs.HERO_LEVEL_XP[3])
	_tap("growth")
	await _shot("развитие")
	_layout("Развитие")
	_assert(knight == Art.Icon.SPIN and t._buttons.up0.icon == knight, "Приём отмечен одинаково в бою и развитии")
	_tap("up1")
	_assert(h.ability_levels[1] == 1 and game.log.back()[0] == "ability_up", "Рост героя оплачивается в Sim")
	_tap("auto1")
	_assert(game.hud.abilities.auto_mask == 2, "Автоматический приём")
	_tap("auto1")
	_tap("cancel")
	_tap("1")
	_assert(game.hud.abilities.selected == 1, "Выбор приёма")
	_finger(0, center, true)
	_finger(1, center + Vector2.RIGHT * 140, true)
	_drag(1, center + Vector2.RIGHT * 110)
	_finger(1, center + Vector2.RIGHT * 110, false)
	_finger(0, center, false)
	_assert(game.hud.abilities.selected == 1, "Изменение масштаба не применяет приём")
	_tap("cancel")
	_assert(game.hud.abilities.selected == 0, "Отмена без применения")
	_tap("1")
	_finger(0, center, true)
	_finger(0, center, false)
	_tick()
	_assert(game.log.back()[0] == "ability", "Касание земли применяет приём")
	h.ability_levels[2] = 1
	h.spell = "heal"
	root.size = Vector2i(2560, 1600)
	await _shot("планшет")
	_layout("Планшет")
	await _pause_menu(true)
	_skills([Art.Icon.SPIN, Art.Icon.SHIELD, Art.Icon.RALLY, Art.Icon.HEAL], "Рыцарь")
	_assert(t._buttons["1"]._timer != "" and t._buttons["4"]._caption.text == "Ночью", "Время до приёма и условие чар")
	var previous := h.look
	h.look = "hero_red"
	h.spell = "meteor"
	h.spell_spent = true
	root.size = Vector2i(1440, 1080)
	await _shot("следопытка")
	_layout("Планшет 4:3")
	_skills([Art.Icon.FAN, Art.Icon.RECOIL, Art.Icon.RAIN, Art.Icon.METEOR], "Следопытка")
	h.look = previous
	h.spell = "heal"
	h.spell_spent = false
	root.size = Vector2i(2560, 1600)
	await process_frame
	await process_frame
	_tick()
	game.sim._tick_heroes(1.0)
	h.attack_cd = 0
	game.log.clear()
	right = t.rects.attack.get_center()
	_finger(0, right + Vector2.UP * 52, true)
	_finger(0, right + Vector2.UP * 52, false)
	_tick()
	_assert(game.log.size() == 1 and game.log[0][0] == "atk" and game.log[0][1].is_equal_approx(Vector3.FORWARD), "Сверхбыстрый удар сохраняет направление")
	var wall := game._south_gate()
	if wall != null:
		h.pos = wall.pos + Vector3.FORWARD
		wall.hp = wall.max_hp * 0.4
		_tick()
		_layout("У стены")
		if t.rects.has("R"):
			var hp := wall.hp
			var key := t.rects.R.get_center()
			var resource: String = Defs.STRUCT[wall.kind].repair
			var stock: int = game.st.stock[resource]
			_finger(2, key, true)
			for i in 32:
				_tick()
				game.st.time += 0.016
				game.sim._tick_heroes(0.016)
			_finger(2, key, false)
			var until := h.repair_until
			for i in 18:
				_tick()
				game.st.time += 0.016
				game.sim._tick_heroes(0.016)
			_assert(wall.hp > hp and int(game.st.stock[resource]) < stock and until == h.repair_until and not t.held(KEY_R), "Удержание ремонта тратит ресурсы, отпускание останавливает")
		else:
			_assert(false, "Нет действия ремонта рядом с повреждённой стеной")
	await _close_tower("планшет")
	await _close_sites("планшет")
	for tower in game.st.structs:
		if tower.kind != "tower":
			continue
		tower.weapon = "catapult"
		tower.cd = 0.0
		h.pos = tower.pos
		h.mount = tower.id
		_tick()
		await _shot("орудие")
		_assert(t.rects.has("attack") and not t.rects.has("swap") and not t.rects.has("shoot"), "Орудие заменяет оружие героя")
		_finger(0, center, true)
		_finger(0, center, false)
		_tap("attack")
		_assert(game.log.back()[0] == "fire", "Выстрел из орудия")
		_tap("E")
		_assert(h.mount < 0, "Отойти от орудия")
		break
	for s in game.st.structs:
		if s.kind == "storehouse":
			s.tier = 2
			s.built = true
			s.hp = s.max_hp
			h.pos = s.pos + Vector3.FORWARD
			_tick()
			_tap("E")
			_assert(game.hud.placing_depot() and t.rects.has("place"), "Предпросмотр мини-склада")
			if game.hud.placing_depot():
				await _shot("мини-склад")
				_layout("Мини-склад")
				_tap("cancel")
				_assert(not game.hud.choice_open(), "Отмена стройки")
			break
	for s in game.st.structs:
		if s.kind == "barracks_bow":
			s.built = true
			s.hp = s.max_hp
			h.pos = s.pos + Vector3.FORWARD
			_tick()
			_tap("E")
			_assert(game.hud._army.visible, "Управление гарнизоном")
			if game.hud._army.visible:
				await _shot("гарнизон")
				_assert(root.get_visible_rect().encloses(game.hud._army._main.get_global_rect()), "Окно гарнизона помещается в экран")
				game.touch_back()
				_tick()
			break
	_tap("horn")
	_assert(game.log.back()[0] == "horn", "Рог")
	game.st.fall_report = {"night": 1, "first": 108.0, "damage": {"goblin": 988.0, "orc": 512.0}, "last": "goblin"}
	game.hud.show_end("defeat")
	await _shot("поражение")
	var again := game.hud.get_child(-1).find_children("*", "Button", true, false)[0] as Button
	_assert(again.size.y >= 88 and root.get_visible_rect().encloses(again.get_global_rect()), "Кнопка меню после поражения")
	game.queue_free()
	root.size = Vector2i(2340, 1080)
	var victory := VictoryScene.Honours.new()
	victory.result = VictoryScene.Result.new()
	victory.result.can_continue = true
	victory.result.levels = {"hero_meshy": 16, "hero_red": 14}
	root.add_child(victory)
	await _shot("продолжение")
	var a := victory.back.get_global_rect()
	var b := victory.proceed.get_global_rect()
	_assert(a.size.y >= 100 and b.size.y >= 100 and not a.intersects(b) and root.get_visible_rect().encloses(a.merge(b)), "Отдельные кнопки продолжения и возврата в меню")
	victory.queue_free()
	var until := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < until:
		await process_frame
	print("TOUCH_INPUT ", "ok" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
