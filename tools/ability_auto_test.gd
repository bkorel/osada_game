extends "res://tools/ability_click_test.gd"
## Те же настоящие кнопки и HUD, что в проверке уровней. Управление только своим героем.


func _press(at: Vector2) -> void:
	_mouse(at, true)
	await process_frame
	_mouse(at, false)
	await process_frame


func _run() -> void:
	_setup(false)
	await process_frame
	await process_frame
	var bar := hud.abilities
	step = "Включение"
	_check(bar.auto_mask == 0 and bar._auto_buttons[1].disabled, "новая партия")
	_check(bar._rank_until[0] == 0, "до покупки есть подсветка ранга")
	var at := bar._auto_buttons[0].get_global_rect().get_center()
	await _press(at)
	_check(bar.auto_mask == 1 and bar.selected == 0, "не включился первый приём")
	game.sim._hero_xp(hero, Defs.HERO_LEVEL_XP[4])
	await process_frame
	for i in [1, 2]:
		var up := bar._plus[i].get_global_rect().get_center()
		for rank in [1, 2]:
			await _press(up)
			_check(bar._plus[i].get_global_rect().has_point(up), "после открытия сдвинулся плюс")
			_check(hero.ability_levels[i] == rank and bar._rank_until[i] > 0, "подтверждение покупки")
			_check(bar.auto_mask == 1 and not bar._auto_buttons[i].disabled, "покупка изменила Авто")
		var toggle := bar._auto_buttons[i].get_global_rect().get_center()
		await _press(toggle)
		_check(bar.auto_mask == (1 | (1 << i)), "не включился выбранный приём")
		await _press(toggle)
		_check(bar.auto_mask == 1 and bar.selected == 0, "не выключился выбранный приём")
	_check(hero.ability_points == 0, "неверная цена четырёх покупок")
	step = "Цели"
	hero.pos = START
	hero.pos.y = game.st.ground(START.x, START.z)
	hero.mark = hero.pos
	for offset: Vector3 in [Vector3.BACK, Vector3.LEFT]:
		var e := game.sim.spawn_enemy("orc", hero.pos + offset)
		e.pos = hero.pos + offset
	game._auto_ability(hero, 0.5)
	_check(hero.ability_cd[0] == 0.0, "авто ударило сквозь туман")
	game.fog._mask.update(PackedVector3Array(), true)
	await _press(bar._buttons[1].get_global_rect().get_center())
	game._auto_ability(hero, 0.5)
	_check(bar.selected == 2 and hero.ability_cd[0] == 0.0, "прерван ручной выбор цели")
	bar.selected = 0
	game._auto_ability(hero, 0.5)
	_check(hero.ability_cd[0] > 0.0 and hero.ability_slot == 1, "нет кругового по двум видимым")
	_check(partner.ability_cd == PackedFloat64Array([0.0, 0.0, 0.0]), "задет второй герой")
	_recover()
	await _press(at)
	game._auto_ability(hero, 0.5)
	_check(bar.auto_mask == 0 and hero.ability_cd[0] == 0.0, "автоприём после отключения")
	game.free()
	print("ABILITY_AUTO ok" if failures == 0 else "ABILITY_AUTO FAIL")
	quit(0 if failures == 0 else 1)
