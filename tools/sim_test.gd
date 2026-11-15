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
	# бонусы построек: одна и та же величина без постройки и с ней
	var forge := _of_kind(st2, "forge")
	var dmg_on := _sword_damage(sim2, h2)
	forge.built = false
	var dmg_off := _sword_damage(sim2, h2)
	forge.built = true
	print("  кузница: удар без %.1f, с кузницей %.1f" % [dmg_off, dmg_on])
	ok = ok and dmg_off > 0.0 and dmg_on > dmg_off and _near(dmg_on / dmg_off, Defs.FORGE_DMG_MUL)
	var store := _of_kind(st2, "storehouse")
	store.built = false
	var cap_off := st2.carry_cap()
	store.built = true
	var cap_on := st2.carry_cap()
	print("  склад: мешок без %d, со складом %d" % [cap_off, cap_on])
	ok = ok and cap_off == Defs.HERO_CARRY and cap_on == Defs.HERO_CARRY_STORE
	var infirmary := _of_kind(st2, "infirmary")
	var respawn_on := _death_respawn(sim2, h2)
	infirmary.built = false
	var respawn_off := _death_respawn(sim2, h2)
	infirmary.built = true
	print("  лазарет, возрождение: без %.2f с, с лазаретом %.2f с" % [respawn_off, respawn_on])
	ok = ok and respawn_off > respawn_on and _near(respawn_on / respawn_off, Defs.INFIRMARY_RESPAWN_MUL)
	var heal_on := _castle_heal(sim2, h2)
	infirmary.built = false
	var heal_off := _castle_heal(sim2, h2)
	infirmary.built = true
	print("  лазарет, лечение: без %.2f, с лазаретом %.2f" % [heal_off, heal_on])
	ok = ok and heal_on > heal_off and _near(heal_on / heal_off, Defs.INFIRMARY_REGEN_MUL)
	# залипание: в любую ночь каждый враг должен дойти до дела, а не стоять на месте
	for day in [1, 2, 3, 4, 5, 6, 7, 8, 9]:
		ok = _night_flow(day) and ok
	ok = _spider_off_wall() and ok
	ok = _spider_crests(1) and ok
	ok = _spider_crests(2) and ok
	ok = _bat_one_hit() and ok
	ok = _bat_swarm() and ok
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
