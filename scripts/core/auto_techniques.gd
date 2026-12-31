extends RefCounted
## Местный игрок передаёт только видимых врагов. Выбранную команду ещё проверит хост.


static func choose(st: GameState, h: GameState.Hero, mask: int, visible: Array[GameState.Enemy], movement: Vector3 = Vector3.ZERO) -> Array:
	if mask == 0 or visible.is_empty():
		return []
	var ranger := h.look == "hero_red"
	# Если можно поразить группу с места, не уводим героя с позиции.
	for slot: int in [1, 3, 2]:
		if (mask & (1 << (slot - 1))) == 0 or not HeroTechniques.ready(h, slot):
			continue
		var point := Vector3.INF
		match slot:
			1:
				point = _fan(st, h, visible) if ranger else _spin(st, h, visible)
			2:
				point = _move(st, h.pos, ranger, visible, movement)
			3:
				point = _rain(h, visible) if ranger else _cry(st, h.pos, visible)
		if point.is_finite():
			return ["ability", slot, point]
	return []


static func _flat(d: Vector3) -> Vector2:
	return Vector2(d.x, d.z)


static func _spin(st: GameState, h: GameState.Hero, visible: Array[GameState.Enemy]) -> Vector3:
	var pos := h.pos
	var count := 0
	for e in visible:
		if not e.alive or absf(e.pos.y + e.lift - pos.y) > Defs.SWORD_LIFT:
			continue
		if _flat(e.pos - pos).length() > h.spin_radius() + float(Defs.ENEMIES[e.kind]["r"]):
			continue
		var drake: bool = e.lift > Defs.SWORD_LIFT and Defs.ENEMIES[e.kind]["role"] == "drake"
		var clear := st.sword_along_wall(pos, e) if drake else _clear(st, pos, e.pos)
		if clear:
			count += 1
			if count >= Defs.AUTO_SPIN_MIN:
				return e.pos
	return Vector3.INF


static func _cry(st: GameState, pos: Vector3, visible: Array[GameState.Enemy]) -> Vector3:
	# Флаг замаха есть в снимке. Цель и остаток перезарядки бойца знает только хост.
	for u: GameState.Soldier in st.soldiers.values():
		if u.attack_t < 0.0 or not HeroTechniques.aura_ally(u, pos):
			continue
		for e in visible:
			if e.alive and _flat(e.pos - pos).length() <= Defs.AURA_RADIUS:
				return e.pos
		break
	return Vector3.INF


static func _fan(st: GameState, h: GameState.Hero, visible: Array[GameState.Enemy]) -> Vector3:
	var pos := h.pos
	var angles := PackedFloat64Array()
	var targets := {}
	for e in visible:
		if not e.alive:
			continue
		var d := _flat(e.pos - pos)
		if d.length() <= 0.001 or d.length() > Defs.BOLT_RANGE or not _clear(st, pos, e.pos):
			continue
		var angle := d.angle()
		angles.append(angle)
		targets[angle] = e.pos
	if angles.size() < Defs.AUTO_FAN_MIN:
		return Vector3.INF
	# Соседние углы могут лежать по разные стороны от разреза в ±π.
	angles.sort()
	for i in angles.size():
		var last := i + Defs.AUTO_FAN_MIN - 1
		var end := angles[last % angles.size()] + (TAU if last >= angles.size() else 0.0)
		# Центральную стрелу направляем прямо во врага. От неё до края — пол-веера.
		if end - angles[i] <= deg_to_rad(h.fan_angle()) * 0.5:
			return targets[angles[i]]
	return Vector3.INF


static func _rain(h: GameState.Hero, visible: Array[GameState.Enemy]) -> Vector3:
	var pos := h.pos
	# Диагональ клетки равна радиусу залпа. В плотной клетке сразу есть цель,
	# иначе в каждой остаётся меньше порога, даже при большой волне.
	var side := h.rain_radius() / sqrt(2.0)
	var bins := {}
	for e in visible:
		if not e.alive or _flat(e.pos - pos).length() > Defs.RAIN_RANGE:
			continue
		var cell := Vector2i((_flat(e.pos) / side).floor())
		var group: Array = bins.get_or_add(cell, [])
		group.append(e)
		if group.size() >= Defs.AUTO_RAIN_MIN:
			return e.pos
	for cell: Vector2i in bins:
		for center: GameState.Enemy in bins[cell]:
			var count := 0
			for dx in range(-2, 3):
				for dz in range(-2, 3):
					for e: GameState.Enemy in bins.get(cell + Vector2i(dx, dz), []):
						if _flat(e.pos - center.pos).length() <= h.rain_radius():
							count += 1
							if count >= Defs.AUTO_RAIN_MIN:
								return center.pos
	return Vector3.INF


static func _move(st: GameState, pos: Vector3, ranger: bool, visible: Array[GameState.Enemy], movement: Vector3) -> Vector3:
	var forward := _flat(movement).normalized()
	if not ranger and forward == Vector2.ZERO:
		return Vector3.INF
	var threat: GameState.Enemy = null
	var best := Defs.AUTO_THREAT_RANGE
	for e in visible:
		if not e.alive or e.kind == "hauler" or absf(e.pos.y + e.lift - pos.y) > Defs.AUTO_STEP_HEIGHT:
			continue
		var dist := _flat(e.pos - pos).length()
		if dist <= 0.001 or dist > best or not _clear(st, pos, e.pos, true):
			continue
		if not ranger:
			var offset := _flat(e.pos - pos)
			if offset.dot(forward) < dist * Defs.AUTO_DASH_DOT or absf(offset.cross(forward)) > Defs.SHIELD_RADIUS:
				continue
		best = dist
		threat = e
	if threat == null or st.on_wall_walk(pos):
		return Vector3.INF
	var dir := Vector3(threat.pos.x - pos.x, 0, threat.pos.z - pos.z).normalized()
	if not ranger:
		dir = Vector3(forward.x, 0, forward.y)
	var step := -dir * Defs.BACKSTEP_RANGE if ranger else dir * minf(best, Defs.SHIELD_RANGE)
	if not _clear(st, pos, pos + step, true):
		return Vector3.INF
	var landing := HeroTechniques._path_end(st, pos, step)
	# Ручной приём допускает короткий шаг до преграды. Автоматически такой не начинаем.
	if _flat(landing - pos - step).length() > 0.001 or st.on_wall_walk(landing):
		return Vector3.INF
	if absf(landing.y - pos.y) > Defs.AUTO_STEP_HEIGHT:
		return Vector3.INF
	for e in visible:
		if not e.alive or e == threat:
			continue
		var after := _flat(e.pos - landing).length()
		if after <= Defs.AUTO_THREAT_RANGE and after < _flat(e.pos - pos).length():
			return Vector3.INF
	return threat.pos if ranger else pos + step


## Идём по пересечениям с сеткой: даже узкий угол занятой клетки нельзя пропустить.
## Навесному дождю преграды безразличны. Для прямых атак не рассчитываем на прострел поверх.
static func _clear(st: GameState, pos: Vector3, to: Vector3, moving: bool = false) -> bool:
	var a := _flat(pos) / Defs.CELL
	var b := _flat(to) / Defs.CELL
	var cell := Vector2i(a.floor())
	var last := Vector2i(b.floor())
	var d := b - a
	var step := Vector2i(d.sign())
	var stride := Vector2(1.0 / absf(d.x) if step.x else INF, 1.0 / absf(d.y) if step.y else INF)
	var cross := Vector2.INF
	if step.x:
		cross.x = (cell.x + (1 if step.x > 0 else 0) - a.x) / d.x
	if step.y:
		cross.y = (cell.y + (1 if step.y > 0 else 0) - a.y) / d.y
	var support := st.struct_at(WorldMap.cell_of(pos.x, pos.z))
	while true:
		var id := WorldMap.cell_of(cell.x * Defs.CELL, cell.y * Defs.CELL)
		var s := st.struct_at(id)
		if s != null and s.blocks and s.alive() and (moving or s != support):
			return false
		if moving and st.moat_at(id):
			return false
		if cell == last:
			return true
		if cell.x != last.x and (cell.y == last.y or cross.x < cross.y):
			cell.x += step.x
			cross.x += stride.x
		else:
			cell.y += step.y
			cross.y += stride.y
	return false
