class_name CrittersView
extends Node3D
## Живая мелочь: птицы над лесом и у замка, зайцы у кустов, белки на деревьях.
## Чистая отрисовка: правилам и сети зверьё не нужно. Ночью прячется.
## Случайность своя, от зерна карты: одна и та же карта — одни и те же места.

const FLOCKS := 4          # стаек в дальнем лесу
const CASTLE_FLOCKS := 3   # стаек ближе к замку (гуще птиц)
const BIRDS_MIN := 3
const BIRDS_MAX := 5
const HARES := 8
const SQUIRRELS := 10
const FLY_H := 20.0        # высота круга над землёй, м: выше крон, иначе стая тонет в хвое
const YARD_R := 45.0       # ближе этого к замку зайцы не селятся, м
const CASTLE_BIRD_R := 70.0
const FLAP_HZ := 2.6       # взмахов в секунду
const HOP_SPEED := 2.4     # скорость зайца в прыжке, м/с
const HOP_REACH := 3.5     # дальность одного перескока, м
const HOME_REACH := 6.0    # как далеко заяц уходит от своего куста, м
const SQUIRREL_SIT_H := 3.2
const SQUIRREL_FEAR := 9.0 # герой или враг ближе — белка спрыгивает
const SQUIRREL_FLEE := 14.0

var st: GameState
var _rng := RandomNumberGenerator.new()
var _birds: Array = []     # {n, wl, wr, c, r, a, v, ph, flap, glide}
var _hares: Array = []     # {n, home, from, to, t, dur, wait}
var _squirrels: Array = [] # {n, tree, sit, from, to, t, dur, wait, fleeing}
var _t := 0.0
var _bird_kinds: Array[String] = []


func build(p_state: GameState) -> void:
	st = p_state
	_bird_kinds.clear()
	for kind in ["bird", "bird_gull", "bird_sparrow"]:
		if Models.has(kind):
			_bird_kinds.append(kind)
	if _bird_kinds.is_empty() or not Models.has("hare"):
		return
	_rng.seed = st.map.seed_value
	var trees_far: Array = []
	var trees_near: Array = []
	for n in st.nodes:
		if n.kind != "tree" or n.left <= 0:
			continue
		var d := Vector2(n.pos.x, n.pos.z).length()
		if d > 30.0:
			trees_far.append(n.pos)
		if d > 28.0 and d < CASTLE_BIRD_R:
			trees_near.append(n.pos)
	_spawn_birds(trees_far, FLOCKS, 45.0)
	# У замка чаще: больше стаек на ближних деревьях, меньший разнос центров.
	_spawn_birds(trees_near if not trees_near.is_empty() else trees_far, CASTLE_FLOCKS, 22.0)
	var bushes: Array = []
	for d in st.map.decor:
		var model: String = d["model"]
		var pos: Vector3 = d["pos"]
		if model.begins_with("bush") and Vector2(pos.x, pos.z).length() > YARD_R:
			bushes.append(pos)
	_spawn_hares(bushes)
	if Models.has("squirrel"):
		_spawn_squirrels(trees_far)
	set_process(not _birds.is_empty() or not _hares.is_empty() or not _squirrels.is_empty())


func _bird_model() -> String:
	# У замка чаще чайка и воробей: первые два слота в списке — ворона, Gull, Sparrow.
	# Вес: ворона 40%, чайка 30%, воробей 30% если все есть.
	if _bird_kinds.size() == 1:
		return _bird_kinds[0]
	var roll := _rng.randf()
	if _bird_kinds.size() >= 3:
		if roll < 0.4:
			return _bird_kinds[0]
		if roll < 0.7:
			return _bird_kinds[1]
		return _bird_kinds[2]
	return _bird_kinds[_rng.randi() % _bird_kinds.size()]


func _spawn_birds(trees: Array, flocks: int, min_sep: float) -> void:
	for f in flocks:
		if trees.is_empty():
			return
		var c: Vector3 = Vector3.ZERO
		for attempt in 8:
			c = trees[_rng.randi() % trees.size()]
			var ok := true
			for b in _birds:
				if Vector2(b["c"].x - c.x, b["c"].z - c.z).length() < min_sep:
					ok = false
					break
			if ok:
				break
		var n := _rng.randi_range(BIRDS_MIN, BIRDS_MAX)
		for i in n:
			var node := Models.make(_bird_model())
			add_child(node)
			_birds.append({
				"n": node,
				"wl": node.find_child("wing_l", true, false) as Node3D,
				"wr": node.find_child("wing_r", true, false) as Node3D,
				"c": c + Vector3(_rng.randf_range(-6.0, 6.0), st.ground(c.x, c.z) + FLY_H + _rng.randf_range(0.0, 4.0), _rng.randf_range(-6.0, 6.0)),
				"r": _rng.randf_range(5.0, 10.0),
				"a": _rng.randf() * TAU,
				"v": (0.35 + _rng.randf() * 0.3) * (1.0 if _rng.randf() < 0.5 else -1.0),
				"ph": _rng.randf() * TAU,
				"flap": _rng.randf() * TAU,
				"glide": _rng.randf_range(2.0, 5.0),
			})


func _spawn_hares(bushes: Array) -> void:
	for i in HARES:
		if bushes.is_empty():
			return
		var home: Vector3 = bushes[_rng.randi() % bushes.size()]
		var p := home + Vector3(_rng.randf_range(-2.0, 2.0), 0.0, _rng.randf_range(-2.0, 2.0))
		p.y = st.ground(p.x, p.z)
		var node := Models.make("hare")
		node.position = p
		node.rotation.y = _rng.randf() * TAU
		add_child(node)
		_hares.append({"n": node, "home": home, "from": p, "to": p, "t": 0.0, "dur": 0.0, "wait": _rng.randf_range(0.5, 4.0)})


func _spawn_squirrels(trees: Array) -> void:
	if trees.is_empty():
		return
	var used: Array = []
	for i in SQUIRRELS:
		var tree: Vector3 = trees[_rng.randi() % trees.size()]
		var clash := false
		for u in used:
			if Vector2(u.x - tree.x, u.z - tree.z).length() < 12.0:
				clash = true
				break
		if clash and used.size() > 0:
			continue
		used.append(tree)
		var sit := tree + Vector3(_rng.randf_range(-0.4, 0.4), SQUIRREL_SIT_H + _rng.randf_range(-0.4, 0.6), _rng.randf_range(-0.4, 0.4))
		var node := Models.make("squirrel")
		node.position = sit
		node.rotation.y = _rng.randf() * TAU
		add_child(node)
		_squirrels.append({
			"n": node,
			"tree": tree,
			"sit": sit,
			"from": sit,
			"to": sit,
			"t": 0.0,
			"dur": 0.0,
			"wait": _rng.randf_range(0.5, 3.0),
			"fleeing": false,
		})


## Ночью мелочь прячется: зажечь снова днём.
func set_night(n: float) -> void:
	visible = n < 0.5


func _threat_near(p: Vector3, reach: float) -> bool:
	for h in st.heroes.values():
		if h.alive and Vector2(h.pos.x - p.x, h.pos.z - p.z).length() < reach:
			return true
	for e in st.enemies.values():
		if e.alive and Vector2(e.pos.x - p.x, e.pos.z - p.z).length() < reach:
			return true
	return false


func _process(dt: float) -> void:
	if not visible:
		return
	_t += dt
	for b in _birds:
		b["a"] += b["v"] * dt
		var a: float = b["a"]
		var r: float = b["r"]
		var c: Vector3 = b["c"]
		var pos := c + Vector3(cos(a) * r, sin(_t * 1.3 + b["ph"]) * 0.5, sin(a) * r)
		var node: Node3D = b["n"]
		node.position = pos
		var dir := Vector3(-sin(a), 0.0, cos(a)) * signf(b["v"])
		node.rotation = Vector3(0.0, atan2(-dir.x, -dir.z), -0.3 * signf(b["v"]))
		b["glide"] -= dt
		if b["glide"] < -1.4:
			b["glide"] = _rng.randf_range(2.0, 5.0)
		var gliding: bool = b["glide"] < 0.0
		if not gliding:
			b["flap"] += dt * FLAP_HZ * TAU
		var wing_a := 0.15 if gliding else sin(b["flap"]) * 0.75
		if b["wr"] != null:
			(b["wr"] as Node3D).rotation.z = wing_a
		if b["wl"] != null:
			(b["wl"] as Node3D).rotation.z = -wing_a
	for h in _hares:
		_hare_tick(h, dt)
	for s in _squirrels:
		_squirrel_tick(s, dt)


## Заяц: сидит, потом перескакивает на новое место недалеко от своего куста.
func _hare_tick(h: Dictionary, dt: float) -> void:
	var node: Node3D = h["n"]
	if h["dur"] > 0.0:
		h["t"] += dt
		var k: float = minf(h["t"] / h["dur"], 1.0)
		var from: Vector3 = h["from"]
		var to: Vector3 = h["to"]
		var pos: Vector3 = from.lerp(to, k)
		var hop := sin(k * PI)
		pos.y = lerpf(from.y, to.y, k) + 0.3 * hop
		node.position = pos
		node.rotation.x = -0.35 * hop
		if k >= 1.0:
			h["dur"] = 0.0
			h["wait"] = _rng.randf_range(1.5, 4.5)
			node.rotation.x = 0.0
		return
	h["wait"] -= dt
	if h["wait"] > 0.0:
		return
	var from2: Vector3 = h["to"]
	var home: Vector3 = h["home"]
	var to2 := from2
	for attempt in 6:
		var p := from2 + Vector3(_rng.randf_range(-HOP_REACH, HOP_REACH), 0.0, _rng.randf_range(-HOP_REACH, HOP_REACH))
		if Vector2(p.x - home.x, p.z - home.z).length() > HOME_REACH:
			continue
		p.y = st.ground(p.x, p.z)
		to2 = p
		break
	h["from"] = from2
	h["to"] = to2
	var dist := Vector2(to2.x - from2.x, to2.z - from2.z).length()
	if dist < 0.3:
		h["wait"] = 1.0
		return
	h["dur"] = dist / HOP_SPEED
	h["t"] = 0.0
	var dir := to2 - from2
	node.rotation.y = atan2(-dir.x, -dir.z)


## Белка сидит на дереве; герой или враг рядом — спрыгивает и скачет прочь, как заяц.
func _squirrel_tick(s: Dictionary, dt: float) -> void:
	var node: Node3D = s["n"]
	if s["dur"] > 0.0:
		s["t"] += dt
		var k: float = minf(s["t"] / s["dur"], 1.0)
		var from: Vector3 = s["from"]
		var to: Vector3 = s["to"]
		var pos: Vector3 = from.lerp(to, k)
		var hop := sin(k * PI)
		pos.y = lerpf(from.y, to.y, k) + (0.55 if s["fleeing"] and from.y > to.y + 1.0 else 0.25) * hop
		node.position = pos
		node.rotation.x = -0.4 * hop
		if k >= 1.0:
			s["dur"] = 0.0
			s["wait"] = _rng.randf_range(0.8, 2.5) if s["fleeing"] else _rng.randf_range(2.0, 5.0)
			node.rotation.x = 0.0
			# Вернулась на землю после прыжка с дерева — дальше скачет по земле.
			if s["fleeing"] and to.y <= st.ground(to.x, to.z) + 0.4:
				s["fleeing"] = true
		return
	var tree: Vector3 = s["tree"]
	var on_tree := node.position.y > st.ground(node.position.x, node.position.z) + 1.2
	if on_tree and _threat_near(tree, SQUIRREL_FEAR):
		# Спрыгнуть вниз в сторону от угрозы.
		var away := Vector3(node.position.x - tree.x, 0.0, node.position.z - tree.z)
		if away.length() < 0.1:
			away = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
		away = away.normalized() * _rng.randf_range(3.0, 5.5)
		var land := tree + away
		land.y = st.ground(land.x, land.z)
		s["from"] = node.position
		s["to"] = land
		s["dur"] = 0.55
		s["t"] = 0.0
		s["fleeing"] = true
		node.rotation.y = atan2(-away.x, -away.z)
		return
	if not on_tree and not _threat_near(node.position, SQUIRREL_FEAR + 4.0):
		# Угроза ушла — через паузу снова на дерево.
		s["wait"] -= dt
		if s["wait"] > 0.0:
			return
		s["from"] = node.position
		s["to"] = s["sit"]
		s["dur"] = 0.7
		s["t"] = 0.0
		s["fleeing"] = false
		var up: Vector3 = s["sit"] - node.position
		node.rotation.y = atan2(-up.x, -up.z)
		return
	s["wait"] -= dt
	if s["wait"] > 0.0:
		return
	if on_tree:
		s["wait"] = _rng.randf_range(1.5, 4.0)
		return
	# На земле скачет прочь от дерева, пока угроза рядом.
	var from2: Vector3 = s["to"]
	var to2 := from2
	for attempt in 6:
		var p := from2 + Vector3(_rng.randf_range(-HOP_REACH, HOP_REACH), 0.0, _rng.randf_range(-HOP_REACH, HOP_REACH))
		if Vector2(p.x - tree.x, p.z - tree.z).length() > SQUIRREL_FLEE:
			continue
		p.y = st.ground(p.x, p.z)
		to2 = p
		break
	s["from"] = from2
	s["to"] = to2
	var dist := Vector2(to2.x - from2.x, to2.z - from2.z).length()
	if dist < 0.3:
		s["wait"] = 0.8
		return
	s["dur"] = dist / (HOP_SPEED * 1.15)
	s["t"] = 0.0
	s["fleeing"] = true
	var dir := to2 - from2
	node.rotation.y = atan2(-dir.x, -dir.z)
