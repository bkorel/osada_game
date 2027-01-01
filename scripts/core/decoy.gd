class_name Decoy
extends RefCounted
## Обоим героям видна одна батарея. Сигнал и посадка живут по часам партии.
## Южная дорога во дворе всегда свободна. Как жаровня, станок не мешает пройти.

const TARGET := -2


static func build_offer(st: GameState) -> Dictionary:
	var text := "Ложная батарея против Феникса · " + Defs.cost_text(Defs.DECOY_COST)
	if not st.decoy.is_empty():
		text = "Ложная батарея у южных ворот"
	elif st.is_night():
		text = "Ложная батарея · плотники работают днём"
	return {"text": text, "cmd": ["decoy", "build", st.day],
		"ok": st.phase == "day" and st.decoy.is_empty() and Defs.can_pay(st.stock, Defs.DECOY_COST)}


static func _fresh(e: GameState.Enemy) -> bool:
	return e.kind == "phoenix" and e.alive and e.act_seq == 0 and e.egg_time == 0.0 and not e.retreat


static func light_offer(st: GameState, h: GameState.Hero) -> Dictionary:
	var p := Defs.DECOY_POS
	if not st.is_night() or st.decoy.get("mode") != "ready" or Vector2(h.pos.x - p.x, h.pos.z - p.z).length() > Defs.DECOY_REACH:
		return {}
	var hint := "Дождитесь Феникса"
	for e: GameState.Enemy in st.enemies.values():
		if e.kind != "phoenix" or not e.alive or not st.sight_at(e.pos.x, e.pos.z, 1.0):
			continue
		if not _fresh(e):
			hint = "Первый налёт уже прошёл"
			continue
		var d: Dictionary = Defs.ENEMIES.phoenix
		if e.pos.distance_to(p) / float(d.speed) + float(d.alen) < Defs.DECOY_BURN:
			hint = "Феникс близко!"
			break
	return {"what": "decoy", "text": "Зажечь фонарь на %d с · %s" % [Defs.DECOY_BURN, hint],
		"cmd": ["decoy", "light", st.day]}


static func accept(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 3:
		return
	var st := sim.st
	var opts := st.options_for(h)
	if cmd == opts.get("decoy", {}).get("cmd", []) and opts.decoy.ok and sim._pay(h.id, Defs.DECOY_COST):
		sim._emit(["decoy", {"mode": "ready"}])
	elif cmd == opts.get("use", {}).get("cmd", []):
		sim._emit(["decoy", {"mode": "lit", "until": st.time + Defs.DECOY_BURN}])


static func tick(sim: Sim) -> void:
	var t := sim.st.decoy
	if t.mode == "ready":
		return
	var bird: GameState.Enemy = sim.st.enemies.get(t.get("bird", -1))
	if sim.st.time >= t.until or (t.has("bird") and (bird == null or not bird.alive or bird.egg_time != 0.0 or bird.retreat)):
		sim._emit(["decoy", {}, t.mode != "caught"])


static func divert(sim: Sim, e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	var t := sim.st.decoy
	if t.is_empty() or t.mode == "ready" or sim.st.time >= t.until or t.get("bird", e.id) != e.id:
		return false
	if t.mode == "caught":
		e.moving = false
		return true
	if not _fresh(e):
		return false
	if t.mode == "lit":
		sim._emit(["decoy", {"mode": "lure", "until": t.until, "bird": e.id}])
	var at := Defs.DECOY_POS
	var dist := sim._xz(e.pos, at)
	var height := lerpf(0.0, d.alt, smoothstep(0.0, d.speed, dist))
	e.lift = move_toward(e.lift, height, dt * Defs.PHOENIX_CLIMB)
	if dist > 0.05:
		sim._drake_goto(e, d, at, dt * sim._slow_mul(e))
	elif e.lift <= 0.01:
		sim._begin(e, -1, TARGET)
	return true


static func hit(sim: Sim, e: GameState.Enemy) -> void:
	var t := sim.st.decoy
	if t.get("mode") == "lure" and t.bird == e.id and sim.st.time < t.until:
		sim._emit(["decoy", {"mode": "caught", "until": sim.st.time + Defs.DECOY_HOLD, "bird": e.id}])
		sim._fx("phoenix", e.pos, "claw")
