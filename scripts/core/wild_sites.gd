class_name WildSites
extends RefCounted
## Проходимость проверяем на готовой карте, не рисуем дорогу поверх леса.
## Клетки из этого расчёта живут до конца партии, в том числе после вырубки.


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
	var options := WorldMap.BELT_FORESTS + WorldMap.FORESTS
	var out := []
	# Начинаем с дальних широколиственных лесов. Скала могла занять
	# всю поляну, тогда берём следующую свободную рощу.
	for quest in 3:
		var trail := PackedInt32Array()
		for i in options.size():
			var index := (i + 2) % options.size()
			trail = _trail(st, grid, gate, options[index], quest)
			if not trail.is_empty():
				options.remove_at(index)
				break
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
	var steps: Array = Defs.WILD_TRAIL_OFFSETS[quest]
	for offset: float in steps:
		var aim := center - center.normalized() * radius * offset
		var origin := gate if trail.is_empty() else _id(trail[-1])
		var pick := -1
		var best := INF
		for c: int in clearings:
			var p := WorldMap.cell_center(c)
			var dist := aim.distance_to(Vector2(p.x, p.z)) + float(clearings[c]) * Defs.WILD_CLEARING
			if dist >= best or not _apart(trail, p, quest):
				continue
			if quest < 2 and trail.size() + 1 == steps.size() and spawns(st, p, quest).is_empty():
				continue
			if grid.get_id_path(origin, _id(c)).is_empty():
				continue
			best = dist
			pick = c
		if pick == -1:
			return PackedInt32Array()
		trail.append(pick)
	return trail


static func _apart(trail: PackedInt32Array, p: Vector3, quest: int) -> bool:
	var gap := Defs.WILD_ALTAR_MIN if quest == 2 else Defs.WILD_TRAIL_MIN
	for c in trail:
		if WorldMap.cell_center(c).distance_to(p) < gap:
			return false
	return true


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
