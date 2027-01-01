extends RefCounted
## Проклятие остаётся в указанной точке. Снимок несёт его как неподвижный
## снаряд, поэтому вошедший во время замаха тоже видит оставшееся время.

static func step(sim: Sim, e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var st := sim.st
	if st.time >= float(sim._rite.get(e.id, 0.0)):
		sim._rite[e.id] = st.time + float(d.raise.every)
		sim._raise_near(e, d.raise)
	var best: float = d.range
	var at := Vector3.INF
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount >= 0:
			continue
		var gap := sim._xz(e.pos, h.pos)
		if gap <= best and st.curse_clear(e.pos, h.pos):
			best = gap
			at = h.pos
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden or st.on_platform(u) or sim._griffin_high(u):
			continue
		var gap := sim._xz(e.pos, u.pos)
		if gap <= best and st.curse_clear(e.pos, u.pos):
			best = gap
			at = u.pos
	if at == Vector3.INF:
		# Как пехота, ищем пролом или бьём ближайшую преграду на пути к Камню.
		sim._follow(e, d, dt)
		return
	sim._face(e, at, dt)
	sim._begin(e, -1, -1)
	if e.attack_t < 0.0:
		return
	at.y = st.ground(at.x, at.z)
	var mark := sim._shot("curse", at)
	mark.owner = e.id
	mark.foe = true
	mark.from = e.pos
	mark.radius = d.splash
	mark.dur = float(d.alen) * float(d.hit)
	mark.dmg = e.damage(d.dmg)
	sim._fx("combat_cast", e.pos, e.kind)


static func tick_mark(sim: Sim, mark: GameState.Shot) -> void:
	var st := sim.st
	var e: GameState.Enemy = st.enemies.get(mark.owner)
	if e == null or not e.alive or e.retreat or (e.attack_t < 0.0 and not e.hit_done):
		st.shots.erase(mark.id)
		return
	mark.t = e.attack_t
	if not e.hit_done:
		return
	st.shots.erase(mark.id)
	# Восстановленная за время замаха стена может закрыть и сам центр.
	if not st.curse_clear(mark.from, mark.pos):
		return
	sim._fx("curse", mark.pos)
	for h: GameState.Hero in st.heroes.values():
		if h.alive and h.mount < 0 and _inside(sim, mark, h.pos):
			sim._note_torch_hit(h.pos)
			sim._damage_hero(h, mark.dmg, e.kind, "magic")
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and not u.hidden and not st.on_platform(u) and not sim._griffin_high(u) and _inside(sim, mark, u.pos):
			sim._note_torch_hit(u.pos)
			sim._damage_soldier(u, mark.dmg, e.kind, "magic")


static func _inside(sim: Sim, mark: GameState.Shot, pos: Vector3) -> bool:
	return sim._xz(mark.pos, pos) <= mark.radius and sim.st.curse_exposed(mark.from, mark.pos, pos)
