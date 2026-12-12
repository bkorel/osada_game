extends SceneTree
## -s tools/ability_click_test.gd после импорта, под общей блокировкой Godot и с таймаутом.
## Мышь проходит через Viewport и GUI. Часы героя двигает только сценарий.

const TITLES := ["Круговой удар", "Рывок со щитом", "Боевой клич"]
const START := Vector3(0, 0, 40)

var game: Game
var hud: Hud
var hero: GameState.Hero
var partner: GameState.Hero
var ranks: Array[int]
var points: int
var commands: Array[Array] = []
var clicks: Array[int] = []
var step := ""
var failures := 0
var measured := 0
var panels := 0
var tips := 0
var second_ranks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for cooling: bool in [false, true]:
		_setup(cooling)
		await process_frame
		await process_frame
		# Меняем порядок, чтобы ошибка выбора соседнего ранга не скрылась за равными уровнями.
		for slot: int in ([3, 2] if cooling else [2, 3]):
			if cooling:
				# У закрытого приёма своего отката ещё нет.
				game._cmd(["ability", 1, hero.pos])
				game.sim._tick_heroes(1.0)
			for rank in range(1, 4):
				step = "%s, %d → %d, %s" % [TITLES[slot - 1], rank - 1, rank,
					"на откате" if cooling else "без отката"]
				if not cooling:
					# Тратим последнее очко, в том числе при переходе с первого ранга на второй.
					game.sim._hero_xp(hero, int(Defs.HERO_LEVEL_XP[hero.level]) - hero.xp)
					points = 1
				var remaining := hero.ability_cd[0 if rank == 1 else slot - 1]
				_check((remaining > 0.0) == cooling, "неверный исходный откат")
				await _click(slot)
				_recover()
				_measure(slot, rank)
				if not cooling or rank == 3:
					_recover()
		game.free()
	_check(second_ranks == 4, "не проверены все переходы 1 → 2")
	_check(measured == 12 and panels == 24 and tips == 36,
		"проверено применений %d/12, панелей %d/24, подсказок %d/36" % [measured, panels, tips])
	if failures > 0:
		print("ABILITY_CLICK FAIL")
		quit(1)
	else:
		print("ABILITY_CLICK ok")
		quit(0)


func _setup(cooling: bool) -> void:
	# Лобби создаёт мир и Sim без 3D-сцены. Включаем Game._input, оставляя _live выключенным.
	game = Game.new()
	root.add_child(game)
	game.chosen_look = "hero_red" if cooling else "hero_meshy"
	game.start("host", 7, true)
	game.sim.add_hero(42)
	game.my_id = 42 if cooling else 1
	hero = game.st.heroes[game.my_id]
	partner = game.st.heroes[1 if cooling else 42]
	points = 8 if cooling else 0
	ranks = [1, 0, 0]
	game.sim._hero_xp(hero, Defs.HERO_LEVEL_XP[points])
	game.sim._hero_xp(partner, Defs.HERO_LEVEL_XP[2])
	game.fog = FogView.new()
	game.add_child(game.fog)
	hud = Hud.new()
	game.hud = hud
	game.add_child(hud)
	# Во второй партии HUD видит только доставленный снимок. Команды в обеих идут локально.
	var shown := game.st
	if cooling:
		shown = GameState.new(WorldMap.new(7))
		shown.unpack_full(bytes_to_var(var_to_bytes(game.st.pack_full())))
	hud.setup(shown, game.fog, game.my_id)
	hud.growth_requested.connect(game._cmd)
	hud.growth_requested.connect(func(cmd: Array) -> void: commands.append(cmd.duplicate()))
	for i in 3:
		hud.abilities._plus[i].gui_input.connect(_record.bind(i + 1))
	game._shown = true


func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr(step, " — ", why)


func _record(event: InputEvent, slot: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		clicks.append(slot if event.pressed else -slot)


func _mouse(at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = MOUSE_BUTTON_LEFT
	if down:
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.pressed = down
	root.push_input(event, true)


func _sync_hud() -> void:
	if hud.st != game.st:
		for packet: Array in game.st.pack_dynamic():
			hud.st.unpack_dynamic(bytes_to_var(var_to_bytes(packet)), game.my_id)


func _click(slot: int) -> void:
	_sync_hud()
	await process_frame
	var bar := hud.abilities
	var i := slot - 1
	var at := bar._plus[i].get_global_rect().get_center()
	var cd := hero.ability_cd.duplicate()
	var before := bar._states[i].text
	_panel()
	_tip(slot, at)
	commands.clear()
	clicks.clear()
	_mouse(at, true)
	await process_frame
	_check(commands.is_empty() and hero.ability_points == points and hero.ability_levels == ranks,
		"покупка до отпускания ЛКМ")
	_mouse(at, false)
	_sync_hud()
	await process_frame
	_check(clicks == [slot, -slot], "события плюсов %s в точке %s" % [clicks, at])
	_check(commands == [["ability_up", slot, ranks[i]]], "команды HUD %s" % [commands])
	_check(hero.ability_cd == cd, "покупка изменила восстановление")
	ranks[i] += 1
	points -= 1
	_panel()
	_tip(slot, at)
	_tip(slot, bar._buttons[i].get_global_rect().get_center())
	if ranks[i] == 2:
		# Ещё один кадр и свежий снимок, чтобы заметить возврат старого ранга.
		_sync_hud()
		await process_frame
		var shown: GameState.Hero = hud.st.heroes[game.my_id]
		var after := bar._states[i].text
		print(step, " — «", before, "» → «", after, "», команда ", commands,
			", Sim ", hero.ability_levels, ", HUD ", shown.ability_levels, ", ", bar._points.text)
		_check(before.begins_with("Ур. 1 ") and after.begins_with("Ур. 2 ")
			and shown.ability_levels == ranks and shown.ability_points == points
			and bar._states[i].is_visible_in_tree(), "после обновления не сохранился Ур. 2")
		second_ranks += 1


func _panel() -> void:
	var bar := hud.abilities
	_check(hero.ability_levels == ranks and hero.ability_points == points,
		"ранги %s, очки %d, ожидали %s и %d" % [hero.ability_levels, hero.ability_points, ranks, points])
	_check(partner.ability_levels == [1, 0, 0] and partner.ability_points == 2, "изменился напарник")
	_check(bar.selected == 0, "включилось наведение")
	_check(bar._points.is_visible_in_tree() and bar._points.text == "Очки приёмов  %d" % points,
		"счётчик «%s»" % bar._points.text)
	for i: int in [1, 2]:
		var button := bar._buttons[i]
		var plus := bar._plus[i]
		var rank := ranks[i]
		var cd := hero.ability_cd[i]
		var status := "Ещё %d с" % ceili(cd) if cd > 0.0 else "Готов"
		var expected := "Закрыт  ·  1 очк." if rank == 0 else "Ур. %d  ·  %s" % [rank, status]
		_check(button.is_visible_in_tree() and bar._titles[i].is_visible_in_tree()
			and bar._titles[i].text == TITLES[i] and bar._states[i].is_visible_in_tree()
			and button.get_global_rect().has_point(bar._states[i].get_global_rect().get_center())
			and bar._states[i].text == expected and button.disabled == (rank == 0 or cd > 0.0),
			"слот %d — «%s», «%s», ожидали «%s»" % [i + 1, bar._titles[i].text, bar._states[i].text, expected])
		_check(plus.is_visible_in_tree() and plus.text == ("✓" if rank == 3 else "+")
			and plus.disabled == (rank == 3 or points == 0)
			and button.get_parent().is_ancestor_of(plus)
			and plus.get_global_rect().position.x >= button.get_global_rect().end.x
			and root.get_visible_rect().has_point(plus.get_global_rect().get_center()),
			"плюс слота %d" % (i + 1))
	panels += 1


func _number(value: float) -> String:
	return String.num(value, 2).trim_suffix(".0").replace(".", ",")


func _value(slot: int, rank: int) -> String:
	var base := Defs.SHIELD_DAMAGE if slot == 2 else Defs.AURA_HASTE * 100.0
	var number := _number(base * Defs.ABILITY_POWER[rank])
	return number if slot == 2 else number + "%"


func _tip(slot: int, at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	root.push_input(motion, true)
	# В headless нет системного курсора. Берём координаты из Game._input вместо опроса окна.
	var mouse := game._ability_mouse
	_check(mouse.is_equal_approx(at), "Game не получил наведение")
	hud.hover_tip(hud.abilities.tip_at(hud.st.heroes[game.my_id], mouse), mouse)
	var lines: Array[String] = []
	for label: Label in hud._tip_box.get_children():
		if label.is_visible_in_tree():
			lines.append(label.text)
	var rank := ranks[slot - 1]
	var effect := "Базовый урон  " if slot == 2 else "Скорость атак  "
	effect += _value(slot, maxi(1, rank))
	if rank in [1, 2]:
		effect += " → " + _value(slot, rank + 1)
	var offer := "[+]  Открыть (1 очк.)"
	if rank == 3:
		offer = "Максимальный ранг"
	elif rank > 0:
		offer = "[+]  Усилить до ур. %d (1 очк.)" % (rank + 1)
	if points == 0 and rank < 3:
		_check(lines.size() == 5 and lines.pop_back() == "Не хватает очков способностей",
			"после траты последнего очка нет причины недоступности")
	_check(lines.size() == 4 and lines[0] == TITLES[slot - 1] and lines[1].ends_with("\n" + effect)
		and lines[2] == "Восстановление %s с" % _number(Defs.KNIGHT_CD[slot - 1]) and lines[3] == offer,
		"подсказка %s, ожидали «%s» и «%s»" % [lines, effect, offer])
	tips += 1


func _recover() -> void:
	game.sim._tick_heroes(float(Defs.KNIGHT_CD.max()) + 1.0)


func _measure(slot: int, rank: int) -> void:
	var power: float = Defs.ABILITY_POWER[rank]
	hero.pos = START
	hero.pos.y = game.st.ground(START.x, START.z)
	hero.mark = hero.pos
	var actual: float
	var expected: float
	if slot == 2:
		var foe := game.sim.spawn_enemy("orc", hero.pos + Vector3.BACK)
		var hp := foe.hp
		game._cmd(["ability", slot, hero.pos + Vector3.BACK * Defs.SHIELD_RANGE])
		actual = hp - foe.hp
		expected = Defs.SHIELD_DAMAGE * power
		game.st.enemies.erase(foe.id)
		# К следующему клику прошла общая блокировка, но сам рывок ещё на откате.
		game.sim._tick_heroes(1.0)
	else:
		# Без хода войска у бойца за секунду уйдёт только добавка от ауры.
		var ally := GameState.Soldier.new()
		ally.id = -1
		ally.kind = "swordsman"
		ally.pos = hero.pos
		ally.cd = 5.0
		game.st.soldiers[ally.id] = ally
		game._cmd(["ability", slot, hero.pos])
		game.sim._tick_heroes(1.0)
		actual = 5.0 - ally.cd
		expected = Defs.AURA_HASTE * power
		game.st.soldiers.erase(ally.id)
	_check(is_equal_approx(actual, expected), "эффект %s вместо %s" % [actual, expected])
	print(step, " — очки ", hero.ability_points, ", ранги ", hero.ability_levels, ", эффект ", actual)
	measured += 1
