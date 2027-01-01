class_name Burrows
extends RefCounted
## Проход под внешней стеной. Клетки стены и рва всегда остаются прежними.
## Только ведущий временно вынимает идущих под землёй из списка целей.


## Порядок уже известен после разделения колонн. Волки занимают места
## в объявленной численности, но отдельно из бюджета не оплачиваются.
static func reserve(queue: Array) -> void:
	for i in range(queue.size() - 1, -1, -1):
		var item: Dictionary = queue[i]
		if item.kind != "centipede":
			continue
		for j in Defs.BURROW_PACK:
			queue.insert(i + j + 1, {"kind": "wolf", "t": item.t, "pos": item.pos, "lane": item.lane, "burrow_slot": j})


static func start(sim: Sim, boss: GameState.Enemy) -> void:
	boss.burrow_owner = boss.id
	var back := sim._outward(boss.pos)
	var side := Vector3(-back.z, 0, back.x)
	for i in Defs.BURROW_PACK:
		var offset := (i - 0.5 * (Defs.BURROW_PACK - 1)) * Defs.BURROW_SPREAD
		var at := boss.pos + back * Defs.BURROW_TRAIL + side * offset
		# Группа может выходить несколько тиков. Идентификатор ведущего
		# известен лишь в момент рождения, а место имеет каждый заранее.
		if sim._queue.size() > i and sim._queue[i].get("burrow_slot", -1) == i:
			sim._queue[i].pos = at
			sim._queue[i].burrow_owner = boss.id
			sim._queue[i].burrow_flank = offset
		elif sim.st.day > Defs.NIGHTS:
			sim._queue.push_front({"kind": "wolf", "t": sim.st.night_time, "pos": at, "lane": sim._lane_of(boss.pos),
				"burrow_owner": boss.id, "burrow_flank": offset})
		else:
			var wolf := sim.spawn_enemy("wolf", at)
			wolf.burrow_owner = boss.id
			wolf.burrow_flank = offset


static func _open(sim: Sim, p: Vector3) -> bool:
	var cell := WorldMap.cell_of(p.x, p.z)
	return sim._enemy_can_enter(cell, false) and sim.st.hero_can_enter(cell) and not sim.st.moat_at(cell) and sim._field[cell] < Sim.INF


static func _site(sim: Sim, boss: GameState.Enemy) -> Dictionary:
	var nearest := Defs.BURROW_SEEK
	var site := {}
	var normal := sim._outward(boss.pos)
	for wall: GameState.Struct in sim.st.structs:
		if wall.kind != "wall" or not wall.alive() or not wall.blocks or sim._outward(wall.pos) != normal:
			continue
		var entry := wall.pos + normal * Defs.BURROW_OUT
		var dist := sim._xz(boss.pos, entry)
		if dist > nearest or not _open(sim, entry) or not sim._clear(boss.pos, entry, false):
			continue
		var out := wall.pos - normal * Defs.BURROW_IN
		if not _open(sim, out) or not sim.st.inside_walls(out):
			continue
		var occupied := false
		for other: Dictionary in sim.st.burrows.values():
			if other.wall == wall.id:
				occupied = true
				break
		if not occupied:
			nearest = dist
			entry.y = sim.st.ground(entry.x, entry.z)
			out.y = sim.st.ground(out.x, out.z)
			site = {"entry": entry, "exit": out, "wall": wall.id}
	return site


## Пока подбирается место, зверь остаётся обычной целью на земле.
## Если к стене больше не пробиться, вся группа переходит к обычному штурму.
static func move(sim: Sim, e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	var st := sim.st
	var owner := e.burrow_owner
	var hole: Dictionary = st.burrows.get(owner, {})
	var boss: GameState.Enemy = st.enemies.get(owner)
	if not st.is_night() or st.inside_walls(e.pos) or (hole.is_empty() and (boss == null or not boss.alive or boss.burrow_owner < 0)):
		e.burrow_owner = -1
		return false
	if e.id != owner:
		var goal: Vector3 = hole.entry if not hole.is_empty() else boss.pos
		if hole.is_empty() or st.time < hole.opens:
			var back := sim._outward(goal)
			var aside := goal + back * Defs.BURROW_TRAIL + Vector3(-back.z, 0, back.x) * e.burrow_flank
			if sim._enemy_can_enter(WorldMap.cell_of(aside.x, aside.z), false) and sim._clear(e.pos, aside, false):
				goal = aside
		if sim._xz(e.pos, goal) <= Defs.BURROW_WAIT:
			e.moving = false
			sim._face(e, goal, dt)
		elif sim._clear(e.pos, goal, false):
			sim._steer(e, d, goal, dt, 1.0)
		else:
			sim._follow(e, d, dt)
		return true
	if not hole.is_empty():
		e.moving = false
		sim._face(e, hole.exit, dt)
		return true
	if sim._ring_at(e.pos) > Defs.BURROW_SEEK:
		return false
	e.burrow_wait += dt
	if e.burrow_wait >= Defs.BURROW_TIMEOUT:
		e.burrow_owner = -1
		return false
	if e.burrow_site.is_empty():
		if e.repath > 0.0:
			return false
		e.repath = Defs.BURROW_RETRY
		e.burrow_site = _site(sim, e)
		if e.burrow_site.is_empty():
			return false
	var site := e.burrow_site
	if not st.structs[site.wall].alive() or not _open(sim, site.entry) or not _open(sim, site.exit):
		e.burrow_site = {}
		return false
	if sim._xz(e.pos, site.entry) > Defs.BURROW_TOUCH:
		sim._steer(e, d, site.entry, dt, 1.0)
		return true
	e.moving = false
	sim._face(e, site.exit, dt)
	site.opens = st.time + Defs.BURROW_DIG
	site.ends = float(site.opens) + Defs.BURROW_WINDOW
	site.sent = 0
	site.next = site.opens
	e.burrow_site = {}
	sim._emit(["burrow", e.id, site])
	sim._fx("dig_start", site.entry)
	return true


static func _enter(sim: Sim, e: GameState.Enemy, hole: Dictionary) -> void:
	var owner := e.burrow_owner
	sim.st.remove_enemy(e)
	sim._buried[e.id] = {"unit": e, "since": sim.st.time}
	var state := hole.duplicate()
	state.sent += 1
	state.next = sim.st.time + Defs.BURROW_INTERVAL
	sim._emit(["burrow", owner, state])
	sim._fx("dig_in", hole.entry)


static func _emerge(sim: Sim, e: GameState.Enemy, at: Vector3) -> void:
	sim._buried.erase(e.id)
	e.burrow_owner = -1
	e.pos = sim._open_spot(at)
	e.pos.y = sim.st.ground(e.pos.x, e.pos.z)
	e.next_cell = -1
	e.repath = 0.0
	sim.st.add_enemy(e)
	sim._fx("dig_out", e.pos)


static func close(sim: Sim, owner: int) -> void:
	var hole: Dictionary = sim.st.burrows.get(owner, {})
	if hole.is_empty():
		return
	for rider: Dictionary in sim._buried.values():
		var e: GameState.Enemy = rider.unit
		if e.burrow_owner == owner:
			_emerge(sim, e, hole.entry)
	for e: GameState.Enemy in sim.st.enemies.values():
		if e.burrow_owner == owner:
			e.burrow_owner = -1
			e.burrow_site = {}
	sim._emit(["burrow", owner, {}])
	sim._fx("dig_close", hole.entry)
	sim._fx("dig_close", hole.exit)


static func clear(sim: Sim) -> void:
	for owner: int in sim.st.burrows.keys():
		close(sim, owner)
	for e: GameState.Enemy in sim.st.enemies.values():
		if e.burrow_owner >= 0:
			e.burrow_owner = -1
			e.burrow_site = {}


## До обновления пространственного индекса. Уже вышедшие во двор при
## обвале не возвращаются. Нет ни телепорта через стену, ни новых трупов.
static func tick(sim: Sim) -> void:
	var st := sim.st
	for owner: int in st.burrows.keys():
		var hole: Dictionary = st.burrows[owner]
		var boss: GameState.Enemy = st.enemies.get(owner)
		var failed: bool = hole.sent == 0 and (boss == null or not boss.alive)
		if failed or not st.is_night() or not st.structs[hole.wall].alive() or not _open(sim, hole.entry) or not _open(sim, hole.exit):
			close(sim, owner)
			continue
		var traffic := false
		for rider: Dictionary in sim._buried.values():
			var e: GameState.Enemy = rider.unit
			if e.burrow_owner != owner:
				continue
			var t := (st.time - float(rider.since)) / Defs.BURROW_TRAVEL
			if t >= 1.0:
				_emerge(sim, e, hole.exit)
			else:
				traffic = true
				var start: Vector3 = hole.entry
				e.pos = start.lerp(hole.exit, t) - Vector3.UP * sin(t * PI) * Defs.BURROW_DEPTH
		if st.time >= hole.ends or hole.sent >= Defs.BURROW_PACK + 1:
			if not traffic:
				close(sim, owner)
			continue
		if st.time < hole.next:
			continue
		if hole.sent == 0:
			_enter(sim, boss, hole)
			continue
		for e: GameState.Enemy in st.enemies.values():
			if e.burrow_owner == owner and e.alive and e.attack_t < 0.0 and sim._xz(e.pos, hole.entry) <= Defs.BURROW_TOUCH:
				_enter(sim, e, hole)
				break
