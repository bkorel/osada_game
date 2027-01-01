class_name FireOath
extends RefCounted
## У каждого облика своё перо и свой срок. Номер участника при переподключении меняется.


static func _deadline(day: int) -> int:
	# В смешанных волнах Паучиха тоже охотится. После победы повторяется конец плана.
	for night in range(day + 1, day + Defs.NIGHTS + 1):
		if Defs.wave_plan(night).get("sure", {}).get("broodmother", 0) > 0:
			return night
	return day + Defs.NIGHTS


static func _write(sim: Sim, look: String, task: Dictionary) -> void:
	task.rev = sim.st.fire_oaths.get(look, {}).get("rev", 0) + 1
	sim._emit(["oath", look, task])


static func drop(sim: Sim, egg: GameState.Enemy) -> void:
	for look: String in Defs.HERO_GEAR:
		if sim.st.fire_oaths.get(look, {}).get("stage") in ["active", "done"]:
			continue
		_write(sim, look, {"stage": "offered", "egg": egg.id, "pos": egg.pos,
			"count": 0, "deadline": _deadline(sim.st.day), "used": 0})


static func dawn(sim: Sim) -> void:
	for look: String in sim.st.fire_oaths:
		var task: Dictionary = sim.st.fire_oaths[look].duplicate()
		if task.stage in ["offered", "active"] and task.deadline <= sim.st.day:
			task.stage = "expired"
			_write(sim, look, task)


static func entry(st: GameState, h: GameState.Hero) -> Dictionary:
	var task: Dictionary = st.fire_oaths.get(h.look, {})
	if task.is_empty():
		return {}
	var row := {"title": "Клятва огня", "tab": "oath", "stage": "Перо Феникса",
		"lore": "Сожги паутину огнём клинка, болта или заклинания. Если бойца опутают снова, его можно спасти ещё раз.",
		"effect": "Первый огненный залп за ночь (приём 3) сжигает сети на союзниках. Даже без пленников заряд тратится.",
		"hint": "Освобождено %d из %d · до конца ночи %d" % [task.count, Defs.OATH_RESCUES, task.deadline],
		"target": Vector3.INF, "actions": []}
	match task.stage:
		"offered":
			row.target = task.pos
			var near := h.alive and h.mount < 0 and st.over == "" and h.pos.distance_to(task.pos) <= Defs.OATH_REACH \
				and st.shot_line(h.pos + Vector3.UP, task.pos + Vector3.UP, -1) > 1.0
			row.actions.append({"title": "Поднять перо" if near else "Подойди к перу",
				"text": "Личное испытание", "ok": near, "cmd": ["oath", task.egg]})
		"active":
			row.stage = "Личное испытание"
		"done":
			row.stage = "Артефакт · Перо Феникса"
			row.lore = "Ты сдержал клятву. Перо Феникса вплетено в тетивы твоих лучников."
			row.hint = "Залп уже использован этой ночью." if task.used == st.day else "Зачаруй оружие огнём и примени приём 3 рядом с лучниками."
		"expired":
			row.stage = "Испытание окончено"
			row.hint = "Срок истёк. Разбей новое яйцо Феникса, чтобы повторить попытку."
	return row


static func take(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 2 or not cmd[1] is int:
		return
	var row := entry(sim.st, h)
	if row.is_empty() or row.actions.is_empty() or not row.actions[0].ok or row.actions[0].cmd != cmd:
		return
	var task: Dictionary = sim.st.fire_oaths[h.look].duplicate()
	task.stage = "active"
	_write(sim, h.look, task)


static func rescue(sim: Sim, owner: int) -> void:
	var h: GameState.Hero = sim.st.heroes.get(owner)
	if h == null or not sim.st.is_night():
		return
	var task: Dictionary = sim.st.fire_oaths.get(h.look, {}).duplicate()
	if task.get("stage") != "active" or sim.st.day > task.deadline:
		return
	task.count += 1
	if task.count >= Defs.OATH_RESCUES:
		task.stage = "done"
	_write(sim, h.look, task)


static func _reachable(sim: Sim, u: GameState.Soldier, ally: GameState.Soldier) -> bool:
	if ally == null or not ally.alive or ally.hidden or ally.web_left <= 0.0:
		return false
	var d := sim._xz(u.pos, ally.pos)
	return d <= GameState.bow_reach(Defs.SOLDIERS[u.kind].range, u.pos.y, ally.pos.y) \
		and ally.web_left > Defs.ARCHER_FLIGHT + d * Defs.ARCHER_FLIGHT_M \
		and sim.st.sight_at(ally.pos.x, ally.pos.z, 1.0)


## Бронируем сеть на замахе до самого падения стрелы, в том числе для второго героя.
static func volley(sim: Sim, h: GameState.Hero, ids: PackedInt32Array) -> void:
	var task: Dictionary = sim.st.fire_oaths.get(h.look, {}).duplicate()
	if h.enchant != "fire" or ids.is_empty() or task.get("stage") != "done" or task.used == sim.st.day:
		return
	var reserved := {}
	for u: GameState.Soldier in sim.st.soldiers.values():
		if u.oath_target >= 0:
			reserved[u.oath_target] = true
	for shot: GameState.Shot in sim.st.shots.values():
		if shot.oath_target >= 0:
			reserved[shot.oath_target] = true
	for id: int in ids:
		var bow: GameState.Soldier = sim.st.soldiers[id]
		for ally: GameState.Soldier in sim.st.soldiers.values():
			if not reserved.has(ally.id) and _reachable(sim, bow, ally):
				bow.oath_target = ally.id
				reserved[ally.id] = true
				break
	task.used = sim.st.day
	_write(sim, h.look, task)


static func target(sim: Sim, u: GameState.Soldier) -> GameState.Soldier:
	var ally: GameState.Soldier = sim.st.soldiers.get(u.oath_target)
	if u.volley == "fire" and _reachable(sim, u, ally):
		return ally
	u.oath_target = -1
	return null
