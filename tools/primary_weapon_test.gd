extends "res://tools/ability_auto_test.gd"
## -s tools/primary_weapon_test.gd после импорта, с блокировкой Godot и пределом времени.


# Считаем и повторные команды, которые хост отсеял бы сам.
class Recorder extends NetSession:
	var sent: Array[Array] = []

	func send_command(cmd: Array) -> void:
		sent.append(cmd)

	func send_move(_pos: Vector3, _yaw: float, _moving: bool, _aim: Vector3) -> void:
		pass


func _run() -> void:
	root.size = Vector2i(960, 600)
	for ranger: bool in [false, true]:
		_setup(false)
		if ranger:
			hero.look = "hero_red"
			partner.look = "hero_meshy"
			hero.gear = "speed"
		hero.pos = START
		hero.yaw = 0.0
		game.st.enemies.clear()
		game.st.nodes.clear()
		var recorder := Recorder.new()
		game.add_child(recorder)
		game.mode = "client"
		game.sim = null
		game.net = recorder
		commands = recorder.sent
		await process_frame
		await process_frame
		step = hero.look
		var button := hud.get("primary_button") as Button
		_check(button != null, "нет Hud.primary_button")
		_check(hud.get("ranged_primary") == false, "по умолчанию нужен меч")
		_actions("atk", "меч")
		_actions("shoot", "меч", ["ПКМ", "O"])
		if button != null:
			await _switch(button, true)
			_actions("shoot", "арбалет")
			await _switch(button, false)
			_actions("atk", "снова меч")
			_toggle_v(true)
			_actions("shoot", "арбалет после V")
			_targets()
			await _tower(button)
		game.free()
	print("PRIMARY_WEAPON ok" if failures == 0 else "PRIMARY_WEAPON FAIL")
	quit(0 if failures == 0 else 1)


func _toggle_v(expected: bool) -> void:
	_key_down(KEY_V, true)
	_check(hud.get("ranged_primary") == expected, "нажатие V")
	var repeat := InputEventKey.new()
	repeat.physical_keycode = KEY_V
	repeat.keycode = KEY_V
	repeat.pressed = true
	repeat.echo = true
	root.push_input(repeat, true)
	_check(hud.get("ranged_primary") == expected, "автоповтор V")
	_key_down(KEY_V, false)
	_check(hud.get("ranged_primary") == expected, "отпускание V")


func _switch(button: Button, expected: bool) -> void:
	var rect := button.get_global_rect()
	_check(button.is_visible_in_tree() and rect.has_area() and root.get_visible_rect().encloses(rect),
		"кнопка за краем окна 960×600")
	commands.clear()
	for down: bool in [true, false]:
		_button(MOUSE_BUTTON_LEFT, down, rect.get_center())
		_frame()
		await process_frame
	_check(commands.is_empty(), "клик по HUD отправил %s" % [commands])
	_check(hud.get("ranged_primary") == expected, "выбор после клика")


func _button(index: MouseButton, down: bool, at: Vector2) -> void:
	# push_input даёт событие GUI, но не меняет состояние опрашиваемой кнопки в Input.
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = down
	event.position = root.get_final_transform() * at
	event.global_position = event.position
	if down:
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if index == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _frame(dt: float = 0.0) -> void:
	# Мышь сбрасывает клавиатурный прицел, а в лобби нет камеры.
	game._kb_aim = true
	game._input_frame(dt)


func _actions(action: String, context: String, sources: Array = ["ЛКМ", "P"]) -> void:
	var interval := Defs.SWORD_CD if action == "atk" else hero.shoot_interval()
	var cmd := [action, Vector3.FORWARD]
	for source: String in sources:
		step = "%s %s, %s" % [hero.look, context, source]
		commands.clear()
		_hold(source, true)
		_frame()
		_check(commands == [cmd], "ожидали %s, получили %s" % [action, commands])
		commands.clear()
		_frame(interval - 0.01)
		_check(commands.is_empty(), "повтор до конца отката")
		_frame(0.02)
		_check(commands == [cmd], "удержание после отката")
		commands.clear()
		_hold(source, false)
		_frame(interval + 0.01)
		_check(commands.is_empty(), "команда после отпускания")


func _hold(source: String, down: bool) -> void:
	if source in ["ЛКМ", "ПКМ"]:
		var index := MOUSE_BUTTON_LEFT if source == "ЛКМ" else MOUSE_BUTTON_RIGHT
		_button(index, down, root.get_visible_rect().get_center())
	else:
		_key_down(KEY_P if source == "P" else KEY_O, down)


func _targets() -> void:
	var node := GameState.ResNode.new()
	node.pos = hero.pos + Vector3.FORWARD * 2.0
	node.left = 1
	game.st.nodes.append(node)
	for kind: String in ["tree", "stone", "iron", "crystal", "izba"]:
		node.kind = kind
		_actions("atk", kind)
	_actions("shoot", "добыча", ["ПКМ", "O"])
	node.kind = "tree"
	var foe := GameState.Enemy.new()
	foe.kind = "orc"
	foe.pos = hero.pos + Vector3.FORWARD * 6.0
	game.st.enemies[foe.id] = foe
	game.fog._mask.update(PackedVector3Array(), true)
	_actions("shoot", "враг на линии")
	foe.pos += Vector3.RIGHT * 6.0
	_actions("atk", "враг сбоку")
	step = hero.look + " удержание ЛКМ у дерева"
	_hold("ЛКМ", true)
	_frame()
	foe.pos -= Vector3.RIGHT * 6.0
	_frame(Defs.SWORD_CD)
	foe.pos += Vector3.RIGHT * 6.0
	_frame(hero.shoot_interval())
	_hold("ЛКМ", false)
	_frame(Defs.SWORD_CD)
	_check(commands == [["atk", Vector3.FORWARD], ["shoot", Vector3.FORWARD], ["atk", Vector3.FORWARD]],
		"при выходе врага в прицел ожидались добыча, выстрел и снова добыча, получили %s" % [commands])
	commands.clear()
	foe.pos -= Vector3.RIGHT * 6.0
	foe.alive = false
	_actions("atk", "мёртвый враг")
	foe.alive = true
	game.fog._mask.update(PackedVector3Array(), false)
	_actions("atk", "враг в тумане")
	game.st.enemies.clear()
	node.pos = hero.pos + Vector3.BACK * 2.0
	_actions("shoot", "дерево за спиной")
	node.pos = hero.pos + Vector3.FORWARD * 2.0
	node.left = 0
	_actions("shoot", "истощённая цель")
	var pit := GameState.Struct.new()
	pit.pos = node.pos
	game.st.structs.append(pit)
	for kind: String in ["quarry", "mine"]:
		pit.kind = kind
		pit.built = false
		_actions("shoot", "площадка " + kind)
		pit.built = true
		_actions("atk", kind)
	game.st.structs.pop_back()


func _tower(button: Button) -> void:
	step = hero.look + " на башне"
	for tower: GameState.Struct in game.st.structs:
		if tower.weapon != "":
			hero.mount = tower.id
			hero.pos = tower.pos
			break
	_check(hero.mount >= 0, "нет башни с орудием")
	await process_frame
	await process_frame
	_toggle_v(true)
	if button.is_visible_in_tree():
		await _switch(button, true)
	hero.mount = -1
	hero.pos = START
	await process_frame
	step = hero.look + " после башни"
	_toggle_v(false)
	_actions("atk", "меч после V")
