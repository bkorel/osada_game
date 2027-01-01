extends RefCounted
## Паутина держит бойца на его месте в строю. Вне досягаемости укуса
## Паучиха не караулит жертву за кладкой, а идёт обычным путём лазающих.


static func hunt(sim: Sim, e: GameState.Enemy) -> GameState.Soldier:
	var prey: GameState.Soldier
	var nearest := Defs.WEB_RANGE
	for u: GameState.Soldier in sim.st.soldiers.values():
		if not u.alive or u.hidden or u.kind in ["worker", "griffin"] or u.crew >= 0:
			continue
		var dist := sim._xz(e.pos, u.pos)
		if dist > nearest or not sim._melee_clear(e, u.pos, true):
			continue
		nearest = dist
		prey = u
	if prey != null and e.web_cd <= 0.0 and prey.web_left <= 0.0 and prey.web_grace <= 0.0:
		e.web_cd = Defs.WEB_CD
		prey.web_left = Defs.WEB_TIME
		prey.moving = false
		prey.attack_t = -1.0
		prey.target = -1
		prey.spell = ""
		prey.ring_foe = -1
	return prey


static func held(sim: Sim, u: GameState.Soldier, dt: float) -> bool:
	if u.web_grace > 0.0:
		u.web_grace = maxf(0.0, u.web_grace - dt)
	if u.web_left <= 0.0:
		return false
	u.web_left = maxf(0.0, u.web_left - dt)
	# С падением опоры рвутся нити. Спуском дальше ведает обычный ход стрелка.
	if u.ladder >= 0 and not sim.st.structs[u.ladder].alive():
		u.web_left = 0.0
	elif u.ladder < 0 and sim._feet_up(u) and sim._masonry_under(u.pos) == null:
		u.web_left = 0.0
	if u.web_left > 0.0:
		return true
	u.web_grace = Defs.WEB_GRACE
	return false


static func burn(sim: Sim, u: GameState.Soldier, owner: int) -> void:
	if u.web_left <= 0.0:
		return
	u.web_left = 0.0
	if u.alive and owner >= 0:
		FireOath.rescue(sim, owner)
	u.web_grace = Defs.WEB_GRACE
	sim._fx("magic", u.pos, "silk_fire", Defs.WEB_RADIUS)


static func burst(sim: Sim, at: Vector3, radius: float, owner: int = -1) -> void:
	for u: GameState.Soldier in sim.st.soldiers.values():
		if u.web_left > 0.0 and sim._xz(at, u.pos) <= radius:
			burn(sim, u, owner)


## Огонь клинка достаёт нити даже без врага рядом. Боец не становится целью удара.
static func swing(sim: Sim, h: GameState.Hero) -> void:
	for u: GameState.Soldier in sim.st.soldiers.values():
		if u.web_left <= 0.0 or absf(u.pos.y - h.pos.y) > Defs.SWORD_LIFT:
			continue
		var to := u.pos - h.pos
		to.y = 0.0
		var dist := to.length()
		if dist > Defs.SWORD_RANGE or (dist > 0.7 and to.dot(h.swing_dir) < dist * Defs.SWORD_ARC):
			continue
		# Зубцы выше рук, но не разделяют людей на одном боевом ходу.
		if sim.st.on_wall_walk(h.pos) and sim.st.on_wall_walk(u.pos):
			burn(sim, u, h.id)
		elif sim.st.shot_line(h.pos + Vector3.UP, u.pos + Vector3.UP, -1) > 1.0:
			burn(sim, u, h.id)


## После ухода врага можно провести огненный болт через нити. Стена его остановит.
static func bolt(sim: Sim, a: Vector3, b: Vector3, block_t: float, owner: int) -> void:
	for u: GameState.Soldier in sim.st.soldiers.values():
		if u.web_left <= 0.0:
			continue
		var chest := u.pos + Vector3.UP
		var t := sim.st.seg_t(a, b, chest)
		if t < block_t and a.lerp(b, t).distance_to(chest) <= Defs.WEB_RADIUS:
			burn(sim, u, owner)
