extends SceneTree
# Проверка правил без графики: godot --headless --path . -s tools/sim_test.gd
# Часть проверок: OSADA_CHECKS="hut_wide knife_buy" — имена функций без подчёркивания.

var _tick_worst_us := 0
var _worst_fields_us := 0
# Упавшие проверки. Их список печатается перед «SIM FAIL»: иначе ищи по всему журналу.
var _fails: Array[String] = []
# Пусто — один процесс, как раньше. Иначе кусок полного прогона, см. _initialize.
var _part := ""
var _shard_i := 0
var _shard_n := 1
var _seq := 0
var _ran := 0

const _GameUpdate := preload("res://scripts/game_update.gd")


## Итог проверки с подписью. Проверку-функцию подписывай именем без подчёркивания:
## по нему её перезапускает tools/check.sh.
func _pass(what: String, good: bool) -> bool:
	if not good:
		_fails.append(what)
	return good


func _say_fails() -> void:
	if not _fails.is_empty():
		print("УПАЛИ: %s" % ", ".join(_fails))


# Выборочный прогон. Чужое имя — провал, а не пропуск: иначе кажется, что проверка прошла.
func _run_picked(picked: String) -> void:
	var methods := {}
	for item in get_script().get_script_method_list():
		var m: Dictionary = item
		methods[String(m["name"])] = m
	var ok := true
	var asked := 0
	for raw in picked.replace(",", " ").split(" ", false):
		var name := String(raw).strip_edges()
		if name == "":
			continue
		asked += 1
		# Имя без номера гоняет все ночи: у _night_flow есть аргумент, по имени функции она не находится.
		if name == "night_flow":
			for day in Defs.NIGHTS:
				var night := day + 1
				ok = _run("night_flow(%d)" % night, _night_flow.bind(night)) and ok
			continue
		var fn := "_" + name
		if not methods.has(fn):
			print("неизвестная проверка: %s" % name)
			ok = false
			continue
		var info: Dictionary = methods[fn]
		var args: Array = info["args"]
		if args.size() != 0:
			print("проверка %s ждёт аргументы и по имени не запускается" % name)
			ok = false
			continue
		var ret: Dictionary = info["return"]
		if int(ret["type"]) != TYPE_BOOL:
			print("проверка %s не возвращает да или нет" % name)
			ok = false
			continue
		var result: Variant = call(fn)
		if typeof(result) != TYPE_BOOL:
			print("проверка %s не вернула да или нет" % name)
			ok = false
		else:
			ok = _pass(name, bool(result)) and ok
	if asked == 0:
		print("не названа ни одна проверка")
		ok = false
	_say_fails()
	print("SIM %s" % ("ok" if ok else "FAIL"))
	quit(0 if ok else 1)


func _read_part() -> bool:
	_part = OS.get_environment("OSADA_PART").strip_edges()
	if _part != "" and _part != "prelude" and _part != "rules" and _part != "clocks":
		print("неизвестная часть прогона: %s" % _part)
		return false
	var spec := OS.get_environment("OSADA_SHARD").strip_edges()
	if spec == "":
		return true
	var bits := spec.split("/")
	if bits.size() != 2:
		print("непонятный кусок прогона: %s" % spec)
		return false
	var a := String(bits[0])
	var b := String(bits[1])
	if not a.is_valid_int() or not b.is_valid_int():
		print("непонятный кусок прогона: %s" % spec)
		return false
	if a.begins_with("+") or a.begins_with("-") or b.begins_with("+") or b.begins_with("-"):
		print("непонятный кусок прогона: %s" % spec)
		return false
	_shard_i = int(a)
	_shard_n = int(b)
	if _shard_n < 1 or _shard_i < 0 or _shard_i >= _shard_n:
		print("непонятный кусок прогона: %s" % spec)
		return false
	return true


## Часы меряют стену времени. В общем прогоне их вызывает только часть clocks,
## когда остальные процессы уже кончились.
func _take(what: String) -> bool:
	var clock := what == "wood_slow" or what == "army_slow"
	if _part == "clocks":
		return clock
	if _part != "rules":
		return true
	var mine := (not clock) and (_seq % _shard_n) == _shard_i
	_seq += 1
	return mine


## Проверка в полном прогоне. На чужом куске функция не вызывается.
## Новую строку пиши так: ok = _run("имя", _имя) and ok
func _run(what: String, fn: Callable) -> bool:
	if not _take(what):
		return true
	_ran += 1
	var result: Variant = fn.call()
	if typeof(result) != TYPE_BOOL:
		print("проверка %s не вернула да или нет" % what)
		_fails.append(what)
		return false
	return _pass(what, bool(result))


func _opening() -> bool:
	var t0 := Time.get_ticks_msec()
	var map := WorldMap.new(7)
	var st := GameState.new(map)
	var sim := Sim.new(st, 7)
	print("карта и поля путей: %d мс; строений %d, ресурсных точек %d, украшений %d" % [Time.get_ticks_msec() - t0, st.structs.size(), st.nodes.size(), map.decor.size()])
	var h := sim.add_hero(1)
	var ok := true
	# поле путей: от каждой точки входа есть дорога к камню души
	for i in Defs.SPAWNS.size():
		var s: Vector3 = Defs.SPAWNS[i]
		var v := sim._field[WorldMap.cell_of(s.x, s.z)]
		print("  вход %s: цена пути %d" % [Defs.SPAWN_NAME[i], v])
		ok = ok and _pass("v < Sim.INF", v < Sim.INF)
	# сбор: рубим ближайшее дерево
	var tree: GameState.ResNode = null
	for n in st.nodes:
		if n.kind == "tree":
			tree = n
			break
	if tree == null or tree.left != 5:
		return false
	h.pos = tree.pos + Vector3(1.5, 0, 0)
	for i in 5:
		sim.command(1, ["atk", Vector3(-1, 0, 0)])
		for k in 20:
			sim.tick(Defs.TICK)
		if tree.left != 4 - i or int(h.carry["wood"]) != 5 * (i + 1):
			print("  удар %d: осталось %d, в мешке %d" % [i + 1, tree.left, h.carry["wood"]])
			return false
	print("  дерево: осталось ударов %d, в мешке дерева %d" % [tree.left, h.carry["wood"]])
	ok = ok and _pass("tree.left == 0 and int(h.carry[\"wood\"]) == 25", tree.left == 0 and int(h.carry["wood"]) == 25)
	# сдача в замке
	h.pos = Vector3(0, 0, 15)
	sim.tick(Defs.TICK)
	print("  склад: %s" % [st.stock])
	ok = ok and _pass("int(st.stock[\"wood\"]) == 55", int(st.stock["wood"]) == 55)
	ok = ok and _pass("мешок пуст", int(h.carry["wood"]) == 0)
	# ночь: волна идёт и ломает замок
	sim.command(1, ["horn"])
	var ticks := 0
	t0 = Time.get_ticks_msec()
	var peak := 0
	while st.over == "" and ticks < 30 * 60 * 14:
		sim.tick(Defs.TICK)
		sim.events.clear()
		ticks += 1
		peak = maxi(peak, st.enemies.size())
		if ticks % (30 * 60) == 0:
			var broken := 0
			for s in st.structs:
				if s.breakable() and s.built and s.hp <= 0.0:
					broken += 1
			print("  %2d мин: день %d %s, врагов %d, разрушено %d, камень души %d, герой %d" % [ticks / 1800, st.day, st.phase, st.enemies.size(), broken, int(st.sanctuary.hp), int(h.hp)])
	var ms := Time.get_ticks_msec() - t0
	print("итог: %s за %d тиков, пик врагов %d, %.3f мс на тик" % [st.over, ticks, peak, float(ms) / ticks])
	ok = ok and _pass("st.over == \"defeat\"", st.over == "defeat")
	# стройка: герой стоит на месте под мастерскую и строит — его должно выставить наружу
	var st2 := GameState.new(WorldMap.new(7))
	var sim2 := Sim.new(st2, 7)
	var h2 := sim2.add_hero(1)
	st2.stock = {"wood": 999, "stone": 999, "iron": 999, "crystal": 999}
	for s in st2.structs:
		# Площадки баз строит сама база: герою там нечего нажимать.
		if s.built or s.kind == "bridge" or s.camp >= 0:
			continue
		h2.pos = s.pos
		sim2.command(1, ["use"])
		var out := st2.hero_fits(h2.pos.x, h2.pos.z)
		print("  стройка %s: построено %s, герой снаружи %s (отнесло на %.1f м)" % [s.kind, s.built, out, Vector2(h2.pos.x - s.pos.x, h2.pos.z - s.pos.z).length()])
		ok = ok and _pass("s.built and out", s.built and out)
	# починка из руин: герой стоит в проломе и чинит стену
	var wall: GameState.Struct = null
	for s in st2.structs:
		if s.kind == "wall":
			wall = s
			break
	wall.hp = 0.0
	h2.pos = wall.pos
	for i in 40:
		sim2.command(1, ["repair"])
		sim2.tick(Defs.TICK)
	print("  починка стены: прочность %d, герой снаружи %s, камня осталось %d" % [int(wall.hp), st2.hero_fits(h2.pos.x, h2.pos.z), int(st2.stock["stone"])])
	ok = ok and _pass("wall.hp > 0.0 and st2.hero_fits(h2.pos.x, h2.pos.z)", wall.hp > 0.0 and st2.hero_fits(h2.pos.x, h2.pos.z))
	# второй ярус и орудие на свободную башню
	h2.pos = wall.pos + Vector3(0, 0, 3.0)
	wall.hp = wall.max_hp
	sim2.command(1, ["upgrade"])
	print("  второй ярус: ярус %d, прочность %d" % [wall.tier, int(wall.hp)])
	ok = ok and _pass("wall.tier == 2", wall.tier == 2)
	for s in st2.structs:
		if s.kind == "tower" and s.weapon == "":
			h2.pos = s.pos + Vector3(-signf(s.pos.x), 0, -signf(s.pos.z)) * 4.5
			sim2.command(1, ["weapon", "catapult"])
			print("  орудие на башню: %s" % s.weapon)
			ok = ok and _pass("s.weapon == \"catapult\"", s.weapon == "catapult")
			break
	# бонусы построек: одна и та же величина без постройки и с ней
	var forge := _of_kind(st2, "forge")
	var dmg_on := _sword_damage(sim2, h2)
	forge.built = false
	var dmg_off := _sword_damage(sim2, h2)
	forge.built = true
	print("  кузница: удар без %.1f, с кузницей %.1f" % [dmg_off, dmg_on])
	ok = ok and _pass("dmg_off > 0.0 and dmg_on > dmg_off and _near(dmg_on / dmg_off, Defs.FORGE_DMG_MUL)", dmg_off > 0.0 and dmg_on > dmg_off and _near(dmg_on / dmg_off, Defs.FORGE_DMG_MUL))
	var store := _of_kind(st2, "storehouse")
	store.built = false
	var cap_off := st2.carry_cap()
	store.built = true
	var cap_on := st2.carry_cap()
	print("  склад: мешок без %d, со складом %d" % [cap_off, cap_on])
	ok = ok and _pass("cap_off == Defs.HERO_CARRY and cap_on == Defs.HERO_CARRY_STORE", cap_off == Defs.HERO_CARRY and cap_on == Defs.HERO_CARRY_STORE)
	var infirmary := _of_kind(st2, "infirmary")
	var respawn_on := _death_respawn(sim2, h2)
	infirmary.built = false
	var respawn_off := _death_respawn(sim2, h2)
	infirmary.built = true
	print("  лазарет, возрождение: без %.2f с, с лазаретом %.2f с" % [respawn_off, respawn_on])
	ok = ok and _pass("respawn_off > respawn_on and _near(respawn_on / respawn_off, Defs.INFIRMARY_RESPAWN_MUL)", respawn_off > respawn_on and _near(respawn_on / respawn_off, Defs.INFIRMARY_RESPAWN_MUL))
	var heal_on := _castle_heal(sim2, h2)
	infirmary.built = false
	var heal_off := _castle_heal(sim2, h2)
	infirmary.built = true
	print("  лазарет, лечение: без %.2f, с лазаретом %.2f" % [heal_off, heal_on])
	ok = ok and _pass("heal_on > heal_off and _near(heal_on / heal_off, Defs.INFIRMARY_REGEN_MUL)", heal_on > heal_off and _near(heal_on / heal_off, Defs.INFIRMARY_REGEN_MUL))
	return ok


func _suite() -> bool:
	var ok := true
	# Залипание: в любую ночь каждый враг должен дойти до дела, а не стоять на месте.
	for day in Defs.NIGHTS:
		var night := day + 1
		ok = _run("night_flow(%d)" % night, _night_flow.bind(night)) and ok
	ok = _run("late_nights", _late_nights) and ok
	ok = _run("dawn_tally", _dawn_tally) and ok
	ok = _run("fall_tally", _fall_tally) and ok
	ok = _run("hero_xp", _hero_xp) and ok
	ok = _run("hero_training", _hero_training) and ok
	ok = _run("mastery_levels", _mastery_levels) and ok
	ok = _run("mastery_offers", _mastery_offers) and ok
	ok = _run("mastery_health", _mastery_health) and ok
	ok = _run("mastery_damage", _mastery_damage) and ok
	ok = _run("mastery_recovery", _mastery_recovery) and ok
	ok = _run("mastery_net", _mastery_net) and ok
	ok = _run("magic_buy", _magic_buy) and ok
	ok = _run("magic_buy_blocked", _magic_buy_blocked) and ok
	ok = _run("magic_hits", _magic_hits) and ok
	ok = _run("volley_fire", _volley_fire) and ok
	ok = _run("volley_ice", _volley_ice) and ok
	ok = _run("volley_ice_tally", _volley_ice_tally) and ok
	ok = _run("volley_heroes", _volley_heroes) and ok
	ok = _run("volley_targets", _volley_targets) and ok
	ok = _run("volley_spend", _volley_spend) and ok
	ok = _run("volley_expiry", _volley_expiry) and ok
	ok = _run("volley_loss", _volley_loss) and ok
	ok = _run("volley_net", _volley_net) and ok
	ok = _run("volley_dawn", _volley_dawn) and ok
	ok = _run("volley_tally", _volley_tally) and ok
	ok = _run("magic_meteor", _magic_meteor) and ok
	ok = _run("magic_heal", _magic_heal) and ok
	ok = _run("magic_net", _magic_net) and ok
	ok = _run("hero_gear_buy", _hero_gear_buy) and ok
	ok = _run("hero_gear_effects", _hero_gear_effects) and ok
	ok = _run("relic_sites", _relic_sites) and ok
	ok = _run("relic_choices", _relic_choices) and ok
	ok = _run("relic_preview", _relic_preview) and ok
	ok = _run("relic_gift_skills", _relic_gift_skills) and ok
	ok = _run("relic_combat", _relic_combat) and ok
	ok = _run("relic_net", _relic_net) and ok
	ok = _run("relic_gear", _relic_gear) and ok
	ok = _run("hero_growth_net", _hero_growth_net) and ok
	ok = _run("hero_snapshot", _hero_snapshot) and ok
	ok = _run("hero_techniques", _hero_techniques) and ok
	ok = _run("auto_techniques", _auto_techniques) and ok
	ok = _run("relic_auto_range", _relic_auto_range) and ok
	ok = _run("hero_kill_fx", _hero_kill_fx) and ok
	ok = _run("combo_hit_fx", _combo_hit_fx) and ok
	ok = _run("hero_dual_pose", _hero_dual_pose) and ok
	ok = _run("hero_dodge_pose", _hero_dodge_pose) and ok
	ok = _run("hero_shot_stride", _hero_shot_stride) and ok
	ok = _run("enemy_stride", _enemy_stride) and ok
	ok = _run("bark_pool", _bark_pool) and ok
	ok = _run("voice_name", _voice_name) and ok
	ok = _run("hit_cue", _hit_cue) and ok
	ok = _run("combat_pan", _combat_pan) and ok
	ok = _run("combat_release_fx", _combat_release_fx) and ok
	ok = _run("combat_magic_fx", _combat_magic_fx) and ok
	ok = _run("spider_off_wall", _spider_off_wall) and ok
	ok = _run("spider_crests(1)", _spider_crests.bind(1)) and ok
	ok = _run("spider_crests(2)", _spider_crests.bind(2)) and ok
	ok = _run("bat_one_hit", _bat_one_hit) and ok
	ok = _run("bat_swarm", _bat_swarm) and ok
	ok = _run("wyvern_gap", _wyvern_gap) and ok
	ok = _run("shaman_heals", _shaman_heals) and ok
	ok = _run("shaman_behind", _shaman_behind) and ok
	ok = _run("shaman_alone", _shaman_alone) and ok
	ok = _run("mage_over_wall", _mage_over_wall) and ok
	ok = _run("mage_behind", _mage_behind) and ok
	ok = _run("mage_lane", _mage_lane) and ok
	ok = _run("resource_blocks", _resource_blocks) and ok
	ok = _run("rock_edge", _rock_edge) and ok
	ok = _run("build_eject", _build_eject) and ok
	ok = _run("pay_shortage", _pay_shortage) and ok
	ok = _run("repair_bag", _repair_bag) and ok
	ok = _run("torch_columns", _torch_columns) and ok
	ok = _run("necro_raisers", _necro_raisers) and ok
	ok = _run("night_limit", _night_limit) and ok
	ok = _run("wave_end", _wave_end) and ok
	ok = _run("fire_burn", _fire_burn) and ok
	ok = _run("fire_nostack", _fire_nostack) and ok
	ok = _run("fire_stone", _fire_stone) and ok
	ok = _run("fire_douse", _fire_douse) and ok
	ok = _run("fire_bridge", _fire_bridge) and ok
	ok = _run("wood_slow", _wood_slow) and ok
	ok = _run("tower_docks", _tower_docks) and ok
	ok = _run("wave_fill", _wave_fill) and ok
	ok = _run("wave_groups", _wave_groups) and ok
	ok = _run("wave_roles", _wave_roles) and ok
	ok = _run("flank_plan", _flank_plan) and ok
	ok = _run("flank_wave", _flank_wave) and ok
	ok = _run("flank_sync", _flank_sync) and ok
	ok = _run("flank_end", _flank_end) and ok
	ok = _run("flank_return", _flank_return) and ok
	ok = _run("flank_routes", _flank_routes) and ok
	ok = _run("artillery_roles", _artillery_roles) and ok
	ok = _run("wave_pressure", _wave_pressure) and ok
	ok = _run("tower_pose", _tower_pose) and ok
	ok = _run("tower_deploys", _tower_deploys) and ok
	ok = _run("tower_wrecked", _tower_wrecked) and ok
	ok = _run("tower_night", _tower_night) and ok
	ok = _run("zeppelin_bomb", _zeppelin_bomb) and ok
	ok = _run("zeppelin_lands", _zeppelin_lands) and ok
	ok = _run("zeppelin_down", _zeppelin_down) and ok
	ok = _run("siege_reach", _siege_reach) and ok
	ok = _run("own_boulder_wall", _own_boulder_wall) and ok
	ok = _run("own_boulder_yard", _own_boulder_yard) and ok
	ok = _run("own_boulder_people", _own_boulder_people) and ok
	ok = _run("own_boulder_soul", _own_boulder_soul) and ok
	ok = _run("own_boulder_orc", _own_boulder_orc) and ok
	ok = _run("boulder_impact", _boulder_impact) and ok
	ok = _run("boulder_aim_structs", _boulder_aim_structs) and ok
	ok = _run("boulder_aim_people", _boulder_aim_people) and ok
	ok = _run("boulder_aim_flight", _boulder_aim_flight) and ok
	ok = _run("shot_parapet", _shot_parapet) and ok
	ok = _run("sight_crossbow", _sight_crossbow) and ok
	ok = _run("tale_deadline", _tale_deadline) and ok
	ok = _run("chronicle", _chronicle) and ok
	ok = _run("epilogue_memory", _epilogue_memory) and ok
	ok = _run("tale_threads", _tale_threads) and ok
	ok = _run("tale_guard", _tale_guard) and ok
	ok = _run("escort_mileage", _escort_mileage) and ok
	ok = _run("escort_routes", _escort_routes) and ok
	ok = _run("escort_eta", _escort_eta) and ok
	ok = _run("escort_clock", _escort_clock) and ok
	ok = _run("escort_guard", _escort_guard) and ok
	ok = _run("escort_ambush", _escort_ambush) and ok
	ok = _run("escort_dusk", _escort_dusk) and ok
	ok = _run("shot_wall", _shot_wall) and ok
	ok = _run("shot_ballista_over", _shot_ballista_over) and ok
	ok = _run("shot_ballista_tower", _shot_ballista_tower) and ok
	ok = _run("shot_crossbow_wall", _shot_crossbow_wall) and ok
	ok = _run("shot_crossbow_tower", _shot_crossbow_tower) and ok
	ok = _run("army_produce", _army_produce) and ok
	ok = _run("army_empty", _army_empty) and ok
	ok = _run("army_replace", _army_replace) and ok
	ok = _run("army_yard", _army_yard) and ok
	ok = _run("army_orc_hits", _army_orc_hits) and ok
	ok = _run("army_ranged", _army_ranged) and ok
	ok = _run("army_gate", _army_gate) and ok
	ok = _run("army_snap", _army_snap) and ok
	ok = _run("veteran_hits", _veteran_hits) and ok
	ok = _run("veteran_support", _veteran_support) and ok
	ok = _run("veteran_shots", _veteran_shots) and ok
	ok = _run("veteran_crew", _veteran_crew) and ok
	ok = _run("veteran_nights", _veteran_nights) and ok
	ok = _run("veteran_net", _veteran_net) and ok
	ok = _run("hero_gate", _hero_gate) and ok
	ok = _run("north_gate", _north_gate) and ok
	ok = _run("army_sortie", _army_sortie) and ok
	ok = _run("army_at_wall", _army_at_wall) and ok
	ok = _run("army_around", _army_around) and ok
	ok = _run("army_pick", _army_pick) and ok
	ok = _run("army_ranks", _army_ranks) and ok
	ok = _run("army_leaderless", _army_leaderless) and ok
	ok = _run("army_breach", _army_breach) and ok
	ok = _run("army_dawn", _army_dawn) and ok
	ok = _run("army_mend", _army_mend) and ok
	ok = _run("worker_mend", _worker_mend) and ok
	ok = _run("doctor_rules", _doctor_rules) and ok
	ok = _run("army_keep_stone", _army_keep_stone) and ok
	ok = _run("army_keep_in", _army_keep_in) and ok
	ok = _run("army_keep_door", _army_keep_door) and ok
	ok = _run("army_keep_home", _army_keep_home) and ok
	ok = _run("army_leader_home", _army_leader_home) and ok
	ok = _run("army_ring_troll", _army_ring_troll) and ok
	ok = _run("army_ring_goblin", _army_ring_goblin) and ok
	ok = _run("army_ring_still", _army_ring_still) and ok
	ok = _run("army_ring_yard", _army_ring_yard) and ok
	ok = _run("army_busy", _army_busy) and ok
	ok = _run("bow_order", _bow_order) and ok
	ok = _run("hud_battle", _hud_battle) and ok
	ok = _run("army_march_switch", _army_march_switch) and ok
	ok = _run("army_post_switch", _army_post_switch) and ok
	ok = _run("guardian_cover", _guardian_cover) and ok
	ok = _run("greatsword_arc", _greatsword_arc) and ok
	ok = _run("longbow_aim", _longbow_aim) and ok
	ok = _run("guard_sortie", _guard_sortie) and ok
	ok = _run("longbow_split", _longbow_split) and ok
	ok = _run("response_front", _response_front) and ok
	ok = _run("response_flank", _response_flank) and ok
	ok = _run("response_bow", _response_bow) and ok
	ok = _run("response_musket", _response_musket) and ok
	ok = _run("response_busy", _response_busy) and ok
	ok = _run("response_loss", _response_loss) and ok
	ok = _run("response_melee", _response_melee) and ok
	ok = _run("response_leader", _response_leader) and ok
	ok = _run("army_sword_near", _army_sword_near) and ok
	ok = _run("field_same", _field_same) and ok
	ok = _run("field_fresh", _field_fresh) and ok
	ok = _run("field_pace", _field_pace) and ok
	ok = _run("army_slow", _army_slow) and ok
	ok = _run("depot_workers", _depot_workers) and ok
	ok = _run("depot_iron", _depot_iron) and ok
	ok = _run("depot_cart", _depot_cart) and ok
	ok = _run("depot_replace", _depot_replace) and ok
	ok = _run("worker_produce", _worker_produce) and ok
	ok = _run("worker_wood", _worker_wood) and ok
	ok = _run("worker_stone", _worker_stone) and ok
	ok = _run("worker_even", _worker_even) and ok
	ok = _run("worker_all", _worker_all) and ok
	ok = _run("worker_mode", _worker_mode) and ok
	ok = _run("worker_camp", _worker_camp) and ok
	ok = _run("worker_night", _worker_night) and ok
	ok = _run("worker_replace", _worker_replace) and ok
	ok = _run("worker_repair", _worker_repair) and ok
	ok = _run("worker_busy", _worker_busy) and ok
	ok = _run("worker_day", _worker_day) and ok
	ok = _run("worker_rock", _worker_rock) and ok
	ok = _run("worker_dawn", _worker_dawn) and ok
	ok = _run("worker_near", _worker_near) and ok
	ok = _run("worker_haul_cell", _worker_haul_cell) and ok
	ok = _run("worker_claim_fit", _worker_claim_fit) and ok
	ok = _run("worker_cut_fresh", _worker_cut_fresh) and ok
	ok = _run("worker_one_dial", _worker_one_dial) and ok
	ok = _run("hut_buy", _hut_buy) and ok
	ok = _run("hut_cap", _hut_cap) and ok
	ok = _run("hut_wall", _hut_wall) and ok
	ok = _run("hut_both", _hut_both) and ok
	ok = _run("hut_spread", _hut_spread) and ok
	ok = _run("hut_fix", _hut_fix) and ok
	ok = _run("hut_day6", _hut_day6) and ok
	ok = _run("hut_wide", _hut_wide) and ok
	ok = _run("hut_stay", _hut_stay) and ok
	ok = _run("forester", _forester) and ok
	ok = _run("knife_buy", _knife_buy) and ok
	ok = _run("forge_menu", _forge_menu) and ok
	ok = _run("knife_hit", _knife_hit) and ok
	ok = _run("knife_seek", _knife_seek) and ok
	ok = _run("knife_hp", _knife_hp) and ok
	ok = _run("knife_night", _knife_night) and ok
	ok = _run("workshop_orders", _workshop_orders) and ok
	ok = _run("workshop_repairs", _workshop_repairs) and ok
	ok = _run("workshop_gates", _workshop_gates) and ok
	ok = _run("workshop_artillery", _workshop_artillery) and ok
	ok = _run("castle_paths", _castle_paths) and ok
	ok = _run("castle_path_preview", _castle_path_preview) and ok
	ok = _run("castle_fortifications", _castle_fortifications) and ok
	ok = _run("castle_veterans", _castle_veterans) and ok
	ok = _run("castle_recruits", _castle_recruits) and ok
	ok = _run("forge_arms_buy", _forge_arms_buy) and ok
	ok = _run("forge_arms_dmg", _forge_arms_dmg) and ok
	ok = _run("forge_arms_keep", _forge_arms_keep) and ok
	ok = _run("crystal_drop", _crystal_drop) and ok
	ok = _run("crystal_hero", _crystal_hero) and ok
	ok = _run("crystal_stay", _crystal_stay) and ok
	ok = _run("crystal_haul", _crystal_haul) and ok
	ok = _run("crystal_far", _crystal_far) and ok
	ok = _run("crystal_night", _crystal_night) and ok
	ok = _run("crystal_pair", _crystal_pair) and ok
	ok = _run("crystal_net", _crystal_net) and ok
	ok = _run("crystal_bag", _crystal_bag) and ok
	ok = _run("bag_remainder", _bag_remainder) and ok
	ok = _run("hero_deposit_fx", _hero_deposit_fx) and ok
	ok = _run("crystal_waves", _crystal_waves) and ok
	ok = _run("bow_produce", _bow_produce) and ok
	ok = _run("bow_wall", _bow_wall) and ok
	ok = _run("bow_arc", _bow_arc) and ok
	ok = _run("bow_miss", _bow_miss) and ok
	ok = _run("bow_friend", _bow_friend) and ok
	ok = _run("bow_pad", _bow_pad) and ok
	ok = _run("bow_kite", _bow_kite) and ok
	ok = _run("bow_north", _bow_north) and ok
	ok = _run("bow_snap", _bow_snap) and ok
	ok = _run("musket_iron", _musket_iron) and ok
	ok = _run("musket_line", _musket_line) and ok
	ok = _run("musket_back", _musket_back) and ok
	ok = _run("musket_day", _musket_day) and ok
	ok = _run("quarry_place", _quarry_place) and ok
	ok = _run("quarry_build", _quarry_build) and ok
	ok = _run("quarry_foes", _quarry_foes) and ok
	ok = _run("quarry_mine", _quarry_mine) and ok
	ok = _run("quarry_nearer", _quarry_nearer) and ok
	ok = _run("quarry_unbuilt", _quarry_unbuilt) and ok
	ok = _run("quarry_beast", _quarry_beast) and ok
	ok = _run("quarry_hero", _quarry_hero) and ok
	ok = _run("quarry_hint", _quarry_hint) and ok
	ok = _run("mine_place", _mine_place) and ok
	ok = _run("mine_build", _mine_build) and ok
	ok = _run("mine_foes", _mine_foes) and ok
	ok = _run("mine_modes", _mine_modes) and ok
	ok = _run("mine_dig", _mine_dig) and ok
	ok = _run("mine_cut", _mine_cut) and ok
	ok = _run("mine_hero", _mine_hero) and ok
	ok = _run("train_ring", _train_ring) and ok
	ok = _run("sword_upgrade", _sword_upgrade) and ok
	ok = _run("squad_train", _squad_train) and ok
	ok = _run("squad_pads", _squad_pads) and ok
	ok = _run("squad_dirs", _squad_dirs) and ok
	ok = _run("band_night10", _band_night10) and ok
	ok = _run("band_contact", _band_contact) and ok
	ok = _run("band_gate", _band_gate) and ok
	ok = _run("squad_same", _squad_same) and ok
	ok = _run("squad_back", _squad_back) and ok
	ok = _run("squad_refill", _squad_refill) and ok
	ok = _run("archer_split", _archer_split) and ok
	ok = _run("bow_upgrade", _bow_upgrade) and ok
	ok = _run("squad_snap", _squad_snap) and ok
	ok = _run("tower_choice", _tower_choice) and ok
	ok = _run("crew_assign", _crew_assign) and ok
	ok = _run("crew_recall", _crew_recall) and ok
	ok = _run("crew_bolt", _crew_bolt) and ok
	ok = _run("crew_boulder", _crew_boulder) and ok
	ok = _run("crew_stone_shift", _crew_stone_shift) and ok
	ok = _run("crew_stone_stuck", _crew_stone_stuck) and ok
	ok = _run("crew_slow", _crew_slow) and ok
	ok = _run("crew_day", _crew_day) and ok
	ok = _run("crew_return", _crew_return) and ok
	ok = _run("crew_swap", _crew_swap) and ok
	ok = _run("crew_death", _crew_death) and ok
	ok = _run("crew_queue", _crew_queue) and ok
	ok = _run("crew_replace", _crew_replace) and ok
	ok = _run("crew_net", _crew_net) and ok
	ok = _run("watch_sites", _watch_sites) and ok
	ok = _run("watch_assign", _watch_assign) and ok
	ok = _run("watch_shot", _watch_shot) and ok
	ok = _run("watch_recall", _watch_recall) and ok
	ok = _run("watch_replace", _watch_replace) and ok
	ok = _run("watch_bow", _watch_bow) and ok
	ok = _run("scout_report", _scout_report) and ok
	ok = _run("fly_hero_bolt", _fly_hero_bolt) and ok
	ok = _run("fly_crew_bolt", _fly_crew_bolt) and ok
	ok = _run("fly_archers", _fly_archers) and ok
	ok = _run("fly_crossbow", _fly_crossbow) and ok
	ok = _run("fly_catapult", _fly_catapult) and ok
	ok = _run("fly_sword", _fly_sword) and ok
	ok = _run("sight_sources", _sight_sources) and ok
	ok = _run("sight_bolt", _sight_bolt) and ok
	ok = _run("sight_stone", _sight_stone) and ok
	ok = _run("sight_archers", _sight_archers) and ok
	ok = _run("sight_hero", _sight_hero) and ok
	ok = _run("yard_pass", _yard_pass) and ok
	ok = _run("lead_archers_move", _lead_archers_move) and ok
	ok = _run("lead_ice", _lead_ice) and ok
	ok = _run("lead_archers_still", _lead_archers_still) and ok
	ok = _run("lead_bolt_move", _lead_bolt_move) and ok
	ok = _run("lead_wall", _lead_wall) and ok
	ok = _run("sword_flyer", _sword_flyer) and ok
	ok = _run("dragon_hp", _dragon_hp) and ok
	ok = _run("dragon_breath", _dragon_breath) and ok
	ok = _run("flyer_wall", _flyer_wall) and ok
	ok = _run("dragon_perch", _dragon_perch) and ok
	ok = _run("lead_night3", _lead_night3) and ok
	ok = _run("mage_produce", _mage_produce) and ok
	ok = _run("mage_gate", _mage_gate) and ok
	ok = _run("mage_spells", _mage_spells) and ok
	ok = _run("mage_spire", _mage_spire) and ok
	ok = _run("cyclops_lob", _cyclops_lob) and ok
	ok = _run("cyclops_club", _cyclops_club) and ok
	ok = _run("cyclops_goblin", _cyclops_goblin) and ok
	ok = _run("flight_skin", _flight_skin) and ok
	ok = _run("griffin_rules", _griffin_rules) and ok
	ok = _run("griffin_soft", _griffin_soft) and ok
	ok = _run("griffin_nest", _griffin_nest) and ok
	ok = _run("wall2_posts", _wall2_posts) and ok
	ok = _run("wall_walk", _wall_walk) and ok
	ok = _run("wall_bite", _wall_bite) and ok
	ok = _run("wall_melee", _wall_melee) and ok
	ok = _run("archer_day", _archer_day) and ok
	ok = _run("archer_night", _archer_night) and ok
	ok = _run("wall2_pitch", _wall2_pitch) and ok
	ok = _run("pitch_edge", _pitch_edge) and ok
	ok = _run("pitch_side", _pitch_side) and ok
	ok = _run("gate_crater_route", _gate_crater_route) and ok
	ok = _run("crater_block", _crater_block) and ok
	ok = _run("crater_fill", _crater_fill) and ok
	ok = _run("crater_overlap", _crater_overlap) and ok
	ok = _run("crater_walk", _crater_walk) and ok
	ok = _run("crater_detour", _crater_detour) and ok
	ok = _run("crater_only_path", _crater_only_path) and ok
	ok = _run("crater_refill", _crater_refill) and ok
	ok = _run("necro_nights", _necro_nights) and ok
	ok = _run("corpse_lie", _corpse_lie) and ok
	ok = _run("necro_raise", _necro_raise) and ok
	ok = _run("necro_hp", _necro_hp) and ok
	ok = _run("vampire_altitude", _vampire_altitude) and ok
	ok = _run("vampire_bite", _vampire_bite) and ok
	ok = _run("lich_cloud", _lich_cloud) and ok
	ok = _run("cloud_view", _cloud_view) and ok
	ok = _run("ice_breath", _ice_breath) and ok
	ok = _run("faction_bases", _faction_bases) and ok
	ok = _run("farm_land", _farm_land) and ok
	ok = _run("farm_pass", _farm_pass) and ok
	ok = _run("farm_food", _farm_food) and ok
	ok = _run("berry_pick", _berry_pick) and ok
	ok = _run("berry_sites", _berry_sites) and ok
	ok = _run("farm_day_night", _farm_day_night) and ok
	ok = _run("food_recruits", _food_recruits) and ok
	ok = _run("field_meal", _field_meal) and ok
	ok = _run("farm_fire", _farm_fire) and ok
	ok = _run("depot_start", _depot_start) and ok
	ok = _run("depot_sites", _depot_sites) and ok
	ok = _run("depot_path", _depot_path) and ok
	ok = _run("depot_net", _depot_net) and ok
	ok = _run("depot_restore", _depot_restore) and ok
	ok = _run("depot_map", _depot_map) and ok
	ok = _run("map_wide", _map_wide) and ok
	ok = _run("cliff_far", _cliff_far) and ok
	ok = _run("haul_wood", _haul_wood) and ok
	ok = _run("haul_camps", _haul_camps) and ok
	ok = _run("haul_stand", _haul_stand) and ok
	ok = _run("camp_slots", _camp_slots) and ok
	ok = _run("camp_builds", _camp_builds) and ok
	ok = _run("camp_wave", _camp_wave) and ok
	ok = _run("camp_sabotage", _camp_sabotage) and ok
	ok = _run("camp_industry", _camp_industry) and ok
	ok = _run("camp_specialties", _camp_specialties) and ok
	ok = _run("camp_supplies", _camp_supplies) and ok
	ok = _run("camp_reserve", _camp_reserve) and ok
	ok = _run("camp_notes", _camp_notes) and ok
	ok = _run("camp_raid", _camp_raid) and ok
	ok = _run("camp_alarm", _camp_alarm) and ok
	ok = _run("camp_attacks", _camp_attacks) and ok
	ok = _run("camp_defense", _camp_defense) and ok
	ok = _run("camp_reinforce", _camp_reinforce) and ok
	ok = _run("camp_rebuild", _camp_rebuild) and ok
	ok = _run("camp_growth", _camp_growth) and ok
	ok = _run("camp_tempo", _camp_tempo) and ok
	ok = _run("camp_watch_supply", _camp_watch_supply) and ok
	ok = _run("camp_watch_duel", _camp_watch_duel) and ok
	ok = _run("camp_watch_rebuild", _camp_watch_rebuild) and ok
	ok = _run("camp_watch_view", _camp_watch_view) and ok
	ok = _run("map_belt", _map_belt) and ok
	ok = _run("thin_map", _thin_map) and ok
	ok = _run("tree_room", _tree_room) and ok
	ok = _run("gather_room", _gather_room) and ok
	ok = _run("tree_trips", _tree_trips) and ok
	ok = _run("thin_chop", _thin_chop) and ok
	ok = _run("thin_worker", _thin_worker) and ok
	ok = _run("map_mills", _map_mills) and ok
	ok = _run("node_block_local", _node_block_local) and ok
	ok = _run("map_homesteads", _map_homesteads) and ok
	ok = _run("house_dismantle", _house_dismantle) and ok
	ok = _run("world_life_scatter", _world_life_scatter) and ok
	ok = _run("world_life_water", _world_life_water) and ok
	ok = _run("world_life_house", _world_life_house) and ok
	ok = _run("world_life_mix", _world_life_mix) and ok
	ok = _run("forest_species", _forest_species) and ok
	ok = _run("forest_fall", _forest_fall) and ok
	ok = _run("belt_heights", _belt_heights) and ok
	ok = _run("torch_rounds", _torch_rounds) and ok
	ok = _run("torch_access", _torch_access) and ok
	ok = _run("torch_support", _torch_support) and ok
	ok = _run("castle_torches", _castle_torches) and ok
	ok = _run("snap_parts", _snap_parts) and ok
	ok = _run("hero_chill_net", _hero_chill_net) and ok
	ok = _run("wave_spread", _wave_spread) and ok
	ok = _run("big_gap", _big_gap) and ok
	ok = _run("wave_pace", _wave_pace) and ok
	ok = _run("wave_pace_index", _wave_pace_index) and ok
	ok = _run("wave_pace_radius", _wave_pace_radius) and ok
	ok = _run("bell_once", _bell_once) and ok
	ok = _run("horn_vote", _horn_vote) and ok
	ok = _run("wave_tail", _wave_tail) and ok
	ok = _run("revive_near", _revive_near) and ok
	ok = _run("revive_solo", _revive_solo) and ok
	ok = _run("revive_far", _revive_far) and ok
	ok = _run("zombie_tower", _zombie_tower) and ok
	ok = _run("relic_landmark", _relic_landmark) and ok
	ok = _run("version_gate", _version_gate) and ok
	ok = _run("version_newer", _version_newer) and ok
	ok = _run("release_notes", _release_notes) and ok
	ok = _run("release_patch", _release_patch) and ok
	ok = _run("roster_caps", _roster_caps) and ok
	ok = _run("army_reserved", _army_reserved) and ok
	ok = _run("army_extra_bow", _army_extra_bow) and ok
	ok = _run("army_pool", _army_pool) and ok
	ok = _run("army_extra", _army_extra) and ok
	ok = _run("army_rebuild", _army_rebuild) and ok
	ok = _run("army_recruit_cost", _army_recruit_cost) and ok
	ok = _run("specialty_choices", _specialty_choices) and ok
	ok = _run("specialty_recruits", _specialty_recruits) and ok
	ok = _run("army_quota_net", _army_quota_net) and ok
	ok = _run("army_quota_timer", _army_quota_timer) and ok
	ok = _run("army_quota_wait", _army_quota_wait) and ok
	ok = _run("army_quota_timer_net", _army_quota_timer_net) and ok
	ok = _run("army_quota_post", _army_quota_post) and ok
	ok = _run("army_roster_access", _army_roster_access) and ok
	ok = _run("hero_work", _hero_work) and ok
	ok = _run("hero_look", _hero_look) and ok
	ok = _run("hero_reconnect_cd", _hero_reconnect_cd) and ok
	ok = _run("ring_moat", _ring_moat) and ok
	ok = _run("ring_paths", _ring_paths) and ok
	ok = _run("repair_paths", _repair_paths) and ok
	ok = _run("ring_visible", _ring_visible) and ok
	ok = _run("ring_dry", _ring_dry) and ok
	ok = _run("music_pool", _music_pool) and ok
	ok = _run("amb_bed", _amb_bed) and ok
	ok = _run("dmg_float", _dmg_float) and ok
	return ok


func _initialize() -> void:
	# Имя приходит из окружения, список вызовов ниже не переписывается на каждый запуск.
	# Пустая переменная — весь прогон, в том же порядке.
	# OSADA_PART режет его: prelude — начало партии, rules — проверки правил,
	# clocks — только часы долгого тика. OSADA_SHARD=0/5 оставляет своему процессу каждый пятый.
	var picked := OS.get_environment("OSADA_CHECKS").strip_edges()
	if picked != "":
		_run_picked(picked)
		return
	if not _read_part():
		quit(1)
		return
	if _part != "":
		var shard := OS.get_environment("OSADA_SHARD").strip_edges()
		if shard == "":
			print("часть %s" % _part)
		else:
			print("часть %s, кусок %s" % [_part, shard])
	var ok := true
	if _part == "" or _part == "prelude":
		ok = _opening() and ok
	if _part != "prelude":
		ok = _suite() and ok
	if _part == "rules" or _part == "clocks":
		print("кусок: слотов %d, сделано %d" % [_seq, _ran])
	if _part == "clocks" and _ran != 2:
		ok = _pass("clocks", false) and ok
	_say_fails()
	print("SIM %s" % ("ok" if ok else "FAIL"))
	quit(0 if ok else 1)


func _of_kind(st: GameState, kind: String) -> GameState.Struct:
	for s: GameState.Struct in st.structs:
		if s.kind == kind:
			return s
	return null


func _near(got: float, want: float) -> bool:
	return absf(got - want) <= 0.05


## Время до подъёма сразу после гибели. Без тика: на тике таймер уже уменьшается.
func _death_respawn(sim: Sim, h: GameState.Hero) -> float:
	h.alive = true
	h.dodge_left = 0.0
	h.hp = Defs.HERO_HP
	sim._damage_hero(h, Defs.HERO_HP)
	return h.respawn


## Сколько здоровья вернётся в замке за одно и то же число тиков.
## Старт далеко от потолка: иначе лечение упрётся в максимум и множитель сожмётся.
func _castle_heal(sim: Sim, h: GameState.Hero) -> float:
	h.alive = true
	h.mount = -1
	h.moving = false
	h.swing = -1.0
	h.repair_until = 0.0
	h.pos = Defs.HERO_SPAWN
	h.hp = 40.0
	var before := h.hp
	for i in 30:
		sim.tick(Defs.TICK)
	return h.hp - before


## Сравниваем с той же картой без последнего посева, чтобы смена пород
## обычного леса не требовала обновлять контрольные суммы в проверке.
class _MapWithoutThin extends WorldMap:
	func _build_thin_trees() -> void:
		pass


func _thin_map() -> bool:
	var ok := true
	for seed in [7, 11]:
		var map := WorldMap.new(seed)
		var thin: Array[Vector3] = []
		var trees: Array[Vector3] = []
		var models := {}
		var inner := 0
		var margin := Defs.FARM_HALF + Vector2.ONE * (Defs.CELL + Defs.GATHER_REACH)
		for n: Dictionary in map.nodes:
			var p: Vector3 = n.pos
			if n.kind != "tree_thin":
				if not thin.is_empty():
					return false
				if n.kind == "tree":
					trees.append(p)
				continue
			thin.append(p)
			models[n.model] = true
			if maxf(absf(p.x), absf(p.z)) <= WorldMap.BELT_FROM:
				inner += 1
			if n.left != 3 or map.cells[WorldMap.cell_of(p.x, p.z)] != WorldMap.OPEN:
				return false
			if WorldMap.road_mask(p.x, p.z) > 0.0 or WorldMap.trail_mask(p.x, p.z) > 0.0 or _near_base_lane(p, WorldMap.BELT_LANE):
				return false
			for farm: Vector2 in Defs.FARM_CENTERS:
				if absf(p.x - farm.x) < margin.x and absf(p.z - farm.y) < margin.y:
					return false
		var before := _MapWithoutThin.new(seed)
		if before.nodes != map.nodes.slice(0, map.nodes.size() - thin.size()) or before._rng.state != map._rng.state:
			return false
		if before.decor != map.decor or before.structs != map.structs:
			return false
		for p in thin:
			var grouped := false
			for q in thin:
				if p != q and _xy(p, q) <= 5.0:
					grouped = true
					break
			var near := false
			for q in trees:
				if _xy(p, q) <= 9.0:
					near = true
					break
			if not grouped or not near:
				return false
		print("  пролесок, зерно %d: ближний %d, дальний %d" % [seed, inner, thin.size() - inner])
		ok = ok and inner > 0 and thin.size() > inner and models.size() == 2 and models.has("tree_thin_a") and models.has("tree_thin_b")
	return ok


## В мешке героя остаётся меньше порции, затем ровно пять мест.
func _tree_room() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var n := _work_face(st, h, "tree")
	if n == null:
		return false
	for room in [4, 5]:
		h.carry.stone = st.carry_cap() - room
		h.attack_cd = 0.0
		sim.events.clear()
		var target := st.gather_target(h, Vector3.LEFT)
		sim.command(h.id, ["atk", Vector3.LEFT])
		sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
		print("  мест %d, древесины %d, осталось ударов %d" % [room, h.carry.wood, n.left])
		if room == 4:
			if n.left != 5 or h.carry.wood != 0 or not target.has("room_hint"):
				return false
			if ["say", h.id, target.room_hint] not in sim.events:
				return false
		elif n.left != 4 or h.carry.wood != 5 or target.has("room_hint"):
			return false
	return true


## На один удар тратится одна доля запаса, даже когда в мешок входит лишь часть добычи.
func _gather_room() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var view: Script = Hud
	var ok := true
	for kind: String in ["stone", "izba"]:
		var n := _work_face(st, h, kind)
		if n == null:
			return false
		n.left = 3
		for room in 4:
			h.carry.iron = st.carry_cap() - room
			h.carry.wood = 0
			h.carry.stone = 0
			h.attack_cd = 0.0
			sim.events.clear()
			var got := st.gather_target(h, Vector3.LEFT)
			var hint := String(view.call("_gather_text", got)) if view.has_method("_gather_text") else ""
			var wood := mini(room, 2) if kind == "izba" else 0
			var stone := room - wood
			var first := wood if kind == "izba" else stone
			var second := stone if kind == "izba" else 0
			var left := n.left - (1 if room > 0 else 0)
			sim.command(h.id, ["atk", Vector3.LEFT])
			sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
			print("  %s, мест %d, прогноз %d+%d, в мешок дерево %d, камень %d, осталось ударов %d" % [
					kind, room, got.get("gain", -1), got.get("gain2", 0), h.carry.wood, h.carry.stone, n.left])
			if got.get("node") != n or got.has("room_hint") != (room == 0) or got.get("left_after") != left \
					or got.get("gain") != first or got.get("gain2", 0) != second:
				ok = false
			if h.carry.wood != wood or h.carry.stone != stone or h.carried() != st.carry_cap() or n.left != left:
				ok = false
			if room == 0:
				if "Мешок полон" not in hint or "+" in hint:
					ok = false
				if _fx_has(sim, "chop"):
					ok = false
			else:
				if kind == "izba":
					if "дерево +%d" % wood not in hint or ("камень" in hint) != (stone > 0) or (stone > 0 and "камень +1" not in hint):
						ok = false
				elif "+%d за удар" % stone not in hint:
					ok = false
				if ("последний удар" if left == 0 else "останется ударов %d" % left) not in hint:
					ok = false
				var chop := ["fx", "chop", n.pos, n.id, first]
				if second > 0:
					chop.append(second)
				if chop not in sim.events or ["node", n.id, left] not in sim.events:
					ok = false
		if st.gather_target(h, Vector3.LEFT).get("node") == n:
			return false
	return ok


func _tree_trips() -> bool:
	var pack := _worker_world()
	var sim: Sim = pack.sim
	sim.fill_hut()
	var u: GameState.Soldier = _worker_list(sim.st)[0]
	var n := _work_face(sim.st, pack.hero, "tree")
	if n == null:
		return false
	var start := int(sim.st.stock.wood)
	var trips := []
	for i in 5:
		u.node_id = n.id
		u.cd = 0.0
		sim._worker_chop(u, n, Defs.TICK)
		if u.job == "haul":
			trips.append(u.carry_n)
			sim._worker_deposit(u)
	print("  рейсы %s, на склад поступило %d" % [trips, sim.st.stock.wood - start])
	return trips == [10, 10, 5] and n.left == 0 and sim.st.stock.wood == start + 25


func _thin_chop() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var n := _work_face(st, h, "tree_thin")
	if n == null:
		return false
	var mirror := GameState.new(WorldMap.new(7))
	if mirror.map.nodes != st.map.nodes:
		return false
	var c := WorldMap.cell_of(n.pos.x, n.pos.z)
	if not st.hero_fits(n.pos.x, n.pos.z) or not sim._friend_open_cell(c) or not sim._enemy_can_enter(c, false) or not sim._enemy_can_enter(c, true):
		return false
	for hit in 3:
		var gain := 2 if hit == 2 else 0
		if st.gather_target(h, Vector3.LEFT).get("gain", -1) != gain:
			return false
		sim.events.clear()
		h.attack_cd = 0.0
		sim.command(h.id, ["atk", Vector3.LEFT])
		if h.act != "work":
			return false
		sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
		for ev: Array in sim.events:
			if ev[0] == "node":
				mirror.apply(ev)
		for part: Array in st.pack_dynamic():
			mirror.unpack_dynamic(part, h.id)
		if n.left != 2 - hit or mirror.nodes[n.id].left != n.left or mirror.node_blocks(c) or sim._nodes_dirty:
			return false
		if h.carry.wood != gain or mirror.heroes[h.id].carry.wood != gain or ["fx", "chop", n.pos, n.id, gain] not in sim.events:
			return false
		if hit == 1:
			var late := GameState.new(WorldMap.new(7))
			late.unpack_full(st.pack_full())
			if late.nodes[n.id].left != 1 or late.node_blocks(c) or late.gather_target(h, Vector3.LEFT).get("gain") != 2:
				return false
	print("  пролесок, герой и клиент: остаток %d, древесины %d" % [n.left, h.carry.wood])
	return st.node_in_reach(h, Vector3.LEFT) != n


func _thin_worker() -> bool:
	if not Defs.NODES.has("tree_thin"):
		return false
	var pack := _worker_world()
	var st: GameState = pack.st
	var sim: Sim = pack.sim
	sim.fill_hut()
	var u: GameState.Soldier = _worker_list(st)[0]
	u.pos = Vector3(1, 0, 51)
	# Расстановка склада не меняет приоритет взрослого дерева у того же места разгрузки.
	var shed := Depots.make(st.structs.size(), u.pos + Vector3.RIGHT * 6.0)
	st.structs.append(shed)
	u.hidden = false
	for n in st.nodes:
		n.left = 0
	var thin := st.nodes[0]
	thin.kind = "tree_thin"
	thin.left = 3
	thin.pos = u.pos + Vector3.BACK * 2.0
	var adult := st.nodes[1]
	adult.kind = "tree"
	adult.left = 5
	adult.pos = u.pos + Vector3.BACK * 10.0
	var sap := st.nodes[2]
	sap.kind = "sapling"
	sap.left = 1
	sap.pos = u.pos
	st._index_nodes()
	sim._open_gen = -1
	sim._worker_claim(u)
	if u.node_id != adult.id:
		return false
	adult.pos += Vector3.BACK * 30.0
	st._index_nodes()
	sim._open_gen = -1
	st.time += Defs.TICK
	sim._worker_claim(u)
	if u.node_id != thin.id:
		return false
	for hit in 3:
		u.cd = 0.0
		sim._worker_do_node(u, Defs.TICK)
		if thin.left != 2 - hit or u.carry_n != (2 if hit == 2 else 0):
			return false
	print("  пролесок, работяга: %s %d, саженец цел" % [u.carry_res, u.carry_n])
	return u.job == "haul" and u.carry_res == "wood" and sap.left == 1 and adult.left == 5


## Встать к востоку от залежи, если удар на запад попадает именно в неё, а не в соседнюю.
func _work_face(st: GameState, h: GameState.Hero, kind: String) -> GameState.ResNode:
	for n: GameState.ResNode in st.nodes:
		if n.kind != kind or n.left <= 0:
			continue
		h.pos = n.pos + Vector3(1.5, 0, 0)
		h.alive = true
		h.mount = -1
		h.attack_cd = 0.0
		h.swing = -1.0
		var got: Dictionary = st.gather_target(h, Vector3(-1, 0, 0))
		if got.get("what") == "node" and got.get("node") == n:
			return n
	return null


## Удар по дереву и камню играет работу, по врагу без залежи — меч. Добыча приходит.
## На старом коде оба удара ставят attack, поэтому проверка падает.
func _hero_work() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tree := _work_face(st, h, "tree")
	if tree == null:
		print("  работа: дерево не в дуге")
		return false
	var tree_left := tree.left
	var wood0 := int(h.carry["wood"])
	sim.command(h.id, ["atk", Vector3(-1, 0, 0)])
	var tree_act := h.act
	for _i in 8:
		sim.tick(Defs.TICK)
	var tree_got := tree.left < tree_left or int(h.carry["wood"]) > wood0
	var stone := _work_face(st, h, "stone")
	if stone == null:
		print("  работа: камень не в дуге")
		return false
	var stone_left := stone.left
	var stone0 := int(h.carry["stone"])
	sim.command(h.id, ["atk", Vector3(-1, 0, 0)])
	var stone_act := h.act
	for _i in 8:
		sim.tick(Defs.TICK)
	var stone_got := stone.left < stone_left or int(h.carry["stone"]) > stone0
	for n: GameState.ResNode in st.nodes:
		n.left = 0
	h.attack_cd = 0.0
	h.swing = -1.0
	h.alive = true
	h.mount = -1
	h.pos = Defs.HERO_SPAWN
	var foe := sim.spawn_enemy("orc", h.pos + Vector3(1.6, 0, 0))
	var dir := foe.pos - h.pos
	var clear: Dictionary = st.gather_target(h, dir)
	if not clear.is_empty():
		print("  работа: рядом с врагом осталась залежь")
		return false
	sim.command(h.id, ["atk", dir])
	var foe_act := h.act
	print("  работа: дерево %s добыча %s, камень %s добыча %s, враг %s" % [
		tree_act, "есть" if tree_got else "нет",
		stone_act, "есть" if stone_got else "нет", foe_act])
	return tree_act == "work" and tree_got and stone_act == "work" and stone_got and foe_act == "attack"


## Урон одного удара мечом по орку рядом. Орк не умирает с удара — снятое здоровье
## равно урону, а не остатку. Стоит вплотную, поэтому не отходит и не успевает ударить сам.
func _sword_damage(sim: Sim, h: GameState.Hero) -> float:
	h.alive = true
	h.mount = -1
	h.moving = false
	h.attack_cd = 0.0
	h.dodge_left = 0.0
	h.swing = -1.0
	h.hp = Defs.HERO_HP
	h.pos = Defs.HERO_SPAWN
	var e := sim.spawn_enemy("orc", h.pos + Vector3(1.6, 0, 0))
	var before := e.hp
	sim.command(h.id, ["atk", e.pos - h.pos])
	for i in 8:
		sim.tick(Defs.TICK)
	var dealt := before - e.hp
	if e.hp <= 0.0:
		dealt = -1.0
	e.alive = false
	return dealt


## Ночь без героя и с неуязвимым камнем души. Враг «залип», если 25 секунд не сдвинулся,
## ни разу не ударил и при этом стоит не в толпе у самого камня.
func _night_flow(day: int) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7 + day)
	st.day = day
	st.phase_left = 0.1
	var mark := {}
	var total := 0
	for tick in 30 * 210:
		sim.tick(Defs.TICK)
		sim.events.clear()
		st.sanctuary.hp = st.sanctuary.max_hp
		for e: GameState.Enemy in st.enemies.values():
			if e.camp >= 0 or not e.alive:
				continue
			if not mark.has(e.id):
				mark[e.id] = [e.pos, e.act_seq, st.time]
				total += 1
			var m: Array = mark[e.id]
			if e.act_seq != int(m[1]) or Vector2(e.pos.x - m[0].x, e.pos.z - m[0].z).length() > 1.0:
				mark[e.id] = [e.pos, e.act_seq, st.time]
	var stuck := 0
	for e: GameState.Enemy in st.enemies.values():
		if e.camp >= 0 or not e.alive or st.time - float(mark[e.id][2]) < 25.0:
			continue
		if Vector2(e.pos.x - st.sanctuary.pos.x, e.pos.z - st.sanctuary.pos.z).length() < 10.0:
			continue
		stuck += 1
		if stuck <= 4:
			var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
			print("    залип %s в (%.1f, %.1f): клетка %d, цена пути %d" % [e.kind, e.pos.x, e.pos.z, st.map.cells[cell], sim._field[cell]])
	print("  ночь %d: врагов %d, залипло %d" % [day, total, stuck])
	return stuck == 0


## Девятая ночь ещё не победа: рассвет и следующий день. Победа — только после последней.
## Волна ночей 10–20 набирается из существующих видов и тратит не меньше 85% бюджета.
func _late_nights() -> bool:
	var early := _night_end(9)
	var before := _night_end(Defs.NIGHTS - 1)
	var last := _night_end(Defs.NIGHTS)
	var ok := early == "day" and before == "day" and last == "victory"
	print("  конец партии: ночь 9 → %s, ночь %d → %s, ночь %d → %s" % [early, Defs.NIGHTS - 1, before, Defs.NIGHTS, last])
	if Defs.NIGHT_PLAN.size() != Defs.NIGHTS:
		print("  таблица ночей: записей %d, ночей %d" % [Defs.NIGHT_PLAN.size(), Defs.NIGHTS])
		ok = false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var seeds: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
	for day in range(10, Defs.NIGHTS + 1):
		var plan: Dictionary = Defs.NIGHT_PLAN[day - 1]
		var mix: Dictionary = plan["mix"]
		var budget := float(plan["budget"])
		for kind in mix:
			if not Defs.ENEMIES.has(String(kind)):
				ok = false
		var worst := 1.0
		var got := 0
		var spent7 := 0.0
		var kinds := {}
		for seed in seeds:
			sim.rng.seed = seed * 31 + 5
			st.day = day
			st.over = ""
			sim._start_night()
			sim.events.clear()
			var n := sim._queue.size()
			var spent := budget - sim.wave_rest
			var ratio := 1.0
			if budget > 0.0:
				ratio = spent / budget
			if n <= 0 or ratio < 0.85:
				ok = false
			if ratio < worst:
				worst = ratio
			if seed != 7:
				continue
			got = n
			spent7 = spent
			for item in sim._queue:
				var rec: Dictionary = item
				var key := String(rec["kind"])
				kinds[key] = int(kinds.get(key, 0)) + 1
		var parts: Array[String] = []
		for kind in mix:
			var key := String(kind)
			var count := int(kinds.get(key, 0))
			if count <= 0 or not Defs.ENEMIES.has(key):
				continue
			var info: Dictionary = Defs.ENEMIES[key]
			parts.append("%s %d" % [String(info["name"]).to_lower(), count])
		var faction: String = String(Defs.FACTION_NAME[String(plan["faction"])])
		var cap := ""
		if got >= 110:
			cap = ", потолок 110"
		var share := 0.0
		if budget > 0.0:
			share = spent7 / budget * 100.0
		print("  ночь %d (%s, бюджет %.0f, направления %d): набрано %d, потрачено %.0f%% (худшее %.0f%%)%s — %s" % [day, faction, budget, int(plan["dirs"]), got, share, worst * 100.0, cap, ", ".join(parts)])
	return ok


## Пустая волна на перемотанной ночи: рассвет, если ночь не последняя, победа — если последняя.
func _night_end(day: int) -> String:
	var st := GameState.new(WorldMap.new(1))
	var sim := Sim.new(st, 1)
	st.phase = "night"
	st.day = day
	st.night_time = Defs.NIGHT_MIN
	sim.tick(Defs.TICK)
	if st.over == "victory":
		return "victory"
	if st.over == "" and st.phase == "day" and st.day == day + 1:
		return "day"
	return "%s/%s/%d" % [st.over, st.phase, st.day]


## Предел ночи: враг, которого не убили за NIGHT_MAX, отступает к воротам, а ночь
## всё равно сменяется днём. Добежавший до ворот возвращается в очередь следующей ночи.
func _night_limit() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.phase = "night"
	st.day = 1
	st.phase_left = 0.0
	st.night_time = 0.0
	# Снаружи стен, иначе отступление упирается в целые ворота: из двора выхода нет.
	var e := sim.spawn_enemy("zombie", st.sanctuary.pos + Vector3(30, 0, 30))
	var dawn_at := -1.0
	var gone_at := -1.0
	var flagged := false
	var returned := false
	for tick in 30 * 720:
		sim.tick(Defs.TICK)
		sim.events.clear()
		for s in st.structs:
			s.hp = s.max_hp
		if st.enemies.has(e.id):
			e.hp = 1.0e9
			e.max_hp = 1.0e9
		elif gone_at < 0.0:
			gone_at = st.time
		if st.phase == "day" and dawn_at < 0.0:
			dawn_at = st.time
			flagged = e.retreat
		if st.phase == "night" and st.day >= 2 and not returned:
			for item in sim._queue:
				if String(item["kind"]) == "zombie":
					returned = true
					break
	var ok := dawn_at >= 0.0 and dawn_at <= Defs.NIGHT_MAX + 2.0 and flagged and gone_at >= 0.0 and returned
	print("  предел ночи: рассвет на %.0f с (отступление %s), ушёл с поля на %.0f с, вернулся в волну %s" % [dawn_at, flagged, gone_at, returned])
	return ok


## Ночь 5 с «крепкой обороной»: всё дошедшее до замка гибнет, включая поднятое.
## Кто не дошёл — обязан идти: стрелок без ломающих не плюётся в стену вечно,
## некромант без строя не стоит в темноте. На старом коде ночь висла до предела.
func _wave_end() -> bool:
	var ok := true
	for seed in [7, 11, 1]:
		var st := GameState.new(WorldMap.new(seed))
		var sim := Sim.new(st, seed)
		st.day = 5
		st.phase_left = 0.1
		var dawn_at := -1.0
		for tick in 30 * 250:
			sim.tick(Defs.TICK)
			sim.events.clear()
			if st.phase == "night" and st.night_time > 40.0:
				for e: GameState.Enemy in st.enemies.values():
					if e.alive and e.camp < 0:
						var gap: float = Vector2(e.pos.x - st.sanctuary.pos.x, e.pos.z - st.sanctuary.pos.z).length()
						if gap < 55.0:
							sim._damage_enemy(e, 1.0e9, "sword")
			# День наступил: у первичного дня st.day ещё 5, после рассвета — 6.
			if st.phase != "night" and st.day > 5:
				dawn_at = st.night_time
				break
		if dawn_at < 0.0:
			print("  конец волны: зерно %d — ночь не кончилась за 250 с (осталось %d)" % [seed, st.wave_left])
			ok = false
		else:
			print("  конец волны: зерно %d — рассвет на %.0f с ночи" % [seed, dawn_at])
	return ok


## Ночи осаждающих и ночь всех сил: в каждом направлении волны есть факелоносец.
## Карта одна — набор волны от карты не зависит, зерно крутит только генератор партии.
func _torch_columns() -> bool:
	var map := WorldMap.new(7)
	var st := GameState.new(map)
	var sim := Sim.new(st, 1)
	var seeds: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
	var nights: Array[int] = [3, 5, 8, 10, 13, 15, 18, 20]
	var lanes := 0
	var dark := 0
	var torches := 0
	for day in nights:
		for seed in seeds:
			sim.rng.seed = seed * 31 + 5
			st.day = day
			st.phase = "day"
			sim._start_night()
			var count := {}
			for d in st.wave_dirs:
				count[int(d)] = 0
				lanes += 1
			for item in sim._queue:
				var rec: Dictionary = item
				if String(rec["kind"]) != "torchbearer":
					continue
				torches += 1
				var pos: Vector3 = rec["pos"]
				var best := -1
				var best_d := 1.0e9
				for d in st.wave_dirs:
					var spawn: Vector3 = Defs.SPAWNS[int(d)]
					var dist := Vector2(pos.x - spawn.x, pos.z - spawn.z).length()
					if dist < best_d:
						best_d = dist
						best = int(d)
				if count.has(best):
					count[best] = int(count[best]) + 1
			for d in count:
				if int(count[d]) < 1:
					dark += 1
	print("  факел по направлениям: ночи %d, зёрна %d, колонн %d, без факела %d, факелов %d" % [nights.size(), seeds.size(), lanes, dark, torches])
	return dark == 0


## В ночах некрополиса гарантированные некроманты (sure в NIGHT_PLAN): 4 и 9 — два, 14 и 19 — три,
## в ночи всех сил — один. На всех зёрнах: случайный набор их числа менять не должен.
func _necro_raisers() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 1)
	var want := {4: 2, 9: 2, 14: 3, 19: 3, 5: 1, 10: 1, 15: 1, 20: 1}
	var seeds: Array[int] = [1, 2, 3, 4, 5]
	var bad: Array = []
	for day_v in want:
		var day := int(day_v)
		for seed in seeds:
			sim.rng.seed = seed * 31 + 5
			st.day = day
			st.over = ""
			sim._start_night()
			var got := 0
			for item in sim._queue:
				var rec: Dictionary = item
				if String(rec["kind"]) == "necromancer":
					got += 1
			sim.events.clear()
			if got != int(want[day]):
				bad.append("ночь %d зерно %d: %d" % [day, seed, got])
	var tail := ""
	if not bad.is_empty():
		tail = " — " + "; ".join(bad)
	print("  некроманты по ночам: наборов %d, не сошлось %d%s" % [want.size() * seeds.size(), bad.size(), tail])
	return bad.is_empty()


## Паук полез на наружную стену, по ту сторону встал герой — паук переключается на него.
## Сойдя с клетки стены, должен опуститься на землю, а не остаться на высоте верха.
func _spider_off_wall() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var wall: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s.kind == "wall" and absf(s.pos.x) < 4.0 and s.pos.z < -Defs.WALL + 1.0:
			wall = s
			break
	if wall == null:
		print("  паук со стены: наружная стена не найдена")
		return false
	var center := WorldMap.cell_center(wall.cells[0])
	var outward := Vector3.ZERO
	if absf(center.x) > absf(center.z):
		outward = Vector3(signf(center.x), 0, 0)
	else:
		outward = Vector3(0, 0, signf(center.z))
	var e := sim.spawn_enemy("spider", center + outward * 2.0)
	var lifted := 0.0
	for _i in 90:
		sim.tick(Defs.TICK)
		sim.events.clear()
		if e.lift > 2.0:
			lifted = e.lift
			break
	if lifted <= 2.0:
		print("  паук со стены: не полез, высота %.2f, у (%.1f, %.1f)" % [e.lift, e.pos.x, e.pos.z])
		return false
	# Две клетки внутрь: удар кончается уже не на стене, но герой ещё в пределах агро.
	h.pos = center - outward * 4.0
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	h.mount = -1
	h.alive = true
	for _i in 90:
		h.hp = Defs.HERO_HP
		h.alive = true
		sim.tick(Defs.TICK)
		sim.events.clear()
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var here: GameState.Struct = st.struct_at(cell)
	var on_wall := here != null and here.blocks and here.alive() and Sim.WALLISH.has(here.kind)
	print("  паук со стены: высота %.2f (лез на %.2f), на стене %s, у (%.1f, %.1f)" % [e.lift, lifted, on_wall, e.pos.x, e.pos.z])
	return not on_wall and e.lift < 0.2


## Паук перелезает стену к замку. Ни на одном тике он не стоит на живой стене
## ниже её верха на 0.5 м и в итоге оказывается по другую сторону.
func _spider_crests(tier: int) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var wall: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s.kind == "wall" and absf(s.pos.x) < 4.0 and s.pos.z < -Defs.WALL + 1.0:
			wall = s
			break
	if wall == null:
		print("  перелез ярус %d: наружная стена не найдена" % tier)
		return false
	if tier == 2:
		for s: GameState.Struct in st.structs:
			if s.kind != "wall":
				continue
			s.hp += Defs.WALL2_HP - s.max_hp
			s.max_hp = Defs.WALL2_HP
			s.tier = 2
	var center := WorldMap.cell_center(wall.cells[0])
	var outward := Vector3.ZERO
	if absf(center.x) > absf(center.z):
		outward = Vector3(signf(center.x), 0, 0)
	else:
		outward = Vector3(0, 0, signf(center.z))
	var e := sim.spawn_enemy("spider", center + outward * 2.0)
	var low := 0
	var min_lift := 99.0
	var min_top := 0.0
	var crossed := false
	for _i in 240:
		sim.tick(Defs.TICK)
		sim.events.clear()
		var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
		var here: GameState.Struct = st.struct_at(cell)
		var on := here != null and here.blocks and here.alive() and Sim.WALLISH.has(here.kind)
		if on:
			var top := sim._wall_top(here)
			if e.lift < min_lift:
				min_lift = e.lift
				min_top = top
			if e.lift < top - 0.5:
				low += 1
		var depth := Vector2(e.pos.x - center.x, e.pos.z - center.z).dot(Vector2(outward.x, outward.z))
		if depth < -1.0 and not on:
			crossed = true
			break
	if min_lift > 90.0:
		min_lift = -1.0
	print("  перелез ярус %d: мин. высота %.2f при верхе %.2f, ниже верха-0.5 на %d тиках, по ту сторону %s" % [tier, min_lift, min_top, low, crossed])
	return crossed and low == 0 and min_lift >= 0.0


## Один болт и один удар меча не слабее здоровья: нетопырь с них гибнет.
func _bat_one_hit() -> bool:
	var info: Dictionary = Defs.ENEMIES["bat"]
	var hp := float(info["hp"])
	print("  нетопырь: здоровье %.0f, болт %.0f, меч %.0f" % [hp, Defs.BOLT_DMG, Defs.SWORD_DMG])
	return hp <= Defs.BOLT_DMG and hp <= Defs.SWORD_DMG


## Стая из шести у героя, который стоит у орудия. Здоровье героя убывает, но за короткое
## окно он жив. Когда все уже достают его, ближайшие двое не ближе метра.
func _bat_swarm() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s.kind == "gatetower" and s.weapon != "":
			tower = s
			break
	if tower == null:
		print("  стая у орудия: надвратная башня не найдена")
		print("  стая не сливается: мин. расстояние %.2f м" % -1.0)
		return false
	h.pos = Vector3(tower.pos.x, 0.0, tower.pos.z - 5.0)
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	sim.command(h.id, ["use"])
	for _i in 2:
		sim.tick(Defs.TICK)
		sim.events.clear()
	if h.mount != tower.id:
		print("  стая у орудия: герой не встал, здоровье %.0f из %.0f" % [h.hp, Defs.HERO_HP])
		print("  стая не сливается: мин. расстояние %.2f м" % -1.0)
		return false
	var info: Dictionary = Defs.ENEMIES["bat"]
	# Та же добавка, что у удара летуна по герою: все шестеро уже достают.
	var band := float(info["reach"]) + Defs.HERO_RADIUS + 1.2
	var from := Vector3(tower.pos.x, 0.0, tower.pos.z + 16.0)
	var bats: Array[GameState.Enemy] = []
	for _i in 6:
		bats.append(sim.spawn_enemy("bat", from))
	var settle := 0
	var ticks := 0
	var min_d := -1.0
	while ticks < 30 * 6 and h.alive:
		sim.tick(Defs.TICK)
		sim.events.clear()
		ticks += 1
		var close := true
		for e: GameState.Enemy in bats:
			if not e.alive or Vector2(e.pos.x - h.pos.x, e.pos.z - h.pos.z).length() > band:
				close = false
				break
		if close:
			settle += 1
		else:
			settle = 0
		if settle >= 45 and h.hp < Defs.HERO_HP:
			min_d = _bat_sep(bats)
			break
	print("  стая у орудия: герой %.0f из %.0f за %.1f с" % [h.hp, Defs.HERO_HP, float(ticks) * Defs.TICK])
	print("  стая не сливается: мин. расстояние %.2f м" % min_d)
	return h.alive and h.hp < Defs.HERO_HP and min_d >= 1.0


## Три виверны из одной точки. На подходе центры дальше 4 м и не ближе зазора из Defs.
## Пока летят прямо в камень, зазор нулевой — проверка падает. У камня удар остаётся.
func _wyvern_gap() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var goal := st.sanctuary.pos
	var from := Vector3(goal.x, 0.0, goal.z + 64.0)
	var pack: Array[GameState.Enemy] = []
	for _i in 3:
		pack.append(sim.spawn_enemy("wyvern", from))
	var info: Dictionary = Defs.ENEMIES["wyvern"]
	var strike := float(info["reach"]) + 1.5
	var need := Defs.WYVERN_GAP
	# Окно подхода: уже ушли от точки рождения и ещё не вошли в полосу, где ряд гаснет.
	var near_lim := strike + need + 6.0
	var far_lim := 56.0
	var hp0 := st.sanctuary.hp
	var worst := 1000.0
	var seen := 0
	var ticks := 0
	var limit := int(round(18.0 / Defs.TICK))
	while ticks < limit:
		sim.tick(Defs.TICK)
		sim.events.clear()
		ticks += 1
		var near := 1000.0
		var far := 0.0
		var alive := 0
		for e: GameState.Enemy in pack:
			if not e.alive:
				continue
			alive += 1
			var d := Vector2(e.pos.x - goal.x, e.pos.z - goal.z).length()
			if d < near:
				near = d
			if d > far:
				far = d
		if alive < 3:
			break
		if near > near_lim and far < far_lim:
			var sep := _wyvern_sep(pack)
			if sep < worst:
				worst = sep
			seen += 1
		if near <= strike:
			break
	var hit := st.sanctuary.hp < hp0
	if not hit:
		var left := int(round(16.0 / Defs.TICK))
		for _j in left:
			sim.tick(Defs.TICK)
			sim.events.clear()
			if st.sanctuary.hp < hp0:
				hit = true
				break
	var shown := worst if seen > 0 else -1.0
	var hit_word := "да" if hit else "нет"
	print("  виверны на подходе: мин. зазор %.2f м (порог %.2f, дальше 4), удар %s, тиков в окне %d" % [shown, need, hit_word, seen])
	return seen >= 20 and worst > 4.0 and worst + 0.25 >= need and need > 4.0 and hit


func _wyvern_sep(pack: Array[GameState.Enemy]) -> float:
	var best := 1000.0
	for i in pack.size():
		for j in range(i + 1, pack.size()):
			var a: GameState.Enemy = pack[i]
			var b: GameState.Enemy = pack[j]
			var dist := Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length()
			if dist < best:
				best = dist
	return best


## Живое дерево и валун — преграда: герой по кругу, враг по клетке, после рубки клетка свободна.
## Орк, у которого валун стоит на прямой к камню души, обходит клетку валуна и оказывается за ним.
func _resource_blocks() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tree := _block_tree(st, sim)
	var at := int(st.hero_fits(tree.pos.x, tree.pos.z))
	var aside := int(st.hero_fits(tree.pos.x + 1.5, tree.pos.z))
	var probe := GameState.Hero.new()
	probe.pos = tree.pos + Vector3(1.2, 0, 0)
	var reach := int(st.node_in_reach(probe, Vector3(-1, 0, 0)) == tree)
	var cell := WorldMap.cell_of(tree.pos.x, tree.pos.z)
	var can := int(sim._enemy_can_enter(cell, false))
	var can_climb := int(sim._enemy_can_enter(cell, true))
	var field_before := sim._field[cell]
	# Так же снимает дерево катапульта: одно событие node с остатком 0.
	sim._emit(["node", tree.id, 0])
	var after := int(st.hero_fits(tree.pos.x, tree.pos.z))
	var can_after := int(sim._enemy_can_enter(cell, false))
	for _i in 40:
		sim.tick(Defs.TICK)
		sim.events.clear()
	var field_after := sim._field[cell]
	print("  герой и дерево: центр %d, в 1.5 м %d, достаёт %d, после рубки %d" % [at, aside, reach, after])
	print("  враг и дерево: проход %d, лазает %d, поле %d, после проход %d, поле %d" % [can, can_climb, field_before, can_after, field_after])
	var around := _orc_around_rock(sim)
	var hero_ok := at == 0 and aside == 1 and reach == 1 and after == 1
	var enemy_ok := can == 0 and can_climb == 0 and can_after == 1 and field_before >= Sim.INF and field_after < Sim.INF
	return hero_ok and enemy_ok and around


## Клетка рядом с валуном: круг до её центра не достаёт, но работяга, вставший в центр,
## уже задевает валун плечом. Такая клетка закрыта для обхода своих — иначе работяга
## вечно упирался в камень, который «тут всю дорогу лежал». Северная клетка открыта.
func _rock_edge() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var node: GameState.ResNode = null
	for n in st.nodes:
		if n.kind == "stone" and node == null:
			node = n
		n.left = 0
	st._rebuild_node_block()
	var g := Defs.GRID
	var c1 := -1
	for cz in range(2, g - 2):
		for cx in range(2, g - 2):
			var ok := true
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if not st.hero_can_enter((cz + dz) * g + (cx + dx)):
						ok = false
			if ok:
				c1 = cz * g + cx
				break
		if c1 >= 0:
			break
	if c1 < 0 or node == null:
		print("  край валуна: клетка или залежь не нашлись")
		return false
	var p := WorldMap.cell_center(c1)
	node.pos = Vector3(p.x + 1.2, 0.0, p.z)
	node.scale = 1.0
	node.left = 10
	st._index_nodes()
	sim._pass_gen += 1
	# до центра 1.2 м: круг валуна (1.0) не достаёт, а плечо работяги (0.45) — уже в круге
	var closed := not sim._friend_open_cell(c1)
	var far_open := sim._friend_open_cell(c1 - g)
	print("  край валуна: клетка у валуна закрыта %s, северная открыта %s" % [closed, far_open])
	return closed and far_open


## Работяга в партии идёт через `_move_worker`. Когда тик уже занят тяжёлым полем
## (`_heavy`), обход не строится — travel прёт в цель напролом, упирается в валун и
## стоит. Боковой шаг в travel должен обойти; рубка — через assign того же хода.
func _worker_rock() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, валун: нет хижины")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	hut.mode = 2
	var man: GameState.Soldier = null
	for u in _worker_list(st):
		if man == null:
			man = u
		else:
			u.alive = false
	if man == null:
		return _worker_fail("  работяги, валун: нет работяги")
	for n in st.nodes:
		n.left = 0
	st._rebuild_node_block()
	var door: Vector3 = sim._hut_door(hut)
	# Снаружи стен, валун между стартом и дверью — реальный haul в `_move_worker`.
	var start := Vector3(door.x, 0.0, Defs.WALL + 28.0)
	start.y = st.ground(start.x, start.z)
	for _k in 40:
		if not st.inside_walls(start) and st.hero_fits(start.x, start.z):
			break
		start.z += 2.0
		start.y = st.ground(start.x, start.z)
	var mid_z := Defs.WALL + 12.0
	var mid_cell := WorldMap.cell_of(door.x, mid_z)
	var mid_ctr := WorldMap.cell_center(mid_cell)
	var rock: GameState.ResNode = st.nodes[0]
	rock.kind = "stone"
	rock.scale = 1.0
	rock.left = 10
	# Смещение как у края клетки: прямая к двери пересекает круг.
	rock.pos = Vector3(mid_ctr.x + 1.2, 0.0, mid_ctr.z)
	st._index_nodes()
	sim._pass_gen += 1
	if st.inside_walls(start) or not st.hero_fits(start.x, start.z):
		return _worker_fail("  работяги, валун: старт в преграде")
	if sim._clear_line(start, door):
		return _worker_fail("  работяги, валун: прямая к двери свободна, валун не на пути")
	man.hidden = false
	man.pos = start
	man.job = "haul"
	man.carry_n = 3
	man.carry_res = "stone"
	man.node_id = -1
	man.aim_pos = Vector3.ZERO
	sim._wpath.erase(man.id)
	var lim := st.node_radius(rock) + Defs.HERO_RADIUS
	var near_stuck := 0.0
	var bypass_t := 0.0
	var reached := false
	for i in int(round(45.0 / Defs.TICK)):
		var was: Vector3 = man.pos
		# Как после пересчёта поля врагов: путь работяги в этом тике не строится.
		sim._heavy = true
		sim._move_worker(man, Defs.TICK)
		st.time += Defs.TICK
		if man.carry_n > 0 and man.job != "haul":
			man.job = "haul"
		var moved := Vector2(man.pos.x - was.x, man.pos.z - was.z).length()
		var dd := Vector2(man.pos.x - door.x, man.pos.z - door.z).length()
		var dr := Vector2(man.pos.x - rock.pos.x, man.pos.z - rock.pos.z).length()
		if man.carry_n <= 0 or dd < 1.8:
			reached = true
			bypass_t = float(i) * Defs.TICK
			break
		if moved < 0.0005 and dr < lim + 2.0 and dd > 2.0:
			near_stuck += Defs.TICK
		else:
			near_stuck = 0.0
		if near_stuck > 2.0:
			return _worker_fail("  работяги, валун: обход залип у камня за %.1f с, dr=%.2f dd=%.2f" % [float(i) * Defs.TICK, dr, dd])
	if not reached:
		return _worker_fail("  работяги, валун: обход не дошёл за 45 с, dd=%.2f job=%s" % [
			Vector2(man.pos.x - door.x, man.pos.z - door.z).length(), man.job
		])
	# Второй случай: свободный работяга берёт валун через assign и бьёт.
	for n in st.nodes:
		if n != rock:
			n.left = 0
	rock.left = 10
	rock.kind = "stone"
	st._index_nodes()
	sim._pass_gen += 1
	man.pos = start
	man.job = ""
	man.node_id = -1
	man.aim_pos = Vector3.ZERO
	man.carry_n = 0
	man.cd = 0.0
	man.working = false
	sim._wpath.erase(man.id)
	var left0 := rock.left
	var hit := false
	var chop_t := 0.0
	near_stuck = 0.0
	for i in int(round(30.0 / Defs.TICK)):
		var was2: Vector3 = man.pos
		sim._heavy = false
		sim._move_worker(man, Defs.TICK)
		st.time += Defs.TICK
		var moved2 := Vector2(man.pos.x - was2.x, man.pos.z - was2.z).length()
		var dr2 := Vector2(man.pos.x - rock.pos.x, man.pos.z - rock.pos.z).length()
		if rock.left < left0:
			hit = true
			chop_t = float(i) * Defs.TICK
			break
		if moved2 < 0.0005 and dr2 > Defs.GATHER_REACH and man.job == "go" and not man.working:
			near_stuck += Defs.TICK
		else:
			near_stuck = 0.0
		if near_stuck > 2.0:
			return _worker_fail("  работяги, валун: рубка залипла в %.1f м за %.1f с" % [dr2, float(i) * Defs.TICK])
	if not hit:
		return _worker_fail("  работяги, валун: удара не было, left=%d dr=%.2f job=%s" % [
			rock.left, Vector2(man.pos.x - rock.pos.x, man.pos.z - rock.pos.z).length(), man.job
		])
	print("  работяги, валун: обход %.1f с, удар %.1f с" % [bypass_t, chop_t])
	return true


## Постройку заказали на клетке, где стоял боец: строение стало преградой — боец
## выносится наружу, как герой. На старом коде он оставался в текстурах навсегда.
func _build_eject() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	var pad: GameState.Struct = null
	var hut: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if not s.built and s.max_hp > 0.0 and pad == null:
			pad = s
		if s.kind == "hut":
			hut = s
	if pad == null or hut == null:
		print("  вынос из постройки: недостроенной площадки или хижины нет")
		return false
	var u := sim._spawn_soldier(hut, "worker")
	var at := WorldMap.cell_center(pad.cells[0]) if not pad.cells.is_empty() else pad.pos
	u.pos = Vector3(at.x, st.ground(at.x, at.z), at.z)
	# Строение достроили: та же ветка, что в команде build, — преграда и вынос.
	pad.built = true
	pad.blocks = true
	pad.hp = pad.max_hp
	var inside := not st.hero_fits(u.pos.x, u.pos.z)
	sim._eject()
	var out := st.hero_fits(u.pos.x, u.pos.z)
	var moved := Vector2(u.pos.x - at.x, u.pos.z - at.z).length()
	print("  вынос из постройки: внутри до %s, помещается после %s, сдвиг %.1f м" % [inside, out, moved])
	return inside and out and moved > 0.1


func _pay_shortage() -> bool:
	var sim := _depot_world(false)
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	var at_store := h.pos
	var site := _of_kind(st, "barracks_musket")
	h.pos = site.pos
	_army_stock(st, 55, 20)
	var before := st.stock.duplicate()
	sim.events.clear()
	sim.command(h.id, ["use"])
	print("  казарма мушкетёров при 55/20/0: ", sim.events)
	var ok := not site.built and st.stock == before and sim.events.has(["say", h.id, "Не хватает: железо 12"])
	# Камня ровно по цене, дерево и железо уже частично собраны.
	st.time += 2.0
	_army_stock(st, 39, 15)
	st.stock.iron = 7
	before = st.stock.duplicate()
	sim.events.clear()
	sim.command(h.id, ["use"])
	print("  казарма мушкетёров при 39/15/7: ", sim.events)
	if site.built or st.stock != before or not sim.events.has(["say", h.id, "Не хватает: дерево 1, железо 5"]):
		return false
	# Склад и мини-склад сообщают причину ещё до вызова _pay.
	h.pos = at_store
	var up := st.storehouse_offer(h)
	if up.ok or up.reason != "Не хватает: дерево 1, камень 5, железо 3":
		return false
	st.stock.merge(up.cost, true)
	sim.command(h.id, up.cmd)
	_army_stock(st, 24, 10)
	var depot := st.depot_offer(h, _DEPOT_NEAR)
	print("  улучшение склада и постройка мини-склада: ", up.reason, " / ", depot.reason)
	return ok and not depot.ok and depot.reason == "Не хватает: дерево 1"


func _repair_bag() -> bool:
	var sim := _depot_world()
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	sim.command(h.id, ["depot", _DEPOT_NEAR])
	var depot := _of_kind(st, "depot")
	if depot == null:
		return false
	depot.depot_stone = 6
	var wall := _struct_near(st, "wall", Vector3(8, 0, Defs.WALL))
	wall.hp = wall.max_hp * 0.2
	var hp := wall.hp
	_army_stock(st, 3, 0)
	h.pos = wall.pos + Vector3(0, 0, 2)
	h.carry.wood = 25
	h.carry.stone = 4
	h.repair_acc = 1.0
	sim.events.clear()
	sim.command(h.id, ["repair"])
	sim._tick_heroes(Defs.TICK)
	print("  починка снаружи, камень в мешке и на мини-складе: ", sim.events)
	if not sim.events.has(["say", h.id, "Для починки не хватает: камень 1. Занеси добычу из мешка в замок"]):
		return false
	if wall.hp != hp or h.carry.stone != 4 or st.stock.stone != 0 or depot.depot_stone != 6:
		return false
	# У напарника только дерево. Наличие камня у первого героя подсказку ему не даёт.
	var other := sim.add_hero(2)
	other.pos = h.pos
	other.carry.wood = 10
	other.repair_acc = 1.0
	sim._repair(other, Defs.TICK)
	if not sim.events.has(["say", other.id, "Для починки не хватает: камень 1"]):
		return false
	# Изнутри та же стена доступна. Сначала сдаётся мешок, затем списывается один камень.
	h.pos = wall.pos - Vector3(0, 0, 2)
	sim._tick_heroes(Defs.TICK)
	print("  починка изнутри, склад ", st.stock, ", мини-склад ", depot.depot_stone)
	if wall.hp <= hp or h.carried() != 0 or st.stock.stone != 3 or st.stock.wood != 28 or depot.depot_stone != 6:
		return false
	# Руины мини-склада восстанавливаются за раз по E. Его собственный запас не годится для оплаты.
	st.time += 2.0
	depot.hp = 0.0
	depot.depot_wood = 7
	sim._struct_changed(depot)
	other.pos = depot.pos + Vector3(2, 0, 0)
	st.stock.wood = 0
	sim.events.clear()
	sim.command(other.id, ["use"])
	print("  восстановление мини-склада: ", sim.events)
	return not depot.alive() and depot.depot_wood == 7 and other.carry.wood == 10 \
		and sim.events.has(["say", other.id, "Не хватает: дерево 6. Занеси добычу из мешка в замок"])


## Дерево на открытой земле: и центр, и точка в полутора метрах проходимы по клетке,
## у соседней клетки есть путь к замку. Первое дерево файла не берём — его рубит другая проверка.
func _block_tree(st: GameState, sim: Sim) -> GameState.ResNode:
	var skip: GameState.ResNode = null
	for n in st.nodes:
		if n.kind == "tree":
			skip = n
			break
	for n in st.nodes:
		if n == skip or n.kind != "tree" or n.left <= 0:
			continue
		if not _pad_open(st, n.pos.x, n.pos.z) or not _pad_open(st, n.pos.x + 1.5, n.pos.z):
			continue
		var cell := WorldMap.cell_of(n.pos.x, n.pos.z)
		var g := Defs.GRID
		var cx := cell % g
		var cz := int(cell / g)
		var exit := false
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = cx + int(d.x)
			var nz: int = cz + int(d.y)
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var nb: int = nz * g + nx
			if st.hero_can_enter(nb) and not _node_stands(st, nb) and sim._field[nb] < Sim.INF:
				exit = true
				break
		if exit:
			return n
	return skip


func _pad_open(st: GameState, x: float, z: float) -> bool:
	var r := Defs.HERO_RADIUS
	for off in [Vector2(r, r), Vector2(-r, r), Vector2(r, -r), Vector2(-r, -r)]:
		if not st.hero_can_enter(WorldMap.cell_of(x + off.x, z + off.y)):
			return false
	return true


func _node_stands(st: GameState, cell: int) -> bool:
	for n in st.nodes:
		if n.left > 0 and WorldMap.cell_of(n.pos.x, n.pos.z) == cell:
			return true
	return false


## Орк и герой стоят по разные стороны валуна, в пределах агро. Пока клетка валуна
## проходима, орк идёт сквозь неё по прямой. Когда клетка закрыта — обходит и
## оказывается за валуном, ни разу в неё не вступив.
func _orc_around_rock(sim: Sim) -> bool:
	var st := sim.st
	var goal := st.sanctuary.pos
	var rock: GameState.ResNode = null
	var start := Vector3.ZERO
	var fore := Vector3.ZERO
	for n in st.nodes:
		if n.kind != "rock" or n.left <= 0:
			continue
		var away := Vector3(n.pos.x - goal.x, 0, n.pos.z - goal.z)
		var dist := away.length()
		if dist < 34.0 or dist > 72.0:
			continue
		away /= dist
		if maxf(absf(away.x), absf(away.z)) < 0.94:
			continue
		var back := n.pos + away * 3.2
		var front := n.pos - away * 3.2
		if WorldMap.cell_of(back.x, back.z) == WorldMap.cell_of(n.pos.x, n.pos.z):
			continue
		if WorldMap.cell_of(front.x, front.z) == WorldMap.cell_of(n.pos.x, n.pos.z):
			continue
		if not _ground_clear(st, back, front):
			continue
		if _near_camp(back) or _near_camp(front):
			continue
		if _node_stands(st, WorldMap.cell_of(back.x, back.z)) or _node_stands(st, WorldMap.cell_of(front.x, front.z)):
			continue
		rock = n
		start = back
		fore = front
		break
	if rock == null:
		print("  обход валуна: тиков %d, в клетке %d, за валуном %d" % [0, 1, 0])
		return false
	var h := sim.add_hero(1)
	h.mount = -1
	h.alive = true
	h.pos = Vector3(fore.x, st.ground(fore.x, fore.z), fore.z)
	var e := sim.spawn_enemy("orc", start)
	var moved := Vector2(e.pos.x - start.x, e.pos.z - start.z).length()
	var cell := WorldMap.cell_of(rock.pos.x, rock.pos.z)
	var axis := Vector3(goal.x - rock.pos.x, 0, goal.z - rock.pos.z).normalized()
	var entered := 0
	var passed := 0
	var ticks := 0
	if moved <= 2.0:
		for _i in 30 * 20:
			sim.tick(Defs.TICK)
			sim.events.clear()
			ticks += 1
			if not e.alive:
				break
			if WorldMap.cell_of(e.pos.x, e.pos.z) == cell:
				entered += 1
			var along := Vector3(e.pos.x - rock.pos.x, 0, e.pos.z - rock.pos.z).dot(axis)
			if along > 2.0 and entered == 0:
				passed = 1
				break
	print("  обход валуна: тиков %d, в клетке %d, за валуном %d" % [ticks, entered, passed])
	return moved <= 2.0 and entered == 0 and passed == 1


func _ground_clear(st: GameState, a: Vector3, b: Vector3) -> bool:
	for i in 9:
		var p := a.lerp(b, float(i) / 8.0)
		var cell := WorldMap.cell_of(p.x, p.z)
		var kind := st.map.cells[cell]
		if kind == WorldMap.WATER or kind == WorldMap.ROCK or not st.hero_can_enter(cell):
			return false
	return _pad_open(st, a.x, a.z) and _pad_open(st, b.x, b.z)


func _near_camp(p: Vector3) -> bool:
	for c in Defs.CAMPS:
		var at: Vector3 = c["at"]
		if Vector2(p.x - at.x, p.z - at.z).length() < 22.0:
			return true
	return false


func _bat_sep(bats: Array[GameState.Enemy]) -> float:
	var best := 1000.0
	for i in bats.size():
		for j in range(i + 1, bats.size()):
			var a: GameState.Enemy = bats[i]
			var b: GameState.Enemy = bats[j]
			var dist := Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length()
			if dist < best:
				best = dist
	return best


## Раненый в радиусе получает ровно heal.hp и не выше max_hp.
## Орк за радиусом и таран в радиусе не лечатся. Лечение растит act_seq.
func _shaman_heals() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var spec: Dictionary = Defs.ENEMIES["shaman"]["heal"]
	var amount: float = spec["hp"]
	var radius: float = spec["range"]
	var at := Vector3(0, 0, 50)
	var shaman := sim.spawn_enemy("shaman", at)
	var deep := sim.spawn_enemy("orc", at + Vector3(2, 0, 0))
	var shallow := sim.spawn_enemy("orc", at + Vector3(-2, 0, 0))
	var far := sim.spawn_enemy("orc", at + Vector3(radius + 5.0, 0, 0))
	var ram := sim.spawn_enemy("ram", at + Vector3(0, 0, 3))
	deep.hp = deep.max_hp - amount - 10.0
	var deep_before := deep.hp
	shallow.hp = shallow.max_hp - amount * 0.4
	var far_before := far.max_hp * 0.5
	far.hp = far_before
	var ram_before := ram.max_hp * 0.6
	ram.hp = ram_before
	var seq := shaman.act_seq
	for _i in 8:
		sim.tick(Defs.TICK)
		sim.events.clear()
	var gain := deep.hp - deep_before
	print("  шаман лечит: +%.0f при %.0f, потолок %.0f из %.0f, снаружи %.0f, таран %.0f, действий %d" % [gain, amount, shallow.hp, shallow.max_hp, far.hp, ram.hp, shaman.act_seq - seq])
	var capped := is_equal_approx(shallow.hp, shallow.max_hp)
	return is_equal_approx(gain, amount) and capped and is_equal_approx(far.hp, far_before) and is_equal_approx(ram.hp, ram_before) and shaman.act_seq > seq


## Шаман и три орка с южного входа. После двух секунд он ни разу не ближе к замку
## по полю путей, чем передний орк. До истечения lone он ещё и минимум на клетку позади:
## иначе проверка прошла бы и без «держаться сзади» — шаман просто медленнее орка.
func _shaman_behind() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 11)
	var spawn: Vector3 = Defs.SPAWNS[0]
	var shaman := sim.spawn_enemy("shaman", spawn)
	var orcs: Array[GameState.Enemy] = []
	for _i in 3:
		orcs.append(sim.spawn_enemy("orc", spawn))
	var ahead := 0
	var checked := 0
	var early_min := Sim.INF
	var early_n := 0
	var lone: float = Defs.ENEMIES["shaman"]["lone"]
	var ticks := 0
	while ticks < int(50.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		ticks += 1
		var best := Sim.INF
		var living := 0
		for o: GameState.Enemy in orcs:
			if not o.alive:
				continue
			living += 1
			best = mini(best, sim._field[WorldMap.cell_of(o.pos.x, o.pos.z)])
		if living == 0:
			break
		var t := float(ticks) * Defs.TICK
		if t < 2.0:
			continue
		checked += 1
		var gap := sim._field[WorldMap.cell_of(shaman.pos.x, shaman.pos.z)] - best
		if gap < 0:
			ahead += 1
		if t < lone:
			early_n += 1
			if gap < early_min:
				early_min = gap
	if early_n == 0:
		early_min = -1
	print("  шаман позади: обгонов %d из %d, отрыв до своего хода %d" % [ahead, checked, early_min])
	return ahead == 0 and checked > 0 and early_min >= 10


## Без союзников шаман доходит до ворот и бьёт их. Герой стоит в стороне:
## близко для обычной погони, далеко для удара посохом. Иначе старый код
## и так дойдёт до преграды, потому что неизвестная роль бьёт как ближний бой.
func _shaman_alone() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s.kind == "gate":
			gate = s
			break
	if gate == null:
		print("  шаман один: ворота не найдены, действий %d, прочность %.0f из %.0f" % [0, 0.0, 0.0])
		return false
	var h := sim.add_hero(1)
	var shaman := sim.spawn_enemy("shaman", gate.pos + Vector3(0, 0, 8))
	h.pos = Vector3(shaman.pos.x + 6.5, st.ground(shaman.pos.x + 6.5, shaman.pos.z), shaman.pos.z)
	var hp0 := gate.hp
	var seq0 := shaman.act_seq
	for _i in int(12.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if shaman.act_seq > seq0 and gate.hp < hp0:
			break
	print("  шаман один: действий %d, прочность %.0f из %.0f" % [shaman.act_seq - seq0, gate.hp, hp0])
	return shaman.act_seq > seq0 and gate.hp < hp0


## Солдат во дворе, маг снаружи. Прямая в стену упирается, сгусток — нет.
## Маг за это время во двор не заходит и ни одно строение не теряет прочность.
func _mage_over_wall() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var wall := _struct_near(st, "wall", Vector3(12, 0, Defs.WALL))
	if wall == null:
		print("  сгусток через стену: стена не найдена, урон 0, строения 0")
		return false
	var info: Dictionary = Defs.ENEMIES["dark_mage"]
	var spot := wall.pos + Vector3(0, 0, -8.0)
	spot.y = st.ground(spot.x, spot.z)
	var mage := _plant(sim, "dark_mage", wall.pos + Vector3(0, 0, 10.0))
	mage.cd = 0.0
	var man := GameState.Soldier.new()
	man.id = sim._next_id
	sim._next_id += 1
	man.kind = "swordsman"
	man.pos = spot
	man.hp = float(Defs.SOLDIERS["swordsman"]["hp"])
	man.max_hp = man.hp
	st.soldiers[man.id] = man
	var dist := _xy(mage.pos, man.pos)
	var reach := float(info["reach"]) + float(Defs.SOLDIERS["swordsman"]["r"])
	var blocked := sim._shot_line(mage.pos + Vector3(0, 1.4, 0), man.pos + Vector3(0, 1.0, 0), -1) <= 1.0
	var placed := st.inside_walls(man.pos) and not st.inside_walls(mage.pos) and dist > reach and dist <= float(info["range"]) and blocked
	var hp0 := man.hp
	var walls0 := 0.0
	for s: GameState.Struct in st.structs:
		walls0 += s.hp
	var saw := false
	var outside := true
	for _i in int(round(4.0 / Defs.TICK)):
		sim._tick_enemy(mage, Defs.TICK)
		sim._tick_shots(Defs.TICK)
		sim.events.clear()
		if st.inside_walls(mage.pos):
			outside = false
		for shot: GameState.Shot in st.shots.values():
			if shot.kind == "blob" and shot.arc > 0.0:
				saw = true
	var loss := hp0 - man.hp
	var walls1 := 0.0
	for s2: GameState.Struct in st.structs:
		walls1 += s2.hp
	print("  сгусток через стену: урон %.0f при %.0f, строения %.0f, снаружи %s, дуга %s, прямая закрыта %s" % [loss, float(info["dmg"]), walls0 - walls1, outside, saw, blocked])
	return placed and outside and saw and is_equal_approx(loss, float(info["dmg"])) and is_equal_approx(walls0, walls1)


## Маг быстрее рыцаря и выходит с ним с юга. После двух секунд он ни разу не ближе к замку,
## чем передний рыцарь, и к концу хода стоит рядом со строем, а не на точке появления.
## Герой затем встаёт вплотную. Рыцарей в эти секунды не крутим: иначе ударят они, не маг.
func _mage_behind() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 11)
	var spawn: Vector3 = Defs.SPAWNS[0]
	var mage := sim.spawn_enemy("dark_mage", spawn)
	var knights: Array[GameState.Enemy] = []
	for _i in 3:
		knights.append(sim.spawn_enemy("knight", spawn))
	var ahead := 0
	var checked := 0
	var early_min := Sim.INF
	var ticks := 0
	while ticks < int(round(24.0 / Defs.TICK)):
		sim.tick(Defs.TICK)
		sim.events.clear()
		ticks += 1
		var best := Sim.INF
		var living := 0
		for o: GameState.Enemy in knights:
			if not o.alive:
				continue
			living += 1
			best = mini(best, sim._field[WorldMap.cell_of(o.pos.x, o.pos.z)])
		if living == 0:
			break
		if float(ticks) * Defs.TICK < 2.0:
			continue
		checked += 1
		var gap := sim._field[WorldMap.cell_of(mage.pos.x, mage.pos.z)] - best
		if gap < 0:
			ahead += 1
		if gap < early_min:
			early_min = gap
	var front_pos := mage.pos
	var front_cost := Sim.INF
	var knights_left := 0
	for o2: GameState.Enemy in knights:
		if not o2.alive:
			continue
		knights_left += 1
		var cost := sim._field[WorldMap.cell_of(o2.pos.x, o2.pos.z)]
		if cost < front_cost:
			front_cost = cost
			front_pos = o2.pos
	var tail := _xy(mage.pos, front_pos)
	var h := sim.add_hero(1)
	var beside := Vector3(mage.pos.x + 1.15, 0.0, mage.pos.z)
	h.pos = Vector3(beside.x, st.ground(beside.x, beside.z), beside.z)
	h.hp = Defs.HERO_HP
	var hp0 := h.hp
	mage.cd = 0.0
	mage.attack_t = -1.0
	mage.hit_done = false
	mage.target_hero = -1
	mage.target_soldier = -1
	mage.target_struct = -1
	var aimed := 0
	if mage.alive:
		for _j in int(round(3.0 / Defs.TICK)):
			sim._tick_enemy(mage, Defs.TICK)
			sim._tick_shots(Defs.TICK)
			sim.events.clear()
			if mage.target_hero == h.id:
				aimed += 1
	var back := true
	if knights_left > 0 and mage.alive:
		var now := sim._field[WorldMap.cell_of(mage.pos.x, mage.pos.z)]
		back = now >= front_cost
	if early_min == Sim.INF:
		early_min = -1
	print("  маг позади: обгонов %d из %d, отрыв %d, до рыцаря %.1f м, герой %.0f, целей %d" % [ahead, checked, early_min, tail, h.hp, aimed])
	var held := ahead == 0 and checked > 0 and knights_left > 0 and tail <= 12.0
	var calm := mage.alive and h.hp == hp0 and aimed == 0 and back
	return held and calm


## Ворота уже пали. С клетки сразу за южной стеной врата цитадели чуть дальше выстрела.
## Маг стоит на линии лучника и стену не ломает: без схода в сторону лучник так и не стреляет.
func _mage_lane() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _of_kind(st, "gate")
	var door := _of_kind(st, "cdoor")
	if gate == null or door == null:
		print("  маг в проходе: ворот нет, отход 0, урон 0")
		return false
	gate.hp = 0.0
	var info: Dictionary = Defs.ENEMIES["fire_archer"]
	var limit := float(info["range"])
	var start := Vector3(-18.4, 0.0, 27.15)
	var mage := _plant(sim, "dark_mage", Vector3(-17.15, 0.0, 27.05))
	var archer := _plant(sim, "fire_archer", start)
	sim._mend_dry[mage.id] = 20.0
	mage.cd = 0.0
	archer.cd = 0.0
	var dist0 := _xy(archer.pos, door.pos)
	var door0 := door.hp
	var walls0 := 0.0
	for s: GameState.Struct in st.structs:
		if s.kind == "wall":
			walls0 += s.hp
	for _i in int(round(6.0 / Defs.TICK)):
		sim.tick(Defs.TICK)
		sim.events.clear()
		st.sanctuary.hp = st.sanctuary.max_hp
	var along := Vector3(door.pos.x - start.x, 0.0, door.pos.z - start.z)
	var rel := Vector3(mage.pos.x - start.x, 0.0, mage.pos.z - start.z)
	var off := 0.0
	var al := along.length()
	if al > 0.001:
		off = absf(rel.x * along.z - rel.z * along.x) / al
	var walls1 := 0.0
	for s2: GameState.Struct in st.structs:
		if s2.kind == "wall":
			walls1 += s2.hp
	var loss := door0 - door.hp
	print("  маг в проходе: отход %.2f м, до врат %.1f → %.1f, урон %.0f, стены %.0f" % [off, dist0, _xy(archer.pos, door.pos), loss, walls0 - walls1])
	return dist0 > limit and off >= 1.0 and loss > 0.0 and is_equal_approx(walls0, walls1)


## Поле огненных лучников строится ломтиками: ни один тик не длиннее обычного,
## и поле всё же достраивается целиком — лучник находит, куда идти.
func _wood_slow() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _of_kind(st, "gate")
	var e := sim.spawn_enemy("fire_archer", gate.pos + Vector3(0, 0, 60))
	e.cd = 0.0
	_tick_worst_us = 0
	var built := false
	for _i in int(round(20.0 / Defs.TICK)):
		_step_sim(sim)
		# Поле пересобирается по кругу: готовность ловим по самой публикации, а не по
		# тихому тику. Лучник перезапускает обход в тот же тик, что и публикация,
		# поэтому job == 0 на границе тика можно не увидеть вовсе — зависит от фазы,
		# а фаза плывёт от любого изменения преград на карте. Полный _wood_next
		# появляется только публикацией: его наличие и есть «поле построено».
		if sim._wood_next.size() == Defs.GRID * Defs.GRID:
			built = true
	var ms := float(_tick_worst_us) / 1000.0
	var found := false
	for c in sim._wood_next:
		if c >= 0:
			found = true
			break
	print("  поле лучников: долгий тик %.2f мс, построено %s" % [ms, "да" if built and found else "нет"])
	return built and found and ms <= 12.0


func _xy(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _silence(st: GameState, e: GameState.Enemy) -> void:
	e.alive = false
	e.attack_t = -1.0
	e.cd = 0.0
	st.shots.clear()


## Клетка у северной стены, с которой лучник достаёт её ударом, но сам стоит на проходе.
func _beside_wall(st: GameState, sim: Sim, wall: GameState.Struct) -> Vector3:
	for x in [0.0, 2.0, -2.0, 4.0, -4.0, 6.0, -6.0]:
		var ox: float = x
		var p := Vector3(wall.pos.x + ox, 0.0, wall.pos.z - 2.0)
		var cell := WorldMap.cell_of(p.x, p.z)
		if sim._enemy_can_enter(cell, false) and sim._field[cell] < Sim.INF:
			p.y = st.ground(p.x, p.z)
			return p
	return wall.pos + Vector3(0.0, 0.0, -2.0)


## Одна стрела и полное горение, без второго выстрела.
func _fire_burn() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _of_kind(st, "gate")
	var info: Dictionary = Defs.ENEMIES["fire_archer"]
	var burn: Dictionary = info["burn"]
	var dps: float = burn["dps"]
	var dur: float = burn["time"]
	var arrow: float = info["struct"]
	var expect := arrow + dps * dur
	var tol := dps * Defs.TICK
	var e := sim.spawn_enemy("fire_archer", gate.pos + Vector3(0, 0, 10))
	e.cd = 0.0
	var hp0 := gate.hp
	var hit := false
	for _i in int(8.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if gate.hp < hp0 - 1.0:
			hit = true
			_silence(st, e)
			break
	var guard := 0
	while gate.burn > 0.0 and guard < int((dur + 2.0) / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		guard += 1
	var loss := hp0 - gate.hp
	print("  поджог: урон %.2f при %.2f (стрела %.0f + горение %.0f за %.0f с), допуск %.3f, попал %s, осталось %.2f с" % [loss, expect, arrow, dps * dur, dur, tol, hit, gate.burn])
	return hit and gate.burn <= 0.0 and absf(loss - expect) <= tol


## Сколько прочности снимает горение за секунду после n попаданий. Лучников к этому моменту уже нет.
func _burn_after(n: int) -> Vector2:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _of_kind(st, "gate")
	var arrow: float = Defs.ENEMIES["fire_archer"]["struct"]
	var archers: Array[GameState.Enemy] = []
	for i in n:
		var e := sim.spawn_enemy("fire_archer", gate.pos + Vector3(-2.0 + float(i) * 4.0, 0, 10.0 + float(i) * 4.0))
		e.cd = 0.0
		archers.append(e)
	var hp0 := gate.hp
	var ready := false
	for _i in int(8.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if hp0 - gate.hp >= arrow * float(n) - 1.0:
			ready = true
			for e: GameState.Enemy in archers:
				_silence(st, e)
			break
	var left := gate.burn
	var before := gate.hp
	var ticks := int(1.0 / Defs.TICK)
	for _i in ticks:
		sim.tick(Defs.TICK)
		sim.events.clear()
	var rate := (before - gate.hp) / (float(ticks) * Defs.TICK)
	if not ready:
		rate = -1.0
	return Vector2(rate, left)


## Два попадания жгут не быстрее одного: срок обновляется, скорость — нет.
func _fire_nostack() -> bool:
	var burn: Dictionary = Defs.ENEMIES["fire_archer"]["burn"]
	var dps: float = burn["dps"]
	var dur: float = burn["time"]
	var one := _burn_after(1)
	var two := _burn_after(2)
	var tol := dps * 0.35
	print("  не складывается: за 1 с один %.2f, двое %.2f (при %.0f), срок после двух %.2f из %.0f" % [one.x, two.x, dps, two.y, dur])
	var rate_ok := absf(one.x - dps) <= tol and absf(two.x - dps) <= tol
	var time_ok := two.y <= dur + Defs.TICK and two.y > dur * 0.4
	return rate_ok and time_ok


## Рядом только каменная стена — по ней не стреляет и она не загорается.
func _fire_stone() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var wall: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s.kind == "wall" and absf(s.pos.x) < 2.0 and s.pos.z < -20.0:
			wall = s
			break
	if wall == null:
		print("  камень: стена не найдена")
		return false
	var e := sim.spawn_enemy("fire_archer", _beside_wall(st, sim, wall))
	e.pos = _beside_wall(st, sim, wall)
	e.cd = 0.0
	var hp0 := wall.hp
	for _i in int(3.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	print("  камень: прочность %.0f из %.0f, горение %.2f" % [wall.hp, hp0, wall.burn])
	return wall.hp == hp0 and wall.burn <= 0.0


## Починка героем гасит огонь сразу, не дожидаясь полной стены.
func _fire_douse() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _of_kind(st, "gate")
	var e := sim.spawn_enemy("fire_archer", gate.pos + Vector3(0, 0, 10))
	e.cd = 0.0
	var lit := false
	for _i in int(8.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if gate.burn > 0.0:
			lit = true
			_silence(st, e)
			break
	var was := gate.burn
	var h := sim.add_hero(1)
	h.pos = gate.pos + Vector3(0, 0, 3.2)
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	for _i in 6:
		sim.command(h.id, ["repair"])
		sim.tick(Defs.TICK)
		sim.events.clear()
	print("  починка гасит: было %.2f с, стало %.2f с" % [was, gate.burn])
	return lit and was > 0.0 and gate.burn <= 0.0


## Мост в радиусе не цель. Герой ближе 8 м и деревянных целей нет — стрела достаёт его, не подходя вплотную.
func _fire_bridge() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bridge := _of_kind(st, "bridge")
	var e := sim.spawn_enemy("fire_archer", bridge.pos)
	e.cd = 0.0
	var h := sim.add_hero(1)
	h.pos = e.pos + Vector3(6.0, 0, 0)
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	var hp0 := h.hp
	var far := false
	var gap := 0.0
	for _i in int(4.0 / Defs.TICK):
		var before := h.hp
		var dist := _xy(e.pos, h.pos)
		sim.tick(Defs.TICK)
		sim.events.clear()
		if h.hp < before and dist > 3.2:
			far = true
			gap = dist
			break
	print("  мост не цель: прочность %.0f из %.0f, горение %.2f, герой %.0f→%.0f, удар с %.1f м" % [bridge.hp, bridge.max_hp, bridge.burn, hp0, h.hp, gap])
	return far and bridge.hp == bridge.max_hp and bridge.burn <= 0.0


func _crew_counts(st: GameState) -> Dictionary:
	var knights := 0
	var bows := 0
	var inside := 0
	var outside := 0
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or (e.kind != "knight" and e.kind != "crossbowman"):
			continue
		if e.kind == "knight":
			knights += 1
		else:
			bows += 1
		if st.inside_walls(e.pos):
			inside += 1
		else:
			outside += 1
	return {"knight": knights, "bow": bows, "in": inside, "out": outside}


func _dist_cells(p: Vector3, cells: PackedInt32Array) -> float:
	var best := 1e9
	var h := Defs.CELL * 0.5
	for c in cells:
		var ctr := WorldMap.cell_center(int(c))
		var dx := maxf(absf(p.x - ctr.x) - h, 0.0)
		var dz := maxf(absf(p.z - ctr.z) - h, 0.0)
		var d := sqrt(dx * dx + dz * dz)
		if d < best:
			best = d
	return best


func _break_hp(st: GameState) -> float:
	var sum := 0.0
	for s: GameState.Struct in st.structs:
		if s.breakable():
			sum += s.hp
	return sum


## От южного входа до наружной стены. Встаёт вплотную к живой стене и не трогает прочность.
func _tower_docks() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tower := sim.spawn_enemy("siege_tower", Defs.SPAWNS[0])
	var hp0 := _break_hp(st)
	var r := float(Defs.ENEMIES["siege_tower"]["r"])
	var gap := 1e9
	var stable := 0.0
	var anchor := tower.pos
	var docked := false
	var slow_us := 0
	var slow_s := 0.0
	for _i in int(100.0 / Defs.TICK):
		var t0 := Time.get_ticks_usec()
		sim.tick(Defs.TICK)
		var spent := Time.get_ticks_usec() - t0
		if spent > slow_us:
			slow_us = spent
			slow_s = st.time
		sim.events.clear()
		if not tower.alive:
			break
		gap = 1e9
		for s: GameState.Struct in st.structs:
			if s.kind != "wall" or not s.alive():
				continue
			gap = minf(gap, _dist_cells(tower.pos, s.cells) - r)
		var step := Vector2(tower.pos.x - anchor.x, tower.pos.z - anchor.z).length()
		if step > 0.35:
			anchor = tower.pos
			stable = 0.0
		else:
			stable += Defs.TICK
		if gap <= 0.7 and stable >= 1.0 and not st.inside_walls(tower.pos):
			docked = true
			break
	var hp1 := _break_hp(st)
	print("  башня доехала: зазор %.2f м, держалась %.1f с, прочность %.0f из %.0f, жива %s" % [gap, stable, hp1, hp0, tower.alive])
	print("  башня, долгий тик: %.2f мс на %.2f с, поисков %d" % [float(slow_us) / 1000.0, slow_s, sim._tower_builds])
	return docked and tower.alive and absf(hp1 - hp0) < 0.1


## Основная колонна выходит по одному. Добавочные группы выходят вместе из своих ворот,
## не тратят бюджет колонны и не открывают направлений, которых не видел дозор.
func _wave_groups() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tower := _watch_build(st)
	if tower == null or not _bow_fill(sim, st):
		return false
	var scout: GameState.Soldier = _bow_archers(st)[0]
	tower.post = 1
	sim._bind_crew(tower, scout)
	_watch_put(sim, tower, scout)
	var solo := {}
	var ok := true
	for party: int in [1, 2]:
		sim.add_hero(party)
		for day in range(1, Defs.NIGHTS + 1):
			st.day = day
			st.phase = "day"
			sim.rng.seed = 7 * 31 + 5
			var report := sim.scout_report()
			sim._start_night()
			if st.wave_dirs != report["dirs"] or st.wave_faction != report["faction"]:
				return false
			if st.wave_total != sim._queue.size() or st.wave_total > 110:
				return false
			var by_time := {}
			var last := 0.0
			for item: Dictionary in sim._queue:
				var t := float(item["t"])
				if t < last:
					return false
				last = t
				var batch: Array = by_time.get_or_add(t, [])
				batch.append(item)
			var groups := 0
			var extra := 0
			var spent := sim.wave_rest
			for batch: Array in by_time.values():
				if batch.size() == 1:
					spent += float(Defs.ENEMIES[batch[0]["kind"]]["cost"])
					continue
				groups += 1
				extra += batch.size()
				for item: Dictionary in batch:
					var lane := int(item["lane"])
					var kind := String(item["kind"])
					if kind not in ["goblin", "wolf", "torchbearer", "skeleton"] or lane not in st.wave_dirs:
						return false
					if Defs.ENEMIES[kind]["faction"] != Defs.BASES[lane]["faction"] or _xy(item["pos"], sim._base_gate(lane)) > 12.0:
						return false
			if day not in [5, 6, 7]:
				if extra != 0:
					return false
				continue
			var budget := float(Defs.NIGHT_PLAN[day - 1]["budget"]) * (1.0 + Defs.PARTY_BUDGET * (party - 1))
			if party == 1:
				solo[day] = extra
			print("  ночь %d, игроков %d: групп %d, прибавка %d, всего %d, бюджет %.1f/%.1f" % [day, party, groups, extra, st.wave_total, spent, budget])
			if groups < 2 or not is_equal_approx(spent, budget) or (party == 2 and extra >= int(solo[day])):
				ok = false
	return ok


## Первыми на следующую ночь выходят успевшие вернуться за ворота.
## Проверяем и переполненную очередь, где возврат ограничен общим потолком.
func _flank_return() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.day = 8
	for i in 3:
		sim._retreated.append("orc")
	sim._start_night()
	var first := 0
	for i in 3:
		if sim._queue[i]["kind"] == "orc" and sim._queue[i]["t"] == 3.0:
			first += 1
	st.night_time = 60.0
	sim._tick_spawns(0.0)
	var melee := 0
	for item: Dictionary in sim._queue:
		if Defs.ENEMIES[item["kind"]]["role"] == "melee":
			melee += 1
	print("  ночь 8, отступивших впереди %d/3, ближний бой в обходе %d/%d" % [first, melee, sim._queue.size()])
	if first != 3 or melee * 2 <= sim._queue.size():
		return false
	var before := sim.rng.state
	sim._start_night()
	var room := Defs.WAVE_CAP - sim._queue.size()
	sim.rng.state = before
	for i in Defs.WAVE_CAP:
		sim._retreated.append("orc")
	sim._start_night()
	var returned := 0
	for item: Dictionary in sim._queue:
		if item["kind"] != "orc":
			break
		if item["t"] != 3.0:
			return false
		returned += 1
	print("  полная очередь %d, отступивших впереди %d" % [sim._queue.size(), returned])
	return sim._queue.size() == Defs.WAVE_CAP and returned == room and room > 0


## По одному естественному обходу с каждой стороны. Отсчёт пути у каждого
## от собственного выхода: последний боец ещё за воротами, когда первый уже идёт.
func _flank_routes() -> bool:
	var ok := true
	for sample: Array in [[7, 8, 0], [7, 11, 2], [7, 13, 1], [19, 20, 3]]:
		ok = _flank_route(sample[0], sample[1], sample[2]) and ok
	return ok


func _flank_route(map_seed: int, day: int, lane: int) -> bool:
	var st := GameState.new(WorldMap.new(map_seed))
	var sim := Sim.new(st, map_seed)
	st.day = day
	if day == 8:
		for i in 3:
			sim._retreated.append("orc")
	sim._start_night()
	st.night_time = 60.0
	sim._tick_spawns(0.0)
	if st.flank_dir != lane or sim._queue.is_empty():
		return false
	# Первую колонну снимаем, чтобы она не пробила стену за резерв и не закончила партию.
	for e: GameState.Enemy in st.enemies.values():
		if e.camp < 0:
			st.remove_enemy(e)
	var count := sim._queue.size()
	st.night_time += st.flank_left
	var born := {}
	var moved := {}
	var reached := {}
	var slowest := 0.0
	for i in roundi(150.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		for e: GameState.Enemy in st.enemies.values():
			if e.camp >= 0 or reached.has(e.id):
				continue
			if e.lane != lane or _xy(e.home, sim._base_gate(lane)) > 12.0:
				return false
			var age := st.time - float(born.get_or_add(e.id, st.time))
			if not moved.has(e.id) and _xy(e.pos, e.home) > 1.0:
				moved[e.id] = true
				slowest = maxf(slowest, age)
			if sim._ring_at(e.pos) <= 4.0 or e.act_seq > 0:
				reached[e.id] = true
		if reached.size() == count or st.over != "":
			break
	print("  обход %d/%d, сторона %d, отошли %d/%d за %.2f с, стена или бой %d/%d за %.2f с" % [map_seed, day, lane, moved.size(), count, slowest, reached.size(), count, st.time])
	for e: GameState.Enemy in st.enemies.values():
		if e.camp < 0 and not reached.has(e.id):
			print("    %s #%d, выход %s, остался %s" % [e.kind, e.id, e.home, e.pos])
	return born.size() == count and moved.size() == count and slowest <= 8.0 and reached.size() == count


## По одному зерну расписание не зависит от того, началась партия с первого дня
## или с позднего. До восьмой ночи сохраняем и порядок, и точки выхода.
func _flank_plan() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var plain := Sim.new(GameState.new(st.map), 7)
	if sim._flank_days != plain._flank_days or not sim._flank_days.has(8):
		return false
	plain._flank_days.clear()
	var prev := 0
	for day in range(1, 21):
		if sim._flank_days.has(day):
			if day < 8 or (prev != 0 and day - prev not in [2, 3]):
				return false
			prev = day
		for party in [1, 2]:
			for side: Sim in [sim, plain]:
				side.st.day = day
				side.players = party
				side._start_night()
			if sim.rng.state != plain.rng.state or sim.wave_rest != plain.wave_rest:
				return false
			if not sim._flank_days.has(day):
				if sim._queue != plain._queue or st.wave_dirs != plain.st.wave_dirs:
					return false
				continue
			var lane: int = sim._flank_days[day]
			if lane in st.wave_dirs or st.flank_dir != -1 or st.flank_left != 0.0:
				return false
			var kinds := []
			for item: Dictionary in plain._queue:
				kinds.append(item["kind"])
			if st.wave_total != kinds.size() or sim._queue.size() != kinds.size():
				return false
			for item: Dictionary in sim._queue:
				kinds.erase(item["kind"])
			if not kinds.is_empty():
				return false
			# До предупреждения ещё не вышло ровно столько, сколько отложили.
			st.night_time = 60.0
			sim._tick_spawns(0.0)
			if st.flank_dir != lane or sim._queue.size() != roundi(st.wave_total * 0.2):
				return false
			for e: GameState.Enemy in st.enemies.values():
				if e.camp < 0:
					if e.lane == lane:
						return false
					st.remove_enemy(e)
			plain.rng.state = sim.rng.state
	print("  20 ночей в одиночку и вдвоём, обходы на зерне 7 %s" % str(sim._flank_days))
	return prev >= 18 and sim._flank_days != Sim.new(GameState.new(st.map), 8)._flank_days


## Основную колонну убираем целиком. До последнего бойца резерва удерживать
## ночь должна сама очередь, а на рассвете ни одна запись не должна потеряться.
func _flank_wave() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _two_swords(sim, st):
		return false
	st.day = 8
	for i in 3:
		sim._retreated.append("orc")
	sim._start_night()
	var total := st.wave_total
	var reserve := roundi(total * 0.2)
	var expected := []
	for item: Dictionary in sim._queue:
		expected.append(item["kind"])
	if expected.count("orc") != 3 or st.wave_dirs != [2]:
		return false
	sim._prepare_bands()
	if _band_dir(sim, 0) != 2 or _band_dir(sim, 1) != 2:
		return false
	var seen := []
	while st.night_time < 60.0 and st.flank_dir < 0:
		sim._tick_phase(Defs.TICK)
		sim._tick_spawns(Defs.TICK)
		if st.phase != "night" or (st.flank_dir < 0 and st.flank_left != 0.0):
			return false
	var lane := st.flank_dir
	if lane < 0 or lane == 2 or st.flank_left != 18.0 or sim._queue.size() != reserve:
		return false
	sim._prepare_bands()
	print("  дозор объявил обход со стороны %d, отряды %d и %d" % [lane, _band_dir(sim, 0), _band_dir(sim, 1)])
	if _band_dir(sim, 0) != 2 or _band_dir(sim, 1) != lane:
		return false
	# На следующем тике старый фронт всё ещё на поле. Предупреждение
	# не должно теряться после первого решения командира.
	sim._prepare_bands()
	if _band_dir(sim, 0) != 2 or _band_dir(sim, 1) != lane:
		return false
	for e: GameState.Enemy in st.enemies.values():
		if e.camp < 0:
			if e.lane != 2 or _xy(e.home, sim._base_gate(2)) > 12.0:
				return false
			seen.append(e.kind)
			st.remove_enemy(e)
	if seen.size() != total - reserve:
		return false
	var start := st.night_time
	for i in roundi(18.0 / Defs.TICK) - 1:
		sim._tick_phase(Defs.TICK)
		sim._tick_spawns(Defs.TICK)
		if st.phase != "night" or st.wave_left != reserve or sim._queue.size() != reserve:
			return false
		if st.flank_dir != lane or not is_equal_approx(st.flank_left, start + 18.0 - st.night_time):
			return false
	var foot := 0
	while not sim._queue.is_empty() and st.night_time < Defs.NIGHT_MAX:
		sim._tick_phase(Defs.TICK)
		sim._tick_spawns(Defs.TICK)
		if st.phase != "night" or st.flank_dir != -1 or st.flank_left != 0.0:
			return false
		for e: GameState.Enemy in st.enemies.values():
			if e.camp >= 0:
				continue
			if e.lane != lane or _xy(e.home, sim._base_gate(lane)) > 12.0:
				return false
			if sim._wave_foot(Defs.ENEMIES[e.kind]):
				foot += 1
			seen.append(e.kind)
			st.remove_enemy(e)
	sim._tick_phase(Defs.TICK)
	seen.sort()
	expected.sort()
	print("  ночь 8, начало отсчёта %.2f с, сторона %d, резерв %d из %d, пеших %d" % [start, lane, reserve, total, foot])
	return seen == expected and seen.size() == total and foot * 2 > reserve and st.phase == "day" and st.day == 9


## Дошла только последняя часть снимка. Событие начала запоздало,
## а после отмены опоздала и первая часть с ещё активным отсчётом.
func _flank_sync() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.day = 8
	st.meal = "hearty"
	sim._start_night()
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	var partial := GameState.new(st.map)
	partial.unpack_full(st.pack_full())
	var old: Array = st.pack_dynamic()[0]
	sim.events.clear()
	st.night_time = 60.0
	sim._tick_spawns(0.0)
	var lane := st.flank_dir
	if lane < 0:
		return false
	for ev in sim.events:
		client.apply(ev)
	client.unpack_dynamic(old, -1)
	if client.flank_dir != lane or client.flank_left != 18.0:
		return false
	while st.enemies.size() <= GameState.SNAP_ENEMIES:
		sim.spawn_enemy("orc", sim._base_gate(2))
	sim._tick_phase(4.5)
	sim._tick_spawns(4.5)
	var parts: Array = bytes_to_var(var_to_bytes(st.pack_dynamic()))
	var joined := GameState.new(st.map)
	joined.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	client.unpack_dynamic(parts.back(), -1)
	partial.unpack_dynamic(parts.back(), -1)
	for ev in sim.events:
		partial.apply(ev)
	for side: GameState in [st, joined, client, partial]:
		if side.flank_dir != lane or side.flank_left != 13.5 or side.wave_dirs != [2, lane]:
			return false
		if side.wave_left != st.wave_left or side.wave_total != st.wave_total:
			return false
	sim.events.clear()
	sim._tick_phase(13.5)
	sim._tick_spawns(13.5)
	for ev in sim.events:
		client.apply(ev)
	var later := st.pack_dynamic()
	partial.unpack_dynamic(later.back(), -1)
	joined.unpack_dynamic(later[0], -1)
	for side: GameState in [st, client, partial, joined]:
		if side != st:
			side.unpack_dynamic(parts[0], -1)
		if side.flank_dir != -1 or side.flank_left != 0.0 or lane not in side.wave_dirs:
			return false
	print("  обход, события и снимки, частей %d, полное подключение и обрывок, сброс" % parts.size())
	return parts.size() > 1


## На пределе ночи и ещё скрытый, и уже объявленный резерв уходят по общему
## правилу. На двадцатой ночи победа ждёт окончания выхода и гибели последнего.
func _flank_end() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	for warned in [false, true]:
		st.day = 8
		sim._start_night()
		if warned:
			st.night_time = 60.0
			sim._tick_spawns(0.0)
		var rest := sim._queue.size()
		st.night_time = Defs.NIGHT_MAX
		sim._tick_phase(Defs.TICK)
		if rest == 0 or sim._retreated.size() != rest or not sim._queue.is_empty():
			return false
		if st.phase != "day" or st.day != 9 or st.flank_dir != -1 or st.flank_left != 0.0:
			return false
		sim._retreated.clear()
		for e: GameState.Enemy in st.enemies.values():
			if e.camp < 0:
				st.remove_enemy(e)
	st.day = 20
	sim._flank_days[20] = 3
	sim._start_night()
	if st.wave_dirs != [0, 1, 2]:
		return false
	st.night_time = 60.0
	sim._tick_spawns(0.0)
	if st.flank_dir != 3 or st.flank_left != 18.0:
		return false
	for e: GameState.Enemy in st.enemies.values():
		if e.camp < 0:
			st.remove_enemy(e)
	sim._tick_phase(18.0)
	sim._tick_spawns(18.0)
	if st.over != "" or st.flank_dir != -1 or sim._queue.is_empty():
		return false
	sim._tick_phase(30.0)
	sim._tick_spawns(30.0)
	sim._tick_phase(Defs.TICK)
	if st.over != "" or st.wave_left != roundi(st.wave_total * 0.2):
		return false
	for e: GameState.Enemy in st.enemies.values():
		if e.camp < 0:
			if e.lane != 3 or _xy(e.home, sim._base_gate(3)) > 12.0:
				return false
			st.remove_enemy(e)
	sim._tick_phase(Defs.TICK)
	print("  отступление до и во время предупреждения, исход ночи 20 %s" % st.over)
	return st.over == "victory" and st.day == 20


## Проверяем готовую очередь вместе с подкреплениями, а не только запись в плане.
func _wave_roles() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var shields := {5: 4, 8: 5, 13: 6, 18: 7}
	var banners := {6: 1, 11: 2, 16: 2}
	for party in [1, 2]:
		sim.players = party
		for day in range(1, Defs.NIGHTS + 1):
			st.day = day
			sim.rng.seed = 7 * 31 + 5
			sim._start_night()
			var shield_count := 0
			var banner_count := 0
			for item: Dictionary in sim._queue:
				if item["kind"] == "shieldbearer":
					shield_count += 1
				elif item["kind"] == "banner_orc":
					banner_count += 1
			if shield_count != shields.get(day, 0) or banner_count != banners.get(day, 0) or sim._queue.size() > 110:
				print("  ночь %d, игроков %d, щитов %d, знамён %d, всего %d" % [day, party, shield_count, banner_count, sim._queue.size()])
				return false
			sim.events.clear()
	# Отступившие на пределе ночи не смешивают роли и не переполняют следующую волну.
	st.day = 6
	sim._retreated.append("shieldbearer")
	for i in Defs.WAVE_CAP:
		sim._retreated.append("orc")
	sim._start_night()
	if sim._queue.size() != 110:
		return false
	for item: Dictionary in sim._queue:
		if item["kind"] == "shieldbearer":
			return false
	print("  щитоносцы и знаменосцы по ночам, в одиночку и в паре")
	return true


## Одинаковое попадание расчёта и героя. Проверяем потерю здоровья после всех поправок.
func _role_hit(sim: Sim, e: GameState.Enemy, how: String, loss: float, owner: int = -1) -> bool:
	var before := e.hp
	sim._damage_enemy(e, 10.0, how, owner)
	if is_equal_approx(before - e.hp, loss):
		return true
	print("  %s, %s, герой %d, урон %.2f вместо %.2f" % [e.kind, how, owner, before - e.hp, loss])
	return false


func _artillery_roles() -> bool:
	if not Defs.ENEMIES.has("shieldbearer") or not Defs.ENEMIES.has("banner_orc"):
		print("  нет щитоносца или знаменосца")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var wall := _south_wall(st)
	if wall == null:
		return false
	var at := _south_of(wall.cells, 0.5)
	var shield := _plant(sim, "shieldbearer", at)
	var ok := true
	for how: String in ["bolt", "boulder"]:
		ok = _role_hit(sim, shield, how, 3.5) and ok
		ok = _role_hit(sim, shield, how, 10.0, h.id) and ok
	for how: String in ["arrow", "musket", "fireball", "pitch"]:
		ok = _role_hit(sim, shield, how, 10.0) and ok
	shield.cd = 0.0
	sim._begin(shield, -1, wall.id)
	sim._tick_enemy(shield, 1.0)
	shield.pos += Vector3.RIGHT * 20.0
	ok = _role_hit(sim, shield, "bolt", 10.0) and ok
	var duel := _plant(sim, "shieldbearer", h.pos)
	duel.cd = 0.0
	sim._begin(duel, h.id, -1)
	ok = _role_hit(sim, duel, "boulder", 10.0) and ok
	var fresh := _plant(sim, "shieldbearer", at)
	var banner := _plant(sim, "banner_orc", at)
	var other := _plant(sim, "banner_orc", at)
	var orc := _plant(sim, "orc", at + Vector3.RIGHT * 8.0)
	ok = _role_hit(sim, banner, "bolt", 5.5) and ok
	ok = _role_hit(sim, orc, "boulder", 5.5) and ok
	ok = _role_hit(sim, orc, "bolt", 10.0, h.id) and ok
	ok = _role_hit(sim, orc, "arrow", 10.0) and ok
	ok = _role_hit(sim, _plant(sim, "knight", at), "bolt", 10.0) and ok
	var client := GameState.new(WorldMap.new(7))
	var size := 0
	for packet: Array in st.pack_dynamic():
		size += packet[7].size()
		client.unpack_dynamic(packet, -1)
	ok = ok and size == st.enemies.size() * 12
	ok = ok and client.enemies[shield.id].shield_down and not client.enemies[fresh.id].shield_down
	ok = ok and is_equal_approx(client.call("artillery_protection", client.enemies[orc.id]), 0.45)
	ok = _role_hit(sim, fresh, "sword", 10.0, h.id) and ok
	ok = _role_hit(sim, fresh, "bolt", 10.0) and ok
	orc.pos.x += 0.1
	ok = _role_hit(sim, orc, "bolt", 10.0) and ok
	orc.pos = at
	orc.camp = 0
	ok = _role_hit(sim, orc, "bolt", 10.0) and ok
	orc.camp = -1
	orc.air = true
	ok = _role_hit(sim, orc, "bolt", 10.0) and ok
	orc.air = false
	sim._damage_enemy(banner, banner.hp, "sword", h.id)
	ok = ok and is_zero_approx(st.call("artillery_protection", banner))
	ok = _role_hit(sim, orc, "bolt", 5.5) and ok
	sim._damage_enemy(other, other.hp, "sword", h.id)
	ok = _role_hit(sim, orc, "bolt", 10.0) and ok
	print("  щит после боя, знамёна, урон расчёта и героя, снимок %d байт" % size)
	return ok


## Для замера подкреплений даём все направления, убираем разброс базового набора.
## На меньшем составе защита обходилась без героя все три ночи подряд.
func _wave_pressure() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var dirs := range(Defs.BASES.size())
	var minimum := [50, 50, 30]
	var ok := true
	for day in range(5, 8):
		st.day = day
		var solo := 0
		for party in [1, 2]:
			sim.players = party
			sim._queue.clear()
			sim._queue_light_groups(dirs)
			var count := sim._queue.size()
			if party == 1:
				solo = count
				ok = ok and solo >= minimum[day - 5]
			else:
				ok = ok and count > 0 and count * 2 <= solo
			# Если первой группе тесно, одиночный противник из неё не выскакивает.
			sim._queue.clear()
			for i in Defs.WAVE_CAP - 1:
				sim._queue.append({"t": 0.0})
			sim._queue_light_groups(dirs)
			ok = ok and sim._queue.size() == Defs.WAVE_CAP - 1
			print("  подкрепления: ночь %d, героев %d, добавлено %d" % [day, party, count])
	return ok


## После набора остаток меньше самого дешёвого в составе ночи: дорогой жребий не обрывает волну.
func _wave_fill() -> bool:
	var st := GameState.new(WorldMap.new(1))
	var sim := Sim.new(st, 1)
	var days: Array[int] = []
	for day in Defs.NIGHTS:
		days.append(day + 1)
	var ok := true
	var line := ""
	for day in days:
		var plan: Dictionary = Defs.NIGHT_PLAN[day - 1]
		var mix: Dictionary = plan["mix"]
		var cheap := 1e9
		for kind in mix:
			cheap = minf(cheap, float(Defs.ENEMIES[kind]["cost"]))
		var worst := 0.0
		var worst_seed := 0
		for seed in 10:
			sim.rng.seed = seed * 31 + 5
			st.day = day
			sim._start_night()
			sim.events.clear()
			if sim.wave_rest > worst:
				worst = sim.wave_rest
				worst_seed = seed
			if sim.wave_rest >= cheap:
				ok = false
		line += " ночь %d остаток %.3f (дешёвый %.1f, зерно %d)" % [day, worst, cheap, worst_seed]
	print("  набор волны:%s" % line)
	return ok


## После стыковки башня держит позу удара до гибели, и признак доходит снимком.
func _tower_pose() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tower := sim.spawn_enemy("siege_tower", Defs.SPAWNS[0])
	var docked := false
	var sent := false
	var held := true
	for _i in int(120.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if not docked and tower.pose:
			docked = true
			var client := GameState.new(WorldMap.new(7))
			for packet in st.pack_dynamic():
				client.unpack_dynamic(packet, -1)
			var copy: GameState.Enemy = client.enemies.get(tower.id)
			sent = copy != null and copy.pose and copy.alive
		if docked and tower.alive and not tower.pose:
			held = false
		if docked and not tower.alive:
			break
	var until_death := docked and held and not tower.alive
	print("  башня держит позу: стыковка %s, снимок %s, до гибели %s" % [docked, sent, until_death])
	return docked and sent and until_death


## После стыковки во дворе ровно отряд из записи: рыцари и арбалетчики, все за линией стен.
func _tower_deploys() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.spawn_enemy("siege_tower", Defs.SPAWNS[0])
	var spec: Dictionary = Defs.ENEMIES["siege_tower"]["drop"]
	var crew: Array = spec["crew"]
	var want_k := 0
	var want_b := 0
	for kind in crew:
		if String(kind) == "knight":
			want_k += 1
		elif String(kind) == "crossbowman":
			want_b += 1
	var counts: Dictionary = _crew_counts(st)
	for _i in int(110.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		counts = _crew_counts(st)
		if int(counts["knight"]) >= want_k and int(counts["bow"]) >= want_b:
			for _k in int(2.0 / Defs.TICK):
				sim.tick(Defs.TICK)
				sim.events.clear()
			counts = _crew_counts(st)
			break
	print("  башня высадила: рыцарей %d, арбалетчиков %d, внутри %d, снаружи %d" % [int(counts["knight"]), int(counts["bow"]), int(counts["in"]), int(counts["out"])])
	return int(counts["knight"]) == want_k and int(counts["bow"]) == want_b and int(counts["in"]) == want_k + want_b and int(counts["out"]) == 0


## До стыковки башню ломают — отряд не появляется. Стоит у ворот: без правила стыковки
## она успевает ударить по ним, и проверка падает на прочности.
func _tower_wrecked() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _of_kind(st, "gate")
	var hp0 := gate.hp
	var tower := sim.spawn_enemy("siege_tower", Vector3(0, 0, 27.2))
	tower.cd = 0.0
	var r := float(Defs.ENEMIES["siege_tower"]["r"])
	for _i in int(1.2 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	var gap := 1e9
	for s: GameState.Struct in st.structs:
		if s.kind == "wall" and s.alive():
			gap = minf(gap, _dist_cells(tower.pos, s.cells) - r)
	# Удар по воротам виден по счётчику, а не по прочности: у башни урон строениям нулевой.
	var seq := tower.act_seq
	sim._damage_enemy(tower, tower.hp, "sword")
	for _i in int(8.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	var counts: Dictionary = _crew_counts(st)
	var crew := int(counts["knight"]) + int(counts["bow"])
	print("  башня разбита в пути: вышло %d, действий %d, ворота %.0f из %.0f, зазор %.1f м" % [crew, seq, gate.hp, hp0, gap])
	return crew == 0 and seq == 0 and gate.hp == hp0 and gap > 1.0


## Высадив всех, башня сама разваливается. Когда отряд перебит, волна кончается.
func _tower_night() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.phase = "night"
	st.night_time = Defs.NIGHT_MIN
	var tower := sim.spawn_enemy("siege_tower", Defs.SPAWNS[0])
	var spec: Dictionary = Defs.ENEMIES["siege_tower"]["drop"]
	var need := (spec["crew"] as Array).size()
	var full_at := -1.0
	var died_at := -1.0
	for _i in int(120.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if st.over != "":
			break
		var counts: Dictionary = _crew_counts(st)
		var n := int(counts["knight"]) + int(counts["bow"])
		if n >= need and full_at < 0.0:
			full_at = st.time
		if full_at >= 0.0 and not tower.alive and died_at < 0.0:
			died_at = st.time
			break
	var delay := -1.0
	if died_at >= 0.0:
		delay = died_at - full_at
		for e: GameState.Enemy in st.enemies.values():
			if e.alive and e.camp < 0 and (e.kind == "knight" or e.kind == "crossbowman"):
				sim._damage_enemy(e, e.hp, "sword")
		for _i in 4:
			sim.tick(Defs.TICK)
			sim.events.clear()
	print("  башня не держит ночь: сама через %.2f с, волна %d, фаза %s" % [delay, st.wave_left, st.phase])
	return delay >= 2.7 and delay <= 3.4 and st.wave_left == 0 and st.phase == "day" and st.over == ""


func _outer_wall_hp(st: GameState) -> float:
	var sum := 0.0
	for s: GameState.Struct in st.structs:
		if s.kind == "wall":
			sum += s.hp
	return sum


## Бомба снимает прочность наружной стены, пока корабль ещё снаружи.
func _zeppelin_bomb() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var ship := sim.spawn_enemy("zeppelin", Vector3(12.0, 0.0, 44.0))
	ship.cd = 0.0
	var hp0 := _outer_wall_hp(st)
	var lost := 0.0
	for _i in int(8.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		lost = hp0 - _outer_wall_hp(st)
		if lost > 1.0:
			break
	var bomb: float = Defs.ENEMIES["zeppelin"]["struct"]
	var outside := not st.inside_walls(ship.pos)
	print("  цеппелин, бомба: стены −%.0f (бомба %.0f), z %.1f, снаружи %s, жив %s" % [lost, bomb, ship.pos.z, outside, ship.alive])
	return lost + 0.05 >= bomb and outside and ship.alive


## Долетел — во дворе ровно отряд рыцарей из записи, и никто не остался снаружи.
func _zeppelin_lands() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.spawn_enemy("zeppelin", Vector3(12.0, 0.0, 50.0))
	var spec: Dictionary = Defs.ENEMIES["zeppelin"]["drop"]
	var want := (spec["crew"] as Array).size()
	var counts: Dictionary = _crew_counts(st)
	for _i in int(25.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		counts = _crew_counts(st)
		if int(counts["knight"]) >= want and int(counts["in"]) >= want:
			for _k in int(1.0 / Defs.TICK):
				sim.tick(Defs.TICK)
				sim.events.clear()
			counts = _crew_counts(st)
			break
	print("  цеппелин высадил: рыцарей %d, внутри %d, снаружи %d" % [int(counts["knight"]), int(counts["in"]), int(counts["out"])])
	return int(counts["knight"]) == want and int(counts["bow"]) == 0 and int(counts["in"]) == want and int(counts["out"]) == 0


## Сбит до стены — десант не появляется, даже если подождать дольше высадки.
func _zeppelin_down() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var ship := sim.spawn_enemy("zeppelin", Vector3(12.0, 0.0, 78.0))
	for _i in int(1.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	var outside := not st.inside_walls(ship.pos)
	sim._damage_enemy(ship, ship.hp, "bolt")
	for _i in int(15.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	var counts: Dictionary = _crew_counts(st)
	var crew := int(counts["knight"]) + int(counts["bow"])
	print("  цеппелин сбит в пути: вышло %d, снаружи %s" % [crew, outside])
	return crew == 0 and outside and not ship.alive


## Запас жизни осадных машин: одна баллиста стреляет по машине всё время, пока та проходит
## последние метры своей дальности — первый удар при входе в дальность, дальше каждые cd.
## Машина обязана доехать до стены живой, но раненой: остаток больше нуля и строго меньше
## половины запаса. Старые запасы 600 и 680 под таким огнём гибли — проверка на них красная.
func _siege_reach() -> bool:
	var ballista: Dictionary = Defs.WEAPONS["ballista"]
	var dmg: float = ballista["dmg"]
	var cd: float = ballista["cd"]
	var reach: float = ballista["range"]
	var old := {"siege_tower": 600.0, "zeppelin": 680.0}
	var ok := true
	var line := ""
	for kind in ["siege_tower", "zeppelin"]:
		var info: Dictionary = Defs.ENEMIES[kind]
		var hp: float = info["hp"]
		var speed: float = info["speed"]
		var hits := int(floor(reach / speed / cd)) + 1
		var left := hp - hits * dmg
		var was_dead := float(old[kind]) - hits * dmg <= 0.0
		var survives := left > 0.0
		var wounded := left < hp * 0.5
		line += " %s: ударов %d (−%.0f), было %.0f — гибель %s, стало %.0f — остаток %.0f, ранена %s" % [
			kind, hits, hits * dmg, float(old[kind]), was_dead, hp, left, wounded]
		ok = ok and was_dead and survives and wounded
	print("  осадные доходят до стены:%s" % line)
	return ok


## Свой валун у края целой наружной стены снимает прочность по ослаблению.
## В 15 м от стен прочность всех стен прежняя. Сообщение стрелку — одно на выстрел.
func _own_boulder_wall() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var wall := _south_wall(st)
	if wall == null:
		print("  свой валун по стене: наружная стена не найдена")
		return false
	var at := _south_of(wall.cells, 0.2)
	var dist := _dist_cells(at, wall.cells)
	var want := _boulder_at(dist)
	var before := wall.hp
	_land_own(sim, at, h.id)
	var lost := before - wall.hp
	var said := _say_count(sim, h.id)
	var snap: Array[float] = []
	for s: GameState.Struct in st.structs:
		if s.kind == "wall":
			snap.append(s.hp)
	var far := _south_of(wall.cells, 15.0)
	var far_dist := _dist_cells(far, wall.cells)
	_land_own(sim, far, h.id)
	var same := true
	var sum0 := 0.0
	var sum1 := 0.0
	var wi := 0
	for s: GameState.Struct in st.structs:
		if s.kind != "wall":
			continue
		sum0 += snap[wi]
		sum1 += s.hp
		if absf(s.hp - snap[wi]) > 0.001:
			same = false
		wi += 1
	print("  свой валун по стене: вплотную −%.1f (ждали %.1f на %.2f м), в %.1f м стены %.0f→%.0f, сообщений %d" % [lost, want, dist, far_dist, sum0, sum1, said])
	return _near(lost, want) and dist < 0.5 and same and absf(far_dist - 15.0) <= 0.05 and said == 1 and _say_count(sim, h.id) == 1


## Ворота и построенная мастерская в радиусе теряют прочность. Пустое место под постройку — нет.
func _own_boulder_yard() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var gate := _of_kind(st, "gate")
	var shop := _of_kind(st, "workshop")
	var pad := _of_kind(st, "forge")
	if gate == null or shop == null or pad == null:
		print("  свой валун по воротам и постройке: не найдены")
		return false
	shop.built = true
	shop.blocks = true
	var gate_at := _south_of(gate.cells, 0.25)
	var gate_dist := _dist_cells(gate_at, gate.cells)
	var shop_dist := _dist_cells(shop.pos, shop.cells)
	var gate_want := _boulder_at(gate_dist)
	var shop_want := _boulder_at(shop_dist)
	var gate0 := gate.hp
	var shop0 := shop.hp
	var pad0 := pad.hp
	_land_own(sim, gate_at, h.id)
	_land_own(sim, shop.pos, h.id)
	_land_own(sim, pad.pos, h.id)
	var gate_lost := gate0 - gate.hp
	var shop_lost := shop0 - shop.hp
	var pad_lost := pad0 - pad.hp
	print("  свой валун по воротам и постройке: ворота −%.1f (ждали %.1f на %.2f м), мастерская −%.1f (ждали %.1f на %.2f м), место −%.1f" % [gate_lost, gate_want, gate_dist, shop_lost, shop_want, shop_dist, pad_lost])
	return _near(gate_lost, gate_want) and gate_dist <= float(Defs.WEAPONS["catapult"]["radius"]) and _near(shop_lost, shop_want) and pad_lost == 0.0 and not pad.built


## Герой на земле в радиусе теряет здоровье по ослаблению. Герой у орудия — нет.
func _own_boulder_people() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var ground := sim.add_hero(1)
	var gunner := sim.add_hero(2)
	var tower := _catapult_tower(st)
	if tower == null:
		print("  свой валун по своим: башня с катапультой не найдена")
		return false
	var at := Vector3(58.0, 0.0, 12.0)
	var dist := 2.0
	ground.pos = at + Vector3(dist, 0.0, 0.0)
	gunner.pos = at
	gunner.mount = tower.id
	tower.user = gunner.id
	var want := _boulder_at(dist)
	var ground0 := ground.hp
	var gun0 := gunner.hp
	_land_own(sim, at, ground.id)
	var lost := ground0 - ground.hp
	var gun_lost := gun0 - gunner.hp
	var gap := Vector2(gunner.pos.x - at.x, gunner.pos.z - at.z).length()
	print("  свой валун по своим: на земле −%.1f (ждали %.1f на %.1f м), у орудия −%.1f на %.1f м, сообщений %d" % [lost, want, dist, gun_lost, gap, _say_count(sim, ground.id)])
	return _near(lost, want) and gun_lost == 0.0 and gap <= float(Defs.WEAPONS["catapult"]["radius"]) and gunner.mount >= 0 and _say_count(sim, ground.id) == 1


## Свой валун рядом со святилищем не снимает с него прочность.
func _own_boulder_soul() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var soul := st.sanctuary
	var at := _south_of(soul.cells, 0.25)
	var dist := _dist_cells(at, soul.cells)
	var before := soul.hp
	_land_own(sim, at, h.id)
	print("  свой валун и камень души: прочность %.0f из %.0f, до клетки %.2f м" % [soul.hp, before, dist])
	return soul.hp == before and dist <= float(Defs.WEAPONS["catapult"]["radius"]) and _say_count(sim, h.id) == 0


## Орк в центре взрыва теряет ровно урон катапульты — формула врагов не сдвинулась.
func _own_boulder_orc() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var w: Dictionary = Defs.WEAPONS["catapult"]
	var dmg := float(w["dmg"])
	var at := Vector3(52.0, 0.0, -16.0)
	var orc := sim.spawn_enemy("orc", at)
	orc.pos = Vector3(at.x, orc.pos.y, at.z)
	orc.lift = 0.0
	orc.max_hp = dmg + 50.0
	orc.hp = orc.max_hp
	var before := orc.hp
	_land_own(sim, Vector3(at.x, 0.0, at.z), -1)
	var got := before - orc.hp
	print("  свой валун по орку в центре: −%.1f при уроне %.1f" % [got, dmg])
	return got == dmg


## Выстрел друга и следом расчёта. Клиент ещё не получил снимок людей, работяга уже погиб.
func _boulder_impact() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var wall := _south_wall(st)
	var at := _south_of(wall.cells, float(Defs.WEAPONS.catapult.radius) - 0.1)
	var hero := sim.add_hero(1, "hero_meshy")
	hero.pos = at
	hero.gear = "shield"
	var shooter := sim.add_hero(2)
	shooter.mount = _catapult_tower(st).id
	shooter.pos = at
	var worker := sim._spawn_soldier(_of_kind(st, "hut"), "worker")
	worker.pos = at
	worker.hp = 7.5
	var hidden := sim._spawn_soldier(_of_kind(st, "hut"), "worker")
	hidden.pos = at
	hidden.hidden = true
	wall.hp = 63.5
	sim.events.clear()
	_land_own(sim, at, shooter.id)
	var first := _fx_nums(sim)
	var loss := st.weapon_damage("catapult") * (1.0 - Defs.SHIELD_REDUCTION)
	var ok := hero.alive and _near(hero.max_hp - hero.hp, loss) and not worker.alive and wall.alive()
	ok = ok and first.size() == 3 and _num_is(first[1], int(loss), "ours") and _num_is(first[2], 7, "ours")
	sim.events.clear()
	_land_own(sim, at, -1)
	var second := _fx_nums(sim)
	ok = ok and second.size() == 2 and not hero.alive and not wall.alive()
	ok = ok and shooter.hp == shooter.max_hp and hidden.hp == hidden.max_hp
	var game := Game.new()
	game.st = GameState.new(WorldMap.new(7))
	game.my_id = shooter.id
	game.fog = FogView.new()
	game._numbers = CombatNumbers.new()
	game.add_child(game.fog)
	game.add_child(game._numbers)
	game.fog._mask.known.fill(255)
	game.net_events(first)
	ok = ok and game._numbers._active.is_empty()
	game.fog._mask.target.fill(255)
	game.net_events(first)
	game.net_events(second)
	var shown := {}
	for pop in game._numbers._active:
		shown[pop.get("boulder_name")] = pop.amount
	ok = ok and game._numbers._active.size() == 3 and shown == {"Стена": 63, "Рыцарь": int(hero.max_hp), "Работяга": 7}
	game.free()
	var bridge := _of_kind(st, "bridge")
	bridge.hp = 9.0
	sim.events.clear()
	_land_own(sim, bridge.pos, -1)
	var nums := _fx_nums(sim)
	ok = ok and nums.size() == 1 and _num_is(nums[0], 9, "ours") and not bridge.alive()
	var gate := _of_kind(st, "gate")
	shooter.mount = -1
	shooter.pos = gate.pos
	sim.events.clear()
	sim._blast(gate.pos, 3.0, 10.0, 10.0, gate.id)
	nums = _fx_nums(sim)
	ok = ok and gate.hp < gate.max_hp and nums.size() == 1 and _num_is(nums[0], 10, "ours") and nums[0].size() == 5
	var camp := _of_kind(st, "camp_barracks")
	camp.built = true
	camp.hp = camp.max_hp
	st.time += st.weapon_reload("catapult")
	sim.events.clear()
	_land_own(sim, camp.pos, shooter.id)
	ok = ok and camp.hp < camp.max_hp and _say_count(sim, shooter.id) == 0 and _fx_nums(sim).is_empty()
	print("  свой валун: цифр %d + %d, подписи клиента %s, мост и чужие постройки %s" % [first.size(), second.size(), shown, ok])
	return ok


## Сравниваем предупреждение по обе стороны сети с настоящим попаданием в ту же точку.
func _boulder_warning(sim: Sim, client: GameState, at: Vector3, expected: bool) -> bool:
	var st := sim.st
	st.time += st.weapon_reload("catapult")  # дать пройти паузе между подсказками стрелку
	for piece in st.structs:
		client.apply(st.struct_event(piece))
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, 2)
	var local := st.has_method("boulder_risk") and bool(st.call("boulder_risk", at))
	var remote := client.has_method("boulder_risk") and bool(client.call("boulder_risk", at))
	sim.events.clear()
	_land_own(sim, at, 2)
	for ev: Array in sim.events:
		if ev[0] == "crater":
			client.apply(ev)
	var hit := _say_count(sim, 2) == 1
	if local != expected or remote != expected or hit != expected:
		print("  валун ", at, " ждали ", expected, " хост ", local, " клиент ", remote, " попадание ", hit)
		return false
	return true


func _boulder_aim_structs() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var client := GameState.new(WorldMap.new(7))
	var hero := sim.add_hero(2)
	hero.mount = _catapult_tower(st).id
	var r := float(Defs.WEAPONS["catapult"]["radius"])
	var wall := _south_wall(st)
	var edge := _south_of(wall.cells, r - 0.1)
	var ok := _boulder_warning(sim, client, edge, true) and wall.hp < wall.max_hp and _xy(edge, wall.pos) > r
	ok = _boulder_warning(sim, client, _south_of(wall.cells, r + 0.1), false) and ok
	ok = _boulder_warning(sim, client, st.sanctuary.pos, false) and ok
	var shop := _of_kind(st, "workshop")
	ok = _boulder_warning(sim, client, shop.pos, false) and ok
	shop.built = true
	ok = _boulder_warning(sim, client, shop.pos, true) and ok
	shop.hp = 0.0
	ok = _boulder_warning(sim, client, shop.pos, false) and ok
	var bridge := _of_kind(st, "bridge")
	ok = _boulder_warning(sim, client, bridge.pos + Vector3.RIGHT * (r + 2.4), true) and ok
	ok = _boulder_warning(sim, client, bridge.pos + Vector3.RIGHT * (r + 2.6), false) and ok
	print("  прицел: край стены, Камень души, стройка, руины, мост ", ok)
	return ok and _near(bridge.max_hp - bridge.hp, st.weapon_damage("catapult"))


func _boulder_aim_people() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var client := GameState.new(WorldMap.new(7))
	var at := Vector3(58, 0, 12)
	var tower := _catapult_tower(st)
	var gunner := sim.add_hero(2)
	gunner.pos = at
	gunner.mount = tower.id
	var h := sim.add_hero(1)
	h.pos = at + Vector3.RIGHT * 2.0
	h.dodge_left = 0.1
	var ok := _boulder_warning(sim, client, at, false)
	h.dodge_left = 0.0
	ok = _boulder_warning(sim, client, at, true) and h.hp < h.max_hp and ok
	h.pos = tower.pos
	var u := sim._spawn_soldier(_of_kind(st, "hut"), "worker")
	u.pos = at
	u.hidden = true
	ok = _boulder_warning(sim, client, at, false) and ok
	u.hidden = false
	ok = _boulder_warning(sim, client, at, true) and not u.alive and ok
	var bow := sim._spawn_soldier(_of_kind(st, "barracks_bow"), "archer")
	bow.crew = tower.id
	tower.post = 1
	tower.crew = bow.id
	bow.pos = at + Vector3.UP * tower.top
	var bird := sim._spawn_soldier(_of_kind(st, "griffin_nest"), "griffin")
	bird.pos = at + Vector3.UP * (st.ground(at.x, at.z) + Defs.SWORD_LIFT + 2.0)
	ok = _boulder_warning(sim, client, at, false) and ok
	bow.pos = at
	ok = _boulder_warning(sim, client, at, true) and bow.hp < bow.max_hp and ok
	print("  прицел: герой, рывок, укрытие, работяга, расчёт, грифон ", ok)
	return ok and gunner.hp == gunner.max_hp and bird.hp == bird.max_hp


## Выстрел принят один раз. Прицел уведён, герой отошёл, до удара снимки могут теряться.
func _boulder_aim_flight() -> bool:
	var host := _boulder_flight_for(1)
	var client := _boulder_flight_for(2)
	print("  метка только стрелку до удара: хост ", host, " клиент ", client)
	return host and client


func _boulder_flight_for(shooter: int) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tower := _catapult_tower(st)
	var h := sim.add_hero(shooter)
	h.mount = tower.id
	tower.user = h.id
	var click := tower.pos + Vector3.RIGHT * 2.0
	var at := st.weapon_target(tower, click)
	sim.events.clear()
	sim.command(h.id, ["fire", click])
	sim.command(h.id, ["fire", Vector3.ZERO])
	if st.shots.size() != 1:
		return false
	var shot: GameState.Shot = st.shots.values()[0]
	var launch := sim.events.duplicate()
	var ok: bool = shot.to == at and at != click and launch.size() == 1 and st.pack_dynamic()[0][8][0].size() == 4
	sim.command(h.id, ["use"])
	ok = ok and h.mount < 0
	sim.events.clear()
	sim._tick_shots(shot.dur - 0.05)
	ok = ok and st.shots.has(shot.id) and sim.events.is_empty()
	sim._tick_shots(0.1)
	var impacts := []
	for ev: Array in sim.events:
		if ev[0] == "fx" and ev[1] == "boom":
			impacts.append(ev)
	ok = ok and not st.shots.has(shot.id) and impacts.size() == 1
	for id in [1, 2]:
		var game := Game.new()
		game.st = st if id == 1 else GameState.new(WorldMap.new(7))
		game.my_id = id
		game.fx = Fx.new()
		game.fog = FogView.new()
		game.add_child(game.fx)
		game.add_child(game.fog)
		game._structs.resize(st.structs.size())
		game._structs[tower.id] = StructView.new()
		game.add_child(game._structs[tower.id])
		game._show_events(launch, id == 2)
		game._aim = Vector3(0, 0, 46)
		game._on_fx("boom", at, 1.6, shot.id + 1)
		var marks: Variant = game.get("_boulder_marks")
		ok = ok and marks is Dictionary and marks.size() == (1 if id == h.id else 0)
		if id == h.id:
			ok = ok and marks.has(shot.id) and marks[shot.id].position == at and marks[shot.id].visible
		game._show_events(impacts, id == 2)
		ok = ok and marks.is_empty()
		game.free()
	# Ни расчёт, ни болт героя не оставляют меток и не расширяют событие.
	sim.events.clear()
	tower.cd = 0.0
	sim._loose_weapon(tower, at, -1, Defs.CREW_CD)
	sim._loose_weapon(_crew_gate(st, "ballista"), at, h.id, 1.0)
	return ok and sim.events.size() == 2 and sim.events[0].size() == 3 and sim.events[1].size() == 3


func _boulder_at(dist: float) -> float:
	var w: Dictionary = Defs.WEAPONS["catapult"]
	return float(w["dmg"]) * (1.0 - 0.55 * dist / float(w["radius"]))


func _land_own(sim: Sim, at: Vector3, owner: int) -> void:
	var w: Dictionary = Defs.WEAPONS["catapult"]
	var shot := GameState.Shot.new()
	shot.kind = "boulder"
	shot.to = at
	shot.dmg = float(w["dmg"])
	shot.radius = float(w["radius"])
	shot.owner = owner
	sim._land(shot)


func _say_count(sim: Sim, hero_id: int) -> int:
	var n := 0
	for ev in sim.events:
		var row: Array = ev
		if String(row[0]) == "say" and int(row[1]) == hero_id and String(row[2]) == "Валун задел своих":
			n += 1
	return n


func _south_wall(st: GameState) -> GameState.Struct:
	for s: GameState.Struct in st.structs:
		if s.kind == "wall" and absf(s.pos.x) < 0.1 and s.pos.z < -20.0:
			return s
	return null


func _catapult_tower(st: GameState) -> GameState.Struct:
	for s: GameState.Struct in st.structs:
		if s.weapon == "catapult":
			return s
	return null


## Точка у южного края клеток: gap метров снаружи, по центру вдоль стены.
func _south_of(cells: PackedInt32Array, gap: float) -> Vector3:
	var half := Defs.CELL * 0.5
	var min_z := 1.0e9
	var min_x := 1.0e9
	var max_x := -1.0e9
	for c in cells:
		var ctr := WorldMap.cell_center(int(c))
		min_z = minf(min_z, ctr.z - half)
		min_x = minf(min_x, ctr.x - half)
		max_x = maxf(max_x, ctr.x + half)
	return Vector3((min_x + max_x) * 0.5, 0.0, min_z - gap)


func _struct_near(st: GameState, kind: String, at: Vector3) -> GameState.Struct:
	var best: GameState.Struct = null
	var best_d := 1e9
	for s: GameState.Struct in st.structs:
		if s.kind != kind:
			continue
		var d := Vector2(s.pos.x - at.x, s.pos.z - at.z).length()
		if d < best_d:
			best_d = d
			best = s
	return best


func _plant(sim: Sim, kind: String, at: Vector3) -> GameState.Enemy:
	var e := sim.spawn_enemy(kind, at)
	e.pos = Vector3(at.x, sim.st.ground(at.x, at.z), at.z)
	return e


## Герой и расчёт стреляют разными орудиями. Никаких двойных добиваний за личный вклад.
func _dawn_tally() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var r := sim.add_hero(2, "hero_red")
	var u := sim._spawn_soldier(_bow_arm(st), "archer")
	var at := Vector3(0, 0, 35)
	var e := _plant(sim, "orc", at)
	sim._damage_enemy(e, 1, "sword", h.id)
	st.apply(["phase", "night", 1, 0.0])
	var hp := e.hp
	sim._damage_enemy(e, 2, "sword", h.id)
	sim._damage_enemy(e, 3, "sword", h.id)
	sim._garrison_hit(e, 9999, "arrow", u.id)
	sim._damage_enemy(e, 9999, "sword", h.id)
	var wolf := _plant(sim, "wolf", at)
	sim._garrison_hit(wolf, 5, "arrow", u.id)
	sim._garrison_hit(wolf, 9999, "boulder", -1, r.id)
	sim._garrison_hit(_plant(sim, "orc", at), 9999, "bolt", u.id)
	var watch := _plant(sim, "orc", at)
	var tower_hp := watch.hp
	sim._garrison_hit(watch, 1, "bolt", u.id, -1, "foe", true)
	sim._garrison_hit(watch, 9999, "bolt", u.id, -1, "foe", true)
	sim._damage_enemy(_plant(sim, "bat", at), 9999, "arrow", h.id)
	sim._damage_enemy(_plant(sim, "orc", at), 9999, "pitch")
	sim._damage_enemy(_plant(sim, "orc", at), 9999, "siege")
	sim._damage_enemy(sim.spawn_enemy("wolf", at, 0), 9999, "sword", h.id)
	st.night_time = Defs.NIGHT_MIN + 1.0
	sim._tick_phase(Defs.TICK)
	if st.get("night_report") == null:
		print("  нет сводки по итогам ночи")
		return false
	var d: Dictionary = st.get("night_report")
	print("  отчёт ", d)
	if d.is_empty() or d.total != 6 or d.night != 1:
		return false
	if d.rows.archer.kills != 2 or d.rows.archer.assists != 1 or not is_equal_approx(d.rows.archer.damage, hp + tower_hp):
		return false
	if d.rows.ballista.kills != 1 or d.rows.catapult.kills != 1 or d.rows.other.kills != 1:
		return false
	if d.rows[h.look].kills != 1 or d.rows[h.look].assists != 1 or d.rows[r.look].kills != 0 or d.gunners[r.look].kills != 1:
		return false
	var client := GameState.new(WorldMap.new(7))
	for ev: Array in sim.events:
		if ev[0] == "night_report":
			client.apply(ev)
	if client.get("night_report") != d:
		return false
	var late := GameState.new(WorldMap.new(7))
	late.unpack_full(st.pack_full())
	if late.get("night_report") != d:
		return false
	sim._start_night()
	return st.get("night_report").is_empty() and not late.get("night_report").is_empty()


## После лечения сумма потерь больше начального запаса. Добивание попадает в остаток.
func _fall_tally() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var stone := st.sanctuary
	st.apply(["phase", "night", 1, 0.0])
	sim._damage_struct(stone, 50.0, stone.pos, "ogre")
	st.night_time = Defs.NIGHT_MIN + 1.0
	sim._tick_phase(Defs.TICK)
	if st.is_night() or st.night_report.get("night") != 1:
		return false
	sim._start_night()
	sim.events.clear()
	stone.hp = 418.5
	sim._damage_struct(_of_kind(st, "gate"), 10.0, stone.pos, "goblin")
	sim._damage_struct(stone, 0.0, stone.pos, "goblin")
	sim._ignite(stone, Defs.ENEMIES.fire_archer.burn)
	sim._tick_burn(1.0)
	if stone.burn > 0.0 or stone.hp != 418.5:
		return false
	st.night_time = 65.25
	var orc := _plant(sim, "orc", stone.pos)
	orc.target_struct = stone.id
	sim._strike(orc, Defs.ENEMIES.orc)
	# Вошёл в середине ночи. Итог придёт только с поражением, в том числе за пропущенный удар.
	var client := GameState.new(WorldMap.new(7))
	var partial := st.pack_full()
	if not partial.get("fall_report", {}).is_empty():
		return false
	partial.erase("fall_report")
	client.unpack_full(partial)
	sim.events.clear()
	stone.hp += 11.0
	st.night_time = 67.0
	sim._strike(orc, Defs.ENEMIES.orc)
	for kind: String in ["dragon", "ice_dragon"]:
		var dragon := _plant(sim, kind, stone.pos)
		sim._drake_breath(dragon, Defs.ENEMIES[kind], {"at": stone.pos})
	var troll := _plant(sim, "troll", stone.pos + Vector3(12, 0, 0))
	troll.target_struct = stone.id
	sim._strike(troll, Defs.ENEMIES.troll)
	sim._forget_enemy(troll)
	sim._tick_shots(5.0)
	# Валун без сведений о стрелке и взрыв без снаряда.
	var rock := GameState.Shot.new()
	rock.kind = "boulder"
	rock.foe = true
	rock.to = stone.pos
	rock.target_struct = stone.id
	rock.struct_dmg = 12.0
	sim._land(rock)
	sim._blast(stone.pos, 1.0, 0.0, 6.0, stone.id)
	var sapper := _plant(sim, "sapper", stone.pos)
	sapper.target_struct = stone.id
	sim._strike(sapper, Defs.ENEMIES.sapper)
	if stone.hp != 3.5 or st.over != "":
		print("  перед последним ударом осталось ", stone.hp)
		return false
	sim._damage_struct(stone, 99.0, stone.pos, "wyvern")
	sim._damage_struct(stone, 20.0, stone.pos, "orc")
	var report: Dictionary = st.pack_full().get("fall_report", {})
	print("  падение Камня: ", st.over, ", осталось ", stone.hp, ", сводка ", report)
	var damage := {"orc": 32.0, "dragon": 40.0, "ice_dragon": 36.0, "boulder_troll": 60.0,
		"boulder": 12.0, "blast": 6.0, "sapper": 240.0, "wyvern": 3.5}
	if st.over != "defeat" or not st.night_report.is_empty() or report.get("damage") != damage \
			or report.first != 65.25 or report.last != "wyvern" or report.night != 2:
		return false
	var count := 0
	for ev: Array in sim.events:
		client.apply(ev.duplicate(true))
		if ev[0] == "over":
			count += 1
		if ev[0] == "fx" and ev[1] == "struct_hit" and ev[3] == stone.id and ev[4] is String \
				and ev[4] not in ["orc", "wyvern"]:
			return false
	var late := GameState.new(WorldMap.new(7))
	late.unpack_full(st.pack_full())
	if count != 1 or client.over != "defeat" or late.over != "defeat" or client.sanctuary.hp != 0.0 \
			or client.get("fall_report") != report or late.get("fall_report") != report:
		return false
	client.apply(["over", "defeat"])
	if not client.get("fall_report").is_empty():
		return false
	var lines := _fall_lines(late)
	return lines.slice(2) == ["Урон по Камню за ночь", "429,5",
		"Взрыв сапёра", "240", "Тролль (валун)", "60", "Огненный дракон", "40", "Ледяной дракон", "36",
		"Остальные", "53,5", "Последний удар · Виверна"] and "1:05" in lines[1] and _fall_after_dawn(rock)


func _fall_lines(state: GameState) -> Array[String]:
	# До первого кадра нет viewport. Собираем только саму сводку и меряем текст шрифтом игры.
	var view: Script = Hud
	var box: VBoxContainer = view.call("fall_summary", state)
	var lines: Array[String] = []
	var width := 0.0
	var height := 0.0
	var column := 0.0
	for label: Label in box.find_children("*", "Label", true, false):
		lines.append(label.text)
		var font_size := label.get_theme_font_size("font_size")
		var size := ThemeDB.fallback_font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		if label.get_parent() is GridContainer and label.get_index() % 2 == 1:
			width = maxf(width, column + 8 + size.x)
		else:
			column = size.x
			width = maxf(width, size.x)
			height += size.y
	box.free()
	print("  сводка, текст %.0f × %.0f " % [width, height], lines)
	if width > 450 or height > 300:
		return []
	return lines


## Последнее попадание днём не меняет ночную сумму и не затирает уже розданный отчёт рассвета.
func _fall_after_dawn(rock: GameState.Shot) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var stone := st.sanctuary
	st.apply(["phase", "night", 1, 0.0])
	stone.hp = 10.0
	sim._damage_struct(stone, 3.334, stone.pos, "orc")
	sim._damage_struct(stone, 1.334, stone.pos, "goblin")
	st.night_time = Defs.NIGHT_MIN + 1.0
	sim._tick_phase(Defs.TICK)
	var dawn := st.night_report.duplicate(true)
	sim._land(rock)
	var lines := _fall_lines(st)
	return st.over == "defeat" and not dawn.is_empty() and dawn == st.night_report \
		and lines.slice(2) == ["Урон по Камню за ночь 1", "4,67", "Орк", "3,33", "Гоблин", "1,34",
			"Последний удар · Вражеский валун"]


## Добивание и помощь считаются по разным героям, даже если номера бойца и героя совпали.
func _hero_xp() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var man := sim._spawn_soldier(_army_arm(st), "swordsman")
	var r := sim.add_hero(man.id, "hero_red")
	var k := sim.add_hero(42)
	var e := _plant(sim, "orc", k.pos)
	for id in [k.id, r.id, k.id, r.id]:
		sim._damage_enemy(e, 1.0, "arrow", id)
	sim._damage_enemy(e, e.hp, "sword", k.id)
	sim._damage_enemy(e, 99.0, "sword", k.id)
	print("  добивание и помощь: ", k.get("xp"), " / ", r.get("xp"))
	if k.get("xp") != 10 or r.get("xp") != 5:
		return false
	e = _plant(sim, "orc", k.pos)
	sim._damage_enemy(e, 0.0, "sword", k.id)
	sim._damage_enemy(e, 1.0, "arrow", r.id)
	sim._garrison_hit(e, e.hp, "sword", man.id)
	e = _plant(sim, "siege_tower", k.pos)
	sim._damage_enemy(e, 1.0, "sword", k.id)
	sim._damage_enemy(e, e.hp, "siege")
	if k.get("xp") != 10 or r.get("xp") != 10 or man.kills != 1:
		return false
	# Веер ранит, круговой удар добивает. Номера владельцев должны дойти до цели.
	k.pos = Vector3(0, st.ground(0, 40), 40)
	r.pos = k.pos
	e = _plant(sim, "orc", k.pos + Vector3.BACK)
	e.hp = Defs.FAN_DAMAGE + Defs.SPIN_DAMAGE
	sim.command(r.id, ["ability", 1, e.pos])
	_fly_shots(sim, 0.3)
	sim.command(k.id, ["ability", 1, e.pos])
	sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
	return not e.alive and k.get("xp") == 20 and r.get("xp") == 15


func _hero_training() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(42)
	var other := sim.add_hero(9)
	var stock := st.stock.duplicate()
	sim.command(h.id, ["ability_up", 2, 0])
	if h.ability_levels != [1, 0, 0] or not st.has_method("ability_offer"):
		return false
	var locked: Dictionary = st.call("ability_offer", h, 2)
	var first: Dictionary = st.call("hero_progress", h)
	if first.floor != 0 or first.next != 40 or first.max or first.xp != 0 or first.points != 0:
		return false
	if locked.ok or locked.reason == "" or locked.cost != 1:
		return false
	for i in 89:
		var e := _plant(sim, "goblin", h.pos)
		sim._damage_enemy(e, e.hp, "sword", h.id)
		if i == 2 and h.get("level") != 1:
			return false
		if i == 3 and (h.get("level") != 2 or h.get("ability_points") != 1):
			return false
	var info: Dictionary = st.call("hero_progress", h)
	if info.max or info.level != 9 or info.points != 8 or info.floor != 880 or info.next != 1100:
		return false
	for bad: Array in [["ability_up"], ["ability_up", 2], ["ability_up", "2", 0], ["ability_up", 2, false],
			["ability_up", 0, 0], ["ability_up", 4, 0], ["ability_up", 2, 1], ["ability_up", 2, 0, 0]]:
		sim.command(h.id, bad)
	if h.get("ability_points") != 8 or h.ability_levels != [1, 0, 0]:
		return false
	for slot in [2, 2, 2, 3, 3, 3, 1, 1]:
		var offer: Dictionary = st.call("ability_offer", h, slot)
		var points: int = h.get("ability_points")
		if not offer.ok or offer.cmd != ["ability_up", slot, h.ability_levels[slot - 1]]:
			return false
		sim.command(h.id, offer.cmd)
		sim.command(h.id, offer.cmd)
		if h.get("ability_points") != points - 1 or not HeroTechniques.ready(h, slot):
			return false
		if h.ability_levels[slot - 1] == 3:
			sim.command(h.id, ["ability_up", slot, 3])
			var capped: Dictionary = st.call("ability_offer", h, slot)
			if not capped.max or capped.ok or capped.reason == "" or h.get("ability_points") != points - 1:
				return false
	print("  предел героя и ранги: ", info.level, " / ", h.ability_levels)
	return h.ability_levels == [3, 3, 3] and h.get("ability_points") == 0 and st.stock == stock \
		and other.ability_levels == [1, 0, 0] and other.get("xp") == 0


func _mastery_levels() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(42)
	var thresholds := [1100, 1350, 1625, 1925, 2250, 2600, 2975, 3375, 3800]
	for i in thresholds.size():
		var target: int = thresholds[i]
		sim._hero_xp(h, target - h.xp - 1)
		var before := st.hero_progress(h)
		if before.max or before.next != target or before.level != 9 + i or before.points != 8 or h.get("mastery_points") != i:
			return false
		sim._hero_xp(h, 1)
		var after := st.hero_progress(h)
		if after.floor != target or after.level != 10 + i or after.points != 8 or h.get("mastery_points") != i + 1:
			return false
	sim._hero_xp(h, 1000)
	var end := st.hero_progress(h)
	# За раз пересекаем границу двух видов очков. Старые очки можно тратить и после неё.
	var other := sim.add_hero(7)
	sim._hero_xp(other, 3800)
	sim.command(other.id, ["ability_up", 2, 0])
	print("  предел мастерства: ", end.level, ", очки приёмов и мастерства: ", end.points, " / ", h.get("mastery_points"))
	return end.max and end.level == 18 and end.floor == end.next and end.points == 8 and h.get("mastery_points") == 9 \
		and other.ability_points == 7 and other.ability_levels == [1, 1, 0] and other.get("mastery_points") == 9


func _mastery_buy(sim: Sim, h: GameState.Hero, key: String, count: int) -> bool:
	if not sim.st.has_method("mastery_offer"):
		return false
	for i in count:
		var offer: Dictionary = sim.st.call("mastery_offer", h, key)
		if not offer.ok:
			return false
		sim.command(h.id, offer.cmd)
		sim.command(h.id, offer.cmd)
	return true


func _mastery_health() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(42)
	sim._hero_xp(h, 3800)
	h.hp = 50.0
	if not _mastery_buy(sim, h, "health", 9):
		return false
	if h.get("mastery") != [9, 0, 0] or h.get("max_hp") != 174.0 or h.hp != 104.0:
		return false
	h.hp = 173.9
	sim._tick_heroes(1.0)
	if h.hp != 174.0:
		return false
	h.hp = 173.0
	h.attack_cd = 0.1
	var doctor := sim._spawn_soldier(_of_kind(st, "infirmary"), "doctor")
	doctor.pos = h.pos
	sim._doctor_tend(doctor)
	if h.hp != 174.0:
		return false
	h.hp = 30.0
	st.phase = "night"
	st.night_time = Defs.NIGHT_MIN
	sim._tick_phase(Defs.TICK)
	if h.hp != 174.0:
		return false
	sim._damage_hero(h, 999.0)
	sim._tick_heroes(h.respawn + Defs.TICK)
	return h.alive and h.hp == 174.0 and h.get("mastery_points") == 0


func _mastery_damage() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var man := sim._spawn_soldier(_army_arm(st), "swordsman")
	var h := sim.add_hero(man.id)
	var other := sim.add_hero(42)
	sim._hero_xp(h, 3800)
	if not _mastery_buy(sim, h, "damage", 9):
		return false
	h.pos = Vector3(0, st.ground(0, 40), 40)
	var e := _plant(sim, "orc", h.pos + Vector3.BACK)
	e.hp = 500.0
	sim._garrison_hit(e, 10.0, "sword", man.id)
	sim._damage_enemy(e, 10.0, "sword", other.id)
	if not _near(e.hp, 480.0):
		return false
	sim.command(h.id, ["atk", Vector3.BACK])
	sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
	if not _near(480.0 - e.hp, Defs.SWORD_DMG * 1.36):
		return false
	var before := e.hp
	sim.command(h.id, ["shoot", Vector3.BACK])
	_fly_shots(sim, 0.3)
	if not _near(before - e.hp, Defs.BOLT_DMG * 1.36):
		return false
	before = e.hp
	sim.command(h.id, ["ability", 1, e.pos])
	sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
	if not _near(before - e.hp, Defs.SPIN_DAMAGE * 1.36):
		return false
	var tree := _work_face(st, h, "tree")
	if tree == null:
		return false
	var left := tree.left
	sim.command(h.id, ["atk", Vector3.LEFT])
	sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
	return tree.left == left - 1 and h.carry.wood == 5


func _mastery_recovery() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	for id in [42, 7]:
		var h := sim.add_hero(id)
		h.pos = Vector3(0, st.ground(0, 40), 40)
		sim._hero_xp(h, 3800)
		for slot in [2, 3]:
			sim.command(id, ["ability_up", slot, 0])
		sim.command(id, ["ability", 1, h.pos + Vector3.BACK])
		var first := HeroTechniques.cooldown(h.look, 1)
		if not _mastery_buy(sim, h, "recovery", 9) or not is_equal_approx(h.ability_cd[0], first):
			return false
		sim._tick_heroes(first)
		for slot in [1, 2, 3]:
			sim.command(id, ["ability", slot, h.pos + Vector3.BACK * 3.0])
			var base := HeroTechniques.cooldown(h.look, slot)
			if not is_equal_approx(h.ability_cd[slot - 1], base / 1.54):
				return false
			sim._tick_heroes(base)
	return true


func _mastery_offers() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(42)
	if not st.has_method("mastery_offer") or not st.call("mastery_offer", h, "speed").is_empty():
		return false
	var locked: Dictionary = st.call("mastery_offer", h, "health")
	if locked.ok or locked.reason == "" or st.hero_progress(h).mastery_points != 0:
		return false
	var stock := st.stock.duplicate()
	sim._hero_xp(h, 3800)
	for bad: Array in [["mastery"], ["mastery", "health"], ["mastery", 0, 0], ["mastery", "health", false],
			["mastery", "health", -1], ["mastery", "health", 1], ["mastery", "speed", 0], ["mastery", "damage", 0, 0]]:
		sim.command(h.id, bad)
	var steps := {"health": 5, "damage": 4, "recovery": 6}
	for key: String in steps:
		for rank in 3:
			var offer: Dictionary = st.call("mastery_offer", h, key)
			if not offer.ok or offer.reason != "" or offer.title == "" or offer.cmd != ["mastery", key, rank]:
				return false
			if offer.rank != rank or offer.step != steps[key] or offer.bonus != rank * int(steps[key]):
				return false
			if not _mastery_buy(sim, h, key, 1):
				return false
	var spent: Dictionary = st.call("mastery_offer", h, "recovery")
	return not spent.ok and spent.reason != "" and spent.bonus == 18 and h.get("mastery") == [3, 3, 3] \
		and st.hero_progress(h).mastery_points == 0 and h.ability_points == 8 and st.stock == stock


func _mastery_net() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(42, "hero_red")
	sim._hero_xp(h, 1925)
	if not _mastery_buy(sim, h, "health", 1):
		return false
	var client := GameState.new(WorldMap.new(7))
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	var mine: GameState.Hero = client.heroes[h.id]
	if mine.get("max_hp") != 126.0 or mine.hp != 126.0 or mine.get("mastery_points") != 3 or mine.get("mastery") != [1, 0, 0]:
		return false
	var row := HeroTechniques.pack(h)
	if not _mastery_buy(sim, h, "damage", 1) or not _mastery_buy(sim, h, "recovery", 1):
		return false
	var copy := GameState.Hero.new()
	HeroTechniques.unpack(copy, row)
	if copy.get("mastery") != [1, 0, 0]:
		return false
	HeroTechniques.unpack(copy, row.slice(0, 14))
	if copy.get("mastery") != [0, 0, 0] or copy.get("mastery_points") != 0 or copy.get("max_hp") != Defs.HERO_HP:
		return false
	var buy: Dictionary = st.call("mastery_offer", h, "health")
	h.mount = 0
	sim.command(h.id, buy.cmd)
	h.mount = -1
	sim._damage_hero(h, 999.0)
	sim.command(h.id, buy.cmd)
	for packet in st.pack_dynamic():
		client.unpack_dynamic(bytes_to_var(var_to_bytes(packet)), h.id)
	if mine.alive or mine.hp != 0.0 or mine.get("mastery") != [1, 1, 1] or mine.get("mastery_points") != 1:
		return false
	sim._tick_heroes(h.respawn + Defs.TICK)
	sim.remove_hero(h.id)
	var back := sim.add_hero(9, h.look)
	if back.get("mastery") != [1, 1, 1] or back.get("mastery_points") != 1 or back.get("max_hp") != 126.0:
		return false
	sim.command(back.id, buy.cmd)
	return back.get("mastery") == [2, 1, 1] and back.get("mastery_points") == 0 and h.get("mastery") == [1, 1, 1]


func _magic_buy() -> bool:
	var pack := _forge_arms_world()
	var sim: Sim = pack.sim
	var st: GameState = pack.st
	var h: GameState.Hero = pack.hero
	var other := sim.add_hero(9)
	other.pos = h.pos
	st.stock.crystal = 26
	var opts := st.options_for(h)
	if not opts.has("enchants") or not opts.has("hero_gear") or opts.has("spells"):
		return false
	var fire: Dictionary = opts.enchants.fire
	if not fire.ok or fire.selected or fire.cmd != ["magic_buy", "fire", st.day] or fire.cost != {"crystal": 5}:
		return false
	sim.command(h.id, fire.cmd)
	sim.command(h.id, fire.cmd)
	sim.command(h.id, opts.enchants.ice.cmd)
	opts = st.options_for(h)
	if not opts.enchants.fire.selected or opts.enchants.fire.ok or opts.enchants.ice.ok or opts.enchants.ice.reason == "":
		return false
	if h.get("enchant") != "fire" or other.get("enchant") != "" or st.stock.crystal != 21:
		return false
	h.pos = st.sanctuary.pos
	opts = st.options_for(h)
	if not opts.has("spells") or opts.has("enchants") or opts.has("use"):
		return false
	var meteor: Dictionary = opts.spells.meteor
	if not meteor.ok or meteor.cost != {"crystal": 8} or meteor.cmd != ["magic_buy", "meteor", st.day]:
		return false
	for offer: Dictionary in [fire, opts.spells.heal, meteor]:
		if offer.reason != "" or offer.title == "" or offer.text == "":
			return false
	st.sanctuary.hp -= 10.0
	opts = st.options_for(h)
	if opts.use.what != "heal" or not opts.spells.heal.ok:
		return false
	sim.command(h.id, ["use"])
	if st.sanctuary.hp != st.sanctuary.max_hp or st.stock.crystal != 20 or h.get("spell") != "":
		return false
	sim.command(h.id, meteor.cmd)
	sim.command(h.id, meteor.cmd)
	sim.command(h.id, opts.spells.heal.cmd)
	st.apply(["phase", "night", st.day, 0.0])
	sim.command(other.id, ["magic_buy", "ice", st.day])
	other.pos = h.pos
	sim.command(other.id, opts.spells.heal.cmd)
	return h.get("spell") == "meteor" and other.get("spell") == "" and other.get("enchant") == "ice" \
		and st.stock.crystal == 7 and st.options_for(h).spells.meteor.selected and not st.options_for(other).spells.heal.ok


func _magic_buy_blocked() -> bool:
	var pack := _forge_arms_world()
	var sim: Sim = pack.sim
	var st: GameState = pack.st
	var h: GameState.Hero = pack.hero
	st.stock.crystal = 30
	for bad: Array in [["magic_buy"], ["magic_buy", "ice"], ["magic_buy", 1, st.day], ["magic_buy", "foo", st.day],
			["magic_buy", "fire", true], ["magic_buy", "fire", st.day + 1], ["magic_buy", "ice", st.day, 9]]:
		sim.command(h.id, bad)
	for key: String in ["ice", "heal"]:
		var shop: GameState.Struct = pack.forge if key == "ice" else st.sanctuary
		var cmd := ["magic_buy", key, st.day]
		h.pos = Vector3(80, 0, 0)
		sim.command(h.id, cmd)
		h.pos = shop.pos
		shop.hp = 0.0
		sim.command(h.id, cmd)
		shop.hp = shop.max_hp
		shop.built = false
		sim.command(h.id, cmd)
		shop.built = true
		h.mount = 0
		sim.command(h.id, cmd)
		h.mount = -1
		h.alive = false
		sim.command(h.id, cmd)
		h.alive = true
		st.over = "lost"
		sim.command(h.id, cmd)
		st.over = ""
		if st.stock.crystal != 30:
			return false
		st.stock.crystal = 4 if key == "ice" else 7
		sim.command(h.id, cmd)
		if st.stock.crystal != (4 if key == "ice" else 7):
			return false
		st.stock.crystal = 30
	st.phase = "night"
	sim.command(h.id, ["magic_buy", "heal", st.day])
	return h.get("spell") == "" and h.get("enchant") == "" and st.stock.crystal == 30


func _magic_hits() -> bool:
	var pack := _forge_arms_world()
	var sim: Sim = pack.sim
	var st: GameState = pack.st
	var h: GameState.Hero = pack.hero
	var other := sim.add_hero(9)
	other.pos = h.pos
	st.stock.crystal = 10
	sim.command(h.id, ["magic_buy", "fire", st.day])
	sim.command(other.id, ["magic_buy", "ice", st.day])
	h.pos = Vector3(0, st.ground(0, 40), 40)
	other.pos = h.pos
	var e := _plant(sim, "ogre", h.pos + Vector3.BACK * 2.0)
	var near := _plant(sim, "orc", e.pos + Vector3.BACK * 2.0)
	var far := _plant(sim, "orc", e.pos + Vector3.RIGHT * 10.0)
	for hero: GameState.Hero in [h, other]:
		for attack: String in ["atk", "shoot"]:
			var before := near.hp
			e.slow = 0.0
			sim.events.clear()
			sim.command(hero.id, [attack, Vector3.BACK])
			sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
			_fly_shots(sim, 0.3)
			if hero == h:
				if near.hp >= before or e.slow > 0.0 or far.hp < far.max_hp:
					return false
			elif near.hp != before or e.slow <= 0.0 or sim._slow_mul(e) >= 1.0 or near.slow > 0.0:
				return false
			if not sim.events.any(func(ev: Array) -> bool: return ev[0] == "fx" and ev[1] == "magic" and ev[3] == hero.get("enchant")):
				return false
	# Удар по кругу и веер задевают цель, но не переносят на неё чары.
	e.slow = 0.0
	sim.events.clear()
	for hero: GameState.Hero in [other, h]:
		var hp := e.hp
		sim.command(hero.id, ["ability", 1, e.pos])
		sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
		_fly_shots(sim, 0.3)
		if e.hp >= hp or e.slow > 0.0:
			return false
	return not sim.events.any(func(ev: Array) -> bool: return ev[0] == "fx" and ev[1] == "magic")


func _magic_meteor() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = st.sanctuary.pos
	st.stock.crystal = 16
	sim.command(h.id, ["magic_buy", "meteor", st.day])
	if h.get("spell") != "meteor" or st.call("can_cast_spell", h):
		return false
	var at := Vector3(0, st.ground(0, 20), 20)
	var cast := ["spell", at + Vector3.UP * 1000.0, st.day]
	if not st.has_method("spell_target_visible") or st.call("spell_target_visible", at):
		return false
	sim.command(h.id, cast)
	st.phase = "night"
	var ally := sim.add_hero(9)
	ally.pos = Vector3(100, 0, 0)
	if not st.call("spell_target_visible", ally.pos) or st.call("spell_target_visible", Vector3(100, 0, 100)):
		return false
	for bad: Array in [["spell"], ["spell", at], ["spell", 0, st.day], ["spell", at, true], ["spell", at, st.day - 1],
			["spell", at, st.day, 0], ["spell", Vector3(NAN, 0, 0), st.day], ["spell", Vector3(0, INF, 0), st.day],
			["spell", Vector3(100, 0, 100), st.day]]:
		sim.command(h.id, bad)
	# За краем у героя ещё есть обзор. Одной проверки тумана недостаточно.
	h.pos = Vector3(Defs.HALF - 1.0, 0, 0)
	sim.command(h.id, ["spell", Vector3(Defs.HALF + 1.0, 0, 0), st.day])
	h.pos = st.sanctuary.pos
	h.mount = 0
	sim.command(h.id, cast)
	h.mount = -1
	h.alive = false
	sim.command(h.id, cast)
	h.alive = true
	h.ability_lock = 0.2
	sim.command(h.id, cast)
	h.ability_lock = 0.0
	h.dodge_left = 0.2
	sim.command(h.id, cast)
	h.dodge_left = 0.0
	h.swing = 0.1
	sim.command(h.id, cast)
	h.swing = -1.0
	if not st.call("can_cast_spell", h) or h.get("spell_spent"):
		return false
	var e := _plant(sim, "ogre", at)
	var nearby := _plant(sim, "goblin", at + Vector3.RIGHT * 2.0)
	var far := _plant(sim, "orc", at + Vector3.LEFT * 20.0)
	sim.events.clear()
	sim.command(h.id, cast)
	var hp := e.hp
	sim.command(h.id, cast)
	sim.command(h.id, ["magic_buy", "heal", st.day])
	return hp < e.max_hp and e.hp == hp and not nearby.alive and far.hp == far.max_hp and h.xp > 0 \
		and h.get("spell_spent") and not st.call("can_cast_spell", h) and st.stock.crystal == 8 \
		and sim.events.count(["fx", "magic", at, "meteor", 8.0]) == 1


func _magic_heal() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var other := sim.add_hero(9)
	st.stock.crystal = 8
	h.pos = st.sanctuary.pos
	sim.command(h.id, ["magic_buy", "heal", st.day])
	st.phase = "night"
	var yard := _army_arm(st)
	var man := sim._spawn_soldier(yard, "swordsman")
	var worker := sim._spawn_soldier(_of_kind(st, "hut"), "worker")
	var dead := sim._spawn_soldier(yard, "swordsman")
	var far := sim._spawn_soldier(yard, "swordsman")
	other.pos = h.pos
	man.pos = h.pos
	worker.pos = h.pos
	dead.pos = h.pos
	far.pos = h.pos + Vector3.RIGHT * 20.0
	sim._damage_soldier(dead, dead.hp)
	h.hp -= 5.0
	other.hp = 1.0
	man.hp = 1.0
	worker.hp = 1.0
	far.hp = 1.0
	st.sanctuary.hp -= 10.0
	sim.command(h.id, ["spell", h.pos, st.day])
	return h.hp == h.max_hp and other.hp > 1.0 and man.hp > 1.0 and man.hp <= man.max_hp \
		and worker.hp == 1.0 and dead.hp == 0.0 and not dead.alive and far.hp == 1.0 \
		and st.sanctuary.hp == st.sanctuary.max_hp - 10.0 and h.get("spell_spent") and not other.get("spell_spent")


func _magic_net() -> bool:
	var pack := _forge_arms_world()
	var sim: Sim = pack.sim
	var st: GameState = pack.st
	var h: GameState.Hero = pack.hero
	var other := sim.add_hero(9)
	st.stock.crystal = 40
	var live := GameState.new(st.map)
	live.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	sim.events.clear()
	var old := ["magic_buy", "fire", st.day]
	sim.command(h.id, old)
	h.pos = st.sanctuary.pos
	other.pos = h.pos
	sim.command(h.id, ["magic_buy", "heal", st.day])
	sim.command(other.id, ["magic_buy", "meteor", st.day])
	sim._emit(["phase", "night", st.day, 0.0])
	for ev in sim.events:
		live.apply(bytes_to_var(var_to_bytes(ev)))
	if live.stock.crystal != 19 or live.heroes[h.id].get("enchant") != "fire" or not live.call("can_cast_spell", live.heroes[h.id]):
		return false
	var charged := st.pack_dynamic()
	sim.events.clear()
	var client := GameState.new(st.map)
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	var mine: GameState.Hero = client.heroes[h.id]
	if mine.get("enchant") != "fire" or mine.get("spell") != "heal" or mine.get("spell_spent"):
		return false
	sim.command(h.id, ["spell", h.pos, st.day])
	for ev in sim.events:
		live.apply(ev)
	for packet in charged:
		live.unpack_dynamic(packet, h.id)
	if not live.heroes[h.id].get("spell_spent"):
		return false
	for packet in st.pack_dynamic():
		client.unpack_dynamic(bytes_to_var(var_to_bytes(packet)), h.id)
	if not mine.get("spell_spent") or client.heroes[other.id].get("spell") != "meteor":
		return false
	sim.remove_hero(h.id)
	h = sim.add_hero(3, h.look)
	if not h.get("spell_spent") or h.get("enchant") != "fire":
		return false
	sim.remove_hero(other.id)
	var delayed := st.pack_dynamic()
	sim.events.clear()
	st.night_time = Defs.NIGHT_MIN
	sim._tick_phase(Defs.TICK)
	for ev in sim.events:
		client.apply(ev)
	for packet in delayed:
		client.unpack_dynamic(packet, h.id)
	other = sim.add_hero(7, other.look)
	h.pos = pack.forge.pos
	sim.command(h.id, old)
	if st.day != 2 or st.stock.crystal != 19 or other.get("spell") != "":
		return false
	for hero: GameState.Hero in [h, client.heroes[h.id]]:
		if hero.get("enchant") != "" or hero.get("spell") != "" or hero.get("spell_spent"):
			return false
	sim.command(h.id, ["magic_buy", "ice", st.day])
	return h.get("enchant") == "ice" and st.stock.crystal == 14


func _hero_gear_buy() -> bool:
	var pack := _forge_arms_world()
	var sim: Sim = pack.sim
	var st: GameState = pack.st
	var h: GameState.Hero = pack.hero
	var forge: GameState.Struct = pack.forge
	var r := sim.add_hero(9)
	r.pos = h.pos
	var opts := st.options_for(h)
	if not opts.has("hero_gear") or not opts.has("forge_arms") or not opts.has("upgrade"):
		return false
	var offer: Dictionary = opts.hero_gear.blade
	if offer.cost != {"wood": 20, "iron": 12} or offer.cmd != ["hero_gear", "blade"]:
		return false
	if not offer.ok or opts.hero_gear.size() != 2 or not opts.hero_gear.has("shield") or not st.call("hero_gear_offer", h, "speed").is_empty():
		return false
	var before := st.stock.duplicate()
	for bad: Array in [["hero_gear"], ["hero_gear", 1], ["hero_gear", "speed"], ["hero_gear", "blade", r.id]]:
		sim.command(h.id, bad)
	h.pos += Vector3.RIGHT * 20.0
	sim.command(h.id, offer.cmd)
	h.pos = r.pos
	forge.hp = 0.0
	sim.command(h.id, offer.cmd)
	forge.hp = forge.max_hp
	forge.built = false
	sim.command(h.id, offer.cmd)
	forge.built = true
	h.mount = 0
	sim.command(h.id, offer.cmd)
	h.mount = -1
	st.over = "lost"
	sim.command(h.id, offer.cmd)
	st.over = ""
	if h.get("gear") != "" or st.stock != before:
		return false
	st.stock = {"wood": 20, "iron": 12, "stone": 0, "crystal": 0}
	var speed: Dictionary = st.options_for(r).hero_gear.speed
	sim.events.clear()
	sim.command(h.id, offer.cmd)
	sim.command(r.id, speed.cmd)
	var short: Dictionary = st.call("hero_gear_offer", r, "speed")
	if not speed.ok or short.ok or short.reason == "" or r.get("gear") != "" or st.stock.wood != 0 or st.stock.iron != 0:
		return false
	if not sim.events.has(["stock", st.stock]) or h.get("gear") != "blade":
		return false
	st.stock = before.duplicate()
	sim.command(h.id, offer.cmd)
	var selected: Dictionary = st.call("hero_gear_offer", h, "blade")
	if st.stock != before or h.get("gear") != "blade" or selected.ok or not selected.selected:
		return false
	# Смена и возврат каждый раз оплачиваются целиком. Повторный клик бесплатен.
	for pick: String in ["shield", "blade"]:
		var change: Dictionary = st.hero_gear_offer(h, pick)
		if not change.ok or change.selected:
			return false
		sim.command(h.id, change.cmd)
		sim.command(h.id, change.cmd)
		before.wood -= 20
		before.iron -= 12
		if h.gear != pick or st.stock != before or r.gear != "":
			return false
	sim.command(r.id, speed.cmd)
	sim.command(h.id, ["upgrade"])
	sim.command(r.id, ["forge_arms", "bow"])
	return r.get("gear") == "speed" and st.knives() and st.forge_bow == 1 and h.get("ability_points") == 0


func _hero_gear_effects() -> bool:
	for shield: bool in [true, false]:
		var pack := _forge_arms_world()
		var sim: Sim = pack.sim
		var h: GameState.Hero = pack.hero
		var r := sim.add_hero(7)
		r.pos = h.pos
		sim.command(h.id, ["hero_gear", "shield" if shield else "blade"])
		sim.command(r.id, ["hero_gear", "speed" if shield else "power"])
		sim._damage_hero(h, 50.0)
		sim._damage_hero(r, 50.0)
		if not _near(h.hp, Defs.HERO_HP - (40.0 if shield else 50.0)) or not _near(r.hp, Defs.HERO_HP - 50.0):
			return false
		h.pos = Vector3(0, 0, 40)
		h.pos.y = sim.st.ground(h.pos.x, h.pos.z)
		var e := _plant(sim, "orc", h.pos + Vector3.BACK)
		e.hp = 200.0
		sim.command(h.id, ["atk", Vector3.BACK])
		sim._tick_heroes(Defs.SWING_DELAY + Defs.TICK)
		if not _near(200.0 - e.hp, Defs.SWORD_DMG * Defs.FORGE_DMG_MUL * (1.0 if shield else 1.25)):
			return false
		sim.command(r.id, ["shoot", Vector3.BACK])
		var shot: GameState.Shot = sim.st.shots.values()[0]
		if not _near(shot.dmg, Defs.BOLT_DMG * Defs.FORGE_DMG_MUL * (1.0 if shield else 1.25)):
			return false
		# Так же поступает местное управление сразу после отправки команды.
		r.shoot_cd = Defs.BOLT_CD
		if not is_equal_approx(r.shoot_cd, Defs.BOLT_CD * (0.8 if shield else 1.0)):
			return false
	return true


func _hero_growth_net() -> bool:
	var pack := _forge_arms_world()
	var sim: Sim = pack.sim
	var st: GameState = pack.st
	var h: GameState.Hero = pack.hero
	var r := sim.add_hero(7)
	r.pos = h.pos
	for i in 10:
		var e := _plant(sim, "orc", h.pos)
		sim._damage_enemy(e, 1.0, "sword", h.id)
		sim._damage_enemy(e, e.hp, "arrow", r.id)
	sim.command(r.id, ["ability_up", 3, 0])
	sim.command(h.id, ["hero_gear", "shield"])
	sim._damage_hero(r, 999.0)
	sim.command(r.id, ["ability_up", 2, 0])
	sim.command(r.id, ["hero_gear", "speed"])
	if r.get("gear") != "" or r.ability_levels != [1, 0, 1]:
		return false
	var client := GameState.new(WorldMap.new(7))
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	var mine: GameState.Hero = client.heroes[r.id]
	if mine.alive or mine.get("xp") != 100 or mine.get("level") != 3 or mine.get("ability_points") != 1 or mine.ability_levels != [1, 0, 1]:
		return false
	sim._tick_heroes(r.respawn + Defs.TICK)
	r.pos = h.pos
	sim.command(r.id, ["hero_gear", "power"])
	sim.command(h.id, ["ability_up", 1, 1])
	if mine.get("gear") != "" or client.heroes[h.id].ability_levels != [1, 0, 0]:
		return false
	for packet in st.pack_dynamic():
		client.unpack_dynamic(bytes_to_var(var_to_bytes(packet)), r.id)
	var remote: GameState.Hero = client.heroes[h.id]
	if not mine.alive or mine.get("gear") != "power" or mine.get("ability_points") != 1 or remote.get("gear") != "shield" \
			or remote.get("xp") != 50 or remote.ability_levels != [2, 0, 0] or remote.get("ability_points") != 0:
		return false
	# Снаряжение и остаток очков сохраняются после гибели и даже при потере кузницы.
	pack.forge.hp = 0.0
	sim._damage_hero(r, 999.0)
	sim._tick_heroes(r.respawn + Defs.TICK)
	if not r.alive or r.get("gear") != "power" or r.get("ability_points") != 1:
		return false
	sim.remove_hero(r.id)
	var back := sim.add_hero(18)
	client = GameState.new(WorldMap.new(7))
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	mine = client.heroes[back.id]
	if mine.get("gear") != "power" or mine.get("xp") != 100 or mine.get("ability_points") != 1 or mine.ability_levels != [1, 0, 1]:
		return false
	var before := st.stock.duplicate()
	pack.forge.hp = pack.forge.max_hp
	back.pos = h.pos
	sim.command(back.id, ["hero_gear", "power"])
	sim.command(back.id, ["ability_up", 3, 0])
	if back.get("gear") != "power" or st.stock != before or back.get("ability_points") != 1:
		return false
	var fresh := Sim.new(GameState.new(WorldMap.new(7)), 7).add_hero(18, "hero_red")
	return fresh.get("xp") == 0 and fresh.get("level") == 1 and fresh.get("ability_points") == 0 and fresh.get("gear") == "" and fresh.ability_levels == [1, 0, 0]


## Прежняя запись с мешком-словарём и приёмами в хвосте. Сверяем все передаваемые поля.
func _old_hero_row(h: GameState.Hero) -> Array:
	return [h.id, h.slot, h.pos, h.yaw, h.moving, h.hp, h.alive, h.respawn, h.carry, h.mount,
		h.aim, h.act, h.act_seq, h.attack_cd, h.shoot_cd, h.dodge_cd, h.dodge_left, h.working,
		h.slow, h.slow_mul, h.look, HeroTechniques.pack(h)]


func _hero_snapshot() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var knight := sim.add_hero(1)
	var ranger := sim.add_hero(123456789)
	var start := var_to_bytes(st.pack_dynamic()[0]).size()
	# На карте остаются обычные обитатели старта. Без волны и летящих снарядов.
	var forge := _of_kind(st, "forge")
	var store := _of_kind(st, "storehouse")
	for building: GameState.Struct in [forge, store]:
		building.built = true
		building.hp = building.max_hp
	st.stock.wood = 100
	st.stock.iron = 100
	for h: GameState.Hero in [knight, ranger]:
		h.pos = forge.pos
		h.xp = Defs.HERO_LEVEL_XP.back()
		h.ability_points = (Defs.HERO_TRAINING_LIMIT - 1) * Defs.HERO_POINTS_PER_LEVEL
		var gear := "shield" if h == knight else "power"
		sim.command(h.id, ["hero_gear", gear])
		for slot in [2, 3, 1, 3, 3, 2]:
			sim.command(h.id, ["ability_up", slot, h.ability_levels[slot - 1]])
		if h.gear != gear or h.ability_levels != [2, 2, 3] or h.ability_points != 2:
			return false
		h.pos = Vector3(3.125 + h.slot, 0, 40)
		h.pos.y = st.ground(h.pos.x, h.pos.z)
		h.aim = h.pos + Vector3(1.3, 0, -2.7)
		h.carry = {"wood": 31 - h.slot, "stone": 15, "iron": 10 + h.slot, "crystal": 4, "food": 0}
		sim.command(h.id, ["ability", 3, h.aim])
		h.ability_cd[0] = 1.0 / 3.0
		h.ability_cd[1] = PI + h.slot
		h.hp -= 1.0 / (7 + h.slot)
	sim._tick_heroes(Defs.TICK)
	if knight.carried() != st.carry_cap() or ranger.carried() != st.carry_cap():
		return false
	if knight.aura_left <= 0.0 or ranger.rain_left <= 0.0 or not st.shots.is_empty():
		return false
	var packet: Array = st.pack_dynamic()[0]
	var active := var_to_bytes(packet).size()
	print("  снимок двоих: старт %d, полные мешки, экипировка и приёмы %d байт" % [start, active])
	var client := GameState.new(WorldMap.new(7))
	for legacy in [false, true]:
		client.heroes.clear()
		if legacy:
			packet[6] = [_old_hero_row(knight), _old_hero_row(ranger)]
		client.unpack_dynamic(bytes_to_var(var_to_bytes(packet)), -1)
		for h: GameState.Hero in [knight, ranger]:
			var copy: GameState.Hero = client.heroes.get(h.id)
			if copy == null or var_to_bytes(_old_hero_row(copy)) != var_to_bytes(_old_hero_row(h)):
				print("  потеря данных героя %d, прежняя запись %s" % [h.id, legacy])
				return false
	# Проверяем обе длины записи приёмов до применения правил конкретной версии игры.
	var rows := [_old_hero_row(knight), _old_hero_row(ranger)]
	var mastery: Array[int] = [9, 0, 7]
	rows[0][21] = rows[0][21].slice(0, 14)
	rows[1][21] = rows[1][21].slice(0, 14) + [9, mastery]
	var encoded: Variant = GameState._encode_heroes(rows)
	if var_to_bytes(GameState._decode_heroes(bytes_to_var(var_to_bytes(encoded)))) != var_to_bytes(rows):
		return false
	# Запас на расширение правил: новый ключ, другие пределы, счётчики за 32 бита.
	knight.carry["salt"] = 300
	knight.xp = (1 << 40) + 1
	knight.gear = "new_gear"
	knight.ability_points = 256
	knight.ability_levels[0] = 4
	client.unpack_dynamic(bytes_to_var(var_to_bytes(st.pack_dynamic()[0])), -1)
	if var_to_bytes(_old_hero_row(client.heroes[knight.id])) != var_to_bytes(_old_hero_row(knight)):
		return false
	# Оставляем место под служебные поля при MTU 1392.
	return maxi(start, active) <= 1280


func _hero_techniques() -> bool:
	return preload("res://tools/techniques_test.gd").new().run()


func _auto_techniques() -> bool:
	const Auto := preload("res://scripts/core/auto_techniques.gd")
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(42, "hero_meshy")
	var r := sim.add_hero(7, "hero_red")
	var start := Vector3(1, st.ground(1, 41), 41)
	h.pos = start
	r.pos = start
	var a := sim.spawn_enemy("orc", start + Vector3.BACK * 3.0)
	var b := sim.spawn_enemy("orc", start + Vector3.FORWARD * 2.0)
	var c := sim.spawn_enemy("orc", start + Vector3.RIGHT)
	var pair: Array[GameState.Enemy] = [a, b]
	var one: Array[GameState.Enemy] = [a]
	var ok := Auto.choose(st, h, 0, pair).is_empty() and Auto.choose(st, h, 1, one).is_empty()
	ok = ok and Auto.choose(st, h, 2, one).is_empty()
	h.ability_cd[0] = 1.0
	ok = ok and Auto.choose(st, h, 1, pair).is_empty()
	h.ability_cd[0] = 0.0
	h.mount = 1
	ok = ok and Auto.choose(st, h, 1, pair).is_empty()
	h.mount = -1
	h.ability_levels = [1, 1, 1]
	r.ability_levels = [1, 1, 1]
	var before := HeroTechniques.pack(h)
	var cmd := Auto.choose(st, h, 1, pair)
	ok = ok and cmd.size() == 3 and cmd[0] == "ability" and cmd[1] == 1 and cmd[2] is Vector3
	ok = ok and HeroTechniques.pack(h) == before and h.pos == start and pair == [a, b]
	b.lift = Defs.SWORD_LIFT + 1.0
	ok = ok and Auto.choose(st, h, 1, pair).is_empty()
	b.lift = 0.0
	b.alive = false
	ok = ok and Auto.choose(st, h, 1, pair).is_empty()
	b.alive = true
	print("  маска, готовность, видимость и круговой удар: ", ok)

	var u := GameState.Soldier.new()
	u.pos = start
	u.kind = "swordsman"
	st.soldiers[u.id] = u
	var cry := Auto.choose(st, h, 4, one).is_empty()
	u.attack_t = 0.0
	cmd = Auto.choose(st, h, 4, one)
	cry = cry and cmd.size() == 3 and cmd[1] == 3 and Auto.choose(st, h, 4, []).is_empty()
	u.crew = 2
	cry = cry and Auto.choose(st, h, 4, one).is_empty()
	u.crew = -1
	u.kind = "worker"
	cry = cry and Auto.choose(st, h, 4, one).is_empty()
	print("  клич рядом с бойцом в бою: ", cry)

	var arrows := Auto.choose(st, r, 1, pair).is_empty()
	a.pos = start + Vector3(-1, 0, -12)
	b.pos = start + Vector3(1, 0, -12)
	c.pos = start + Vector3(0, 0, -13)
	var group: Array[GameState.Enemy] = [a, b, c]
	cmd = Auto.choose(st, r, 1, pair)
	arrows = arrows and cmd.size() == 3 and cmd[1] == 1 and cmd[2] in [a.pos, b.pos]
	arrows = arrows and Auto.choose(st, r, 4, pair).is_empty()
	cmd = Auto.choose(st, r, 4, group)
	arrows = arrows and cmd.size() == 3 and cmd[1] == 3 and cmd[2] in [a.pos, b.pos, c.pos]
	c.pos = start + Vector3.RIGHT * 12.0
	arrows = arrows and Auto.choose(st, r, 4, group).is_empty()
	print("  сектор веера и группа для дождя: ", arrows)

	var safe := true
	for hero: GameState.Hero in [h, r]:
		hero.pos = start
		a.pos = start + Vector3.BACK * 4.01
		safe = safe and Auto.choose(st, hero, 2, one, Vector3.BACK).is_empty()
		a.pos = start + Vector3.BACK * 4.0
		a.kind = "hauler"
		safe = safe and Auto.choose(st, hero, 2, one, Vector3.BACK).is_empty()
		a.kind = "orc"
		if hero == h:
			safe = safe and Auto.choose(st, h, 2, one, Vector3.FORWARD).is_empty()
			safe = safe and Auto.choose(st, h, 2, one, Vector3.LEFT).is_empty()
			a.pos.x += 0.2
			a.pos.z -= 0.5
			cmd = Auto.choose(st, h, 2, one, Vector3.BACK)
			safe = safe and not cmd.is_empty() and is_equal_approx(cmd[2].x, start.x)
			a.pos = start + Vector3.BACK * 4.0
		if hero == h and not Auto.choose(st, hero, 2, one).is_empty():
			print("  рывок со щитом начат без движения")
			return false
		cmd = Auto.choose(st, hero, 2, one, Vector3.BACK)
		safe = safe and cmd == ["ability", 2, a.pos] and hero.pos == start
		var sign_z := 1.0 if hero == h else -1.0
		var cell := WorldMap.cell_of(start.x, start.z + sign_z * 2.0)
		st.moat[cell] = 1
		safe = safe and Auto.choose(st, hero, 2, one, Vector3.BACK).is_empty()
		st.moat[cell] = 0
		b.pos = start + Vector3(0, 0, sign_z * 5.0)
		c.pos = b.pos + Vector3.RIGHT
		safe = safe and Auto.choose(st, hero, 2, group, Vector3.BACK).is_empty()
		a.lift = Defs.WALL_TOP
		safe = safe and Auto.choose(st, hero, 2, one, Vector3.BACK).is_empty()
		a.lift = 0.0
		hero.pos = Vector3(13, 0, 23)
		a.pos = Vector3(13, 0, 26.1)
		b.pos = Vector3(13, 0, 22)
		safe = safe and Auto.choose(st, hero, 2, one, Vector3.BACK).is_empty()
		safe = safe and Auto.choose(st, hero, 1, pair).is_empty()
		b.pos = Vector3(14, 0, 26.1)
		safe = safe and Auto.choose(st, hero, 1, pair).is_empty()
		hero.pos = start
		a.pos = start + Vector3.BACK * 2.0
		cmd = Auto.choose(st, hero, 2, one, Vector3.BACK)
		if cmd.is_empty():
			return false
		sim.command(hero.id, cmd)
		var expected := 2.0 if hero == h else -Defs.BACKSTEP_RANGE
		safe = safe and is_equal_approx(hero.pos.z, start.z + expected) and hero.ability_cd[1] > 0.0
	print("  угроза до 4 м, ров, толпа, высота и стена: ", safe)
	return ok and cry and arrows and safe


func _fly_shots(sim: Sim, seconds: float) -> void:
	var steps := int(round(seconds / Defs.TICK))
	for _i in steps:
		sim._tick_shots(Defs.TICK)


## Два попадания до добивания дают одну помощь. У добившего только остаток здоровья и убийство.
func _veteran_hits() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var lead := sim._spawn_soldier(yard, "commander")
	var man := sim._spawn_soldier(yard, "swordsman")
	var hero := sim.add_hero(man.id)
	var foe := _plant(sim, "orc", man.pos)
	lead.pos = man.pos
	lead.target = foe.id
	man.target = foe.id
	foe.hp = 45.5
	sim.events.clear()
	for i in 2:
		sim._soldier_hit(man, Defs.SOLDIERS[man.kind])
		sim._soldier_hit(lead, Defs.SOLDIERS[lead.kind])
	var first: bool = man.get("xp") == 27 and lead.get("xp") == 23 and man.get("kills") == 1 and lead.get("kills") == 0
	var quiet := not _fx_has(sim, "hero_kill")
	# Половина очка от добивания сохраняется. Герой с тем же номером не присваивает солдату свои удары.
	var other := _plant(sim, "orc", man.pos)
	other.hp = 28.5
	man.target = other.id
	for i in 2:
		sim._soldier_hit(man, Defs.SOLDIERS[man.kind])
	sim._damage_enemy(other, 50.0, "sword", hero.id)
	sim._damage_enemy(other, 50.0, "sword", hero.id)
	var assisted: bool = man.get("xp") == 60 and man.get("kills") == 1
	var last := _plant(sim, "orc", man.pos)
	last.hp = 0.5
	man.target = last.id
	sim._soldier_hit(man, Defs.SOLDIERS[man.kind])
	print("  личный счёт мечника и командира: ", man.get("xp"), " / ", lead.get("xp"))
	return first and quiet and assisted and _fx_has(sim, "hero_kill") and man.get("xp") == 61 and man.get("kills") == 2


func _veteran_support() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var doc := sim._spawn_soldier(_of_kind(st, "infirmary"), "doctor")
	var griffin := sim._spawn_soldier(_of_kind(st, "griffin_nest"), "griffin")
	var hero := sim.add_hero(1)
	hero.pos = doc.pos
	hero.attack_cd = 0.1
	hero.hp -= 2.5
	griffin.pos = doc.pos
	griffin.hp -= 3.5
	doc.hp -= 1.0
	sim._doctor_tend(doc)
	st.time += 10.0
	sim._doctor_tend(doc)
	var foe := _plant(sim, "orc", doc.pos)
	foe.hp = 3.0
	griffin.target = foe.id
	sim._griffin_hit(griffin, Defs.SOLDIERS[griffin.kind])
	print("  лечение доктора, добивание грифона: ", doc.get("xp"), " / ", griffin.get("xp"))
	return doc.get("xp") == 7 and doc.get("kills") == 0 and griffin.get("xp") == 3 and griffin.get("kills") == 1


func _veteran_shots() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bow := sim._spawn_soldier(_bow_arm(st), "archer")
	var mage := sim._spawn_soldier(_mage_arm(st), "mage")
	var gun := sim._spawn_soldier(_musket_arm(st), "musketeer")
	bow.pos = Vector3(0, st.ground(0, 14), 14)
	mage.pos = bow.pos
	gun.pos = bow.pos
	var knight := _plant(sim, "knight", Vector3(0, 0, 19))
	knight.hp = 18.0
	bow.target = knight.id
	mage.target = knight.id
	sim._loose_frost(mage, Defs.SOLDIERS[mage.kind])
	for i in 2:
		sim._loose_archer(bow, Defs.SOLDIERS[bow.kind])
	_fly_shots(sim, 1.0)
	var armor: bool = bow.get("xp") == 9 and mage.get("xp") == 0
	var orc := _plant(sim, "orc", Vector3(0, 0, 22))
	orc.hp = 4.0
	gun.target = knight.id
	sim._loose_musket(gun, Defs.SOLDIERS[gun.kind])
	_fly_shots(sim, 1.0)
	var pierced: bool = gun.get("xp") == 13 and gun.get("kills") == 2 and bow.get("xp") == 14 and mage.get("xp") == 5
	mage.aim_pos = orc.pos
	for i in 2:
		var extra := _plant(sim, "orc", orc.pos + Vector3.RIGHT * i)
		extra.hp = 6.0
	sim._loose_ball(mage, Defs.SOLDIERS[mage.kind])
	_fly_shots(sim, 1.0)
	print("  броня, пробивание, мороз и взрыв: ", armor, " / ", pierced, " / ", mage.get("xp"))
	return armor and pierced and mage.get("xp") == 17 and mage.get("kills") == 2


func _veteran_crew() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _bow_arm(st)
	var man := sim._spawn_soldier(yard, "archer")
	var relief := sim._spawn_soldier(yard, "archer")
	var hero := sim.add_hero(man.id)
	st.phase = "night"
	for weapon in ["ballista", "catapult"]:
		var tower := _crew_gate(st, weapon)
		var at := tower.pos + Vector3.BACK * (14.0 if weapon == "ballista" else 24.0)
		var foe := _plant(sim, "orc", at)
		foe.hp = 3.0
		sim._bind_crew(tower, man)
		sim.events.clear()
		sim._crew_weapon(man, tower)
		sim._release_crew(man)
		sim._bind_crew(tower, relief)
		_fly_shots(sim, 2.0)
		if foe.alive or _fx_has(sim, "hero_kill"):
			return false
		hero.mount = tower.id
		tower.cd = 0.0
		foe = _plant(sim, "orc", at)
		foe.hp = 3.0
		sim._fire(hero, foe.pos)
		_fly_shots(sim, 2.0)
		if foe.alive or not _fx_has(sim, "hero_kill"):
			return false
		sim._release_crew(relief)
	print("  выстрел до смены расчёта, сменщик: ", man.get("xp"), " / ", relief.get("xp"))
	return man.get("xp") == 6 and man.get("kills") == 2 and relief.get("xp") == 0 and relief.get("kills") == 0


func _veteran_nights() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var man := sim._spawn_soldier(yard, "swordsman")
	var doc := sim._spawn_soldier(_of_kind(st, "infirmary"), "doctor")
	var worker := sim._spawn_soldier(_of_kind(st, "hut"), "worker")
	sim._start_night()
	var late := sim._spawn_soldier(yard, "swordsman")
	var dusk: bool = man.get("nights") == 0
	sim._queue.clear()
	sim._tick_phase(Defs.NIGHT_MIN)
	var dawn: bool = man.get("nights") == 1 and doc.get("nights") == 1 and late.get("nights") == 0 and worker.get("nights") == 0
	st.day = Defs.NIGHTS
	sim._start_night()
	sim._damage_soldier(man, man.hp)
	var fresh := sim._spawn_soldier(yard, "swordsman")
	sim._queue.clear()
	sim._tick_phase(Defs.NIGHT_MIN)
	print("  рассвет и последняя ночь: ", dawn, " / ", st.over, " / ", doc.get("nights"))
	return dusk and dawn and st.over == "victory" and doc.get("nights") == 2 and man.get("nights") == 1 and late.get("nights") == 1 and fresh.get("nights") == 0


func _veteran_net() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var man := sim._spawn_soldier(yard, "swordsman")
	var base := man.max_hp
	var client := GameState.new(st.map)
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, 1)
	var foe := _plant(sim, "orc", man.pos)
	foe.hp = 199.0
	man.target = foe.id
	for i in 15:
		sim._soldier_hit(man, Defs.SOLDIERS[man.kind])
	if man.get("xp") != 199 or not man.has_method("veteran") or man.call("veteran") or man.max_hp != base:
		return false
	foe = _plant(sim, "orc", man.pos)
	foe.hp = 1.0
	man.target = foe.id
	sim._soldier_hit(man, Defs.SOLDIERS[man.kind])
	if not man.call("veteran") or not _near(man.max_hp, base * 1.05) or man.hp != base:
		return false
	foe = _plant(sim, "orc", man.pos)
	foe.hp = 15.0
	man.target = foe.id
	sim._soldier_hit(man, Defs.SOLDIERS[man.kind])
	sim._soldier_hit(man, Defs.SOLDIERS[man.kind])
	sim._start_night()
	sim._queue.clear()
	sim._tick_phase(Defs.NIGHT_MIN)
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, 1)
	for side: GameState in [st, client, late]:
		var seen = side.soldiers.get(man.id)
		if seen == null or not seen.veteran() or seen.kills != 3 or seen.xp != 215 or seen.nights != 1 or not _near(seen.max_hp, base * 1.05):
			return false
	sim._damage_soldier(man, man.hp)
	var recruit := sim._spawn_soldier(yard, "swordsman")
	# Только история ветерана удлиняет запись, сменщик идёт сразу за ним.
	if st._pack_soldiers().size() != 18 * 2 + 7:
		return false
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, 1)
	var back = client.soldiers.get(recruit.id)
	print("  ветеран у хоста и двух клиентов, максимум здоровья: ", man.max_hp, " / пополнение: ", recruit.max_hp)
	return back != null and back.id != man.id and not back.veteran() and back.kills == 0 and back.xp == 0 and back.nights == 0 and back.max_hp == base and client.soldiers[man.id].xp == 215


func _combo_hit_fx() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(0, st.ground(0, 50), 50)
	h.swing_dir = Vector3.BACK
	var high := _plant(sim, "orc", h.pos + Vector3.BACK)
	high.pos.y += Defs.SWORD_LIFT + 1.0
	h.combo = Defs.COMBO_DAMAGE.size()
	sim.events.clear()
	sim._sword_hit(h)
	var ok := _pass("недосягаемая цель без акцента", not _fx_has(sim, "combo_hit") and not _fx_has(sim, "hit"))

	var a := _plant(sim, "orc", h.pos + Vector3.BACK)
	var b := _plant(sim, "orc", h.pos + Vector3.BACK * 1.5)
	a.hp = 1000.0
	b.hp = 1000.0
	for step in range(1, Defs.COMBO_DAMAGE.size()):
		sim.events.clear()
		h.combo = step
		sim._sword_hit(h)
		ok = _pass("обычное попадание без акцента", _fx_has(sim, "hit") and not _fx_has(sim, "combo_hit")) and ok

	# Рядом с промахнувшимся героем в тот же тик попал мечник.
	sim.events.clear()
	h.combo = Defs.COMBO_DAMAGE.size()
	h.combo_left = Defs.COMBO_WINDOW - Defs.SWING_DELAY
	h.swing_dir = Vector3.FORWARD
	sim._sword_hit(h)
	var u := GameState.Soldier.new()
	u.kind = "swordsman"
	u.pos = h.pos
	u.target = a.id
	sim._soldier_hit(u, Defs.SOLDIERS[u.kind])
	var sfx := Sfx.new()
	sfx.st = st
	for ev: Array in sim.events:
		if ev[0] == "fx":
			sfx.on_fx(ev[1], ev[2], ev[3], ev[4])
	var pending: Dictionary = sfx._combat_pending.get("sword_flesh", {})
	var pitch := float(pending.get("pitch", 1.0))
	print("  мечник рядом с промахом героя: ", pitch)
	ok = _pass("мечник без акцента", not pending.is_empty() and is_equal_approx(pitch, 1.0) and not _fx_has(sim, "combo_hit")) and ok
	sfx.free()

	sim.events.clear()
	h.swing_dir = Vector3.BACK
	a.hp = 1.0
	sim._sword_hit(h)
	var hits: Array = []
	var markers: Array = []
	for ev: Array in sim.events:
		if ev[0] != "fx":
			continue
		if ev[1] == "hit" and ev[4] == "sword":
			hits.append(ev[3])
		if ev[1] == "combo_hit":
			markers.append([ev[3], ev[4]])
	print("  третий удар: цели ", hits, ", маркеры ", markers)
	ok = _pass("удар в толпе сохраняет попадания и добивание", hits == [a.id, b.id] and _fx_has(sim, "die") and _fx_has(sim, "hero_kill")) and ok
	return _pass("один акцент на весь третий взмах", markers == [[h.id, a.id]]) and ok


func _hero_kill_fx() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var knight := sim.add_hero(1)
	var ranger := sim.add_hero(2)
	knight.pos = Vector3(8, st.ground(8, Defs.WALL - 4.0), Defs.WALL - 4.0)
	ranger.pos = knight.pos
	knight.swing_dir = Vector3.BACK
	var spider := _plant(sim, "spider", knight.pos + Vector3.BACK)
	var orc := _plant(sim, "orc", ranger.pos + Vector3.FORWARD * 3.0)
	sim.events.clear()
	sim._sword_hit(knight)
	spider.hp = 1.0
	sim._sword_hit(knight)
	sim._sword_hit(knight)
	orc.hp = 1.0
	sim.command(ranger.id, ["shoot", Vector3.FORWARD])
	_fly_shots(sim, 0.3)
	var other := _plant(sim, "orc", knight.pos + Vector3.BACK)
	sim._damage_enemy(other, other.hp, "sword")
	var calls: Array = []
	for ev: Array in sim.events:
		if ev[0] == "fx" and ev[1] == "hero_kill":
			calls.append([ev[3], ev[4]])
	print("  выкрики после убийств: ", calls)
	return not spider.alive and not orc.alive and not other.alive and calls == [
		[knight.look, "spider"], [ranger.look, "orc"],
	]


## Свой набор убийства не заменяет обычный выкрик: жребий ниже 0.5 берёт свой, иначе обычный.
func _bark_pool() -> bool:
	var custom_ids: Array[String] = [
		"bugs", "fell_apart", "pile_of_sticks", "dragon_down", "fold_wings",
		"wyvern_down", "from_the_sky", "down_dog", "no_growl", "beast_down",
		"bat_down", "drop_torch", "torch_out", "shooter_down", "i_warned_you",
	]
	var kinds: Array[String] = [
		"spider", "ram", "trebuchet", "siege_tower", "zeppelin",
		"dragon", "ice_dragon", "wyvern", "wolf", "bat", "goblin",
		"crossbowman", "fire_archer", "skel_archer",
	]
	var ok := true
	for kind: String in kinds:
		ok = ok and Sfx.bark_pool(kind, 0.0, true, true) == "custom"
		ok = ok and Sfx.bark_pool(kind, 0.49, true, true) == "custom"
		ok = ok and Sfx.bark_pool(kind, 0.5, true, true) == "general"
	ok = ok and Sfx.bark_pool("orc", 0.0, true, true) == "general"
	ok = ok and Sfx.bark_pool("torchbearer", 0.0, true, true) == "general"
	ok = ok and Sfx.bark_pool("dragon", 0.9, true, false) == "custom"
	ok = ok and Sfx.bark_pool("dragon", 0.0, false, true) == "general"
	var spider_lines: Array = Sfx.BARK_CUSTOM["spider"]
	var archer_lines: Array = Sfx.BARK_CUSTOM["skel_archer"]
	ok = ok and spider_lines.has("bugs") and archer_lines.has("i_warned_you")
	for id: String in custom_ids:
		ok = ok and not Sfx.BARK_LINES.has(id)
	print("  свой набор: половина жребия, обычный выкрик остаётся")
	return ok


## Имя удара без сцены и вид атакующего в уже существующем fx. Без аргумента b проверка падает.
func _hit_cue() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(0, st.ground(0, 0), 0)
	var bad: Array[String] = []
	var body := {
		"orc": "axe_flesh",
		"goblin": "club_flesh",
		"ogre": "ogre_flesh",
		"skeleton": "bone_flesh",
		"zombie": "zombie_flesh",
		"wolf": "wolf_bite",
		"spider": "spider_bite",
		"ghoul": "ghoul_claw",
		"vampire": "vamp_bite",
		"wyvern": "wyvern_bite",
		"dragon": "dragon_bite",
		"ice_dragon": "dragon_bite",
	}
	for kind: String in body:
		var want: String = String(body[kind])
		if SfxCombat.cue(null, "hero_hit", 0, kind) != want:
			bad.append(kind)
		if SfxCombat.cue(null, "soldier_hit", 0, kind) != want:
			bad.append(kind + " солдат")
	for kind: String in ["", "bat", "knight", "shaman", "torchbearer", "troll", "cyclops", "ram"]:
		if SfxCombat.cue(null, "hero_hit", 0, kind) != "":
			bad.append("лишний " + kind)
	if SfxCombat.cue(null, "shovel", null, null) != "shovel_crater":
		bad.append("черпак")
	if SfxCombat.cue(null, "frost_hit", null, null) != "frost_flesh":
		bad.append("мороз")
	if SfxCombat.cue(null, "shoot", null, null) != "xbow_hero":
		bad.append("арбалет")
	if SfxCombat.cue(null, "boom", 1.6, null) != "" or SfxCombat.cue(null, "boom", 0.8, null) != "":
		bad.append("валун")
	if SfxCombat.cue(null, "boom", 1.1, null) != "fireball_flesh":
		bad.append("шар")
	if SfxCombat.cue(null, "boom", 1.3, null) != "keg_boom":
		bad.append("бочка")
	if SfxCombat.cue(null, "hit", 1, "fireball") != "":
		bad.append("шар по каждому")
	if SfxCombat.cue(null, "hit", 1, "boulder") != "":
		bad.append("удар валуном")
	if SfxCombat.fire("ballista") != "ballista_shot" or SfxCombat.fire("catapult") != "cat_shot":
		bad.append("орудие")
	if SfxCombat.fire("trebuchet") != "":
		bad.append("требушет")
	var shots := {
		"pitch": "pitch_splash", "arrow": "bow_hit_flesh", "bolt": "ballista_hit",
		"musket": "musket_hit", "claw": "griffin_talon", "knife": "knife_flesh",
	}
	for how: String in shots:
		var snd: String = String(shots[how])
		if SfxCombat.cue(null, "hit", 1, how) != snd:
			bad.append(how)
	var gate := _struct_near(st, "gate", Vector3.ZERO)
	var wall := _struct_near(st, "wall", Vector3.ZERO)
	if gate == null or wall == null:
		bad.append("нет ворот")
	else:
		if SfxCombat.cue(st, "repair", gate.id, null) != "repair_wood":
			bad.append("починка дерева")
		if SfxCombat.cue(st, "repair", wall.id, null) != "repair_stone":
			bad.append("починка камня")
		if SfxCombat.cue(st, "struct_hit", gate.id, "ram") != "ram_wood":
			bad.append("таран по дереву")
		if SfxCombat.cue(st, "struct_hit", wall.id, "ram") != "ram_stone":
			bad.append("таран по камню")
		if SfxCombat.cue(st, "struct_hit", gate.id, "sword") != "sword_wood":
			bad.append("меч по дереву")
		if SfxCombat.cue(st, "struct_hit", wall.id, "sword") != "sword_stone":
			bad.append("меч по камню")
		if SfxCombat.cue(st, "struct_hit", gate.id, "orc") != "axe_wood":
			bad.append("топор по дереву")
		if SfxCombat.cue(st, "struct_hit", wall.id, "orc") != "axe_stone":
			bad.append("топор по камню")
		if SfxCombat.cue(st, "struct_hit", gate.id, "goblin") != "axe_wood":
			bad.append("гоблин по дереву")
		if SfxCombat.cue(st, "struct_hit", wall.id, "goblin") != "axe_stone":
			bad.append("гоблин по камню")
		if SfxCombat.cue(st, "struct_hit", wall.id, "ogre") != "ogre_stone":
			bad.append("огр по стене")
		if SfxCombat.cue(st, "struct_hit", gate.id, "ogre") != "":
			bad.append("огр по дереву")
		if SfxCombat.cue(st, "struct_hit", wall.id, "dragon") != "dragon_bite":
			bad.append("дракон по стене")
		if SfxCombat.cue(st, "struct_hit", wall.id, 80.0) != "":
			bad.append("урон вместо вида")
		if SfxCombat.cue(st, "collapse", gate.id, "ram") != "":
			bad.append("обвал")
		if SfxCombat.cue(st, "chop", SfxCombat.QUARRY, 1) != "pick_quarry":
			bad.append("каменоломня")
		if SfxCombat.cue(st, "chop", SfxCombat.MINE, 1) != "pick_iron":
			bad.append("шахта")
	var idx := -1
	for i in st.nodes.size():
		if st.nodes[i].id == i:
			idx = i
			break
	if idx < 0:
		bad.append("нет залежи")
	else:
		var n: GameState.ResNode = st.nodes[idx]
		n.kind = "tree"
		n.left = 2
		if SfxCombat.cue(st, "chop", idx, 3) != "pick_tree":
			bad.append("дерево")
		n.left = 0
		if SfxCombat.cue(st, "chop", idx, 3) != "pick_tree_last":
			bad.append("последнее дерево")
		if SfxCombat.cue(st, "chop", idx, 0) != "":
			bad.append("валун по дереву")
		n.kind = "tree_thin"
		n.left = 1
		if SfxCombat.cue(st, "chop", idx, 1) != "pick_tree":
			bad.append("подлесок")
		n.left = 0
		if SfxCombat.cue(st, "chop", idx, 1) != "pick_tree_last":
			bad.append("последний удар по подлеску")
		n.kind = "stone"
		n.left = 1
		if SfxCombat.cue(st, "chop", idx, 2) != "pick_stone":
			bad.append("камень")
		n.kind = "rock"
		if SfxCombat.cue(st, "chop", idx, 2) != "pick_stone":
			bad.append("валун залежи")
		n.kind = "iron"
		if SfxCombat.cue(st, "chop", idx, 2) != "pick_iron":
			bad.append("руда")
		n.kind = "crystal"
		if SfxCombat.cue(st, "chop", idx, 1) != "pick_crystal":
			bad.append("кристалл")
		n.kind = "izba"
		if SfxCombat.cue(st, "chop", idx, 2) != "":
			bad.append("изба")
	var knight := _plant(sim, "knight", h.pos + Vector3(4, 0, 0))
	var skel := _plant(sim, "skeleton", h.pos + Vector3(-4, 0, 0))
	var archer := _plant(sim, "skel_archer", h.pos + Vector3(0, 0, 4))
	var zombie := _plant(sim, "zombie", h.pos + Vector3(0, 0, -4))
	if SfxCombat.cue(st, "hit", knight.id, "sword") != "sword_armor":
		bad.append("латы")
	if SfxCombat.cue(st, "hit", skel.id, "sword") != "sword_bone":
		bad.append("кость")
	if SfxCombat.cue(st, "hit", archer.id, "sword") != "sword_bone":
		bad.append("лучник-кость")
	if SfxCombat.cue(st, "hit", zombie.id, "sword") != "sword_flesh":
		bad.append("плоть")
	if SfxCombat.cue(st, "hit", -1, "sword") != "sword_flesh":
		bad.append("меч без цели")
	var orc := _plant(sim, "orc", h.pos)
	orc.target_hero = h.id
	orc.target_soldier = -1
	orc.target_struct = -1
	var hp := h.hp
	sim.events.clear()
	sim._strike(orc, Defs.ENEMIES["orc"])
	var orc_b := ""
	for ev: Array in sim.events:
		if ev[0] == "fx" and ev[1] == "hero_hit":
			orc_b = String(ev[4])
	if orc_b != "orc":
		bad.append("орк без вида")
	if not is_equal_approx(hp - h.hp, float(Defs.ENEMIES["orc"]["dmg"])):
		bad.append("урон орка")
	var yard := _struct_near(st, "barracks_sword", Vector3.ZERO)
	if yard == null:
		bad.append("нет казармы")
	else:
		var man := sim._spawn_soldier(yard, "swordsman")
		man.pos = h.pos
		var gob := _plant(sim, "goblin", man.pos)
		gob.target_hero = -1
		gob.target_soldier = man.id
		gob.target_struct = -1
		var shp := man.hp
		sim.events.clear()
		sim._strike(gob, Defs.ENEMIES["goblin"])
		var gob_b := ""
		for ev: Array in sim.events:
			if ev[0] == "fx" and ev[1] == "soldier_hit":
				gob_b = String(ev[4])
		if gob_b != "goblin":
			bad.append("гоблин без вида")
		if not is_equal_approx(shp - man.hp, float(Defs.ENEMIES["goblin"]["dmg"])):
			bad.append("урон гоблина")
	if gate != null:
		var ram := _plant(sim, "ram", gate.pos)
		ram.target_hero = -1
		ram.target_soldier = -1
		ram.target_struct = gate.id
		var ghp := gate.hp
		sim.events.clear()
		sim._strike(ram, Defs.ENEMIES["ram"])
		var ram_b := ""
		for ev: Array in sim.events:
			if ev[0] == "fx" and ev[1] == "struct_hit":
				ram_b = String(ev[4])
		var want := float(Defs.ENEMIES["ram"]["struct"])
		if String(Defs.STRUCT[gate.kind].get("repair", "")) == "wood":
			want *= float(Defs.ENEMIES["ram"].get("wood_bonus", 1.0))
		if ram_b != "ram":
			bad.append("таран без вида")
		if not is_equal_approx(ghp - gate.hp, want):
			bad.append("урон тарана")
	print("  звук удара: ", "ок" if bad.is_empty() else ", ".join(bad))
	return bad.is_empty()


## События проходят через тот же выбор клипа, что у хоста и клиента.
func _expect_combat_cues(sim: Sim, label: String, expected: Array[String]) -> bool:
	var heard: Array[String] = []
	for ev: Array in sim.events:
		if ev[0] != "fx":
			continue
		var clip := SfxCombat.cue(sim.st, String(ev[1]), ev[3], ev[4])
		if clip != "":
			heard.append(clip)
	sim.events.clear()
	print("  %s: %s" % [label, ", ".join(heard) if not heard.is_empty() else "тишина"])
	for clip: String in expected:
		if not SfxCombat.CLIPS.has(clip):
			return false
		var path := Sfx.DIR + clip
		if not ResourceLoader.exists(path + ".wav") and not ResourceLoader.exists(path + ".mp3"):
			return false
	return heard == expected


func _combat_release_fx() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(0, st.ground(0, 50), 50)
	sim.events.clear()
	sim.command(h.id, ["atk", Vector3.BACK])
	sim.command(h.id, ["atk", Vector3.BACK])
	sim._tick_heroes(0.2)
	var miss := h.act == "attack" and not _fx_has(sim, "hit") and not _fx_has(sim, "chop")
	var ok := _expect_combat_cues(sim, "меч в пустоту, повтор на перезарядке", ["sword_air"])
	ok = miss and ok
	sim.command(h.id, ["shoot", Vector3.BACK])
	ok = _expect_combat_cues(sim, "арбалет героя", ["xbow_hero"]) and ok

	var foe := _plant(sim, "orc", h.pos + Vector3.BACK * 9.0)
	var archer := GameState.Soldier.new()
	archer.kind = "archer"
	archer.pos = h.pos
	archer.target = foe.id
	sim._loose_archer(archer, Defs.SOLDIERS["archer"])
	ok = _expect_combat_cues(sim, "свой лучник", ["bow_loose"]) and ok
	archer.target = -1
	sim._loose_archer(archer, Defs.SOLDIERS["archer"])
	ok = _expect_combat_cues(sim, "лучник потерял цель", []) and ok

	var musket := GameState.Soldier.new()
	musket.kind = "musketeer"
	musket.pos = h.pos
	musket.target = foe.id
	sim._loose_musket(musket, Defs.SOLDIERS["musketeer"])
	ok = _expect_combat_cues(sim, "мушкетёр", ["musket_shot"]) and ok

	var bow := _plant(sim, "crossbowman", foe.pos)
	bow.target_hero = h.id
	sim._strike(bow, Defs.ENEMIES["crossbowman"])
	ok = _expect_combat_cues(sim, "вражеский арбалетчик по герою", ["ebow_loose"]) and ok
	var skel := _plant(sim, "skel_archer", foe.pos)
	skel.target_struct = _struct_near(st, "wall", h.pos).id
	sim._strike(skel, Defs.ENEMIES["skel_archer"])
	ok = _expect_combat_cues(sim, "скелет-лучник по стене", ["ebow_loose"]) and ok
	var fire := _plant(sim, "fire_archer", foe.pos)
	fire.target_hero = h.id
	sim._strike(fire, Defs.ENEMIES["fire_archer"])
	ok = _expect_combat_cues(sim, "огненная стрела", ["firearrow_loose"]) and ok

	var tower := _watch_build(st)
	if tower == null:
		return false
	tower.tier = 2
	archer.pos = tower.pos
	var target := _plant(sim, "ogre", tower.pos + Vector3.BACK * 10.0)
	archer.target = target.id
	sim.events.clear()
	sim._loose_watch_bow(archer, tower)
	ok = _expect_combat_cues(sim, "самострел вышки", ["xbow_hero"]) and ok
	sim._fx("combat_sound", h.pos, "res://assets/audio/sfx/sword_air.mp3")
	ok = _expect_combat_cues(sim, "неизвестный ключ звука", []) and ok
	return ok


func _combat_magic_fx() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(0, st.ground(0, 50), 50)
	var foe := _plant(sim, "orc", h.pos + Vector3.BACK * 8.0)
	var mage := GameState.Soldier.new()
	mage.kind = "mage"
	mage.pos = h.pos
	mage.aim_pos = foe.pos
	mage.target = foe.id
	sim.events.clear()
	sim._loose_ball(mage, Defs.SOLDIERS["mage"])
	var ok := _expect_combat_cues(sim, "огненный шар своего мага", ["mage_cast_fire"])
	sim._loose_frost(mage, Defs.SOLDIERS["mage"])
	ok = _expect_combat_cues(sim, "заморозка своего мага", ["mage_cast_frost"]) and ok
	var dark := _plant(sim, "dark_mage", foe.pos)
	dark.target_hero = h.id
	sim._strike(dark, Defs.ENEMIES["dark_mage"])
	ok = _expect_combat_cues(sim, "сгусток тёмного мага", ["dark_cast"]) and ok
	var lich := _plant(sim, "lich", foe.pos)
	sim._strike(lich, Defs.ENEMIES["lich"])
	ok = _expect_combat_cues(sim, "облако лича", ["lich_cast"]) and ok
	var shaman := _plant(sim, "shaman", foe.pos + Vector3.BACK * 2.0)
	sim._shaman_tend(shaman, Defs.ENEMIES["shaman"], Defs.TICK)
	ok = _expect_combat_cues(sim, "шаман без раненых", []) and ok
	foe.hp -= 10.0
	sim._shaman_tend(shaman, Defs.ENEMIES["shaman"], Defs.TICK)
	ok = _expect_combat_cues(sim, "лечение шамана", ["sham_cast"]) and ok
	var doctor := GameState.Soldier.new()
	doctor.kind = "doctor"
	doctor.pos = h.pos
	doctor.max_hp = float(Defs.SOLDIERS["doctor"]["hp"])
	doctor.hp = doctor.max_hp - 10.0
	st.soldiers[doctor.id] = doctor
	sim._doctor_tend(doctor)
	var mended := _fx_has(sim, "mend")
	ok = _expect_combat_cues(sim, "лечение доктора", []) and mended and ok
	var dragon := _plant(sim, "dragon", foe.pos)
	sim._drake_breath(dragon, Defs.ENEMIES["dragon"], {"at": Vector3(0, 0, 100)})
	ok = _expect_combat_cues(sim, "дыхание красного дракона", ["dragon_fire"]) and ok
	var ice := _plant(sim, "ice_dragon", foe.pos)
	sim._drake_breath(ice, Defs.ENEMIES["ice_dragon"], {"at": Vector3(0, 0, 100)})
	ok = _expect_combat_cues(sim, "дыхание ледяного дракона", ["ice_breath"]) and ok
	return ok


## Из двора через стену стрелять нельзя. С боевого хода берём высоту видимой цели,
## но не доворачиваем веер к врагу сбоку и не пробиваем второе укрепление.
func _shot_parapet() -> bool:
	var ok := true
	for tier in [1, 2]:
		var st := GameState.new(WorldMap.new(11))
		var sim := Sim.new(st, 11)
		var h := sim.add_hero(1)
		var wall := _struct_near(st, "wall", Vector3(-16, 0, -Defs.WALL))
		wall.tier = tier
		h.pos = Vector3(wall.pos.x, st.ground(wall.pos.x, wall.pos.z) + st._wall_deck(wall), wall.pos.z)
		var foe := _plant(sim, "skeleton", h.pos + Vector3.FORWARD * 10.0)
		var full := foe.hp
		sim.command(1, ["shoot", Vector3.FORWARD])
		_fly_shots(sim, 1.0)
		var damage := full - foe.hp
		ok = is_equal_approx(damage, Defs.BOLT_DMG) and ok
		foe.pos.x += 3.0
		h.shoot_cd = 0.0
		sim.command(1, ["shoot", Vector3.FORWARD])
		_fly_shots(sim, 1.0)
		ok = is_equal_approx(foe.hp, full - damage) and ok
		foe.pos.x -= 3.0
		foe.hp = full
		HeroTechniques._arrow(sim, h, Vector3.FORWARD, Defs.BOLT_DMG, {})
		_fly_shots(sim, 1.0)
		var fan := full - foe.hp
		ok = is_equal_approx(fan, Defs.BOLT_DMG) and ok
		var ring := _struct_near(st, "rwall", foe.pos)
		ring.built = true
		ring.blocks = true
		ring.hp = ring.max_hp
		foe.pos = Vector3(h.pos.x, 0.0, ring.pos.z - 2.0)
		foe.hp = full
		h.shoot_cd = 0.0
		sim.command(1, ["shoot", Vector3.FORWARD])
		_fly_shots(sim, 1.0)
		print("  арбалет с яруса %d: болт %.1f, веер %.1f, за внешней стеной %.1f" % [tier, damage, fan, full - foe.hp])
		ok = ring.alive() and ring.blocks and foe.hp == full and ok
		var middle := _struct_near(st, "wall", Vector3(0, 0, -Defs.WALL))
		h.pos = Vector3(middle.pos.x, st.ground(middle.pos.x, middle.pos.z) + st._wall_deck(middle), middle.pos.z)
		foe.pos = Vector3(h.pos.x, 0.0, h.pos.z - Defs.BOLT_RANGE + 1.0)
		st.phase = "night"
		var probe := GameState.Shot.new()
		probe.pos = h.pos + Vector3.UP
		var hidden := not st.sight_at(foe.pos.x, foe.pos.z, 1.0)
		var blind := sim._hero_arrow(h, probe, Vector3.FORWARD)
		print("  за туманом: ", hidden, ", направление ", blind)
		ok = hidden and probe.launch == middle.id and blind == Vector3.FORWARD and ok
	return ok


## Скрытая цель не должна менять направление болта даже на краю полосы захвата.
func _sight_arrow(sim: Sim, h: GameState.Hero, target: GameState.Enemy = null) -> bool:
	sim.st.shots.clear()
	h.shoot_cd = 0.0
	sim.command(h.id, ["shoot", Vector3.FORWARD])
	if sim.st.shots.size() != 1:
		return false
	var shot: GameState.Shot = sim.st.shots.values()[0]
	if target == null:
		return shot.dir == Vector3.FORWARD
	var at := target.pos + Vector3.UP * (target.lift + 1.0)
	return shot.dir.is_equal_approx((at - shot.pos).normalized())


func _sight_crossbow() -> bool:
	var st := GameState.new(WorldMap.new(11))
	var sim := Sim.new(st, 11)
	var h := sim.add_hero(1)
	var scout := sim.add_hero(2)
	_sight_night(st)
	var ok := true
	for place in ["земля", "стена", "вышка врага"]:
		var close: GameState.Enemy
		if place == "вышка врага":
			var tower := _of_kind(st, "camp_watch")
			_sight_raise(tower)
			sim._post_watch(tower)
			close = sim._watch_guard(tower)
			h.pos = tower.pos + Vector3.BACK * 20.0 + Vector3.LEFT * 0.5
			h.pos.y = st.ground(h.pos.x, h.pos.z)
		else:
			if place == "стена":
				var wall := _struct_near(st, "wall", Vector3(0, 0, -Defs.WALL))
				h.pos = wall.pos + Vector3.UP * st._wall_deck(wall)
			else:
				h.pos = Vector3(0, st.ground(0, 85), 85)
			close = _plant(sim, "wyvern", h.pos + Vector3.FORWARD * 20.0 + Vector3.RIGHT * 0.5)
		var far := _plant(sim, "bat", h.pos + Vector3.FORWARD * 25.0 + Vector3.LEFT * 0.5)
		scout.pos = h.pos
		var blind := _sight_arrow(sim, h)
		var hp := close.hp
		_fly_shots(sim, 1.0)
		# Туман не мешает уже выпущенному болту задеть летуна на его пути.
		var damage := hp - close.hp
		if close.watch_id < 0:
			ok = is_equal_approx(damage, Defs.BOLT_DMG) and ok
		# Сначала напарник видит только дальнего нетопыря, затем обе цели.
		scout.pos = h.pos + Vector3.FORWARD * 38.0
		var split := not st.sight_at(close.pos.x, close.pos.z, 1.0) and st.sight_at(far.pos.x, far.pos.z, 1.0)
		var farther := _sight_arrow(sim, h, far)
		scout.pos = h.pos + Vector3.FORWARD * 12.0
		var nearer := _sight_arrow(sim, h, close)
		hp = close.hp
		_fly_shots(sim, 1.0)
		print("  арбалет, %s: вслепую %s (урон %.0f), дальняя %s, ближняя %s (урон %.0f)" % [place, blind, damage, farther, nearer, hp - close.hp])
		ok = blind and split and farther and nearer and is_equal_approx(hp - close.hp, Defs.BOLT_DMG) and ok
	return ok


## Герой во дворе стреляет сквозь наружную стену. Целая стена держит болт, пролом — нет.
func _shot_wall() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var wall := _struct_near(st, "wall", Vector3(8, 0, Defs.WALL))
	h.pos = Vector3(wall.pos.x, st.ground(wall.pos.x, wall.pos.z - 4.0), wall.pos.z - 4.0)
	var orc := _plant(sim, "orc", Vector3(wall.pos.x, 0, wall.pos.z + 3.0))
	var full := orc.hp
	sim.command(1, ["shoot", Vector3(0, 0, 1)])
	_fly_shots(sim, 1.0)
	var behind := orc.hp
	orc.hp = full
	wall.hp = 0.0
	h.shoot_cd = 0.0
	sim.command(1, ["shoot", Vector3(0, 0, 1)])
	_fly_shots(sim, 1.0)
	var gap := orc.hp
	print("  арбалет героя: орк за стеной %.0f/%.0f, за проломом %.0f/%.0f" % [behind, full, gap, full])
	return behind == full and gap < full


## Болт с надвратной башни над стеной достаёт врага в поле.
func _shot_ballista_over() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _struct_near(st, "gatetower", Vector3(-4, 0, Defs.WALL))
	tower.user = h.id
	h.mount = tower.id
	var at := Vector3(tower.pos.x, 0, tower.pos.z + 20.0)
	var orc := _plant(sim, "orc", at)
	var full := orc.hp
	var dist := at.z - Defs.WALL
	sim.command(1, ["fire", orc.pos])
	_fly_shots(sim, 2.0)
	print("  баллиста поверх стены: враг в %.0f м от стены, здоровье %.0f/%.0f" % [dist, orc.hp, full])
	return orc.hp < full


## Болт вдоль стены упирается в угловую башню и не достаёт врага за ней.
func _shot_ballista_tower() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var gate := _struct_near(st, "gatetower", Vector3(-4, 0, Defs.WALL))
	var corner := _struct_near(st, "tower", Vector3(Defs.WALL, 0, Defs.WALL))
	gate.user = h.id
	h.mount = gate.id
	var orc := _plant(sim, "orc", corner.pos + Vector3(6.0, 0, 0))
	var full := orc.hp
	sim.command(1, ["fire", orc.pos])
	_fly_shots(sim, 2.0)
	print("  баллиста и башня: орк за башней %.0f/%.0f" % [orc.hp, full])
	return orc.hp == full


## Арбалетчик за целой стеной героя не видит. Тот же стрелок в поле — видит и ранит.
func _shot_crossbow_wall() -> bool:
	var hidden := _crossbow_watch(Vector3(8, 0, Defs.WALL - 5.0), Vector3(8, 0, Defs.WALL + 5.0))
	var open := _crossbow_watch(Vector3(8, 0, Defs.WALL + 17.0), Vector3(8, 0, Defs.WALL + 5.0))
	print("  арбалетчик не видит: за стеной прицелов %d, герой %.0f; в поле герой %.0f" % [int(hidden.x), hidden.y, open.y])
	return hidden.x == 0.0 and hidden.y == Defs.HERO_HP and open.y < Defs.HERO_HP


## x — сколько тиков стрелок целился в героя, y — нижняя точка здоровья героя за 6 с.
func _crossbow_watch(hero_at: Vector3, foe_at: Vector3) -> Vector2:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(hero_at.x, st.ground(hero_at.x, hero_at.z), hero_at.z)
	var e := _plant(sim, "crossbowman", foe_at)
	var aimed := 0
	var low := h.hp
	for _i in int(round(6.0 / Defs.TICK)):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if e.target_hero == h.id:
			aimed += 1
		low = minf(low, h.hp)
	return Vector2(aimed, low)


## Герой у орудия на башне виден стрелку в поле: линия идёт поверх зубцов.
func _shot_crossbow_tower() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _struct_near(st, "gatetower", Vector3(-4, 0, Defs.WALL))
	tower.user = h.id
	h.mount = tower.id
	var e := _plant(sim, "crossbowman", Vector3(tower.pos.x, 0, tower.pos.z + 16.0))
	var low := h.hp
	for _i in int(round(6.0 / Defs.TICK)):
		sim.tick(Defs.TICK)
		sim.events.clear()
		low = minf(low, h.hp)
	print("  арбалетчик и башня: герой %.0f/%.0f, прицелов %d" % [low, Defs.HERO_HP, e.act_seq])
	return low < Defs.HERO_HP


# ---------- войско: казарма мечников ----------

func _army_pad(st: GameState) -> GameState.Struct:
	return _of_kind(st, "barracks_sword")


func _army_arm(st: GameState) -> GameState.Struct:
	var s := _army_pad(st)
	if s == null:
		return null
	s.built = true
	s.blocks = true
	s.hp = s.max_hp
	# Производство длиннее первого дня: ночь здесь не нужна, иначе орда собьёт счёт.
	st.phase_left = 100000.0
	return s


func _army_stock(st: GameState, wood: int, stone: int) -> void:
	st.stock = {"wood": wood, "stone": stone, "iron": 0, "crystal": 0}
	# В опытах с полным складом казарма должна начинать сразу, до первого урожая.
	st.stock["food"] = int(Defs.START_STOCK.get("food", 0)) if wood > 0 or stone > 0 else 0


func _army_ticks(sim: Sim, seconds: float) -> void:
	var n := int(round(seconds / Defs.TICK))
	for _i in n:
		sim.tick(Defs.TICK)
		sim.events.clear()


## Крупный шаг: казарма за тик готовит не больше одного, поэтому шаг не длиннее цикла.
## Лишние кадры внутри цикла на набор не влияют.
func _army_span(sim: Sim, seconds: float) -> void:
	var left := seconds
	while left > 0.02:
		var dt := minf(18.0, left)
		sim.tick(dt)
		sim.events.clear()
		left -= dt


func _army_living(st: GameState) -> Array:
	var out: Array = []
	if not ("soldiers" in st):
		return out
	for u in st.soldiers.values():
		if bool(u.alive):
			out.append(u)
	return out


func _army_kinds(list: Array, kind: String) -> int:
	var n := 0
	for u in list:
		if String(u.kind) == kind:
			n += 1
	return n


func _army_muster(st: GameState, s: GameState.Struct) -> Vector3:
	if st.has_method("muster_point"):
		return st.muster_point(s)
	return s.pos


## Казарма построена, склад полон: сначала командир, потом мечники, ровно до предела, дальше нет.
func _army_produce() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	var cap := int(Defs.STRUCT["barracks_sword"]["cap"])
	if yard == null:
		print("  производство: первым нет, командиров 0, мечников 0, всего 0, дерево −0, камень −0")
		return false
	_army_stock(st, 100, 100)
	var food0 := int(st.stock["food"])
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	_army_ticks(sim, every + 0.1)
	var first := _army_living(st)
	var first_kind := String(first[0].kind) if first.size() == 1 else "нет"
	_army_ticks(sim, every * float(cap - 1) + 0.2)
	var full := _army_living(st)
	_army_ticks(sim, every + 0.2)
	var later := _army_living(st)
	var commanders := _army_kinds(later, "commander")
	var swords := _army_kinds(later, "swordsman")
	var wood := wood0 - int(st.stock["wood"])
	var stone := stone0 - int(st.stock["stone"])
	if _food_spent(st, food0) != int(Defs.SOLDIERS["commander"]["cost"].get("food", 0)) + int(Defs.SOLDIERS["swordsman"]["cost"].get("food", 0)) * (cap - 1):
		return false
	var want_wood := int(Defs.SOLDIERS["commander"]["cost"]["wood"]) + int(Defs.SOLDIERS["swordsman"]["cost"]["wood"]) * (cap - 1)
	var want_stone := int(Defs.SOLDIERS["commander"]["cost"]["stone"]) + int(Defs.SOLDIERS["swordsman"]["cost"]["stone"]) * (cap - 1)
	sim._dirty = true
	sim._rebuild_fields()
	var worst := 0
	for i in Defs.SPAWNS.size():
		var at: Vector3 = Defs.SPAWNS[i]
		worst = maxi(worst, sim._field[WorldMap.cell_of(at.x, at.z)])
	print("  производство: первым %s, командиров %d, мечников %d, всего %d, дерево −%d (ждали %d), камень −%d (ждали %d), путь %d" % [first_kind, commanders, swords, later.size(), wood, want_wood, stone, want_stone, worst])
	return first_kind == "commander" and full.size() == cap and later.size() == cap and commanders == 1 and swords == cap - 1 and wood == want_wood and stone == want_stone and worst < Sim.INF


## Пустой склад не копит время: за минуту никого, ресурсы появились — ждёт полный срок.
func _army_empty() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	if yard == null:
		print("  пустой склад: за минуту 0, сразу после ресурсов 0, через срок нет")
		return false
	_army_stock(st, 0, 0)
	# С двумя полями склад пополнится уже через 10 с. Огород кормит командира лишь к концу минуты.
	for field in st.structs:
		if field.kind == "farm":
			field.hp = 0.0
	_army_ticks(sim, 60.0)
	if yard.train > Defs.TICK:
		return false
	var none := _army_living(st).size()
	_army_stock(st, 40, 40)
	_army_ticks(sim, 1.0)
	var soon := _army_living(st).size()
	_army_ticks(sim, every)
	var list := _army_living(st)
	var kind := String(list[0].kind) if list.size() == 1 else "нет"
	print("  пустой склад: за минуту %d, сразу после ресурсов %d, через срок %s %d" % [none, soon, kind, list.size()])
	return none == 0 and soon == 0 and list.size() == 1 and kind == "commander"


## Командир погиб — следующий подготовленный снова командир, не мечник.
func _army_replace() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	var cap := int(Defs.STRUCT["barracks_sword"]["cap"])
	if yard == null:
		print("  замена командира: следующим нет, командиров 0, мечников 0")
		return false
	_army_stock(st, 100, 100)
	_army_ticks(sim, every * float(cap) + 0.3)
	for u in _army_living(st):
		if String(u.kind) == "commander":
			u.alive = false
			u.hp = 0.0
			u.cd = 0.0
	_army_ticks(sim, every + 0.3)
	var list := _army_living(st)
	var commanders := _army_kinds(list, "commander")
	var swords := _army_kinds(list, "swordsman")
	var next := "командир" if commanders == 1 else "мечник"
	print("  замена командира: следующим %s, командиров %d, мечников %d, всего %d" % [next, commanders, swords, list.size()])
	return commanders == 1 and swords == cap - 1 and list.size() == cap


## Орк в 8 м от площадки гибнет, солдаты не уходят дальше 16 м.
func _army_yard() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	var cap := int(Defs.STRUCT["barracks_sword"]["cap"])
	if yard == null:
		print("  защита двора: орк 0 из 0, дальше всех 0.0 м")
		return false
	_army_stock(st, 100, 100)
	_army_ticks(sim, every * float(cap) + 0.3)
	var pad := _army_muster(st, yard)
	var orc := _plant(sim, "orc", pad + Vector3(0, 0, 8))
	var max_d := 0.0
	var steps := int(round(20.0 / Defs.TICK))
	for _i in steps:
		sim.tick(Defs.TICK)
		sim.events.clear()
		for u in _army_living(st):
			var p: Vector3 = u.pos
			max_d = maxf(max_d, _xy(p, pad))
		if not orc.alive:
			break
	print("  защита двора: орк %.0f из %.0f, дальше всех %.1f м" % [orc.hp, orc.max_hp, max_d])
	return orc.hp <= 0.0 and max_d <= Defs.YARD_LEASH + 0.05 and max_d > 1.0


## Орк рядом с мечником, героя нет — мечник теряет здоровье.
func _army_orc_hits() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.alive = false
	h.respawn = 999.0
	h.pos = Vector3(80, 0, 80)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	if yard == null:
		print("  орк бьёт солдата: мечник 0 из 0")
		return false
	_army_stock(st, 40, 40)
	_army_ticks(sim, every * 2.0 + 0.3)
	var man = null
	for u in _army_living(st):
		if String(u.kind) == "swordsman":
			man = u
		else:
			u.alive = false
			u.hp = 0.0
	if man == null:
		print("  орк бьёт солдата: мечник 0 из 0")
		return false
	var full: float = man.max_hp
	var at: Vector3 = man.pos
	var orc := _plant(sim, "orc", at + Vector3(1.15, 0, 0))
	_army_ticks(sim, 4.0)
	print("  орк бьёт солдата: мечник %.0f из %.0f" % [man.hp, full])
	return man.hp < full and orc.alive


## Арбалетчик в поле ранит солдата, свой валун катапульты — тоже.
func _army_ranged() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(0, 0, 8)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	if yard == null:
		print("  стрелок и валун: от стрелы −0, от валуна −0.0 (ждали 0.0)")
		return false
	_army_stock(st, 40, 40)
	_army_ticks(sim, every + 0.2)
	var list := _army_living(st)
	if list.is_empty():
		print("  стрелок и валун: от стрелы −0, от валуна −0.0 (ждали 0.0)")
		return false
	var man = list[0]
	var stand := Vector3(42.0, st.ground(42.0, 36.0), 36.0)
	man.pos = stand
	man.slot = stand
	var before: float = man.hp
	_plant(sim, "crossbowman", Vector3(42.0, 0, 50.0))
	_army_ticks(sim, 6.0)
	var arrow := before - float(man.hp)
	man.hp = man.max_hp
	man.alive = true
	var dist := 2.0
	var at := stand + Vector3(dist, 0, 0)
	man.pos = at + Vector3(dist, 0, 0)
	man.slot = man.pos
	var full: float = man.hp
	_land_own(sim, at, -1)
	var boulder := full - float(man.hp)
	var want := _boulder_at(dist)
	print("  стрелок и валун: от стрелы −%.0f, от валуна −%.1f (ждали %.1f)" % [arrow, boulder, want])
	return arrow > 0.0 and _near(boulder, want)


## Солдат проходит целые ворота, орк с той же точки — нет.
func _army_gate() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	if yard == null or not ("soldiers" in st):
		print("  ворота: солдат z 0.0 внутри false, орк z 0.0 внутри false")
		return false
	_army_stock(st, 40, 40)
	_army_ticks(sim, every + 0.2)
	var list := _army_living(st)
	if list.is_empty():
		print("  ворота: солдат z 0.0 внутри false, орк z 0.0 внутри false")
		return false
	var man = list[0]
	var outside := Vector3(0.0, st.ground(0.0, 31.0), 31.0)
	var inside := Vector3(0.0, st.ground(0.0, 16.0), 16.0)
	man.pos = outside
	man.slot = inside
	man.target = -1
	_army_ticks(sim, 8.0)
	var man_z: float = man.pos.z
	var man_in := man_z < Defs.WALL - 1.5
	var gate_hp := _of_kind(st, "gate").hp
	var orc := _plant(sim, "orc", outside)
	var orc_in := false
	var orc_z := orc.pos.z
	for _i in int(round(6.0 / Defs.TICK)):
		sim.tick(Defs.TICK)
		sim.events.clear()
		orc_z = orc.pos.z
		if st.inside_walls(orc.pos):
			orc_in = true
	print("  ворота: солдат z %.1f внутри %s, орк z %.1f внутри %s, ворота %.0f" % [man_z, man_in, orc_z, orc_in, gate_hp])
	return man_in and not orc_in and gate_hp == _of_kind(st, "gate").max_hp


## Больше 90 врагов: стирать можно только когда пришли все части номера снимка.
## Обрывок последней части не должен сносить врагов потерянной первой.
func _snap_parts() -> bool:
	var st := GameState.new(WorldMap.new(7))
	for i in 100:
		var e := GameState.Enemy.new()
		e.id = i + 1
		e.kind = "orc"
		e.alive = true
		e.hp = 1.0
		e.max_hp = 1.0
		e.pos = Vector3(float(i % 10) * 2.0, 0.0, float(i / 10) * 2.0)
		st.enemies[e.id] = e
	var packets: Array = st.pack_dynamic()
	if packets.size() < 2:
		print("  части: пакетов %d, ждали ≥2" % packets.size())
		return false
	var client := GameState.new(WorldMap.new(7))
	for packet in packets:
		client.unpack_dynamic(packet, -1)
	var both := client.enemies.size()
	# Новый снимок: дошла только последняя часть — враги первой части остаются.
	var packets2: Array = st.pack_dynamic()
	client.unpack_dynamic(packets2[packets2.size() - 1], -1)
	var kept := 0
	for i in 90:
		if client.enemies.has(i + 1):
			kept += 1
	# Полный снимок после того, как на хосте убрали половину первой части.
	for i in 50:
		st.enemies.erase(i + 1)
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, -1)
	var leftover := 0
	for i in 50:
		if client.enemies.has(i + 1):
			leftover += 1
	var match_n := client.enemies.size() == st.enemies.size()
	print("  части: оба %d, обрывок держит %d/90, лишних после полного %d, число %s" % [
		both, kept, leftover, "да" if match_n else "нет"])
	return both == 100 and kept == 90 and leftover == 0 and match_n


## Холод героя едет в снимке: своему пишется slow/slow_mul, позиция живого пешего не затирается.
func _hero_chill_net() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h1 := sim.add_hero(1)
	var h2 := sim.add_hero(2)
	h1.slow = 2.5
	h1.slow_mul = 0.4
	h1.pos = Vector3(0.0, st.ground(0.0, 0.0), 0.0)
	h1.mount = -1
	h1.alive = true
	h2.slow = 1.5
	h2.slow_mul = 0.3
	h2.pos = Vector3(10.0, st.ground(10.0, 0.0), 0.0)
	h2.mount = -1
	h2.alive = true
	var client := GameState.new(WorldMap.new(7))
	var own := GameState.Hero.new()
	own.id = 1
	own.alive = true
	own.mount = -1
	own.pos = Vector3(5.0, client.ground(5.0, 5.0), 5.0)
	var keep := own.pos
	client.heroes[1] = own
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, 1)
	var c1: GameState.Hero = client.heroes.get(1)
	var c2: GameState.Hero = client.heroes.get(2)
	if c1 == null or c2 == null:
		print("  холод сети: героев нет")
		return false
	var own_chill := absf(c1.slow - 2.5) <= 0.001 and absf(c1.slow_mul - 0.4) <= 0.001
	var own_pos := _xy(c1.pos, keep) <= 0.02
	var other_chill := absf(c2.slow - 1.5) <= 0.001 and absf(c2.slow_mul - 0.3) <= 0.001
	var other_pos := _xy(c2.pos, h2.pos) <= 0.02
	print("  холод сети: свой %.2f×%.2f место %s, чужой %.2f×%.2f место %s" % [
		c1.slow, c1.slow_mul, "своё" if own_pos else "сбито",
		c2.slow, c2.slow_mul, "хоста" if other_pos else "мимо"])
	return own_chill and own_pos and other_chill and other_pos


## Смена сетевого id не даёт повторить приём. Пока игрока нет, часы идут только у Sim.
func _hero_reconnect_cd() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var host := sim.add_hero(1)
	var h := sim.add_hero(2)
	sim.command(h.id, ["ability", 1, h.pos + Vector3.BACK])
	var first := h.ability_cd[0]
	sim.remove_hero(h.id)
	h = sim.add_hero(3)
	var instant := first > 0.0 and h.ability_cd[0] == first and h.ability_lock == Defs.ABILITY_LOCK
	# Даже без опыта и покупки у героя могут быть неистраченные очки.
	h.ability_points = 2
	sim.remove_hero(h.id)
	_run_sim(sim, 0.5)
	h = sim.add_hero(4)
	var points := h.xp == 0 and h.ability_points == 2 and h.gear == ""
	var partial := is_equal_approx(h.ability_cd[0], first - 0.5) and h.ability_lock == 0.0
	sim.command(h.id, ["ability", 1, h.pos + Vector3.BACK])
	var blocked := h.act_seq == 0 and not HeroTechniques.ready(h, 1)
	h.gear = "power"
	h.ability_levels[2] = 1
	sim.command(h.id, ["ability", 3, h.pos + Vector3.BACK])
	var third := h.ability_cd[2]
	sim.remove_hero(h.id)
	_run_sim(sim, first)
	h = sim.add_hero(5)
	var expired := h.ability_cd[0] == 0.0 and HeroTechniques.ready(h, 1)
	var other := third > first and is_equal_approx(h.ability_cd[2], third - first) and not HeroTechniques.ready(h, 3)
	var kept := h.xp == 0 and h.gear == "power" and h.ability_points == 2 and h.ability_levels == [1, 0, 1]
	var separate := host.ability_cd[0] == 0.0 and host.ability_cd[2] == 0.0 and host.ability_points == 0
	print("  возврат: сразу %s, очки %s, часть срока %s, повтор закрыт %s" % [instant, points, partial, blocked])
	print("  возврат: истёк %s, третий %s, развитие %s, отдельно %s" % [expired, other, kept, separate])
	return instant and points and partial and blocked and expired and other and kept and separate


## Облик не выводится из слота и доезжает в снимке героев. Вражеская запись остаётся 12 байт.
func _hero_look() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var first := sim.add_hero(1)
	var second := sim.add_hero(2)
	var defaults := first.slot == 0 and second.slot == 1 and first.look == "hero_meshy" and second.look == "hero_red"
	sim.remove_hero(1)
	sim.remove_hero(2)
	var host := sim.add_hero(1, "hero_red")
	var guest := sim.add_hero(2)
	var swapped := host.slot == 0 and guest.slot == 1 and host.look == "hero_red" and guest.look == "hero_meshy"
	var client := GameState.new(WorldMap.new(7))
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, -1)
	var c1: GameState.Hero = client.heroes.get(1)
	var c2: GameState.Hero = client.heroes.get(2)
	var dyn := c1 != null and c2 != null and c1.look == "hero_red" and c2.look == "hero_meshy" and c1.slot == 0 and c2.slot == 1
	var full_st := GameState.new(WorldMap.new(7))
	full_st.unpack_full(st.pack_full())
	var f1: GameState.Hero = full_st.heroes.get(1)
	var f2: GameState.Hero = full_st.heroes.get(2)
	var full := f1 != null and f2 != null and f1.look == "hero_red" and f2.look == "hero_meshy" and f1.slot == host.slot and f2.slot == guest.slot and f1.pos.distance_to(host.pos) < 0.01 and f2.pos.distance_to(guest.pos) < 0.01
	var before: Array = st.pack_dynamic()
	var before_raw: PackedByteArray = before[0][7]
	var foe := GameState.Enemy.new()
	foe.id = 9001
	foe.kind = "orc"
	foe.alive = true
	foe.hp = 1.0
	foe.max_hp = 1.0
	st.enemies[9001] = foe
	var packets: Array = st.pack_dynamic()
	var raw: PackedByteArray = packets[0][7]
	# Запись врага 12 байт: новый орк добавляет ровно столько, облик героя туда не влез.
	var enemy_bytes := raw.size() == before_raw.size() + 12
	print("  облик: по умолчанию %s, слот не модель %s, снимок %s, полный %s, враг +%d байт" % ["да" if defaults else "нет", "да" if swapped else "нет", "да" if dyn else "нет", "да" if full else "нет", raw.size() - before_raw.size()])
	return defaults and swapped and dyn and full and enemy_bytes


## Лежащего, живой держит E рядом: остаток уходит в REVIVE_MUL раз быстрее обычного тика.
func _revive_near() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h1 := sim.add_hero(1)
	var h2 := sim.add_hero(2)
	h1.pos = Vector3(40.0, st.ground(40.0, 40.0), 40.0)
	h1.alive = false
	h1.respawn = 9.0
	h2.pos = Vector3(41.0, st.ground(41.0, 40.0), 40.0)
	var hint: bool = st.revive_offer(h2).get("target") == h1
	var before := h1.respawn
	sim.tick(Defs.TICK)
	var plain := before - h1.respawn
	before = h1.respawn
	sim.command(2, ["revive"])
	sim.tick(Defs.TICK)
	var helped := before - h1.respawn
	print("  подъём рядом: без E %.4f с за тик, с E %.4f" % [plain, helped])
	return hint and _near(plain, Defs.TICK) and _near(helped, Defs.TICK * Defs.REVIVE_MUL)


## В одиночной партии поднимать некого: та же команда ход таймера не меняет.
func _revive_solo() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(40.0, st.ground(40.0, 40.0), 40.0)
	h.alive = false
	h.respawn = 9.0
	sim.command(1, ["revive"])
	var before := h.respawn
	sim.tick(Defs.TICK)
	var got := before - h.respawn
	print("  подъём в одиночной: %.4f с за тик" % got)
	return st.revive_offer(h).is_empty() and _near(got, Defs.TICK)


## Живой дальше REVIVE_REACH от лежащего: команда есть, ускорения нет.
func _revive_far() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h1 := sim.add_hero(1)
	var h2 := sim.add_hero(2)
	h1.pos = Vector3(40.0, st.ground(40.0, 40.0), 40.0)
	h1.alive = false
	h1.respawn = 9.0
	h2.pos = Vector3(50.0, st.ground(50.0, 40.0), 40.0)
	sim.command(2, ["revive"])
	var before := h1.respawn
	sim.tick(Defs.TICK)
	var got := before - h1.respawn
	print("  подъём издалека: %.4f с за тик" % got)
	return st.revive_offer(h2).is_empty() and _near(got, Defs.TICK)


## Снимок подвижного уносит солдат в чистое состояние: число, вид, место, здоровье.
func _army_snap() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	if yard == null or not ("soldiers" in st):
		print("  снимок: было 0, стало 0, вид нет, место 0.00, здоровье 0.0")
		return false
	_army_stock(st, 40, 40)
	_army_ticks(sim, every + 0.2)
	var list := _army_living(st)
	if list.is_empty():
		print("  снимок: было 0, стало 0, вид нет, место 0.00, здоровье 0.0")
		return false
	var man = list[0]
	var kind := String(man.kind)
	man.hp = 73.5
	man.pos = Vector3(-16.5, st.ground(-16.5, 6.25), 6.25)
	var home := int(man.home)
	var squad := int(man.squad)
	var n := _army_living(st).size()
	var fresh := GameState.new(WorldMap.new(7))
	for packet in st.pack_dynamic():
		fresh.unpack_dynamic(packet, 1)
	var back := _army_living(fresh)
	var got = back[0] if back.size() == 1 else null
	var place := 99.0
	var hp := -1.0
	var same := false
	var got_kind := "нет"
	if got != null:
		got_kind = String(got.kind)
		var gp: Vector3 = got.pos
		place = _xy(gp, man.pos)
		hp = float(got.hp)
		same = got_kind == kind and int(got.home) == home and int(got.squad) == squad
	print("  снимок: было %d, стало %d, вид %s, место %.2f, здоровье %.1f" % [n, back.size(), got_kind, place, hp])
	return n == 1 and back.size() == 1 and same and place <= 0.02 and absf(hp - 73.5) <= 0.02


## Две пары ворот на одной прямой. Со старта боковой шаг не нужен вовсе,
## при промахе на 5 см герой обходит косяк, не срезая угол сквозь кладку.
func _hero_gate() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var left := sim.add_hero(1)
	var right := sim.add_hero(2)
	var ok := left.pos.x < 0.0 and right.pos.x > 0.0 and _xy(left.pos, right.pos) > 2.0 * Defs.HERO_RADIUS
	for h: GameState.Hero in [left, right]:
		ok = absf(h.pos.x) + Defs.HERO_RADIUS < Defs.CELL and ok
		for miss in [false, true]:
			var x := signf(h.pos.x) * 1.6 if miss else h.pos.x
			for way: float in [1.0, -1.0]:
				var z := h.pos.z if way > 0.0 else 33.0
				var pos := Vector3(x, st.ground(x, z), z)
				var step := Vector3.BACK * (way * Defs.HERO_SPEED / 60.0)
				for i in 210:
					var prev := pos
					pos = st.hero_try_step(pos, step)
					if not st.hero_fits(pos.x, pos.z) or _xy(prev, pos) > step.length() + 0.00001:
						print("  недопустимый шаг у ворот ", prev, " → ", pos)
						return false
					pos.y = st.hero_surface_y(pos.x, pos.z, prev)
				var passed := pos.z > 27.0 if way > 0.0 else pos.z < 10.0
				var shift := absf(pos.x - x)
				var aligned := shift > 0.0 and shift <= 0.15 if miss else is_zero_approx(shift)
				print("  ворота героя: x %.2f → %.2f, z %.2f → %.2f, проход %s" % [x, pos.x, z, pos.z, passed])
				ok = passed and aligned and ok

	# Снаружи у северной стены тот же шаг помогает только после прорубки ворот.
	var at := Vector3(1.6, 0, -Defs.WALL - 1.46)
	var short := Vector3.BACK * 0.02
	var wall := st.hero_try_step(at, short) == at
	sim.open_gate_cuts()
	var next := st.hero_try_step(at, short)
	var slide := next.x < at.x and _xy(at, next) <= short.length() + 0.00001 and st.hero_fits(next.x, next.z)
	var wide := Vector3(1.9, 0, at.z)
	var held := st.hero_try_step(wide, short) == wide and not st.hero_fits(at.x, -Defs.WALL)
	for i in 5:
		sim._emit(["crater", 1.0, -Defs.WALL, 2.7, 0.85])
	var crater := not st.hero_can_enter(WorldMap.cell_of(1.0, -Defs.WALL)) and st.hero_try_step(at, short) == at
	print("  север: упор в стену %s, короткий шаг %s, широкий промах %s, воронка %s" % [wall, slide, held, crater])

	# У боковых ворот кольца меняются оси. После разрушения в проёме остаётся только брешь.
	var sec := _struct_near(st, "rwall", Vector3(Defs.RING, 0, 12))
	var gate := st.struct_at(WorldMap.cell_of(Defs.RING, 1.6))
	if sec == null or gate == null or gate.kind != "rgate":
		return false
	st.stock = {"wood": 200, "stone": 200, "iron": 0, "crystal": 0}
	left.pos = sec.pos + Vector3.RIGHT * 4.0
	sim.command(left.id, ["use"])
	var east := Vector3(Defs.RING + 1.46, 0, 1.6)
	var step_in := Vector3.LEFT * 0.1
	var ring := gate.alive() and st.hero_try_step(east, step_in).z < east.z
	sim._damage_struct(gate, gate.hp, gate.pos)
	var breach := not gate.alive() and st.hero_try_step(east, step_in) == east
	print("  восток: скольжение у ворот %s, без подруливания у бреши %s" % [ring, breach])
	return ok and wall and slide and held and crater and ring and breach


# ---------- северные ворота: прорубка среднего сегмента ----------

## Средний сегмент наружной стены на линии −WALL. До покупки это стена.
func _north_segment(st: GameState) -> GameState.Struct:
	for s: GameState.Struct in st.structs:
		if absf(s.pos.x) < 0.2 and absf(s.pos.z + Defs.WALL) < 0.2:
			return s
	return null


func _north_place(st: GameState, h: GameState.Hero, seg: GameState.Struct, side: float) -> void:
	var z := seg.pos.z + side
	h.pos = Vector3(seg.pos.x, st.ground(seg.pos.x, z), z)
	h.alive = true
	h.mount = -1


## Герой проходит сегмент, только если встаёт на его клетки. Враг — если клетка ему открыта.
func _north_hero_through(st: GameState, seg: GameState.Struct) -> bool:
	if not st.hero_fits(seg.pos.x, seg.pos.z):
		return false
	for c in seg.cells:
		if not st.hero_can_enter(int(c)):
			return false
	return true


func _north_enemy_through(sim: Sim, seg: GameState.Struct) -> bool:
	for c in seg.cells:
		if sim._enemy_can_enter(int(c), false):
			return true
	return false


func _north_buy_at(sim: Sim) -> GameState.Struct:
	var st := sim.st
	var h := sim.add_hero(1)
	var seg := _north_segment(st)
	st.stock = {"wood": 200, "stone": 200, "iron": 200, "crystal": 20}
	_north_place(st, h, seg, 3.2)
	sim.command(1, ["use"])
	return seg


func _north_gate() -> bool:
	var ok := true
	ok = _north_buy() and ok
	ok = _north_pass() and ok
	ok = _north_rules() and ok
	ok = _north_paths() and ok
	ok = _north_net() and ok
	return ok


## Полный склад списывает ровно 60/40/15. Повторно купить нельзя. Без дерева — ноль списаний.
func _north_buy() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var seg := _north_segment(st)
	if seg == null:
		print("  северные ворота, покупка: сегмент не найден, списано 0/0/0, повторно 0, без ресурсов 0")
		return false
	st.stock = {"wood": 100, "stone": 80, "iron": 40, "crystal": 3}
	_north_place(st, h, seg, -3.2)
	var hint_out := 1 if st.options_for(h).has("use") else 0
	_north_place(st, h, seg, 3.2)
	var hint_in := 1 if st.options_for(h).has("use") else 0
	sim.command(1, ["use"])
	var wood := 100 - int(st.stock["wood"])
	var stone := 80 - int(st.stock["stone"])
	var iron := 40 - int(st.stock["iron"])
	var crystal := 3 - int(st.stock["crystal"])
	var left_w := int(st.stock["wood"])
	var left_s := int(st.stock["stone"])
	var left_i := int(st.stock["iron"])
	sim.command(1, ["use"])
	var again: int = absi(int(st.stock["wood"]) - left_w) + absi(int(st.stock["stone"]) - left_s) + absi(int(st.stock["iron"]) - left_i)
	var gates := 0
	for s: GameState.Struct in st.structs:
		if s.kind == "gate":
			gates += 1
	var st0 := GameState.new(WorldMap.new(7))
	var sim0 := Sim.new(st0, 7)
	var h0 := sim0.add_hero(1)
	var seg0 := _north_segment(st0)
	st0.stock = {"wood": 59, "stone": 40, "iron": 15, "crystal": 0}
	_north_place(st0, h0, seg0, 3.2)
	var broke_hint := 1 if st0.options_for(h0).has("use") else 0
	sim0.command(1, ["use"])
	var broke: int = absi(int(st0.stock["wood"]) - 59) + absi(int(st0.stock["stone"]) - 40) + absi(int(st0.stock["iron"]) - 15)
	print("  северные ворота, покупка: списано %d/%d/%d (ждали 60/40/15), кристаллы %d, повторно %d, ворот %d, подсказка снаружи/внутри %d/%d, без ресурсов %d (подсказка %d), вид %s/%s" % [wood, stone, iron, crystal, again, gates, hint_out, hint_in, broke, broke_hint, seg.kind, seg0.kind])
	return wood == 60 and stone == 40 and iron == 15 and crystal == 0 and again == 0 and gates == 2 and hint_out == 1 and hint_in == 1 and broke == 0 and broke_hint == 1 and seg.kind == "gate" and seg0.kind == "wall" and seg.hp == float(Defs.STRUCT["gate"]["hp"]) and seg.max_hp == seg.hp


## До покупки герой на клетках сегмента не стоит, после — стоит. Враг не входит ни до, ни после.
func _north_pass() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var seg := _north_segment(st)
	if seg == null:
		print("  проход: герой до 0 после 0, враг до 0 после 0")
		return false
	var hero_before := 1 if _north_hero_through(st, seg) else 0
	var foe_before := 1 if _north_enemy_through(sim, seg) else 0
	seg = _north_buy_at(sim)
	var hero_after := 1 if _north_hero_through(st, seg) else 0
	var foe_after := 1 if _north_enemy_through(sim, seg) else 0
	print("  проход: герой до %d после %d, враг до %d после %d" % [hero_before, hero_after, foe_before, foe_after])
	return hero_before == 0 and hero_after == 1 and foe_before == 0 and foe_after == 0


## После покупки сегмент чинится деревом, огненная стрела его жжёт, болт героя сквозь него не летит.
func _north_rules() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var seg := _north_buy_at(sim)
	if seg == null:
		print("  ворота во всём: дерево 0 камень 0, горение 0.00, орк 0/0")
		return false
	var h: GameState.Hero = st.heroes[1]
	seg.hp = seg.max_hp - 120.0
	st.stock["wood"] = 30
	st.stock["stone"] = 30
	_north_place(st, h, seg, 3.2)
	for _i in 20:
		sim.command(1, ["repair"])
		sim.tick(Defs.TICK)
		sim.events.clear()
	var wood := 30 - int(st.stock["wood"])
	var stone := 30 - int(st.stock["stone"])
	h.pos = Vector3(0, st.ground(0, 0), 0)
	var e := sim.spawn_enemy("fire_archer", seg.pos + Vector3(0, 0, -8))
	e.cd = 0.0
	var burn := 0.0
	for _i in int(8.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if seg.burn > 0.0:
			burn = seg.burn
			e.alive = false
			break
	_north_place(st, h, seg, 4.0)
	h.shoot_cd = 0.0
	var orc := _plant(sim, "orc", Vector3(seg.pos.x, 0, seg.pos.z - 6.0))
	var full := orc.hp
	sim.command(1, ["shoot", Vector3(0, 0, -1)])
	_fly_shots(sim, 1.0)
	print("  ворота во всём: дерево %d камень %d, горение %.2f, орк %.0f/%.0f, прочность %.0f" % [wood, stone, burn, orc.hp, full, seg.max_hp])
	return seg.kind == "gate" and wood > 0 and stone == 0 and burn > 0.0 and orc.hp == full and seg.max_hp == float(Defs.STRUCT["gate"]["hp"])


## После покупки с севера есть путь к камню души, и ночь оттуда идёт без залипших.
func _north_paths() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var seg := _north_buy_at(sim)
	if seg == null or seg.kind != "gate":
		print("  пути: с северо-запада -1, с северо-востока -1, залипло -1")
		return false
	for _i in 20:
		sim.tick(Defs.TICK)
		sim.events.clear()
	var pen := sim._penalty(seg)
	var price: Array[int] = []
	var names: Array[String] = []
	for i in Defs.SPAWNS.size():
		var p: Vector3 = Defs.SPAWNS[i]
		if p.z > -40.0:
			continue
		price.append(sim._field[WorldMap.cell_of(p.x, p.z)])
		names.append(Defs.SPAWN_NAME[i])
	sim.remove_hero(1)
	st.day = 6
	st.phase = "day"
	st.phase_left = 0.0
	sim.tick(Defs.TICK)
	sim.events.clear()
	var north: Array[Vector3] = []
	for i in Defs.SPAWNS.size():
		var p: Vector3 = Defs.SPAWNS[i]
		if p.z < -40.0:
			north.append(p)
	for i in sim._queue.size():
		var rec: Dictionary = sim._queue[i]
		rec["pos"] = north[i % north.size()]
	var mark := {}
	var total := 0
	var off_north := 0
	for _tick in 30 * 210:
		sim.tick(Defs.TICK)
		sim.events.clear()
		st.sanctuary.hp = st.sanctuary.max_hp
		for e: GameState.Enemy in st.enemies.values():
			if e.camp >= 0 or not e.alive:
				continue
			if not mark.has(e.id):
				mark[e.id] = [e.pos, e.act_seq, st.time]
				total += 1
				if e.home.z >= -40.0:
					off_north += 1
			var m: Array = mark[e.id]
			if e.act_seq != int(m[1]) or Vector2(e.pos.x - m[0].x, e.pos.z - m[0].z).length() > 1.0:
				mark[e.id] = [e.pos, e.act_seq, st.time]
	var stuck := 0
	for e: GameState.Enemy in st.enemies.values():
		if e.camp >= 0 or not e.alive or st.time - float(mark[e.id][2]) < 25.0:
			continue
		if Vector2(e.pos.x - st.sanctuary.pos.x, e.pos.z - st.sanctuary.pos.z).length() < 10.0:
			continue
		stuck += 1
		if stuck <= 4:
			var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
			print("    залип %s в (%.1f, %.1f): клетка %d, цена пути %d" % [e.kind, e.pos.x, e.pos.z, st.map.cells[cell], sim._field[cell]])
	var reach := price.size() == 2
	for v in price:
		reach = reach and v < Sim.INF
	print("  пути: %s %d, %s %d, штраф %d, врагов %d, залипло %d" % [names[0], price[0], names[1], price[1], pen, total, stuck])
	return reach and stuck == 0 and total > 0 and pen == 150 and off_north == 0


## Полный снимок и событие покупки приносят ворота в чистое состояние.
func _north_net() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var seg := _north_buy_at(sim)
	if seg == null:
		print("  сеть: полный wall проход 0, событие wall проход 0")
		return false
	var cell := int(seg.cells[0])
	var client := GameState.new(WorldMap.new(7))
	client.unpack_full(st.pack_full())
	var got := client.structs[seg.id]
	var full_pass := 1 if client.hero_can_enter(cell) and got.kind == "gate" else 0
	var ev: Array = []
	for item in sim.events:
		var row: Array = item
		if String(row[0]) == "struct" and int(row[1]) == seg.id:
			ev = row
	var fresh := GameState.new(WorldMap.new(7))
	if ev.size() > 1:
		fresh.apply(ev)
	var back := fresh.structs[seg.id]
	var ev_pass := 1 if fresh.hero_can_enter(cell) and back.kind == "gate" else 0
	print("  сеть: полный %s проход %d, событие %s проход %d" % [got.kind, full_pass, back.kind, ev_pass])
	return seg.kind == "gate" and full_pass == 1 and ev_pass == 1 and got.model == seg.model and back.model == seg.model


func _step_sim(sim: Sim) -> void:
	var t0 := Time.get_ticks_usec()
	sim.tick(Defs.TICK)
	var spent := Time.get_ticks_usec() - t0
	if spent > _tick_worst_us:
		_tick_worst_us = spent
		_worst_fields_us = sim._tick_fields
	sim.events.clear()


func _run_sim(sim: Sim, seconds: float) -> void:
	var n := int(round(seconds / Defs.TICK))
	for _i in n:
		_step_sim(sim)


func _sortie_world(dirs: Array) -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.fill_barracks()
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = dirs
	return {"sim": sim, "st": st}


func _army_leader(st: GameState) -> GameState.Soldier:
	for u in st.soldiers.values():
		var s: GameState.Soldier = u
		if s.alive and s.kind == "commander":
			return s
	return null


func _living_kind(st: GameState, kind: String) -> Array:
	var out: Array = []
	for u in _army_living(st):
		if String(u.kind) == kind:
			out.append(u)
	return out


func _max_from_leader(st: GameState, leader: GameState.Soldier) -> float:
	if leader == null:
		return 0.0
	var m := 0.0
	for u in _living_kind(st, "swordsman"):
		m = maxf(m, _xy(u.pos, leader.pos))
	return m


func _in_live_wall(st: GameState, p: Vector3) -> bool:
	var s := st.struct_at(WorldMap.cell_of(p.x, p.z))
	return s != null and s.blocks and s.alive() and (s.kind == "wall" or s.kind == "cwall")


func _on_gate_cell(st: GameState, p: Vector3) -> bool:
	var s := st.struct_at(WorldMap.cell_of(p.x, p.z))
	return s != null and s.alive() and s.kind == "gate"


## Снаружи южных ворот, у стены, но не у точки рождения волны.
func _south_meet(p: Vector3) -> bool:
	return p.z > Defs.WALL + 1.5 and p.z < Defs.WALL + 18.0 and absf(p.x) < 16.0


func _north_meet(p: Vector3) -> bool:
	return p.z < -(Defs.WALL + 1.5) and p.z > -(Defs.WALL + 18.0) and absf(p.x) < 46.0


func _west_meet(p: Vector3) -> bool:
	return p.x < -(Defs.WALL + 1.5) and p.x > -(Defs.WALL + 18.0) and absf(p.z) < 40.0


## В очереди, чтобы волна не кончилась: наружу не выходят, пока t далеко.
func _queue_lane(sim: Sim, kind: String, dir_i: int, n: int) -> void:
	var at: Vector3 = Defs.SPAWNS[dir_i]
	for _i in n:
		sim._queue.append({"t": 9999.0, "kind": kind, "pos": at, "lane": dir_i})


func _wait_south(sim: Sim, st: GameState, seconds: float) -> bool:
	var steps := int(round(seconds / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		var leader := _army_leader(st)
		if leader != null and _south_meet(leader.pos):
			return true
	return false


## Ночь, враг с юга: командир снаружи у южных ворот, мечники при нём, враг ранен солдатами.
func _army_sortie() -> bool:
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	_queue_lane(sim, "goblin", 0, 1)
	var orc := _plant(sim, "orc", Vector3(0.0, 0.0, 40.0))
	var reached := false
	var hurt := 0.0
	var gap := 99.0
	var swords := 0
	var where := Vector3.ZERO
	var steps := int(round(45.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		var leader := _army_leader(st)
		if leader == null:
			continue
		where = leader.pos
		swords = _living_kind(st, "swordsman").size()
		gap = _max_from_leader(st, leader)
		hurt = orc.max_hp - orc.hp
		if _south_meet(leader.pos) and swords >= 4 and gap <= 12.0 and hurt > 0.0:
			reached = true
			break
	print("  вылазка: командир (%.1f, %.1f), мечников %d, дальше всех %.1f м, урон %.0f" % [where.x, where.z, swords, gap, hurt])
	return reached


## Враг уже у восточной стены, не на пути от входа. Живые мечники выходят к нему, а не стоят во дворе.
func _army_at_wall() -> bool:
	var pack := _sortie_world([2])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	var at := Vector3(Defs.WALL + 3.0, 0.0, 8.0)
	var orc := _plant(sim, "orc", at)
	orc.lane = 2
	orc.max_hp = 100000.0
	orc.hp = orc.max_hp
	var steps := int(round(30.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, at)
		_step_sim(sim)
	var swords := 0
	var outside := 0
	var near := 0
	for u in _living_kind(st, "swordsman"):
		var man: GameState.Soldier = u
		swords += 1
		if st.inside_walls(man.pos):
			continue
		outside += 1
		if _xy(man.pos, at) <= 10.0:
			near += 1
	var leader := _army_leader(st)
	var lp := leader.pos if leader != null else Vector3.ZERO
	print("  у стены: лидер (%.1f, %.1f), мечников %d, снаружи %d, у врага %d" % [lp.x, lp.z, swords, outside, near])
	return swords >= 4 and outside >= 4 and near >= 4

## Враг только с севера: выход через южные ворота, место встречи на севере, в живой стене никого.
func _army_around() -> bool:
	var pack := _sortie_world([3])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	_queue_lane(sim, "orc", 3, 1)
	var wall_ticks := 0
	var gated := {}
	var reached := false
	var where := Vector3.ZERO
	var gap := 99.0
	var steps := int(round(90.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		for u in _army_living(st):
			var p: Vector3 = u.pos
			if _in_live_wall(st, p):
				wall_ticks += 1
			if _on_gate_cell(st, p):
				gated[int(u.id)] = true
		var leader := _army_leader(st)
		if leader == null:
			continue
		where = leader.pos
		gap = _max_from_leader(st, leader)
		var swords := _living_kind(st, "swordsman")
		if not _north_meet(leader.pos) or swords.size() < 4 or gap > 14.0:
			continue
		var all_gate := true
		for u in _army_living(st):
			if not gated.has(int(u.id)):
				all_gate = false
		if all_gate:
			reached = true
			break
	var through := 0
	for u in _army_living(st):
		if gated.has(int(u.id)):
			through += 1
	print("  обход: командир (%.1f, %.1f), дальше всех %.1f м, через ворота %d, в стене %d" % [where.x, where.z, gap, through, wall_ticks])
	return reached and wall_ticks == 0


## С одной стороны врагов втрое больше — идут туда; сторона пуста — переходят на другую.
func _army_pick() -> bool:
	var pack := _sortie_world([0, 1])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	_queue_lane(sim, "orc", 0, 3)
	_queue_lane(sim, "orc", 1, 1)
	var south := false
	var where := Vector3.ZERO
	var steps := int(round(50.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		var leader := _army_leader(st)
		if leader != null and _south_meet(leader.pos):
			south = true
			where = leader.pos
			break
	var keep: Array = []
	for item in sim._queue:
		var q: Dictionary = item
		if int(q.get("lane", -1)) != 0:
			keep.append(q)
	sim._queue = keep
	var west := false
	var where2 := Vector3.ZERO
	if south:
		steps = int(round(55.0 / Defs.TICK))
		for _i in steps:
			_step_sim(sim)
			var leader2 := _army_leader(st)
			if leader2 != null and _west_meet(leader2.pos):
				west = true
				where2 = leader2.pos
				break
	print("  выбор: юг %s в (%.1f, %.1f), запад %s в (%.1f, %.1f)" % [south, where.x, where.z, west, where2.x, where2.z])
	return south and west


## На марше мечник не отрывается от командира дальше 14 м. Первые секунды сбора не считаются.
func _army_ranks() -> bool:
	var pack := _sortie_world([3])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	_queue_lane(sim, "orc", 3, 1)
	var leader := _army_leader(st)
	var start := leader.pos if leader != null else Vector3.ZERO
	var worst := 0.0
	var travelled := 0.0
	var t := 0.0
	var steps := int(round(45.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		t += Defs.TICK
		leader = _army_leader(st)
		if leader == null:
			continue
		travelled = maxf(travelled, _xy(leader.pos, start))
		if t >= 4.0:
			worst = maxf(worst, _max_from_leader(st, leader))
		if travelled > 36.0 and t >= 12.0:
			break
	print("  строй: дальше всех %.1f м, командир прошёл %.1f м" % [worst, travelled])
	return travelled > 20.0 and worst > 0.0 and worst <= 14.0


## Командира убили снаружи — мечники дома и не выходят, пока не появится новый; с ним снова наружу.
func _army_leaderless() -> bool:
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	_queue_lane(sim, "orc", 0, 1)
	var left := _wait_south(sim, st, 40.0)
	var leader := _army_leader(st)
	if leader != null:
		leader.alive = false
		leader.hp = 0.0
	var yard := _army_pad(st)
	var muster := _army_muster(st, yard)
	var home := false
	var slipped := 0
	var again := false
	var home_d := 99.0
	var watch := false
	if left:
		var steps := int(round(70.0 / Defs.TICK))
		for _i in steps:
			_step_sim(sim)
			var swords := _living_kind(st, "swordsman")
			var far := 0.0
			var outside := 0
			for u in swords:
				var p: Vector3 = u.pos
				far = maxf(far, _xy(p, muster))
				if not st.inside_walls(p):
					outside += 1
			home_d = far
			var chief := _army_leader(st)
			if swords.size() >= 4 and outside == 0 and far <= 10.0:
				home = true
				watch = chief == null
			if watch and chief == null and outside > 0:
				slipped += outside
			if home and chief != null and _south_meet(chief.pos):
				again = true
				break
	print("  без командира: вышел %s, дома %.1f м, выходов %d, снова %s" % [left, home_d, slipped, again])
	return left and home and slipped == 0 and again


## Враг уже во дворе важнее направления: отряд снаружи возвращается и убивает его.
func _army_breach() -> bool:
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	_queue_lane(sim, "goblin", 0, 1)
	var left := _wait_south(sim, st, 40.0)
	var orc: GameState.Enemy = null
	var hp := 0.0
	if left:
		orc = _plant(sim, "orc", Vector3(0.0, 0.0, 6.0))
		hp = orc.hp
		var steps := int(round(40.0 / Defs.TICK))
		for _i in steps:
			_step_sim(sim)
			hp = orc.hp
			if not orc.alive:
				break
	else:
		print("  прорыв: не вышел, орк %.0f из %.0f" % [0.0, 0.0])
		return false
	print("  прорыв: орк %.0f из %.0f" % [hp, orc.max_hp])
	return not orc.alive


## Волна кончилась и настал день — живые возвращаются каждый на своё место.
func _army_dawn() -> bool:
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	_queue_lane(sim, "orc", 0, 1)
	var left := _wait_south(sim, st, 40.0)
	var worst := 99.0
	var back := false
	var n := 0
	if left:
		sim._queue.clear()
		st.phase = "day"
		st.phase_left = 400.0
		var steps := int(round(45.0 / Defs.TICK))
		for _i in steps:
			_step_sim(sim)
			var list := _army_living(st)
			n = list.size()
			worst = 0.0
			var all := n >= 6
			for u in list:
				var d := _xy(u.pos, u.slot)
				worst = maxf(worst, d)
				if d > 4.0:
					all = false
			if all:
				back = true
				break
	print("  рассвет: выходил %s, живых %d, дальше всех от места %.1f м" % [left, n, worst])
	return left and back


## Днём на площадке без лазарета рана стоит, с лазаретом сходится с заданной скоростью.
func _army_mend() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.fill_barracks()
	var man: GameState.Soldier = null
	for u in _army_living(st):
		if String(u.kind) == "swordsman":
			man = u
			break
	if man == null:
		print("  лечение: без 0.0, с лазаретом 0.0 за 2.0 с (ждали %.1f)" % (Defs.SORTIE_HEAL * 2.0))
		return false
	man.hp = 40.0
	man.pos = man.slot
	_run_sim(sim, 2.0)
	var bare := man.hp
	var inf := _of_kind(st, "infirmary")
	inf.built = true
	inf.blocks = true
	inf.hp = inf.max_hp
	man.hp = 40.0
	man.pos = man.slot
	_run_sim(sim, 2.0)
	var healed := man.hp
	var want := 40.0 + Defs.SORTIE_HEAL * 2.0
	print("  лечение: без %.1f, с лазаретом %.1f за 2.0 с (ждали %.1f)" % [bare, healed, want])
	return absf(bare - 40.0) <= 0.2 and absf(healed - want) <= 0.3


## Держит бойца на точке и возвращает, сколько жизни прибавилось. Шаг после лечения
## уводит работягу к двери, поэтому место ставим заново: меряем площадку, не путь.
func _mend_hold(sim: Sim, u: GameState.Soldier, at: Vector3, seconds: float) -> float:
	var before := u.hp
	var n := int(round(seconds / Defs.TICK))
	for _i in n:
		u.pos = at
		u.alive = true
		u.hidden = false
		if u.kind == "worker":
			u.job = "wait"
			u.task_at = 1000.0
			u.node_id = -1
		sim._tick_soldiers(Defs.TICK)
	return u.hp - before


## Днём во дворе при живом лазарете работяга набирает SORTIE_HEAL в секунду и не выше max_hp.
## Без лазарета, ночью и вне двора не лечится. Мечник на площадке лечится по-прежнему.
func _worker_mend() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var hut := _of_kind(st, "hut")
	var inf := _of_kind(st, "infirmary")
	var yard := _army_pad(st)
	if hut == null or inf == null or yard == null:
		print("  работяга, лечение: нет хижины, лазарета или казармы")
		return false
	hut.built = true
	hut.blocks = true
	hut.hp = hut.max_hp
	st.phase = "day"
	st.phase_left = 400.0
	var man := sim._spawn_soldier(hut, "worker")
	var sword := sim._spawn_soldier(yard, "swordsman")
	var yard_at := st.muster_point(hut)
	yard_at.y = st.ground(yard_at.x, yard_at.z)
	var out_at := yard_at + Vector3(24.0, 0.0, 0.0)
	out_at.y = st.ground(out_at.x, out_at.z)
	man.pos = yard_at
	var in_yard := sim._on_yard(man)
	man.pos = out_at
	var out_yard := sim._on_yard(man)
	sword.pos = sword.slot
	var sword_yard := sim._on_yard(sword)
	var seconds := 1.0
	var want := Defs.SORTIE_HEAL * seconds
	man.hp = 10.0
	var bare := _mend_hold(sim, man, yard_at, seconds)
	inf.built = true
	inf.blocks = true
	inf.hp = inf.max_hp
	st.phase = "night"
	man.hp = 10.0
	var night := _mend_hold(sim, man, yard_at, seconds)
	st.phase = "day"
	man.hp = 10.0
	var outside := _mend_hold(sim, man, out_at, seconds)
	man.hp = 10.0
	var healed := _mend_hold(sim, man, yard_at, seconds)
	man.hp = man.max_hp - 1.0
	_mend_hold(sim, man, yard_at, seconds)
	var capped := man.hp
	sword.hp = 40.0
	var sword_gain := _mend_hold(sim, sword, sword.slot, seconds)
	print("  работяга, лечение: без %.2f, ночь %.2f, снаружи %.2f, двор %.2f (ждали %.1f), потолок %.1f/%.1f, мечник %.2f" % [bare, night, outside, healed, want, capped, man.max_hp, sword_gain])
	return in_yard and not out_yard and sword_yard and absf(bare) <= 0.05 and absf(night) <= 0.05 and absf(outside) <= 0.05 and absf(healed - want) <= 0.05 and absf(capped - man.max_hp) <= 0.05 and absf(sword_gain - want) <= 0.05


## Без улучшения лазарет доктора не готовит. С улучшением лечит раненого рядом и к врагу не идёт.
func _doctor_rules() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var inf := _of_kind(st, "infirmary")
	if yard == null or inf == null:
		print("  доктора: нет казармы или лазарета")
		return false
	inf.built = true
	inf.blocks = true
	inf.hp = inf.max_hp
	st.stock = {"wood": 400, "stone": 200, "iron": 40, "crystal": 8}
	var every := float(Defs.STRUCT["infirmary"]["every"])
	var heal: Dictionary = Defs.SOLDIERS["doctor"]["heal"]
	var amount := float(heal["hp"])
	_army_ticks(sim, every * 2.0 + 0.5)
	var before := _living_kind(st, "doctor").size()
	var hero := sim.add_hero(1)
	hero.pos = inf.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["upgrade"])
	_army_ticks(sim, every + 0.4)
	var docs := _living_kind(st, "doctor")
	var trained := docs.size()
	var gain := 0.0
	var moved := 0.0
	var dist0 := 0.0
	var dist1 := 0.0
	if trained == 1:
		var doc: GameState.Soldier = docs[0]
		var man := sim._spawn_soldier(yard, "swordsman")
		var back_pos := man.pos
		var back_slot := man.slot
		var spot := Vector3(0.0, st.ground(0.0, 40.0), 40.0)
		doc.pos = spot
		man.pos = spot + Vector3(1.2, 0.0, 0.0)
		man.pos.y = st.ground(man.pos.x, man.pos.z)
		man.slot = man.pos
		man.hp = 40.0
		var hp0 := man.hp
		_army_ticks(sim, 0.4)
		gain = man.hp - hp0
		man.pos = back_pos
		man.slot = back_slot
		doc.pos = doc.slot
		doc.pos.y = st.ground(doc.pos.x, doc.pos.z)
		var foe_at := st.muster_point(inf)
		var orc := sim.spawn_enemy("orc", foe_at)
		foe_at = orc.pos
		dist0 = _xy(doc.pos, orc.pos)
		var origin := doc.pos
		var steps := int(round(2.0 / Defs.TICK))
		for _i in steps:
			_hold_enemy(st, orc, foe_at)
			sim.tick(Defs.TICK)
			sim.events.clear()
		moved = _xy(doc.pos, origin)
		dist1 = _xy(doc.pos, orc.pos)
	var closed := dist0 - dist1
	print("  доктора: до улучшения %d, ярус %d, вышло %d, лечение %+.1f (ждали %.0f), к врагу шаг %.2f, дистанция %.1f→%.1f" % [before, inf.tier, trained, gain, amount, moved, dist0, dist1])
	return before == 0 and inf.tier == 2 and trained == 1 and absf(gain - amount) <= 0.25 and dist0 > 6.0 and moved < 0.75 and closed < 0.6


## Враг стоит и не бьёт: иначе он перебьёт отряд раньше срока и число дошедших станет случайным.
func _pin_foe(st: GameState, e: GameState.Enemy, at: Vector3) -> void:
	e.alive = true
	e.hp = e.max_hp
	e.cd = 1000.0
	# Замах без удара: враг не шагает и не бьёт, иначе число дошедших плывёт.
	e.attack_t = 0.0
	e.hit_done = true
	e.pos = Vector3(at.x, st.ground(at.x, at.z), at.z)


## Ночь, отряд на зерне 7. Враг внутри стен. leader_inside — командир уже у него.
func _keep_fight(at: Vector3, leader_inside: bool, break_door: bool) -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.fill_barracks(false)
	st.phase = "night"
	st.night_time = 1.0
	st.phase_left = 100000.0
	if break_door:
		for s: GameState.Struct in st.structs:
			if s.kind == "cdoor":
				s.hp = 0.0
	var leader := _army_leader(st)
	if leader_inside and leader != null:
		leader.pos = Vector3(-4.1, st.ground(-4.1, 2.4), 2.4)
	var foe := _plant(sim, "troll", at)
	foe.max_hp = 100000.0
	foe.hp = foe.max_hp
	var worst := 0.0
	var idle := {}
	var prev := {}
	var steps := int(round(40.0 / Defs.TICK))
	for _i in steps:
		_pin_foe(st, foe, at)
		_step_sim(sim)
		for u in _army_living(st):
			var s: GameState.Soldier = u
			var id := int(s.id)
			var p: Vector3 = s.pos
			var moved := false
			if prev.has(id):
				var was: Vector3 = prev[id]
				moved = _xy(p, was) > 0.05
			prev[id] = p
			if absf(p.x) < Defs.KEEP - 1.0 and absf(p.z) < Defs.KEEP - 1.0:
				idle[id] = 0.0
				continue
			var t := 0.0
			if idle.has(id) and not moved:
				t = float(idle[id]) + Defs.TICK
			idle[id] = t
			worst = maxf(worst, t)
	_pin_foe(st, foe, at)
	var near := 0
	var total := 0
	var close := 99.0
	for u in _army_living(st):
		var s: GameState.Soldier = u
		total += 1
		var d := _xy(s.pos, foe.pos)
		close = minf(close, d)
		var reach := float(Defs.SOLDIERS[s.kind]["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
		if d <= reach:
			near += 1
	return {"near": near, "total": total, "idle": worst, "close": close}


## Враг в донжоне за камнем души: прямая упирается в камень, обход — вокруг него.
func _army_keep_stone() -> bool:
	var got := _keep_fight(Vector3(0.0, 0.0, -6.0), false, false)
	var near := int(got["near"])
	var total := int(got["total"])
	var close := float(got["close"])
	print("  цитадель, за камнем: в ударе %d из %d, ближний %.2f м" % [near, total, close])
	# Вдоль стены донжона в круг удара влезают двое: хорда короче трёх шагов.
	return near >= 2


## Командир уже внутри. Мечники не должны замереть снаружи стены дольше 5 с.
func _army_keep_in() -> bool:
	var got := _keep_fight(Vector3(-5.0, 0.0, 0.0), true, false)
	var near := int(got["near"])
	var idle := float(got["idle"])
	var close := float(got["close"])
	print("  цитадель, командир внутри: в ударе %d, простой снаружи %.1f с, ближний %.2f м" % [near, idle, close])
	return near >= 4 and idle <= 5.0


## Та же погоня, когда врата цитадели уже разрушены.
func _army_keep_door() -> bool:
	var got := _keep_fight(Vector3(-5.0, 0.0, 0.0), true, true)
	var near := int(got["near"])
	var idle := float(got["idle"])
	var close := float(got["close"])
	print("  цитадель, дверь сломана: в ударе %d, простой снаружи %.1f с, ближний %.2f м" % [near, idle, close])
	return near >= 4 and idle <= 5.0


## Командир погиб внутри, врагов нет. Мечники выходят и доходят до площадки.
func _army_keep_home() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.fill_barracks(false)
	st.phase = "day"
	st.phase_left = 100000.0
	var leader := _army_leader(st)
	if leader != null:
		leader.pos = Vector3(-4.1, st.ground(-4.1, 2.4), 2.4)
		leader.alive = false
		leader.hp = 0.0
	var i := 0
	for u in _living_kind(st, "swordsman"):
		var s: GameState.Soldier = u
		var x := -4.0 + float(i) * 2.0
		s.pos = Vector3(x, st.ground(x, 6.0), 6.0)
		i += 1
	_run_sim(sim, 40.0)
	var muster := _army_muster(st, _army_pad(st))
	var far := 0.0
	var n := 0
	for u in _living_kind(st, "swordsman"):
		var s: GameState.Soldier = u
		far = maxf(far, _xy(s.pos, muster))
		n += 1
	print("  домой без командира: мечников %d, дальше всех %.1f м" % [n, far])
	return n >= 5 and far <= 8.0


## День, лазарет стоит. Раненый командир у южных ворот не ждёт мечников, уже стоящих на площадке.
func _army_leader_home() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.fill_barracks(false)
	st.phase = "day"
	st.phase_left = 100000.0
	var inf := _of_kind(st, "infirmary")
	inf.built = true
	inf.blocks = true
	inf.hp = inf.max_hp
	var leader := _army_leader(st)
	var muster := _army_muster(st, _army_pad(st))
	if leader == null:
		print("  командир домой: от площадки 0.0 м, здоровье 0")
		return false
	var half := leader.max_hp * 0.5
	leader.hp = half
	leader.pos = Vector3(0.0, st.ground(0.0, 20.0), 20.0)
	_run_sim(sim, 30.0)
	var dist := _xy(leader.pos, muster)
	print("  командир домой: от площадки %.1f м, здоровье %.0f" % [dist, leader.hp])
	return dist <= 8.0 and leader.hp > half + 0.5


## Шестеро против одного врага. yard — охрана площадки, иначе открытый двор к югу от цитадели.
func _ring_fight(kind: String, yard: bool) -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.fill_barracks(false)
	var at := Vector3(0.0, 0.0, 18.0)
	if yard:
		st.phase = "day"
		st.phase_left = 100000.0
		var muster := _army_muster(st, _army_pad(st))
		at = Vector3(muster.x, 0.0, muster.z + 6.0)
	else:
		st.phase = "night"
		st.night_time = 1.0
		st.phase_left = 100000.0
		for u in _army_living(st):
			var s: GameState.Soldier = u
			s.pos = Vector3(at.x, st.ground(at.x, at.z + 4.0), at.z + 4.0)
	var foe := _plant(sim, kind, at)
	foe.max_hp = 100000.0
	foe.hp = foe.max_hp
	var steps := int(round(20.0 / Defs.TICK))
	var half := steps / 2
	var prev := {}
	var travel := {}
	for i in steps:
		_pin_foe(st, foe, at)
		_step_sim(sim)
		if i < half:
			continue
		for u in _army_living(st):
			var s: GameState.Soldier = u
			var id := int(s.id)
			var p: Vector3 = s.pos
			if prev.has(id):
				var was: Vector3 = prev[id]
				travel[id] = float(travel.get(id, 0.0)) + _xy(p, was)
			prev[id] = p
	_pin_foe(st, foe, at)
	var list := _army_living(st)
	var near := 0
	var blocked := 0
	var gap := 99.0
	var walked := 0.0
	for i in list.size():
		var a: GameState.Soldier = list[i]
		var reach := float(Defs.SOLDIERS[a.kind]["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
		if _xy(a.pos, foe.pos) <= reach:
			near += 1
		if not st.hero_fits(a.pos.x, a.pos.z):
			blocked += 1
		walked = maxf(walked, float(travel.get(a.id, 0.0)))
		for j in range(i + 1, list.size()):
			var b: GameState.Soldier = list[j]
			gap = minf(gap, _xy(a.pos, b.pos))
	return {"near": near, "gap": gap, "blocked": blocked, "walked": walked, "n": list.size()}


## Крупный враг на открытом месте: все шестеро бьют и не стоят в одной точке.
func _army_ring_troll() -> bool:
	var got := _ring_fight("troll", false)
	var near := int(got["near"])
	var gap := float(got["gap"])
	var n := int(got["n"])
	print("  толпа, тролль: в ударе %d из %d, между %.2f м" % [near, n, gap])
	return n == 6 and near == 6 and gap >= 0.9


## Малый враг: вплотную не лезут друг в друга, преграду не занимают.
func _army_ring_goblin() -> bool:
	var got := _ring_fight("goblin", false)
	var near := int(got["near"])
	var gap := float(got["gap"])
	var blocked := int(got["blocked"])
	print("  толпа, гоблин: в ударе %d, между %.2f м, в стене %d" % [near, gap, blocked])
	return gap >= 0.9 and near >= 3 and blocked == 0


## Место закреплено: за последние 10 с драки с неподвижным троллем никто не нарезает круги.
func _army_ring_still() -> bool:
	var got := _ring_fight("troll", false)
	var walked := float(got["walked"])
	var gap := float(got["gap"])
	print("  не дёргаются: за 10 с %.2f м, между %.2f м" % [walked, gap])
	return walked <= 1.5 and gap >= 0.9


## Охрана площадки днём: тот же развод, не куча на враге.
func _army_ring_yard() -> bool:
	var got := _ring_fight("troll", true)
	var near := int(got["near"])
	var gap := float(got["gap"])
	print("  толпа, площадка: в ударе %d, между %.2f м" % [near, gap])
	return gap >= 0.9 and near >= 3


## Без командира и без мечников. Приказ действует на свободных, расчёт остаётся у орудия.
func _bow_order() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	sim.add_hero(2, "hero_red")
	sim.fill_crew()
	var tower := _crew_gate(st, "ballista")
	var crew := st.crew_man(tower)
	var longbow := sim._spawn_soldier(_of_kind(st, "barracks_bow"), "longbow")
	sim.command(1, ["bow_order", 3, st.day])
	if st.get("bow_side") != 3 or crew == null:
		print("  не принят приказ идти на запад")
		return false
	var copy := GameState.new(WorldMap.new(7))
	copy.unpack_full(st.pack_full())
	if copy.get("bow_side") != 3:
		return false
	sim.command(2, ["bow_order", 6, st.day])
	sim.command(2, ["bow_order", 1, st.day - 1])
	sim.command(2, ["bow_order", "север", st.day])
	if st.get("bow_side") != 3:
		return false
	sim.command(2, ["bow_order", 1, st.day])
	for ev: Array in sim.events:
		if ev[0] == "bow_order":
			copy.apply(ev)
	if copy.get("bow_side") != 1 or st.get("bow_side") != 1:
		return false
	sim.command(2, ["bow_order", -1, st.day])
	if st.get("bow_side") != -1:
		return false
	sim.command(1, ["bow_order", 3, st.day])
	sim.command(1, ["horn"])
	_army_ticks(sim, 6.2)
	if not st.is_night() or st.get("bow_side") != 3:
		return false
	_army_ticks(sim, 15.0)
	var arrived := 0
	for u: GameState.Soldier in st.soldiers.values():
		if st.on_post(u):
			continue
		var line := -Defs.WALL + 1.0 + Defs.ARCHER_INSET
		if absf(u.pos.x - line) <= Defs.ARCHER_AT and absf(u.pos.z) < 6.0 and st.inside_walls(u.pos):
			arrived += 1
		else:
			print("  не дошёл ", u.kind, " ", u.pos)
	print("  на западе ", arrived, ", расчёт остался ", st.crew_man(tower) == crew)
	if arrived != 5 or longbow.pos.x > -18.0 or st.crew_man(tower) != crew:
		return false
	st.apply(["phase", "day", st.day + 1, Defs.DAY_LEN])
	return st.get("bow_side") == -1


## Встречный бой на марше. Между двумя орками мечник меняет цель почти каждый
## тик и не успевает замахнуться, хотя оба в ударе и первый ряд свободен.
func _army_march_switch() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _two_swords(sim, st):
		return false
	sim._dirty = true
	_army_stock(st, 0, 0)
	st.phase = "night"
	st.wave_dirs = [0, 2]
	for i in 16:
		var at := Vector3((i % 5 - 2) * 1.5, 0, 63 + i / 5 * 2)
		var e := sim.spawn_enemy("orc", at if i < 10 else Vector3(at.z, 0, at.x))
		e.lane = 0 if i < 10 else 2
	var still := {}
	var fought := false
	for tick in int(round(24.0 / Defs.TICK)):
		_step_sim(sim)
		for u: GameState.Soldier in st.soldiers.values():
			if u.kind == "swordsman" and u.squad == 1 and u.act_seq > 0:
				fought = true
			var foe: GameState.Enemy = st.enemies.get(u.target)
			if not u.alive or u.cd > 0 or u.attack_t >= 0 or u.ring_row != 0 or foe == null or not foe.alive or not sim._sword_reaches(u, foe):
				still.erase(u.id)
				continue
			still[u.id] = float(still.get(u.id, 0.0)) + Defs.TICK
			if still[u.id] >= 3.0:
				print("  на марше: №%d не бьёт в упор 3 с, время %.2f" % [u.id, st.time])
				return false
	return fought


## Дальнего стрелка с поста не достать. Ближний пока вне удара, но до него можно дойти.
func _army_post_switch() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var leader := sim._spawn_soldier(_army_arm(st), "commander")
	_army_stock(st, 0, 0)
	st.phase = "night"
	st.wave_dirs = [0]
	_queue_lane(sim, "orc", 0, 1)
	if not _wait_south(sim, st, 40.0):
		return false
	_army_ticks(sim, 6.0)
	var band: Sim.Band = sim._bands[0]
	var post := band.post
	var far := sim.spawn_enemy("crossbowman", band.post + Vector3(0, 0, 9))
	_army_ticks(sim, 2.0)
	var near := sim.spawn_enemy("crossbowman", band.post + Vector3(2.5, 0, 0))
	if not band.arrived or not sim._clear_line(leader.pos, near.pos):
		return false
	for i in int(round(5.0 / Defs.TICK)):
		_step_sim(sim)
		if _xy(leader.pos, post) > Defs.SORTIE_POST or not leader.alive:
			return false
	print("  командир на посту: дальний жив %s, урон ближнему %.0f" % [far.alive, near.max_hp - near.hp])
	return far.alive and near.hp < near.max_hp


## Прямая стрела с заданной стороны, без выбора цели и поворота отряда.
func _guard_arrow(sim: Sim, u: GameState.Soldier, side: Vector3) -> float:
	var before := u.hp
	var arrow := sim._shot("arrow", u.pos + Vector3.UP + side * 4.0)
	arrow.foe = true
	arrow.dir = -side
	arrow.speed = 30.0
	arrow.dmg = 10.0
	_fly_shots(sim, 0.2)
	return before - u.hp


func _guardian_cover() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var guard := sim._spawn_soldier(yard, "guardian")
	var mate := sim._spawn_soldier(yard, "greatsword")
	var second := sim._spawn_soldier(yard, "guardian")
	for front: Vector3 in [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT]:
		var side := front.cross(Vector3.UP)
		guard.pos = Vector3(0, 0, 34)
		guard.yaw = atan2(-front.x, -front.z)
		second.yaw = guard.yaw
		second.pos = guard.pos + side * 2.4
		mate.pos = guard.pos - front * 2.0 + side * 1.2
		var own := _guard_arrow(sim, guard, front)
		var behind := _guard_arrow(sim, mate, front)
		var back := _guard_arrow(sim, guard, -front)
		var flank := _guard_arrow(sim, mate, side)
		print("  щит ", front, " сам/за двумя/тыл/фланг ", [own, behind, back, flank])
		if own != 5.0 or behind != own or back != 10.0 or flank != 10.0:
			return false
		mate.pos += front * 4.0
		if _guard_arrow(sim, mate, front) != 10.0:
			return false
		mate.hp = mate.max_hp
	var h := sim.add_hero(1)
	h.pos = guard.pos + Vector3.RIGHT * 2.0
	var blob := sim._shot("blob", guard.pos + Vector3.LEFT * 12.0)
	blob.foe = true
	blob.from = blob.pos
	blob.to = h.pos
	blob.dmg = 10.0
	var hp := h.hp
	sim._land_blob(blob)
	if hp - h.hp != 5.0:
		return false
	sim._damage_soldier(guard, guard.hp)
	sim._land_blob(blob)
	return hp - h.hp == 15.0


func _greatsword_arc() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.forge_sword = 1
	var u := sim._spawn_soldier(_army_arm(st), "greatsword")
	u.pos = Vector3(0, 0, 34)
	u.yaw = -PI / 2.0
	var a := _plant(sim, "orc", u.pos + Vector3.RIGHT * 2.0)
	var b := _plant(sim, "goblin", u.pos + Vector3(1.2, 0, 2))
	var c := _plant(sim, "shieldbearer", u.pos + Vector3(1.2, 0, -2))
	var rear := _plant(sim, "orc", u.pos + Vector3.LEFT)
	var high := _plant(sim, "bat", a.pos)
	high.lift = Defs.SWORD_LIFT + 1.0
	b.hp = 5.0
	u.target = a.id
	sim._begin_soldier(u)
	sim._move_soldier(u, 0.6)
	if a.hp < a.max_hp or not b.alive:
		return false
	sim._move_soldier(u, 0.1)
	sim._move_soldier(u, 0.4)
	print("  взмах, опыт/убийства ", [u.xp, u.kills])
	if u.xp != 65 or u.kills != 1 or a.max_hp - a.hp != 30.0 or b.alive or not c.shield_down:
		return false
	if rear.hp != rear.max_hp or not high.alive or u.cd <= 0.0:
		return false
	# Обе цели в одном секторе и на дистанции удара, дальнюю закрывает живая стена.
	u.pos = Vector3(13, 0, 23.45)
	u.yaw = PI
	a.pos = Vector3(14, 0, 23.95)
	rear.pos = Vector3(13, 0, 26.35)
	sim._soldier_hit(u, Defs.SOLDIERS[u.kind])
	if a.max_hp - a.hp != 60.0 or rear.hp != rear.max_hp:
		return false
	# На марше не задерживается ради удара по недоступной цели.
	u.target = rear.id
	if sim._touch_foe(u, Defs.SOLDIERS[u.kind]) == rear:
		print("  двуручник остановился у стены ради недоступной цели")
		return false
	st.struct_at(WorldMap.cell_of(13, 25)).hp = 0.0
	sim._soldier_hit(u, Defs.SOLDIERS[u.kind])
	return rear.max_hp - rear.hp == 30.0


func _longbow_aim() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bow := _bow_arm(st)
	var u := sim._spawn_soldier(bow, "longbow")
	var tower := _crew_gate(st, "ballista")
	sim._assign_post(tower)
	if tower.crew >= 0 or u.crew >= 0:
		return false
	sim._recall_post(tower)
	var archer := sim._spawn_soldier(bow, "archer")
	u.pos = Vector3(0, 0, 23)
	archer.pos = u.pos
	var near := _plant(sim, "orc", Vector3(0, 0, 30))
	for kind: String in ["skel_archer", "crossbowman", "fire_archer", "shaman", "dark_mage", "necromancer", "lich", "banner_orc"]:
		var foe := _plant(sim, kind, Vector3(0, 0, 38))
		if sim._archer_aim(u, near.pos, false) != foe or sim._archer_aim(archer, near.pos, false) != near:
			print("  приоритет цели ", kind, " нарушен")
			return false
		foe.alive = false
	var far := _plant(sim, "banner_orc", Vector3(0, 0, 57))
	if sim._archer_aim(u, near.pos, false) != near:
		return false
	var scout := sim.add_hero(1)
	scout.pos = far.pos
	if sim._archer_aim(u, near.pos, false) != far:
		return false
	sim._fire_marks[near.id] = true
	if sim._archer_aim(u, near.pos, false) != near:
		return false
	st.forge_bow = 1
	u.target = far.id
	sim._loose_archer(u, Defs.SOLDIERS[u.kind])
	_fly_shots(sim, 3.0)
	print("  длинный лук с 34 м, урон/опыт ", [far.max_hp - far.hp, u.xp])
	return far.max_hp - far.hp == 30.0 and u.xp == 30


func _guard_sortie() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var bow := _bow_arm(st)
	var lead := sim._spawn_soldier(yard, "commander")
	var blade := sim._spawn_soldier(yard, "greatsword")
	var guard := sim._spawn_soldier(yard, "guardian")
	var archer := sim._spawn_soldier(bow, "archer")
	var longbow := sim._spawn_soldier(bow, "longbow")
	_army_stock(st, 0, 0)
	st.phase = "night"
	st.wave_dirs = [0]
	_queue_lane(sim, "orc", 0, 1)
	for x in [-8, 8]:
		_struct_near(st, "wall", Vector3(x, 0, Defs.WALL)).tier = 2
	_army_ticks(sim, 20.0)
	print("  строй с юга, щит/командир/двуручник ", [guard.pos, lead.pos, blade.pos])
	if guard.pos.z <= lead.pos.z or guard.pos.z <= blade.pos.z or -cos(guard.yaw) < 0.9:
		return false
	if not _wall2_on(st, archer) or not _wall2_on(st, longbow) or _xy(archer.pos, longbow.pos) < 1:
		return false
	for u in [guard, blade, longbow]:
		if not HeroTechniques.aura_ally(u, u.pos):
			return false
	sim._damage_soldier(archer, archer.hp)
	var foe := _plant(sim, "skel_archer", guard.pos + Vector3.BACK * 14.0)
	var band: Sim.Band = sim._bands[0]
	for u in [guard, blade]:
		sim._request_fire(u, foe.id)
		if band.shooter != foe.id or band.reply_by <= st.time:
			return false
		band.shooter = -1
	_army_ticks(sim, 5.0)
	if longbow.xp <= 0 or guard.hp >= guard.max_hp or not band.arrived:
		return false
	var at := lead.pos + Vector3.BACK * 4.0
	var orc := _plant(sim, "orc", at)
	for i in int(5.0 / Defs.TICK):
		_pin_foe(st, orc, at)
		_step_sim(sim)
	print("  опыт щитника, двуручника и стрелка ", [guard.xp, blade.xp, longbow.xp])
	var copy := GameState.new(WorldMap.new(7))
	copy._unpack_soldiers(st._pack_soldiers())
	for u in [guard, blade, longbow]:
		var other: GameState.Soldier = copy.soldiers.get(u.id)
		if u.xp <= 0 or other == null or other.kind != u.kind or other.xp != u.xp:
			return false
	return true


func _longbow_split() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	yard.tier = 2
	sim._spawn_soldier(yard, "commander")
	sim._spawn_soldier(yard, "commander").squad = 1
	var bow := _bow_arm(st)
	var a := sim._spawn_soldier(bow, "longbow")
	var b := sim._spawn_soldier(bow, "longbow")
	sim._prepare_bands()
	if a.squad == b.squad:
		return false
	# После потери остаётся стрелок с местом 0 во втором отряде.
	a.squad = 1
	sim._damage_soldier(b, b.hp)
	var fresh := sim._spawn_soldier(bow, "longbow")
	if fresh.slot_i == a.slot_i or fresh.slot == a.slot:
		return false
	sim._damage_soldier(a, a.hp)
	var archer := sim._spawn_soldier(bow, "archer")
	sim._prepare_bands()
	print("  отряды лучника и длинного лука ", [archer.squad, fresh.squad])
	return fresh.squad != archer.squad


func _response_front() -> bool:
	return _response_cover("skel_archer", Vector3(0, 0, 16), 0)


func _response_flank() -> bool:
	return _response_cover("crossbowman", Vector3(-17, 0, 5.5), 1)


func _response_busy() -> bool:
	return _response_cover("crossbowman", Vector3(-13.5, 0, 5.5), 1, true)


func _response_bow() -> bool:
	return _response_fire("archer")


func _response_musket() -> bool:
	return _response_fire("musketeer")


func _response_loss() -> bool:
	return _response_fire("archer", true)


func _response_leader() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var team := _response_team(sim, st, "")
	if team.is_empty():
		return false
	team[0].hp = 1.0
	sim.spawn_enemy("skel_archer", team[0].pos + Vector3(0, 0, 16))
	_army_ticks(sim, 6.0)
	var home := st.inside_walls(team[1].pos) and st.inside_walls(team[2].pos)
	print("  смертельная стрела: командир пал %s, мечники дома %s" % [not team[0].alive, home])
	return not team[0].alive and home


func _response_melee() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var team := _response_team(sim, st, "archer")
	if team.is_empty():
		return false
	var post := team[0].pos
	var e := sim.spawn_enemy("skel_archer", post + Vector3(0, 0, 16))
	_army_ticks(sim, 4.0)
	# Пока истекает ожидание, мечники должны продолжать бой за пределами досягаемости с поста.
	var at := post + Vector3(7, 0, 6)
	var orc := sim.spawn_enemy("orc", at)
	var fought := false
	for i in int(round(5.0 / Defs.TICK)):
		_pin_foe(st, orc, at)
		_step_sim(sim)
		if i > int(3.0 / Defs.TICK) and orc.hp < orc.max_hp and team[1].target == orc.id and sim._bands[0].mode == "out":
			fought = true
	sim._damage_enemy(orc, orc.hp, "arrow")
	# Стрелок идёт следом. Не разворачиваем строй на полпути к воротам.
	for i in int(round(6.0 / Defs.TICK)):
		_step_sim(sim)
		if _response_inside(st, team):
			print("  бой после истечения запроса %s, все за стеной через %.2f с" % [fought, (i + 1) * Defs.TICK])
			return fought and e.hp == e.max_hp and team[0].hp < team[0].max_hp
	print("  бой %s, отряд не завершил отход" % fought)
	return false


func _response_inside(st: GameState, team: Array[GameState.Soldier]) -> bool:
	for i in 3:
		if not team[i].alive or not st.inside_walls(team[i].pos):
			return false
	return true


## Отложенная волна держит южное направление и после гибели единственного стрелка.
func _response_team(sim: Sim, st: GameState, support: String) -> Array[GameState.Soldier]:
	var yard := _army_arm(st)
	_army_stock(st, 0, 0)
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = [0]
	var team: Array[GameState.Soldier] = [sim._spawn_soldier(yard, "commander")]
	for i in 2:
		team.append(sim._spawn_soldier(yard, "swordsman"))
	if support != "":
		var home := _bow_arm(st) if support == "archer" else _musket_arm(st)
		team.append(sim._spawn_soldier(home, support))
	_queue_lane(sim, "orc", 0, 1)
	if not _wait_south(sim, st, 40.0):
		return []
	_army_ticks(sim, 6.0)
	return team


func _response_cover(kind: String, offset: Vector3, victim: int, busy: bool = false) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var team := _response_team(sim, st, "archer" if busy else "")
	if team.is_empty():
		return false
	if busy:
		team[3].cd = 60.0
	var post := team[0].pos
	var e := sim.spawn_enemy(kind, post + offset)
	var at := e.pos
	var hit := -1.0
	var home := -1.0
	var safe := true
	var held := true
	var start := st.time
	for i in int(round(15.0 / Defs.TICK)):
		_step_sim(sim)
		if team[victim].hp < team[victim].max_hp and hit < 0:
			hit = st.time - start
		if hit < 0 and _xy(team[0].pos, post) > 0.1:
			held = false
		# После попадания удерживаем угрозу именно на исходной дистанции.
		if hit >= 0:
			_pin_foe(st, e, at)
		var inside := _response_inside(st, team)
		for j in 3:
			if team[j].target == e.id:
				safe = false
		if inside and home < 0:
			home = st.time - start
		if home >= 0 and not inside:
			safe = false
	sim._damage_enemy(e, e.hp, "arrow")
	_army_ticks(sim, 18.0)
	var back: bool = _xy(team[0].pos, post) < 1.0 and sim._bands[0].arrived
	print("  %s занят=%s: попадание %.2f с, все внутри %.2f с, без погони %s, вернулись %s" % [kind, busy, hit, home, safe, back])
	return held and hit > 0 and home > hit and home < 12.0 and safe and back


func _response_fire(kind: String, loss: bool = false) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var team := _response_team(sim, st, kind)
	if team.is_empty():
		return false
	var post := team[0].pos
	var gun := team[3]
	var e := sim.spawn_enemy("crossbowman", post + Vector3(-15.0, 0, 5.5))
	var at := post + Vector3(11.8, 0, 4.8)
	var bait := sim.spawn_enemy("orc", at)
	var hit := -1.0
	var answer := -1.0
	var aimed := false
	var held := true
	var start := st.time
	var hp := 0.0
	for i in int(round((15.0 if loss else 7.0) / Defs.TICK)):
		_pin_foe(st, bait, at)
		_step_sim(sim)
		if not gun.alive:
			if _response_inside(st, team):
				print("  потеря лучника: ответ %.2f с, мечник %.0f → %.0f, за стеной %.2f с" % [answer, hp, team[1].hp, st.time - start])
				return loss and aimed and held and hit > 0 and answer > hit and e.alive and team[1].hp < hp
			continue
		if team[1].hp < team[1].max_hp and hit < 0:
			hit = st.time - start
		if gun.target == e.id and gun.attack_t >= 0.0 and hit >= 0:
			aimed = true
		for j in 3:
			if team[j].target == e.id or _xy(team[j].pos, post) > 4.0:
				held = false
		if e.hp < e.max_hp and answer < 0:
			answer = st.time - start
			if loss:
				hp = team[1].hp
				sim._damage_soldier(gun, gun.hp)
	print("  %s: попадание %.2f с, прицел %s, ответ %.2f с, пост %s, до стрелка %.1f, до орка %.1f" % [kind, hit, aimed, answer, held, _xy(gun.pos, e.pos), _xy(gun.pos, at)])
	return not loss and hit > 0 and aimed and answer > hit and held and _xy(gun.pos, at) < _xy(gun.pos, e.pos)


## Вылазка на месте. Орк в агро командира, но дальше удара и дальше поводка поста.
## Гоблин уже в ударе. Оба держат орка и должны бить гоблина, а не стоять.
func _army_sword_near() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null:
		print("  в ударе: нет казармы")
		return false
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	st.phase = "night"
	st.night_time = 1.0
	st.phase_left = 100000.0
	st.wave_dirs = [0]
	var leader := sim._spawn_soldier(yard, "commander")
	var man := sim._spawn_soldier(yard, "swordsman")
	leader.hp = 5000.0
	leader.max_hp = 5000.0
	man.hp = 5000.0
	man.max_hp = 5000.0
	_queue_lane(sim, "orc", 0, 1)
	var met := false
	var prev := leader.pos
	var still := 0.0
	var steps := int(round(40.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		if not leader.alive:
			break
		var moved := _xy(leader.pos, prev)
		prev = leader.pos
		if _south_meet(leader.pos) and not st.inside_walls(leader.pos) and moved < 0.08:
			still += Defs.TICK
		else:
			still = 0.0
		if still >= 0.5:
			met = true
			break
	if not met:
		print("  в ударе: не дошёл (%.1f, %.1f)" % [leader.pos.x, leader.pos.z])
		return false
	var away := leader.pos - st.sanctuary.pos
	away.y = 0.0
	if away.length() < 0.5:
		away = Vector3(0.0, 0.0, 1.0)
	away = away.normalized()
	var ring0 := sim._ring_at(leader.pos)
	var dist := 11.0
	var edge := Defs.SORTIE_MEET + 4.0 + 0.5
	if ring0 + dist <= edge:
		dist = edge - ring0 + 0.3
	if dist < 7.0 or dist >= Defs.SORTIE_AGGRO - 0.2:
		print("  в ударе: орка некуда ставить, кольцо %.1f, дистанция %.1f" % [ring0, dist])
		return false
	var orc := _plant(sim, "orc", leader.pos + away * dist)
	orc.max_hp = 100000.0
	orc.hp = orc.max_hp
	orc.lane = 0
	var orc_at := orc.pos
	var locked := false
	var oreach := float(Defs.SOLDIERS["commander"]["reach"]) + float(Defs.ENEMIES["orc"]["r"])
	prev = leader.pos
	still = 0.0
	var gap := 0.0
	steps = int(round(8.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, orc_at)
		_step_sim(sim)
		gap = _xy(leader.pos, orc.pos)
		var stepped := _xy(leader.pos, prev)
		prev = leader.pos
		if leader.target == orc.id and gap > oreach + 0.35 and stepped < 0.08:
			still += Defs.TICK
		else:
			still = 0.0
		if still >= 0.4:
			locked = true
			break
	var band: Sim.Band = sim._bands.get(leader.squad) as Sim.Band
	var mode := ""
	var arrived := false
	var intr := -1
	if band != null:
		mode = band.mode
		arrived = band.arrived
		intr = band.intruder
	if not locked or band == null or mode != "out" or not arrived or intr >= 0 or man.target != orc.id:
		print("  в ударе: не взял дальнего, режим %s прибыл %s прорыв %d, до орка %.1f, командир %d, мечник %d" % [mode, arrived, intr, gap, leader.target, man.target])
		return false
	away = orc.pos - leader.pos
	away.y = 0.0
	away = away.normalized()
	var gpos := Vector3.ZERO
	var spos := Vector3.ZERO
	var placed := false
	for k in 8:
		var ang := float(k) * TAU / 8.0
		var sdir := Vector3(cos(ang), 0.0, sin(ang))
		if sdir.dot(away) > 0.45:
			continue
		var gp := leader.pos + sdir * 0.85
		var sp := leader.pos - sdir * 0.7
		if not st.hero_fits(sp.x, sp.z):
			continue
		gpos = gp
		spos = sp
		placed = true
		break
	if not placed:
		print("  в ударе: рядом нет места")
		return false
	var gob := _plant(sim, "goblin", gpos)
	gob.max_hp = 100000.0
	gob.hp = gob.max_hp
	gob.lane = 0
	var gob_at := gob.pos
	spos.y = st.ground(spos.x, spos.z)
	man.pos = spos
	man.target = orc.id
	man.ring_foe = -1
	man.attack_t = -1.0
	man.hit_done = false
	man.cd = 0.0
	man.moving = false
	leader.ring_foe = -1
	leader.attack_t = -1.0
	leader.hit_done = false
	leader.cd = 0.0
	leader.moving = false
	var creach := float(Defs.SOLDIERS["commander"]["reach"]) + float(Defs.ENEMIES["goblin"]["r"])
	var sreach := float(Defs.SOLDIERS["swordsman"]["reach"]) + float(Defs.ENEMIES["goblin"]["r"])
	var soreach := float(Defs.SOLDIERS["swordsman"]["reach"]) + float(Defs.ENEMIES["orc"]["r"])
	var cg := _xy(leader.pos, gob_at)
	var sg := _xy(man.pos, gob_at)
	var so := _xy(man.pos, orc_at)
	if cg > creach or sg > sreach or so <= soreach + 0.2 or gap <= oreach + 0.35:
		print("  в ударе: расстановка командир–гоблин %.2f, мечник–гоблин %.2f, мечник–орк %.2f, командир–орк %.2f" % [cg, sg, so, gap])
		return false
	var cseq := leader.act_seq
	var mseq := man.act_seq
	var hp0 := gob.hp
	steps = int(round(3.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, orc_at)
		_hold_enemy(st, gob, gob_at)
		_step_sim(sim)
	var hurt := hp0 - gob.hp
	var cstay := _xy(leader.pos, gob_at)
	var mstay := _xy(man.pos, gob_at)
	print("  в ударе: орк %.1f м, гоблин −%.0f, командир взмах %d→%d (%.2f м), мечник %d→%d (%.2f м)" % [gap, hurt, cseq, leader.act_seq, cstay, mseq, man.act_seq, mstay])
	return hurt > 8.0 and leader.act_seq > cseq and man.act_seq > mseq and cstay <= creach + 0.45 and mstay <= sreach + 0.45


## Пока на выбранной стороне есть живые враги, отряд не стоит дольше 25 с без шага и без удара.
func _army_busy() -> bool:
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	for i in 4:
		_plant(sim, "goblin", Vector3(-1.5 + float(i), 0.0, 38.0))
	var idle := 0.0
	var worst := 0.0
	var prev_pos := {}
	var prev_act := {}
	var seen := false
	var steps := int(round(35.0 / Defs.TICK))
	for _i in steps:
		var foes := 0
		for e in st.enemies.values():
			var foe: GameState.Enemy = e
			if foe.alive and foe.camp < 0:
				foes += 1
		if foes == 0:
			break
		seen = true
		_step_sim(sim)
		var active := false
		for u in _army_living(st):
			var id := int(u.id)
			var p: Vector3 = u.pos
			if prev_pos.has(id):
				var was: Vector3 = prev_pos[id]
				if _xy(p, was) > 0.05 or int(u.act_seq) != int(prev_act[id]):
					active = true
			prev_pos[id] = p
			prev_act[id] = int(u.act_seq)
		if active:
			idle = 0.0
		else:
			idle += Defs.TICK
			worst = maxf(worst, idle)
	print("  не стоят: простой %.1f с" % worst)
	return seen and worst <= 25.0


## Ночь с отрядом: самый долгий тик. Сюда же попадает путь и бой из проверок выше.
func _army_slow() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.fill_barracks()
	for s in st.structs:
		if s.kind != "barracks_sword":
			continue
		s.tier = 2
		for _i in 8:
			var kind := st.recruit_kind(s)
			if kind == "":
				break
			sim._spawn_soldier(s, kind)
	sim.add_hero(1)
	st.phase_left = 0.05
	# Холодный старт проверок выше сюда не входит: меряем ночь с отрядом.
	_tick_worst_us = 0
	_worst_fields_us = 0
	sim._us_path = 0
	sim._path_overlap = 0
	_run_sim(sim, 30.0)
	var ms := float(_tick_worst_us) / 1000.0
	var fields := float(_worst_fields_us) / 1000.0
	var path := float(sim._us_path) / 1000.0
	print("  долгий тик с отрядом: %.2f мс, из них поле врагов %.2f, путь своих %.2f" % [ms, fields, path])
	return path > 0.0 and path < 20.0 and sim._path_overlap == 0 and ms <= 12.0


# ---------- войско: казарма лучников ----------

func _bow_ready() -> bool:
	return Defs.STRUCT.has("barracks_bow") and Defs.SOLDIERS.has("archer")


func _bow_arm(st: GameState) -> GameState.Struct:
	var s := _of_kind(st, "barracks_bow")
	if s == null:
		return null
	s.built = true
	s.blocks = true
	s.hp = s.max_hp
	st.phase_left = 100000.0
	return s


func _bow_archers(st: GameState) -> Array:
	return _living_kind(st, "archer")


## Шестеро на площадке. Казармы мечников при этом нет: командир появиться не должен.
func _bow_fill(sim: Sim, st: GameState) -> bool:
	if not _bow_ready():
		return false
	var yard := _bow_arm(st)
	if yard == null:
		return false
	var cap := int(Defs.STRUCT.get("barracks_bow", {}).get("cap", 0))
	for _i in cap:
		sim._spawn_soldier(yard, "archer")
	return _bow_archers(st).size() == cap


## Враг стоит на месте: замах не кончается, удара и шага нет.
func _hold_enemy(st: GameState, e: GameState.Enemy, at: Vector3) -> void:
	e.alive = true
	e.attack_t = 0.0
	e.hit_done = true
	e.pos = Vector3(at.x, st.ground(at.x, at.z), at.z)


func _on_cells(s: GameState.Struct, cell: int) -> bool:
	if s == null:
		return false
	for c in s.cells:
		if int(c) == cell:
			return true
	return false


func _south_gate(st: GameState) -> GameState.Struct:
	for s: GameState.Struct in st.structs:
		if s.kind == "gate" and s.pos.z > 0.0:
			return s
	return null


## Казарма построена, склад полон: шестеро лучников, командира нет, списано по цене.
func _bow_produce() -> bool:
	if not _bow_ready():
		print("  лучники: всего 0, командиров 0, дерево −0, камень −0, путь 0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _bow_arm(st)
	var info: Dictionary = Defs.STRUCT.get("barracks_bow", {})
	var every := float(info.get("every", 0.0))
	var cap := int(info.get("cap", 0))
	var cost: Dictionary = Defs.SOLDIERS.get("archer", {}).get("cost", {})
	if yard == null:
		print("  лучники: всего 0, командиров 0, дерево −0, камень −0, путь 0")
		return false
	_army_stock(st, 200, 200)
	var food0 := int(st.stock["food"])
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	_army_ticks(sim, every * float(cap) + 0.4)
	var list := _army_living(st)
	_army_ticks(sim, every + 0.3)
	var later := _army_living(st)
	var archers := _army_kinds(later, "archer")
	var commanders := _army_kinds(later, "commander")
	var wood := wood0 - int(st.stock["wood"])
	var stone := stone0 - int(st.stock["stone"])
	if _food_spent(st, food0) != int(cost["food"]) * cap:
		return false
	sim._dirty = true
	sim._rebuild_fields()
	var worst := 0
	for i in Defs.SPAWNS.size():
		var at: Vector3 = Defs.SPAWNS[i]
		worst = maxi(worst, sim._field[WorldMap.cell_of(at.x, at.z)])
	print("  лучники: всего %d, командиров %d, дерево −%d, камень −%d, путь %d" % [later.size(), commanders, wood, stone, worst])
	var want_wood := int(cost["wood"]) * cap
	var want_stone := int(cost["stone"]) * cap
	return list.size() == cap and later.size() == cap and archers == cap and commanders == 0 and wood == want_wood and stone == want_stone and worst < Sim.INF


## Отряд выступил на юг: лучники внутри у южной стены, не кучей и ни разу снаружи.
func _bow_wall() -> bool:
	if not _bow_ready():
		print("  у стены: на месте 0 из 0, от стены 0.0, между 0.0, снаружи 0")
		return false
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	if not _bow_fill(sim, st):
		print("  у стены: на месте 0 из 0, от стены 0.0, между 0.0, снаружи 0")
		return false
	_queue_lane(sim, "goblin", 0, 1)
	var outside := 0
	var steps := int(round(30.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		for u in _bow_archers(st):
			var p: Vector3 = u.pos
			if not st.inside_walls(p):
				outside += 1
	var archers: Array = _bow_archers(st)
	var placed := 0
	var far := 0.0
	var gap := 99.0
	for i in archers.size():
		var a: GameState.Soldier = archers[i]
		var dz: float = Defs.WALL - a.pos.z
		if st.inside_walls(a.pos) and dz <= 8.0 and dz > 0.5:
			placed += 1
		far = maxf(far, dz)
		for j in range(i + 1, archers.size()):
			var b: GameState.Soldier = archers[j]
			gap = minf(gap, _xy(a.pos, b.pos))
	if archers.size() < 2:
		gap = 0.0
	print("  у стены: на месте %d из %d, от стены %.1f, между %.1f, снаружи %d" % [placed, archers.size(), far, gap, outside])
	return archers.size() == 6 and placed == 6 and gap >= 1.5 and outside == 0


## Враг за целой стеной в пределах дальности получает урон, стена — нет.
func _bow_arc() -> bool:
	if not _bow_ready():
		print("  навесом: урон 0, стена 0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  навесом: урон 0, стена 0")
		return false
	var yard := _of_kind(st, "barracks_bow")
	var muster := st.muster_point(yard)
	var wall := _struct_near(st, "wall", Vector3(Defs.WALL, 0.0, muster.z))
	var hp0 := wall.hp
	var at := Vector3(Defs.WALL + 6.0, 0.0, wall.pos.z)
	var orc := _plant(sim, "orc", at)
	var before := orc.hp
	var steps := int(round(8.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, at)
		_step_sim(sim)
	var hurt := before - orc.hp
	var lost := hp0 - wall.hp
	print("  навесом: урон %.0f, стена %.0f" % [hurt, lost])
	return hurt > 0.0 and lost <= 0.05


## Упреждение не самонаведение. Враг шёл, стрела уже в полёте — его перенесли
## поперёк хода на 18 м. Стрела ложится в прежнюю точку и мажет.
func _bow_miss() -> bool:
	if not _bow_ready():
		print("  промах: урон 0, ушёл 0.0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  промах: урон 0, ушёл 0.0")
		return false
	var yard := _of_kind(st, "barracks_bow")
	var muster := st.muster_point(yard)
	var wall := _struct_near(st, "wall", Vector3(Defs.WALL, 0.0, muster.z))
	var at := Vector3(Defs.WALL + 6.0, 0.0, wall.pos.z)
	var orc := _plant(sim, "orc", at)
	orc.max_hp = 100000.0
	orc.hp = orc.max_hp
	var h := sim.add_hero(1)
	var sign: Array = [1.0]
	var before := orc.hp
	var flown := false
	var away := 0.0
	var hold := at
	var steps := int(round(8.0 / Defs.TICK))
	for _i in steps:
		if flown:
			_hold_enemy(st, orc, hold)
		else:
			_lead_pull(st, h, orc, true, 5.5, at.z - 8.0, at.z + 8.0, sign)
		_step_sim(sim)
		if flown:
			continue
		for s in st.shots.values():
			var shot: GameState.Shot = s
			if shot.kind != "arrow" or shot.arc <= 0.0 or shot.foe:
				continue
			flown = true
			# Поперёк хода: приманка тянет вдоль стены, сдвиг — от замка.
			hold = orc.pos + Vector3(18.0, 0.0, 0.0)
			away = _xy(hold, shot.to)
			for u in _bow_archers(st):
				u.cd = 100.0
				u.attack_t = -1.0
				u.target = -1
			break
	if flown:
		var left := int(round(3.0 / Defs.TICK))
		for _j in left:
			_hold_enemy(st, orc, hold)
			for u in _bow_archers(st):
				u.cd = 100.0
				u.attack_t = -1.0
			_step_sim(sim)
		for s in st.shots.values():
			var shot: GameState.Shot = s
			if shot.kind == "arrow" and shot.arc > 0.0 and not shot.foe:
				away = _xy(orc.pos, shot.to)
	var hurt := before - orc.hp
	print("  промах: урон %.0f, ушёл %.1f" % [hurt, away])
	return flown and hurt <= 0.05 and away > 1.2


## Свой мечник вплотную к цели: стрела его не задевает.
func _bow_friend() -> bool:
	if not _bow_ready():
		print("  свои: мечник 0.0, враг 0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  свои: мечник 0.0, враг 0")
		return false
	var yard := _of_kind(st, "barracks_bow")
	var muster := st.muster_point(yard)
	var wall := _struct_near(st, "wall", Vector3(Defs.WALL, 0.0, muster.z))
	var at := Vector3(Defs.WALL + 6.0, 0.0, wall.pos.z)
	var orc := _plant(sim, "orc", at)
	var sword := _of_kind(st, "barracks_sword")
	var man := sim._spawn_soldier(sword, "swordsman")
	man.pos = Vector3(at.x + 0.45, st.ground(at.x + 0.45, at.z), at.z)
	var full := man.hp
	var before := orc.hp
	var steps := int(round(8.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, at)
		man.pos = Vector3(at.x + 0.45, st.ground(at.x + 0.45, at.z), at.z)
		_step_sim(sim)
	print("  свои: мечник %.1f, враг %.0f" % [man.hp, before - orc.hp])
	return absf(man.hp - full) <= 0.05 and orc.hp < before


## Мечников нет: лучники остаются у площадки и достают врага в пределах дальности.
func _bow_pad() -> bool:
	if not _bow_ready():
		print("  без отряда: от площадки 0.0, урон 0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  без отряда: от площадки 0.0, урон 0")
		return false
	var yard := _of_kind(st, "barracks_bow")
	var muster := st.muster_point(yard)
	var at := Vector3(muster.x, 0.0, muster.z + 16.0)
	var orc := _plant(sim, "orc", at)
	var before := orc.hp
	var far := 0.0
	var steps := int(round(8.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, at)
		_step_sim(sim)
		for u in _bow_archers(st):
			far = maxf(far, _xy(u.pos, muster))
	print("  без отряда: от площадки %.1f, урон %.0f" % [far, before - orc.hp])
	return far <= 6.0 and orc.hp < before


## Враг в 3 м: лучник отходит к площадке и вблизи не бьёт.
func _bow_kite() -> bool:
	if not _bow_ready():
		print("  отход: было 0.0, стало 0.0, вблизи 0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  отход: было 0.0, стало 0.0, вблизи 0")
		return false
	var man: GameState.Soldier = _bow_archers(st)[0]
	for u in _bow_archers(st):
		if u == man:
			continue
		u.alive = false
		u.cd = 100.0
	var slot := man.slot
	var away := Vector3(slot.x, 0.0, slot.z + 8.0)
	man.pos = Vector3(away.x, st.ground(away.x, away.z), away.z)
	var foe_at := Vector3(away.x, 0.0, away.z + 3.0)
	var orc := _plant(sim, "orc", foe_at)
	var before := orc.hp
	var was := _xy(man.pos, orc.pos)
	var now := was
	var close := 0.0
	var prev := before
	var steps := int(round(3.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, foe_at)
		_step_sim(sim)
		now = _xy(man.pos, orc.pos)
		if now < 4.0 and orc.hp < prev:
			close += prev - orc.hp
		prev = orc.hp
		if now >= was + 0.9:
			break
	print("  отход: было %.1f, стало %.1f, вблизи %.0f" % [was, now, close])
	return now >= was + 0.8 and close <= 0.05


## Северные ворота куплены, враг только с севера: выход через них, не через южные.
func _bow_north() -> bool:
	var pack := _sortie_world([3])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	sim.open_gate_cuts()
	_queue_lane(sim, "orc", 3, 2)
	var north := _north_segment(st)
	var south := _south_gate(st)
	var north_n := 0
	var south_n := 0
	var where := Vector3.ZERO
	var steps := int(round(40.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		var leader := _army_leader(st)
		if leader == null:
			continue
		where = leader.pos
		var cell := WorldMap.cell_of(leader.pos.x, leader.pos.z)
		if _on_cells(north, cell):
			north_n += 1
		if _on_cells(south, cell):
			south_n += 1
		if north_n > 0 and where.z < -(Defs.WALL + 1.5):
			break
	print("  северные ворота: север %d, юг %d, командир (%.1f, %.1f)" % [north_n, south_n, where.x, where.z])
	return north_n > 0 and south_n == 0


## Вид лучника переживает снимок подвижных.
func _bow_snap() -> bool:
	if not _bow_ready():
		print("  снимок лучника: вид нет, место 99.00")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  снимок лучника: вид нет, место 99.00")
		return false
	var man: GameState.Soldier = _bow_archers(st)[0]
	for u in _bow_archers(st):
		if u != man:
			u.alive = false
	man.hp = 41.0
	man.pos = Vector3(16.25, st.ground(16.25, 6.5), 6.5)
	var fresh := GameState.new(WorldMap.new(7))
	for packet in st.pack_dynamic():
		fresh.unpack_dynamic(packet, 1)
	var back := _bow_archers(fresh)
	var got := "нет"
	var place := 99.0
	if back.size() == 1:
		var u: GameState.Soldier = back[0]
		got = u.kind
		place = _xy(u.pos, man.pos)
	print("  снимок лучника: вид %s, место %.2f" % [got, place])
	return back.size() == 1 and got == "archer" and place <= 0.02


# ---------- расчёт орудия ----------

func _crew_gate(st: GameState, weapon: String) -> GameState.Struct:
	for s: GameState.Struct in st.structs:
		if s.kind == "gatetower" and s.weapon == weapon:
			return s
	return null


## Пост в событии строения: пока поля нет, события короче и порядок равен нулю.
func _crew_ord(st: GameState, s: GameState.Struct) -> int:
	if s == null:
		return 0
	var ev: Array = st.struct_event(s)
	if ev.size() <= 13:
		return 0
	return int(ev[13])


func _crew_opt(st: GameState, h: GameState.Hero) -> Dictionary:
	return st.options_for(h).get("crew", {})


func _beyond_outer(p: Vector3) -> bool:
	return absf(p.x) > Defs.WALL + 1.2 or absf(p.z) > Defs.WALL + 1.2


func _aloft(u: GameState.Soldier, tower: GameState.Struct) -> bool:
	if u == null or tower == null or not u.alive:
		return false
	return u.pos.y > tower.top - 1.0 and _xy(u.pos, tower.pos) < 2.4


func _rank_south(st: GameState, u: GameState.Soldier) -> bool:
	var dz := Defs.WALL - u.pos.z
	return st.inside_walls(u.pos) and dz <= 8.0 and dz > 0.5


func _crew_hero_at(st: GameState, h: GameState.Hero, tower: GameState.Struct) -> void:
	var p := Vector3(tower.pos.x, 0.0, tower.pos.z - 4.2)
	h.mount = -1
	h.alive = true
	h.pos = Vector3(p.x, st.ground(p.x, p.z), p.z)


func _tick_count_fire(sim: Sim, tower_id: int) -> int:
	sim.tick(Defs.TICK)
	var n := 0
	for ev in sim.events:
		var row: Array = ev
		if row.size() > 1 and String(row[0]) == "fire" and int(row[1]) == tower_id:
			n += 1
	sim.events.clear()
	return n


## Герой у названного орудия назначает расчёт. Без поста сразу пустой лучник — ждать некого.
func _crew_man(sim: Sim, st: GameState, weapon: String, night: bool) -> Dictionary:
	var h := sim.add_hero(1)
	if not _bow_fill(sim, st):
		return {}
	var tower := _crew_gate(st, weapon)
	if tower == null:
		return {}
	_crew_hero_at(st, h, tower)
	if night:
		st.phase = "night"
		st.night_time = 1.0
	sim.command(1, ["crew"])
	if _crew_ord(st, tower) <= 0:
		return {"h": h, "tower": tower, "man": null}
	var steps := int(round(18.0 / Defs.TICK))
	for _i in steps:
		if night:
			st.phase = "night"
			st.night_time = 1.0
		_step_sim(sim)
		for u in _bow_archers(st):
			var a: GameState.Soldier = u
			if _aloft(a, tower):
				return {"h": h, "tower": tower, "man": a}
	return {"h": h, "tower": tower, "man": null}


func _tower_choice() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var other := sim.add_hero(2)
	var towers: Array[GameState.Struct] = []
	for s in st.structs:
		if s.kind == "tower" and s.slot and s.weapon == "":
			towers.append(s)
	var tower := towers[0]
	var next := towers[1]
	st.stock = {"wood": 100, "stone": 100, "iron": 100, "crystal": 0}
	var before := st.stock.duplicate()
	h.pos = tower.pos
	sim.command(1, ["weapon", "ballista", tower.id])
	var ok := _pass("без мастерской", tower.weapon == "" and st.stock == before)
	h.pos = _of_kind(st, "workshop").pos
	sim.command(1, ["use"])
	before = st.stock.duplicate()
	h.pos = next.pos
	sim.command(1, ["weapon", "ballista", tower.id])
	ok = _pass("отошёл к другой башне", next.weapon == "" and st.stock == before) and ok
	h.pos = tower.pos
	other.pos = h.pos
	other.alive = false
	ok = _pass("подъём важнее выбора", not st.options_for(h).has("weapons")) and ok
	other.alive = true
	st.stock["iron"] = 0
	sim.command(1, ["weapon", "ballista", tower.id])
	ok = _pass("нет железа", tower.weapon == "") and ok
	st.stock["iron"] = before["iron"]
	sim.command(1, ["weapon", "ballista", tower.id])
	sim.command(2, ["weapon", "catapult", tower.id])
	for res: String in Defs.WEAPONS["ballista"]["cost"]:
		before[res] -= Defs.WEAPONS["ballista"]["cost"][res]
	return _pass("одна установка и одна оплата", tower.weapon == "ballista" and st.stock == before) and ok


func _crew_assign() -> bool:
	if not _bow_ready():
		print("  расчёт: на башне 0, у стены 0, снаружи 0, подсказки 0")
		return false
	var bare := GameState.new(WorldMap.new(7))
	var bare_sim := Sim.new(bare, 7)
	var bare_h := bare_sim.add_hero(1)
	var bare_t := _crew_gate(bare, "ballista")
	_crew_hero_at(bare, bare_h, bare_t)
	var bare_opt := _crew_opt(bare, bare_h)
	var need_ok := String(bare_opt.get("text", "")) == "Для расчёта нужна казарма лучников" and String(bare_opt.get("key", "x")) == ""
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	var h := sim.add_hero(1)
	var tower := _crew_gate(st, "ballista")
	if tower == null or not _bow_fill(sim, st):
		print("  расчёт: на башне 0, у стены 0, снаружи 0, подсказки 0")
		return false
	_crew_hero_at(st, h, tower)
	var put := _crew_opt(st, h)
	var put_ok := String(put.get("text", "")) == "Поставить расчёт: лучник из казармы" and String(put.get("key", "")) == "C"
	sim.command(1, ["crew"])
	if _crew_ord(st, tower) <= 0:
		var hint0 := (1 if need_ok else 0) + (1 if put_ok else 0)
		print("  расчёт: на башне 0, у стены 0, снаружи 0, подсказки %d" % hint0)
		return false
	_queue_lane(sim, "goblin", 0, 1)
	var outside := 0
	var steps := int(round(34.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		for u in _bow_archers(st):
			var a: GameState.Soldier = u
			if _beyond_outer(a.pos):
				outside += 1
	var on_top := 0
	var at_wall := 0
	for u in _bow_archers(st):
		var a: GameState.Soldier = u
		if _aloft(a, tower):
			on_top += 1
		elif _rank_south(st, a):
			at_wall += 1
	var back := _crew_opt(st, h)
	var back_ok := String(back.get("text", "")) == "Отозвать расчёт" and String(back.get("key", "")) == "C"
	var hint := (1 if need_ok else 0) + (1 if put_ok else 0) + (1 if back_ok else 0)
	print("  расчёт: на башне %d, у стены %d, снаружи %d, подсказки %d" % [on_top, at_wall, outside, hint])
	return on_top == 1 and at_wall == 5 and outside == 0 and hint == 3 and _bow_archers(st).size() == 6


func _crew_recall() -> bool:
	if not _bow_ready():
		print("  отзыв: было 0, на башне 0, у стены 0, пост 0, снаружи 0")
		return false
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	var h := sim.add_hero(1)
	var tower := _crew_gate(st, "ballista")
	if tower == null or not _bow_fill(sim, st):
		print("  отзыв: было 0, на башне 0, у стены 0, пост 0, снаружи 0")
		return false
	_crew_hero_at(st, h, tower)
	sim.command(1, ["crew"])
	if _crew_ord(st, tower) <= 0:
		print("  отзыв: было 0, на башне 0, у стены 0, пост 0, снаружи 0")
		return false
	_queue_lane(sim, "goblin", 0, 1)
	var was := 0
	var outside := 0
	for _i in int(round(34.0 / Defs.TICK)):
		_step_sim(sim)
		for u in _bow_archers(st):
			var a: GameState.Soldier = u
			if _beyond_outer(a.pos):
				outside += 1
			if _aloft(a, tower):
				was = 1
	sim.command(1, ["crew"])
	var on_top := 0
	var at_wall := 0
	for _i in int(round(24.0 / Defs.TICK)):
		_step_sim(sim)
		for u in _bow_archers(st):
			var a: GameState.Soldier = u
			if _beyond_outer(a.pos):
				outside += 1
	for u in _bow_archers(st):
		var a: GameState.Soldier = u
		if _aloft(a, tower):
			on_top += 1
		elif _rank_south(st, a):
			at_wall += 1
	var post := _crew_ord(st, tower)
	print("  отзыв: было %d, на башне %d, у стены %d, пост %d, снаружи %d" % [was, on_top, at_wall, post, outside])
	return was == 1 and on_top == 0 and at_wall == 6 and post == 0 and outside == 0


func _crew_bolt() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "ballista", true)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if tower == null or man == null:
		print("  баллиста расчёта: в поле −0, за стеной −0, выстрелов 0, линия 0.00")
		return false
	var open_at := Vector3(tower.pos.x, 0.0, tower.pos.z + 14.0)
	var orc := _plant(sim, "orc", open_at)
	var full := orc.hp
	var steps := int(round(5.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, open_at)
		st.phase = "night"
		st.night_time = 1.0
		_tick_count_fire(sim, tower.id)
	var open_hurt := full - orc.hp
	var shut_at := Vector3(-40.0, 0.0, tower.pos.z)
	orc.hp = full
	orc.alive = true
	tower.cd = 0.0
	var shut_fires := 0
	for _i in steps:
		_hold_enemy(st, orc, shut_at)
		st.phase = "night"
		st.night_time = 1.0
		shut_fires += _tick_count_fire(sim, tower.id)
	var shut_hurt := full - orc.hp
	var origin := Vector3(tower.pos.x, tower.top + 1.5, tower.pos.z)
	var aim := Vector3(shut_at.x, st.ground(shut_at.x, shut_at.z) + 0.9, shut_at.z)
	var line := sim._shot_line(origin, aim, tower.id)
	print("  баллиста расчёта: в поле −%.0f, за стеной −%.0f, выстрелов %d, линия %.2f" % [open_hurt, shut_hurt, shut_fires, line])
	return open_hurt > 0.0 and shut_hurt == 0.0 and shut_fires == 0 and line <= 1.0


func _crew_boulder() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "catapult", true)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if tower == null or man == null:
		print("  катапульта расчёта: враги −0, мечник −0, камень 0")
		return false
	var yard := _army_arm(st)
	var sword := sim._spawn_soldier(yard, "swordsman")
	var center := Vector3(tower.pos.x, 0.0, tower.pos.z + 28.0)
	var orcs: Array[GameState.Enemy] = []
	for i in 4:
		var ang := TAU * float(i) / 4.0
		var at := center + Vector3(cos(ang) * 1.1, 0.0, sin(ang) * 1.1)
		orcs.append(_plant(sim, "orc", at))
	var foe0 := 0.0
	for o in orcs:
		foe0 += o.hp
	var sword0 := sword.hp
	var soul0 := st.sanctuary.hp
	var steps := int(round(8.0 / Defs.TICK))
	for _i in steps:
		st.phase = "night"
		st.night_time = 1.0
		for i in orcs.size():
			var ang := TAU * float(i) / 4.0
			var at := center + Vector3(cos(ang) * 1.1, 0.0, sin(ang) * 1.1)
			_hold_enemy(st, orcs[i], at)
		sword.pos = Vector3(center.x + 1.2, st.ground(center.x + 1.2, center.z), center.z)
		sword.attack_t = -1.0
		sword.cd = 5.0
		sword.alive = true
		_tick_count_fire(sim, tower.id)
	var foe1 := 0.0
	for o in orcs:
		foe1 += o.hp
	var sword_hurt := sword0 - sword.hp
	var soul_lost := soul0 - st.sanctuary.hp
	print("  катапульта расчёта: враги −%.0f, мечник −%.0f, камень %.0f" % [foe0 - foe1, sword_hurt, soul_lost])
	return foe0 - foe1 > 30.0 and sword_hurt > 0.0 and soul_lost == 0.0


## Свои вплотную к врагу: точка сдвигается и накрывает меньше своих, враг в радиусе остаётся.
## На старом коде (прицел в центр толпы) center_n == shifted_n и проверка падает.
func _crew_stone_shift() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "catapult", true)
	var tower: GameState.Struct = pack.get("tower")
	if tower == null:
		print("  сдвиг валуна: своих у центра 0, у точки 0, враг 99.0")
		return false
	var w: Dictionary = Defs.WEAPONS["catapult"]
	var radius := float(w["radius"])
	var origin := Vector3(tower.pos.x, tower.top + 1.5, tower.pos.z)
	var foe_at := Vector3(tower.pos.x, 0.0, tower.pos.z + 28.0)
	var foe := _plant(sim, "orc", foe_at)
	_hold_enemy(st, foe, foe_at)
	var yard := _army_arm(st)
	# Со стороны замка, вплотную к орку: центр взрыва их накрывает, сдвиг за орка — меньше.
	var men: Array[GameState.Soldier] = []
	for i in 3:
		var sx := foe_at.x + float(i - 1) * 1.1
		var sz := foe_at.z - 1.6
		var man := sim._spawn_soldier(yard, "swordsman")
		man.pos = Vector3(sx, st.ground(sx, sz), sz)
		man.alive = true
		men.append(man)
	st.phase = "night"
	st.night_time = 1.0
	var aim := foe.pos
	var center_n := sim._crew_own_near(aim, radius)
	var shifted: Vector3 = sim._crew_stone_nudge(origin, aim, foe, float(w["min"]), float(w["range"]), radius)
	var shifted_n := sim._crew_own_near(shifted, radius)
	var foe_gap := sim._xz(shifted, foe.pos)
	print("  сдвиг валуна: своих у центра %d, у точки %d, враг %.2f" % [center_n, shifted_n, foe_gap])
	return center_n >= int(w["own"]) and shifted_n < center_n and foe_gap <= radius


## Вокруг врага свои со всех сторон — безопасной точки нет, расчёт всё равно стреляет.
func _crew_stone_stuck() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "catapult", true)
	var tower: GameState.Struct = pack.get("tower")
	var gunner: GameState.Soldier = pack.get("man")
	if tower == null or gunner == null:
		print("  без отхода: выстрелов 0, своих у цели 0")
		return false
	var w: Dictionary = Defs.WEAPONS["catapult"]
	var radius := float(w["radius"])
	var foe_at := Vector3(tower.pos.x, 0.0, tower.pos.z + 28.0)
	var foe := _plant(sim, "orc", foe_at)
	var yard := _army_arm(st)
	var ring: Array[GameState.Soldier] = []
	for i in 8:
		var ang := TAU * float(i) / 8.0
		var sx := foe_at.x + cos(ang) * 1.4
		var sz := foe_at.z + sin(ang) * 1.4
		var man := sim._spawn_soldier(yard, "swordsman")
		man.pos = Vector3(sx, st.ground(sx, sz), sz)
		man.alive = true
		ring.append(man)
	st.phase = "night"
	st.night_time = 1.0
	var around := sim._crew_own_near(foe.pos, radius)
	var fires := 0
	var steps := int(round(10.0 / Defs.TICK))
	for _i in steps:
		st.phase = "night"
		st.night_time = 1.0
		_hold_enemy(st, foe, foe_at)
		for i in ring.size():
			var u: GameState.Soldier = ring[i]
			var ang := TAU * float(i) / 8.0
			var sx := foe_at.x + cos(ang) * 1.4
			var sz := foe_at.z + sin(ang) * 1.4
			u.pos = Vector3(sx, st.ground(sx, sz), sz)
			u.attack_t = -1.0
			u.cd = 5.0
			u.alive = true
		fires += _tick_count_fire(sim, tower.id)
	print("  без отхода: выстрелов %d, своих у цели %d" % [fires, around])
	return around >= int(w["own"]) and fires > 0


func _crew_slow() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "ballista", true)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if tower == null or man == null:
		print("  слабее: расчёт 0, герой 0, доля 0.00")
		return false
	var cd := float(Defs.WEAPONS["ballista"]["cd"])
	var span := 20.0
	var hero_n := int(floor(span / cd)) + 1
	var at := Vector3(tower.pos.x, 0.0, tower.pos.z + 14.0)
	var orc := _plant(sim, "orc", at)
	orc.hp = 4000.0
	orc.max_hp = 4000.0
	var fires := 0
	var steps := int(round(span / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, at)
		st.phase = "night"
		st.night_time = 1.0
		fires += _tick_count_fire(sim, tower.id)
	var share := float(fires) / float(hero_n)
	print("  слабее: расчёт %d, герой %d, доля %.2f" % [fires, hero_n, share])
	return fires > 0 and share <= 0.6


func _crew_day() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "ballista", false)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if tower == null or man == null:
		print("  день: выстрелов 0, стоянка −0, волна −0")
		return false
	st.phase = "day"
	st.phase_left = 1000.0
	var at := Vector3(tower.pos.x, 0.0, tower.pos.z + 16.0)
	var beast := sim.spawn_enemy("wolf", at, 0)
	beast.pos = Vector3(at.x, st.ground(at.x, at.z), at.z)
	var wave := _plant(sim, "goblin", at + Vector3(2.0, 0.0, 1.0))
	var beast0 := beast.hp
	var wave0 := wave.hp
	var fires := 0
	for _i in int(round(6.0 / Defs.TICK)):
		st.phase = "day"
		st.phase_left = 1000.0
		_hold_enemy(st, beast, at)
		_hold_enemy(st, wave, at + Vector3(2.0, 0.0, 1.0))
		fires += _tick_count_fire(sim, tower.id)
	print("  день: выстрелов %d, стоянка −%.0f, волна −%.0f" % [fires, beast0 - beast.hp, wave0 - wave.hp])
	return fires == 0 and beast.hp == beast0 and wave.hp == wave0


## Ночь назначения — на площадку. Дальше настоящие тики: рассвет, кусок дня, следующая ночь.
## Назначение само не снимается, ноги снова на площадке, орудие стреляет.
func _crew_return() -> bool:
	var cat: Dictionary = _crew_return_one("catapult")
	var bal: Dictionary = _crew_return_one("ballista")
	print("  возврат расчёта: катапульта ночь %d день %.1f пост %d площадка %d выстрел %d вынос %d назад %d, баллиста ночь %d день %.1f пост %d площадка %d выстрел %d вынос %d назад %d" % [int(cat["up"]), float(cat["day_y"]), int(cat["post"]), int(cat["pad"]), int(cat["fire"]), int(cat["kept"]), int(cat["back"]), int(bal["up"]), float(bal["day_y"]), int(bal["post"]), int(bal["pad"]), int(bal["fire"]), int(bal["kept"]), int(bal["back"])])
	return bool(cat["ok"]) and bool(bal["ok"])


func _crew_return_one(weapon: String) -> Dictionary:
	var fail := {"ok": false, "up": 0, "day_y": 0.0, "post": 0, "pad": 0, "fire": 0, "kept": 0, "back": 0}
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	if not _bow_fill(sim, st):
		return fail
	var tower := _crew_gate(st, weapon)
	if tower == null:
		return fail
	_crew_hero_at(st, h, tower)
	st.phase = "night"
	st.night_time = 0.0
	st.enemies.clear()
	sim._queue.clear()
	sim.command(1, ["crew"])
	if tower.crew < 0:
		return fail
	var man: GameState.Soldier = st.soldiers.get(tower.crew)
	if man == null:
		return fail
	var up := 0
	var climb := int(round(22.0 / Defs.TICK))
	for _i in climb:
		if st.phase != "night":
			break
		_step_sim(sim)
		if _aloft(man, tower):
			up = 1
			break
	if up == 0:
		fail["up"] = 0
		return fail
	var guard := int(round(40.0 / Defs.TICK))
	while st.phase == "night" and guard > 0:
		_step_sim(sim)
		guard -= 1
		if not _aloft(man, tower):
			up = 0
	if st.phase != "day" or up == 0:
		fail["up"] = up
		return fail
	var day_y := man.pos.y
	var day_n := int(round(12.0 / Defs.TICK))
	for _j in day_n:
		if st.phase != "day":
			break
		_step_sim(sim)
		day_y = man.pos.y
	var post_day := 1 if st.on_post(man) and tower.crew == man.id else 0
	# Кусок дня уже прожит тиками. Остаток суток сжимаем, ночь включает сам ход симуляции.
	st.phase_left = Defs.TICK * 0.5
	_step_sim(sim)
	if st.phase != "night":
		fail["up"] = up
		fail["day_y"] = day_y
		fail["post"] = post_day
		return fail
	sim._queue.clear()
	for e in st.enemies.values():
		var foe0: GameState.Enemy = e
		if foe0.camp < 0:
			foe0.alive = false
	var at := Vector3(tower.pos.x, 0.0, tower.pos.z + 16.0)
	var foe := _plant(sim, "orc", at)
	foe.max_hp = 4000.0
	foe.hp = foe.max_hp
	var fires := 0
	var night_n := int(round(22.0 / Defs.TICK))
	for _k in night_n:
		_hold_enemy(st, foe, at)
		fires += _tick_count_fire(sim, tower.id)
		if fires > 0 and _aloft(man, tower):
			break
	var post := 1 if st.on_post(man) and tower.crew == man.id else 0
	var pad := 1 if _aloft(man, tower) else 0
	# Постройка стала преградой — тот же вынос, что у стройки и у рассвета лагеря.
	sim._eject()
	var kept := 1 if _aloft(man, tower) and st.on_post(man) and tower.crew == man.id else 0
	var under := Vector3(tower.pos.x, st.ground(tower.pos.x, tower.pos.z), tower.pos.z)
	man.pos = under
	tower.cd = 0.0
	var back := 0
	var back_fire := 0
	for _n in int(round(8.0 / Defs.TICK)):
		_hold_enemy(st, foe, at)
		back_fire += _tick_count_fire(sim, tower.id)
		if _aloft(man, tower) and st.on_post(man) and tower.crew == man.id:
			back = 1
		if back == 1 and back_fire > 0:
			break
	var ok := up == 1 and post_day == 1 and post == 1 and pad == 1 and fires > 0 and kept == 1 and back == 1 and back_fire > 0
	return {"ok": ok, "up": up, "day_y": day_y, "post": post, "pad": pad, "fire": fires, "kept": kept, "back": back}


func _crew_swap() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "ballista", true)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	var h: GameState.Hero = pack.get("h")
	if tower == null or man == null or h == null:
		print("  смена: орудие %d, у героя %d, лук −0, снова %d" % [0, 0, 0])
		return false
	var at := Vector3(tower.pos.x, 0.0, tower.pos.z + 16.0)
	var orc := _plant(sim, "orc", at)
	orc.max_hp = 4000.0
	orc.hp = orc.max_hp
	var before := 0
	for _i in int(round(4.0 / Defs.TICK)):
		_hold_enemy(st, orc, at)
		st.phase = "night"
		st.night_time = 1.0
		before += _tick_count_fire(sim, tower.id)
	_crew_hero_at(st, h, tower)
	h.mount = -1
	tower.user = -1
	sim.command(1, ["use"])
	var mounted := 1 if h.mount == tower.id else 0
	orc.hp = orc.max_hp
	var bow0 := orc.hp
	var during := 0
	for _i in int(round(4.5 / Defs.TICK)):
		_hold_enemy(st, orc, at)
		st.phase = "night"
		st.night_time = 1.0
		during += _tick_count_fire(sim, tower.id)
	var bow := bow0 - orc.hp
	sim.command(1, ["use"])
	var after := 0
	for _i in int(round(4.0 / Defs.TICK)):
		_hold_enemy(st, orc, at)
		st.phase = "night"
		st.night_time = 1.0
		after += _tick_count_fire(sim, tower.id)
	var bolt := float(Defs.WEAPONS["ballista"]["dmg"])
	print("  смена: орудие %d, у героя %d, лук −%.0f, снова %d" % [before, during, bow, after])
	return before > 0 and mounted == 1 and during == 0 and bow > 0.0 and bow < bolt and after > 0


func _crew_death() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "catapult", true)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if tower == null or man == null:
		print("  смертность: у подножия −0, после стрелка жив 1")
		return false
	var full := man.hp
	var foot := Vector3(tower.pos.x, 0.0, tower.pos.z - 2.0)
	var orc := _plant(sim, "orc", foot)
	for _i in int(round(4.0 / Defs.TICK)):
		st.phase = "night"
		st.night_time = 1.0
		orc.pos = Vector3(foot.x, st.ground(foot.x, foot.z), foot.z)
		orc.alive = true
		_step_sim(sim)
	var foot_hurt := full - man.hp
	orc.alive = false
	orc.cd = 0.0
	var spot := Vector3(tower.pos.x, 0.0, tower.pos.z + 16.0)
	var bowman := _plant(sim, "crossbowman", spot)
	bowman.max_hp = 800.0
	bowman.hp = bowman.max_hp
	for _i in int(round(26.0 / Defs.TICK)):
		st.phase = "night"
		st.night_time = 1.0
		bowman.pos = Vector3(spot.x, st.ground(spot.x, spot.z), spot.z)
		bowman.alive = true
		if bowman.hp < 200.0:
			bowman.hp = 800.0
		_step_sim(sim)
		if not man.alive:
			break
	var alive := 1 if man.alive else 0
	print("  смертность: у подножия −%.0f, после стрелка жив %d" % [foot_hurt, alive])
	return foot_hurt == 0.0 and alive == 0 and man.hp <= 0.0


func _crew_waits(st: GameState, tower: GameState.Struct, reason: String) -> bool:
	var opt := st.crew_prompt(tower)
	var line := String(opt["text"]).to_lower()
	return opt["what"] == "wait" and opt["key"] == "C" and line.contains(reason) and line.contains("отозвать")


## Два заказа после занятого поста. Отзыв и гибель не должны терять номер очереди.
func _crew_queue() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var yard := _bow_arm(st)
	var left := _crew_gate(st, "ballista")
	var right := _crew_gate(st, "catapult")
	var watch := _watch_build(st)
	var veteran := sim._spawn_soldier(yard, "archer")
	veteran.xp = 12
	_stand_hero(st, h, yard)
	for i in st.train_cap(yard):
		sim.command(1, ["army_quota", yard.id, "archer", -1])
	st.stock["food"] = 0
	_crew_hero_at(st, h, left)
	sim.command(1, ["crew"])
	if st.crew_man(left) != veteran or st._army_quota("archer") != 0:
		return false
	_watch_hero_at(st, h, watch)
	sim.command(1, ["crew"])
	_crew_hero_at(st, h, right)
	sim.command(1, ["crew"])
	var first := watch.post
	var second := right.post
	var quota := _crew_waits(st, watch, "квот") and _crew_waits(st, right, "квот")
	_crew_hero_at(st, h, left)
	sim.command(1, ["crew"])
	_army_ticks(sim, 1.0)
	var recalled := first > 0 and first < second and st.crew_man(watch) == veteran and st.crew_man(right) == null and veteran.xp == 12
	print("  очередь: подсказка квоты %s, отзыв на старший пост %s" % [quota, recalled])
	if not recalled or not quota:
		return false
	_army_ticks(sim, 16.0)
	if not _aloft(veteran, watch):
		return false
	_watch_hero_at(st, h, watch)
	sim.command(1, ["crew"])
	_army_ticks(sim, 2.0)
	if st.inside_walls(veteran.pos) or veteran.crew >= 0:
		return false
	_army_ticks(sim, 24.0)
	if right.post != second or not _aloft(veteran, right) or st.crew_man(right) != veteran:
		return false
	var spare := sim._spawn_soldier(yard, "archer")
	spare.xp = 17
	var stock := st.stock.duplicate()
	sim._damage_soldier(veteran, veteran.hp)
	_army_ticks(sim, 1.0)
	if right.post != second or st.crew_man(right) != spare or spare.xp != 17 or st.stock != stock or yard.train != 0.0:
		return false
	sim._damage_soldier(spare, spare.hp)
	if not _crew_waits(st, right, "квот"):
		return false
	_stand_hero(st, h, yard)
	sim.command(1, ["army_quota", yard.id, "archer", 1])
	st.stock["food"] = 0
	var every := float(Defs.STRUCT[yard.kind]["every"])
	sim._tick_barracks(every)
	if not _crew_waits(st, right, "4 еды") or yard.train != 0.0 or st.crew_man(right) != null:
		return false
	st.stock = st.recruit_cost("archer").duplicate()
	if not _crew_waits(st, right, "наём"):
		return false
	sim._tick_barracks(every)
	var fresh := st.crew_man(right)
	if fresh == null or fresh.xp != 0 or fresh.kind != "archer" or right.post != second or st.stock["food"] != 0:
		return false
	_army_ticks(sim, 9.0)
	print("  вышка → двор → башня, запасной с опытом, затем платная замена")
	return _aloft(fresh, right) and _crew_queue_room() and _crew_queue_sortie() and _crew_queue_mage()


func _crew_queue_room() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	var watch := _watch_build(st)
	_stand_hero(st, h, bow)
	_army_shift(sim, bow, "archer", "swordsman", st.train_cap(bow))
	_fill_home(sim, sword)
	_army_shift(sim, bow, "swordsman", "archer", 1)
	_watch_hero_at(st, h, watch)
	sim.command(1, ["crew"])
	var every := float(Defs.STRUCT[bow.kind]["every"])
	st.stock = st.recruit_cost("archer").duplicate()
	sim._tick_barracks(every)
	if not _crew_waits(st, watch, "мест") or st.crew_man(watch) != null or bow.train != 0.0:
		return false
	var u: GameState.Soldier = _living_kind(st, "swordsman")[0]
	sim._damage_soldier(u, u.hp)
	sim._tick_barracks(every)
	var man := st.crew_man(watch)
	print("  при полном дворе дозор дождался места и найма")
	return man != null and man.kind == "archer" and st.stock["food"] == 0


func _crew_queue_sortie() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var bow := _bow_arm(st)
	var u := sim._spawn_soldier(bow, "archer")
	_stand_hero(st, h, bow)
	for i in st.train_cap(bow) - 1:
		sim.command(1, ["army_quota", bow.id, "archer", -1])
	_fill_home(sim, _army_arm(st))
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = [0]
	_queue_lane(sim, "orc", 0, 1)
	if not _wait_south(sim, st, 40.0):
		return false
	var tower := _crew_gate(st, "ballista")
	_crew_hero_at(st, h, tower)
	sim.command(1, ["crew"])
	_army_ticks(sim, 2.0)
	if tower.post <= 0 or u.crew >= 0 or st.crew_man(tower) != null:
		return false
	sim._queue.clear()
	st.night_time = Defs.NIGHT_MIN
	_army_ticks(sim, 32.0)
	print("  после вылазки лучник на башне %s" % _aloft(u, tower))
	return st.phase == "day" and st.crew_man(tower) == u and _aloft(u, tower)


func _crew_queue_mage() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var spire := _mage_arm(st)
	spire.tier = 2
	var watch := _watch_build(st)
	var mage := sim._spawn_soldier(spire, "mage")
	_watch_hero_at(st, h, watch)
	sim.command(1, ["crew"])
	if st.crew_man(watch) != mage:
		return false
	sim._assign_post(spire)
	var bow := _bow_arm(st)
	var archer := sim._spawn_soldier(bow, "archer")
	sim._damage_soldier(mage, mage.hp)
	_army_ticks(sim, 1.0)
	if not _crew_waits(st, watch, "маг") or st.crew_man(spire) != null or archer.crew >= 0:
		return false
	sim.command(1, ["crew"])
	var other := sim._spawn_soldier(spire, "mage")
	print("  дозор ждал мага, после отмены маг занял шпиль")
	return watch.post == 0 and st.crew_man(spire) == other and archer.crew < 0


func _crew_replace() -> bool:
	return _crew_replace_one(true) and _crew_replace_one(false)


func _crew_replace_one(reserve: bool) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "ballista", false)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	var h: GameState.Hero = pack.get("h")
	if tower == null or man == null or h == null:
		print("  замена: пост 0, дерево −0, камень −0, на башне 0, места 0, ждёт 0")
		return false
	st.phase = "day"
	st.phase_left = 100000.0
	for _i in int(round(2.0 / Defs.TICK)):
		st.phase = "day"
		st.phase_left = 100000.0
		_step_sim(sim)
	# Если все пятеро уже на вышках, пост должен дождаться именно новичка.
	if not reserve:
		for s: GameState.Struct in st.structs:
			if s.kind != "watchtower":
				continue
			s.built = true
			s.blocks = true
			s.hp = s.max_hp
			sim._assign_post(s)
			var assigned := st.crew_man(s)
			if assigned == null:
				return false
			_watch_put(sim, s, assigned)
	var slots := {}
	var places := {}
	for u in _bow_archers(st):
		var a: GameState.Soldier = u
		if a == man:
			continue
		slots[a.id] = a.slot_i
		places[a.id] = a.pos
	sim._damage_soldier(man, man.hp + 5.0)
	var post := _crew_ord(st, tower)
	_crew_hero_at(st, h, tower)
	var wait := _crew_opt(st, h)
	var wait_ok := 1 if wait.get("s") == tower and _crew_waits(st, tower, "наём") else 0
	var yard := _bow_arm(st)
	var cost: Dictionary = Defs.SOLDIERS["archer"]["cost"]
	st.stock["wood"] = 40
	st.stock["stone"] = 20
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	yard.train = float(Defs.STRUCT["barracks_bow"]["every"]) - 0.05
	# Считаем плату сразу после выпуска. За время пути на склад может прийти урожай.
	var food0 := int(st.stock["food"])
	_step_sim(sim)
	if st.soldiers_alive(yard.id) != slots.size() or int(st.stock["food"]) != food0:
		return false
	_step_sim(sim)
	var food := food0 - int(st.stock["food"])
	if st.soldiers_alive(yard.id) != slots.size() + 1 or food != int(cost["food"]):
		return false
	var born: GameState.Soldier = null
	for _i in int(round(20.0 / Defs.TICK)):
		st.phase = "day"
		st.phase_left = 100000.0
		_step_sim(sim)
		for u in _bow_archers(st):
			var a: GameState.Soldier = u
			if not slots.has(a.id) and a != man:
				born = a
		if born != null and _aloft(st.crew_man(tower), tower):
			break
	var replacement := st.crew_man(tower)
	if replacement == null or born == null or slots.size() != 5 or born.slot_i != man.slot_i:
		return false
	if reserve:
		if not slots.has(replacement.id) or born.crew >= 0 or _xy(born.pos, born.slot) > 3.0:
			return false
	elif replacement != born:
		return false
	var same := 0
	for id in slots.keys():
		var u: GameState.Soldier = st.soldiers.get(id)
		if u == null or not u.alive:
			continue
		var was: Vector3 = places[id]
		if u.slot_i != int(slots[id]):
			return false
		if u != replacement and _xy(u.pos, was) < 3.0 and not _aloft(u, tower):
			same += 1
	var wood := wood0 - int(st.stock["wood"])
	var stone := stone0 - int(st.stock["stone"])
	var up := _aloft(replacement, tower)
	print("  замена: резерв %s, пост %d, еда −%d, наверху %s, остались %d, ждёт %d" % [reserve, post, food, up, same, wait_ok])
	return post > 0 and tower.post == post and wood == int(cost["wood"]) and stone == int(cost["stone"]) and up and same == (4 if reserve else 5) and wait_ok == 1


func _crew_net() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "ballista", false)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if tower == null or man == null:
		print("  сеть расчёта: пост 0, высота 0.00 из 0.00")
		return false
	var fresh := GameState.new(WorldMap.new(7))
	for s in st.structs:
		fresh.apply(st.struct_event(s))
	for packet in st.pack_dynamic():
		fresh.unpack_dynamic(packet, 1)
	var post := _crew_ord(fresh, fresh.structs[tower.id])
	var y := 0.0
	for u in _bow_archers(fresh):
		var a: GameState.Soldier = u
		if _xy(a.pos, tower.pos) < 2.4 and a.pos.y > y:
			y = a.pos.y
	print("  сеть расчёта: пост %d, высота %.2f из %.2f" % [post, y, tower.top])
	return post > 0 and absf(y - tower.top) < 0.2


# ---------- дозор на вышке ----------

func _watch_tower(st: GameState) -> GameState.Struct:
	return _struct_near(st, "watchtower", Vector3(1.0, 0.0, 59.0))


func _watch_build(st: GameState) -> GameState.Struct:
	var tower := _watch_tower(st)
	if tower == null:
		return null
	tower.built = true
	tower.blocks = true
	tower.hp = tower.max_hp
	return tower


func _watch_hero_at(st: GameState, h: GameState.Hero, tower: GameState.Struct) -> void:
	var p := Vector3(tower.pos.x, 0.0, tower.pos.z - 3.5)
	h.mount = -1
	h.alive = true
	h.pos = Vector3(p.x, st.ground(p.x, p.z), p.z)


func _watch_put(sim: Sim, tower: GameState.Struct, u: GameState.Soldier) -> void:
	u.pos = sim._crew_perch(tower, false)
	u.moving = false
	u.cd = 0.0
	u.attack_t = -1.0
	u.hit_done = false
	u.ball = 0.0
	u.frost = 0.0


func _mage_arm(st: GameState) -> GameState.Struct:
	var s := _of_kind(st, "mage_tower")
	if s == null:
		return null
	s.built = true
	s.blocks = true
	s.hp = s.max_hp
	st.phase_left = 100000.0
	return s


func _mage_fill(sim: Sim, st: GameState) -> bool:
	var yard := _mage_arm(st)
	if yard == null or not Defs.SOLDIERS.has("mage"):
		return false
	var cap := int(Defs.STRUCT["mage_tower"]["cap"])
	for _i in cap:
		sim._spawn_soldier(yard, "mage")
	return _living_kind(st, "mage").size() == cap


## На вышку встают лучник и маг; мечник и мушкетёр — нет. Подсказка без казарм — need.
func _watch_assign() -> bool:
	var bare := GameState.new(WorldMap.new(7))
	var bare_sim := Sim.new(bare, 7)
	var bare_h := bare_sim.add_hero(1)
	var bare_t := _watch_build(bare)
	if bare_t == null:
		print("  дозор: need 0, лучник 0, маг 0, чужие 0")
		return false
	_watch_hero_at(bare, bare_h, bare_t)
	var need := _crew_opt(bare, bare_h)
	var need_ok := String(need.get("what", "")) == "need" and String(need.get("key", "x")) == ""
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _watch_build(st)
	if tower == null or not _bow_fill(sim, st):
		print("  дозор: need 0, лучник 0, маг 0, чужие 0")
		return false
	_watch_hero_at(st, h, tower)
	var put := _crew_opt(st, h)
	var put_ok := String(put.get("what", "")) == "assign" and String(put.get("key", "")) == "C"
	sim.command(1, ["crew"])
	var archer_ok := false
	var man := st.crew_man(tower)
	if man != null and man.kind == "archer" and st.on_post(man):
		_watch_put(sim, tower, man)
		archer_ok = _aloft(man, tower) and st.on_platform(man)
	sim.command(1, ["crew"])
	for u in _bow_archers(st):
		var a: GameState.Soldier = u
		a.alive = false
		a.hp = 0.0
		a.crew = -1
	tower.post = 0
	tower.crew = -1
	tower.post_kind = ""
	sim._struct_changed(tower)
	if not _mage_fill(sim, st):
		print("  дозор: need %d, лучник %d, маг 0, чужие 0" % [1 if need_ok else 0, 1 if archer_ok else 0])
		return false
	_watch_hero_at(st, h, tower)
	sim.command(1, ["crew"])
	var mage_ok := false
	man = st.crew_man(tower)
	if man != null and man.kind == "mage" and st.on_post(man):
		_watch_put(sim, tower, man)
		mage_ok = _aloft(man, tower)
	sim.command(1, ["crew"])
	var sword := _army_arm(st)
	var musket := _of_kind(st, "barracks_musket")
	var foreign := 0
	if sword != null:
		var sw := sim._spawn_soldier(sword, "swordsman")
		sw.crew = -1
	if musket != null:
		musket.built = true
		musket.blocks = true
		musket.hp = musket.max_hp
		var mu := sim._spawn_soldier(musket, "musketeer")
		mu.crew = -1
	for u2 in st.soldiers.values():
		var s: GameState.Soldier = u2
		if not s.alive:
			continue
		if (s.kind == "swordsman" or s.kind == "musketeer") and s.crew == tower.id:
			foreign += 1
	_watch_hero_at(st, h, tower)
	# Свободных лучников и магов нет — пост пустой, чужие виды не берутся.
	for u3 in st.soldiers.values():
		var alive_u: GameState.Soldier = u3
		if alive_u.alive and (alive_u.kind == "archer" or alive_u.kind == "mage"):
			alive_u.alive = false
			alive_u.hp = 0.0
			alive_u.crew = -1
	tower.post = 0
	tower.crew = -1
	tower.post_kind = ""
	sim._struct_changed(tower)
	sim.command(1, ["crew"])
	var stray := 0
	for u4 in st.soldiers.values():
		var body: GameState.Soldier = u4
		if body.alive and body.crew == tower.id and body.kind != "archer" and body.kind != "mage":
			stray += 1
	var empty_wait := _crew_ord(st, tower) > 0 and st.crew_man(tower) == null
	print("  дозор: need %d, лучник %d, маг %d, чужие %d, пустой %d, подсказка %d" % [
		1 if need_ok else 0, 1 if archer_ok else 0, 1 if mage_ok else 0, foreign + stray,
		1 if empty_wait else 0, 1 if put_ok else 0
	])
	return need_ok and put_ok and archer_ok and mage_ok and foreign == 0 and stray == 0 and empty_wait


## С площадки лучник выпускает стрелу по врагу в обзоре вышки.
func _watch_shot() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _watch_build(st)
	if tower == null or not _bow_fill(sim, st):
		print("  выстрел дозора: пост 0, урон −0, снарядов 0")
		return false
	_watch_hero_at(st, h, tower)
	sim.command(1, ["crew"])
	var man := st.crew_man(tower)
	if man == null:
		print("  выстрел дозора: пост 0, урон −0, снарядов 0")
		return false
	_watch_put(sim, tower, man)
	st.phase = "night"
	st.night_time = 1.0
	var at := tower.pos + Vector3(0.0, 0.0, -14.0)
	var orc := _plant(sim, "orc", at)
	var full := orc.hp
	var shots0 := st.shots.size()
	for _i in int(round(6.0 / Defs.TICK)):
		_hold_enemy(st, orc, at)
		st.phase = "night"
		st.night_time = 1.0
		_step_sim(sim)
	var hurt := full - orc.hp
	var fired := st.shots.size() - shots0
	for s in st.shots.values():
		var shot: GameState.Shot = s
		if shot.kind == "arrow" and not shot.foe:
			fired = maxi(fired, 1)
	print("  выстрел дозора: пост %d, урон −%.0f, снарядов %d" % [_crew_ord(st, tower), hurt, fired])
	return _crew_ord(st, tower) > 0 and _aloft(man, tower) and hurt > 0.0 and fired > 0


## Отзыв снимает пост, боец сходит с площадки.
func _watch_recall() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _watch_build(st)
	if tower == null or not _bow_fill(sim, st):
		print("  отзыв дозора: было 0, пост 0, наверху 0")
		return false
	_watch_hero_at(st, h, tower)
	sim.command(1, ["crew"])
	var man := st.crew_man(tower)
	if man == null:
		print("  отзыв дозора: было 0, пост 0, наверху 0")
		return false
	_watch_put(sim, tower, man)
	var was := 1 if _aloft(man, tower) else 0
	var back := _crew_opt(st, h)
	var back_ok := String(back.get("what", "")) == "recall" and String(back.get("key", "")) == "C"
	sim.command(1, ["crew"])
	var post := _crew_ord(st, tower)
	var top := 1 if _aloft(man, tower) else 0
	var free := 1 if man.crew < 0 and not st.on_post(man) else 0
	print("  отзыв дозора: было %d, пост %d, наверху %d, свободен %d, подсказка %d" % [was, post, top, free, 1 if back_ok else 0])
	return was == 1 and post == 0 and top == 0 and free == 1 and back_ok


## Гибель на посту: пост ждёт, казарма шлёт того же вида наверх.
func _watch_replace() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _watch_build(st)
	if tower == null or not _bow_fill(sim, st):
		print("  замена дозора: пост 0, вид —, наверху 0, ждёт 0")
		return false
	_watch_hero_at(st, h, tower)
	sim.command(1, ["crew"])
	var man := st.crew_man(tower)
	if man == null:
		print("  замена дозора: пост 0, вид —, наверху 0, ждёт 0")
		return false
	_watch_put(sim, tower, man)
	var original := _bow_archers(st)
	var kind := man.kind
	st.phase = "day"
	st.phase_left = 100000.0
	sim._damage_soldier(man, man.hp + 5.0)
	var post := _crew_ord(st, tower)
	_watch_hero_at(st, h, tower)
	var wait := _crew_opt(st, h)
	var wait_ok := String(wait.get("what", "")) == "wait" and String(wait.get("key", "")) == "C"
	var yard := _bow_arm(st)
	st.stock["wood"] = 40
	st.stock["stone"] = 20
	yard.train = float(Defs.STRUCT["barracks_bow"]["every"]) - 0.05
	var born: GameState.Soldier = null
	for _i in int(round(24.0 / Defs.TICK)):
		st.phase = "day"
		st.phase_left = 100000.0
		_step_sim(sim)
		for u in _bow_archers(st):
			var a: GameState.Soldier = u
			if a == man or not a.alive:
				continue
			if a.crew == tower.id and _aloft(a, tower):
				born = a
		if born != null:
			break
	var same := 1 if born != null and born.kind == kind else 0
	var up := 1 if born != null else 0
	print("  замена дозора: пост %d, вид %s, наверху %d, ждёт %d, тот же %d" % [post, kind, up, 1 if wait_ok else 0, same])
	return post > 0 and wait_ok and up == 1 and same == 1 and tower.post_kind == kind and original.has(born)


## Радиус источника обзора ровно в этой точке. Солдат на площадке сюда не попадает, если его ещё нет.
func _sight_mark(src: PackedVector3Array, x: float, z: float) -> float:
	var best := -1.0
	for i in src.size():
		var s := src[i]
		if absf(s.x - x) > 0.25 or absf(s.y - z) > 0.25:
			continue
		if s.z > best:
			best = s.z
	return best


func _watch_shop(st: GameState, alive: bool) -> void:
	var shop := _of_kind(st, "workshop")
	if shop == null:
		return
	shop.built = true
	shop.blocks = true
	shop.hp = shop.max_hp if alive else 0.0


## Лёгкий самострел на вышке. Без живой мастерской игрока не купить.
## После покупки лучник бьёт болтом крупного на своей дороге и молчит луком.
## Маг самострел не выпускает.
func _watch_bow() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _watch_build(st)
	if tower == null or not _bow_fill(sim, st):
		print("  самострел: вышки нет")
		return false
	_watch_hero_at(st, h, tower)
	st.stock["wood"] = 40
	st.stock["iron"] = 10
	st.stock["stone"] = 20
	var camp := _of_kind(st, "camp_workshop")
	if camp != null:
		camp.built = true
		camp.blocks = true
		camp.hp = camp.max_hp
	var wood0 := int(st.stock["wood"])
	var iron0 := int(st.stock["iron"])
	var bare: Dictionary = st.upgrade_offer(h)
	sim.command(1, ["upgrade"])
	var camp_blocked := String(bare.get("what", "")) != "watch" and tower.tier == 1 and int(st.stock["wood"]) == wood0 and int(st.stock["iron"]) == iron0
	_watch_shop(st, false)
	var ruins: Dictionary = st.upgrade_offer(h)
	sim.command(1, ["upgrade"])
	var ruins_blocked := String(ruins.get("what", "")) != "watch" and tower.tier == 1 and int(st.stock["wood"]) == wood0 and int(st.stock["iron"]) == iron0
	_watch_shop(st, true)
	var offer: Dictionary = st.upgrade_offer(h)
	var cost: Dictionary = offer.get("cost", {})
	var hinted := String(offer.get("what", "")) == "watch" and String(offer.get("text", "")).find("самострел") >= 0
	var price := int(cost.get("wood", -1)) == 20 and int(cost.get("iron", -1)) == 10
	var same: GameState.Struct = offer.get("s")
	hinted = hinted and price and same == tower
	sim.command(1, ["upgrade"])
	var bought := tower.tier == 2 and tower.weapon == "" and int(st.stock["wood"]) == wood0 - 20 and int(st.stock["iron"]) == iron0 - 10
	var wood1 := int(st.stock["wood"])
	var iron1 := int(st.stock["iron"])
	sim.command(1, ["upgrade"])
	var once := bought and tower.tier == 2 and int(st.stock["wood"]) == wood1 and int(st.stock["iron"]) == iron1
	var tough := is_equal_approx(tower.max_hp, 350.0) and is_equal_approx(float(Defs.STRUCT["watchtower"]["hp"]), 350.0)
	var ghost := GameState.new(WorldMap.new(7))
	ghost.apply(st.struct_event(tower))
	var echoed: GameState.Struct = ghost.structs[tower.id]
	var net_buy := echoed.tier == 2 and is_equal_approx(echoed.max_hp, tower.max_hp)
	var other := _struct_near(st, "watchtower", Vector3(-47.0, 0.0, 41.0))
	if other != null and other != tower:
		other.built = true
		other.blocks = true
		other.hp = other.max_hp
	st.phase = "day"
	st.phase_left = 100000.0
	var day := st.sight_sources(0.0)
	var sight_here := _sight_mark(day, tower.pos.x, tower.pos.z)
	var sight_there := -1.0
	if other != null and other != tower:
		sight_there = _sight_mark(day, other.pos.x, other.pos.z)
	var sight_ok := absf(sight_here - 40.0) < 0.1 and absf(sight_there - 30.0) < 0.1
	var half := tower.hp * 0.5
	tower.hp = half
	for _i in 24:
		st.phase = "day"
		st.phase_left = 100000.0
		sim.command(1, ["repair"])
		_step_sim(sim)
	var fixed := tower.tier == 2 and tower.hp > half + 20.0 and tower.alive()
	var man := st.crew_man(tower)
	if man == null:
		_watch_hero_at(st, h, tower)
		sim.command(1, ["crew"])
		man = st.crew_man(tower)
	var posted := false
	if man != null and man.kind == "archer":
		_watch_put(sim, tower, man)
		posted = _aloft(man, tower) and st.on_post(man)
	var big_at := tower.pos + Vector3(0.0, 0.0, 34.0)
	var small_at := tower.pos + Vector3(3.0, 0.0, 10.0)
	var foreign_at := Vector3(-22.0, 0.0, 44.0)
	var big := _plant(sim, "ogre", big_at)
	var small := _plant(sim, "goblin", small_at)
	var foreign := _plant(sim, "cyclops", foreign_at)
	var big0 := big.hp
	var small0 := small.hp
	var foreign0 := foreign.hp
	var saw_bolt := false
	var arrows := 0
	var cd_seen := -1.0
	var net_shot := false
	if posted:
		for _i in int(round(8.0 / Defs.TICK)):
			_hold_enemy(st, big, big_at)
			_hold_enemy(st, small, small_at)
			_hold_enemy(st, foreign, foreign_at)
			st.phase = "day"
			st.phase_left = 100000.0
			_step_sim(sim)
			for s in st.shots.values():
				var shot: GameState.Shot = s
				if shot.foe:
					continue
				if shot.kind == "arrow":
					arrows += 1
				elif shot.kind == "bolt":
					saw_bolt = true
					if not net_shot:
						for packet in st.pack_dynamic():
							ghost.unpack_dynamic(packet, 1)
						for g in ghost.shots.values():
							var got: GameState.Shot = g
							if got.kind == "bolt":
								net_shot = true
			if saw_bolt:
				cd_seen = maxf(cd_seen, man.cd)
			if big0 - big.hp > 0.5:
				break
	var hurt_big := big0 - big.hp
	var hurt_small := small0 - small.hp
	var hurt_foreign := foreign0 - foreign.hp
	var hit_ok := absf(hurt_big - 40.0) < 1.0 and hurt_small < 0.5 and hurt_foreign < 0.5
	var bow_quiet := arrows == 0 and saw_bolt
	var pause_ok := absf(cd_seen - 2.4) < 0.05
	var mage_ok := _watch_bow_mage()
	print("  самострел: лагерь %d, руины %d, покупка %d, раз %d, ярус %d, прочность %.0f, обзор %.0f/%.0f, огр −%.0f, гоблин −%.0f, чужой −%.0f, болт %d, стрела %d, пауза %.2f, чинка %d, сеть %d/%d, маг %d" % [
		1 if camp_blocked else 0, 1 if ruins_blocked else 0, 1 if hinted and bought else 0, 1 if once else 0,
		tower.tier, tower.max_hp, sight_here, sight_there, hurt_big, hurt_small, hurt_foreign,
		1 if saw_bolt else 0, arrows, cd_seen, 1 if fixed else 0, 1 if net_buy else 0, 1 if net_shot else 0, 1 if mage_ok else 0
	])
	return camp_blocked and ruins_blocked and hinted and bought and once and tough and sight_ok and fixed and posted and hit_ok and bow_quiet and pause_ok and net_buy and net_shot and mage_ok


## Маг на вышке с самострелом колдует как раньше и болт не выпускает.
func _watch_bow_mage() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _watch_build(st)
	if tower == null or not _mage_fill(sim, st):
		return false
	_watch_hero_at(st, h, tower)
	st.stock["wood"] = 40
	st.stock["iron"] = 10
	_watch_shop(st, true)
	sim.command(1, ["upgrade"])
	var mage: GameState.Soldier = null
	for u in st.soldiers.values():
		var body: GameState.Soldier = u
		if body.alive and body.kind == "mage":
			mage = body
			break
	if mage == null:
		return false
	tower.post = 1
	sim._bind_crew(tower, mage)
	_watch_put(sim, tower, mage)
	if not _aloft(mage, tower):
		return false
	var at := tower.pos + Vector3(0.0, 0.0, 12.0)
	var orc := _plant(sim, "orc", at)
	var bolts := 0
	var spell := false
	st.phase = "day"
	st.phase_left = 100000.0
	for _i in int(round(3.0 / Defs.TICK)):
		_hold_enemy(st, orc, at)
		st.phase = "day"
		st.phase_left = 100000.0
		_step_sim(sim)
		if orc.slow > 0.0:
			spell = true
		for s in st.shots.values():
			var shot: GameState.Shot = s
			if shot.foe:
				continue
			if shot.kind == "bolt":
				bolts += 1
			elif shot.kind == "frost" or shot.kind == "fireball":
				spell = true
	return tower.tier == 2 and bolts == 0 and spell


## Под вечер доклад: с дозорным — стороны и фракция как у wave; без дозора — только фракция.
func _scout_report() -> bool:
	var with_ok := _scout_report_case(true)
	var bare_ok := _scout_report_case(false)
	print("  доклад дозора: с постом %d, без поста %d" % [1 if with_ok else 0, 1 if bare_ok else 0])
	return with_ok and bare_ok


func _scout_report_case(with_post: bool) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	st.day = 1
	st.phase = "day"
	sim._scout_done = false
	if with_post:
		var tower := _watch_build(st)
		if tower == null or not _bow_fill(sim, st):
			return false
		var man: GameState.Soldier = null
		for u in _bow_archers(st):
			man = u
			break
		if man == null:
			return false
		tower.post = 1
		sim._bind_crew(tower, man)
		_watch_put(sim, tower, man)
		if not st.on_post(man):
			return false
	st.phase_left = Defs.SCOUT_REPORT + Defs.TICK
	sim.events.clear()
	var scout: Array = []
	for _i in 8:
		sim.tick(Defs.TICK)
		for ev in sim.events:
			if ev[0] == "scout":
				scout = ev
		sim.events.clear()
		if not scout.is_empty():
			break
	if scout.is_empty():
		return false
	var faction := String(scout[1])
	var dirs: Array = scout[2]
	var omen := String(scout[3])
	var plan: Dictionary = Defs.NIGHT_PLAN[0]
	var want_fac := String(plan["faction"])
	if faction != want_fac:
		return false
	if with_post:
		var want_dirs: Array = sim._night_bases(want_fac)
		if dirs.size() != want_dirs.size():
			return false
		for i in dirs.size():
			if int(dirs[i]) != int(want_dirs[i]):
				return false
		if omen == "":
			return false
		# Ночь с тем же rng-состоянием: стороны и фракция совпадут с докладом.
		sim.events.clear()
		sim._start_night()
		var wave: Array = []
		for ev in sim.events:
			if ev[0] == "wave":
				wave = ev
		if wave.is_empty():
			return false
		if String(wave[1]) != faction:
			return false
		var wdirs: Array = wave[2]
		if wdirs.size() != dirs.size():
			return false
		for i in dirs.size():
			if int(wdirs[i]) != int(dirs[i]):
				return false
	else:
		if not dirs.is_empty() or omen != "":
			return false
	return true


# ---------- обзор: автобой стреляет только по видимому ----------

func _sight_find(src: PackedVector3Array, x: float, z: float, radius: float) -> bool:
	for i in src.size():
		var s := src[i]
		if absf(s.z - radius) > 0.05:
			continue
		if Vector2(s.x - x, s.y - z).length() <= 0.08:
			return true
	return false


func _sight_same(a: PackedVector3Array, b: PackedVector3Array) -> bool:
	if a.size() != b.size():
		return false
	var used := {}
	for i in a.size():
		var s := a[i]
		var found := false
		for j in b.size():
			if used.has(j):
				continue
			var t := b[j]
			if absf(s.z - t.z) <= 0.02 and Vector2(s.x - t.x, s.y - t.y).length() <= 0.05:
				used[j] = true
				found = true
				break
		if not found:
			return false
	return true


func _sight_bit(on: bool) -> int:
	return 1 if on else 0


## Солдат даёт круг, погибший и спрятанный — нет, сырая вышка — нет, целая — да, башни замка — да.
## После событий строений и снимка подвижных список тот же.
func _sight_sources() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(0.0, 0.0, 8.0)
	h.mount = -1
	h.alive = true
	var sword := _of_kind(st, "barracks_sword")
	var hut := _of_kind(st, "hut")
	var man := sim._spawn_soldier(sword, "swordsman")
	man.pos = Vector3(40.0, 0.0, 12.0)
	man.alive = true
	man.hidden = false
	var dead := sim._spawn_soldier(sword, "swordsman")
	dead.pos = Vector3(48.0, 0.0, -16.0)
	dead.alive = false
	dead.hp = 0.0
	dead.hidden = false
	var ghost := sim._spawn_soldier(hut, "worker")
	ghost.pos = Vector3(-64.0, 0.0, -8.0)
	ghost.alive = true
	ghost.hidden = true
	var built: GameState.Struct = null
	var raw: GameState.Struct = null
	for s in st.structs:
		if s.kind != "watchtower":
			continue
		if built == null:
			s.built = true
			s.hp = s.max_hp
			s.blocks = true
			built = s
		elif raw == null:
			raw = s
			break
	var day := st.sight_sources(0.0)
	var soldier_ok := _sight_find(day, man.pos.x, man.pos.z, Defs.SOLDIER_SIGHT)
	var dead_ok := not _sight_find(day, dead.pos.x, dead.pos.z, Defs.SOLDIER_SIGHT)
	var hide_ok := not _sight_find(day, ghost.pos.x, ghost.pos.z, Defs.SOLDIER_SIGHT)
	var raw_ok := raw != null and not _sight_find(day, raw.pos.x, raw.pos.z, Defs.WATCH_SIGHT)
	var watch_ok := built != null and _sight_find(day, built.pos.x, built.pos.z, Defs.WATCH_SIGHT)
	var towers := 0
	var towers_ok := true
	for s in st.structs:
		if s.kind != "tower" and s.kind != "gatetower":
			continue
		towers += 1
		if not _sight_find(day, s.pos.x, s.pos.z, Defs.TOWER_SIGHT):
			towers_ok = false
	var hero_ok := _sight_find(day, h.pos.x, h.pos.z, Defs.HERO_SIGHT_DAY)
	var castle_ok := _sight_find(day, 0.0, 0.0, Defs.CASTLE_SIGHT_DAY)
	var night := st.sight_sources(1.0)
	var night_ok := _sight_find(night, h.pos.x, h.pos.z, Defs.HERO_SIGHT_NIGHT) and _sight_find(night, 0.0, 0.0, Defs.CASTLE_SIGHT_NIGHT)
	var gate := _struct_near(st, "gatetower", Vector3(-4.0, 0.0, Defs.WALL))
	h.mount = gate.id
	var mounted := st.sight_sources(0.0)
	var mount_ok := _sight_find(mounted, h.pos.x, h.pos.z, Defs.HERO_SIGHT_DAY * Defs.HERO_SIGHT_MOUNT)
	var fresh := GameState.new(WorldMap.new(7))
	for s in st.structs:
		fresh.apply(st.struct_event(s))
	for packet in st.pack_dynamic():
		fresh.unpack_dynamic(packet, 1)
	var net_ok := _sight_same(st.sight_sources(0.0), fresh.sight_sources(0.0)) and _sight_same(st.sight_sources(1.0), fresh.sight_sources(1.0))
	print("  обзор: солдат %d, мёртвый %d, спрятан %d, сырая вышка %d, вышка %d, башни %d/%d, герой %d, замок %d, ночь %d, у орудия %d, сеть %d" % [_sight_bit(soldier_ok), _sight_bit(dead_ok), _sight_bit(hide_ok), _sight_bit(raw_ok), _sight_bit(watch_ok), _sight_bit(towers_ok), towers, _sight_bit(hero_ok), _sight_bit(castle_ok), _sight_bit(night_ok), _sight_bit(mount_ok), _sight_bit(net_ok)])
	return soldier_ok and dead_ok and hide_ok and raw_ok and watch_ok and towers_ok and towers == 6 and hero_ok and castle_ok and night_ok and mount_ok and net_ok


func _sight_night(st: GameState) -> void:
	st.phase = "night"
	st.night_time = 1.0
	st.phase_left = 1000.0


func _sight_crew(weapon: String) -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	if not _bow_fill(sim, st):
		return {}
	var tower := _crew_gate(st, weapon)
	if tower == null:
		return {}
	_crew_hero_at(st, h, tower)
	_sight_night(st)
	sim.command(1, ["crew"])
	var man: GameState.Soldier = null
	for u in _bow_archers(st):
		var a: GameState.Soldier = u
		if a.crew == tower.id:
			man = a
			break
	if man != null:
		man.pos = Vector3(tower.pos.x, tower.top, tower.pos.z)
		man.attack_t = -1.0
		man.cd = 0.0
	return {"st": st, "sim": sim, "h": h, "tower": tower, "man": man}


func _sight_perch(man: GameState.Soldier, tower: GameState.Struct) -> void:
	if man == null or tower == null:
		return
	man.pos = Vector3(tower.pos.x, tower.top, tower.pos.z)
	man.alive = true


## Враг на открытой линии в дальности, но дальше кругов замка и башен.
func _sight_field(tower: GameState.Struct, dist: float) -> Vector3:
	return Vector3(tower.pos.x, 0.0, tower.pos.z + dist)


func _sight_raise(s: GameState.Struct) -> void:
	s.built = true
	s.hp = s.max_hp
	s.blocks = true


## Баллиста расчёта молчит, пока враг вне обзора. Построенная рядом вышка — и болт долетает.
func _sight_bolt() -> bool:
	var pack := _sight_crew("ballista")
	var sim: Sim = pack.get("sim")
	var st: GameState = pack.get("st")
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if sim == null or tower == null or man == null:
		print("  обзор, баллиста: вслепую выстрелов -1 урон -1, с вышкой выстрелов -1 урон -1, вне 0")
		return false
	var at := _sight_field(tower, 36.0)
	var orc := _plant(sim, "orc", at)
	orc.max_hp = 800.0
	orc.hp = 800.0
	var outside := not st.sight_at(at.x, at.z, 1.0)
	var blind := 0
	var steps := int(round(20.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, at)
		_sight_perch(man, tower)
		_sight_night(st)
		blind += _tick_count_fire(sim, tower.id)
	var blind_hurt := 800.0 - orc.hp
	var watch := _struct_near(st, "watchtower", Vector3(1.0, 0.0, 59.0))
	_sight_raise(watch)
	orc.hp = 800.0
	orc.alive = true
	tower.cd = 0.0
	var open := 0
	var seen := st.sight_at(at.x, at.z, 1.0)
	for _i in int(round(8.0 / Defs.TICK)):
		_hold_enemy(st, orc, at)
		_sight_perch(man, tower)
		_sight_night(st)
		open += _tick_count_fire(sim, tower.id)
	var open_hurt := 800.0 - orc.hp
	print("  обзор, баллиста: вслепую выстрелов %d урон %.0f, с вышкой выстрелов %d урон %.0f, вне %d видит %d" % [blind, blind_hurt, open, open_hurt, _sight_bit(outside), _sight_bit(seen)])
	return outside and blind == 0 and blind_hurt == 0.0 and seen and open > 0 and open_hurt > 0.0


## Катапульта не считает врагов вне обзора: куча в темноте не перетягивает выстрел у одного в круге солдата.
func _sight_stone() -> bool:
	var pack := _sight_crew("catapult")
	var sim: Sim = pack.get("sim")
	var st: GameState = pack.get("st")
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if sim == null or tower == null or man == null:
		print("  обзор, катапульта: вслепую выстрелов -1 урон -1/-1, с солдатом выстрелов -1 урон -1/-1")
		return false
	var at := _sight_field(tower, 36.0)
	var lone := _plant(sim, "orc", at)
	lone.max_hp = 800.0
	lone.hp = 800.0
	var crowd_at := _sight_field(tower, 58.0)
	var crowd: Array[GameState.Enemy] = []
	for i in 4:
		var ang := TAU * float(i) / 4.0
		var p := crowd_at + Vector3(cos(ang) * 1.1, 0.0, sin(ang) * 1.1)
		var e := _plant(sim, "orc", p)
		e.max_hp = 800.0
		e.hp = 800.0
		crowd.append(e)
	var outside := not st.sight_at(at.x, at.z, 1.0) and not st.sight_at(crowd_at.x, crowd_at.z, 1.0)
	var blind := 0
	for _i in int(round(20.0 / Defs.TICK)):
		_hold_enemy(st, lone, at)
		for i in crowd.size():
			var ang := TAU * float(i) / 4.0
			_hold_enemy(st, crowd[i], crowd_at + Vector3(cos(ang) * 1.1, 0.0, sin(ang) * 1.1))
		_sight_perch(man, tower)
		_sight_night(st)
		blind += _tick_count_fire(sim, tower.id)
	var blind_lone := 800.0 - lone.hp
	var blind_crowd := 0.0
	for e in crowd:
		blind_crowd += 800.0 - e.hp
	var yard := _army_arm(st)
	var spot := sim._spawn_soldier(yard, "swordsman")
	var spot_at := Vector3(at.x + 12.0, 0.0, at.z)
	spot.pos = Vector3(spot_at.x, st.ground(spot_at.x, spot_at.z), spot_at.z)
	spot.alive = true
	spot.hidden = false
	lone.hp = 800.0
	lone.alive = true
	for e in crowd:
		e.hp = 800.0
		e.alive = true
	tower.cd = 0.0
	var open := 0
	var seen_lone := false
	var seen_crowd := false
	for _i in int(round(12.0 / Defs.TICK)):
		_hold_enemy(st, lone, at)
		for i in crowd.size():
			var ang := TAU * float(i) / 4.0
			_hold_enemy(st, crowd[i], crowd_at + Vector3(cos(ang) * 1.1, 0.0, sin(ang) * 1.1))
		spot.pos = Vector3(spot_at.x, st.ground(spot_at.x, spot_at.z), spot_at.z)
		spot.alive = true
		spot.attack_t = -1.0
		spot.cd = 5.0
		_sight_perch(man, tower)
		_sight_night(st)
		seen_lone = st.sight_at(at.x, at.z, 1.0)
		seen_crowd = st.sight_at(crowd_at.x, crowd_at.z, 1.0)
		open += _tick_count_fire(sim, tower.id)
	var open_lone := 800.0 - lone.hp
	var open_crowd := 0.0
	for e in crowd:
		open_crowd += 800.0 - e.hp
	print("  обзор, катапульта: вслепую выстрелов %d урон %.0f/%.0f, с солдатом выстрелов %d урон %.0f/%.0f, вне %d видит %d/%d" % [blind, blind_lone, blind_crowd, open, open_lone, open_crowd, _sight_bit(outside), _sight_bit(seen_lone), _sight_bit(seen_crowd)])
	return outside and blind == 0 and blind_lone == 0.0 and blind_crowd == 0.0 and seen_lone and not seen_crowd and open > 0 and open_lone > 0.0 and open_crowd == 0.0


## Лучник с дальней точки: в дальности лука, но вне своего круга — урона нет. Ближе — есть.
func _sight_archers() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _bow_arm(st)
	if yard == null:
		print("  обзор, лучники: вне -1, в зоне -1")
		return false
	var man := sim._spawn_soldier(yard, "archer")
	var post := Vector3(-72.0, 0.0, 8.0)
	post.y = st.ground(post.x, post.z)
	man.home = -1
	man.crew = -1
	man.slot = post
	man.pos = post
	man.alive = true
	var far_at := Vector3(post.x, 0.0, post.z + 20.0)
	var orc := _plant(sim, "orc", far_at)
	orc.max_hp = 200.0
	orc.hp = 200.0
	var outside := not st.sight_at(far_at.x, far_at.z, 1.0)
	for _i in int(round(8.0 / Defs.TICK)):
		_hold_enemy(st, orc, far_at)
		man.pos = post
		man.alive = true
		man.home = -1
		_sight_night(st)
		_step_sim(sim)
	var far_hurt := 200.0 - orc.hp
	var near_at := Vector3(post.x, 0.0, post.z + 10.0)
	orc.hp = 200.0
	orc.alive = true
	man.cd = 0.0
	man.attack_t = -1.0
	man.target = -1
	var inside := false
	for _i in int(round(8.0 / Defs.TICK)):
		_hold_enemy(st, orc, near_at)
		man.pos = post
		man.alive = true
		man.home = -1
		_sight_night(st)
		inside = st.sight_at(near_at.x, near_at.z, 1.0)
		_step_sim(sim)
	var near_hurt := 200.0 - orc.hp
	print("  обзор, лучники: вне %.0f, в зоне %.0f, флаги %d/%d" % [far_hurt, near_hurt, _sight_bit(outside), _sight_bit(inside)])
	return outside and far_hurt == 0.0 and inside and near_hurt > 0.0


## Герой у орудия бьёт точку вне обзора: выстрел есть, враг теряет здоровье.
func _sight_hero() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _struct_near(st, "gatetower", Vector3(-4.0, 0.0, Defs.WALL))
	tower.user = h.id
	h.mount = tower.id
	h.alive = true
	h.pos = Vector3(tower.pos.x, st.ground(tower.pos.x, tower.pos.z - 4.0), tower.pos.z - 4.0)
	_sight_night(st)
	var at := _sight_field(tower, 55.0)
	var orc := _plant(sim, "orc", at)
	var full := orc.hp
	var outside := not st.sight_at(at.x, at.z, 1.0)
	sim.command(1, ["fire", orc.pos])
	var fired := 0
	for ev in sim.events:
		var row: Array = ev
		if row.size() > 1 and String(row[0]) == "fire" and int(row[1]) == tower.id:
			fired += 1
	_fly_shots(sim, 2.0)
	var hurt := full - orc.hp
	print("  обзор, герой: вне %d, выстрел %d, урон %.0f" % [_sight_bit(outside), fired, hurt])
	return outside and fired > 0 and hurt > 0.0


# ---------- хижина и работяги ----------

func _worker_world() -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	return {"st": st, "sim": sim, "hut": _of_kind(st, "hut"), "hero": st.heroes[1]}


func _worker_list(st: GameState) -> Array:
	var out: Array = []
	for u in _army_living(st):
		if String(u.kind) == "worker":
			out.append(u)
	return out


func _worker_fail(line: String) -> bool:
	print(line)
	return false


## Вторая героиня разведала место у дальней рощи, первая осталась у склада.
func _haul_site(sim: Sim, side: int = 1) -> GameState.Struct:
	var st := sim.st
	var main := _of_kind(st, "storehouse")
	var h: GameState.Hero = st.heroes[1]
	if not main.built:
		st.stock["wood"] = 1000
		st.stock["stone"] = 1000
		st.stock["iron"] = 1000
		h.pos = main.pos + Vector3(0, 0, 4)
		sim.command(1, ["use"])
		sim.command(1, ["storehouse_up"])
		if not main.alive() or main.tier != 2:
			return null
		sim.add_hero(2)
	for n in st.nodes:
		if side == 0:
			if n.kind != "iron":
				continue
		elif n.kind != "tree" or n.pos.z < 65 or n.pos.z > 110 or n.pos.x * side < 30 or n.pos.x * side > 70:
			continue
		if sim._worker_camp(n):
			continue
		for off: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var p := n.pos + off * 6.0
			var cell := WorldMap.cell_of(p.x, p.z)
			var at := WorldMap.cell_center(cell)
			if not st.hero_fits(at.x, at.z) or st.block[cell] != 0:
				continue
			st.heroes[2].pos = n.pos
			var before := st.structs.size()
			sim.command(1, ["depot", at])
			if st.structs.size() > before:
				sim._rebuild_fields()
				return st.structs.back()
	return null


func _haul_driver(st: GameState, depot: GameState.Struct) -> GameState.Soldier:
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and u.kind == "worker" and u.depot_id == depot.id:
			return u
	return null


func _depot_workers() -> bool:
	var pack := _worker_world()
	var sim: Sim = pack.sim
	var st := sim.st
	sim.fill_hut()
	var depot := _haul_site(sim)
	if depot == null:
		return _worker_fail("  Не удалось поставить мини-склад у леса")
	var u: GameState.Soldier = _worker_list(st)[0]
	var before := st.stock.duplicate()
	sim._worker_claim(u)
	if u.node_id < 0 or _xy(st.nodes[u.node_id].pos, depot.pos) > Defs.DEPOT_WORK_RADIUS:
		return _worker_fail("  Рабочий не выбрал дальнюю рощу")
	for i in int(90.0 / Defs.TICK):
		st.time += Defs.TICK
		sim._move_worker(u, Defs.TICK)
		if depot.depot_wood > 0:
			break
	if depot.depot_wood <= 0 or st.stock != before or u.carry_n != 0:
		return _worker_fail("  Древесина не сдана у рощи, занятие %s, место %s" % [u.job, u.pos])
	var copy := GameState.new(st.map)
	copy.unpack_full(st.pack_full())
	u.job = "haul"
	u.carry_res = "stone"
	u.carry_n = 5
	sim.events.clear()
	for i in 60:
		st.time += Defs.TICK
		sim._move_worker(u, Defs.TICK)
		if u.carry_n == 0:
			break
	for ev in sim.events:
		if ev[0] == "struct":
			copy.apply(ev)
	print("  Мини-склад в %s, дерево %d, камень %d" % [depot.pos, depot.depot_wood, depot.depot_stone])
	if depot.depot_stone != 5 or copy.structs[depot.id].depot_stone != 5 or st.stock != before:
		return false
	u.job = "haul"
	u.carry_res = "crystal"
	u.carry_n = 4
	for i in int(90.0 / Defs.TICK):
		st.time += Defs.TICK
		sim._move_worker(u, Defs.TICK)
		if u.carry_n == 0:
			break
	return st.stock.crystal == before.crystal + 4 and depot.depot_stone == 5


func _depot_iron() -> bool:
	var pack := _worker_world()
	var sim: Sim = pack.sim
	var st := sim.st
	sim.fill_hut()
	if st.hut_mode_names().has(Defs.HUT_IRON):
		return false
	var depot := _haul_site(sim, 0)
	if depot == null:
		return _worker_fail("  Не удалось поставить мини-склад у жилы")
	var hut: GameState.Struct = pack.hut
	hut.mode = st.hut_mode_names().find(Defs.HUT_IRON)
	if hut.mode < 0:
		return _worker_fail("  В хижине не появилось железо у мини-склада")
	# У жилы убираем только конкурирующие местные цели. У замка их по-прежнему много.
	for node in st.nodes:
		if node.kind in ["tree", "stone", "rock"] and _xy(node.pos, depot.pos) <= Defs.DEPOT_WORK_RADIUS:
			sim._emit(["node", node.id, 0])
	sim._rebuild_fields()
	var u: GameState.Soldier = _worker_list(st)[0]
	for mode in ["камень", "камень и дерево", "все ресурсы"]:
		hut.mode = st.hut_mode_names().find(mode)
		st.stock.wood = 100
		st.stock.stone = 100
		st.stock.iron = 0
		st.time += Defs.TICK
		sim._worker_claim(u)
		var ore := u.node_id >= 0 and st.nodes[u.node_id].kind == "iron"
		if ore != (mode == "все ресурсы"):
			return _worker_fail("  Неверный выбор железа в режиме «%s»" % mode)
	hut.mode = st.hut_mode_names().find(Defs.HUT_IRON)
	st.time += Defs.TICK
	var before := st.stock.duplicate()
	var left := _iron_left(st)
	sim._worker_claim(u)
	if u.node_id < 0 or st.nodes[u.node_id].kind != "iron" or _xy(st.nodes[u.node_id].pos, depot.pos) > Defs.DEPOT_WORK_RADIUS:
		return false
	for i in int(120.0 / Defs.TICK):
		st.time += Defs.TICK
		sim._move_worker(u, Defs.TICK)
		if depot.depot_iron > 0:
			break
	print("  Жила у %s, добыто %d железа, рабочий в %s" % [depot.pos, depot.depot_iron, u.pos])
	return depot.depot_iron > 0 and depot.depot_iron == (left - _iron_left(st)) * int(Defs.NODES.iron.gain) and st.stock == before


func _depot_cart() -> bool:
	var pack := _worker_world()
	var sim: Sim = pack.sim
	var st := sim.st
	sim.fill_hut()
	var depot := _haul_site(sim)
	if depot == null:
		return false
	sim._tick_barracks(float(Defs.STRUCT.hut.every))
	var u := _haul_driver(st, depot)
	if u == null:
		return _worker_fail("  Нет возчика для рейса")
	var main := _of_kind(st, "storehouse")
	# Непрерывная рубка не должна навсегда задержать руду и камень.
	depot.depot_wood = 90
	depot.depot_stone = 10
	depot.depot_iron = 8
	Sim.DepotHaul._load(sim, u, depot)
	if u.cart_wood != 12 or u.cart_stone != 10 or u.cart_iron != 8 or depot.depot_wood != 78:
		return _worker_fail("  Древесина вытеснила другой груз из повозки")
	Sim.DepotHaul._empty(u)
	var before := st.stock.duplicate()
	depot.depot_wood = 11
	depot.depot_iron = 6
	depot.depot_stone = 9
	for i in int(90.0 / Defs.TICK):
		st.time += Defs.TICK
		sim._move_worker(u, Defs.TICK)
		if _xy(u.pos, depot.pos) <= Defs.REACH:
			break
	st.time += Defs.TICK
	sim._move_worker(u, Defs.TICK)
	if _xy(u.pos, depot.pos) > Defs.REACH or depot.depot_wood != 11 or depot.depot_stone != 9 or depot.depot_iron != 6:
		return _worker_fail("  Возчик не дождался полной телеги у склада, место %s" % u.pos)
	depot.depot_iron += 8
	main.hp = 0.0
	sim._move_worker(u, Defs.TICK)
	main.hp = main.max_hp
	depot.hp = 0.0
	sim._move_worker(u, Defs.TICK)
	if depot.depot_wood + depot.depot_stone + depot.depot_iron != 34:
		return _worker_fail("  Забрали груз при разрушенном складе")
	depot.hp = depot.max_hp
	for i in int(90.0 / Defs.TICK):
		st.time += Defs.TICK
		sim._move_worker(u, Defs.TICK)
		if u.cart_wood + u.cart_stone + u.cart_iron > 0:
			break
	if u.cart_wood + u.cart_stone + u.cart_iron != 30 or st.stock != before or depot.depot_wood + depot.depot_stone + depot.depot_iron != 4:
		return _worker_fail("  Телега должна забрать ровно 30 без начисления в пути")
	var copy := GameState.new(st.map)
	copy.unpack_full(st.pack_full())
	var mirror: GameState.Soldier = copy.soldiers[u.id]
	if mirror.depot_id != depot.id or mirror.cart_wood != u.cart_wood or mirror.cart_stone != u.cart_stone or mirror.cart_iron != u.cart_iron or u.cart_iron <= 0:
		return false
	main.hp = 0.0
	for i in int(65.0 / Defs.TICK):
		st.time += Defs.TICK
		sim._move_worker(u, Defs.TICK)
	if st.stock != before or u.cart_wood + u.cart_stone + u.cart_iron != 30:
		return _worker_fail("  Груз не дождался восстановления склада")
	main.hp = main.max_hp
	var delivered := false
	for i in int(100.0 / Defs.TICK):
		st.time += Defs.TICK
		sim._move_worker(u, Defs.TICK)
		if not delivered and st.stock != before:
			if _xy(u.pos, main.pos) > Defs.REACH or not st.inside_walls(u.pos):
				return _worker_fail("  Груз зачислен до прибытия к главному складу")
			delivered = true
		if delivered and _xy(u.pos, depot.pos) <= Defs.REACH:
			break
	if st.stock.wood + st.stock.stone + st.stock.iron != before.wood + before.stone + before.iron + 30 or _xy(u.pos, depot.pos) > Defs.REACH:
		return _worker_fail("  Нет обратного рейса после ремонта, место %s" % u.pos)
	st.phase_left = Defs.BELL_BEFORE
	for i in int(90.0 / Defs.TICK):
		st.time += Defs.TICK
		sim._move_worker(u, Defs.TICK)
		if i == 1:
			for part in st.pack_dynamic():
				copy.unpack_dynamic(part, -1)
			if mirror.cart_wood + mirror.cart_stone + mirror.cart_iron != 4:
				return _worker_fail("  В снимке пропал вечерний груз")
			st.phase = "night"
		if u.hidden:
			break
	for part in st.pack_dynamic():
		copy.unpack_dynamic(part, -1)
	print("  Вечер, доставлено %d дерева, %d камня и %d железа, в укрытии %s" % [st.stock.wood - before.wood, st.stock.stone - before.stone, st.stock.iron - before.iron, u.hidden])
	var exact: bool = st.stock.wood == before.wood + 11 and st.stock.stone == before.stone + 9 and st.stock.iron == before.iron + 14
	var empty := depot.depot_wood + depot.depot_stone + depot.depot_iron == 0 and u.cart_wood + u.cart_stone + u.cart_iron == 0
	return exact and empty and u.hidden and mirror.hidden and mirror.cart_wood + mirror.cart_stone + mirror.cart_iron == 0


func _depot_replace() -> bool:
	var pack := _worker_world()
	var sim: Sim = pack.sim
	var st := sim.st
	var hut: GameState.Struct = pack.hut
	sim.fill_hut()
	var depot := _haul_site(sim)
	var second := _haul_site(sim, -1)
	if depot == null or second == null:
		return false
	var every := float(Defs.STRUCT.hut.every)
	hut.hp = 0.0
	sim._tick_barracks(every)
	hut.hp = hut.max_hp
	sim._tick_barracks(every * 0.5)
	if _worker_list(st).size() != st.train_cap(hut):
		return false
	for i in 4:
		sim._tick_barracks(every)
	var u := _haul_driver(st, depot)
	if u == null or _haul_driver(st, second) == null or _worker_list(st).size() != st.train_cap(hut) + 2:
		return _worker_fail("  Нужно по одному возчику на каждый склад сверх мест хижины")
	if st.soldiers_alive(hut.id) != st.train_cap(hut) or sim._worker_fix_cap() != 2:
		return false
	u.cart_wood = 11
	u.cart_stone = 15
	u.cart_iron = 4
	depot.hp = 0.0
	sim._damage_soldier(u, u.hp)
	sim._tick_barracks(every)
	if depot.depot_wood != 11 or depot.depot_stone != 15 or depot.depot_iron != 4 or _haul_driver(st, depot) != null:
		return false
	depot.hp = depot.max_hp
	st.phase = "night"
	sim._tick_barracks(every)
	if _haul_driver(st, depot) != null:
		return false
	st.phase = "day"
	sim._tick_barracks(every)
	var fresh := _haul_driver(st, depot)
	print("  После гибели возчика всего живых %d, обычных %d" % [_worker_list(st).size(), st.soldiers_alive(hut.id)])
	return fresh != null and fresh != u and fresh.cart_wood + fresh.cart_stone + fresh.cart_iron == 0 and _worker_list(st).size() == st.train_cap(hut) + 2


## Хижина построена, склад полон — ровно трое, и списано по цене, без добычи в этот счёт.
func _worker_produce() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, производство: живых 0 (ждали 3), ещё 0, дерево −0 (ждали 24), камень 0")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	st.stock = {"wood": 200, "stone": 100, "iron": 0, "crystal": 0}
	for n in st.nodes:
		n.left = 0
	hero.pos = hut.pos
	sim.command(1, ["use"])
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	var every := float(Defs.STRUCT["hut"]["every"])
	var cap := int(Defs.STRUCT["hut"]["cap"])
	var cost := int(Defs.SOLDIERS["worker"]["cost"]["wood"])
	_army_ticks(sim, every * float(cap) + 0.4)
	var n := _worker_list(st).size()
	_army_ticks(sim, every + 0.4)
	var later := _worker_list(st).size()
	var wood := wood0 - int(st.stock["wood"])
	var stone := stone0 - int(st.stock["stone"])
	print("  работяги, производство: живых %d (ждали %d), ещё %d, дерево −%d (ждали %d), камень %d" % [n, cap, later, wood, cost * cap, stone])
	return hut.built and n == cap and later == cap and wood == cost * cap and stone == 0


## Режим «дерево»: на склад приходит дерево, камень нет, срубленное перестаёт быть преградой.
func _worker_wood() -> bool:
	var pack := _worker_world()
	if pack["hut"] == null:
		return _worker_fail("  работяги, дерево: склад +0, камень +0, срублено 0, всё ещё преграда 0")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	var spot := Vector3.ZERO
	var aim := Vector3.ZERO
	var spot_t := -1.0
	var spot_d := 1.0e9
	var steps := int(round(70.0 / Defs.TICK))
	for i in steps:
		sim.tick(Defs.TICK)
		sim.events.clear()
		var t := float(i) * Defs.TICK
		for u in _worker_list(st):
			var id := int(u.node_id)
			if id < 0 or id >= st.nodes.size():
				continue
			var node: Vector3 = st.nodes[id].pos
			var gap := _xy(u.pos, node)
			if gap > Defs.GATHER_REACH + 0.6:
				continue
			var dd := absf(t - 40.0)
			if spot_t >= 0.0 and dd >= spot_d:
				continue
			spot_d = dd
			spot_t = t
			spot = u.pos
			aim = node
	var fell := 0
	var blocked := 0
	for n in st.nodes:
		if String(n.kind) != "tree" or int(n.left) > 0:
			continue
		fell += 1
		if st.node_blocks(WorldMap.cell_of(n.pos.x, n.pos.z)):
			blocked += 1
	var wood := int(st.stock["wood"]) - wood0
	var stone := int(st.stock["stone"]) - stone0
	print("  работяги, дерево: склад %+d, камень %+d, срублено %d, всё ещё преграда %d, кадр %.0f,%.0f цель %.0f,%.0f в %.0f с" % [wood, stone, fell, blocked, spot.x, spot.z, aim.x, aim.z, spot_t])
	return wood > 0 and stone == 0 and fell > 0 and blocked == 0


## Режим «камень»: на склад приходит камень, дерево нет.
func _worker_stone() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, камень: камень +0, дерево +0")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	sim.fill_hut()
	hero.pos = hut.pos + Vector3(0, 0, 4)
	sim.command(1, ["use"])
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	_army_ticks(sim, 70.0)
	var wood := int(st.stock["wood"]) - wood0
	var stone := int(st.stock["stone"]) - stone0
	print("  работяги, камень: камень %+d, дерево %+d" % [stone, wood])
	return hut.mode == 1 and stone > 0 and wood == 0


## «Поровну» и камня на складе меньше — вышедший идёт за камнем.
func _worker_even() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, поровну: за камнем 0, за деревом 0, без цели 0")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	sim.fill_hut()
	hero.pos = hut.pos + Vector3(0, 0, 4)
	sim.command(1, ["use"])
	sim.command(1, ["use"])
	st.stock["wood"] = 80
	st.stock["stone"] = 5
	_army_ticks(sim, 4.0)
	var stone_n := 0
	var wood_n := 0
	var none := 0
	for u in _worker_list(st):
		var id := int(u.node_id)
		if id < 0 or id >= st.nodes.size():
			none += 1
			continue
		var res := String(Defs.NODES[st.nodes[id].kind]["res"])
		if res == "stone":
			stone_n += 1
		elif res == "wood":
			wood_n += 1
	print("  работяги, поровну: за камнем %d, за деревом %d, без цели %d" % [stone_n, wood_n, none])
	return hut.mode == 2 and stone_n == _worker_list(st).size() and wood_n == 0 and none == 0


## Режим «все ресурсы»: каждого на складе больше 50 — работяги делятся между деревом
## и камнем поровну. Дерева меньше 50 — все уходят за деревом, пока нехватка не закрыта.
func _worker_all() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, все ресурсы: нет хижины")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	sim.fill_hut()
	st.phase_left = 100000.0
	hero.pos = hut.pos + Vector3(0, 0, 4)
	for _i in 3:
		sim.command(1, ["use"])
	if hut.mode != 3:
		return _worker_fail("  работяги, все ресурсы: режим %d вместо 3" % int(hut.mode))
	st.stock["wood"] = 200
	st.stock["stone"] = 200
	_army_ticks(sim, 4.0)
	var even := _worker_res_count(st)
	# Нехватка дерева: следующие выходы все за ним. Сначала ждём, пока доработают цели,
	# взятые до смены склада (путь до дальней залежи длинный), потом мерим окно:
	# каждый обязан побывать за деревом, за камнем — никто.
	# Нехватку держим принудительно: иначе сданные носилки закроют её и режим сравняется.
	st.stock["wood"] = 10
	var settle := 0.0
	while settle < 60.0:
		_army_ticks(sim, 1.0)
		st.stock["wood"] = 10
		settle += 1.0
		if _worker_res_count(st).y == 0:
			break
	var seen_wood := {}
	var seen_stone := {}
	for _i in 30:
		_army_ticks(sim, 0.5)
		st.stock["wood"] = 10
		for u in _worker_list(st):
			var id := int(u.node_id)
			if id < 0 or id >= st.nodes.size():
				continue
			var res := String(Defs.NODES[st.nodes[id].kind]["res"])
			if res == "wood":
				seen_wood[int(u.id)] = true
			elif res == "stone":
				seen_stone[int(u.id)] = true
	var crew := _worker_list(st).size()
	print("  работяги, все ресурсы: поровну %d/%d, при нехватке за деревом %d/%d, за камнем %d" % [even.x, even.y, seen_wood.size(), crew, seen_stone.size()])
	var even_ok := even.x >= 1 and even.y >= 1
	return hut.mode == 3 and even_ok and seen_wood.size() == crew and crew > 0 and seen_stone.is_empty()


## Кто за каким ресурсом: x — за деревом, y — за камнем.
func _worker_res_count(st: GameState) -> Vector2i:
	var wood_n := 0
	var stone_n := 0
	for u in _worker_list(st):
		var id := int(u.node_id)
		if id < 0 or id >= st.nodes.size():
			continue
		var res := String(Defs.NODES[st.nodes[id].kind]["res"])
		if res == "wood":
			wood_n += 1
		elif res == "stone":
			stone_n += 1
	return Vector2i(wood_n, stone_n)


## Четыре нажатия E у хижины проходят круг: дерево, камень, камень и дерево, все ресурсы.
## Режим виден в событии и в полном снимке.
func _worker_mode() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, режим: нет, событие -1, полный -1, подсказка 0")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	st.stock = {"wood": 200, "stone": 100, "iron": 0, "crystal": 0}
	hero.pos = hut.pos
	sim.command(1, ["use"])
	hero.pos = hut.pos + Vector3(0, 0, 4)
	var seq := ""
	var ev_mode := -1
	for _i in 4:
		sim.events.clear()
		sim.command(1, ["use"])
		seq += str(int(hut.mode))
		for ev in sim.events:
			if String(ev[0]) == "struct" and int(ev[1]) == hut.id and ev.size() > 12:
				ev_mode = int(ev[12])
	var full := st.pack_full()
	var fresh := GameState.new(WorldMap.new(7))
	fresh.unpack_full(full)
	var back := _of_kind(fresh, "hut")
	var full_mode := int(back.mode) if back != null else -1
	var text := ""
	var opt: Dictionary = st.options_for(hero).get("use", {})
	if not opt.is_empty():
		text = String(opt["text"])
	var hinted := 1 if text.find("дерево") >= 0 and text.find("работяг") >= 0 else 0
	print("  работяги, режим: %s, событие %d, полный %d, подсказка %d" % [seq, ev_mode, full_mode, hinted])
	var paths := _worker_paths(sim)
	return hut.built and seq == "1230" and ev_mode == 0 and full_mode == 0 and hinted == 1 and paths


## С хижиной и северными воротами к камню души по-прежнему есть дорога.
func _worker_paths(sim: Sim) -> bool:
	var st := sim.st
	sim.open_gate_cuts()
	_army_ticks(sim, 0.4)
	var price: Array[int] = []
	var names: Array[String] = []
	for i in Defs.SPAWNS.size():
		var p: Vector3 = Defs.SPAWNS[i]
		if p.z > -40.0:
			continue
		var cost := int(sim._field[WorldMap.cell_of(p.x, p.z)])
		price.append(cost)
		names.append(Defs.SPAWN_NAME[i])
	var a := price[0] if price.size() > 0 else -1
	var b := price[1] if price.size() > 1 else -1
	print("  работяги, пути: %s %d, %s %d" % [names[0] if names.size() > 0 else "нет", a, names[1] if names.size() > 1 else "нет", b])
	return a > 0 and a < Sim.INF and b > 0 and b < Sim.INF


## Ближнее дерево у живой стоянки не берут, если есть другое дальше.
func _worker_camp() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, стоянка: близкое 0.0 м, выбрали его 0, другое 0")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	var near: GameState.ResNode = null
	var near_gap := 1.0e9
	for n in st.nodes:
		if String(n.kind) != "tree" or int(n.left) <= 0:
			continue
		var gap := _worker_beast_gap(st, n.pos)
		if gap < near_gap:
			near_gap = gap
			near = n
	var clear := float(Defs.WORKER_CAMP_CLEAR)
	var near_hut := _xy(near.pos, hut.pos) if near != null else -1.0
	var far: GameState.ResNode = null
	var far_d := 1.0e9
	if near != null:
		for n in st.nodes:
			if n == near or String(n.kind) != "tree" or int(n.left) <= 0:
				continue
			if _worker_beast_gap(st, n.pos) < clear:
				continue
			var d := _xy(n.pos, hut.pos)
			if d <= near_hut or d >= far_d:
				continue
			far_d = d
			far = n
	if near != null and far != null:
		for n in st.nodes:
			if n == near or n == far or String(n.kind) != "tree":
				continue
			if int(n.left) > 0:
				sim._emit(["node", n.id, 0])
	_army_ticks(sim, 5.0)
	var took_near := 0
	var took_far := 0
	for u in _worker_list(st):
		var id := int(u.node_id)
		if near != null and id == near.id:
			took_near += 1
		if far != null and id == far.id:
			took_far += 1
	print("  работяги, стоянка: близкое %.1f м, выбрали его %d, другое %d" % [near_gap if near != null else -1.0, took_near, took_far])
	return near != null and far != null and near_gap < clear and took_near == 0 and took_far >= 1


func _worker_beast_gap(st: GameState, at: Vector3) -> float:
	var best := 1.0e9
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if not foe.alive or foe.camp < 0:
			continue
		best = minf(best, _xy(foe.pos, at))
	return best


## Ночь — прячутся. Враг у хижины спрятанному не вредит. Рассвело — вышли.
func _worker_night() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, ночь: спрятано 0 из 0, урон 0.0, после рассвета спрятано 0")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	st.phase_left = 0.05
	_army_ticks(sim, 0.2)
	sim._queue.clear()
	var drop: Array[int] = []
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if foe.camp < 0:
			drop.append(foe.id)
	for id in drop:
		st.enemies.erase(id)
	# Очередь держит ночь: без врагов рассвет на NIGHT_MIN гасит факелы раньше срока.
	sim._queue.append({"t": 99999.0, "kind": "goblin", "pos": Vector3(0.0, 0.0, 120.0), "lane": 0})
	_army_ticks(sim, 55.0)
	var alive := _worker_list(st)
	var hidden := 0
	var hp := 0.0
	for u in alive:
		hp += float(u.hp)
		if bool(u.hidden):
			hidden += 1
	var lit := st.lit_torch_count()
	var before := hp
	sim.spawn_enemy("orc", hut.pos + Vector3(0, 0, 3.2))
	_army_ticks(sim, 3.0)
	hp = 0.0
	for u in _worker_list(st):
		hp += float(u.hp)
	sim._queue.clear()
	drop = []
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if foe.camp < 0:
			drop.append(foe.id)
	for id in drop:
		st.enemies.erase(id)
	st.night_time = Defs.NIGHT_MIN
	_army_ticks(sim, 0.5)
	var still := 0
	for u in _worker_list(st):
		if bool(u.hidden):
			still += 1
	var hurt := before - hp
	print("  работяги, ночь: факелов %d, спрятано %d из %d, урон %.1f, после рассвета спрятано %d" % [lit, hidden, alive.size(), hurt, still])
	return st.phase == "day" and alive.size() > 0 and lit > 0 and hidden == alive.size() and hurt <= 0.0 and still == 0


## Убитый в поле заменяется за ту же цену. Добычи в этот счёт нет.
func _worker_replace() -> bool:
	var pack := _worker_world()
	if pack["hut"] == null:
		return _worker_fail("  работяги, замена: было 0, стало 0, дерево −0 (ждали 8)")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	for n in st.nodes:
		n.left = 0
	var list := _worker_list(st)
	var cost := int(Defs.SOLDIERS["worker"]["cost"]["wood"])
	st.stock["wood"] = cost
	st.stock["stone"] = 0
	var was := list.size()
	if was > 0:
		var victim: GameState.Soldier = list[0]
		victim.pos = Vector3(-40, st.ground(-40, -20), -20)
		sim._damage_soldier(victim, 1000.0)
	var every := float(Defs.STRUCT["hut"]["every"])
	_army_ticks(sim, every + 1.0)
	var now := _worker_list(st).size()
	var spent := cost - int(st.stock["wood"])
	print("  работяги, замена: было %d, стало %d, дерево −%d (ждали %d)" % [was, now, spent, cost])
	return was == int(Defs.STRUCT["hut"]["cap"]) and now == was and spent == cost


## Днём ворота чинятся деревом, стена из руин поднимается камнем.
func _worker_repair() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, починка: ворота +0, дерево −0, стена 0, камень −0")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	sim.open_gate_cuts()
	for n in st.nodes:
		n.left = 0
	st.stock["wood"] = 30
	st.stock["stone"] = 40
	var gate := _north_segment(st)
	var wall: GameState.Struct = null
	var wall_d := 1.0e9
	for s in st.structs:
		if s.kind != "wall":
			continue
		var d := _xy(s.pos, hut.pos)
		if d < wall_d:
			wall_d = d
			wall = s
	if gate == null or wall == null:
		print("  работяги, починка: ворота +0, дерево −0, стена 0, камень −0")
		return false
	var gate0 := gate.hp
	gate.hp = gate.max_hp - 180.0
	wall.hp = 0.0
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	_army_ticks(sim, 36.0)
	var gate_up := gate.hp - (gate.max_hp - 180.0)
	var wood := wood0 - int(st.stock["wood"])
	var stone := stone0 - int(st.stock["stone"])
	print("  работяги, починка: ворота %+.0f, дерево −%d, стена %.0f, камень −%d" % [gate_up, wood, wall.hp, stone])
	return gate.hp > gate.max_hp - 180.0 and wood > 0 and wall.hp > 0.0 and stone > 0 and gate0 > 0.0


## При живых залежах ни один работяга не простаивает дольше 25 с.
func _worker_busy() -> bool:
	var pack := _worker_world()
	if pack["hut"] == null:
		return _worker_fail("  работяги, не стоят: простой 0.0 с")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	var idle := {}
	var worst := 0.0
	var prev_pos := {}
	var prev_act := {}
	var steps := int(round(40.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		for u in _worker_list(st):
			var id := int(u.id)
			var p: Vector3 = u.pos
			var active := bool(u.working) or bool(u.hidden)
			if prev_pos.has(id):
				var was: Vector3 = prev_pos[id]
				if _xy(p, was) > 0.04 or int(u.act_seq) != int(prev_act.get(id, 0)):
					active = true
			prev_pos[id] = p
			prev_act[id] = int(u.act_seq)
			var t := 0.0 if active else float(idle.get(id, 0.0)) + Defs.TICK
			idle[id] = t
			worst = maxf(worst, t)
	print("  работяги, не стоят: простой %.1f с" % worst)
	return _worker_list(st).size() > 0 and worst <= 25.0


## Сколько трое приносят за первый день на зерне 7. Заодно место рубки к 40-й секунде.
func _worker_day() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, день: дерево +0, камень +0, в руках 0/0, кадр 0,0")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	sim.fill_hut()
	hero.pos = hut.pos + Vector3(0, 0, 4)
	sim.command(1, ["use"])
	sim.command(1, ["use"])
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	var spot := Vector3.ZERO
	var aim := Vector3.ZERO
	var steps := int(round(Defs.FIRST_DAY / Defs.TICK))
	var at := int(round(40.0 / Defs.TICK))
	for i in steps:
		sim.tick(Defs.TICK)
		sim.events.clear()
		if i == at:
			for u in _worker_list(st):
				var id := int(u.node_id)
				if id < 0 or id >= st.nodes.size():
					continue
				spot = u.pos
				aim = st.nodes[id].pos
				break
	var hands_w := 0
	var hands_s := 0
	for u in _worker_list(st):
		if String(u.carry_res) == "wood":
			hands_w += int(u.carry_n)
		elif String(u.carry_res) == "stone":
			hands_s += int(u.carry_n)
	var wood := int(st.stock["wood"]) - wood0
	var stone := int(st.stock["stone"]) - stone0
	print("  работяги, день: дерево +%d, камень +%d, в руках %d/%d, кадр %.0f,%.0f цель %.0f,%.0f" % [wood, stone, hands_w, hands_s, spot.x, spot.z, aim.x, aim.z])
	return wood > 0 and stone > 0


## После ночи job=torch не залипает днём: стоявший у слота берёт дело; спрятанный выходит и тоже.
func _worker_dawn() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, рассвет: нет хижины")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	var list := _worker_list(st)
	if list.is_empty():
		return _worker_fail("  работяги, рассвет: нет живых")
	# День, целая хижина: работяга у слота факела с ночным job=torch.
	st.phase = "day"
	st.phase_left = 1000.0
	var slot := 0
	var at := st.torch_pos(slot)
	var stuck: GameState.Soldier = list[0]
	stuck.hidden = false
	stuck.job = "torch"
	stuck.node_id = slot
	stuck.fix_acc = 0.5
	stuck.working = false
	stuck.pos = at
	stuck.carry_n = 0
	stuck.carry_res = ""
	_army_ticks(sim, 6.0)
	var after_torch := String(stuck.job)
	var moved := _xy(stuck.pos, at) > 0.2 or bool(stuck.working) or stuck.carry_n > 0
	var day_ok := after_torch != "torch" and after_torch != "" and after_torch != "home" and moved
	# Спрятанный на рассвете выходит и получает дело, не зависает с пустым шагом.
	stuck.hidden = true
	stuck.job = "home"
	stuck.node_id = -1
	stuck.fix_acc = 0.0
	stuck.pos = hut.pos
	stuck.carry_n = 0
	stuck.carry_res = ""
	_army_ticks(sim, 8.0)
	var after_hide := String(stuck.job)
	var hide_ok := not bool(stuck.hidden) and after_hide != "" and after_hide != "home" and after_hide != "torch"
	print("  работяги, рассвет: torch→%s сдвиг=%d, прятки→%s спрятан=%d" % [after_torch, 1 if moved else 0, after_hide, 1 if stuck.hidden else 0])
	return day_ok and hide_ok


## Поиск залежи обрывается на ближайшей: её шаг совпадает с полным обходом, клетки дальше не заполнены.
## Выбор работяги тот же, что дал бы обход всей карты.
func _worker_near() -> bool:
	var pack := _worker_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	var list := _worker_list(st)
	if list.is_empty():
		return _worker_fail("  работяги, ближняя: нет живых")
	var u: GameState.Soldier = list[0]
	var origin := WorldMap.cell_of(u.pos.x, u.pos.z)
	if not sim._friend_open_cell(origin):
		origin = sim._friend_goal_cell(u.pos)
	var marks := sim._claim_marks(u, "wood")
	var full := sim._dial_friend(origin, PackedInt32Array())
	var near := sim._dial_friend(origin, PackedInt32Array(), marks)
	var best := Sim.INF
	var best_cell := -1
	for i in marks.size():
		if marks[i] != 1:
			continue
		var d := int(full[i])
		if d < best:
			best = d
			best_cell = i
	if best_cell < 0 or best >= Sim.INF:
		return _worker_fail("  работяги, ближняя: нет досягаемой залежи")
	var far := 0
	var filled_full := 0
	var filled_near := 0
	for i in full.size():
		if int(full[i]) < Sim.INF:
			filled_full += 1
		if int(near[i]) < Sim.INF:
			filled_near += 1
		if int(full[i]) > best + 8 and int(near[i]) < Sim.INF:
			far += 1
	var expect := -1
	var expect_d := Sim.INF
	for n in st.nodes:
		if n.left <= 0 or String(n.kind) == "sapling" or not sim._worker_wants(n, "wood") or sim._worker_camp(n):
			continue
		var stand: Vector3 = sim._node_stand(n, u.pos, u)
		if stand.y < -100.0:
			continue
		var cell := WorldMap.cell_of(stand.x, stand.z)
		if not sim._friend_open_cell(cell):
			cell = sim._friend_goal_cell(stand)
		if cell < 0 or cell >= full.size() or int(full[cell]) >= Sim.INF:
			continue
		var step := int(full[cell])
		if step < expect_d:
			expect_d = step
			expect = int(n.id)
	sim._heavy = false
	u.job = ""
	u.node_id = -1
	sim._worker_assign(u)
	var same := int(near[best_cell]) == best and far == 0 and filled_near < filled_full and int(u.node_id) == expect
	print("  работяги, ближняя: шаг %d, клеток %d из %d, дальше %d, выбрал %d (ждали %d)" % [int(near[best_cell]), filled_near, filled_full, far, int(u.node_id), expect])
	return same


func _path_finite(field: PackedInt32Array) -> int:
	var n := 0
	for i in field.size():
		if int(field[i]) < Sim.INF:
			n += 1
	return n


func _wpath_finite(sim: Sim, id: int) -> int:
	if not sim._wpath.has(id):
		return 0
	var slot: Sim.WPath = sim._wpath[id] as Sim.WPath
	if slot == null:
		return 0
	return _path_finite(slot.field)


## Носильщик вплотную к живому валуну в 28 м от ворот. В точку он помещается,
## но клетка ног для пути закрыта: пустой старт обхода заливал всю карту.
func _worker_haul_cell() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, клетка ног: нет хижины")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	var gate := _south_gate(st)
	if gate == null:
		return _worker_fail("  работяги, клетка ног: нет ворот")
	var man: GameState.Soldier = null
	for u in _worker_list(st):
		if man == null:
			man = u
		else:
			u.alive = false
	if man == null:
		return _worker_fail("  работяги, клетка ног: нет работяги")
	for n in st.nodes:
		n.left = 0
	var rock: GameState.ResNode = st.nodes[0]
	rock.kind = "stone"
	rock.scale = 1.0
	rock.left = 10
	var door: Vector3 = sim._hut_door(hut)
	var out := gate.pos
	if out.length() < 1.0:
		out = Vector3(0.0, 0.0, 1.0)
	out = out.normalized()
	var side_a := Vector3(out.z, 0.0, -out.x)
	var want := gate.pos + out * 28.0
	var center := WorldMap.cell_center(WorldMap.cell_of(want.x, want.z))
	var feet := Vector3.ZERO
	var placed := false
	sim._open_gen = -1
	var axes: Array[Vector3] = [out, side_a, -side_a, -out]
	var shifts: Array[float] = [0.9, 0.75, 0.6]
	for axis in axes:
		for shift in shifts:
			rock.pos = Vector3(center.x - axis.x * shift, 0.0, center.z - axis.z * shift)
			st._index_nodes()
			var spot := Vector3(center.x + axis.x * 0.92, 0.0, center.z + axis.z * 0.92)
			spot.y = st.ground(spot.x, spot.z)
			if not st.hero_fits(spot.x, spot.z):
				continue
			var cell := WorldMap.cell_of(spot.x, spot.z)
			if sim._friend_open_cell(cell) or sim._clear_line(spot, door):
				continue
			var gap := Vector2(spot.x - rock.pos.x, spot.z - rock.pos.z).length()
			if gap < 1.46 or gap > 2.2:
				continue
			feet = spot
			placed = true
			break
		if placed:
			break
	if not placed:
		return _worker_fail("  работяги, клетка ног: нет точки у валуна")
	sim._pass_gen += 1
	sim._open_gen = -1
	var feet_cell := WorldMap.cell_of(feet.x, feet.z)
	var from_gate := Vector2(rock.pos.x - gate.pos.x, rock.pos.z - gate.pos.z).length()
	if not st.hero_fits(feet.x, feet.z) or sim._friend_open_cell(feet_cell):
		return _worker_fail("  работяги, клетка ног: постановка не сошлась")
	if from_gate < 26.0 or from_gate > 31.0:
		return _worker_fail("  работяги, клетка ног: валун в %.1f м от ворот" % from_gate)
	man.hidden = false
	man.pos = feet
	man.job = "haul"
	man.carry_n = 3
	man.carry_res = "stone"
	man.node_id = -1
	sim._wpath.erase(man.id)
	sim._friend_dial_at = -1.0
	# Как проверка обхода валуна: чужой тяжёлый пересчёт путь носильщика не отменяет.
	sim._heavy = true
	sim._move_worker(man, Defs.TICK)
	var filled := _wpath_finite(sim, man.id)
	print("  работяги, клетка ног: клеток %d, до ворот %.1f м" % [filled, from_gate])
	return filled > 0 and filled < 4000


## Единственная живая каменная залежь, точка стояния в клетке node_fit.
## Метка на закрытой клетке недостижима, и выбор залежи обходил всю карту.
func _worker_claim_fit() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, залежь вплотную: нет хижины")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	hut.mode = 1
	var man: GameState.Soldier = null
	for u in _worker_list(st):
		if man == null:
			man = u
		else:
			u.alive = false
	if man == null:
		return _worker_fail("  работяги, залежь вплотную: нет работяги")
	for n in st.nodes:
		n.left = 0
	var rock: GameState.ResNode = st.nodes[0]
	rock.kind = "stone"
	rock.scale = 1.0
	rock.left = 10
	var door: Vector3 = sim._hut_door(hut)
	man.hidden = false
	man.pos = door
	man.pos.y = st.ground(man.pos.x, man.pos.z)
	sim._open_gen = -1
	var placed := false
	var stand_cell := -1
	for dist_i in range(3, 14):
		var dist := float(dist_i)
		for k in 24:
			var a := TAU * float(k) / 24.0
			var dir := Vector3(cos(a), 0.0, sin(a))
			var ctr := WorldMap.cell_center(WorldMap.cell_of(door.x + dir.x * dist, door.z + dir.z * dist))
			var to_door := Vector3(door.x - ctr.x, 0.0, door.z - ctr.z)
			if to_door.length() < 0.05:
				to_door = Vector3(1.0, 0.0, 0.0)
			to_door = to_door.normalized()
			rock.pos = Vector3(ctr.x + to_door.x * 0.85, 0.0, ctr.z + to_door.z * 0.85)
			st._index_nodes()
			var stand: Vector3 = sim._node_stand(rock, man.pos, man)
			if stand.y < -100.0 or sim._worker_camp(rock):
				continue
			var cell := WorldMap.cell_of(stand.x, stand.z)
			if cell < 0 or cell >= st.node_fit.size() or int(st.node_fit[cell]) != 1:
				continue
			if sim._friend_open_cell(cell):
				continue
			var goal := sim._friend_goal_cell(stand)
			if goal == cell or not sim._friend_open_cell(goal):
				continue
			placed = true
			stand_cell = cell
			break
		if placed:
			break
	if not placed:
		return _worker_fail("  работяги, залежь вплотную: нет точки в node_fit")
	sim._pass_gen += 1
	sim._open_gen = -1
	man.job = ""
	man.node_id = -1
	man.carry_n = 0
	sim._friend_dial_at = -1.0
	sim._worker_claim(man)
	var partial: bool = not sim._dial_full
	var offers: Array = []
	var marks := sim._claim_marks(man, "stone", offers)
	var origin := WorldMap.cell_of(man.pos.x, man.pos.z)
	if not sim._friend_open_cell(origin):
		origin = sim._friend_goal_cell(man.pos)
	var reach := sim._dial_friend(origin, PackedInt32Array(), marks)
	var filled := _path_finite(reach)
	var got := int(man.node_id) == int(rock.id)
	print("  работяги, залежь вплотную: клеток %d, неполный %d, выбрал %d, ждали %d, fit %d" % [filled, 1 if partial else 0, int(man.node_id), int(rock.id), stand_cell])
	return partial and filled > 0 and filled < 4000 and got


## Срубленное дерево открывает клетку и не сбрасывает уже посчитанный путь работяги.
## Выросший саженец клетку закрывает — поколение путей растёт.
func _worker_cut_fresh() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var hut := _of_kind(st, "hut")
	if hut == null:
		return _worker_fail("  работяги, свежесть: нет хижины")
	var man := sim._spawn_soldier(hut, "worker")
	var tree: GameState.ResNode = null
	for n in st.nodes:
		if String(n.kind) == "tree" and n.left > 0:
			tree = n
			break
	if tree == null:
		return _worker_fail("  работяги, свежесть: нет дерева")
	if not st.hero_fits(man.pos.x, man.pos.z):
		man.pos = sim._hut_door(hut)
	var away := man.pos + Vector3(6.0, 0.0, 0.0)
	away.y = st.ground(away.x, away.z)
	sim._friend_dial_at = -1.0
	sim._bind_wpath(man, away)
	var before := _wpath_finite(sim, man.id)
	if before <= 0:
		return _worker_fail("  работяги, свежесть: путь не построился")
	var slot: Sim.WPath = sim._wpath[man.id] as Sim.WPath
	var gen0 := slot.field_gen
	var pass0 := sim._pass_gen
	var path0 := sim._wpath_gen
	if sim._dirty or sim._sprout_dirty:
		return _worker_fail("  работяги, свежесть: поле и так ждёт закрытия")
	sim._emit(["node", tree.id, 0])
	sim._field_start()
	var guard := 0
	while sim._pass_gen == pass0 and guard < 80:
		sim._field_slice(Defs.FIELD_CELLS)
		guard += 1
	var opened := sim._pass_gen > pass0 and sim._wpath_gen == path0 and slot.field_gen == gen0 and not slot.field.is_empty()
	guard = 0
	while sim._field_job != 0 and guard < 120:
		sim._field_slice(Defs.FIELD_CELLS)
		guard += 1
	var path1 := sim._wpath_gen
	var pass1 := sim._pass_gen
	sim._emit(["sprout", tree.id, tree.model, tree.pos.x, tree.pos.z, tree.yaw, 1.0, 3, "tree", 0])
	sim._field_start()
	guard = 0
	while sim._wpath_gen == path1 and guard < 80:
		sim._field_slice(Defs.FIELD_CELLS)
		guard += 1
	var grew := sim._wpath_gen > path1 and sim._pass_gen > pass1
	print("  работяги, свежесть: клеток %d, срубка %d→%d проход %d, саженец %d→%d" % [before, path0, path1, sim._pass_gen, path1, sim._wpath_gen])
	return opened and grew


## Два носильщика в один тик. Обход строится одному, второй стоит, а не шагает в валун.
func _worker_one_dial() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		return _worker_fail("  работяги, один обход: нет хижины")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	var list := _worker_list(st)
	if list.size() < 2:
		return _worker_fail("  работяги, один обход: мало работяг")
	var a: GameState.Soldier = list[0]
	var b: GameState.Soldier = list[1]
	for u in list:
		if u != a and u != b:
			u.alive = false
	for n in st.nodes:
		n.left = 0
	st._rebuild_node_block()
	var door: Vector3 = sim._hut_door(hut)
	var start := Vector3(door.x, 0.0, Defs.WALL + 28.0)
	start.y = st.ground(start.x, start.z)
	for _k in 40:
		if not st.inside_walls(start) and st.hero_fits(start.x, start.z):
			break
		start.z += 2.0
		start.y = st.ground(start.x, start.z)
	var mid := WorldMap.cell_center(WorldMap.cell_of(door.x, Defs.WALL + 12.0))
	var rock: GameState.ResNode = st.nodes[0]
	rock.kind = "stone"
	rock.scale = 1.0
	rock.left = 10
	rock.pos = Vector3(mid.x + 1.2, 0.0, mid.z)
	st._index_nodes()
	sim._pass_gen += 1
	sim._open_gen = -1
	if sim._clear_line(start, door):
		return _worker_fail("  работяги, один обход: прямая свободна")
	var pair: Array[GameState.Soldier] = [a, b]
	for who in pair:
		who.hidden = false
		who.pos = start
		who.job = "haul"
		who.carry_n = 3
		who.carry_res = "stone"
		who.node_id = -1
		sim._wpath.erase(who.id)
	var was_b := b.pos
	sim._friend_dial_at = -1.0
	sim._heavy = true
	sim._move_worker(a, Defs.TICK)
	sim._move_worker(b, Defs.TICK)
	var na := _wpath_finite(sim, a.id)
	var nb := _wpath_finite(sim, b.id)
	var stood := Vector2(b.pos.x - was_b.x, b.pos.z - was_b.z).length() < 0.001
	print("  работяги, один обход: клеток %d и %d, второй стоял %d" % [na, nb, 1 if stood else 0])
	return na > 0 and na < 4000 and nb == 0 and stood


## Текст подсказки F. Пока улучшение — стена, в словаре его нет, строка пустая.
func _upgrade_text(st: GameState, h: GameState.Hero) -> String:
	var opt: Dictionary = st.options_for(h)
	if not opt.has("upgrade"):
		return ""
	var raw: Variant = opt["upgrade"]
	if raw is Dictionary:
		var offer: Dictionary = raw
		return String(offer.get("text", ""))
	return ""


func _hut_place(h: GameState.Hero, st: GameState, hut: GameState.Struct) -> void:
	var p := hut.pos + GameState.struct_forward(hut) * 4.5
	h.pos = Vector3(p.x, st.ground(p.x, p.z), p.z)
	h.alive = true
	h.mount = -1


## Покупки у хижины идут подряд той же клавишей: шесть работяг, девять работяг, лесник.
## Четвёртая ничего не списывает. Пустой склад не покупает даже первую. Ярус виден клиенту и не слетает с руин.
func _hut_buy() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  хижина, покупка: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	st.stock = {"wood": 400, "stone": 200, "iron": 40, "crystal": 0}
	for n in st.nodes:
		n.left = 0
	st._rebuild_node_block()
	hero.pos = hut.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["use"])
	_hut_place(hero, st, hut)
	var hint := _upgrade_text(st, hero)
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	sim.events.clear()
	sim.command(1, ["upgrade"])
	var wood := wood0 - int(st.stock["wood"])
	var stone := stone0 - int(st.stock["stone"])
	var first_ev: Array = []
	for item in sim.events:
		var row: Array = item
		if String(row[0]) == "struct" and int(row[1]) == hut.id:
			first_ev = row
	var again_w := int(st.stock["wood"])
	var again_s := int(st.stock["stone"])
	sim.events.clear()
	sim.command(1, ["upgrade"])
	var again := absi(int(st.stock["wood"]) - again_w) + absi(int(st.stock["stone"]) - again_s)
	var ev: Array = []
	for item2 in sim.events:
		var row2: Array = item2
		if String(row2[0]) == "struct" and int(row2[1]) == hut.id:
			ev = row2
	var third_w := int(st.stock["wood"])
	var third_s := int(st.stock["stone"])
	sim.events.clear()
	sim.command(1, ["upgrade"])
	var third := absi(int(st.stock["wood"]) - third_w) + absi(int(st.stock["stone"]) - third_s)
	var ev3: Array = []
	for item3 in sim.events:
		var row3: Array = item3
		if String(row3[0]) == "struct" and int(row3[1]) == hut.id:
			ev3 = row3
	var fourth_w := int(st.stock["wood"])
	var fourth_s := int(st.stock["stone"])
	sim.command(1, ["upgrade"])
	var fourth := absi(int(st.stock["wood"]) - fourth_w) + absi(int(st.stock["stone"]) - fourth_s)
	var fresh := GameState.new(WorldMap.new(7))
	if ev.size() > 4:
		fresh.apply(ev)
	var echoed := int(fresh.structs[hut.id].tier)
	var fresh_first := GameState.new(WorldMap.new(7))
	if first_ev.size() > 4:
		fresh_first.apply(first_ev)
	var echoed_first := int(fresh_first.structs[hut.id].tier)
	var fresh_third := GameState.new(WorldMap.new(7))
	if ev3.size() > 4:
		fresh_third.apply(ev3)
	var echoed_third := int(fresh_third.structs[hut.id].tier)
	hut.hp = 0.0
	hut.hp = hut.max_hp
	var ruins := int(hut.tier)
	var info: Dictionary = Defs.STRUCT["hut"]
	var price: Dictionary = info.get("upgrade", {})
	var want_w := int(price.get("wood", -1))
	var want_s := int(price.get("stone", -1))
	var price2: Dictionary = info.get("upgrade2", {})
	var want2_w := int(price2.get("wood", -1))
	var want2_s := int(price2.get("stone", -1))
	var forester_price: Dictionary = info.get("forester", {})
	var fore_w := int(forester_price.get("wood", -1))
	var fore_s := int(forester_price.get("stone", -1))
	var named := 1 if hint.find("Улучшить хижину") >= 0 and hint.find("6") >= 0 else 0
	var st0 := GameState.new(WorldMap.new(7))
	var sim0 := Sim.new(st0, 7)
	var hut0 := _of_kind(st0, "hut")
	var h0 := sim0.add_hero(1)
	var build: Dictionary = Defs.STRUCT["hut"]["cost"]
	st0.stock = {"wood": int(build["wood"]), "stone": int(build["stone"]), "iron": 0, "crystal": 0}
	h0.pos = hut0.pos
	h0.pos.y = st0.ground(h0.pos.x, h0.pos.z)
	sim0.command(1, ["use"])
	_hut_place(h0, st0, hut0)
	sim0.command(1, ["upgrade"])
	var drained := int(st0.stock["wood"]) + int(st0.stock["stone"])
	print("  хижина, покупка: ярус %d, дерево −%d (ждали %d), камень −%d (ждали %d), вторая %d (ждали %d), третья %d (ждали %d), четвёртая %d, пустой %d/%d, событие %d/%d/%d, руины %d, подсказка %d" % [hut.tier, wood, want_w, stone, want_s, again, want2_w + want2_s, third, fore_w + fore_s, fourth, hut0.tier, drained, echoed_first, echoed, echoed_third, ruins, named])
	return hut.built and hut.tier == 4 and wood == want_w and stone == want_s and again == want2_w + want2_s and third == fore_w + fore_s and fourth == 0 and hut0.tier == 1 and drained == 0 and echoed_first == 2 and echoed == 3 and echoed_third == 4 and ruins == 4 and named == 1


## До покупки трое, после — шестеро, после второй — девять, каждый за свою цену, десятого нет.
func _hut_cap() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  хижина, набор: до 0, после 0")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	st.phase_left = 100000.0
	st.stock = {"wood": 400, "stone": 200, "iron": 0, "crystal": 0}
	for n in st.nodes:
		n.left = 0
	st._rebuild_node_block()
	var hero: GameState.Hero = pack["hero"]
	hero.pos = hut.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["use"])
	_hut_place(hero, st, hut)
	var every := float(Defs.STRUCT["hut"]["every"])
	var cost := int(Defs.SOLDIERS["worker"]["cost"]["wood"])
	var cap := int(Defs.STRUCT["hut"]["cap"])
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	_army_ticks(sim, every * float(cap) + 0.4)
	var before := _worker_list(st).size()
	var spent1 := wood0 - int(st.stock["wood"])
	var stone1 := stone0 - int(st.stock["stone"])
	_hut_place(hero, st, hut)
	sim.command(1, ["upgrade"])
	var wood1 := int(st.stock["wood"])
	_army_ticks(sim, every * float(cap) + 0.4)
	var after := _worker_list(st).size()
	var spent2 := wood1 - int(st.stock["wood"])
	_army_ticks(sim, every + 0.4)
	var later := _worker_list(st).size()
	var cap2 := int(Defs.STRUCT["hut"].get("cap2", cap))
	var cap3 := int(Defs.STRUCT["hut"].get("cap3", cap2))
	sim.command(1, ["upgrade"])
	var wood2 := int(st.stock["wood"])
	_army_ticks(sim, every * float(cap3 - cap2) + 0.4)
	var third := _worker_list(st).size()
	var spent3 := wood2 - int(st.stock["wood"])
	_army_ticks(sim, every + 0.4)
	var last := _worker_list(st).size()
	print("  хижина, набор: до %d (ждали %d), после %d (ждали %d), ещё %d, третий ярус %d (ждали %d), конец %d, дерево −%d/−%d/−%d (ждали %d), камень %d" % [before, cap, after, cap2, later, third, cap3, last, spent1, spent2, spent3, cost * cap, stone1])
	return before == cap and after == cap2 and later == after and third == cap3 and last == third and cap2 == cap * 2 and cap3 == cap * 3 and spent1 == cost * cap and spent2 == cost * cap and spent3 == cost * (cap3 - cap2) and stone1 == 0


func _hut_far_wall(st: GameState) -> GameState.Struct:
	for s in st.structs:
		if s.kind == "wall" and s.pos.z > 20.0 and s.pos.x > 10.0:
			return s
	return null


## Стена вдали от хижины надстраивается по-прежнему: кузница и прежняя цена.
func _hut_wall() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	var wall := _hut_far_wall(pack["st"])
	if hut == null or wall == null:
		print("  хижина, стена: нет цели")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	hut.built = true
	hut.blocks = true
	hut.hp = hut.max_hp
	var forge := _of_kind(st, "forge")
	forge.built = true
	forge.blocks = true
	forge.hp = forge.max_hp
	st.stock = {"wood": 50, "stone": 50, "iron": 20, "crystal": 0}
	var p := wall.pos + Vector3(0, 0, -3.0)
	hero.pos = Vector3(p.x, st.ground(p.x, p.z), p.z)
	var far := _xy(hero.pos, hut.pos)
	sim.command(1, ["upgrade"])
	var wood := 50 - int(st.stock["wood"])
	var stone := 50 - int(st.stock["stone"])
	var iron := 20 - int(st.stock["iron"])
	var cost: Dictionary = Defs.WALL2_COST
	print("  хижина, стена: ярус %d, прочность %d, дерево −%d, камень −%d, железо −%d, хижина %d, далеко %.0f м" % [wall.tier, int(wall.max_hp), wood, stone, iron, hut.tier, far])
	return wall.tier == 2 and wall.max_hp == Defs.WALL2_HP and wood == int(cost["wood"]) and stone == int(cost["stone"]) and iron == int(cost["iron"]) and hut.tier == 1 and far > 20.0


## Герой между хижиной и стеной: покупается то, что назвала подсказка.
func _hut_both() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  хижина, рядом: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	hut.built = true
	hut.blocks = true
	hut.hp = hut.max_hp
	var forge := _of_kind(st, "forge")
	forge.built = true
	forge.blocks = true
	forge.hp = forge.max_hp
	st.stock = {"wood": 400, "stone": 200, "iron": 40, "crystal": 0}
	hero.pos = Vector3(hut.pos.x, st.ground(hut.pos.x, hut.pos.z - 2.5), hut.pos.z - 2.5)
	var d_hut := _xy(hero.pos, hut.pos)
	var wall: GameState.Struct = null
	var d_wall := 1.0e9
	for s in st.structs:
		if s.kind != "wall" or s.tier != 1 or not s.alive():
			continue
		var d := _xy(hero.pos, s.pos)
		if d < d_wall:
			d_wall = d
			wall = s
	var reach_hut := 6.5 if hut.cells.size() >= 9 else Defs.REACH
	var near := wall != null and d_hut <= reach_hut and d_wall <= Defs.REACH
	var hint := _upgrade_text(st, hero)
	sim.command(1, ["upgrade"])
	var hut_up := hut.tier == 2
	var wall_up := wall != null and wall.tier == 2
	var named_hut := hint.find("хижин") >= 0
	var named_wall := hint.find("стен") >= 0 or hint.find("ярус") >= 0
	var agree := (named_hut and hut_up and not wall_up) or (named_wall and wall_up and not hut_up)
	print("  хижина, рядом: «%s» хижина %d стена %d, оба в зоне %d (%.1f/%.1f м)" % [hint, 1 if hut_up else 0, 1 if wall_up else 0, 1 if near else 0, d_hut, d_wall])
	return near and hint != "" and agree


func _workers_min_gap(list: Array) -> float:
	var n := list.size()
	if n < 2:
		return 0.0
	var best := 1.0e9
	for i in n:
		var a: GameState.Soldier = list[i]
		for j in range(i + 1, n):
			var b: GameState.Soldier = list[j]
			best = minf(best, _xy(a.pos, b.pos))
	return best


func _workers_near(list: Array, at: Vector3, dist: float) -> int:
	var n := 0
	for u in list:
		var man: GameState.Soldier = u
		if _xy(man.pos, at) <= dist:
			n += 1
	return n


func _workers_reset(list: Array) -> void:
	for u in list:
		var man: GameState.Soldier = u
		man.job = ""
		man.node_id = -1
		man.fix_id = -1
		man.carry_n = 0
		man.carry_res = ""
		man.aim_pos = Vector3.ZERO
		man.hidden = false


func _workers_plant(st: GameState, list: Array) -> int:
	var n := 0
	for u in list:
		var man: GameState.Soldier = u
		if man.aim_pos.y < -100.0:
			continue
		man.pos = Vector3(man.aim_pos.x, st.ground(man.aim_pos.x, man.aim_pos.z), man.aim_pos.z)
		n += 1
	return n


## Шестеро не стоят друг в друге у двери, у залежи и у забоя.
func _hut_spread() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	var q := _of_kind(pack["st"], "quarry")
	if hut == null or q == null:
		print("  хижина, места: нет площадки")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	st.phase_left = 100000.0
	hut.built = true
	hut.blocks = true
	hut.hp = hut.max_hp
	hut.mode = 1
	var node: GameState.ResNode = null
	for n in st.nodes:
		if n.kind == "stone":
			node = n
			break
	if node == null:
		print("  хижина, места: нет залежи")
		return false
	for n in st.nodes:
		n.left = 0
	st._rebuild_node_block()
	for _i in 6:
		sim._spawn_soldier(hut, "worker")
	var crew := _worker_list(st)
	_army_ticks(sim, 8.0)
	var door_n := _workers_near(crew, hut.pos, 5.6)
	var door_gap := _workers_min_gap(crew)
	var spot := _quarry_spot(st)
	node.pos = spot
	node.left = 99
	st._index_nodes()
	_workers_reset(crew)
	_army_ticks(sim, 6.0)
	var at_node := 0
	for u in crew:
		var man: GameState.Soldier = u
		if int(man.node_id) == node.id:
			at_node += 1
	var planted := _workers_plant(st, crew)
	_army_ticks(sim, 2.0)
	var node_gap := _workers_min_gap(crew)
	node.left = 0
	st._rebuild_node_block()
	q.built = true
	q.hp = q.max_hp
	q.blocks = false
	_workers_reset(crew)
	_army_ticks(sim, 6.0)
	var at_pit := 0
	for u in crew:
		var man: GameState.Soldier = u
		if int(man.node_id) == Sim.QUARRY_NODE:
			at_pit += 1
	_workers_plant(st, crew)
	_army_ticks(sim, 2.0)
	var pit_gap := _workers_min_gap(crew)
	var alive := _worker_list(st).size()
	print("  хижина, места: дверь %d чел зазор %.2f, залежь %d/%d зазор %.2f, каменоломня %d зазор %.2f, живых %d" % [door_n, door_gap, at_node, planted, node_gap, at_pit, pit_gap, alive])
	return alive == 6 and door_n == 6 and door_gap >= 0.8 and at_node == 6 and node_gap >= 0.8 and at_pit == 6 and pit_gap >= 0.8


## При шести живых чинить выходят не больше троих.
func _hut_fix() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  хижина, починка: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	st.phase_left = 100000.0
	st.stock = {"wood": 400, "stone": 200, "iron": 40, "crystal": 0}
	for n in st.nodes:
		n.left = 0
	st._rebuild_node_block()
	hero.pos = hut.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["use"])
	_hut_place(hero, st, hut)
	sim.command(1, ["upgrade"])
	var n := 0
	for _i in 12:
		if st.recruit_kind(hut) == "":
			break
		sim._spawn_soldier(hut, "worker")
		n += 1
	var wall: GameState.Struct = null
	var wall_d := 1.0e9
	for s in st.structs:
		if s.kind != "wall":
			continue
		var d := _xy(s.pos, hut.pos)
		if d < wall_d:
			wall_d = d
			wall = s
	if wall != null:
		wall.hp = 0.0
	_workers_reset(_worker_list(st))
	_army_ticks(sim, 1.0)
	var fixing := 0
	for u in _worker_list(st):
		var man: GameState.Soldier = u
		if man.job == "fix":
			fixing += 1
	var cap := sim._worker_fix_cap()
	print("  хижина, починка: чинят %d из %d, предел %d" % [fixing, n, cap])
	return n == 6 and fixing == 3 and cap == 3 and fixing * 2 <= n


## Шестеро за первый день на зерне 7. Число для сравнения с тройкой из «работяги, день».
func _hut_day6() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  хижина, день шестерых: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	st.stock = {"wood": 400, "stone": 200, "iron": 40, "crystal": 0}
	hero.pos = hut.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["use"])
	_hut_place(hero, st, hut)
	sim.command(1, ["upgrade"])
	if st.train_cap(hut) != 6:
		print("  хижина, день шестерых: предел %d (ждали 6)" % st.train_cap(hut))
		return false
	for _i in 12:
		if st.recruit_kind(hut) == "":
			break
		sim._spawn_soldier(hut, "worker")
	st.stock["wood"] = 80
	st.stock["stone"] = 40
	hero.pos = hut.pos + Vector3(0, 0, 4)
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["use"])
	sim.command(1, ["use"])
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	_army_ticks(sim, Defs.FIRST_DAY)
	var wood := int(st.stock["wood"]) - wood0
	var stone := int(st.stock["stone"]) - stone0
	var alive := _worker_list(st).size()
	print("  хижина, день шестерых: дерево +%d, камень +%d, живых %d" % [wood, stone, alive])
	return alive == 6 and wood > 0 and stone > 0


## Края закрытых клеток: lo — север и запад, hi — юг и восток.
func _hut_bounds(s: GameState.Struct) -> Dictionary:
	var half := Defs.CELL * 0.5
	var lo_x := 1.0e9
	var hi_x := -1.0e9
	var lo_z := 1.0e9
	var hi_z := -1.0e9
	for raw in s.cells:
		var ctr := WorldMap.cell_center(int(raw))
		lo_x = minf(lo_x, ctr.x - half)
		hi_x = maxf(hi_x, ctr.x + half)
		lo_z = minf(lo_z, ctr.z - half)
		hi_z = maxf(hi_z, ctr.z + half)
	return {"lo_x": lo_x, "hi_x": hi_x, "lo_z": lo_z, "hi_z": hi_z}


func _hut_owns(s: GameState.Struct, x: float, z: float) -> bool:
	var cell := WorldMap.cell_of(x, z)
	for raw in s.cells:
		if int(raw) == cell:
			return true
	return false


## До улучшения ширина прежняя. После модель 5.55 м внутри шести метров,
## восточный край и глубина те же, ось северных ворот свободна. Клиент видит то же.
func _hut_wide() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  хижина, участок: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	st.stock = {"wood": 400, "stone": 200, "iron": 40, "crystal": 0}
	hero.pos = hut.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["use"])
	_hut_place(hero, st, hut)
	var before := _hut_bounds(hut)
	var before_w := float(before["hi_x"]) - float(before["lo_x"])
	sim.events.clear()
	sim.command(1, ["upgrade"])
	var after := _hut_bounds(hut)
	var after_w := float(after["hi_x"]) - float(after["lo_x"])
	# Модель собрана вокруг своего нуля, yaw разворачивает её на 180° и не меняет ширину.
	var half := 5.55 * 0.5
	var covered := float(after["lo_x"]) <= hut.pos.x - half and float(after["hi_x"]) >= hut.pos.x + half
	var depth_same := is_equal_approx(float(before["lo_z"]), float(after["lo_z"])) and is_equal_approx(float(before["hi_z"]), float(after["hi_z"]))
	var east_same := is_equal_approx(float(before["hi_x"]), float(after["hi_x"]))
	var passage := st.hero_can_enter(WorldMap.cell_of(0.0, -23.0)) and st.hero_can_enter(WorldMap.cell_of(-5.0, -23.0))
	var axis := not _hut_owns(hut, 0.0, -23.0) and not _hut_owns(hut, 0.0, -25.0)
	var ev: Array = []
	for item in sim.events:
		var row: Array = item
		if String(row[0]) == "struct" and int(row[1]) == hut.id:
			ev = row
	var fresh := GameState.new(WorldMap.new(7))
	if ev.size() > 4:
		fresh.apply(ev)
	var echoed: GameState.Struct = fresh.structs[hut.id]
	var echo_b := _hut_bounds(echoed)
	var echo_w := float(echo_b["hi_x"]) - float(echo_b["lo_x"])
	var echo_ok := is_equal_approx(echo_w, after_w) and is_equal_approx(echoed.pos.x, hut.pos.x) and not _hut_owns(echoed, 0.0, -23.0)
	var margin := after_w - 5.55
	print("  хижина, участок: до %.0f м, после %.0f м (модель 5.55, запас %.2f), восток %.0f, север %.0f, ось %d, проход %d, клиент %.0f" % [before_w, after_w, margin, float(after["hi_x"]), float(after["lo_z"]), 1 if axis else 0, 1 if passage else 0, echo_w])
	return is_equal_approx(before_w, 4.0) and is_equal_approx(after_w, 6.0) and covered and depth_same and east_same and passage and axis and echo_ok


## E на улучшенной хижине только переключает добычу: событие обновления строения
## не должно снова расширять участок — центр и клетки остаются на месте.
func _hut_stay() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  хижина, на месте: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	st.stock = {"wood": 400, "stone": 200, "iron": 40, "crystal": 0}
	hero.pos = hut.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["use"])
	_hut_place(hero, st, hut)
	sim.command(1, ["upgrade"])
	var x0 := hut.pos.x
	var n0 := hut.cells.size()
	var b0 := _hut_bounds(hut)
	var mode0 := hut.mode
	sim.command(1, ["use"])
	sim.command(1, ["use"])
	var b1 := _hut_bounds(hut)
	var same_box := is_equal_approx(float(b0["lo_x"]), float(b1["lo_x"])) and is_equal_approx(float(b0["hi_x"]), float(b1["hi_x"]))
	var toggled := hut.mode != mode0
	print("  хижина, на месте: клеток %d→%d, центр %.2f→%.2f, режим %d→%d" % [n0, hut.cells.size(), x0, hut.pos.x, mode0, hut.mode])
	return hut.cells.size() == n0 and is_equal_approx(hut.pos.x, x0) and same_box and toggled


# ---------- ножи работягам ----------

## Дерево подальше от стоянок: гоблин у залежи не должен смешаться с лагерем.
func _knife_tree(st: GameState) -> GameState.ResNode:
	var best: GameState.ResNode = null
	var best_d := -1.0
	for n in st.nodes:
		if n.kind != "tree" or n.left <= 0 or st.inside_walls(n.pos):
			continue
		var near := 1.0e9
		for o in st.enemies.values():
			var e: GameState.Enemy = o
			if not e.alive or e.camp < 0:
				continue
			near = minf(near, _xy(e.pos, n.pos))
		if near > best_d:
			best_d = near
			best = n
	return best


## Один работяга у дерева. armed — ярус кузницы уже 2, как после покупки.
func _knife_pair(armed: bool) -> Dictionary:
	var pack := _worker_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	st.phase = "day"
	st.phase_left = 100000.0
	var workers := _worker_list(st)
	if workers.is_empty():
		return {}
	var man: GameState.Soldier = workers[0]
	var drop: Array[int] = []
	for u in workers:
		var other: GameState.Soldier = u
		if other.id != man.id:
			drop.append(other.id)
	for id in drop:
		st.soldiers.erase(id)
	var node := _knife_tree(st)
	if node == null:
		return {}
	var spot := Vector3.ZERO
	var found := false
	for k in 8:
		var ang := TAU * float(k) / 8.0
		var try_at := node.pos + Vector3(cos(ang), 0.0, sin(ang)) * 1.6
		if st.hero_fits(try_at.x, try_at.z):
			spot = Vector3(try_at.x, st.ground(try_at.x, try_at.z), try_at.z)
			found = true
			break
	if not found:
		return {}
	man.pos = spot
	man.job = "chop"
	man.node_id = node.id
	man.cd = 0.0
	man.attack_t = -1.0
	man.working = false
	man.hidden = false
	man.carry_n = 0
	man.carry_res = ""
	if armed:
		var forge := _of_kind(st, "forge")
		if forge == null:
			return {}
		forge.tier = 2
	var foe := sim.spawn_enemy("goblin", man.pos, 1)
	var at := man.pos + Vector3(1.2, 0.0, 0.0)
	foe.pos = Vector3(at.x, st.ground(at.x, at.z), at.z)
	foe.home = foe.pos
	foe.lift = 0.0
	foe.camp = 1
	var hero: GameState.Hero = pack["hero"]
	hero.pos = Vector3(0.0, st.ground(0.0, 0.0), 0.0)
	return {"st": st, "sim": sim, "man": man, "foe": foe, "node": node}


## Гоблин остаётся в заданной точке: за тик он успевает шагнуть, проверка смотрит ответ работяги.
func _knife_ticks(sim: Sim, foe: GameState.Enemy, at: Vector3, seconds: float) -> void:
	var st := sim.st
	var n := int(round(seconds / Defs.TICK))
	for _i in n:
		foe.pos = Vector3(at.x, st.ground(at.x, at.z), at.z)
		foe.home = foe.pos
		foe.lift = 0.0
		sim.tick(Defs.TICK)
		sim.events.clear()


func _knife_wall(st: GameState) -> GameState.Struct:
	var best: GameState.Struct = null
	var best_d := 1.0e9
	var want := Vector3(25.0, 0.0, -20.0)
	for s in st.structs:
		if s.kind != "wall":
			continue
		var d := Vector2(s.pos.x - want.x, s.pos.z - want.z).length()
		if d < best_d:
			best_d = d
			best = s
	return best


## У южной стены F относится к стене. Из меню покупаем ровно ножи, даже если герой сместился.
func _forge_menu() -> bool:
	var pack := _forge_arms_world()
	var st: GameState = pack.st
	var sim: Sim = pack.sim
	var hero: GameState.Hero = pack.hero
	var forge: GameState.Struct = pack.forge
	hero.pos = forge.pos + Vector3.BACK * 4.1
	var wall: GameState.Struct = st.upgrade_offer(hero).get("s")
	if wall == null or wall.kind != "wall" or st.forge_in_reach(hero) != forge:
		return false
	var wood: int = st.stock.wood
	var iron: int = st.stock.iron
	hero.pos = Defs.HERO_SPAWN
	sim.command(hero.id, ["forge_knives"])
	if st.knives():
		return false
	hero.pos = forge.pos + Vector3.BACK * 4.1
	sim.command(hero.id, ["forge_knives"])
	sim.command(hero.id, ["forge_knives"])
	print("  меню кузницы, ножи %s, ярус стены %d" % [st.knives(), wall.tier])
	return st.knives() and wall.tier == 1 and wood - st.stock.wood == 30 and iron - st.stock.iron == 20


## Покупка у кузницы: цена один раз, клиент видит тот же ярус, F у хижины и стены не отбирается.
func _knife_buy() -> bool:
	var pack := _worker_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	var forge := _of_kind(st, "forge")
	var hut: GameState.Struct = pack["hut"]
	if forge == null or hut == null:
		print("  ножи, покупка: нет кузницы")
		return false
	sim.fill_hut()
	st.stock = {"wood": 400, "stone": 200, "iron": 80, "crystal": 0}
	hero.pos = forge.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["use"])
	var spot := forge.pos + Vector3(0.0, 0.0, -4.0)
	hero.pos = Vector3(spot.x, st.ground(spot.x, spot.z), spot.z)
	hero.alive = true
	hero.mount = -1
	var hint := _upgrade_text(st, hero)
	var want_w := 30
	var want_i := 20
	var price: Dictionary = Defs.STRUCT["forge"].get("upgrade", {})
	var price_ok := int(price.get("wood", -1)) == want_w and int(price.get("iron", -1)) == want_i
	var wood0 := int(st.stock["wood"])
	var iron0 := int(st.stock["iron"])
	sim.events.clear()
	sim.command(1, ["upgrade"])
	var wood := wood0 - int(st.stock["wood"])
	var iron := iron0 - int(st.stock["iron"])
	var again_w := int(st.stock["wood"])
	var again_i := int(st.stock["iron"])
	sim.command(1, ["upgrade"])
	var again := absi(int(st.stock["wood"]) - again_w) + absi(int(st.stock["iron"]) - again_i)
	var ev: Array = []
	for item in sim.events:
		var row: Array = item
		if String(row[0]) == "struct" and int(row[1]) == forge.id:
			ev = row
	var echoed := -1
	if ev.size() > 4:
		var fresh := GameState.new(WorldMap.new(7))
		fresh.apply(ev)
		echoed = int(fresh.structs[forge.id].tier)
	forge.hp = 0.0
	forge.hp = forge.max_hp
	var ruins := int(forge.tier)
	var named := 1 if hint.find("Ножи работягам") >= 0 else 0
	_hut_place(hero, st, hut)
	var hut_offer: Dictionary = st.upgrade_offer(hero)
	var hut_what := String(hut_offer.get("what", ""))
	var wall := _knife_wall(st)
	var wall_what := ""
	if wall != null:
		var wp := wall.pos + Vector3(-3.0, 0.0, 0.0)
		hero.pos = Vector3(wp.x, st.ground(wp.x, wp.z), wp.z)
		var wall_offer: Dictionary = st.upgrade_offer(hero)
		wall_what = String(wall_offer.get("what", ""))
	print("  ножи, покупка: ярус %d, дерево −%d (ждали %d), железо −%d (ждали %d), цена %d, повторно %d, событие %d, руины %d, подсказка %d, F хижина %s, F стена %s" % [forge.tier, wood, want_w, iron, want_i, 1 if price_ok else 0, again, echoed, ruins, named, hut_what, wall_what])
	return forge.built and forge.tier == 2 and wood == want_w and iron == want_i and price_ok and again == 0 and echoed == 2 and ruins == 2 and named == 1 and hut_what == "hut" and wall_what == "wall"


## Гоблин бьёт работягу у залежи. С ножами получает урон, без ножей — нет.
func _knife_hit() -> bool:
	var on := _knife_pair(true)
	var off := _knife_pair(false)
	if on.is_empty() or off.is_empty():
		print("  ножи, отпор: нет сцены")
		return false
	var foe_on: GameState.Enemy = on["foe"]
	var man_on: GameState.Soldier = on["man"]
	var at_on := man_on.pos + Vector3(1.2, 0.0, 0.0)
	var hp_on := foe_on.hp
	_knife_ticks(on["sim"], foe_on, at_on, 1.0)
	var dealt_on := hp_on - foe_on.hp
	var foe_off: GameState.Enemy = off["foe"]
	var man_off: GameState.Soldier = off["man"]
	var at_off := man_off.pos + Vector3(1.2, 0.0, 0.0)
	var hp_off := foe_off.hp
	_knife_ticks(off["sim"], foe_off, at_off, 1.0)
	var dealt_off := hp_off - foe_off.hp
	print("  ножи, отпор: с ножами %.0f (ждали 6), без %.0f" % [dealt_on, dealt_off])
	return dealt_on == 6.0 and dealt_off == 0.0


## Гоблин в 6 м: работяга остаётся на работе и сам к нему не идёт.
func _knife_seek() -> bool:
	var control := _knife_pair(true)
	var scene := _knife_pair(true)
	if control.is_empty() or scene.is_empty():
		print("  ножи, не воин: нет сцены")
		return false
	var base: Sim = control["sim"]
	var worker: GameState.Soldier = control["man"]
	var removed: GameState.Enemy = control["foe"]
	base.st.enemies.erase(removed.id)
	var seconds := 2.0
	var start := worker.pos
	for _i in int(round(seconds / Defs.TICK)):
		base.tick(Defs.TICK)
		base.events.clear()
	# После двух ударов работяга уже идёт на склад. Ставим гоблина сбоку от этого пути.
	var route := worker.pos - start
	route.y = 0.0
	if worker.job != "haul" or worker.carry_res != "wood" or worker.carry_n != 10 or route.length() < 1.0:
		print("  ножи, контроль: работа %s, груз %s %d, путь %.2f м" % [worker.job, worker.carry_res, worker.carry_n, route.length()])
		return false
	var sim: Sim = scene["sim"]
	var man: GameState.Soldier = scene["man"]
	var foe: GameState.Enemy = scene["foe"]
	var pos0 := man.pos
	var toward := Vector3(route.z, 0.0, -route.x).normalized()
	var anchor := pos0 + toward * 6.0
	var hp0 := foe.hp
	_knife_ticks(sim, foe, anchor, seconds)
	var advance := (man.pos - pos0).dot(toward)
	var deviation := _xy(man.pos, worker.pos)
	var hauling := man.job == "haul" and man.carry_res == "wood" and man.carry_n == 10
	var hurt := hp0 - foe.hp
	print("  ножи, не воин: к гоблину %.2f м, отклонение от контроля %.2f м, работа %s, груз %s %d, урон гоблину %.0f" % [advance, deviation, man.job, man.carry_res, man.carry_n, hurt])
	return advance < 1.0 and deviation < 1.0 and hauling and hurt == 0.0 and _xy(man.pos, anchor) > 4.0


## Предел 40 до покупки и 55 после. Раненому текущее здоровье растёт на ту же разницу.
func _knife_hp() -> bool:
	var pack := _worker_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	var hut: GameState.Struct = pack["hut"]
	var forge := _of_kind(st, "forge")
	if hut == null or forge == null:
		print("  ножи, здоровье: нет хижины")
		return false
	sim.fill_hut()
	var workers := _worker_list(st)
	if workers.is_empty():
		print("  ножи, здоровье: нет работяги")
		return false
	var man: GameState.Soldier = workers[0]
	var before := man.max_hp
	man.hp = 20.0
	st.stock = {"wood": 400, "stone": 200, "iron": 80, "crystal": 0}
	hero.pos = forge.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	sim.command(1, ["use"])
	var spot := forge.pos + Vector3(0.0, 0.0, -4.0)
	hero.pos = Vector3(spot.x, st.ground(spot.x, spot.z), spot.z)
	sim.command(1, ["upgrade"])
	var born: GameState.Soldier = sim._spawn_soldier(hut, "worker")
	var grown := man.hp - 20.0
	print("  ножи, здоровье: до %.0f, после %.0f (ждали 55), раненому +%.0f (ждали 15), новый %.0f" % [before, man.max_hp, grown, born.max_hp])
	return before == 40.0 and man.max_hp == 55.0 and grown == 15.0 and born.max_hp == 55.0 and man.hp == 35.0


## С ножами ночь всё равно прячет работяг, и в хижине по ним не попадают.
func _knife_night() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  ножи, ночь: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	var forge := _of_kind(st, "forge")
	if forge != null:
		forge.tier = 2
	st.phase_left = 0.05
	_army_ticks(sim, 0.2)
	sim._queue.clear()
	var drop: Array[int] = []
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if foe.camp < 0:
			drop.append(foe.id)
	for id in drop:
		st.enemies.erase(id)
	# Очередь держит ночь до подхода орка; без неё рассвет на NIGHT_MIN.
	sim._queue.append({"t": 99999.0, "kind": "goblin", "pos": Vector3(0.0, 0.0, 120.0), "lane": 0})
	_army_ticks(sim, 55.0)
	var alive := _worker_list(st)
	var hp := 0.0
	for u in alive:
		hp += float(u.hp)
	var before := hp
	sim.spawn_enemy("orc", hut.pos + Vector3(0.0, 0.0, 3.2))
	_army_ticks(sim, 3.0)
	hp = 0.0
	var hidden := 0
	for u in _worker_list(st):
		hp += float(u.hp)
		if bool(u.hidden):
			hidden += 1
	var hurt := before - hp
	print("  ножи, ночь: спрятано %d из %d, урон %.1f" % [hidden, alive.size(), hurt])
	return alive.size() > 0 and hidden == alive.size() and hurt <= 0.0


# ---------- пути развития замка ----------

func _workshop_game() -> Sim:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var shop := _of_kind(st, "workshop")
	shop.built = true
	st.stock = {"wood": 500, "stone": 500, "iron": 200, "crystal": 0}
	for id in [1, 2]:
		sim.add_hero(id).pos = shop.pos
	return sim


## Два игрока нажали одну кнопку. До выбора пути доступны лишь общие покупки.
func _workshop_orders() -> bool:
	var sim := _workshop_game()
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	var yard := _army_arm(st)
	var shop := _of_kind(st, "workshop")
	var offers: Dictionary = st.options_for(h).get("workshop", {})
	if offers.size() != 2 or not offers.has("repair") or not offers.has("fill"):
		return false
	var before := st.stock.duplicate()
	for key in ["gates", "range", "unknown"]:
		sim.command(1, ["workshop", key])
	shop.hp = 0.0
	sim.command(1, ["workshop", "repair"])
	shop.hp = shop.max_hp
	h.alive = false
	sim.command(1, ["workshop", "repair"])
	h.alive = true
	h.mount = shop.id
	sim.command(1, ["workshop", "repair"])
	h.mount = -1
	h.pos = yard.pos
	sim.command(1, ["workshop", "repair"])
	if st.stock != before or st.options_for(h).has("workshop"):
		return false
	sim.command(1, ["castle_path", "recruits"])
	var cap := st.train_cap(yard)
	h.pos = shop.pos
	before = st.stock.duplicate()
	_army_stock(st, 0, 0)
	sim.command(1, ["workshop", "repair"])
	if st.options_for(h).workshop.repair.blocked == "" or st.options_for(h).workshop.repair.selected:
		return false
	st.stock = before.duplicate()
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	sim.events.clear()
	for key: String in ["repair", "fill"]:
		var cost: Dictionary = offers[key].cost
		for res: String in ["wood", "stone", "iron"]:
			if cost.get(res, 0) <= 0:
				return false
			before[res] -= cost[res]
		sim.command(1, ["workshop", key])
		sim.command(2, ["workshop", key])
	for ev in sim.events:
		client.apply(ev)
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	for side: GameState in [st, client, late]:
		if side.stock != before or side.barracks_path != "recruits" or side.workshop_path != "" or side.train_cap(side.structs[yard.id]) != cap:
			return false
		var bought: Dictionary = side.options_for(side.heroes[2]).get("workshop", {})
		if bought.size() != 2:
			return false
		for offer: Dictionary in bought.values():
			if not offer.selected or offer.blocked == "":
				return false
	var fresh := _workshop_game()
	var new_st := fresh.st
	print("  общие покупки, склад ", st.stock, ", мест в казарме ", cap)
	return not new_st.options_for(new_st.heroes[1]).workshop.repair.selected and new_st.barracks_path == ""


func _workshop_repairs() -> bool:
	var sim := _workshop_game()
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	var shop := _of_kind(st, "workshop")
	var wall := _of_kind(st, "wall")
	var worker := sim._spawn_soldier(_of_kind(st, "hut"), "worker")
	sim.command(1, ["workshop", "repair"])
	wall.hp = 100.0
	h.pos = wall.pos
	var stone := int(st.stock.stone)
	for i in 10:
		sim._repair(h, 0.1)
	if not _near(wall.hp, 217.0) or stone - st.stock.stone != 3 or not _near(h.repair_acc, 0.9):
		return false
	sim.command(2, ["castle_path", "fortifications"])
	sim.command(2, ["workshop", "masonry"])
	sim.command(2, ["workshop", "fill"])
	var start := wall.hp
	stone = int(st.stock.stone)
	for i in 10:
		sim._repair(h, 0.1)
		sim._worker_mend(worker, wall, 0.1)
	if not _near(wall.hp - start, 139.5 + 69.75) or stone - st.stock.stone != 7:
		return false
	shop.hp = 0.0
	h.pos = shop.pos
	sim._repair(h, 0.1)
	if not _near(shop.hp, 11.7):
		return false
	var at := WorldMap.cell_center(_crater_spot(st))
	st.apply(["crater", at.x, at.z, 2.7, 5.0])
	var depth := st.map.dug_at(at.x, at.z)
	worker.fix_acc = 0.0
	sim._worker_shovel(worker, at, Defs.CRATER_SHOVEL_EVERY / 1.4 - 0.01)
	if not _near(st.map.dug_at(at.x, at.z), depth):
		return false
	sim._worker_shovel(worker, at, 0.02)
	print("  ремонт стены вдвоём ", wall.hp - start, ", мастерской ", shop.hp, ", черпак ", depth - st.map.dug_at(at.x, at.z))
	return _near(depth - st.map.dug_at(at.x, at.z), Defs.CRATER_SHOVEL)


func _workshop_gates() -> bool:
	var sim := _workshop_game()
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	var gate := _of_kind(st, "gate")
	gate.hp *= 0.5
	var broken := _of_kind(st, "cdoor")
	broken.hp = 0.0
	sim.command(1, ["castle_path", "fortifications"])
	var offers: Dictionary = st.options_for(h).get("workshop", {})
	if offers.size() != 4 or not offers.has("masonry") or not offers.has("gates"):
		return false
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	sim.events.clear()
	sim.command(2, ["workshop", "gates"])
	var before := st.stock.duplicate()
	sim.command(1, ["workshop", "gates"])
	sim.command(1, ["workshop", "damage"])
	if st.stock != before:
		return false
	var north := _north_segment(st)
	_north_place(st, h, north, 3.2)
	sim.command(1, ["use"])
	var sec := _struct_near(st, "rwall", Vector3(12, 0, Defs.RING))
	h.pos = sec.pos + Vector3(0, 0, 5.2)
	sim.command(1, ["use"])
	var ring := _struct_near(st, "rgate", Vector3(0, 0, Defs.RING))
	for ev in sim.events:
		client.apply(ev)
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	for side: GameState in [st, client, late]:
		if not _near(side.structs[gate.id].hp, 1125) or not _near(side.structs[gate.id].max_hp, 2250):
			return false
		if side.structs[broken.id].alive() or not _near(side.structs[broken.id].max_hp, 1650):
			return false
		if not _near(side.structs[north.id].hp, 2250) or not _near(side.structs[ring.id].hp, Defs.RING_GATE_HP * 1.5):
			return false
		if not _near(side.structs[sec.id].hp, Defs.RING_HP * 1.2) or not side.options_for(side.heroes[2]).workshop.gates.selected:
			return false
	print("  ворота, юг / север / кольцо ", gate.hp, " / ", north.hp, " / ", ring.hp)
	return true


func _workshop_artillery() -> bool:
	var sim := _workshop_game()
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	var scout: GameState.Hero = st.heroes[2]
	var man := sim._spawn_soldier(_of_kind(st, "barracks_bow"), "archer")
	sim.command(1, ["castle_path", "artillery"])
	var before := st.stock.duplicate()
	sim.command(1, ["workshop", "gates"])
	sim.command(2, ["workshop", "masonry"])
	if st.stock != before:
		return false
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	sim.events.clear()
	sim.command(1, ["workshop", "range"])
	if st.stock == before:
		return false
	var tower := _crew_gate(st, "ballista")
	sim._loose_weapon(tower, _sight_field(tower, 68), 1, 1.0)
	if not _near(st.shots.values()[0].dmg, 75.0):
		return false
	st.shots.clear()
	sim.command(2, ["workshop", "damage"])
	for ev in sim.events:
		client.apply(ev)
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	for side: GameState in [client, late]:
		if not _near(side.call("weapon_range", "ballista"), 69.0) or not _near(side.call("weapon_damage", "catapult"), 126.5):
			return false
	var fresh := _workshop_game()
	if not _near(fresh.st.call("weapon_range", "ballista"), 60.0) or not _near(fresh.st.call("weapon_damage", "catapult"), 110.0):
		return false
	_sight_night(st)
	for kind: String in ["ballista", "catapult"]:
		tower = _crew_gate(st, kind)
		var reach := float(Defs.WEAPONS[kind].range) * 1.15
		var aim := _sight_field(tower, reach + 6.0)
		var foe := _plant(sim, "orc", aim)
		scout.pos = aim
		if not sim._crew_mark(tower).is_empty():
			return false
		foe.pos = _sight_field(tower, reach - 1.0)
		for hero in [true, false]:
			tower.cd = 0.0
			if hero:
				h.mount = tower.id
				sim.command(1, ["fire", aim])
				h.mount = -1
			else:
				sim._crew_weapon(man, tower)
			if st.shots.size() != 1:
				return false
			var shot: GameState.Shot = st.shots.values()[0]
			if not _near(shot.dmg, float(Defs.WEAPONS[kind].dmg) * 1.15):
				return false
			if hero:
				var end := shot.to if kind == "catapult" else shot.pos + shot.dir * shot.speed * shot.dur
				if not _near(sim._xz(tower.pos, end), reach):
					return false
			st.shots.clear()
		st.enemies.erase(foe.id)
		print("  орудие ", kind, ", дальность героя и расчёта ", reach)
	return true


## Оба героя видят одну цену. Пока открыт выбор, другой игрок может потратить запас или выбрать путь.
func _castle_paths() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var other := sim.add_hero(2)
	var shop := _of_kind(st, "workshop")
	var yard := _army_arm(st)
	h.pos = shop.pos
	st.stock = {"wood": 300, "stone": 300, "iron": 100, "crystal": 0}
	var before := st.stock.duplicate()
	sim.command(1, ["castle_path", "artillery"])
	if st.stock != before or st.options_for(h).has("castle_paths"):
		return false
	sim.command(1, ["use"])
	h.pos = shop.pos
	other.pos = h.pos
	var offers: Dictionary = st.options_for(h).get("castle_paths", {})
	if offers.size() != 2 or not offers.has("artillery") or not offers.has("fortifications"):
		return false
	before = st.stock.duplicate()
	h.alive = false
	sim.command(1, ["castle_path", "artillery"])
	h.alive = true
	h.mount = shop.id
	sim.command(1, ["castle_path", "artillery"])
	h.mount = -1
	h.pos = yard.pos
	sim.command(1, ["castle_path", "artillery"])
	h.pos = shop.pos
	sim.command(1, ["castle_path", "recruits"])
	sim.command(1, ["castle_path", "unknown"])
	if st.stock != before or st.get("workshop_path") != "":
		return false
	_army_stock(st, 0, 0)
	sim.command(1, ["castle_path", "artillery"])
	if st.get("workshop_path") != "" or st.options_for(h)["castle_paths"]["artillery"]["blocked"] == "":
		return false
	st.stock = before.duplicate()
	var cost: Dictionary = offers["artillery"]["cost"]
	if cost.is_empty() or cost != offers["fortifications"]["cost"]:
		return false
	var loading := _crew_gate(st, "catapult")
	loading.cd = 2.0
	for key in cost:
		before[key] -= int(cost[key])
	sim.command(1, ["castle_path", "artillery"])
	sim.command(2, ["castle_path", "fortifications"])
	sim.command(1, ["castle_path", "artillery"])
	var locked: Dictionary = st.options_for(other)["castle_paths"]
	if st.stock != before or st.get("workshop_path") != "artillery" or not _near(loading.cd, 1.6):
		return false
	if locked["fortifications"]["blocked"] == "" or not locked["artillery"]["selected"]:
		return false
	var tower := _of_kind(st, "tower")
	h.pos = tower.pos
	sim.command(1, ["weapon", "ballista", tower.id])
	if tower.weapon != "ballista":
		return false
	h.pos = yard.pos
	other.pos = yard.pos
	before = st.stock.duplicate()
	cost = st.options_for(h)["castle_paths"]["recruits"]["cost"]
	for key in cost:
		before[key] -= int(cost[key])
	sim.command(2, ["castle_path", "recruits"])
	sim.command(1, ["castle_path", "veterans"])
	print("  два выбора вдвоём, остаток склада ", st.stock)
	return st.stock == before and st.get("barracks_path") == "recruits" and st.get("workshop_path") == "artillery"


## До оплаты видны и ветераны вне казарм, и общий прирост мест только от целых казарм.
func _castle_path_preview() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var yard := _army_arm(st)
	yard.tier = 2
	var bow := _bow_arm(st)
	var guns := _of_kind(st, "barracks_musket")
	guns.built = true
	guns.hp = 0.0
	var nest := _of_kind(st, "griffin_nest")
	nest.built = true
	h.pos = bow.pos
	_army_stock(st, 0, 0)
	var lead := sim._spawn_soldier(yard, "commander")
	var griffin := sim._spawn_soldier(nest, "griffin")
	var fallen := sim._spawn_soldier(bow, "archer")
	var worker := sim._spawn_soldier(_of_kind(st, "hut"), "worker")
	sim._earn_xp(lead, Defs.VETERAN_XP - 1)
	sim._earn_xp(griffin, Defs.VETERAN_XP + 1)
	sim._earn_xp(fallen, Defs.VETERAN_XP)
	sim._damage_soldier(fallen, fallen.hp)
	worker.xp = Defs.VETERAN_XP
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	for side: GameState in [st, client]:
		var paths: Dictionary = side.options_for(side.heroes[1]).castle_paths
		var text: String = paths.veterans.text
		if not text.contains("от 200 опыта") or not text.contains("Предел здоровья +5% → +15%") or not text.contains("Сразу с бонусом — 1"):
			print("  до оплаты: ", text)
			return false
		if not paths.recruits.text.contains("Сразу +3 к числу мест") or not paths.veterans.blocked.contains("Выбор общий до конца партии"):
			return false
	sim._earn_xp(lead, 1)
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, -1)
	for side: GameState in [st, client]:
		if not side.options_for(side.heroes[1]).castle_paths.veterans.text.contains("Сразу с бонусом — 2"):
			return false
	st.stock = Defs.BARRACKS_PATH_COST.duplicate()
	sim._damage_soldier(lead, lead.hp)
	sim._damage_soldier(griffin, griffin.hp)
	var offer: Dictionary = st.options_for(h).castle_paths.veterans
	if offer.blocked != "" or not offer.text.contains("Сразу с бонусом — 0"):
		return false
	var before := st.army_capacity()
	sim.command(1, ["castle_path", "recruits"])
	var locked: Dictionary = st.options_for(h).castle_paths
	print("  ветеранов у хоста и клиента 1 → 2, после потерь 0, мест после выбора +", st.army_capacity() - before)
	return st.army_capacity() == before + 3 and locked.recruits.selected and not locked.veterans.text.contains("Сразу")


func _castle_fortifications() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	st.stock = {"wood": 300, "stone": 300, "iron": 100, "crystal": 0}
	var shop := _of_kind(st, "workshop")
	shop.built = true
	var wall := _of_kind(st, "wall")
	var broken := _of_kind(st, "cdoor")
	wall.hp *= 0.5
	sim._damage_struct(broken, broken.hp, broken.pos)
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	sim.events.clear()
	h.pos = shop.pos
	sim.command(1, ["castle_path", "fortifications"])
	if not _near(wall.max_hp, 1080.0) or not _near(wall.hp, 540.0) or broken.alive() or shop.max_hp != 300.0:
		return false
	for kind: String in ["gate", "cwall", "cdoor", "rwall", "rgate"]:
		if not _near(_of_kind(st, kind).max_hp, float(Defs.STRUCT[kind]["hp"]) * 1.2):
			return false
	h.pos = broken.pos
	sim._repair(h, 0.1)
	if not broken.alive() or not _near(broken.max_hp, 1320.0):
		return false
	_of_kind(st, "forge").built = true
	h.pos = wall.pos
	sim.command(1, ["upgrade"])
	var north := _north_segment(st)
	_north_place(st, h, north, 3.2)
	sim.command(1, ["use"])
	var sec := _struct_near(st, "rwall", Vector3(12, 0, Defs.RING))
	h.pos = sec.pos + Vector3(0, 0, 5.2)
	sim.command(1, ["use"])
	var gate := _struct_near(st, "rgate", Vector3(0, 0, Defs.RING))
	for ev in sim.events:
		client.apply(ev)
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	for side: GameState in [st, client, late]:
		if side.get("workshop_path") != "fortifications" or not _near(side.structs[wall.id].max_hp, 2400.0) or not _near(side.structs[north.id].hp, 1800.0):
			return false
		if not _near(side.structs[sec.id].hp, Defs.RING_HP * 1.2) or not _near(side.structs[gate.id].hp, Defs.RING_GATE_HP * 1.2):
			return false
	print("  укрепления, ярус и новые ворота ", wall.max_hp, " / ", north.hp, " / ", gate.hp)
	return true


## Две разные покупки в один тик. Ранг до покупки и после неё, руины и повторный вход.
func _castle_veterans() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var other := sim.add_hero(2)
	var yard := _army_arm(st)
	yard.tier = 2
	var shop := _of_kind(st, "workshop")
	shop.built = true
	st.stock = {"wood": 300, "stone": 300, "iron": 100, "crystal": 0}
	var lead := sim._spawn_soldier(yard, "commander")
	var man := sim._spawn_soldier(yard, "swordsman")
	sim._earn_xp(lead, Defs.VETERAN_XP)
	lead.hp = 80.0
	h.pos = shop.pos
	other.pos = yard.pos
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	sim.events.clear()
	sim.command(1, ["castle_path", "artillery"])
	sim.command(2, ["castle_path", "veterans"])
	for ev in sim.events:
		client.apply(ev)
	if not _near(client.soldiers[lead.id].max_hp, 172.5) or lead.hp != 80.0 or man.max_hp != 90.0:
		return false
	sim.events.clear()
	sim._earn_xp(man, Defs.VETERAN_XP)
	sim._damage_struct(shop, shop.hp, shop.pos)
	sim._damage_struct(yard, yard.hp, yard.pos)
	if st.options_for(h).has("castle_paths") or st.options_for(other).has("castle_paths"):
		return false
	for kind: String in ["ballista", "catapult"]:
		var tower := _crew_gate(st, kind)
		for mul: float in [1.0, Defs.CREW_CD]:
			tower.cd = 0.0
			sim._loose_weapon(tower, tower.pos + Vector3(0, 0, 20), 1 if mul == 1.0 else -1, mul)
			if not _near(tower.cd, float(Defs.WEAPONS[kind]["cd"]) * mul * 0.8):
				return false
	sim._repair(h, 0.1)
	sim._repair(other, 0.1)
	var before := st.stock.duplicate()
	h.pos = shop.pos
	other.pos = yard.pos
	sim.command(1, ["castle_path", "fortifications"])
	sim.command(2, ["castle_path", "recruits"])
	for ev in sim.events:
		client.apply(ev)
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, -1)
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	for side: GameState in [st, client, late]:
		if side.stock != before or side.get("workshop_path") != "artillery" or side.get("barracks_path") != "veterans":
			return false
		if not _near(side.call("weapon_reload", "ballista"), 0.88) or not _near(side.call("weapon_reload", "catapult"), 2.4):
			return false
		if not side.structs[shop.id].alive() or not side.structs[yard.id].alive() or side.train_cap(side.structs[yard.id]) != 12:
			return false
		if not _near(side.soldiers[lead.id].max_hp, 172.5) or not _near(side.soldiers[man.id].max_hp, 103.5):
			return false
	print("  ветераны до выбора и после, здоровье ", lead.max_hp, " / ", man.max_hp)
	return true


func _castle_recruits() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var yard := _army_arm(st)
	var bow := _of_kind(st, "barracks_bow")
	var guns := _of_kind(st, "barracks_musket")
	bow.built = true
	guns.built = true
	bow.tier = 3
	guns.tier = 2
	st.stock = {"wood": 300, "stone": 300, "iron": 100, "crystal": 0}
	h.pos = bow.pos
	sim._damage_struct(bow, bow.hp, bow.pos)
	sim.command(1, ["castle_path", "recruits"])
	if st.train_cap(yard) != 6:
		return false
	sim._repair(h, 0.1)
	h.pos = bow.pos
	sim.command(1, ["castle_path", "recruits"])
	if st.train_cap(yard) != 7 or st.train_cap(bow) != 19 or st.train_cap(guns) != 11 or _fill_home(sim, yard) != 7:
		return false
	h.pos = guns.pos
	if not st.options_for(h).get("castle_paths", {}).has("veterans"):
		return false
	sim.command(1, ["castle_path", "veterans"])
	_stand_hero(st, h, yard)
	sim.command(1, ["use"])
	if st.train_cap(yard) != 14 or _fill_home(sim, yard) != 7 or st.recruit_kind(yard) != "":
		return false
	var slots := {}
	for u: GameState.Soldier in st.soldiers.values():
		var key := Vector2i(u.squad, u.slot_i)
		if slots.has(key) or not st.hero_fits(u.slot.x, u.slot.z):
			return false
		slots[key] = true
	for squad in 2:
		if _sq_n(st, squad, "commander") != 1 or _sq_n(st, squad, "swordsman") != 6:
			return false
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	print("  места двух отрядов ", slots.size(), ", лучников ", st.train_cap(bow), ", мушкетёров ", st.train_cap(guns))
	return late.roster_caps()["swordsman_cap"] == 12 and late.roster_caps()["commander_cap"] == 2 and late.train_cap(late.structs[bow.id]) == 19


# ---------- оружие войска в кузнице ----------

func _forge_arms_world() -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var hero := sim.add_hero(1)
	var forge := _of_kind(st, "forge")
	if forge != null:
		forge.built = true
		forge.blocks = true
		forge.hp = forge.max_hp
	st.stock = {"wood": 400, "stone": 200, "iron": 200, "crystal": 0}
	st.phase_left = 100000.0
	if forge != null:
		hero.pos = forge.pos
		hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	hero.alive = true
	hero.mount = -1
	return {"st": st, "sim": sim, "hero": hero, "forge": forge}


## Покупка G/H/J: цены ступеней, без прыжка на 2-й, ножи не нужны, F ножей жив.
func _forge_arms_buy() -> bool:
	var pack := _forge_arms_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	var forge: GameState.Struct = pack["forge"]
	if forge == null:
		print("  оружие кузницы, покупка: нет кузницы")
		return false
	# Ножей нет — ветки всё равно покупаются.
	if st.knives():
		print("  оружие кузницы, покупка: ножи уже есть")
		return false
	var offer0: Dictionary = st.forge_arms_offer(hero, "sword")
	var cost1: Dictionary = Defs.FORGE_ARMS["sword"][0]
	var cost2: Dictionary = Defs.FORGE_ARMS["sword"][1]
	var cost_ok := int(cost1.get("wood", 0)) > 0 and int(cost2.get("wood", 0)) + int(cost2.get("iron", 0)) > int(cost1.get("wood", 0)) + int(cost1.get("iron", 0))
	var wood0 := int(st.stock["wood"])
	var iron0 := int(st.stock["iron"])
	sim.events.clear()
	sim.command(1, ["forge_arms", "sword"])
	var paid1_w := wood0 - int(st.stock["wood"])
	var paid1_i := iron0 - int(st.stock["iron"])
	var lvl1 := st.forge_sword
	var wood1 := int(st.stock["wood"])
	var iron1 := int(st.stock["iron"])
	sim.command(1, ["forge_arms", "sword"])
	var paid2_w := wood1 - int(st.stock["wood"])
	var paid2_i := iron1 - int(st.stock["iron"])
	var lvl2 := st.forge_sword
	var stone2 := int(cost2.get("stone", 0))
	# Без 1-го 2-й не купить: на чистой партии сразу второй шаг с пустым уровнем 0 идёт как первый.
	# Проверка порядка — через цены: вторая покупка дороже первой.
	var dearer := paid2_w + paid2_i + stone2 > paid1_w + paid1_i
	var wood_max := int(st.stock["wood"])
	sim.command(1, ["forge_arms", "sword"])
	var at_max := st.forge_sword == 2 and int(st.stock["wood"]) == wood_max
	# Лук и мушкет независимы, ножи не трогаем.
	sim.command(1, ["forge_arms", "bow"])
	sim.command(1, ["forge_arms", "musket"])
	var branches := st.forge_bow == 1 and st.forge_musket == 1 and st.forge_sword == 2 and not st.knives()
	# F по-прежнему ножи.
	var knife_hint := _upgrade_text(st, hero)
	sim.command(1, ["upgrade"])
	var knives_ok := st.knives() and knife_hint.find("Ножи") >= 0
	var named := 1 if String(offer0.get("text", "")).find("Мечи") >= 0 else 0
	var ev_ok := false
	for item in sim.events:
		var row: Array = item
		if String(row[0]) == "forge_arms" and int(row[1]) == 2:
			ev_ok = true
			break
	print("  оружие кузницы, покупка: ур %d/%d/%d, −дерево %d→%d, −железо %d→%d, дороже %d, макс %d, ветки %d, ножи %d, подсказка %d, событие %d, цены %d" % [st.forge_sword, st.forge_bow, st.forge_musket, paid1_w, paid2_w, paid1_i, paid2_i, 1 if dearer else 0, 1 if at_max else 0, 1 if branches else 0, 1 if knives_ok else 0, named, 1 if ev_ok else 0, 1 if cost_ok else 0])
	return lvl1 == 1 and lvl2 == 2 and paid1_w == int(cost1.get("wood", -1)) and paid1_i == int(cost1.get("iron", -1)) and paid2_w == int(cost2.get("wood", -1)) and paid2_i == int(cost2.get("iron", -1)) and dearer and at_max and branches and knives_ok and named == 1 and ev_ok and cost_ok


## Урон роли растёт своей веткой; чужая роль и pierce мушкета не трогаются.
func _forge_arms_dmg() -> bool:
	var pack := _forge_arms_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	if pack["forge"] == null:
		print("  оружие кузницы, урон: нет кузницы")
		return false
	var sword := _of_kind(st, "barracks_sword")
	var bow := _of_kind(st, "barracks_bow")
	var musket := _of_kind(st, "barracks_musket")
	if sword == null or bow == null or musket == null:
		print("  оружие кузницы, урон: нет казарм")
		return false
	for yard: GameState.Struct in [sword, bow, musket]:
		yard.built = true
		yard.blocks = true
		yard.hp = yard.max_hp
	var man := sim._spawn_soldier(sword, "swordsman")
	var chief := sim._spawn_soldier(sword, "commander")
	var archer := sim._spawn_soldier(bow, "archer")
	var shooter := sim._spawn_soldier(musket, "musketeer")
	var spot := Vector3(0.0, 0.0, 14.0)
	for u: GameState.Soldier in [man, chief, archer, shooter]:
		u.pos = Vector3(spot.x, st.ground(spot.x, spot.z), spot.z)
	var base_s := sim._arms_mul("swordsman")
	var base_c := sim._arms_mul("commander")
	var base_a := sim._arms_mul("archer")
	var base_m := sim._arms_mul("musketeer")
	var base_hero := sim._arms_mul("mage")
	st.forge_sword = 1
	var mid_s := sim._arms_mul("swordsman")
	var mid_c := sim._arms_mul("commander")
	var mid_a := sim._arms_mul("archer")
	st.forge_sword = 2
	var top_s := sim._arms_mul("swordsman")
	st.forge_bow = 1
	var mid_bow := sim._arms_mul("archer")
	var still_s := sim._arms_mul("swordsman")
	st.forge_musket = 1
	var mid_musket := sim._arms_mul("musketeer")
	var pierce := int(Defs.SOLDIERS["musketeer"]["pierce"])
	# Живой удар мечника: без ветки и с ур.2.
	st.forge_sword = 0
	st.forge_bow = 0
	st.forge_musket = 0
	var orc := _plant(sim, "orc", man.pos + Vector3(1.2, 0.0, 0.0))
	orc.max_hp = 500.0
	orc.hp = orc.max_hp
	man.target = orc.id
	var hp0 := orc.hp
	sim._soldier_hit(man, Defs.SOLDIERS["swordsman"])
	var dmg0 := hp0 - orc.hp
	orc.hp = orc.max_hp
	st.forge_sword = 2
	hp0 = orc.hp
	sim._soldier_hit(man, Defs.SOLDIERS["swordsman"])
	var dmg2 := hp0 - orc.hp
	var want0 := float(Defs.SOLDIERS["swordsman"]["dmg"])
	var want2 := want0 * float(Defs.FORGE_ARMS_MUL[2])
	var hit_ok := is_equal_approx(dmg0, want0) and is_equal_approx(dmg2, want2)
	var mul_ok := is_equal_approx(base_s, 1.0) and is_equal_approx(base_c, 1.0) and is_equal_approx(base_a, 1.0) and is_equal_approx(base_m, 1.0) and is_equal_approx(base_hero, 1.0)
	mul_ok = mul_ok and is_equal_approx(mid_s, float(Defs.FORGE_ARMS_MUL[1])) and is_equal_approx(mid_c, float(Defs.FORGE_ARMS_MUL[1])) and is_equal_approx(mid_a, 1.0)
	mul_ok = mul_ok and is_equal_approx(top_s, float(Defs.FORGE_ARMS_MUL[2])) and is_equal_approx(mid_bow, float(Defs.FORGE_ARMS_MUL[1])) and is_equal_approx(still_s, float(Defs.FORGE_ARMS_MUL[2]))
	mul_ok = mul_ok and is_equal_approx(mid_musket, float(Defs.FORGE_ARMS_MUL[1])) and pierce == int(Defs.SOLDIERS["musketeer"]["pierce"])
	# Стрелы и пули: множитель тот же, pierce мушкета без надбавки.
	st.forge_bow = 2
	st.forge_musket = 2
	var arrow_want := float(Defs.SOLDIERS["archer"]["shot"]) * sim._arms_mul("archer")
	var bullet_want := float(Defs.SOLDIERS["musketeer"]["shot"]) * sim._arms_mul("musketeer")
	var ranged_ok := is_equal_approx(arrow_want, float(Defs.SOLDIERS["archer"]["shot"]) * float(Defs.FORGE_ARMS_MUL[2]))
	ranged_ok = ranged_ok and is_equal_approx(bullet_want, float(Defs.SOLDIERS["musketeer"]["shot"]) * float(Defs.FORGE_ARMS_MUL[2]))
	print("  оружие кузницы, урон: удар %.1f→%.1f, mul меч %.2f/%.2f, лук %.2f, мушкет %.2f, выстрел %.1f/%.1f pierce %d" % [dmg0, dmg2, mid_s, top_s, mid_bow, mid_musket, arrow_want, bullet_want, pierce])
	return mul_ok and hit_ok and ranged_ok and chief.alive and archer.alive and shooter.alive


## Уровни не сгорают с кузницей и приходят в полном снимке.
func _forge_arms_keep() -> bool:
	var pack := _forge_arms_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var forge: GameState.Struct = pack["forge"]
	if forge == null:
		print("  оружие кузницы, руины: нет кузницы")
		return false
	st.forge_sword = 2
	st.forge_bow = 1
	st.forge_musket = 2
	forge.hp = 0.0
	var ruined := not forge.alive() and st.forge_sword == 2 and st.forge_bow == 1 and st.forge_musket == 2
	forge.hp = forge.max_hp
	var rebuilt := forge.alive() and st.forge_sword == 2 and st.forge_bow == 1 and st.forge_musket == 2 and forge.tier < 2
	var blob: Dictionary = st.pack_full()
	var fresh := GameState.new(WorldMap.new(7))
	fresh.unpack_full(blob)
	var packed := fresh.forge_sword == 2 and fresh.forge_bow == 1 and fresh.forge_musket == 2
	# Узлы вымпелов: уровни в состоянии — то, что читает вид.
	var flags := st.forge_arms_level("sword") == 2 and st.forge_arms_level("bow") == 1 and st.forge_arms_level("musket") == 2
	print("  оружие кузницы, руины: разрушена %d, восстановлена %d, снимок %d, флаги %d" % [1 if ruined else 0, 1 if rebuilt else 0, 1 if packed else 0, 1 if flags else 0])
	return ruined and rebuilt and packed and flags and sim != null


# ---------- кристаллы с крупных врагов ----------

func _crystal_bags(st: GameState) -> Array:
	var out: Array = []
	for id in st.bags:
		var b: GameState.Bag = st.bags[id]
		if int(b.carry.get("crystal", 0)) > 0:
			out.append(b)
	return out


func _crystal_near(st: GameState, at: Vector3, n: int) -> GameState.Bag:
	var best: GameState.Bag = null
	var best_d := 2.5
	for id in st.bags:
		var b: GameState.Bag = st.bags[id]
		if int(b.carry.get("crystal", 0)) != n:
			continue
		var d := _xy(b.pos, at)
		if d < best_d:
			best_d = d
			best = b
	return best


func _crystal_plant(st: GameState, at: Vector3, n: int) -> void:
	var id := 7000 + st.bags.size()
	var p := Vector3(at.x, st.ground(at.x, at.z), at.z)
	st.apply(["bag", id, p, {"crystal": n}, "crystal"])


func _crystal_fit(st: GameState, at: Vector3) -> Vector3:
	if st.hero_fits(at.x, at.z):
		return Vector3(at.x, st.ground(at.x, at.z), at.z)
	for ring in range(1, 8):
		var r := float(ring) * 1.5
		for k in 8:
			var a := TAU * float(k) / 8.0
			var x := at.x + cos(a) * r
			var z := at.z + sin(a) * r
			if st.hero_fits(x, z):
				return Vector3(x, st.ground(x, z), z)
	return Vector3(at.x, st.ground(at.x, at.z), at.z)


func _crystal_kill(sim: Sim, kind: String, at: Vector3) -> GameState.Enemy:
	var e := sim.spawn_enemy(kind, at)
	e.pos = Vector3(at.x, sim.st.ground(at.x, at.z), at.z)
	e.lift = 0.0
	sim._damage_enemy(e, 99999.0, "sword")
	return e


## Тролль роняет 1, гоблин ничего, виверна с высоты — на землю под собой.
func _crystal_drop() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	var land := _crystal_fit(st, Vector3(40.0, 0.0, 40.0))
	_crystal_kill(sim, "troll", land)
	var pile := _crystal_near(st, land, 1)
	var got := 0
	var gap := -1.0
	if pile != null:
		got = int(pile.carry.get("crystal", 0))
		gap = _xy(pile.pos, land)
	var before := _crystal_bags(st).size()
	_crystal_kill(sim, "goblin", _crystal_fit(st, land + Vector3(6.0, 0.0, 0.0)))
	var goblin_bags := _crystal_bags(st).size()
	var air_at := _crystal_fit(st, land + Vector3(0.0, 0.0, 8.0))
	var wyvern := sim.spawn_enemy("wyvern", air_at)
	var ground_y := st.ground(air_at.x, air_at.z)
	wyvern.pos = Vector3(air_at.x, ground_y + 7.0, air_at.z)
	wyvern.lift = 7.0
	sim._damage_enemy(wyvern, 99999.0, "sword")
	var fallen := _crystal_near(st, air_at, 1)
	var air_gap := -1.0
	var air_y := -1.0
	if fallen != null and fallen != pile:
		air_gap = _xy(fallen.pos, air_at)
		air_y = fallen.pos.y
	elif fallen == pile:
		fallen = null
	var water := Vector3.ZERO
	var water_ok := 0
	var water_gap := -1.0
	for wet_cell in st.map.cells.size():
		if st.map.cells[wet_cell] != WorldMap.WATER:
			continue
		var center := WorldMap.cell_center(wet_cell)
		if st.hero_fits(center.x, center.z):
			continue
		water = center
		break
	if water != Vector3.ZERO:
		var wet := sim.spawn_enemy("troll", water)
		wet.pos = Vector3(water.x, st.ground(water.x, water.z), water.z)
		wet.lift = 0.0
		sim._damage_enemy(wet, 99999.0, "sword")
		var shore: GameState.Bag = null
		var shore_d := 1.0e9
		for id in st.bags:
			var b: GameState.Bag = st.bags[id]
			if b == pile or b == fallen or int(b.carry.get("crystal", 0)) <= 0:
				continue
			var d := _xy(b.pos, water)
			if d < shore_d:
				shore_d = d
				shore = b
		if shore != null and st.hero_fits(shore.pos.x, shore.pos.z):
			water_gap = shore_d
			water_ok = 1
	print("  кристаллы, выпадение: тролль %d зазор %.2f, гоблин %d→%d, виверна зазор %.2f высота %.1f (земля %.1f), вода %d сдвиг %.1f" % [got, gap, before, goblin_bags, air_gap, air_y, ground_y, water_ok, water_gap])
	return got == 1 and gap >= 0.0 and gap < 1.5 and goblin_bags == before and fallen != null and air_gap < 1.5 and absf(air_y - ground_y) < 0.05 and water_ok == 1 and water_gap > 0.5


func _crystal_hero() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var at := _crystal_fit(st, Vector3(42.0, 0.0, -30.0))
	_crystal_plant(st, at, 1)
	h.pos = at
	h.carry["wood"] = 0
	h.carry["stone"] = 0
	h.carry["iron"] = 0
	h.carry["crystal"] = 0
	sim.tick(Defs.TICK)
	var took := int(h.carry["crystal"])
	var left := _crystal_bags(st).size()
	h.carry["crystal"] = 0
	h.carry["wood"] = Defs.HERO_CARRY
	var full_at := _crystal_fit(st, at + Vector3(8.0, 0.0, 0.0))
	_crystal_plant(st, full_at, 2)
	h.pos = full_at
	sim.tick(Defs.TICK)
	var kept := 0
	for id in st.bags:
		var b: GameState.Bag = st.bags[id]
		if _xy(b.pos, full_at) < 1.5:
			kept = int(b.carry.get("crystal", 0))
	var pocket := int(h.carry["crystal"])
	print("  кристаллы, герой: подобрал %d, россыпей %d; полный карман кристалл %d, на земле %d" % [took, left, pocket, kept])
	return took == 1 and left == 0 and pocket == 0 and kept == 2


func _crystal_stay() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(0.0, st.ground(0.0, 0.0), 0.0)
	var at := _crystal_fit(st, Vector3(48.0, 0.0, 48.0))
	_crystal_plant(st, at, 1)
	st.phase_left = 0.05
	_army_ticks(sim, 0.3)
	sim._queue.clear()
	for e in st.enemies.keys():
		var foe: GameState.Enemy = st.enemies[e]
		if foe.camp < 0:
			st.enemies.erase(e)
	st.night_time = Defs.NIGHT_MIN
	_army_ticks(sim, Defs.DAY_LEN * 0.05 + 1.0)
	var pile := _crystal_near(st, at, 1)
	var n := 0
	var gap := -1.0
	if pile != null:
		n = int(pile.carry.get("crystal", 0))
		gap = _xy(pile.pos, at)
	print("  кристаллы, лежат: %d зазор %.2f, фаза %s" % [n, gap, st.phase])
	return n == 1 and gap < 0.2 and st.phase == "day"


func _crystal_yard(far: float) -> Dictionary:
	var pack := _worker_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hut: GameState.Struct = pack["hut"]
	sim.fill_hut()
	st.phase = "day"
	st.phase_left = 100000.0
	for n in st.nodes:
		if _xy(n.pos, hut.pos) < far + 8.0 and _xy(n.pos, hut.pos) > far - 8.0:
			n.left = 0
	var at := _crystal_fit(st, hut.pos + Vector3(far, 0.0, 4.0))
	_crystal_plant(st, at, 1)
	var hero: GameState.Hero = pack["hero"]
	hero.pos = Vector3(0.0, st.ground(0.0, 2.0), 2.0)
	return {"st": st, "sim": sim, "hut": hut, "at": at}


func _crystal_haul() -> bool:
	var scene := _crystal_yard(30.0)
	if scene.is_empty() or scene["hut"] == null:
		print("  кристаллы, работяги: нет хижины")
		return false
	var st: GameState = scene["st"]
	var sim: Sim = scene["sim"]
	var at: Vector3 = scene["at"]
	var crystal0 := int(st.stock.get("crystal", 0))
	var saw_crystal := {}
	var saw_work := {}
	var steps := int(round(25.0 / Defs.TICK))
	for _i in steps:
		sim.tick(Defs.TICK)
		sim.events.clear()
		for u in _worker_list(st):
			if String(u.job) == "crystal":
				saw_crystal[u.id] = true
			elif String(u.job) == "chop" or String(u.job) == "go" or String(u.job) == "haul" or String(u.job) == "fix":
				if not saw_crystal.has(u.id):
					saw_work[u.id] = true
	var gained := int(st.stock.get("crystal", 0)) - crystal0
	var gone := 1 if _crystal_near(st, at, 1) == null else 0
	print("  кристаллы, работяги: склад +%d, унесли %d, за россыпью %d, остальные %d" % [gained, gone, saw_crystal.size(), saw_work.size()])
	return gained == 1 and gone == 1 and saw_crystal.size() == 1 and saw_work.size() >= 1


func _crystal_far() -> bool:
	var scene := _crystal_yard(80.0)
	if scene.is_empty() or scene["hut"] == null:
		print("  кристаллы, далеко: нет хижины")
		return false
	var st: GameState = scene["st"]
	var sim: Sim = scene["sim"]
	var at: Vector3 = scene["at"]
	var crystal0 := int(st.stock.get("crystal", 0))
	var went := 0
	var steps := int(round(8.0 / Defs.TICK))
	for _i in steps:
		sim.tick(Defs.TICK)
		sim.events.clear()
		for u in _worker_list(st):
			if String(u.job) == "crystal":
				went = 1
	var gained := int(st.stock.get("crystal", 0)) - crystal0
	var still := 0
	var pile := _crystal_near(st, at, 1)
	if pile != null:
		still = int(pile.carry.get("crystal", 0))
	print("  кристаллы, далеко: склад +%d, шли %d, на земле %d" % [gained, went, still])
	return gained == 0 and went == 0 and still == 1


func _crystal_night() -> bool:
	var scene := _crystal_yard(30.0)
	if scene.is_empty() or scene["hut"] == null:
		print("  кристаллы, ночь: нет хижины")
		return false
	var st: GameState = scene["st"]
	var sim: Sim = scene["sim"]
	var at: Vector3 = scene["at"]
	st.phase = "night"
	st.phase_left = 0.0
	st.night_time = 0.0
	sim._queue.clear()
	var went := 0
	_army_ticks(sim, 4.0)
	for u in _worker_list(st):
		if String(u.job) == "crystal":
			went = 1
	var pile := _crystal_near(st, at, 1)
	var still := 0 if pile == null else int(pile.carry.get("crystal", 0))
	var torching := 0
	var alive := _worker_list(st)
	for u in alive:
		if String(u.job) == "torch" or bool(u.hidden) or String(u.job) == "home":
			torching += 1
	print("  кристаллы, ночь: шли %d, на земле %d, факел/дом %d из %d" % [went, still, torching, alive.size()])
	# Ночью россыпь не берут: либо зажигают факелы, либо уже прячутся. Без угрозы не все в хижине.
	return went == 0 and still == 1 and torching == alive.size() and alive.size() > 0


func _crystal_pair() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  кристаллы, двое: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	st.phase = "day"
	st.phase_left = 100000.0
	var a := _crystal_fit(st, hut.pos + Vector3(8.0, 0.0, 5.0))
	var b := _crystal_fit(st, hut.pos + Vector3(8.0, 0.0, -2.0))
	_crystal_plant(st, a, 1)
	_crystal_plant(st, b, 2)
	var hero: GameState.Hero = pack["hero"]
	hero.pos = Vector3(0.0, st.ground(0.0, 2.0), 2.0)
	var owners := {}
	var steps := int(round(6.0 / Defs.TICK))
	for _i in steps:
		sim.tick(Defs.TICK)
		sim.events.clear()
		for u in _worker_list(st):
			if String(u.job) != "crystal" or int(u.bag_id) < 0:
				continue
			owners[int(u.bag_id)] = u.id
	var people := {}
	for id in owners:
		people[owners[id]] = true
	print("  кристаллы, двое: россыпей %d, работяг %d" % [owners.size(), people.size()])
	return owners.size() >= 2 and people.size() >= 2


func _crystal_net() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var at := _crystal_fit(st, Vector3(36.0, 0.0, 28.0))
	sim.events.clear()
	_crystal_kill(sim, "troll", at)
	var dropped: Array = []
	for item in sim.events:
		var row: Array = item
		if String(row[0]) == "bag" and row.size() > 3 and row[2] != null:
			dropped = row
	var fresh := GameState.new(WorldMap.new(7))
	var seen := 0
	var kind := ""
	if dropped.size() > 3:
		fresh.apply(dropped)
		var pile := _crystal_near(fresh, at, 1)
		if pile != null:
			seen = int(pile.carry.get("crystal", 0))
		if dropped.size() > 4:
			kind = String(dropped[4])
	h.pos = at
	h.carry["crystal"] = 0
	sim.events.clear()
	sim.tick(Defs.TICK)
	var picked: Array = []
	for item in sim.events:
		var row: Array = item
		if String(row[0]) == "bag":
			picked = row
	if picked.size() > 2:
		fresh.apply(picked)
	var after := _crystal_bags(fresh).size()
	var pocket := int(h.carry.get("crystal", 0))
	var other := GameState.new(WorldMap.new(7))
	var st2 := GameState.new(WorldMap.new(7))
	var sim2 := Sim.new(st2, 7)
	sim2.add_hero(1)
	var hold := _crystal_fit(st2, Vector3(33.0, 0.0, 22.0))
	_crystal_kill(sim2, "ogre", hold)
	other.unpack_full(st2.pack_full())
	var full_n := 0
	var full_kind := ""
	for id in other.bags:
		var b: GameState.Bag = other.bags[id]
		full_n = int(b.carry.get("crystal", 0))
		full_kind = String(b.get("kind")) if b.get("kind") != null else ""
	print("  кристаллы, сеть: событие %d вид %s, после подбора россыпей %d в ноше %d, полный снимок %d вид %s" % [seen, kind, after, pocket, full_n, full_kind])
	return seen == 1 and kind == "crystal" and after == 0 and pocket == 1 and full_n == 2 and full_kind == "crystal"


func _crystal_bag() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var at := _crystal_fit(st, Vector3(44.0, 0.0, 18.0))
	h.pos = at
	h.carry["wood"] = 5
	sim.events.clear()
	sim._damage_hero(h, 99999.0)
	var bag: GameState.Bag = null
	var ev_n := 0
	for item in sim.events:
		var row: Array = item
		if String(row[0]) != "bag" or row[2] == null:
			continue
		ev_n = row.size()
		bag = st.bags.get(row[1])
	var wood := 0
	if bag != null:
		wood = int(bag.carry.get("wood", 0))
	h.alive = true
	h.hp = Defs.HERO_HP
	h.respawn = 0.0
	if bag != null:
		h.pos = bag.pos
	sim.tick(Defs.TICK)
	var back := int(h.carry.get("wood", 0))
	var gone := st.bags.size()
	print("  кристаллы, мешок: дерево %d, полей события %d, вернул %d, мешков %d" % [wood, ev_n, back, gone])
	return wood == 5 and ev_n == 4 and back == 5 and gone == 0


## Мешок упал во дворе. Подбор, сдача и работяга в одной точке, владелец есть только у сдачи.
func _hero_deposit_fx() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var fallen := sim.add_hero(1)
	var h := sim.add_hero(42)
	fallen.pos = h.pos
	fallen.carry.wood = 5
	fallen.carry.food = 2
	var cargo := fallen.carry.duplicate()
	var before := st.stock.duplicate()
	sim._damage_hero(fallen, fallen.hp)
	sim._tick_heroes(Defs.TICK)
	if h.carry != cargo or st.stock != before:
		return false
	sim._tick_heroes(Defs.TICK)
	sim._tick_heroes(Defs.TICK)
	var worker := GameState.Soldier.new()
	worker.pos = h.pos
	worker.carry_res = "stone"
	worker.carry_n = 3
	sim._worker_deposit(worker)
	var deposits := []
	for ev: Array in sim.events:
		if ev[0] == "fx" and ev[1] == "deposit":
			deposits.append([ev[3], ev[4]])
	print("  подбор, сдача героя и работяга: ", deposits)
	return deposits == [[null, null], [h.id, cargo], [null, null]] and h.carried() == 0 \
		and st.stock.wood == before.wood + 5 and st.stock.food == before.food + 2


## Состав волны на зерне 7: ночи подряд, без rng боя. Печатает, проверку не валит.
func _crystal_waves() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	for day in range(1, 10):
		st.day = day
		st.phase = "day"
		sim._start_night()
		if day != 4 and day != 7 and day != 9:
			continue
		var total := 0
		var parts := {}
		for item in sim._queue:
			var rec: Dictionary = item
			var who := String(rec["kind"])
			var n := int(Defs.ENEMIES[who].get("crystals", 0))
			if n <= 0:
				continue
			total += n
			parts[who] = int(parts.get(who, 0)) + 1
		print("  кристаллы, волна %d: %d (%s)" % [day, total, parts])
	return true


# ---------- второй отряд ----------

func _sq_n(st: GameState, squad: int, kind: String) -> int:
	var n := 0
	for u in _army_living(st):
		if int(u.squad) == squad and String(u.kind) == kind:
			n += 1
	return n


func _stand_hero(st: GameState, h: GameState.Hero, s: GameState.Struct) -> void:
	var fwd := GameState.struct_forward(s)
	var p := s.pos + fwd * 4.8
	h.pos = Vector3(p.x, st.ground(p.x, p.z), p.z)
	h.alive = true
	h.mount = -1


func _fill_home(sim: Sim, s: GameState.Struct) -> int:
	var n := 0
	for _i in 24:
		var kind := sim.st.recruit_kind(s)
		if kind == "":
			break
		sim._spawn_soldier(s, kind)
		n += 1
	return n


func _two_swords(sim: Sim, st: GameState) -> bool:
	var yard := _army_arm(st)
	if yard == null:
		return false
	yard.tier = 2
	_fill_home(sim, yard)
	return _sq_n(st, 0, "commander") == 1 and _sq_n(st, 1, "commander") == 1 and _sq_n(st, 0, "swordsman") == 5 and _sq_n(st, 1, "swordsman") == 5


func _band_dir(sim: Sim, squad: int) -> int:
	var b = sim._bands.get(squad)
	if b == null:
		return -1
	return int(b.dir)


func _band_post(sim: Sim, squad: int) -> Vector3:
	var b = sim._bands.get(squad)
	if b == null:
		return Vector3.ZERO
	return b.post


func _path_at_spawns(sim: Sim) -> Array:
	sim._dirty = true
	sim._rebuild_fields()
	var out: Array = []
	for i in Defs.SPAWNS.size():
		var at: Vector3 = Defs.SPAWNS[i]
		out.append(int(sim._field[WorldMap.cell_of(at.x, at.z)]))
	return out


func _archer_wall(st: GameState, p: Vector3) -> int:
	if not st.inside_walls(p):
		return -1
	if p.z > 12.0 and p.z < Defs.WALL:
		return 0
	if p.z < -12.0 and p.z > -Defs.WALL:
		return 1
	return -1


func _archer_walls(st: GameState) -> Vector2i:
	var south := 0
	var north := 0
	for u in _bow_archers(st):
		var side := _archer_wall(st, u.pos)
		if side == 0:
			south += 1
		elif side == 1:
			north += 1
	return Vector2i(south, north)


## Герой у казармы мечников покупает второй отряд. Повтор и пустой склад ничего не списывают.
func _sword_upgrade() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null:
		print("  улучшение мечников: ярус 0, списано 0/0/0, повторно 0, событие 0, пустой 0, руины 0")
		return false
	var h := sim.add_hero(1)
	st.stock = {"wood": 200, "stone": 200, "iron": 80, "crystal": 0}
	_stand_hero(st, h, yard)
	var opt: Dictionary = st.options_for(h).get("use", {})
	var hint := String(opt.get("text", ""))
	sim.command(1, ["use"])
	var wood := 200 - int(st.stock["wood"])
	var stone := 200 - int(st.stock["stone"])
	var iron := 80 - int(st.stock["iron"])
	var again_w := int(st.stock["wood"])
	var again_s := int(st.stock["stone"])
	var again_i := int(st.stock["iron"])
	sim.command(1, ["use"])
	var again := absi(int(st.stock["wood"]) - again_w) + absi(int(st.stock["stone"]) - again_s) + absi(int(st.stock["iron"]) - again_i)
	var ev: Array = []
	for item in sim.events:
		var row: Array = item
		if String(row[0]) == "struct" and int(row[1]) == yard.id:
			ev = row
	var fresh := GameState.new(WorldMap.new(7))
	if ev.size() > 4:
		fresh.apply(ev)
	var echoed := int(fresh.structs[yard.id].tier)
	var st0 := GameState.new(WorldMap.new(7))
	var sim0 := Sim.new(st0, 7)
	var yard0 := _army_arm(st0)
	var h0 := sim0.add_hero(1)
	st0.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	_stand_hero(st0, h0, yard0)
	sim0.command(1, ["use"])
	var drained := int(st0.stock["wood"]) + int(st0.stock["stone"]) + int(st0.stock["iron"])
	yard.hp = 0.0
	yard.hp = yard.max_hp
	var ruins := int(yard.tier)
	var named := 1 if hint.find("второй отряд") >= 0 else 0
	print("  улучшение мечников: ярус %d, списано %d/%d/%d, повторно %d, событие %d, пустой %d/%d, руины %d, подсказка %d" % [yard.tier, wood, stone, iron, again, echoed, yard0.tier, drained, ruins, named])
	return yard.tier == 2 and wood == 60 and stone == 40 and iron == 15 and again == 0 and echoed == 2 and yard0.tier == 1 and drained == 0 and ruins == 2 and named == 1


## До улучшения шесть бойцов. После — двенадцать, по командиру и пять мечников в отряде.
func _squad_train() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	var cap := int(Defs.STRUCT["barracks_sword"]["cap"])
	if yard == null:
		print("  набор отрядов: до 0, после 0, командиры 0/0, мечники 0/0")
		return false
	_army_stock(st, 400, 400)
	st.stock["iron"] = 80
	_army_span(sim, every * float(cap) + 0.4)
	var before := _army_living(st).size()
	yard.tier = 2
	_army_span(sim, every * float(cap) + 0.4)
	var c0 := _sq_n(st, 0, "commander")
	var c1 := _sq_n(st, 1, "commander")
	var s0 := _sq_n(st, 0, "swordsman")
	var s1 := _sq_n(st, 1, "swordsman")
	var after := _army_living(st).size()
	print("  набор отрядов: до %d, после %d, командиры %d/%d, мечники %d/%d" % [before, after, c0, c1, s0, s1])
	return before == cap and after == cap * 2 and c0 == 1 and c1 == 1 and s0 == cap - 1 and s1 == cap - 1


## Днём два строя не стоят друг в друге и не меняют цену пути врагов к камню души.
func _squad_pads() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null:
		print("  площадки: солдат 0, ближе всех 0.00, непроходимых 0, север 0, путь 0")
		return false
	var before: Array = _path_at_spawns(sim)
	yard.tier = 2
	_fill_home(sim, yard)
	_army_ticks(sim, 1.0)
	var after: Array = _path_at_spawns(sim)
	var diff := 0
	for i in mini(before.size(), after.size()):
		diff = maxi(diff, absi(int(before[i]) - int(after[i])))
	var men: Array = []
	for u in _army_living(st):
		if String(u.kind) == "worker" or String(u.kind) == "archer":
			continue
		men.append(u)
	var gap := 99.0
	var blocked := 0
	var north := 0
	for i in men.size():
		var a: GameState.Soldier = men[i]
		if not st.hero_fits(a.pos.x, a.pos.z):
			blocked += 1
		if a.pos.z < yard.pos.z - 4.0:
			north += 1
		for j in range(i + 1, men.size()):
			var b: GameState.Soldier = men[j]
			gap = minf(gap, _xy(a.pos, b.pos))
	if men.size() < 2:
		gap = 0.0
	print("  площадки: солдат %d, ближе всех %.2f, непроходимых %d, север %d, путь %d" % [men.size(), gap, blocked, north, diff])
	return men.size() == 12 and gap >= 1.2 and blocked == 0 and north >= 5 and diff == 0


## Десятая ночь. Командиры уже на юге, по одному отставшему ещё у казармы.
## Огр ближе к стене, но вурдалак добежит первым. Очередь ночи ещё не вышла.
func _band_night10() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _two_swords(sim, st):
		return false
	_army_stock(st, 0, 0)
	st.day = 10
	sim._start_night()
	if st.wave_dirs.size() != 4:
		return false
	var a := _commander_of(st, 0)
	var b := _commander_of(st, 1)
	var lag := [0.0, 0.0]
	_drop_squad(st, 0, 3.0, 32.0)
	_drop_squad(st, 1, -3.0, 32.0)
	var start_a := a.pos
	var start_b := b.pos
	for u: GameState.Soldier in st.soldiers.values():
		if u.kind == "swordsman" and u.slot_i == 1:
			u.pos = u.slot
			lag[u.squad] = _xy(u.pos, start_a if u.squad == 0 else start_b)
	_step_sim(sim)
	sim.spawn_enemy("ogre", Vector3(0, 0, 85)).lane = 0
	sim.spawn_enemy("ogre", Vector3(-40, 0, 0)).lane = 1
	sim.spawn_enemy("ghoul", Vector3(52, 0, 0)).lane = 2
	sim.spawn_enemy("zombie", Vector3(0, 0, -63)).lane = 3
	_army_ticks(sim, 2.0)
	var east := 0
	var west := 0
	for u: GameState.Soldier in st.soldiers.values():
		if u.kind == "swordsman" and u.pos.z > Defs.WALL:
			if u.squad == 0 and u.pos.x > start_a.x + 2.0:
				east += 1
			if u.squad == 1 and u.pos.x < start_b.x - 2.0:
				west += 1
	var dx0 := a.pos.x - start_a.x
	var dx1 := b.pos.x - start_b.x
	print("  ночь 10, 60 шагов, отставание %.1f/%.1f м, направления %d/%d, сдвиг X %.2f/%.2f м, мечников за ними %d/%d" % [lag[0], lag[1], _band_dir(sim, 0), _band_dir(sim, 1), dx0, dx1, east, west])
	return lag.min() > Defs.SORTIE_WAIT and _band_dir(sim, 0) == 2 and _band_dir(sim, 1) == 1 and dx0 > 4.0 and dx1 < -4.0 and east >= 3 and west >= 3


## Враг с юга уже бьёт западную стену. Второй отряд прикрывает восток
## и после прорыва, пока первый спешит во двор.
func _band_contact() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _two_swords(sim, st):
		return false
	st.day = 10
	sim._start_night()
	_army_stock(st, 0, 0)
	_drop_squad(st, 0, -3.0, 32.0)
	_drop_squad(st, 1, 3.0, 32.0)
	var a := _commander_of(st, 0)
	var b := _commander_of(st, 1)
	var wall := st.struct_at(WorldMap.cell_of(-Defs.WALL, 1.0))
	if wall == null or wall.kind != "wall":
		return false
	var east := sim.spawn_enemy("ghoul", Vector3(51, 0, 0))
	east.lane = 2
	_step_sim(sim)
	var west := sim.spawn_enemy("orc", wall.pos + Vector3(-2, 0, 0))
	west.lane = 0
	west.cd = 0.0
	sim._begin(west, -1, wall.id)
	var hp := wall.hp
	var x := a.pos.x
	_army_ticks(sim, 1.5)
	var split := _band_dir(sim, 0) == 1 and _band_dir(sim, 1) == 2
	var dx := a.pos.x - x
	print("  удар по западу, урон %.0f, направления %d/%d, первый X %.2f м" % [hp - wall.hp, _band_dir(sim, 0), _band_dir(sim, 1), dx])
	var hit := wall.hp < hp
	sim._damage_struct(wall, wall.hp, wall.pos, "orc")
	# Сам проход проверяем с порога пролома, независимо от обхода башен снаружи.
	west.pos = Vector3(-Defs.WALL, st.ground(-Defs.WALL, 1.0), 1.0)
	for _tick in int(round(1.4 / Defs.TICK)):
		_step_sim(sim)
		if st.inside_walls(west.pos):
			break
	var first: Sim.Band = sim._bands[0]
	var second: Sim.Band = sim._bands[1]
	print("  прорыв во двор %s, t=%.2f с, цели отрядов %d/%d, второй X %.2f м" % [st.inside_walls(west.pos), st.night_time, first.intruder, second.intruder, b.pos.x - 3.0])
	return hit and split and dx < -2.0 and st.inside_walls(west.pos) and first.intruder == west.id and second.intruder < 0 and second.dir == 2 and b.pos.x > 7.0


## Небольшое преимущество меняется каждый шаг. Удар по воротам важнее гонки.
func _band_gate() -> bool:
	var pack := _sortie_world([0, 1, 2, 3])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	st.day = 10
	var east := sim.spawn_enemy("orc", Vector3(50, 0, 0))
	var west := sim.spawn_enemy("orc", Vector3(-62, 0, 0))
	_step_sim(sim)
	var kept := true
	for i in 150:
		_hold_enemy(st, east, Vector3(50, 0, 0))
		_hold_enemy(st, west, Vector3(-49 - 2 * (i % 2), 0, 0))
		_step_sim(sim)
		kept = kept and _band_dir(sim, 0) == 2
	var gate := _south_gate(st)
	var orc := sim.spawn_enemy("orc", gate.pos + Vector3(0, 0, 2))
	orc.lane = 1
	orc.cd = 0.0
	sim._begin(orc, -1, gate.id)
	var hp := gate.hp
	_army_ticks(sim, 0.8)
	var post := _band_post(sim, 0)
	print("  близкие сроки, восток удержан %s, урон воротам %.0f, пост (%.1f, %.1f)" % [kept, hp - gate.hp, post.x, post.z])
	return kept and hp > gate.hp and _band_dir(sim, 0) == 0 and _south_meet(post)


## Юг тяжелее севера: первый отряд на юг, второй на север.
func _squad_dirs() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _two_swords(sim, st):
		print("  два направления: отряд 0 -1, отряд 1 -1")
		return false
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = [0, 3]
	_queue_lane(sim, "orc", 0, 4)
	_queue_lane(sim, "orc", 3, 1)
	_army_ticks(sim, 1.0)
	var d0 := _band_dir(sim, 0)
	var d1 := _band_dir(sim, 1)
	print("  два направления: отряд 0 %d, отряд 1 %d" % [d0, d1])
	return d0 == 0 and d1 == 3


## Враги только с юга: оба отряда туда, места встречи не ближе 4 м.
func _squad_same() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _two_swords(sim, st):
		print("  одно направление: направления -1/-1, места 0.0, командиры 0.0")
		return false
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = [0]
	_queue_lane(sim, "orc", 0, 3)
	_army_ticks(sim, 1.0)
	var p0 := _band_post(sim, 0)
	var p1 := _band_post(sim, 1)
	var posts := _xy(p0, p1)
	# До ворот уже выбрано место: остаток пути короткий, весь марш из казармы тут ни к чему.
	_drop_squad(st, 0, p0.x, Defs.WALL - 4.0)
	_drop_squad(st, 1, p1.x, Defs.WALL - 4.0)
	var leaders := 0.0
	var near := false
	var left := 18.0
	while left > 0.02:
		sim.tick(0.5)
		sim.events.clear()
		left -= 0.5
		p0 = _band_post(sim, 0)
		p1 = _band_post(sim, 1)
		posts = _xy(p0, p1)
		var a := _commander_of(st, 0)
		var b := _commander_of(st, 1)
		if a == null or b == null:
			continue
		leaders = _xy(a.pos, b.pos)
		if _xy(a.pos, p0) <= 3.0 and _xy(b.pos, p1) <= 3.0:
			near = true
			break
	var d0 := _band_dir(sim, 0)
	var d1 := _band_dir(sim, 1)
	print("  одно направление: направления %d/%d, места %.1f, командиры %.1f" % [d0, d1, posts, leaders])
	return d0 == 0 and d1 == 0 and posts >= 4.0 and near and leaders >= 4.0


func _drop_squad(st: GameState, squad: int, x: float, z: float) -> void:
	for u in _army_living(st):
		if int(u.squad) != squad:
			continue
		if String(u.kind) != "commander" and String(u.kind) != "swordsman":
			continue
		u.pos = Vector3(x, st.ground(x, z), z)


func _commander_of(st: GameState, squad: int) -> GameState.Soldier:
	for u in _army_living(st):
		if int(u.squad) == squad and String(u.kind) == "commander":
			return u
	return null


## Командир второго отряда погиб: его мечники у своей площадки, первый остаётся снаружи.
func _squad_back() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _two_swords(sim, st):
		print("  второй без командира: вышел 0, дома 99.0, первый снаружи 0")
		return false
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = [0]
	_queue_lane(sim, "orc", 0, 2)
	_army_ticks(sim, 1.0)
	var yard := _army_pad(st)
	# Северный сбор. Отражение южного через центр дома совпадает с ним, только
	# пока шеренга строится от центра: у мечников якорь — прежний двор.
	var pad1 := st.muster_point(yard, 1)
	var post1 := _band_post(sim, 1)
	var left := post1 != Vector3.ZERO
	if left:
		_drop_squad(st, 1, post1.x, Defs.WALL + 6.0)
		var lead0 := _commander_of(st, 0)
		var post0 := _band_post(sim, 0)
		if lead0 != null:
			lead0.pos = Vector3(post0.x, st.ground(post0.x, post0.z), post0.z)
	var chief := _commander_of(st, 1)
	if chief != null:
		chief.alive = false
		chief.hp = 0.0
		chief.cd = 0.0
	var home := false
	var home_d := 99.0
	var first_out := 0
	if left:
		var left_s := 28.0
		while left_s > 0.02:
			sim.tick(0.5)
			sim.events.clear()
			left_s -= 0.5
			var far := 0.0
			var outside := 0
			var n := 0
			for u in _army_living(st):
				if int(u.squad) != 1 or String(u.kind) != "swordsman":
					continue
				n += 1
				far = maxf(far, _xy(u.pos, pad1))
				if not st.inside_walls(u.pos):
					outside += 1
			home_d = far
			var lead := _commander_of(st, 0)
			first_out = 1 if lead != null and _south_meet(lead.pos) else 0
			if n >= 4 and outside == 0 and far <= 4.0 and first_out == 1:
				home = true
				break
	print("  второй без командира: вышел %d, дома %.1f, первый снаружи %d" % [1 if left else 0, home_d, first_out])
	return left and home and first_out == 1


## Погиб мечник второго отряда — следующий солдат приходит в него.
func _squad_refill() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null or not _two_swords(sim, st):
		print("  замена в отряде: новый отряд -1, мечников там 0")
		return false
	_army_stock(st, 80, 80)
	st.stock["iron"] = 20
	var seen := {}
	var victim: GameState.Soldier = null
	for u in _army_living(st):
		seen[int(u.id)] = true
		if victim == null and int(u.squad) == 1 and String(u.kind) == "swordsman":
			victim = u
	if victim == null:
		print("  замена в отряде: новый отряд -1, мечников там 0")
		return false
	victim.alive = false
	victim.hp = 0.0
	victim.cd = 0.0
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	sim.tick(every)
	sim.events.clear()
	var got := -1
	for u in _army_living(st):
		if seen.has(int(u.id)):
			continue
		if String(u.kind) == "swordsman":
			got = int(u.squad)
			break
	var there := _sq_n(st, 1, "swordsman")
	print("  замена в отряде: новый отряд %d, мечников там %d" % [got, there])
	return got == 1 and there == 5


## Десять лучников по пять у двух стен, шесть — по три. Без командира все у другой стены.
func _archer_split() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _two_swords(sim, st) or _bow_arm(st) == null:
		print("  лучники поровну: при 6 0/0, при 10 0/0, без командира 0/0")
		return false
	var bow := _bow_arm(st)
	bow.tier = 1
	for _i in 6:
		sim._spawn_soldier(bow, "archer")
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = [0, 3]
	_queue_lane(sim, "orc", 0, 4)
	_queue_lane(sim, "orc", 3, 1)
	var six := Vector2i.ZERO
	var left := 28.0
	while left > 0.02:
		sim.tick(0.5)
		sim.events.clear()
		left -= 0.5
		six = _archer_walls(st)
		if six.x == 3 and six.y == 3:
			break
	for _i in 4:
		sim._spawn_soldier(bow, "archer")
	var ten := Vector2i.ZERO
	left = 22.0
	while left > 0.02:
		sim.tick(0.5)
		sim.events.clear()
		left -= 0.5
		ten = _archer_walls(st)
		if ten.x == 5 and ten.y == 5:
			break
	var chief := _commander_of(st, 1)
	if chief != null:
		chief.alive = false
		chief.hp = 0.0
		chief.cd = 0.0
	# Обход хижины вдоль северной стены длиннее: щели в одну клетку больше нет.
	# На зерне 7 десятый лучник доходит примерно за 28 с, не за 22.
	var lone := Vector2i.ZERO
	left = 36.0
	while left > 0.02:
		sim.tick(0.5)
		sim.events.clear()
		left -= 0.5
		lone = _archer_walls(st)
		if lone.x + lone.y == 10 and (lone.x == 10 or lone.y == 10):
			break
	print("  лучники поровну: при 6 %d/%d, при 10 %d/%d, без командира %d/%d" % [six.x, six.y, ten.x, ten.y, lone.x, lone.y])
	return six.x == 3 and six.y == 3 and ten.x == 5 and ten.y == 5 and lone.x + lone.y == 10 and (lone.x == 10 or lone.y == 10)


## Казарма лучников: шесть, после покупки двенадцать, после второй — восемнадцать и ни одним больше.
func _bow_upgrade() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _bow_arm(st)
	var every := float(Defs.STRUCT["barracks_bow"]["every"])
	var cap := int(Defs.STRUCT["barracks_bow"]["cap"])
	if yard == null:
		print("  лучники, предел: до 0, после 0, ярус 0, списано 0/0/0")
		return false
	_army_stock(st, 400, 400)
	st.stock["iron"] = 120
	_army_span(sim, every * float(cap) + 0.4)
	var before := _army_kinds(_army_living(st), "archer")
	var h := sim.add_hero(1)
	_stand_hero(st, h, yard)
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	var iron0 := int(st.stock["iron"])
	sim.command(1, ["use"])
	var wood := wood0 - int(st.stock["wood"])
	var stone := stone0 - int(st.stock["stone"])
	var iron := iron0 - int(st.stock["iron"])
	_army_span(sim, every * 6.0 + 0.4)
	var after := _army_kinds(_army_living(st), "archer")
	_army_span(sim, every + 0.4)
	var later := _army_kinds(_army_living(st), "archer")
	var wood1 := int(st.stock["wood"])
	var stone1 := int(st.stock["stone"])
	var iron1 := int(st.stock["iron"])
	sim.command(1, ["use"])
	var wood2 := wood1 - int(st.stock["wood"])
	var stone2 := stone1 - int(st.stock["stone"])
	var iron2 := iron1 - int(st.stock["iron"])
	_army_span(sim, every * 6.0 + 0.4)
	var third := _army_kinds(_army_living(st), "archer")
	_army_span(sim, every + 0.4)
	var last := _army_kinds(_army_living(st), "archer")
	var wood3 := int(st.stock["wood"])
	var stone3 := int(st.stock["stone"])
	sim.command(1, ["use"])
	var free := absi(int(st.stock["wood"]) - wood3) + absi(int(st.stock["stone"]) - stone3)
	print("  лучники, предел: до %d, после %d, дальше %d, третий ярус %d, конец %d, ярус %d, списано %d/%d/%d и %d/%d/%d, сверх %d" % [before, after, later, third, last, yard.tier, wood, stone, iron, wood2, stone2, iron2, free])
	return before == cap and after == 12 and later == 12 and third == 18 and last == 18 and yard.tier == 3 and wood == 50 and stone == 30 and iron == 10 and wood2 == 80 and stone2 == 50 and iron2 == 20 and free == 0


## Номер отряда переживает снимок подвижных.
func _squad_snap() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	if yard == null:
		print("  снимок отряда: было -1, стало -1")
		return false
	_army_stock(st, 40, 40)
	_army_ticks(sim, every + 0.2)
	var list := _army_living(st)
	if list.is_empty():
		print("  снимок отряда: было -1, стало -1")
		return false
	var man: GameState.Soldier = list[0]
	man.squad = 1
	var fresh := GameState.new(WorldMap.new(7))
	for packet in st.pack_dynamic():
		fresh.unpack_dynamic(packet, 1)
	var back := _army_living(fresh)
	var got := -1
	if back.size() == 1:
		got = int(back[0].squad)
	print("  снимок отряда: было %d, стало %d" % [int(man.squad), got])
	return got == 1


## Общее окно остаётся доступным и после последнего улучшения любой казармы.
func _army_roster_access() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	for yard: GameState.Struct in [_army_arm(st), _bow_arm(st), _musket_arm(st)]:
		h.pos = yard.pos
		yard.tier = 3 if yard.kind == "barracks_bow" else 2
		if st.options_for(h).get("army") != yard:
			print("  нет окна армии у %s после последнего улучшения" % yard.kind)
			return false
		yard.hp = 0.0
		if st.options_for(h).has("army"):
			return false
		yard.hp = yard.max_hp
		h.alive = false
		if st.options_for(h).has("army"):
			return false
		h.alive = true
	h.pos = Vector3.ZERO
	print("  состав доступен у всех трёх казарм")
	return not st.options_for(h).has("army")


## Полная казарма. Меньшая квота не отзывает живого с поста и не отменяет сам пост.
func _army_quota_post() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var bow := _bow_arm(st)
	var tower := _crew_gate(st, "ballista")
	if tower == null or not _bow_fill(sim, st):
		return false
	_crew_hero_at(st, h, tower)
	sim.command(1, ["crew"])
	var man := st.crew_man(tower)
	if man == null:
		return false
	_stand_hero(st, h, bow)
	var every := float(Defs.STRUCT[bow.kind]["every"])
	var cap := st.train_cap(bow)
	var cost: Dictionary = Defs.SOLDIERS["archer"]["cost"]
	st.stock = cost.duplicate()
	sim.command(1, ["army_quota", bow.id, "archer", -1])
	if st.crew_man(tower) != man or man.kind != "archer" or st.soldiers_alive(bow.id) != cap:
		return false
	sim._damage_soldier(man, man.hp)
	sim._tick_barracks(every)
	if st.soldiers_alive(bow.id) != cap - 1 or st.stock != cost or tower.post <= 0 or st.crew_man(tower) != null:
		print("  после снижения квоты казарма не должна заменять погибшего")
		return false
	_step_sim(sim)
	var serving := st.crew_man(tower)
	if serving == null or serving == man or st.stock != cost or st.soldiers_alive(bow.id) != cap - 1:
		return false
	sim.command(1, ["army_quota", bow.id, "archer", 1])
	sim._tick_barracks(every)
	var replacement := st.crew_man(tower)
	for key in cost:
		if int(st.stock[key]) != 0:
			return false
	print("  запасной занял пост, после возврата квоты казарма пополнила строй за %s" % Defs.cost_text(cost))
	return replacement == serving and replacement.kind == "archer" and st.soldiers_alive(bow.id) == cap


## Два шага по одному составу до следующего тика. Подключение с нуля и поток событий
## должны дать ту же очередь, даже если на клиенте нет симуляции.
func _army_quota_net() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bow := _bow_arm(st)
	var h := sim.add_hero(1)
	var other := sim.add_hero(2)
	_stand_hero(st, h, bow)
	other.pos = h.pos
	var before := st.stock.duplicate()
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	sim.events.clear()
	var less := ["army_quota", bow.id, "archer", -1]
	sim.command(1, less)
	sim.command(2, less)
	if st.stock != before or sim.events.size() != 2:
		print("  два шага квоты до тика, событий %d" % sim.events.size())
		return false
	for ev in sim.events:
		client.apply(ev)
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	# Оба игрока прибавляют последнее место. Лишнее нажатие не создаёт третьего.
	sim.events.clear()
	var more := ["army_quota", bow.id, "archer", 1]
	sim.command(1, more)
	sim.command(1, more)
	sim.command(2, more)
	h.pos = Vector3.ZERO
	sim.command(1, less)
	sim.command(2, ["army_quota", bow.id, "archer", -2])
	sim.command(2, ["army_quota", bow.id, "worker", -1])
	sim.command(2, ["army_quota", bow.id, "mage", 1])
	sim.command(2, ["army_quota", -1, "archer", -1])
	if sim.events.size() != 2 or st.stock != before:
		return false
	var cap := st.train_cap(bow)
	var host_n := _fill_home(sim, bow)
	var client_n := _fill_home(Sim.new(client, 7), client.structs[bow.id])
	var late_n := _fill_home(Sim.new(late, 7), late.structs[bow.id])
	print("  квота лучников по событиям %d, по снимку %d, после возврата мест %d" % [client_n, late_n, host_n])
	return client_n == cap - 2 and late_n == client_n and host_n == cap


func _army_time_is(st: GameState, kind: String, seconds: int, reason: String = "") -> bool:
	var row := _army_row(st, kind)
	var wait := String(row.get("wait", ""))
	if row.get("seconds") == seconds and (wait == "" if seconds > 0 else wait.containsn(reason)):
		return true
	print("  %s: ждали %d с «%s», в составе %s с «%s»" % [kind, seconds, reason, row.get("seconds", "—"), wait])
	return false


## Заказаны все места, но ни одно ещё не занято. При смене роли срок остаётся у здания.
func _army_quota_timer() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bow := _bow_arm(st)
	var h := sim.add_hero(1)
	_stand_hero(st, h, bow)
	var every := float(Defs.STRUCT[bow.kind]["every"])
	st.stock["food"] = 47
	if st.army_available() != 0 or not _army_time_is(st, "archer", ceili(every)):
		return false
	sim._tick_barracks(every - 2.25)
	if not _army_time_is(st, "archer", 3):
		return false
	st.day = 8
	sim.command(1, st.specialty_offer(h, bow.id, "longbow").cmd)
	sim.command(1, ["army_quota", bow.id, "longbow", 1])
	if not _army_time_is(st, "longbow", 0, "лучник"):
		return false
	for i in st.train_cap(bow):
		sim.command(1, ["army_quota", bow.id, "archer", -1])
	if not _army_time_is(st, "archer", 0, "нет заказа") or not _army_time_is(st, "longbow", 3):
		return false
	sim._tick_barracks(2.0)
	if not _army_time_is(st, "longbow", 1) or st.soldiers_alive(bow.id) != 0:
		return false
	sim._tick_barracks(0.25)
	print("  квота: после смены заказа оставшиеся 3 с перешли от лучника к стрелку")
	return st.soldiers_alive(bow.id, "longbow") == 1 and _army_time_is(st, "longbow", 0, "квота выполнена")


## Мечник дешевле командира, но обойти его не может. Перенос квоты не освобождает место.
func _army_quota_wait() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	_stand_hero(st, sim.add_hero(1), sword)
	var every := float(Defs.STRUCT[sword.kind]["every"])
	st.stock["food"] = 20
	sim._tick_barracks(every - 1.5)
	st.stock["food"] = int(st.recruit_cost("commander").food) - 1
	sim._tick_barracks(0.5)
	if not _army_time_is(st, "commander", 0, "1 еды") or not _army_time_is(st, "swordsman", 0, "командир"):
		return false
	if not _army_time_is(st, "archer", 1):
		return false
	st.stock["food"] = 20
	if not _army_time_is(st, "commander", 2):
		return false
	sim._tick_barracks(1.5)
	if not _army_time_is(st, "swordsman", ceili(every)):
		return false
	_fill_home(sim, sword)
	_fill_home(sim, bow)
	_army_shift(sim, sword, "swordsman", "archer", 1)
	if not _army_time_is(st, "archer", 0, "мест") or not _army_time_is(st, "swordsman", 0, "выше квоты"):
		return false
	var man: GameState.Soldier = _living_kind(st, "swordsman")[0]
	sim._damage_soldier(man, man.hp)
	if not _army_time_is(st, "archer", ceili(float(Defs.STRUCT[bow.kind]["every"]))):
		return false
	bow.hp = 0.0
	print("  квота: ожидание командира, еды и места, возобновление и остановка при разрушении")
	return _army_time_is(st, "archer", 0, "ремонт")


## Подключение посреди подготовки и обычные снимки по обе стороны границы секунды.
func _army_quota_timer_net() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bow := _bow_arm(st)
	_stand_hero(st, sim.add_hero(1), bow)
	st.stock["food"] = 20
	var every := float(Defs.STRUCT[bow.kind]["every"])
	sim._tick_barracks(every - 5.0)
	var client := GameState.new(st.map)
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	if not _army_time_is(client, "archer", 5):
		return false
	for left: float in [4.01, 4.0, 3.99, 1.0, 0.01]:
		bow.train = every - left
		for packet in st.pack_dynamic():
			client.unpack_dynamic(bytes_to_var(var_to_bytes(packet)), -1)
		if not _army_time_is(client, "archer", ceili(left)) or client.army_roster() != st.army_roster():
			return false
	sim.events.clear()
	for i in st.train_cap(bow):
		sim.command(1, ["army_quota", bow.id, "archer", -1])
	for ev in sim.events:
		client.apply(ev)
	print("  квота у клиента: подключение за 5 с до выхода, границы секунд и отмена заказа")
	return _army_time_is(client, "archer", 0, "нет заказа") and client.army_roster() == st.army_roster()


## Подготовка и списание должны использовать ту же цену, которую видит игрок.
func _army_recruit_cost() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT[yard.kind]["every"])
	for kind: String in ["commander", "swordsman"]:
		var price: Dictionary = Defs.SOLDIERS[kind]["cost"]
		st.stock = {}
		var ring := st.train_ring(yard)
		if ring.get("cost") != price or ring.get("short") != st.shortage_text(price):
			print("  цена подготовки %s не совпала с ценой найма" % kind)
			return false
		sim._tick_barracks(every)
		if not _living_kind(st, kind).is_empty():
			return false
		st.stock = price.duplicate()
		sim._tick_barracks(every)
		if _living_kind(st, kind).size() != 1:
			return false
		for key in price:
			if int(st.stock[key]) != 0:
				return false
		print("  %s, списано %s" % [kind, Defs.cost_text(price)])
	return true


## Две казармы и два одновременных выбора расходуют одно общее решение.
func _specialty_choices() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	var h := sim.add_hero(1)
	var other := sim.add_hero(2)
	_stand_hero(st, h, sword)
	_stand_hero(st, other, bow)
	var stock := st.stock.duplicate()
	var cap := st.army_capacity()
	var before := st.army_roster()
	var first := ["specialty", bow.id, "longbow", 0]
	var points := {7: 0, 8: 1, 10: 1, 11: 2, 13: 2, 14: 3, 20: 3}
	for d: int in points:
		st.day = d
		if st.specialty_points() != points[d]:
			return false
	st.day = 7
	sim.command(2, first)
	if before.size() != Defs.ARMY_ROLES.size() or st.army_roster() != before or st.army_capacity() != cap:
		return false
	st.day = 8
	var offer := st.specialty_offer(other, bow.id, "longbow")
	if not offer.ok or offer.selected or offer.cmd != first or offer.reason != "" or offer.title == "" or offer.text == "":
		return false
	st.phase = "night"
	sim.command(2, first)
	st.phase = "day"
	var at_bow := other.pos
	other.pos = Vector3.ZERO
	sim.command(2, first)
	other.pos = at_bow
	bow.hp = 0.0
	sim.command(2, first)
	bow.hp = bow.max_hp
	sim.command(2, ["specialty", bow.id, "longbow"])
	sim.command(2, ["specialty", bow.id, "longbow", "0"])
	sim.command(1, first)
	sim.command(1, ["specialty", sword.id, "shieldbearer", 0])
	sim.command(2, ["specialty", bow.id, "banner_orc", 0])
	if st.army_capacity() != cap:
		return false
	st.day = 11
	var client := GameState.new(st.map)
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	sim.events.clear()
	sim.command(2, first)
	sim.command(1, ["specialty", sword.id, "guardian", 0])
	sim.command(2, first)
	sim.command(1, ["specialty", sword.id, "longbow", 1])
	sim.command(1, ["army_quota", sword.id, "guardian", 1])
	if st.army_capacity() != cap + 2 or st.army_available() != 2 or sim.events.size() != 1:
		print("  после одного выбора свободно %d вместо 2, событий %d" % [st.army_available(), sim.events.size()])
		return false
	if st.army_roster().size() != before.size() + 1 or _army_row(st, "longbow").get("quota") != 0:
		return false
	offer = st.specialty_offer(other, bow.id, "longbow")
	if offer.ok or not offer.selected or offer.reason == "" or st.specialty_points() != 1:
		return false
	var after := st.army_roster()
	for i in before.size():
		var row: Dictionary = after[i]
		if row.kind != before[i].kind or row.quota != before[i].quota:
			return false
	sim.command(1, ["specialty", sword.id, "guardian", 1])
	sim.command(2, ["specialty", bow.id, "greatsword", 2])
	for ev in sim.events:
		client.apply(bytes_to_var(var_to_bytes(ev)))
	var late := GameState.new(st.map)
	late.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	for side: GameState in [st, client, late]:
		if side.specialties != ["longbow", "guardian"] or side.specialty_points() != 0:
			return false
		if side.stock != stock or side.army_capacity() != cap + 4 or side.army_available() != 4:
			return false
		if side.army_roster() != st.army_roster() or not _army_row(side, "greatsword").is_empty():
			return false
	print("  на 11-й день выбраны две роли, по событиям и при входе свободны четыре места")
	# Накопленные места можно разделить между обычной ролью и открытой.
	for kind: String in ["archer", "guardian", "guardian", "longbow", "swordsman"]:
		sim.command(2, ["army_quota", bow.id, kind, 1])
	if st.army_available() != 0 or _army_row(st, "archer").quota != 7 or _army_row(st, "guardian").quota != 2:
		return false
	if _army_row(st, "longbow").quota != 1 or _army_row(st, "swordsman").quota != 5:
		return false
	sword.hp = 0.0
	if _army_row(st, "guardian").requirement == "" or st.recruit_kind(sword) != "":
		return false
	sword.hp = sword.max_hp
	return _fill_home(sim, sword) == 8 and _fill_home(sim, bow) == 8


func _specialty_recruits() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	var h := sim.add_hero(1)
	_stand_hero(st, h, sword)
	st.day = 14
	for kind: String in Defs.SPECIALTY_ROLES:
		var offer := st.specialty_offer(h, sword.id, kind)
		if not offer.ok or offer.cmd != ["specialty", sword.id, kind, Defs.SPECIALTY_ROLES.find(kind)]:
			return false
		sim.command(1, offer.cmd)
	if st.army_available() != 6:
		print("  три отложенных решения дали %d мест вместо 6" % st.army_available())
		return false
	if _fill_home(sim, sword) != 6 or _fill_home(sim, bow) != 6 or _living_kind(st, "commander").size() != 1:
		return false
	var every := float(Defs.STRUCT[sword.kind]["every"])
	for kind: String in Defs.SPECIALTY_ROLES:
		var yard := bow if kind == "longbow" else sword
		var price := 6 if kind == "longbow" else 7
		for i in 2:
			sim.command(1, ["army_quota", sword.id, kind, 1])
			st.stock["food"] = price - 1
			var ring := st.train_ring(yard)
			if ring.get("kind") != kind or ring.cost.food != price or ring.short == "":
				return false
			sim._tick_barracks(every)
			if _living_kind(st, kind).size() != i:
				return false
			st.stock["food"] = price
			sim._tick_barracks(every)
			if _living_kind(st, kind).size() != i + 1 or st.stock["food"] != 0:
				return false
	sim.command(1, ["army_quota", sword.id, "guardian", 1])
	if st.army_available() != 0 or _army_row(st, "guardian").quota != 2:
		return false
	var veteran: GameState.Soldier = _living_kind(st, "guardian")[0]
	sim._earn_xp(veteran, Defs.VETERAN_XP)
	_army_shift(sim, sword, "guardian", "longbow", 1)
	if not veteran.alive or not veteran.veteran() or veteran.kind != "guardian" or st.recruit_kind(bow) != "":
		return false
	var joined := GameState.new(st.map)
	joined.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	if joined.army_roster() != st.army_roster() or not joined.soldiers[veteran.id].veteran():
		return false
	sim._damage_soldier(veteran, veteran.hp)
	if st.recruit_kind(sword) != "" or st.recruit_kind(bow) != "longbow":
		return false
	_fill_home(sim, bow)
	# Специалисты не должны закрывать собой потери обычных бойцов в той же казарме.
	for kind: String in ["swordsman", "archer"]:
		var man: GameState.Soldier = _living_kind(st, kind)[0]
		sim._damage_soldier(man, man.hp)
		var home := st.structs[man.home]
		if st.recruit_kind(home) != kind or _fill_home(sim, home) != 1:
			return false
	print("  найм за 7/7/6 еды, ветеран сохранил роль, после потерь пополняются мечники и лучники")
	return true


func _army_row(st: GameState, kind: String) -> Dictionary:
	for row: Dictionary in st.call("army_roster"):
		if row["kind"] == kind:
			return row
	return {}


func _army_shift(sim: Sim, yard: GameState.Struct, from: String, to: String, count: int) -> void:
	for i in count:
		sim.command(1, ["army_quota", yard.id, from, -1])
		sim.command(1, ["army_quota", yard.id, to, 1])


## Живые занимают физические места, даже когда игрок уже распределил их иначе.
func _army_pool() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	var h := sim.add_hero(1)
	var other := sim.add_hero(2)
	_stand_hero(st, h, sword)
	_stand_hero(st, other, bow)
	if not st.has_method("army_roster"):
		print("  нет общего состава армии")
		return false
	var cap := st.train_cap(sword) + st.train_cap(bow)
	if st.call("army_capacity") != cap or st.call("army_available") != 0:
		return false
	_fill_home(sim, sword)
	_fill_home(sim, bow)
	var veteran: GameState.Soldier = _living_kind(st, "swordsman")[0]
	veteran.xp = 12
	var commander := _army_row(st, "commander")
	if commander["can_add"] or commander["can_remove"] or commander["quota"] != 1:
		return false
	sim.command(1, ["army_quota", sword.id, "commander", -1])
	sim.command(1, ["army_quota", sword.id, "swordsman", -1])
	if st.call("army_available") != 1 or not _army_row(st, "archer")["can_add"]:
		return false
	# Разные казармы и разные роли, последнее место одно.
	sim.command(2, ["army_quota", bow.id, "archer", 1])
	sim.command(1, ["army_quota", sword.id, "swordsman", 1])
	var row := _army_row(st, "archer")
	if row["queued"] != 1 or row["can_add"] or row["quota"] != st.train_cap(bow) + 1 or st.call("army_available") != 0:
		return false
	if not veteran.alive or veteran.kind != "swordsman" or veteran.xp != 12 or st.recruit_kind(bow) != "":
		return false
	sim._damage_soldier(veteran, veteran.hp)
	if st.recruit_kind(sword) != "" or st.recruit_kind(bow) != "archer":
		return false
	var price: Dictionary = row["cost"]
	st.stock = {}
	if _army_row(st, "archer")["short"] != st.shortage_text(price):
		return false
	st.stock = price.duplicate()
	sim._tick_barracks(float(Defs.STRUCT[bow.kind]["every"]))
	var n := st.soldiers_alive(bow.id)
	print("  общее место после гибели мечника занял лучник, лучников %d, всего %d" % [n, _army_living(st).size()])
	return n == st.train_cap(bow) + 1 and _army_living(st).size() == cap and st.recruit_kind(bow) == ""


## После переноса мест строй не повторяет номера и отряд по-прежнему выбирает цель.
func _army_extra() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	var h := sim.add_hero(1)
	_stand_hero(st, h, bow)
	var n := st.train_cap(bow)
	_army_shift(sim, bow, "archer", "swordsman", n)
	var count := _fill_home(sim, sword)
	if count != st.train_cap(sword) + n or st.recruit_kind(bow) != "":
		print("  после переноса мест мечников с командиром %d" % count)
		return false
	if st.roster_caps()["swordsman_cap"] != count - 1 or st.barracks_line(sword).find("%d из %d" % [count, count]) < 0:
		print("  подсказка и состав должны учитывать заказ: ", st.barracks_line(sword))
		return false
	var slots := {}
	var places := {}
	for u: GameState.Soldier in _army_living(st):
		if u.squad != 0 or slots.has(u.slot_i) or places.has(u.slot) or not st.hero_fits(u.slot.x, u.slot.z):
			return false
		slots[u.slot_i] = true
		places[u.slot] = true
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = [0]
	_queue_lane(sim, "orc", 0, 1)
	var arrived := _wait_south(sim, st, 50.0)
	print("  мечников с командиром %d, разных мест %d, дошли до южной цели %s" % [count, places.size(), arrived])
	return arrived and _sq_n(st, 0, "commander") == 1 and _sq_n(st, 0, "swordsman") == count - 1


func _army_rebuild() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	var h := sim.add_hero(1)
	_stand_hero(st, h, sword)
	if not st.has_method("army_roster"):
		return false
	var cap := st.train_cap(sword) + st.train_cap(bow)
	var inf := _of_kind(st, "infirmary")
	inf.built = true
	inf.hp = inf.max_hp
	if _army_row(st, "doctor")["requirement"] == "" or _army_row(st, "mage")["can_add"]:
		return false
	inf.tier = 2
	var nest := _of_kind(st, "griffin_nest")
	nest.built = true
	cap += st.train_cap(inf) + st.train_cap(nest)
	_army_shift(sim, sword, "archer", "swordsman", 2)
	sim.command(1, ["army_quota", sword.id, "archer", -1])
	sim.command(1, ["army_quota", sword.id, "griffin", 1])
	sim.command(1, ["army_quota", sword.id, "mage", 1])
	if st.call("army_available") != 1 or _army_row(st, "griffin")["quota"] != 1 or _army_row(st, "doctor")["quota"] != Defs.DOCTORS_PER_SQUAD:
		return false
	var desired: int = _army_row(st, "swordsman")["quota"]
	sword.hp = 0.0
	var ruined := _army_row(st, "swordsman")
	if ruined["quota"] != desired or ruined["requirement"] == "" or st.recruit_kind(sword) != "" or st.recruit_kind(inf) != "":
		return false
	var fresh := GameState.new(st.map)
	fresh.unpack_full(st.pack_full())
	if fresh.call("army_capacity") != st.train_cap(bow) + 1 or _army_row(fresh, "swordsman")["quota"] != desired:
		return false
	sword.hp = sword.max_hp
	fresh.apply(st.struct_event(sword))
	print("  после восстановления мест %d, заказ мечников %d" % [fresh.call("army_capacity"), desired])
	return fresh.call("army_capacity") == cap and fresh.call("army_available") == 1 and _army_row(fresh, "swordsman")["quota"] == desired and fresh.recruit_kind(fresh.structs[sword.id]) == "commander"


## Места стрелков общие для двух отрядов. Ушедший во второй отряд
## возвращается к той же казарме и не должен потерять место при замене соседа.
func _army_extra_bow() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	var musket := _musket_arm(st)
	var h := sim.add_hero(1)
	_stand_hero(st, h, musket)
	bow.tier = 2
	var men := st.train_cap(sword) - 1
	_army_shift(sim, musket, "swordsman", "archer", men)
	_army_shift(sim, musket, "musketeer", "archer", st.train_cap(musket))
	var want := st.train_cap(bow) + st.train_cap(musket) + men
	if _fill_home(sim, sword) != 1 or _fill_home(sim, bow) != want:
		return false
	var places := {}
	for u: GameState.Soldier in _bow_archers(st):
		if places.has(u.slot) or not sim._inside_stand(u.slot.x, u.slot.z):
			return false
		places[u.slot] = true
	sword.tier = 2
	if _fill_home(sim, sword) != 1 or _sq_n(st, 1, "commander") != 1:
		return false
	sim._prepare_bands()
	var victim: GameState.Soldier = _bow_archers(st).back()
	sim._damage_soldier(victim, victim.hp)
	if _fill_home(sim, bow) != 1:
		return false
	sim._prepare_bands()
	var slots := {}
	for u: GameState.Soldier in _bow_archers(st):
		if slots.has(u.slot_i):
			return false
		slots[u.slot_i] = true
	var a := _sq_n(st, 0, "archer")
	var b := _sq_n(st, 1, "archer")
	print("  лучники после замены %d/%d, мест %d, заказ %d" % [a, b, slots.size(), want])
	return absi(a - b) <= 1 and a + b == want and slots.size() == want


## Место командира не отдаётся соседнему зданию, даже если его казарма
## ещё не успела выпустить первого бойца. Работяги в расход мест не входят.
func _army_reserved() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	var h := sim.add_hero(1)
	_stand_hero(st, h, sword)
	var hut := _of_kind(st, "hut")
	hut.built = true
	hut.hp = hut.max_hp
	_fill_home(sim, hut)
	var inf := _of_kind(st, "infirmary")
	inf.built = true
	inf.hp = inf.max_hp
	inf.tier = 2
	var men := st.train_cap(sword) - 1
	_army_shift(sim, sword, "swordsman", "doctor", men)
	_army_shift(sim, sword, "archer", "doctor", st.train_cap(bow))
	var want := men + st.train_cap(bow) + st.train_cap(inf)
	if _fill_home(sim, inf) != want or st.recruit_kind(sword) != "commander":
		return false
	var places := {}
	for u: GameState.Soldier in _living_kind(st, "doctor"):
		if not sim._inside_stand(u.slot.x, u.slot.z) or places.has(u.slot) or _xy(u.slot, st.muster_point(sword)) > Defs.SORTIE_WAIT:
			print("  нет подходящего места доктора у отряда: ", u.slot)
			return false
		places[u.slot] = true
	var leader := sim._spawn_soldier(sword, "commander")
	_army_shift(sim, sword, "doctor", "archer", 1)
	sim._damage_soldier(leader, leader.hp)
	if st.recruit_kind(bow) != "" or st.recruit_kind(sword) != "commander":
		return false
	print("  мест докторов %d, место командира сохранено, работяг %d" % [places.size(), st.soldiers_alive(hut.id)])
	return st.soldiers_alive(hut.id) == st.train_cap(hut)


## Панель состава: командир — число отрядов, мечники — место без командира.
## Лучник на орудии, на ярусе и во дворе — разные группы. «Вышка» только у построенной.
func _roster_caps() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not st.has_method("roster_caps"):
		print("  состав: функции нет")
		return false
	var sword := _army_arm(st)
	var bow := _bow_arm(st)
	var wall := _struct_near(st, "wall", Vector3(8.0, 0.0, Defs.WALL))
	var other := _struct_near(st, "wall", Vector3(-8.0, 0.0, Defs.WALL))
	var gate := _crew_gate(st, "ballista")
	var mage_yard := _mage_arm(st)
	if sword == null or bow == null or wall == null or other == null or gate == null or mage_yard == null:
		print("  состав: нет казармы, стены или орудия")
		return false
	var squad := int(Defs.STRUCT["barracks_sword"]["cap"])
	var men := squad - 1
	sim._spawn_soldier(sword, "commander")
	sim._spawn_soldier(sword, "swordsman")
	sim._spawn_soldier(sword, "swordsman")
	sim._spawn_soldier(sword, "swordsman")
	var before: Dictionary = st.roster_caps()
	sword.tier = 2
	var after: Dictionary = st.roster_caps()
	wall.tier = 2
	other.tier = 2
	var yard_a := sim._spawn_soldier(bow, "archer")
	var walk_a := sim._spawn_soldier(bow, "archer")
	var wall_a := sim._spawn_soldier(bow, "archer")
	var gun_a := sim._spawn_soldier(bow, "archer")
	var dead := sim._spawn_soldier(bow, "archer")
	dead.alive = false
	dead.hp = 0.0
	var mage := sim._spawn_soldier(mage_yard, "mage")
	var gy := st.ground(wall.pos.x, wall.pos.z)
	wall_a.pos = Vector3(wall.pos.x, gy + Defs.WALL2_TOP, wall.pos.z)
	# Ноги ещё на земле, хотя клетка уже сегмента: это свободный, не «стена».
	walk_a.pos = Vector3(wall.pos.x, gy, wall.pos.z)
	var inward := Vector3(wall.pos.x, 0.0, wall.pos.z - 4.0)
	yard_a.pos = Vector3(inward.x, st.ground(inward.x, inward.z), inward.z)
	var og := st.ground(other.pos.x, other.pos.z)
	mage.pos = Vector3(other.pos.x, og + Defs.WALL2_TOP, other.pos.z)
	gate.post = 1
	gate.crew = gun_a.id
	gate.post_kind = "archer"
	gun_a.crew = gate.id
	var approach := Vector3(gate.pos.x, 0.0, Defs.WALL - 6.0)
	gun_a.pos = Vector3(approach.x, st.ground(approach.x, approach.z), approach.z)
	var plain: Dictionary = st.roster_caps()
	var plain_line := String(plain.get("archer_line", ""))
	var watch := _watch_build(st)
	if watch == null:
		print("  состав: вышки нет на карте")
		return false
	var zero: Dictionary = st.roster_caps()
	var zero_line := String(zero.get("archer_line", ""))
	var scout := sim._spawn_soldier(bow, "archer")
	watch.post = 1
	watch.crew = scout.id
	watch.post_kind = "archer"
	scout.crew = watch.id
	scout.pos = Vector3(watch.pos.x, watch.top, watch.pos.z)
	var up: Dictionary = st.roster_caps()
	var up_line := String(up.get("archer_line", ""))
	var cap_ok := int(before.get("commander_cap", -1)) == 1 and int(before.get("swordsman_cap", -1)) == men
	cap_ok = cap_ok and int(after.get("commander_cap", -1)) == 2 and int(after.get("swordsman_cap", -1)) == men * 2
	cap_ok = cap_ok and int(before.get("commander_n", -1)) == 1 and int(before.get("swordsman_n", -1)) == 3
	cap_ok = cap_ok and int(after.get("swordsman_cap", -1)) != st.train_cap(sword)
	cap_ok = cap_ok and int(before.get("commander_cap", -1)) != st.train_cap(sword)
	var want_plain := "2 своб · 1 стена · 1 оруд"
	var want_zero := "2 своб · 1 стена · 1 оруд · 0 вышка"
	var want_up := "2 своб · 1 стена · 1 оруд · 1 вышка"
	var bow_ok := plain_line == want_plain and zero_line == want_zero and up_line == want_up
	bow_ok = bow_ok and not plain_line.contains("вышка") and zero_line.contains("вышка")
	bow_ok = bow_ok and int(up.get("archer_free", -1)) == 2 and int(up.get("archer_wall", -1)) == 1
	bow_ok = bow_ok and int(up.get("archer_gun", -1)) == 1 and int(up.get("archer_tower", -1)) == 1
	var living := 0
	for u in st.soldiers.values():
		var man: GameState.Soldier = u
		if man.alive and man.kind == "archer":
			living += 1
	var sum := int(up.get("archer_free", 0)) + int(up.get("archer_wall", 0)) + int(up.get("archer_gun", 0)) + int(up.get("archer_tower", 0))
	bow_ok = bow_ok and sum == living and living == 5
	print("  состав: командир %d из %d, потом %d из %d; мечники %d из %d, потом %d из %d; «%s» | «%s» | «%s»" % [int(before.get("commander_n", -1)), int(before.get("commander_cap", -1)), int(after.get("commander_n", -1)), int(after.get("commander_cap", -1)), int(before.get("swordsman_n", -1)), int(before.get("swordsman_cap", -1)), int(after.get("swordsman_n", -1)), int(after.get("swordsman_cap", -1)), plain_line, zero_line, up_line])
	return cap_ok and bow_ok and men == 5 and men * 2 == 10


# ---------- круг подготовки ----------

## Круг подготовки: доля срока, нехватка, предел, руины и та же доля у клиента.
func _train_ring() -> bool:
	var ok := true
	ok = _train_half() and ok
	ok = _train_short() and ok
	ok = _train_cap() and ok
	ok = _train_ruins() and ok
	ok = _train_net() and ok
	return ok


func _train_half() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	if yard == null or not st.has_method("train_ring"):
		print("  круг, доля: вид нет, на половине 0.00, после выхода 1.00")
		return false
	_army_stock(st, 100, 100)
	_army_ticks(sim, every * 0.5)
	var mid: Dictionary = st.train_ring(yard)
	var mid_kind := String(mid.get("kind", "нет"))
	var mid_frac: float = float(mid.get("frac", -1.0))
	_army_ticks(sim, every * 0.5 + 0.2)
	var after: Dictionary = st.train_ring(yard)
	var after_frac: float = float(after.get("frac", 1.0))
	var born := _army_living(st).size()
	print("  круг, доля: вид %s, на половине %.2f, после выхода %.2f, солдат %d" % [mid_kind, mid_frac, after_frac, born])
	return mid_kind == "commander" and mid_frac >= 0.45 and mid_frac <= 0.55 and born == 1 and after_frac < 0.1


func _train_short() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null or not st.has_method("train_ring"):
		print("  круг, нехватка: доля 1.00, текст «» / «дерево 10, камень 10»")
		return false
	_army_stock(st, 0, 0)
	# С двумя полями склад пополнится уже через 10 с. Огород кормит командира лишь к концу минуты.
	for field in st.structs:
		if field.kind == "farm":
			field.hp = 0.0
	_army_ticks(sim, 30.0)
	var view: Dictionary = st.train_ring(yard)
	var kind := String(view.get("kind", ""))
	var cost: Dictionary = Defs.SOLDIERS[kind]["cost"] if Defs.SOLDIERS.has(kind) else {}
	var want := st.shortage_text(cost)
	var got := String(view.get("short", ""))
	var frac: float = float(view.get("frac", -1.0))
	_army_ticks(sim, 10.0)
	var later: Dictionary = st.train_ring(yard)
	var frac2: float = float(later.get("frac", -1.0))
	print("  круг, нехватка: доля %.2f→%.2f, текст «%s» / «%s»" % [frac, frac2, got, want])
	return kind != "" and got == want and got != "" and absf(frac2 - frac) <= 0.001 and frac < 0.05


func _train_cap() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var cap := int(Defs.STRUCT["barracks_sword"]["cap"])
	if yard == null or not st.has_method("train_ring"):
		print("  круг, предел: солдат 0 из %d, показ есть" % cap)
		return false
	_army_stock(st, 100, 100)
	sim.fill_barracks()
	var n := st.soldiers_alive(yard.id)
	var view: Dictionary = st.train_ring(yard)
	var shown := "есть" if not view.is_empty() else "нет"
	print("  круг, предел: солдат %d из %d, показ %s" % [n, cap, shown])
	return n == cap and view.is_empty()


func _train_ruins() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	if yard == null or not st.has_method("train_ring"):
		print("  круг, руины: до удара показ нет, после показ есть")
		return false
	_army_stock(st, 100, 100)
	_army_ticks(sim, every * 0.5)
	var before: Dictionary = st.train_ring(yard)
	yard.hp = 0.0
	var after: Dictionary = st.train_ring(yard)
	var was := "есть" if not before.is_empty() else "нет"
	var now := "есть" if not after.is_empty() else "нет"
	print("  круг, руины: до удара показ %s, после показ %s" % [was, now])
	return not before.is_empty() and after.is_empty()


func _train_net() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var every := float(Defs.STRUCT["barracks_sword"]["every"])
	if yard == null or not st.has_method("train_ring"):
		print("  круг, сеть: доля 0.00 против 0.50, вид нет/commander")
		return false
	_army_stock(st, 100, 100)
	_army_ticks(sim, every * 0.5)
	var host: Dictionary = st.train_ring(yard)
	var fresh := GameState.new(WorldMap.new(7))
	for s: GameState.Struct in st.structs:
		fresh.apply(st.struct_event(s))
	fresh.apply(["stock", st.stock.duplicate()])
	for packet in st.pack_dynamic():
		fresh.unpack_dynamic(packet, -1)
	var back := _army_pad(fresh)
	var got: Dictionary = fresh.train_ring(back) if back != null else {}
	var hk := String(host.get("kind", "нет"))
	var gk := String(got.get("kind", "нет"))
	var hf: float = float(host.get("frac", -1.0))
	var gf: float = float(got.get("frac", -1.0))
	print("  круг, сеть: доля %.2f против %.2f, вид %s/%s" % [gf, hf, gk, hk])
	return hk != "" and hk == gk and absf(hf - gf) <= 0.03


# ---------- каменоломня ----------

func _quarry_gate_steps(sim: Sim, q: GameState.Struct) -> int:
	var origin := sim._friend_goal_cell(Vector3(0.0, 0.0, Defs.WALL + 6.0))
	var reach := sim._dial_friend(origin, PackedInt32Array())
	var cell := WorldMap.cell_of(q.pos.x, q.pos.z)
	if cell < 0 or cell >= reach.size() or int(reach[cell]) >= Sim.INF:
		cell = sim._friend_goal_cell(q.pos)
	if cell < 0 or cell >= reach.size():
		return Sim.INF
	return int(reach[cell])


func _quarry_camp_dist(q: GameState.Struct) -> float:
	var best := 1.0e9
	for raw in Defs.CAMPS:
		var camp: Dictionary = raw
		var at: Vector3 = camp["at"]
		best = minf(best, _xy(q.pos, at))
	return best


func _quarry_pad_ok(st: GameState, q: GameState.Struct) -> bool:
	if q.cells.size() < 9:
		return false
	for c in q.cells:
		var cell := int(c)
		var ctr := WorldMap.cell_center(cell)
		if absf(ctr.x) <= Defs.WALL + 2.0 and absf(ctr.z) <= Defs.WALL + 2.0:
			return false
		if st.map.cells[cell] != WorldMap.OPEN or not st.hero_can_enter(cell):
			return false
	return _quarry_camp_dist(q) >= 22.0


func _spawn_costs(sim: Sim) -> Array:
	var out: Array = []
	for i in Defs.SPAWNS.size():
		var p: Vector3 = Defs.SPAWNS[i]
		out.append(int(sim._field[WorldMap.cell_of(p.x, p.z)]))
	return out


func _field_sum(sim: Sim) -> int:
	var sum := 0
	for i in sim._field.size():
		var v := int(sim._field[i])
		if v < Sim.INF:
			sum += v
	return sum


## Площадка на зёрнах 7, 11, 23: снаружи стен, по проходимым клеткам, не ближе 22 м к стоянкам, от южных ворот есть путь.
func _quarry_place() -> bool:
	var bits: Array[String] = []
	var good := true
	for seed_v in [7, 11, 23]:
		var seed := int(seed_v)
		var st := GameState.new(WorldMap.new(seed))
		var q := _of_kind(st, "quarry")
		if q == null:
			bits.append("%d нет" % seed)
			good = false
			continue
		var sim := Sim.new(st, seed)
		var steps := _quarry_gate_steps(sim, q)
		var camp := _quarry_camp_dist(q)
		bits.append("%d (%.0f, %.0f) путь %d стоянка %.0f" % [seed, q.pos.x, q.pos.z, steps, camp])
		if not _quarry_pad_ok(st, q) or steps >= Sim.INF or steps <= 0:
			good = false
	var line := ""
	for i in bits.size():
		if i > 0:
			line += ", "
		line += bits[i]
	print("  каменоломня, место: %s" % line)
	return good


## 40 дерева строят, камень не тратится. 39 дерева — площадка остаётся пустой.
func _quarry_build() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var q := _of_kind(st, "quarry")
	if q == null:
		print("  каменоломня, постройка: построена 0, дерево −0 (ждали 40), камень 0, при 39 построена 0")
		return false
	st.stock = {"wood": 40, "stone": 0, "iron": 0, "crystal": 0}
	h.pos = q.pos
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	sim.command(1, ["use"])
	var wood := 40 - int(st.stock["wood"])
	var stone := int(st.stock["stone"])
	var built: bool = q.built
	var st2 := GameState.new(WorldMap.new(7))
	var sim2 := Sim.new(st2, 7)
	var h2 := sim2.add_hero(1)
	var q2 := _of_kind(st2, "quarry")
	st2.stock = {"wood": 39, "stone": 0, "iron": 0, "crystal": 0}
	h2.pos = q2.pos
	sim2.command(1, ["use"])
	var poor: bool = q2.built
	var left := int(st2.stock["wood"])
	print("  каменоломня, постройка: построена %d, дерево −%d (ждали 40), камень %d, при 39 построена %d (дерева %d)" % [1 if built else 0, wood, stone, 1 if poor else 0, left])
	return built and wood == 40 and stone == 0 and not poor and left == 39


## Путь врагов к камню души не меняется. За ночь 3 каменоломню не бьют и не выбирают целью.
func _quarry_foes() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var q := _of_kind(st, "quarry")
	if q == null:
		print("  каменоломня, враги: путь 0/0, прочность 0→0, цель 0")
		return false
	var before: Array = _spawn_costs(sim)
	var sum0 := _field_sum(sim)
	st.stock = {"wood": 80, "stone": 0, "iron": 0, "crystal": 0}
	h.pos = q.pos
	sim.command(1, ["use"])
	_army_ticks(sim, 1.0)
	var after: Array = _spawn_costs(sim)
	var sum1 := _field_sum(sim)
	var same_path := sum0 == sum1
	for i in before.size():
		if int(before[i]) != int(after[i]):
			same_path = false
	var hp0 := q.hp
	var max0 := q.max_hp
	var built0: bool = q.built
	var blocks0: bool = q.blocks
	var burn0 := q.burn
	h.pos = Defs.HERO_SPAWN
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	st.day = 3
	st.phase = "day"
	st.phase_left = 0.2
	var aimed := {}
	var ticks := 0
	var limit := int(160.0 / Defs.TICK)
	while ticks < limit and st.over == "":
		sim.tick(Defs.TICK)
		sim.events.clear()
		ticks += 1
		st.sanctuary.hp = st.sanctuary.max_hp
		for e in st.enemies.values():
			var foe: GameState.Enemy = e
			if int(foe.target_struct) == q.id:
				aimed[foe.id] = true
		if st.phase == "day" and ticks > 30:
			break
	var held := q.hp == hp0 and q.max_hp == max0 and q.built == built0 and q.blocks == blocks0 and q.burn == burn0
	var south0 := int(before[0]) if before.size() > 0 else -1
	var south1 := int(after[0]) if after.size() > 0 else -1
	print("  каменоломня, враги: путь %d/%d сумма %d/%d, прочность %.0f→%.0f, построена %d, цель %d" % [south0, south1, sum0, sum1, hp0, q.hp, 1 if q.built else 0, aimed.size()])
	return same_path and held and aimed.is_empty() and q.built


func _quarry_zero_stone(st: GameState) -> void:
	for n in st.nodes:
		if n.kind == "stone" or n.kind == "rock":
			n.left = 0
	st._rebuild_node_block()


func _quarry_raise(sim: Sim, q: GameState.Struct) -> void:
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	h.pos = q.pos
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	sim.command(1, ["use"])


## Залежи камня пусты, каменоломня построена: за 100 с дня склад получает камень, забой не кончается.
func _quarry_mine() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	var q: GameState.Struct = _of_kind(pack["st"], "quarry")
	if hut == null or q == null:
		print("  каменоломня, добыча: камень +0 за 100 с, кончилась 0; залежи +0")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	hut.mode = 1
	_quarry_raise(sim, q)
	_quarry_zero_stone(st)
	st.phase_left = 1000.0
	var stone0 := int(st.stock["stone"])
	_army_ticks(sim, 100.0)
	var stone := int(st.stock["stone"]) - stone0
	var hands := 0
	for u in _worker_list(st):
		if String(u.carry_res) == "stone":
			hands += int(u.carry_n)
	var ended := 0 if q.built and q.hp == q.max_hp and q.blocks == false else 1
	var pack2 := _worker_world()
	var st2: GameState = pack2["st"]
	var sim2: Sim = pack2["sim"]
	var hut2: GameState.Struct = pack2["hut"]
	sim2.fill_hut()
	hut2.mode = 1
	st2.phase_left = 1000.0
	var dep0 := int(st2.stock["stone"])
	_army_ticks(sim2, 100.0)
	var dep := int(st2.stock["stone"]) - dep0
	print("  каменоломня, добыча: камень +%d за 100 с (в руках %d), кончилась %d; залежи +%d" % [stone, hands, ended, dep])
	return stone > 0 and ended == 0 and dep > 0


func _quarry_spot(st: GameState) -> Vector3:
	for x in [15.0, 11.0, -13.0, 19.0, -17.0]:
		for z in [35.0, 39.0, 43.0]:
			if st.map.cells[WorldMap.cell_of(x, z)] != WorldMap.OPEN:
				continue
			if not st.hero_fits(x, z):
				continue
			return Vector3(x, st.ground(x, z), z)
	return Vector3(15.0, 0.0, 35.0)


func _quarry_at(u: GameState.Soldier, q: GameState.Struct) -> bool:
	return int(u.node_id) < 0 and _xy(u.aim_pos, q.pos) <= 4.0


## Одна залежь ближе каменоломни — идут к ней. Выработана — идут в каменоломню, и не в одну точку.
func _quarry_nearer() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	var q: GameState.Struct = _of_kind(pack["st"], "quarry")
	if hut == null or q == null:
		print("  каменоломня, ближе: к залежи 0, в каменоломню 0, мест 0")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	hut.mode = 1
	_quarry_raise(sim, q)
	var node: GameState.ResNode = null
	for n in st.nodes:
		if n.kind == "stone":
			node = n
			break
	if node == null:
		print("  каменоломня, ближе: к залежи 0, в каменоломню 0, мест 0")
		return false
	var spot := _quarry_spot(st)
	node.pos = spot
	node.left = int(Defs.NODES["stone"]["hits"])
	for n in st.nodes:
		if n == node:
			continue
		if n.kind == "stone" or n.kind == "rock":
			n.left = 0
	st._index_nodes()
	st.phase_left = 1000.0
	for u in _worker_list(st):
		u.job = ""
		u.node_id = -1
		u.carry_n = 0
		u.carry_res = ""
	_army_ticks(sim, 4.0)
	var to_node := 0
	var alive := _worker_list(st).size()
	for u in _worker_list(st):
		if int(u.node_id) == node.id:
			to_node += 1
	node.left = 0
	st._rebuild_node_block()
	for u in _worker_list(st):
		u.job = ""
		u.node_id = -1
		u.carry_n = 0
		u.carry_res = ""
		u.aim_pos = Vector3.ZERO
	_army_ticks(sim, 4.0)
	var to_q := 0
	var places: Array[Vector3] = []
	for u in _worker_list(st):
		if not _quarry_at(u, q):
			continue
		to_q += 1
		var fresh := true
		for p in places:
			if _xy(p, u.aim_pos) < 0.8:
				fresh = false
		if fresh:
			places.append(u.aim_pos)
	print("  каменоломня, ближе: к залежи %d из %d, в каменоломню %d, мест %d" % [to_node, alive, to_q, places.size()])
	return alive > 0 and to_node == alive and to_q == alive and places.size() == alive


## Не построена — работяги идут к залежам, как раньше.
func _quarry_unbuilt() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	var q: GameState.Struct = _of_kind(pack["st"], "quarry")
	if hut == null or q == null or q.built:
		print("  каменоломня, без неё: площадка 0, к залежи 0, в каменоломню 0")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	hut.mode = 1
	st.phase_left = 1000.0
	_army_ticks(sim, 4.0)
	var nodes := 0
	var quarry := 0
	for u in _worker_list(st):
		if int(u.node_id) >= 0:
			nodes += 1
		if _quarry_at(u, q):
			quarry += 1
	print("  каменоломня, без неё: площадка 1, к залежи %d, в каменоломню %d" % [nodes, quarry])
	return nodes == _worker_list(st).size() and nodes > 0 and quarry == 0


## Живая тварь стоянки в 10 м — каменоломню пропускают.
func _quarry_beast() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	var q: GameState.Struct = _of_kind(pack["st"], "quarry")
	if hut == null or q == null:
		print("  каменоломня, стоянка: выбрали 0 (ждали 0)")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	hut.mode = 1
	_quarry_raise(sim, q)
	_quarry_zero_stone(st)
	st.phase_left = 1000.0
	sim.spawn_enemy("wolf", q.pos + Vector3(10.0, 0.0, 0.0), 0)
	for u in _worker_list(st):
		u.job = ""
		u.node_id = -1
		u.carry_n = 0
	_army_ticks(sim, 4.0)
	var chose := 0
	for u in _worker_list(st):
		if _quarry_at(u, q):
			chose += 1
	print("  каменоломня, стоянка: выбрали %d (ждали 0), живых %d" % [chose, _worker_list(st).size()])
	return chose == 0 and _worker_list(st).size() > 0


## Удар по построенной даёт 2 камня. По площадке — ничего. Клиент видит то же правило.
func _quarry_hero() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var q := _of_kind(st, "quarry")
	if q == null:
		print("  каменоломня, герой: недостроенная +0, построенная +0 (ждали 2), клиент 0")
		return false
	h.pos = q.pos
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	for n in st.nodes:
		if _xy(n.pos, q.pos) < Defs.GATHER_REACH + 1.0:
			n.left = 0
	st._rebuild_node_block()
	sim.command(1, ["atk", Vector3(0, 0, -1)])
	_army_ticks(sim, 0.5)
	var bare := int(h.carry["stone"])
	st.stock["wood"] = 40
	sim.events.clear()
	sim.command(1, ["use"])
	var client := GameState.new(WorldMap.new(7))
	for ev in sim.events:
		if String(ev[0]) == "struct" and int(ev[1]) == q.id:
			client.apply(ev)
	h.attack_cd = 0.0
	sim.command(1, ["atk", Vector3(0, 0, -1)])
	_army_ticks(sim, 0.5)
	var got := int(h.carry["stone"])
	var ch := GameState.Hero.new()
	ch.id = 1
	ch.alive = true
	ch.pos = h.pos
	client.heroes[1] = ch
	var client_gain := 0
	if client.has_method("gather_target"):
		var raw: Variant = client.call("gather_target", ch, Vector3(0, 0, -1))
		if raw is Dictionary:
			var info: Dictionary = raw
			client_gain = int(info.get("gain", 0))
	print("  каменоломня, герой: недостроенная +%d, построенная +%d (ждали %d), клиент %d" % [bare, got, Defs.QUARRY_GAIN, client_gain])
	return bare == 0 and got == Defs.QUARRY_GAIN and client_gain == Defs.QUARRY_GAIN and q.built


## Текст хижины называет следующий режим, и use переключает именно на него.
func _quarry_hint() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  каменоломня, подсказка: нет, режим -1")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var h: GameState.Hero = pack["hero"]
	sim.fill_hut()
	h.pos = hut.pos
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	var ok_all := true
	var shown := ""
	var seq := ""
	for _i in Defs.HUT_MODE.size():
		var nxt := (int(hut.mode) + 1) % Defs.HUT_MODE.size()
		var want: String = Defs.HUT_MODE[nxt]
		var opt: Dictionary = st.options_for(h).get("use", {})
		var text := String(opt.get("text", ""))
		var line := st.hut_line(hut)
		if text != line or text.find("сменить на " + want) < 0:
			ok_all = false
		shown = text
		sim.command(1, ["use"])
		seq += str(int(hut.mode))
		if int(hut.mode) != nxt:
			ok_all = false
	print("  каменоломня, подсказка: «%s» ряд %s" % [shown, seq])
	return ok_all and seq == "1230"


# ---------- шахта ----------

func _mine_gate_steps(sim: Sim, m: GameState.Struct) -> int:
	var best: GameState.Struct = null
	var best_d := 1.0e9
	for s in sim.st.structs:
		if s.kind != "gate":
			continue
		var d := _xy(s.pos, m.pos)
		if d < best_d:
			best_d = d
			best = s
	if best == null:
		return Sim.INF
	var out := best.pos + GameState.struct_forward(best) * 6.0
	var origin := sim._friend_goal_cell(out)
	var reach := sim._dial_friend(origin, PackedInt32Array())
	var cell := WorldMap.cell_of(m.pos.x, m.pos.z)
	if cell < 0 or cell >= reach.size() or int(reach[cell]) >= Sim.INF:
		cell = sim._friend_goal_cell(m.pos)
	if cell < 0 or cell >= reach.size():
		return Sim.INF
	return int(reach[cell])


func _mine_across(st: GameState, m: GameState.Struct) -> bool:
	if m.pos.z >= WorldMap.river_z(m.pos.x):
		return false
	if m.cells.size() < 9:
		return false
	for c in m.cells:
		var cell := int(c)
		var ctr := WorldMap.cell_center(cell)
		if ctr.z >= WorldMap.river_z(ctr.x):
			return false
		if st.map.cells[cell] != WorldMap.OPEN or not st.hero_can_enter(cell):
			return false
	return _quarry_camp_dist(m) >= Defs.QUARRY_CAMP


func _mine_raise(sim: Sim, m: GameState.Struct) -> void:
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	h.pos = m.pos
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	sim.command(1, ["use"])


func _iron_left(st: GameState) -> int:
	var n := 0
	for node in st.nodes:
		if node.kind == "iron":
			n += int(node.left)
	return n


## Площадка на зёрнах 7, 11, 23: за рекой, по проходимым клеткам, от ближайших ворот есть путь.
func _mine_place() -> bool:
	var bits: Array[String] = []
	var good := true
	for seed_v in [7, 11, 23]:
		var seed := int(seed_v)
		var st := GameState.new(WorldMap.new(seed))
		var m := _of_kind(st, "mine")
		if m == null:
			bits.append("%d нет" % seed)
			good = false
			continue
		var sim := Sim.new(st, seed)
		var steps := _mine_gate_steps(sim, m)
		bits.append("%d (%.0f, %.0f) путь %d река %.0f стоянка %.0f" % [seed, m.pos.x, m.pos.z, steps, WorldMap.river_z(m.pos.x), _quarry_camp_dist(m)])
		if not _mine_across(st, m) or steps >= Sim.INF or steps <= 0:
			good = false
	var line := ""
	for i in bits.size():
		if i > 0:
			line += ", "
		line += bits[i]
	print("  шахта, место: %s" % line)
	return good


## 50 дерева строят, остальное не тратится. 49 дерева — площадка пустая.
func _mine_build() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var m := _of_kind(st, "mine")
	if m == null:
		print("  шахта, постройка: построена 0, дерево −0 (ждали 50), железо 0, при 49 построена 0")
		return false
	st.stock = {"wood": 50, "stone": 0, "iron": 0, "crystal": 0}
	h.pos = m.pos
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	sim.command(1, ["use"])
	var wood := 50 - int(st.stock["wood"])
	var iron := int(st.stock["iron"])
	var built: bool = m.built
	var st2 := GameState.new(WorldMap.new(7))
	var sim2 := Sim.new(st2, 7)
	var h2 := sim2.add_hero(1)
	var m2 := _of_kind(st2, "mine")
	st2.stock = {"wood": 49, "stone": 0, "iron": 0, "crystal": 0}
	h2.pos = m2.pos
	sim2.command(1, ["use"])
	var poor: bool = m2.built
	print("  шахта, постройка: построена %d, дерево −%d (ждали 50), железо %d, при 49 построена %d (дерева %d)" % [1 if built else 0, wood, iron, 1 if poor else 0, int(st2.stock["wood"])])
	return built and wood == 50 and iron == 0 and not poor and int(st2.stock["wood"]) == 49


## Путь врагов к камню души не меняется, шахту целью не выбирают.
func _mine_foes() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var m := _of_kind(st, "mine")
	if m == null:
		print("  шахта, враги: путь 0/0, цель 0")
		return false
	var before: Array = _spawn_costs(sim)
	var sum0 := _field_sum(sim)
	st.stock = {"wood": 80, "stone": 0, "iron": 0, "crystal": 0}
	h.pos = m.pos
	sim.command(1, ["use"])
	_army_ticks(sim, 1.0)
	var after: Array = _spawn_costs(sim)
	var sum1 := _field_sum(sim)
	var same := sum0 == sum1
	for i in before.size():
		if int(before[i]) != int(after[i]):
			same = false
	h.pos = Defs.HERO_SPAWN
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	st.day = 3
	st.phase = "day"
	st.phase_left = 0.2
	var aimed := {}
	var ticks := 0
	var limit := int(40.0 / Defs.TICK)
	while ticks < limit and st.over == "":
		sim.tick(Defs.TICK)
		sim.events.clear()
		ticks += 1
		st.sanctuary.hp = st.sanctuary.max_hp
		for e in st.enemies.values():
			var foe: GameState.Enemy = e
			if int(foe.target_struct) == m.id:
				aimed[foe.id] = true
		if st.phase == "day" and ticks > 30:
			break
	var south0 := int(before[0]) if before.size() > 0 else -1
	var south1 := int(after[0]) if after.size() > 0 else -1
	print("  шахта, враги: путь %d/%d сумма %d/%d, прочность %.0f→%.0f, цель %d" % [south0, south1, sum0, sum1, m.max_hp, m.hp, aimed.size()])
	return same and aimed.is_empty() and m.built and m.hp == m.max_hp and not m.blocks


## Без шахты круг из четырёх. С шахтой — из пяти, «железо» после «камня», и текст называет следующий.
func _mine_modes() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  шахта, режим: без неё нет, с ней нет")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var h: GameState.Hero = pack["hero"]
	sim.fill_hut()
	h.pos = hut.pos
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	var seq3 := ""
	var clean := true
	for _i in Defs.HUT_MODE.size():
		var nxt := (int(hut.mode) + 1) % Defs.HUT_MODE.size()
		var want: String = Defs.HUT_MODE[nxt]
		var opt: Dictionary = st.options_for(h).get("use", {})
		var text := String(opt.get("text", ""))
		if text != st.hut_line(hut) or text.find("сменить на " + want) < 0 or text.find("железо") >= 0:
			clean = false
		sim.command(1, ["use"])
		seq3 += str(int(hut.mode))
		if int(hut.mode) != nxt:
			clean = false
	var m := _of_kind(st, "mine")
	var seq4 := "нет"
	var saw := false
	if m != null:
		_mine_raise(sim, m)
		h.pos = hut.pos
		h.pos.y = st.ground(h.pos.x, h.pos.z)
		hut.mode = 0
		seq4 = ""
		for _i in 5:
			var opt4: Dictionary = st.options_for(h).get("use", {})
			var text4 := String(opt4.get("text", ""))
			if text4 != st.hut_line(hut):
				clean = false
			if text4.find("сменить на железо") >= 0:
				saw = true
			var before := int(hut.mode)
			sim.command(1, ["use"])
			seq4 += str(int(hut.mode))
			if before == 2 and int(hut.mode) != 3:
				clean = false
	print("  шахта, режим: без неё %s, с ней %s, железо %d" % [seq3, seq4, 1 if saw else 0])
	return clean and seq3 == "1230" and seq4 == "12340" and saw


## Режим «железо»: за 200 с дня на складе прибавляется железо, залежи iron не тронуты.
func _mine_dig() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	var m: GameState.Struct = _of_kind(pack["st"], "mine")
	if hut == null or m == null:
		print("  шахта, добыча: железо +0 за 200 с, залежи 0")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	_mine_raise(sim, m)
	hut.mode = 2
	# Носильщики врага днём законно выбирают дальние залежи, здесь мерим только своих работяг.
	var drop: Array[int] = []
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if foe.kind == "hauler":
			drop.append(foe.id)
	for id in drop:
		st.enemies.erase(id)
	var left0 := _iron_left(st)
	st.phase_left = 1000.0
	var iron0 := int(st.stock.get("iron", 0))
	_army_ticks(sim, 200.0)
	var iron := int(st.stock.get("iron", 0)) - iron0
	var left := _iron_left(st)
	var hands := 0
	for u in _worker_list(st):
		if String(u.carry_res) == "iron":
			hands += int(u.carry_n)
	print("  шахта, добыча: железо +%d за 200 с (в руках %d), залежи %d→%d" % [iron, hands, left0, left])
	return iron > 0 and left == left0 and m.built


## Мост разрушен и брода нет: работяги ждут у хижины, подсказка говорит про путь.
func _mine_cut() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	var m: GameState.Struct = _of_kind(pack["st"], "mine")
	if hut == null or m == null:
		print("  шахта, путь: от хижины 0, дальше 0, подсказка 0")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	_mine_raise(sim, m)
	hut.mode = 2
	for s in st.structs:
		if s.kind == "bridge":
			s.hp = 0.0
	for i in st.map.cells.size():
		if st.map.cells[i] == WorldMap.FORD:
			st.map.cells[i] = WorldMap.WATER
	sim._dirty = true
	var hero: GameState.Hero = pack["hero"]
	hero.pos = hut.pos
	hero.pos.y = st.ground(hero.pos.x, hero.pos.z)
	st.phase_left = 1000.0
	for u in _worker_list(st):
		u.job = ""
		u.node_id = -1
		u.carry_n = 0
	_army_ticks(sim, 6.0)
	var far := 0.0
	var alive := 0
	for u in _worker_list(st):
		alive += 1
		far = maxf(far, _xy(u.pos, hut.pos))
	var text := st.hut_line(hut)
	var said := text.find("к шахте нет пути") >= 0
	print("  шахта, путь: от хижины %.1f м (ждали ≤10), живых %d, подсказка %d" % [far, alive, 1 if said else 0])
	return alive > 0 and far <= 10.0 and said


## Удар по построенной даёт 1 железо. По площадке — ничего. Клиент видит то же правило.
func _mine_hero() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var m := _of_kind(st, "mine")
	if m == null:
		print("  шахта, герой: недостроенная +0, построенная +0 (ждали 1), клиент 0")
		return false
	h.pos = m.pos
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	for n in st.nodes:
		if _xy(n.pos, m.pos) < Defs.GATHER_REACH + 1.0:
			n.left = 0
	st._rebuild_node_block()
	sim.command(1, ["atk", Vector3(0, 0, -1)])
	_army_ticks(sim, 0.5)
	var bare := int(h.carry["iron"])
	st.stock["wood"] = 50
	sim.events.clear()
	sim.command(1, ["use"])
	var client := GameState.new(WorldMap.new(7))
	for ev in sim.events:
		if String(ev[0]) == "struct" and int(ev[1]) == m.id:
			client.apply(ev)
	h.attack_cd = 0.0
	sim.command(1, ["atk", Vector3(0, 0, -1)])
	_army_ticks(sim, 0.5)
	var got := int(h.carry["iron"])
	var ch := GameState.Hero.new()
	ch.id = 1
	ch.alive = true
	ch.pos = h.pos
	client.heroes[1] = ch
	var client_gain := 0
	if client.has_method("gather_target"):
		var raw: Variant = client.call("gather_target", ch, Vector3(0, 0, -1))
		if raw is Dictionary:
			var info: Dictionary = raw
			client_gain = int(info.get("gain", 0))
	print("  шахта, герой: недостроенная +%d, построенная +%d (ждали 1), клиент %d" % [bare, got, client_gain])
	return bare == 0 and got == 1 and client_gain == 1 and m.built


# ---------- летуны: чем их достать ----------

func _pin_flyer(st: GameState, e: GameState.Enemy, at: Vector3, lift: float) -> void:
	_hold_enemy(st, e, at)
	e.lift = lift


## Высота прямой траектории в точке at: болт к летуну поднимается, по земле остаётся низким.
func _shot_y_at(shot: GameState.Shot, at: Vector3) -> float:
	var flat := Vector2(shot.dir.x, shot.dir.z)
	var need := Vector2(at.x - shot.pos.x, at.z - shot.pos.z)
	if flat.length() < 0.001:
		return shot.pos.y
	return shot.pos.y + shot.dir.y * need.length() / flat.length()


## Баллиста героя: точка прицела на земле под виверной, сама она на 7 м.
func _fly_hero_bolt() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _struct_near(st, "gatetower", Vector3(-4, 0, Defs.WALL))
	tower.user = h.id
	h.mount = tower.id
	var at := Vector3(tower.pos.x, 0.0, tower.pos.z + 18.0)
	var wy := _plant(sim, "wyvern", at)
	wy.lift = 7.0
	var full := wy.hp
	var chest := st.ground(at.x, at.z) + 1.0 + wy.lift
	sim.command(1, ["fire", Vector3(at.x, st.ground(at.x, at.z), at.z)])
	var aim_y := -1.0
	for s in st.shots.values():
		var shot: GameState.Shot = s
		if shot.kind == "bolt":
			aim_y = _shot_y_at(shot, at)
	_fly_shots(sim, 2.0)
	print("  летун, баллиста героя: −%.0f, болт на %.1f (грудь %.1f)" % [full - wy.hp, aim_y, chest])
	return wy.hp < full and aim_y > chest - 1.5


## Расчёт баллисты без героя: виверна на 7 м в пределах дальности.
func _fly_crew_bolt() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "ballista", true)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if tower == null or man == null:
		print("  летун, баллиста расчёта: −0, болт на -1.0 (грудь 0.0)")
		return false
	for u in st.soldiers.values():
		var a: GameState.Soldier = u
		if a != man:
			a.alive = false
	var at := Vector3(tower.pos.x, 0.0, tower.pos.z + 16.0)
	var wy := _plant(sim, "wyvern", at)
	wy.lift = 7.0
	var full := wy.hp
	var chest := st.ground(at.x, at.z) + 1.0 + wy.lift
	var aim_y := -1.0
	for _i in int(round(5.0 / Defs.TICK)):
		_pin_flyer(st, wy, at, 7.0)
		st.phase = "night"
		st.night_time = 1.0
		_tick_count_fire(sim, tower.id)
		if aim_y < 0.0:
			for s in st.shots.values():
				var shot: GameState.Shot = s
				if shot.kind == "bolt":
					aim_y = _shot_y_at(shot, at)
	print("  летун, баллиста расчёта: −%.0f, болт на %.1f (грудь %.1f)" % [full - wy.hp, aim_y, chest])
	return wy.hp < full and aim_y > chest - 2.0


## Лучники: нетопырь на 4 м и виверна на 7 м над местом, куда достаёт лук.
func _fly_archers() -> bool:
	if not _bow_ready():
		print("  летун, лучники: нетопырь −0, виверна −0, стрела на -1.0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  летун, лучники: нетопырь −0, виверна −0, стрела на -1.0")
		return false
	var yard := _of_kind(st, "barracks_bow")
	var muster := st.muster_point(yard)
	var at := Vector3(muster.x, 0.0, muster.z + 20.0)
	var bat := _plant(sim, "bat", at)
	var wy := _plant(sim, "wyvern", at + Vector3(0.4, 0.0, 0.0))
	bat.lift = 4.0
	wy.lift = 7.0
	var bat0 := bat.hp
	var wy0 := wy.hp
	var aim_y := -1.0
	var ground_y := st.ground(at.x, at.z)
	for _i in int(round(8.0 / Defs.TICK)):
		_pin_flyer(st, bat, at, 4.0)
		_pin_flyer(st, wy, at + Vector3(0.4, 0.0, 0.0), 7.0)
		_step_sim(sim)
		if aim_y < 0.0:
			for s in st.shots.values():
				var shot: GameState.Shot = s
				if shot.kind == "arrow" and shot.arc > 0.0 and not shot.foe:
					aim_y = shot.to.y
	print("  летун, лучники: нетопырь −%.0f, виверна −%.0f, стрела на %.1f (земля %.1f)" % [bat0 - bat.hp, wy0 - wy.hp, aim_y, ground_y])
	return bat.hp < bat0 and wy.hp < wy0 and aim_y > ground_y + 3.0


## Арбалет героя: болт по линии под виверной на 7 м.
func _fly_crossbow() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var at := Vector3(0.0, 0.0, Defs.WALL + 20.0)
	h.pos = Vector3(at.x, st.ground(at.x, at.z - 12.0), at.z - 12.0)
	var wy := _plant(sim, "wyvern", at)
	wy.lift = 7.0
	var full := wy.hp
	var chest := st.ground(at.x, at.z) + 1.0 + wy.lift
	sim.command(1, ["shoot", Vector3(0, 0, 1)])
	var aim_y := -1.0
	for s in st.shots.values():
		var shot: GameState.Shot = s
		if shot.kind == "arrow" and shot.arc <= 0.0:
			aim_y = _shot_y_at(shot, at)
	_fly_shots(sim, 1.0)
	print("  летун, арбалет героя: −%.0f, болт на %.1f (грудь %.1f)" % [full - wy.hp, aim_y, chest])
	return wy.hp < full and aim_y > chest - 1.5


## Катапульта: валун в точку под виверной не бьёт, расчёт по одной виверне не стреляет.
func _fly_catapult() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var tower := _struct_near(st, "gatetower", Vector3(4, 0, Defs.WALL))
	tower.user = h.id
	h.mount = tower.id
	var at := Vector3(tower.pos.x, 0.0, tower.pos.z + 28.0)
	var wy := _plant(sim, "wyvern", at)
	wy.lift = 7.0
	var full := wy.hp
	sim.command(1, ["fire", Vector3(at.x, st.ground(at.x, at.z), at.z)])
	var on := false
	for s in st.shots.values():
		var shot: GameState.Shot = s
		if shot.kind == "boulder" and _xy(shot.to, at) <= 0.6:
			on = true
	_fly_shots(sim, 4.0)
	var hero_hurt := full - wy.hp
	var st2 := GameState.new(WorldMap.new(7))
	var sim2 := Sim.new(st2, 7)
	var pack := _crew_man(sim2, st2, "catapult", true)
	var ctower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	var fires := 0
	if ctower != null and man != null:
		for u in st2.soldiers.values():
			var a: GameState.Soldier = u
			if a != man:
				a.alive = false
		var cat := Vector3(ctower.pos.x, 0.0, ctower.pos.z + 28.0)
		var foe := _plant(sim2, "wyvern", cat)
		for _i in int(round(6.0 / Defs.TICK)):
			_pin_flyer(st2, foe, cat, 7.0)
			st2.phase = "night"
			st2.night_time = 1.0
			fires += _tick_count_fire(sim2, ctower.id)
	print("  летун, катапульта: валун героя −%.0f (на точке %s), расчёт выстрелов %d" % [hero_hurt, on, fires])
	return hero_hurt == 0.0 and on and fires == 0 and ctower != null


func _fly_swing(sim: Sim, h: GameState.Hero, e: GameState.Enemy, lift: float) -> void:
	var at := Vector3(h.pos.x, 0.0, h.pos.z)
	h.attack_cd = 0.0
	_pin_flyer(sim.st, e, at, lift)
	sim.command(h.id, ["atk", Vector3(0, 0, -1)])
	for _i in 8:
		_pin_flyer(sim.st, e, at, lift)
		sim.tick(Defs.TICK)
		sim.events.clear()


## Меч: на 7 м мимо, ниже SWORD_LIFT — попадает.
func _fly_sword() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(0.0, st.ground(0.0, 8.0), 8.0)
	var wy := _plant(sim, "wyvern", h.pos)
	var full := wy.hp
	_fly_swing(sim, h, wy, 7.0)
	var high := full - wy.hp
	wy.hp = full
	wy.alive = true
	_fly_swing(sim, h, wy, Defs.SWORD_LIFT - 0.2)
	var low := full - wy.hp
	print("  летун, меч: на 7 м −%.0f, снизился −%.0f" % [high, low])
	return high == 0.0 and low > 0.0

# ---------- мушкетёры ----------

func _musket_ready() -> bool:
	return Defs.STRUCT.has("barracks_musket") and Defs.SOLDIERS.has("musketeer")


func _musket_arm(st: GameState) -> GameState.Struct:
	var s := _of_kind(st, "barracks_musket")
	if s == null:
		return null
	s.built = true
	s.blocks = true
	s.hp = s.max_hp
	st.phase_left = 100000.0
	return s


## Казарма готовит шестерых и списывает железо. Седьмой не появляется, цена постройки тоже с железом.
func _musket_iron() -> bool:
	if not _musket_ready():
		print("  мушкетёры: 0, железо постройки 0, на набор −0 (ждали 0)")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _musket_arm(st)
	var info: Dictionary = Defs.STRUCT.get("barracks_musket", {})
	var cost: Dictionary = Defs.SOLDIERS.get("musketeer", {}).get("cost", {})
	var build: Dictionary = info.get("cost", {})
	var every := float(info.get("every", 0.0))
	var cap := int(info.get("cap", 0))
	var price := int(build.get("iron", 0))
	if yard == null or price <= 0 or not cost.has("iron"):
		print("  мушкетёры: 0, железо постройки %d, на набор −0 (ждали 0)" % price)
		return false
	_army_stock(st, 200, 200)
	var food0 := int(st.stock["food"])
	st.stock["iron"] = 80
	var iron0 := int(st.stock["iron"])
	_army_ticks(sim, every * float(cap) + 0.4)
	var born := _living_kind(st, "musketeer").size()
	_army_ticks(sim, every + 0.3)
	var later := _living_kind(st, "musketeer").size()
	var spent := iron0 - int(st.stock["iron"])
	if _food_spent(st, food0) != int(cost["food"]) * cap:
		return false
	var want := int(cost["iron"]) * cap
	print("  мушкетёры: %d, железо постройки %d, на набор −%d (ждали %d)" % [later, price, spent, want])
	return born == cap and later == cap and spent == want


## Двое орков на одной прямой и герой между ними. Пуля бьёт обоих, своего не трогает.
func _musket_line() -> bool:
	if not _musket_ready():
		print("  пуля: первый −0, второй −0, свой −0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _musket_arm(st)
	if yard == null:
		print("  пуля: первый −0, второй −0, свой −0")
		return false
	var man := sim._spawn_soldier(yard, "musketeer")
	# Южный двор, внутри круга ровной земли: пуля идёт по прямой и не упирается в стену.
	man.pos = Vector3(0.0, st.ground(0.0, 14.0), 14.0)
	var hero := sim.add_hero(1)
	hero.pos = Vector3(0.0, st.ground(0.0, 16.5), 16.5)
	var hero0 := hero.hp
	var a := _plant(sim, "orc", Vector3(0.0, 0.0, 19.0))
	var b := _plant(sim, "orc", Vector3(0.0, 0.0, 22.0))
	a.max_hp = 400.0
	a.hp = a.max_hp
	b.max_hp = 400.0
	b.hp = b.max_hp
	var a0 := a.hp
	var b0 := b.hp
	var steps := int(round(1.4 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, a, Vector3(0.0, 0.0, 19.0))
		_hold_enemy(st, b, Vector3(0.0, 0.0, 22.0))
		man.pos = Vector3(0.0, st.ground(0.0, 14.0), 14.0)
		hero.pos = Vector3(0.0, st.ground(0.0, 16.5), 16.5)
		_step_sim(sim)
	var da := a0 - a.hp
	var db := b0 - b.hp
	var own := hero0 - hero.hp
	print("  пуля: первый −%.0f, второй −%.0f, свой −%.0f" % [da, db, own])
	return da > 0.0 and db > 0.0 and own <= 0.05 and a.alive and b.alive


## Враг вплотную. Мушкетёр отходит за мечника и сам урона не наносит.
func _musket_back() -> bool:
	if not _musket_ready():
		print("  вплотную: отошёл 0.0 м, урон 0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _musket_arm(st)
	var sword := _of_kind(st, "barracks_sword")
	if yard == null or sword == null:
		print("  вплотную: отошёл 0.0 м, урон 0")
		return false
	st.phase_left = 100000.0
	var man := sim._spawn_soldier(yard, "musketeer")
	var mate := sim._spawn_soldier(sword, "swordsman")
	man.pos = Vector3(0.0, st.ground(0.0, 16.0), 16.0)
	mate.pos = Vector3(0.0, st.ground(0.0, 12.0), 12.0)
	mate.squad = man.squad
	var orc := _plant(sim, "orc", Vector3(0.0, 0.0, 17.5))
	var hp0 := orc.hp
	var dist0 := _xy(man.pos, orc.pos)
	var steps := int(round(0.35 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, Vector3(0.0, 0.0, 17.5))
		_step_sim(sim)
	var dist1 := _xy(man.pos, orc.pos)
	var hurt := hp0 - orc.hp
	print("  вплотную: отошёл %.1f м, урон %.0f" % [dist1 - dist0, hurt])
	return dist1 >= dist0 + 0.8 and hurt <= 0.05


## Днём мушкетёр уходит к своей казарме и лечится там, как все во дворе: без лазарета
## жизни не растут, ночью у казармы лечения нет. Ночью с живым отрядом — вылазка с мечниками.
func _musket_day() -> bool:
	if not _musket_ready():
		print("  мушкетёр днём: нет казармы или вида в Defs")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _musket_arm(st)
	var sword := _of_kind(st, "barracks_sword")
	var inf := _of_kind(st, "infirmary")
	if yard == null or sword == null or inf == null:
		print("  мушкетёр днём: нет казарм или лазарета")
		return false
	sword.built = true
	sword.blocks = true
	sword.hp = sword.max_hp
	sim._spawn_soldier(sword, "commander")
	sim._spawn_soldier(sword, "swordsman")
	var man := sim._spawn_soldier(yard, "musketeer")
	man.hp = 40.0
	_run_sim(sim, 2.0)
	var bare := man.hp
	# Из строя у казармы мечников днём он уходит к своей казарме и там лечится.
	inf.built = true
	inf.blocks = true
	inf.hp = inf.max_hp
	man.hp = 40.0
	man.pos = st.muster_point(sword)
	_run_sim(sim, 30.0)
	var dist_home := _xy(man.pos, man.slot)
	var on_yard: bool = sim._on_yard(man)
	var healed := man.hp
	# Ночь у своей казармы лечения не даёт.
	st.phase = "night"
	man.hp = 40.0
	_run_sim(sim, 2.0)
	var night := man.hp
	var sortie := _musket_day_sortie()
	print("  мушкетёр днём: без лазарета %.1f, ночью %.1f (ждали 40), домой %.1f м, двор %s, лечение %.1f, вылазка %s" % [bare, night, dist_home, on_yard, healed, sortie])
	return absf(bare - 40.0) <= 0.2 and absf(night - 40.0) <= 0.2 and dist_home <= 2.5 and on_yard and healed >= 48.0 and sortie


## Ночью с живым отрядом мушкетёр идёт с мечниками за ворота, а не домой к казарме.
func _musket_day_sortie() -> bool:
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	var yard := _of_kind(st, "barracks_musket")
	if yard == null:
		return false
	yard.built = true
	yard.blocks = true
	yard.hp = yard.max_hp
	var guns: Array[GameState.Soldier] = []
	for _i in 2:
		guns.append(sim._spawn_soldier(yard, "musketeer"))
	_queue_lane(sim, "orc", 0, 1)
	var out := _wait_south(sim, st, 40.0)
	_run_sim(sim, 6.0)
	var leader := _army_leader(st)
	var near := 0
	for g in guns:
		if leader != null and g.alive and _xy(g.pos, leader.pos) <= 14.0:
			near += 1
	print("  мушкетёр, вылазка: вышел %s, с отрядом %d из %d" % [out, near, guns.size()])
	return out and leader != null and near == guns.size()


# ---------- проходы двора ----------

## Семь построек двора. По линии центра, от края участка до следующей закрытой клетки,
## свободно либо 0 м (вплотную к преграде), либо не меньше 4 м — двух клеток.
func _yard_kinds() -> Array[String]:
	var kinds: Array[String] = ["workshop", "forge", "infirmary", "storehouse", "barracks_sword", "barracks_bow", "hut", "mage_tower", "barracks_musket"]
	return kinds


func _yard_build(st: GameState) -> void:
	for s: GameState.Struct in st.structs:
		if s.kind in _yard_kinds():
			s.built = true
			s.blocks = true
			s.hp = s.max_hp


## Сколько метров открыто от края участка в одну сторону. Шаг — клетка по линии центра.
func _side_gap(st: GameState, s: GameState.Struct, dx: int, dz: int) -> float:
	var g := Defs.GRID
	var origin := WorldMap.cell_of(s.pos.x, s.pos.z)
	var ocx := origin % g
	var ocz := int(origin / g)
	var cross0 := ocz if dx != 0 else ocx
	var best_cross := cross0
	var best_d := 999
	var have := false
	for raw in s.cells:
		var c := int(raw)
		var cross := int(c / g) if dx != 0 else c % g
		var dist := absi(cross - cross0)
		if dist < best_d:
			best_d = dist
			best_cross = cross
			have = true
	if not have:
		return -1.0
	var edge := 0
	var any := false
	for raw in s.cells:
		var c := int(raw)
		var cx := c % g
		var cz := int(c / g)
		var cross := cz if dx != 0 else cx
		if cross != best_cross:
			continue
		var along := cx if dx != 0 else cz
		if not any or (dx + dz > 0 and along > edge) or (dx + dz < 0 and along < edge):
			edge = along
			any = true
	if not any:
		return -1.0
	var cx := edge if dx != 0 else best_cross
	var cz := best_cross if dx != 0 else edge
	var free := 0
	while free < 48:
		cx += dx
		cz += dz
		if cx < 0 or cz < 0 or cx >= g or cz >= g:
			break
		if not st.hero_can_enter(cz * g + cx):
			break
		free += 1
	return float(free) * Defs.CELL


func _gap_ok(gap: float) -> bool:
	return gap == 0.0 or gap >= 4.0


## Круг подготовки радиусом 4.5 м не должен доставать стену. Для боковых казарм стена — с востока и запада.
func _side_clear(p: Vector3) -> float:
	var wall := Defs.WALL - 1.0
	var keep := Defs.KEEP + 1.0
	return minf(wall - absf(p.x), absf(p.x) - keep)


func _north_clear(p: Vector3) -> float:
	return (Defs.WALL - 1.0) - absf(p.z)


func _body_cells(x: float, z: float) -> Array[int]:
	var r := Defs.HERO_RADIUS
	var out: Array[int] = []
	var seen := {}
	var corners: Array[Vector2] = [Vector2.ZERO, Vector2(r, r), Vector2(-r, r), Vector2(r, -r), Vector2(-r, -r)]
	for off in corners:
		var c := WorldMap.cell_of(x + off.x, z + off.y)
		if seen.has(c):
			continue
		seen[c] = true
		out.append(c)
	return out


## Кольцо между наружной стеной и цитаделью, без клеток, где стоит свой. Число кусков связности.
func _yard_parts(st: GameState, busy: Dictionary) -> int:
	var g := Defs.GRID
	var yard := {}
	for cz in g:
		for cx in g:
			var center := WorldMap.cell_center(cz * g + cx)
			if absf(center.x) > 23.0 or absf(center.z) > 23.0:
				continue
			if absf(center.x) < 13.0 and absf(center.z) < 13.0:
				continue
			var cell := cz * g + cx
			if not st.hero_can_enter(cell) or busy.has(cell):
				continue
			yard[cell] = true
	var parts := 0
	var seen := {}
	for key in yard.keys():
		var start := int(key)
		if seen.has(start):
			continue
		parts += 1
		var stack: Array[int] = [start]
		seen[start] = true
		while stack.size() > 0:
			var c: int = stack.pop_back()
			var cx := c % g
			var cz := int(c / g)
			var nbrs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
			for step in nbrs:
				var nx: int = cx + step.x
				var nz: int = cz + step.y
				if nx < 0 or nz < 0 or nx >= g or nz >= g:
					continue
				var n := nz * g + nx
				if not yard.has(n) or seen.has(n):
					continue
				seen[n] = true
				stack.append(n)
	return parts


func _yard_pass() -> bool:
	var st := GameState.new(WorldMap.new(7))
	_yard_build(st)
	var gaps_ok := true
	for kind in _yard_kinds():
		var s := _of_kind(st, kind)
		if s == null:
			print("  проход %s: нет постройки" % kind)
			gaps_ok = false
			continue
		var west := _side_gap(st, s, -1, 0)
		var east := _side_gap(st, s, 1, 0)
		var north := _side_gap(st, s, 0, -1)
		var south := _side_gap(st, s, 0, 1)
		var good := _gap_ok(west) and _gap_ok(east) and _gap_ok(north) and _gap_ok(south)
		print("  проход %s: запад %.0f, восток %.0f, север %.0f, юг %.0f" % [kind, west, east, north, south])
		gaps_ok = gaps_ok and good
	var sim := Sim.new(st, 7)
	sim.fill_army2()
	sim.fill_hut()
	for n in st.nodes:
		n.left = 0
	st.phase_left = 100000.0
	_army_ticks(sim, 6.0)
	var busy := {}
	var swords := 0
	var archers := 0
	var workers := 0
	var blocked := 0
	for u in st.soldiers.values():
		var man: GameState.Soldier = u
		if not man.alive:
			continue
		if man.kind == "worker":
			workers += 1
		elif man.kind == "archer":
			archers += 1
		else:
			swords += 1
		if not st.hero_fits(man.pos.x, man.pos.z):
			blocked += 1
		for c in _body_cells(man.pos.x, man.pos.z):
			busy[c] = true
	var parts := _yard_parts(st, busy)
	var sword := _of_kind(st, "barracks_sword")
	var bow := _of_kind(st, "barracks_bow")
	var hut := _of_kind(st, "hut")
	var clear_s := _side_clear(sword.pos) if sword != null else 0.0
	var clear_b := _side_clear(bow.pos) if bow != null else 0.0
	var clear_h := _north_clear(hut.pos) if hut != null else 0.0
	print("  кольцо двора: частей %d, мечников %d, лучников %d, работяг %d, в преграде %d" % [parts, swords, archers, workers, blocked])
	print("  круг: мечники %.1f м, лучники %.1f м, хижина до северной стены %.1f м" % [clear_s, clear_b, clear_h])
	var ring_ok := parts == 1 and swords == 12 and archers == 12 and workers == 3 and blocked == 0
	var circle_ok := clear_s >= 4.5 and clear_b >= 4.5
	return gaps_ok and ring_ok and circle_ok

# ---------- упреждение своих стрелков ----------

## Приманка в 5.5 м по ходу: враг идёт за ней с обычной скоростью и не дотягивается ударить.
func _lead_pull(st: GameState, h: GameState.Hero, e: GameState.Enemy, along_z: bool, gap: float, lo: float, hi: float, sign: Array) -> void:
	var s := float(sign[0])
	var coord := e.pos.z if along_z else e.pos.x
	if coord > hi:
		s = -1.0
	elif coord < lo:
		s = 1.0
	sign[0] = s
	var p := e.pos
	if along_z:
		p.z += s * gap
	else:
		p.x += s * gap
	h.alive = true
	h.mount = -1
	h.hp = Defs.HERO_HP
	h.pos = Vector3(p.x, st.ground(p.x, p.z), p.z)


func _lead_arrows(st: GameState, seen: Dictionary) -> int:
	var n := 0
	for s in st.shots.values():
		var shot: GameState.Shot = s
		if shot.kind != "arrow" or shot.arc <= 0.0 or shot.foe or seen.has(shot.id):
			continue
		seen[shot.id] = true
		n += 1
	return n


func _lead_bolts(st: GameState, seen: Dictionary) -> int:
	var n := 0
	for s in st.shots.values():
		var shot: GameState.Shot = s
		if shot.kind != "bolt" or shot.foe or seen.has(shot.id):
			continue
		seen[shot.id] = true
		n += 1
	return n


## Лучники по орку, который ходит поперёк линии огня. Доля — попавшие стрелы за 20 с.
func _lead_archers_move() -> bool:
	if not _bow_ready():
		print("  упреждение, лучники по идущему: доля 0% (0/0), прошёл 0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  упреждение, лучники по идущему: доля 0% (0/0), прошёл 0")
		return false
	var yard := _of_kind(st, "barracks_bow")
	var muster := st.muster_point(yard)
	var at := Vector3(muster.x + 14.0, 0.0, muster.z)
	var orc := _plant(sim, "orc", at)
	orc.max_hp = 100000.0
	orc.hp = orc.max_hp
	var h := sim.add_hero(1)
	var sign: Array = [1.0]
	var lo := at.z - 10.0
	var hi := at.z + 10.0
	for _i in int(round(3.0 / Defs.TICK)):
		_hold_enemy(st, orc, at)
		_step_sim(sim)
	orc.hp = orc.max_hp
	orc.alive = true
	var seen := {}
	var fired := 0
	var hurt := 0.0
	var walked := 0.0
	var prev := orc.pos
	var steps := int(round(20.0 / Defs.TICK))
	for _i in steps:
		_lead_pull(st, h, orc, true, 5.5, lo, hi, sign)
		var hp0 := orc.hp
		_step_sim(sim)
		if orc.hp < hp0:
			hurt += hp0 - orc.hp
		orc.hp = orc.max_hp
		orc.alive = true
		fired += _lead_arrows(st, seen)
		walked += _xy(prev, orc.pos)
		prev = orc.pos
	for u in _bow_archers(st):
		u.cd = 100.0
		u.attack_t = -1.0
		u.target = -1
	for _i in int(round(3.0 / Defs.TICK)):
		_lead_pull(st, h, orc, true, 5.5, lo, hi, sign)
		var hp0 := orc.hp
		_step_sim(sim)
		if orc.hp < hp0:
			hurt += hp0 - orc.hp
		orc.hp = orc.max_hp
		orc.alive = true
		for man in _bow_archers(st):
			man.cd = 100.0
			man.attack_t = -1.0
	var dmg := float(Defs.SOLDIERS["archer"]["shot"])
	var hits := int(round(hurt / dmg))
	var rate := 0.0 if fired == 0 else float(hits) / float(fired)
	print("  упреждение, лучники по идущему: до 4%%, после %.0f%% (%d/%d), прошёл %.0f" % [rate * 100.0, hits, fired, walked])
	return fired >= 8 and walked > 40.0 and rate >= 0.60


## Тот же орк стоит. Доля не должна стать хуже прицела в текущую точку.
func _lead_archers_still() -> bool:
	if not _bow_ready():
		print("  упреждение, лучники по стоящему: доля 0% (0/0)")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  упреждение, лучники по стоящему: доля 0% (0/0)")
		return false
	var yard := _of_kind(st, "barracks_bow")
	var muster := st.muster_point(yard)
	var at := Vector3(muster.x + 14.0, 0.0, muster.z)
	var orc := _plant(sim, "orc", at)
	orc.max_hp = 100000.0
	orc.hp = orc.max_hp
	var seen := {}
	var fired := 0
	var hurt := 0.0
	var steps := int(round(20.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, orc, at)
		var hp0 := orc.hp
		_step_sim(sim)
		if orc.hp < hp0:
			hurt += hp0 - orc.hp
		orc.hp = orc.max_hp
		orc.alive = true
		fired += _lead_arrows(st, seen)
	for u in _bow_archers(st):
		u.cd = 100.0
		u.attack_t = -1.0
	for _i in int(round(3.0 / Defs.TICK)):
		_hold_enemy(st, orc, at)
		var hp0 := orc.hp
		_step_sim(sim)
		if orc.hp < hp0:
			hurt += hp0 - orc.hp
		orc.hp = orc.max_hp
		orc.alive = true
	var dmg := float(Defs.SOLDIERS["archer"]["shot"])
	var hits := int(round(hurt / dmg))
	var rate := 0.0 if fired == 0 else float(hits) / float(fired)
	print("  упреждение, лучники по стоящему: до 100%%, после %.0f%% (%d/%d)" % [rate * 100.0, hits, fired])
	return fired >= 8 and rate >= 0.80


## Баллиста расчёта, орк идёт поперёк в 30 м. Попаданий за 20 с заметно больше, чем без упреждения.
func _lead_bolt_move() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pack := _crew_man(sim, st, "ballista", true)
	var tower: GameState.Struct = pack.get("tower")
	var man: GameState.Soldier = pack.get("man")
	if tower == null or man == null:
		print("  упреждение, баллиста по идущему: попаданий 0 из 0")
		return false
	for s in st.structs:
		if s.weapon == "catapult":
			s.cd = 10000.0
	# Сам идёт поперёк на 30 м: приманка здесь не годится, прямая до героя часто упирается
	# в дерево, и орк сворачивает к воротам — вдоль болта, а не поперёк.
	var h: GameState.Hero = pack["h"]
	var at := Vector3(tower.pos.x, 0.0, tower.pos.z + 30.0)
	var orc := _plant(sim, "orc", at)
	orc.max_hp = 100000.0
	orc.hp = orc.max_hp
	var speed := float(Defs.ENEMIES["orc"]["speed"])
	var dir := 1.0
	var x := at.x
	var lo := at.x - 12.0
	var hi := at.x + 12.0
	var seen := {}
	var fired := 0
	var hurt := 0.0
	var steps := int(round(20.0 / Defs.TICK))
	for _i in steps:
		x += dir * speed * Defs.TICK
		if x > hi:
			dir = -1.0
			x = hi
		elif x < lo:
			dir = 1.0
			x = lo
		var gz := st.ground(x, at.z)
		orc.pos = Vector3(x, gz, at.z)
		orc.moving = true
		orc.step_x = dir
		orc.step_z = 0.0
		orc.attack_t = -1.0
		orc.alive = true
		orc.hp = orc.max_hp
		h.alive = true
		h.mount = -1
		h.pos = Vector3(x, gz, at.z + 4.0)
		st.phase = "night"
		st.night_time = 1.0
		st.sight_open()
		var hp0 := orc.hp
		sim._tick_soldiers(Defs.TICK)
		sim._tick_shots(Defs.TICK)
		st.sight_close()
		if tower.cd > 0.0:
			tower.cd = maxf(tower.cd - Defs.TICK, 0.0)
		if orc.hp < hp0:
			hurt += hp0 - orc.hp
		orc.hp = orc.max_hp
		orc.alive = true
		fired += _lead_bolts(st, seen)
		sim.events.clear()
	tower.cd = 10000.0
	for _i in int(round(1.0 / Defs.TICK)):
		x += dir * speed * Defs.TICK
		var gz := st.ground(x, at.z)
		orc.pos = Vector3(x, gz, at.z)
		orc.moving = true
		orc.step_x = dir
		orc.step_z = 0.0
		orc.attack_t = -1.0
		h.pos = Vector3(x, gz, at.z + 4.0)
		st.phase = "night"
		st.sight_open()
		var hp0 := orc.hp
		sim._tick_shots(Defs.TICK)
		st.sight_close()
		if orc.hp < hp0:
			hurt += hp0 - orc.hp
		orc.hp = orc.max_hp
		orc.alive = true
	var hits := int(round(hurt / float(Defs.WEAPONS["ballista"]["dmg"])))
	print("  упреждение, баллиста по идущему: до 5, после %d из %d" % [hits, fired])
	return fired >= 4 and hits >= 7


## Орк идёт в восточную стену и встаёт у неё. Стрелы до остановки не залетают во двор.
func _lead_wall() -> bool:
	if not _bow_ready():
		print("  упреждение, у стены: за стену -1, после остановки −0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if not _bow_fill(sim, st):
		print("  упреждение, у стены: за стену -1, после остановки −0")
		return false
	var yard := _of_kind(st, "barracks_bow")
	var muster := st.muster_point(yard)
	var wall := _struct_near(st, "wall", Vector3(Defs.WALL, 0.0, muster.z))
	var orc := _plant(sim, "orc", Vector3(wall.pos.x + 8.0, 0.0, wall.pos.z))
	orc.max_hp = 100000.0
	orc.hp = orc.max_hp
	var speed := float(Defs.ENEMIES["orc"]["speed"])
	var past := 0
	var armed := false
	var shots := 0
	var guard := 0
	var seen := {}
	while orc.pos.x > wall.pos.x + 2.0 and guard < 600:
		guard += 1
		var nxt := orc.pos.x - speed * Defs.TICK
		if nxt <= wall.pos.x + 2.0:
			break
		orc.pos = Vector3(nxt, st.ground(nxt, orc.pos.z), orc.pos.z)
		orc.moving = true
		orc.step_x = -1.0
		orc.step_z = 0.0
		orc.attack_t = -1.0
		orc.alive = true
		if not armed and orc.pos.x < wall.pos.x + 4.0:
			armed = true
			for u in _bow_archers(st):
				u.cd = 0.0
				u.attack_t = 0.0
				u.hit_done = false
				u.target = orc.id
		st.sight_open()
		sim._tick_soldiers(Defs.TICK)
		sim._tick_shots(Defs.TICK)
		st.sight_close()
		for s in st.shots.values():
			var shot: GameState.Shot = s
			if shot.kind != "arrow" or shot.foe or shot.arc <= 0.0 or seen.has(shot.id):
				continue
			seen[shot.id] = true
			shots += 1
			if st.inside_walls(shot.to):
				past += 1
		sim.events.clear()
	orc.moving = false
	orc.step_x = 0.0
	orc.step_z = 0.0
	var before := orc.hp
	var stop := orc.pos
	for _i in int(round(6.0 / Defs.TICK)):
		_hold_enemy(st, orc, stop)
		orc.moving = false
		orc.step_x = 0.0
		orc.step_z = 0.0
		st.sight_open()
		sim._tick_soldiers(Defs.TICK)
		sim._tick_shots(Defs.TICK)
		st.sight_close()
		for s in st.shots.values():
			var shot: GameState.Shot = s
			if shot.kind != "arrow" or shot.foe or shot.arc <= 0.0 or seen.has(shot.id):
				continue
			seen[shot.id] = true
			if st.inside_walls(shot.to):
				past += 1
		sim.events.clear()
	var hurt := before - orc.hp
	print("  упреждение, у стены: за стену %d, после остановки −%.0f, в подходе %d" % [past, hurt, shots])
	return past == 0 and hurt > 0.0 and shots > 0


## Мечник под виверной на 7 м не бьёт и не идёт. Снизилась — бьёт.
func _sword_flyer() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null:
		print("  меч и летун: на 7 м −0, отошёл 0.0, снизился −0")
		return false
	var man := sim._spawn_soldier(yard, "swordsman")
	var home := man.pos
	var at := home + Vector3(5.0, 0.0, 0.0)
	var wy := _plant(sim, "wyvern", at)
	wy.max_hp = 500.0
	wy.hp = wy.max_hp
	var before := wy.hp
	for _i in int(round(4.0 / Defs.TICK)):
		_pin_flyer(st, wy, at, 7.0)
		_step_sim(sim)
	var high := before - wy.hp
	var stayed := _xy(man.pos, home)
	var low_at := home + Vector3(1.0, 0.0, 0.0)
	wy.hp = wy.max_hp
	wy.alive = true
	before = wy.hp
	for _i in int(round(4.0 / Defs.TICK)):
		_pin_flyer(st, wy, low_at, 1.0)
		_step_sim(sim)
	var low := before - wy.hp
	print("  меч и летун: на 7 м −%.0f, отошёл %.1f, снизился −%.0f" % [high, stayed, low])
	return high <= 0.05 and stayed < 1.2 and low > 0.0


func _dragon_hp() -> bool:
	var sim := Sim.new(GameState.new(WorldMap.new(7)), 7)
	var fire := sim.spawn_enemy("dragon", Vector3(0, 0, 65))
	var ice := sim.spawn_enemy("ice_dragon", Vector3(0, 0, -65))
	print("  здоровье драконов при появлении: огненный %.0f/%.0f, ледяной %.0f/%.0f" % [fire.hp, fire.max_hp, ice.hp, ice.max_hp])
	return fire.hp == 2400.0 and fire.max_hp == 2400.0 and ice.hp == 2200.0 and ice.max_hp == 2200.0


## В воздухе дракон жжёт дерево и людей, меч в упор не берёт. Сел — берут меч и мечник.
func _dragon_breath() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null:
		print("  дракон: нет казармы")
		return false
	var man := sim._spawn_soldier(yard, "swordsman")
	var h := sim.add_hero(1)
	h.pos = st.muster_point(yard)
	h.hp = 4000.0
	man.hp = 4000.0
	man.max_hp = 4000.0
	var dragon := _plant(sim, "dragon", yard.pos + Vector3(8.0, 0.0, 1.0))
	var hero0 := h.hp
	var man0 := man.hp
	var burned := false
	var people := 0.0
	var guard := int(round(25.0 / Defs.TICK))
	while guard > 0 and not (burned and people > 0.0):
		guard -= 1
		_step_sim(sim)
		if dragon.lift <= Defs.SWORD_LIFT:
			break
		if yard.burn > 0.0 or yard.hp < yard.max_hp:
			burned = true
		var loss := maxf(hero0 - h.hp, man0 - man.hp)
		if loss > people:
			people = loss
	var min_lift := dragon.lift
	var probe := 0.0
	var before := 0.0
	var stand := Vector3.ZERO
	var face := Vector3.ZERO
	if min_lift > Defs.SWORD_LIFT:
		before = dragon.hp
		for _i in int(round(1.4 / Defs.TICK)):
			stand = Vector3(dragon.pos.x + 2.2, 0.0, dragon.pos.z)
			stand.y = st.ground(stand.x, stand.z)
			face = Vector3(dragon.pos.x - stand.x, 0.0, dragon.pos.z - stand.z)
			sim.command(1, ["move", stand, atan2(-face.x, -face.z), false, stand])
			sim.command(1, ["atk", face])
			_step_sim(sim)
			if dragon.lift < min_lift:
				min_lift = dragon.lift
		probe = before - dragon.hp
	h.swing = -1.0
	h.attack_cd = 1000.0
	h.pos = Vector3(12.0, 0.0, 14.0)
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	var seq0 := man.act_seq
	var sat := false
	var muster := st.muster_point(yard)
	guard = int(round(55.0 / Defs.TICK))
	while guard > 0:
		guard -= 1
		_step_sim(sim)
		if dragon.lift <= Defs.SWORD_LIFT - 0.15 and _xy(dragon.pos, muster) <= Defs.YARD_AGGRO:
			sat = true
			break
	var man_loss := 0.0
	if sat:
		before = dragon.hp
		var left := 8.0
		while left > 0.0 and man_loss <= 0.05:
			h.swing = -1.0
			h.attack_cd = 1000.0
			_step_sim(sim)
			left -= Defs.TICK
			man_loss = before - dragon.hp
	var hero_loss := 0.0
	if sat and man_loss > 0.05 and dragon.lift <= Defs.SWORD_LIFT:
		man.cd = 30.0
		man.attack_t = -1.0
		h.swing = -1.0
		h.attack_cd = 0.0
		before = dragon.hp
		for _i in int(round(1.4 / Defs.TICK)):
			man.cd = 30.0
			man.attack_t = -1.0
			stand = Vector3(dragon.pos.x + 2.2, 0.0, dragon.pos.z)
			stand.y = st.ground(stand.x, stand.z)
			face = Vector3(dragon.pos.x - stand.x, 0.0, dragon.pos.z - stand.z)
			sim.command(1, ["move", stand, atan2(-face.x, -face.z), false, stand])
			sim.command(1, ["atk", face])
			_step_sim(sim)
		hero_loss = before - dragon.hp
	var low := dragon.lift
	print("  дракон: огонь %s горение %.1f людям −%.0f, в воздухе меч −%.0f высота %.1f; сел %s меч −%.0f мечник −%.0f взмах %d→%d" % [burned, yard.burn, people, probe, min_lift, sat, hero_loss, man_loss, seq0, man.act_seq])
	return burned and people > 0.0 and probe <= 0.05 and min_lift > Defs.SWORD_LIFT and sat and man_loss > 0.05 and man.act_seq > seq0 and hero_loss > 0.05 and low <= Defs.SWORD_LIFT


## Южный сегмент, солдат сразу за ним: летун бьёт и не сидит в кладке ниже верха стены.
func _flyer_wall() -> bool:
	var wy := _flyer_wall_kind("wyvern")
	var bat := _flyer_wall_kind("bat")
	var drake := _flyer_wall_dragon()
	return wy and bat and drake


func _flyer_wall_south(st: GameState) -> GameState.Struct:
	for s: GameState.Struct in st.structs:
		if s.kind != "wall" or not s.blocks or not s.alive():
			continue
		if s.pos.z < Defs.WALL - 0.5:
			continue
		if absf(s.pos.x) < 8.0 or absf(s.pos.x) > 16.0:
			continue
		return s
	return null


## kind — виверна или нетопырь: снаружи до удара, внутри сегмента ниже верха — не дольше тика.
func _flyer_wall_kind(kind: String) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var wall := _flyer_wall_south(st)
	if wall == null:
		print("  летун в стене (%s): южный сегмент не найден" % kind)
		return false
	var yard := _army_arm(st)
	if yard == null:
		print("  летун в стене (%s): нет казармы" % kind)
		return false
	var man := sim._spawn_soldier(yard, "swordsman")
	var inward := Vector3(st.sanctuary.pos.x - wall.pos.x, 0.0, st.sanctuary.pos.z - wall.pos.z)
	if inward.length() < 0.2:
		inward = Vector3(0.0, 0.0, -1.0)
	inward = inward.normalized()
	var stand := wall.pos + inward * 2.6
	stand.y = st.ground(stand.x, stand.z)
	man.pos = stand
	man.slot = stand
	man.hp = 8000.0
	man.max_hp = 8000.0
	var from := wall.pos - inward * 14.0
	from.y = st.ground(from.x, from.z)
	var e := _plant(sim, kind, from)
	e.lift = float(Defs.ENEMIES[kind].get("alt", 7.0))
	var hp0 := man.hp
	var streak := 0
	var worst := 0
	var hit := false
	var top := sim._wall_top(wall)
	for _i in int(round(22.0 / Defs.TICK)):
		man.pos = stand
		man.slot = stand
		man.cd = 40.0
		man.attack_t = -1.0
		_step_sim(sim)
		if man.hp < hp0 - 0.05:
			hit = true
		if _in_live_wall(st, e.pos) and e.lift < top - 0.05:
			streak += 1
			if streak > worst:
				worst = streak
		else:
			streak = 0
	print("  летун в стене (%s): урон %s, в кладке подряд %d тик(ов), высота %.2f у (%.1f, %.1f)" % [kind, hit, worst, e.lift, e.pos.x, e.pos.z])
	return hit and worst <= 1


## Точка посадки прямо на гребне выбранного сегмента, зубы достают стену.
func _flyer_wall_dragon() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var wall := _flyer_wall_south(st)
	if wall == null:
		print("  дракон на стене: южный сегмент не найден")
		return false
	var e := _plant(sim, "dragon", wall.pos + Vector3(0.0, 0.0, 12.0))
	e.lift = float(Defs.ENEMIES["dragon"]["alt"])
	var job := sim._drake_job(e)
	job["lands"] = 1
	job["aim"] = -1
	sim._drake_land(e, Defs.ENEMIES["dragon"], job)
	var spot: Vector3 = job["spot"]
	var lift := float(job["lift"])
	var on_wall := st._outer_wall_at(spot.x, spot.z) == wall
	var top := sim._wall_top(wall)
	var reach := float(Defs.ENEMIES["dragon"]["reach"])
	var bite := sim._dist_struct(spot, wall) <= reach
	print("  дракон на стене: над сегментом %s, высота %.2f (верх %.2f), зубы %s, у (%.1f, %.1f)" % [on_wall, lift, top, bite, spot.x, spot.z])
	return on_wall and _xy(spot, wall.pos) < 0.01 and is_equal_approx(lift, top) and bite


func _dragon_perch() -> bool:
	var ok := _dragon_support()
	for kind: String in ["dragon", "ice_dragon"]:
		for tier in [1, 2]:
			ok = _dragon_perch_case(kind, tier) and ok
	return ok


## Пока дракон снижается, стена может вырасти или исчезнуть.
func _dragon_support() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var wall := _flyer_wall_south(st)
	var d: Dictionary = Defs.ENEMIES["dragon"]
	for upgrade in [true, false]:
		var e := _plant(sim, "dragon", wall.pos)
		var job := sim._drake_job(e)
		job["lands"] = 1
		sim._drake_land(e, d, job)
		e.lift = Defs.WALL_TOP + 1.0
		if upgrade:
			wall.tier = 2
			_step_sim(sim)
			if not is_equal_approx(e.lift, sim._wall_top(wall)) or job["mode"] != "sit":
				return false
			wall.tier = 1
			st.remove_enemy(e)
		else:
			sim._damage_struct(wall, wall.hp, wall.pos)
			_step_sim(sim)
			if job["mode"] != "up" or e.lift <= Defs.WALL_TOP + 1.0:
				return false
	return true


## Подход издалека, взмах с земли и с соседней секции, настоящий укус и уход.
## На втором ярусе выбиваем опору во время следующего замаха.
func _dragon_perch_case(kind: String, tier: int) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var outward := Vector3.BACK if tier == 1 else Vector3.RIGHT
	var along := outward.cross(Vector3.UP)
	var wall := _struct_near(st, "wall", outward * Defs.WALL + along * 12.0)
	var next := _struct_near(st, "wall", wall.pos + along * 4.0)
	wall.tier = tier
	next.tier = tier
	var top := sim._wall_top(wall)
	var d: Dictionary = Defs.ENEMIES[kind]
	var e := _plant(sim, kind, wall.pos + outward * 20.0)
	var job := sim._drake_job(e)
	job["lands"] = 1
	sim._drake_land(e, d, job)
	var approach := true
	for i in int(6.0 / Defs.TICK):
		var prev := e.lift
		_step_sim(sim)
		if (_xy(e.pos, wall.pos) > 0.01 and e.lift < float(d["alt"])) or e.lift < top or absf(e.lift - prev) > float(d["dive"]) * Defs.TICK + 0.001:
			approach = false
		if job["mode"] == "sit":
			break
	var forward := Vector3(-sin(e.yaw), 0.0, -cos(e.yaw))
	var sat: bool = job["mode"] == "sit" and _xy(e.pos, wall.pos) < 0.01 and is_equal_approx(e.lift, top) and absf(forward.dot(outward)) < 0.001
	if not approach or not sat:
		print("  %s, ярус %d: подход %s, посадка %s, от центра %.2f м, высота %.2f / %.2f" % [kind, tier, approach, sat, _xy(e.pos, wall.pos), e.lift, top])
		return false
	var h := sim.add_hero(1)
	h.pos = wall.pos + outward * 2.0
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	var full := e.hp
	sim.command(h.id, ["atk", -outward])
	_run_sim(sim, Defs.SWORD_CD + Defs.TICK)
	var safe := e.hp == full
	h.pos = wall.pos + along * 2.2
	h.pos.y = st.ground(h.pos.x, h.pos.z) + st._wall_deck(next)
	var hp := h.hp
	var stone := wall.hp
	sim.command(h.id, ["atk", -along])
	_run_sim(sim, 0.5)
	var sword := e.hp < full
	var bite := h.hp < hp and wall.hp < stone and is_equal_approx(e.lift, top)
	var spin := _dragon_spin(sim, e, h, wall, next)
	if tier == 2:
		for i in int(5.0 / Defs.TICK):
			_step_sim(sim)
			if e.attack_t >= 0.0 and not e.hit_done:
				break
		sim._damage_struct(wall, wall.hp, wall.pos)
		hp = h.hp
	var up := false
	var airborne := false
	for i in int((float(d["sit"]) + 3.0) / Defs.TICK):
		_step_sim(sim)
		if not airborne and e.lift > top:
			airborne = true
			var before := e.hp
			sim._sword_hit(h)
			if e.hp < before:
				return false
		if job["mode"] == "out":
			up = e.lift >= float(d["alt"]) - 0.35
			break
		if tier == 2 and (h.hp < hp or job["mode"] != "up"):
			break
	print("  %s, ярус %d: снизу мимо %s, сверху удар %s, круговой %s, укус %s, взлёт %s" % [kind, tier, safe, sword, spin, bite, up])
	return safe and sword and spin and bite and airborne and up


## У клиента высота в десятых метра. Автоматика должна увидеть обе цели, хост — засчитать удар.
func _dragon_spin(sim: Sim, e: GameState.Enemy, h: GameState.Hero, wall: GameState.Struct, next: GameState.Struct) -> bool:
	const Auto := preload("res://scripts/core/auto_techniques.gd")
	var st := sim.st
	var spider := _plant(sim, "spider", h.pos)
	spider.lift = sim._wall_top(next)
	var client := GameState.new(st.map)
	client.apply(st.struct_event(wall))
	client.apply(st.struct_event(next))
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, -1)
	var pair: Array[GameState.Enemy] = [client.enemies[e.id], client.enemies[spider.id]]
	var cmd := Auto.choose(client, h, 1, pair)
	var before := e.hp
	HeroTechniques._spin(sim, h)
	st.remove_enemy(spider)
	return not cmd.is_empty() and e.hp < before


## Ночь 3, зерно 7, казармы и расчёты, герой у точки рождения, не у стены.
func _lead_night3() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.fill_barracks(true)
	sim.fill_crew()
	var h := sim.add_hero(1)
	h.pos = Defs.HERO_SPAWN
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	st.day = 3
	st.phase_left = 0.1
	st.sanctuary.max_hp = 1000000.0
	st.sanctuary.hp = st.sanctuary.max_hp
	var cap := 30 * 180
	for _i in cap:
		sim.tick(Defs.TICK)
		sim.events.clear()
		st.sanctuary.hp = st.sanctuary.max_hp
		if st.over != "":
			st.over = ""
		if st.phase == "day" and st.night_time > 1.0:
			break
	print("  ночь 3, зерно 7: до 0/10/9/0, после лучники %d, баллиста %d, катапульта %d, меч %d" % [sim.fell_arrow, sim.fell_bolt, sim.fell_boulder, sim.fell_sword])
	return true


## Временный замер: куда уходит время _dial и совпадает ли быстрый обход со старым.
## a — поле Sim, b — точный обход. Внутри старой кромки они равны. Пояс Sim дописывает
## полосами наружу: за рощей цена бывает выше точной, но не ниже, путь не пропадает,
## и у клетки всегда есть сосед дешевле — враг не встаёт.
func _field_diff(a: PackedInt32Array, b: PackedInt32Array) -> int:
	var n: int = mini(a.size(), b.size())
	var bad := 0
	if a.size() != b.size():
		bad += absi(a.size() - b.size())
	var g := Defs.GRID
	var i := 0
	while i < n:
		var at := WorldMap.cell_center(i)
		if maxf(absf(at.x), absf(at.z)) <= Sim._OLD_RIM:
			if a[i] != b[i]:
				bad += 1
		elif (a[i] >= Sim.INF) != (b[i] >= Sim.INF) or a[i] < b[i]:
			bad += 1
		elif a[i] < Sim.INF and a[i] > 0:
			var cx := i % g
			var cz := i / g
			var lower := false
			for dz in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					var nx: int = cx + dx
					var nz: int = cz + dz
					if (dx != 0 or dz != 0) and nx >= 0 and nx < g and nz >= 0 and nz < g and a[nz * g + nx] < a[i]:
						lower = true
			if not lower:
				bad += 1
		i += 1
	return bad


func _field_world(mode: int) -> Sim:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if mode == 1:
		var gate := _south_gate(st)
		if gate != null:
			gate.hp = 0.0
		sim._rebuild_fields()
	elif mode == 2:
		for s in st.structs:
			if not s.built:
				s.built = true
				if s.max_hp > 0.0:
					s.hp = s.max_hp
		for s in st.structs:
			if s.kind == "wall" and s.pos.x < -20.0 and absf(s.pos.z) < 40.0:
				s.hp = 0.0
				break
		sim._rebuild_fields()
	return sim


## Старый обход, клетка в клетку. В правилах его больше нет: сверка живёт только здесь.
func _dial_old(sim: Sim, climb: bool) -> PackedInt32Array:
	var g := Defs.GRID
	var n := g * g
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(Sim.INF)
	var pen := PackedInt32Array()
	pen.resize(n)
	var c := 0
	while c < n:
		var p := 0
		var t: int = sim.map.cells[c]
		if t == WorldMap.ROCK:
			p = -1
		elif t == WorldMap.WATER:
			var b: int = sim.st.bridge_at[c]
			p = 0 if (b > 0 and sim.st.structs[b - 1].alive()) else -1
		elif t == WorldMap.FORD:
			p = 12
		var sb: int = sim.st.block[c]
		if sb > 0:
			var s: GameState.Struct = sim.st.structs[sb - 1]
			if s.blocks and s.alive():
				if s.kind == "sanctuary":
					p = 0
				elif not s.breakable():
					p = -1
				elif climb and Sim.WALLISH.has(s.kind):
					p = 40
				else:
					p = sim._penalty(s)
		if sim.st.node_blocks(c):
			p = -1
		pen[c] = p
		c += 1
	var buckets: Array = [[]]
	var seeds := sim.st.sanctuary.cells
	var si := 0
	while si < seeds.size():
		var seed: int = seeds[si]
		si += 1
		dist[seed] = 0
		buckets[0].append(seed)
	var idx := 0
	while idx < buckets.size():
		var bucket: Array = buckets[idx]
		var i := 0
		while i < bucket.size():
			var cell: int = bucket[i]
			i += 1
			if dist[cell] != idx:
				continue
			var cx := cell % g
			var cz := cell / g
			var base: int = idx + pen[cell]
			for dz in [-1, 0, 1]:
				var nz: int = cz + dz
				if nz < 0 or nz >= g:
					continue
				for dx in [-1, 0, 1]:
					if dx == 0 and dz == 0:
						continue
					var nx: int = cx + dx
					if nx < 0 or nx >= g:
						continue
					var nc: int = nz * g + nx
					if pen[nc] < 0:
						continue
					var step := 10
					if dx != 0 and dz != 0:
						if pen[cz * g + nx] != 0 or pen[nz * g + cx] != 0:
							continue
						step = 14
					var nd: int = base + step
					if nd < dist[nc]:
						dist[nc] = nd
						while buckets.size() <= nd:
							buckets.append([])
						buckets[nd].append(nc)
		buckets[idx] = []
		idx += 1
	return dist


func _field_pair(sim: Sim) -> Array:
	var walk: PackedInt32Array = _dial_old(sim, false)
	var climb: PackedInt32Array = _dial_old(sim, true)
	return [_field_diff(sim._field, walk), _field_diff(sim._field_climb, climb)]


func _field_same() -> bool:
	var whole: Array = _field_pair(_field_world(0))
	var gates: Array = _field_pair(_field_world(1))
	var yard: Array = _field_pair(_field_world(2))
	print("  поле: целый %d/%d, ворота %d/%d, двор %d/%d" % [whole[0], whole[1], gates[0], gates[1], yard[0], yard[1]])
	return int(whole[0]) == 0 and int(whole[1]) == 0 and int(gates[0]) == 0 and int(gates[1]) == 0 and int(yard[0]) == 0 and int(yard[1]) == 0


## После падения ворот оба поля целые: идущие не позже 0.6 с, лезущие не позже 0.8 с.
func _field_fresh() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _south_gate(st)
	if gate == null:
		print("  свежесть: идущие -1 тиков / -1 с, лезущие -1 тиков / -1 с, частичных -1")
		return false
	var before_w: PackedInt32Array = _dial_old(sim, false)
	var before_c: PackedInt32Array = _dial_old(sim, true)
	gate.hp = 0.0
	sim._dirty = true
	var after_w: PackedInt32Array = _dial_old(sim, false)
	var after_c: PackedInt32Array = _dial_old(sim, true)
	var partial := 0
	var seen_w := -1.0
	var seen_c := -1.0
	var tick_w := -1
	var tick_c := -1
	var steps := int(round(0.8 / Defs.TICK))
	var i := 0
	while i < steps:
		sim.tick(Defs.TICK)
		sim.events.clear()
		var walk_ok := _field_diff(sim._field, before_w) == 0 or _field_diff(sim._field, after_w) == 0
		var climb_ok := _field_diff(sim._field_climb, before_c) == 0 or _field_diff(sim._field_climb, after_c) == 0
		if not walk_ok or not climb_ok:
			partial += 1
		if tick_w < 0 and _field_diff(sim._field, after_w) == 0:
			seen_w = st.time
			tick_w = i + 1
		if tick_c < 0 and _field_diff(sim._field_climb, after_c) == 0:
			seen_c = st.time
			tick_c = i + 1
		i += 1
	print("  свежесть: идущие %d тиков / %.2f с, лезущие %d тиков / %.2f с, частичных %d" % [tick_w, seen_w, tick_c, seen_c, partial])
	var slack := Defs.TICK * 0.5
	return tick_w > 0 and seen_w <= 0.6 + slack and tick_c > 0 and seen_c <= 0.8 + slack and partial == 0


## Ночь с падением ворот дважды. Второй прогон после падения ворот тормозит каждый тик
## на 15 мс внутри замера поля: при бюджете по часам кусок выбрасывается и поле не дописывается.
func _field_fork() -> Vector3:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var before: PackedInt32Array = sim._field.duplicate()
	var gate := _south_gate(st)
	if gate != null:
		gate.hp = 0.0
	for s in st.structs:
		if s.kind == "wall" and s.pos.x < -20.0 and absf(s.pos.z) < 8.0:
			s.hp = 0.0
			break
	sim._rebuild_fields()
	var after: PackedInt32Array = sim._field
	var pick := Vector3(40.0, 0.0, 40.0)
	var c := 0
	while c < before.size():
		var old_n := sim._best_neighbor(before, c)
		var new_n := sim._best_neighbor(after, c)
		if old_n >= 0 and new_n >= 0 and old_n != new_n:
			var p := WorldMap.cell_center(c)
			if absf(p.x) > 30.0 and absf(p.x) < 60.0 and absf(p.z) < 60.0:
				return p
		c += 1
	return pick


func _field_run(lag: bool, fork: Vector3) -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	sim.command(1, ["horn"])
	var gate := _south_gate(st)
	var ticks := 0
	var broke := false
	var cap := 4500
	var worst := 0
	while st.over == "" and ticks < cap:
		if not broke and ticks == 220:
			if gate != null:
				gate.hp = 0.0
			for s in st.structs:
				if s.kind == "wall" and s.pos.x < -20.0 and absf(s.pos.z) < 8.0:
					s.hp = 0.0
					break
			sim._dirty = true
			broke = true
		# Каждый пятый тик поле опаздывает на один ход — враги этого не замечают.
		# Тормозим каждый тик после падения ворот: на часах кусок тогда пустой.
		if lag and broke:
			sim._field_lag_msec = 15
		if ticks == 300:
			_plant(sim, "orc", fork)
		sim.tick(Defs.TICK)
		sim.events.clear()
		if sim._tick_fields > worst:
			worst = sim._tick_fields
		ticks += 1
	var ids: Array[int] = []
	for k in st.enemies:
		ids.append(int(k))
	ids.sort()
	var pos := PackedFloat32Array()
	var alive := 0
	var hx := 0
	var hz := 0
	var sx := 0
	var sz := 0
	var marked := false
	for id in ids:
		var e: GameState.Enemy = st.enemies[id]
		pos.append(e.pos.x)
		pos.append(e.pos.z)
		hx = hx * 131 + int(round(e.pos.x * 100.0))
		hz = hz * 131 + int(round(e.pos.z * 100.0))
		if e.alive:
			alive += 1
			if not marked:
				sx = int(round(e.pos.x * 100.0))
				sz = int(round(e.pos.z * 100.0))
				marked = true
	var gate_cost := -1
	if gate != null:
		gate_cost = int(sim._field[WorldMap.cell_of(gate.pos.x, gate.pos.z)])
	return {"tick": ticks, "alive": alive, "n": ids.size(), "pos": pos, "over": st.over, "worst": worst, "gate": gate_cost, "job": sim._field_job, "hx": hx, "hz": hz, "sx": sx, "sz": sz, "npos": pos.size()}


func _field_pace() -> bool:
	var fork := _field_fork()
	var calm := _field_run(false, fork)
	var slow := _field_run(true, fork)
	var pa: PackedFloat32Array = calm["pos"]
	var pb: PackedFloat32Array = slow["pos"]
	var miss := 0
	if pa.size() != pb.size():
		miss = absi(pa.size() - pb.size())
	var n: int = mini(pa.size(), pb.size())
	var i := 0
	while i < n:
		if pa[i] != pb[i]:
			miss += 1
		i += 1
	var ta := int(calm["tick"])
	var tb := int(slow["tick"])
	var aa := int(calm["alive"])
	var ab := int(slow["alive"])
	print("  независимость: тик %d/%d, врагов %d/%d, мимо %d, точек %d/%d, место %d,%d/%d,%d, след %d,%d/%d,%d" % [ta, tb, aa, ab, miss, int(calm["npos"]), int(slow["npos"]), int(calm["sx"]), int(calm["sz"]), int(slow["sx"]), int(slow["sz"]), int(calm["hx"]), int(calm["hz"]), int(slow["hx"]), int(slow["hz"])])
	var same_place := int(calm["hx"]) == int(slow["hx"]) and int(calm["hz"]) == int(slow["hz"])
	return ta == tb and aa == ab and int(calm["n"]) == int(slow["n"]) and miss == 0 and same_place and String(calm["over"]) == "defeat" and String(slow["over"]) == "defeat"


## Герой на башенке цитадели, циклоп снаружи за южной стеной.
func _cyclops_yard() -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var turret := _struct_near(st, "turret", Vector3(Defs.KEEP, 0.0, Defs.KEEP))
	var h := sim.add_hero(1)
	turret.top = float(Defs.STRUCT["turret"]["top"])
	h.mount = turret.id
	h.pos = Vector3(turret.pos.x, turret.top, turret.pos.z)
	var spot := Vector3(turret.pos.x, 0.0, Defs.WALL + 15.0)
	return {"st": st, "sim": sim, "turret": turret, "hero": h, "spot": spot}


## Доля пути, на которой отрезок впервые входит в эту стену. −1 — стена не между концами.
func _wall_cross(st: GameState, wall: GameState.Struct, from: Vector3, to: Vector3) -> float:
	var dist := Vector2(to.x - from.x, to.z - from.z).length()
	var steps := int(dist / 0.5) + 1
	for i in range(1, steps):
		var u := float(i) / float(steps)
		var p := from.lerp(to, u)
		var s := st.struct_at(WorldMap.cell_of(p.x, p.z))
		if s != null and s.id == wall.id:
			return u
	return -1.0


func _arc_y(from: Vector3, to: Vector3, arc: float, u: float) -> float:
	return lerpf(from.y, to.y, u) + arc * 4.0 * u * (1.0 - u)


## Навес долетает через стену до башенки и человека на ней. Прямой удар по стене её не задевает.
func _cyclops_lob() -> bool:
	var stage := _cyclops_yard()
	var st: GameState = stage["st"]
	var sim: Sim = stage["sim"]
	var hero: GameState.Hero = stage["hero"]
	var turret: GameState.Struct = stage["turret"]
	var spot: Vector3 = stage["spot"]
	var wall := _struct_near(st, "wall", Vector3(spot.x, 0.0, Defs.WALL))
	var e := _plant(sim, "cyclops", spot)
	e.cd = 0.0
	var info: Dictionary = Defs.ENEMIES["cyclops"]
	var height := float(info["h"])
	var dmg := float(info["dmg"])
	var wall0 := wall.hp
	var shot: GameState.Shot = null
	var drop := 0.0
	for _i in int(round(6.0 / Defs.TICK)):
		var before := hero.hp
		sim.tick(Defs.TICK)
		if hero.hp < before:
			drop += before - hero.hp
		if shot != null:
			continue
		for item in st.shots.values():
			var fly: GameState.Shot = item
			if fly.kind == "boulder" and fly.foe:
				shot = fly
	var cross := -1.0
	var high := -1.0
	var on_tower := false
	var hand := false
	if shot != null:
		cross = _wall_cross(st, wall, shot.from, shot.to)
		if cross > 0.0:
			high = _arc_y(shot.from, shot.to, shot.arc, cross)
		on_tower = Vector2(shot.to.x - turret.pos.x, shot.to.z - turret.pos.z).length() <= 1.5 and shot.target_struct == turret.id
		hand = absf(shot.from.y - e.pos.y - height * 0.75) < 0.05
	var top := sim._wall_top(wall)
	var wall_lost := wall0 - wall.hp
	print("  циклоп, навес: рост %.1f, стена u=%.2f глыба %.1f верх %.1f, человек −%.0f, стена −%.0f, на башню %s" % [height, cross, high, top, drop, wall_lost, on_tower])
	return shot != null and shot.arc > 0.0 and cross > 0.15 and cross < 0.8 and high > top and _near(drop, dmg) and wall_lost == 0.0 and on_tower and hand and height == 5.5


## Вплотную дубина бьёт стену, глыбы нет.
func _cyclops_club() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var wall := _struct_near(st, "wall", Vector3(12.0, 0.0, Defs.WALL))
	var e := _plant(sim, "cyclops", Vector3(wall.pos.x, 0.0, wall.pos.z + 3.2))
	e.cd = 0.0
	var gap := sim._dist_to_cells(e.pos, wall.cells)
	var info: Dictionary = Defs.ENEMIES["cyclops"]
	var want := float(info["struct"])
	var reach := float(info["reach"])
	var before := {}
	for s: GameState.Struct in st.structs:
		if s.breakable():
			before[s.id] = s.hp
	var rocks := 0
	for _i in int(round(2.4 / Defs.TICK)):
		sim.tick(Defs.TICK)
		for item in st.shots.values():
			var fly: GameState.Shot = item
			if fly.kind == "boulder":
				rocks += 1
	var hits := 0
	var lost := 0.0
	for s: GameState.Struct in st.structs:
		if not s.breakable() or not before.has(s.id):
			continue
		var got := float(before[s.id]) - s.hp
		if got > 0.01:
			hits += 1
			lost = got
	print("  циклоп, дубина: зазор %.2f, удар −%.0f (ждали %.0f), целей %d, глыб %d" % [gap, lost, want, hits, rocks])
	return gap <= reach and hits == 1 and _near(lost, want) and rocks == 0


## Ту же глыбу гоблин не бросает: в той же точке циклоп кидает, гоблин нет.
func _cyclops_goblin() -> bool:
	var giant := _cyclops_rocks("cyclops")
	var gob := _cyclops_rocks("goblin")
	print("  циклоп и гоблин: глыб циклопа %d, гоблина %d, человек −%.0f/−%.0f" % [int(giant["rocks"]), int(gob["rocks"]), float(giant["drop"]), float(gob["drop"])])
	return int(giant["rocks"]) > 0 and int(gob["rocks"]) == 0 and float(giant["drop"]) > 0.0 and float(gob["drop"]) == 0.0


func _cyclops_rocks(kind: String) -> Dictionary:
	var stage := _cyclops_yard()
	var st: GameState = stage["st"]
	var sim: Sim = stage["sim"]
	var hero: GameState.Hero = stage["hero"]
	var spot: Vector3 = stage["spot"]
	var e := _plant(sim, kind, spot)
	e.cd = 0.0
	var seen := {}
	var rocks := 0
	var drop := 0.0
	for _i in int(round(6.0 / Defs.TICK)):
		var before := hero.hp
		sim.tick(Defs.TICK)
		if hero.hp < before:
			drop += before - hero.hp
		for item in st.shots.values():
			var fly: GameState.Shot = item
			if fly.kind != "boulder" or seen.has(fly.id):
				continue
			seen[fly.id] = true
			rocks += 1
	return {"rocks": rocks, "drop": drop}


# ---------- башня магов ----------

## Башня построена, на складе кристаллы: маги до предела, лишние не берутся.
func _mage_produce() -> bool:
	if not Defs.STRUCT.has("mage_tower") or not Defs.SOLDIERS.has("mage"):
		print("  маги: всего 0, предел 0, кристаллы −0 (ждали 0)")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tower := _of_kind(st, "mage_tower")
	if tower == null:
		print("  маги: всего 0, предел 0, кристаллы −0 (ждали 0)")
		return false
	tower.built = true
	tower.blocks = true
	tower.hp = tower.max_hp
	st.phase_left = 100000.0
	var info: Dictionary = Defs.STRUCT["mage_tower"]
	var every := float(info["every"])
	var cap := int(info["cap"])
	var cost: Dictionary = Defs.SOLDIERS["mage"]["cost"]
	var each := int(cost["crystal"])
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": each * cap + 4}
	st.stock["food"] = int(cost["food"]) * cap
	var food0 := int(st.stock["food"])
	var crystal0 := int(st.stock["crystal"])
	_army_ticks(sim, every * float(cap) + 0.4)
	var n := _living_kind(st, "mage").size()
	var spent := crystal0 - int(st.stock["crystal"])
	_army_ticks(sim, every + 0.3)
	var later := _living_kind(st, "mage").size()
	var again := crystal0 - int(st.stock["crystal"])
	if _food_spent(st, food0) != int(cost["food"]) * cap:
		return false
	print("  маги: всего %d, предел %d, кристаллы −%d (ждали %d)" % [later, cap, spent, each * cap])
	return n == cap and later == cap and spent == each * cap and again == spent


## Отряд вышел на юг: маги остаются во дворе у той же стены и за ворота не шагают.
func _mage_gate() -> bool:
	if not Defs.STRUCT.has("mage_tower"):
		print("  маги у ворот: на месте 0 из 0, снаружи 0")
		return false
	var pack := _sortie_world([0])
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	var tower := _of_kind(st, "mage_tower")
	if tower == null:
		print("  маги у ворот: на месте 0 из 0, снаружи 0")
		return false
	tower.built = true
	tower.blocks = true
	tower.hp = tower.max_hp
	st.stock["crystal"] = 0
	var cap := int(Defs.STRUCT["mage_tower"]["cap"])
	for _i in cap:
		sim._spawn_soldier(tower, "mage")
	_queue_lane(sim, "goblin", 0, 1)
	var outside := 0
	var steps := int(round(30.0 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		for u in _living_kind(st, "mage"):
			var man: GameState.Soldier = u
			if not st.inside_walls(man.pos):
				outside += 1
	var mages: Array = _living_kind(st, "mage")
	var placed := 0
	for u in mages:
		var man: GameState.Soldier = u
		var dz: float = Defs.WALL - man.pos.z
		if st.inside_walls(man.pos) and dz <= 8.0 and dz > 0.5:
			placed += 1
	print("  маги у ворот: на месте %d из %d, снаружи %d" % [placed, mages.size(), outside])
	return mages.size() == cap and placed == cap and outside == 0


## Шар бьёт двоих в толпе и не своих. Заморозка замедляет огра, не гоблина.
func _mage_spells() -> bool:
	if not Defs.SOLDIERS.has("mage"):
		print("  заклинания: шар 0/0, свои 0, стена 0, огр −0, шаг 0.00/0.00, гоблины заморожены 0")
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tower := _of_kind(st, "mage_tower")
	var sword := _of_kind(st, "barracks_sword")
	if tower == null or sword == null:
		print("  заклинания: шар 0/0, свои 0, стена 0, огр −0, шаг 0.00/0.00, гоблины заморожены 0")
		return false
	tower.built = true
	tower.blocks = true
	tower.hp = tower.max_hp
	sword.built = true
	sword.blocks = true
	sword.hp = sword.max_hp
	st.phase_left = 100000.0
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	var mage := sim._spawn_soldier(tower, "mage")
	var ally := sim._spawn_soldier(sword, "swordsman")
	var hero := sim.add_hero(1)
	var wall := _struct_near(st, "wall", Vector3(mage.pos.x, 0.0, -Defs.WALL))
	var wall0 := wall.hp
	var mid := Vector3(mage.pos.x, 0.0, -Defs.WALL - 8.0)
	var left := mid + Vector3(-1.0, 0.0, 0.0)
	var right := mid + Vector3(1.0, 0.0, 0.0)
	var gob_a := _plant(sim, "goblin", left)
	var gob_b := _plant(sim, "goblin", right)
	var ogre_at := Vector3(mage.pos.x + 14.0, 0.0, -Defs.WALL - 5.0)
	var ogre := _plant(sim, "ogre", ogre_at)
	var hp_a := gob_a.hp
	var hp_b := gob_b.hp
	var hp_o := ogre.hp
	var hero0 := hero.hp
	var ally0 := ally.hp
	var ally_at := mid + Vector3(0.0, 0.0, 2.2)
	var steps := int(round(8.0 / Defs.TICK))
	var ready := false
	for _i in steps:
		_hold_enemy(st, gob_a, left)
		_hold_enemy(st, gob_b, right)
		_hold_enemy(st, ogre, ogre_at)
		ally.pos = Vector3(ally_at.x, st.ground(ally_at.x, ally_at.z), ally_at.z)
		ally.attack_t = -1.0
		ally.hit_done = true
		ally.cd = 100.0
		ally.target = -1
		hero.pos = Vector3(mid.x, st.ground(mid.x, mid.z), mid.z)
		hero.moving = false
		_step_sim(sim)
		if gob_a.hp < hp_a and gob_b.hp < hp_b and ogre.slow > 0.0:
			ready = true
			break
	var own := 1 if hero.hp < hero0 - 0.1 or ally.hp < ally0 - 0.1 else 0
	var gob_slow := 1 if gob_a.slow > 0.0 or gob_b.slow > 0.0 else 0
	var wall_lost := wall0 - wall.hp
	var ogre_hurt := hp_o - ogre.hp
	ally.pos = Vector3(0.0, st.ground(0.0, 0.0), 0.0)
	hero.pos = Vector3(2.0, st.ground(2.0, 2.0), 2.0)
	# У стены огр сразу бьёт и шаг нулевой. Замер — на дороге к южным воротам, до удара далеко.
	var sprint := Vector3(0.0, 0.0, Defs.WALL + 17.0)
	ogre.pos = Vector3(sprint.x, st.ground(sprint.x, sprint.z), sprint.z)
	ogre.target_hero = -1
	ogre.target_soldier = -1
	ogre.target_struct = -1
	ogre.attack_t = -1.0
	ogre.hit_done = true
	mage.ball = 100.0
	mage.frost = 100.0
	mage.cd = 100.0
	mage.attack_t = -1.0
	var origin := sprint
	var sec := int(round(1.0 / Defs.TICK))
	for _j in sec:
		_hold_enemy(st, gob_a, left)
		_hold_enemy(st, gob_b, right)
		ally.pos = Vector3(0.0, st.ground(0.0, 0.0), 0.0)
		hero.pos = Vector3(2.0, st.ground(2.0, 2.0), 2.0)
		_step_sim(sim)
	var bound := _xy(origin, ogre.pos)
	var st2 := GameState.new(WorldMap.new(7))
	var sim2 := Sim.new(st2, 7)
	var free_e := _plant(sim2, "ogre", sprint)
	var p0 := free_e.pos
	for _k in sec:
		_step_sim(sim2)
	var free := _xy(p0, free_e.pos)
	print("  заклинания: шар %.0f/%.0f, свои %d, стена %.0f, огр −%.0f, шаг %.2f/%.2f, гоблины заморожены %d" % [hp_a - gob_a.hp, hp_b - gob_b.hp, own, wall_lost, ogre_hurt, bound, free, gob_slow])
	var ball_ok := gob_a.hp < hp_a and gob_b.hp < hp_b and gob_a.alive and gob_b.alive
	var slow_ok := ready and gob_slow == 0 and free > 0.8 and bound < free * 0.72 and bound > free * 0.25
	var safe := own == 0 and wall_lost <= 0.05 and ogre_hurt <= 0.05
	return ball_ok and slow_ok and safe


## Шпиль башни магов: покупка F с первого дня, один маг на посту бьёт дальше двора и достаёт летуна.
## Двое остаются во дворе. Мечник, лучник и мушкетёр на шпиль не встают.
func _mage_spire() -> bool:
	var info: Dictionary = Defs.STRUCT.get("mage_tower", {})
	if not info.has("upgrade") or int(info.get("cap", 0)) != 3:
		print("  шпиль: покупки нет, предел %d" % int(info.get("cap", 0)))
		return false
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	if not _mage_fill(sim, st) or st.day != 1 or st.phase != "day":
		print("  шпиль: магов нет или не первый день")
		return false
	var tower := _of_kind(st, "mage_tower")
	var wall2 := false
	for seg in st.structs:
		var wall: GameState.Struct = seg
		if wall.kind == "wall" and wall.tier >= 2:
			wall2 = true
	if tower == null or wall2:
		print("  шпиль: башни нет или стена уже надстроена")
		return false
	h.mount = -1
	h.alive = true
	var stand := Vector3(tower.pos.x, 0.0, tower.pos.z + 4.2)
	h.pos = Vector3(stand.x, st.ground(stand.x, stand.z), stand.z)
	var bare: Dictionary = st.options_for(h)
	var closed := not bare.has("crew")
	sim.command(1, ["crew"])
	var slipped := 0
	for u in _living_kind(st, "mage"):
		var man: GameState.Soldier = u
		if man.crew == tower.id or st.on_post(man):
			slipped += 1
	var cost: Dictionary = info["upgrade"]
	st.stock = {"wood": int(cost["wood"]), "stone": int(cost["stone"]), "iron": 0, "crystal": int(cost["crystal"])}
	var offer: Dictionary = st.upgrade_offer(h)
	var offer_s: GameState.Struct = offer.get("s")
	var offer_cost: Dictionary = offer.get("cost", {})
	var priced := offer_s == tower and String(offer.get("what", "")) == "spire" and int(offer_cost.get("wood", -1)) == int(cost["wood"]) and int(offer_cost.get("stone", -1)) == int(cost["stone"]) and int(offer_cost.get("crystal", -1)) == int(cost["crystal"])
	sim.command(1, ["upgrade"])
	var bought := tower.tier == 2 and int(st.stock["wood"]) == 0 and int(st.stock["stone"]) == 0 and int(st.stock["crystal"]) == 0
	tower.hp = 0.0
	var kept := tower.tier == 2 and st.upgrade_offer(h).is_empty()
	tower.hp = tower.max_hp
	var still := tower.tier == 2 and st.train_cap(tower) == 3 and st.upgrade_offer(h).is_empty()
	var put: Dictionary = st.options_for(h).get("crew", {})
	var put_ok := String(put.get("what", "")) == "assign" and String(put.get("key", "")) == "C"
	sim.command(1, ["crew"])
	var posted: GameState.Soldier = st.crew_man(tower)
	var on := 0
	var yard := 0
	for u2 in _living_kind(st, "mage"):
		var mage: GameState.Soldier = u2
		if st.on_post(mage) and mage.crew == tower.id:
			on += 1
		elif mage.crew < 0 and st.inside_walls(mage.pos):
			yard += 1
	var seated := posted != null and posted.kind == "mage" and on == 1 and yard == 2 and put_ok
	var replaced := false
	if seated:
		# Погибший на шпиле: пост остаётся, башня готовит того же мага.
		sim._damage_soldier(posted, posted.hp + 5.0)
		var waiting := tower.post > 0 and tower.post_kind == "mage" and st.crew_man(tower) == null
		var mage_cost: Dictionary = Defs.SOLDIERS["mage"]["cost"]
		st.stock["crystal"] = int(mage_cost["crystal"])
		st.stock["food"] = int(mage_cost["food"])
		tower.train = float(info["every"]) - 0.05
		var born: GameState.Soldier = null
		for _j in int(round(3.0 / Defs.TICK)):
			st.phase = "day"
			st.phase_left = 100000.0
			_step_sim(sim)
			var now := st.crew_man(tower)
			if now != null and now.alive and now.kind == "mage" and now != posted:
				born = now
				break
		replaced = waiting and born != null and _living_kind(st, "mage").size() == 3
		if born != null:
			posted = born
			_watch_put(sim, tower, posted)
			on = 0
			yard = 0
			for u6 in _living_kind(st, "mage"):
				var again: GameState.Soldier = u6
				if st.on_post(again) and again.crew == tower.id:
					on += 1
				elif again.crew < 0 and st.inside_walls(again.pos):
					yard += 1
	seated = seated and replaced and on == 1 and yard == 2
	var yard_range := float(Defs.SOLDIERS["mage"]["range"])
	# Внешняя грань клетки стены — линия WALL плюс полклетки. 16 м за ней — место внешнего кольца.
	var face := Defs.WALL + 1.0
	var ring := Vector3(face + 16.0, 0.0, tower.pos.z)
	var left := ring + Vector3(0.0, 0.0, -0.8)
	var right := ring + Vector3(0.0, 0.0, 0.8)
	var gob_a := _plant(sim, "goblin", left)
	var gob_b := _plant(sim, "goblin", right)
	var wy := _plant(sim, "wyvern", ring)
	wy.lift = 7.0
	var hp_a := gob_a.hp
	var hp_b := gob_b.hp
	var hp_w := wy.hp
	var far := seated and _xy(posted.pos, ring) > yard_range + 0.5
	var yard_far := true
	var yard_at := {}
	for u3 in _living_kind(st, "mage"):
		var other: GameState.Soldier = u3
		if other == posted:
			continue
		if _xy(other.pos, ring) <= yard_range:
			yard_far = false
		yard_at[other.id] = other.pos
	st.stock["crystal"] = 0
	st.phase = "day"
	var steps := int(round(10.0 / Defs.TICK))
	var ball := false
	var slowed := false
	for _i in steps:
		for id in yard_at:
			var hold: GameState.Soldier = st.soldiers[id]
			var at: Vector3 = yard_at[id]
			hold.pos = at
			hold.crew = -1
		_hold_enemy(st, gob_a, left)
		_hold_enemy(st, gob_b, right)
		_pin_flyer(st, wy, ring, 7.0)
		st.phase = "day"
		st.phase_left = 100000.0
		_step_sim(sim)
		if gob_a.hp < hp_a - 0.5 and gob_b.hp < hp_b - 0.5:
			ball = true
		if wy.slow > 0.0:
			slowed = true
		if ball and slowed:
			break
	var flyer := slowed and wy.hp >= hp_w - 0.05
	var alone := st.crew_man(tower) == posted and posted != null and st.on_post(posted)
	var recall: Dictionary = st.options_for(h).get("crew", {})
	var recall_ok := String(recall.get("what", "")) == "recall" and String(recall.get("key", "")) == "C"
	sim.command(1, ["crew"])
	for u4 in _living_kind(st, "mage"):
		var gone: GameState.Soldier = u4
		gone.alive = false
		gone.hp = 0.0
		gone.crew = -1
	var sword := _of_kind(st, "barracks_sword")
	var bow := _of_kind(st, "barracks_bow")
	var musket := _of_kind(st, "barracks_musket")
	if sword != null:
		sim._spawn_soldier(sword, "swordsman")
	if bow != null:
		bow.built = true
		sim._spawn_soldier(bow, "archer")
	if musket != null:
		musket.built = true
		sim._spawn_soldier(musket, "musketeer")
	sim.command(1, ["crew"])
	var foreign := 0
	for u5 in st.soldiers.values():
		var body: GameState.Soldier = u5
		if not body.alive:
			continue
		if body.kind != "mage" and body.crew == tower.id:
			foreign += 1
	var refused := foreign == 0 and tower.post_kind == "mage" and st.crew_man(tower) == null and recall_ok
	print("  шпиль: без %d, покупка %d, руины %d, пост %d/%d, замена %d, шар %d, летун %d, дальше %.1f, чужие %d" % [1 if closed and slipped == 0 else 0, 1 if priced and bought and kept and still else 0, tower.tier, on, yard, 1 if replaced else 0, 1 if ball else 0, 1 if flyer else 0, _xy(tower.pos, ring), foreign])
	return closed and slipped == 0 and priced and bought and kept and still and seated and far and yard_far and ball and flyer and alone and refused


# ---------- второй ярус: площадки и жаровни ----------

func _wall2_yard(st: GameState, u: GameState.Soldier) -> bool:
	if u == null or not u.alive or not st.inside_walls(u.pos):
		return false
	var dz := Defs.WALL - u.pos.z
	var gy := st.ground(u.pos.x, u.pos.z)
	return dz > 0.5 and dz <= 8.0 and absf(u.pos.y - gy) < 0.75


func _wall2_on(st: GameState, u: GameState.Soldier) -> bool:
	if u == null or not u.alive or st.inside_walls(u.pos):
		return false
	var gy := st.ground(u.pos.x, u.pos.z)
	if absf(u.pos.y - gy - Defs.WALL2_TOP) > 0.45:
		return false
	for s: GameState.Struct in st.structs:
		if s.kind != "wall" or s.tier < 2 or not s.alive():
			continue
		if _xy(u.pos, s.pos) <= 1.25:
			return true
	return false


func _wall2_foot(st: GameState, wall: GameState.Struct) -> Vector3:
	var out := Vector3.ZERO
	if absf(wall.pos.x) > absf(wall.pos.z):
		out = Vector3(signf(wall.pos.x), 0.0, 0.0)
	else:
		out = Vector3(0.0, 0.0, 1.0 if wall.pos.z >= 0.0 else -1.0)
	var p := wall.pos + out * 2.2
	p.y = st.ground(p.x, p.z)
	return p


## Днём без вылазки лучники сходят со стены и снаружи за воротами — к своим слотам у казармы.
## Дозор на вышке за это время поста не бросает.
func _archer_day() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bow := _bow_arm(st)
	var south := _struct_near(st, "wall", Vector3(0.0, 0.0, Defs.WALL))
	var watch := _watch_build(st)
	if bow == null or south == null or watch == null:
		print("  день лучников: стена 0, снаружи 0, дозор 0")
		return false
	south.tier = 2
	var pad := sim._spawn_soldier(bow, "archer")
	var gate := sim._spawn_soldier(bow, "archer")
	var look := sim._spawn_soldier(bow, "archer")
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	watch.post = 1
	sim._bind_crew(watch, look)
	_watch_put(sim, watch, look)
	var top := Vector3(south.pos.x, st.ground(south.pos.x, south.pos.z) + Defs.WALL2_TOP, south.pos.z)
	pad.pos = top
	pad.moving = false
	var out := Vector3(0.0, 0.0, Defs.WALL + Defs.SORTIE_MEET)
	gate.pos = Vector3(out.x, st.ground(out.x, out.z), out.z)
	gate.moving = false
	st.phase = "day"
	st.phase_left = 100000.0
	st.enemies.clear()
	st.wave_dirs = []
	var near_pad := false
	var near_gate := false
	var watch_ok := false
	var steps := int(round(18.0 / Defs.TICK))
	for _i in steps:
		st.phase = "day"
		st.phase_left = 100000.0
		_step_sim(sim)
		near_pad = st.inside_walls(pad.pos) and _xy(pad.pos, pad.slot) <= 2.5 and absf(pad.pos.y - st.ground(pad.pos.x, pad.pos.z)) < 0.75
		near_gate = st.inside_walls(gate.pos) and _xy(gate.pos, gate.slot) <= 2.5 and absf(gate.pos.y - st.ground(gate.pos.x, gate.pos.z)) < 0.75
		watch_ok = look.alive and st.on_post(look) and _aloft(look, watch)
		if near_pad and near_gate and watch_ok:
			break
	print("  день лучников: стена %d, снаружи %d, дозор %d" % [1 if near_pad else 0, 1 if near_gate else 0, 1 if watch_ok else 0])
	return near_pad and near_gate and watch_ok


## Точка на земле снаружи, рядом с башней, откуда поле двора уже не уводит.
func _out_by_tower(st: GameState, tower: GameState.Struct) -> Vector3:
	var out := Vector3(0.0, 0.0, 1.0)
	if absf(tower.pos.x) > absf(tower.pos.z):
		out = Vector3(signf(tower.pos.x), 0.0, 0.0)
	elif tower.pos.z < 0.0:
		out = Vector3(0.0, 0.0, -1.0)
	var side := Vector3(-out.z, 0.0, out.x)
	var dist := 4.5
	while dist <= 12.0:
		var shifts: Array[float] = [0.0, 2.2, -2.2, 4.4, -4.4]
		for shift in shifts:
			var p := tower.pos + out * dist + side * float(shift)
			if st.inside_walls(p) or not st.hero_fits(p.x, p.z):
				continue
			return Vector3(p.x, st.ground(p.x, p.z), p.z)
		dist += 1.5
	var fall := tower.pos + out * 8.0
	return Vector3(fall.x, st.ground(fall.x, fall.z), fall.z)


func _on_ground(st: GameState, u: GameState.Soldier) -> bool:
	return absf(u.pos.y - st.ground(u.pos.x, u.pos.z)) < 0.75


## Ночь, пост на площадке. Снаружи у башни стрелок заходит воротами и встаёт на неё.
## Днём сходит во двор, с ночью снова на площадке. Дозор с вышки не сходит.
func _archer_night() -> bool:
	var pack := _archer_night_pack()
	if pack.is_empty():
		print("  ночь лучников: снаружи 0/0, день 0/0, снова 0/0, дозор 0")
		return false
	var out_pack := _archer_night_pack()
	if out_pack.is_empty():
		print("  ночь лучников: снаружи 0/0, день 0/0, снова 0/0, дозор 0")
		return false
	var day_ok := _archer_night_day(pack)
	var back_a: bool = day_ok["back_a"]
	var back_m: bool = day_ok["back_m"]
	var day_a: bool = day_ok["day_a"]
	var day_m: bool = day_ok["day_m"]
	var watch_ok: bool = day_ok["watch"]
	var out_ok := _archer_night_out(out_pack)
	var out_a: bool = out_ok["a"]
	var out_m: bool = out_ok["m"]
	var began: bool = out_ok["began"]
	print("  ночь лучников: снаружи %d/%d (старт %d), день %d/%d, снова %d/%d, дозор %d" % [1 if out_a else 0, 1 if out_m else 0, 1 if began else 0, 1 if day_a else 0, 1 if day_m else 0, 1 if back_a else 0, 1 if back_m else 0, 1 if watch_ok else 0])
	return began and out_a and out_m and day_a and day_m and back_a and back_m and watch_ok


func _archer_night_pack() -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var bow := _bow_arm(st)
	var mages := _mage_arm(st)
	var east := _struct_near(st, "wall", Vector3(8.0, 0.0, Defs.WALL))
	var west := _struct_near(st, "wall", Vector3(-8.0, 0.0, Defs.WALL))
	var watch := _watch_build(st)
	if yard == null or bow == null or mages == null or east == null or west == null or east.id == west.id or watch == null:
		return {}
	east.tier = 2
	west.tier = 2
	sim._spawn_soldier(yard, "commander")
	var archer := sim._spawn_soldier(bow, "archer")
	var mage := sim._spawn_soldier(mages, "mage")
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	watch.post = 1
	watch.post_kind = "archer"
	var look := sim._spawn_soldier(bow, "archer")
	_watch_put(sim, watch, look)
	return {
		"sim": sim, "st": st, "archer": archer, "mage": mage,
		"look": look, "watch": watch, "east": east, "west": west,
	}


func _archer_night_day(pack: Dictionary) -> Dictionary:
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	var archer: GameState.Soldier = pack["archer"]
	var mage: GameState.Soldier = pack["mage"]
	var look: GameState.Soldier = pack["look"]
	var watch: GameState.Struct = pack["watch"]
	var east: GameState.Struct = pack["east"]
	var west: GameState.Struct = pack["west"]
	var top_w := Vector3(west.pos.x, st.ground(west.pos.x, west.pos.z) + Defs.WALL2_TOP, west.pos.z)
	var top_e := Vector3(east.pos.x, st.ground(east.pos.x, east.pos.z) + Defs.WALL2_TOP, east.pos.z)
	archer.pos = top_w
	mage.pos = top_e
	archer.moving = false
	mage.moving = false
	st.phase = "day"
	st.phase_left = 100000.0
	st.enemies.clear()
	st.wave_dirs = []
	var watch_ok := _aloft(look, watch) and st.on_post(look)
	var day_a := false
	var day_m := false
	var steps := int(round(22.0 / Defs.TICK))
	for _i in steps:
		st.phase = "day"
		st.phase_left = 100000.0
		_step_sim(sim)
		if not _aloft(look, watch) or not st.on_post(look):
			watch_ok = false
		day_a = st.inside_walls(archer.pos) and _on_ground(st, archer) and _xy(archer.pos, archer.slot) <= 2.5
		day_m = st.inside_walls(mage.pos) and _on_ground(st, mage) and _xy(mage.pos, mage.slot) <= 2.5
		if day_a and day_m:
			break
	st.phase = "night"
	st.phase_left = 100000.0
	st.night_time = 1.0
	st.wave_dirs = [0]
	st.enemies.clear()
	_queue_lane(sim, "goblin", 0, 1)
	var back_a := false
	var back_m := false
	var back_n := int(round(20.0 / Defs.TICK))
	for _j in back_n:
		st.phase = "night"
		st.phase_left = 100000.0
		_step_sim(sim)
		if not _aloft(look, watch) or not st.on_post(look):
			watch_ok = false
		back_a = _wall2_on(st, archer)
		back_m = _wall2_on(st, mage)
		if back_a and back_m:
			break
	return {"day_a": day_a, "day_m": day_m, "back_a": back_a, "back_m": back_m, "watch": watch_ok}


func _archer_night_out(pack: Dictionary) -> Dictionary:
	var sim: Sim = pack["sim"]
	var st: GameState = pack["st"]
	var archer: GameState.Soldier = pack["archer"]
	var mage: GameState.Soldier = pack["mage"]
	var left := _struct_near(st, "gatetower", Vector3(-4.0, 0.0, Defs.WALL))
	var right := _struct_near(st, "gatetower", Vector3(4.0, 0.0, Defs.WALL))
	if left == null or right == null or left.id == right.id:
		return {"a": false, "m": false, "began": false}
	archer.pos = _out_by_tower(st, left)
	mage.pos = _out_by_tower(st, right)
	archer.moving = false
	mage.moving = false
	var began := not st.inside_walls(archer.pos) and not st.inside_walls(mage.pos) and _on_ground(st, archer) and _on_ground(st, mage)
	began = began and _xy(archer.pos, left.pos) <= 12.0 and _xy(mage.pos, right.pos) <= 12.0
	st.phase = "night"
	st.phase_left = 100000.0
	st.night_time = 1.0
	st.wave_dirs = [0]
	st.enemies.clear()
	_queue_lane(sim, "goblin", 0, 1)
	var on_a := false
	var on_m := false
	var steps := int(round(20.0 / Defs.TICK))
	for _i in steps:
		st.phase = "night"
		st.phase_left = 100000.0
		_step_sim(sim)
		on_a = _wall2_on(st, archer)
		on_m = _wall2_on(st, mage)
		if on_a and on_m:
			break
	return {"a": on_a, "m": on_m, "began": began}


## Пока сегмент первого яруса, лучник во дворе. Два сегмента второго яруса — по стрелку:
## лучник и маг на них, не во дворе. Сегменты разрушены — оба живы и снова во дворе.
func _wall2_posts() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var bow := _bow_arm(st)
	var tower := _of_kind(st, "mage_tower")
	var east := _struct_near(st, "wall", Vector3(8.0, 0.0, Defs.WALL))
	var west := _struct_near(st, "wall", Vector3(-8.0, 0.0, Defs.WALL))
	if yard == null or bow == null or tower == null or east == null or west == null or east.id == west.id:
		print("  площадки: двор 0, на стене 0/0, мечник 0, пролом 0/0")
		return false
	tower.built = true
	tower.blocks = true
	tower.hp = tower.max_hp
	sim._spawn_soldier(yard, "commander")
	var sword := sim._spawn_soldier(yard, "swordsman")
	var archer := sim._spawn_soldier(bow, "archer")
	var mage := sim._spawn_soldier(tower, "mage")
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = [0]
	_queue_lane(sim, "goblin", 0, 1)
	var z := Defs.WALL - 1.0 - Defs.ARCHER_INSET
	archer.pos = Vector3(1.0, st.ground(1.0, z), z)
	mage.pos = Vector3(-1.0, st.ground(-1.0, z), z)
	var left := false
	var warm := int(round(4.0 / Defs.TICK))
	for _i in warm:
		_step_sim(sim)
		if not st.inside_walls(archer.pos) or archer.pos.y > st.ground(archer.pos.x, archer.pos.z) + 1.2:
			left = true
	var yard1 := (not left) and _wall2_yard(st, archer)
	east.tier = 2
	west.tier = 2
	var on_a := false
	var on_m := false
	var sword_up := 0
	var climb := int(round(12.0 / Defs.TICK))
	for _i in climb:
		_step_sim(sim)
		if sword.alive and sword.pos.y > st.ground(sword.pos.x, sword.pos.z) + 2.0:
			sword_up = 1
		on_a = _wall2_on(st, archer)
		on_m = _wall2_on(st, mage)
		if on_a and on_m:
			break
	east.hp = 0.0
	west.hp = 0.0
	var back := false
	var both := 0
	var down := int(round(6.0 / Defs.TICK))
	for _i in down:
		_step_sim(sim)
		both = 1 if archer.alive and mage.alive else 0
		back = both == 1 and _wall2_yard(st, archer) and _wall2_yard(st, mage)
		if back:
			break
	print("  площадки: двор %d, на стене %d/%d, мечник %d, пролом живы %d во дворе %d" % [1 if yard1 else 0, 1 if on_a else 0, 1 if on_m else 0, sword_up, both, 1 if back else 0])
	return yard1 and on_a and on_m and sword_up == 0 and both == 1 and back


## Паук на гребне идёт вдоль сегмента и сходит с разрушенного. Лучник и маг смещаются
## по верху к своему посту. Герой поднимается и спускается по лестнице во дворе.
## Мечник на стену не встаёт.
func _wall_walk() -> bool:
	var spider := _wall_walk_spider()
	var allies := _wall_walk_allies()
	var hero := _wall_walk_hero()
	var along: bool = spider["along"]
	var down: bool = spider["down"]
	var back_a: bool = allies["a"]
	var back_m: bool = allies["m"]
	var low: bool = allies["low"]
	var sword: bool = allies["sword"]
	var up: bool = hero["up"]
	var walked: bool = hero["along"]
	var descended: bool = hero["down"]
	var held: bool = hero["held"]
	print("  ход по стене: паук вдоль %d сход %d, стрелки %d/%d низ %d мечник %d, герой вверх %d вдоль %d вниз %d упор %d" % [1 if along else 0, 1 if down else 0, 1 if back_a else 0, 1 if back_m else 0, 1 if low else 0, 1 if sword else 0, 1 if up else 0, 1 if walked else 0, 1 if descended else 0, 1 if held else 0])
	return along and down and back_a and back_m and not low and not sword and up and walked and descended and held


func _wall_walk_spider() -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var wall := _struct_near(st, "wall", Vector3(16.0, 0.0, -Defs.WALL))
	if wall == null:
		return {"along": false, "down": false}
	var far := WorldMap.cell_center(wall.cells[0])
	for raw in wall.cells:
		var p := WorldMap.cell_center(int(raw))
		if absf(p.x) > absf(far.x):
			far = p
	var e := _plant(sim, "spider", far)
	e.lift = sim._wall_top(wall)
	var x0 := e.pos.x
	var along := false
	var steps := int(round(1.6 / Defs.TICK))
	for _i in steps:
		_step_sim(sim)
		var here := st.struct_at(WorldMap.cell_of(e.pos.x, e.pos.z))
		var on := here != null and here.kind == "wall" and here.blocks and here.alive()
		if on and absf(e.pos.x - x0) > 3.0 and e.lift >= sim._wall_top(here) - 0.5:
			along = true
			break
	var stood := st.struct_at(WorldMap.cell_of(e.pos.x, e.pos.z))
	if stood != null and stood.kind == "wall":
		stood.hp = 0.0
	var x_dead := e.pos.x
	var drift := 0.0
	var down_n := int(round(1.2 / Defs.TICK))
	for _j in down_n:
		_step_sim(sim)
		if e.lift > 1.0:
			drift = maxf(drift, absf(e.pos.x - x_dead))
	var down := e.lift < 0.4 and drift < 0.8
	return {"along": along, "down": down}


func _wall_walk_allies() -> Dictionary:
	var fail := {"a": false, "m": false, "low": true, "sword": true}
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	var bow := _bow_arm(st)
	var tower := _of_kind(st, "mage_tower")
	var segs: Array[GameState.Struct] = []
	var xs: Array[float] = [8.0, 12.0, 16.0, 20.0]
	for x in xs:
		var seg := _struct_near(st, "wall", Vector3(x, 0.0, Defs.WALL))
		if seg != null:
			segs.append(seg)
	if yard == null or bow == null or tower == null or segs.size() != 4:
		return fail
	tower.built = true
	tower.blocks = true
	tower.hp = tower.max_hp
	for seg in segs:
		seg.tier = 2
	sim._spawn_soldier(yard, "commander")
	var sword := sim._spawn_soldier(yard, "swordsman")
	var archer := sim._spawn_soldier(bow, "archer")
	var mage := sim._spawn_soldier(tower, "mage")
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	st.phase = "night"
	st.night_time = 1.0
	st.wave_dirs = [0]
	_queue_lane(sim, "goblin", 0, 1)
	var z := Defs.WALL - 1.0 - Defs.ARCHER_INSET
	archer.pos = Vector3(8.0, st.ground(8.0, z), z)
	mage.pos = Vector3(12.0, st.ground(12.0, z), z)
	var on_a := false
	var on_m := false
	var sword_up := false
	var climb := int(round(16.0 / Defs.TICK))
	for _i in climb:
		st.phase = "night"
		st.phase_left = 100000.0
		_step_sim(sim)
		if sword.alive and sword.pos.y > st.ground(sword.pos.x, sword.pos.z) + 2.0:
			sword_up = true
		on_a = _wall2_on(st, archer)
		on_m = _wall2_on(st, mage)
		if on_a and on_m:
			break
	if not on_a or not on_m:
		return {"a": false, "m": false, "low": false, "sword": sword_up}
	var home_a := archer.pos
	var home_m := mage.pos
	var top_a := _wall_walk_far(st, home_a, 1.0e8)
	var top_m := _wall_walk_far(st, home_m, top_a.x)
	if _xy(top_a, home_a) < 6.0 or _xy(top_m, home_m) < 3.0:
		return {"a": false, "m": false, "low": false, "sword": sword_up}
	archer.pos = top_a
	mage.pos = top_m
	archer.attack_t = -1.0
	mage.attack_t = -1.0
	archer.moving = true
	mage.moving = true
	var low := false
	var back_a := false
	var back_m := false
	var walk := int(round(6.0 / Defs.TICK))
	for _j in walk:
		st.phase = "night"
		st.phase_left = 100000.0
		_step_sim(sim)
		if sword.alive and sword.pos.y > st.ground(sword.pos.x, sword.pos.z) + 2.0:
			sword_up = true
		if archer.pos.y < st.ground(archer.pos.x, archer.pos.z) + Defs.WALL2_TOP - 0.6:
			low = true
		if mage.pos.y < st.ground(mage.pos.x, mage.pos.z) + Defs.WALL2_TOP - 0.6:
			low = true
		back_a = _xy(archer.pos, home_a) <= 1.6 and archer.pos.y > st.ground(archer.pos.x, archer.pos.z) + Defs.WALL2_TOP - 0.6
		back_m = _xy(mage.pos, home_m) <= 1.6 and mage.pos.y > st.ground(mage.pos.x, mage.pos.z) + Defs.WALL2_TOP - 0.6
		if back_a and back_m:
			break
	return {"a": back_a, "m": back_m, "low": low, "sword": sword_up}


## Дальний живой второй ярус той же южной стороны. avoid — не занимать уже выбранный сегмент.
func _wall_walk_far(st: GameState, home: Vector3, avoid: float) -> Vector3:
	var best := home
	var best_d := 0.0
	for s: GameState.Struct in st.structs:
		if s.kind != "wall" or s.tier < 2 or not s.alive():
			continue
		if absf(s.pos.z - home.z) > 1.5:
			continue
		if absf(s.pos.x - avoid) < 1.5:
			continue
		var d := absf(s.pos.x - home.x)
		if d > best_d:
			best_d = d
			best = Vector3(s.pos.x, st.ground(s.pos.x, s.pos.z) + Defs.WALL2_TOP, s.pos.z)
	return best


func _wall_walk_hero() -> Dictionary:
	var st := GameState.new(WorldMap.new(7))
	var north := _struct_near(st, "wall", Vector3(0.0, 0.0, -Defs.WALL))
	var side := _struct_near(st, "wall", Vector3(16.0, 0.0, -Defs.WALL))
	if north == null or side == null or not st.is_stair_wall(north) or st.is_stair_wall(side):
		return {"up": false, "along": false, "down": false, "held": false}
	var pos := Vector3(0.0, 0.0, -Defs.WALL + Defs.CELL * 0.5 + Defs.STAIR_RUN)
	pos.y = st.ground(pos.x, pos.z)
	var up := false
	for _i in 24:
		var prev := pos
		pos = st.hero_try_step(pos, Vector3(0.0, 0.0, -0.4))
		pos.y = st.hero_surface_y(pos.x, pos.z, prev)
		if pos.y >= st.ground(pos.x, pos.z) + Defs.WALL_TOP - 0.35:
			var cell := st.struct_at(WorldMap.cell_of(pos.x, pos.z))
			if cell != null and cell.kind == "wall" and cell.alive():
				up = true
				break
	var x0 := pos.x
	var along := false
	var dipped := false
	for _j in 16:
		var prev := pos
		pos = st.hero_try_step(pos, Vector3(0.45, 0.0, 0.0))
		pos.y = st.hero_surface_y(pos.x, pos.z, prev)
		if pos.y < st.ground(pos.x, pos.z) + Defs.WALL_TOP - 0.5:
			dipped = true
	along = pos.x > x0 + 3.0 and not dipped
	for _k in 24:
		if absf(pos.x) <= 0.45:
			break
		var prev := pos
		pos = st.hero_try_step(pos, Vector3(-signf(pos.x) * 0.45, 0.0, 0.0))
		pos.y = st.hero_surface_y(pos.x, pos.z, prev)
	var down := false
	for _n in 24:
		var prev := pos
		pos = st.hero_try_step(pos, Vector3(0.0, 0.0, 0.4))
		pos.y = st.hero_surface_y(pos.x, pos.z, prev)
		if st.inside_walls(pos) and pos.y < st.ground(pos.x, pos.z) + 0.45:
			down = true
			break
	var top := Vector3(side.pos.x, st.ground(side.pos.x, side.pos.z) + Defs.WALL_TOP, side.pos.z)
	var off := st.hero_try_step(top, Vector3(0.0, 0.0, 2.0))
	var yard := side.pos + Vector3(0.0, 0.0, 3.0)
	yard.y = st.ground(yard.x, yard.z)
	var onto := st.hero_try_step(yard, Vector3(0.0, 0.0, -2.5))
	var onto_cell := st.struct_at(WorldMap.cell_of(onto.x, onto.z))
	var entered := onto_cell != null and onto_cell.kind == "wall" and onto_cell.alive()
	var held := _xy(off, top) < 0.05 and not entered
	return {"up": up, "along": along, "down": down, "held": held}


## Западная стена, карта 7. У самой кромки до волка по горизонтали столько же, сколько в поле.
func _wall_bite() -> bool:
	var ok := true
	for x: float in [-29.0, -25.85, -25.5]:
		var st := GameState.new(WorldMap.new(7))
		var sim := Sim.new(st, 7)
		var h := sim.add_hero(1)
		var up := x > -26.0
		h.pos = Vector3(x, st.ground(x, 6.0) + (Defs.WALL_TOP if up else 0.0), 6.0)
		var wolf := _plant(sim, "wolf", Vector3(x - 1.65, 0.0, 6.0))
		var start := wolf.pos
		if not sim._enemy_can_enter(WorldMap.cell_of(start.x, start.z), false) or st.on_wall_walk(h.pos) != up:
			return false
		var hp := h.hp
		var wolf_hp := wolf.hp
		var walls := _outer_wall_hp(st)
		h.swing_dir = Vector3.LEFT
		sim._sword_hit(h)
		sim._pick_aim(wolf, Defs.ENEMIES["wolf"])
		var picked := sim._aim_ok
		_run_sim(sim, 1.1)
		var damage := walls - _outer_wall_hp(st)
		print("  запад x=%.2f: цель %s, меч %.0f, укус с учётом лечения %.1f, урон стене %.0f" % [x, picked, wolf_hp - wolf.hp, hp - h.hp, damage])
		if up:
			ok = ok and not picked and h.hp == hp and wolf.hp == wolf_hp and wolf.target_hero < 0 and damage > 0.0
		else:
			ok = ok and picked and h.hp < hp and wolf.hp < wolf_hp
	return ok


## Во время замаха цель может подняться на стену или оказаться по ту сторону кладки.
func _wall_melee() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var crest := Vector3(-25.85, Defs.WALL_TOP, 6.0)
	var foot := Vector3(-26.5, 0.0, 6.0)
	var field := foot + Vector3.LEFT * 1.65
	var man := sim._spawn_soldier(_bow_arm(st), "archer")
	man.pos = crest
	h.pos = field
	var orc := _plant(sim, "orc", foot)
	orc.cd = 0.0
	sim._pick_aim(orc, Defs.ENEMIES["orc"])
	var chose_ground := sim._aim.hero == h
	sim._begin(orc, h.id, -1)
	if orc.attack_t < 0.0:
		return false
	var hp := h.hp
	h.pos = crest
	sim._tick_enemy(orc, 1.0)
	var dodged := h.hp == hp
	orc.cd = 0.0
	sim._begin(orc, -1, -1, man.id)
	var no_swing := orc.attack_t < 0.0
	var wolf := _plant(sim, "wolf", foot)
	wolf.cd = 0.0
	man.pos = field
	sim._pick_aim(wolf, Defs.ENEMIES["wolf"])
	var chose_man := sim._aim.soldier == man
	sim._begin(wolf, -1, -1, man.id)
	if wolf.attack_t < 0.0:
		return false
	var before := man.hp
	man.pos = Vector3(-23.5, 0.0, 6.0)
	sim._tick_enemy(wolf, 1.0)
	var blocked := man.hp == before
	# Мышь перелетает стену к бойцу во дворе, даже когда герой наверху ближе.
	var vamp := _plant(sim, "vampire", foot)
	hp = h.hp
	for _i in int(3.0 / Defs.TICK):
		sim._tick_enemy(vamp, Defs.TICK)
		if man.hp < before:
			break
	var flight := h.hp == hp and man.hp < before and vamp.pos.x >= -24.0
	var ogre := _plant(sim, "ogre", foot)
	ogre.cd = 0.0
	hp = h.hp
	sim._tick_enemy(ogre, Defs.TICK)
	sim._tick_enemy(ogre, 1.2)
	var club := h.hp < hp
	var spider := _plant(sim, "spider", crest + Vector3.BACK)
	spider.lift = Defs.WALL_TOP
	spider.cd = 0.0
	hp = h.hp
	sim._tick_enemy(spider, Defs.TICK)
	sim._tick_enemy(spider, 1.0)
	var bitten := h.hp < hp
	print("  ближний бой: выбор внизу %s/%s, уход наверх %s, без замаха %s, за стеной %s, вампир %s, огр %s, паук наверху %s" % [chose_ground, chose_man, dodged, no_swing, blocked, flight, club, bitten])
	return chose_ground and chose_man and dodged and no_swing and blocked and flight and club and bitten


## Без улучшения казармы смола молчит. После — враг у сегмента получает урон, свой мечник нет.
## Стена при этом не загорается.
func _wall2_pitch() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bow := _bow_arm(st)
	var yard := _army_arm(st)
	var wall := _struct_near(st, "wall", Vector3(8.0, 0.0, Defs.WALL))
	if bow == null or yard == null or wall == null:
		print("  смола: без 0, со смолой 0, свой 0, стена 0")
		return false
	bow.tier = 1
	wall.tier = 2
	var spot := _wall2_foot(st, wall)
	var foe := _plant(sim, "goblin", spot)
	var man := sim._spawn_soldier(yard, "swordsman")
	var hp0 := wall.hp
	var man0 := man.hp
	var foe0 := foe.hp
	var cold_n := int(round(2.2 / Defs.TICK))
	for _i in cold_n:
		foe.pos = spot
		man.pos = spot
		man.cd = 1000.0
		_hold_enemy(st, foe, spot)
		_step_sim(sim)
	var cold := foe0 - foe.hp
	var cold_man := man0 - man.hp
	var cold_wall := hp0 - wall.hp
	bow.tier = 2
	foe.hp = foe0
	foe.alive = true
	man.hp = man0
	man.alive = true
	var hot_n := int(round(1.35 / Defs.TICK))
	for _i in hot_n:
		foe.pos = spot
		man.pos = spot
		man.cd = 1000.0
		_hold_enemy(st, foe, spot)
		_step_sim(sim)
	var hot := foe0 - foe.hp
	var hot_man := man0 - man.hp
	var hot_wall := hp0 - wall.hp
	var splashes := int(round(hot / Defs.PITCH_DMG)) if Defs.PITCH_DMG > 0.0 else 0
	var pitch_only := splashes >= 1 and splashes <= 2 and absf(hot - float(splashes) * Defs.PITCH_DMG) < 0.05
	print("  смола: без %.1f (свой %.1f, стена %.1f), со смолой %.1f, свой %.1f, горит %.1f" % [cold, cold_man, cold_wall, hot, hot_man, wall.burn])
	return cold <= 0.05 and cold_man <= 0.05 and cold_wall <= 0.05 and wall.burn <= 0.0 and pitch_only and hot_man <= 0.05 and hot_wall <= 0.05 and man.alive


## Враг волны на земле у внешней кромки, но не в её середине: клетка сегмента сбоку от рта,
## центр на радиус тела снаружи, тело касается кромки. Так он стоит, если подошёл к стене.
## Казарма лучников улучшена, сегмент второго яруса — смола должна снять жизни.
func _pitch_edge() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bow := _bow_arm(st)
	var wall := _struct_near(st, "wall", Vector3(8.0, 0.0, Defs.WALL))
	if bow == null or wall == null:
		print("  кромка: сегмента нет, урон 0")
		return false
	bow.tier = 2
	wall.tier = 2
	var out := Vector3.ZERO
	if absf(wall.pos.x) > absf(wall.pos.z):
		out = Vector3(signf(wall.pos.x), 0.0, 0.0)
	else:
		out = Vector3(0.0, 0.0, 1.0 if wall.pos.z >= 0.0 else -1.0)
	var along := Vector3(-out.z, 0.0, out.x)
	var face := Defs.CELL * 0.5
	var body := float(Defs.ENEMIES["goblin"]["r"])
	var mouth := wall.pos + out * face
	var spot := wall.pos + along * face + out * (face + body)
	spot.y = st.ground(spot.x, spot.z)
	var foe := _plant(sim, "goblin", spot)
	var foe0 := foe.hp
	var off := _xy(spot, mouth)
	var gap := _dist_cells(spot, wall.cells) - body
	var hot_n := int(round(1.35 / Defs.TICK))
	for _i in hot_n:
		foe.lift = 0.0
		_hold_enemy(st, foe, spot)
		_step_sim(sim)
	var hot := foe0 - foe.hp
	var splashes := int(round(hot / Defs.PITCH_DMG)) if Defs.PITCH_DMG > 0.0 else 0
	var pitch_only := splashes >= 1 and splashes <= 2 and absf(hot - float(splashes) * Defs.PITCH_DMG) < 0.05
	var on_ground := absf(spot.y - st.ground(spot.x, spot.z)) < 0.05 and foe.camp < 0
	print("  кромка: от рта %.2f, зазор %.2f, урон %.1f, снаружи %d" % [off, gap, hot, 1 if not st.inside_walls(spot) else 0])
	return on_ground and off > 0.5 and gap <= 0.05 and not st.inside_walls(spot) and pitch_only


## Жаровня стоит у внешней кромки сегмента на всех четырёх сторонах стены.
## Место считает вид (StructView._pitch_local), и поворот сегмента не должен уводить её внутрь.
## Узел вида поворачивается на s.yaw, поэтому мир = s.pos + локаль.rotated(UP, s.yaw).
func _pitch_side() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var view := StructView.new()
	var total := 0
	var inside := 0
	for s in st.structs:
		if String(s.kind) != "wall":
			continue
		total += 1
		view.s = s
		var at: Vector3 = view._pitch_local()
		var spos: Vector3 = s.pos
		var world: Vector3 = spos + at.rotated(Vector3.UP, s.yaw)
		if maxf(absf(world.x), absf(world.z)) < Defs.WALL + 0.3:
			inside += 1
			print("  жаровня внутри: сегмент %s yaw %.2f, в мире %s" % [spos, s.yaw, world])
	view.free()
	print("  жаровни: сегментов %d, внутри %d" % [total, inside])
	return inside == 0 and total > 0


## Свободная клетка в поле южнее замка, недалеко от ворот: земля, без строений и залежей.
func _crater_spot(st: GameState) -> int:
	var g := Defs.GRID
	for cz in range(110, 126):
		for cx in range(100, 120):
			var c := cz * g + cx
			if int(st.map.cells[c]) != WorldMap.OPEN:
				continue
			if st.struct_at(c) != null or st.node_blocks(c):
				continue
			return c
	return -1


## После разрушения ворот воронка перекрыла одну клетку. Соседняя свободна.
func _gate_crater_route() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _of_kind(st, "gate")
	sim._damage_struct(gate, gate.hp, gate.pos)
	for i in 5:
		sim._emit(["crater", 1.0, Defs.WALL, 2.7, 0.85])
	sim._rebuild_fields()
	var e := sim.spawn_enemy("orc", Vector3(1, 0, Defs.WALL + 4))
	var blocked := WorldMap.cell_of(1, Defs.WALL)
	var free := WorldMap.cell_of(-1, Defs.WALL)
	var crossed := false
	for i in int(round(6.0 / Defs.TICK)):
		_step_sim(sim)
		var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
		if cell == blocked:
			return false
		if cell == free:
			crossed = true
	print("  воронка в створе: орк %.2f, %.2f" % [e.pos.x, e.pos.z])
	return crossed and st.inside_walls(e.pos) and sim._field[blocked] >= Sim.INF and sim._field_climb[blocked] >= Sim.INF


## Один и тот же короткий шаг внутри метрового квадрата. Округление глубины до
## ближайшего отсчёта здесь пропустило бы склон и на хосте, и на клиенте.
func _crater_walk() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var game := Game.new()
	game.st = st
	var at := Vector3(1, 0, 49)
	var p := at + Vector3.RIGHT * 0.6
	var step := Vector3.RIGHT * 0.2
	sim._emit(["crater", at.x, at.z, 2.7, 0.85])
	var up := game._slide(p, step)
	var down := game._slide(p, -step)
	var hill := Vector3(1, 0, 55)
	var slope := st.ground(hill.x + step.x, hill.z) - st.ground(hill.x, hill.z)
	if slope < 0.0:
		hill += step
	var uphill := step * signf(slope)
	var natural := slope != 0.0 and game._slide(hill, uphill).is_equal_approx(hill + uphill)
	var flat := Vector3(1, 0, 31)
	var level := game._slide(flat, step).is_equal_approx(flat + step)
	var client := GameState.new(WorldMap.new(7))
	client.unpack_full(st.pack_full())
	game.st = client
	var remote := game._slide(p, step)
	game.free()
	var u := GameState.Soldier.new()
	u.kind = "swordsman"
	u.pos = p
	sim._step_soldier(u, p + step, 2.0, 0.1, p, false)
	var e := sim.spawn_enemy("orc", p)
	var d: Dictionary = Defs.ENEMIES[e.kind]
	var dt := 0.2 / float(d["speed"])
	sim._steer(e, d, p + step, dt, 1.0)
	var foe := _xy(e.pos, p)
	e.pos = p
	sim._steer(e, d, p - step, dt, 1.0)
	var fly := sim.spawn_enemy("wyvern", p)
	var air: Dictionary = Defs.ENEMIES[fly.kind]
	sim._steer(fly, air, p + step, 0.2 / float(air["speed"]), 1.0)
	print("  подъём, шаг 0.20 м: герой %.3f, клиент %.3f, мечник %.3f, орк %.3f, спуск %.3f, летун %.3f" % [_xy(up, p), _xy(remote, p), _xy(u.pos, p), foe, _xy(down, p), _xy(fly.pos, p)])
	var hero := up.is_equal_approx(p + step * 0.8) and remote.is_equal_approx(up) and down.is_equal_approx(p - step)
	var foot := absf(_xy(u.pos, p) - 0.16) < 0.001 and absf(foe - 0.16) < 0.001
	return natural and level and hero and foot and absf(_xy(e.pos, p) - 0.2) < 0.001 and absf(_xy(fly.pos, p) - 0.2) < 0.001


## Отдельно проверяем шаг с соседней клетки: само поле может знать цену воронки,
## а при выборе соседа орк всё равно срежет путь через её центр.
func _crater_detour() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pit := WorldMap.cell_of(1, 49)
	var start := pit + Defs.GRID
	var straight := sim._best_neighbor(sim._field, start)
	sim._emit(["crater", 1.0, 49.0, 1.7, 0.45])
	_army_ticks(sim, 3.0)
	var walk := sim._best_neighbor(sim._field, start)
	var climb := sim._best_neighbor(sim._field_climb, start)
	var e := sim.spawn_enemy("orc", WorldMap.cell_center(start))
	var crossed := false
	for i in 90:
		sim._follow(e, Defs.ENEMIES[e.kind], Defs.TICK)
		if WorldMap.cell_of(e.pos.x, e.pos.z) == pit:
			crossed = true
	print("  обход: прямо %d, яма %d, пеший %d, паук %d, орк зашёл %s, дошёл до %.2f" % [straight, pit, walk, climb, crossed, e.pos.z])
	return straight == pit and walk >= 0 and walk != pit and climb >= 0 and climb != pit and not crossed and e.pos.z < 48.0


func _crater_only_path() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var pit := WorldMap.cell_of(1, 49)
	var row := pit - pit % Defs.GRID
	for c in range(row, row + Defs.GRID):
		if c != pit:
			st.map.cells[c] = WorldMap.ROCK
	var sim := Sim.new(st, 7)
	var start := pit + Defs.GRID
	var before := sim._field[start]
	sim._emit(["crater", 1.0, 49.0, 1.7, 0.45])
	sim._rebuild_fields()
	var after := sim._field[start]
	var e := sim.spawn_enemy("orc", WorldMap.cell_center(start))
	var entered := false
	for i in 90:
		sim._follow(e, Defs.ENEMIES[e.kind], Defs.TICK)
		if WorldMap.cell_of(e.pos.x, e.pos.z) == pit:
			entered = true
	print("  единственный проход: цена %d → %d, орк вошёл %s, дошёл до %.2f" % [before, after, entered, e.pos.z])
	return after > before and after < Sim.INF and sim._best_neighbor(sim._field, start) == pit and entered and e.pos.z < 48.0


## Полная засыпка мелкой ямы тем же событием, что у работяг. Порог 4 м
## не пересекали ни разу, поле должно обновиться в обе стороны само.
func _crater_refill() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var pit := WorldMap.cell_of(1, 49)
	var before := sim._field[pit]
	var gen := sim._wpath_gen
	sim._emit(["crater", 1.0, 49.0, 1.7, 0.45])
	_army_ticks(sim, 3.0)
	var dug := sim._field[pit]
	sim._emit(["crater", 1.0, 49.0, Defs.CRATER_FILL_R, -Defs.CRATER_SHOVEL])
	sim._emit(["crater", 1.0, 49.0, Defs.CRATER_FILL_R, -Defs.CRATER_SHOVEL])
	_army_ticks(sim, 3.0)
	var p := Vector3(1.6, 0, 49)
	var step := Vector3.RIGHT * 0.2
	var game := Game.new()
	game.st = st
	var clear := game._slide(p, step).is_equal_approx(p + step)
	game.free()
	print("  засыпка: цена %d → %d → %d, полный шаг %s" % [before, dug, sim._field[pit], clear])
	if not clear or dug <= before or dug >= Sim.INF or sim._field[pit] != before or sim._wpath_gen != gen:
		return false
	if sim._best_neighbor(sim._field, pit + Defs.GRID) != pit:
		return false
	# Работяги останавливаются раньше полного выравнивания. Оставшийся
	# склон уже проходим, но по-прежнему замедляет и стоит дороже.
	for i in 5:
		sim._emit(["crater", 1.0, 49.0, 2.7, 0.85])
	_army_ticks(sim, 2.0)
	if not st.crater_step(p, p + step).is_equal_approx(p + step):
		return false
	if sim._field[pit] < Sim.INF or st.hero_can_enter(pit):
		return false
	for i in 5:
		sim._emit(["crater", 1.0, 49.0, Defs.CRATER_FILL_R, -Defs.CRATER_SHOVEL])
	_army_ticks(sim, 2.0)
	var slope := Vector3(2.2, 0, 49)
	var restored := st.crater_step(slope, slope + step)
	print("  остаток %.2f м: цена %d, шаг %.3f" % [st.map.dug_at(1, 49), sim._field[pit], _xy(slope, restored)])
	return st.hero_can_enter(pit) and sim._field[pit] > before and sim._field[pit] < Sim.INF and restored.is_equal_approx(slope + step * 0.8)


## Глубокая воронка — преграда: враг и герой не зайдут, поле врагов её обходит. Мелкая проходима.
func _crater_block() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var cell := _crater_spot(st)
	if cell < 0:
		print("  воронка, преграда: места нет")
		return false
	var at := WorldMap.cell_center(cell)
	var open0 := sim._enemy_can_enter(cell, false) and st.hero_can_enter(cell)
	st.apply(["crater", at.x, at.z, 2.7, 0.85])
	var foe_shallow := sim._enemy_can_enter(cell, false)
	var hero_shallow := st.hero_can_enter(cell)
	var shallow_deep := st.map.dug_at(at.x, at.z)
	for _i in 4:
		st.apply(["crater", at.x, at.z, 2.7, 0.85])
	var deep := st.map.dug_at(at.x, at.z)
	var foe_deep := sim._enemy_can_enter(cell, false)
	var hero_deep := st.hero_can_enter(cell)
	var field := sim._dial(false)
	var cost := int(field[cell])
	print("  воронка, преграда: мелкая %.2f враг/герой %d/%d, глубокая %.2f враг/герой %d/%d, поле %d" % [shallow_deep, 1 if foe_shallow else 0, 1 if hero_shallow else 0, deep, 1 if foe_deep else 0, 1 if hero_deep else 0, cost])
	return open0 and foe_shallow and hero_shallow and shallow_deep < Defs.CRATER_DEEP and deep >= Defs.CRATER_DEEP and not foe_deep and not hero_deep and cost >= Sim.INF


## Приказ у воронки: работяга засыпает её до проходимой глубины, заказ снимается сам, клетка открыта.
func _crater_fill() -> bool:
	var pack := _worker_world()
	if pack["hut"] == null:
		return _worker_fail("  воронка, засыпка: хижины нет")
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	var cell := _crater_spot(st)
	if cell < 0:
		print("  воронка, засыпка: места нет")
		return false
	var at := WorldMap.cell_center(cell)
	for _i in 5:
		st.apply(["crater", at.x, at.z, 2.7, 0.85])
	var deep0 := st.map.dug_at(at.x, at.z)
	hero.pos = Vector3(at.x, 0.0, at.z - 4.0)
	var opt: Dictionary = st.options_for(hero).get("use", {})
	var what := String(opt.get("what", ""))
	sim.command(1, ["use"])
	var ordered := st.crater_orders.size()
	sim.fill_hut()
	st.phase_left = 400.0      # засыпка длиннее дня: ночь работяг по домам не загоняем
	_army_ticks(sim, 80.0)
	var left := st.map.dug_at(at.x, at.z)
	var orders := st.crater_orders.size()
	var open := st.hero_can_enter(cell) and sim._enemy_can_enter(cell, false)
	print("  воронка, засыпка: было %.2f, подсказка «%s», заказов %d → %d, стало %.2f, проход %d" % [deep0, what, ordered, orders, left, 1 if open else 0])
	return deep0 >= Defs.CRATER_DEEP and what == "crater" and ordered == 1 and orders == 0 and left < Defs.CRATER_FILL_TO and open


# ---------- грифон ----------

## Запущенный клип не означает взмах. Проверяем кость, которая держит край крыла.
func _flight_skin() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var game := _march_view(st)
	var bird := sim._spawn_soldier(_of_kind(st, "griffin_nest"), "griffin")
	bird.pos = Vector3(0, st.ground(0, 10) + 4.0, 10)
	bird.moving = true
	var bat := sim.spawn_enemy("vampire", Vector3(0, 0, 12))
	bat.air = true
	bat.lift = 4.0
	game._sync_soldiers(0.02)
	game._sync_enemies(0.02)
	var ok := true
	for view: UnitView in [game._soldiers[bird.id], game._enemies[bat.id]]:
		var mesh := view.model.find_child("geometry_0", true, false) as MeshInstance3D
		if mesh == null or mesh.skin == null:
			print("  нет привязки крыла ", view.get_meta("model"))
			ok = false
			continue
		var rig := mesh.get_node(mesh.skeleton) as Skeleton3D
		var arr := mesh.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var tip := 0
		for i in vertices.size():
			if vertices[i].x > vertices[tip].x:
				tip = i
		var low := INF
		var high := -INF
		for frame in 60:
			view.follow(view.position, view.rotation.y, true, 1.0 / 60.0)
			var at := Vector3.ZERO
			for j in 4:
				var index := tip * 4 + j
				var bone := bones[index]
				# В проверке вне дерева Skeleton3D не обновляет глобальную позу.
				var pose := rig.get_bone_pose(bone)
				var rest := rig.get_bone_rest(bone)
				bone = rig.get_bone_parent(bone)
				while bone >= 0:
					pose = rig.get_bone_pose(bone) * pose
					rest = rig.get_bone_rest(bone) * rest
					bone = rig.get_bone_parent(bone)
				at += (pose * rest.affine_inverse() * vertices[tip]) * weights[index]
			low = minf(low, at.y)
			high = maxf(high, at.y)
		print("  размах по высоте ", view.get_meta("model"), " ", high - low)
		ok = high - low > vertices[tip].x * 0.5 and ok
	game.free()
	return ok


func _griffin_rules() -> bool:
	var sky := _griffin_sky()
	var dive := _griffin_dive()
	var one := _griffin_one()
	var flyby := _griffin_pass()
	return sky and dive and one and flyby


# Ослабление по постановке игрока: грифон 36/1.2 с не пускал осаду. Удар 22, пауза 2.4 с,
# жизни прежние 480. Порядок целей (летуны, потом машины и стрелки) и остальные числа не тронуты.
func _griffin_soft() -> bool:
	var info: Dictionary = Defs.SOLDIERS["griffin"]
	var dmg := float(info["dmg"])
	var cd := float(info["cd"])
	var hp := float(info["hp"])
	var good := dmg == 22.0 and cd == 2.4 and hp == 480.0
	print("  грифон, ослабление: удар %.1f, пауза %.1f, жизни %.0f (ждали 22, 2.4, 480)" % [dmg, cd, hp])
	return good


## На замахе не зависает: смещается вперёд и всё равно бьёт машину.
func _griffin_pass() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var nest := _of_kind(st, "griffin_nest")
	if nest == null or not Defs.SOLDIERS.has("griffin"):
		print("  грифон, пролёт: нет гнезда")
		return false
	var g := sim._spawn_soldier(nest, "griffin")
	var at := Vector3(0.0, 0.0, 50.0)
	var ram := _plant(sim, "ram", at)
	var gx := at.x - 6.0
	g.pos = Vector3(gx, st.ground(gx, at.z) + float(Defs.SOLDIERS["griffin"]["talon"]), at.z)
	g.yaw = atan2(-(at.x - gx), 0.0)
	g.cd = 0.0
	g.target = ram.id
	var hp0 := ram.hp
	var moved := 0.0
	var saw_atk := false
	var start := g.pos
	var steps := int(round(6.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, ram, at)
		sim.tick(Defs.TICK)
		sim.events.clear()
		if g.attack_t >= 0.0:
			if not saw_atk:
				saw_atk = true
				start = g.pos
			else:
				moved = maxf(moved, _xy(g.pos, start))
	var hurt := hp0 - ram.hp
	print("  грифон, пролёт: таран −%.0f, сдвиг %.1f, замах %s" % [hurt, moved, saw_atk])
	return saw_atk and moved >= 2.0 and hurt > 0.0


## В небе бьёт летуна и не задевает своего солдата в той же точке.
func _griffin_sky() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var nest := _of_kind(st, "griffin_nest")
	if nest == null or not Defs.SOLDIERS.has("griffin"):
		print("  грифон, небо: виверна −0, солдат −0")
		return false
	var g := sim._spawn_soldier(nest, "griffin")
	var at := Vector3(40.0, 0.0, 40.0)
	var wy := _plant(sim, "wyvern", at)
	wy.lift = 7.0
	var gx := at.x - 8.0
	g.pos = Vector3(gx, st.ground(gx, at.z) + 8.0, at.z)
	var yard := _of_kind(st, "barracks_sword")
	var man := GameState.Soldier.new()
	man.id = sim._next_id
	sim._next_id += 1
	man.kind = "swordsman"
	man.home = yard.id if yard != null else -1
	man.max_hp = float(Defs.SOLDIERS["swordsman"]["hp"])
	man.hp = man.max_hp
	man.alive = true
	man.pos = Vector3(at.x, st.ground(at.x, at.z), at.z)
	st.soldiers[man.id] = man
	var wy0 := wy.hp
	var man0 := man.hp
	var steps := int(round(4.0 / Defs.TICK))
	for _i in steps:
		man.attack_t = 0.0
		man.hit_done = true
		man.pos = Vector3(at.x, st.ground(at.x, at.z), at.z)
		_pin_flyer(st, wy, at, 7.0)
		sim.tick(Defs.TICK)
		sim.events.clear()
	var hurt := wy0 - wy.hp
	var own := man0 - man.hp
	print("  грифон, небо: виверна −%.0f, солдат −%.0f" % [hurt, own])
	return hurt > 0.0 and own <= 0.05


## Без летунов снижается ниже меча и бьёт осадную машину.
func _griffin_dive() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var nest := _of_kind(st, "griffin_nest")
	if nest == null:
		print("  грифон, пике: таран −0, высота -1.0")
		return false
	var g := sim._spawn_soldier(nest, "griffin")
	var at := Vector3(0.0, 0.0, 50.0)
	var ram := _plant(sim, "ram", at)
	var hp0 := ram.hp
	var hit_lift := -1.0
	var steps := int(round(12.0 / Defs.TICK))
	for _i in steps:
		_hold_enemy(st, ram, at)
		var before := ram.hp
		sim.tick(Defs.TICK)
		sim.events.clear()
		if hit_lift < 0.0 and ram.hp < before - 0.1:
			hit_lift = g.pos.y - st.ground(g.pos.x, g.pos.z)
	var hurt := hp0 - ram.hp
	print("  грифон, пике: таран −%.0f, высота %.1f" % [hurt, hit_lift])
	return hurt > 0.0 and hit_lift >= 0.0 and hit_lift <= Defs.SWORD_LIFT


func _griffin_most(sim: Sim, seconds: float) -> int:
	var most := 0
	var n := int(round(seconds / Defs.TICK))
	for _i in n:
		sim.tick(Defs.TICK)
		sim.events.clear()
		most = maxi(most, _living_kind(sim.st, "griffin").size())
	return most


## Гнездо готовит одного. Пока жив — второго нет. После гибели новый за ту же цену, не пачкой.
func _griffin_one() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var nest := _of_kind(st, "griffin_nest")
	if nest == null or not Defs.SOLDIERS.has("griffin"):
		print("  грифон, один: живых 0, после гибели 0, двое разом 0, кристаллы −0, железо −0")
		return false
	# Проверка про одного грифона, не про покупку: чашу здесь уже купили.
	nest.built = true
	var cost: Dictionary = Defs.SOLDIERS["griffin"]["cost"]
	var each_c := int(cost["crystal"])
	var each_i := int(cost["iron"])
	var every := float(Defs.STRUCT["griffin_nest"]["every"])
	st.stock = {"wood": 0, "stone": 0, "iron": each_i * 4, "crystal": each_c * 4}
	st.stock["food"] = int(cost["food"]) * 4
	var food0 := int(st.stock["food"])
	var crystal0 := int(st.stock["crystal"])
	var iron0 := int(st.stock["iron"])
	var most := _griffin_most(sim, every * 2.0 + 0.4)
	var living := _living_kind(st, "griffin")
	var n := living.size()
	if n == 1:
		var g: GameState.Soldier = living[0]
		sim._damage_soldier(g, g.hp + 10.0)
	var most2 := _griffin_most(sim, every + 0.6)
	most = maxi(most, most2)
	var after := _living_kind(st, "griffin").size()
	var spent_c := crystal0 - int(st.stock["crystal"])
	var spent_i := iron0 - int(st.stock["iron"])
	if _food_spent(st, food0) != int(cost["food"]) * 2:
		return false
	print("  грифон, один: живых %d, после гибели %d, двое разом %d, кристаллы −%d, железо −%d" % [n, after, most, spent_c, spent_i])
	return n == 1 and after == 1 and most <= 1 and spent_c == each_c * 2 and spent_i == each_i * 2


## В начале чаши нет и грифон не готовится. После кристаллов — стоит и готовит.
## Без кристаллов покупка не проходит. Клеток нет, преградой гнездо не становится.
func _griffin_nest() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var nest := _of_kind(st, "griffin_nest")
	if nest == null or not Defs.SOLDIERS.has("griffin"):
		print("  гнездо: нет")
		return false
	var info: Dictionary = Defs.STRUCT["griffin_nest"]
	var cost: Dictionary = info["cost"]
	var price := int(cost.get("crystal", 0))
	var gcost: Dictionary = Defs.SOLDIERS["griffin"]["cost"]
	var g_c := int(gcost["crystal"])
	var g_i := int(gcost["iron"])
	var every := float(info["every"])
	var crystal_only := cost.size() == 1 and cost.has("crystal") and price >= 5
	# Таймер почти вышел и на грифона хватает: у готовой чаши он появился бы за секунду.
	st.stock = {"wood": 40, "stone": 40, "iron": g_i, "crystal": price - 1}
	st.stock["food"] = int(gcost["food"])
	nest.train = every - 0.05
	_run_sim(sim, 1.0)
	var bare := _living_kind(st, "griffin").size()
	var bare_built: bool = nest.built
	var bare_c := int(st.stock["crystal"])
	var h := sim.add_hero(1)
	h.pos = Vector3(nest.pos.x, st.ground(nest.pos.x, nest.pos.z), nest.pos.z + 3.6)
	var offer: Dictionary = st.nest_offer(nest)
	var use: Dictionary = st.options_for(h).get("use", {})
	var use_cost: Dictionary = use.get("cost", {})
	var hint_ok := not offer.is_empty() and String(use.get("what", "")) == "build" and int(use_cost.get("crystal", -1)) == price and String(use.get("text", "")) == String(offer.get("text", ""))
	sim.command(1, ["use"])
	var poor: bool = nest.built
	var poor_c := int(st.stock["crystal"])
	st.stock["crystal"] = price
	var iron0 := int(st.stock["iron"])
	var wood0 := int(st.stock["wood"])
	sim.command(1, ["use"])
	var built: bool = nest.built
	var spent := price - int(st.stock["crystal"])
	var iron_spent := iron0 - int(st.stock["iron"])
	var wood_spent := wood0 - int(st.stock["wood"])
	var closed := st.nest_offer(nest).is_empty()
	st.stock["crystal"] = g_c
	if int(st.stock["food"]) != int(gcost["food"]):
		return false
	nest.train = every - 0.05
	_run_sim(sim, 1.0)
	var n := _living_kind(st, "griffin").size()
	if int(st.stock["food"]) != 0:
		return false
	var cells := nest.cells.size()
	print("  гнездо: в начале %d грифонов %d, подсказка %d, без кристаллов %d (осталось %d), после %d кристаллы −%d дерево −%d железо −%d, грифон %d, клетки %d" % [1 if bare_built else 0, bare, 1 if hint_ok else 0, 1 if poor else 0, poor_c, 1 if built else 0, spent, wood_spent, iron_spent, n, cells])
	return crystal_only and not bare_built and bare == 0 and bare_c == price - 1 and hint_ok and not poor and poor_c == price - 1 and built and spent == price and wood_spent == 0 and iron_spent == 0 and closed and n == 1 and cells == 0 and not nest.blocks


# ---------- лесник ----------

func _forester_secs(sim: Sim, seconds: float) -> void:
	var left := seconds
	while left > 0.01:
		var step := minf(1.0, left)
		sim.tick(step)
		sim.events.clear()
		left -= step


func _forester_dusk(sim: Sim, st: GameState) -> bool:
	st.phase_left = 0.02
	sim.tick(0.05)
	sim.events.clear()
	sim._queue.clear()
	return st.phase == "night"


## Довести уже начатую ночь до утра. Очередь волны пустая: проверяем рост, а не штурм.
func _forester_morning(sim: Sim, st: GameState) -> bool:
	var guard := 40
	while st.phase == "night" and guard > 0:
		guard -= 1
		sim._queue.clear()
		sim.tick(1.0)
		sim.events.clear()
	return st.phase == "day"


func _forester_sprouts(st: GameState) -> int:
	var n := 0
	for node in st.nodes:
		if node.kind == "sapling":
			n += 1
	return n


func _forester_young(st: GameState) -> GameState.ResNode:
	var base := st.map.nodes.size()
	for node in st.nodes:
		if node.id >= base and node.kind == "sapling":
			return node
	return null


## Без лесника посадок нет. После покупки днём саженец снаружи двора.
## Ночью новых нет и он ещё саженец. К утру после одной ночи на том же месте взрослое дерево, его рубят.
func _forester() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  лесник: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	sim.fill_hut9()
	st.stock = {"wood": 400, "stone": 200, "iron": 40, "crystal": 0}
	var before := st.nodes.size()
	_forester_secs(sim, Defs.PLANT_EVERY)
	var bare := st.nodes.size() == before and _forester_sprouts(st) == 0
	var info: Dictionary = Defs.STRUCT["hut"]
	var price: Dictionary = info["forester"]
	var want_w := int(price["wood"])
	var want_s := int(price["stone"])
	_hut_place(hero, st, hut)
	var hint := _upgrade_text(st, hero)
	var wood0 := int(st.stock["wood"])
	var stone0 := int(st.stock["stone"])
	sim.command(1, ["upgrade"])
	var paid := wood0 - int(st.stock["wood"]) == want_w and stone0 - int(st.stock["stone"]) == want_s and hut.tier == 4
	var named := hint.find("Лесник") >= 0
	var guard := 0
	while _forester_young(st) == null and guard < 4:
		guard += 1
		_forester_secs(sim, Defs.PLANT_EVERY)
	var sap := _forester_young(st)
	var place := false
	var walks := false
	var no_wood := false
	var mirrored := false
	if sap != null:
		var cell := WorldMap.cell_of(sap.pos.x, sap.pos.z)
		var mouth := absf(sap.pos.x) < Defs.PLANT_GATE and absf(sap.pos.z) > Defs.WALL - 2.0
		place = not st.inside_walls(sap.pos) and not mouth and st.block[cell] == 0 and st.map.cells[cell] == WorldMap.OPEN and WorldMap.road_mask(sap.pos.x, sap.pos.z) <= 0.05
		walks = st.hero_fits(sap.pos.x, sap.pos.z) and not st.node_blocks(cell) and sim._enemy_can_enter(cell, false)
		var away := Vector3(sap.pos.x, 0.0, sap.pos.z)
		if away.length() < 0.01:
			away = Vector3.RIGHT
		away = away.normalized()
		var stand := sap.pos + away * 1.5
		hero.pos = Vector3(stand.x, st.ground(stand.x, stand.z), stand.z)
		var face := sap.pos - hero.pos
		var got: Dictionary = st.gather_target(hero, face)
		no_wood = true
		if not got.is_empty() and String(got.get("what", "")) == "node":
			var gn: GameState.ResNode = got["node"]
			no_wood = gn.id != sap.id
		no_wood = no_wood and sap.left > 0 and absf(sap.scale - Defs.SAPLING_SCALE) < 0.001
		var mirror := GameState.new(WorldMap.new(7))
		mirror.unpack_full(st.pack_full())
		if sap.id < mirror.nodes.size():
			var copy: GameState.ResNode = mirror.nodes[sap.id]
			var mc := WorldMap.cell_of(copy.pos.x, copy.pos.z)
			mirrored = copy.kind == "sapling" and absf(copy.pos.x - sap.pos.x) < 0.01 and absf(copy.pos.z - sap.pos.z) < 0.01 and not mirror.node_blocks(mc)
	var sprouts := _forester_sprouts(st)
	var night := false
	var grown := false
	var chopped := false
	var gain := 5
	var hits := 5
	if sap != null and _forester_dusk(sim, st):
		var night_left := Defs.PLANT_EVERY + 1.0
		while night_left > 0.01 and st.phase == "night":
			sim._queue.clear()
			var step := minf(1.0, night_left)
			sim.tick(step)
			sim.events.clear()
			night_left -= step
		night = st.phase == "night" and _forester_sprouts(st) == sprouts and sap.kind == "sapling"
		if _forester_morning(sim, st):
			var cell2 := WorldMap.cell_of(sap.pos.x, sap.pos.z)
			grown = st.day == 2 and sap.kind == "tree" and sap.left == hits and absf(sap.scale - Defs.PLANTED_SCALE) < 0.001 and st.node_blocks(cell2) and not st.hero_fits(sap.pos.x, sap.pos.z)
			var tree_mirror := GameState.new(WorldMap.new(7))
			tree_mirror.unpack_full(st.pack_full())
			if sap.id < tree_mirror.nodes.size():
				var adult: GameState.ResNode = tree_mirror.nodes[sap.id]
				grown = grown and adult.kind == "tree" and adult.left == hits
			var away2 := Vector3(sap.pos.x, 0.0, sap.pos.z).normalized()
			var stand2 := sap.pos + away2 * 1.5
			hero.pos = Vector3(stand2.x, st.ground(stand2.x, stand2.z), stand2.z)
			hero.alive = true
			hero.mount = -1
			hero.carry = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
			hero.attack_cd = 0.0
			hero.swing = -1.0
			var left0 := sap.left
			sim.command(1, ["atk", sap.pos - hero.pos])
			sim.tick(0.2)
			chopped = int(hero.carry["wood"]) == gain and sap.left == left0 - 1
	var where := "нет"
	var kind := "нет"
	if sap != null:
		where = "%.0f,%.0f" % [sap.pos.x, sap.pos.z]
		kind = sap.kind
	print("  лесник: без %d, подсказка %d, цена %d/%d ярус %d, саженец %s место %d ход %d не рубится %d сеть %d, ночь %d, дерево %d удар %d (день %d %s, ждали %d)" % [1 if bare else 0, 1 if named else 0, want_w, want_s, hut.tier, where, 1 if place else 0, 1 if walks else 0, 1 if no_wood else 0, 1 if mirrored else 0, 1 if night else 0, 1 if grown else 0, 1 if chopped else 0, st.day, kind, gain])
	return bare and paid and named and sap != null and place and walks and no_wood and mirrored and night and grown and chopped


func _mix_w(day: int, kind: String) -> int:
	var plan: Dictionary = Defs.NIGHT_PLAN[day - 1]
	var mix: Dictionary = plan["mix"]
	return int(mix.get(kind, 0))


func _pin_man(u: GameState.Soldier, at: Vector3) -> void:
	u.pos = at
	u.cd = 50.0
	u.attack_t = -1.0
	u.target = -1
	u.moving = false


## Круг из четырёх фракций. Ночь 4 — некрополис без ледяного дракона, ночь 5 — все.
func _necro_nights() -> bool:
	var cycle: Array[String] = ["horde", "beasts", "humans", "necropolis", "all"]
	var cycle_ok := true
	for i in Defs.NIGHT_PLAN.size():
		var plan: Dictionary = Defs.NIGHT_PLAN[i]
		if String(plan["faction"]) != cycle[i % 5]:
			cycle_ok = false
	var n4: Dictionary = Defs.NIGHT_PLAN[3]
	var mix4: Dictionary = n4["mix"]
	var early_kinds := {"skeleton": true, "skel_archer": true, "zombie": true}
	var early := mix4.size() == 3
	for kind in mix4:
		if not early_kinds.has(String(kind)):
			early = false
	var n5: Dictionary = Defs.NIGHT_PLAN[4]
	var mix5: Dictionary = n5["mix"]
	var seen := {}
	for kind in mix5:
		seen[String(Defs.ENEMIES[String(kind)]["faction"])] = true
	var all4 := seen.has("horde") and seen.has("beasts") and seen.has("humans") and seen.has("necropolis")
	var no_ice := _mix_w(4, "ice_dragon") == 0 and _mix_w(5, "ice_dragon") == 0
	var mix15: Dictionary = Defs.NIGHT_PLAN[14]["mix"]
	var mix20: Dictionary = Defs.NIGHT_PLAN[19]["mix"]
	var ice := _mix_w(14, "ice_dragon") == 1 and float(mix15["ice_dragon"]) == 0.35
	ice = ice and _mix_w(19, "ice_dragon") == 1 and float(mix20["ice_dragon"]) == 0.35
	var cyc := _mix_w(11, "cyclops") == 1 and _mix_w(16, "cyclops") == 1 and _mix_w(19, "cyclops") == 0
	var drag := _mix_w(12, "dragon") == 1 and _mix_w(17, "dragon") == 1 and _mix_w(14, "dragon") == 0
	var zep := _mix_w(13, "zeppelin") == 1 and _mix_w(18, "zeppelin") == 1 and _mix_w(12, "zeppelin") == 0
	var mid_ok := _mix_w(9, "vampire") > 0 and _mix_w(9, "ghoul") > 0 and _mix_w(9, "lich") == 0
	# Некромант с ночи 4 гарантирован ключом sure, а не весом: из mix он убран (см. _necro_raisers).
	var sure14: Dictionary = Defs.NIGHT_PLAN[14].get("sure", {})
	var late_ok := _mix_w(14, "lich") > 0 and _mix_w(14, "necromancer") == 0 and int(sure14.get("necromancer", 0)) > 0
	var faction4 := String(n4["faction"]) == "necropolis"
	var faction5 := String(n5["faction"]) == "all"
	print("  ночи: круг %s, ночь 4 %s, ночь 5 %s, без дракона %s, веса %s" % [cycle_ok, faction4 and early, faction5 and all4, no_ice, ice and cyc and drag and zep and mid_ok and late_ok])
	return cycle_ok and faction4 and early and faction5 and all4 and no_ice and ice and cyc and drag and zep and mid_ok and late_ok


## Новый запас скелета, лучника и зомби. Удар, от которого падал старый, их не убивает;
## удар ровно в новый запас — убивает. Поднятый идёт тем же spawn_enemy.
func _necro_hp() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var one := sim.players == 1
	var skel := _plant(sim, "skeleton", Vector3(40, 0, 40))
	var arch := _plant(sim, "skel_archer", Vector3(44, 0, 40))
	var zomb := _plant(sim, "zombie", Vector3(48, 0, 40))
	var full := skel.max_hp == 45.0 and skel.hp == 45.0
	full = full and arch.max_hp == 36.0 and arch.hp == 36.0
	full = full and zomb.max_hp == 320.0 and zomb.hp == 320.0
	sim._damage_enemy(skel, 30.0, "sword")
	sim._damage_enemy(arch, 20.0, "sword")
	sim._damage_enemy(zomb, 250.0, "sword")
	var held := skel.alive and skel.hp == 15.0
	held = held and arch.alive and arch.hp == 16.0
	held = held and zomb.alive and zomb.hp == 70.0
	var skel2 := _plant(sim, "skeleton", Vector3(40, 0, 46))
	var arch2 := _plant(sim, "skel_archer", Vector3(44, 0, 46))
	var zomb2 := _plant(sim, "zombie", Vector3(48, 0, 46))
	sim._damage_enemy(skel2, 45.0, "sword")
	sim._damage_enemy(arch2, 36.0, "sword")
	sim._damage_enemy(zomb2, 320.0, "sword")
	var dead := not skel2.alive and not arch2.alive and not zomb2.alive
	print("  запас некрополя: полный %s, после старого удара %s (%.0f %.0f %.0f), точный %s, игроков %d" % [full, held, skel.hp, arch.hp, zomb.hp, dead, sim.players])
	return one and full and held and dead


## Труп лежит 30 секунд, в том числе скелет и ледяной дракон, которые не встают.
func _corpse_lie() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.phase_left = 100000.0
	var gob := _plant(sim, "goblin", Vector3(40, 0, 40))
	var skel := _plant(sim, "skeleton", Vector3(44, 0, 40))
	var ice := _plant(sim, "ice_dragon", Vector3(48, 0, 40))
	sim._damage_enemy(gob, gob.hp + 1.0, "sword")
	sim._damage_enemy(skel, skel.hp + 1.0, "sword")
	sim._damage_enemy(ice, ice.hp + 1.0, "sword")
	sim.tick(Defs.TICK)
	var fresh := st.enemies.has(gob.id) and st.enemies.has(skel.id) and st.enemies.has(ice.id)
	st.time = gob.died + Defs.CORPSE_TIME - 0.05
	sim.tick(Defs.TICK)
	var held := st.enemies.has(gob.id) and not gob.alive and st.enemies.has(skel.id) and st.enemies.has(ice.id)
	st.time = gob.died + Defs.CORPSE_TIME + 0.05
	sim.tick(Defs.TICK)
	var gone := not st.enemies.has(gob.id) and not st.enemies.has(skel.id) and not st.enemies.has(ice.id)
	print("  трупы: свежие %s, на 30 с %s, дальше %s" % [fresh, held, gone])
	return fresh and held and gone


## Свежий труп встаёт и вылезает событием rise. Старый, скелет и ледяной дракон — нет.
## Поднятый, убитый снова, не роняет кристаллы и не встаёт второй раз.
func _necro_raise() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null:
		print("  подъём: нет казармы")
		return false
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	var necro := _plant(sim, "necromancer", Vector3(36, 0, 36))
	necro.cd = 0.0
	sim.events.clear()
	sim._raise_near(necro, Defs.ENEMIES["necromancer"]["raise"])
	var silent := _expect_combat_cues(sim, "некромант без трупов", [])
	var man := sim._spawn_soldier(yard, "swordsman")
	man.pos = necro.pos + Vector3(2.0, 0.0, 0.0)
	man.pos.y = st.ground(man.pos.x, man.pos.z)
	sim._damage_soldier(man, man.hp + 5.0)
	var risen: GameState.Enemy = null
	var event_ok := false
	for _i in 8:
		sim.events.clear()
		sim.tick(Defs.TICK)
		for ev in sim.events:
			var row_rise: Array = ev
			if String(row_rise[0]) != "rise":
				continue
			risen = st.enemies.get(int(row_rise[1]))
			if risen != null and String(row_rise[3]) == risen.kind and int(row_rise[1]) == risen.id:
				event_ok = true
		if event_ok:
			break
	var kinds := {"skeleton": "skel_rise", "skel_archer": "skarch_rise", "zombie": "zom_rise"}
	var fresh := risen != null and kinds.has(risen.kind) and risen.risen and not st.soldiers.has(man.id)
	var sound := false
	if fresh:
		sound = _expect_combat_cues(sim, "колдовство некроманта и подъём", ["necro_cast", String(kinds[risen.kind])])
	var bag := false
	var second := false
	var body := false
	if fresh:
		sim.events.clear()
		sim._damage_enemy(risen, risen.hp + 5.0, "sword")
		for ev in sim.events:
			var row_bag: Array = ev
			if String(row_bag[0]) == "bag":
				bag = true
		var ids := {}
		for foe: GameState.Enemy in st.enemies.values():
			ids[foe.id] = true
		sim._rite[necro.id] = 0.0
		for _i in int(2.0 / Defs.TICK):
			sim.tick(Defs.TICK)
			sim.events.clear()
		for foe: GameState.Enemy in st.enemies.values():
			if not ids.has(foe.id) and foe.risen:
				second = true
		body = st.enemies.has(risen.id) and not risen.alive
	var skel := _plant(sim, "skeleton", necro.pos + Vector3(-2.0, 0.0, 1.0))
	var n_before := st.enemies.size()
	sim._damage_enemy(skel, skel.hp + 5.0, "sword")
	sim._rite[necro.id] = 0.0
	for _i in 6:
		sim.tick(Defs.TICK)
		sim.events.clear()
	var skel_ok := st.enemies.has(skel.id) and not skel.alive and st.enemies.size() == n_before
	var ice := _plant(sim, "ice_dragon", necro.pos + Vector3(0.0, 0.0, 3.0))
	n_before = st.enemies.size()
	sim._damage_enemy(ice, ice.hp + 5.0, "sword")
	sim._rite[necro.id] = 0.0
	for _i in 6:
		sim.tick(Defs.TICK)
		sim.events.clear()
	var ice_ok := st.enemies.has(ice.id) and not ice.alive and st.enemies.size() == n_before
	var old := sim._spawn_soldier(yard, "swordsman")
	old.pos = necro.pos + Vector3(1.5, 0.0, -1.5)
	old.pos.y = st.ground(old.pos.x, old.pos.z)
	sim._damage_soldier(old, old.hp + 5.0)
	old.died = st.time - Defs.CORPSE_TIME - 1.0
	n_before = st.enemies.size()
	sim._rite[necro.id] = 0.0
	sim.tick(Defs.TICK)
	var old_ok := st.enemies.size() == n_before
	var ogre := _plant(sim, "ogre", Vector3(20, 0, 50))
	ogre.risen = true
	sim.events.clear()
	sim._damage_enemy(ogre, ogre.hp + 5.0, "sword")
	var ogre_bag := false
	for ev in sim.events:
		var row_ogre: Array = ev
		if String(row_ogre[0]) == "bag":
			ogre_bag = true
	print("  подъём: свежий %s событие %s, второй %s мешок %s тело %s, скелет %s, дракон %s, старый %s, кристаллы %s" % [fresh, event_ok, second, bag, body, skel_ok, ice_ok, old_ok, ogre_bag])
	return fresh and event_ok and silent and sound and not second and not bag and body and skel_ok and ice_ok and old_ok and not ogre_bag


## Вампир пьёт солдата и лечится. Стены целы. Мышью оказывается за стеной.
func _vampire_bite() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null:
		print("  вампир: нет казармы")
		return false
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	var man := sim._spawn_soldier(yard, "swordsman")
	var spot := Vector3(6.0, 0.0, 8.0)
	spot.y = st.ground(spot.x, spot.z)
	var shell0 := _break_hp(st)
	var vamp := _plant(sim, "vampire", Vector3(spot.x + 8.0, 0.0, Defs.WALL + 14.0))
	vamp.cd = 0.0
	vamp.hp = vamp.max_hp * 0.45
	var hp0 := vamp.hp
	var man0 := man.hp
	var flew := false
	var drank := false
	var healed := false
	for _i in int(14.0 / Defs.TICK):
		_pin_man(man, spot)
		sim.tick(Defs.TICK)
		sim.events.clear()
		if st.inside_walls(vamp.pos) and vamp.air and vamp.lift > Defs.SWORD_LIFT:
			flew = true
		if man.hp < man0 - 0.5:
			drank = true
		if vamp.hp > hp0 + 0.5:
			healed = true
		if flew and drank and healed:
			break
	var shell := absf(_break_hp(st) - shell0) < 0.05
	print("  вампир: мышь %s, выпил %s, залечил %s, стены %s, высота %.1f" % [flew, drank, healed, shell, vamp.lift])
	return flew and drank and healed and shell


## Хост и клиент прибавляют подъём к высоте земли ровно один раз, в том числе над стеной.
func _vampire_altitude() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	var bat := sim.spawn_enemy("vampire", Vector3(9.0, 0.0, Defs.WALL + 12.0))
	var peer := GameState.new(WorldMap.new(7))
	peer.unpack_full(st.pack_full())
	var flown := false
	var crossed := false
	var landed := false
	var err := 0.0
	var offset := 0.0
	for _step in 240:
		sim.tick(Defs.TICK)
		sim.events.clear()
		for packet: Array in st.pack_dynamic():
			peer.unpack_dynamic(packet, -1)
		var other: GameState.Enemy = peer.enemies.get(bat.id)
		if other == null or other.air != bat.air:
			return false
		var ground := st.ground(bat.pos.x, bat.pos.z)
		offset = maxf(offset, absf(bat.pos.y - ground))
		err = maxf(err, absf(bat.pos.y + bat.lift - other.pos.y - other.lift))
		if bat.air and bat.lift > Defs.SWORD_LIFT:
			flown = true
			crossed = crossed or st.inside_walls(bat.pos)
		if flown and not bat.air and bat.lift == 0.0:
			landed = true
			break
	print("  вампир над стеной %s, посадка %s, смещение от земли %.4f м, разница высот %.4f м" % [crossed, landed, offset, err])
	# В снимке высота усечена до дециметра, координаты на рельефе также округлены.
	return crossed and landed and offset < 0.001 and err <= 0.101


## Облако бьёт солдата во дворе и не трогает стены.
func _lich_cloud() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null:
		print("  лич: нет казармы")
		return false
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	var man := sim._spawn_soldier(yard, "swordsman")
	var spot := Vector3(6.0, 0.0, 8.0)
	spot.y = st.ground(spot.x, spot.z)
	var lich := _plant(sim, "lich", Vector3(spot.x, 0.0, Defs.WALL + 9.0))
	lich.cd = 0.0
	var man0 := man.hp
	var shell0 := _break_hp(st)
	for _i in int(10.0 / Defs.TICK):
		_pin_man(man, spot)
		sim.tick(Defs.TICK)
		sim.events.clear()
		if man.hp < man0 - 0.5:
			break
	var shell := absf(_break_hp(st) - shell0) < 0.05
	print("  лич: человеку −%.0f, стены %s" % [man0 - man.hp, shell])
	return man.hp < man0 - 0.5 and shell


## Клиент не должен развернуть облако, пока оно летит над стеной.
func _cloud_view() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var client := GameState.new(WorldMap.new(7))
	var lich := _plant(sim, "lich", Vector3(0, 0, Defs.WALL + 9.0))
	sim._loose_cloud(lich, Defs.ENEMIES["lich"])
	var cloud: GameState.Shot = st.shots.values()[0]
	var arrow := sim._shot("arrow", lich.pos)
	var ok := true
	for dt: float in [0.1, cloud.dur, 0.6]:
		sim._tick_cloud(cloud, dt)
		var snap: Array = bytes_to_var(var_to_bytes(st.pack_dynamic()[0]))
		client.unpack_dynamic(snap, -1)
		var seen: GameState.Shot = client.shots[cloud.id]
		ok = ok and is_equal_approx(seen.arc, cloud.arc) and is_equal_approx(seen.radius, cloud.radius)
		ok = ok and is_equal_approx(seen.dur, cloud.dur) and is_equal_approx(seen.t, cloud.t)
		for row: Array in snap[8]:
			if row[0] == arrow.id:
				ok = ok and row.size() == 4
		print("  лич у клиента, дуга %.2f, радиус %.1f, время %.1f из %.1f" % [seen.arc, seen.radius, seen.t, seen.dur])
	sim._tick_cloud(cloud, cloud.dur)
	client.unpack_dynamic(st.pack_dynamic()[0], -1)
	return ok and not client.shots.has(cloud.id) and client.shots.has(arrow.id)


## Холод ранит и замедляет, дерево не горит. Меч на высоте полёта не достаёт.
func _ice_breath() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var yard := _army_arm(st)
	if yard == null:
		print("  ледяной дракон: нет казармы")
		return false
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	var man := sim._spawn_soldier(yard, "swordsman")
	var h := sim.add_hero(1)
	h.pos = st.muster_point(yard)
	h.hp = 4000.0
	man.hp = 4000.0
	man.max_hp = 4000.0
	var dragon := _plant(sim, "ice_dragon", yard.pos + Vector3(8.0, 0.0, 1.0))
	var hero0 := h.hp
	var man0 := man.hp
	var people := 0.0
	var spot := h.pos
	var guard := int(round(25.0 / Defs.TICK))
	while guard > 0 and not (people > 0.0 and man.slow > 0.0):
		guard -= 1
		man.pos = spot
		man.cd = 50.0
		man.attack_t = -1.0
		man.target = -1
		if dragon.lift <= Defs.SWORD_LIFT:
			break
		_step_sim(sim)
		var loss := maxf(hero0 - h.hp, man0 - man.hp)
		if loss > people:
			people = loss
	var burning := false
	for s: GameState.Struct in st.structs:
		if s.burn > 0.0:
			burning = true
	var spec_speed := float(Defs.SOLDIERS["swordsman"]["speed"])
	var origin := man.pos
	var best_walk := 0.0
	var ways: Array[Vector3] = [Vector3(4, 0, 0), Vector3(-4, 0, 0), Vector3(0, 0, 4), Vector3(0, 0, -4)]
	for way in ways:
		man.pos = origin
		var dest := origin + way
		for _k in 20:
			sim._step_soldier(man, dest, spec_speed, Defs.TICK, origin, false)
		best_walk = maxf(best_walk, _xy(origin, man.pos))
	var full := spec_speed * 20.0 * Defs.TICK
	var slow_step := man.slow > 0.0 and best_walk < full * 0.72 and best_walk > full * 0.2
	var clamp_ok := false
	var warp_ok := false
	if h.slow > 0.0:
		h.mark = h.pos
		var hop := h.pos
		h.pos = Vector3(hop.x + 0.55, hop.y, hop.z)
		sim.tick(Defs.TICK)
		var hopped := _xy(hop, h.pos)
		var allow := Defs.HERO_SPEED * h.slow_mul * Defs.TICK
		clamp_ok = hopped < allow * 1.6 and hopped > allow * 0.4
		h.mark = h.pos
		var far := Vector3(h.pos.x + 5.0, 0.0, h.pos.z)
		far.y = st.ground(far.x, far.z)
		h.pos = far
		sim.tick(Defs.TICK)
		warp_ok = _xy(h.pos, far) < 0.25
	h.slow = 0.0
	h.attack_cd = 0.0
	h.swing = -1.0
	var min_lift := dragon.lift
	var probe := 0.0
	var swung := false
	if min_lift > Defs.SWORD_LIFT:
		var before := dragon.hp
		for _i in int(round(1.4 / Defs.TICK)):
			var stand := Vector3(dragon.pos.x + 2.2, 0.0, dragon.pos.z)
			stand.y = st.ground(stand.x, stand.z)
			var face := Vector3(dragon.pos.x - stand.x, 0.0, dragon.pos.z - stand.z)
			sim.command(1, ["move", stand, atan2(-face.x, -face.z), false, stand])
			sim.command(1, ["atk", face])
			_step_sim(sim)
			if dragon.lift < min_lift:
				min_lift = dragon.lift
		probe = before - dragon.hp
		swung = true
	print("  ледяной дракон: людям −%.0f горение %s шаг %.2f/%.2f холод %s, меч −%.0f высота %.1f, короткий шаг %s перенос %s" % [people, burning, best_walk, full, man.slow, probe, min_lift, clamp_ok, warp_ok])
	return people > 0.0 and not burning and yard.burn == 0.0 and slow_step and swung and probe <= 0.05 and min_lift > Defs.SWORD_LIFT and clamp_ok and warp_ok


## На месте грядок и вокруг них не должно быть стволов, воды, дорог или других строек.
func _farm_land() -> bool:
	if Defs.FARM_CENTERS.size() != 2 or Defs.FARM_HALF != Vector2(4, 3):
		return false
	for seed_i in [1, 5, 7, 11, 24]:
		var map := WorldMap.new(seed_i)
		var st := GameState.new(map)
		for p: Vector2 in Defs.FARM_CENTERS:
			var pad := Rect2(p - Defs.FARM_HALF, Defs.FARM_HALF * 2.0)
			var area := pad.grow(Defs.CELL)
			for node in st.nodes:
				if area.grow(st.node_radius(node)).has_point(Vector2(node.pos.x, node.pos.z)):
					print("  поле %s, зерно %d, занято %s" % [p, seed_i, node.pos])
					return false
			var cells := map._cells_rect(area.position.x, area.end.x, area.position.y, area.end.y)
			if cells.size() != 30:
				return false
			for c in cells:
				var pos := WorldMap.cell_center(c)
				if st.block[c] != 0 or map.cells[c] != WorldMap.OPEN or not st.hero_can_enter(c):
					return false
				if WorldMap.road_mask(pos.x, pos.z) > 0.0 or absf(pos.z) <= Defs.RING + Defs.RING_MOAT_DEPTH * Defs.CELL:
					return false
				if pad.has_point(Vector2(pos.x, pos.z)) and absf(map.height(pos.x, pos.z) - map.height(p.x, p.y)) > 0.05:
					print("  поле %s, зерно %d, склон у %s" % [p, seed_i, pos])
					return false
	print("  две площадки 8 × 6 м, свободный обход 2 м, пять карт")
	return true


## В опытах набора оба поля целы весь срок. Вычитаем урожай из изменения склада.
func _food_spent(st: GameState, start: int) -> int:
	var harvests := floori(st.time / Defs.FOOD_EVERY)
	return start + harvests * st.food_yield() - int(st.stock["food"])


## Поля не участвуют ни в сетке пути, ни в выборе цели огненным лучником.
func _farm_pass() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var count := 0
	for s in st.structs:
		if s.kind == "farm":
			count += 1
			if not s.alive() or s.blocks or s.hp != s.max_hp or sim._wood_target(s):
				return false
	if count != 2:
		return false
	for s in st.structs:
		if s.kind in ["rwall", "rgate"]:
			s.built = true
			s.blocks = true
	st._fill_moat()
	var before := _path_at_spawns(sim)
	var grid := sim._open_grid()
	for p: Vector2 in Defs.FARM_CENTERS:
		var s := _struct_near(st, "farm", Vector3(p.x, 0, p.y))
		if s == null or Vector2(s.pos.x, s.pos.z) != p:
			return false
		var area := Rect2(p - Defs.FARM_HALF, Defs.FARM_HALF * 2.0).grow(Defs.CELL)
		for c in st.map._cells_rect(area.position.x, area.end.x, area.position.y, area.end.y):
			if st.block[c] != 0 or st.moat_at(c) or not st.hero_can_enter(c) or grid[c] != 1:
				return false
			if not sim._enemy_can_enter(c, false) or sim._plant_free(c, []):
				return false
		s.hp = 0.0
	print("  поля с кольцом: %d, пути от входов %s" % [count, before])
	return before == _path_at_spawns(sim) and grid == sim._open_grid()


func _berry_sites() -> bool:
	for seed_value in [1, 7, 42, 1729]:
		var st := GameState.new(WorldMap.new(seed_value))
		var other := GameState.new(WorldMap.new(seed_value))
		var sim := Sim.new(st, seed_value)
		var other_sim := Sim.new(other, seed_value)
		var previous := PackedVector3Array()
		for day in Defs.NIGHTS:
			var raw: Variant = st.get("berries")
			if not raw is PackedVector3Array or raw.size() != 8 or raw != other.get("berries"):
				print("  опушки, зерно ", seed_value, ", день ", day + 1, ", места ", raw)
				return false
			var spots: PackedVector3Array = raw
			for i in spots.size():
				var p := spots[i]
				if not st.hero_fits(p.x, p.z) or previous.has(p) or spots.find(p) != i:
					print("  куст недоступен или повторился ", seed_value, " день ", day + 1, " ", p)
					return false
			previous = spots
			if day + 1 < Defs.NIGHTS:
				for run: Sim in [sim, other_sim]:
					run.st.phase = "night"
					run.st.night_time = Defs.NIGHT_MAX
					run._tick_phase(Defs.TICK)
		print("  ягоды на опушках, зерно ", seed_value, ", дней ", st.day)
	return true


func _berry_pick() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var partner := sim.add_hero(42)
	var bushes: Variant = st.get("berries")
	if not bushes is PackedVector3Array or bushes.is_empty():
		print("  нет ягод в первый день")
		return false
	var copy := GameState.new(WorldMap.new(7))
	copy.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	var start := int(st.stock.food)
	var spot: Vector3 = bushes[0]
	var dir := Vector3.FORWARD
	h.pos = spot - dir * 1.1
	h.mark = h.pos
	var target := st.gather_target(h, dir)
	if target.get("what") != "berry" or target.get("res") != "food" or target.get("gain") != 6:
		return false
	if st.gather_target(h, -dir).get("what") == "berry":
		return false
	h.carry.wood = st.carry_cap()
	sim.command(h.id, ["atk", dir])
	sim._tick_heroes(Defs.SWING_DELAY + 0.02)
	if st.get("berries") != bushes or h.carry.food != 0:
		return false
	h.carry.wood = 0
	h.attack_cd = 0.0
	partner.pos = h.pos
	partner.mark = h.pos
	sim.events.clear()
	for who: GameState.Hero in [h, partner]:
		sim.command(who.id, ["atk", dir])
	sim._tick_heroes(Defs.SWING_DELAY + 0.02)
	var after: PackedVector3Array = st.get("berries")
	if after.has(spot) or after.size() != bushes.size() - 1 or h.carry.food + partner.carry.food != 6 or st.stock.food != start:
		return false
	for ev: Array in sim.events:
		copy.apply(bytes_to_var(var_to_bytes(ev)))
	for packet in st.pack_dynamic():
		copy.unpack_dynamic(bytes_to_var(var_to_bytes(packet)), partner.id)
	if copy.get("berries") != after or copy.heroes[1].carry.food + copy.heroes[42].carry.food != 6:
		return false
	copy.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	if copy.get("berries") != after:
		return false
	for who: GameState.Hero in [h, partner]:
		who.pos = Defs.HERO_SPAWN
		who.mark = who.pos
	sim._tick_heroes(Defs.TICK)
	if h.carry.food + partner.carry.food != 0 or st.stock.food != start + 6:
		return false
	sim.events.clear()
	st.phase = "night"
	st.night_time = Defs.NIGHT_MAX
	sim._tick_phase(Defs.TICK)
	for ev: Array in sim.events:
		copy.apply(bytes_to_var(var_to_bytes(ev)))
	print("  ягоды, один сбор на двоих, склад +", int(st.stock.food) - start, ", рассвет ", st.day)
	return st.day == 2 and copy.get("berries") == st.get("berries") and st.get("berries") != after


## С пустого склада огород должен дать нового командира и без помощи героя.
func _farm_food() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var start := int(st.stock.get("food", 0))
	var fields := st.farms
	if start <= 0 or fields.size() != 2:
		return false
	var both := st.food_yield()
	_army_ticks(sim, Defs.FOOD_EVERY - 1.0)
	if int(st.stock["food"]) != start:
		return false
	_army_ticks(sim, 1.0)
	if int(st.stock["food"]) != start + both:
		return false
	fields[0].hp = 0.0
	var one := st.food_yield()
	_army_span(sim, 2.0 * Defs.FOOD_EVERY)
	if int(st.stock["food"]) != start + both + one * 2:
		return false
	fields[1].hp = 0.0
	var garden := st.food_yield()
	if both != 3 or one != 2 or garden != 1 or both - one != one - garden:
		return false
	var yard := _army_arm(st)
	for key in st.stock:
		st.stock[key] = 0
	var cost := int(Defs.SOLDIERS["commander"]["cost"].get("food", 0))
	var lack := String(st.train_ring(yard)["short"])
	if cost <= 0 or not lack.contains("еда") or not st.barracks_line(yard).contains(lack):
		return false
	_army_ticks(sim, 5.0)
	if yard.train != 0.0:
		return false
	_army_ticks(sim, Defs.DAY_LEN - 5.0)
	var spent := 0
	for u: GameState.Soldier in st.soldiers.values():
		spent += int(Defs.SOLDIERS[u.kind]["cost"]["food"])
	print("  еда: старт %d, за 10 с %d/%d/%d, без полей за день бойцов %d, расход %d, остаток %d" % [start, both, one, garden, st.soldiers.size(), spent, st.stock["food"]])
	return _army_leader(st) != null and int(st.stock["food"]) + spent == floori(Defs.DAY_LEN / Defs.FOOD_EVERY) * garden


## Две казармы набирают гарнизон днём и заменяют павшего лучника ночью.
## Считаем приход по складу и цене бойцов независимо от расчёта урожая.
func _farm_day_night() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	if _army_arm(st) == null or _bow_arm(st) == null:
		return false
	var start := int(st.stock["food"])
	_army_ticks(sim, Defs.DAY_LEN)
	var archers := _bow_archers(st)
	if _army_leader(st) == null or _living_kind(st, "swordsman").size() != 5 or archers.size() != 6:
		return false
	var spent := 0
	for u: GameState.Soldier in st.soldiers.values():
		spent += int(Defs.SOLDIERS[u.kind]["cost"]["food"])
	var dusk := int(st.stock["food"])
	st.phase = "night"
	_queue_lane(sim, "goblin", 0, 1)
	var fallen: GameState.Soldier = archers[0]
	sim._damage_soldier(fallen, fallen.hp + 1.0)
	_army_ticks(sim, 120.0)
	var replacement := int(Defs.SOLDIERS["archer"]["cost"]["food"])
	var left := int(st.stock["food"])
	var day_food := dusk + spent - start
	var night_food := left + replacement - dusk
	print("  еда за сутки: день %d, ночь %d, набор %d, замена %d, остаток %d" % [day_food, night_food, spent, replacement, left])
	return st.phase == "night" and not fallen.alive and _bow_archers(st).size() == 6 and day_food == 39 and night_food == 36


func _field_meal() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var other := sim.add_hero(2)
	var yard := _army_arm(st)
	var bow := _bow_arm(st)
	_stand_hero(st, h, yard)
	_stand_hero(st, other, bow)
	st.stock["food"] = 80
	var man := sim._spawn_soldier(yard, "swordsman")
	man.hp = 30.0
	var crew := sim._spawn_soldier(bow, "archer")
	sim._bind_crew(_crew_gate(st, "ballista"), crew)
	var worker := sim._spawn_soldier(_of_kind(st, "hut"), "worker")
	var fallen := sim._spawn_soldier(yard, "swordsman")
	sim._damage_soldier(fallen, fallen.hp)
	var griffin := sim._spawn_soldier(_of_kind(st, "griffin_nest"), "griffin")
	st.apply(["castle_paths", "", "veterans"])
	sim._earn_xp(griffin, Defs.VETERAN_XP)
	griffin.hp = griffin.max_hp
	var hero_hp := h.hp
	var worker_hp := worker.hp
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	sim.events.clear()
	var hearty := st.meal_offer(h, yard.id, "hearty")
	var soup := st.meal_offer(other, bow.id, "soup")
	if not hearty.ok or hearty.cmd != ["meal", yard.id, "hearty", st.day] or hearty.title != "Сытный обед":
		return false
	if not soup.ok or soup.cmd != ["meal", bow.id, "soup", st.day] or soup.title != "Горячая похлёбка":
		return false
	for offer: Dictionary in [hearty, soup]:
		if offer.cost != {"food": 40} or offer.reason != "" or offer.text == "":
			return false
	# Оба игрока видели свободный заказ. Второй клик в том же тике и повтор первого не списывают еду.
	sim.command(h.id, hearty.cmd)
	sim.command(other.id, soup.cmd)
	sim.command(h.id, hearty.cmd)
	sim.command(h.id, ["horn"])
	for ev in sim.events:
		client.apply(ev)
	var joined := GameState.new(st.map)
	joined.unpack_full(st.pack_full())
	for side: GameState in [st, client, joined]:
		if side.stock["food"] != 40 or side.meal != "hearty" or side.soldiers[man.id].hp != 30.0 or side.soldiers[man.id].max_hp != 90.0:
			return false
		if side.meal_offer(side.heroes[other.id], bow.id, "soup").ok:
			return false
	sim.events.clear()
	sim._tick_phase(6.0)
	# У подключившегося днём игрока снимок опередил надёжное событие заката.
	for packet in st.pack_dynamic():
		joined.unpack_dynamic(packet, -1)
	for ev in sim.events:
		client.apply(ev)
		joined.apply(ev)
	if joined.soldiers[man.id].hp != man.hp:
		print("  снимок опередил закат, здоровье ", joined.soldiers[man.id].hp, " вместо ", man.hp)
		return false
	for side: GameState in [st, client]:
		if side.phase != "night" or side.soldiers[man.id].hp != 48.0 or side.soldiers[man.id].max_hp != 108.0:
			return false
		if side.soldiers[crew.id].hp != 72.0 or side.soldiers[fallen.id].hp != 0.0 or side.soldiers[fallen.id].alive:
			return false
		if side.soldiers[worker.id].max_hp != worker_hp or side.soldiers[worker.id].hp != worker_hp or side.heroes[h.id].hp != hero_hp:
			return false
	# Ранг повышает только предел. Грифон-ветеран с обедом выходит за 655,35 здоровья.
	sim._earn_xp(man, Defs.VETERAN_XP)
	var late := sim._spawn_soldier(yard, "commander")
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, -1)
	joined = GameState.new(st.map)
	joined.unpack_full(st.pack_full())
	for side: GameState in [st, client, joined]:
		if side.meal != "hearty" or not _near(side.soldiers[man.id].max_hp, 124.2) or side.soldiers[man.id].hp != 48.0:
			return false
		if not _near(side.soldiers[griffin.id].hp, 662.4) or not _near(side.soldiers[griffin.id].max_hp, 662.4):
			return false
		if side.soldiers[late.id].hp != 180.0 or side.soldiers[late.id].max_hp != 180.0:
			return false
	var delayed := st.pack_dynamic()
	sim.events.clear()
	sim._queue.clear()
	sim._tick_phase(Defs.NIGHT_MIN)
	for ev in sim.events:
		client.apply(ev)
	for packet in delayed:
		client.unpack_dynamic(packet, -1)
	for side: GameState in [st, client]:
		if side.meal != "" or side.phase != "day" or not _near(side.soldiers[man.id].max_hp, 103.5) or side.soldiers[man.id].hp != 48.0:
			return false
		if side.soldiers[late.id].hp != 150.0 or side.soldiers[late.id].max_hp != 150.0:
			return false
	sim.command(other.id, soup.cmd)
	if st.meal != "" or st.stock["food"] != 40:
		return false
	var fresh := st.meal_offer(other, bow.id, "soup")
	if not fresh.ok or fresh.cmd == soup.cmd:
		return false
	sim.command(other.id, fresh.cmd)
	if st.meal != "soup" or st.stock["food"] != 0:
		return false
	print("  сытный обед: одна покупка, раненый ветеран ", man.hp, "/", man.max_hp, ", пополнение ", late.hp)
	return _meal_blocked() and _meal_soup()


func _meal_blocked() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var yard := _musket_arm(st)
	st.stock["food"] = 40
	_stand_hero(st, h, yard)
	var cmd := ["meal", yard.id, "soup", st.day]
	for bad: Array in [["meal"], ["meal", yard.id, "soup"], ["meal", -1, "soup", st.day], ["meal", yard.id, "other", st.day]]:
		sim.command(h.id, bad)
	if st.meal != "" or st.stock["food"] != 40:
		return false
	for reason: String in ["далеко", "руины", "площадка", "герой пал", "нет еды", "ночь"]:
		_stand_hero(st, h, yard)
		yard.hp = yard.max_hp
		yard.built = true
		st.stock["food"] = 40
		match reason:
			"далеко": h.pos += Vector3(30, 0, 0)
			"руины": yard.hp = 0.0
			"площадка": yard.built = false
			"герой пал": h.alive = false
			"нет еды": st.stock["food"] = 39
			"ночь": sim._start_night()
		var offer := st.meal_offer(h, yard.id, "soup")
		var before := st.stock.duplicate()
		sim.command(h.id, cmd)
		if offer.ok or offer.reason == "" or st.meal != "" or st.stock != before:
			print("  пропущен запрет заказа: ", reason)
			return false
	return true


func _meal_soup() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var yard := _musket_arm(st)
	_stand_hero(st, h, yard)
	st.stock["food"] = 40
	sim.command(h.id, st.meal_offer(h, yard.id, "soup").cmd)
	var man := sim._spawn_soldier(yard, "musketeer")
	var worker := sim._spawn_soldier(_of_kind(st, "hut"), "worker")
	h.hp = 10.0
	worker.hp = 10.0
	man.hp = 10.0
	sim._tick_phase(5.0)
	if st.stock["food"] != 0 or st.meal != "soup" or man.hp != 10.0:
		return false
	sim._start_night()
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	sim.events.clear()
	sim._tick_phase(4.9)
	if man.hp != 10.0:
		return false
	sim._tick_phase(0.1)
	var nums := _fx_nums(sim)
	if not _near(man.hp, 11.1) or nums.size() != 1 or not _num_is(nums[0], 1, "heal"):
		return false
	for packet in st.pack_dynamic():
		client.unpack_dynamic(packet, -1)
	if client.meal != "soup" or not _near(client.soldiers[man.id].hp, 11.1):
		return false
	var late := sim._spawn_soldier(_of_kind(st, "griffin_nest"), "griffin")
	late.hp -= 1.0
	sim._damage_soldier(man, man.hp)
	sim.events.clear()
	sim._tick_phase(5.0)
	nums = _fx_nums(sim)
	if late.hp != late.max_hp or nums.size() != 1 or not _num_is(nums[0], 1, "heal"):
		return false
	sim.events.clear()
	sim._tick_phase(5.0)
	if not sim.events.is_empty() or worker.hp != 10.0 or h.hp != 10.0 or man.hp != 0.0:
		return false
	sim._queue.clear()
	sim._tick_phase(Defs.NIGHT_MIN)
	late.hp = 10.0
	sim._start_night()
	sim._tick_phase(5.0)
	print("  похлёбка: грифон на следующую ночь без заказа ", late.hp)
	return st.meal == "" and late.hp == 10.0


## Списание только на выходе. После гибели новый боец оплачивается заново.
func _food_recruits() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	for kind in Defs.SOLDIERS:
		var cost: Dictionary = Defs.SOLDIERS[kind]["cost"]
		if kind == "worker":
			if cost != {"wood": 8}:
				return false
		else:
			var price := int(cost.get("food", 0))
			if price <= 0 or Defs.cost_text(cost) != "еда %d" % price:
				return false
			for key in cost:
				if key != "food" and int(cost[key]) != 0:
					return false
	var sword := _army_arm(st)
	var other := st.stock.duplicate()
	other.erase("food")
	var n := 0
	for yard in st.structs:
		if not Defs.STRUCT[yard.kind].has("train") or yard.kind == "hut":
			continue
		yard.built = true
		if yard.kind == "infirmary":
			yard.tier = 2
		var kind := st.recruit_kind(yard)
		var food := int(Defs.SOLDIERS[kind]["cost"]["food"])
		st.stock["food"] = food
		yard.train = float(Defs.STRUCT[yard.kind]["every"]) - 0.5
		sim._tick_barracks(0.25)
		if int(st.stock["food"]) != food:
			return false
		sim._tick_barracks(0.25)
		n += 1
		if int(st.stock["food"]) != 0 or st.soldiers.size() != n or _living_kind(st, kind).size() != 1:
			return false
	var leader := _army_leader(st)
	if leader == null:
		return false
	leader.alive = false
	sword.train = float(Defs.STRUCT[sword.kind]["every"]) - 0.5
	st.stock["food"] = int(Defs.SOLDIERS["commander"]["cost"].get("food", 0))
	sim._tick_barracks(0.5)
	if int(st.stock["food"]) != 0:
		return false
	# Рассвет уже оплаченных солдат не списывает ещё раз.
	var reserve := int(Defs.START_STOCK.get("food", 0))
	st.stock["food"] = reserve
	st.phase = "night"
	st.night_time = Defs.NIGHT_MIN
	sim._tick_phase(Defs.TICK)
	if st.phase != "day" or int(st.stock["food"]) != reserve:
		return false
	var left := st.stock.duplicate()
	left.erase("food")
	print("  набор: %d построек, замена командира, остальные ресурсы %s" % [n, left])
	return n == 6 and _army_leader(st) != null and left == other


## Клиент получает поджог, руины, урожай и восстановление теми же событиями, что и хост.
func _farm_fire() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var field := _of_kind(st, "farm")
	if field == null:
		return false
	var full_yield := st.food_yield()
	var client := GameState.new(WorldMap.new(7))
	var at := field.pos + Vector3(Defs.FARM_HALF.x + 0.5, 0, 0)
	var bat := sim.spawn_enemy("bat", at)
	sim.tick(Defs.TICK)
	if field.burn > 0.0:
		return false
	st.enemies.erase(bat.id)
	var orc := sim.spawn_enemy("orc", at)
	sim.tick(Defs.TICK)
	if field.burn <= 0.0 or orc.target_struct == field.id:
		return false
	st.enemies.erase(orc.id)
	for ev in sim.events:
		client.apply(ev)
	sim.events.clear()
	if client.structs[field.id].burn <= 0.0:
		return false
	var start := int(st.stock["food"])
	for i in 300:
		sim.tick(Defs.TICK)
	for ev in sim.events:
		client.apply(ev)
	sim.events.clear()
	if field.alive() or client.structs[field.id].alive() or client.stock != st.stock or int(st.stock["food"]) <= start:
		return false
	var joined := GameState.new(WorldMap.new(7))
	joined.unpack_full(st.pack_full().duplicate(true))
	if joined.structs[field.id].alive() or joined.stock != st.stock:
		return false
	if joined.food_yield() != full_yield - Defs.FARM_FOOD or int(st.stock["food"]) != start + joined.food_yield():
		return false
	var h := sim.add_hero(1)
	h.pos = field.pos + Vector3(12, 0, 0)
	if st.options_for(h).get("repair") == field:
		return false
	h.pos = at
	if st.options_for(h).get("repair") != field:
		return false
	st.stock["wood"] = 0
	sim.command(h.id, ["repair"])
	sim.tick(Defs.TICK)
	if field.alive():
		return false
	var h2 := sim.add_hero(2)
	h2.pos = at
	st.stock["wood"] = 20
	sim.command(h.id, ["repair"])
	sim.command(h2.id, ["repair"])
	for i in 60:
		sim.tick(Defs.TICK)
	for ev in sim.events:
		client.apply(ev)
		joined.apply(ev)
	var wood := 20 - int(st.stock["wood"])
	if st.food_yield() != full_yield or client.food_yield() != full_yield or joined.food_yield() != full_yield:
		return false
	print("  поджог и руины, восстановление вдвоём за %d дерева, склад %s" % [wood, st.stock])
	for mirror in [client, joined]:
		if mirror.stock != st.stock or mirror.struct_event(mirror.structs[field.id]) != st.struct_event(field):
			return false
	return field.hp == field.max_hp and not field.blocks and wood == int(Defs.FARM_RESTORE["wood"]) and wood > 0 and field.burn == 0.0


## Сторона 384 м: замок и входы на старых метрах, новый пояс проходим, рощи не уехали.
func _map_wide() -> bool:
	var grid_ok := Defs.GRID == 192 and Defs.HALF == 192.0 and WorldMap.N == 385
	var map := WorldMap.new(7)
	var wall_ok := false
	var bridge_ok := false
	for raw in map.structs:
		var s: Dictionary = raw
		var p: Vector3 = s["pos"]
		if String(s["kind"]) == "wall" and absf(absf(p.z) - Defs.WALL) < 0.2:
			wall_ok = true
		if String(s["kind"]) == "bridge" and absf(p.x + 30.0) < 1.0:
			bridge_ok = true
	var spawn_ok := false
	for raw_sp in Defs.SPAWNS:
		var sp: Vector3 = raw_sp
		if sp.is_equal_approx(Vector3(0, 0, 84)):
			spawn_ok = true
	var mid := WorldMap.cell_of(0.0, 120.0)
	var side := WorldMap.cell_of(150.0, 0.0)
	var edge := WorldMap.cell_of(0.0, 188.0)
	var mid_at := WorldMap.cell_center(mid)
	var side_at := WorldMap.cell_center(side)
	var edge_at := WorldMap.cell_center(edge)
	var open_mid := map.cells[mid] == WorldMap.OPEN and absf(mid_at.x) < 2.0 and absf(mid_at.z - 120.0) < 2.0
	var open_side := map.cells[side] == WorldMap.OPEN and absf(side_at.x - 150.0) < 2.0 and absf(side_at.z) < 2.0
	var h120 := map.height(0.0, 120.0)
	var high_ok := h120 > -4.0
	var rock_ok := map.cells[edge] == WorldMap.ROCK and absf(edge_at.x) < 2.0 and absf(edge_at.z - 188.0) < 2.0
	var trees7 := PackedVector2Array()
	var trees7b := PackedVector2Array()
	var trees11 := PackedVector2Array()
	var worlds: Array[WorldMap] = [map, WorldMap.new(7), WorldMap.new(11)]
	for which in 3:
		var world: WorldMap = worlds[which]
		for raw_n in world.nodes:
			var node: Dictionary = raw_n
			if String(node["kind"]) != "tree":
				continue
			var tp: Vector3 = node["pos"]
			var flat := Vector2(tp.x, tp.z)
			if which == 0:
				trees7.append(flat)
			elif which == 1:
				trees7b.append(flat)
			else:
				trees11.append(flat)
	var same := trees7.size() > 0 and trees7.size() == trees7b.size()
	var i := 0
	while same and i < trees7.size():
		if trees7[i].distance_to(trees7b[i]) > 0.01:
			same = false
		i += 1
	var differ := trees7.size() != trees11.size()
	i = 0
	while not differ and i < trees7.size():
		if trees7[i].distance_to(trees11[i]) > 0.01:
			differ = true
		i += 1
	# Пояс и _free_spot меряют max(|x|, |z|), не прямую: угол квадрата дальше края от нуля.
	# С 16.11.2026 деревья стоят и в дальнем поясе, но не в горах: не дальше 14 м до края.
	var tree_edge := Defs.HALF - 14.0 + 0.01
	var inside := trees7.size() > 0 and trees11.size() > 0
	var far_box := 0.0
	i = 0
	while i < trees7.size():
		var box := maxf(absf(trees7[i].x), absf(trees7[i].y))
		far_box = maxf(far_box, box)
		if box > tree_edge:
			inside = false
		i += 1
	i = 0
	while i < trees11.size():
		var box11 := maxf(absf(trees11[i].x), absf(trees11[i].y))
		far_box = maxf(far_box, box11)
		if box11 > tree_edge:
			inside = false
		i += 1
	var grove := Vector2(-50.0, 62.0)
	var hit7 := false
	var hit11 := false
	i = 0
	while i < trees7.size():
		if trees7[i].distance_to(grove) < 20.0:
			hit7 = true
			break
		i += 1
	i = 0
	while i < trees11.size():
		if trees11[i].distance_to(grove) < 20.0:
			hit11 = true
			break
		i += 1
	var grove_ok := hit7 and hit11
	print("  широкое поле: сетка %s стена %s мост %s вход %s открыто %s/%s высота %.2f скала %s деревья %d те же %s другие %s внутри %s (край %.1f) роща %s" % [grid_ok, wall_ok, bridge_ok, spawn_ok, open_mid, open_side, h120, rock_ok, trees7.size(), same, differ, inside, far_box, grove_ok])
	return grid_ok and wall_ok and bridge_ok and spawn_ok and open_mid and open_side and high_ok and rock_ok and same and differ and inside and grove_ok


## Декоративные скалы кольца стоят у горного края и не ближе 170 м к центру.
## Южная четверть в зачёт не идёт: там кольца нет, скалы закрывали бы героя от камеры.
func _cliff_far() -> bool:
	var map := WorldMap.new(7)
	var placed := 0
	var near := 0
	var south := 0
	var nearest := 1.0e9
	for raw in map.decor:
		var d: Dictionary = raw
		if String(d["model"]) != "cliff_a":
			continue
		var p: Vector3 = d["pos"]
		var dist := Vector2(p.x, p.z).length()
		# Юг — четверть, где z положительный и не меньше |x|.
		if p.z > 0.0 and absf(p.z) >= absf(p.x):
			south += 1
			continue
		placed += 1
		if dist < nearest:
			nearest = dist
		if dist < 170.0:
			near += 1
	print("  кольцо скал: %d штук, ближе 170 м %d, ближайшая %.1f м, юг %d" % [placed, near, nearest, south])
	return placed > 0 and near == 0 and south == 0


## Четыре базы в будущем поясе. Волна фракции выходит из своих ворот, ночь всех сил — из нескольких.
## Пока клетка ворот в скале, путь к камню души не требуется: его откроет сдвиг скал.
func _faction_bases() -> bool:
	var want_gate: Dictionary = {
		"horde": Vector3(55, 0, 140),
		"beasts": Vector3(-145, 0, 25),
		"humans": Vector3(150, 0, -15),
		"necropolis": Vector3(-15, 0, -150),
	}
	var want_camp: Array = [
		{"at": Vector3(-66, 0, -78), "kind": "spider", "n": 3},
		{"at": Vector3(76, 0, 56), "kind": "spider", "n": 3},
		{"at": Vector3(56, 0, -76), "kind": "wolf", "n": 4},
		{"at": Vector3(-74, 0, -18), "kind": "wolf", "n": 3},
	]
	var places := Defs.BASES.size() == 4
	var far := true
	var dry := true
	var seen := {}
	for raw in Defs.BASES:
		var base: Dictionary = raw
		if not base.has("faction") or not base.has("gate") or not base.has("stock") or not base.has("shelter"):
			places = false
			continue
		var faction := String(base["faction"])
		var gate: Vector3 = base["gate"]
		var stock: Vector3 = base["stock"]
		var shelter: Vector3 = base["shelter"]
		seen[faction] = true
		var want := Vector3(9999, 0, 9999)
		if want_gate.has(faction):
			want = want_gate[faction]
		if _xy(gate, want) > 0.05:
			places = false
		var gate_d := Vector2(gate.x, gate.z).length()
		var stock_d := Vector2(stock.x, stock.z).length()
		var shelter_d := Vector2(shelter.x, shelter.z).length()
		var stock_extra := stock_d - gate_d
		var shelter_extra := shelter_d - gate_d
		if stock_extra < 12.0 or stock_extra > 16.0 or shelter_extra < 12.0 or shelter_extra > 16.0:
			far = false
		if _xy(stock, shelter) < 4.0:
			far = false
		if _base_wet(stock) or _base_wet(shelter) or _base_wet(gate):
			dry = false
		if WorldMap.road_mask(stock.x, stock.z) > 0.05 or WorldMap.road_mask(shelter.x, shelter.z) > 0.05:
			dry = false
		if WorldMap.road_mask(gate.x, gate.z) > 0.05:
			dry = false
	for faction in want_gate:
		if not seen.has(faction):
			places = false
	var camps := Defs.CAMPS.size() == want_camp.size()
	for i in want_camp.size():
		if i >= Defs.CAMPS.size():
			camps = false
			continue
		var got: Dictionary = Defs.CAMPS[i]
		var exp: Dictionary = want_camp[i]
		var at: Vector3 = got["at"]
		var eat: Vector3 = exp["at"]
		if _xy(at, eat) > 0.01 or String(got["kind"]) != String(exp["kind"]) or int(got["n"]) != int(exp["n"]):
			camps = false
	var map := WorldMap.new(7)
	var st := GameState.new(map)
	var sim := Sim.new(st, 7)
	var decor_ok := _base_decor(map)
	var path_ok := true
	var waiting := 0
	for raw_b in Defs.BASES:
		var camp: Dictionary = raw_b
		var gate_at: Vector3 = camp["gate"]
		var cell := WorldMap.cell_of(gate_at.x, gate_at.z)
		var name := String(Defs.FACTION_NAME.get(String(camp["faction"]), String(camp["faction"])))
		if st.map.cells[cell] != WorldMap.OPEN:
			waiting += 1
			print("  путь от ворот %s ждёт сдвига скал" % name)
			continue
		var cost := int(sim._field[cell])
		if cost >= Sim.INF:
			path_ok = false
		print("  путь от ворот %s: цена %d" % [name, cost])
	var horde_gate := Vector3(55, 0, 140)
	var horde_ok := false
	var horde_n := 0
	for i in Defs.NIGHT_PLAN.size():
		var plan: Dictionary = Defs.NIGHT_PLAN[i]
		if String(plan["faction"]) != "horde":
			continue
		sim.rng.seed = 11
		st.day = i + 1
		st.over = ""
		sim._start_night()
		sim.events.clear()
		horde_n += 1
		var night_ok := sim._queue.size() > 0
		for item in sim._queue:
			var rec: Dictionary = item
			var pos: Vector3 = rec["pos"]
			if _xy(pos, horde_gate) > 12.0:
				night_ok = false
			for spawn in Defs.SPAWNS:
				var at_spawn: Vector3 = spawn
				if _xy(pos, at_spawn) < 15.0:
					night_ok = false
		if not night_ok:
			horde_ok = false
			break
		horde_ok = true
	var all_bases := 0
	var all_nights := 0
	var spread := true
	for i in Defs.NIGHT_PLAN.size():
		var plan_all: Dictionary = Defs.NIGHT_PLAN[i]
		if String(plan_all["faction"]) != "all":
			continue
		sim.rng.seed = 11
		st.day = i + 1
		st.over = ""
		sim._start_night()
		sim.events.clear()
		all_nights += 1
		var used := {}
		for item in sim._queue:
			var rec_all: Dictionary = item
			var pos_all: Vector3 = rec_all["pos"]
			for bi in Defs.BASES.size():
				var b: Dictionary = Defs.BASES[bi]
				var g: Vector3 = b["gate"]
				if _xy(pos_all, g) <= 12.0:
					used[bi] = true
		if used.size() > all_bases:
			all_bases = used.size()
		if used.size() <= 1:
			spread = false
	if all_nights == 0:
		spread = false
	print("  базы: места %s, дальше %s, сухие %s, декор %s, орда %s (%d ночей), все силы %d баз, стоянки %s" % [places, far, dry, decor_ok, horde_ok, horde_n, all_bases, camps])
	return places and far and dry and decor_ok and horde_ok and spread and camps and path_ok


func _base_wet(p: Vector3) -> bool:
	return absf(p.z - WorldMap.river_z(p.x)) < 6.6


## Палатки и костёр у каждой базы, створ ворот пуст. Старые палатки у входов на месте.
func _base_decor(map: WorldMap) -> bool:
	var near := true
	var clear := true
	for raw in Defs.BASES:
		var base: Dictionary = raw
		var gate: Vector3 = base["gate"]
		var shelter: Vector3 = base["shelter"]
		var tent := false
		var fire := false
		var away := Vector2(gate.x, gate.z).normalized()
		var side_n := Vector2(-away.y, away.x)
		for dec in map.decor:
			var d: Dictionary = dec
			var model := String(d["model"])
			var p: Vector3 = d["pos"]
			if model == "tent" and (_xy(p, gate) <= 16.0 or _xy(p, shelter) <= 16.0):
				tent = true
			if model == "campfire" and (_xy(p, gate) <= 20.0 or _xy(p, shelter) <= 12.0):
				fire = true
			if model != "tent" and model != "campfire":
				continue
			var rel := Vector2(p.x - gate.x, p.z - gate.z)
			var along := rel.dot(away)
			var side := absf(rel.dot(side_n))
			if along < 1.5 and along > -14.0 and side < 2.5:
				clear = false
		if not tent or not fire:
			near = false
	var old := true
	for spawn in Defs.SPAWNS:
		var at: Vector3 = spawn
		var has := false
		for dec in map.decor:
			var d_old: Dictionary = dec
			if String(d_old["model"]) != "tent":
				continue
			var p_old: Vector3 = d_old["pos"]
			if _xy(p_old, at) <= 10.0:
				has = true
		if not has:
			old = false
	return near and clear and old


## Добыча игрока не должна менять частоту рейсов носильщиков вражеских баз.
func _haul_wood() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tree := _work_face(st, sim.add_hero(1), "tree")
	if tree == null:
		return false
	var carrier := sim.spawn_enemy("hauler", tree.pos + Vector3.RIGHT, 0)
	for expected in [3, 6, 8]:
		carrier.cd = 0.0
		if not sim._haul_chop(carrier, tree, Defs.TICK) or carrier.haul_n != expected:
			print("  носильщик лагеря набрал %d, ожидали %d" % [carrier.haul_n, expected])
			return false
	return tree.left == 2 and carrier.haul_res == "wood" and tree.hit_gain() == 5


## За день склады баз выросли. Ночью носильщики у укрытия и не в волне. После ночи остаток тот же.
func _haul_camps() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var edge := _haul_edge(st)
	st.phase_left = 90.0
	var saw := false
	var bad_ev := false
	var guard := 0
	var cap := int(90.0 / Defs.TICK) + 30
	while st.phase == "day" and guard < cap:
		sim.tick(Defs.TICK)
		for ev in sim.events:
			var row: Array = ev
			if String(row[0]) != "base_stock":
				continue
			if row.size() < 3:
				bad_ev = true
				continue
			var idx := int(row[1])
			var bag: Dictionary = row[2]
			if idx < 0 or idx >= Defs.BASES.size() or not bag.has("wood") or not bag.has("stone") or not bag.has("iron"):
				bad_ev = true
			else:
				saw = true
		sim.events.clear()
		guard += 1
	var grew_rows := _haul_rows(st)
	var grew := _haul_grew(grew_rows)
	var night := st.phase == "night"
	var in_wave := _haul_wave(sim)
	var expected_at_dusk := _haul_expected(st)
	var parked := false
	var home_n := 0
	var far := 0.0
	var night_cap := int(75.0 / Defs.TICK)
	var n := 0
	while st.phase == "night" and n < night_cap:
		sim.tick(Defs.TICK)
		sim.events.clear()
		st.sanctuary.hp = st.sanctuary.max_hp
		n += 1
		var park: Array = _haul_park(st)
		home_n = int(park[0])
		far = float(park[1])
		if not bool(park[2]) and home_n == expected_at_dusk:
			parked = true
			break
	if _haul_wave(sim):
		in_wave = true
	var dusk := _haul_rows(st)
	var victim: GameState.Enemy = null
	for o in st.enemies.values():
		var e: GameState.Enemy = o
		if e.alive and e.kind == "hauler":
			victim = e
			break
	if victim != null:
		sim._damage_enemy(victim, victim.hp + 1.0, "sword")
	var lost_one := _haul_alive(st) == expected_at_dusk - 1
	sim._queue.clear()
	for o in st.enemies.values():
		var foe: GameState.Enemy = o
		if foe.camp < 0:
			foe.alive = false
			foe.hp = 0.0
	var dawn_n := 0
	while st.phase == "night" and dawn_n < int(40.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		st.sanctuary.hp = st.sanctuary.max_hp
		dawn_n += 1
	var morn := _haul_rows(st)
	# Ночью склад не растёт, а на рассвете база может списать цену одной постройки.
	var same := _haul_dawn(dusk, morn)
	var mirror := GameState.new(WorldMap.new(7))
	mirror.unpack_full(st.pack_full())
	var mirrored := _haul_same(morn, _haul_rows(mirror))
	var alive := _haul_alive(st)
	var want := _haul_expected(st)
	var castle := int(st.stock.get("wood", -1)) == int(Defs.START_STOCK["wood"]) and int(st.stock.get("stone", -1)) == int(Defs.START_STOCK["stone"]) and int(st.stock.get("iron", -1)) == int(Defs.START_STOCK["iron"])
	var day2 := st.phase == "day" and st.day == 2
	print("  носильщики: %s | дома %d/%d даль %.1f | волна %d | ночь %s → %s | зеркало %d | снова %d | событие %d | замок %d | край %s" % [_haul_text(grew_rows), home_n, expected_at_dusk, far, 1 if in_wave else 0, _haul_text(dusk), _haul_text(morn), 1 if mirrored else 0, alive, 1 if saw and not bad_ev else 0, 1 if castle else 0, edge])
	return grew and night and parked and not in_wave and same and mirrored and saw and not bad_ev and lost_one and alive == want and castle and day2


## Построенный лагерь не должен держать носильщиков у укрытия: прямая к залежи
## режет свои дома, и без обхода двое из троих так и стоят.
func _haul_stand() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	for s: GameState.Struct in st.structs:
		if s.camp < 0:
			continue
		s.built = true
		s.hp = s.max_hp
		s.blocks = s.breakable()
	sim._dirty = true
	var home := {}
	var far := {}
	var n_haul := 0
	for o in st.enemies.values():
		var e: GameState.Enemy = o
		if not e.alive or e.kind != "hauler":
			continue
		if e.camp < 0 or e.camp >= Defs.BASES.size():
			print("  носильщик без базы")
			return false
		var shelter: Vector3 = Defs.BASES[e.camp]["shelter"]
		e.pos = Vector3(shelter.x, st.ground(shelter.x, shelter.z), shelter.z)
		e.haul_n = 0
		e.haul_res = ""
		e.haul_node = -1
		e.cd = 0.0
		e.moving = false
		home[e.id] = shelter
		far[e.id] = 0.0
		n_haul += 1
	st.phase = "day"
	st.phase_left = 600.0
	var wood0 := int(st.stock.get("wood", 0))
	var stone0 := int(st.stock.get("stone", 0))
	var iron0 := int(st.stock.get("iron", 0))
	var yard := false
	var steps := int(15.0 / Defs.TICK)
	for _step in steps:
		sim.tick(Defs.TICK)
		sim.events.clear()
		for o in st.enemies.values():
			var e: GameState.Enemy = o
			if not home.has(e.id):
				continue
			if st.inside_walls(e.pos):
				yard = true
			var shelter: Vector3 = home[e.id]
			var gap := _xy(e.pos, shelter)
			if gap > float(far[e.id]):
				far[e.id] = gap
	var stuck := 0
	var nearest := 1.0e9
	var farthest := 0.0
	for id in far:
		var gap := float(far[id])
		if gap < nearest:
			nearest = gap
		if gap > farthest:
			farthest = gap
		if gap <= 1.5:
			stuck += 1
	var stock := int(st.stock.get("wood", -1)) == wood0 and int(st.stock.get("stone", -1)) == stone0 and int(st.stock.get("iron", -1)) == iron0
	var want := Defs.HAULERS * Defs.BASES.size()
	print("  стоят у укрытия: %d из %d, ближний %.2f м, дальний %.2f м, двор %d, склад %d" % [stuck, n_haul, nearest, farthest, 1 if yard else 0, 1 if stock else 0])
	return n_haul == want and stuck == 0 and not yard and stock


func _haul_rows(st: GameState) -> Array:
	var rows: Array = []
	for i in st.base_stock.size():
		var bag: Dictionary = st.base_stock[i]
		rows.append([int(bag.get("wood", 0)), int(bag.get("stone", 0)), int(bag.get("iron", 0))])
	return rows


func _haul_grew(rows: Array) -> bool:
	if rows.is_empty():
		return false
	for item in rows:
		var row: Array = item
		if int(row[0]) + int(row[1]) + int(row[2]) <= 0:
			return false
	return true


func _haul_same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		var left: Array = a[i]
		var right: Array = b[i]
		if int(left[0]) != int(right[0]) or int(left[1]) != int(right[1]) or int(left[2]) != int(right[2]):
			return false
	return true


## Ночь → рассвет: склад не растёт (ночью носильщики не работают), а спад — только
## на цену ровно одной постройки базы, которую та поставила на рассвете.
func _haul_dawn(dusk: Array, morn: Array) -> bool:
	if dusk.size() != morn.size():
		return false
	for i in dusk.size():
		var left: Array = dusk[i]
		var right: Array = morn[i]
		var spent := {"wood": int(left[0]) - int(right[0]), "stone": int(left[1]) - int(right[1]), "iron": int(left[2]) - int(right[2])}
		if int(spent["wood"]) < 0 or int(spent["stone"]) < 0 or int(spent["iron"]) < 0:
			return false
		if int(spent["wood"]) + int(spent["stone"]) + int(spent["iron"]) == 0:
			continue
		var paid := false
		for kind in ["camp_barracks", "camp_workshop", "camp_palisade"]:
			var cost: Dictionary = Defs.STRUCT[kind]["cost"]
			var match_all := true
			for res in spent:
				if int(spent[res]) != int(cost.get(res, 0)):
					match_all = false
			if match_all:
				paid = true
		if not paid:
			return false
	return true


func _haul_text(rows: Array) -> String:
	var parts := PackedStringArray()
	for i in rows.size():
		var row: Array = rows[i]
		var name := "?"
		if i < Defs.BASES.size():
			var base: Dictionary = Defs.BASES[i]
			name = String(base["faction"])
		parts.append("%s %d/%d/%d" % [name, int(row[0]), int(row[1]), int(row[2])])
	return ", ".join(parts)


func _haul_park(st: GameState) -> Array:
	var n := 0
	var far := 0.0
	var bad := false
	for o in st.enemies.values():
		var e: GameState.Enemy = o
		if not e.alive or e.kind != "hauler":
			continue
		n += 1
		if e.camp < 0 or e.camp >= Defs.BASES.size():
			bad = true
			continue
		var shelter: Vector3 = Defs.BASES[e.camp]["shelter"]
		var gap := _xy(e.pos, shelter)
		if gap > far:
			far = gap
		if gap > 9.0:
			bad = true
	return [n, far, bad]


## Барак может успеть к первому закату. На рассвете возможна ещё одна постройка.
func _haul_expected(st: GameState) -> int:
	var n := Defs.HAULERS * Defs.BASES.size()
	for s: GameState.Struct in st.structs:
		if s.kind == "camp_hauler" and s.alive():
			n += Defs.CAMP_HAUL_EXTRA
	return n


func _haul_alive(st: GameState) -> int:
	var n := 0
	for o in st.enemies.values():
		var e: GameState.Enemy = o
		if e.alive and e.kind == "hauler":
			n += 1
	return n


func _haul_wave(sim: Sim) -> bool:
	for item in sim._queue:
		var row: Dictionary = item
		if String(row.get("kind", "")) == "hauler":
			return true
	for o in sim.st.enemies.values():
		var e: GameState.Enemy = o
		if e.alive and e.kind == "hauler" and e.camp < 0:
			return true
	return false


func _haul_edge(st: GameState) -> String:
	var parts := PackedStringArray()
	for i in Defs.BASES.size():
		var base: Dictionary = Defs.BASES[i]
		var gate: Vector3 = base["gate"]
		var wood := -1.0
		var stone := -1.0
		var iron := -1.0
		for n in st.nodes:
			if n.left <= 0:
				continue
			var dist := _xy(gate, n.pos)
			var res := ""
			if n.kind == "tree":
				res = "wood"
			elif n.kind == "stone" or n.kind == "rock":
				res = "stone"
			elif n.kind == "iron":
				res = "iron"
			else:
				continue
			if res == "wood" and (wood < 0.0 or dist < wood):
				wood = dist
			elif res == "stone" and (stone < 0.0 or dist < stone):
				stone = dist
			elif res == "iron" and (iron < 0.0 or dist < iron):
				iron = dist
		parts.append("%s д%.0f к%.0f ж%.0f" % [String(base["faction"]), wood, stone, iron])
	return ", ".join(parts)


## Первая постройка базы нужного вида, иначе null.
func _camp_of(st: GameState, base_i: int, kind: String) -> GameState.Struct:
	for s: GameState.Struct in st.structs:
		if s.camp == base_i and s.kind == kind:
			return s
	return null


## Строение «построено»: как делают ключи запуска, без склада и событий.
func _camp_up(s: GameState.Struct) -> void:
	s.built = true
	s.blocks = true
	s.hp = s.max_hp


## Сколько живых построек у каждой базы.
func _camp_alive_rows(st: GameState) -> Array:
	var rows := [0, 0, 0, 0]
	for s: GameState.Struct in st.structs:
		if s.camp >= 0 and s.camp < Defs.BASES.size() and s.built and s.alive():
			rows[s.camp] += 1
	return rows


## Площадки баз на карте: у каждой базы десять домов (казарма и мастерская по две,
## барак носильщиков, дозор и дом строителя) и восемь сегментов частокола.
## Все не построены и не преграждают, створ у ворот свободен, чужих ломаемых строений
## у ворот, склада и укрытия нет: палатки и склад базы неубиваемы.
func _camp_slots() -> bool:
	var map := WorldMap.new(7)
	var st := GameState.new(map)
	var spots := 0
	var counts := [0, 0, 0, 0]
	var good := true
	for s: GameState.Struct in st.structs:
		if s.camp < 0:
			continue
		spots += 1
		if s.camp >= Defs.BASES.size() or not ["camp_barracks", "camp_workshop", "camp_palisade", "camp_hauler", "camp_watch", "camp_builder"].has(s.kind):
			good = false
			continue
		counts[s.camp] += 1
		# Пустая площадка в прочность мира не входит, пока дом не достроен.
		# Запас ударов у неё всё равно есть: max_hp, не бессмертная палатка.
		if s.built or s.blocks or s.max_hp <= 0.0 or s.cells.is_empty():
			good = false
		var base: Dictionary = Defs.BASES[s.camp]
		var gate: Vector3 = base["gate"]
		if _xy(s.pos, gate) < 8.0 or _xy(s.pos, gate) > 26.0:
			good = false
		if _xy(s.pos, base["stock"]) < 4.0 or _xy(s.pos, base["shelter"]) < 4.0:
			good = false
		for c in s.cells:
			if map.cells[int(c)] != WorldMap.OPEN:
				good = false
	for s: GameState.Struct in st.structs:
		if s.camp >= 0 or not s.breakable():
			continue
		for raw_b in Defs.BASES:
			var base2: Dictionary = raw_b
			for key in ["gate", "stock", "shelter"]:
				var at: Vector3 = base2[key]
				if _xy(s.pos, at) < 24.0:
					good = false
	var per_base := true
	for n in counts:
		if n != 18:
			per_base = false
	if not per_base:
		for s: GameState.Struct in st.structs:
			if s.camp >= 0 and s.camp < counts.size() and counts[s.camp] != 18:
				print("    база %d %s %s клетки %s" % [s.camp, s.kind, str(s.pos), str(Array(s.cells))])
	print("  слоты баз: всего %d, по базам %s, места %s" % [spots, str(counts), "чистые" if good else "плохие"])
	return good and per_base and spots == 72


## Стройка базы: один вызов — одна постройка, склад списывает цену, дешёвый слот
## не ждёт дорогой, а без ресурсов не строится ничего.
func _camp_builds() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.base_stock[0] = {"wood": 100, "stone": 100, "iron": 100}
	sim.events.clear()
	sim._camp_build(0)
	var bar := _camp_of(st, 0, "camp_barracks")
	var bag: Dictionary = st.base_stock[0]
	var first := bar != null and bar.built and bar.alive() and bar.hp == bar.max_hp and bar.blocks
	first = first and int(bag["wood"]) == 60 and int(bag["stone"]) == 75 and int(bag["iron"]) == 100
	var ev_stock := false
	var ev_struct := false
	for ev in sim.events:
		var row: Array = ev
		if row[0] == "base_stock" and int(row[1]) == 0:
			ev_stock = true
		if row[0] == "struct" and bar != null and int(row[1]) == bar.id:
			ev_struct = true
	sim._camp_build(0)
	var shop := _camp_of(st, 0, "camp_workshop")
	var second := shop != null and shop.built and shop.alive()
	# Дешёвый слот не ждёт дорогой: только на частокол и хватило.
	st.base_stock[1] = {"wood": 20, "stone": 0, "iron": 0}
	sim._camp_build(1)
	var cheap := _camp_of(st, 1, "camp_palisade") != null and _camp_of(st, 1, "camp_palisade").alive() and not _camp_of(st, 1, "camp_barracks").built
	# Не хватает и на частокол — не строится ничего, склад цел.
	st.base_stock[2] = {"wood": 19, "stone": 0, "iron": 0}
	sim._camp_build(2)
	var poor: bool = _camp_alive_rows(st)[2] == 0 and int(st.base_stock[2]["wood"]) == 19
	# Один рассвет — одна постройка на базу.
	for i in Defs.BASES.size():
		st.base_stock[i] = {"wood": 100, "stone": 100, "iron": 100}
	sim._camp_build_all()
	var rows := _camp_alive_rows(st)
	var dawn := rows == [3, 2, 1, 1]
	print("  стройка баз: первая %s, вторая %s, дешёвая %s, пустая %s, рассвет %s, события %s/%s" % [str(first), str(second), str(cheap), str(poor), str(rows), str(ev_stock), str(ev_struct)])
	return first and second and cheap and poor and dawn and ev_stock and ev_struct


## Виды и направления очереди ночи day при одном зерне.
func _camp_wave_kinds(sim: Sim, st: GameState, day: int) -> Dictionary:
	sim.rng.seed = 11
	st.day = day
	st.over = ""
	sim._start_night()
	var kinds := {}
	var lanes := {}
	for item in sim._queue:
		var rec: Dictionary = item
		var kind := String(rec["kind"])
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		lanes[kind] = int(rec["lane"])
	sim._queue.clear()
	return {"kinds": kinds, "lanes": lanes}


## Живые казарма и мастерская базы добавляют волне своей фракции бойцов сверх плана,
## сломанная постройка прибавки не даёт, а на ранней ночи прибавку режет её потолок.
func _camp_wave() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	# Ночь 11 (орда, бюджет 180): прибавка 13 целиком ниже потолка 18.
	var plain: Dictionary = _camp_wave_kinds(sim, st, 11)
	_camp_up(_camp_of(st, 0, "camp_barracks"))
	_camp_up(_camp_of(st, 0, "camp_workshop"))
	var rich: Dictionary = _camp_wave_kinds(sim, st, 11)
	var pk: Dictionary = plain["kinds"]
	var rk: Dictionary = rich["kinds"]
	var lanes: Dictionary = rich["lanes"]
	var orc_ok := int(rk.get("orc", 0)) == int(pk.get("orc", 0)) + 2
	var troll_ok := int(rk.get("troll", 0)) == int(pk.get("troll", 0)) + 1
	var rest_ok := true
	for kind in rk:
		if kind == "orc" or kind == "troll":
			continue
		if int(rk[kind]) != int(pk.get(kind, 0)):
			rest_ok = false
	for kind in pk:
		if not rk.has(kind):
			rest_ok = false
	var lane_ok := int(lanes.get("orc", -1)) == 0 and int(lanes.get("troll", -1)) == 0
	# Сломанная казарма прибавки не даёт, живая мастерская — даёт.
	var bar := _camp_of(st, 0, "camp_barracks")
	bar.hp = 0.0
	var broke: Dictionary = _camp_wave_kinds(sim, st, 11)
	var bk: Dictionary = broke["kinds"]
	var dead_ok := int(bk.get("orc", 0)) == int(pk.get("orc", 0)) and int(bk.get("troll", 0)) == int(pk.get("troll", 0)) + 1
	# Ночь 1 (бюджет 22): потолок прибавки 2.2, орк стоит 2.5 — прибавки нет вовсе.
	bar.hp = bar.max_hp
	var lean: Dictionary = _camp_wave_kinds(sim, st, 1)
	var plain1: Dictionary = _camp_wave_kinds(sim, st, 1)
	var lk: Dictionary = lean["kinds"]
	var p1: Dictionary = plain1["kinds"]
	var cap_ok := int(lk.get("orc", 0)) == int(p1.get("orc", 0)) and int(lk.get("troll", 0)) == int(p1.get("troll", 0))
	print("  прибавка волне: орк %d→%d, тролль %d→%d, слоты %s, сломана %s, первая ночь %s" % [int(pk.get("orc", 0)), int(rk.get("orc", 0)), int(pk.get("troll", 0)), int(rk.get("troll", 0)), str(lanes), str(bk), str(lk)])
	return orc_ok and troll_ok and rest_ok and lane_ok and dead_ok and cap_ok


## Герой ломает постройку базы мечом, чужих подсказок построить или починить её нет,
## свои замковые строения меч не трогает.
func _camp_raid() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var s := _camp_of(st, 1, "camp_barracks")
	var h := sim.add_hero(1)
	h.pos = Vector3(s.pos.x + 2.0, st.ground(s.pos.x + 2.0, s.pos.z), s.pos.z)
	var opts: Dictionary = st.options_for(h)
	var quiet := not opts.has("use") and not opts.has("train") and not opts.has("weapons")
	_camp_up(s)
	var swings := 0
	while s.alive() and swings < 40:
		h.swing_dir = Vector3(-1, 0, 0)
		sim._sword_hit(h)
		swings += 1
		sim.events.clear()
	var broken := not s.alive()
	var wall: GameState.Struct = null
	for w: GameState.Struct in st.structs:
		if w.kind == "wall":
			wall = w
			break
	h.pos = Vector3(wall.pos.x, st.ground(wall.pos.x, wall.pos.z - 3.0), wall.pos.z - 3.0)
	h.swing_dir = Vector3(0, 0, 1)
	var hp0 := wall.hp
	sim._sword_hit(h)
	var safe := wall.hp == hp0
	print("  рейд на базу: ударов %d, сломана %s, подсказки %s, стена цела %s" % [swings, str(broken), "нет" if quiet else "ЕСТЬ", str(safe)])
	return quiet and broken and safe


## На рассвете база отстраивает разрушенное за склад: одну постройку за рассвет,
## первый по счёту слот, прочность полная.
func _camp_rebuild() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var bar := _camp_of(st, 0, "camp_barracks")
	var shop := _camp_of(st, 0, "camp_workshop")
	var pal := _camp_of(st, 0, "camp_palisade")
	_camp_up(bar)
	_camp_up(shop)
	_camp_up(pal)
	sim._damage_struct(bar, bar.max_hp + 1.0, bar.pos)
	sim._damage_struct(pal, pal.max_hp + 1.0, pal.pos)
	st.base_stock[0] = {"wood": 100, "stone": 100, "iron": 100}
	sim._camp_build(0)
	var bag: Dictionary = st.base_stock[0]
	var first := bar.alive() and bar.hp == bar.max_hp and not pal.alive()
	var paid := int(bag["wood"]) == 60 and int(bag["stone"]) == 75
	# Вторая постройка — следующим утром, настоящим тиком рассвета.
	st.phase = "night"
	st.day = 1
	st.night_time = Defs.NIGHT_MIN
	sim.tick(Defs.TICK)
	var bag2: Dictionary = st.base_stock[0]
	var second := pal.alive() and pal.hp == pal.max_hp
	var paid2 := int(bag2["wood"]) == 40 and int(bag2["stone"]) == 75
	print("  отстройка базы: казарма %s (%s), частокол утром %s (%s)" % [str(bar.alive()), str(bag), str(pal.alive()), str(bag2)])
	return first and paid and second and paid2


## Рост базы: десять домов кучно в стороны и в тыл, днём сразу две стройки со склада,
## недострой ломается мечом и закладывается снова. Живой дозор добавляет волне стрелков,
## живой барак носильщиков — две фигуры к утреннему счёту. Числа — из Defs:
## параллельно 2, недострой 70, барак 25/10, дозор гоблинов 2, дом строителя +1 место.
func _camp_growth() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var houses := [0, 0, 0, 0]
	var fence := [0, 0, 0, 0]
	var have := {}
	var behind := true
	var own := true
	var foreign := true
	var wild := true
	var span := 0.0
	var seen: Array[Vector3] = []
	var seen_camp: Array[int] = []
	for s: GameState.Struct in st.structs:
		if s.camp < 0 or s.camp >= Defs.BASES.size():
			continue
		have[s.kind] = true
		if s.kind == "camp_palisade":
			fence[s.camp] += 1
			continue
		houses[s.camp] += 1
		var base: Dictionary = Defs.BASES[s.camp]
		var gate: Vector3 = base["gate"]
		var away := Vector2(gate.x, gate.z).normalized()
		var rel := Vector2(s.pos.x - gate.x, s.pos.z - gate.z)
		if rel.dot(away) <= 4.0:
			behind = false
		if _xy(s.pos, gate) > 26.0:
			own = false
		for j in Defs.BASES.size():
			if j == s.camp:
				continue
			var other: Vector3 = Defs.BASES[j]["gate"]
			if _xy(s.pos, other) < 40.0:
				foreign = false
		for raw_c in Defs.CAMPS:
			var camp: Dictionary = raw_c
			var at: Vector3 = camp["at"]
			if _xy(s.pos, at) < 24.0:
				wild = false
		for i in seen.size():
			if seen_camp[i] != s.camp:
				continue
			span = maxf(span, _xy(seen[i], s.pos))
		seen.append(s.pos)
		seen_camp.append(s.camp)
	var kinds_ok := true
	for kind in ["camp_barracks", "camp_workshop", "camp_hauler", "camp_watch", "camp_builder", "camp_palisade"]:
		if not have.has(kind):
			kinds_ok = false
	var count_ok := true
	for i in 4:
		if int(houses[i]) != 10 or int(fence[i]) != 8:
			count_ok = false
	var layout := kinds_ok and count_ok and behind and own and foreign and wild and span <= 36.0 and span > 8.0
	var sim := Sim.new(st, 7)
	st.base_stock[0] = {"wood": 400, "stone": 400, "iron": 400}
	sim.events.clear()
	sim.tick(Defs.TICK)
	var raising: Array[GameState.Struct] = []
	for s: GameState.Struct in st.structs:
		if s.camp == 0 and not s.built and s.hp > 0.0 and s.hp < s.max_hp - 0.5:
			raising.append(s)
	var both_hauler := raising.size() == 2
	for s: GameState.Struct in raising:
		if s.kind != "camp_hauler" or absf(s.hp - 70.0) > 0.05 or s.blocks:
			both_hauler = false
	var bag: Dictionary = st.base_stock[0]
	var paid := int(bag["wood"]) == 350 and int(bag["stone"]) == 380 and int(bag["iron"]) == 400
	var ev_ok := false
	if raising.size() > 0:
		var site: GameState.Struct = raising[0]
		for ev in sim.events:
			var row: Array = ev
			if String(row[0]) != "struct" or int(row[1]) != site.id:
				continue
			if absf(float(row[2]) - 70.0) < 0.05 and not bool(row[5]) and not bool(row[8]):
				ev_ok = true
	var smashed := false
	var again := false
	var swings := 0
	var shed: GameState.Struct = null
	if raising.size() > 0:
		shed = raising[0]
		var h := sim.add_hero(1)
		h.pos = Vector3(shed.pos.x + 2.0, st.ground(shed.pos.x + 2.0, shed.pos.z), shed.pos.z)
		while shed.hp > 0.0 and swings < 8:
			h.swing_dir = Vector3(-1, 0, 0)
			sim._sword_hit(h)
			swings += 1
		smashed = shed.hp <= 0.0 and not shed.built and not shed.blocks
		h.pos = Vector3.ZERO
		sim.tick(Defs.TICK)
		again = not shed.built and not shed.blocks and absf(shed.hp - 70.0) < 0.05
	var bag2: Dictionary = st.base_stock[0]
	var repaid := int(bag2["wood"]) == 325 and int(bag2["stone"]) == 370
	var builders := 0
	for s: GameState.Struct in st.structs:
		if s.camp == 0 and s.kind == "camp_builder":
			_camp_up(s)
			builders += 1
	sim.tick(Defs.TICK)
	var n_raise := 0
	var n_watch := 0
	var n_haul := 0
	for s: GameState.Struct in st.structs:
		if s.camp != 0 or s.built or s.hp <= 0.0 or s.hp >= s.max_hp - 0.5:
			continue
		n_raise += 1
		if s.kind == "camp_watch":
			n_watch += 1
		elif s.kind == "camp_hauler":
			n_haul += 1
	var four := builders == 2 and n_raise == 4 and n_watch == 2 and n_haul == 2
	var goblin_ok := false
	var rest_ok := false
	var dead_ok := false
	var g0 := 0
	var g1 := 0
	var g2 := 0
	var tower := _camp_of(st, 0, "camp_watch")
	if tower != null:
		var plain: Dictionary = _camp_wave_kinds(sim, st, 1)
		_camp_up(tower)
		var rich: Dictionary = _camp_wave_kinds(sim, st, 1)
		var pk: Dictionary = plain["kinds"]
		var rk: Dictionary = rich["kinds"]
		g0 = int(pk.get("goblin", 0))
		g1 = int(rk.get("goblin", 0))
		goblin_ok = g1 == g0 + 2
		rest_ok = true
		for kind in rk:
			if String(kind) == "goblin":
				continue
			if int(rk[kind]) != int(pk.get(kind, 0)):
				rest_ok = false
		for kind in pk:
			if String(kind) != "goblin" and not rk.has(kind):
				rest_ok = false
		tower.hp = 0.0
		var broke: Dictionary = _camp_wave_kinds(sim, st, 1)
		var bk: Dictionary = broke["kinds"]
		g2 = int(bk.get("goblin", 0))
		dead_ok = g2 == g0
	var porters := 0
	var shed2 := _camp_of(st, 2, "camp_hauler")
	if shed2 != null:
		_camp_up(shed2)
		sim._haul_fill(2)
		for o in st.enemies.values():
			var e: GameState.Enemy = o
			if e.alive and e.kind == "hauler" and e.camp == 2:
				porters += 1
	var haul_ok := porters == Defs.HAULERS + 2
	print("  рост базы: дома %s частокол %s размах %.1f | день %d %s склад %s | слом %d %s снова %s | четверо %d/%d | дозор %d→%d→%d | носильщики %d" % [str(houses), str(fence), span, raising.size(), str(both_hauler), str(bag), swings, str(smashed), str(again), n_raise, n_watch, g0, g1, g2, porters])
	return layout and both_hauler and paid and ev_ok and smashed and again and repaid and four and goblin_ok and rest_ok and dead_ok and haul_ok


## Пустые склады, обычные дни и ночи без штурмов. Считаем только фазы и носильщиков
## с расталкиванием. Крупный шаг пропускал ошибку на последнем тике стройки.
func _camp_tempo() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var dt := Defs.TICK
	var ok := true
	var minimum := {4: 1, 8: 4, 12: 6}
	var max_steps := 11 * (ceili(maxf(Defs.FIRST_DAY, Defs.DAY_LEN) / dt) + ceili(Defs.NIGHT_MIN / dt) + 2)
	for _step in max_steps:
		var day := st.day
		st.time += dt
		sim._tick_phase(dt)
		sim._queue.clear()
		sim._hash.clear()
		var carriers: Array[GameState.Enemy] = []
		for e: GameState.Enemy in st.enemies.values():
			if e.kind != "hauler" or not e.alive:
				continue
			carriers.append(e)
			var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
			if not sim._hash.has(cell):
				sim._hash[cell] = []
			sim._hash[cell].append(e)
		for e in carriers:
			sim._tick_enemy(e, dt)
		sim.events.clear()
		if day == st.day or not minimum.has(st.day):
			continue
		var houses := [0, 0, 0, 0]
		for s: GameState.Struct in st.structs:
			if s.camp >= 0 and s.kind != "camp_palisade" and s.alive():
				houses[s.camp] += 1
		print("  рассвет %d: дома %s | %s" % [st.day, houses, _haul_text(_haul_rows(st))])
		if int(houses.min()) < int(minimum[st.day]):
			ok = false
		if st.day == 12:
			return ok
	return false


## Обычные дни с пустых складов. Ночью оставляем только возвращение носильщиков:
## штурм замка здесь не нужен. Смотрим и на вывоз после завершения обеих вышек.
func _camp_watch_supply() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var delivered := [0, 0, 0, 0]
	var towers := [0, 0, 0, 0]
	var first := [0, 0, 0, 0]
	var second := [0, 0, 0, 0]
	var ok := true
	var limit := 8 * ceili((maxf(Defs.FIRST_DAY, Defs.DAY_LEN) + Defs.NIGHT_MIN + 1.0) / Defs.TICK)
	for step in limit:
		if st.day > 8:
			break
		var day := st.phase == "day"
		sim.tick(Defs.TICK)
		if day and st.phase == "night":
			sim._queue.clear()
			for e: GameState.Enemy in st.enemies.values():
				if e.camp < 0:
					sim._forget_enemy(e)
		for ev: Array in sim.events:
			if ev[0] == "struct":
				var s: GameState.Struct = st.structs[ev[1]]
				if s.kind == "camp_watch" and s.alive():
					towers[s.camp] += 1
					if towers[s.camp] == 1:
						first[s.camp] = st.day
					else:
						second[s.camp] = st.day
					if _watch_defender(st, s) == null:
						ok = false
			elif ev[0] == "fx" and ev[1] == "deposit":
				for i in Defs.BASES.size():
					if towers[i] == 2 and _xy(ev[2], Defs.BASES[i]["stock"]) <= 2.4:
						delivered[i] += 1
		sim.events.clear()
	print("  день первой вышки ", first, " второй ", second, " доставок после стройки ", delivered)
	return ok and towers == [2, 2, 2, 2] and int(first.max()) <= 5 and int(second.max()) <= 7 and int(delivered.min()) > 0


## На каждом помосте один враг своей фракции, видимый также после подключения.
func _watch_defender(st: GameState, tower: GameState.Struct) -> GameState.Enemy:
	var found: GameState.Enemy = null
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.lift <= Defs.SWORD_LIFT or _xy(e.pos, tower.pos) > 0.1:
			continue
		if found != null or e.watch_id != tower.id or e.camp != tower.camp or Defs.ENEMIES[e.kind]["faction"] != Defs.BASES[tower.camp]["faction"]:
			return null
		found = e
	return found


func _camp_watch_duel() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	for i in Defs.BASES.size():
		st.base_stock[i] = {"wood": 400, "stone": 400, "iron": 400}
	var saved := sim.rng.state
	for step in ceili(Defs.CAMP_RAISE_SEC * 6.0 / Defs.TICK):
		sim._camp_raise(Defs.TICK)
	var mirror := GameState.new(WorldMap.new(7))
	mirror.unpack_full(st.pack_full())
	for packet in st.pack_dynamic():
		mirror.unpack_dynamic(packet, -1)
	var ok := saved == sim.rng.state
	st.phase = "night"
	sim._tick_phase(Defs.TICK)
	ok = ok and st.wave_left == 0
	st.phase = "day"
	var duels := [0, 0, 0, 0]
	for s: GameState.Struct in st.structs:
		if s.kind != "camp_watch" or not s.alive():
			continue
		var e := _watch_defender(st, s)
		if e == null or _watch_defender(mirror, mirror.structs[s.id]) == null:
			continue
		# Входим в створ со стороны проверяемой вышки, в стороне от казармы и мастерской.
		var gate: Vector3 = Defs.BASES[s.camp]["gate"]
		var side := gate.normalized().cross(Vector3.UP)
		h.pos = gate - gate.normalized() * 2.0 + side * signf(side.dot(s.pos - gate)) * 6.0
		h.pos.y = st.ground(h.pos.x, h.pos.z)
		var hp := h.hp
		var high := false
		for step in ceili(3.0 / Defs.TICK):
			sim._tick_enemy(e, Defs.TICK)
			for arrow: GameState.Shot in st.shots.values():
				if arrow.foe and arrow.owner == e.id and arrow.pos.y > s.pos.y + e.lift:
					high = true
			sim._tick_shots(Defs.TICK)
			if h.hp < hp:
				break
		for shot in 6:
			if not e.alive:
				break
			h.shoot_cd = 0.0
			sim.command(h.id, ["shoot", s.pos - h.pos])
			_fly_shots(sim, 1.0)
		if high and h.hp < hp and not e.alive and s.hp == s.max_hp and st.hero_fits(h.pos.x, h.pos.z):
			duels[s.camp] += 1
		else:
			print("    бой у ", s.pos, " герой ", h.pos, " ", hp, "→", h.hp, " дозор ", e.hp, " с высоты ", high)
	sim._camp_raise(Defs.TICK)
	st.phase = "night"
	sim._tick_phase(Defs.TICK)
	ok = ok and st.wave_left == 0
	for s: GameState.Struct in st.structs:
		if s.kind == "camp_watch" and _watch_defender(st, s) != null:
			ok = false
	st.night_time = Defs.NIGHT_MIN
	sim._tick_phase(Defs.TICK)
	var fresh := 0
	for s: GameState.Struct in st.structs:
		if s.kind == "camp_watch" and _watch_defender(st, s) != null:
			fresh += 1
	h.pos = Vector3.ZERO
	var march: Array[GameState.Enemy] = []
	for base: Dictionary in Defs.BASES:
		march.append(sim.spawn_enemy("orc", base["gate"]))
	for step in ceili(4.0 / Defs.TICK):
		sim.tick(Defs.TICK)
	var out := 0
	for i in march.size():
		var gate: Vector3 = Defs.BASES[i]["gate"]
		if _xy(march[i].pos, Vector3.ZERO) < gate.length() - 5.0:
			out += 1
	print("  перестрелки с дозором ", duels, " смена на рассвете ", fresh, " выходы ", out, " генератор, ночь и пауза ", ok)
	return ok and duels == [2, 2, 2, 2] and fresh == 8 and out == 4


## Разрушенный дозор (в том числе недострой) не возникает по щелчку на том же месте.
func _camp_watch_rebuild() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tower := _camp_of(st, 0, "camp_watch")
	sim._camp_finish(tower)
	sim._damage_struct(tower, tower.max_hp, tower.pos)
	var ok := _watch_defender(st, tower) == null
	st.base_stock[0] = {"wood": 500, "stone": 500, "iron": 0}
	sim._camp_raise(Defs.TICK)
	ok = ok and tower.hp == 0.0
	for s: GameState.Struct in st.structs:
		if s.camp == 0 and s != tower:
			_camp_up(s)
	st.phase = "night"
	st.night_time = Defs.NIGHT_MIN
	st.base_stock[0] = Defs.STRUCT["camp_watch"]["cost"].duplicate()
	sim._tick_phase(Defs.TICK)
	ok = ok and not tower.alive()
	sim._camp_raise(Defs.TICK)
	ok = ok and sim._camp_raising(tower) and not tower.blocks and int(st.base_stock[0]["wood"]) == 0 and int(st.base_stock[0]["stone"]) == 0
	sim._damage_struct(tower, tower.max_hp, tower.pos)
	st.base_stock[0] = Defs.STRUCT["camp_watch"]["cost"].duplicate()
	sim._camp_raise(Defs.TICK)
	ok = ok and tower.hp == 0.0 and int(st.base_stock[0]["wood"]) > 0
	st.day += 1
	sim._camp_raise(Defs.TICK)
	sim._camp_raise(Defs.CAMP_RAISE_SEC)
	print("  повторная стройка дозора за склад ", ok, " готова ", tower.alive())
	return ok and tower.alive() and tower.blocks and _watch_defender(st, tower) != null


## Без окна проверяем сборку фигур и совпадение помоста с ногами дозорного.
func _camp_watch_view() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var game := Game.new()
	var count := 0
	for s: GameState.Struct in st.structs:
		if s.kind != "camp_watch":
			continue
		sim._camp_finish(s)
		var e := _watch_defender(st, s)
		if e == null:
			continue
		var tower := StructView.new()
		tower.setup(s, st, null)
		var model := game._enemy_model(e)
		var unit := game._make_enemy(e, model)
		var deck := false
		for part in tower._static.get_children():
			if part is MeshInstance3D and part.mesh is BoxMesh:
				var top: float = tower.position.y + part.position.y + part.mesh.size.y * 0.5
				if absf(top - unit.position.y) < 0.01:
					deck = true
		if deck and Models.has(model) and unit.player != null and _xy(unit.position, tower.position) < 0.01:
			count += 1
		tower.free()
	game.free()
	print("  фигуры на настилах ", count)
	return count == 8 and Models.has("camp_watch")


## Дальний пояс поля не пустой: деревья, валуны, кусты и залежи всех трёх видов.
## Полоса от ворот баз к замку свободна, от каждых ворот есть путь, зерно даёт тот же пояс.
func _map_belt() -> bool:
	var ok := true
	var bits: Array[String] = []
	for seed in [7, 11]:
		var map := WorldMap.new(seed)
		var count := {"tree": 0, "rock": 0, "stone": 0, "iron": 0, "crystal": 0}
		var on_lane := 0
		for raw in map.nodes:
			var n: Dictionary = raw
			var p: Vector3 = n["pos"]
			if maxf(absf(p.x), absf(p.z)) <= 86.0:
				continue
			var kind := String(n["kind"])
			if count.has(kind):
				count[kind] = int(count[kind]) + 1
			if _near_base_lane(p, 8.0):
				on_lane += 1
		var bushes := 0
		for raw in map.decor:
			var d: Dictionary = raw
			var p: Vector3 = d["pos"]
			if String(d["model"]).begins_with("bush") and maxf(absf(p.x), absf(p.z)) > 86.0:
				bushes += 1
		var again := WorldMap.new(seed)
		var same := again.nodes.size() == map.nodes.size()
		for i in mini(again.nodes.size(), map.nodes.size()):
			var a: Vector3 = map.nodes[i]["pos"]
			var b: Vector3 = again.nodes[i]["pos"]
			if a.distance_to(b) > 0.01:
				same = false
				break
		var st := GameState.new(map)
		var sim := Sim.new(st, seed)
		var paths := 0
		for raw in Defs.BASES:
			var base: Dictionary = raw
			var gate: Vector3 = base["gate"]
			if sim._field[WorldMap.cell_of(gate.x, gate.z)] < Sim.INF:
				paths += 1
		bits.append("зерно %d: деревьев %d валунов %d кустов %d, камень %d железо %d кристаллы %d, на полосе %d, пути %d/4, то же %s" % [seed, count["tree"], count["rock"], bushes, count["stone"], count["iron"], count["crystal"], on_lane, paths, same])
		ok = ok and int(count["tree"]) >= 400 and int(count["rock"]) >= 250 and bushes >= 400
		ok = ok and int(count["stone"]) >= 15 and int(count["iron"]) >= 9 and int(count["crystal"]) >= 4
		ok = ok and on_lane == 0 and paths == 4 and same
	print("  дальний пояс: %s" % " | ".join(bits))
	return ok


func _near_base_lane(p: Vector3, width: float) -> bool:
	for raw in Defs.BASES:
		var base: Dictionary = raw
		var gate: Vector3 = base["gate"]
		var a := Vector2(gate.x, gate.z)
		var t := clampf(Vector2(p.x, p.z).dot(a) / a.length_squared(), 0.0, 1.0)
		if Vector2(p.x, p.z).distance_to(a * t) < width:
			return true
	return false


## Водяные мельницы: три штуки на южном берегу, над водой, в стороне от мостов,
## брода и баз; зерно даёт те же места.
func _map_mills() -> bool:
	var ok := true
	var bits: Array[String] = []
	for seed in [7, 11]:
		var map := WorldMap.new(seed)
		var mills: Array = []
		for raw in map.decor:
			var d: Dictionary = raw
			if String(d["model"]) == "mill":
				mills.append(d)
		var placed := mills.size() == 3
		var clear := true
		for raw in mills:
			var d: Dictionary = raw
			var p: Vector3 = d["pos"]
			if absf(p.z - (WorldMap.river_z(p.x) + 5.0)) > 0.01 or absf(p.y - (WorldMap.WATER_Y + 1.35)) > 0.01:
				placed = false
			if absf(p.x - WorldMap.FORD_X) < 16.0:
				clear = false
			for bx in WorldMap.BRIDGE_X:
				if absf(p.x - bx) < 16.0:
					clear = false
			for s in Defs.SPAWNS:
				if Vector2(p.x - s.x, p.z - s.z).length() < 26.0:
					clear = false
		var again := WorldMap.new(seed)
		var same := true
		var second := 0
		for raw in again.decor:
			var d: Dictionary = raw
			if String(d["model"]) == "mill":
				second += 1
				if second <= mills.size():
					var a: Vector3 = mills[second - 1]["pos"]
					if a.distance_to(d["pos"]) > 0.01:
						same = false
		same = same and second == mills.size()
		bits.append("зерно %d: %d, место %s, чисто %s, то же %s" % [seed, mills.size(), placed, clear, same])
		ok = ok and placed and clear and same
	print("  мельницы: %s" % " | ".join(bits))
	return ok


## Удар по залежи пересчитывает маску преград только вокруг неё. Итог тот же, что у полной пересборки.
## То же правило у маски «в центре клетки герой задевает круг» — ею пользуются пути своих.
func _node_block_local() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var changed := 0
	for _i in 600:
		var n: GameState.ResNode = st.nodes[rng.randi() % st.nodes.size()]
		var left := 0 if rng.randf() < 0.6 else int(Defs.NODES[n.kind]["hits"])
		if left != n.left:
			changed += 1
		st.apply(["node", n.id, left])
	var local := st.node_block.duplicate()
	var local_fit := st.node_fit.duplicate()
	st._rebuild_node_block()
	var diff := 0
	var diff_fit := 0
	for c in local.size():
		if local[c] != st.node_block[c]:
			diff += 1
		if local_fit[c] != st.node_fit[c]:
			diff_fit += 1
	print("  маска залежей: изменено %d, расхождений с полной пересборкой %d, по плечу %d" % [changed, diff, diff_fit])
	return changed > 100 and diff == 0 and diff_fit == 0


## Хутора в дальнем поясе: домики-укрытия всех видов, утварь двора рядом, полосы баз
## свободны, пути от ворот открыты, зерно даёт те же хутора.
func _map_homesteads() -> bool:
	var ok := true
	var bits: Array[String] = []
	for seed in [7, 11, 13]:
		var map := WorldMap.new(seed)
		var houses := 0
		var kinds := {}
		var on_lane := 0
		var outside := 0
		var first := Vector3.ZERO
		for raw in map.nodes:
			var n: Dictionary = raw
			var kind := String(n["kind"])
			if not _is_homestead_kind(kind):
				continue
			var p: Vector3 = n["pos"]
			if houses == 0:
				first = p
			houses += 1
			kinds[kind] = true
			if maxf(absf(p.x), absf(p.z)) <= 86.0:
				outside += 1
			if _near_base_lane(p, 8.0):
				on_lane += 1
		var props := 0
		for raw in map.decor:
			var d: Dictionary = raw
			var p: Vector3 = d["pos"]
			var model := String(d["model"])
			if (model == "fence_jug" or model == "sack_pile" or model == "trash_heap") and maxf(absf(p.x), absf(p.z)) > 86.0:
				props += 1
		var st := GameState.new(map)
		var sim := Sim.new(st, seed)
		var paths := 0
		for raw_b in Defs.BASES:
			var base: Dictionary = raw_b
			var gate: Vector3 = base["gate"]
			if sim._field[WorldMap.cell_of(gate.x, gate.z)] < Sim.INF:
				paths += 1
		var again := WorldMap.new(seed)
		var same := again.nodes.size() == map.nodes.size()
		for i in mini(again.nodes.size(), map.nodes.size()):
			var a: Vector3 = map.nodes[i]["pos"]
			var b: Vector3 = again.nodes[i]["pos"]
			if a.distance_to(b) > 0.01:
				same = false
				break
		bits.append("зерно %d: домиков %d видов %d утварь %d, вне пояса %d на полосе %d, пути %d/4, то же %s, первый (%.0f, %.0f)" % [seed, houses, kinds.size(), props, outside, on_lane, paths, same, first.x, first.z])
		ok = ok and houses >= 5 and kinds.size() >= 2 and props >= 8 and outside == 0 and on_lane == 0 and paths == 4 and same
	print("  хутора: %s" % " | ".join(bits))
	return ok


func _is_homestead_kind(kind: String) -> bool:
	return kind == "izba" or kind == "shed" or kind == "barn" or kind == "cottage" or kind == "smokehouse" or kind == "granary"


## Домик хутора разбирается мечом: каждый удар даёт и дерево, и камень, остаток
## падает до нуля, клетка освобождается.
func _house_dismantle() -> bool:
	return _dismantle_one_house(["izba", "shed", "barn"])


## Новые домики хутора (cottage/smokehouse/granary) разбираются так же.
func _world_life_house() -> bool:
	return _dismantle_one_house(["cottage", "smokehouse", "granary"])


func _dismantle_one_house(want: Array) -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var node: GameState.ResNode = null
	for n in st.nodes:
		if String(n.kind) in want:
			node = n
			break
	if node == null:
		# На зерне 7 нового вида может не быть — перебираем несколько зёрен.
		for seed in [11, 13, 17, 19, 23]:
			st = GameState.new(WorldMap.new(seed))
			sim = Sim.new(st, seed)
			for n in st.nodes:
				if String(n.kind) in want:
					node = n
					break
			if node != null:
				break
	if node == null:
		print("  разбор домика: вид из %s не найден" % str(want))
		return false
	for n in st.nodes:
		if n != node and n.pos.distance_to(node.pos) < 8.0:
			n.left = 0
	st._rebuild_node_block()
	var info: Dictionary = Defs.NODES[node.kind]
	var hits := int(info["hits"])
	var h: GameState.Hero = sim.add_hero(1)
	var side := node.pos + Vector3(float(info["r"]) + 1.0, 0, 0)
	h.pos = Vector3(side.x, st.ground(side.x, side.z), side.z)
	var face := Vector3(node.pos.x - h.pos.x, 0.0, node.pos.z - h.pos.z)
	var cell := WorldMap.cell_of(node.pos.x, node.pos.z)
	var blocked_before := st.node_blocks(cell)
	var swings := 0
	while node.left > 0 and swings < hits + 4:
		swings += 1
		h.attack_cd = 0.0
		sim.command(1, ["atk", face])
		for _i in 20:
			_step_sim(sim)
	var wood := int(h.carry.get("wood", 0))
	var stone := int(h.carry.get("stone", 0))
	var want_wood := hits * int(info["gain"])
	var want_stone := hits * int(info["gain2"])
	print("  разбор домика: %s, ударов %d/%d, дерево %d/%d камень %d/%d, клетка %s → %s" % [node.kind, swings, hits, wood, want_wood, stone, want_stone, blocked_before, st.node_blocks(cell)])
	return node.left == 0 and wood == want_wood and stone == want_stone and blocked_before and not st.node_blocks(cell)


## Новые деревья/кусты/домики в россыпи пояса и не на дороге, броде, мосту.
func _world_life_scatter() -> bool:
	var new_trees := {"tree_willow": true, "tree_apple": true, "tree_pine_bent": true}
	var new_bushes := {"bush_raspberry": true, "bush_juniper": true}
	var new_houses := {"cottage": true, "smokehouse": true, "granary": true}
	var ok := true
	var bits: Array[String] = []
	for seed in [7, 11, 13]:
		var map := WorldMap.new(seed)
		var trees := 0
		var bushes := 0
		var houses := 0
		var bad := 0
		for raw in map.nodes:
			var n: Dictionary = raw
			var model := String(n["model"])
			var kind := String(n["kind"])
			var p: Vector3 = n["pos"]
			var hit := new_trees.has(model) or new_houses.has(kind)
			if new_trees.has(model):
				trees += 1
			if new_houses.has(kind):
				houses += 1
			if hit and _on_road_ford_bridge(p.x, p.z):
				bad += 1
		for raw in map.decor:
			var d: Dictionary = raw
			var model := String(d["model"])
			var p: Vector3 = d["pos"]
			if new_bushes.has(model):
				bushes += 1
				if _on_road_ford_bridge(p.x, p.z):
					bad += 1
		bits.append("зерно %d: деревья %d кусты %d домики %d на дороге/броде/мосту %d" % [seed, trees, bushes, houses, bad])
		ok = ok and trees >= 3 and bushes >= 3 and houses >= 1 and bad == 0
	print("  россыпь жизни: %s" % " | ".join(bits))
	return ok


func _on_road_ford_bridge(x: float, z: float) -> bool:
	if WorldMap.road_mask(x, z) > 0.05:
		return true
	# Брод и мосты — по константам карты, без новой сборки.
	if absf(x - WorldMap.FORD_X) < 8.0 and absf(z - WorldMap.river_z(x)) < 10.0:
		return true
	for bx in WorldMap.BRIDGE_X:
		if absf(x - bx) < 5.0 and absf(z - WorldMap.river_z(bx)) < 10.0:
			return true
	return false


## Лилии/камыш/лотос на воде есть и клетку непроходимой не делают.
func _world_life_water() -> bool:
	var ok := true
	var bits: Array[String] = []
	for seed in [7, 11]:
		var map := WorldMap.new(seed)
		var st := GameState.new(map)
		var plants := 0
		var blocked := 0
		var on_ford := 0
		var on_bridge := 0
		for raw in map.decor:
			var d: Dictionary = raw
			var model := String(d["model"])
			if model != "reed" and model != "lily_pad" and model != "lotus":
				continue
			plants += 1
			var p: Vector3 = d["pos"]
			var cell := WorldMap.cell_of(p.x, p.z)
			var kind := int(map.cells[cell])
			if kind == WorldMap.FORD:
				on_ford += 1
			for bx in WorldMap.BRIDGE_X:
				if absf(p.x - bx) < 6.0 and absf(p.z - map.river_z(bx)) < 10.0:
					on_bridge += 1
			# Декор воды не преграда: клетка WATER проходима по мосту, сама по себе —
			# hero_can_enter ложь из‑за воды, но node_blocks должен быть ложь.
			if st.node_blocks(cell):
				blocked += 1
		bits.append("зерно %d: растений %d, block %d, брод %d, мост %d" % [seed, plants, blocked, on_ford, on_bridge])
		ok = ok and plants >= 20 and blocked == 0 and on_ford == 0 and on_bridge == 0
	print("  вода жизнь: %s" % " | ".join(bits))
	return ok


const FOREST_NEEDLES := ["tree_pine_high", "tree_fir_a", "tree_fir_b", "tree_spruce_a", "tree_spruce_b"]
const FOREST_OAKS := ["tree_oak_old", "tree_oak_grand"]


func _forest_species() -> bool:
	var ok := true
	for seed in [7, 19]:
		var map := WorldMap.new(seed)
		var total := 0
		var needles := 0
		var oaks := 0
		var seen := {}
		for n: Dictionary in map.nodes:
			if n["kind"] != "tree":
				continue
			total += 1
			var model := String(n["model"])
			seen[model] = true
			if model.begins_with("tree_pine") or model in FOREST_NEEDLES:
				needles += 1
			if model in FOREST_OAKS:
				oaks += 1
			if model in FOREST_NEEDLES or model in FOREST_OAKS:
				var pos: Vector3 = n["pos"]
				ok = ok and not _on_road_ford_bridge(pos.x, pos.z)
		print("  породы %d: деревьев %d, хвойных %d, крупных дубов %d" % [seed, total, needles, oaks])
		ok = ok and seen.has_all(FOREST_NEEDLES + FOREST_OAKS) and needles >= total * 0.45 and oaks >= total * 0.08
	var amb := Ambient.new()
	amb._st = GameState.new(WorldMap.new(7))
	amb._st.nodes.clear()
	for i in Ambient.FOREST_MIN:
		var tree := GameState.ResNode.new()
		tree.kind = "tree"
		tree.left = 1
		amb._st.nodes.append(tree)
	for model in FOREST_NEEDLES + FOREST_OAKS:
		for tree in amb._st.nodes:
			tree.model = model
		var bed := amb._forest_kind(0.0, 0.0)
		if bed != ("pine" if model in FOREST_NEEDLES else "leaf"):
			print("  неверный шум леса для %s: %s" % [model, bed])
			ok = false
	amb.free()
	return ok


# Во время _initialize узлы ещё вне сцены. Привязанная к узлу анимация не идёт,
# а настоящим частицам нужен таймер сцены.
class FallView extends NatureView:
	var stepper: Tween

	func _fall_tween(_tree: MeshInstance3D) -> Tween:
		return stepper


class FallFx extends Fx:
	var dust := PackedVector3Array()

	func puff(pos: Vector3, _color: Color, _amount: int, _radius: float, _life: float) -> void:
		dust.append(pos)


## Крутим анимацию вручную без кадров. Пыль должна появиться у кроны на склоне,
## ствол после отдачи лежит отдельно, пень соответствует срезу.
func _forest_fall() -> bool:
	var map := WorldMap.new(7)
	map.nodes.clear()
	map.decor.clear()
	for i in map.heights.size():
		map.heights[i] = (float(i % WorldMap.N) - Defs.HALF) * 0.2
	var models := WorldMap.CONIFERS + WorldMap.BROADLEAVES + ["tree_dead", "tree_thin_a", "tree_thin_b"]
	for model: String in models:
		var kind := "tree_thin" if model.begins_with("tree_thin") else "tree"
		map.nodes.append({"kind": kind, "model": model, "pos": Vector3.ZERO,
			"yaw": map.nodes.size() * 0.62, "scale": 1.15, "left": 1})
	var st := GameState.new(map)
	var view := FallView.new()
	var fx := FallFx.new()
	view.add_child(fx)
	view.build(st, fx)
	var sap := st.nodes.size()
	st.apply(["sprout", sap, "tree_birch", 0.0, 0.0, 1.3, Defs.SAPLING_SCALE, 1, "sapling", 2])
	view._sync_planted()
	st.apply(["sprout", sap, "tree_birch", 0.0, 0.0, 1.3, Defs.PLANTED_SCALE, 5, "tree", 0])
	view._sync_planted()
	var ok := true
	for n in st.nodes:
		var before := view.get_child_count()
		var tw := create_tween()
		view.stepper = tw
		var dust := fx.dust.size()
		n.left = 0
		view.node_changed(n.id, true)
		if view.get_child_count() != before + 2:
			print("  нет падения ", n.model)
			ok = false
			continue
		var stump := view.get_child(before) as Node3D
		var tree := view.get_child(before + 1) as MeshInstance3D
		var cut := is_equal_approx(tree.position.y, stump.scale.y * 0.5)
		var small := n.kind != "tree_thin" or stump.scale.x < n.scale * 0.4
		for i in 100:
			tw.custom_step(0.02)
			if fx.dust.size() > dust:
				break
		var tilt := tree.basis.y.y
		tw.custom_step(0.1)
		var bounce := tree.basis.y.y > tilt
		tw.custom_step(0.3)
		var landed := fx.dust.size() == dust + 1
		if landed:
			var p := fx.dust[dust]
			var gap := INF
			for i in tree.mesh.get_surface_count():
				var verts: PackedVector3Array = tree.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
				for v in verts:
					gap = minf(gap, (tree.transform * v).distance_to(p))
			landed = gap < 0.1 and p.distance_to(n.pos) > 1.0 and absf(p.y - st.ground(p.x, p.z)) < 0.01
		var shift := tree.position - stump.position
		var detached := Vector2(shift.x, shift.z).length() > 0.38 * stump.scale.x
		tw.custom_step(3.0)
		if not (cut and small and landed and bounce and detached and tree.is_queued_for_deletion()):
			print("  %s: спил %s размер %s пыль %s отдача %s сход %s" % [n.model, cut, small, landed, bounce, detached])
			ok = false
	ok = ok and not view._shoots.has(sap)
	print("  падение: моделей %d, включая подлесок и выросший саженец, итог %s" % [st.nodes.size(), ok])
	view.free()
	return ok


## Смесь от зерна: на севере больше хвои, на востоке — листвы (счётчики видов).
func _world_life_mix() -> bool:
	var pine_names := {"tree_pine_a": true, "tree_pine_b": true, "tree_pine_c": true, "tree_pine_bent": true}
	for model in FOREST_NEEDLES:
		pine_names[model] = true
	var leaf_names := {"tree_oak_a": true, "tree_oak_b": true, "tree_oak_c": true, "tree_birch": true, "tree_willow": true, "tree_apple": true}
	for model in FOREST_OAKS:
		leaf_names[model] = true
	var bits: Array[String] = []
	var ok := true
	for seed in [7, 19]:
		var map := WorldMap.new(seed)
		var north_pine := 0
		var north_leaf := 0
		var east_pine := 0
		var east_leaf := 0
		for raw in map.nodes:
			var n: Dictionary = raw
			if String(n["kind"]) != "tree":
				continue
			var model := String(n["model"])
			var p: Vector3 = n["pos"]
			var is_pine := pine_names.has(model)
			var is_leaf := leaf_names.has(model)
			if p.z < -60.0:
				if is_pine:
					north_pine += 1
				if is_leaf:
					north_leaf += 1
			if p.x > 60.0:
				if is_pine:
					east_pine += 1
				if is_leaf:
					east_leaf += 1
		var north_ok := north_pine > north_leaf
		var east_ok := east_leaf > east_pine
		bits.append("зерно %d: север хвоя/листва %d/%d %s, восток %d/%d %s" % [seed, north_pine, north_leaf, north_ok, east_leaf, east_pine, east_ok])
		ok = ok and north_ok and east_ok and (north_pine + north_leaf) >= 10 and (east_pine + east_leaf) >= 10
	print("  смесь леса: %s" % " | ".join(bits))
	return ok


## Рельеф пояса: есть мягкий перепад высот, овраг ниже плеч, а пути от ворот баз
## и от входов волн открыты — высоты проходимость не меняют.
func _belt_heights() -> bool:
	var ok := true
	var bits: Array[String] = []
	for seed in [7, 11, 13]:
		var map := WorldMap.new(seed)
		var lo := 1.0e9
		var hi := -1.0e9
		for gx in range(-160, 161, 8):
			for gz in range(-160, 161, 8):
				var x := float(gx)
				var z := float(gz)
				if maxf(absf(x), absf(z)) < 100.0:
					continue
				if WorldMap.road_mask(x, z) > 0.05 or absf(z - WorldMap.river_z(x)) < 12.0:
					continue
				var v := map.height(x, z)
				lo = minf(lo, v)
				hi = maxf(hi, v)
		var spread := hi - lo
		# Точки первого оврага WorldMap.RAVINES продублированы: так проверка собирается
		# и на старом коде (где оврагов нет) и честно падает, а не ломает компиляцию.
		var a := Vector2(120, 95)
		var b := Vector2(150, 60)
		var mid := (a + b) * 0.5
		var w := 7.0
		var side := Vector2(-(b - a).y, (b - a).x).normalized() * (w + 6.0)
		# Плечи: по обе стороны в середине и в четвертях ложа. Среднее по плечам,
		# не минимум: один случайный холм шума не должен решать проверку.
		var floor_h := map.height(mid.x, mid.y)
		var rims := 0.0
		for t: float in [-0.25, 0.0, 0.25]:
			var c: Vector2 = mid + (b - a) * t
			rims += map.height(c.x + side.x, c.y + side.y)
			rims += map.height(c.x - side.x, c.y - side.y)
		var dip := rims / 6.0 - floor_h
		var st := GameState.new(map)
		var sim := Sim.new(st, seed)
		var paths := 0
		for raw_b in Defs.BASES:
			var base: Dictionary = raw_b
			var gate: Vector3 = base["gate"]
			if sim._field[WorldMap.cell_of(gate.x, gate.z)] < Sim.INF:
				paths += 1
		for raw_s in Defs.SPAWNS:
			var sp: Vector3 = raw_s
			if sim._field[WorldMap.cell_of(sp.x, sp.z)] < Sim.INF:
				paths += 1
		bits.append("зерно %d: разброс %.1f м, овраг %.1f м ниже плеч, пути %d/9" % [seed, spread, dip, paths])
		ok = ok and spread > 2.0 and dip > 1.5 and paths == 9
	print("  высоты пояса: %s" % " | ".join(bits))
	return ok


## Место розжига всегда на земле. Настенные огни считаем отдельно от жаровен у ног.
func _torch_zones(st: GameState) -> Vector3i:
	var n := Vector3i.ZERO
	for i in st.torch_lit.size():
		if st.torch_lit[i] == 0:
			continue
		var p := st.torch_pos(i)
		if maxf(absf(p.x), absf(p.z)) > Defs.WALL + 1.0:
			n.z += 1
		elif p.y >= Defs.WALL_TOP:
			n.y += 1
		else:
			n.x += 1
	return n


func _torch_rounds() -> bool:
	var ok := true
	for crew in [3, 6]:
		var pack := _worker_world()
		var st: GameState = pack["st"]
		var sim: Sim = pack["sim"]
		if crew == 3:
			sim.fill_hut()
		else:
			sim.fill_hut6()
		st.phase = "night"
		sim._queue.append({"t": 99999.0, "kind": "goblin", "pos": Vector3.ZERO, "lane": 0})
		var mirror := GameState.new(WorldMap.new(7))
		mirror.unpack_full(st.pack_full())
		var early := Vector3i.ZERO
		for k in int(round(30.0 / Defs.TICK)):
			sim.events.clear()
			sim.tick(Defs.TICK)
			for ev: Array in sim.events:
				if ev[0] == "torch" or ev[0] == "torches":
					mirror.apply(ev)
			for u: GameState.Soldier in st.soldiers.values():
				if u.job == "torch":
					var p := st.torch_pos(u.node_id)
					if not st.hero_fits(p.x, p.z) or st.moat_at(WorldMap.cell_of(p.x, p.z)) or p.y != st.ground(p.x, p.z):
						return _worker_fail("  розжиг в преграде " + str(p))
			if k + 1 == int(round(15.0 / Defs.TICK)):
				early = _torch_zones(st)
		var n := _torch_zones(st)
		print("  розжиг, %d работяг, двор/стена/снаружи за 15 с %s, за 30 с %s" % [crew, early, n])
		ok = ok and n.x >= 12 and n.y >= 12 and n.z >= 8 and mirror.torch_lit == st.torch_lit
		for i in st.torch_lit.size():
			if st.torch_lit[i] != 0 and st.torch_pos(i).z < -Defs.WALL - 1.0:
				return _worker_fail("  зажгли снаружи на закрытом севере")
		mirror.unpack_full(st.pack_full())
		ok = ok and mirror.torch_lit == st.torch_lit
		var sight := st.sight_sources(1.0).duplicate()
		sim._douse_castle_torches()
		ok = ok and st.sight_sources(1.0) == sight
	return ok


## Одну чашу выбило воронкой, другая цела, но окружена непроходимыми клетками.
func _torch_access() -> bool:
	var pack := _worker_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	sim.fill_hut()
	var a := st.torch_pos(0)
	var b := st.torch_pos(1)
	var gone := WorldMap.cell_center(WorldMap.cell_of(a.x, a.z))
	var cut := WorldMap.cell_center(WorldMap.cell_of(b.x, b.z))
	sim._emit(["crater", gone.x, gone.z, 1.0, Defs.CRATER_DEEP + 1.0])
	for dir in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var p: Vector3 = cut + dir * Defs.CELL
		sim._emit(["crater", p.x, p.z, 1.0, Defs.CRATER_DEEP + 1.0])
	sim._rebuild_fields()
	st.phase = "night"
	sim._queue.append({"t": 99999.0, "kind": "goblin", "pos": Vector3.ZERO, "lane": 0})
	_army_ticks(sim, 55.0)
	var home := 0
	for u in _worker_list(st):
		if u.hidden:
			home += 1
	print("  розжиг, воронка %d, отрезано %d, дома %d" % [st.torch_lit[0], st.torch_lit[1], home])
	return not st.torch_slot_open(0) and st.torch_slot_open(1) and st.torch_lit[0] == 0 and st.torch_lit[1] == 0 and st.any_torch_lit() and home == 3


func _torch_support() -> bool:
	var pack := _worker_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var h: GameState.Hero = pack["hero"]
	st.stock = {"wood": 1000, "stone": 1000, "iron": 100, "crystal": 0}
	sim.open_gate_cuts()
	for s in st.structs:
		if s.kind == "rwall":
			h.pos = s.pos - st._wall_inward(s) * 4.0
			sim.command(h.id, ["use"])
			if not s.alive():
				return false
		elif s.kind == "wall":
			s.tier = 2
	for p in Defs.CASTLE_TORCHES:
		if not st.hero_fits(p.x, p.z) or st.moat_at(WorldMap.cell_of(p.x, p.z)):
			return _worker_fail("  кольцо перекрыло место розжига " + str(p))
	st.phase = "night"
	sim._queue.append({"t": 99999.0, "kind": "goblin", "pos": Vector3.ZERO, "lane": 0})
	_army_ticks(sim, 1.0)
	if st.any_torch_lit():
		return _worker_fail("  огни без работяг")
	sim.fill_hut6()
	_army_ticks(sim, 35.0)
	var upper := 0
	var ring := 0
	var north := 0
	var high := Vector3.ZERO
	for i in st.torch_lit.size():
		if st.torch_lit[i] == 0:
			continue
		var p := st.torch_pos(i)
		if p.z < -Defs.WALL - 1.0:
			north += 1
		if p.y >= Defs.WALL2_TOP:
			high = p
			upper += 1
		# Полка выступает со стены внутрь прохода. Наземные чаши у ворот
		# на середине прохода, на целую клетку ближе к центру замка.
		if maxf(absf(p.x), absf(p.z)) > Defs.RING - Defs.CELL:
			ring += 1
	var ambient := Ambient.new()
	ambient.start(st, h.id, st.phase)
	var sound := ambient._near_at(high)
	for s in st.structs:
		if s.kind in ["wall", "rwall"] or (s.kind == "gate" and s.pos.z < 0.0):
			s.hp = 0.0
			sim._struct_changed(s)
	sim._sync_castle_torches()
	var left := _torch_zones(st)
	var quiet := ambient._near_at(high) != "amb_torch.mp3"
	ambient.free()
	print("  розжиг, второй ярус %d, кольцо %d, север %d, после разрушения %s" % [upper, ring, north, left])
	return sound == "amb_torch.mp3" and quiet and upper >= 12 and ring == 8 and north >= 2 and left.x > 0 and left.y == 0 and left.z == 2


## Ночные факелы замка: ночью жгут (в т.ч. перед южными воротами), орк снаружи не гасит,
## орк во дворе и удар внутри стен — гаснут; удар снаружи огни не тушит; рассвет гасит.
func _castle_torches() -> bool:
	var pack := _worker_world()
	var hut: GameState.Struct = pack["hut"]
	if hut == null:
		print("  факелы замка: нет хижины")
		return false
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	sim.fill_hut()
	# Северные слоты: без ворот закрыты, после прорубки — открыты.
	var north_i := -1
	for i in Defs.CASTLE_TORCHES.size():
		var p: Vector3 = Defs.CASTLE_TORCHES[i]
		if p.z < -Defs.WALL:
			north_i = i
			break
	var north_shut := north_i >= 0 and not st.torch_slot_open(north_i)
	sim.open_gate_cuts()
	var north_open := north_i >= 0 and st.torch_slot_open(north_i)
	# День: ничего не горит.
	st.phase = "day"
	st.phase_left = 1000.0
	_army_ticks(sim, 2.0)
	var day_lit := st.lit_torch_count()
	# Ночь без врага: зажигают, в том числе слот перед южными воротами.
	st.phase_left = 0.05
	_army_ticks(sim, 0.2)
	sim._queue.clear()
	var drop: Array[int] = []
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if foe.camp < 0:
			drop.append(foe.id)
	for id in drop:
		st.enemies.erase(id)
	sim._queue.append({"t": 99999.0, "kind": "goblin", "pos": Vector3(0.0, 0.0, 120.0), "lane": 0})
	_army_ticks(sim, 55.0)
	var night_lit := st.lit_torch_count()
	var south_lit := st.torch_lit.size() >= 2 and (st.torch_lit[0] != 0 or st.torch_lit[1] != 0)
	# Орк снаружи у створа: дворовые огни не гаснут, работяги выходят дозажечь юг — не все в хижине.
	for i in mini(2, st.torch_lit.size()):
		st.torch_lit[i] = 0
	for u in _worker_list(st):
		u.hidden = false
		u.job = ""
		u.node_id = -1
		u.fix_acc = 0.0
		u.pos = hut.pos + Vector3(2.0, 0.0, 2.0)
	var gate_z := Defs.WALL + 2.0
	sim.spawn_enemy("orc", Vector3(0.0, st.ground(0.0, gate_z), gate_z))
	_army_ticks(sim, 12.0)
	var outside_lit := st.lit_torch_count()
	var outside_hidden := 0
	var outside_alive := _worker_list(st)
	for u2 in outside_alive:
		if bool(u2.hidden) or String(u2.job) == "home":
			outside_hidden += 1
	# Орк во дворе: гаснут и прячутся.
	drop = []
	for e2 in st.enemies.values():
		var foe2: GameState.Enemy = e2
		if foe2.camp < 0:
			drop.append(foe2.id)
	for id2 in drop:
		st.enemies.erase(id2)
	sim.spawn_enemy("orc", Vector3(0.0, st.ground(0.0, 8.0), 8.0))
	_army_ticks(sim, 18.0)
	var breach_lit := st.lit_torch_count()
	var breach_hidden := 0
	var breach_alive := _worker_list(st)
	for u3 in breach_alive:
		if bool(u3.hidden) or String(u3.job) == "home":
			breach_hidden += 1
	# Удар облаком по герою во дворе — гаснут и прячутся (путь _tick_cloud).
	drop = []
	for e3 in st.enemies.values():
		var foe3: GameState.Enemy = e3
		if foe3.camp < 0:
			drop.append(foe3.id)
	for id3 in drop:
		st.enemies.erase(id3)
	sim._torch_hit = false
	for i4 in st.torch_lit.size():
		if st.torch_slot_open(i4):
			st.torch_lit[i4] = 1
	for u4 in _worker_list(st):
		u4.hidden = false
		u4.job = ""
		u4.node_id = -1
		u4.pos = hut.pos + Vector3(2.0, 0.0, 2.0)
	var in_at := Vector3(0.0, st.ground(0.0, 8.0), 8.0)
	hero.pos = in_at
	hero.alive = true
	hero.hp = Defs.HERO_HP
	var cloud_in := sim._shot("cloud", in_at)
	cloud_in.from = in_at
	cloud_in.to = in_at
	cloud_in.pos = in_at
	cloud_in.arc = 0.0
	cloud_in.t = 0.0
	cloud_in.dur = 1.0
	cloud_in.dmg = 20.0
	cloud_in.radius = 4.0
	cloud_in.hang = 1.0
	sim._tick_cloud(cloud_in, 0.25)
	_army_ticks(sim, 10.0)
	var hit_in_lit := st.lit_torch_count()
	var hit_in_hidden := 0
	var hit_in_alive := _worker_list(st)
	for u5 in hit_in_alive:
		if bool(u5.hidden) or String(u5.job) == "home":
			hit_in_hidden += 1
	# Тот же удар снаружи стен — огни не гаснут.
	sim._torch_hit = false
	for i5 in st.torch_lit.size():
		if st.torch_slot_open(i5):
			st.torch_lit[i5] = 1
	var out_at := Vector3(0.0, st.ground(0.0, Defs.WALL + 6.0), Defs.WALL + 6.0)
	hero.pos = out_at
	hero.hp = Defs.HERO_HP
	var cloud_out := sim._shot("cloud", out_at)
	cloud_out.from = out_at
	cloud_out.to = out_at
	cloud_out.pos = out_at
	cloud_out.arc = 0.0
	cloud_out.t = 0.0
	cloud_out.dur = 1.0
	cloud_out.dmg = 20.0
	cloud_out.radius = 4.0
	cloud_out.hang = 1.0
	sim._tick_cloud(cloud_out, 0.25)
	_army_ticks(sim, 2.0)
	var hit_out_lit := st.lit_torch_count()
	# Рассвет: погашены.
	sim._queue.clear()
	drop = []
	for e4 in st.enemies.values():
		var foe4: GameState.Enemy = e4
		if foe4.camp < 0:
			drop.append(foe4.id)
	for id4 in drop:
		st.enemies.erase(id4)
	st.night_time = Defs.NIGHT_MIN
	_army_ticks(sim, 0.5)
	var dawn_lit := st.lit_torch_count()
	print("  факелы замка: день %d, ночь %d (юг %s), снаружи %d (прячутся %d/%d), двор %d (прячутся %d/%d), удар внутри %d (прячутся %d/%d), удар снаружи %d, север %s→%s, рассвет %d" % [
		day_lit, night_lit, str(south_lit), outside_lit, outside_hidden, outside_alive.size(),
		breach_lit, breach_hidden, breach_alive.size(), hit_in_lit, hit_in_hidden, hit_in_alive.size(),
		hit_out_lit, str(north_shut), str(north_open), dawn_lit])
	var ok_day := day_lit == 0
	var ok_night := night_lit > 0 and south_lit
	var ok_out := outside_lit > 0 and outside_alive.size() > 0 and outside_hidden < outside_alive.size()
	var ok_in := breach_lit == 0 and breach_alive.size() > 0 and breach_hidden == breach_alive.size()
	var ok_hit_in := hit_in_lit == 0 and hit_in_alive.size() > 0 and hit_in_hidden == hit_in_alive.size()
	var ok_hit_out := hit_out_lit > 0
	var ok_north := north_shut and north_open
	var ok_dawn := dawn_lit == 0 and st.phase == "day"
	return ok_day and ok_night and ok_out and ok_in and ok_hit_in and ok_hit_out and ok_north and ok_dawn


## Дюжина орков одного направления не сбивается в пачку: медиана до соседа больше
## суммы радиусов, в дуге меча спереди — не больше трёх, таран с линии ворот не сворачивает.
func _wave_spread() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _south_gate(st)
	var orcs: Array[GameState.Enemy] = []
	for i in 12:
		var ox := -8.0 + float(i % 4) * 2.2
		var oz := gate.pos.z + 18.0 + float(int(i / 4)) * 2.4
		var e := sim.spawn_enemy("orc", Vector3(ox, 0.0, oz))
		e.lane = 0
		orcs.append(e)
	var ram := sim.spawn_enemy("ram", Vector3(0.0, 0.0, gate.pos.z + 22.0))
	ram.lane = 0
	var ram_x0 := ram.pos.x
	# Зазор меряем на подходе, пока строй ещё держится (дальше WAVE_FORM_RING от стены).
	var mid := 0.0
	var hit := 0
	var measured := false
	var body := float(Defs.ENEMIES["orc"]["r"]) * 2.0
	for _i in int(32.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		var front_ring := 1.0e9
		var alive_n := 0
		for e: GameState.Enemy in orcs:
			if not e.alive:
				continue
			alive_n += 1
			var ring := maxf(absf(e.pos.x), absf(e.pos.z)) - Defs.WALL
			if ring < front_ring:
				front_ring = ring
		if alive_n < 8:
			continue
		# Пачка уже сблизилась, но ещё не у самой стены.
		if front_ring > Defs.WAVE_FORM_RING + 1.0 and front_ring < 16.0:
			var gaps: Array[float] = []
			for e: GameState.Enemy in orcs:
				if not e.alive:
					continue
				var best := 1.0e9
				for o: GameState.Enemy in orcs:
					if o == e or not o.alive:
						continue
					var dist := Vector2(e.pos.x - o.pos.x, e.pos.z - o.pos.z).length()
					if dist < best:
						best = dist
				gaps.append(best)
			gaps.sort()
			mid = gaps[gaps.size() / 2]
			var tip: GameState.Enemy = null
			for e: GameState.Enemy in orcs:
				if not e.alive:
					continue
				if tip == null or e.pos.z < tip.pos.z:
					tip = e
			var from := Vector3(tip.pos.x, 0.0, tip.pos.z - 1.5)
			var swing := Vector3(0.0, 0.0, 1.0)
			hit = 0
			for e: GameState.Enemy in orcs:
				if not e.alive:
					continue
				var to := Vector3(e.pos.x - from.x, 0.0, e.pos.z - from.z)
				var d := to.length()
				if d - float(Defs.ENEMIES["orc"]["r"]) > Defs.SWORD_RANGE:
					continue
				if d > 0.7 and to.dot(swing) / d < Defs.SWORD_ARC:
					continue
				hit += 1
			measured = true
			break
	var ram_drift := absf(ram.pos.x - ram_x0)
	var ram_ok := ram.alive and ram_drift < 5.0 and absf(ram.pos.x) < 6.0
	var sep_ok := measured and mid > body + 0.25
	print("  подход волны: медиана %.2f (тело %.2f), в дуге %d, таран Δx=%.2f" % [mid, body, hit, ram_drift])
	return sep_ok and hit <= 3 and hit >= 1 and ram_ok


## Крупные (тролль, огр, циклоп — ключ big) на подходе расходятся сбоку шире радиуса
## взрыва катапульты: валун по одному не накрывает центр соседа. Мелочь в том же
## построении держит прежний зазор WAVE_SEP. На старом коде с одним WAVE_SEP огры
## теснятся на ширину тела и проверка падает.
func _big_gap() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _south_gate(st)
	var z0 := gate.pos.z + 35.0
	var catapult_r: float = Defs.WEAPONS["catapult"]["radius"]
	var ogres: Array[GameState.Enemy] = []
	for i in 3:
		var e := sim.spawn_enemy("ogre", Vector3(-2.0 + float(i) * 2.0, 0.0, z0))
		e.lane = 0
		ogres.append(e)
	# Огры медленные: строй собирается не сразу, поэтому минимум меряем по окну,
	# пока все трое на подходе (дальше WAVE_FORM_RING от стены).
	var ogre_min := 1.0e9
	for i in int(9.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if i >= int(5.0 / Defs.TICK):
			ogre_min = minf(ogre_min, _pair_min(ogres))
	for e: GameState.Enemy in ogres:
		sim._forget_enemy(e)
	var goblins: Array[GameState.Enemy] = []
	for i in 3:
		var e := sim.spawn_enemy("goblin", Vector3(-2.0 + float(i) * 2.0, 0.0, z0))
		e.lane = 0
		goblins.append(e)
	var goblin_min := 1.0e9
	for i in int(3.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
		if i >= int(1.0 / Defs.TICK):
			goblin_min = minf(goblin_min, _pair_min(goblins))
	var ogre_ok := ogre_min > catapult_r
	var goblin_ok := goblin_min < 3.5
	print("  зазор крупных: огры мин. %.2f (катапульта %.1f), гоблины мин. %.2f (WAVE_SEP %.1f)" % [ogre_min, catapult_r, goblin_min, Defs.WAVE_SEP])
	return ogre_ok and goblin_ok


## Ближайшая пара из списка: минимум расстояния между центрами.
func _pair_min(list: Array[GameState.Enemy]) -> float:
	var best := 1.0e9
	for i in list.size():
		for j in range(i + 1, list.size()):
			var a: GameState.Enemy = list[i]
			var b: GameState.Enemy = list[j]
			var dist := Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length()
			if dist < best:
				best = dist
	return best


## Кто вырвался вперёд по направлению, придерживает шаг, пока хвост далеко;
## когда хвост рядом — снова почти на полной скорости. Разрыв при этом сокращается.
func _wave_pace() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _south_gate(st)
	var z0 := gate.pos.z + 30.0
	var front := sim.spawn_enemy("orc", Vector3(0.0, 0.0, z0))
	var rear := sim.spawn_enemy("orc", Vector3(0.0, 0.0, z0 + 10.0))
	front.lane = 0
	rear.lane = 0
	var speed: float = Defs.ENEMIES["orc"]["speed"]
	var gap0 := Vector2(front.pos.x - rear.pos.x, front.pos.z - rear.pos.z).length()
	var front0 := front.pos
	var t_lead := 2.0
	for _i in int(t_lead / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	var moved_lead := Vector2(front.pos.x - front0.x, front.pos.z - front0.z).length()
	var gap1 := Vector2(front.pos.x - rear.pos.x, front.pos.z - rear.pos.z).length()
	var full := speed * t_lead
	var slowed := moved_lead < full * 0.72 and gap1 < gap0 - 0.8
	# Хвост рядом: передний почти не режет скорость.
	front.pos = Vector3(0.0, st.ground(0.0, z0 - 4.0), z0 - 4.0)
	rear.pos = Vector3(0.0, st.ground(0.0, z0 - 2.0), z0 - 2.0)
	front0 = front.pos
	var t_near := 1.5
	for _i in int(t_near / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	var moved_near := Vector2(front.pos.x - front0.x, front.pos.z - front0.z).length()
	var full_near := speed * t_near
	var free := moved_near > full_near * 0.72
	print("  темп волны: впереди %.2f/%.2f м, разрыв %.2f→%.2f, рядом %.2f/%.2f м" % [moved_lead, full, gap0, gap1, moved_near, full_near])
	return slowed and free


## Две перемешанные колонны. На время сверки с прямым перебором замах удерживает всех на месте.
func _wave_pace_index() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.enemies.clear()
	var wave: Array[GameState.Enemy] = []
	for i in 240:
		var at := Vector3((i % 24 - 12) * 3.25, 0.0, -42.5 - (i / 24) * 4.5)
		var e := _plant(sim, "orc", at)
		e.lane = i % 2
		e.attack_t = 0.0
		# Вперемешку малые и большие разрывы цен, независимо от реки и бродов.
		sim._field[WorldMap.cell_of(at.x, at.z)] = 100 + (i * 17) % 53 + i / 24
		wave.append(e)
	sim.tick(Defs.TICK)
	var misses := 0
	var rad2 := Defs.WAVE_PACE_RAD * Defs.WAVE_PACE_RAD
	for e in wave:
		var my: int = sim._field[WorldMap.cell_of(e.pos.x, e.pos.z)]
		var tail := my
		for other in wave:
			if other == e or other.lane != e.lane:
				continue
			var dx := other.pos.x - e.pos.x
			var dz := other.pos.z - e.pos.z
			if dx * dx + dz * dz > rad2:
				continue
			var cost: int = sim._field[WorldMap.cell_of(other.pos.x, other.pos.z)]
			if cost < Sim.INF:
				tail = maxi(tail, cost)
		var lead := float(tail - my) * 0.2
		var expected := lerpf(1.0, Defs.WAVE_PACE_MIN, clampf(lead / Defs.WAVE_PACE_LEAD, 0.0, 1.0))
		if sim._wave_pace_mul(e) != expected:
			misses += 1
	# Проверяем разбиение без часов: плоский список даёт по записи на каждого бойца.
	var groups: int = sim._wave_mates[0].size()
	print("  темп колонн: бойцов %d, групп первого направления %d, расхождений %d" % [wave.size(), groups, misses])
	return misses == 0 and groups > 1 and groups < wave.size() / 2


## Максимум цены в квадрате может лежать за кругом. Сосед ровно на окружности ещё влияет.
func _wave_pace_radius() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.enemies.clear()
	var at := Vector3(-1.0, 0.0, -45.0)
	var edge := at + Vector3(0, 0, -Defs.WAVE_PACE_RAD)
	var front := _plant(sim, "orc", at)
	var rear := _plant(sim, "orc", edge)
	var outside := _plant(sim, "orc", edge + Vector3(-2.0, 0, 0))
	var dead := _plant(sim, "orc", at + Vector3(0, 0, -6.0))
	var cross := _plant(sim, "orc", at + Vector3(0, 0, -10.0))
	var blocked := _plant(sim, "orc", at + Vector3(0, 0, -14.0))
	for e: GameState.Enemy in st.enemies.values():
		e.lane = 0
		e.attack_t = 0.0
		sim._field[WorldMap.cell_of(e.pos.x, e.pos.z)] = 200
	dead.alive = false
	cross.lane = 1
	sim._field[WorldMap.cell_of(blocked.pos.x, blocked.pos.z)] = Sim.INF
	sim._field[WorldMap.cell_of(at.x, at.z)] = 100
	sim._field[WorldMap.cell_of(edge.x, edge.z)] = 120
	sim.tick(Defs.TICK)
	rear.pos = outside.pos
	var boundary := sim._wave_pace_mul(front)
	sim.tick(Defs.TICK)
	var clear := sim._wave_pace_mul(front)
	print("  темп на окружности %.3f, за ней %.3f" % [boundary, clear])
	return boundary == lerpf(1.0, Defs.WAVE_PACE_MIN, 4.0 / Defs.WAVE_PACE_LEAD) and clear == 1.0


## Колокол один раз, когда дневной остаток пересекает порог. Рог через порог — тоже ровно один.
func _bell_once() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	st.phase = "day"
	st.day = 1
	st.phase_left = Defs.BELL_BEFORE + 0.4
	sim.events.clear()
	var bells := 0
	for _i in int(3.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		for ev in sim.events:
			if ev[0] == "fx" and String(ev[1]) == "bell":
				bells += 1
		sim.events.clear()
	var cross_ok := bells == 1
	# Рог перепрыгивает порог: до звона phase_left ещё выше BELL_BEFORE.
	st.phase = "day"
	st.day = 2
	sim._bell_day = -1
	st.phase_left = Defs.BELL_BEFORE + 12.0
	sim.events.clear()
	sim.command(1, ["horn"])
	bells = 0
	for _j in int(2.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		for ev2 in sim.events:
			if ev2[0] == "fx" and String(ev2[1]) == "bell":
				bells += 1
		sim.events.clear()
	var horn_ok := bells == 1 and st.phase_left <= 6.0
	# Уже звонили в этот день — второй раз после рога не будет.
	st.phase = "day"
	st.day = 3
	sim._bell_day = -1
	st.phase_left = Defs.BELL_BEFORE + 0.3
	sim.events.clear()
	bells = 0
	for _k in int(1.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		for ev3 in sim.events:
			if ev3[0] == "fx" and String(ev3[1]) == "bell":
				bells += 1
		sim.events.clear()
	var first := bells
	st.phase_left = Defs.BELL_BEFORE + 15.0
	sim.command(1, ["horn"])
	for _m in int(1.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		for ev4 in sim.events:
			if ev4[0] == "fx" and String(ev4[1]) == "bell":
				bells += 1
		sim.events.clear()
	var no_double := first == 1 and bells == 1
	print("  колокол: пересечение %d, рог %d, без второго %s" % [1 if cross_ok else bells, 1 if horn_ok else bells, str(no_double)])
	return cross_ok and horn_ok and no_double


## Герой снаружи в начале ночи — цель первых пеших. Герой внутри — волна на замок.
func _wave_tail() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var out := Vector3(Defs.WALL + 10.0, 0.0, 0.0)
	h.pos = Vector3(out.x, st.ground(out.x, out.z), out.z)
	# Свою очередь сразу: иначе натуральный спавн съест слоты хвоста.
	sim._start_night()
	var night_ok := st.phase == "night" and sim._tail_hero == h.id and sim._tail_left == Defs.WAVE_TAIL
	sim._queue.clear()
	# Хвост ближе к герою с востока, остальные южнее к воротам — без общей толпы.
	for i in Defs.WAVE_TAIL:
		sim._queue.append({"t": st.night_time, "kind": "orc", "pos": Vector3(18.0 + float(i) * 2.0, 0.0, Defs.WALL + 28.0), "lane": 0})
	for j in 3:
		sim._queue.append({"t": st.night_time, "kind": "orc", "pos": Vector3(-3.0 + float(j) * 2.0, 0.0, Defs.WALL + 40.0), "lane": 0})
	for _j in 8:
		sim.tick(Defs.TICK)
		sim.events.clear()
	var tagged := 0
	var rest := 0
	var tail_ids: Array[int] = []
	var rest_ids: Array[int] = []
	for e: GameState.Enemy in st.enemies.values():
		# Стоянки диких не в счёт: только штурм этой очереди.
		if not e.alive or e.camp >= 0 or e.kind != "orc":
			continue
		if sim._tail_of.has(e.id):
			tagged += 1
			tail_ids.append(e.id)
		else:
			rest += 1
			rest_ids.append(e.id)
	var tag_ok := night_ok and tagged == Defs.WAVE_TAIL and rest == 3 and sim._tail_left == 0
	# Поле путей успело собраться — иначе и хвост, и замок стоят.
	for _warm in int(2.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	var d_tail0 := 0.0
	var d_hero_rest0 := 0.0
	var d_cast0 := 0.0
	for id in tail_ids:
		var e1: GameState.Enemy = st.enemies[id]
		d_tail0 += Vector2(e1.pos.x - h.pos.x, e1.pos.z - h.pos.z).length()
	for id2 in rest_ids:
		var e2: GameState.Enemy = st.enemies[id2]
		d_hero_rest0 += Vector2(e2.pos.x - h.pos.x, e2.pos.z - h.pos.z).length()
		d_cast0 += Vector2(e2.pos.x, e2.pos.z).length()
	for _k in int(6.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	var d_tail1 := 0.0
	var d_hero_rest1 := 0.0
	var d_cast1 := 0.0
	for id3 in tail_ids:
		var e3: GameState.Enemy = st.enemies[id3]
		if e3.alive:
			d_tail1 += Vector2(e3.pos.x - h.pos.x, e3.pos.z - h.pos.z).length()
	for id4 in rest_ids:
		var e4: GameState.Enemy = st.enemies[id4]
		if e4.alive:
			d_hero_rest1 += Vector2(e4.pos.x - h.pos.x, e4.pos.z - h.pos.z).length()
			d_cast1 += Vector2(e4.pos.x, e4.pos.z).length()
	# Хвост сокращает путь к герою сильнее, чем остальные; остальные — к замку.
	var tail_close := d_tail0 - d_tail1
	var rest_to_hero := d_hero_rest0 - d_hero_rest1
	var rest_to_cast := d_cast0 - d_cast1
	var chase_ok := tag_ok and tail_close > 6.0 and tail_close > rest_to_hero + 3.0 and rest_to_cast > 2.0
	# Герой внутри — хвоста нет, пешие к замку.
	var st2 := GameState.new(WorldMap.new(7))
	var sim2 := Sim.new(st2, 7)
	var h2 := sim2.add_hero(1)
	h2.pos = Vector3(0.0, st2.ground(0.0, 8.0), 8.0)
	sim2._start_night()
	var no_tail := st2.phase == "night" and sim2._tail_hero < 0 and sim2._tail_left == 0
	sim2._queue.clear()
	for i2 in 4:
		sim2._queue.append({"t": st2.night_time, "kind": "orc", "pos": Vector3(float(i2) * 1.5, 0.0, Defs.WALL + 36.0), "lane": 0})
	for _b in 4:
		sim2.tick(Defs.TICK)
		sim2.events.clear()
	var none_tagged := sim2._tail_of.is_empty()
	var r0 := 0.0
	var alive2: Array[GameState.Enemy] = []
	for e6: GameState.Enemy in st2.enemies.values():
		if e6.alive and e6.camp < 0 and e6.kind == "orc":
			alive2.append(e6)
			r0 += Vector2(e6.pos.x, e6.pos.z).length()
	for _c in int(4.0 / Defs.TICK):
		sim2.tick(Defs.TICK)
		sim2.events.clear()
	var r1 := 0.0
	for e7 in alive2:
		if e7.alive:
			r1 += Vector2(e7.pos.x, e7.pos.z).length()
	var castle_ok := no_tail and none_tagged and alive2.size() >= 3 and r1 < r0 - 2.0
	print("  хвост: снаружи тег %d/%d погоня %s, внутри нет %s к замку %s" % [
		tagged, Defs.WAVE_TAIL, str(chase_ok), str(no_tail and none_tagged), str(castle_ok)])
	return chase_ok and castle_ok


## Зерно 7, юго-восточная башня. Герой в её закрытой клетке: зомби её не ломает и в неё не входит.
## Двое лучников стоят вплотную: их тела гасят и шаг к герою, и слабый боковой сдвиг.
## Обход уводит зомби вдоль стены. Рыцарь, огр и таран у ворот по-прежнему бьют створку.
func _zombie_tower() -> bool:
	var moved := _zombie_tower_shift()
	var gate := _gate_still_struck()
	print("  зомби у башни: вбок %.2f м, ворота −%.0f" % [moved, gate])
	return moved > 1.0 and gate > 0.0


## Насколько зомби сдвинулся поперёк подхода к башне. Вперёд, в героя, это не обход.
func _zombie_tower_shift() -> float:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var tower := _struct_near(st, "tower", Vector3(Defs.WALL, 0.0, Defs.WALL))
	if tower == null:
		print("  зомби у башни: башни нет")
		return 0.0
	var inside := sim.add_hero(1)
	var hz := tower.pos.z + 2.85
	inside.pos = Vector3(tower.pos.x, st.ground(tower.pos.x, hz), hz)
	inside.hp = 100000.0
	var hc := WorldMap.cell_of(inside.pos.x, inside.pos.z)
	var hs := st.struct_at(hc)
	if hs == null or hs.kind != "tower" or hs.breakable() or sim._enemy_can_enter(hc, false):
		print("  зомби у башни: цель не закрытая башня")
		return 0.0
	# Равновесие старого шага: v = dir + 1.3*push, затем единичный боковой.
	# (gap − dd) / gap = 1/1.3 гасит и подход к герою, и этот боковой.
	var z := _plant(sim, "zombie", Vector3(tower.pos.x, 0.0, tower.pos.z + 5.75))
	var gap := float(Defs.ENEMIES["zombie"]["r"]) + float(Defs.ENEMIES["skel_archer"]["r"])
	var dd := gap * (1.0 - 1.0 / 1.3)
	var side_sign := -1.0 if z.id % 2 == 1 else 1.0
	var pins: Array[Vector3] = [
		Vector3(z.pos.x, 0.0, z.pos.z - dd),
		Vector3(z.pos.x + side_sign * dd, 0.0, z.pos.z),
	]
	var line: Array[GameState.Enemy] = []
	for spot in pins:
		line.append(_plant(sim, "skel_archer", spot))
	var x0 := z.pos.x
	var z0 := z.pos.z
	var side := 0.0
	# Лучники в линии огня стоят. Здесь их возвращаем на место каждый тик:
	# иначе они разойдутся друг от друга и перестанут держать зомби.
	for _i in int(4.0 / Defs.TICK):
		inside.hp = 100000.0
		inside.alive = true
		for j in line.size():
			var a: GameState.Enemy = line[j]
			var p: Vector3 = pins[j]
			a.pos = Vector3(p.x, st.ground(p.x, p.z), p.z)
			a.alive = true
			a.hp = 100000.0
		sim.tick(Defs.TICK)
		sim.events.clear()
		side = maxf(side, absf(z.pos.x - x0))
	var left := Vector2(z.pos.x - inside.pos.x, z.pos.z - inside.pos.z).length()
	print("  зомби (%.2f, %.2f) → (%.2f, %.2f), вбок %.2f, до героя %.2f, ударов %d" % [x0, z0, z.pos.x, z.pos.z, side, left, z.act_seq])
	return side


## Урон воротам за несколько секунд. Толпы нет: проверяем, что закрытая ломаемая клетка не стала обходом.
func _gate_still_struck() -> float:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var gate := _of_kind(st, "gate")
	if gate == null:
		return 0.0
	var hp0 := gate.hp
	_plant(sim, "knight", Vector3(-2.2, 0.0, gate.pos.z + 7.0))
	_plant(sim, "ogre", Vector3(0.4, 0.0, gate.pos.z + 8.0))
	_plant(sim, "ram", Vector3(2.4, 0.0, gate.pos.z + 7.0))
	for _i in int(4.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		sim.events.clear()
	return hp0 - gate.hp


## Сверка номера сборки без сети: своя строка совпадает, чужая и пустая — нет.
func _version_gate() -> bool:
	var own := Defs.versions_match(Defs.VERSION, Defs.VERSION)
	var foreign := Defs.versions_match(Defs.VERSION, Defs.VERSION + "-другая")
	var empty_a := Defs.versions_match("", Defs.VERSION)
	var empty_b := Defs.versions_match(Defs.VERSION, "")
	var empty_both := Defs.versions_match("", "")
	var empty: bool = empty_a or empty_b or empty_both
	print("  версия «%s»: своя %s, чужая %s, пустая %s" % [Defs.VERSION, str(own), str(foreign), str(empty)])
	return own and not foreign and not empty


## Куски номера — числа. «0.2» и «0.1.1» новее «0.1», равные и пустая строка — нет.
func _version_newer() -> bool:
	var minor := Defs.version_newer("0.2", "0.1")
	var patch := Defs.version_newer("0.1.1", "0.1")
	var same := Defs.version_newer("0.1", "0.1")
	var older := Defs.version_newer("0.1", "0.2")
	var tail := Defs.version_newer("0.1", "0.1.1")
	var pad := Defs.version_newer("0.1.0", "0.1")
	var ten := Defs.version_newer("0.10", "0.9")
	var empty_r := Defs.version_newer("", "0.1")
	var empty_l := Defs.version_newer("0.1", "")
	var empty_both := Defs.version_newer("", "")
	var empty: bool = empty_r or empty_l or empty_both
	print("  новее: 0.2 %s, 0.1.1 %s, та же %s, старее %s, пустая %s" % [str(minor), str(patch), str(same), str(older), str(empty)])
	return minor and patch and ten and not same and not older and not tail and not pad and not empty


## Текст выкладок без сети: имя из name, не из тега; в вопросе только более новые, сначала свежая.
## В списке версий отмечена та, чей name совпал со строкой сборки. Словарь одной выкладки — не список.
func _release_notes() -> bool:
	var raw := """[
		{"tag_name":"v0.1","name":"0.1","body":"Старое"},
		{"tag_name":"9.9","name":"0.2","body":"Среднее"},
		{"tag_name":"nightly","name":"0.3","body":" Новое "}
	]"""
	var parsed: Dictionary = _GameUpdate.parse_release_list(raw)
	if not bool(parsed.get("ok", false)):
		print("  список не разобран")
		return false
	var got: Variant = parsed.get("items", [])
	if typeof(got) != TYPE_ARRAY:
		print("  в списке не массив")
		return false
	var items: Array = got
	if items.size() != 3:
		print("  выкладок %d" % items.size())
		return false
	var first: Dictionary = items[0]
	if String(first.get("name", "")) != "0.1":
		print("  имя взято не из name: %s" % String(first.get("name", "")))
		return false
	var notes: String = _GameUpdate.notes_newer(items, "0.1")
	var at3 := notes.find("0.3")
	var at2 := notes.find("0.2")
	var newer := at3 != -1 and at2 != -1 and at3 < at2
	newer = newer and notes.find("Новое") != -1 and notes.find("Среднее") != -1
	newer = newer and notes.find("Старое") == -1 and notes.find("✓") == -1
	newer = newer and notes.find("9.9") == -1 and notes.find("nightly") == -1 and notes.find("v0.1") == -1
	var shown: String = _GameUpdate.versions_text(items, "0.2")
	var s3 := shown.find("0.3")
	var s2 := shown.find("✓ 0.2")
	var s1 := shown.find("0.1")
	var marked := s3 != -1 and s2 != -1 and s1 != -1 and s3 < s2 and s2 < s1
	marked = marked and shown.find("Новое") != -1 and shown.find("Среднее") != -1 and shown.find("Старое") != -1
	marked = marked and shown.find("✓ 0.3") == -1 and shown.find("✓ 0.1") == -1
	marked = marked and shown.find("9.9") == -1 and shown.find("nightly") == -1
	var same_num: String = _GameUpdate.versions_text([{"name": "0.1.0", "body": "ноль"}], "0.1")
	var not_same := same_num.find("✓") == -1 and same_num.find("ноль") != -1
	var one: Dictionary = _GameUpdate.parse_release_list("{\"tag_name\":\"build\",\"name\":\"0.9\",\"body\":\"один\"}")
	var junk: Dictionary = _GameUpdate.parse_release_list("это не json")
	var empty: Dictionary = _GameUpdate.parse_release_list("[]")
	var null_body: Dictionary = _GameUpdate.parse_release_list("[{\"name\":\"0.4\",\"tag_name\":\"build\",\"body\":null}]")
	var null_items: Variant = null_body.get("items", [])
	var null_notes := ""
	if bool(null_body.get("ok", false)) and typeof(null_items) == TYPE_ARRAY:
		var rows: Array = null_items
		null_notes = _GameUpdate.notes_newer(rows, "0.1")
	var null_ok := null_notes == "0.4"
	var bad := bool(one.get("ok", true)) or bool(junk.get("ok", true)) or not bool(empty.get("ok", false))
	print("  заметки новее 0.1: %s" % notes.replace("\n", " | "))
	print("  версии при 0.2: %s" % shown.replace("\n", " | "))
	var hidden: String = _GameUpdate.notes_newer([{
		"name": "0.2",
		"body": "Собрано из abc.\nИгроку: Стены держат удар.\nWindows: Osada-Setup.exe",
	}], "0.1")
	var hide_ok := hidden.find("Игроку: Стены держат удар.") != -1
	hide_ok = hide_ok and hidden.find("Собрано из") == -1 and hidden.find("Windows:") == -1
	print("  пустое тело: «%s»" % null_notes)
	print("  игроку без маркера: %s" % hidden.replace("\n", " | "))
	return newer and marked and not_same and null_ok and not bad and hide_ok


## Патч, если он меньше половины zip и предыдущая выкладка — установленная. Иначе полный zip.
## Предыдущая — второй элемент списка как пришёл, без сортировки. Сеть не нужна.
func _release_patch() -> bool:
	var local := "0.1"
	var zip_url := "https://github.com/bkorel/osada_game/releases/download/build/Osada-windows.zip"
	var patch_url := "https://github.com/bkorel/osada_game/releases/download/build/Osada-windows.patch"
	var zip_name := "Osada-windows.zip"
	# 0.9 новее 0.1, но в списке local стоит вторым: сортировка через version_newer взяла бы не его.
	var releases: Array = [
		{"name": "0.9"},
		{"name": local},
		{"name": "0.3"},
	]
	var assets: Array = [
		{"name": zip_name, "size": 100, "browser_download_url": zip_url},
		{"name": "Osada-windows.patch", "size": 49, "browser_download_url": patch_url},
	]
	var small: Dictionary = _GameUpdate.choose_download(assets, releases, local, zip_name)
	var half_assets: Array = [
		{"name": zip_name, "size": 100, "browser_download_url": zip_url},
		{"name": "Osada-windows.patch", "size": 50, "browser_download_url": patch_url},
	]
	var half: Dictionary = _GameUpdate.choose_download(half_assets, releases, local, zip_name)
	var zip_only: Array = [
		{"name": zip_name, "size": 100, "browser_download_url": zip_url},
	]
	var no_patch: Dictionary = _GameUpdate.choose_download(zip_only, releases, local, zip_name)
	var other: Dictionary = _GameUpdate.choose_download(assets, [{"name": "0.9"}, {"name": "0.2"}], local, zip_name)
	var no_second: Dictionary = _GameUpdate.choose_download(assets, [{"name": "0.9"}], local, zip_name)
	var picked_patch := String(small.get("url", "")) == patch_url
	var picked_half := String(half.get("url", "")) == zip_url
	var picked_none := String(no_patch.get("url", "")) == zip_url
	var picked_other := String(other.get("url", "")) == zip_url
	var picked_one := String(no_second.get("url", "")) == zip_url
	var old := "ABCDEF".to_utf8_buffer()
	var blob := PackedByteArray()
	blob.append_array("OSDF".to_utf8_buffer())
	blob.append(1)
	blob.append(0)
	blob.append_array(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]))
	blob.append(4)
	blob.append_array(PackedByteArray([0, 0, 0, 0, 0, 0, 0]))
	blob.append(1)
	blob.append(1)
	blob.append(0)
	blob.append(0)
	blob.append(0)
	blob.append(90)
	blob.append(2)
	var ops: Dictionary = _GameUpdate.apply_ops(old, blob)
	var got: Variant = ops.get("data", PackedByteArray())
	var bytes_ok := false
	if bool(ops.get("ok", false)) and typeof(got) == TYPE_PACKED_BYTE_ARRAY:
		var data: PackedByteArray = got
		bytes_ok = data == "ABCDZ".to_utf8_buffer()
	var root := OS.get_temp_dir().path_join("osada-release-patch-%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(root)
	var outside := root.path_join("pwned.txt")
	var canary := root.path_join("canary.txt")
	_release_patch_file(canary, "stay".to_utf8_buffer())
	var old_root := root.path_join("old")
	DirAccess.make_dir_recursive_absolute(old_root)
	_release_patch_file(old_root.path_join("note.txt"), old)
	_release_patch_file(old_root.path_join("keep.txt"), "KEEP".to_utf8_buffer())
	var dest_bad := root.path_join("bad-out")
	DirAccess.make_dir_recursive_absolute(dest_bad)
	_release_patch_file(dest_bad.path_join("keep.txt"), "keep".to_utf8_buffer())
	var bad_magic := root.path_join("bad-magic.patch")
	var magic_body := '{"format":"osada-bindiff-1","files":[{"path":"note.txt","op":"diff","blob":"blobs/0","mode":420}]}'
	var packed := _release_patch_zip(bad_magic, {
		"manifest.json": magic_body.to_utf8_buffer(),
		"blobs/0": "NOPE".to_utf8_buffer(),
	})
	var magic_res: Dictionary = _GameUpdate.apply_patch(old_root, bad_magic, dest_bad, true)
	var bad_path := root.path_join("bad-path.patch")
	var path_body := '{"format":"osada-bindiff-1","files":[{"path":"../pwned.txt","op":"delete"}]}'
	packed = packed and _release_patch_zip(bad_path, {"manifest.json": path_body.to_utf8_buffer()})
	var path_res: Dictionary = _GameUpdate.apply_patch(old_root, bad_path, dest_bad, true)
	var quiet := not FileAccess.file_exists(outside)
	quiet = quiet and _release_patch_text(canary) == "stay"
	quiet = quiet and _release_patch_text(dest_bad.path_join("keep.txt")) == "keep"
	quiet = quiet and not FileAccess.file_exists(dest_bad.path_join("note.txt"))
	var refused := packed and not bool(magic_res.get("ok", true)) and not bool(path_res.get("ok", true)) and quiet
	var good := root.path_join("good.patch")
	var good_body := '{"format":"osada-bindiff-1","files":[{"path":"note.txt","op":"diff","blob":"blobs/0","mode":420},{"path":"gone.txt","op":"delete"}]}'
	var good_zip := _release_patch_zip(good, {
		"manifest.json": good_body.to_utf8_buffer(),
		"blobs/0": blob,
	})
	var dest_good := root.path_join("good-out")
	var good_res: Dictionary = _GameUpdate.apply_patch(old_root, good, dest_good, true)
	var wrote := good_zip and bool(good_res.get("ok", false))
	wrote = wrote and _release_patch_text(dest_good.path_join("note.txt")) == "ABCDZ"
	wrote = wrote and not FileAccess.file_exists(dest_good.path_join("keep.txt"))
	wrote = wrote and not FileAccess.file_exists(outside)
	var has_del := false
	var dels: Variant = good_res.get("deletes", PackedStringArray())
	if dels is PackedStringArray:
		var rows: PackedStringArray = dels
		has_del = rows.has("gone.txt")
	_GameUpdate._wipe_dir(root)
	print("  49/100: %s" % String(small.get("url", "")))
	print("  50/100: %s" % String(half.get("url", "")))
	print("  без патча: %s" % String(no_patch.get("url", "")))
	print("  другое имя: %s" % String(other.get("url", "")))
	print("  нет второй: %s" % String(no_second.get("url", "")))
	print("  байты: %s, отказ: %s, файл: %s" % [str(bytes_ok), str(refused), str(wrote and has_del)])
	return picked_patch and picked_half and picked_none and picked_other and picked_one and bytes_ok and refused and wrote and has_del


func _release_patch_zip(path: String, files: Dictionary) -> bool:
	var z := ZIPPacker.new()
	if z.open(path) != OK:
		print("  архив не открылся")
		return false
	for key in files.keys():
		var body: Variant = files[key]
		if typeof(body) != TYPE_PACKED_BYTE_ARRAY:
			z.close()
			return false
		var bytes: PackedByteArray = body
		if z.start_file(String(key)) != OK or z.write_file(bytes) != OK or z.close_file() != OK:
			z.close()
			return false
	z.close()
	return true


func _release_patch_file(path: String, data: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_buffer(data)
	f.close()


func _release_patch_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_buffer(f.get_length()).get_string_from_utf8()
	f.close()
	return text


## До покупки северных ворот проверяем и пятую лестницу. На второй карте сначала открываем ворота.
func _ring_dry() -> bool:
	var ok := true
	for seed_id in [7, 42]:
		var st := GameState.new(WorldMap.new(seed_id))
		var sim := Sim.new(st, seed_id)
		var h := sim.add_hero(1)
		st.stock = {"wood": 1000, "stone": 1000, "iron": 100, "crystal": 0}
		var north := _north_segment(st)
		if seed_id == 42:
			_north_place(st, h, north, 3.2)
			sim.command(h.id, ["use"])
		for s: GameState.Struct in st.structs:
			if s.kind != "rwall":
				continue
			h.pos = s.pos - st._wall_inward(s) * 4.0
			h.pos.y = st.ground(h.pos.x, h.pos.z)
			sim.command(h.id, ["use"])
			if not s.alive():
				print("  не построена секция ", s.pos)
				return false
		var stairs := 0
		for s: GameState.Struct in st.structs:
			if st.is_stair_wall(s):
				var foot := s.pos + st._wall_inward(s) * 4.0
				if _ring_round_trip(st, foot, s.pos, Defs.WALL_TOP):
					stairs += 1
		var want := 5 if seed_id == 7 else 4
		if seed_id == 7:
			_north_place(st, h, north, 3.2)
			sim.command(h.id, ["use"])
		if not st.north_gate_open():
			return false
		sim._rebuild_fields()
		var grid := sim._open_grid()
		var passed := 0
		var wet := 0
		for gate: GameState.Struct in st.structs:
			if gate.kind != "rgate" or not gate.alive():
				continue
			var out := -st._wall_inward(gate)
			# На востоке и западе выход только из прохода между стеной и кольцом.
			var start := Defs.WALL - 4.0 if out.z != 0.0 else Defs.RING - Defs.CELL
			var end := Defs.RING + (Defs.RING_MOAT_DEPTH + 1) * Defs.CELL
			for c: int in gate.cells:
				var lane := WorldMap.cell_center(c) - gate.pos
				if _ring_round_trip(st, lane + out * start, lane + out * end, 0.0):
					passed += 1
				for d in Defs.RING_MOAT_DEPTH + 1:
					var cell := c + st.ring_out_step(st.ring_side(gate)) * d
					var p := WorldMap.cell_center(cell)
					if st.map.cells[cell] != WorldMap.OPEN or not st.hero_can_enter(cell) or grid[cell] != 1:
						print("  проход закрыт ", p)
						return false
					if st.moat_at(cell) or st.moat_mul(p.x, p.z, false) != 1.0:
						wet += 1
						if wet == 1:
							print("  ров перед воротами ", p, ", скорость ×", st.moat_mul(p.x, p.z, false))
		print("  кольцо, зерно %d: туда и обратно, лестниц %d/%d, полос ворот %d/8, клеток рва в проходах %d" % [seed_id, stairs, want, passed, wet])
		ok = stairs == want and passed == 8 and wet == 0 and ok
	return ok


func _ring_round_trip(st: GameState, start: Vector3, finish: Vector3, lift: float) -> bool:
	var pos := Vector3(start.x, st.ground(start.x, start.z), start.z)
	var steps := int(round(_xy(start, finish) / 0.25))
	for goal: Vector3 in [finish, start]:
		var step := Vector3(goal.x - pos.x, 0, goal.z - pos.z) / steps
		for i in steps:
			var prev := pos
			pos = st.hero_try_step(pos, step)
			pos.y = st.hero_surface_y(pos.x, pos.z, prev)
		var y := st.ground(goal.x, goal.z) + (lift if goal == finish else 0.0)
		if _xy(pos, goal) > 0.01 or not _near(pos.y, y):
			print("  герой остановился в ", pos, ", цель ", goal)
			return false
	return true


## Внешнее кольцо: секция встаёт сразу и слабее стены, ров тормозит пешего, пустая сторона — дыра.
func _ring_moat() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var walls := 0
	var gates := 0
	for s: GameState.Struct in st.structs:
		if s.kind == "rwall":
			walls += 1
		elif s.kind == "rgate":
			gates += 1
	var sec := _struct_near(st, "rwall", Vector3(12, 0, Defs.RING))
	if sec == null or walls != 8 or gates != 4:
		print("  кольцо: секции %d, ворота %d" % [walls, gates])
		return false
	if sec.built or absf(sec.pos.z - Defs.RING) > 0.1 or sec.pos.x < 1.0:
		print("  кольцо: южная секция не на своём месте")
		return false
	var h := sim.add_hero(1)
	h.pos = sec.pos + Vector3(0, 0, 5.2)
	h.pos.y = st.ground(h.pos.x, h.pos.z)
	st.stock["stone"] = 200
	st.stock["wood"] = 200
	if st.day != 1 or st.phase != "day" or st.has_building("forge"):
		print("  кольцо: меню заперто днём или кузницей")
		return false
	var opt: Dictionary = st.options_for(h).get("use", {})
	if opt.is_empty() or String(opt.get("what", "")) != "build":
		print("  кольцо: в меню нет стройки")
		return false
	var target: GameState.Struct = opt["s"]
	if target != sec:
		print("  кольцо: строит не ту секцию")
		return false
	var cost: Dictionary = opt["cost"]
	var stone := int(cost["stone"])
	var wood := int(cost["wood"])
	sim.command(h.id, ["use"])
	var gate := _struct_near(st, "rgate", Vector3(0, 0, Defs.RING))
	var north := _struct_near(st, "rgate", Vector3(0, 0, -Defs.RING))
	var step := st.ring_out_step(st.ring_side(sec))
	var mid := WorldMap.cell_of(sec.pos.x, sec.pos.z)
	var moat_cell := mid + step * Defs.RING_MOAT_DEPTH
	var gate_cell := WorldMap.cell_of(gate.pos.x, gate.pos.z)
	var gate_moat := gate_cell + st.ring_out_step(st.ring_side(gate))
	var north_cell := WorldMap.cell_of(north.pos.x, north.pos.z)
	var instant := st.time < Defs.TICK and sec.built and sec.blocks and sec.hp == sec.max_hp and sec.max_hp < 900.0
	var paid := int(st.stock["stone"]) == 200 - stone and int(st.stock["wood"]) == 200 - wood and stone > 30
	var gate_ok := gate.built and gate.blocks and gate.hp == gate.max_hp and gate.max_hp < sec.max_hp
	var gate_wood := String(Defs.STRUCT["rgate"]["repair"]) == "wood" and String(Defs.STRUCT["rwall"]["repair"]) == "stone"
	var ditch := st.moat_at(moat_cell) and not st.moat_at(gate_moat) and not st.moat_at(north_cell + st.ring_out_step(st.ring_side(north)))
	var walk := sim._enemy_can_enter(moat_cell, false) and st.hero_can_enter(gate_cell) and not sim._enemy_can_enter(gate_cell, false)
	var hole := sim._enemy_can_enter(north_cell, false) and not sim._enemy_can_enter(mid, false) and not north.built
	var grid := sim._open_grid()
	var friends := grid[gate_cell] == 1
	sec.hp = sec.max_hp - 40.0
	var rep = st.options_for(h).get("repair")
	var stone_fix: bool = rep == sec
	sec.hp = sec.max_hp
	var up: Dictionary = st.upgrade_offer(h)
	var no_tier: bool = up.is_empty() or up.get("s") != sec
	var client := GameState.new(WorldMap.new(7))
	for ev in sim.events:
		var row: Array = ev
		if String(row[0]) == "struct":
			client.apply(row)
	var mirrored := client.structs[sec.id].built and client.structs[gate.id].built and client.moat_at(moat_cell) and not client.moat_at(gate_moat)
	h.pos = Defs.SANCTUARY
	h.moving = false
	sim._rebuild_fields()
	var orc_at := WorldMap.cell_center(moat_cell)
	var bat_at := orc_at + Vector3(4, 0, 0)
	var north_at := WorldMap.cell_center(north_cell + st.ring_out_step(st.ring_side(north)) * (Defs.RING_MOAT_DEPTH + 1))
	var orc := _plant(sim, "orc", orc_at)
	var bat := _plant(sim, "bat", bat_at)
	var foe := _plant(sim, "orc", north_at)
	var orc0 := orc.pos
	var bat0 := bat.pos
	var foe0 := foe.pos
	var held := true
	var seconds := 2.4
	for _i in int(round(seconds / Defs.TICK)):
		sim.tick(Defs.TICK)
		var here := st.struct_at(WorldMap.cell_of(orc.pos.x, orc.pos.z))
		if here == sec:
			held = false
	var foot := Vector2(orc.pos.x - orc0.x, orc.pos.z - orc0.z).length()
	var fly := Vector2(bat.pos.x - bat0.x, bat.pos.z - bat0.z).length()
	var orc_speed := float(Defs.ENEMIES["orc"]["speed"])
	var bat_speed := float(Defs.ENEMIES["bat"]["speed"])
	var slow_ok := foot > 1.2 and foot < orc_speed * seconds * (Defs.RING_MOAT_SLOW + 0.22) and st.moat_at(WorldMap.cell_of(orc.pos.x, orc.pos.z))
	var fly_ok := fly > bat_speed * seconds * 0.75 and bat.lift > 2.0
	var crossed := foe.pos.z > foe0.z + 5.0 and foe.pos.z > -28.0
	var stood := sec.hp == sec.max_hp and held
	for old: GameState.Enemy in st.enemies.values():
		old.alive = false
	st.stock["stone"] = 4000
	st.stock["wood"] = 4000
	var bought := 0
	for s2: GameState.Struct in st.structs:
		if s2.kind != "rwall":
			continue
		if not s2.built:
			var side_step := st.ring_out_step(st.ring_side(s2))
			var at := WorldMap.cell_of(s2.pos.x, s2.pos.z)
			var stand := WorldMap.cell_center(at + side_step * 2)
			h.pos = Vector3(stand.x, st.ground(stand.x, stand.z), stand.z)
			h.moving = false
			sim.command(h.id, ["use"])
		if s2.built:
			bought += 1
	h.pos = Defs.SANCTUARY
	h.moving = false
	# Точка (26, 26) — край угловой башни, центр клетки (27, 27). Она уже чужая, не дыра кольца.
	# Дыра — линия 29: южная секция кончается на x=21, восточная на z=21. Угол (29, 29) ничей.
	# Север и юг забирают сам угол, восток и запад доходят до соседней клетки и клетку угла не делят.
	var corner := bought == 8
	var told := ""
	var signs: Array[Vector2] = [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]
	for sv: Vector2 in signs:
		var cap := WorldMap.cell_of(sv.x * 29.0, sv.y * 29.0)
		var arm := WorldMap.cell_of(sv.x * 27.0, sv.y * 29.0)
		var flank := WorldMap.cell_of(sv.x * 29.0, sv.y * 27.0)
		var cells: Array[int] = [cap, arm, flank]
		for c: int in cells:
			var n := 0
			for s3: GameState.Struct in st.structs:
				if s3.kind == "rwall" and s3.cells.has(c):
					n += 1
			var owner := st.struct_at(c)
			var shut: bool = owner != null and owner.kind == "rwall" and owner.built and owner.alive() and not sim._enemy_can_enter(c, false) and n == 1
			if not shut:
				corner = false
		var cap_s := st.struct_at(cap)
		var arm_s := st.struct_at(arm)
		var flank_s := st.struct_at(flank)
		if cap_s == null or arm_s != cap_s or flank_s == null or flank_s == cap_s:
			corner = false
		var who := "никто"
		if cap_s != null:
			who = cap_s.kind
		var ctr := WorldMap.cell_center(cap)
		told += " (%.0f,%.0f) %s" % [ctr.x, ctr.z, who]
	var tower_cell := WorldMap.cell_of(26.0, 26.0)
	var tower_s := st.struct_at(tower_cell)
	var tower_ctr := WorldMap.cell_center(tower_cell)
	var tower_who := "никто"
	if tower_s != null:
		tower_who = tower_s.kind
	print("  кольцо: hp %.0f, ворота %.0f, камень %d дерево %d, пеший %.1f м, летун %.1f м, север z %.1f" % [sec.max_hp, gate.max_hp, stone, wood, foot, fly, foe.pos.z])
	print("  угол: секций %d%s; точка (26,26) центр (%.0f,%.0f) %s" % [bought, told, tower_ctr.x, tower_ctr.z, tower_who])
	return instant and paid and gate_ok and gate_wood and ditch and walk and hole and friends and stone_fix and no_tier and mirrored and slow_ok and fly_ok and crossed and stood and corner


## Имя музыкального пула. Ночь орды — не общий night, днём бой остаётся общим.
func _music_pool() -> bool:
	var night_horde := Music.pool_name("night", false, "horde")
	var battle_horde := Music.pool_name("night", true, "horde")
	var day_battle := Music.pool_name("day", true, "horde")
	var night_all := Music.pool_name("night", false, "all")
	var night_empty := Music.pool_name("night", false, "")
	var ok := night_horde == "night_horde"
	ok = ok and battle_horde == "battle_horde"
	ok = ok and Music.pool_name("night", false, "beasts") == "night_beasts"
	ok = ok and Music.pool_name("night", true, "beasts") == "battle_beasts"
	ok = ok and Music.pool_name("night", false, "humans") == "night_humans"
	ok = ok and Music.pool_name("night", true, "humans") == "battle_humans"
	ok = ok and Music.pool_name("night", false, "necropolis") == "night_necropolis"
	ok = ok and Music.pool_name("night", true, "necropolis") == "battle_necropolis"
	ok = ok and day_battle == "battle"
	ok = ok and Music.pool_name("day", false, "necropolis") == "day"
	ok = ok and night_all == "night"
	ok = ok and night_empty == "night"
	ok = ok and Music.pool_name("night", true, "all") == "battle"
	ok = ok and Music.pool_name("night", true, "") == "battle"
	for pool in Music.POOLS:
		var files: Array = Music.POOLS[pool]
		if files.size() != 3:
			print("  пул %s: треков %d, ждали 3" % [pool, files.size()])
			ok = false
	print("  пулы: ночь орды %s, бой орды %s, день бой %s, all %s, пусто %s" % [night_horde, battle_horde, day_battle, night_all, night_empty])
	return ok


## Подложка эмбиента: место и фаза → один файл. Старый выбор (лагерь и днём,
## ночной лес тем же файлом, ров громче стены, река громче брода, сверчки днём) падает.
func _amb_bed() -> bool:
	var ok := true
	ok = _amb_row({"camp": "horde", "yard": true, "wall": true, "forest": "pine", "field": true}, "night", "amb_camp_horde.mp3") and ok
	ok = _amb_row({"camp": "beasts"}, "night", "amb_camp_beasts.mp3") and ok
	ok = _amb_row({"camp": "humans", "edge": true}, "night", "amb_camp_humans.mp3") and ok
	ok = _amb_row({"camp": "necropolis", "forest": "dry", "edge": true, "field": true}, "night", "amb_camp_dead.mp3") and ok
	ok = _amb_row({"camp": "dead"}, "night", "amb_camp_dead.mp3") and ok
	ok = _amb_row({"camp": "horde", "forest": "pine"}, "day", "amb_forest_pine.mp3") and ok
	ok = _amb_row({"camp": "horde", "field": true}, "day", "") and ok
	ok = _amb_row({"camp": "other", "field": true}, "night", "amb_cricket.mp3") and ok
	ok = _amb_row({"yard": true, "wall": true}, "day", "amb_yard_day.wav") and ok
	ok = _amb_row({"yard": true, "field": true}, "night", "amb_yard_night.wav") and ok
	ok = _amb_row({"wall": true, "moat": true, "water": "river", "field": true}, "day", "amb_wall_wind.wav") and ok
	ok = _amb_row({"moat": true, "water": "ford", "field": true}, "night", "amb_moat.mp3") and ok
	ok = _amb_row({"water": "ford"}, "day", "amb_ford.mp3") and ok
	ok = _amb_row({"water": "river", "forest": "pine", "mill": true}, "day", "amb_river.mp3") and ok
	ok = _amb_row({"forest": "pine"}, "night", "amb_forest_night.mp3") and ok
	ok = _amb_row({"forest": "leaf"}, "night", "amb_forest_night.mp3") and ok
	ok = _amb_row({"forest": "leaf"}, "day", "amb_forest_leaf.wav") and ok
	ok = _amb_row({"forest": "pine"}, "day", "amb_forest_pine.mp3") and ok
	ok = _amb_row({"forest": "dry"}, "night", "amb_dry.mp3") and ok
	ok = _amb_row({"forest": "dry"}, "day", "amb_dry.mp3") and ok
	ok = _amb_row({"forest": "any"}, "day", "amb_forest_leaf.wav") and ok
	ok = _amb_row({"forest": "any"}, "night", "amb_forest_night.mp3") and ok
	ok = _amb_row({"forest": "leaf", "road": true, "edge": true, "field": true}, "day", "amb_forest_leaf.wav") and ok
	ok = _amb_row({"road": true, "edge": true, "field": true}, "night", "amb_road.mp3") and ok
	ok = _amb_row({"edge": true, "field": true}, "night", "amb_mountain.mp3") and ok
	ok = _amb_row({"edge": true}, "day", "amb_mountain.mp3") and ok
	ok = _amb_row({"field": true}, "night", "amb_cricket.mp3") and ok
	ok = _amb_row({"field": true}, "day", "") and ok
	ok = _amb_row({}, "day", "") and ok
	ok = _amb_row({}, "night", "") and ok
	ok = _amb_row({"palisade": true, "field": true}, "day", "") and ok
	if ok:
		print("  подложка: ночь у базы, двор, стена, вода, лес, дорога, край, поле")
	return ok


func _amb_row(place: Dictionary, phase: String, want: String) -> bool:
	var got := Ambient.bed_file(place, phase)
	if got == want:
		return true
	print("  подложка %s %s: ждали %s, вышло %s" % [place, phase, want, got])
	return false


func _voice_name() -> bool:
	var ok := true
	ok = ok and SfxVoices.voice_name("hero_meshy", "die") == "hero_m_die"
	ok = ok and SfxVoices.voice_name("hero_meshy", "hurt") == "hero_m_hurt"
	ok = ok and SfxVoices.voice_name("hero_meshy", "hit") == ""
	ok = ok and SfxVoices.voice_name("hero_red", "die") == "hero_f_die"
	ok = ok and SfxVoices.voice_name("hero_red", "hurt") == "hero_f_hurt"
	ok = ok and SfxVoices.voice_name("hero_red", "hit") == "hero_f_hit"
	ok = ok and SfxVoices.voice_name("swordsman", "hurt") == "sword_hurt"
	ok = ok and SfxVoices.voice_name("swordsman", "die") == "sword_die"
	ok = ok and SfxVoices.voice_name("swordsman", "hit") == ""
	ok = ok and SfxVoices.voice_name("commander", "die") == "cmd_die"
	ok = ok and SfxVoices.voice_name("archer", "hurt") == "arch_hurt"
	ok = ok and SfxVoices.voice_name("musketeer", "die") == "musk_die"
	ok = ok and SfxVoices.voice_name("mage", "hurt") == "mage_hurt"
	ok = ok and SfxVoices.voice_name("mage", "cast_fire") == "mage_cast_fire"
	ok = ok and SfxVoices.voice_name("mage", "cast_frost") == "mage_cast_frost"
	ok = ok and SfxVoices.voice_name("doctor", "die") == "doc_die"
	ok = ok and SfxVoices.voice_name("worker", "hit") == "work_effort"
	ok = ok and SfxVoices.voice_name("worker", "die") == "work_die"
	ok = ok and SfxVoices.voice_name("griffin", "cry") == "griff_cry"
	ok = ok and SfxVoices.voice_name("griffin", "die") == "griff_die"
	ok = ok and SfxVoices.voice_name("knight", "hurt") == "eknight_hurt"
	ok = ok and SfxVoices.voice_name("knight", "die") == "eknight_die"
	ok = ok and SfxVoices.voice_name("knight", "hurt") != "hero_m_hurt"
	ok = ok and SfxVoices.voice_name("knight", "die") != "hero_m_die"
	ok = ok and SfxVoices.voice_name("goblin", "hit") == "gob_hit"
	ok = ok and SfxVoices.voice_name("orc", "hit") == "orc_hit"
	ok = ok and SfxVoices.voice_name("skeleton", "hit") == "skel_hit"
	ok = ok and SfxVoices.voice_name("wolf", "hit") == "wolf_attack"
	ok = ok and SfxVoices.voice_name("dragon", "die") == "drag_die"
	ok = ok and SfxVoices.voice_name("dragon", "cry") == "drag_roar"
	ok = ok and SfxVoices.voice_name("ice_dragon", "die") == "ice_die"
	ok = ok and SfxVoices.voice_name("ice_dragon", "cry") == "ice_roar"
	ok = ok and SfxVoices.voice_name("ice_dragon", "die") != "drag_die"
	ok = ok and SfxVoices.voice_name("wyvern", "cry") == "wyv_cry"
	ok = ok and SfxVoices.voice_name("bat", "cry") == "bat_screech"
	ok = ok and SfxVoices.voice_name("cyclops", "hurt") == "cyc_hurt"
	ok = ok and SfxVoices.voice_name("crossbowman", "die") == "xbow_die"
	ok = ok and SfxVoices.voice_name("fire_archer", "die") == "firearch_die"
	ok = ok and SfxVoices.voice_name("fire_archer", "hurt") == ""
	ok = ok and SfxVoices.voice_name("skel_archer", "die") == "skarch_die"
	ok = ok and SfxVoices.voice_name("necromancer", "cast") == "necro_cast"
	ok = ok and SfxVoices.voice_name("lich", "cast") == "lich_cast"
	ok = ok and SfxVoices.voice_name("dark_mage", "cast") == "dark_cast"
	ok = ok and SfxVoices.voice_name("shaman", "cast") == "sham_cast"
	ok = ok and SfxVoices.voice_name("ghoul", "wolf") == "ghoul_wolf"
	ok = ok and SfxVoices.voice_name("vampire", "bat") == "vamp_bat"
	ok = ok and SfxVoices.voice_name("skeleton", "rise") == "skel_rise"
	ok = ok and SfxVoices.voice_name("hero_meshy", "step") == "step_armor"
	ok = ok and SfxVoices.voice_name("commander", "step") == "step_armor"
	ok = ok and SfxVoices.voice_name("knight", "step") == "step_armor"
	ok = ok and SfxVoices.voice_name("hero_red", "step") == "step_leather"
	ok = ok and SfxVoices.voice_name("archer", "step") == "step_cloth"
	ok = ok and SfxVoices.voice_name("mage", "step") == "step_cloth"
	ok = ok and SfxVoices.voice_name("worker", "step") == "step_cloth"
	ok = ok and SfxVoices.voice_name("goblin", "step") == "step_gob"
	ok = ok and SfxVoices.voice_name("skeleton", "step") == "step_skel"
	ok = ok and SfxVoices.voice_name("skel_archer", "step") == "step_skel"
	ok = ok and SfxVoices.voice_name("zombie", "step") == "step_zom"
	ok = ok and SfxVoices.voice_name("wolf", "step") == "step_wolf"
	ok = ok and SfxVoices.voice_name("swordsman", "step") == ""
	ok = ok and SfxVoices.voice_name("bat", "wing") == "wing_bat"
	ok = ok and SfxVoices.voice_name("vampire", "wing") == "wing_bat"
	ok = ok and SfxVoices.voice_name("griffin", "wing") == "wing_griff"
	ok = ok and SfxVoices.voice_name("wyvern", "wing") == "wing_griff"
	ok = ok and SfxVoices.voice_name("dragon", "wing") == "wing_drag"
	ok = ok and SfxVoices.voice_name("ice_dragon", "wing") == "wing_drag"
	ok = ok and SfxVoices.voice_name("ram", "die") == ""
	ok = ok and SfxVoices.voice_name("zeppelin", "wing") == ""
	ok = ok and is_equal_approx(SfxVoices.cue_gain("step_armor", true), SfxVoices.OWN_STEP_GAIN)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("step_leather", true), SfxVoices.OWN_STEP_GAIN)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("step_armor", false), SfxVoices.STEP_GAIN)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("step_cloth", false), SfxVoices.STEP_GAIN)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("step_gob", false), SfxVoices.STEP_GAIN)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("gob_hit", false), SfxVoices.QUIET)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("gob_hurt", false), SfxVoices.QUIET)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("gob_die", false), SfxVoices.HORDE_DIE)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("orc_die", false), SfxVoices.HORDE_DIE)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("orc_hurt", false), 1.0)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("troll_die", false), SfxVoices.HORDE_DIE)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("ogre_die", false), SfxVoices.HORDE_DIE)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("ogre_hurt", false), 1.0)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("cyc_die", false), SfxVoices.HORDE_DIE)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("sham_die", false), SfxVoices.HORDE_DIE)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("drag_die", false), 1.0)
	ok = ok and is_equal_approx(SfxCombat.hear_gain(0.0), 1.0)
	ok = ok and is_equal_approx(SfxCombat.hear_gain(SfxCombat.HEAR_FULL), 1.0)
	ok = ok and is_equal_approx(SfxCombat.hear_gain(18.0), 0.5)
	ok = ok and is_equal_approx(SfxCombat.hear_gain(25.0), 0.15)
	ok = ok and is_equal_approx(SfxCombat.hear_gain(SfxCombat.HEAR_FAR), 0.0)
	ok = ok and is_equal_approx(SfxCombat.hear_gain(40.0), 0.0)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("hero_m_hit", false), 1.0)
	ok = ok and is_equal_approx(SfxVoices.cue_gain("hero_f_hit", false), 1.0)
	ok = ok and is_equal_approx(SfxVoices.HERO_STEP_GAP, 0.5)
	ok = ok and is_equal_approx(SfxVoices.step_hear_gain(0.0), 1.0)
	ok = ok and is_equal_approx(SfxVoices.step_hear_gain(5.0), 0.5)
	ok = ok and is_zero_approx(SfxVoices.step_hear_gain(10.0))
	print("  голоса: герой, вражеский рыцарь, лёд, шаг, крыло, смерть орды, даль боя")
	return _sfx_mix() and ok


func _sfx_mix() -> bool:
	var sfx := Sfx.new()
	var stream := AudioStreamWAV.new()
	sfx._streams["horn"] = stream
	sfx._streams["sword_flesh"] = stream
	sfx._streams["sword_flesh_2"] = stream
	sfx._streams["sword_flesh_3"] = stream
	sfx._streams["bow_loose"] = stream
	sfx._streams["bow_loose_2"] = null
	sfx._streams["bow_loose_3"] = stream
	var ok := _pass("один боевой клип без вариантов", sfx.has_cue("horn") and sfx._clip_names("horn").size() == 1)
	ok = _pass("пропустить отсутствующий вариант", sfx._clip_names("bow_loose") == ["bow_loose", "bow_loose_3"]) and ok
	sfx._queue_combat("sword_flesh", 0.0)
	ok = _pass("неслышимый удар не попадает в очередь", sfx._combat_pending.is_empty()) and ok
	sfx._queue_combat("sword_flesh", 0.25)
	sfx.on_fx("hit", Vector3.ZERO, -1, "sword")
	sfx._queue_combat("bow_loose", 0.5)
	sfx._queue_combat("bow_loose", 0.3)
	var hit: Dictionary = sfx._combat_pending.get("sword_flesh", {})
	var shot: Dictionary = sfx._combat_pending.get("bow_loose", {})
	ok = _pass("одинаковые удары и залпы складываются по самому громкому клипу",
			sfx._combat_pending.size() == 2 and is_equal_approx(float(hit.get("gain", 0.0)), 1.0)
			and is_equal_approx(float(shot.get("gain", 0.0)), 0.5)) and ok
	sfx.free()
	return ok


func _fx_nums(sim: Sim) -> Array:
	var out: Array = []
	for ev: Array in sim.events:
		if ev.size() >= 5 and ev[0] == "fx" and String(ev[1]) == "num":
			out.append(ev)
	return out


func _fx_has(sim: Sim, kind: String) -> bool:
	for ev: Array in sim.events:
		if ev.size() >= 2 and ev[0] == "fx" and String(ev[1]) == kind:
			return true
	return false


func _num_is(ev: Array, value: int, tone: String) -> bool:
	return ev.size() >= 5 and typeof(ev[3]) == TYPE_INT and int(ev[3]) == value and String(ev[4]) == tone


## Цифра — сколько жизни реально ушло или пришло. Вид ставит бьющий, не имя приёма.
func _dmg_float() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var foe := sim.spawn_enemy("orc", h.pos + Vector3(4, 0, 0))
	sim.events.clear()
	sim._damage_enemy(foe, 12.0, "sword", h.id)
	var nums := _fx_nums(sim)
	var hit_ok := nums.size() == 1 and _num_is(nums[0], 12, "foe") and _fx_has(sim, "hit")
	var left := sim.spawn_enemy("orc", h.pos + Vector3(6, 0, 0))
	left.hp = 7.8
	sim.events.clear()
	sim._damage_enemy(left, 50.0, "sword", h.id)
	nums = _fx_nums(sim)
	var rest_ok := nums.size() == 1 and _num_is(nums[0], 7, "foe") and not left.alive
	var at := Vector3(0, 0, 50)
	var shaman := sim.spawn_enemy("shaman", at)
	var orc := sim.spawn_enemy("orc", at + Vector3(2, 0, 0))
	var spec: Dictionary = Defs.ENEMIES["shaman"]["heal"]
	var heal_amt: float = float(spec["hp"])
	orc.hp = orc.max_hp - 5.0
	sim.events.clear()
	sim._shaman_tend(shaman, Defs.ENEMIES["shaman"], Defs.TICK)
	nums = _fx_nums(sim)
	var heal_ok := heal_amt > 5.0 and is_equal_approx(orc.hp, orc.max_hp) and nums.size() == 1 and _num_is(nums[0], 5, "heal")
	var wall: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s.kind == "wall" and s.breakable() and s.alive():
			wall = s
			break
	var wall_before := wall.hp
	sim.events.clear()
	sim._damage_struct(wall, 30.0, wall.pos + Vector3(0, 1.2, 0), "sword")
	var wall_ok := wall.hp < wall_before and _fx_nums(sim).is_empty() and _fx_has(sim, "struct_hit")
	var cloud := GameState.Shot.new()
	cloud.kind = "cloud"
	cloud.pos = h.pos
	cloud.arc = 0.0
	cloud.dmg = 0.25
	cloud.radius = 5.0
	cloud.dur = 100.0
	var quiet := true
	for _i in 3:
		sim.events.clear()
		sim._tick_cloud(cloud, 1.0)
		if not _fx_nums(sim).is_empty():
			quiet = false
	sim.events.clear()
	sim._tick_cloud(cloud, 1.0)
	nums = _fx_nums(sim)
	var cloud_ok := quiet and h.alive and nums.size() == 1 and _num_is(nums[0], 1, "magic")
	var h2 := sim.add_hero(2)
	h2.pos = h.pos + Vector3(30, 0, 0)
	h2.pos.y = st.ground(h2.pos.x, h2.pos.z)
	var blob := GameState.Shot.new()
	blob.kind = "blob"
	blob.to = h2.pos
	blob.dmg = 12.0
	sim.events.clear()
	sim._land_blob(blob)
	nums = _fx_nums(sim)
	var ours := false
	for ev: Array in nums:
		if String(ev[4]) == "ours":
			ours = true
	var magic_ok := nums.size() == 1 and _num_is(nums[0], 12, "magic") and not ours and _fx_has(sim, "hero_hit")
	print("  цифра: удар %s, остаток %s, лечение %s, стена %s, облако %s, магия %s" % [hit_ok, rest_ok, heal_ok, wall_ok, cloud_ok, magic_ok])
	return hit_ok and rest_ok and heal_ok and wall_ok and cloud_ok and magic_ok




const _DEPOT_FAR := Vector3(-105, 0, 101)
const _DEPOT_NEAR := Vector3(-37, 0, 31)


## Одна роща в обзоре башни, вторая за туманом. Дерево и камень не зависят от посева.
func _depot_world(up: bool = true) -> Sim:
	var map := WorldMap.new(7)
	map.nodes.clear()
	map.decor.clear()
	map._node("tree", "tree_oak_a", -101, 103, 1.0)
	map._node("rock", "rock_c", -37, 35, 1.0)
	map._node("stone", "stone_node", 5, 47, 1.0)
	map._node("iron", "iron_node", -105, 117, 1.0)
	var st := GameState.new(map)
	var sim := Sim.new(st, 7)
	st.enemies.clear()
	st.stock = {"wood": 200, "stone": 100, "iron": 10, "crystal": 0, "food": 0}
	var h := sim.add_hero(1)
	h.pos = _of_kind(st, "storehouse").pos + Vector3(0, 0, 4)
	sim.command(1, ["use"])
	if up:
		sim.command(1, ["storehouse_up"])
	return sim


func _depot_start() -> bool:
	var sim := _depot_world(false)
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	var store := _of_kind(st, "storehouse")
	if st.carry_cap() != 60 or store.tier != 1 or st.options_for(h).get("storehouse") != store:
		return false
	var at := h.pos
	sim.command(1, ["depot", _DEPOT_NEAR])
	h.pos = Vector3.ZERO
	sim.command(1, ["storehouse_up"])
	h.pos = at
	st.stock.iron = 9
	sim.command(1, ["storehouse_up"])
	st.stock.iron = 10
	if store.tier != 1 or st.stock.wood != 170 or st.structs.size() != st.map.structs.size():
		return false
	var offer: Dictionary = st.storehouse_offer(h)
	if not offer.ok or offer.cmd != ["storehouse_up"] or offer.cost != {"wood": 40, "stone": 20, "iron": 10}:
		return false
	sim.command(1, offer.cmd)
	st.stock.iron = 10
	sim.command(1, offer.cmd)
	print("  склад, ярус %d, мешок %d, остаток %s" % [store.tier, st.carry_cap(), st.stock])
	return store.tier == 2 and st.carry_cap() == 60 and st.stock.wood == 130 and st.stock.stone == 80 and st.stock.iron == 10


func _depot_sites() -> bool:
	var sim := _depot_world()
	var st := sim.st
	var h: GameState.Hero = st.heroes[1]
	var store := _of_kind(st, "storehouse")
	if store.tier != 2:
		return false
	var size := st.structs.size()
	var at := h.pos
	var other := sim.add_hero(2)
	other.pos = _DEPOT_NEAR
	sim.command(1, ["depot", _DEPOT_NEAR])
	sim.command(2, ["depot", _DEPOT_NEAR])
	other.pos = at
	h.pos = Vector3.ZERO
	sim.command(1, ["depot", _DEPOT_NEAR])
	h.pos = at
	var e := _plant(sim, "orc", _DEPOT_NEAR)
	sim.command(1, ["depot", _DEPOT_NEAR])
	st.enemies.erase(e.id)
	var u := GameState.Soldier.new()
	u.kind = "worker"
	u.pos = _DEPOT_NEAR
	st.soldiers[42] = u
	sim.command(1, ["depot", _DEPOT_NEAR])
	st.soldiers.clear()
	st.stock.wood = 24
	sim.command(1, ["depot", _DEPOT_NEAR])
	st.stock.wood = 130
	sim.command(1, ["depot"])
	sim.command(1, ["depot", 12])
	for p: Vector3 in [_DEPOT_FAR, Vector3(INF, 0, 0), Vector3(301, 0, 21), Vector3(1, 0, 45), st.nodes[1].pos, Vector3(-37, 0, 21), _of_kind(st, "bridge").pos]:
		sim.command(1, ["depot", p])
	if st.structs.size() != size or st.stock.wood != 130 or st.stock.stone != 80:
		return false
	# Собранную поляну можно застроить, а живую малину не прячем под складом.
	st.berries.append(_DEPOT_NEAR + Vector3.UP)
	sim.command(1, ["depot", _DEPOT_NEAR])
	if st.structs.size() != size or st.depot_offer(h, _DEPOT_NEAR).ok:
		return false
	st.berries.clear()
	var pick := _DEPOT_NEAR + Vector3(0.7, 81, -0.5)
	var offer: Dictionary = st.depot_offer(h, pick)
	if not offer.ok or offer.cmd != ["depot", offer.pos] or offer.cost != {"wood": 25, "stone": 10}:
		print("  мини-склад, отказ ", offer)
		return false
	sim.command(1, ["depot", pick])
	sim.command(2, offer.cmd)
	var s := _of_kind(st, "depot")
	if s == null or s.id != size or s.hp != 160.0 or s.pos != offer.pos or not s.alive():
		return false
	var cell := WorldMap.cell_of(_DEPOT_NEAR.x, _DEPOT_NEAR.z)
	print("  мини-склад, место %s, остаток %s" % [s.pos, st.stock])
	return st.stock.wood == 105 and st.stock.stone == 70 and st.structs.size() == size + 1 and s.cells == PackedInt32Array([cell]) and s.pos == Vector3(-37, st.ground(-37, 31), 31) and st.struct_at(cell) == s and not st.hero_can_enter(cell) and not sim._enemy_can_enter(cell, false) and sim._dirty


func _depot_path() -> bool:
	var sim := _depot_world()
	var st := sim.st
	if _of_kind(st, "storehouse").tier != 2:
		return false
	var cell := WorldMap.cell_of(_DEPOT_NEAR.x, _DEPOT_NEAR.z)
	# За стройкой остался бы карман в одну клетку, из него нельзя выйти по диагонали.
	for offset: int in [-1 - Defs.GRID, -1 + Defs.GRID]:
		st.map.cells[cell + offset] = WorldMap.ROCK
	var at := WorldMap.cell_center(cell - 2)
	var id := st.nodes.size()
	sim._emit(["sprout", id, "tree_oak_a", at.x, at.z, 0.0, 1.0, 5, "tree", 0])
	sim.command(1, ["depot", _DEPOT_NEAR])
	if st.struct_at(cell) != null:
		return false
	sim._emit(["node", id, 0])
	sim.command(1, ["depot", _DEPOT_NEAR])
	print("  мини-склад, есть обход после открытия второго выхода ", st.struct_at(cell) != null)
	return st.struct_at(cell) != null and not sim._friend_open_cell(cell)


func _depot_net() -> bool:
	var sim := _depot_world()
	var st := sim.st
	var scout := sim.add_hero(2)
	var client := GameState.new(st.map)
	var start := st.pack_full().duplicate(true)
	client.unpack_full(start)
	sim.events.clear()
	sim.tick(Defs.TICK)
	if st.depot_known(_DEPOT_FAR):
		return false
	scout.pos = _DEPOT_FAR
	sim.tick(Defs.TICK)
	scout.pos = _of_kind(st, "storehouse").pos + Vector3(0, 0, 4)
	sim.tick(Defs.TICK)
	if st.sight_at(_DEPOT_FAR.x, _DEPOT_FAR.z, 0.0):
		return false
	for ev in sim.events:
		client.apply(ev)
	sim.events.clear()
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full().duplicate(true))
	if not late.depot_offer(late.heroes[1], _DEPOT_FAR).ok:
		return false
	sim.command(1, ["depot", _DEPOT_FAR])
	var s := _of_kind(st, "depot")
	if s == null:
		return false
	var hint: Dictionary = client.depot_offer(client.heroes[1], _DEPOT_FAR)
	if not hint.ok:
		return false
	sim.command(1, ["depot", _DEPOT_FAR + Vector3(8, 0, 0)])
	if st.structs.size() != s.id + 1:
		return false
	sim.command(1, ["depot", _DEPOT_FAR + Vector3(10, 0, 0)])
	var iron := _DEPOT_FAR + Vector3(0, 0, 12)
	if not st.depot_offer(st.heroes[1], iron).ok:
		return false
	sim.command(1, ["depot", iron])
	s.depot_wood = 14
	s.depot_stone = 11
	s.depot_iron = 5
	sim._struct_changed(s)
	for ev in sim.events:
		client.apply(ev)
		client.apply(ev)
	var joined := GameState.new(st.map)
	joined.unpack_full(st.pack_full().duplicate(true))
	var size := st.map.structs.size()
	for mirror: GameState in [client, joined]:
		if not mirror.depot_known(iron) or mirror.structs.size() != size + 3 or mirror.stock != st.stock or mirror.block != st.block:
			return false
		var copy := mirror.structs[size]
		if copy.pos != s.pos or copy.depot_wood != 14 or copy.depot_stone != 11 or copy.depot_iron != 5:
			return false
		mirror.unpack_full(start)
		var fresh: Dictionary = mirror.depot_offer(mirror.heroes[1], _DEPOT_FAR)
		if mirror.structs.size() != size or mirror.struct_at(s.cells[0]) != null or fresh.ok:
			return false
	print("  мини-склады, общая разведка, 10 м, повтор события, подключение и сброс, запасы 14/11/5")
	return true


func _depot_restore() -> bool:
	var sim := _depot_world()
	var st := sim.st
	sim.command(1, ["depot", _DEPOT_NEAR])
	var s := _of_kind(st, "depot")
	if s == null:
		return false
	s.depot_wood = 7
	s.depot_stone = 6
	s.depot_iron = 3
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full().duplicate(true))
	sim.events.clear()
	var e := _plant(sim, "orc", s.pos + Vector3(2, 0, 0))
	for i in 720:
		sim._tick_enemy(e, Defs.TICK)
		if not s.alive():
			break
	for ev in sim.events:
		client.apply(ev)
	if s.alive() or client.structs[s.id].alive() or not st.hero_can_enter(s.cells[0]) or not s.built:
		return false
	if client.structs[s.id].depot_iron != 3 or s.depot_iron != 3 or not sim._enemy_can_enter(s.cells[0], false):
		return false
	sim.events.clear()
	st.enemies.erase(e.id)
	var h: GameState.Hero = st.heroes[1]
	h.pos = s.pos
	sim.command(1, ["use"])
	if s.alive():
		return false
	h.pos = s.pos + Vector3(2, 0, 0)
	st.stock.wood = 0
	sim.command(1, ["use"])
	if s.alive() or st.options_for(h).get("repair") == s:
		return false
	st.stock.wood = 25
	sim.command(1, ["use"])
	sim.command(1, ["use"])
	for ev in sim.events:
		client.apply(ev)
	print("  мини-склад, после восстановления %d, затраты %d дерева" % [s.hp, 25 - st.stock.wood])
	return s.hp == 160.0 and st.stock.wood == 19 and s.depot_wood == 7 and s.depot_stone == 6 and s.depot_iron == 3 and not st.hero_can_enter(s.cells[0]) and client.struct_event(client.structs[s.id]) == st.struct_event(s)


## До первой покупки герой разведал рудник. Клиент строит карту заново по зерну.
func _depot_map() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var ore := Vector3.ZERO
	for n in st.nodes:
		if n.kind == "iron" and n.pos.x < -100:
			ore = n.pos
			break
	if ore == Vector3.ZERO:
		return false
	h.pos = ore + Vector3(3, 0, 0)
	sim.tick(Defs.TICK)
	var store := _of_kind(st, "storehouse")
	h.pos = store.pos + Vector3(0, 0, 4)
	st.stock = {"wood": 95, "stone": 30, "iron": 10, "crystal": 0, "food": 0}
	sim.command(1, ["use"])
	sim.command(1, ["storehouse_up"])
	var joined := GameState.new(WorldMap.new(7))
	joined.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			var at := ore + Vector3(dx, 0, dz) * Defs.CELL
			var offer := joined.depot_offer(joined.heroes[1], at)
			if not offer.ok:
				continue
			sim.events.clear()
			sim.command(1, offer.cmd)
			for ev in sim.events:
				joined.apply(bytes_to_var(var_to_bytes(ev)))
			var s := _of_kind(joined, "depot")
			print("  мини-склад, разведка до покупки, жила %s, место %s" % [ore, offer.pos])
			return s != null and s.pos == offer.pos and joined.block == st.block and joined.stock.wood == 0 and joined.stock.stone == 0 and joined.stock.iron == 0
	return false


## Тревога начинается с попадания. Две казармы одной базы не делят лимит.
func _camp_alarm() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var ok := true
	for base in Defs.BASES.size():
		var bar := _camp_of(st, base, "camp_barracks")
		for s in st.structs:
			if s.camp == base and s.kind == "camp_barracks":
				_camp_up(s)
		var before := st.enemies.size()
		h.pos = bar.pos + Vector3.RIGHT * 3.0
		h.pos.y = st.ground(h.pos.x, h.pos.z)
		h.swing_dir = Vector3.RIGHT
		sim._sword_hit(h)
		ok = ok and st.enemies.size() == before and bar.hp == bar.max_hp
		h.swing_dir = Vector3.LEFT
		var seed_before := sim.rng.state
		sim._sword_hit(h)
		var count := st.enemies.size() - before
		var posts := {}
		var cells := {}
		for e: GameState.Enemy in st.enemies.values():
			if e.guard_post < 0 or e.camp != base:
				continue
			var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
			if not sim._enemy_can_enter(cell, false) or cells.has(cell) or st.camp_near(e.pos, 1.0):
				return false
			if Defs.ENEMIES[e.kind]["faction"] != Defs.BASES[base]["faction"] or not Defs.ENEMIES[e.kind].has("reach"):
				return false
			if st.structs[e.guard_post].camp != base or _xy(e.pos, st.structs[e.guard_post].pos) > 10.0:
				return false
			cells[cell] = true
			posts[e.guard_post] = int(posts.get(e.guard_post, 0)) + 1
		ok = ok and posts.size() == 2 and posts.values().count(2) == 2
		sim._sword_hit(h)
		print("  тревога %s: вышло %d, после второго удара %d" % [Defs.BASES[base]["faction"], count, st.enemies.size() - before])
		ok = ok and count == 4 and st.enemies.size() == before + 4 and bar.hp < bar.max_hp and sim.rng.state == seed_before
	return ok


## Каждый приём начинает рейд с нуля. Клич сам по себе дом не задевает.
func _camp_attacks() -> bool:
	var map := WorldMap.new(7)
	var ok := true
	for attack: String in ["меч", "арбалет", "круг", "щит", "клич", "веер", "отскок", "дождь"]:
		var st := GameState.new(map)
		var sim := Sim.new(st, 7)
		st.enemies.clear()
		var bar := _camp_of(st, 0, "camp_barracks")
		_camp_up(bar)
		var ranger := attack in ["арбалет", "веер", "отскок", "дождь"]
		var h := sim.add_hero(42, "hero_red" if ranger else "hero_meshy")
		h.ability_levels.fill(1)
		h.pos = bar.pos + Vector3.FORWARD * (6.0 if ranger or attack == "щит" else 3.0)
		h.pos.y = st.ground(h.pos.x, h.pos.z)
		match attack:
			"меч":
				sim.command(h.id, ["atk", Vector3.BACK])
			"арбалет":
				sim.command(h.id, ["shoot", Vector3.BACK])
			_:
				var slot := 1 if attack in ["круг", "веер"] else (2 if attack in ["щит", "отскок"] else 3)
				sim.command(h.id, ["ability", slot, bar.pos])
		if attack != "щит" and (bar.hp != bar.max_hp or not st.enemies.is_empty()):
			ok = false
		for i in ceili(Defs.RAIN_TIME / Defs.TICK) + 1:
			sim._tick_heroes(Defs.TICK)
			sim._tick_shots(Defs.TICK)
		var hit := attack != "клич"
		print("  %s: урон %.1f, вышло %d" % [attack, bar.max_hp - bar.hp, st.enemies.size()])
		ok = ok and (bar.hp < bar.max_hp) == hit and st.enemies.size() == (2 if hit else 0)
		if attack == "веер":
			ok = ok and is_equal_approx(bar.max_hp - bar.hp, Defs.FAN_DAMAGE)
		if attack == "дождь":
			ok = ok and is_equal_approx(bar.max_hp - bar.hp, Defs.RAIN_WAVES * Defs.RAIN_DAMAGE)
	return ok


func _camp_defense() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.enemies.clear()
	var h := sim.add_hero(1)
	var other := sim.add_hero(42)
	var shop := _camp_of(st, 0, "camp_workshop")
	var bar := _camp_of(st, 0, "camp_barracks")
	_camp_up(shop)
	_camp_up(bar)
	sim._damage_struct(shop, 1.0, shop.pos)
	if not st.enemies.is_empty():
		return false
	h.pos = shop.pos + Vector3.FORWARD * 3.0
	h.swing_dir = Vector3.BACK
	other.pos = bar.pos + Vector3.RIGHT * 3.0
	sim._sword_hit(h)
	if st.enemies.size() != 2:
		return false
	var guard: GameState.Enemy = st.enemies.values()[0]
	var mirror := GameState.new(st.map)
	for part in st.pack_dynamic():
		mirror.unpack_dynamic(part, other.id)
	var copy: GameState.Enemy = mirror.enemies.get(guard.id)
	var synced := copy != null and copy.kind == guard.kind and copy.camp >= 0 and _xy(copy.pos, guard.pos) < 0.02
	var separate := synced and not st.camp_near(guard.pos, 2.0) and not mirror.camp_near(copy.pos, 2.0)
	var seen := mirror.sight_at(copy.pos.x, copy.pos.z, 0.0) if synced else false
	for i in ceili(12.0 / Defs.TICK):
		sim.tick(Defs.TICK)
		if h.hp < h.max_hp:
			break
	var fought := h.hp < h.max_hp and other.hp == other.max_hp
	h.pos = Vector3.ZERO
	other.pos = h.pos
	# Своего героя клиент ведёт сам, очередной снимок не перепишет ему положение.
	mirror.heroes[other.id].pos = other.pos
	for i in ceili(12.0 / Defs.TICK):
		sim.tick(Defs.TICK)
	var home := true
	for e: GameState.Enemy in st.enemies.values():
		home = home and _xy(e.pos, e.home) < 2.0 and e.target_struct == -1 and not st.sight_at(e.pos.x, e.pos.z, 0.0)
	st.phase = "night"
	st.night_time = Defs.NIGHT_MIN
	sim._tick_phase(Defs.TICK)
	var dawn := st.wave_left == 0 and st.phase == "day" and guard.alive
	for part in st.pack_dynamic():
		mirror.unpack_dynamic(part, other.id)
	synced = synced and seen and not mirror.sight_at(copy.pos.x, copy.pos.z, 0.0)
	print("  охрана: снимок %s, отдельно %s, нападающий %s, возврат %s, рассвет %s" % [synced, separate, fought, home, dawn])
	return synced and separate and fought and home and dawn and _camp_pursuit()


func _camp_reinforce() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.enemies.clear()
	var h := sim.add_hero(1)
	var other := sim.add_hero(42)
	var bars: Array[GameState.Struct] = []
	for s in st.structs:
		if s.camp == 0 and s.kind == "camp_barracks":
			_camp_up(s)
			bars.append(s)
	var site := _camp_of(st, 0, "camp_workshop")
	site.hp = Defs.CAMP_SITE_HP
	h.pos = site.pos + Vector3.FORWARD * 3.0
	other.pos = h.pos
	sim._damage_struct(site, 0.0, site.pos, "sword", h.id)
	if not st.enemies.is_empty() or bars.size() != 2:
		return false
	sim._damage_struct(site, 1.0, site.pos, "sword", h.id)
	if st.enemies.size() != 4:
		return false
	var left: GameState.Enemy
	for e: GameState.Enemy in st.enemies.values():
		if e.guard_post == bars[0].id and left == null:
			left = e
		else:
			sim._damage_enemy(e, e.hp, "sword", h.id)
	st.time = 24.9
	sim._damage_struct(bars[1], bars[1].hp, bars[1].pos, "arrow", other.id)
	if st.enemies.size() != 4 or left == null:
		return false
	st.time = 25.0
	sim._damage_struct(site, 1.0, site.pos, "arrow", other.id)
	sim._damage_struct(site, 1.0, site.pos, "arrow", other.id)
	var count := 0
	for e: GameState.Enemy in st.enemies.values():
		if e.alive:
			if e.guard_post != bars[0].id:
				return false
			count += 1
			sim._damage_enemy(e, e.hp, "sword", other.id)
	st.time = 51.0
	sim.tick(Defs.TICK)
	var quiet := true
	for e: GameState.Enemy in st.enemies.values():
		quiet = quiet and not e.alive
	var before := st.enemies.size()
	_camp_up(bars[1])
	sim._damage_struct(site, 1.0, site.pos, "arrow", other.id)
	var back := st.enemies.size() == before + 4
	print("  охрана: после потерь %d, без атаки тихо %s, после отстройки %s" % [count, quiet, back])
	return count == 2 and quiet and back


## С дальних казарм к воротам через застроенный лагерь. Второй герой
## тоже ударил базу, после его гибели остаётся первый.
func _camp_pursuit() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var other := sim.add_hero(42)
	for s in st.structs:
		if s.camp >= 0:
			_camp_up(s)
	for base in Defs.BASES.size():
		st.phase_left = Defs.DAY_LEN
		st.enemies.clear()
		var wall := _camp_of(st, base, "camp_palisade")
		h.pos = sim._base_gate(base)
		other.pos = h.pos + Vector3.RIGHT
		other.alive = true
		other.hp = other.max_hp
		h.hp = h.max_hp
		sim._damage_struct(wall, 1.0, wall.pos, "arrow", h.id)
		sim._damage_struct(wall, 1.0, wall.pos, "arrow", other.id)
		if st.enemies.size() != 4:
			return false
		for i in ceili(16.0 / Defs.TICK):
			sim.tick(Defs.TICK)
			if other.hp < other.max_hp:
				break
		if h.hp < h.max_hp or other.hp == other.max_hp:
			print("  охрана %d не выбрала второго героя" % base)
			return false
		sim._damage_hero(other, other.max_hp)
		other.respawn = 60.0
		h.dodge_left = 20.0
		for i in ceili(12.0 / Defs.TICK):
			sim.tick(Defs.TICK)
		for e: GameState.Enemy in st.enemies.values():
			if e.guard_post >= 0 and (e.target_hero != h.id or e.act_seq == 0 or _xy(e.pos, h.pos) > 3.0):
				print("  охрана %d не дошла: %s от %s к %s" % [base, e.pos, e.home, h.pos])
				return false
		h.pos = Vector3.ZERO
		h.dodge_left = 0.0
		for i in ceili(14.0 / Defs.TICK):
			sim.tick(Defs.TICK)
		for e: GameState.Enemy in st.enemies.values():
			if e.guard_post >= 0 and _xy(e.pos, e.home) > 2.0:
				print("  охрана %d не вернулась: %s к %s" % [base, e.pos, e.home])
				return false
	print("  все четыре базы: к нападавшим и обратно через застроенный лагерь")
	return true


## Один герой уносит последнюю свободную единицу, напарник возвращается за остатком.
func _bag_remainder() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var other := sim.add_hero(42)
	var at := _crystal_fit(st, Vector3(44.0, 0.0, 18.0))
	h.pos = at
	other.pos = at
	other.carry = {"wood": 2, "stone": 3, "iron": 1, "crystal": 2, "food": 2}
	sim._damage_hero(other, other.hp)
	var dropped: GameState.Bag = st.bags.values()[0]
	var client := GameState.new(WorldMap.new(7))
	client.apply(["bag", dropped.id, at, dropped.carry.duplicate()])
	h.carry.stone = st.carry_cap() - 1
	sim.events.clear()
	sim._tick_heroes(Defs.TICK)
	var left := {"wood": 1, "stone": 3, "iron": 1, "crystal": 2, "food": 2}
	print("  мешок, одно место: взято %d, на земле %s" % [h.carry.wood, st.bags[dropped.id].carry if st.bags.has(dropped.id) else {}])
	if h.carried() != st.carry_cap() or h.carry.wood != 1 or dropped.carry.wood != 2 \
			or sim.events != [["bag", dropped.id, at, left], ["fx", "deposit", at, null, null]]:
		return false
	client.apply(sim.events[0].duplicate(true))
	for packet: Array in st.pack_dynamic():
		client.unpack_dynamic(packet, h.id)
	var fresh := GameState.new(WorldMap.new(7))
	fresh.unpack_full(st.pack_full())
	for world: GameState in [st, client, fresh]:
		var bag: GameState.Bag = world.bags.get(dropped.id)
		if bag == null or bag.pos != at or bag.kind != "" or bag.carry != left:
			return false
	if client.heroes[h.id].carry != h.carry:
		return false
	print("  остаток в событии и полном снимке совпал, ноша героя дошла в динамическом")
	sim.events.clear()
	for i in 3:
		sim._tick_heroes(Defs.TICK)
	if not sim.events.is_empty() or st.bags[dropped.id].carry != left:
		return false
	other.alive = true
	other.hp = other.max_hp
	other.respawn = 0.0
	sim._tick_heroes(Defs.TICK)
	if other.carry != left or not st.bags.is_empty() \
			or sim.events != [["bag", dropped.id, null, null], ["fx", "deposit", at, null, null]]:
		return false
	client.apply(sim.events[0])
	if not client.bags.is_empty():
		return false
	print("  напарник забрал %d, мешок исчез у обоих" % other.carried())

	# Десять кристаллов в мешке героя и такие же на земле после гибели чудовища.
	other.pos = at + Vector3(6, 0, 0)
	for kind: String in ["", "crystal"]:
		var row := ["bag", 7001, at, {"crystal": 10}]
		var fx := ["fx", "deposit", at, null, null]
		if kind == "crystal":
			row.append(kind)
			fx = ["fx", "crystal", at, 1, null]
		st.apply(row)
		sim.events.clear()
		for i in 3:
			sim._tick_heroes(Defs.TICK)
		if not sim.events.is_empty() or not st.bags.has(7001) or st.bags[7001].carry.crystal != 10:
			return false
		var before := int(h.carry.crystal)
		h.carry.stone -= 1
		sim._tick_heroes(Defs.TICK)
		var rest: GameState.Bag = st.bags.get(7001)
		if rest == null or rest.kind != kind or rest.carry.crystal != 9 or h.carry.crystal != before + 1:
			return false
		row[3] = {"crystal": 9}
		if sim.events != [row, fx]:
			return false
		print("  %s: при полной ноше 10 без событий, со свободным местом осталось 9" % ("россыпь" if kind == "crystal" else "мешок кристаллов"))
	return true


## Оба героя покупают свои чары. С запада цель видна со стены даже ночью.
func _volley_world(kind: String = "archer", swap: bool = false) -> Dictionary:
	var p := _forge_arms_world()
	var sim: Sim = p.sim
	var st: GameState = p.st
	var h: GameState.Hero = p.hero
	var r := sim.add_hero(123456789, "hero_red")
	r.pos = h.pos
	st.stock.crystal = 10
	sim.command(h.id, ["magic_buy", "ice" if swap else "fire", st.day])
	sim.command(r.id, ["magic_buy", "fire" if swap else "ice", st.day])
	h.ability_levels[2] = 1
	r.ability_levels[2] = 1
	h.pos = Vector3(-Defs.WALL, Defs.WALL_TOP, 6)
	r.pos = h.pos
	var u := sim._spawn_soldier(_bow_arm(st), kind)
	u.pos = h.pos + Vector3.BACK
	var e := _plant(sim, "orc", u.pos + Vector3.LEFT * 10.0)
	u.target = e.id
	st.apply(["phase", "night", st.day, 0.0])
	sim.events.clear()
	p.ranger = r
	p.bow = u
	p.foe = e
	return p


func _volley_fire() -> bool:
	var p := _volley_world()
	var sim: Sim = p.sim
	var u: GameState.Soldier = p.bow
	var e: GameState.Enemy = p.foe
	var second := _plant(sim, "orc", e.pos + Vector3.BACK * 0.8)
	var near := _plant(sim, "orc", e.pos + Vector3.RIGHT * 2.0)
	var far := _plant(sim, "orc", e.pos + Vector3.RIGHT * 4.0)
	e.hp = 12.0
	sim.command(p.hero.id, ["ability", 3, e.pos])
	sim._loose_archer(u, Defs.SOLDIERS[u.kind])
	sim._tick_shots(3.0)
	var rows: Dictionary = sim._tally.finish(sim.st).rows
	print("  огонь со стены, урон луков и рыцаря ", rows.archer.damage, " / ", rows.hero_meshy.damage)
	# Стрела задевает двоих, всплеск один. Добивание чарами оставляет помощь лучнику.
	return not e.alive and near.max_hp - near.hp == 6.0 and second.max_hp - second.hp == 15.0 \
		and far.hp == far.max_hp and rows.archer.damage == 18.0 and rows.archer.assists == 1 \
		and rows.hero_meshy.damage == 15.0 and rows.hero_meshy.kills == 1 and rows.hero_red.damage == 0.0 \
		and p.hero.xp == Defs.HERO_XP_KILL and u.kills == 0 and u.xp == 18 + Defs.XP_ASSIST


func _volley_ice() -> bool:
	var p := _volley_world("longbow")
	var sim: Sim = p.sim
	var e: GameState.Enemy = p.foe
	var other := _plant(sim, "orc", e.pos + Vector3.BACK * 0.7)
	sim.command(p.ranger.id, ["ability", 3, p.ranger.pos])
	sim._loose_archer(p.bow, Defs.SOLDIERS.longbow)
	sim._tick_shots(3.0)
	print("  лёд длинного лука, замедление ", e.slow, " с")
	if not is_equal_approx(e.slow, 1.2) or sim._slow_mul(e) >= 1.0 or other.slow > 0.0 or e.max_hp - e.hp != 24.0:
		return false
	# Следующий выстрел после попадания уже не продлевает холод.
	e.slow = 0.2
	sim._loose_archer(p.bow, Defs.SOLDIERS.longbow)
	sim._tick_shots(3.0)
	if e.slow != 0.2 or e.max_hp - e.hp != 48.0:
		return false
	sim._damage_enemy(e, 999.0, "sword", p.hero.id)
	print("  вторая стрела без чар, опыт следопытки за помощь ", p.ranger.xp)
	return p.ranger.xp == Defs.HERO_XP_ASSIST and p.hero.xp == Defs.HERO_XP_KILL


func _volley_heroes() -> bool:
	for ranger in [false, true]:
		var p := _volley_world("archer", true)
		var sim: Sim = p.sim
		var h: GameState.Hero = p.ranger if ranger else p.hero
		var u: GameState.Soldier = p.bow
		var target := h.pos + Vector3.LEFT * 19.0
		var far := sim._spawn_soldier(_bow_arm(sim.st), "archer")
		far.pos = target
		sim.command(h.id, ["ability", 1, target])
		sim._tick_heroes(1.0)
		if u.get("volley") != "":
			return false
		var key := h.enchant
		h.enchant = ""
		sim.command(h.id, ["ability", 3, target])
		sim._tick_heroes(25.0)
		if u.get("volley") != "":
			return false
		h.enchant = key
		sim.command(h.id, ["ability", 3, target])
		if u.get("volley") != key or far.get("volley") != "" or (h.rain_left > 0.0) != ranger or (h.aura_left > 0.0) == ranger:
			return false
		# Залпы дождя и тики ауры не заряжают пришедших позже.
		far.pos = h.pos
		sim._tick_heroes(1.0)
		sim.command(h.id, ["ability", 3, target])
		if far.get("volley") != "":
			return false
	print("  клич и дождь берут лучников у героя только в момент применения")
	return true


func _volley_targets() -> bool:
	var p := _volley_world()
	var sim: Sim = p.sim
	var h: GameState.Hero = p.hero
	var yard := _bow_arm(sim.st)
	var skip: Array[GameState.Soldier] = []
	for kind: String in ["archer", "longbow", "archer", "musketeer", "swordsman", "mage", "archer"]:
		var u := sim._spawn_soldier(yard, kind)
		u.pos = h.pos
		skip.append(u)
	skip[0].hidden = true
	skip[1].alive = false
	skip[2].crew = 1
	skip[6].pos += Vector3.UP * (Defs.AURA_RADIUS + 0.1)
	# Дальний добавлен первым. При одинаковом расстоянии остаётся меньший номер.
	var line: Array[GameState.Soldier] = []
	for z: float in [8.0, 4.0, -4.0, 2.0]:
		var u := sim._spawn_soldier(yard, "longbow")
		u.pos = h.pos + Vector3.BACK * z
		line.append(u)
	if not sim.st.has_method("volley_targets"):
		return false
	var preview: Dictionary = sim.st.call("volley_targets", h)
	if preview.near != 5 or preview.ids != PackedInt32Array([p.bow.id, line[3].id, line[1].id]):
		return false
	print("  в зоне ", preview.near, ", получат чары ", preview.ids.size())
	sim.command(h.id, ["ability", 3, h.pos])
	skip.append_array([line[0], line[2]])
	for u in skip:
		if u.get("volley") != "":
			return false
	for u: GameState.Soldier in [p.bow, line[3], line[1]]:
		if u.get("volley") != "fire":
			return false
	sim.command(p.ranger.id, ["ability", 3, h.pos])
	print("  три ближайших свободных, второй герой не меняет уже выданные чары")
	return line[1].get("volley") == "fire" and line[2].get("volley") == "ice"


func _volley_spend() -> bool:
	var p := _volley_world()
	var sim: Sim = p.sim
	var u: GameState.Soldier = p.bow
	var e: GameState.Enemy = p.foe
	var spec: Dictionary = Defs.SOLDIERS.archer
	sim.command(p.ranger.id, ["ability", 3, p.ranger.pos])
	# Пока лучник натягивал тетиву, цель пропала. Пауза после замаха остаётся штатной.
	u.target = -1
	sim._begin_soldier(u)
	sim._move_soldier(u, spec.alen)
	if u.get("volley") != "ice" or u.cd != spec.cd or not sim.st.shots.is_empty():
		return false
	sim._tick_soldiers(spec.cd)
	u.target = e.id
	sim._begin_soldier(u)
	sim._move_soldier(u, spec.alen)
	if u.cd != spec.cd or sim.st.shots.size() != 1:
		return false
	e.pos += Vector3.BACK * 3.0
	sim._tick_shots(3.0)
	if e.hp != e.max_hp or u.get("volley") != "" or e.slow > 0.0:
		return false
	sim._tick_heroes(1.0)
	sim.command(p.ranger.id, ["ability", 3, e.pos])
	sim._loose_archer(u, Defs.SOLDIERS.archer)
	sim._tick_shots(3.0)
	print("  отмена сохраняет заряд, промах тратит, следующая стрела обычная")
	return e.max_hp - e.hp == 9.0 and e.slow == 0.0


func _volley_expiry() -> bool:
	var p := _volley_world()
	var sim: Sim = p.sim
	var u: GameState.Soldier = p.bow
	u.cd = 10.0
	sim.command(p.hero.id, ["ability", 3, p.hero.pos])
	sim._tick_soldiers(4.9)
	if u.get("volley") != "fire":
		return false
	sim._tick_soldiers(0.2)
	print("  срок истёк во время перезарядки")
	return u.get("volley") == "" and u.cd > 0.0


func _volley_loss() -> bool:
	var p := _volley_world()
	var sim: Sim = p.sim
	var h: GameState.Hero = p.hero
	var guard := sim._spawn_soldier(_bow_arm(sim.st), "archer")
	var last := sim._spawn_soldier(_bow_arm(sim.st), "archer")
	guard.pos = h.pos
	last.pos = h.pos
	sim.command(h.id, ["ability", 3, h.pos])
	if last.get("volley") != "fire":
		return false
	sim._damage_soldier(p.bow, 999.0)
	sim._bind_crew(_of_kind(sim.st, "gatetower"), guard)
	if p.bow.get("volley") != "" or guard.get("volley") != "" or last.get("volley") != "fire":
		return false
	sim._damage_hero(h, 999.0)
	print("  смерть бойца, назначение в расчёт и гибель героя снимают заряды")
	return last.get("volley") == ""


func _volley_net() -> bool:
	var p := _volley_world()
	var sim: Sim = p.sim
	var st := sim.st
	var u: GameState.Soldier = p.bow
	var live := GameState.new(st.map)
	live.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	var plain := st.pack_dynamic()
	sim.command(p.ranger.id, ["ability", 3, p.foe.pos])
	var issued := sim.events.duplicate(true)
	for ev: Array in sim.events:
		live.apply(bytes_to_var(var_to_bytes(ev)))
	if live.soldiers[u.id].get("volley") != "ice":
		return false
	live.unpack_dynamic(plain[0], -1)
	sim.events.clear()
	var late := GameState.new(st.map)
	late.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	var charged := st.pack_dynamic()
	print("  пакет солдат без заряда и с зарядом ", plain[0][9].size(), " / ", charged[0][9].size(), " байт")
	if charged[0][9].size() - plain[0][9].size() != 6:
		return false
	for copy: GameState in [live, late]:
		var bow: GameState.Soldier = copy.soldiers[u.id]
		if bow.get("volley") != "ice" or bow.get("volley_owner") != p.ranger.id or bow.get("volley_left") != 5.0:
			return false
	sim._loose_archer(u, Defs.SOLDIERS.archer)
	for ev: Array in sim.events:
		live.apply(bytes_to_var(var_to_bytes(ev)))
	live.unpack_dynamic(charged[0], -1)
	if live.soldiers[u.id].get("volley") != "":
		return false
	var flight: Array = bytes_to_var(var_to_bytes(st.pack_dynamic()[0]))
	late.unpack_dynamic(flight, -1)
	for ev: Array in issued:
		late.apply(ev)
	print("  события, полный снимок, опоздавший снимок и цвет летящей стрелы")
	return late.soldiers[u.id].get("volley") == "" and late.shots.size() == 1 \
		and late.shots.values()[0].enchant == "ice" and flight[9].size() == plain[0][9].size()


func _volley_dawn() -> bool:
	var p := _volley_world()
	var sim: Sim = p.sim
	var st := sim.st
	var reserve := sim._spawn_soldier(_bow_arm(st), "archer")
	reserve.pos = p.hero.pos
	sim.command(p.hero.id, ["ability", 3, p.hero.pos])
	sim._loose_archer(p.bow, Defs.SOLDIERS.archer)
	if reserve.get("volley") != "fire":
		return false
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	var old := st.pack_dynamic()
	var dawn := ["phase", "day", st.day + 1, Defs.DAY_LEN]
	st.apply(dawn)
	late.apply(dawn)
	late.unpack_dynamic(old[0], -1)
	for copy: GameState in [st, late]:
		if copy.soldiers[reserve.id].get("volley") != "" or copy.shots.values()[0].enchant != "":
			return false
	sim._tick_shots(3.0)
	print("  рассвет гасит чары у лучника и на летящей стреле")
	return p.foe.max_hp - p.foe.hp == 9.0


## Повреждение удешевляет пролом стены и ворот, но секция кольца открывается пешим только в руинах.
func _ring_paths() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var sec := _struct_near(st, "rwall", Vector3(12, 0, Defs.RING))
	var gate := _struct_near(st, "rgate", Vector3(0, 0, Defs.RING))
	var h := sim.add_hero(1)
	h.pos = sec.pos + Vector3(0, 0, 5.2)
	st.stock["stone"] = 200
	st.stock["wood"] = 200
	sim.command(h.id, ["use"])
	if not sec.alive() or not gate.alive():
		return false
	var cell := WorldMap.cell_of(sec.pos.x, sec.pos.z)
	var others := [_of_kind(st, "wall"), _of_kind(st, "gate"), gate]
	var full := sim._dial_pen_of(false)
	var ok := true
	for pct: int in [100, 39, 0]:
		if pct == 39:
			for s: GameState.Struct in others:
				sim._damage_struct(s, s.max_hp * 0.61, s.pos)
			sim._damage_struct(sec, sec.max_hp * 0.61, sec.pos)
		elif pct == 0:
			sim._damage_struct(sec, sec.hp, sec.pos)
		sim._rebuild_fields()
		var walk := sim._dial_pen_of(false)
		var climb := sim._dial_pen_of(true)
		var open := pct == 0
		print("  кольцо %d%%: штраф пешим %d, лазающим %d, путь %d / %d" % [pct, walk[cell], climb[cell], sim._field[cell], sim._field_climb[cell]])
		ok = ok and walk[cell] == (0 if open else -1) and climb[cell] == (0 if open else 40)
		ok = ok and (sim._field[cell] < Sim.INF) == open and sim._field_climb[cell] < Sim.INF
		ok = ok and sim._enemy_can_enter(cell, false) == open and sim._enemy_can_enter(cell, true)
		if pct == 39:
			for s: GameState.Struct in others:
				var c := s.cells[0]
				print("  %s: штраф пешим %d → %d, лазающим %d" % [s.kind, full[c], walk[c], climb[c]])
				ok = ok and full[c] > 0 and walk[c] == full[c] / 2 and climb[c] == 40
	return ok


## Два игрока видят общую историю. Старый клик, смерть и дальность не обходят второй этап.
func _chronicle() -> bool:
	var ok := true
	var endings := {}
	var events := {}
	for seed_value in [3, 7, 11, 19, 23]:
		var st := GameState.new(WorldMap.new(seed_value))
		var sim := Sim.new(st, seed_value)
		var a := sim.add_hero(1)
		var b := sim.add_hero(2, "hero_red")
		if not st.has_method("story_entry"):
			print("  у вылазки нет истории и продолжения")
			return false
		var way := 0 if seed_value < 10 else 1
		var first: Dictionary = st.call("story_entry", a)
		if seed_value == 23:
			st.day = 20
			var missed: Dictionary = st.call("story_entry", a)
			ok = missed.title != first.title and ok
		else:
			for chapter in 4:
				st.day = 1 + chapter * 5
				var step: Dictionary = st.call("story_entry", a)
				var old: Array = step.actions[way].cmd
				a.pos = Vector3(140, 0, 140)
				sim.command(1, old)
				a.pos = step.target
				a.alive = false
				sim.command(1, old)
				a.alive = true
				ok = st.call("story_entry", a).actions.size() == 2 and ok
				sim.command(1, old)
				var next: Dictionary = st.call("story_entry", b)
				if next.actions.size() != 1 or next.target == step.target:
					return false
				b.pos = next.target
				sim.command(2, old)
				sim.command(2, next.actions[0].cmd)
				var once := st.stock.duplicate()
				sim.command(2, next.actions[0].cmd)
				ok = st.stock == once and st.call("story_entry", a).actions.is_empty() and ok
				st.day += 1
				var chance: Dictionary = st.call("encounter_entry", a)
				events[chance.title] = true
				a.pos = chance.target
				sim.command(1, chance.actions[0].cmd)
				ok = st.call("encounter_entry", b).actions.is_empty() and ok
		st.day = 20
		st.phase = "night"
		st.night_time = Defs.NIGHT_MAX
		sim._tick_phase(0.1)
		var client := GameState.new(WorldMap.new(seed_value))
		for ev: Array in sim.events:
			if ev[0] == "chronicle":
				client.apply(ev)
		ok = client.get("chronicle") == st.get("chronicle") and ok
		client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
		var end: Array = st.call("epilogue")
		endings[end[0]] = true
		ok = client.call("epilogue") == end and client.over == "victory" and ok
	print("  исходы ", endings.keys(), ", встречи ", events.keys(), ", этапы и кооп ", ok)
	return ok and endings.size() >= 3 and events.size() >= 3


## Помощь из долины бережёт либо стену, либо ворота, только в общий штурм.
func _tale_guard() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var wall := _struct_near(st, "wall", Vector3(-16, 0, -Defs.WALL))
	var gate := _struct_near(st, "gate", Vector3(0, 0, Defs.WALL))
	var ok := true
	var initial := st.pack_full()
	for way in [0, 1]:
		st.day = 1
		st.phase = "day"
		st.chronicle.routes[0] = 0
		var step := st.story_entry(h)
		h.pos = step.target
		sim.command(1, ["chronicle", 1, false, 0, 0.5])
		sim.command(1, ["chronicle", 1, false, 1, way])
		sim.command(1, ["chronicle", 1, true, 0, way])
		ok = st.chronicle.routes[0] == 0 and ok
		sim.command(1, step.actions[way].cmd)
		var next := st.story_entry(h)
		h.pos = next.target
		st.day = 2
		sim.command(1, next.actions[0].cmd)
		ok = st.chronicle.routes[0] == way + 1 and ok
		sim.command(1, st.story_entry(h).actions[0].cmd)
		st.phase = "night"
		for night in [4, 5, 10]:
			st.day = night
			for section in [wall, gate]:
				var before: float = section.hp
				sim._damage_struct(section, 10.0, section.pos, "orc")
				var damage: float = before - section.hp
				var protected: bool = night == 5 and (section == wall if way == 0 else section == gate)
				ok = is_equal_approx(damage, (9.0 if way == 0 else 8.0) if protected else 10.0) and ok
				if night == 5:
					print("  путь %d, %s, урон %.1f" % [way, section.kind, damage])
	ok = initial.chronicle.routes[0] == 0 and ok
	return ok


# Используем готовую команду журнала, в том числе когда кнопка недоступна.
func _relic_book(st: GameState, h: GameState.Hero) -> Array:
	return st.call("relic_entries", h) if st.has_method("relic_entries") else []


func _relic_click(sim: Sim, h: GameState.Hero, slot: int, choice: int = 0) -> bool:
	var book := _relic_book(sim.st, h)
	if book.size() != 2 or book[slot].actions.size() <= choice:
		return false
	var action: Dictionary = book[slot].actions[choice]
	if not action.ok or action.cmd[0] != "relic":
		return false
	sim.command(h.id, action.cmd)
	return _relic_book(sim.st, h)[slot].stage != book[slot].stage


# Идём от южных ворот по соседним клеткам. Проверяем и середину каждого шага,
# иначе между двумя свободными центрами можно пропустить дерево.
func _relic_paths(st: GameState, goals: Array) -> bool:
	var queue := PackedInt32Array([WorldMap.cell_of(1, Defs.WALL + 3)])
	var visited := {queue[0]: true}
	var cursor := 0
	while cursor < queue.size():
		var cell := queue[cursor]
		cursor += 1
		var p := WorldMap.cell_center(cell)
		for i in range(goals.size() - 1, -1, -1):
			if _xy(p, goals[i]) <= Defs.REACH:
				goals.remove_at(i)
		if goals.is_empty():
			return true
		for step: int in [1, -1, Defs.GRID, -Defs.GRID]:
			var next := cell + step
			if visited.has(next):
				continue
			var q := WorldMap.cell_center(next)
			if not st.hero_fits(q.x, q.z) or not st.hero_fits((q.x + p.x) * 0.5, (q.z + p.z) * 0.5):
				continue
			visited[next] = true
			queue.append(next)
	return false


func _relic_sites() -> bool:
	for seed_value: int in [1, 7, 42, 113, 2027]:
		var st := GameState.new(WorldMap.new(seed_value))
		var sim := Sim.new(st, seed_value)
		var goals := []
		var names := {}
		for look: String in ["hero_red", "hero_meshy"]:
			var h := sim.add_hero(10 + names.size(), look)
			var book := _relic_book(st, h)
			if book.size() != 2 or _xy(book[1].target, Vector3.ZERO) <= _xy(book[0].target, Vector3.ZERO):
				return false
			for i in 2:
				var row: Dictionary = book[i]
				if names.has(row.title) or row.lore == "" or row.effect == "" or row.hint == "" or row.stage == "":
					return false
				names[row.title] = true
				var target: Vector3 = row.target
				var found := false
				for s in st.structs:
					if i == 0 and s.kind == "watchtower" and s.pos.z > Defs.WALL and absf(s.pos.x) < 3.0:
						found = _xy(s.pos, target) < 3.0
					if i == 1 and s.kind == "bridge" and (s.pos.x > 0) == (look == "hero_red"):
						found = _xy(s.pos, target) <= 8.0
				if not found or not st.hero_fits(target.x, target.z):
					return false
				for e: GameState.Enemy in st.enemies.values():
					if _xy(e.pos, target) <= Defs.AGGRO_CAMP + Defs.REACH:
						return false
				if row.actions.size() != 1 or row.actions[0].ok or row.actions[0].text == "":
					return false
				goals.append(target)
				h.pos = target + Vector3.BACK * (Defs.REACH + 0.1)
				sim.command(h.id, row.actions[0].cmd)
				if _relic_book(st, h)[i].stage != row.stage:
					return false
				h.pos = target
				if i == 1:
					# У разрушенного моста можно встать на ближнем берегу.
					for s in st.structs:
						if s.kind == "bridge" and (s.pos.x > 0) == (look == "hero_red"):
							s.hp = 0.0
					h.pos.z += Defs.REACH - 0.1
					h.pos.y = st.ground(h.pos.x, h.pos.z)
					if not st.hero_fits(h.pos.x, h.pos.z):
						return false
				if not _relic_click(sim, h, i):
					return false
		for s in st.structs:
			if s.kind == "bridge":
				s.hp = s.max_hp
		if goals[0] != goals[2] or goals[1] == goals[3] or not _relic_paths(st, goals):
			return false
		print("  зерно %d — обе личные находки доступны каждому от южных ворот" % seed_value)
	return true


func _relic_choices() -> bool:
	var pack := _forge_arms_world()
	var sim: Sim = pack.sim
	var st: GameState = pack.st
	var h: GameState.Hero = pack.hero
	var other := sim.add_hero(22)
	var stock := st.stock.duplicate()
	var book := _relic_book(st, h)
	if book.size() != 2:
		return false
	var take: Array = book[0].actions[0].cmd
	sim.events.clear()
	sim.command(h.id, take)
	h.pos = Vector3(NAN, 0, 0)
	sim.command(h.id, take)
	h.pos = book[0].target
	other.pos = h.pos
	sim.command(other.id, take)
	sim.command(999, take)
	st.phase = "night"
	sim.command(h.id, take)
	st.phase = "day"
	h.mount = 7
	sim.command(h.id, take)
	h.mount = -1
	h.alive = false
	sim.command(h.id, take)
	h.alive = true
	st.over = "victory"
	sim.command(h.id, take)
	st.over = ""
	for bad: Array in [["relic"], ["relic", take[1]], ["relic", take[1], 1.0], ["relic", 1, 1],
			["relic", "fake", 1], ["relic", take[1], 2], ["relic", take[1], 1, other.id]]:
		sim.command(h.id, bad)
	if not sim.events.is_empty() or _relic_book(st, other)[0].stage != book[0].stage or not _relic_click(sim, h, 0):
		return false
	var item: Dictionary = _relic_book(st, h)[0]
	if item.actions.size() != 2 or item.target != pack.forge.pos or item.actions[0].ok or item.actions[1].ok:
		return false
	var gift: Array = item.actions[0].cmd
	sim.events.clear()
	sim.command(h.id, take)
	sim.command(h.id, gift)
	h.pos = pack.forge.pos
	pack.forge.built = false
	sim.command(h.id, gift)
	pack.forge.built = true
	pack.forge.hp = 0
	sim.command(h.id, gift)
	pack.forge.hp = pack.forge.max_hp
	if not sim.events.is_empty() or not _relic_click(sim, h, 0):
		return false
	var chosen: Dictionary = _relic_book(st, h)[0]
	if chosen.actions.size() != 1 or chosen.actions[0].ok or chosen.effect == item.effect:
		return false
	sim.events.clear()
	sim.command(h.id, gift)
	sim.command(h.id, item.actions[1].cmd)
	sim.command(h.id, chosen.actions[0].cmd)
	st.day = 3
	sim._hero_xp(other, 400)
	sim.command(h.id, chosen.actions[0].cmd)
	if not sim.events.is_empty() or _relic_book(st, h)[0].stage != chosen.stage:
		return false
	sim._hero_xp(h, 100)
	if not _relic_click(sim, h, 0):
		return false
	sim.events.clear()
	sim.command(h.id, chosen.actions[0].cmd)
	var final: Dictionary = _relic_book(st, h)[0]
	print("  подмена героя, расстояние, ночь, гибель, руины, повтор и личный опыт")
	return sim.events.is_empty() and final.actions.is_empty() and final.effect != chosen.effect \
		and final.target == Vector3.INF and st.stock == stock and h.ability_points == 2


func _relic_net() -> bool:
	var pack := _forge_arms_world()
	var sim: Sim = pack.sim
	var st: GameState = pack.st
	var h := sim.add_hero(13, "hero_red")
	var client := GameState.new(WorldMap.new(7))
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	var mine: GameState.Hero = client.heroes[h.id]
	var old := st.pack_dynamic()
	var start := _relic_book(st, h)
	if start.size() != 2 or _relic_book(client, mine) != start:
		return false
	sim.events.clear()
	for i in 2:
		h.pos = start[i].target
		if not _relic_click(sim, h, i):
			return false
		h.pos = pack.forge.pos
		if not _relic_click(sim, h, i, i):
			return false
	st.day = 6
	client.day = st.day
	if not _relic_click(sim, h, 1):
		return false
	var expected := _relic_book(st, h)
	var events: Array = bytes_to_var(var_to_bytes(sim.events))
	events.reverse()
	for ev in events:
		client.apply(ev)
		client.apply(ev)
	for packet in old:
		client.unpack_dynamic(packet, h.id)
	if _relic_book(client, mine) != expected:
		return false
	client = GameState.new(WorldMap.new(7))
	client.day = st.day
	for packet in st.pack_dynamic():
		client.unpack_dynamic(bytes_to_var(var_to_bytes(packet)), -1)
	if _relic_book(client, client.heroes[h.id]) != expected:
		return false
	sim._damage_hero(h, 999.0)
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	mine = client.heroes[h.id]
	if mine.alive or _relic_book(client, mine) != _relic_book(st, h) or _relic_book(st, h)[0].actions[0].ok:
		return false
	sim._tick_heroes(h.respawn + Defs.TICK)
	if not h.alive or _relic_book(st, h) != expected:
		return false
	sim.remove_hero(h.id)
	sim.remove_hero(pack.hero.id)
	var back := sim.add_hero(77, "hero_red")
	var knight := sim.add_hero(13, "hero_meshy")
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	for ev in events:
		client.apply(ev)
	print("  события и старый пакет, полный и подвижный снимки, возрождение, смена места и номера")
	if back.slot == h.slot or _relic_book(st, back) != expected or _relic_book(client, client.heroes[77]) != expected \
			or _relic_book(st, knight) != _relic_book(client, client.heroes[13]) or _relic_book(st, knight)[0].stage != start[0].stage:
		return false
	for i in 2:
		knight.pos = _relic_book(st, knight)[i].target
		if not _relic_click(sim, knight, i):
			return false
		knight.pos = pack.forge.pos
		if not _relic_click(sim, knight, i, 1 - i) or not _relic_click(sim, knight, i):
			return false
	var size := var_to_bytes(st.pack_dynamic()[0]).size()
	print("  снимок с четырьмя находками и дарами — %d байт" % size)
	return size <= 1280 and _relic_book(st, back) == expected


func _relic_combat() -> bool:
	for choice in 2:
		var pack := _forge_arms_world()
		var sim: Sim = pack.sim
		var st: GameState = pack.st
		var h: GameState.Hero = pack.hero
		var r := sim.add_hero(9, "hero_red")
		if _relic_book(st, h).size() != 2:
			return false
		var start := Vector3(1, st.ground(1, 41), 41)
		for rank in range(1, 4):
			for hero: GameState.Hero in [h, r]:
				for i in 2:
					var row: Dictionary = _relic_book(st, hero)[i]
					hero.pos = row.target if rank == 1 else pack.forge.pos
					if rank == 3:
						st.day = 3 + 2 * i
						if _relic_book(st, hero)[i].actions[0].ok:
							return false
						st.day += 1
					if not _relic_click(sim, hero, i, choice if rank == 2 else 0):
						return false
				hero.pos = start
				HeroTechniques.cancel(hero)
				hero.ability_cd.fill(0)
			pack.forge.hp = 0.0
			var edge := Defs.SPIN_RADIUS + float(Defs.ENEMIES.orc.r) + 0.4
			var e := _plant(sim, "orc", start + Vector3.BACK * edge)
			var f := _plant(sim, "orc", start + Vector3.BACK)
			h.hp = 60.0
			sim.command(h.id, ["ability", 1, e.pos])
			HeroTechniques.tick(sim, h, Defs.SWING_DELAY + 0.01)
			var push: float = [0.0, 1.0, 1.6][rank - 1] if choice == 0 else 0.0
			var heal: float = [0, 6, 10][rank - 1] if choice == 1 else 0.0
			if h.hp != 60.0 + heal or not is_equal_approx(_xy(start, e.pos), edge + Defs.SPIN_PUSH + push):
				return false
			h.act = "attack"
			h.combo = 2
			HeroTechniques.begin_swing(h)
			if not is_equal_approx(h.combo_left, Defs.COMBO_WINDOW + 0.35):
				return false
			var bonus: float = [0, 10, 16][rank - 1] if choice == 0 else 0.0
			var refund: float = [0.0, 0.6, 1.0][rank - 1] if choice == 1 else 0.0
			var cd := h.ability_cd[0]
			var before := f.hp
			HeroTechniques.sword_hit(sim, h, f, 10.0)
			HeroTechniques.sword_hit(sim, h, e, 10.0, false)
			if before - f.hp != 15.0 + bonus or not is_equal_approx(h.ability_cd[0], cd - refund):
				return false
			e.alive = false
			f.alive = false
			r.shoot_cd = 0.0
			r.gear = "speed"
			sim.command(r.id, ["shoot", Vector3.BACK])
			if not is_equal_approx(r.shoot_cd, (Defs.BOLT_CD - 0.08) / (1.0 + Defs.SHOT_HASTE)):
				return false
			st.shots.clear()
			sim.command(r.id, ["ability", 1, start + Vector3.BACK])
			var extra: float = [0, 4, 7][rank - 1] if choice == 0 else 0.0
			var faster: float = [0.0, 0.8, 1.3][rank - 1] if choice == 1 else 0.0
			if st.shots.size() != Defs.FAN_COUNT + 2 or not is_equal_approx(r.ability_cd[0], Defs.RANGER_CD[0] - faster):
				return false
			for shot: GameState.Shot in st.shots.values():
				if shot.dmg != Defs.FAN_DAMAGE + extra or shot.owner != r.id:
					return false
			r.ability_levels = [1, 1, 1]
			HeroTechniques.cancel(r)
			sim.command(r.id, ["ability", 2, start + Vector3.BACK])
			var leap: float = [0.0, 1.5, 2.5][rank - 1] if choice == 0 else 0.0
			if not is_equal_approx(r.ability_cd[1], Defs.RANGER_CD[1] - leap):
				return false
			HeroTechniques.cancel(r)
			var rain := Defs.RAIN_RADIUS + float(Defs.ENEMIES.orc.r)
			var near := _plant(sim, "orc", start + Vector3.BACK * (rain + 0.6))
			var far := _plant(sim, "orc", start + Vector3.BACK * (rain + 1.1))
			sim.command(r.id, ["ability", 3, start])
			HeroTechniques.tick(sim, r, Defs.RAIN_INTERVAL + 0.01)
			if (near.hp < near.max_hp) != (choice == 1 and rank >= 2) or (far.hp < far.max_hp) != (choice == 1 and rank == 3):
				return false
			near.alive = false
			far.alive = false
			pack.forge.hp = pack.forge.max_hp
		print("  четыре предмета в бою — три ступени, вариант дара %d" % (choice + 1))
	return true


func _relic_gear() -> bool:
	var sync: Callable = HeroGearView.sync
	if sync.get_argument_count() < 3:
		return false
	var pack := _forge_arms_world()
	var sim: Sim = pack.sim
	sim.st.day = 6
	for h: GameState.Hero in [pack.hero, sim.add_hero(12, "hero_red")]:
		var model := "hero_red" if h.look == "hero_red" else "hero_knight"
		var view := UnitView.new()
		view.set_meta("model", model)
		view.setup(model, Color.WHITE, Color.BLUE)
		var ok := true
		for i in 2:
			for rank in range(1, 4):
				h.pos = _relic_book(sim.st, h)[i].target if rank == 1 else pack.forge.pos
				ok = _relic_click(sim, h, i) and ok
				for repeat in 2:
					sync.call(view, h.gear, h)
				var count := 0
				for part: MeshInstance3D in view._meshes:
					if part.name.begins_with("relic_") and part.visible:
						var hold := part.get_parent() as BoneAttachment3D
						ok = ok and hold != null and hold.bone_idx >= 0 and part.material_overlay != null
						count += 1
				ok = ok and count == i * 3 + rank
			h.gear = "speed" if h.look == "hero_red" else "blade"
		view.free()
		if not ok:
			return false
		print("  %s — оба наплечника, крепление к скелету и три ступени" % model)
	return true


## Дубовый зубец расширяет и область срабатывания автоматического приёма.
func _relic_auto_range() -> bool:
	const Auto := preload("res://scripts/core/auto_techniques.gd")
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	h.pos = Vector3(1, st.ground(1, 41), 41)
	var length := Defs.SPIN_RADIUS + float(Defs.ENEMIES.orc.r) + Defs.RELIC_SPIN_RADIUS * 0.5
	var enemies: Array[GameState.Enemy] = []
	for dir: Vector3 in [Vector3.BACK, Vector3.FORWARD]:
		enemies.append(_plant(sim, "orc", h.pos + dir * length))
	var before := Auto.choose(st, h, 1, enemies)
	h.relics["oak"] = 1
	var after := Auto.choose(st, h, 1, enemies)
	print("  автоудар без зубца ", before, ", с зубцом ", after)
	return before.is_empty() and not after.is_empty()


## Два нажатия одного героя не заменяют согласие напарника. Между нажатиями
## клиент знает о предложении только из надёжного события или полного снимка.
func _horn_vote() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.require_horn_day = true
	sim.add_hero(1)
	sim.add_hero(37)
	var client := GameState.new(st.map)
	client.unpack_full(st.pack_full())
	var left := st.phase_left
	sim.events.clear()
	sim.command(37, ["horn", st.day, "offer"])
	if st.phase_left != left or _fx_has(sim, "horn") or _fx_has(sim, "bell"):
		print("  первое предложение изменило время до заката: ", left, " → ", st.phase_left)
		return false
	for ev in sim.events:
		client.apply(ev)
	var joined := GameState.new(st.map)
	joined.unpack_full(st.pack_full())
	for side: GameState in [st, client, joined]:
		if side.horn_by != 37 or side.phase_left != left:
			return false
		var mine := side.horn_offer(37)
		var other := side.horn_offer(1)
		if mine.cmd != ["horn", st.day, "cancel"] or not "Q — отменить" in mine.text:
			return false
		if other.cmd != ["horn", st.day, "confirm"] or not "Q — подтвердить" in other.text:
			return false
	sim.events.clear()
	sim.command(1, ["horn"])
	sim.command(37, ["horn", st.day, "solo"])
	sim.command(37, ["horn", st.day, "offer"])
	sim.command(37, ["horn", st.day, "confirm"])
	if st.horn_by != 37 or st.phase_left != left or not sim.events.is_empty():
		return false
	sim.command(37, client.horn_offer(37).cmd)
	sim.command(1, joined.horn_offer(1).cmd)
	for ev in sim.events:
		client.apply(ev)
	if st.horn_by != 0 or client.horn_by != 0 or st.phase_left != left:
		return false
	# Уходит тот, кто ещё не ответил. Даже если вернётся с новым номером, голос сброшен.
	sim.events.clear()
	sim.command(1, st.horn_offer(1).cmd)
	if st.horn_by != 1:
		return false
	sim.remove_hero(37)
	sim.add_hero(53)
	for ev in sim.events:
		client.apply(ev)
	if st.horn_by != 0 or client.horn_by != 0 or st.phase_left != left:
		return false
	sim.command(53, st.horn_offer(53).cmd)
	var orphan: Array = st.horn_offer(1).cmd
	sim.remove_hero(53)
	sim.command(1, orphan)
	if st.horn_by != 0 or st.phase_left != left:
		return false
	sim.add_hero(37)
	# Обычный закат без ответа и запоздалое подтверждение уже на следующий день.
	sim.events.clear()
	sim.command(1, st.horn_offer(1).cmd)
	var late: Array = st.horn_offer(37).cmd
	st.phase_left = 6.1
	sim._tick_phase(0.2)
	for ev in sim.events:
		client.apply(ev)
	if st.horn_by != 0 or client.horn_by != 0 or _fx_has(sim, "horn") or not st.horn_offer(1).cmd.is_empty():
		return false
	sim._tick_phase(6.0)
	if not st.is_night() or st.horn_by != 0:
		return false
	sim._tick_phase(Defs.NIGHT_MAX)
	if st.is_night() or st.day != 2 or st.phase_left != Defs.DAY_LEN:
		return false
	client.unpack_full(st.pack_full())
	sim.events.clear()
	sim.command(1, st.horn_offer(1).cmd)
	sim.command(37, late)
	for ev in sim.events:
		client.apply(ev)
	if st.horn_by != 1 or client.horn_by != 1 or st.phase_left != Defs.DAY_LEN:
		return false
	sim.events.clear()
	var confirm: Array = client.horn_offer(37).cmd
	sim.command(37, confirm)
	sim.command(37, confirm)
	for ev in sim.events:
		client.apply(ev)
	if st.horn_by != 0 or client.horn_by != 0 or st.phase_left != 6.0 or client.phase_left != 6.0:
		return false
	sim._tick_phase(Defs.TICK)
	sim._tick_phase(Defs.TICK)
	var horns := 0
	var bells := 0
	for ev in sim.events:
		if ev[0] == "fx" and ev[1] == "horn":
			horns += 1
		if ev[0] == "fx" and ev[1] == "bell":
			bells += 1
	print("  совместный закат: день %d, рог %d, колокол %d" % [st.day, horns, bells])
	if horns != 1 or bells != 1 or st.day != 2:
		return false
	sim.remove_hero(37)
	sim._emit(["phase", "day", 3, Defs.DAY_LEN])
	sim.events.clear()
	sim.command(1, st.horn_offer(1).cmd)
	return st.phase_left == 6.0 and st.horn_by == 0 and _fx_has(sim, "horn")


## Два героя одновременно у разных площадок. После выбора даже руины закрепляют место.
func _watch_sites() -> bool:
	for seed_value: int in [1, 7, 42, 123, 2026]:
		var st := GameState.new(WorldMap.new(seed_value))
		var sim := Sim.new(st, seed_value)
		var h := sim.add_hero(1)
		var mate := sim.add_hero(2)
		var client := GameState.new(WorldMap.new(seed_value))
		var count := 0
		for tower in st.structs:
			if tower.kind != "watchtower":
				continue
			var home: Vector2 = WorldMap.OUTPOSTS[count]
			var places := st.watch_candidates(tower)
			if places.size() != 2 or places[0] != tower.pos or places != client.watch_candidates(client.structs[tower.id]):
				return false
			if Vector2(tower.pos.x, tower.pos.z) != home or _xy(places[0], places[1]) < 16.0:
				return false
			for at: Vector3 in places:
				h.pos = at
				var cell := WorldMap.cell_of(at.x, at.z)
				var offer: Dictionary = st.options_for(h).get("use", {})
				if offer.get("s") != tower or offer.get("what") != "build" or offer.get("pos") != at:
					print("  нет стройки вышки у ", at, " на зерне ", seed_value)
					return false
				if not st.hero_fits(at.x, at.z) or not sim._enemy_can_enter(cell, false) or st.map.cells[cell] != WorldMap.OPEN:
					return false
			var choice := (count + seed_value) % 2
			var chosen: Vector3 = places[choice]
			var other: Vector3 = places[1 - choice]
			h.pos = chosen
			mate.pos = other
			var price := int(Defs.STRUCT.watchtower.cost.wood)
			st.stock.wood = price - 1
			sim.command(1, ["use"])
			if tower.built or tower.pos != places[0] or st.stock.wood != price - 1:
				return false
			st.stock.wood = price * 2
			sim.events.clear()
			sim._dirty = false
			sim.command(1, ["use"])
			sim.command(2, ["use"])
			if st.stock.wood != price or not sim._dirty or not st.hero_fits(h.pos.x, h.pos.z) or st.options_for(mate).has("use"):
				return false
			var view := StructView.new()
			view.setup(client.structs[tower.id], client, null)
			var outline := view._static
			var marked := false
			for child: Node3D in outline.get_children():
				if (view.position + child.position).is_equal_approx(places[1]):
					marked = true
			for ev: Array in sim.events:
				client.apply(ev)
			view.quiet = true
			view.refresh()
			var moved := view.position == chosen and not outline.visible and outline.is_queued_for_deletion()
			view.free()
			if not marked or not moved:
				print("  разметка второй площадки ", marked, ", замена обеих разметок вышкой ", moved)
				return false
			if not _watch_site_matches(st, tower.id, chosen, other, true) or not _watch_site_matches(client, tower.id, chosen, other, true):
				return false
			if not sim._enemy_can_enter(WorldMap.cell_of(other.x, other.z), false) or sim._enemy_can_enter(tower.cells[0], false):
				return false
			sim._damage_struct(tower, tower.hp, chosen)
			if st.options_for(mate).has("use") or st.options_for(mate).has("repair") or st.options_for(h).get("repair") != tower:
				return false
			var late := GameState.new(client.map)
			late.unpack_full(st.pack_full())
			if not _watch_site_matches(late, tower.id, chosen, other, false):
				return false
			sim._repair(h, Defs.TICK)
			if not _watch_site_matches(st, tower.id, chosen, other, true):
				return false
			count += 1
		if count != 5:
			return false
	print("  вышки: 5 зёрен, обе площадки, общая покупка, событие, снимок руин и починка")
	return true


func _watch_site_matches(st: GameState, id: int, chosen: Vector3, other: Vector3, alive: bool) -> bool:
	var tower := st.structs[id]
	var cell := WorldMap.cell_of(chosen.x, chosen.z)
	var unused := WorldMap.cell_of(other.x, other.z)
	if not tower.built or tower.alive() != alive or tower.pos != chosen or st.watch_candidates(tower) != [chosen] or tower.cells != PackedInt32Array([cell]):
		return false
	if st.struct_at(cell) != tower or st.hero_can_enter(cell) == alive or st.struct_at(unused) != null or not st.hero_fits(other.x, other.z):
		return false
	var sight := st.sight_sources(0.0)
	return _sight_find(sight, chosen.x, chosen.z, Defs.WATCH_SIGHT) == alive and not _sight_find(sight, other.x, other.z, Defs.WATCH_SIGHT)


## Выбор площадки вторым героем не должен переместить след или добычу у первого.
func _relic_landmark() -> bool:
	var st := GameState.new(WorldMap.new(11))
	var sim := Sim.new(st, 11)
	var h := sim.add_hero(1)
	var mate := sim.add_hero(2)
	var place: Vector3 = st.story_entry(h).target
	var alt: Vector2 = WorldMap.OUTPOST_ALTS[0]
	h.pos = place
	mate.pos = Vector3(alt.x, st.ground(alt.x, alt.y), alt.y)
	st.stock.wood = 60
	sim.command(mate.id, ["use"])
	var picked := st.struct_at(WorldMap.cell_of(alt.x, alt.y))
	if not picked or not picked.alive() or picked.kind != "watchtower":
		return false
	for hero in [h, mate]:
		var row: Dictionary = st.relic_entries(hero)[0]
		if not row.target.is_equal_approx(place) or not st.story_entry(hero).target.is_equal_approx(place):
			return false
		if row.actions[0].ok != (hero == h):
			return false
	print("  южная вышка ", picked.pos, ", след и реликвии ", place)
	return true


## Зерно и план одни и те же. Убирается только добавочный тролль, знаменосец остаётся.
func _camp_sabotage() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var shop := _camp_of(st, 0, "camp_workshop")
	_camp_up(_camp_of(st, 0, "camp_barracks"))
	var plain: Dictionary = _camp_wave_kinds(sim, st, 6)["kinds"]
	_camp_up(shop)
	var rich: Dictionary = _camp_wave_kinds(sim, st, 6)["kinds"]
	st.phase = "day"
	h.pos = shop.pos + Vector3.RIGHT * 2.0
	sim._damage_struct(shop, shop.hp, shop.pos, "sword", h.id)
	var broke: Dictionary = _camp_wave_kinds(sim, st, 6)["kinds"]
	st.phase = "day"
	st.base_stock[0] = Defs.STRUCT["camp_workshop"]["cost"].duplicate()
	sim._camp_build(0)
	var rebuilt: Dictionary = _camp_wave_kinds(sim, st, 6)["kinds"]
	print("  ночь 6, зерно 11, тролли: план %d, мастерская %d, снос %d, восстановление %d" % [plain.get("troll", 0), rich.get("troll", 0), broke.get("troll", 0), rebuilt.get("troll", 0)])
	if not _sabotage_intel(st.map) or not _sabotage_mixed(st.map):
		return false
	return rich.get("troll", 0) == plain.get("troll", 0) + 1 and rich.get("banner_orc", 0) == 1 \
		and broke == plain and shop.alive() and rebuilt == rich


func _sabotage_intel(map: WorldMap) -> bool:
	var st := GameState.new(map)
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var shop := _camp_of(st, 0, "camp_workshop")
	st.day = 6
	_camp_up(shop)
	sim.rng.seed = 11
	sim.tick(Defs.TICK)
	if not st.reinforcement_notes().is_empty():
		return false
	h.pos = shop.pos + Vector3.RIGHT * 2.0
	sim.events.clear()
	var saved := sim.rng.state
	sim._tick_reinforcements()
	var live := st.reinforcement_notes()
	if live.size() != 1 or not live[0].contains("Тролль +1") or not live[0].contains("Снесите") or sim.rng.state != saved:
		return false
	var copy := GameState.new(map)
	copy.unpack_full(st.pack_full())
	if copy.reinforcement_notes() != live:
		return false
	h.pos = Vector3.ZERO
	sim._tick_reinforcements()
	var stale := st.reinforcement_notes()
	if stale.size() != 1 or not stale[0].contains("Нет свежих данных"):
		return false
	h.pos = shop.pos + Vector3.RIGHT * 2.0
	sim._damage_struct(shop, shop.hp, shop.pos, "sword", h.id)
	sim._tick_reinforcements()
	var lost := st.reinforcement_notes()
	for ev: Array in sim.events:
		copy.apply(ev)
	if copy.reinforcement_notes() != lost or lost.size() != 1 or not lost[0].contains("Тролль −1"):
		return false
	sim._start_night()
	if st.reinforcement_notes() != lost:
		return false
	st.apply(["phase", "day", 7, Defs.DAY_LEN])
	for ev: Array in sim.events:
		if ev[0] == "reinforcements":
			st.apply(ev)
	print("  разведка и копия: %s → %s → %s" % [live[0], stale[0], lost[0]])
	return st.reinforcement_notes().is_empty()


## Сравниваем доклад с разницей двух реальных очередей. Даже в обходе считаем
## подкрепление по виду, а не по воротам, за которые его поставили после набора.
func _sabotage_mixed(map: WorldMap) -> bool:
	var st := GameState.new(map)
	var sim := Sim.new(st, 7)
	var tower := _watch_build(st)
	if tower == null or not _bow_fill(sim, st):
		return false
	var scout: GameState.Soldier = _bow_archers(st)[0]
	tower.post = 1
	sim._bind_crew(tower, scout)
	_watch_put(sim, tower, scout)
	var kinds := ["troll", "wyvern", "ram", "lich"]
	var sides := ["Юг", "Запад", "Восток", "Север"]
	for day in [1, 5, 7, 8, 9, 10, 15, 20]:
		for s in st.camp_workshops:
			s.built = false
			s.hp = Defs.CAMP_SITE_HP
		var plain: Dictionary = _camp_wave_kinds(sim, st, day)["kinds"]
		for s in st.camp_workshops:
			_camp_up(s)
		st.apply(["phase", "day", day, Defs.SCOUT_REPORT])
		sim._scout_done = false
		sim.rng.seed = 11
		sim._scout_report_tick()
		sim._tick_reinforcements()
		var notes := st.reinforcement_notes()
		var dirs := sim._night_bases(Defs.NIGHT_PLAN[day - 1]["faction"])
		if notes.size() != dirs.size():
			return false
		sim.rng.randf()
		var rich := {}
		sim._start_night()
		for item: Dictionary in sim._queue:
			rich[item.kind] = int(rich.get(item.kind, 0)) + 1
		var additions := []
		for i in dirs.size():
			var base: int = dirs[i]
			var kind: String = kinds[base]
			var extra := int(rich.get(kind, 0)) - int(plain.get(kind, 0))
			additions.append(extra)
			if not notes[i].begins_with(sides[base]) or notes[i].contains("Снесите") != (extra > 0):
				return false
			if extra > 0 and not notes[i].contains("%s +%d" % [Defs.ENEMIES[kind]["name"], extra]):
				return false
		print("  ночь %d, доклад и очередь %s, всего %d" % [day, additions, st.wave_total])
		if day == 1 and additions != [0] or day == 15 and additions != [1, 1, 1, 1] or st.wave_total > Defs.WAVE_CAP:
			return false
	var lanes := [0, 1, 2, 3]
	var last := st.camp_reinforcements(lanes, Defs.WAVE_CAP - 1)
	if last.size() != 1 or last[0].camp != 0 or not st.camp_reinforcements(lanes, Defs.WAVE_CAP).is_empty():
		return false
	print("  при 109 и 110 занятых местах прибавка 1 и 0")
	# Обе мастерские могут дать по троллю. Уничтожение одной не отменяет вторую.
	st.apply(["phase", "day", 11, Defs.SCOUT_REPORT])
	sim._scout_done = false
	sim._scout_report_tick()
	sim.rng.seed = 11
	sim._tick_reinforcements()
	var first := _camp_of(st, 0, "camp_workshop")
	sim._damage_struct(first, first.hp, first.pos)
	sim._tick_reinforcements()
	var half := st.reinforcement_notes()
	if half.size() != 1 or not half[0].contains("Тролль −1") or not half[0].contains("Ещё +1"):
		return false
	print("  две мастерские, снесли одну: %s" % half[0])
	# Подключение второго игрока до заката меняет размер основного набора.
	_camp_up(first)
	st.apply(["phase", "day", 20, Defs.SCOUT_REPORT])
	sim._scout_done = false
	sim._scout_report_tick()
	sim.add_hero(1)
	sim.rng.seed = 11
	sim._tick_reinforcements()
	sim.add_hero(2)
	sim._tick_reinforcements()
	var room := Defs.WAVE_CAP - sim._draft.size()
	var forecast := st.reinforcement_notes()
	var base_wave := sim._draft.duplicate()
	sim._start_night()
	if room != 0 or st.wave_total != Defs.WAVE_CAP or forecast.size() != 4:
		print("  вдвоём осталось мест %d, всего %d, доклад %s" % [room, st.wave_total, forecast])
		return false
	for line in forecast:
		if line.contains("+") or line.contains("Снесите"):
			return false
	for item: Dictionary in sim._queue:
		base_wave.erase(item.kind)
	if not base_wave.is_empty():
		return false
	print("  ночь 20 вдвоём, основной набор %d, мастерские ничего не добавили" % st.wave_total)
	return true


## В ночь общего штурма по обе стороны дневника один и тот же срок.
func _tale_deadline() -> bool:
	var st := GameState.new(WorldMap.new(11))
	var sim := Sim.new(st, 11)
	var h := sim.add_hero(1)
	for n in 4:
		st.day = (n + 1) * Defs.CHAPTER_DAYS
		st.phase = "day"
		if Chronicle.memory(st, n) == Chronicle.LOST[n]:
			return false
		st.phase = "night"
		if st.story_entry(h).stage != "Упущено" or Chronicle.memory(st, n) != Chronicle.LOST[n]:
			return false
	print("  четыре крайних срока совпадают с летописью")
	return true


## Уязвимый участок снова цел. Следующая пересборка не должна ждать новой стройки.
func _repair_paths() -> bool:
	var st := GameState.new(WorldMap.new(11))
	var sim := Sim.new(st, 11)
	var h := sim.add_hero(1)
	var wall := _struct_near(st, "wall", Vector3(-16, 0, -Defs.WALL))
	h.pos = wall.pos + Vector3.BACK * 2.0
	st.stock.stone = 80
	var worker := GameState.Soldier.new()
	worker.pos = h.pos
	var cell := WorldMap.cell_of(wall.pos.x, wall.pos.z - Defs.CELL)
	var ok := true
	for helper in [false, true]:
		wall.hp = wall.max_hp * 0.41
		sim._rebuild_fields()
		var initial := sim._field.duplicate()
		var full := initial[cell]
		sim._damage_struct(wall, wall.max_hp * 0.02, wall.pos)
		if not sim._dirty or st.options_for(h).get("repair") != wall:
			return false
		sim._rebuild_fields()
		var weak := sim._field[cell]
		var changed := 0
		for at in initial.size():
			changed += int(initial[at] > sim._field[at])
		print("  клеток с новым маршрутом ", changed)
		var span := wall.max_hp * 0.02 / sim._repair_rate(wall)
		if helper:
			sim._worker_mend(worker, wall, span / Defs.WORKER_REPAIR_MUL)
		else:
			sim._repair(h, span)
		var fresh := sim._dirty
		if fresh:
			sim._rebuild_fields()
		print("  ремонт ", "рабочий" if helper else "герой", ", стоимость ", full, " → ", weak, " → ", sim._field[cell])
		ok = ok and fresh and changed > 0 and initial == sim._field
		sim._repair(h, Defs.TICK)
		ok = ok and not sim._dirty
	return ok


## До настоящего пролома под каждым видимым отрезком остаётся преграда и наоборот.
func _ring_visible() -> bool:
	var st := GameState.new(WorldMap.new(11))
	var sim := Sim.new(st, 11)
	var sec := _struct_near(st, "rwall", Vector3(12, 0, Defs.RING))
	var hero := sim.add_hero(1)
	hero.pos = sec.pos + Vector3.BACK * 5.2
	st.stock.stone = 200
	st.stock.wood = 200
	sim.command(hero.id, ["use"])
	var view := StructView.new()
	view.quiet = true
	view.setup(sec, st, null)
	var total := view._outer.size()
	var ok := total > 1 and sec.alive()
	for pct in [100, 39, 1, 0, 100]:
		sec.hp = sec.max_hp * pct / 100.0
		view.refresh()
		var visible := 0
		for part in view._outer:
			visible += int(part.visible)
		print("  кольцо ", pct, "%, видно ", visible, " из ", total)
		ok = ok and visible == (total if sec.alive() else 0)
	view.free()
	return ok


## Как в camp_tempo, без штурмов. Проверяем, что до специализаций можно дорасти
## на настоящих залежах, без выданного вручную железа и готовых мастерских.
func _camp_industry() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var dt := 0.2
	var trained := [false, false, false, false]
	var shops := [0, 0, 0, 0]
	while st.day < Defs.NIGHTS and st.over == "":
		var day := st.day
		st.time += dt
		sim._tick_phase(dt)
		sim._queue.clear()
		sim._hash.clear()
		var carriers: Array[GameState.Enemy] = []
		for e: GameState.Enemy in st.enemies.values():
			if e.kind == "hauler" and e.alive:
				carriers.append(e)
				var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
				sim._hash.get_or_add(cell, []).append(e)
		for e in carriers:
			sim._tick_enemy(e, dt)
		sim.events.clear()
		if st.day == day:
			continue
		shops.fill(0)
		for shop in st.camp_workshops:
			if shop.alive():
				shops[shop.camp] += 1
		for i in Defs.BASES.size():
			if sim._camp_training.level(st, i) > 0:
				trained[i] = true
		if st.day in [8, 12, 16, 20] or not trained.has(false):
			print("  день %d, мастерские %s, развитие %s, склад %s" % [st.day, shops, trained, _haul_text(_haul_rows(st))])
		if not trained.has(false):
			return true
	return false


func _camp_mature(map: WorldMap) -> Sim:
	var st := GameState.new(map)
	var sim := Sim.new(st, 7)
	for s in st.structs:
		if s.camp >= 0:
			_camp_up(s)
	for i in Defs.BASES.size():
		st.base_stock[i] = {"wood": 240, "stone": 120, "iron": 30}
	_camp_morning(sim)
	_camp_morning(sim)
	return sim


func _camp_morning(sim: Sim) -> void:
	sim.st.phase = "night"
	sim.st.night_time = Defs.NIGHT_MIN
	sim._tick_phase(Defs.TICK)


## Измеряем путь настоящего стражника и гружёного носильщика, прирост
## прочности стройки за 12 с и починку повреждённой казармы на рассвете.
func _camp_effects(sim: Sim) -> Array[float]:
	var st := sim.st
	var h := sim.add_hero(1)
	var gate := sim._base_gate(0)
	h.pos = gate - gate.normalized() * 8.0
	var bar := _camp_of(st, 0, "camp_barracks")
	sim._damage_struct(bar, 1.0, bar.pos, "arrow", h.id)
	var chase := 0.0
	var haul := 0.0
	for e: GameState.Enemy in st.enemies.values():
		if e.guard_post == bar.id and chase == 0.0:
			e.pos = gate
			sim._tick_enemy(e, 0.1)
			chase = _xy(gate, e.pos)
		if e.camp == 1 and e.kind == "hauler" and haul == 0.0:
			e.pos = sim._base_gate(1)
			e.haul_res = "wood"
			e.haul_n = Defs.HAUL_CARRY
			sim._tick_enemy(e, 0.1)
			haul = _xy(sim._base_gate(1), e.pos)
	var tower := _camp_of(st, 2, "camp_watch")
	sim._camp_raise_base(2, Defs.TICK)
	sim._camp_raise_base(2, 12.0)
	var north := _camp_of(st, 3, "camp_barracks")
	return [chase, haul, tower.hp - Defs.CAMP_SITE_HP, north.hp - 100.0]


func _camp_specialties() -> bool:
	var map := WorldMap.new(7)
	var whole := _camp_mature(map)
	var raid := _camp_mature(map)
	for i in Defs.BASES.size():
		var shop := _camp_of(raid.st, i, "camp_workshop")
		raid._damage_struct(shop, shop.hp, shop.pos)
	for sim in [whole, raid]:
		var saved: int = sim.rng.state
		_camp_morning(sim)
		for i in Defs.BASES.size():
			if not _camp_of(sim.st, i, "camp_workshop").alive():
				return false
			if sim == raid and sim.st.base_stock[i] != {"wood": 210, "stone": 100, "iron": 15}:
				return false
		var bar := _camp_of(sim.st, 3, "camp_barracks")
		sim._damage_struct(bar, bar.hp - 100.0, bar.pos)
		var tower := _camp_of(sim.st, 2, "camp_watch")
		sim._damage_struct(tower, tower.hp, tower.pos)
		_camp_morning(sim)
		if sim.rng.state != saved:
			return false
	var rich := _camp_effects(whole)
	var delayed := _camp_effects(raid)
	print("  два рассвета после диверсии, охрана / доставка / стройка / ремонт: %s против %s" % [delayed, rich])
	for i in Defs.BASES.size():
		if delayed[i] <= 0.0 or delayed[i] >= rich[i]:
			return false
	return true


## На востоке обе мастерские снесены. До утра развалины не закрывают дорогу.
## Избытка дерева и камня хватит ровно на железо и полную цену одного ремонта.
func _camp_supplies() -> bool:
	var sim := _camp_mature(WorldMap.new(7))
	var st := sim.st
	for shop in st.camp_workshops:
		if shop.camp == 2:
			sim._damage_struct(shop, shop.hp, shop.pos)
	var first := _camp_of(st, 2, "camp_workshop")
	st.base_stock[2] = {"wood": 120, "stone": 20, "iron": 0}
	var mirror := GameState.new(st.map)
	mirror.unpack_full(st.pack_full())
	sim.events.clear()
	for n in range(1, 4):
		sim._camp_raise_base(2, Defs.TICK)
		sim._camp_raise_base(2, Defs.TICK)
		var bag: Dictionary = st.base_stock[2]
		if first.alive() or bag.iron != n * 5 or bag.wood != 120 - n * 30 or bag.stone != 20:
			print("  день обмена %d, остаток %s" % [n, bag])
			return false
		_camp_morning(sim)
		if first.alive() != (n == 3):
			return false
	for ev in sim.events:
		mirror.apply(ev)
	print("  отстройка из запаса за три дня, склад ", st.base_stock[2])
	return st.base_stock[2] == {"wood": 0, "stone": 0, "iron": 0} and mirror.base_stock[2] == st.base_stock[2] \
		and mirror.structs[first.id].alive() and mirror.structs[first.id].blocks


## На складе ровно одна цена. Вторая мастерская и пустой частокол
## не могут перехватить её ни днём, ни на рассвете перед дальними руинами.
func _camp_reserve() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var far: GameState.Struct
	for shop in st.camp_workshops:
		if shop.camp == 0:
			far = shop
	_camp_up(far)
	sim._damage_struct(far, far.hp, far.pos)
	st.base_stock[0] = Defs.STRUCT.camp_workshop.cost.duplicate()
	sim._camp_raise_base(0, Defs.TICK)
	_camp_morning(sim)
	print("  после дневных заявок на рассвете восстановлена дальняя мастерская ", far.alive())
	return far.alive() and st.base_stock[0] == {"wood": 0, "stone": 0, "iron": 0}


func _camp_notes() -> bool:
	var sim := _camp_mature(WorldMap.new(7))
	var st := sim.st
	var h := sim.add_hero(1)
	var mate := sim.add_hero(2)
	var mirror := GameState.new(st.map)
	var hidden := st.pack_full()
	mirror.unpack_full(hidden)
	sim.events.clear()
	var gate := sim._base_gate(0)
	h.pos = gate - gate.normalized() * 20.0
	mate.pos = sim._base_gate(1)
	mate.alive = false
	mate.respawn = 10.0
	sim.tick(Defs.TICK)
	if not st.camp_notes().is_empty() or not mirror.camp_notes().is_empty():
		return false
	# Две базы за один день, третью и четвёртую разведаем позже.
	h.pos = gate - gate.normalized() * 8.0
	mate.alive = true
	sim.tick(Defs.TICK)
	sim.tick(Defs.TICK)
	var notices := 0
	var reports := 0
	for ev: Array in sim.events:
		if ev[0] == "say" and "J" in ev[2]:
			notices += 1
		if ev[0] == "camp_intel":
			reports += 1
	if notices != 2 or reports != 2:
		print("  подход с дороги: подсказки %d, донесения %d" % [notices, reports])
		return false
	var seen: Array = st.camp_notes()
	if seen.size() != 2 or not seen[0].begins_with("Юг") or not seen[1].begins_with("Запад"):
		return false
	h.pos = Vector3.ZERO
	mate.pos = Vector3.ZERO
	var shop := _camp_of(st, 0, "camp_workshop")
	sim._damage_struct(shop, shop.hp, shop.pos)
	sim.tick(Defs.TICK)
	if st.camp_notes() != seen:
		return false
	h.pos = shop.pos + Vector3.RIGHT * 3.0
	sim.tick(Defs.TICK)
	var lost: Array = st.camp_notes()
	if not lost[0].contains("2/4") or not lost[0].contains("потеря 2") or lost[1] != seen[1]:
		return false
	h.pos = sim._base_gate(2)
	mate.pos = sim._base_gate(3)
	st.phase = "night"
	st.night_time = 0.0
	sim.tick(Defs.TICK)
	if st.camp_notes() != lost:
		return false
	_camp_morning(sim)
	sim.tick(Defs.TICK)
	var all: Array = st.camp_notes()
	for ev in sim.events:
		mirror.apply(ev)
	var late := GameState.new(st.map)
	late.unpack_full(st.pack_full())
	if all.size() != 4 or all[0] != lost[0] or mirror.camp_notes() != all or late.camp_notes() != all:
		return false
	for i in all.size():
		var line: String = all[i]
		if line.length() > 80 or not line.begins_with(["Юг", "Запад", "Восток", "Север"][i]) or not line.contains("мастерск"):
			return false
		print("  ", line)
	# Слабый склад и недостроенный барак не дают сохранить высшую ступень.
	st.base_stock[2] = {"wood": 0, "stone": 0, "iron": 0}
	for s in st.structs:
		if s.camp == 3 and s.kind == "camp_hauler":
			s.built = false
			s.hp = Defs.CAMP_SITE_HP
	_camp_morning(sim)
	_camp_morning(sim)
	sim.tick(Defs.TICK)
	var poor: Array = st.camp_notes()
	if poor[0] != lost[0] or not poor[2].contains("0/4") or not poor[3].contains("0/4"):
		return false
	h.pos = gate
	sim.tick(Defs.TICK)
	var restored := st.camp_notes()[0]
	late.unpack_full(hidden)
	return restored.contains("4/4") and not restored.contains("потеря") and late.camp_notes().is_empty()


## Лёд принадлежит следопытке, урон стрелы — лучнику. Помощь решается при добивании.
func _volley_ice_tally() -> bool:
	for mode: String in ["только лёд", "ещё и удар", "сама добила", "без продления"]:
		var p := _volley_world("longbow")
		var sim: Sim = p.sim
		var e: GameState.Enemy = p.foe
		var r: GameState.Hero = p.ranger
		if mode == "ещё и удар":
			sim._damage_enemy(e, 1.0, "sword", r.id)
		if mode == "без продления":
			e.slow = Defs.ENCHANT_ICE_TIME
		sim.command(r.id, ["ability", 3, r.pos])
		sim._loose_archer(p.bow, Defs.SOLDIERS.longbow)
		sim._tick_shots(3.0)
		var rows: Dictionary = sim._tally.finish(sim.st).rows
		if e.slow <= 0.0 or rows[r.look].assists != 0 or rows.archer.damage != 24.0:
			return false
		var own := mode == "сама добила"
		var damage := e.hp if own else float(mode == "ещё и удар")
		sim._damage_enemy(e, e.hp, "sword", r.id if own else p.hero.id)
		var assists := 0 if own or mode == "без продления" else 1
		rows = sim._tally.finish(sim.st).rows
		var row: Dictionary = rows[r.look]
		print("  %s, помощь следопытки %d, добивания %d, урон %.0f, опыт %d" % [mode, row.assists, row.kills, row.damage, r.xp])
		if row.assists != assists or row.kills != int(own) or row.damage != damage or rows.archer.assists != 1:
			return false
		if r.xp != (Defs.HERO_XP_KILL if own else assists * Defs.HERO_XP_ASSIST):
			return false
	return true


## Без отрисовки кадра. Раскладка у северной стены в координатах холста 1600 × 900.
func _hud_battle() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	sim.add_hero(1)
	sim.fill_army2()
	var roster := Hud.Roster.new()
	roster.st = st
	roster.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	roster._layout(900, Vector2.ZERO, 0.1)
	var day := roster.size
	st.phase = "night"
	roster._layout(900, Vector2.ZERO, 0.1)
	var night := roster.size
	# До первого кадра правая привязка отсчитывается от нуля.
	var folded := roster.get_global_rect()
	var mouse := folded.get_center()
	roster._layout(900, mouse, 0.1)
	var ok := roster.size == night
	roster._layout(900, mouse, 0.11)
	var expanded := roster.size
	roster._layout(900, folded.position + Vector2(-64, 96), 0.1)
	ok = ok and roster.size == expanded
	roster._layout(900, Vector2.ZERO, 0.1)
	ok = ok and roster.size == night
	st.bow_side = 1
	roster._layout(900, Vector2.ZERO, 0.1)
	var ordered := roster.size
	ok = ok and roster.visible and night.x <= 216 and night.y < day.y * 0.5 and ordered.y > night.y and expanded == day
	ok = ok and roster._order == "Приказ · Север"
	print("  гарнизон днём %s, ночью %s, по наведению %s, с приказом %s" % [day, night, expanded, ordered])
	st.phase = "day"
	st.bow_side = -1
	roster._layout(900, Vector2.ZERO, 0.1)
	ok = ok and roster.size == day
	roster.free()
	var bounds := Rect2(12, 12, 1576, 876)
	var prompts := Rect2(313, 725, 975, 26)
	var taken: Array[Rect2] = [Rect2(313, 757, 975, 103), Rect2(1352, 6, 240, 240),
		Rect2(16, 178, 520, 102), prompts, Rect2(Vector2(1580 - ordered.x, 244), ordered),
		Rect2(1486, 788, 96, 96), Rect2(16, 790, 288, 94), Rect2(730, 310, 140, 176)]
	for at: Vector2 in [Vector2(428, 668), Vector2(1340, 242), Vector2(530, 135),
			Vector2(700, 360), Vector2(1420, 765), Vector2(4, 896), Vector2(1598, 898)]:
		var size := Vector2(206, 74)
		var tip := Rect2(Hud._tip_position(bounds, at, size, taken), size)
		if not bounds.encloses(tip) or tip.intersects(Rect2(at, Vector2.ZERO).grow(16.0)):
			print("  подсказка %s вышла за край или закрыла курсор %s" % [tip, at])
			ok = false
		for panel in taken:
			if panel.intersects(tip):
				print("  подсказка %s закрыла %s при наведении на %s" % [tip, panel, at])
				ok = false
	return ok


## Обе дороги должны быть известны до выбора и проходимы целиком, включая повороты.
func _escort_routes() -> bool:
	for world in [1, 3, 7, 11, 19, 23, 42, 101]:
		var st := GameState.new(WorldMap.new(world))
		var sim := Sim.new(st, world)
		if world == 11:
			_watch_build(st)
			st.apply(["crater", 1.0, 47.0, 1.7, 5.0])
		var a := sim.add_hero(1)
		var b := sim.add_hero(2, "hero_red")
		if not st.has_method("escort_entry"):
			print("  нет продолжения дела с обозом")
			return false
		var starts := []
		for n in 4:
			st.day = 1 + n * Defs.CHAPTER_DAYS
			if not st.call("escort_entry", a).is_empty():
				return false
			var story := st.story_entry(a)
			a.pos = story.target
			sim.command(1, story.actions[1 if world == 7 else 0].cmd)
			if not st.call("escort_entry", b).is_empty():
				return false
			story = st.story_entry(b)
			b.pos = story.target
			sim.command(2, story.actions[0].cmd)
			var row: Dictionary = st.call("escort_entry", a)
			if row.is_empty() or row.actions.size() != 2 or starts.has(row.target) or st.inside_walls(row.target):
				return false
			if world == 7 and n == 0:
				print("  для окна, старт %s, финиш %s, %s, %s" % [row.target, row.other, row.actions[0].title, row.actions[1].title])
			starts.append(row.target)
			var short := 0.0
			for i in 2:
				var road: PackedVector3Array = row.paths[i]
				if road.size() < 3 or road[0] != row.target or road[-1] != row.other:
					return false
				var length := 0.0
				var prev := road[0]
				for p in road:
					length += prev.distance_to(p)
					if not is_equal_approx(p.y, st.ground(p.x, p.z)):
						return false
					for j in range(1, 11):
						var at := prev.lerp(p, j / 10.0)
						if not st.hero_fits(at.x, at.z) or st.node_blocks(WorldMap.cell_of(at.x, at.z)):
							print("  зерно %d, глава %d, путь %d упёрся в %s" % [world, n + 1, i + 1, at])
							return false
					prev = p
				if i == 0:
					short = length
				elif length < short + 5.0 or row.actions[0].text == row.actions[1].text:
					return false
			if st.call("escort_entry", b).paths != row.paths:
				return false
		print("  зерно %d, четыре старта, восемь дорог проходимы" % world)
	return true


## Перехват команды до подхода, в другой день, второй игрок и вновь закрытый проход.
func _escort_guard() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var a := sim.add_hero(1)
	var b := sim.add_hero(2, "hero_red")
	if not st.has_method("escort_entry"):
		return false
	st.chronicle.routes[0] = -2
	var row: Dictionary = st.call("escort_entry", a)
	var cmd: Array = row.actions[0].cmd
	sim.command(1, cmd)
	if row.actions[0].ok or not st.get("escort").is_empty():
		print("  выбран путь издалека")
		return false
	a.pos = row.target
	a.alive = false
	sim.command(1, cmd)
	a.alive = true
	a.mount = 0
	sim.command(1, cmd)
	a.mount = -1
	st.phase = "night"
	sim.command(1, cmd)
	st.phase = "day"
	var forged := cmd.duplicate()
	forged[2] = -1
	sim.command(1, forged)
	forged[2] = -2
	forged[-1] = 1.0
	sim.command(1, forged)
	forged[-1] = 3
	sim.command(1, forged)
	sim.command(1, cmd.slice(0, 2))
	st.day += 1
	sim.command(1, cmd)
	row = st.call("escort_entry", a)
	if not row.actions[0].ok or not st.get("escort").is_empty():
		print("  принята старая или поддельная команда")
		return false
	var before := st.pack_full()
	sim.command(1, row.actions[0].cmd)
	b.pos = a.pos
	sim.command(2, row.actions[1].cmd)
	var trip: Dictionary = st.get("escort")
	if trip.route != 1 or trip.day != 2 or trip.path != row.paths[0] or not st.call("escort_entry", b).actions.is_empty():
		print("  вторая команда затёрла первую")
		return false
	var start: Vector3 = trip.pos
	a.pos = Defs.HERO_SPAWN
	b.mount = 0
	sim.tick(0.1)
	b.mount = -1
	b.pos = start
	b.alive = false
	b.respawn = 10.0
	sim.tick(0.1)
	if trip.status != "waiting" or trip.pos != start:
		print("  повозка двинулась без героя на ногах")
		return false
	b.alive = true
	for i in 10:
		sim.tick(0.05)
	if trip.status != "moving" or trip.pos == start or trip.pos.distance_to(start) > 2.5:
		print("  не подхватил второй герой")
		return false
	var client := GameState.new(WorldMap.new(7))
	client.unpack_full(bytes_to_var(var_to_bytes(before)))
	var updates := 0
	for ev: Array in sim.events:
		if String(ev[0]).begins_with("escort"):
			updates += 1
			client.apply(bytes_to_var(var_to_bytes(ev)))
	if updates >= 10 or client.get("escort").pos.distance_to(trip.pos) > 0.6 or client.get("escort").path != trip.path:
		print("  события обоза разошлись с хостом")
		return false
	var pit: Vector3 = trip.path[3]
	sim._emit(["crater", pit.x, pit.z, 1.7, 5.0])
	for i in 40:
		b.pos = trip.pos
		sim.tick(0.1)
		if not st.hero_fits(trip.pos.x, trip.pos.z):
			print("  провал в воронку")
			return false
	print("  смена охраны, событий со старта %d, у ямы %s" % [updates, trip.status])
	return trip.pos.distance_to(start) < start.distance_to(pit) and trip.status in ["waiting", "failed"]


func _escort_to_fight(sim: Sim, h: GameState.Hero, route: int) -> Array:
	var st := sim.st
	var row: Dictionary = st.call("escort_entry", h)
	if row.is_empty() or row.actions.size() != 2:
		return []
	var old := st.enemies.keys()
	h.pos = row.target
	sim.command(h.id, row.actions[route - 1].cmd)
	var trip: Dictionary = st.get("escort")
	if trip.is_empty() or trip.route != route:
		return []
	for i in 300:
		var prev: Vector3 = trip.pos
		h.pos = prev
		sim.tick(0.1)
		if prev.distance_to(trip.pos) > 0.5 or not st.hero_fits(trip.pos.x, trip.pos.z):
			return []
		if trip.status == "ambush":
			var foes := []
			for e: GameState.Enemy in st.enemies.values():
				if e.id not in old and e.alive and e.camp >= 0 and e.pos.distance_to(trip.pos) < 15.0:
					foes.append(e)
			return foes
	return []


## Обе дороги в каждой главе, без подмены смертей и начисления груза вручную.
func _escort_ambush() -> bool:
	var hard := [0, 0, 0, 0]
	for route in [1, 2]:
		var st := GameState.new(WorldMap.new(7))
		var sim := Sim.new(st, 7)
		var h := sim.add_hero(1)
		if not st.has_method("escort_entry"):
			return false
		var client := GameState.new(WorldMap.new(7))
		for n in 4:
			st.apply(["phase", "day", 1 + n * Defs.CHAPTER_DAYS, Defs.DAY_LEN])
			if not st.call("escort_entry", h).is_empty():
				return false
			sim.events.clear()
			var story: int = [-2, -1, -2, -2][n]
			st.chronicle.routes[n] = story
			var good: String = ["wood", "iron", "iron", "crystal"][n]
			var row: Dictionary = st.call("escort_entry", h)
			var stale: Array = row.actions[0].cmd
			var foes := _escort_to_fight(sim, h, route)
			if foes.is_empty() or (route == 2 and foes.size() >= hard[n]) or st.wave_left != 0:
				print("  глава %d, путь %d, засада не соответствует дороге" % [n + 1, route])
				return false
			hard[n] = foes.size()
			var trip: Dictionary = st.get("escort")
			client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
			for part: Array in st.pack_dynamic():
				client.unpack_dynamic(bytes_to_var(var_to_bytes(part)), -1)
			if client.get("escort") != trip or client.get("escort").status != "ambush":
				return false
			for e: GameState.Enemy in foes:
				if not client.enemies.has(e.id) or client.enemies[e.id].camp < 0:
					return false
			h.pos = trip.pos
			var before: int = st.stock[good]
			for i in 250:
				for e: GameState.Enemy in foes:
					if e.alive:
						sim.command(1, ["atk", e.pos - h.pos])
						break
				sim.tick(0.05)
				if trip.status != "ambush":
					break
			if trip.status != "moving" or trip.hp <= 0 or st.stock[good] != before:
				print("  глава %d, путь %d, после боя %s, прочность %d" % [n + 1, route, trip.status, trip.hp])
				return false
			for e: GameState.Enemy in foes:
				if e.alive or e.hp > 0.0 or not e.spent:
					return false
			h.pos = Defs.HERO_SPAWN
			sim.tick(0.1)
			if trip.status != "waiting" or st.get("rescued")[n] != 0:
				return false
			for i in 250:
				h.pos = trip.pos
				sim.tick(0.1)
				if trip.status == "success":
					break
			var paid: int = st.stock[good]
			var cargo := Chronicle._gift({good: paid - before})
			if trip.status != "success" or trip.pos != trip.goal or st.get("rescued")[n] != route or paid <= before or cargo not in row.effect:
				print("  глава %d, путь %d, на финише %s, %s" % [n + 1, route, trip.status, cargo])
				return false
			h.pos = trip.path[0]
			sim.command(1, stale)
			sim.tick(0.1)
			if paid != st.stock[good] or st.chronicle.routes[n] != story or not st.call("escort_entry", h).actions.is_empty():
				return false
			for ev: Array in sim.events:
				if String(ev[0]).begins_with("escort"):
					client.apply(bytes_to_var(var_to_bytes(ev)))
			if client.get("rescued") != st.get("rescued") or client.get("escort") != trip:
				return false
			st.apply(["phase", "day", st.day + 1, Defs.DAY_LEN])
			client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
			if not client.call("escort_entry", h).actions.is_empty() or client.get("rescued")[n] != route:
				return false
			print("  глава %d, путь %d, мечом отбито %d, %s" % [n + 1, route, foes.size(), cargo])
		if st.get("rescued") != [route, route, route, route]:
			return false
	return true


func _escort_dusk() -> bool:
	var st := GameState.new(WorldMap.new(11))
	var sim := Sim.new(st, 11)
	var h := sim.add_hero(1)
	if not st.has_method("escort_entry"):
		return false
	st.chronicle.routes[0] = -2
	var wood: int = st.stock.wood
	var retry: Array = st.call("escort_entry", h).actions[1].cmd
	var foes := _escort_to_fight(sim, h, 1)
	if foes.is_empty():
		return false
	h.pos = Defs.HERO_SPAWN
	for i in 300:
		sim.tick(0.1)
		if st.get("escort").status == "failed":
			break
	if st.get("escort").hp > 0 or not st.call("escort_entry", h).actions.is_empty():
		return false
	for e: GameState.Enemy in foes:
		if st.enemies.has(e.id):
			return false
	st.apply(["phase", "day", 2, Defs.DAY_LEN])
	h.pos = st.call("escort_entry", h).target
	sim.command(1, retry)
	if not st.get("escort").is_empty():
		return false
	foes = _escort_to_fight(sim, h, 2)
	if foes.is_empty():
		return false
	for e: GameState.Enemy in foes:
		sim._forget_enemy(e)
	sim.tick(0.1)
	if st.get("escort").status != "failed":
		return false
	st.apply(["phase", "day", 5, Defs.DAY_LEN])
	foes = _escort_to_fight(sim, h, 1)
	if foes.is_empty():
		return false
	st.phase_left = 0.01
	sim.tick(0.05)
	if not st.is_night() or st.get("escort").status != "failed" or st.wave_left != st.wave_total:
		return false
	for e: GameState.Enemy in foes:
		if st.enemies.has(e.id):
			return false
	st.night_time = Defs.NIGHT_MAX
	sim._tick_phase(0.1)
	print("  обоз разбит, пропажа врагов учтена, после ночи день ", st.day)
	return st.day == 6 and st.call("escort_entry", h).is_empty() and st.get("escort").is_empty() and st.get("rescued") == [0, 0, 0, 0] and st.stock.wood == wood


func _combat_pan() -> bool:
	var sfx := Sfx.new()
	sfx.st = GameState.new(WorldMap.new(7))
	var h := Sim.new(sfx.st, 7).add_hero(1)
	h.pos = Vector3(12, 2, -4)
	sfx.hear_id = h.id
	sfx.seen = func(_x: float, z: float) -> bool: return z < h.pos.z + 6.0
	var side := Vector3.RIGHT * 8.0
	var pans: Array[float] = []
	for axis: Vector3 in [Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT]:
		sfx.camera_right = axis
		sfx._combat_pending.clear()
		sfx.on_fx("hit", h.pos + side, -1, "arrow")
		var hit: Dictionary = sfx._combat_pending.get("bow_hit_flesh", {})
		pans.append(float(hit.get("pan", 0.0)))
	print("  попадание справа при поворотах 0°, 90°, 180°, 0°: ", pans)
	var ok := _pass("поворот меняет сторону попадания и возвращает её", pans[0] > 0.0 and pans[0] < 1.0
			and is_zero_approx(pans[1]) and is_equal_approx(pans[2], -pans[0]) and is_equal_approx(pans[3], pans[0]))
	var near := sfx._pan_at(h.pos + Vector3.RIGHT)
	ok = _pass("свой удар по центру, рядом с героем панорама мягче", near > 0.0 and near < pans[0]
			and is_zero_approx(sfx._pan_at(h.pos + Vector3.UP * 6.0))
			and is_equal_approx(sfx._pan_at(h.pos - side), -pans[0])) and ok
	sfx.camera_right = Vector3.FORWARD
	ok = _pass("после четверти оборота справа север", is_equal_approx(sfx._pan_at(h.pos + Vector3.FORWARD * 8.0), pans[0])) and ok
	sfx.camera_right = Vector3.RIGHT
	sfx._combat_pending.clear()
	sfx.on_fx("hit", h.pos + side, -1, "arrow")
	sfx.on_fx("hit", h.pos - side, -1, "arrow")
	var pair: Dictionary = sfx._combat_pending["bow_hit_flesh"]
	ok = _pass("два равных попадания с разных сторон дают один звук в центре",
			sfx._combat_pending.size() == 1 and is_zero_approx(pair.pan) and is_equal_approx(pair.gain, 1.0)) and ok

	# Дальний третий удар героя справа даёт акцент, ближний мечник слева — громкость.
	var distant := h.pos + Vector3.RIGHT * 18.0
	var expected := (0.5 * sfx._pan_at(distant) - pans[0]) / 1.5
	for heavy_first in [true, false]:
		sfx._combat_pending.clear()
		if not heavy_first:
			sfx.on_fx("hit", h.pos - side, -1, "sword")
		sfx.on_fx("combo_hit", h.pos, h.id, 42)
		sfx.on_fx("hit", distant, 42, "sword")
		if heavy_first:
			sfx.on_fx("hit", h.pos - side, -1, "sword")
		var combo: Dictionary = sfx._combat_pending["sword_flesh"]
		ok = _pass("панорама серии не зависит от порядка, громкость и акцент сохранены",
				is_equal_approx(combo.pan, expected) and is_equal_approx(combo.gain, 1.0)
				and is_equal_approx(combo.pitch, 0.78) and combo.priority == Sfx.Priority.HERO) and ok
	print("  серия с двух сторон: поровну ", pair.pan, ", ближний слева ", sfx._combat_pending["sword_flesh"].pan)

	sfx._combat_pending.clear()
	sfx.on_fire("ballista", distant)
	sfx.on_fx("combat_sound", h.pos - side, "musket_fire", null)
	var gate := _struct_near(sfx.st, "gate", Vector3.ZERO)
	sfx.on_fx("struct_hit", h.pos + side, gate.id, "ram")
	sfx.on_fx("rain", h.pos - side, h.id, 1)
	sfx.on_fx("boom", h.pos - side, 1.6, null)
	sfx.on_fx("collapse", h.pos + side, gate.id, null)
	sfx.on_fx("hit", h.pos + Vector3.RIGHT * SfxCombat.HEAR_FAR, -1, "arrow")
	sfx.on_fx("shoot", h.pos + Vector3(4, 0, 6), null, null)
	var cues := sfx._combat_pending
	ok = _pass("сторона выстрела, попадания по воротам и дождя стрел", cues["ballista_shot"].pan > 0.0
			and is_equal_approx(cues["ballista_shot"].gain, 0.5) and cues["musket_shot"].pan < 0.0
			and cues["ram_wood"].pan > 0.0 and cues["ranger_rain"].pan < 0.0) and ok
	ok = _pass("валун, треск и цель в тумане без направления, с 28 м тишина", is_zero_approx(cues["boulder"].pan)
			and is_zero_approx(cues["crack"].pan) and is_zero_approx(cues["xbow_hero"].pan)
			and is_equal_approx(cues["xbow_hero"].gain, 1.0) and not cues.has("bow_hit_flesh")) and ok
	sfx.hear_id = -1
	ok = _pass("без героя звук по центру", is_zero_approx(sfx._pan_at(distant)) and is_equal_approx(sfx._hear_mul(distant), 1.0)) and ok
	sfx.free()
	return ok


## Настоящие скелеты и та же смена оружия, что в партии, без камеры и ввода.
func _march_view(st: GameState) -> Game:
	var game := Game.new()
	game.st = st
	game.fog = FogView.new()
	game.fog._mask.known.fill(255)
	game.fog._mask.target.fill(255)
	game._hero_effects = HeroEffects.new()
	game._hero_light = OmniLight3D.new()
	game.add_child(game.fog)
	game.add_child(game._hero_effects)
	game.add_child(game._hero_light)
	game._sync_heroes(0.0)
	return game


func _march_weapon(view: UnitView, weapon: String) -> Transform3D:
	view.player.advance(0.0)
	var part := view.model.find_child(weapon, true, false) as MeshInstance3D
	var hold := part.get_parent() as BoneAttachment3D
	var pose := view.hero_tools._bone_pose(hold.bone_idx)
	return Transform3D(view.hero_tools._frame.inverse(), Vector3.ZERO) * pose * part.transform


func _march_sync(game: Game, st: GameState, dt: float) -> void:
	if game.st != st:
		for packet in st.pack_dynamic():
			game.st.unpack_dynamic(packet, game.my_id)
	game._sync_heroes(dt)


## В одном снимке приходит только последнее действие. Ещё один выстрел
## посреди следующего взмаха не должен запустить этот взмах с начала.
func _hero_dual_pose() -> bool:
	var map := WorldMap.new(7)
	var ok := true
	for id in [1, 2]:
		var st := GameState.new(map)
		var sim := Sim.new(st, 7)
		var h := sim.add_hero(id, "hero_meshy" if id == 1 else "hero_red")
		h.pos = Vector3(0, st.ground(0, 50), 50)
		var game := _march_view(st if id == 1 else GameState.new(map))
		_march_sync(game, st, 0.0)
		var view: UnitView = game._heroes[h.id]
		var target := _plant(sim, "orc", h.pos + Vector3.BACK * 1.5)
		sim.command(h.id, ["atk", Vector3.BACK])
		sim.command(h.id, ["shoot", Vector3.BACK])
		var instant := h.act_seq == 2 and h.act == "shoot" and st.shots.size() == 1 and h.swing == Defs.SWING_DELAY
		_march_sync(game, st, 0.0)
		var blade := view.model.find_child("sword_hand", true, false) as Node3D
		var bow := view.model.find_child("crossbow_hand", true, false) as Node3D
		var both := blade.visible and bow.visible and view.player.current_animation.begins_with("attack")
		both = both and (bow.get_parent() as BoneAttachment3D).bone_name == "hand_l"
		var release := _march_weapon(view, "crossbow_hand")
		game._sync_heroes(0.05)
		view.player.advance(0.05)
		var kick := _march_weapon(view, "crossbow_hand")
		var recoil := -release.basis.z.dot(Vector3.FORWARD) > 0.95 and kick.basis.z.y < release.basis.z.y - 0.07
		var trace := game._hero_effects._traces.size() == 1 and game._hero_effects._traces[0].kind == "blade"
		sim._tick_heroes(Defs.SWING_DELAY - 0.001)
		var contact := target.hp == target.max_hp
		sim._tick_heroes(0.002)
		contact = contact and target.hp < target.max_hp
		# До контакта след доходит вместе с героем, а после не едет за ним.
		var fighter: GameState.Hero = game.st.heroes[h.id]
		fighter.pos += Vector3.RIGHT * 0.3
		var at := fighter.pos
		for delta: float in [Defs.SWING_DELAY, 0.03]:
			game._hero_effects.sync(game.st, game.fog, delta, {}, Basis.IDENTITY, {}, {}, null)
			trace = trace and game._hero_effects._traces[0].a == at
			fighter.pos += Vector3.RIGHT * 0.3
		# Вторая атака начнётся за 0,08 с до готовности арбалета.
		var wait := h.shoot_cd - 0.08
		sim._tick_heroes(wait)
		view.player.advance(wait)
		_march_sync(game, st, wait)
		var stowed := not bow.visible and (bow.get_parent() as BoneAttachment3D).bone_name == "hand_r"
		sim.command(h.id, ["atk", Vector3.BACK])
		_march_sync(game, st, 0.0)
		view.player.advance(0.09)
		var name := view.player.current_animation
		var time := view.player.current_animation_position
		sim._tick_heroes(0.09)
		sim.command(h.id, ["shoot", Vector3.BACK])
		_march_sync(game, st, 0.09)
		var kept := view.player.current_animation == name and time > 0.0 and view.player.current_animation_position == time
		kept = kept and blade.visible and bow.visible and game._hero_effects._traces.size() == 2
		print("  %s: меч и арбалет %s, отдача %s, след %s, замах продолжен %s" % [h.look, both, recoil, trace, kept])
		print("  болт сразу %s, контакт в срок %s, арбалет убран %s" % [instant, contact, stowed])
		ok = ok and instant and contact and stowed and both and recoil and trace and kept
		game.free()
	return ok


func _hero_dodge_pose() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var ok := true
	for h: GameState.Hero in [sim.add_hero(1), sim.add_hero(2)]:
		var game := _march_view(st)
		var view: UnitView = game._heroes[h.id]
		var rig := view.hero_tools._rig
		var head := rig.find_bone("head")
		var foot := rig.find_bone("foot_l" if h.id == 1 else "LeftFoot")
		var axes := view.hero_tools._frame.inverse()
		view.player.advance(0.0)
		var idle := axes * view.hero_tools._bone_pose(head).origin
		h.moving = true
		h.pos += Vector3.FORWARD * Defs.HERO_SPEED * Defs.TICK
		game._sync_heroes(Defs.TICK)
		view.player.advance(0.18)
		sim.command(h.id, ["dodge", Vector3.FORWARD])
		var start := h.pos
		game._sync_heroes(0.05)
		view.player.advance(0.05)
		var planted := rig.get_bone_pose_rotation(foot)
		var low := axes * view.hero_tools._bone_pose(head).origin
		h.dodge_left -= 0.12
		game._sync_heroes(0.12)
		view.player.advance(0.12)
		var fixed := planted.angle_to(rig.get_bone_pose_rotation(foot)) < 0.02 and not view.hero_tools.stepped
		var crouch := idle.y - low.y
		ok = ok and h.pos == start and fixed and crouch > 0.16
		h.dodge_left = 0.0
		h.pos += Vector3.FORWARD * Defs.HERO_SPEED * Defs.TICK
		game._sync_heroes(Defs.TICK)
		var resumed := view.player.current_animation == ("run" if h.id == 1 else "walk")
		print("  %s: рывок ниже на %.2f м, стопа неподвижна %s, шаг возобновлён %s" % [h.look, crouch, fixed, resumed])
		ok = ok and resumed
		game.free()
	return ok


func _hero_shot_stride() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var ok := true
	for h: GameState.Hero in [sim.add_hero(1), sim.add_hero(2)]:
		var game := _march_view(st)
		var view: UnitView = game._heroes[h.id]
		h.moving = true
		var steps := 0
		var dt := 1.0 / 60.0
		for frame in 60:
			h.pos += Vector3.FORWARD * Defs.HERO_SPEED * dt
			if frame == 12:
				sim.command(h.id, ["shoot", Vector3.FORWARD])
			game._sync_heroes(dt)
			if frame == 12:
				var bow := _march_weapon(view, "crossbow_hand")
				print("  ", h.look, " — направление арбалета при выпуске ", -bow.basis.z)
				ok = ok and view.player.current_animation == "shoot" and -bow.basis.z.dot(Vector3.FORWARD) > 0.97
			if frame == 15:
				var recoil := _march_weapon(view, "crossbow_hand")
				ok = ok and -recoil.basis.z.y > 0.06
			if view.hero_tools.stepped:
				steps += 1
			view.player.advance(dt)
		print("  %s: одиночный выстрел с хода, касаний за секунду %d" % [h.look, steps])
		ok = ok and steps == (5 if h.id == 1 else 2)
		game.free()
	return ok


## У клиента нет e.slow. Между снимками несколько кадров с той же координатой.
func _enemy_stride() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	st.enemies.clear()
	var e := _plant(sim, "orc", Vector3(0, 0, 36))
	var game := _march_view(GameState.new(st.map))
	var d: Dictionary = Defs.ENEMIES[e.kind]
	var ok := true
	var speed := 0.0
	var dt := NetSession.SNAP_EVERY / 4.0
	for phase in 3:
		e.slow = 0.0 if phase == 0 else 2.0
		for frame in 32:
			if frame % 4 == 0:
				st.time += NetSession.SNAP_EVERY
				if phase < 2:
					sim._steer(e, d, e.pos + Vector3.FORWARD * 4.0, NetSession.SNAP_EVERY, 1.0)
				else:
					e.moving = true
					e.yaw = 1.5
				for packet in st.pack_dynamic():
					game.st.unpack_dynamic(packet, 1)
			game._sync_enemies(dt)
			var view: UnitView = game._enemies[e.id]
			view.player.advance(dt)
			if frame < 24:
				continue
			if phase == 0:
				speed = view.player.get_playing_speed()
				ok = ok and speed > 0.0 and view.player.current_animation == "walk"
			elif phase == 1:
				ok = ok and view.player.current_animation == "walk" and absf(view.player.get_playing_speed() / speed - 0.5) < 0.08
			else:
				ok = ok and view.player.current_animation == "idle" and absf(view.rotation.y - e.yaw) < 0.05
		var figure: UnitView = game._enemies[e.id]
		print("  орк, %s: %s × %.2f" % [["ход", "лёд", "упор с поворотом"][phase], figure.player.current_animation, figure.player.get_playing_speed()])
	var orc: UnitView = game._enemies[e.id]
	var seen: GameState.Enemy = game.st.enemies[e.id]
	game.fog._mask.known.fill(0)
	seen.pos += Vector3.RIGHT * 12.0
	game.st.time += NetSession.SNAP_EVERY
	game._sync_enemies(dt)
	var hidden := not orc.visible and not orc.player.active and orc.position == seen.pos
	game.fog._mask.known.fill(255)
	game.fog._mask.target.fill(0)
	game._sync_enemies(dt)
	var resumed := orc.visible and orc.player.active and orc.player.current_animation == "idle"
	seen.pos += Vector3.RIGHT * float(d["speed"]) * NetSession.SNAP_EVERY
	game.st.time += NetSession.SNAP_EVERY
	game._sync_enemies(dt)
	resumed = resumed and orc.player.current_animation == "walk" and not orc._marks
	print("  путь вне обзора %s, шаг после возвращения %s" % [hidden, resumed])
	ok = ok and hidden and resumed
	game.free()
	return ok


func _volley_tally() -> bool:
	var p := _volley_world("longbow")
	var sim: Sim = p.sim
	var st := sim.st
	var h: GameState.Hero = p.hero
	var r: GameState.Hero = p.ranger
	var bow: GameState.Soldier = p.bow
	var foe: GameState.Enemy = p.foe
	var second := _plant(sim, "orc", foe.pos + Vector3.BACK * 0.7)
	var early := sim._spawn_soldier(_bow_arm(st), "archer")
	var late := sim._spawn_soldier(_bow_arm(st), "archer")
	for u: GameState.Soldier in [early, late]:
		u.pos = bow.pos
		u.target = foe.id
	st.apply(["phase", "day", st.day, Defs.DAY_LEN])
	sim.command(h.id, st.horn_offer(h.id).cmd)
	sim.command(r.id, st.horn_offer(r.id).cmd)
	sim._tick_phase(Defs.HORN_BEFORE - 1.0)
	# Из трёх дневных зарядов первый отработал до заката. В ночь переходят
	# стрела длинного лука и заряд в колчане. Личный болт героя не в счёт.
	sim.command(h.id, ["ability", 3, h.pos])
	sim._loose_archer(early, Defs.SOLDIERS.archer)
	sim._tick_shots(3.0)
	sim._loose_archer(bow, Defs.SOLDIERS.longbow)
	sim.command(r.id, ["shoot", Vector3.RIGHT])
	sim._tick_phase(1.1)
	if not st.is_night() or st.shots.size() != 2 or late.volley != "fire":
		return false
	var hp := second.hp
	sim._tick_shots(3.0)
	if second.hp >= hp:
		return false
	sim._loose_archer(late, Defs.SOLDIERS.archer)
	foe.pos += Vector3.BACK * 4.0
	second.pos += Vector3.BACK * 4.0
	sim._tick_shots(3.0)
	# Лёд теряют погибший и сменщик у орудия. Последняя стрела ещё летит.
	sim.command(r.id, ["ability", 3, r.pos])
	sim._damage_soldier(early, 999.0)
	sim._bind_crew(_of_kind(st, "gatetower"), late)
	sim._loose_archer(bow, Defs.SOLDIERS.longbow)
	st.night_time = Defs.NIGHT_MAX
	sim._tick_phase(Defs.TICK)
	var expected := {
		"fire": {"issued": 2, "fired": 2, "hits": 1, "misses": 1, "unused": 0, "flying": 0},
		"ice": {"issued": 3, "fired": 1, "hits": 0, "misses": 0, "unused": 3, "flying": 1},
	}
	print("  зачарованные залпы на рассвете ", st.night_report.get("volleys", {}))
	if st.night_report.get("volleys", {}) != expected:
		return false
	sim._tick_shots(3.0)
	var client := GameState.new(st.map)
	for ev: Array in sim.events:
		if ev[0] == "night_report":
			client.apply(ev)
	var joined := GameState.new(st.map)
	joined.unpack_full(st.pack_full())
	sim._start_night()
	return client.night_report.volleys == expected and joined.night_report.volleys == expected \
		and st.night_report.is_empty() and sim._tally.finish(st).volleys.ice.issued == 0


## Гоблин бежит за героем поперёк выстрела в 15 м. Короткий лёд кончается в полёте.
func _lead_ice() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var bow := sim._spawn_soldier(_bow_arm(st), "archer")
	var e := _plant(sim, "goblin", Vector3(1, 0, 45))
	h.pos = e.pos + Vector3.FORWARD * 5.5
	sim._tick_enemy(e, Defs.TICK)
	var start := e.pos
	bow.pos = start + Vector3.RIGHT * 15.0
	bow.target = e.id
	var ok := true
	for ice: float in [Defs.ENCHANT_ICE_TIME, 0.6, 0.0]:
		e.pos = start
		e.slow = ice
		var hp := e.hp
		sim._loose_archer(bow, Defs.SOLDIERS.archer)
		if st.shots.size() != 1:
			return false
		var shot: GameState.Shot = st.shots.values()[0]
		for i in ceili(shot.dur / Defs.TICK) + 1:
			h.pos = e.pos + Vector3.FORWARD * 5.5
			sim._tick_enemy(e, Defs.TICK)
			sim._tick_shots(Defs.TICK)
			if st.shots.is_empty():
				break
		print("  стрела с 15 м, лёд %.2f с, полёт %.2f с, до гоблина %.2f м, урон %.0f" % [
			ice, shot.dur, _xy(shot.to, e.pos), hp - e.hp])
		ok = ok and e.hp < hp and st.shots.is_empty()
	return ok


## Две серии попаданий перекрыли проход между ними. Сами точки ударов мельче порога.
func _crater_overlap() -> bool:
	var pack := _worker_world()
	var st: GameState = pack["st"]
	var sim: Sim = pack["sim"]
	var hero: GameState.Hero = pack["hero"]
	var cell := _crater_spot(st)
	if cell < 0:
		return false
	var at := WorldMap.cell_center(cell)
	for dx: float in [-1.0, 1.0]:
		for _i in 4:
			sim._emit(["crater", at.x + dx, at.z, 2.7, 0.85])
	var left := st.map.dug_at(at.x - 1.0, at.z)
	var right := st.map.dug_at(at.x + 1.0, at.z)
	var depth := st.map.dug_at(at.x, at.z)
	var blocked := not st.hero_can_enter(cell) and not sim._enemy_can_enter(cell, false)
	hero.pos = at + Vector3(0, 0, -8)
	if not st.crater_offer(hero).is_empty():
		return false
	hero.pos = at + Vector3(0, 0, -4)
	var client := GameState.new(WorldMap.new(st.map.seed_value))
	client.unpack_full(st.pack_full())
	var peer: GameState.Hero = client.heroes[hero.id]
	var offer: Dictionary = st.options_for(hero).get("use", {})
	var remote: Dictionary = client.options_for(peer).get("use", {})
	print("  перекрытие: удары %.2f/%.2f, центр %.2f, проход закрыт %s, цель хоста/клиента %s/%s" % [left, right, depth, blocked, offer.get("pos"), remote.get("pos")])
	if not blocked or client.hero_can_enter(cell) or depth < Defs.CRATER_DEEP or maxf(left, right) >= Defs.CRATER_DEEP:
		return false
	sim.events.clear()
	sim.command(hero.id, ["use"])
	sim.command(hero.id, ["use"])
	var orders := 0
	for ev: Array in sim.events:
		if ev[0] == "crater_order":
			client.apply(ev)
			orders += 1
	print("  два нажатия: приказов %d" % orders)
	if offer.get("what") != "crater" or offer.get("pos") != at or remote != offer or orders != 1:
		return false
	if st.crater_orders != [[at.x, at.z]] or client.crater_orders != st.crater_orders:
		return false
	if not st.crater_offer(hero).is_empty() or not client.crater_offer(peer).is_empty():
		return false
	sim.fill_hut()
	for _i in int(80.0 / Defs.TICK):
		sim.events.clear()
		sim.tick(Defs.TICK)
		for ev: Array in sim.events:
			if ev[0] in ["crater", "crater_order"]:
				client.apply(ev)
		if st.crater_orders.is_empty():
			break
	var after := st.map.dug_at(at.x, at.z)
	var open := st.hero_can_enter(cell) and sim._enemy_can_enter(cell, false) and sim._field[cell] < Sim.INF
	print("  после засыпки: центр %.2f, проход героя и врага %s, клиента %s" % [after, open, client.hero_can_enter(cell)])
	return open and client.hero_can_enter(cell) and after < Defs.CRATER_FILL_TO \
		and is_equal_approx(after, client.map.dug_at(at.x, at.z)) \
		and st.crater_orders.is_empty() and client.crater_orders.is_empty() \
		and st.crater_offer(hero).is_empty() and client.crater_offer(peer).is_empty()


## Время до выхода учитывает повороты, но не высоту дороги, засаду и ожидание героя.
func _escort_eta() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	st.chronicle.routes[0] = -1
	h.pos = st.escort_entry(h).target
	st.phase_left = 11.5
	var row := st.escort_entry(h)
	var ok: bool = row.get("sunset") == 12
	for i in 2:
		var path: PackedVector3Array = row.paths[i]
		var length := 0.0
		for j in range(1, path.size()):
			length += sim._xz(path[j - 1], path[j])
		var a: Dictionary = row.actions[i]
		var seconds := ceili(length / Defs.ESCORT_SPEED)
		print("  %s, без боя %s с (ждём %d), до заката %s с, поздно %s" % [a.title, a.get("seconds"), seconds, row.get("sunset"), a.get("late")])
		if not a.title.ends_with(" · %d м" % roundi(length)) or a.get("seconds") != seconds \
				or a.get("late") != (i == 1) or not a.ok or a.cmd != ["escort", 1, -1, i + 1]:
			ok = false
	# Неглубокая воронка меняет только высоту, глубокая заставляет объехать её.
	st.apply(["crater", 1.0, 47.0, 1.7, 3.0])
	var slope := st.escort_entry(h)
	st.apply(["crater", 1.0, 47.0, 1.7, 3.0])
	var around := st.escort_entry(h)
	var direct: Dictionary = row.actions[0]
	var rerouted: Dictionary = around.actions[0]
	print("  воронка: %s → %s → %s, теперь %s с" % [direct.title, slope.actions[0].title, rerouted.title, rerouted.get("seconds")])
	if slope.actions != row.actions or around.paths[0] == row.paths[0] \
			or rerouted.get("seconds", 0) <= direct.get("seconds", 0):
		ok = false
	st.phase_left = Defs.HORN_BEFORE
	var late := st.escort_entry(h)
	print("  после рога до заката %s с, поздно %s / %s" % [late.get("sunset"), late.actions[0].get("late"), late.actions[1].get("late")])
	for a: Dictionary in late.actions:
		if not a.ok or not a.get("late", false) or late.get("sunset") != ceili(st.phase_left):
			ok = false
	st.phase = "night"
	var night := st.escort_entry(h)
	if night.has("sunset") or night.actions[0].get("late", false) or night.actions[1].get("late", false):
		ok = false
	st.phase = "day"
	# Перекрываем поворот вместе со всеми запасными точками обхода.
	st.apply(["crater", 15.0, 45.0, 12.0, 10.0])
	var blocked := st.escort_entry(h)
	var detour: Dictionary = blocked.actions[1]
	print("  обход закрыт, время %s, поздно %s" % [detour.get("seconds"), detour.get("late", false)])
	if not blocked.paths[1].is_empty() or detour.ok or detour.has("seconds") or detour.get("late", false) \
			or not detour.text.begins_with("Путь перекрыт") or not blocked.actions[0].ok:
		ok = false
	sim.command(h.id, direct.cmd)
	return ok and st.escort.get("status") == "moving"


## До первого шага время на экране должно совпасть с выбранной дорогой в дневнике.
func _escort_clock() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	st.chronicle.routes[0] = -1
	h.pos = st.escort_entry(h).target
	var hud := Hud.new()
	hud.st = st
	hud._escort_time = Label.new()
	hud._escort_alert = Label.new()
	# До первого кадра нет viewport. Созданные без setup узлы освобождаем вместе с HUD.
	for node: Node in [hud._escort_time, hud._escort_alert, hud._goal_flag, hud._repair_mark,
			hud._bag_row, hud.journal, hud.journal._landmark]:
		hud.add_child(node)
	var ok := true
	for i in 2:
		st.escort = {}
		var path: PackedVector3Array = st.escort_entry(h).paths[i]
		var meters := 0.0
		for j in range(1, path.size()):
			meters += sim._xz(path[j - 1], path[j])
		var travel := meters / Defs.ESCORT_SPEED
		# Две одинаковые цифры на часах ещё не означают, что к закату уже поздно.
		for margin: float in [0.1, 0.0, -0.1]:
			st.escort = {}
			st.phase_left = travel + margin
			var action: Dictionary = st.escort_entry(h).actions[i]
			sim.command(h.id, action.cmd)
			hud._update_escort_time()
			print("  ход %.2f с, до заката %.2f с, дневник %d с, экран: %s · %s" % [
				travel, st.phase_left, action.seconds, hud._escort_time.text, hud._escort_alert.text])
			if not hud._escort_time.visible or action.seconds != ceili(travel) or ("%d с хода" % action.seconds) not in hud._escort_time.text \
					or action.late != (margin <= 0.0) or ("Обоз не успеет!" in hud._escort_alert.text) != action.late:
				ok = false
	st.phase_left = Defs.BELL_BEFORE
	st.escort.status = "ambush"
	hud._update_escort_time()
	ok = ok and "Сними засаду" in hud._escort_time.text and "После рога" in hud._escort_alert.text
	st.escort.status = "moving"
	st.escort.cursor = st.escort.path.size() - 1
	st.escort.pos = st.escort.goal + Vector3.RIGHT * (Defs.HORN_BEFORE - 0.1) * Defs.ESCORT_SPEED
	hud._update_escort_time()
	print("  перед порогом рога: %s · %s" % [hud._escort_time.text, hud._escort_alert.text])
	ok = ok and "После рога" not in hud._escort_alert.text and "Сними засаду" not in hud._escort_time.text
	st.escort.pos = st.escort.goal + Vector3.RIGHT * 0.5
	st.escort.status = "waiting"
	st.phase_left = 0.1
	hud._update_escort_time()
	print("  на последней секунде: %s · %s" % [hud._escort_time.text, hud._escort_alert.text])
	ok = ok and "Меньше секунды хода" in hud._escort_time.text and "Без учёта ожидания" in hud._escort_time.text
	ok = ok and "До заката меньше секунды" in hud._escort_alert.text and "Обоз не успеет!" in hud._escort_alert.text
	hud.free()
	return ok


## На обходе при повороте расстояние до ворот по прямой иногда даже растёт.
func _escort_mileage() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	st.chronicle.routes[0] = -1
	h.pos = st.escort_entry(h).target
	sim.events.clear()
	sim.command(h.id, st.escort_entry(h).actions[1].cmd)
	var trip := st.escort
	var path: PackedVector3Array = trip.path
	var length := 0.0
	for i in range(1, path.size()):
		length += sim._xz(path[i - 1], path[i])
	var chord := sim._xz(trip.pos, trip.goal)
	var before := float(st.call("escort_remaining")) if st.has_method("escort_remaining") else chord
	print("  обход %.2f м, по прямой %.2f м, над обозом %.2f м" % [length, chord, before])
	if before < chord + 5.0 or not is_equal_approx(before, length):
		return false
	var covered := 0.0
	for i in 120:
		h.pos = trip.pos
		sim.tick(0.1)
		var left := float(st.call("escort_remaining"))
		if trip.status == "ambush":
			var client := GameState.new(WorldMap.new(7))
			for ev: Array in sim.events:
				if String(ev[0]).begins_with("escort"):
					client.apply(bytes_to_var(var_to_bytes(ev)))
			var joined := GameState.new(WorldMap.new(7))
			joined.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
			print("  у засады осталось %.2f м, клиент %.2f м, при входе %.2f м" % [left, client.call("escort_remaining"), joined.call("escort_remaining")])
			return left > 0.0 and left < before and left == client.call("escort_remaining") and left == joined.call("escort_remaining")
		covered += 0.1 * Defs.ESCORT_SPEED
		if absf(left + covered - length) > 0.002:
			return false
	return false


## Выбор главы определяет, кто уцелел. Короткая дорога и обход дают один и тот же груз.
func _epilogue_memory() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var client := GameState.new(WorldMap.new(7))
	st.day = Defs.NIGHTS
	st.over = "victory"
	var widest := 0.0
	for row: Array in [
		[[-1, -2, -1, -1], "Город двух берегов", "Лада", "седьмая", "муку", "список павших", "плиты"],
		[[-2, -1, -2, -2], "Живая стража", "гонец", "до набега", "доски", "Клеймо наместника", "железо"],
		[[1, -1, 0, -1], "Первая переправа", "Лада не вернулась", "огонь погас", "", "литейщик", "железо"],
		[[-1, 2, 0, -2], "Последняя клятва", "Лада", "седьмая", "муку", Chronicle.LOST[1], ""],
		[[0, 0, 0, 0], "Одинокая крепость", Chronicle.LOST[0], "дозора", "", Chronicle.LOST[1], ""],
	]:
		st.chronicle.routes = row[0]
		st.rescued.fill(0)
		var before := st.epilogue()
		if before.size() != 4 or before[0] != row[1]:
			print("  ", row[1], " — ожидались две отдельные строки о людях, получено ", before)
			return false
		for roads: Array in [[0, 0], [1, 0], [0, 2], [2, 1]]:
			st.rescued[0] = roads[0] if row[0][0] < 0 else 0
			st.rescued[1] = roads[1] if row[0][1] < 0 else 0
			var ending := st.epilogue()
			client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
			if client.epilogue() != ending or ending.slice(0, 2) != before.slice(0, 2):
				return false
			var first: String = ending[2]
			var second: String = ending[3]
			if row[2] not in first or row[3] not in first or row[5] not in second:
				return false
			if row[4] != "" and ((row[4] in first) != (roads[0] > 0)):
				return false
			if row[6] != "" and ((row[6] in second) != (roads[1] > 0)):
				return false
			for line: String in [first, second]:
				widest = maxf(widest, ThemeDB.fallback_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x)
		print("  ", before[0], " · ", before[2], " ", before[3])
	print("  ширина строк эпилога %.0f из 1194, снимок клиента совпал" % widest)
	return widest <= 1194.0


## Закрытый приём откладывает эффект дара, но в кузнице дар уже можно выбрать.
func _relic_gift_skills() -> bool:
	var pack := _forge_arms_world()
	var st: GameState = pack.st
	var sim: Sim = pack.sim
	var ranger := sim.add_hero(2, "hero_red")
	var slots := {"repel": 1, "heart": 1, "anvil": 0, "echo": 1, "barb": 1, "flurry": 1, "spring": 2, "shower": 3}
	var font := ThemeDB.fallback_font
	var w := ChronicleBook.PAGE.x - ChronicleBook.LEFT - 62
	var column := (w - 12) * 0.5 - 28
	var widest := 0.0
	for h: GameState.Hero in [pack.hero, ranger]:
		h.pos = pack.forge.pos
		h.xp = Defs.HERO_LEVEL_XP.back()
		for item: Dictionary in HeroRelics.ITEMS[h.look]:
			h.relics[item.key] = 1
		for levels: Array in [[1, 0, 0], [1, 1, 0], [2, 0, 1], [3, 2, 3]]:
			h.ability_levels.assign(levels)
			h.ability_cd.fill(5.0)
			for row: Dictionary in st.relic_entries(h):
				if row.actions.size() != 2 or not _relic_preview_fits(row):
					return false
				for action: Dictionary in row.actions:
					var slot: int = slots[action.cmd[1]]
					var locked: bool = slot > 0 and levels[slot - 1] == 0
					var expected := "Приём не нужен"
					if slot > 0:
						expected = ("Открой «%s»" if locked else "«%s» открыт") % HeroTechniques.title(h.look, slot)
					if action.get("skill_hint", "") != expected or action.get("needs_unlock") != locked \
							or not action.ok or st.relic_event(h, action.cmd).is_empty():
						print("  ", action.title, " · ожидалось: ", expected, " · получено: ", action.get("skill_hint", "нет подсказки"))
						return false
					widest = maxf(widest, font.get_string_size(expected, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x)
					# Дневник подбирает кегль от 16 вниз. Оставляем хотя бы 15 для двух строк.
					var size := font.get_multiline_string_size(action.upgraded, HORIZONTAL_ALIGNMENT_LEFT, column, 15)
					if size.y > font.get_height(15) * 2 + 2:
						print("  Больше двух строк после усиления: ", action.upgraded, " ", size)
						return false
				var stage_w := font.get_string_size(row.stage.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
				var effect_w := font.get_string_size(row.effect, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
				var progress_w := font.get_string_size(row.progress, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
				if not row.stage.contains("Личный выбор без отмены") or stage_w > w - 240 or effect_w + 12 + progress_w > w:
					print("  ", row.title, " · заголовок ", stage_w, " · эффект с опытом ", effect_w + 12 + progress_w)
					return false
		print("  ", h.look, " · проверены оба предмета и четыре дара")
	# Передача чар идёт от героя. «Ливень» расширяет только дождь в точке прицела.
	ranger.ability_levels[2] = 0
	ranger.ability_cd.fill(0.0)
	var before: Dictionary = st.relic_entries(ranger)[1]
	ranger.enchant = "ice"
	var yard := _bow_arm(st)
	var near := sim._spawn_soldier(yard, "archer")
	var far := sim._spawn_soldier(yard, "longbow")
	near.pos = ranger.pos + Vector3.LEFT
	far.pos = ranger.pos + Vector3.RIGHT * (Defs.AURA_RADIUS + 0.1)
	if st.relic_entries(ranger)[1] != before or not _relic_click(sim, ranger, 1, 1):
		return false
	sim.command(ranger.id, ["ability", 3, far.pos])
	if ranger.ability_levels[2] != 0 or ranger.rain_left > 0.0 or near.volley != "":
		return false
	ranger.ability_points = Defs.ABILITY_COST
	sim.command(ranger.id, st.ability_offer(ranger, 3).cmd)
	sim.command(ranger.id, ["ability", 3, far.pos])
	print("  Подсказки о приёмах: до %.0f из %.0f пикселей" % [widest, column])
	print("  «Ливень» · лучник у героя: ", near.volley, " · у цели без чар: ", far.volley == "")
	return widest <= column and ranger.rain_left > 0.0 and ranger.rain_radius() > Defs.RAIN_RADIUS \
		and near.volley == "ice" and far.volley == ""


## У решения, попытки и доставки разная память. После рассвета остаётся только факт доставки.
func _tale_threads() -> bool:
	var st := GameState.new(WorldMap.new(7))
	var sim := Sim.new(st, 7)
	var h := sim.add_hero(1)
	var goods := [["мук", "доск"], ["желез", "плит"], ["зерн", "скоб"], ["лес", "осколк"]]
	var ok := true
	var font := ThemeDB.fallback_font
	var width := ChronicleBook.PAGE.x - ChronicleBook.LEFT - 62
	for n in 4:
		var last := (n + 1) * Defs.CHAPTER_DAYS
		for i in 2:
			st.chronicle.routes.fill(0)
			st.rescued.fill(0)
			st.apply(["phase", "night", last, 0.0])
			var skipped := st.story_entry(h)
			st.chronicle.routes[n] = i + 1
			var missed := st.story_entry(h)
			if missed.lore != Chronicle.memory(st, n) or missed.effect == skipped.effect or not st.escort_entry(h).is_empty():
				print("  Не вспомнили начатое дело: ", missed)
				return false
			st.apply(["phase", "day", last - 1, Defs.DAY_LEN])
			var follow := st.story_entry(h)
			st.chronicle.routes[n] = -i - 1
			var result := Chronicle.memory(st, n)
			var start := st.escort_entry(h)
			st.apply(["escort", {"day": st.day, "chapter": n, "status": "failed", "hp": 0.0}])
			var broken := st.escort_entry(h)
			st.apply(["phase", "day", last, Defs.DAY_LEN])
			var retry := st.escort_entry(h)
			st.apply(["phase", "night", last, 0.0])
			var expired := st.escort_entry(h)
			st.apply(["escort", {"day": st.day, "chapter": n, "status": "failed", "hp": 1.0}])
			var late := st.escort_entry(h)
			if retry.actions.size() != 2 or broken.hint == late.hint or "разбит" not in broken.effect.to_lower() \
					or "разбит" in late.effect.to_lower() or late.effect == expired.effect \
					or broken.lore == start.lore or expired.lore == start.lore or Chronicle.memory(st, n) != result:
				print("  Глава %d, путь %d: разбитая повозка, закат и пропуск — " % [n + 1, i + 1], broken.effect, " / ", late.effect, " / ", expired.effect)
				ok = false
			if n < 3:
				st.apply(["phase", "day", last + 1, Defs.DAY_LEN])
				var echo: String = st.story_entry(h).effect
				st.rescued[n] = 1
				var delivered: String = st.story_entry(h).effect
				if echo == delivered or goods[n][i] not in delivered.to_lower() or "разбит" in echo:
					print("  В следующей главе потерялась доставка: ", delivered)
					ok = false
			st.apply(["phase", "day", last - 1, Defs.DAY_LEN])
			st.rescued[n] = 1
			st.apply(["phase", "day", last, Defs.DAY_LEN])
			var arrived := st.escort_entry(h)
			st.rescued[n] = 2
			var detour := st.escort_entry(h)
			if arrived.lore == start.lore or "везут" in arrived.lore or goods[n][i] not in arrived.lore.to_lower() \
					or arrived.lore != detour.lore or arrived.hint == detour.hint or "К утру" in result:
				print("  После доставки: ", result, " / ", arrived.lore)
				ok = false
			if font.get_string_size(result, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x > width:
				print("  Длинная запись в летописи: ", result)
				ok = false
			for row: Dictionary in [follow, start, broken, expired, late, arrived, missed]:
				if font.get_multiline_string_size(row.lore, HORIZONTAL_ALIGNMENT_LEFT, width, 21).y > font.get_height(21) * 4 + 2:
					print("  Длинная запись в дневнике: ", row.lore)
					ok = false
			print("  %d.%d · " % [n + 1, i + 1], arrived.lore)
	st.apply(["phase", "night", Defs.NIGHTS, 0.0])
	st.over = "victory"
	var widest := 0.0
	var count := 0
	for names in [0, 1, 2, -1, -2]:
		for oath in [0, 1, 2, -1, -2]:
			st.chronicle.routes = [0, 0, names, oath]
			var lines := {}
			for third in ([0, 1] if names < 0 else [0]):
				for fourth in ([0, 2, -1] if oath < 0 else [0]):
					st.rescued[2] = third
					st.rescued[3] = maxi(0, fourth)
					st.escort = {"chapter": 3, "day": st.day, "status": "failed", "hp": 0.0} if fourth == -1 else {}
					var line: String = st.epilogue()[1]
					if lines.has(line) or "несут камни" in line or (names != -2 and "звон" in line) or ("разбит" in line) != (fourth == -1):
						print("  Финал не учитывает главу или обоз: ", line)
						ok = false
					lines[line] = true
					count += 1
					var length := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
					if length > 1194.0:
						print("  Длинная строка эпилога: ", line)
					widest = maxf(widest, length)
	print("  Третья и четвёртая главы · вариантов %d, ширина до %.0f из 1194" % [count, widest])
	return ok and widest <= 1194.0


## Сравниваем обещание до выбора с действием, которое затем разрешит сервер.
func _relic_preview() -> bool:
	var pack := _forge_arms_world()
	var st: GameState = pack.st
	var sim: Sim = pack.sim
	for h: GameState.Hero in [pack.hero, sim.add_hero(2, "hero_red")]:
		h.pos = pack.forge.pos
		for slot in HeroRelics.ITEMS[h.look].size():
			var item: Dictionary = HeroRelics.ITEMS[h.look][slot]
			var early: int = Defs.RELIC_NIGHTS[slot]
			var level: int = Defs.RELIC_LEVEL[slot]
			var xp: int = Defs.HERO_LEVEL_XP[level - 1]
			var wait := "Усиление с %d-го дня или с %d-го при уровне %d (%d опыта)" % [early + 1, early, level, xp]
			for entry: Array in [[early - 1, xp, false], [early, xp - 1, false], [early, xp, true], [early + 1, 0, true]]:
				st.day = entry[0]
				h.xp = entry[1]
				var ready: bool = entry[2]
				var timing := "Можно усилить сразу после выбора" if ready else wait
				for choice in item.gifts.size():
					h.relics = {item.key: 1}
					var row: Dictionary = st.relic_entries(h)[slot]
					if row.get("upgrade", "") != timing or row.actions.size() != 2:
						print("  ", item.title, ", день ", st.day, ", опыт ", h.xp, ", ожидалось: ", timing)
						return false
					if row.progress != "Уровень %d · Опыт %d" % [h.level, h.xp] or not _relic_preview_fits(row):
						return false
					var key: String = item.gifts[choice]
					var gift: Dictionary = Defs.RELIC_GIFTS[key]
					var action: Dictionary = row.actions[choice]
					var now: String = gift.text % String.num(gift.steps[1], 2).replace(".", ",")
					var later: String = gift.text % String.num(gift.steps[2], 2).replace(".", ",")
					if row.title != item.title or row.lore != item.lore or action.title != gift.title \
							or not action.text.begins_with(now) or action.get("upgraded", "") != later \
							or h.relics.size() != 1 or not _relic_click(sim, h, slot, choice):
						return false
					var chosen: Dictionary = st.relic_entries(h)[slot]
					if (not ready and not chosen.hint.begins_with(wait)) or not chosen.effect.ends_with(now) \
							or not chosen.actions[0].text.begins_with(later) \
							or chosen.actions[0].ok != ready or _relic_click(sim, h, slot) != ready:
						return false
					if h.relic_bonus(key) != gift.steps[2 if ready else 1]:
						return false
			print("  ", item.title, " · оба дара · дни ", early, "/", early + 1, " · порог опыта ", xp)
	return true


## При 1280 × 720 вся страница масштабируется вместе со шрифтом. Считаем строки в координатах дневника.
func _relic_preview_fits(row: Dictionary) -> bool:
	var font := ThemeDB.fallback_font
	var w := ChronicleBook.PAGE.x - ChronicleBook.LEFT - 62
	var column := (w - 12) * 0.5 - 28
	var blocks := [[row.title, 34, w - 240, 1], [row.title, 17, ChronicleBook.LEFT - 77, 1],
		[row.progress, 16, w - 387, 1], [row.lore, 20, w, 2], [row.effect, 18, w, 1],
		[row.hint, 17, w, 1], [row.upgrade, 17, w, 1]]
	for action: Dictionary in row.actions:
		blocks.append([action.title, 18, column, 1])
		blocks.append([action.text, 16, column, 3])
		blocks.append([action.upgraded, 16, column, 3])
	for block: Array in blocks:
		var size := font.get_multiline_string_size(block[0], HORIZONTAL_ALIGNMENT_LEFT, block[2], block[1])
		if size.x > block[2] or size.y > font.get_height(block[1]) * block[3] + 2.0:
			print("  Не помещается в дневнике: ", block[0], " ", size)
			return false
	return true
