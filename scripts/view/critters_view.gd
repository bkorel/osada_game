class_name CrittersView
extends Node3D
## Живая мелочь: стайки ворон над лесом и зайцы у кустов. Чистая отрисовка:
## правилам и сети зверьё не нужно, поэтому оно живёт только здесь и только днём —
## ночью вороны садятся спать, зайцы прячутся.
## Случайность своя, от зерна карты: одна и та же карта — одни и те же места.

const FLOCKS := 4          # стаек ворон
const BIRDS_MIN := 3
const BIRDS_MAX := 5
const HARES := 8
const FLY_H := 20.0        # высота круга над землёй, м: выше крон, иначе стая тонет в хвое
const YARD_R := 45.0       # ближе этого к замку зверьё не селится, м
const FLAP_HZ := 2.6       # взмахов в секунду
const HOP_SPEED := 2.4     # скорость зайца в прыжке, м/с
const HOP_REACH := 3.5     # дальность одного перескока, м
const HOME_REACH := 6.0    # как далеко заяц уходит от своего куста, м

var st: GameState
var _rng := RandomNumberGenerator.new()
var _birds: Array = []     # {n, wl, wr, c, r, a, v, ph, flap, glide}
var _hares: Array = []     # {n, home, from, to, t, dur, wait}
var _t := 0.0


func build(p_state: GameState) -> void:
	st = p_state
	if not Models.has("bird") or not Models.has("hare"):
		return
	_rng.seed = st.map.seed_value
	var trees: Array = []
	for n in st.nodes:
		if n.kind == "tree" and n.left > 0 and Vector2(n.pos.x, n.pos.z).length() > 30.0:
			trees.append(n.pos)
	_spawn_birds(trees)
	var bushes: Array = []
	for d in st.map.decor:
		var model: String = d["model"]
		var pos: Vector3 = d["pos"]
		if model.begins_with("bush") and Vector2(pos.x, pos.z).length() > YARD_R:
			bushes.append(pos)
	_spawn_hares(bushes)
	set_process(not _birds.is_empty() or not _hares.is_empty())


func _spawn_birds(trees: Array) -> void:
	for f in FLOCKS:
		if trees.is_empty():
			return
		# центры стай держим подальше друг от друга: иначе вороны толкутся в одном месте
		var c: Vector3 = Vector3.ZERO
		for attempt in 8:
			c = trees[_rng.randi() % trees.size()]
			var ok := true
			for b in _birds:
				if Vector2(b["c"].x - c.x, b["c"].z - c.z).length() < 45.0:
					ok = false
					break
			if ok:
				break
		var n := _rng.randi_range(BIRDS_MIN, BIRDS_MAX)
		for i in n:
			var node := Models.make("bird")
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


## Ночью мелочь прячется: зажечь снова днём.
func set_night(n: float) -> void:
	visible = n < 0.5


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
		# курс — по касательной к кругу, крен — внутрь круга
		var dir := Vector3(-sin(a), 0.0, cos(a)) * signf(b["v"])
		node.rotation = Vector3(0.0, atan2(-dir.x, -dir.z), -0.3 * signf(b["v"]))
		# машет крыльями, изредка переходит на планирование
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
		# траектория прыжка — дуга; земля под серединой может отличаться от краёв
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
	# новая цель: не дальше HOP_REACH отсюда и HOME_REACH от куста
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
