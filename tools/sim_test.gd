extends SceneTree
# Проверка правил без графики: godot --headless --path . -s tools/sim_test.gd

func _initialize() -> void:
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
		ok = ok and v < Sim.INF
	# сбор: рубим ближайшее дерево
	var tree: GameState.ResNode = null
	for n in st.nodes:
		if n.kind == "tree":
			tree = n
			break
	h.pos = tree.pos + Vector3(1.5, 0, 0)
	for i in 3:
		sim.command(1, ["atk", Vector3(-1, 0, 0)])
		for k in 20:
			sim.tick(Defs.TICK)
	print("  дерево: осталось ударов %d, в мешке дерева %d" % [tree.left, h.carry["wood"]])
	ok = ok and tree.left == 0 and int(h.carry["wood"]) == 9
	# сдача в замке
	h.pos = Vector3(0, 0, 15)
	sim.tick(Defs.TICK)
	print("  склад: %s" % [st.stock])
	ok = ok and int(st.stock["wood"]) == 39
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
	ok = ok and st.over == "defeat"
	# стройка: герой стоит на месте под мастерскую и строит — его должно выставить наружу
	var st2 := GameState.new(WorldMap.new(7))
	var sim2 := Sim.new(st2, 7)
	var h2 := sim2.add_hero(1)
	st2.stock = {"wood": 999, "stone": 999, "iron": 999, "crystal": 999}
	for s in st2.structs:
		if s.built or s.kind == "bridge":
			continue
		h2.pos = s.pos
		sim2.command(1, ["use"])
		var out := st2.hero_fits(h2.pos.x, h2.pos.z)
		print("  стройка %s: построено %s, герой снаружи %s (отнесло на %.1f м)" % [s.kind, s.built, out, Vector2(h2.pos.x - s.pos.x, h2.pos.z - s.pos.z).length()])
		ok = ok and s.built and out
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
	ok = ok and wall.hp > 0.0 and st2.hero_fits(h2.pos.x, h2.pos.z)
	# второй ярус и орудие на свободную башню
	h2.pos = wall.pos + Vector3(0, 0, 3.0)
	wall.hp = wall.max_hp
	sim2.command(1, ["upgrade"])
	print("  второй ярус: ярус %d, прочность %d" % [wall.tier, int(wall.hp)])
	ok = ok and wall.tier == 2
	for s in st2.structs:
		if s.kind == "tower" and s.weapon == "":
			h2.pos = s.pos + Vector3(-signf(s.pos.x), 0, -signf(s.pos.z)) * 4.5
			sim2.command(1, ["weapon", "catapult"])
			print("  орудие на башню: %s" % s.weapon)
			ok = ok and s.weapon == "catapult"
			break
	# залипание: в любую ночь каждый враг должен дойти до дела, а не стоять на месте
	for day in [1, 2, 3, 4, 6, 7, 9]:
		ok = _night_flow(day) and ok
	print("SIM %s" % ("ok" if ok else "FAIL"))
	quit(0 if ok else 1)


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
