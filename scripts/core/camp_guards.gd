class_name CampGuards
extends RefCounted
## Местная тревога. Последний нападавший важнее, но если он ушёл,
## оставшийся у базы напарник отвечает только за свои попадания.

var _attackers := {}  # база -> номера нападавших в порядке попаданий


func alarm(sim: Sim, base: int, hero_id: int) -> void:
	var ids: Array = _attackers.get_or_add(base, [])
	ids.erase(hero_id)
	ids.append(hero_id)
	for bar in sim.st.structs:
		if bar.camp != base or bar.kind != "camp_barracks" or not bar.alive() or sim.st.time < bar.guard_ready:
			continue
		var homes := {}
		for e: GameState.Enemy in sim.st.enemies.values():
			if e.alive and e.guard_post == bar.id:
				homes[WorldMap.cell_of(e.home.x, e.home.z)] = true
		if homes.size() >= Defs.CAMP_GUARDS:
			continue
		var kind: String = Defs.CAMP_GUARD_KIND[Defs.BASES[base]["faction"]]
		# Как при выходе носильщиков, не меняем будущую волну из-за случайной задержки.
		var saved := sim.rng.state
		while homes.size() < Defs.CAMP_GUARDS:
			var cell := _exit_cell(sim, bar, homes)
			if cell < 0:
				break
			var guard := sim.spawn_enemy(kind, WorldMap.cell_center(cell), base)
			guard.guard_post = bar.id
			homes[cell] = true
			bar.guard_ready = sim.st.time + Defs.CAMP_GUARD_PAUSE
		sim.rng.state = saved


## В соседнем доме стройка может закончиться, пока стражник в погоне.
## Место ожидания оставляем вне всех площадок, даже пустых.
func _exit_cell(sim: Sim, bar: GameState.Struct, taken: Dictionary) -> int:
	var origin := WorldMap.cell_of(bar.pos.x, bar.pos.z)
	var best := -1
	var distance := 1.0e9
	for dz in range(-4, 4):
		for dx in range(-4, 4):
			var cell := origin + dz * Defs.GRID + dx
			if cell < 0 or cell >= sim.map.cells.size() or taken.has(cell) or sim.st.struct_at(cell) != null:
				continue
			if not sim._enemy_can_enter(cell, false) or sim._field[cell] >= Sim.INF:
				continue
			var at := WorldMap.cell_center(cell)
			var gap := sim._xz(at, bar.pos)
			if gap < distance:
				distance = gap
				best = cell
	return best


func _target(sim: Sim, base: int) -> GameState.Hero:
	var ids: Array = _attackers.get(base, [])
	var gate := sim._base_gate(base)
	for i in range(ids.size() - 1, -1, -1):
		var h: GameState.Hero = sim.st.heroes.get(ids[i])
		if h == null or not h.alive or h.mount >= 0 or sim._xz(h.pos, gate) > Defs.CAMP_GUARD_RADIUS:
			ids.remove_at(i)
	return sim.st.heroes.get(ids.back()) if not ids.is_empty() else null


func step(sim: Sim, e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	# Дом мог достроиться на пути во время погони.
	if not sim._enemy_can_enter(WorldMap.cell_of(e.pos.x, e.pos.z), false):
		e.pos = sim._open_spot(e.pos)
		e.pos.y = sim.st.ground(e.pos.x, e.pos.z)
		e.next_cell = -1
		e.repath = 0.0
	var h := _target(sim, e.camp)
	e.target_hero = h.id if h != null else -1
	var goal := h.pos if h != null else e.home
	var gap := sim._xz(e.pos, goal)
	if h == null and gap < 1.0:
		e.moving = false
		return
	var direct := sim._clear(e.pos, goal, false) and sim._shot_line(e.pos + Vector3.UP, goal + Vector3.UP, -1) > 1.0
	if direct and h != null and gap <= float(d["reach"]) + Defs.HERO_RADIUS:
		sim._face(e, goal, dt)
		sim._begin(e, h.id, -1)
		return
	if not direct:
		# Та же нитка проходимых клеток, что у осадной башни, без запасного хода к замку.
		var here := WorldMap.cell_of(e.pos.x, e.pos.z)
		var dest := WorldMap.cell_of(goal.x, goal.z)
		if e.repath <= 0.0 or here == e.next_cell or e.guard_route.get("route_goal", -1) != dest:
			e.next_cell = sim._tower_next(e.guard_route, here, dest) if sim._enemy_can_enter(dest, false) else -1
			e.repath = 0.5
		if e.next_cell < 0:
			e.moving = false
			return
		goal = WorldMap.cell_center(e.next_cell)
	else:
		e.next_cell = -1
		e.repath = 0.0
	sim._steer(e, d, goal, dt, sim._camp_training.speed(sim.st, e.camp, "horde"))


## Приёмы наносят урон в момент попадания, с теми же рангом и кузницей, что по врагам.
static func area(sim: Sim, h: GameState.Hero, rain: bool) -> void:
	var at := h.rain_pos if rain else h.pos
	var radius := h.rain_radius() if rain else h.spin_radius()
	var damage := Defs.RAIN_DAMAGE if rain else Defs.SPIN_DAMAGE
	damage *= HeroTechniques.power(h, 3 if rain else 1) * sim._forge()
	for s in sim.st.structs:
		if s.camp < 0 or sim._dist_struct(at, s) > radius:
			continue
		if rain or _in_reach(sim, s, at, radius):
			sim._damage_struct(s, damage, s.pos + Vector3.UP, "arrow" if rain else "sword", h.id)


static func charge(sim: Sim, h: GameState.Hero, origin: Vector3) -> void:
	var damage := Defs.SHIELD_DAMAGE * HeroTechniques.power(h, 2) * sim._forge()
	for s in sim.st.structs:
		if s.camp >= 0 and _in_reach(sim, s, origin, Defs.SHIELD_RADIUS, h.pos):
			sim._damage_struct(s, damage, s.pos + Vector3.UP, "sword", h.id)


## Щит проходит вдоль отрезка, круговой удар стоит на месте. Проверяем
## ближайшую грань каждой клетки, чтобы за частоколом не пострадал второй дом.
static func _in_reach(sim: Sim, s: GameState.Struct, start: Vector3, radius: float, end: Vector3 = Vector3.INF) -> bool:
	var half := Defs.CELL * 0.5
	for cell in s.cells:
		var c := WorldMap.cell_center(cell)
		var at := start
		if end != Vector3.INF:
			c.y = start.y
			at = start.lerp(end, sim._seg_t(start, end, c))
		var edge := Vector3(clampf(at.x, c.x - half, c.x + half), at.y, clampf(at.z, c.z - half, c.z + half))
		if at.distance_to(edge) <= radius and sim._shot_line(at + Vector3.UP, edge + Vector3.UP, s.id) > 1.0:
			return true
	return false
