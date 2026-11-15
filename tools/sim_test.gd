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
