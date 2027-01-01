class_name LostBell
extends RefCounted

const NAMES := ["Ратмир", "Лука", "Макар", "Фома", "Елисей", "Савва", "Яков", "Глеб", "Мирон", "Прохор", "Егор", "Демьян"]
const BYNAMES := ["Сокол", "Тихий", "Медведь", "Рыжий", "Кузнец", "Седой", "Ворон", "Стриж", "Речной", "Северный", "Зоркий"]


static func veteran_name(u: GameState.Soldier) -> String:
	if not u.veteran() or u.kind in ["worker", "griffin"]:
		return ""
	return NAMES[u.id % NAMES.size()] + " " + BYNAMES[u.id % BYNAMES.size()]


static func point(st: GameState) -> Vector3:
	for s: GameState.Struct in st.structs:
		if s.kind != "infirmary" or not s.built or not s.alive():
			continue
		for dir: Vector3 in [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT]:
			var p := s.pos + dir * Defs.BELL_OFFSET
			if st.hero_fits(p.x, p.z):
				p.y = st.ground(p.x, p.z)
				return p
	return Vector3.INF


static func fallen(sim: Sim, u: GameState.Soldier) -> void:
	var who := veteran_name(u)
	if who == "" or u.spent:
		return
	var day := sim.st.day + int(sim.st.is_night())
	var tag := {"day": day, "who": who, "kind": u.kind, "pos": sim._crystal_ground(u.pos),
		"carrier": 0, "rest": false}
	sim._emit(["bell_tag", u.id, tag])
	if not sim.st.is_night():
		_guard(sim, tag)


static func _guard(sim: Sim, tag: Dictionary) -> void:
	if sim.st.inside_walls(tag.pos) or sim._bell_guards.size() >= Defs.BELL_GUARDS:
		return
	var saved := sim.rng.state
	var e := sim.spawn_enemy("skeleton", tag.pos + Vector3.BACK * Defs.BELL_GAP, sim._night_bases("necropolis")[0])
	sim.rng.state = saved
	e.home = tag.pos
	e.trophy_guard = true
	sim._bell_guards.append(e.id)


static func dawn(sim: Sim) -> void:
	var st := sim.st
	for id: int in st.bell_tags.keys():
		var tag: Dictionary = st.bell_tags[id]
		if tag.day < st.day:
			sim._emit(["bell_tag", id, {}, tag.who if tag.rest else ""])
		elif tag.day == st.day:
			_guard(sim, tag)


static func dusk(sim: Sim) -> void:
	for id: int in sim._bell_guards:
		var e: GameState.Enemy = sim.st.enemies.get(id)
		if e != null and e.alive:
			sim._forget_enemy(e)
	sim._bell_guards.clear()
	for id: int in sim._bell_steps.keys():
		leave(sim, id)


static func leave(sim: Sim, hero: int) -> void:
	if not sim._bell_steps.has(hero):
		return
	sim._bell_steps.erase(hero)
	for id: int in sim.st.bell_tags:
		var tag: Dictionary = sim.st.bell_tags[id]
		if tag.carrier == hero:
			sim._emit(["bell_tag", id, tag.merged({"carrier": 0}, true)])


static func valid_step(sim: Sim, h: GameState.Hero) -> bool:
	if not sim._bell_steps.has(h.id):
		return true
	var prev: Vector3 = sim._bell_steps[h.id]
	return h.alive and h.mount < 0 and h.pos.is_finite() and prev.distance_to(h.pos) <= Defs.WILD_STEP_LIMIT \
		and CannonTrophy._clear(sim.st, prev, h.pos)


static func tick(sim: Sim) -> void:
	for id: int in sim._bell_steps.keys():
		var h: GameState.Hero = sim.st.heroes.get(id)
		if h == null or not valid_step(sim, h):
			leave(sim, id)
		else:
			sim._bell_steps[id] = h.pos


static func action(st: GameState, h: GameState.Hero) -> Dictionary:
	if st.phase != "day" or st.over != "" or not h.alive or h.mount >= 0 or st.bell_tags.is_empty():
		return {}
	if not CannonTrophy._fits(st, h.pos) or absf(h.pos.y - st.ground(h.pos.x, h.pos.z)) > Defs.BELL_REACH:
		return {}
	var held := []
	var nearest := -1
	var gap := Defs.BELL_REACH
	for id: int in st.bell_tags:
		var tag: Dictionary = st.bell_tags[id]
		if tag.day != st.day or tag.rest:
			continue
		if tag.carrier == h.id:
			held.append(id)
		elif tag.carrier == 0 and h.pos.distance_to(tag.pos) <= gap and CannonTrophy._clear(st, h.pos, tag.pos):
			nearest = id
			gap = h.pos.distance_to(tag.pos)
	var at := st.bell_point() if not held.is_empty() else Vector3.INF
	if not held.is_empty() and at.is_finite() and h.pos.distance_to(at) <= Defs.BELL_REACH and CannonTrophy._clear(st, h.pos, at):
		return {"cmd": ["bell_ring", held[0], st.day], "text": "Упокоить · " + st.bell_tags[held[0]].who}
	if nearest >= 0 and held.size() < Defs.BELL_CAP:
		return {"cmd": ["bell_take", nearest, st.day], "text": "Взять жетон · " + st.bell_tags[nearest].who}
	if not held.is_empty():
		return {"text": "Жетоны %d/%d · " % [held.size(), Defs.BELL_CAP] + ("к дереву у лазарета до заката" if at.is_finite() else "постройте или восстановите лазарет")}
	return {}


static func accept(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 3 or not cmd[1] is int or not cmd[2] is int or not valid_step(sim, h):
		return
	if cmd[0] == "bell_ring" and not sim._bell_steps.has(h.id):
		return
	if sim.st.bell_action(h).get("cmd", []) != cmd:
		return
	var tag: Dictionary = sim.st.bell_tags[cmd[1]].duplicate()
	if cmd[0] == "bell_take":
		tag.carrier = h.id
		if not sim._bell_steps.has(h.id):
			sim._bell_steps[h.id] = h.pos
	else:
		tag.rest = true
		tag.carrier = 0
		var u: GameState.Soldier = sim.st.soldiers.get(cmd[1])
		if u != null:
			u.spent = true
		sim._fx("bell_rest", sim.st.bell_point(), tag.who)
	sim._emit(["bell_tag", cmd[1], tag])
	if tag.rest:
		for other: Dictionary in sim.st.bell_tags.values():
			if other.carrier == h.id:
				return
		sim._bell_steps.erase(h.id)


## Старые останки доступны только предводителю и только в ночь после вылазки.
static func raise_tag(sim: Sim, e: GameState.Enemy, radius: float) -> bool:
	var st := sim.st
	if not st.is_night():
		return false
	for id: int in st.bell_tags:
		var tag: Dictionary = st.bell_tags[id]
		if tag.rest or tag.day != st.day or sim._xz(tag.pos, e.pos) > radius:
			continue
		var u: GameState.Soldier = st.soldiers.get(id)
		if u != null:
			if u.alive or u.spent:
				continue
			u.spent = true
			sim._eat.append({"foe": false, "id": id})
		sim._emit(["bell_tag", id, {}])
		sim._born.append([cursed(tag.kind), tag.pos, true, false])
		sim._fx("combat_cast", e.pos, e.kind)
		return true
	return false


static func cursed(kind: String) -> String:
	return "cursed_archer" if kind in ["archer", "longbow", "musketeer", "mage"] else "cursed_swordsman"
