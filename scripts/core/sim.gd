class_name Sim
extends RefCounted
## Правила игры. Работает только у того, кто ведёт партию (одиночная игра или сервер).
## Принимает команды игроков, двигает врагов и снаряды, меняет GameState и
## складывает в events всё, что должно увидеть представление или уйти по сети.

const INF := 1 << 28
const WALLISH := ["wall", "cwall", "gate", "cdoor"]

## Живая цель врага: герой или свой солдат. Один набор полей на все ветки удара.
class Aim:
	var hero: GameState.Hero
	var soldier: GameState.Soldier
	var pos := Vector3.ZERO
	var radius := Defs.HERO_RADIUS
	var mount := -1

var st: GameState
var map: WorldMap
var rng := RandomNumberGenerator.new()
var events: Array = []
var players := 1

var _field := PackedInt32Array()
var _field_climb := PackedInt32Array()
var _dirty := true
var _field_wait := 0.0
var _nodes_dirty := false
var _nodes_ready := 0.0          # раньше этого времени поле из-за залежей не пересобираем
var _queue: Array = []
var _next_id := 1
var _hash := {}
var _sent_hp := {}
var _say_wait := {}
var _wall_bump: GameState.Struct = null  # стена, в которую лазающий упёрся на этом ходу
var _mend_ready := {}  # шаман: момент, когда снова можно лечить
var _mend_dry := {}    # шаман: сколько секунд рядом не было раненых
var _wood_next := PackedInt32Array()  # клетка → шаг к ближайшему дереву для incendiary; -1 — пути нет
var _wood_wait := 0.0                  # поле общее на всех лучников, чаще 0.5 с его не пересобираем
var _drop := {}        # осадная башня: стыковка и очередь высадки
var _born: Array = []  # отряд башни, появляется после хода — словарь врагов в обходе не меняем
var _aim := Aim.new()   # одна цель на ход врага, без нового объекта каждый тик
var _aim_ok := false
var _yards: Array[GameState.Struct] = []
var _yards_ready := false


func _init(p_state: GameState, p_seed: int) -> void:
	st = p_state
	map = st.map
	rng.seed = p_seed * 31 + 5
	_rebuild_fields()
	_spawn_camps()


# ---------- события ----------

func _emit(ev: Array) -> void:
	st.apply(ev)
	events.append(ev)
	# Остаток нуля снимает преграду сразу (маска в apply). Поле путей — не чаще раза в секунду:
	# один выстрел катапульты валит несколько деревьев.
	if ev[0] == "node" and int(ev[2]) <= 0:
		_nodes_dirty = true


func _fx(kind: String, pos: Vector3, a: Variant = null, b: Variant = null) -> void:
	events.append(["fx", kind, pos, a, b])


func _say(hero_id: int, text: String) -> void:
	if st.time < float(_say_wait.get(hero_id, 0.0)):
		return
	_say_wait[hero_id] = st.time + 1.2
	events.append(["say", hero_id, text])


func _struct_changed(s: GameState.Struct) -> void:
	_sent_hp[s.id] = s.hp
	_emit(st.struct_event(s))


func _pay(hero_id: int, cost: Dictionary) -> bool:
	if not _spend(cost):
		_say(hero_id, "Не хватает: " + Defs.cost_text(cost))
		return false
	return true


func _spend(cost: Dictionary) -> bool:
	if not Defs.can_pay(st.stock, cost):
		return false
	var stock: Dictionary = st.stock.duplicate()
	for key in cost:
		stock[key] = int(stock[key]) - int(cost[key])
	_emit(["stock", stock])
	return true


# ---------- игроки ----------

func add_hero(id: int) -> GameState.Hero:
	var h := GameState.Hero.new()
	h.id = id
	var used := {}
	for other: GameState.Hero in st.heroes.values():
		used[other.slot] = true
	h.slot = 0 if not used.has(0) else 1
	h.pos = _spawn_point(h.slot)
	st.heroes[id] = h
	players = maxi(st.heroes.size(), 1)
	return h


func remove_hero(id: int) -> void:
	var h: GameState.Hero = st.heroes.get(id)
	if h == null:
		return
	if h.mount >= 0:
		st.structs[h.mount].user = -1
		_struct_changed(st.structs[h.mount])
	st.heroes.erase(id)
	players = maxi(st.heroes.size(), 1)


## Ключ запуска northgate: записанные в Defs прорубки уже сделаны.
func open_gate_cuts() -> void:
	for s in st.structs:
		var cut := st.gate_cut_for(s)
		if cut.is_empty():
			continue
		_apply_gate(s, cut)
		_dirty = true


## Сегмент стены становится воротами: дальше его ведёт обычный вид gate.
func _apply_gate(s: GameState.Struct, cut: Dictionary) -> void:
	var info: Dictionary = Defs.STRUCT["gate"]
	s.kind = "gate"
	s.max_hp = float(info["hp"])
	s.hp = s.max_hp
	s.tier = 1
	s.model = String(cut["model"])


func _become_gate(s: GameState.Struct, cut: Dictionary) -> void:
	_apply_gate(s, cut)
	_dirty = true
	_struct_changed(s)
	_fx("built", s.pos, s.id)


## Ключ запуска army: казарма уже стоит, склад полон, шестёрка в строю.
func fill_barracks() -> void:
	for s in st.structs:
		if s.kind != "barracks_sword":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		var info: Dictionary = Defs.STRUCT[s.kind]
		for _i in int(info["cap"]):
			var kind := st.recruit_kind(s)
			if kind == "":
				break
			_spawn_soldier(s, kind)
		_dirty = true
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 80)


func _spawn_point(slot: int) -> Vector3:
	var p := Defs.HERO_SPAWN + Vector3(-1.6 if slot == 0 else 1.6, 0, 0)
	p.y = st.ground(p.x, p.z)
	return p


func command(id: int, cmd: Array) -> void:
	var h: GameState.Hero = st.heroes.get(id)
	if h == null or st.over != "":
		return
	match cmd[0]:
		"move":
			h.aim = cmd[4]
			if h.alive and h.mount < 0:
				h.pos = cmd[1]
				h.yaw = cmd[2]
				h.moving = cmd[3]
		"atk":
			if h.alive and h.mount < 0 and h.attack_cd <= 0.0:
				h.attack_cd = Defs.SWORD_CD
				h.swing = 0.14
				h.swing_dir = _flat(cmd[1])
				h.yaw = atan2(-h.swing_dir.x, -h.swing_dir.z)
				h.act = "attack"
				h.act_seq += 1
		"shoot":
			if h.alive and h.mount < 0 and h.shoot_cd <= 0.0:
				h.shoot_cd = Defs.BOLT_CD
				var dir := _flat(cmd[1])
				h.yaw = atan2(-dir.x, -dir.z)
				h.act = "shoot"
				h.act_seq += 1
				var s := _shot("arrow", h.pos + Vector3(0, 1.3, 0) + dir * 0.6)
				s.dir = dir
				s.speed = Defs.BOLT_SPEED
				s.dur = Defs.BOLT_RANGE / Defs.BOLT_SPEED
				s.dmg = Defs.BOLT_DMG * _forge()
				s.owner = id
				_fx("shoot", s.pos)
		"dodge":
			if h.alive and h.mount < 0 and h.dodge_cd <= 0.0:
				h.dodge_cd = Defs.DODGE_CD
				h.dodge_left = Defs.DODGE_TIME
		"use":
			_use(h)
		"weapon":
			_build_weapon(h, cmd[1])
		"upgrade":
			_upgrade(h)
		"repair":
			h.repair_until = st.time + 0.25
		"fire":
			_fire(h, cmd[1])
		"horn":
			if st.phase == "day" and st.phase_left > 6.0:
				_emit(["phase", "day", st.day, 6.0])
				_fx("horn", h.pos)


func _flat(v: Vector3) -> Vector3:
	var d := Vector3(v.x, 0, v.z)
	return d.normalized() if d.length() > 0.001 else Vector3(0, 0, -1)


func _forge() -> float:
	return Defs.FORGE_DMG_MUL if st.has_building("forge") else 1.0


func _use(h: GameState.Hero) -> void:
	var opt: Dictionary = st.options_for(h).get("use", {})
	if opt.is_empty():
		return
	var s: GameState.Struct = opt["s"]
	match opt["what"]:
		"mount":
			s.user = h.id
			h.mount = s.id
			h.moving = false
			_struct_changed(s)
		"dismount":
			s.user = -1
			h.mount = -1
			var inward := Vector3(-signf(s.pos.x), 0, -signf(s.pos.z)) if s.kind == "tower" else Vector3(0, 0, -1)
			h.pos = s.pos + inward.normalized() * 5.2
			h.pos.y = st.ground(h.pos.x, h.pos.z)
			_struct_changed(s)
			events.append(["warp", h.id, h.pos])
		"build":
			if _pay(h.id, opt["cost"]):
				s.built = true
				s.blocks = true
				s.hp = s.max_hp
				_dirty = true
				_struct_changed(s)
				_eject()
				_fx("built", s.pos, s.id)
		"bridge":
			if _pay(h.id, opt["cost"]):
				s.hp = s.max_hp
				_dirty = true
				_struct_changed(s)
				_fx("built", s.pos, s.id)
		"heal":
			if _pay(h.id, opt["cost"]):
				s.hp = minf(s.hp + Defs.SOUL_HEAL, s.max_hp)
				_struct_changed(s)
				_fx("heal", s.pos + Vector3(0, 2.5, 0), s.id)
		"gate":
			var cut := st.gate_cut_for(s)
			if not cut.is_empty() and _pay(h.id, opt["cost"]):
				_become_gate(s, cut)


## Строение стало преградой (построили, подняли из руин): героев, оказавшихся внутри, ставим рядом снаружи.
func _eject() -> void:
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount >= 0 or st.hero_fits(h.pos.x, h.pos.z):
			continue
		var found := false
		for ring in range(1, 25):
			var r := ring * 0.4
			for k in 16:
				var a := TAU * k / 16.0
				var x := h.pos.x + cos(a) * r
				var z := h.pos.z + sin(a) * r
				if st.hero_fits(x, z):
					h.pos = Vector3(x, st.ground(x, z), z)
					found = true
					break
			if found:
				break
		if found:
			events.append(["warp", h.id, h.pos])


func _build_weapon(h: GameState.Hero, kind: String) -> void:
	var s: GameState.Struct = st.options_for(h).get("weapons")
	if s == null or not Defs.WEAPONS.has(kind):
		return
	if not st.has_building("workshop"):
		_say(h.id, "Сначала нужна мастерская")
		return
	if _pay(h.id, Defs.WEAPONS[kind]["cost"]):
		s.weapon = kind
		_struct_changed(s)
		_fx("built", s.pos + Vector3(0, s.top, 0), s.id)


func _upgrade(h: GameState.Hero) -> void:
	var s: GameState.Struct = st.options_for(h).get("upgrade")
	if s == null:
		return
	if not st.has_building("forge"):
		_say(h.id, "Для второго яруса нужна кузница")
		return
	if _pay(h.id, Defs.WALL2_COST):
		s.hp += Defs.WALL2_HP - s.max_hp
		s.max_hp = Defs.WALL2_HP
		s.tier = 2
		_dirty = true
		_struct_changed(s)
		_fx("built", s.pos, s.id)


func _repair(h: GameState.Hero, dt: float) -> void:
	var s: GameState.Struct = st.options_for(h).get("repair")
	if s == null:
		return
	var res: String = Defs.STRUCT[s.kind]["repair"]
	var amount := minf(Defs.REPAIR_RATE * dt, s.max_hp - s.hp)
	h.repair_acc += amount / Defs.REPAIR_PER_RES
	if h.repair_acc >= 1.0:
		if int(st.stock[res]) < 1:
			h.repair_acc = 1.0
			_say(h.id, "Для починки нужно: " + String(Defs.RES_NAME[res]).to_lower())
			return
		h.repair_acc -= 1.0
		var stock: Dictionary = st.stock.duplicate()
		stock[res] = int(stock[res]) - 1
		_emit(["stock", stock])
	var was_down := s.hp <= 0.0
	s.hp = minf(s.hp + amount, s.max_hp)
	h.working = true
	if was_down:
		_dirty = true
		_eject()
	# Починка гасит сразу: герой уже тратит дерево, отдельного ведра на огонь нет.
	var doused := s.burn > 0.0
	if doused:
		s.burn = 0.0
	if was_down or doused or s.hp >= s.max_hp or absf(s.hp - float(_sent_hp.get(s.id, -999.0))) > s.max_hp * 0.04:
		_struct_changed(s)
		_fx("repair", s.pos + Vector3(0, 1.5, 0), s.id)


func _fire(h: GameState.Hero, target: Vector3) -> void:
	if h.mount < 0 or not h.alive:
		return
	var s := st.structs[h.mount]
	if s.weapon == "" or s.cd > 0.0:
		return
	var w: Dictionary = Defs.WEAPONS[s.weapon]
	var origin := Vector3(s.pos.x, s.top + 1.5, s.pos.z)
	var flat := Vector3(target.x - origin.x, 0, target.z - origin.z)
	var dist := flat.length()
	if dist < 0.5:
		return
	var dir := flat / dist
	s.cd = float(w["cd"])
	if s.weapon == "ballista":
		var shot := _shot("bolt", origin + dir * 1.6)
		var aim := Vector3(target.x, st.ground(target.x, target.z) + 0.9, target.z)
		shot.dir = (aim - shot.pos).normalized()
		shot.speed = float(w["speed"])
		shot.dur = minf((aim - shot.pos).length() + 7.0, float(w["range"])) / shot.speed
		shot.dmg = float(w["dmg"])
		shot.pierce = int(w["pierce"])
		shot.owner = h.id
		shot.launch = s.id
	else:
		dist = clampf(dist, float(w["min"]), float(w["range"]))
		var land := origin + dir * dist
		land.y = st.ground(land.x, land.z)
		var shot := _shot("boulder", origin + Vector3(0, 0.8, 0))
		shot.from = shot.pos
		shot.to = land
		shot.dur = 1.0 + dist / 45.0
		shot.arc = 5.0 + dist * 0.13
		shot.dmg = float(w["dmg"])
		shot.radius = float(w["radius"])
		shot.owner = h.id
	events.append(["fire", s.id, dir])


# ---------- шаг ----------

func tick(dt: float) -> void:
	if st.over != "":
		return
	st.time += dt
	_tick_phase(dt)
	_tick_heroes(dt)
	_tick_spawns(dt)
	_field_wait -= dt
	_wood_wait -= dt
	var due := _dirty and _field_wait <= 0.0
	if _nodes_dirty and st.time >= _nodes_ready:
		due = true
	if due:
		_rebuild_fields()
	_hash.clear()
	for e: GameState.Enemy in st.enemies.values():
		if e.alive:
			var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
			if not _hash.has(cell):
				_hash[cell] = []
			_hash[cell].append(e)
	for e: GameState.Enemy in st.enemies.values():
		_tick_enemy(e, dt)
	for item in _born:
		var born: Array = item
		var at: Vector3 = born[1]
		spawn_enemy(String(born[0]), at)
	_born.clear()
	_tick_soldiers(dt)
	_tick_shots(dt)
	_tick_burn(dt)
	for s in st.structs:
		if s.cd > 0.0:
			s.cd = maxf(s.cd - dt, 0.0)


func _tick_phase(dt: float) -> void:
	if st.phase == "day":
		st.phase_left -= dt
		if st.phase_left <= 0.0:
			_start_night()
		return
	st.night_time += dt
	var alive := 0
	for e: GameState.Enemy in st.enemies.values():
		if e.alive and e.camp < 0:
			alive += 1
	st.wave_left = alive + _queue.size()
	if st.wave_left == 0 and st.night_time >= Defs.NIGHT_MIN:
		if st.day >= Defs.NIGHTS:
			_emit(["over", "victory"])
			return
		_emit(["phase", "day", st.day + 1, Defs.DAY_LEN])
		for h: GameState.Hero in st.heroes.values():
			if h.alive:
				h.hp = Defs.HERO_HP
		_fx("dawn", Vector3.ZERO)


func _start_night() -> void:
	st.night_time = 0.0
	var plan: Dictionary = Defs.NIGHT_PLAN[clampi(st.day - 1, 0, Defs.NIGHT_PLAN.size() - 1)]
	var budget := float(plan["budget"]) * (1.0 + 0.65 * (players - 1))
	var mix: Dictionary = plan["mix"]
	var pool: Array = range(Defs.SPAWNS.size())
	if st.day > 1:
		for i in range(pool.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp: int = pool[i]
			pool[i] = pool[j]
			pool[j] = tmp
	var dirs: Array = pool.slice(0, mini(int(plan["dirs"]), pool.size()))
	var total_w := 0.0
	for kind in mix:
		total_w += float(mix[kind])
	var units: Array = []
	var info: Dictionary = {}
	var key := ""
	# per_dir — по одному на направление, из бюджета раньше случайного набора.
	# Веса этого не обещают: факелоносец в ночь всех сил иначе часто не попадает в колонну.
	for kind in mix:
		info = Defs.ENEMIES[kind] as Dictionary
		if not bool(info.get("per_dir", false)):
			continue
		var need := float(info["cost"])
		key = String(kind)
		for _slot in dirs.size():
			if units.size() >= 110 or need > budget:
				break
			budget -= need
			units.append(key)
	var guard := 0
	while budget > 0.9 and units.size() < 110 and guard < 600:
		guard += 1
		var roll := rng.randf() * total_w
		var pick := ""
		for kind in mix:
			roll -= float(mix[kind])
			if roll <= 0.0:
				pick = kind
				break
		if pick == "":
			continue
		var cost := float(Defs.ENEMIES[pick]["cost"])
		if cost > budget:
			if cost > 3.5:
				continue
			break
		budget -= cost
		units.append(pick)
	units.sort_custom(func(a: String, b: String) -> bool: return float(Defs.ENEMIES[a]["speed"]) > float(Defs.ENEMIES[b]["speed"]))
	# Круг i % число направлений режет пачку одной скорости на остатки и может оставить
	# направление без света. Первым попавшимся per_dir раздаём направления явно.
	var slot_of: Array[int] = []
	for i in units.size():
		slot_of.append(i % dirs.size())
	var placed := 0
	for kind in mix:
		info = Defs.ENEMIES[kind] as Dictionary
		if not bool(info.get("per_dir", false)):
			continue
		key = String(kind)
		placed = 0
		for i in units.size():
			if String(units[i]) != key:
				continue
			if placed < dirs.size():
				slot_of[i] = placed
				placed += 1
	_queue.clear()
	var span := minf(50.0, units.size() * 0.9)
	for i in units.size():
		var from: Vector3 = Defs.SPAWNS[dirs[slot_of[i]]]
		_queue.append({"t": 3.0 + span * i / maxf(units.size(), 1.0), "kind": units[i], "pos": from + Vector3(rng.randf_range(-5, 5), 0, rng.randf_range(-5, 5))})
	_emit(["phase", "night", st.day, 0.0])
	_emit(["wave", plan["faction"], dirs, units.size()])
	_fx("dusk", Vector3.ZERO)


func _tick_spawns(_dt: float) -> void:
	if st.phase != "night":
		return
	while not _queue.is_empty() and float(_queue[0]["t"]) <= st.night_time:
		var item: Dictionary = _queue.pop_front()
		spawn_enemy(item["kind"], item["pos"])


func spawn_enemy(kind: String, pos: Vector3, camp: int = -1) -> GameState.Enemy:
	var d: Dictionary = Defs.ENEMIES[kind]
	var e := GameState.Enemy.new()
	e.id = _next_id
	_next_id += 1
	e.kind = kind
	if d["move"] != "fly":
		pos = _open_spot(pos)
	e.pos = Vector3(pos.x, st.ground(pos.x, pos.z), pos.z)
	e.home = e.pos
	e.camp = camp
	e.max_hp = float(d["hp"]) * (1.0 + 0.35 * (players - 1))
	e.hp = e.max_hp
	e.lift = float(d.get("alt", 0.0))
	e.yaw = atan2(e.pos.x, e.pos.z)
	e.cd = rng.randf_range(0.0, 0.6)
	st.enemies[e.id] = e
	return e


## Ближайшее к точке место, где враг может стоять и откуда есть путь к замку.
## Без этого враг, рождённый в скале у края карты или в воде, не мог сделать ни шага.
func _open_spot(pos: Vector3) -> Vector3:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(pos.x, pos.z)
	if _enemy_can_enter(cell, false) and _field[cell] < INF:
		return pos
	var cx := cell % g
	var cz := cell / g
	var best := -1
	var best_d := 1e9
	for dz in range(-6, 7):
		for dx in range(-6, 7):
			var nx := cx + dx
			var nz := cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var n := nz * g + nx
			if not _enemy_can_enter(n, false) or _field[n] >= INF:
				continue
			var c := WorldMap.cell_center(n)
			var dist := Vector2(c.x - pos.x, c.z - pos.z).length()
			if dist < best_d:
				best_d = dist
				best = n
	if best < 0:
		return pos
	var out := WorldMap.cell_center(best)
	return Vector3(clampf(pos.x, out.x - 0.8, out.x + 0.8), 0, clampf(pos.z, out.z - 0.8, out.z + 0.8))


func _spawn_camps() -> void:
	for i in Defs.CAMPS.size():
		var camp: Dictionary = Defs.CAMPS[i]
		var at: Vector3 = camp["at"]
		for k in int(camp["n"]):
			var a := TAU * k / float(camp["n"])
			spawn_enemy(camp["kind"], at + Vector3(cos(a), 0, sin(a)) * 4.5, i)


# ---------- герои ----------

func _tick_heroes(dt: float) -> void:
	for h: GameState.Hero in st.heroes.values():
		h.attack_cd = maxf(h.attack_cd - dt, 0.0)
		h.shoot_cd = maxf(h.shoot_cd - dt, 0.0)
		h.dodge_cd = maxf(h.dodge_cd - dt, 0.0)
		h.dodge_left = maxf(h.dodge_left - dt, 0.0)
		h.working = false
		if not h.alive:
			h.respawn -= dt
			if h.respawn <= 0.0:
				h.alive = true
				h.hp = Defs.HERO_HP
				h.pos = _spawn_point(h.slot)
				events.append(["warp", h.id, h.pos])
				_fx("respawn", h.pos)
			continue
		if h.mount >= 0:
			var tower := st.structs[h.mount]
			h.pos = Vector3(tower.pos.x, tower.top, tower.pos.z)
			h.moving = false
			continue
		if h.swing >= 0.0:
			h.swing -= dt
			if h.swing < 0.0:
				_sword_hit(h)
		var inside := st.inside_walls(h.pos)
		if inside and h.carried() > 0:
			var stock: Dictionary = st.stock.duplicate()
			for key in h.carry:
				stock[key] = int(stock[key]) + int(h.carry[key])
				h.carry[key] = 0
			_emit(["stock", stock])
			_fx("deposit", h.pos)
		if inside and h.hp < Defs.HERO_HP:
			h.hp = minf(h.hp + Defs.HERO_REGEN * (Defs.INFIRMARY_REGEN_MUL if st.has_building("infirmary") else 1.0) * dt, Defs.HERO_HP)
		if st.time < h.repair_until:
			_repair(h, dt)
		for bag: GameState.Bag in st.bags.values():
			if Vector2(bag.pos.x - h.pos.x, bag.pos.z - h.pos.z).length() < 1.8:
				var room := st.carry_cap() - h.carried()
				for key in bag.carry:
					var take := mini(int(bag.carry[key]), room)
					h.carry[key] = int(h.carry[key]) + take
					room -= take
				_emit(["bag", bag.id, null, null])
				_fx("deposit", h.pos)
				break


func _sword_hit(h: GameState.Hero) -> void:
	var dir := h.swing_dir
	var dmg := Defs.SWORD_DMG * _forge()
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.lift > 3.6:
			continue
		var to := Vector3(e.pos.x - h.pos.x, 0, e.pos.z - h.pos.z)
		var d := to.length()
		if d - float(Defs.ENEMIES[e.kind]["r"]) > Defs.SWORD_RANGE:
			continue
		if d > 0.7 and to.dot(dir) / d < Defs.SWORD_ARC:
			continue
		_damage_enemy(e, dmg, "sword")
	var best := st.node_in_reach(h, dir)
	if best != null:
		var info: Dictionary = Defs.NODES[best.kind]
		var room := st.carry_cap() - h.carried()
		if room <= 0:
			_say(h.id, "Мешок полон — отнеси добычу в замок")
			return
		var res: String = info["res"]
		var gain := mini(int(info["gain"]), room)
		h.carry[res] = int(h.carry[res]) + gain
		_emit(["node", best.id, best.left - 1])
		_fx("chop", best.pos, best.id, gain)


func _damage_hero(h: GameState.Hero, amount: float) -> void:
	if not h.alive or h.dodge_left > 0.0:
		return
	h.hp -= amount
	_fx("hero_hit", h.pos + Vector3(0, 1.2, 0), h.id)
	if h.hp > 0.0:
		return
	h.alive = false
	h.hp = 0.0
	h.respawn = Defs.HERO_RESPAWN * (Defs.INFIRMARY_RESPAWN_MUL if st.has_building("infirmary") else 1.0)
	h.moving = false
	h.act = "death"
	h.act_seq += 1
	if h.mount >= 0:
		var s := st.structs[h.mount]
		s.user = -1
		h.mount = -1
		_struct_changed(s)
	if h.carried() > 0:
		_emit(["bag", _next_id, h.pos, h.carry.duplicate()])
		_next_id += 1
		for key in h.carry:
			h.carry[key] = 0
	_fx("hero_down", h.pos, h.id)


func _damage_soldier(u: GameState.Soldier, amount: float) -> void:
	if not u.alive or amount <= 0.0:
		return
	u.hp -= amount
	_fx("soldier_hit", u.pos + Vector3(0, 1.1, 0), u.id)
	if u.hp > 0.0:
		return
	u.alive = false
	u.hp = 0.0
	u.moving = false
	u.target = -1
	u.cd = 0.6
	_fx("soldier_down", u.pos, u.id)


# ---------- враги ----------

func _damage_enemy(e: GameState.Enemy, amount: float, how: String) -> void:
	if not e.alive:
		return
	if how == "arrow":
		amount *= 1.0 - float(Defs.ENEMIES[e.kind].get("armor", 0.0))
	e.hp -= amount
	_fx("hit", e.pos + Vector3(0, 1.0 + e.lift, 0), e.id, how)
	if e.hp <= 0.0:
		e.alive = false
		e.hp = 0.0
		e.moving = false
		e.cd = 0.6
		_fx("die", e.pos, e.id, e.kind)


func _damage_struct(s: GameState.Struct, amount: float, at: Vector3) -> void:
	if not s.breakable() or not s.alive():
		return
	var before := s.hp / s.max_hp
	s.hp = maxf(s.hp - amount, 0.0)
	var after := s.hp / s.max_hp
	if s.hp <= 0.0:
		s.burn = 0.0
		_dirty = true
	elif before >= 0.4 and after < 0.4:
		_dirty = true
	_struct_changed(s)
	_fx("struct_hit", at, s.id, amount)
	if s.hp <= 0.0:
		_fx("collapse", s.pos, s.id)
		if s.kind == "sanctuary":
			_emit(["over", "defeat"])


func _tick_enemy(e: GameState.Enemy, dt: float) -> void:
	var d: Dictionary = Defs.ENEMIES[e.kind]
	if not e.alive:
		e.cd -= dt
		if e.cd <= 0.0:
			_mend_ready.erase(e.id)
			_mend_dry.erase(e.id)
			_drop.erase(e.id)
			st.enemies.erase(e.id)
		return
	_wall_bump = null
	_move_enemy(e, d, dt)
	if d["move"] == "climb":
		_climb_lift(e, dt)


## Ход врага: куда идти и бить. Про высоту не знает — её считает _tick_enemy после возврата.
func _move_enemy(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	e.cd = maxf(e.cd - dt, 0.0)
	e.repath -= dt
	# Башня не бьёт: сама стыкуется со стеной и выпускает отряд.
	if d["role"] == "deploy":
		_tower(e, d, dt)
		return
	if d["role"] == "healer":
		_shaman_tend(e, d, dt)
	if e.attack_t >= 0.0:
		e.attack_t += dt
		var alen := float(d.get("alen", 0.7))
		if not e.hit_done and e.attack_t >= alen * float(d["hit"]):
			e.hit_done = true
			_strike(e, d)
		if e.attack_t >= alen:
			e.attack_t = -1.0
			e.cd = float(d["cd"])
		# Стая кружит и в замахе: иначе круг замирает, а места на нём съезжаются.
		if float(d.get("swarm", 0.0)) <= 0.0 or d["move"] != "fly" or e.camp >= 0:
			e.moving = false
			return
	# Раньше выбора героя: иначе лучник бросит ворота и пойдёт стрелять в людей.
	if d["role"] == "incendiary":
		_incendiary(e, d, dt)
		return
	_pick_aim(e, d)
	if e.camp >= 0:
		_guard(e, d, dt)
		return
	var move: String = d["move"]
	if move == "fly":
		_fly(e, d, dt)
		return
	if _aim_ok:
		var aim_pos := _aim.pos
		var dist := _xz(e.pos, aim_pos)
		var reach := float(d["range"]) if d["role"] == "shooter" else float(d["reach"]) + _aim.radius
		if dist <= reach:
			_face(e, aim_pos, dt)
			_begin(e, _hid, -1, _sid)
			return
		if _aim.mount < 0:
			_steer(e, d, aim_pos, dt, 1.0)
			return
	if d["role"] == "siege":
		if e.repath <= 0.0:
			e.repath = 1.0
			e.target_struct = _siege_target(e, d)
		if e.target_struct >= 0 and st.structs[e.target_struct].alive():
			_face(e, st.structs[e.target_struct].pos, dt)
			_begin(e, -1, e.target_struct)
			return
	if d["role"] == "healer":
		_shaman_follow(e, d, dt)
		return
	_follow(e, d, dt)


var _hid := -1
var _sid := -1


func _clear_aim() -> void:
	_aim.hero = null
	_aim.soldier = null
	_aim.mount = -1
	_aim_ok = false
	_hid = -1
	_sid = -1


func _set_hero_aim(h: GameState.Hero) -> void:
	_aim.hero = h
	_aim.soldier = null
	_aim.pos = h.pos
	_aim.radius = Defs.HERO_RADIUS
	_aim.mount = h.mount
	_aim_ok = true
	_hid = h.id
	_sid = -1


func _set_soldier_aim(u: GameState.Soldier) -> void:
	_aim.hero = null
	_aim.soldier = u
	_aim.pos = u.pos
	_aim.radius = float(Defs.SOLDIERS[u.kind]["r"])
	_aim.mount = -1
	_aim_ok = true
	_hid = -1
	_sid = u.id


func _aim_alive() -> bool:
	if _aim.hero != null:
		return _aim.hero.alive
	return _aim.soldier != null and _aim.soldier.alive


func _damage_aim(amount: float) -> void:
	if _aim.hero != null:
		_damage_hero(_aim.hero, amount)
	elif _aim.soldier != null:
		_damage_soldier(_aim.soldier, amount)


## Ближайший герой или солдат в радиусе агро. Машины и сапёр не выбирают никого.
## При равной дистанции остаётся герой: без солдат выбор тот же, что был раньше.
func _pick_aim(e: GameState.Enemy, d: Dictionary) -> void:
	# Прямые поля, без вызова: это каждый враг каждый тик, в том числе когда солдат ещё нет.
	_aim.hero = null
	_aim.soldier = null
	_aim.mount = -1
	_aim_ok = false
	_hid = -1
	_sid = -1
	if d.get("machine", false) or d["role"] == "bomber":
		return
	var role: String = d["role"]
	var aggro := 7.5
	if e.camp >= 0:
		aggro = 14.0
	elif role == "hunter":
		aggro = 30.0 if d["move"] != "fly" else 60.0
	elif role == "shooter":
		aggro = float(d["range"])
	elif role == "siege":
		aggro = 4.5
	elif role == "healer":
		# Посох бьёт, только если цель уже вплотную: сам шаман за ней не идёт.
		aggro = float(d["reach"]) + Defs.HERO_RADIUS
	var best_d := aggro
	var ranged: bool = role == "shooter" or d["move"] == "fly"
	var climb: bool = d["move"] == "climb"
	for h: GameState.Hero in st.heroes.values():
		if not h.alive:
			continue
		var dist := _xz(e.pos, h.pos)
		if dist > best_d:
			continue
		if h.mount >= 0 and not ranged:
			continue
		if not ranged and e.camp < 0 and not _clear(e.pos, h.pos, climb):
			continue
		# Прямой выстрел — только если та же линия, что ведёт снаряд, не упирается в строение.
		if role == "shooter" and _shot_line(e.pos + Vector3(0, 1.4, 0), h.pos + Vector3(0, 1.0, 0), -1) <= 1.0:
			continue
		best_d = dist
		_aim.hero = h
		_aim.pos = h.pos
		_aim.radius = Defs.HERO_RADIUS
		_aim.mount = h.mount
		_aim_ok = true
		_hid = h.id
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive:
			continue
		var dist := _xz(e.pos, u.pos)
		# Строго ближе уже выбранного героя: равная дистанция героя не отбирает.
		if _aim.hero != null:
			if dist >= best_d:
				continue
		elif dist > best_d:
			continue
		if not ranged and e.camp < 0 and not _clear(e.pos, u.pos, climb):
			continue
		if role == "shooter" and _shot_line(e.pos + Vector3(0, 1.4, 0), u.pos + Vector3(0, 1.0, 0), -1) <= 1.0:
			continue
		best_d = dist
		_set_soldier_aim(u)


## Цель уже назначенного удара. Нет объекта — удар срывается, по строению не переносится.
func _load_target(e: GameState.Enemy) -> bool:
	_clear_aim()
	if e.target_hero >= 0:
		var h: GameState.Hero = st.heroes.get(e.target_hero)
		if h == null:
			return false
		_set_hero_aim(h)
		return true
	if e.target_soldier >= 0:
		var u: GameState.Soldier = st.soldiers.get(e.target_soldier)
		if u == null:
			return false
		_set_soldier_aim(u)
		return true
	return false


## Лечит готовым зарядом. Нет раненых — заряд не тратится и остаётся готов:
## как только раненый появится в радиусе, лечение пройдёт сразу.
func _shaman_tend(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var spec: Dictionary = d["heal"]
	var radius: float = spec["range"]
	var wounded: Array[GameState.Enemy] = []
	for o: GameState.Enemy in st.enemies.values():
		if _shaman_patient(e, o, radius):
			wounded.append(o)
	if wounded.is_empty():
		_mend_dry[e.id] = float(_mend_dry.get(e.id, 0.0)) + dt
		return
	_mend_dry[e.id] = 0.0
	# Взмах посохом уже идёт — лечение дождётся его конца, заряд не сгорает.
	if e.attack_t >= 0.0 or st.time < float(_mend_ready.get(e.id, 0.0)):
		return
	var amount: float = spec["hp"]
	var pts: Array = []
	for o: GameState.Enemy in wounded:
		o.hp = minf(o.hp + amount, o.max_hp)
		pts.append(o.pos + Vector3(0, 1.1, 0))
	e.act_seq += 1
	_mend_ready[e.id] = st.time + float(spec["every"])
	_fx("mend", e.pos + Vector3(0, 1.4, 0), pts)


func _shaman_patient(e: GameState.Enemy, o: GameState.Enemy, radius: float) -> bool:
	if o == e or not o.alive or o.camp >= 0:
		return false
	var od: Dictionary = Defs.ENEMIES[o.kind]
	if od.get("machine", false):
		return false
	if o.hp >= o.max_hp:
		return false
	return _xz(e.pos, o.pos) <= radius


## Боец штурма, за которым шаман может прятаться. Машины, лекари и стоянки — нет.
func _shaman_fighter(o: GameState.Enemy) -> bool:
	if not o.alive or o.camp >= 0:
		return false
	var od: Dictionary = Defs.ENEMIES[o.kind]
	if od.get("machine", false):
		return false
	return od["role"] != "healer"


func _shaman_front(e: GameState.Enemy) -> int:
	var best := INF
	var found := false
	for o: GameState.Enemy in st.enemies.values():
		if o == e or not _shaman_fighter(o):
			continue
		found = true
		var cost := _field[WorldMap.cell_of(o.pos.x, o.pos.z)]
		if cost < best:
			best = cost
	return best if found else INF


## Стоит, пока впереди в радиусе rear нет бойца или пока он не ближе gap к переднему.
## Нет бойцов вовсе или lone секунд некого лечить — идёт сам.
func _shaman_waits(e: GameState.Enemy, d: Dictionary) -> bool:
	if float(_mend_dry.get(e.id, 0.0)) >= float(d["lone"]):
		return false
	var rear: float = d["rear"]
	var gap: float = d["gap"]
	var my := _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	var any := false
	var ahead := false
	var front_pos := Vector3.ZERO
	var front_cost := INF
	for o: GameState.Enemy in st.enemies.values():
		if not _shaman_fighter(o):
			continue
		any = true
		var cost := _field[WorldMap.cell_of(o.pos.x, o.pos.z)]
		if cost < front_cost:
			front_cost = cost
			front_pos = o.pos
		if cost < my and _xz(e.pos, o.pos) <= rear:
			ahead = true
	if not any:
		return false
	if not ahead:
		return true
	return _xz(e.pos, front_pos) < gap


## Идёт за строем. Шаг, который впервые выводит на клетку ближе к замку, чем передний
## боец, отменяется. Если шаман уже ближе всех (строй впереди погиб) — идёт дальше,
## иначе так и останется стоять за спиной у того, кто сам к стене не идёт.
func _shaman_follow(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if _shaman_waits(e, d):
		e.moving = false
		return
	var front := _shaman_front(e)
	var back := e.pos
	var was := _field[WorldMap.cell_of(back.x, back.z)]
	_follow(e, d, dt)
	if front >= INF:
		return
	var now := _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	if was >= front and now < front:
		e.pos = back
		e.moving = false


func _begin(e: GameState.Enemy, hero_id: int, struct_id: int, soldier_id: int = -1) -> void:
	e.moving = false
	if e.cd > 0.0:
		return
	e.attack_t = 0.0
	e.hit_done = false
	e.act_seq += 1
	e.target_hero = hero_id
	e.target_soldier = soldier_id
	e.target_struct = struct_id


func _strike(e: GameState.Enemy, d: Dictionary) -> void:
	var role: String = d["role"]
	if role == "incendiary":
		_loose_fire(e, d)
		return
	if e.target_hero >= 0 or e.target_soldier >= 0:
		if not _load_target(e) or not _aim_alive():
			return
		var aim_pos := _aim.pos
		var aim_r := _aim.radius
		if role == "shooter":
			var s := _shot("arrow", e.pos + Vector3(0, 1.4, 0))
			var aim := aim_pos + Vector3(0, 1.0, 0)
			s.dir = (aim - s.pos).normalized()
			s.speed = 30.0
			s.dur = (aim - s.pos).length() / s.speed + 0.25
			s.dmg = float(d["dmg"])
			s.foe = true
			return
		if _xz(e.pos, aim_pos) <= float(d["reach"]) + aim_r + 1.2:
			_damage_aim(float(d["dmg"]))
		return
	if e.target_struct < 0:
		return
	var s := st.structs[e.target_struct]
	if role == "siege":
		var shot := _shot("boulder", e.pos + Vector3(0, 3.2 if e.kind == "troll" else 6.0, 0))
		shot.from = shot.pos
		shot.to = s.pos + Vector3(rng.randf_range(-1.4, 1.4), 1.5, rng.randf_range(-1.4, 1.4))
		var dist := _xz(shot.from, shot.to)
		shot.dur = 1.1 + dist / 32.0
		shot.arc = 4.0 + dist * 0.16
		shot.dmg = float(d["dmg"])
		shot.struct_dmg = float(d["struct"])
		shot.radius = float(d["splash"])
		shot.foe = true
		shot.target_struct = s.id
		return
	var hit_at := (e.pos + s.pos) * 0.5 + Vector3(0, 1.2, 0)
	if role == "bomber":
		_blast(s.pos, float(d["splash"]), float(d["dmg"]), float(d["struct"]), s.id)
		e.alive = false
		e.cd = 0.0
		_fx("boom", e.pos, 1.3)
		return
	var amount := float(d["struct"])
	if Defs.STRUCT[s.kind].get("repair", "") == "wood":
		amount *= float(d.get("wood_bonus", 1.0))
	_damage_struct(s, amount, hit_at)


## Взрыв вражеского снаряда или бочки: бьёт строения и героев.
func _blast(at: Vector3, radius: float, hero_dmg: float, struct_dmg: float, main_id: int) -> void:
	for s in st.structs:
		if not s.breakable() or not s.alive() or s.kind == "sanctuary" and s.id != main_id:
			continue
		if s.id == main_id:
			_damage_struct(s, struct_dmg, at)
		elif _xz(s.pos, at) <= radius + 1.0:
			_damage_struct(s, struct_dmg * 0.4, s.pos + Vector3(0, 1.5, 0))
	for h: GameState.Hero in st.heroes.values():
		if h.alive and h.mount < 0 and _xz(h.pos, at) <= radius:
			_damage_hero(h, hero_dmg)
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and _xz(u.pos, at) <= radius:
			_damage_soldier(u, hero_dmg)


func _guard(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var from_home := _xz(e.pos, e.home)
	if _aim_ok and from_home < 34.0 and _aim.mount < 0:
		var pos := _aim.pos
		var dist := _xz(e.pos, pos)
		if dist <= float(d["reach"]) + _aim.radius:
			_face(e, pos, dt)
			_begin(e, _hid, -1, _sid)
		else:
			_steer(e, d, pos, dt, 1.0)
		return
	if from_home > 1.5:
		_steer(e, d, e.home, dt, 0.7)
	else:
		e.moving = false


func _fly(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var alt := float(d.get("alt", 7.0))
	var target := st.sanctuary.pos
	var reach := float(d["reach"]) + 1.5
	var aim_pos := _aim.pos
	var aim_r := _aim.radius
	var aim_hero := _hid
	var aim_soldier := _sid
	var has_aim := _aim_ok
	if has_aim:
		target = aim_pos
		reach = float(d["reach"]) + aim_r
	var swarm := float(d.get("swarm", 0.0))
	var aim := target
	if swarm > 0.0:
		# Угол золотого сечения: у разных номеров места не совпадают.
		# Время партии крутит весь круг одинаково, поэтому строй не сжимается.
		var ang := float(e.id) * TAU * (3.0 - sqrt(5.0)) * 0.5 + st.time * 0.3
		aim = target + Vector3(cos(ang), 0.0, sin(ang)) * swarm
	var dist_target := _xz(e.pos, target)
	var dist := dist_target if swarm <= 0.0 else _xz(e.pos, aim)
	var want := alt
	if dist_target < 12.0:
		want = maxf(2.2, (target.y - st.ground(e.pos.x, e.pos.z)) + 2.0) if has_aim else 3.0
	e.lift = move_toward(e.lift, want, 6.0 * dt)
	var hold := reach if swarm <= 0.0 else 0.35
	if dist <= hold:
		_face(e, target, dt)
		if e.attack_t < 0.0:
			_begin(e, aim_hero if has_aim else -1, -1 if has_aim else st.sanctuary.id, aim_soldier if has_aim else -1)
		if swarm > 0.0 and dist > 0.02:
			var step := Vector3(aim.x - e.pos.x, 0, aim.z - e.pos.z) / dist
			e.pos += step * minf(float(d["speed"]) * dt, dist)
			e.pos.y = st.ground(e.pos.x, e.pos.z)
			e.moving = true
		return
	var dir := Vector3(aim.x - e.pos.x, 0, aim.z - e.pos.z) / dist
	e.pos += dir * float(d["speed"]) * dt
	e.pos.y = st.ground(e.pos.x, e.pos.z)
	e.yaw = lerp_angle(e.yaw, atan2(-dir.x, -dir.z), minf(6.0 * dt, 1.0))
	e.moving = true


## Дерево, которое имеет смысл жечь: живое, чинится деревом, не мост.
func _wood_target(s: GameState.Struct) -> bool:
	if s == null or not s.alive() or not s.breakable() or s.kind == "bridge":
		return false
	return String(Defs.STRUCT[s.kind].get("repair", "")) == "wood"


func _nearest_wood(from: Vector3, limit: float) -> GameState.Struct:
	var best: GameState.Struct = null
	var best_d := limit
	for s: GameState.Struct in st.structs:
		if not _wood_target(s):
			continue
		var dist := _xz(from, s.pos)
		if dist > best_d:
			continue
		best_d = dist
		best = s
	return best


## strict — граница не входит («ближе close»). Иначе граница входит, как у стрелка.
## Солдат занимает цель, только если он строго ближе уже выбранного героя.
func _aim_in(e: GameState.Enemy, limit: float, strict: bool) -> bool:
	_clear_aim()
	var best_d := limit
	for h: GameState.Hero in st.heroes.values():
		if not h.alive:
			continue
		var dist := _xz(e.pos, h.pos)
		if strict:
			if dist >= best_d:
				continue
		elif dist > best_d:
			continue
		best_d = dist
		_set_hero_aim(h)
	if st.soldiers.is_empty():
		return _aim_ok
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive:
			continue
		var dist := _xz(e.pos, u.pos)
		if _aim.hero != null:
			if dist >= best_d:
				continue
		elif strict:
			if dist >= best_d:
				continue
		elif dist > best_d:
			continue
		best_d = dist
		_set_soldier_aim(u)
	return _aim_ok


func _incendiary(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if _wood_wait <= 0.0:
		_rebuild_wood()
	var reach := float(d["range"])
	var wood := _nearest_wood(e.pos, reach)
	if wood != null:
		_face(e, wood.pos, dt)
		_begin(e, -1, wood.id)
		return
	if _aim_in(e, float(d["close"]), true):
		var pos := _aim.pos
		var hid := _hid
		var sid := _sid
		_face(e, pos, dt)
		_begin(e, hid, -1, sid)
		return
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var next := _wood_next[cell] if cell < _wood_next.size() else -1
	if next < 0:
		if _aim_in(e, reach, false):
			var pos := _aim.pos
			var hid := _hid
			var sid := _sid
			_face(e, pos, dt)
			_begin(e, hid, -1, sid)
			return
		_follow(e, d, dt)
		return
	if next == cell:
		# Клетка уже в радиусе, сам лучник — ещё на полшага снаружи.
		var any := _nearest_wood(e.pos, 1.0e9)
		if any != null:
			_steer(e, d, any.pos, dt, 1.0)
		else:
			_follow(e, d, dt)
		return
	_steer(e, d, WorldMap.cell_center(next), dt, 1.0)


## Стрела по дуге. Поджог — в момент падения, не выпуска: пока летит, строение не горит.
func _loose_fire(e: GameState.Enemy, d: Dictionary) -> void:
	var origin := e.pos + Vector3(0, 1.45, 0)
	var aim := origin
	var hero_dmg := 0.0
	var struct_dmg := 0.0
	var struct_id := -1
	if e.target_struct >= 0:
		var s := st.structs[e.target_struct]
		if not _wood_target(s):
			return
		aim = s.pos + Vector3(0, 1.8, 0)
		struct_dmg = float(d["struct"])
		struct_id = s.id
	elif e.target_hero >= 0 or e.target_soldier >= 0:
		if not _load_target(e) or not _aim_alive():
			return
		aim = _aim.pos + Vector3(0, 1.0, 0)
		hero_dmg = float(d["dmg"])
	else:
		return
	var shot := _shot("fire_arrow", origin)
	shot.from = origin
	shot.to = aim
	var flat := aim - origin
	shot.dir = flat.normalized() if flat.length() > 0.001 else Vector3(0, 0, -1)
	var dist := _xz(origin, aim)
	shot.dur = 0.45 + dist / 24.0
	shot.arc = 3.2 + dist * 0.12
	shot.dmg = hero_dmg
	shot.struct_dmg = struct_dmg
	shot.foe = true
	shot.target_struct = struct_id


## Общее поле: шаг к клетке, чей центр уже в range от живого дерева.
## Один обход на всех лучников. Свой обход на каждого не укладывается в проверку ночи.
func _rebuild_wood() -> void:
	_wood_wait = 0.5
	var g := Defs.GRID
	var n := g * g
	if _wood_next.size() != n:
		_wood_next.resize(n)
	_wood_next.fill(-1)
	var reach := float(Defs.ENEMIES["fire_archer"]["range"])
	var span := int(reach / Defs.CELL) + 2
	var queue: Array[int] = []
	for s: GameState.Struct in st.structs:
		if not _wood_target(s):
			continue
		var sc := WorldMap.cell_of(s.pos.x, s.pos.z)
		var sx := sc % g
		var sz := sc / g
		for dz in range(-span, span + 1):
			var nz: int = sz + dz
			if nz < 0 or nz >= g:
				continue
			for dx in range(-span, span + 1):
				var nx: int = sx + dx
				if nx < 0 or nx >= g:
					continue
				var c := nz * g + nx
				if _wood_next[c] >= 0 or not _enemy_can_enter(c, false):
					continue
				if _xz(WorldMap.cell_center(c), s.pos) > reach:
					continue
				_wood_next[c] = c
				queue.append(c)
	var head := 0
	while head < queue.size():
		var c: int = queue[head]
		head += 1
		var cx := c % g
		var cz := c / g
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				if dx == 0 and dz == 0:
					continue
				var nx: int = cx + dx
				var nz: int = cz + dz
				if nx < 0 or nz < 0 or nx >= g or nz >= g:
					continue
				var nb := nz * g + nx
				if _wood_next[nb] >= 0 or not _enemy_can_enter(nb, false):
					continue
				if dx != 0 and dz != 0:
					if not _enemy_can_enter(cz * g + nx, false) or not _enemy_can_enter(nz * g + cx, false):
						continue
				_wood_next[nb] = c
				queue.append(nb)


func _follow(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var climb: bool = d["move"] == "climb"
	var field := _field_climb if climb else _field
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var next := _best_neighbor(field, cell)
	if next < 0:
		_steer(e, d, st.sanctuary.pos, dt, 1.0)
		return
	var s := st.struct_at(next)
	var here := st.struct_at(cell)
	var on_wall := here != null and here.blocks and here.alive()
	if s != null and s.blocks and s.alive() and not (climb and WALLISH.has(s.kind)):
		var c := WorldMap.cell_center(next)
		var near := Vector3(clampf(e.pos.x, c.x - 1.0, c.x + 1.0), 0, clampf(e.pos.z, c.z - 1.0, c.z + 1.0))
		if _xz(e.pos, near) <= float(d["reach"]):
			_face(e, c, dt)
			_begin(e, -1, s.id)
			return
	_steer(e, d, WorldMap.cell_center(next), dt, 0.5 if (climb and on_wall) else 1.0)


## Стыковка и высадка. Пока башня жива, невысаженные не существуют: гибель обрывает очередь.
func _tower(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if not _drop.has(e.id):
		_drop[e.id] = {"docked": false, "sent": 0, "next": 0.0, "wall": -1, "breach": false, "at": e.pos, "still": 0.0, "mark": e.pos}
	var job: Dictionary = _drop[e.id]
	if bool(job["docked"]):
		_tower_land(e, d, job)
		return
	if e.repath <= 0.0:
		e.repath = 0.45
		var keep := false
		var wall_id := int(job["wall"])
		if wall_id >= 0 and st.structs[wall_id].alive():
			keep = _dist_to_cells(e.pos, st.structs[wall_id].cells) - float(d["r"]) < 3.0
		if not keep:
			_tower_plan(e, job)
			e.next_cell = -1
	if _tower_ready(e, d, job):
		_tower_dock(e, d, job)
		return
	_tower_drive(e, d, dt, job)
	var mark: Vector3 = job["mark"]
	if _xz(e.pos, mark) < 0.12:
		job["still"] = float(job["still"]) + dt
	else:
		job["still"] = 0.0
		job["mark"] = e.pos


func _tower_ready(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> bool:
	var wall_id := int(job["wall"])
	if wall_id >= 0:
		var wall := st.structs[wall_id]
		if not wall.alive():
			return false
		var gap := _dist_to_cells(e.pos, wall.cells) - float(d["r"])
		# Вплотную — сразу. Если у самой стены толпа и шаг погас, стыкуемся чуть дальше,
		# иначе башня простоит до проверки залипания и так и не высадит отряд.
		if gap <= 0.5:
			return true
		return gap <= 1.15 and float(job["still"]) >= 1.6
	if bool(job["breach"]):
		var at: Vector3 = job["at"]
		return _xz(e.pos, at) <= 1.5 and _ring_at(e.pos) > -1.2
	return false


func _tower_dock(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	var spec: Dictionary = d["drop"]
	job["docked"] = true
	job["sent"] = 0
	job["next"] = st.time + float(spec["wait"])
	e.moving = false
	e.act_seq += 1
	var wall_id := int(job["wall"])
	if wall_id >= 0:
		_face(e, st.structs[wall_id].pos, 1.0)
	else:
		_face(e, st.sanctuary.pos, 1.0)


func _tower_land(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	e.moving = false
	var spec: Dictionary = d["drop"]
	var crew: Array = spec["crew"]
	var sent := int(job["sent"])
	if sent >= crew.size():
		if st.time >= float(job["next"]):
			_damage_enemy(e, e.hp, "siege")
			_drop.erase(e.id)
		return
	if st.time < float(job["next"]):
		return
	_born.append([String(crew[sent]), _tower_spot(e, int(job["wall"]), sent)])
	sent += 1
	job["sent"] = sent
	e.act_seq += 1
	if sent >= crew.size():
		job["next"] = st.time + float(spec["leave"])
	else:
		job["next"] = st.time + float(spec["every"])


## Точка сразу за стеной, у места стыковки. По ней _open_spot ищет свободную клетку двора.
func _tower_spot(e: GameState.Enemy, wall_id: int, index: int) -> Vector3:
	var inward := Vector3.ZERO
	var origin := e.pos
	if wall_id >= 0:
		var wall := st.structs[wall_id]
		inward = -_outward(wall.pos)
		origin = wall.pos
	else:
		inward = -_outward(e.pos)
	var along := Vector3(-inward.z, 0.0, inward.x)
	var at := origin + inward * 3.4 + along * (float(index) - 2.0) * 1.35
	var spot := _open_spot(at)
	if st.inside_walls(spot):
		return spot
	return _open_spot(origin + inward * 5.2 + along * (float(index) - 2.0) * 1.35)


## Куда ехать: первая живая наружная стена по полю путей. Ворота и башни — не стыковка,
## берём соседний живой участок. Дыра в стене — остановка на линии, без заезда во двор.
func _tower_plan(e: GameState.Enemy, job: Dictionary) -> void:
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var seen := {}
	for _i in 80:
		if seen.has(cell):
			break
		seen[cell] = true
		var nxt := _best_neighbor(_field, cell)
		if nxt < 0:
			break
		var s := st.struct_at(nxt)
		if s != null and s.kind == "wall" and s.blocks and s.alive():
			job["wall"] = s.id
			job["breach"] = false
			return
		if s != null and s.blocks and s.alive() and (s.kind == "gate" or s.kind == "gatetower" or s.kind == "tower"):
			var near := _nearest_wall(s.pos, e.id)
			if near != null:
				job["wall"] = near.id
				job["breach"] = false
			else:
				job["wall"] = -1
				job["breach"] = true
				job["at"] = _line_point(s.pos)
			return
		if _ring_at(WorldMap.cell_center(cell)) >= -0.5 and _ring_at(WorldMap.cell_center(nxt)) < -0.5:
			job["wall"] = -1
			job["breach"] = true
			job["at"] = WorldMap.cell_center(cell)
			return
		cell = nxt
	var fallback := _nearest_wall(e.pos, e.id)
	if fallback != null:
		job["wall"] = fallback.id
		job["breach"] = false
	else:
		job["wall"] = -1
		job["breach"] = true
		job["at"] = _line_point(e.pos)


func _tower_drive(e: GameState.Enemy, d: Dictionary, dt: float, job: Dictionary) -> void:
	var goal := _tower_goal(job)
	var here := WorldMap.cell_of(e.pos.x, e.pos.z)
	var dest := goal
	if _xz(e.pos, goal) > 1.15:
		var goal_cell := _open_cell_near(goal)
		var refresh := e.next_cell < 0
		if not refresh:
			var step_at := WorldMap.cell_center(e.next_cell)
			refresh = _xz(e.pos, step_at) < 0.4
		if refresh:
			e.next_cell = _toward(here, goal_cell) if goal_cell >= 0 else -1
			if e.next_cell < 0:
				var along := _best_neighbor(_field, here)
				if along >= 0 and _enemy_can_enter(along, false):
					e.next_cell = along
		if e.next_cell >= 0 and e.next_cell != here:
			dest = WorldMap.cell_center(e.next_cell)
	_steer(e, d, dest, dt, 1.0)


func _tower_goal(job: Dictionary) -> Vector3:
	var wall_id := int(job["wall"])
	if wall_id >= 0 and st.structs[wall_id].alive():
		return _tower_stand(st.structs[wall_id], float(Defs.ENEMIES["siege_tower"]["r"]))
	var at: Vector3 = job["at"]
	return at


## Чуть снаружи грани стены: круг башни касается кладки, а не въезжает в неё.
func _tower_stand(wall: GameState.Struct, radius: float) -> Vector3:
	return wall.pos + _outward(wall.pos) * (1.0 + radius * 0.85)


func _nearest_wall(at: Vector3, salt: int) -> GameState.Struct:
	var side := _side_of(at)
	var best: GameState.Struct = null
	var best_d := 1e9
	for s: GameState.Struct in st.structs:
		if s.kind != "wall" or not s.alive():
			continue
		if _side_of(s.pos) != side:
			continue
		var dist := _xz(s.pos, at)
		if (s.id + salt) % 2 == 0:
			dist += 0.4
		if dist < best_d:
			best_d = dist
			best = s
	return best


func _open_cell_near(p: Vector3) -> int:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(p.x, p.z)
	if _enemy_can_enter(cell, false):
		return cell
	var cx := cell % g
	var cz := int(cell / g)
	var best := -1
	var best_d := 1e9
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var n := nz * g + nx
			if not _enemy_can_enter(n, false):
				continue
			var c := WorldMap.cell_center(n)
			var dist := Vector2(c.x - p.x, c.z - p.z).length()
			if dist < best_d:
				best_d = dist
				best = n
	return best


## Первый шаг к цели в обход преград. Поле путей ведёт в ворота, башне этого мало.
func _toward(start: int, goal: int) -> int:
	if start == goal:
		return goal
	var g := Defs.GRID
	var n := g * g
	if start < 0 or goal < 0 or start >= n or goal >= n:
		return -1
	var prev := PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	prev[start] = start
	var q: Array[int] = [start]
	var head := 0
	var found := false
	while head < q.size():
		var c: int = q[head]
		head += 1
		if c == goal:
			found = true
			break
		var cx := c % g
		var cz := int(c / g)
		for dz in [-1, 0, 1]:
			var nz: int = cz + dz
			if nz < 0 or nz >= g:
				continue
			for dx in [-1, 0, 1]:
				if dx == 0 and dz == 0:
					continue
				var nx: int = cx + dx
				if nx < 0 or nx >= g:
					continue
				var nc := nz * g + nx
				if prev[nc] != -1:
					continue
				if not _enemy_can_enter(nc, false):
					continue
				if dx != 0 and dz != 0:
					if not _enemy_can_enter(cz * g + nx, false) or not _enemy_can_enter(nz * g + cx, false):
						continue
				prev[nc] = c
				q.append(nc)
	if not found:
		return -1
	var step := goal
	var guard := 0
	while prev[step] != start and guard < n:
		step = prev[step]
		guard += 1
	return step


func _outward(p: Vector3) -> Vector3:
	if absf(p.x) > absf(p.z):
		return Vector3(signf(p.x), 0.0, 0.0)
	return Vector3(0.0, 0.0, signf(p.z) if p.z != 0.0 else 1.0)


func _side_of(p: Vector3) -> int:
	if absf(p.z) >= absf(p.x):
		return 0 if p.z >= 0.0 else 1
	return 2 if p.x >= 0.0 else 3


func _ring_at(p: Vector3) -> float:
	return maxf(absf(p.x), absf(p.z)) - Defs.WALL


func _line_point(p: Vector3) -> Vector3:
	var out := _outward(p)
	if absf(out.z) > 0.5:
		return Vector3(p.x, 0.0, out.z * (Defs.WALL + 1.0))
	return Vector3(out.x * (Defs.WALL + 1.0), 0.0, p.z)


func _dist_to_cells(p: Vector3, cells: PackedInt32Array) -> float:
	var best := 1e9
	var h := Defs.CELL * 0.5
	for c in cells:
		var ctr := WorldMap.cell_center(int(c))
		var dx := maxf(absf(p.x - ctr.x) - h, 0.0)
		var dz := maxf(absf(p.z - ctr.z) - h, 0.0)
		var dist := sqrt(dx * dx + dz * dz)
		if dist < best:
			best = dist
	return best


func _living_wall(cell: int) -> GameState.Struct:
	var s := st.struct_at(cell)
	if s != null and s.blocks and s.alive() and WALLISH.has(s.kind):
		return s
	return null


## После хода: упёрся в стену или стоит на ней — к её верху, иначе на землю.
func _climb_lift(e: GameState.Enemy, dt: float) -> void:
	var wall := _wall_bump
	if wall == null:
		wall = _living_wall(WorldMap.cell_of(e.pos.x, e.pos.z))
	if wall != null:
		var top := _wall_top(wall)
		if e.lift < top:
			e.lift = minf(e.lift + 6.5 * dt, top)
		elif e.lift > top:
			e.lift = maxf(e.lift - 9.0 * dt, top)
	elif e.lift > 0.0:
		e.lift = maxf(e.lift - 9.0 * dt, 0.0)


func _wall_top(s: GameState.Struct) -> float:
	match s.kind:
		"wall":
			return Defs.WALL2_TOP + 1.6 if s.tier == 2 else Defs.WALL_TOP
		"cwall":
			return 3.7
	return 5.0


func _best_neighbor(field: PackedInt32Array, cell: int) -> int:
	var g := Defs.GRID
	var cx := cell % g
	var cz := cell / g
	var best := -1
	var best_v := field[cell]
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dz == 0:
				continue
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var n := nz * g + nx
			var v := field[n]
			if v >= INF:
				continue
			if dx != 0 and dz != 0:
				if field[cz * g + nx] >= INF or field[nz * g + cx] >= INF or _solid(cz * g + nx) or _solid(nz * g + cx):
					continue
				v += 4
			if v < best_v:
				best_v = v
				best = n
	return best


## Стоит ли в клетке целая преграда. Разрушенная стена и пустое место под постройку преградой не считаются.
func _solid(cell: int) -> bool:
	var s := st.struct_at(cell)
	return s != null and s.blocks and s.alive() and s.kind != "sanctuary"


func _siege_target(e: GameState.Enemy, d: Dictionary) -> int:
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var reach := float(d["range"])
	for _i in int(reach / Defs.CELL) + 4:
		var next := _best_neighbor(_field, cell)
		if next < 0:
			return -1
		var s := st.struct_at(next)
		if s != null and s.blocks and s.alive() and s.breakable():
			return s.id if _xz(e.pos, s.pos) <= reach else -1
		cell = next
	return -1


func _enemy_can_enter(cell: int, climb: bool) -> bool:
	# Живая залежь закрывает клетку и ходячим, и лазающим. Летуны сюда не заходят.
	if st.node_blocks(cell):
		return false
	var kind := map.cells[cell]
	if kind == WorldMap.ROCK:
		return false
	if kind == WorldMap.WATER:
		var b := st.bridge_at[cell]
		return b > 0 and st.structs[b - 1].alive()
	var s := st.struct_at(cell)
	if s == null or not s.blocks or not s.alive():
		return true
	return climb and WALLISH.has(s.kind)


func _steer(e: GameState.Enemy, d: Dictionary, target: Vector3, dt: float, mul: float) -> void:
	var to := Vector3(target.x - e.pos.x, 0, target.z - e.pos.z)
	var dist := to.length()
	var climb: bool = d["move"] == "climb"
	if dist < 0.05:
		e.moving = false
		return
	var dir := to / dist
	var push := Vector3.ZERO
	var r := float(d["r"])
	var g := Defs.GRID
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var cx := cell % g
	var cz := cell / g
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var list: Array = _hash.get(nz * g + nx, [])
			for o: GameState.Enemy in list:
				if o == e:
					continue
				var away := Vector3(e.pos.x - o.pos.x, 0, e.pos.z - o.pos.z)
				var dd := away.length()
				var gap := r + float(Defs.ENEMIES[o.kind]["r"])
				if dd < gap and dd > 0.001:
					push += away / dd * ((gap - dd) / gap)
	var v := dir + push * 1.3
	# Чужая спина погасила шаг вперёд — уходим вбок. Иначе второй так и стоит
	# в шаге от стены, не дотягиваясь ударить и не сдвигаясь больше чем на метр.
	if push.length_squared() > 0.04 and v.dot(dir) < 0.2:
		var side := Vector3(-dir.z, 0.0, dir.x)
		if e.id % 2 == 1:
			side = -side
		v += side
	if v.length() > 1.0:
		v = v.normalized()
	var speed := float(d["speed"]) * mul
	if map.cells[cell] == WorldMap.FORD:
		speed *= 0.55
	var step := v * speed * dt
	var np := e.pos + step
	# Упор в преграду. Если враг уже стоит в запретной клетке (мост рухнул под ногами,
	# постройку возвели прямо на нём), упора нет — иначе он не выйдет оттуда никогда.
	if _enemy_can_enter(cell, climb) and not _enemy_can_enter(WorldMap.cell_of(np.x, np.z), climb):
		if _enemy_can_enter(WorldMap.cell_of(e.pos.x + step.x, e.pos.z), climb):
			np = e.pos + Vector3(step.x, 0, 0)
		elif _enemy_can_enter(WorldMap.cell_of(e.pos.x, e.pos.z + step.z), climb):
			np = e.pos + Vector3(0, 0, step.z)
		else:
			np = e.pos
	# В живую стену — только почти с её верха. Иначе запоминаем её: высоту доберёт ход после шага.
	if climb:
		var dest := WorldMap.cell_of(np.x, np.z)
		if dest != cell:
			var ahead := _living_wall(dest)
			if ahead != null and e.lift < _wall_top(ahead) - 0.4:
				_wall_bump = ahead
				_face(e, WorldMap.cell_center(dest), dt)
				e.moving = true
				e.pos.y = st.ground(e.pos.x, e.pos.z)
				return
	e.pos = Vector3(np.x, st.ground(np.x, np.z), np.z)
	e.yaw = lerp_angle(e.yaw, atan2(-v.x, -v.z), minf(10.0 * dt, 1.0))
	e.moving = true


func _face(e: GameState.Enemy, at: Vector3, dt: float) -> void:
	var to := Vector3(at.x - e.pos.x, 0, at.z - e.pos.z)
	if to.length() > 0.05:
		e.yaw = lerp_angle(e.yaw, atan2(-to.x, -to.z), minf(12.0 * dt, 1.0))


func _clear(a: Vector3, b: Vector3, climb: bool) -> bool:
	var dist := _xz(a, b)
	var steps := int(dist / 1.0) + 1
	for i in range(1, steps):
		var p := a.lerp(b, float(i) / steps)
		if not _enemy_can_enter(WorldMap.cell_of(p.x, p.z), climb):
			return false
	return true


func _xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Метры по земле до ближайшей клетки, не до центра строения.
## Иначе кусок стены в 4 м не задевается, когда валун лёг у его края.
func _dist_struct(p: Vector3, s: GameState.Struct) -> float:
	var best := 1.0e9
	var half := Defs.CELL * 0.5
	for c in s.cells:
		var ctr := WorldMap.cell_center(int(c))
		var dx := maxf(absf(p.x - ctr.x) - half, 0.0)
		var dz := maxf(absf(p.z - ctr.z) - half, 0.0)
		var d := sqrt(dx * dx + dz * dz)
		if d < best:
			best = d
	return best


# ---------- снаряды ----------

func _shot(kind: String, pos: Vector3) -> GameState.Shot:
	var s := GameState.Shot.new()
	s.id = _next_id
	_next_id += 1
	s.kind = kind
	s.pos = pos
	st.shots[s.id] = s
	return s


func _tick_shots(dt: float) -> void:
	for s: GameState.Shot in st.shots.values():
		s.t += dt
		if s.arc > 0.0:
			var u := clampf(s.t / s.dur, 0.0, 1.0)
			var prev := s.pos
			s.pos = s.from.lerp(s.to, u) + Vector3(0, s.arc * 4.0 * u * (1.0 - u), 0)
			if (s.pos - prev).length() > 0.001:
				s.dir = (s.pos - prev).normalized()
			if u >= 1.0:
				_land(s)
				st.shots.erase(s.id)
			continue
		var prev := s.pos
		s.pos += s.dir * s.speed * dt
		# Болт за тик пролетает около 2 м — смотрим весь отрезок, не одну конечную точку.
		var block_t := _shot_line(prev, s.pos, s.launch)
		var done := false
		if s.foe:
			for h: GameState.Hero in st.heroes.values():
				if not h.alive:
					continue
				var c: Vector3 = h.pos + Vector3(0, 1.0, 0)
				if _seg_t(prev, s.pos, c) >= block_t:
					continue
				if _seg_dist(prev, s.pos, c) < 0.85:
					_damage_hero(h, s.dmg)
					done = true
					break
			if not done and not st.soldiers.is_empty():
				for u: GameState.Soldier in st.soldiers.values():
					if not u.alive:
						continue
					var chest := u.pos + Vector3(0, 1.0, 0)
					if _seg_t(prev, s.pos, chest) >= block_t:
						continue
					if _seg_dist(prev, s.pos, chest) < 0.85:
						_damage_soldier(u, s.dmg)
						done = true
						break
		else:
			for e: GameState.Enemy in st.enemies.values():
				if not e.alive or s.hit.has(e.id):
					continue
				var r := float(Defs.ENEMIES[e.kind]["r"])
				var c: Vector3 = e.pos + Vector3(0, 1.0 + e.lift, 0)
				if absf(c.x - s.pos.x) > 6.0 or absf(c.z - s.pos.z) > 6.0:
					continue
				if _seg_t(prev, s.pos, c) >= block_t:
					continue
				if _seg_dist(prev, s.pos, c) < r + 0.75:
					s.hit[e.id] = true
					_damage_enemy(e, s.dmg, s.kind)
					s.pierce -= 1
					if s.pierce <= 0:
						done = true
						break
		if not done and block_t <= 1.0:
			s.pos = prev.lerp(s.pos, block_t)
			_fx("stick", s.pos, s.kind)
			done = true
		if not done and (s.t >= s.dur or s.pos.y < st.ground(s.pos.x, s.pos.z) - 0.1):
			_fx("stick", s.pos, s.kind)
			done = true
		if done:
			st.shots.erase(s.id)


## Горение тикает после попаданий этого же кадра: срок в Defs, скорость не складывается.
## Событие — когда огонь погас, строение пало, просело за 40% или ушло больше 4% прочности.
func _tick_burn(dt: float) -> void:
	var spec: Dictionary = Defs.ENEMIES["fire_archer"]["burn"]
	var dps: float = spec["dps"]
	for s: GameState.Struct in st.structs:
		if s.burn <= 0.0:
			continue
		if not s.alive() or not _wood_target(s):
			s.burn = 0.0
			_struct_changed(s)
			continue
		var step := minf(dt, s.burn)
		s.burn -= step
		var before := s.hp / s.max_hp
		s.hp = maxf(s.hp - dps * step, 0.0)
		var after := s.hp / s.max_hp
		if s.hp <= 0.0:
			s.burn = 0.0
			_dirty = true
			_struct_changed(s)
			_fx("collapse", s.pos, s.id)
			if s.kind == "sanctuary":
				_emit(["over", "defeat"])
			continue
		var crossed := before >= 0.4 and after < 0.4
		if crossed:
			_dirty = true
		var moved := absf(s.hp - float(_sent_hp.get(s.id, -999.0))) > s.max_hp * 0.04
		if s.burn <= 0.0 or moved or crossed:
			_struct_changed(s)


func _seg_dist(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	var t := 0.0 if len2 < 0.0001 else clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	var q := a + ab * t
	return Vector2(q.x - p.x, q.z - p.z).length() + maxf(absf(q.y - p.y) - 1.4, 0.0)


func _seg_t(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 0.0001:
		return 0.0
	return clampf((p - a).dot(ab) / len2, 0.0, 1.0)


## Доля отрезка, на которой прямая выстрела впервые проходит клетку стоящего строения
## ниже его верха. Больше единицы — линия свободна. launch — башня орудия: с её
## площадки болт уходит и о неё саму не гаснет. Навесные снаряды сюда не попадают.
func _shot_line(a: Vector3, b: Vector3, launch: int) -> float:
	var dx := b.x - a.x
	var dz := b.z - a.z
	var cx := int(floor((a.x + Defs.HALF) / Defs.CELL))
	var cz := int(floor((a.z + Defs.HALF) / Defs.CELL))
	var step_x := 0
	var step_z := 0
	var t_max_x := 2.0
	var t_max_z := 2.0
	var t_delta_x := 2.0
	var t_delta_z := 2.0
	if dx > 0.0001:
		step_x = 1
		t_max_x = maxf(((cx + 1) * Defs.CELL - Defs.HALF - a.x) / dx, 0.0)
		t_delta_x = Defs.CELL / dx
	elif dx < -0.0001:
		step_x = -1
		t_max_x = maxf((cx * Defs.CELL - Defs.HALF - a.x) / dx, 0.0)
		t_delta_x = -Defs.CELL / dx
	if dz > 0.0001:
		step_z = 1
		t_max_z = maxf(((cz + 1) * Defs.CELL - Defs.HALF - a.z) / dz, 0.0)
		t_delta_z = Defs.CELL / dz
	elif dz < -0.0001:
		step_z = -1
		t_max_z = maxf((cz * Defs.CELL - Defs.HALF - a.z) / dz, 0.0)
		t_delta_z = -Defs.CELL / dz
	var t0 := 0.0
	for _i in 48:
		if cx < 0 or cz < 0 or cx >= Defs.GRID or cz >= Defs.GRID:
			return 2.0
		var t1 := minf(1.0, minf(t_max_x, t_max_z))
		var hit := _cell_shot_hit(cz * Defs.GRID + cx, a, b, t0, maxf(t1, t0), launch)
		if hit >= 0.0:
			return hit
		if t1 >= 1.0:
			return 2.0
		if t_max_x < t_max_z:
			cx += step_x
			t_max_x += t_delta_x
		elif t_max_z < t_max_x:
			cz += step_z
			t_max_z += t_delta_z
		else:
			cx += step_x
			cz += step_z
			t_max_x += t_delta_x
			t_max_z += t_delta_z
		t0 = t1
	return 2.0


func _cell_shot_hit(cell: int, a: Vector3, b: Vector3, t0: float, t1: float, launch: int) -> float:
	var s := st.struct_at(cell)
	if s == null or s.id == launch or not s.blocks or not s.alive():
		return -1.0
	var top := _shot_top(s)
	if lerpf(a.y, b.y, t0) < top:
		return t0
	if lerpf(a.y, b.y, t1) >= top:
		return -1.0
	var dy := b.y - a.y
	if absf(dy) < 0.00001:
		return -1.0
	return (top - a.y) / dy


## Верх строения для прямого выстрела. Стена — уже посчитанный ярус, башня — площадка.
func _shot_top(s: GameState.Struct) -> float:
	if s.kind == "wall" or s.kind == "cwall":
		return _wall_top(s)
	if s.kind == "tower" or s.kind == "gatetower":
		return s.top
	var info: Dictionary = Defs.STRUCT[s.kind]
	return float(info.get("top", 0.0))


## Попадание зажигает заново на полный срок. Камень и мост сюда не доходят: выстрел по ним не выпускается.
func _land_fire(s: GameState.Shot) -> void:
	if s.target_struct >= 0:
		var b := st.structs[s.target_struct]
		if not _wood_target(b):
			return
		var spec: Dictionary = Defs.ENEMIES["fire_archer"]["burn"]
		b.burn = float(spec["time"])
		_damage_struct(b, s.struct_dmg, s.to)
		return
	for h: GameState.Hero in st.heroes.values():
		if h.alive and _xz(h.pos, s.to) <= 1.15:
			_damage_hero(h, s.dmg)
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and _xz(u.pos, s.to) <= 1.15:
			_damage_soldier(u, s.dmg)


## Свои люди в радиусе взрыва. Герой у орудия не получает урон, как и от вражеского валуна.
## Солдаты и работяги добавляются в этот же проход.
func _splash_own_people(at: Vector3, radius: float, dmg: float) -> bool:
	if radius <= 0.0:
		return false
	var hit := false
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount >= 0:
			continue
		var dist := _xz(h.pos, at)
		if dist > radius:
			continue
		var before := h.hp
		_damage_hero(h, dmg * (1.0 - 0.55 * dist / radius))
		if h.hp < before:
			hit = true
	if st.soldiers.is_empty():
		return hit
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive:
			continue
		var gap := _xz(u.pos, at)
		if gap > radius:
			continue
		var was := u.hp
		_damage_soldier(u, dmg * (1.0 - 0.55 * gap / radius))
		if u.hp < was:
			hit = true
	return hit


func _land(s: GameState.Shot) -> void:
	if s.kind == "fire_arrow":
		_land_fire(s)
		return
	var at := s.to
	var on_struct := st.struct_at(WorldMap.cell_of(at.x, at.z)) != null
	if s.foe:
		_blast(at, s.radius, s.dmg, s.struct_dmg, s.target_struct)
		_fx("boom", at, 0.8)
		if not on_struct and not st.inside_walls(at):
			_emit(["crater", at.x, at.z, 1.7, 0.45])
		return
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.lift > 4.0:
			continue
		var dist := _xz(e.pos, at)
		var r := s.radius + float(Defs.ENEMIES[e.kind]["r"])
		if dist <= r:
			_damage_enemy(e, s.dmg * (1.0 - 0.55 * dist / r), "boulder")
	var own := false
	var hp_before := 0.0
	for piece: GameState.Struct in st.structs:
		# Мост — прежним правилом ниже: полный урон и больший радиус.
		if piece.kind == "bridge":
			continue
		# Камень души свой валун не бьёт: это решение пользователя. Иначе расчёт катапульты,
		# который стреляет всегда, разбил бы его сам, и партия была бы проиграна от своего орудия.
		if piece.kind == "sanctuary":
			continue
		if not piece.breakable() or not piece.alive() or s.radius <= 0.0:
			continue
		var gap := _dist_struct(at, piece)
		if gap > s.radius:
			continue
		hp_before = piece.hp
		_damage_struct(piece, s.dmg * (1.0 - 0.55 * gap / s.radius), piece.pos + Vector3(0, 1.2, 0))
		if piece.hp < hp_before:
			own = true
	for b: GameState.Struct in st.structs:
		if b.kind == "bridge" and b.alive() and _xz(b.pos, at) <= s.radius + 2.5:
			hp_before = b.hp
			_damage_struct(b, s.dmg, b.pos + Vector3(0, 0.8, 0))
			if b.hp < hp_before:
				own = true
	if _splash_own_people(at, s.radius, s.dmg):
		own = true
	for n in st.nodes:
		if n.kind == "tree" and n.left > 0 and _xz(n.pos, at) <= s.radius * 0.8:
			_emit(["node", n.id, 0])
			_fx("chop", n.pos, n.id, 0)
	if own and s.owner >= 0:
		_say(s.owner, "Валун задел своих")
	_fx("boom", at, 1.6)
	if not on_struct and not st.inside_walls(at) and map.cells[WorldMap.cell_of(at.x, at.z)] == WorldMap.OPEN:
		_emit(["crater", at.x, at.z, 2.7, 0.85])


# ---------- свои солдаты ----------

## Казарма готовит сама. Склад пуст, предел или руины — таймер не растёт.
func _tick_soldiers(dt: float) -> void:
	_tick_barracks(dt)
	if st.soldiers.is_empty():
		return
	var gone: Array[int] = []
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive:
			u.cd -= dt
			if u.cd <= 0.0:
				gone.append(u.id)
			continue
		_move_soldier(u, dt)
	for id in gone:
		st.soldiers.erase(id)


## Список казарм собирается один раз: ночной тик без них не перебирает все стены.
func _tick_barracks(dt: float) -> void:
	if not _yards_ready:
		_yards_ready = true
		for s: GameState.Struct in st.structs:
			if Defs.STRUCT[s.kind].has("train"):
				_yards.append(s)
	for s: GameState.Struct in _yards:
		var info: Dictionary = Defs.STRUCT[s.kind]
		if not s.built or not s.alive():
			continue
		var kind := st.recruit_kind(s)
		if kind == "":
			continue
		var cost: Dictionary = Defs.SOLDIERS[kind]["cost"]
		if not Defs.can_pay(st.stock, cost):
			continue
		s.train += dt
		if s.train < float(info["every"]):
			continue
		if not _spend(cost):
			continue
		s.train = 0.0
		_spawn_soldier(s, kind)


func _spawn_soldier(s: GameState.Struct, kind: String) -> GameState.Soldier:
	var spec: Dictionary = Defs.SOLDIERS[kind]
	var u := GameState.Soldier.new()
	u.id = _next_id
	_next_id += 1
	u.kind = kind
	u.squad = 0
	u.home = s.id
	u.slot_i = _free_slot(s, kind)
	u.slot = _stand_at(s, u.slot_i)
	u.pos = u.slot
	u.max_hp = float(spec["hp"])
	u.hp = u.max_hp
	var forward := GameState.struct_forward(s)
	u.yaw = atan2(-forward.x, -forward.z)
	st.soldiers[u.id] = u
	return u


func _free_slot(s: GameState.Struct, kind: String) -> int:
	var used := {}
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and u.home == s.id:
			used[u.slot_i] = true
	var roster: Array = Defs.STRUCT[s.kind]["train"]
	if kind == String(roster[0]):
		return 0
	var cap := int(Defs.STRUCT[s.kind]["cap"])
	for i in range(1, cap):
		if not used.has(i):
			return i
	return 1


func _stand_at(s: GameState.Struct, index: int) -> Vector3:
	var p := st.formation_slot(s, index)
	if st.hero_fits(p.x, p.z):
		return p
	for ring in range(1, 8):
		var r := ring * 0.45
		for k in 8:
			var a := TAU * float(k) / 8.0
			var x := p.x + cos(a) * r
			var z := p.z + sin(a) * r
			if st.hero_fits(x, z):
				return Vector3(x, st.ground(x, z), z)
	return p


## Шаг 1: стоят у своей казармы и бьют того, кто подошёл к площадке.
## Вылазка за командиром подменит выбор цели, дом и отряд уже на солдате.
func _move_soldier(u: GameState.Soldier, dt: float) -> void:
	var spec: Dictionary = Defs.SOLDIERS[u.kind]
	u.cd = maxf(u.cd - dt, 0.0)
	if u.attack_t >= 0.0:
		u.attack_t += dt
		u.moving = false
		var alen := float(spec["alen"])
		if not u.hit_done and u.attack_t >= alen * float(spec["hit"]):
			u.hit_done = true
			_soldier_hit(u, spec)
		if u.attack_t >= alen:
			u.attack_t = -1.0
			u.cd = float(spec["cd"])
		return
	var home := st.structs[u.home]
	var muster := st.muster_point(home)
	var foe := _soldier_foe(u, muster)
	if foe != null:
		var dist := _xz(u.pos, foe.pos)
		var reach := float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
		_face_soldier(u, foe.pos, dt)
		if dist <= reach:
			u.moving = false
			_begin_soldier(u)
			return
		_step_soldier(u, foe.pos, float(spec["speed"]), dt, muster, true)
		return
	if _xz(u.pos, u.slot) > 0.35:
		_step_soldier(u, u.slot, float(spec["speed"]), dt, muster, false)
	else:
		u.moving = false
		u.yaw = lerp_angle(u.yaw, home.yaw, minf(8.0 * dt, 1.0))


func _begin_soldier(u: GameState.Soldier) -> void:
	if u.cd > 0.0 or u.attack_t >= 0.0:
		return
	u.attack_t = 0.0
	u.hit_done = false
	u.act_seq += 1


func _soldier_hit(u: GameState.Soldier, spec: Dictionary) -> void:
	var foe: GameState.Enemy = st.enemies.get(u.target)
	if foe == null or not foe.alive:
		return
	var reach := float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"]) + 0.45
	if _xz(u.pos, foe.pos) <= reach:
		_damage_enemy(foe, float(spec["dmg"]), "sword")


## Враг ближе 12 м к площадке — цель. Уже взятого держат до 16 м. Стоянки сами не ищем.
func _soldier_foe(u: GameState.Soldier, muster: Vector3) -> GameState.Enemy:
	var current: GameState.Enemy = st.enemies.get(u.target) if u.target >= 0 else null
	if current != null and current.alive and current.camp < 0 and _xz(current.pos, muster) <= Defs.YARD_LEASH:
		return current
	u.target = -1
	var best: GameState.Enemy = null
	var best_d := 1.0e9
	var g := Defs.GRID
	var reach := int(ceil(Defs.YARD_AGGRO / Defs.CELL)) + 1
	var cell := WorldMap.cell_of(muster.x, muster.z)
	var cx := cell % g
	var cz := cell / g
	for dz in range(-reach, reach + 1):
		var nz: int = cz + dz
		if nz < 0 or nz >= g:
			continue
		for dx in range(-reach, reach + 1):
			var nx: int = cx + dx
			if nx < 0 or nx >= g:
				continue
			var list: Array = _hash.get(nz * g + nx, [])
			for e: GameState.Enemy in list:
				if not e.alive or e.camp >= 0:
					continue
				if _xz(e.pos, muster) >= Defs.YARD_AGGRO:
					continue
				var dist := _xz(e.pos, u.pos)
				if dist >= best_d:
					continue
				best_d = dist
				best = e
	if best != null:
		u.target = best.id
	return best


func _step_soldier(u: GameState.Soldier, target: Vector3, speed: float, dt: float, muster: Vector3, leash: bool) -> void:
	var to := Vector3(target.x - u.pos.x, 0.0, target.z - u.pos.z)
	var dist := to.length()
	if dist < 0.04:
		u.moving = false
		return
	var dir := to / dist
	var step := dir * minf(speed * dt, dist)
	var np := _foot_step(u.pos, step)
	if leash and _xz(np, muster) > Defs.YARD_LEASH and _xz(np, muster) >= _xz(u.pos, muster) - 0.001:
		u.moving = false
		return
	if Vector2(np.x - u.pos.x, np.z - u.pos.z).length_squared() < 0.0000004:
		u.moving = false
		return
	u.pos = Vector3(np.x, st.ground(np.x, np.z), np.z)
	u.yaw = lerp_angle(u.yaw, atan2(-dir.x, -dir.z), minf(10.0 * dt, 1.0))
	u.moving = true


## Ворота и врата цитадели пропускают, как героя: тот же след.
func _foot_step(pos: Vector3, step: Vector3) -> Vector3:
	var ahead := Vector3(pos.x + step.x, pos.y, pos.z + step.z)
	if st.hero_fits(ahead.x, ahead.z):
		return ahead
	if st.hero_fits(pos.x + step.x, pos.z):
		return Vector3(pos.x + step.x, pos.y, pos.z)
	if st.hero_fits(pos.x, pos.z + step.z):
		return Vector3(pos.x, pos.y, pos.z + step.z)
	return pos


func _face_soldier(u: GameState.Soldier, at: Vector3, dt: float) -> void:
	var to := Vector3(at.x - u.pos.x, 0.0, at.z - u.pos.z)
	if to.length() > 0.05:
		u.yaw = lerp_angle(u.yaw, atan2(-to.x, -to.z), minf(12.0 * dt, 1.0))


# ---------- поля путей ----------

func _penalty(s: GameState.Struct) -> int:
	var p := 120
	match s.kind:
		"wall":
			p = 450 if s.tier == 2 else 220
		"cwall":
			p = 260
		"gate", "cdoor":
			p = 150
		"watchtower":
			p = 60
	if s.hp < s.max_hp * 0.4:
		p = p / 2
	return p


func _rebuild_fields() -> void:
	_dirty = false
	_nodes_dirty = false
	_field_wait = 0.35
	_nodes_ready = st.time + 1.0
	_field = _dial(false)
	_field_climb = _dial(true)


## Кратчайшая «цена пути» от каждой клетки до камня души. Ломаемые преграды проходимы,
## но дороги: враг сам выбирает, идти в обход к пролому или ломать стену перед собой.
func _dial(climb: bool) -> PackedInt32Array:
	var g := Defs.GRID
	var n := g * g
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(INF)
	var pen := PackedInt32Array()
	pen.resize(n)
	for c in n:
		var p := 0
		var t := map.cells[c]
		if t == WorldMap.ROCK:
			p = -1
		elif t == WorldMap.WATER:
			var b := st.bridge_at[c]
			p = 0 if (b > 0 and st.structs[b - 1].alive()) else -1
		elif t == WorldMap.FORD:
			p = 12
		var sb := st.block[c]
		if sb > 0:
			var s := st.structs[sb - 1]
			if s.blocks and s.alive():
				if s.kind == "sanctuary":
					p = 0
				elif not s.breakable():
					p = -1
				elif climb and WALLISH.has(s.kind):
					p = 40
				else:
					p = _penalty(s)
		if st.node_blocks(c):
			p = -1
		pen[c] = p
	var buckets: Array = [[]]
	for c in st.sanctuary.cells:
		dist[c] = 0
		buckets[0].append(c)
	var idx := 0
	while idx < buckets.size():
		var bucket: Array = buckets[idx]
		var i := 0
		while i < bucket.size():
			var c: int = bucket[i]
			i += 1
			if dist[c] != idx:
				continue
			var cx := c % g
			var cz := c / g
			var base := idx + pen[c]
			for dz in [-1, 0, 1]:
				var nz: int = cz + dz
				if nz < 0 or nz >= g:
					continue
				for dx in [-1, 0, 1]:
					if dx == 0 and dz == 0:
						continue
					var nx: int = cx + dx
					if nx < 0 or nx >= g:
						continue
					var nc := nz * g + nx
					if pen[nc] < 0:
						continue
					var step := 10
					if dx != 0 and dz != 0:
						if pen[cz * g + nx] != 0 or pen[nz * g + cx] != 0:
							continue
						step = 14
					var nd := base + step
					if nd < dist[nc]:
						dist[nc] = nd
						while buckets.size() <= nd:
							buckets.append([])
						buckets[nd].append(nc)
		buckets[idx] = []
		idx += 1
	return dist
