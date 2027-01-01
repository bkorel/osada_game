class_name PowderWagon
extends RefCounted
## Обоз батареи. Две роли у оплаченных рыцарей — охранять и догонять.
## Телегу в число бойцов не включаем: рассвет от её судьбы не зависит.

static func _write(sim: Sim, task: Dictionary) -> void:
	task.rev = int(sim.st.powder.get("rev", 0)) + 1
	var level := sim.st.powder_level
	if task.status == "delivered":
		level = mini(level + 1, Defs.POWDER_MAX)
	sim._emit(["powder", task, level])


static func reset(sim: Sim, dawn: bool) -> void:
	sim._powder_guards.clear()
	sim._powder_guns.clear()
	sim._powder_reload.clear()
	sim._powder_skip.clear()
	var state: String = sim.st.powder.get("status", "")
	if dawn and state in ["dropped", "towed"]:
		return
	sim._powder_trail.clear()
	if state != "":
		_write(sim, {"status": ""})


static func side(axis: Vector3, index: int) -> Vector3:
	return axis.cross(Vector3.UP) * (Defs.POWDER_ESCORT if index == 0 else -Defs.POWDER_ESCORT)


static func add_gun(sim: Sim, gun: GameState.Enemy, count: int) -> void:
	sim._powder_guns.append(gun.id)
	if sim.st.powder.get("status", "") != "":
		# В поздней ночи орудия могут появиться с разницей в несколько тиков.
		if sim.st.powder.status != "supply":
			sim._powder_skip[gun.id] = true
		return
	var at := CannonTrophy._site(sim.st, gun.pos - gun.battery_axis * Defs.POWDER_TRAIL, 0)
	if not at.is_finite():
		at = gun.pos
	sim._powder_trail = PackedVector3Array([at, gun.pos])
	_write(sim, {"status": "supply", "pos": at, "axis": gun.battery_axis,
		"rounds": count, "total": count, "carrier": 0})


static func fired(sim: Sim, gun: GameState.Enemy) -> void:
	if gun.id in sim._powder_guns and sim.st.powder.status == "supply":
		var d: Dictionary = Defs.ENEMIES.cannon
		sim._powder_reload[gun.id] = sim.st.time + float(d.cd) + float(d.alen) - gun.attack_t


## Отменяем незавершённый выстрел. Если ядро уже в пути или стена
## ещё не в пределах досягаемости, списываем ровно следующий замах.
static func _interrupt(sim: Sim) -> void:
	var d: Dictionary = Defs.ENEMIES.cannon
	for id: int in sim._powder_guns:
		var gun: GameState.Enemy = sim.st.enemies.get(id)
		if gun == null or not gun.alive:
			continue
		if gun.attack_t >= 0.0 and not gun.hit_done:
			gun.cd = float(d.cd) + float(d.alen) - gun.attack_t
			gun.attack_t = -1.0
			gun.target_struct = -1
			gun.cannon_fired = false
		else:
			sim._powder_skip[id] = true
	sim._powder_reload.clear()


static func can_take(st: GameState, h: GameState.Hero) -> bool:
	var task := st.powder
	if task.get("status", "") not in ["supply", "dropped"] or st.over != "":
		return false
	if not h.alive or h.mount >= 0 or st.on_wall_walk(h.pos) or st.trophy.get("carrier", 0) == h.id:
		return false
	return CannonTrophy._distance(h.pos, task.pos) <= Defs.TROPHY_REACH and CannonTrophy._clear(st, task.pos, h.pos)


static func take(sim: Sim, h: GameState.Hero) -> void:
	if not can_take(sim.st, h):
		return
	var task := sim.st.powder.duplicate()
	if task.status == "supply":
		_interrupt(sim)
	task.status = "towed"
	task.carrier = h.id
	sim._powder_trail = PackedVector3Array([task.pos, h.pos])
	_write(sim, task)


static func leave(sim: Sim, id: int) -> void:
	if id == 0 or sim.st.powder.get("carrier") != id:
		return
	var task := sim.st.powder.duplicate()
	task.status = "dropped"
	task.carrier = 0
	sim._powder_trail.clear()
	_write(sim, task)


static func _tow(sim: Sim) -> void:
	var st := sim.st
	var task := st.powder
	var h: GameState.Hero = st.heroes.get(task.carrier)
	var trail := sim._powder_trail
	if h == null or not h.alive or h.mount >= 0 or st.on_wall_walk(h.pos) or trail.is_empty() \
			or CannonTrophy._distance(trail[-1], h.pos) > Defs.WILD_STEP_LIMIT or not CannonTrophy._clear(st, trail[-1], h.pos):
		leave(sim, task.carrier)
		return
	trail = CannonTrophy.follow(st, trail, h.pos, Defs.TROPHY_SHAFT)
	if trail.is_empty():
		leave(sim, task.carrier)
		return
	sim._powder_trail = trail
	task.pos = trail[0]
	if st.inside_walls(task.pos) and st.inside_walls(h.pos):
		sim._powder_trail.clear()
		sim._powder_guards.clear()
		var done := task.duplicate()
		done.status = "delivered"
		done.carrier = 0
		_write(sim, done)


static func tick(sim: Sim) -> void:
	var st := sim.st
	var task := st.powder
	if task.status == "towed":
		_tow(sim)
	if task.status != "supply":
		return
	for id: int in sim._powder_reload.keys():
		if sim._powder_reload[id] <= st.time:
			sim._powder_reload.erase(id)
	var rounds := int(task.total) - sim._powder_reload.size()
	if rounds != task.rounds:
		task = task.duplicate()
		task.rounds = rounds
		_write(sim, task)
		task = st.powder
	for id: int in sim._powder_guns:
		var gun: GameState.Enemy = st.enemies.get(id)
		if gun == null or not gun.alive:
			continue
		var trail := sim._powder_trail
		if trail.is_empty():
			trail.append(task.pos)
		sim._powder_trail = CannonTrophy.follow(st, trail, gun.pos, Defs.POWDER_TRAIL)
		if not sim._powder_trail.is_empty():
			task.pos = sim._powder_trail[0]
		return
	# Орудия разбиты. Рыцари уходят в штурм, но могут повернуть за похитителем.
	sim._powder_guns.clear()


static func guard(sim: Sim, e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	var task := sim.st.powder
	var h: GameState.Hero = sim.st.heroes.get(task.get("carrier", 0))
	if h != null and h.alive:
		sim._set_hero_aim(h)
		if sim._xz(e.pos, h.pos) <= float(d.reach) + Defs.HERO_RADIUS and sim._melee_clear(e, h.pos, false):
			sim._face(e, h.pos, dt)
			sim._begin(e, h.id, -1)
		else:
			sim._steer(e, d, h.pos, dt, Defs.POWDER_CHASE)
		return true
	if task.status != "supply" or sim._powder_guns.is_empty():
		return false
	sim._pick_aim(e, d)
	if sim._aim_ok and sim._xz(e.pos, sim._aim.pos) <= float(d.reach) + sim._aim.radius:
		sim._face(e, sim._aim.pos, dt)
		sim._begin(e, sim._hid, -1, sim._sid)
		return true
	var flank := sim._powder_guards.find(e.id)
	var at: Vector3 = task.pos + side(task.axis, flank)
	# Пока орудия ведут огонь, один рыцарь проверяет передок, другой тыл.
	# На переходе не отстаём от телеги и не заходим в непроходимую клетку.
	var phase := sim.st.night_time * TAU / Defs.POWDER_CIRCUIT
	var post: Vector3 = at + task.axis * (cos(phase) * Defs.POWDER_PATROL * (1.0 if flank == 0 else -1.0))
	if CannonTrophy._clear(sim.st, at, post):
		at = post
	sim._steer(e, d, at, dt, 1.0)
	return true


static func area(sim: Sim, h: GameState.Hero, at: Vector3, radius: float, rain := false) -> void:
	var task := sim.st.powder
	if task.get("status") == "supply" and sim._xz(task.pos, at) <= radius + Defs.POWDER_BODY:
		if rain or CannonTrophy._clear(sim.st, at, task.pos):
			burst(sim, h.id)


static func sword(sim: Sim, h: GameState.Hero, dir: Vector3) -> void:
	var to: Vector3 = sim.st.powder.pos - h.pos
	to.y = 0.0
	if to.length() > Defs.SWORD_RANGE + Defs.POWDER_BODY or sim.st.on_wall_walk(h.pos):
		return
	if (to.length() <= Defs.POWDER_BODY or to.normalized().dot(dir) >= Defs.SWORD_ARC) and CannonTrophy._clear(sim.st, h.pos, sim.st.powder.pos):
		burst(sim, h.id)


static func burst(sim: Sim, owner: int) -> void:
	var task := sim.st.powder
	if task.get("status") != "supply":
		return
	var at: Vector3 = task.pos
	_interrupt(sim)
	sim._powder_guards.clear()
	sim._powder_trail.clear()
	_write(sim, {"status": "burned", "pos": at})
	sim._fx("boom", at, 1.0)
	sim._emit(["crater", at.x, at.z, Defs.POWDER_CRATER, Defs.POWDER_DEPTH])
	sim._blast(at, Defs.POWDER_RADIUS, Defs.POWDER_DAMAGE, Defs.POWDER_DAMAGE, -1)
	for e: GameState.Enemy in sim.st.enemies.values():
		if e.alive and e.lift <= Defs.POWDER_RADIUS and sim._xz(e.pos, at) <= Defs.POWDER_RADIUS:
			sim._damage_enemy(e, Defs.POWDER_DAMAGE, "boulder", owner)
