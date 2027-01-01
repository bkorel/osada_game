class_name CannonTrophy
extends RefCounted
## Общий станок для мастерской. Охрана, тележка и право на пушки
## не занимают ни место обоза главы, ни личную запись героя.

static func _distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _fits(st: GameState, p: Vector3) -> bool:
	return p.is_finite() and maxf(absf(p.x), absf(p.z)) < Defs.HALF and st.hero_fits(p.x, p.z)


## Преграду между двумя сетевыми координатами тоже нельзя перескочить.
static func _clear(st: GameState, a: Vector3, b: Vector3) -> bool:
	var steps := maxi(1, ceili(_distance(a, b) / Defs.HERO_RADIUS))
	for i in range(1, steps + 1):
		if not _fits(st, a.lerp(b, float(i) / steps)):
			return false
	return true


static func _spawns(st: GameState, p: Vector3, count: int) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in 12:
		var offset := Vector3.BACK.rotated(Vector3.UP, (i * 5 % 12) * TAU / 12)
		var to := p + offset * Defs.TROPHY_RADIUS
		var cell := WorldMap.cell_of(to.x, to.z)
		if st.node_blocks(cell) or st.map.cells[cell] != WorldMap.OPEN or not _clear(st, p, to):
			continue
		points.append(to)
		if points.size() == count:
			return points
	return PackedVector3Array()


## Если орудие разбили на самом рву или в развалинах, ищем свободный
## пятачок с той же стороны замка. Подобранную тележку к полю не возвращаем.
static func _site(st: GameState, p: Vector3, guards: int) -> Vector3:
	if guards > 0:
		var limit := Defs.RING + Defs.TROPHY_CLEARANCE
		if maxf(absf(p.x), absf(p.z)) < limit:
			if absf(p.x) > absf(p.z):
				p.x = signf(p.x) * limit
			else:
				p.z = -limit if p.z < 0.0 else limit
	for ring in 9:
		var steps := 1 if ring == 0 else 12
		for i in steps:
			var at := p + Vector3.BACK.rotated(Vector3.UP, TAU * i / steps) * (ring * Defs.CELL)
			if not _fits(st, at):
				continue
			if guards > 0 and (st.inside_walls(at) or _spawns(st, at, guards).is_empty()):
				continue
			at.y = st.ground(at.x, at.z)
			return at
	return Vector3.INF


static func _write(sim: Sim, task: Dictionary, done := false) -> void:
	task.rev = int(sim.st.trophy.get("rev", 0)) + 1
	sim._emit(["trophy", task, done])


## Первую пригодную батарею запоминаем и до выбора специализации.
static func drop(sim: Sim, at: Vector3) -> void:
	var st := sim.st
	if not st.trophy.is_empty() or st.cannon_unlocked:
		return
	var p := _site(st, at, Defs.TROPHY_GUARDS.size())
	if not p.is_finite():
		p = _site(st, Vector3(0, 0, Defs.RING + Defs.TROPHY_CLEARANCE), Defs.TROPHY_GUARDS.size())
	if not p.is_finite():
		p = sim._crystal_ground(at)
	_write(sim, {"pos": p, "carrier": 0, "guards": Defs.TROPHY_GUARDS.duplicate(), "foes": []})


static func entry(st: GameState, h: GameState.Hero) -> Dictionary:
	var task := st.trophy
	if st.workshop_path == "" and task.is_empty():
		return {}
	var row := {"title": "Трофейный станок", "tab": "trophy", "stage": "Общее дело",
		"lore": "Мастерам нужен станок вражеской пушки. Разбейте орудие Осаждающих и днём отбейте станок у охраны.",
		"effect": "После доставки во двор оба героя смогут ставить пушки.", "hint": "",
		"target": Vector3.INF, "actions": []}
	if st.cannon_unlocked:
		row.stage = "Завершено"
		row.lore = "Мастера разобрали трофейный станок и сняли мерки для наших орудий."
		row.effect = "Пушки доступны обоим героям."
		return row
	if task.is_empty():
		row.hint = "Ищите пушку в рядах Осаждающих."
		return row
	row.target = task.pos
	row.lore = "У разбитой пушки уцелел станок. Осаждающие ещё могут его забрать. Найдите на карте золотое колесо и днём отбейте трофей."
	if st.workshop_path == "":
		row.stage = "Станок найден"
		row.hint = "Выберите любой путь мастерской. Станок останется у обломков."
		return row
	if not task.foes.is_empty():
		row.stage = "Охрана · осталось %d" % task.foes.size()
		row.hint = "Одолейте охрану станка. Сражаться можно вдвоём."
		return row
	var title := "Отбить станок"
	var detail := "Выйдет охрана Осаждающих · %d" % task.guards.size()
	if task.guards.is_empty():
		row.stage = "Станок отбит"
		row.lore = "Ведите тележку через ворота во двор. При гибели или на закате она остановится. Днём путь может продолжить любой герой."
		title = "Повести тележку"
		detail = "Доставить станок во двор"
	if task.carrier != 0:
		if task.carrier != h.id:
			row.stage = "В пути"
			row.hint = "Тележку ведёт напарник. Прикройте его."
			return row
		row.target = Vector3(0, 0, Defs.WALL - Defs.TROPHY_CLEARANCE)
		row.stage = "Тележка за вами"
		title = "Оставить тележку"
		detail = "Другой герой сможет её подхватить"
	var reason := ""
	if st.is_night() or st.over != "":
		reason = "Дождитесь дня."
	elif st.powder.get("carrier", 0) == h.id:
		reason = "Сначала доставьте боезапас во двор."
	elif not h.alive or h.mount >= 0 or not _fits(st, h.pos):
		reason = "Нужен живой герой на земле."
	elif task.carrier == 0:
		if _distance(h.pos, task.pos) > Defs.TROPHY_REACH or not _clear(st, task.pos, h.pos):
			reason = "Подойдите к станку на отмеченном месте."
		elif not task.guards.is_empty() and _spawns(st, task.pos, task.guards.size()).is_empty():
			reason = "Подход к станку перекрыт."
	row.hint = reason if reason != "" else ("Проведите тележку за ворота во двор." if task.carrier != 0 else "Вы у станка.")
	row.actions.append({"title": title, "text": detail, "ok": reason == "", "cmd": ["trophy", task.rev, st.day]})
	return row


static func accept(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 3 or not cmd[1] is int or not cmd[2] is int:
		return
	var row := sim.st.trophy_entry(h)
	if row.is_empty() or row.actions.is_empty() or not row.actions[0].ok or row.actions[0].cmd != cmd:
		return
	var task := sim.st.trophy.duplicate(true)
	if task.carrier != 0:
		leave(sim, h.id)
		return
	if not task.guards.is_empty():
		var spawn := _spawns(sim.st, task.pos, task.guards.size())
		var base: int = sim._night_bases("humans")[0]
		var saved := sim.rng.state
		for i in spawn.size():
			var e := sim.spawn_enemy(task.guards[i], spawn[i], base)
			e.trophy_guard = true
			e.home = task.pos
			task.foes.append(e.id)
		sim.rng.state = saved
	else:
		task.carrier = h.id
		sim._trophy_trail = PackedVector3Array([task.pos, h.pos])
	_write(sim, task)


static func killed(sim: Sim, e: GameState.Enemy) -> void:
	var task := sim.st.trophy.duplicate(true)
	if e.id not in task.foes:
		return
	task.foes.erase(e.id)
	task.guards.erase(e.kind)
	_write(sim, task)


static func leave(sim: Sim, id: int) -> void:
	if sim.st.trophy.get("carrier", 0) != id or id == 0:
		return
	var task := sim.st.trophy.duplicate(true)
	task.carrier = 0
	sim._trophy_trail.clear()
	_write(sim, task)


## На рассвете придут только те, кого ещё не победили. Штурм и
## ночная сводка не зависят от числа врагов в дневном деле.
static func dusk(sim: Sim) -> void:
	if sim.st.trophy.is_empty() or sim.st.cannon_unlocked:
		return
	leave(sim, sim.st.trophy.carrier)
	if sim.st.trophy.foes.is_empty():
		return
	var task := sim.st.trophy.duplicate(true)
	for id: int in task.foes:
		var e: GameState.Enemy = sim.st.enemies.get(id)
		if e != null and e.alive and e.trophy_guard:
			sim._forget_enemy(e)
	task.foes = []
	_write(sim, task)


## Одинаковый путь колёс для станка и боезапаса.
static func follow(st: GameState, trail: PackedVector3Array, leader: Vector3, slack: float) -> PackedVector3Array:
	if _distance(trail[-1], leader) > 0.05:
		trail.append(leader)
	for i in range(trail.size() - 1, 0, -1):
		var step := _distance(trail[i], trail[i - 1])
		if step <= slack:
			slack -= step
			continue
		var at := trail[i].lerp(trail[i - 1], slack / step)
		if not _fits(st, at):
			return PackedVector3Array()
		at.y = st.ground(at.x, at.z)
		trail = trail.slice(i - 1)
		trail[0] = at
		break
	return trail


## Колёса повторяют последние шаги героя, чтобы оглобли не срезали угол
## через стену. Позиция в движении передаётся вместе с ведущим героем.
static func _tow(sim: Sim, h: GameState.Hero) -> void:
	var st := sim.st
	var trail := sim._trophy_trail
	var id: int = st.trophy.carrier
	if h == null or not h.alive or h.mount >= 0 or not _fits(st, h.pos) or trail.is_empty() \
			or _distance(trail[-1], h.pos) > Defs.WILD_STEP_LIMIT or not _clear(st, trail[-1], h.pos):
		leave(sim, id)
		return
	trail = follow(st, trail, h.pos, Defs.TROPHY_SHAFT)
	if trail.is_empty():
		leave(sim, id)
		return
	st.trophy.pos = trail[0]
	sim._trophy_trail = trail
	if st.inside_walls(st.trophy.pos) and st.inside_walls(h.pos):
		var task := st.trophy.duplicate(true)
		task.carrier = 0
		sim._trophy_trail.clear()
		_write(sim, task, true)


static func tick(sim: Sim) -> void:
	var st := sim.st
	var task := st.trophy
	if st.is_night():
		dusk(sim)
		return
	if task.carrier != 0:
		_tow(sim, st.heroes.get(task.carrier))
	elif task.foes.is_empty() and st.time >= sim._trophy_check:
		# Станок мог оказаться в воронке, в закрывшемся проломе или под новой вышкой.
		sim._trophy_check = st.time + 1.0
		var p := _site(st, task.pos, task.guards.size())
		if p.is_finite() and p != task.pos:
			var copy := task.duplicate(true)
			copy.pos = p
			_write(sim, copy)
