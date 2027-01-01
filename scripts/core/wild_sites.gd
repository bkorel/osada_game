class_name WildSites
extends RefCounted
## Проходимость проверяем на готовой карте, не рисуем дорогу поверх леса.
## Вырубка не сдвигает приметы. Яма может перекрыть саму цель или подход.


static func _id(cell: int) -> Vector2i:
	return Vector2i(cell % Defs.GRID, cell / Defs.GRID)


static func plan(st: GameState) -> Array:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, Defs.GRID, Defs.GRID)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	for cell in st.map.cells.size():
		if st.node_blocks(cell) or not st.hero_can_enter(cell):
			grid.set_point_solid(_id(cell))
	# Как у обоза, учитываем не только центр клетки, но и толщину дерева.
	Escort._avoid_nodes(st, grid)
	var gate := _id(WorldMap.cell_of(1, Defs.WALL + 3.0))
	st.wild_groves.clear()
	st._wild_path.clear()
	var start := _id(WorldMap.cell_of(Defs.HERO_SPAWN.x, Defs.HERO_SPAWN.z))
	var prev := start.y * Defs.GRID + start.x
	st._wild_path[prev] = prev
	for cell: Vector2i in grid.get_id_path(start, gate):
		var next := cell.y * Defs.GRID + cell.x
		st._wild_path[next] = prev
		prev = next
	var options := WorldMap.BELT_FORESTS + WorldMap.FORESTS
	var out := []
	# Начинаем с дальних широколиственных лесов. Скала могла занять
	# всю поляну, тогда берём следующую свободную рощу.
	for quest in 3:
		var trail := PackedInt32Array()
		var grove := {}
		for i in options.size():
			var index := (i + 2) % options.size()
			trail = _trail(st, grid, gate, options[index], quest)
			if not trail.is_empty():
				grove = {"at": options[index].at, "r": options[index].r}
				options.remove_at(index)
				break
		st.wild_groves.append(grove)
		out.append(trail)
	return out


static func _trail(st: GameState, grid: AStarGrid2D, gate: Vector2i, grove: Dictionary, quest: int) -> PackedInt32Array:
	var center: Vector2 = grove.at
	var radius: float = grove.r * Defs.WILD_DEPTH
	var trees := PackedVector2Array()
	for n: GameState.ResNode in st.nodes:
		if n.kind == "tree" and n.left > 0:
			var tree := Vector2(n.pos.x, n.pos.z)
			if center.distance_to(tree) <= radius + Defs.WILD_TREE_RANGE:
				trees.append(tree)
	var clearings := {}
	var half := ceili(radius / Defs.CELL)
	var home := WorldMap.cell_of(center.x, center.y)
	for dz in range(-half, half + 1):
		for dx in range(-half, half + 1):
			var c := home + dz * Defs.GRID + dx
			if st.map.cells[c] != WorldMap.OPEN or st.struct_at(c) != null or grid.is_point_solid(_id(c)):
				continue
			var p := WorldMap.cell_center(c)
			var at := Vector2(p.x, p.z)
			if center.distance_to(at) > radius:
				continue
			var near := 0
			var canopy := at + Vector2.DOWN * Defs.WILD_CANOPY
			var gap := Defs.WILD_CLEARING
			for tree in trees:
				if at.distance_to(tree) <= Defs.WILD_TREE_RANGE:
					near += 1
				gap = minf(gap, canopy.distance_to(tree))
			if near >= Defs.WILD_MIN_TREES:
				# При равном пути отдаём предпочтение просвету к югу:
				# крона в этом месте закрывает всю поляну при обычном обзоре.
				clearings[c] = Defs.WILD_CLEARING - gap
	var trail := PackedInt32Array()
	var path := PackedInt32Array()
	var steps: Array = Defs.WILD_TRAIL_OFFSETS[quest]
	for offset: float in steps:
		var aim := center - center.normalized() * radius * offset
		var origin := gate if trail.is_empty() else _id(trail[-1])
		var pick := -1
		var best := INF
		var leg: Array[Vector2i] = []
		for c: int in clearings:
			var p := WorldMap.cell_center(c)
			var dist := aim.distance_to(Vector2(p.x, p.z)) + float(clearings[c]) * Defs.WILD_CLEARING
			if dist >= best or not _apart(trail, p, quest):
				continue
			if quest < 2 and trail.size() + 1 == steps.size() and spawns(st, p, quest).is_empty():
				continue
			var route := grid.get_id_path(origin, _id(c))
			if route.is_empty():
				continue
			leg = route
			best = dist
			pick = c
		if pick == -1:
			return PackedInt32Array()
		trail.append(pick)
		for cell in leg:
			path.append(cell.y * Defs.GRID + cell.x)
	var prev := gate.y * Defs.GRID + gate.x
	for c in path:
		if not st._wild_path.has(c) and st._wild_path.has(prev):
			st._wild_path[c] = prev
		prev = c
	return trail


static func _apart(trail: PackedInt32Array, p: Vector3, quest: int) -> bool:
	var gap := Defs.WILD_ALTAR_MIN if quest == 2 else Defs.WILD_TRAIL_MIN
	for c in trail:
		if WorldMap.cell_center(c).distance_to(p) < gap:
			return false
	return true


## Шаг от точки к уцелевшей тропе. Между двумя свободными центрами
## герой может задеть край ствола из соседней клетки.
static func _free(st: GameState, c: int) -> bool:
	return not st.node_block[c] and not st.node_fit[c] and st.hero_can_enter(c)


static func _clear_edge(st: GameState, c: int, n: int) -> bool:
	var side := Defs.GRID if absi(n - c) == 1 else 1
	if not (st.node_block[c - side] or st.node_block[c + side] or st.node_block[n - side] or st.node_block[n + side]):
		return true
	var mid := (WorldMap.cell_center(c) + WorldMap.cell_center(n)) * 0.5
	return not st._hits_node(mid.x, mid.z)


## При потере подхода идём со стороны цели. Найденный путь добавляем
## к уже известным. Если обход закончился тупиком, все клетки острова
## закрыты: при проверке других замен этот остров больше не обходим.
static func _advance(st: GameState, job: Dictionary) -> bool:
	const STEPS := [-Defs.GRID, -1, 1, Defs.GRID]
	var queue: PackedInt32Array = job.queue
	var via: Dictionary = job.via
	var good: Dictionary = job.good
	var closed: Dictionary = job.closed
	while job.head < queue.size():
		if job.left == 0:
			return false
		job.left -= 1
		var c := queue[job.head]
		job.head += 1
		for step: int in STEPS:
			# Внешние клетки карты непроходимы.
			var n := c + step
			if via.has(n) or closed.has(n):
				continue
			if not _free(st, n):
				closed[n] = true
				continue
			if not _clear_edge(st, c, n):
				continue
			if good.has(n):
				while true:
					good[c] = n
					if via[c] == c:
						break
					n = c
					c = via[c]
				queue.clear()
				via.clear()
				return true
			via[n] = c
			queue.append(n)
	closed.merge(via)
	queue.clear()
	via.clear()
	return true


static func _reachable(st: GameState, job: Dictionary, c: int) -> bool:
	if job.good.has(c):
		return true
	if job.closed.has(c) or not _free(st, c):
		return false
	job.head = 0
	job.queue.append(c)
	job.via[c] = c
	return _advance(st, job) and job.good.has(c)


## Начальный посев ограничен расстоянием между разными следами и алтарями.
## При переносе сохраняем этот зазор, но не требуем нетронутого леса.
static func _nearest(st: GameState, job: Dictionary, q: int, origin: Vector3,
		others: PackedInt32Array, fight: bool) -> int:
	var grove: Dictionary = st.wild_groves[q]
	var center: Vector2 = grove.at
	var radius: float = grove.r * Defs.WILD_DEPTH
	var half := ceili(radius / Defs.CELL)
	var home := WorldMap.cell_of(center.x, center.y)
	var choices: Array[Vector2] = []
	for dz in range(-half, half + 1):
		for dx in range(-half, half + 1):
			var c := home + dz * Defs.GRID + dx
			if st.map.cells[c] != WorldMap.OPEN or st.struct_at(c) != null or not _free(st, c):
				continue
			var p := WorldMap.cell_center(c)
			var at := Vector2(p.x, p.z)
			if at.distance_to(center) > radius or not _apart(others, p, q):
				continue
			choices.append(Vector2(at.distance_squared_to(Vector2(origin.x, origin.z)), c))
	# Ближайшая к прежней, а при равной дальности — меньший номер клетки.
	choices.sort()
	for choice in choices:
		var c := int(choice.y)
		if not _reachable(st, job, c):
			if not job.queue.is_empty():
				return -1
			continue
		if not fight or not spawns(st, WorldMap.cell_center(c), q).is_empty():
			return c
	return -1


static func _start(sim: Sim) -> void:
	var st := sim.st
	st._wild_checked = sim.map.deep_revision
	sim._wild_search.clear()
	if sim.map.deep_cells == 0:
		return
	# Вставляем путь всегда от замка. Если яма отрезала середину, дальнюю
	# половину не принимаем за выход до проверки с другой стороны.
	var start := WorldMap.cell_of(Defs.HERO_SPAWN.x, Defs.HERO_SPAWN.z)
	if not _free(st, start):
		return
	var good := {start: start}
	for c: int in st._wild_path:
		var prev: int = st._wild_path[c]
		if (prev == c or good.has(prev)) and _free(st, c):
			good[c] = prev
	sim._wild_search = {"good": good, "closed": {}, "via": {}, "queue": PackedInt32Array(), "head": 0}


## В отличие от знака, камень можно обронить рядом со стволом, в стороне
## от центра клетки. Если дотянуться можно с соседней, оставляем его там.
static func _can_pick(st: GameState, job: Dictionary, at: Vector3) -> bool:
	if not st.hero_fits(at.x, at.z):
		return false
	var c := WorldMap.cell_of(at.x, at.z)
	if _reachable(st, job, c):
		return true
	if not job.queue.is_empty():
		return false
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n := c + dz * Defs.GRID + dx
			var p := WorldMap.cell_center(n)
			if Vector2(p.x - at.x, p.z - at.z).length() > Defs.WILD_REACH:
				continue
			if _reachable(st, job, n):
				return true
			if not job.queue.is_empty():
				return false
	return false


static func refresh(sim: Sim) -> void:
	var st := sim.st
	if st._wild_checked != sim.map.deep_revision:
		_start(sim)
	var job := sim._wild_search
	if job.is_empty():
		return
	job.left = Defs.WILD_ROUTE_CELLS
	if not job.queue.is_empty() and not _advance(st, job):
		return
	var layout := st.wild_sites.duplicate(true)
	for q in layout.size():
		var trail: PackedInt32Array = layout[q]
		for i in trail.size():
			var c := trail[i]
			var p := WorldMap.cell_center(c)
			var fight := q != WildQuests.ALTAR and i + 1 == trail.size()
			if _reachable(st, job, c) and (not fight or not spawns(st, p, q).is_empty()):
				continue
			if not job.queue.is_empty():
				return
			var others := trail.duplicate()
			others.remove_at(i)
			var next := _nearest(st, job, q, p, others, fight)
			if not job.queue.is_empty():
				return
			if next >= 0:
				trail[i] = next
	if layout != st.wild_sites:
		sim._emit(["wild_sites", st.wild_revision + 1, layout])
	# Камень остаётся личным даже после выхода его владельца из партии.
	for look: String in st.wild:
		var data: Dictionary = st.wild[look].get(WildQuests.ALTAR, {})
		if not data.has("drop") or data.get("done", false):
			continue
		var at: Vector3 = data.drop
		if _can_pick(st, job, at):
			continue
		if not job.queue.is_empty():
			return
		var next := _nearest(st, job, WildQuests.ALTAR, at, PackedInt32Array(), false)
		if not job.queue.is_empty():
			return
		if next >= 0:
			var copy := data.duplicate(true)
			var drop := WorldMap.cell_center(next)
			drop.y = st.ground(drop.x, drop.z)
			copy.drop = drop
			WildQuests._write(sim, look, WildQuests.ALTAR, copy)
	st._wild_path = job.good
	sim._wild_search.clear()


## Между нападающим и целью не должно быть скалы или дерева.
## На месте перепроверяем просеку, которую за прошедшие дни могло разбить ядро.
static func spawns(st: GameState, p: Vector3, quest: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var needed: int = Defs.WILD_PACK[quest].size()
	for i in 12:
		var dir := Vector3.BACK.rotated(Vector3.UP, (i * 5 % 12) * TAU / 12)
		var at := p + dir * Defs.WILD_SPAWN
		var clear := true
		var steps := ceili(Defs.WILD_SPAWN / Defs.HERO_RADIUS)
		for j in steps:
			var here := at.lerp(p, float(j) / steps)
			if not st.hero_fits(here.x, here.z) or st.node_blocks(WorldMap.cell_of(here.x, here.z)):
				clear = false
				break
		if clear:
			out.append(at)
			if out.size() == needed:
				return out
	return PackedVector3Array()
