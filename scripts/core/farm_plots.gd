class_name FarmPlots
extends RefCounted
## Снимок свободных мест. Не строит фермы и не меняет карту.
## limit — граница поиска в метрах от центра по каждой оси, включая проход.

const G := Defs.GRID
const HALF_CELL := Defs.CELL * 0.5
const MOAT_EDGE := Defs.RING + HALF_CELL + Defs.RING_MOAT_DEPTH * Defs.CELL
const POST_EDGE := Defs.WALL + Defs.SORTIE_MEET + Defs.SORTIE_POST

var _busy := PackedByteArray()
var _bounds: Rect2i


func _init(st: GameState, limit: float) -> void:
	var span := clampi(floori(limit / Defs.CELL), 0, G / 2)
	_bounds = Rect2i(Vector2i.ONE * (G / 2 - span), Vector2i.ONE * (2 * span))
	_busy.resize(G * G)
	var closed := PackedByteArray()
	closed.resize(G * G)
	for cell in closed.size():
		if not st.hero_can_enter(cell):
			closed[cell] = 1
	# Даже если центр клетки свободен, на шаге к соседней можно задеть ствол.
	for n in st.nodes:
		if n.left > 0:
			_reserve(closed, n.pos, st.node_radius(n) + Defs.HERO_RADIUS)
			_reserve(_busy, n.pos, maxf(Defs.GATHER_REACH, st.node_radius(n)))
	var reached := _reachable(closed)
	for camp in Defs.CAMPS:
		_reserve(_busy, camp["at"], Defs.WORKER_CAMP_CLEAR)
	for base in Defs.BASES:
		_reserve(_busy, base["gate"], WorldMap.BELT_BASE)
	for item: Dictionary in st.map.decor:
		var model: String = item["model"]
		# Мельницы и руины — декор без клеток застройки. Оставляем запас
		# на габариты, в отличие от мелкой растительности без коллизий.
		if model == "mill":
			_reserve(_busy, item["pos"], 6.0)
		elif model.begins_with("ruin_") or model in ["tent", "campfire", "fence", "fence_jug", "haystack", "sack_pile", "trash_heap", "barrel", "crate", "signpost"]:
			_reserve(_busy, item["pos"], 3.0)
	for z in range(_bounds.position.y, _bounds.end.y):
		for x in range(_bounds.position.x, _bounds.end.x):
			var c := z * G + x
			# Под будущим домом можно пройти, но занимать его площадку нельзя.
			if reached[c] == 0 or st.map.cells[c] != WorldMap.OPEN or st.block[c] != 0 or st.bridge_at[c] != 0 or st.moat_at(c):
				_busy[c] = 1
			if _busy[c] == 0 and not _clear_ground(st.map, WorldMap.cell_center(c)):
				_busy[c] = 1


## Квадрат с запасом на весь радиус, включая края клеток.
static func _reserve(mask: PackedByteArray, p: Vector3, r: float) -> void:
	var lo := WorldMap.cell_of(p.x - r, p.z - r)
	var hi := WorldMap.cell_of(p.x + r, p.z + r)
	for z in range(lo / G, hi / G + 1):
		for x in range(lo % G, hi % G + 1):
			mask[z * G + x] = 1


## От места появления героя через дверь и ворота. Шаг по стороне клетки не режет углы.
static func _reachable(closed: PackedByteArray) -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(G * G)
	var start := WorldMap.cell_of(Defs.HERO_SPAWN.x, Defs.HERO_SPAWN.z)
	if closed[start]:
		return seen
	var queue := PackedInt32Array([start])
	seen[start] = 1
	var head := 0
	# Внешние клетки карты — непроходимая скала.
	while head < queue.size():
		var c := queue[head]
		head += 1
		for step: int in [-G, G, -1, 1]:
			var nxt := c + step
			if seen[nxt] == 0 and closed[nxt] == 0:
				seen[nxt] = 1
				queue.append(nxt)
	return seen


static func _clear_ground(map: WorldMap, p: Vector3) -> bool:
	if maxf(absf(p.x), absf(p.z)) - HALF_CELL < maxf(MOAT_EDGE, POST_EDGE):
		return false
	# Берег с тем же отступом, что у WorldMap._free_spot.
	if absf(p.z - WorldMap.river_z(p.x)) < 9.0:
		return false
	if WorldMap.on_base_lane(p.x, p.z, WorldMap.BELT_LANE + HALF_CELL * sqrt(2.0)) or map._on_enemy_lane(p.x, p.z):
		return false
	# Край полотна может заходить на клетку с чистым центром.
	for dx: float in [-HALF_CELL, HALF_CELL]:
		for dz: float in [-HALF_CELL, HALF_CELL]:
			if WorldMap.road_mask(p.x + dx, p.z + dz) > 0.0 or WorldMap.trail_mask(p.x + dx, p.z + dz) > 0.0:
				return false
	return true


## routes — множество номеров клеток путей и постов из проверяемых сценариев.
## Размер в клетках, допустим поворот на четверть оборота. Результат — сами поля
## в координатах сетки. grow(1) даёт участок вместе с обходом со всех сторон.
## Сначала заполняем ближние места. Это достижимое число, не оценка максимума.
func find(size: Vector2i, routes: Dictionary) -> Array[Rect2i]:
	var plots: Array[Rect2i] = []
	if size.x <= 0 or size.y <= 0:
		return plots
	var taken := _busy.duplicate()
	for c: int in routes:
		taken[c] = 1
	var candidates: Array[Rect2i] = []
	var outer := size + Vector2i(2, 2)
	_collect(outer, taken, candidates)
	if outer.x != outer.y:
		_collect(Vector2i(outer.y, outer.x), taken, candidates)
	candidates.sort_custom(_nearer)
	for area in candidates:
		if _free(area, taken):
			plots.append(area.grow(-1))
			for z in range(area.position.y, area.end.y):
				for x in range(area.position.x, area.end.x):
					taken[z * G + x] = 1
	return plots


func _collect(size: Vector2i, mask: PackedByteArray, out: Array[Rect2i]) -> void:
	for z in range(_bounds.position.y, _bounds.end.y - size.y + 1):
		for x in range(_bounds.position.x, _bounds.end.x - size.x + 1):
			var area := Rect2i(Vector2i(x, z), size)
			if _free(area, mask):
				out.append(area)


static func _nearer(a: Rect2i, b: Rect2i) -> bool:
	if _extent(a) != _extent(b):
		return _extent(a) < _extent(b)
	if a.position != b.position:
		return a.position < b.position
	return a.size.x < b.size.x


static func _extent(area: Rect2i) -> int:
	return maxi(G / 2 - mini(area.position.x, area.position.y), maxi(area.end.x, area.end.y) - G / 2)


static func _free(area: Rect2i, mask: PackedByteArray) -> bool:
	for z in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			if mask[z * G + x] != 0:
				return false
	return true
