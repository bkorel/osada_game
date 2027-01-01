class_name FalseFlag
extends RefCounted
## Одна общая кража за партию. Дозор несёт уже существующий боец лагеря,
## до первой тревоги — носильщик на своём обычном маршруте.


static func available(st: GameState) -> bool:
	return st.phase == "day" and st.false_flag.stage == "ready" and Defs.wave_plan(st.day).faction in ["humans", "all"]


static func target(st: GameState) -> Vector3:
	if available(st):
		return Defs.FLAG_POST
	return Defs.FLAG_SITE if st.false_flag.stage == "carry" else Vector3.INF


static func watched(st: GameState, pos: Vector3) -> bool:
	var e: GameState.Enemy = st.enemies.get(st.false_flag.scout)
	return e != null and e.alive and Vector2(e.pos.x - pos.x, e.pos.z - pos.z).length() <= Defs.FLAG_SIGHT


static func offer(st: GameState, h: GameState.Hero) -> Dictionary:
	var point := target(st)
	if not point.is_finite() or st.false_flag.carrier not in [0, h.id]:
		return {}
	if Vector2(h.pos.x - point.x, h.pos.z - point.z).length() > Defs.FLAG_REACH:
		return {}
	var label := "Забрать знамя" if st.false_flag.carrier == 0 else "Поставить ложное знамя"
	if watched(st, h.pos):
		label += " · разведчик видит!"
	return {"what": "false_flag", "text": label}


static func change(sim: Sim, stage: String, carrier := 0) -> void:
	sim._emit(["false_flag", {"stage": stage, "carrier": carrier, "scout": sim.st.false_flag.scout}])
	var msg: String = {"caught": "Разведчик раскрыл подмену!", "carry": "Неси знамя к ложной стоянке · J",
		"planted": "Знамя поставлено. Ждём Осаждающих.", "lost": "Знамя потеряно."}.get(stage, "")
	if msg != "":
		for id in sim.st.heroes:
			sim.events.append(["say", id, msg])


static func use(sim: Sim, h: GameState.Hero) -> void:
	if watched(sim.st, h.pos):
		change(sim, "caught")
	elif sim.st.false_flag.carrier == 0:
		change(sim, "carry", h.id)
	else:
		change(sim, "planted")


static func tick(sim: Sim) -> void:
	var st := sim.st
	var flag := st.false_flag
	if flag.stage == "carry":
		var h: GameState.Hero = st.heroes.get(flag.carrier)
		if h == null or not h.alive:
			change(sim, "lost")
		elif watched(st, h.pos):
			change(sim, "caught")
	elif flag.stage == "planted" and st.phase == "day" and watched(st, Defs.FLAG_SITE):
		change(sim, "caught")
	elif flag.scout < 0 and available(st):
		var id := -1
		var nearest := INF
		for e: GameState.Enemy in st.enemies.values():
			if e.alive and e.camp == Defs.FLAG_BASE:
				if e.guard_post >= 0:
					id = e.id
					break
				if e.kind == "hauler" and sim._xz(e.pos, Defs.FLAG_POST) < nearest:
					nearest = sim._xz(e.pos, Defs.FLAG_POST)
					id = e.id
		sim._emit(["false_flag", {"stage": "ready", "carrier": 0, "scout": id if id >= 0 else 0}])


static func dusk(sim: Sim) -> void:
	var flag := sim.st.false_flag
	if flag.stage == "carry":
		change(sim, "lost")
	elif flag.stage == "ready" and flag.scout >= 0:
		sim._emit(["false_flag", {"stage": "ready", "carrier": 0, "scout": -1}])
	elif flag.stage == "planted":
		var count := 0
		for item: Dictionary in sim._queue:
			if item.get("lane") == Defs.FLAG_BASE and item.get("kind") in Defs.FLAG_FOOT:
				count += 1
		sim._flag_quota = mini(Defs.FLAG_LIMIT, ceili(count * Defs.FLAG_SHARE))


static func step(sim: Sim, e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	# Если новую воронку не обойти, боец всё равно вернётся к штурму.
	e.flag_timeout -= dt
	if e.flag_timeout <= 0.0:
		e.flag_left = 0.0
	elif sim._xz(e.pos, Defs.FLAG_SITE) > Defs.FLAG_DEPLOY:
		sim._steer(e, d, Defs.FLAG_SITE, dt, 1.0)
	else:
		e.moving = false
		e.flag_left -= dt
