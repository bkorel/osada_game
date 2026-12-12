class_name Depots
extends RefCounted
## Места мини-складов. Разведку ведёт хост с начала партии, даже без основного склада.

const G := Defs.GRID
const HALF := Defs.CELL * 0.5
const RESOURCES := ["tree", "stone", "rock", "iron"]

var known := PackedByteArray()  # бит на клетку в полном снимке
var _near := PackedByteArray()
var _previous := PackedVector3Array()
var paths: AStarGrid2D


func _init() -> void:
	known.resize(ceili(G * G / 8.0))


func discovered(cell: int) -> bool:
	return (known[cell >> 3] & (1 << (cell & 7))) != 0


func reveal(cells: PackedInt32Array) -> void:
	for cell in cells:
		known[cell >> 3] |= 1 << (cell & 7)


static func make(id: int, pos: Vector3) -> GameState.Struct:
	var s := GameState.Struct.new()
	s.id = id
	s.kind = "depot"
	s.pos = pos
	s.model_at = pos
	s.cells = PackedInt32Array([WorldMap.cell_of(pos.x, pos.z)])
	s.max_hp = Defs.STRUCT["depot"]["hp"]
	s.hp = s.max_hp
	s.top = Defs.STRUCT["depot"]["top"]
	return s


static func in_bounds(pos: Vector3) -> bool:
	return pos.is_finite() and maxf(absf(pos.x), absf(pos.z)) < Defs.HALF


func start(st: GameState) -> void:
	_near.resize(G * G)
	for n in st.nodes:
		new_resource(n)


func new_resource(n: GameState.ResNode) -> void:
	if _near.is_empty() or n.kind not in RESOURCES and n.kind != "sapling":
		return
	# Саженец ещё не годится для стройки, но место могли разведать до его взросления.
	_mark(Vector3(n.pos.x, n.pos.z, Defs.DEPOT_NEAR), PackedInt32Array(), true)
	_previous.clear()


## Обновляем только сдвинувшиеся круги. В сеть уходят лишь впервые открытые клетки.
func explore(st: GameState) -> PackedInt32Array:
	if _near.is_empty():
		start(st)
	var sources := st.sight_sources(1.0 if st.is_night() else 0.0)
	var added := PackedInt32Array()
	var castle := Defs.CASTLE_SIGHT_NIGHT if st.is_night() else Defs.CASTLE_SIGHT_DAY
	for i in sources.size():
		var src := sources[i]
		if i < _previous.size() and src == _previous[i]:
			continue
		# Свои во дворе под кругом замка, повторно обходить их круги не нужно.
		if src.z < castle and src.x * src.x + src.y * src.y <= (castle - src.z) * (castle - src.z):
			continue
		_mark(src, added, false)
	# GameState перезаписывает один и тот же массив в следующем тике.
	_previous = sources.duplicate()
	return added


## Строка круга по центрам клеток, как в тумане войны. Вне полосы вокруг ресурсов
## историю не храним. Сразу снимаем метку, чтобы круги союзников не дублировали событие.
func _mark(src: Vector3, added: PackedInt32Array, resource: bool) -> void:
	var r := src.z
	var lo := WorldMap.cell_of(src.x, src.y - r) / G
	var hi := WorldMap.cell_of(src.x, src.y + r) / G
	for z in range(lo, hi + 1):
		var dz := (z + 0.5) * Defs.CELL - Defs.HALF - src.y
		var span := r * r - dz * dz
		if span < 0:
			continue
		var dx := sqrt(span)
		var left := maxi(0, ceili((src.x - dx + Defs.HALF - HALF) / Defs.CELL))
		var right := mini(G - 1, floori((src.x + dx + Defs.HALF - HALF) / Defs.CELL))
		for cell in range(z * G + left, z * G + right + 1):
			if resource:
				_near[cell] = 1
			elif _near[cell] != 0 and not discovered(cell):
				_near[cell] = 0
				added.append(cell)


func site_reason(st: GameState, pos: Vector3) -> String:
	var cell := WorldMap.cell_of(pos.x, pos.z)
	for bush in st.berries:
		if WorldMap.cell_of(bush.x, bush.z) == cell:
			return "Место занято малиной"
	if st.map.cells[cell] != WorldMap.OPEN or not st.hero_can_enter(cell) or st.moat_at(cell):
		return "Нужна свободная земля"
	if st.block[cell] != 0 or st.bridge_at[cell] != 0 or st.inside_walls(pos):
		return "Место занято"
	if WorldMap.road_mask(pos.x, pos.z) > 0.0 or WorldMap.trail_mask(pos.x, pos.z) > 0.0 or st.map._on_enemy_lane(pos.x, pos.z) or WorldMap.on_base_lane(pos.x, pos.z, WorldMap.BELT_LANE):
		return "Оставьте проход к замку"
	for field in st.farms:
		if st.farm_gap(field, pos) <= Defs.CELL:
			return "Слишком близко к полю"
	for i in range(st.map.structs.size(), st.structs.size()):
		var s := st.structs[i]
		if s.kind == "depot" and Vector2(s.pos.x - pos.x, s.pos.z - pos.z).length() < Defs.DEPOT_GAP:
			return "До другого мини-склада нужно %d м" % Defs.DEPOT_GAP
	var near := false
	var lo := WorldMap.cell_of(pos.x - Defs.DEPOT_NEAR, pos.z - Defs.DEPOT_NEAR)
	var hi := WorldMap.cell_of(pos.x + Defs.DEPOT_NEAR, pos.z + Defs.DEPOT_NEAR)
	for z in range(lo / G, hi / G + 1):
		for x in range(lo % G, hi % G + 1):
			for n: GameState.ResNode in st._node_bin.get(z * G + x, []):
				if n.left <= 0:
					continue
				if _overlaps(pos, n.pos, st.node_radius(n)):
					return "Место занято"
				if n.kind in RESOURCES and Vector2(n.pos.x - pos.x, n.pos.z - pos.z).length() <= Defs.DEPOT_NEAR:
					near = true
	if not near:
		return "Поставьте рядом с деревом, камнем или железом"
	if _occupied(st, pos):
		return "Место занято"
	if not _route(st, cell):
		return "Нет прохода к замку"
	return ""


func can_restore(st: GameState, s: GameState.Struct) -> bool:
	return not _occupied(st, s.pos) and _route(st, s.cells[0])


static func _overlaps(pos: Vector3, at: Vector3, radius: float) -> bool:
	var edge := (Vector2(pos.x - at.x, pos.z - at.z).abs() - Vector2.ONE * HALF).max(Vector2.ZERO)
	return edge.length_squared() <= radius * radius


static func _occupied(st: GameState, pos: Vector3) -> bool:
	for h: GameState.Hero in st.heroes.values():
		if _overlaps(pos, h.pos, Defs.HERO_RADIUS):
			return true
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and not u.hidden and _overlaps(pos, u.pos, Defs.SOLDIERS[u.kind]["r"]):
			return true
	for e: GameState.Enemy in st.enemies.values():
		if e.alive and _overlaps(pos, e.pos, Defs.ENEMIES[e.kind]["r"]):
			return true
	return false


## В бою и при сдаче груза приходят частые struct. Обновляем только их клетки.
func refresh(st: GameState, cells: PackedInt32Array) -> void:
	if paths == null:
		return
	for c in cells:
		var solid := st.node_block[c] != 0 or st.node_fit[c] != 0 or not st.hero_can_enter(c)
		paths.set_point_solid(Vector2i(c % G, c / G), solid)


## Если стройка отрежет хотя бы одну область, у неё останется сосед по стороне,
## из которого уже не выйти к замку. Диагонали сквозь углы своим запрещены.
func _route(st: GameState, cell: int) -> bool:
	if paths == null:
		paths = AStarGrid2D.new()
		paths.region = Rect2i(0, 0, G, G)
		paths.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
		paths.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
		paths.update()
		for c in G * G:
			if st.node_block[c] or st.node_fit[c] or not st.hero_can_enter(c):
				paths.set_point_solid(Vector2i(c % G, c / G))
	var at := Vector2i(cell % G, cell / G)
	if paths.is_point_solid(at):
		return false
	var spawn := WorldMap.cell_of(Defs.HERO_SPAWN.x, Defs.HERO_SPAWN.z)
	var goal := Vector2i(spawn % G, spawn / G)
	paths.set_point_solid(at)
	var open := false
	for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if paths.is_point_solid(at + step):
			continue
		open = not paths.get_id_path(at + step, goal).is_empty()
		if not open:
			break
		# Остальным выходам достаточно соединиться с уже проверенным.
		goal = at + step
	paths.set_point_solid(at, false)
	return open
