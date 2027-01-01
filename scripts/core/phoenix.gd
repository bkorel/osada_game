class_name Phoenix
extends RefCounted
## Птица, яйцо и возрождённая птица — одна цель волны с общей историей
## попаданий. Добивание и добыча принадлежат лишь окончательной гибели.


static func _dry(st: GameState, p: Vector3) -> bool:
	if maxf(absf(p.x), absf(p.z)) >= Defs.HALF - Defs.CELL:
		return false
	var c := WorldMap.cell_of(p.x, p.z)
	if st.map.cells[c] != WorldMap.OPEN or st.moat_at(c) or st.node_blocks(c):
		return false
	var s := st.struct_at(c)
	return (s == null or not s.alive()) and st.hero_fits(p.x, p.z)


static func _safe(st: GameState, p: Vector3) -> bool:
	if not _dry(st, p):
		return false
	# Центр бывает на суше, а перья и край скорлупы уже в кладке.
	for x in [-1, 0, 1]:
		for z in [-1, 0, 1]:
			if (x != 0 or z != 0) and not _dry(st, p + Vector3(x, 0, z) * Defs.PHOENIX_NEST_RADIUS):
				return false
	# Узкая полоса между водой и кладкой может не оставить места для замаха.
	for dir: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.BACK, Vector3.FORWARD]:
		if _dry(st, p + dir * Defs.CELL):
			return true
	return false


static func _nest(sim: Sim, pos: Vector3) -> Vector3:
	if _safe(sim.st, pos):
		return Vector3(pos.x, sim.st.ground(pos.x, pos.z), pos.z)
	var center := WorldMap.cell_center(WorldMap.cell_of(pos.x, pos.z))
	for r in Defs.GRID:
		var best := Vector3.INF
		var nearest := INF
		# Ближайший берег. Не обходим всё поле за каждый тик.
		for x in range(-r, r + 1):
			for z in range(-r, r + 1, 1 if absi(x) == r else 2 * r):
				var p := center + Vector3(x, 0, z) * Defs.CELL
				var d := sim._xz(p, pos)
				if d < nearest and _safe(sim.st, p):
					nearest = d
					best = p
		if best.is_finite():
			best.y = sim.st.ground(best.x, best.z)
			return best
	return sim._crystal_ground(pos)


static func fall(sim: Sim, e: GameState.Enemy) -> void:
	e.egg_time = Defs.PHOENIX_HATCH + Defs.PHOENIX_FALL
	e.max_hp = e.full_hp()
	e.hp = e.max_hp
	e.attack_t = -1.0
	e.moving = false
	e.step_x = 0.0
	e.step_z = 0.0
	e.repath = 0.0
	e.target_struct = -1
	e.target_soldier = -1
	e.home = _nest(sim, e.pos)


static func incubate(sim: Sim, e: GameState.Enemy, dt: float) -> void:
	var left := e.egg_time - Defs.PHOENIX_HATCH
	e.egg_time = maxf(0.0, e.egg_time - dt)
	if left > 0.0:
		# Парабола падения, горизонтально летим к ближайшему твёрдому месту.
		var part := minf(dt / left, 1.0)
		var t := 1.0 - left / Defs.PHOENIX_FALL
		var next := lerpf(t, 1.0, part)
		var above := e.pos.y + e.lift - e.home.y
		var y := e.home.y + above * (1.0 - next * next) / maxf(0.00001, 1.0 - t * t)
		e.pos = e.pos.lerp(e.home, part)
		e.pos.y = sim.st.ground(e.pos.x, e.pos.z)
		e.lift = maxf(y - e.pos.y, 0.0)
		if e.egg_time <= Defs.PHOENIX_HATCH:
			e.lift = 0.0
			sim._fx("phoenix", e.pos, "egg")
	if e.egg_time > Defs.PHOENIX_HATCH:
		return
	# Воронка, починка стены или обрыв могли появиться под яйцом после падения.
	if not _dry(sim.st, e.pos):
		e.pos = _nest(sim, e.pos)
	e.pos.y = sim.st.ground(e.pos.x, e.pos.z)
	if e.egg_time > 0.0:
		return
	e.egg_time = -1.0
	e.max_hp = e.full_hp()
	e.hp = e.max_hp * Defs.PHOENIX_RISE
	e.cd = Defs.PHOENIX_FALL
	sim._fx("phoenix", e.pos, "rise")


static func _defence(st: GameState, s: GameState.Struct) -> bool:
	return s.camp < 0 and s.alive() and st.crew_tower(s) and s.hot_until <= st.time


static func _ranged(st: GameState, u: GameState.Soldier) -> bool:
	# Лекарь тоже действует издали, но у него нет выстрела. На платформе
	# выбираем само орудие, чтобы расчёт не заслонил его от перегрева.
	return u.alive and not u.hidden and Defs.SOLDIERS[u.kind].has("shot") \
		and not (st.on_platform(u) and st.structs[u.crew].weapon != "" and st.structs[u.crew].hot_until <= st.time)


static func target(st: GameState, e: GameState.Enemy) -> void:
	e.target_soldier = -1
	e.target_struct = st.sanctuary.id
	var nearest := INF
	for s in st.structs:
		if not _defence(st, s):
			continue
		var dist := Vector2(s.pos.x - e.pos.x, s.pos.z - e.pos.z).length_squared()
		if dist < nearest:
			e.target_struct = s.id
			nearest = dist
	for u: GameState.Soldier in st.soldiers.values():
		if not _ranged(st, u):
			continue
		var dist := Vector2(u.pos.x - e.pos.x, u.pos.z - e.pos.z).length_squared()
		if dist < nearest:
			e.target_struct = -1
			e.target_soldier = u.id
			nearest = dist


static func _aim(st: GameState, e: GameState.Enemy) -> Vector3:
	if e.target_soldier >= 0:
		var u: GameState.Soldier = st.soldiers.get(e.target_soldier)
		return u.pos if u != null and _ranged(st, u) else Vector3.INF
	if e.target_struct >= 0:
		var s := st.structs[e.target_struct]
		if s == st.sanctuary or _defence(st, s):
			return Vector3(s.pos.x, s.top, s.pos.z)
	return Vector3.INF


static func step(sim: Sim, e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if Decoy.divert(sim, e, d, dt):
		return
	var point := _aim(sim.st, e)
	if e.repath <= 0.0 or not point.is_finite():
		target(sim.st, e)
		point = _aim(sim.st, e)
		e.repath = Defs.PHOENIX_SEEK
	var dist := sim._xz(e.pos, point)
	var close := float(d.reach)
	var height := maxf(close, point.y + 1.1 - e.pos.y)
	var want := lerpf(height, float(d.alt), smoothstep(close, close + float(d.speed), dist))
	e.lift = move_toward(e.lift, want, dt * Defs.PHOENIX_CLIMB)
	if dist <= close:
		sim._face(e, point, dt)
		sim._flyer_above_wall(e)
		sim._begin(e, -1, e.target_struct, e.target_soldier)
	else:
		sim._drake_goto(e, d, point, dt * sim._slow_mul(e))


static func hit(sim: Sim, e: GameState.Enemy, d: Dictionary) -> void:
	if e.target_struct == Decoy.TARGET:
		Decoy.hit(sim, e)
		return
	var st := sim.st
	var point := _aim(st, e)
	if not point.is_finite() or sim._xz(e.pos, point) > float(d.reach) + Defs.HERO_RADIUS:
		return
	var dmg := e.damage(d.dmg)
	if e.target_soldier >= 0:
		sim._damage_soldier(st.soldiers[e.target_soldier], dmg, e.kind)
		sim._fx("phoenix", point, "claw")
		return
	var s := st.structs[e.target_struct]
	if s.breakable():
		sim._damage_struct(s, e.damage(d.struct), point, e.kind)
		sim._fx("phoenix", point, "claw")
		return
	# Башня несокрушима, но перегреть можно и пустое орудие.
	s.hot_until = st.time + Defs.PHOENIX_HEAT
	sim._struct_changed(s)
	sim._fx("phoenix", point, "heat", s.id)
	var h: GameState.Hero = st.heroes.get(s.user)
	if h != null and h.alive and h.mount == s.id:
		sim._damage_hero(h, dmg, e.kind)
	else:
		var crew := st.crew_man(s)
		if st.on_platform(crew):
			sim._damage_soldier(crew, dmg, e.kind)
