class_name YardSites
extends RefCounted
## Дом до покупки — лишь подсказка. Даже чужие колья не занимают землю.
const KINDS := ["field_gun", "gun_platform", "workshop", "forge", "infirmary", "storehouse", "barracks_sword",
	"barracks_bow", "hut", "mage_tower", "barracks_musket"]
const STEP := [1, -1, Defs.GRID, -Defs.GRID]

var houses: Array[GameState.Struct] = []
var platforms: Array[GameState.Struct] = []
var _reasons := {}


## У пушки нет исходного участка на карте. Номер появится только после оплаты.
static func platform(id: int, point: Vector3, field := false) -> GameState.Struct:
	var s := GameState.Struct.new()
	s.id = id
	s.kind = "field_gun" if field else "gun_platform"
	s.built = id >= 0
	s.slot = s.built
	s.weapon = "field_cannon" if field else "yard_cannon"
	s.max_hp = Defs.STRUCT[s.kind].hp
	s.hp = s.max_hp if s.built else 0.0
	s.top = Defs.STRUCT[s.kind].top
	var center := WorldMap.cell_of(point.x, point.z)
	s.pos = WorldMap.cell_center(center)
	s.model_at = s.pos
	if field:
		s.cells.append(center)
		return s
	for z in range(-1, 2):
		for x in range(-1, 2):
			s.cells.append(center + z * Defs.GRID + x)
	return s


## Сдвигаем исходный участок целыми клетками, сохраняя смещение модели
## относительно центра. Для хижины заранее оставляем место на вырост.
static func snap(s: GameState.Struct, point: Vector3) -> Vector3:
	var mid := (WorldMap.cell_center(s.cells[0]) + WorldMap.cell_center(s.cells[-1])) * 0.5
	return s.pos + Vector3(point.x - mid.x, 0, point.z - mid.z).snapped(Vector3.ONE * Defs.CELL)


static func bounds(s: GameState.Struct, pos: Vector3) -> Rect2:
	var a := WorldMap.cell_center(s.cells[0]) + (pos - s.pos).snapped(Vector3.ONE * Defs.CELL)
	var size := Vector2(3 if s.cells.size() == 9 else 2, 3) * Defs.CELL
	if s.kind == "field_gun":
		size = Vector2.ONE * Defs.CELL
	var rect := Rect2(Vector2(a.x, a.z) - Vector2.ONE * Defs.CELL * 0.5, size)
	if s.kind == "hut":
		# У выросшей хижины западу соответствует последний добавленный столбец.
		rect.position.x -= Defs.CELL
		rect.size.x = 3 * Defs.CELL
	return rect


func in_yard(p: Vector3) -> bool:
	var d := maxf(absf(p.x), absf(p.z))
	return d >= Defs.KEEP + Defs.CELL * 0.5 and d < Defs.WALL - Defs.CELL * 0.5


func invalidate() -> void:
	_reasons.clear()


func reason(st: GameState, s: GameState.Struct, at: Vector3, check_enemies := true) -> String:
	if s.built or s.kind not in KINDS:
		return "Место уже закреплено"
	if not at.is_finite() or not st.inside_walls(at):
		return "Выбери место во дворе"
	var pos := snap(s, at)
	var key := Vector2i(s.id, WorldMap.cell_of(pos.x, pos.z))
	if not _reasons.has(key):
		_reasons[key] = _check(st, s, bounds(s, pos))
	# Неподвижным кольям бой не мешает. Перед покупкой проверяем живых врагов заново.
	if check_enemies and _reasons[key] == "":
		var area := bounds(s, pos)
		for e: GameState.Enemy in st.enemies.values():
			if e.alive and e.lift < s.top and area.grow(Defs.ENEMIES[e.kind].r).has_point(Vector2(e.pos.x, e.pos.z)):
				return "На площадке враг"
	return _reasons[key]


func _check(st: GameState, s: GameState.Struct, rect: Rect2) -> String:
	var edge := Defs.WALL - Defs.CELL * 0.5
	var keep := Defs.KEEP + Defs.CELL * 0.5
	if not Rect2(-edge, -edge, edge * 2, edge * 2).encloses(rect) or rect.intersects(Rect2(-keep, -keep, keep * 2, keep * 2)):
		return "Нужен участок между стенами"
	if rect.position.x < Defs.CELL and rect.end.x > -Defs.CELL:
		return "Оставь дорогу к воротам"
	if s.kind == "field_gun":
		var center := rect.get_center()
		if center.y > Defs.WALL - 2 * Defs.CELL:
			return "Оставь проход у стены"
		if center.y < Defs.WALL - Defs.FIELD_GATE_DEPTH or absf(center.x) > Defs.FIELD_GATE_SIDE:
			return "Выбери обочину у южных ворот"
	for p: Vector3 in Defs.CASTLE_TORCHES:
		if rect.has_point(Vector2(p.x, p.z)):
			return "Здесь стоит жаровня"
	for wall in st.structs:
		if st.is_stair_wall(wall):
			var foot := st.ladder_end(wall, false)
			var base := Vector2(wall.pos.x, wall.pos.z)
			var stairs := Rect2(base, Vector2(foot.x, foot.z) - base).abs()
			var pad := Vector2(Defs.STAIR_HALF, Defs.HERO_RADIUS) if foot.x == wall.pos.x else Vector2(Defs.HERO_RADIUS, Defs.STAIR_HALF)
			stairs = Rect2(stairs.position - pad, stairs.size + pad * 2.0)
			if rect.intersects(stairs):
				return "Оставь проход к лестнице"
		elif wall.kind == "gatetower":
			if rect.grow(Defs.HERO_RADIUS).has_point(Vector2(wall.pos.x, wall.pos.z - Defs.DISMOUNT_DISTANCE)):
				return "Здесь сходят с башни"
	var occupied: Array[Rect2] = [rect]
	for other in houses + platforms:
		if other == s or not other.built:
			continue
		var area := bounds(other, other.pos)
		if area.grow(Defs.CELL).intersects(rect):
			return "Занято · оставь проход между домами"
		occupied.append(area)
	return _passages(st, occupied)


## Считаем и руины, и расширение хижины уже построенными. Не должно
## появиться тупика без выхода к воротам даже после всех починок.
func _passages(st: GameState, occupied: Array[Rect2]) -> String:
	var free := PackedByteArray()
	free.resize(st.block.size())
	var edge := Defs.WALL - Defs.CELL
	var lo := WorldMap.cell_of(-edge, -edge)
	var hi := WorldMap.cell_of(edge, edge)
	var count := 0
	for z in range(lo / Defs.GRID, hi / Defs.GRID + 1):
		for x in range(lo % Defs.GRID, hi % Defs.GRID + 1):
			var cell := z * Defs.GRID + x
			var p := WorldMap.cell_center(cell)
			if maxf(absf(p.x), absf(p.z)) < Defs.KEEP + Defs.CELL * 0.5:
				continue
			var old := st.struct_at(cell)
			if not st.hero_can_enter(cell) or st.node_fit[cell] or (old != null and old.built):
				continue
			free[cell] = 1
			count += 1
	for area: Rect2 in occupied:
		var a := WorldMap.cell_of(area.position.x, area.position.y)
		for dz in int(area.size.y / Defs.CELL):
			for dx in int(area.size.x / Defs.CELL):
				var c := a + dx + dz * Defs.GRID
				if free[c] == 0:
					if area == occupied[0]:
						return "Нужна свободная земля"
					continue
				free[c] = 0
				count -= 1
	var start := WorldMap.cell_of(0, edge)
	if not free[start]:
		return "Нет прохода к воротам"
	var stack: Array[int] = [start]
	free[start] = 0
	while not stack.is_empty():
		var here: int = stack.pop_back()
		count -= 1
		for step: int in STEP:
			var c := here + step
			if free[c]:
				free[c] = 0
				stack.append(c)
	return "" if count == 0 else "Нельзя отрезать часть двора"


## Единственное новое поле события — сдвиг от исходной сетки карты.
## Порядок событий снимка произвольный: чужую уже занятую клетку не чистим.
func place(st: GameState, s: GameState.Struct, shift: int) -> void:
	var original: Dictionary = st.map.structs[s.id]
	var cells: PackedInt32Array = original.cells
	if s.cells[0] == cells[0] + shift and (s.kind != "hut" or s.tier >= 2 or s.cells.size() == cells.size()):
		return
	for c in s.cells:
		if st.block[c] == s.id + 1:
			st.block[c] = 0
	st.depots.refresh(st, s.cells)
	s.pos = original.pos + (WorldMap.cell_center(cells[0] + shift) - WorldMap.cell_center(cells[0]))
	s.model_at = s.pos
	s.cells = cells.duplicate()
	for i in s.cells.size():
		s.cells[i] += shift
		if s.built or st.block[s.cells[i]] == 0:
			st.block[s.cells[i]] = s.id + 1
