class_name WorldMap
extends RefCounted
## Карта: рельеф, река, дороги, расстановка замка, ресурсов и украшений.
## Строится из одного числа-зерна, поэтому у сервера и у клиента получается одинаковой.

const OPEN := 0
const WATER := 1
const ROCK := 2
const FORD := 3

const N := 385                 # отсчётов высоты по стороне (шаг 1 м, от -HALF до HALF)
const WATER_Y := -0.78
const BRIDGE_X := [-30.0, 36.0]
const FORD_X := 78.0

const ROADS := [
	[Vector2(0, 28), Vector2(0, 50), Vector2(0, 150)],     # южная дорога уходит за поле по гребню
	[Vector2(0, 44), Vector2(-40, 44), Vector2(-70, 20), Vector2(-90, 10)],
	[Vector2(0, 44), Vector2(42, 44), Vector2(70, 30), Vector2(90, 24)],
	[Vector2(-40, 44), Vector2(-46, 0), Vector2(-34, -40), Vector2(-30, -52), Vector2(-30, -72), Vector2(-28, -90)],
	[Vector2(42, 44), Vector2(48, 0), Vector2(38, -40), Vector2(36, -52), Vector2(36, -72), Vector2(40, -90)],
]
const EXTRA_CONIFERS := ["tree_pine_high", "tree_fir_a", "tree_fir_b", "tree_spruce_a", "tree_spruce_b"]
const LARGE_OAKS := ["tree_oak_old", "tree_oak_grand"]
const CONIFERS := ["tree_pine_a", "tree_pine_b", "tree_pine_c", "tree_pine_bent"] + EXTRA_CONIFERS
const BROADLEAVES := ["tree_oak_a", "tree_oak_b", "tree_oak_c", "tree_birch", "tree_willow", "tree_apple"] + LARGE_OAKS
const FORESTS := [
	{"at": Vector2(-50, 62), "r": 24.0, "n": 70, "kinds": ["tree_oak_a", "tree_oak_b", "tree_birch", "tree_oak_c"]},
	{"at": Vector2(54, 66), "r": 18.0, "n": 44, "kinds": ["tree_oak_a", "tree_birch", "tree_oak_b", "tree_oak_c"]},
	{"at": Vector2(-72, -22), "r": 21.0, "n": 60, "kinds": ["tree_pine_a", "tree_pine_b", "tree_pine_c"]},
	{"at": Vector2(72, -22), "r": 18.0, "n": 46, "kinds": ["tree_pine_a", "tree_oak_a", "tree_pine_b", "tree_pine_c"]},
	{"at": Vector2(-6, -82), "r": 22.0, "n": 64, "kinds": ["tree_pine_a", "tree_pine_b"]},
	{"at": Vector2(-70, -68), "r": 14.0, "n": 22, "kinds": ["tree_dead", "tree_pine_b"]},
	{"at": Vector2(74, 58), "r": 14.0, "n": 20, "kinds": ["tree_dead", "tree_oak_b"]},
]
const STONE_SITES := [
	{"at": Vector2(-62, 6), "n": 6, "kind": "stone"},
	{"at": Vector2(30, 60), "n": 3, "kind": "stone"},
	{"at": Vector2(60, -40), "n": 3, "kind": "stone"},
	{"at": Vector2(56, -78), "n": 6, "kind": "iron"},
	{"at": Vector2(-78, 54), "n": 2, "kind": "iron"},
	{"at": Vector2(-66, -78), "n": 3, "kind": "crystal"},
	{"at": Vector2(76, 56), "n": 3, "kind": "crystal"},
]
# места под дозорные вышки — по центрам клеток, чтобы преграда совпадала с моделью
const OUTPOSTS := [Vector2(1, 59), Vector2(-47, 41), Vector2(49, 41), Vector2(-39, -45), Vector2(43, -45)]
# На развилке, у боковых дорог к северу и ближе к стенам вместо подходов к мостам.
# Дороги уже свободны от залежей и построек. Не меняем _taken и посев леса.
const OUTPOST_ALTS := [Vector2(-9, 43), Vector2(-43, 21), Vector2(45, 21), Vector2(-39, -23), Vector2(43, -23)]
# Дальний пояс: от старого квадрата до гор. Густота мелочи та же, что в старом поле,
# залежи здесь — награда за дальний поход днём.
const BELT_FROM := 86.0
const BELT_EDGE := 14.0        # от края поля; горы начинаются за 11 м
const BELT_LANE := 10.0        # полоса от ворот базы к замку остаётся пустой
const BELT_BASE := 24.0        # у палаток, склада и укрытия базы пусто
const BELT_LOOSE := {"tree": 230, "rock": 300, "bush": 500}
const BELT_FORESTS := [
	{"at": Vector2(-125, -60), "r": 22.0, "n": 60, "kinds": ["tree_pine_a", "tree_pine_b", "tree_pine_c"]},
	{"at": Vector2(105, -100), "r": 20.0, "n": 50, "kinds": ["tree_pine_a", "tree_pine_b", "tree_oak_a", "tree_pine_c"]},
	{"at": Vector2(-105, 100), "r": 22.0, "n": 60, "kinds": ["tree_oak_a", "tree_oak_b", "tree_birch", "tree_oak_c"]},
	{"at": Vector2(130, 25), "r": 18.0, "n": 44, "kinds": ["tree_oak_a", "tree_birch", "tree_oak_b", "tree_oak_c"]},
	{"at": Vector2(15, 125), "r": 16.0, "n": 36, "kinds": ["tree_oak_b", "tree_birch", "tree_oak_c"]},
	{"at": Vector2(-160, -135), "r": 16.0, "n": 36, "kinds": ["tree_pine_b", "tree_dead", "tree_pine_c"]},
	{"at": Vector2(150, -140), "r": 18.0, "n": 44, "kinds": ["tree_pine_a", "tree_pine_b", "tree_pine_c"]},
	{"at": Vector2(-60, -130), "r": 18.0, "n": 44, "kinds": ["tree_dead", "tree_pine_b", "tree_pine_c"]},
]
const BELT_SITES := [
	{"at": Vector2(-115, -115), "n": 5, "kind": "stone"},
	{"at": Vector2(120, 105), "n": 5, "kind": "stone"},
	{"at": Vector2(-150, 120), "n": 5, "kind": "stone"},
	{"at": Vector2(110, -125), "n": 5, "kind": "stone"},
	{"at": Vector2(-150, -95), "n": 3, "kind": "iron"},
	{"at": Vector2(160, 55), "n": 3, "kind": "iron"},
	{"at": Vector2(95, 155), "n": 3, "kind": "iron"},
	{"at": Vector2(-55, 160), "n": 3, "kind": "iron"},
	{"at": Vector2(-125, -155), "n": 3, "kind": "crystal"},
	{"at": Vector2(140, 150), "n": 3, "kind": "crystal"},
]
# Хутора дальнего пояса: двор с двумя-тремя домиками и утварью. Домики — укрытия,
# герой разбирает их на дерево и камень. Ставятся последними в поясе, чтобы не
# сдвинуть залежи и рощи; место им выбирает тот же генератор, что мелочи пояса.
const HOMESTEADS := 4
# Овраги пояса: вытянутые понижения с плавными берегами. Константные, как дороги:
# у сервера и клиента совпадают без зерна. Места выбраны вдали от дорог, полос
# от ворот баз, реки и стоянок; проходимость клеток от высот не зависит.
const RAVINES := [
	{"a": Vector2(120, 95), "b": Vector2(150, 60), "w": 7.0, "depth": 3.0},
	{"a": Vector2(-160, -40), "b": Vector2(-115, -85), "w": 7.0, "depth": 3.0},
	{"a": Vector2(100, -120), "b": Vector2(150, -150), "w": 7.0, "depth": 3.0},
]
# Мягкая добавка холмов в поясе, м. Свой шум _n3: общий остаётся как был,
# старое поле и расстановка в нём не меняются.
const BELT_RISE := 1.2
# Тропинки в поясе: только окраска земли, на проходимость и расстановку не влияют
# (расстановка их просто обходит, как дороги). Константные, как ROADS.
const TRAILS := [
	[Vector2(0, 100), Vector2(25, 115), Vector2(55, 110), Vector2(85, 95), Vector2(100, 70)],
	[Vector2(-90, 20), Vector2(-110, 40), Vector2(-135, 55), Vector2(-150, 90)],
	[Vector2(-20, -95), Vector2(-45, -110), Vector2(-80, -115), Vector2(-105, -105)],
]

var seed_value := 1
var heights := PackedFloat32Array()
var dug := PackedFloat32Array()   # сколько земли вынуто взрывами против исходной высоты, м; меняется теми же событиями, что heights
var deep_cells := 0               # клеток, где воронка глубже порога проходимости; 0 — можно не проверять воронки на каждой клетке
var crater_cost: Dictionary[int, int] = {}  # только задетые клетки, -1 — непроходимая
var crater_revision := 0
var deep_revision := 0
var cells := PackedByteArray()
var structs: Array = []
var nodes: Array = []
var decor: Array = []

var _n1 := FastNoiseLite.new()
var _n2 := FastNoiseLite.new()
var _n3 := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _taken: Array[Vector3] = []     # занятые круги: x, z, радиус
# Те же круги по квадратам 8 м. Перебор всего _taken на тысячу узлов пояса растянул бы постройку карты.
var _belt_grid := {}
var _belt_on := false
var _berry_pools: Array[PackedInt32Array] = []


func _init(p_seed: int = 1) -> void:
	seed_value = p_seed
	_rng.seed = p_seed
	_n1.seed = p_seed
	_n1.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n1.frequency = 0.035
	_n2.seed = p_seed + 7
	_n2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n2.frequency = 0.009
	_n3.seed = p_seed + 13
	_n3.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n3.frequency = 0.02
	_build_heights()
	_build_cells()
	_build_castle()
	_build_sites()
	_build_forests()
	_build_decor()
	_build_nest()
	_reserve_fields()
	# Пашня не занимает клеток в block. Ставим последней, сохраняя номера остальных строений.
	for p: Vector2 in Defs.FARM_CENTERS:
		_add("farm", Vector3(p.x, height(p.x, p.y), p.y), 0.0, PackedInt32Array(), {"blocks": false})

	_build_thin_trees()
	_terraces()
	_belt_on = false
	_belt_grid.clear()


# ---------- рельеф ----------


## Сначала сеем лес и ставим хутора. Затем ищем свободные кромки,
## чтобы скалы не сдвигали добычу и лагеря на карте с прежним зерном.
const SHELVES := [
	Vector2i(-22, 76), Vector2i(46, 94), Vector2i(98, 40),
	Vector2i(-100, 68), Vector2i(-92, -10), Vector2i(98, -32),
	Vector2i(82, 120), Vector2i(-100, 156), Vector2i(-46, 150),
	Vector2i(-144, 102), Vector2i(148, 118), Vector2i(152, -96),
	Vector2i(-106, -108), Vector2i(74, -108), Vector2i(52, -146),
	Vector2i(-102, -150), Vector2i(132, -148),
]
var cliffs := PackedVector3Array()
var _rise := PackedFloat32Array()


func _terraces() -> void:
	_rise.resize(N * N)
	var busy := PackedByteArray()
	busy.resize(cells.size())
	for n: Dictionary in nodes:
		var p: Vector3 = n.pos
		busy[cell_of(p.x, p.z)] = 1
	# Ступени выходят на юг, пологие скаты остаются по бокам и с севера.
	for spot: Vector2i in SHELVES:
		for i in 18:
			var shift := 0 if i == 0 else (i + 1) / 2 * (1 if i % 2 == 0 else -1)
			var x := spot.x + (i % 3 - 1) * 2
			var z := spot.y + shift * 2
			if _cliff_free(x, z, busy):
				_raise_cliff(x, z)
				break
	# Два высоких берега между переправами. У мостов, на броде и у уреза
	# вода встречается со старым грунтом на прежней отметке.
	for bank: Vector2i in [Vector2i(0, -1), Vector2i(-92, 1), Vector2i(114, -1)]:
		for x in range(bank.x - 19, bank.x + 20):
			var center := river_z(x)
			var lift := 5.7 * (1.0 - smoothstep(5, 19, absf(x - bank.x)))
			for z in range(floori(center) - 29, ceili(center) + 30):
				var offset := (z - center) * bank.y
				if offset > 6.6:
					_rise[_vi(x, z)] += lift * smoothstep(6.6, 12.0, offset) * (1.0 - smoothstep(14.0, 29.0, offset))
	for i in heights.size():
		heights[i] += _rise[i]
	for group: Array in [nodes, decor]:
		for entry: Dictionary in group:
			var p: Vector3 = entry.pos
			if maxf(absf(p.x), absf(p.z)) >= Defs.HALF:
				continue
			if absf(p.z - river_z(p.x)) < 6.6:
				continue
			var x := floori(p.x)
			var z := floori(p.z)
			var k := _vi(x, z)
			var offset := lerpf(lerpf(_rise[k], _rise[k + 1], p.x - x),
				lerpf(_rise[k + N], _rise[k + N + 1], p.x - x), p.z - z)
			if offset > 0.0:
				entry.pos = p + Vector3.UP * offset


static func _vi(x: int, z: int) -> int:
	return (z + int(Defs.HALF)) * N + x + int(Defs.HALF)


func _cliff_free(x: int, z: int, busy: PackedByteArray) -> bool:
	for c: Vector3 in cliffs:
		if absf(c.x - x) < 38.0 and absf(c.z - z) < 30.0:
			return false
	for dx in range(-15, 16, 2):
		if road_mask(x + dx, z - 1) > 0.0 or on_base_lane(x + dx, z - 1, 6.0):
			return false
		if absf(z - 12.0 - river_z(x + dx)) < 27.0:
			return false
		var cell := cell_of(x + dx, z - 1)
		if busy[cell] or busy[cell - Defs.GRID] or busy[cell + Defs.GRID]:
			return false
	for s: Dictionary in structs:
		var p: Vector3 = s.pos
		if absf(p.x - x) < 24.0 and p.z > z - 30 and p.z < z + 6:
			return false
	return true


func _raise_cliff(x: int, z: int) -> void:
	var lift := 5.3 + float(hash([x, z, seed_value]) % 20) * 0.1
	cliffs.append(Vector3(x, lift, z))
	for dx in range(-12, 12, 2):
		cells[cell_of(x + dx + 1, z - 1)] = ROCK
	for dx in range(-18, 19):
		var crest := 1.0 - smoothstep(5.0, 18.0, absf(dx))
		var rise := crest * (lift + _n1.get_noise_2d(x + 3.0 * dx, z) * 0.95)
		for dz in range(-24, 1):
			var lip := 0.46 + 0.22 * sin(dx * 0.88 + z) if dz == -1 else 1.0
			if dz == 0:
				lip = 0.0
			_rise[_vi(x + dx, z + dz)] += rise * lip * smoothstep(-24, -5, dz)

static func river_z(x: float) -> float:
	return -62.0 + 6.0 * sin(x * 0.045) + 3.0 * sin(x * 0.11 + 1.3)


static func road_mask(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := 1e9
	for road in ROADS:
		for i in range(road.size() - 1):
			var a: Vector2 = road[i]
			var b: Vector2 = road[i + 1]
			var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
			best = minf(best, p.distance_to(a + (b - a) * t))
	return 1.0 - smoothstep(1.8, 4.6, best)


## Тропинка уже дороги: узкая протоптанная полоса. Только для окраски земли
## и обхода при расстановке: рельеф и проходимость она не меняет.
static func trail_mask(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := 1e9
	for trail in TRAILS:
		for i in range(trail.size() - 1):
			var a: Vector2 = trail[i]
			var b: Vector2 = trail[i + 1]
			var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
			best = minf(best, p.distance_to(a + (b - a) * t))
	return 1.0 - smoothstep(0.7, 2.0, best)


## Расстояние до ближайшей прямой от ворот базы к замку. Для мягких масок рельефа:
## bool-версии (on_base_lane) хватает расстановке, а холмам нужен плавный край.
static func _lane_dist(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := 1e9
	for raw in Defs.BASES:
		var base: Dictionary = raw
		var gate: Vector3 = base["gate"]
		var a := Vector2(gate.x, gate.z)
		var t := clampf(p.dot(a) / a.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a * t))
	return best


## Глубина оврагов в точке: максимум по константным вытянутым понижениям с плавными берегами.
static func _ravine(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var deep := 0.0
	for raw in RAVINES:
		var r: Dictionary = raw
		var a: Vector2 = r["a"]
		var b: Vector2 = r["b"]
		var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
		var d := p.distance_to(a + (b - a) * t)
		var w := float(r["w"])
		deep = maxf(deep, float(r["depth"]) * (1.0 - smoothstep(w * 0.35, w, d)))
	return deep


func _raw_height(x: float, z: float) -> float:
	var h := _n1.get_noise_2d(x, z) * 2.0 + _n2.get_noise_2d(x, z) * 5.5
	var r := Vector2(x, z).length()
	h = lerpf(0.0, h, smoothstep(33.0, 60.0, r))
	var road := road_mask(x, z)
	h = lerpf(h, h * 0.55, road)
	var rz := river_z(x)
	var dr := absf(z - rz)
	# Берега выше воды: иначе низины у реки уходят под гладь, а ходить по ним можно — получается «озеро», по дну которого бегают.
	h = maxf(h, lerpf(0.3, -40.0, smoothstep(34.0, 46.0, dr)))
	h = lerpf(-1.75, h, smoothstep(3.6, 11.0, dr))
	for bx in BRIDGE_X:
		var w: float = (1.0 - smoothstep(3.0, 6.0, absf(x - bx))) * (1.0 - smoothstep(10.0, 17.0, dr))
		if w > 0.0:
			var target := lerpf(-1.75, 0.5, smoothstep(4.6, 6.2, dr))
			h = lerpf(h, target, w)
	var ford := (1.0 - smoothstep(3.5, 7.0, absf(x - FORD_X))) * (1.0 - smoothstep(6.0, 12.0, dr))
	if ford > 0.0:
		h = lerpf(h, -0.62 + 0.25 * smoothstep(3.0, 9.0, dr), ford)
	# Дальний пояс холмится заметнее старого поля и изрезан оврагами. Добавка гаснет
	# у дорог, полос от ворот баз и берегов реки: пути волн и работяг не ломаются.
	# К горам сходит на нет, чтобы не спорить с их гребнем.
	var far := maxf(absf(x), absf(z))
	var belt := smoothstep(BELT_FROM, BELT_FROM + 16.0, far) * (1.0 - smoothstep(Defs.HALF - 22.0, Defs.HALF - 11.0, far))
	if belt > 0.0:
		var open := (1.0 - road) * smoothstep(4.0, 10.0, _lane_dist(x, z)) * smoothstep(8.0, 16.0, dr)
		# На дне оврага общий шум приглушён: иначе случайный холм заливал бы ложе,
		# и овраг читался бы только на ровных зёрнах.
		var rav := _ravine(x, z)
		var calm := 1.0 - 0.7 * clampf(rav / 3.0, 0.0, 1.0)
		h += (_n3.get_noise_2d(x, z) * BELT_RISE * calm - rav) * belt * open
	# Горы по северному, западному и восточному краю. Тот же зазор, что был у 85…96 м
	# при половине 96 м: начинаются за 11 м до края и доходят до него.
	var far_side := maxf(absf(x), -z)
	var rim := smoothstep(Defs.HALF - 11.0, Defs.HALF, far_side) * 15.0
	# За полем горы растут дальше. Туда не дойти, это задник, чтобы за границей не было пустоты.
	rim += smoothstep(0.0, 70.0, far_side - Defs.HALF) * (14.0 + 10.0 * _n2.get_noise_2d(x * 1.7 + 300.0, z * 1.7))
	h += rim * smoothstep(5.0, 16.0, dr)      # река проходит сквозь горы, а не взбирается на них
	# С юга поле обрывается в долину. Камера смотрит с юга, и гора на этом краю закрывала бы героя.
	# Дорога идёт дальше по гребню. Зазор тот же, что у 87…97 м при половине 96 м.
	var drop := smoothstep(Defs.HALF - 9.0, Defs.HALF + 1.0, z) * (1.0 - road)
	h = lerpf(h, -16.0 + h * 0.4, drop)
	# Восстановление после засыпки воронки должно вернуть и уступ.
	if not _rise.is_empty() and absf(x) <= Defs.HALF and absf(z) <= Defs.HALF:
		h += _rise[_vi(roundi(x), roundi(z))]
	return h


func _build_heights() -> void:
	heights.resize(N * N)
	dug.resize(N * N)
	for iz in N:
		for ix in N:
			heights[iz * N + ix] = _raw_height(ix - Defs.HALF, iz - Defs.HALF)


func height(x: float, z: float) -> float:
	var fx := clampf(x + Defs.HALF, 0.0, N - 1.001)
	var fz := clampf(z + Defs.HALF, 0.0, N - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * N + ix
	var a := lerpf(heights[i], heights[i + 1], tx)
	var b := lerpf(heights[i + N], heights[i + N + 1], tx)
	return lerpf(a, b, tz)


## Высота в любой точке, в том числе за игровым полем (там земля нужна только для вида).
func height_any(x: float, z: float) -> float:
	if maxf(absf(x), absf(z)) <= Defs.HALF:
		return height(x, z)
	return _raw_height(x, z)


## Воронка: опускает землю в круге и поднимает валик по краю. Возвращает затронутый прямоугольник.
func dig(x: float, z: float, radius: float, depth: float) -> Rect2i:
	var x0 := maxi(int(floor(x + Defs.HALF - radius - 1.5)), 0)
	var x1 := mini(int(ceil(x + Defs.HALF + radius + 1.5)), N - 1)
	var z0 := maxi(int(floor(z + Defs.HALF - radius - 1.5)), 0)
	var z1 := mini(int(ceil(z + Defs.HALF + radius + 1.5)), N - 1)
	for iz in range(z0, z1 + 1):
		for ix in range(x0, x1 + 1):
			var d := Vector2(ix - Defs.HALF - x, iz - Defs.HALF - z).length() / radius
			if d < 1.45:
				var bowl := -depth * (1.0 - smoothstep(0.0, 1.0, d))
				var rim := depth * 0.32 * exp(-pow((d - 1.05) / 0.22, 2.0))
				var i := iz * N + ix
				heights[i] += bowl + rim
				# Глубина мерится от исходной земли: валик выше неё вынутым не считается.
				dug[i] = maxf(0.0, _raw_height(ix - Defs.HALF, iz - Defs.HALF) - heights[i])
	_update_craters(x0, z0, x1, z1)
	return Rect2i(x0, z0, x1 - x0, z1 - z0)


## Засыпка: поднимает землю в круге, но не выше исходной высоты. Тем же событием, что dig, с depth < 0.
func fill(x: float, z: float, radius: float, amount: float) -> Rect2i:
	var x0 := maxi(int(floor(x + Defs.HALF - radius)), 0)
	var x1 := mini(int(ceil(x + Defs.HALF + radius)), N - 1)
	var z0 := maxi(int(floor(z + Defs.HALF - radius)), 0)
	var z1 := mini(int(ceil(z + Defs.HALF + radius)), N - 1)
	for iz in range(z0, z1 + 1):
		for ix in range(x0, x1 + 1):
			var d := Vector2(ix - Defs.HALF - x, iz - Defs.HALF - z).length() / radius
			if d >= 1.0:
				continue
			var i := iz * N + ix
			if dug[i] <= 0.0:
				continue
			var raw := _raw_height(ix - Defs.HALF, iz - Defs.HALF)
			heights[i] = minf(raw, heights[i] + amount * (1.0 - d * d))
			dug[i] = maxf(0.0, raw - heights[i])
	_update_craters(x0, z0, x1, z1)
	return Rect2i(x0, z0, x1 - x0, z1 - z0)


## Пересчитываем только затронутые клетки. На стыке четырёх клеток малая
## воронка может не задеть ни одного центра. Для обхода учитываем ещё края
## и углы, для запрета прохода важна по-прежнему только глубина в центре.
func _update_craters(x0: int, z0: int, x1: int, z1: int) -> void:
	var g := Defs.GRID
	for cz in range(maxi(0, (z0 - 1) / 2), mini(g, z1 / 2 + 1)):
		for cx in range(maxi(0, (x0 - 1) / 2), mini(g, x1 / 2 + 1)):
			var cell := cz * g + cx
			var i := (cz * 2 + 1) * N + cx * 2 + 1
			var sum := 0.0
			for row in range(i - N, i + N + 1, N):
				sum += dug[row - 1] + dug[row] + dug[row + 1]
			var cost := Defs.CRATER_PEN if sum >= 9.0 * Defs.CRATER_AVOID else 0
			if dug[i] >= Defs.CRATER_DEEP:
				cost = -1
			var old: int = crater_cost.get(cell, 0)
			if cost == old:
				continue
			if cost < 0 or old < 0:
				deep_cells += 1 if cost < 0 else -1
				deep_revision += 1
			if cost == 0:
				crater_cost.erase(cell)
			else:
				crater_cost[cell] = cost
			crater_revision += 1


## Глубина вмятины в точке по ближайшему отсчёту. Шаг отсчётов метр, точнее и не надо.
func dug_at(x: float, z: float) -> float:
	var ix := clampi(int(roundf(x + Defs.HALF)), 0, N - 1)
	var iz := clampi(int(roundf(z + Defs.HALF)), 0, N - 1)
	return dug[iz * N + ix]


## Для короткого шага нужен тот же плавный склон, что у земли. Глубина от
## исходной поверхности отделяет подъём из воронки от обычных холмов.
func crater_depth(x: float, z: float) -> float:
	var fx := clampf(x + Defs.HALF, 0.0, N - 1.001)
	var fz := clampf(z + Defs.HALF, 0.0, N - 1.001)
	var i := int(fz) * N + int(fx)
	var a := lerpf(dug[i], dug[i + 1], fx - int(fx))
	var b := lerpf(dug[i + N], dug[i + N + 1], fx - int(fx))
	return lerpf(a, b, fz - int(fz))


## Глубокая воронка — преграда: глубина в центре клетки за порогом. Центры клеток на нечётных
## координатах, там ровно отсчёт высоты. Без Vector3 и roundf: зовут на каждой клетке поля.
func crater_blocks(cell: int) -> bool:
	if cell < 0 or cell >= Defs.GRID * Defs.GRID:
		return false
	var ix := (cell % Defs.GRID) * 2 + 1
	var iz := int(cell / Defs.GRID) * 2 + 1
	return dug[iz * N + ix] >= Defs.CRATER_DEEP


# ---------- сетка ----------

static func cell_of(x: float, z: float) -> int:
	var cx := clampi(int(floor((x + Defs.HALF) / Defs.CELL)), 0, Defs.GRID - 1)
	var cz := clampi(int(floor((z + Defs.HALF) / Defs.CELL)), 0, Defs.GRID - 1)
	return cz * Defs.GRID + cx


static func cell_center(cell: int) -> Vector3:
	var cx := cell % Defs.GRID
	var cz := cell / Defs.GRID
	return Vector3((cx + 0.5) * Defs.CELL - Defs.HALF, 0.0, (cz + 0.5) * Defs.CELL - Defs.HALF)


func _build_cells() -> void:
	cells.resize(Defs.GRID * Defs.GRID)
	for cell in cells.size():
		var p := cell_center(cell)
		var kind := OPEN
		if absf(p.z - river_z(p.x)) < 6.6:      # столько же, сколько видно воды: раньше по мелководью у берега ходили
			kind = FORD if absf(p.x - FORD_X) < 4.0 else WATER
		# 8 м до края, как раньше 88 м при половине 96 м. Пояс до этой линии — земля.
		if maxf(absf(p.x), absf(p.z)) > Defs.HALF - 8.0:
			kind = ROCK
		cells[cell] = kind


func _cells_rect(x0: float, x1: float, z0: float, z1: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x := x0 + 1.0
	while x < x1:
		var z := z0 + 1.0
		while z < z1:
			out.append(cell_of(x, z))
			z += Defs.CELL
		x += Defs.CELL
	return out


# ---------- замок ----------

func _add(kind: String, pos: Vector3, yaw: float, cell_list: PackedInt32Array, extra: Dictionary = {}) -> Dictionary:
	var info: Dictionary = Defs.STRUCT.get(kind, {})
	var item := {
		"kind": kind, "pos": pos, "yaw": yaw, "cells": cell_list,
		"hp": float(info.get("hp", 0.0)), "built": true, "weapon": "", "slot": false, "top": float(info.get("top", 0.0)), "blocks": true,
	}
	item.merge(extra, true)
	structs.append(item)
	return item


func _build_castle() -> void:
	var w := Defs.WALL
	var k := Defs.KEEP
	_taken.append(Vector3(0, 0, 37))
	# наружная стена: 11 сегментов на сторону, на юге середину занимает надвратная башня
	for i in 11:
		var c := -20.0 + i * 4.0
		_add("wall", Vector3(c, 0, -w), 0.0, _cells_rect(c - 2, c + 2, -w - 1, -w + 1))
		_add("wall", Vector3(w, 0, c), -PI / 2, _cells_rect(w - 1, w + 1, c - 2, c + 2))
		_add("wall", Vector3(-w, 0, c), PI / 2, _cells_rect(-w - 1, -w + 1, c - 2, c + 2))
		if absf(c) > 6.0:
			_add("wall", Vector3(c, 0, w), PI, _cells_rect(c - 2, c + 2, w - 1, w + 1))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add("tower", Vector3(sx * w, 0, sz * w), atan2(-sx, -sz), _cells_rect(sx * w - 3, sx * w + 3, sz * w - 3, sz * w + 3), {"slot": true, "top": Defs.TOWER_TOP})
	_add("gatetower", Vector3(-4, 0, w), PI, _cells_rect(-6, -2, w - 1, w + 1), {"slot": true, "top": Defs.GATE_TOWER_TOP, "weapon": "ballista", "model": "gatehouse", "model_at": Vector3(0, 0, w)})
	_add("gatetower", Vector3(4, 0, w), PI, _cells_rect(2, 6, w - 1, w + 1), {"slot": true, "top": Defs.GATE_TOWER_TOP, "weapon": "catapult", "model": ""})
	_add("gate", Vector3(0, 0, w), PI, _cells_rect(-2, 2, w - 1, w + 1))
	# цитадель
	for i in 5:
		var c := -8.0 + i * 4.0
		_add("cwall", Vector3(c, 0, -k), 0.0, _cells_rect(c - 2, c + 2, -k - 1, -k + 1))
		_add("cwall", Vector3(k, 0, c), -PI / 2, _cells_rect(k - 1, k + 1, c - 2, c + 2))
		_add("cwall", Vector3(-k, 0, c), PI / 2, _cells_rect(-k - 1, -k + 1, c - 2, c + 2))
		if i != 2:
			_add("cwall", Vector3(c, 0, k), PI, _cells_rect(c - 2, c + 2, k - 1, k + 1))
	_add("cdoor", Vector3(0, 0, k), PI, _cells_rect(-2, 2, k - 1, k + 1))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add("turret", Vector3(sx * k, 0, sz * k), 0.0, _cells_rect(sx * k - 1, sx * k + 1, sz * k - 1, sz * k + 1))
	_add("keep", Vector3(0, 0, -6.6), PI, _cells_rect(-4, 4, -10, -4))
	_add("sanctuary", Defs.SANCTUARY, 0.0, _cells_rect(-2, 2, 0, 4))
	# места под постройки во дворе
	var pads := {"workshop": Vector3(-17, 0, 17), "forge": Vector3(17, 0, 17), "infirmary": Vector3(-17, 0, -17), "storehouse": Vector3(17, 0, -17)}
	for kind in pads:
		var p: Vector3 = pads[kind]
		_add(kind, p, PI, _cells_rect(p.x - 3, p.x + 3, p.z - 3, p.z + 3), {"built": false, "blocks": false})
	# Казармы уже участка 6×6: мечники 4.6 м, лучники 4.4 м. Две клетки по ширине,
	# центр на стыке клеток и на метр к наружной стене — тогда и у стены, и у цитадели
	# свободно по 4 м, а не одна клетка. По глубине дом несимметричен, поэтому центр
	# сдвинут к фасаду на доли метра: закрытые 6 м выступают за модель не больше 0.5 м.
	var sword := Vector3(-18.0, 0.0, -0.55)
	_add("barracks_sword", sword, PI, _cells_rect(-20.0, -16.0, -4.0, 2.0), {"built": false, "blocks": false})
	var bow := Vector3(18.0, 0.0, -0.7)
	_add("barracks_bow", bow, PI, _cells_rect(16.0, 20.0, -4.0, 2.0), {"built": false, "blocks": false})
	# Хижина 4.5×5.3 м. В ширину две клетки и сдвиг на восток: до лазарета 4 м, не одна клетка.
	# В глубину три клетки вплотную к северной стене — в коридоре 12 м два прохода по 4 м
	# рядом с домом 5.3 м не помещаются. Створ северных ворот (x≈0) остаётся восточнее.
	# Центр из-за этого в 3 м от стены: круг подготовки 4.5 м заходит под неё.
	# После улучшения GameState._widen_hut добавляет клетку к западу. Восточный край
	# и глубина к стене остаются этими: створ ворот и проход вдоль стены не занимаем.
	var hut := Vector3(-7.85, 0.0, -20.95)
	_add("hut", hut, PI, _cells_rect(-10.0, -6.0, -24.0, -18.0), {"built": false, "blocks": false})
	# Башня магов 3.3×4.1 м — тот же приём, что у хижины, только с востока от северных ворот.
	# Две клетки в ширину, три вплотную к северной стене: створ ворот (x≈0) западнее,
	# до склада с востока четыре метра, до цитадели с юга шесть. Дорога к камню души
	# идёт по оси x≈0 и не пересекает участок.
	var mage_tower := Vector3(8.0, 0.0, -21.0)
	_add("mage_tower", mage_tower, PI, _cells_rect(6.0, 10.0, -24.0, -18.0), {"built": false, "blocks": false})
	# Южный двор, вплотную к южной стене цитадели, восточнее дороги к камню души.
	# Северный угол 6..10, −24..−18 занят башней магов. До воротной оси 4 м, до кузницы 4 м,
	# к цитадели вплотную, до наружной стены 6 м. Створ северных ворот эта площадка не задевает.
	var musket := Vector3(8.0, 0.0, 15.4)
	_add("barracks_musket", musket, PI, _cells_rect(6.0, 10.0, 12.0, 18.0), {"built": false, "blocks": false})
	# мосты и места под дозорные вышки
	for bx in BRIDGE_X:
		var bz := river_z(bx)
		_add("bridge", Vector3(bx, 0.0, bz), 0.0, _cells_rect(bx - 2, bx + 2, bz - 8, bz + 8), {"blocks": false})
		_taken.append(Vector3(bx, bz, 9))
	for i in OUTPOSTS.size():
		var p2: Vector2 = OUTPOSTS[i]
		var alt: Vector2 = OUTPOST_ALTS[i]
		var pos := Vector3(p2.x, height(p2.x, p2.y), p2.y)
		var tower := _add("watchtower", pos, 0.0, _cells_rect(p2.x - 1, p2.x + 1, p2.y - 1, p2.y + 1), {"built": false, "blocks": false})
		tower["watch_alt"] = Vector3(alt.x, height(alt.x, alt.y), alt.y)
		_taken.append(Vector3(p2.x, p2.y, 5))
	for s in Defs.SPAWNS:
		_taken.append(Vector3(s.x, s.z, 9))
	# Кольцо фиксировано относительно стены. Генератор и _taken не трогаем: карта из зерна та же.
	_build_ring()


# Восемь секций, по две на сторону, и ворота посередине каждой стороны. Пока не куплены.
func _build_ring() -> void:
	var line := Defs.RING
	_ring_face(Vector3(0, 0, line), PI, true)
	_ring_face(Vector3(0, 0, -line), 0.0, true)
	_ring_face(Vector3(line, 0, 0), -PI / 2.0, false)
	_ring_face(Vector3(-line, 0, 0), PI / 2.0, false)


func _ring_face(gate_at: Vector3, yaw: float, along_x: bool) -> void:
	# Сторона вдоль X доходит до угла линии кольца (±29). Сторона вдоль Z останавливается
	# на соседней клетке (±27): угол принадлежит одной секции, ворота посередине не сдвигаются.
	if along_x:
		var z := gate_at.z
		_add("rwall", Vector3(-12, 0, z), yaw, _cells_rect(-30, -2, z - 1, z + 1), {"built": false, "blocks": false})
		_add("rwall", Vector3(12, 0, z), yaw, _cells_rect(2, 30, z - 1, z + 1), {"built": false, "blocks": false})
		_add("rgate", Vector3(0, 0, z), yaw, _cells_rect(-2, 2, z - 1, z + 1), {"built": false, "blocks": false})
	else:
		var x := gate_at.x
		_add("rwall", Vector3(x, 0, -12), yaw, _cells_rect(x - 1, x + 1, -28, -2), {"built": false, "blocks": false})
		_add("rwall", Vector3(x, 0, 12), yaw, _cells_rect(x - 1, x + 1, 2, 28), {"built": false, "blocks": false})
		_add("rgate", Vector3(x, 0, 0), yaw, _cells_rect(x - 1, x + 1, -2, 2), {"built": false, "blocks": false})


# ---------- ресурсы и украшения ----------

func _free_spot(x: float, z: float, radius: float, road_ok: bool = false) -> bool:
	if maxf(absf(x), absf(z)) > 84.0:
		return false
	if absf(z - river_z(x)) < 9.0:
		return false
	if not road_ok and road_mask(x, z) > 0.05:
		return false
	for t in _taken:
		if Vector2(x - t.x, z - t.y).length() < t.z + radius:
			return false
	return true


func _node(kind: String, model: String, x: float, z: float, scale: float) -> void:
	nodes.append({"kind": kind, "model": model, "pos": Vector3(x, height(x, z), z), "yaw": _rng.randf() * TAU, "scale": scale, "left": int(Defs.NODES[kind]["hits"])})
	_taken.append(Vector3(x, z, 1.6 if kind == "tree" else 2.4))
	if _belt_on:
		_belt_take(_taken[-1])


## Севернее будущего рва, по сторонам от прохода. Оставляем по клетке
## с каждой стороны. Склон сглаживаем только в пределах участка с проходом.
func _reserve_fields() -> void:
	var outer := Defs.FARM_HALF + Vector2.ONE * Defs.CELL
	for p: Vector2 in Defs.FARM_CENTERS:
		# Расчищаем участок после посева. Новые попытки расставить деревья
		# сдвинули бы генератор и могли оставить карту без шахты.
		for objects: Array in [nodes, decor]:
			for i in range(objects.size() - 1, -1, -1):
				var at: Vector3 = objects[i]["pos"]
				if absf(at.x - p.x) < outer.x + Defs.GATHER_REACH and absf(at.z - p.y) < outer.y + Defs.GATHER_REACH:
					objects.remove_at(i)
		var level := height(p.x, p.y)
		for dz in range(-int(outer.y) + 1, int(outer.y)):
			for dx in range(-int(outer.x) + 1, int(outer.x)):
				var i := int(p.y + Defs.HALF + dz) * N + int(p.x + Defs.HALF + dx)
				var edge := maxf(absf(dx) - Defs.FARM_HALF.x, absf(dz) - Defs.FARM_HALF.y)
				heights[i] = lerpf(level, heights[i], smoothstep(0.0, Defs.CELL, edge))


## Две опушки на сторону. У каждой своя очередь мест, поэтому порядок запросов
## (в том числе при подключении посреди партии) не влияет на результат.
func berry_sites(day: int) -> PackedVector3Array:
	if _berry_pools.is_empty():
		_build_berry_pools()
	var out := PackedVector3Array()
	for pool in _berry_pools:
		if pool.is_empty() or (pool.size() == 1 and day % 2 == 0):
			continue
		var c := pool[(day - 1) % pool.size()]
		# Воронки появляются после выбора опушек. Сдвигать из-за них очередь нельзя.
		if deep_cells > 0 and crater_blocks(c):
			continue
		var p := cell_center(c)
		p.y = height(p.x, p.z)
		out.append(p)
	return out


func _build_berry_pools() -> void:
	var busy := cells.duplicate()
	for s: Dictionary in structs:
		for c: int in s["cells"]:
			busy[c] = 1
	# Даже у одиночного дерева оставляем просвет в клетку. Густая чаща
	# отсекается сама, а проверять все узлы для каждого куста не придётся.
	var trees := PackedVector2Array()
	var g := Defs.GRID
	for n: Dictionary in nodes:
		var at: Vector3 = n["pos"]
		if maxf(absf(at.x), absf(at.z)) > 88.0:
			continue
		var c := cell_of(at.x, at.z)
		for row: int in [c - g, c, c + g]:
			busy[row - 1] = 1
			busy[row] = 1
			busy[row + 1] = 1
		if n["kind"] == "tree":
			trees.append(Vector2(at.x, at.z))
	for obj: Dictionary in decor:
		var at: Vector3 = obj["pos"]
		if maxf(absf(at.x), absf(at.z)) <= 82.0:
			busy[cell_of(at.x, at.z)] = 1

	# Ищем только в радиусе четырёх клеток от ствола. Одно место
	# у нескольких деревьев проверяем по маске дорог лишь один раз.
	var sides: Array[Array] = [[], [], [], []]
	var far_bank := []
	for tree in trees:
		var home := cell_of(tree.x, tree.y)
		for dz in range(-4, 5):
			for dx in range(-4, 5):
				var c := home + dz * g + dx
				if busy[c] != OPEN:
					continue
				var p := cell_center(c)
				if tree.distance_squared_to(Vector2(p.x, p.z)) > 8.0 * 8.0:
					continue
				busy[c] = 1
				if not _berry_spot(p):
					continue
				if p.z < river_z(p.x):
					far_bank.append(c)
				elif absf(p.z) > absf(p.x):
					sides[0 if p.z > 0 else 1].append(c)
				else:
					sides[2 if p.x > 0 else 3].append(c)

	# За реку отправляем только если на ближнем берегу нет мест на всю партию.
	var missing := Defs.NIGHTS * Defs.BERRY_PER_SIDE - sides[1].size()
	if missing > 0:
		sides[1].append_array(far_bank.slice(0, missing))

	_order_berry_pools(sides)


func _order_berry_pools(sides: Array[Array]) -> void:
	# Места в разных половинах стороны перемешиваем одинаково. Тогда
	# соседи у середины стены выпадут в разные дни. Хэш не расходует _rng.
	for side in sides.size():
		var line := sides[side]
		if side < 2:
			line.sort_custom(func(a: int, b: int) -> bool: return a % Defs.GRID < b % Defs.GRID)
		else:
			line.sort()
		var days := maxi(1, line.size() / Defs.BERRY_PER_SIDE)
		for i in Defs.BERRY_PER_SIDE:
			var pool := PackedInt32Array(line.slice(i * days, (i + 1) * days))
			for j in range(pool.size() - 1, 0, -1):
				var k := hash([seed_value, side, j]) % (j + 1)
				var tmp := pool[k]
				pool[k] = pool[j]
				pool[j] = tmp
			_berry_pools.append(pool)


func _berry_spot(p: Vector3) -> bool:
	if p.length_squared() < 42.0 * 42.0 or p.length_squared() > 80.0 * 80.0:
		return false
	if maxf(absf(p.x), absf(p.z)) <= Defs.RING + Defs.RING_MOAT_DEPTH * Defs.CELL:
		return false
	if absf(absf(p.x) - absf(p.z)) < 4.0 or absf(p.z - river_z(p.x)) < 10.0:
		return false
	for farm: Vector2 in Defs.FARM_CENTERS:
		if absf(p.x - farm.x) <= Defs.FARM_HALF.x + Defs.CELL and absf(p.z - farm.y) <= Defs.FARM_HALF.y + Defs.CELL:
			return false
	for camp: Dictionary in Defs.CAMPS:
		if p.distance_to(camp["at"]) < Defs.WORKER_CAMP_CLEAR:
			return false
	for at: Vector3 in Defs.SPAWNS:
		if p.distance_to(at) < 10.0:
			return false
	return road_mask(p.x, p.z) == 0.0


func _build_sites() -> void:
	for site in STONE_SITES:
		var at: Vector2 = site["at"]
		var kind: String = site["kind"]
		var placed := 0
		var tries := 0
		while placed < int(site["n"]) and tries < 200:
			tries += 1
			var a := _rng.randf() * TAU
			var d := _rng.randf_range(2.0, 9.0)
			var x := at.x + cos(a) * d
			var z := at.y + sin(a) * d
			if not _free_spot(x, z, 2.4):
				continue
			_node(kind, kind + "_node", x, z, _rng.randf_range(0.9, 1.2))
			placed += 1
		if kind == "crystal":
			_ruins(at)
		elif kind == "stone" and int(site["n"]) > 3:
			_node("rock", "rock_c", at.x - 9, at.y - 6, 1.3)
			_node("rock", "rock_c", at.x - 10, at.y + 5, 1.0)
			_deco("cart", at.x + 6, at.y + 6, 1.0, 1.0, 1.5)
		_taken.append(Vector3(at.x, at.y, 3.0))


func _ruins(at: Vector2) -> void:
	_deco("ruin_altar", at.x, at.y, 0.0, 1.0, 3.0)
	_deco("ruin_arch", at.x - 7, at.y - 5, 0.5, 1.0, 3.0)
	_deco("ruin_pillar", at.x + 6, at.y - 6, 0.0, 1.0, 1.2)
	_deco("ruin_pillar", at.x + 8, at.y + 3, 1.0, 0.85, 1.2)
	_deco("ruin_wall", at.x - 5, at.y + 8, 2.4, 1.0, 3.0)


## Вид дерева по месту: север — хвоя, восток — листва, у базы некрополиса — сухостой.
## Ровно один _rng.randi(), как раньше у kinds[randi % size]: иначе сдвинется весь декор после.
## Долю региона считает хэш от координат и зерна — генератор карты не трогает.
func _region_bias(x: float, z: float) -> float:
	return fposmod(sin((x + float(seed_value) * 0.17) * 12.9898 + (z - float(seed_value) * 0.09) * 78.233) * 43758.5453, 1.0)


func _pick_tree(x: float, z: float, pool: Array) -> String:
	var roll := _rng.randi()
	var bias := _region_bias(x, z)
	var north := clampf((-z) / 140.0, 0.0, 1.0)
	var east := clampf(x / 140.0, 0.0, 1.0)
	var necro := clampf(1.0 - Vector2(x + 15.0, z + 150.0).length() / 55.0, 0.0, 1.0)
	if necro > 0.35 and bias < 0.25 + necro * 0.45:
		var dead := ["tree_dead", "tree_pine_bent", "tree_pine_b"]
		return dead[roll % dead.size()]
	if north > east and bias < 0.22 + north * 0.55:
		return CONIFERS[roll % CONIFERS.size()]
	if east >= north and bias < 0.22 + east * 0.55:
		return BROADLEAVES[roll % BROADLEAVES.size()]
	# В сухих рощах сохраняем прежнюю смесь. В остальных добавляем хвойные,
	# а там, где уже были дубы, встречаются и старые великаны.
	var pick := pool.duplicate()
	for extra in ["tree_willow", "tree_apple", "tree_pine_bent"]:
		if not pick.has(extra):
			pick.append(extra)
	if not pool.has("tree_dead"):
		pick.append_array(EXTRA_CONIFERS)
		if pool.has("tree_oak_a") or pool.has("tree_oak_b"):
			pick.append_array(LARGE_OAKS)
	return String(pick[roll % pick.size()])


func _pick_bush() -> String:
	# Один randf, как «bush_a if randf < 0.6 else bush_b».
	var roll := _rng.randf()
	if roll < 0.45:
		return "bush_a"
	if roll < 0.7:
		return "bush_b"
	if roll < 0.85:
		return "bush_raspberry"
	return "bush_juniper"


func _build_forests() -> void:
	for forest in FORESTS:
		var at: Vector2 = forest["at"]
		var kinds: Array = forest["kinds"]
		var placed := 0
		var tries := 0
		while placed < int(forest["n"]) and tries < 900:
			tries += 1
			var a := _rng.randf() * TAU
			var d := sqrt(_rng.randf()) * float(forest["r"])
			var x := at.x + cos(a) * d
			var z := at.y + sin(a) * d
			if not _free_spot(x, z, 1.7):
				continue
			_node("tree", _pick_tree(x, z, kinds), x, z, _rng.randf_range(0.85, 1.25))
			placed += 1
	# одиночные деревья по всей карте
	var loose := 0
	var guard := 0
	var all := ["tree_oak_a", "tree_oak_b", "tree_birch", "tree_pine_a", "tree_pine_b", "tree_oak_c", "tree_pine_c", "tree_willow", "tree_apple", "tree_pine_bent"]
	while loose < 70 and guard < 2000:
		guard += 1
		var x := _rng.randf_range(-84, 84)
		var z := _rng.randf_range(-84, 84)
		if Vector2(x, z).length() < 44.0 or not _free_spot(x, z, 2.5):
			continue
		_node("tree", _pick_tree(x, z, all), x, z, _rng.randf_range(0.8, 1.3))
		loose += 1


func _deco(model: String, x: float, z: float, yaw: float, scale: float, radius: float) -> void:
	decor.append({"model": model, "pos": Vector3(x, height(x, z), z), "yaw": yaw, "scale": scale})
	if radius > 0.0:
		_taken.append(Vector3(x, z, radius))
		if _belt_on:
			_belt_take(_taken[-1])


## Группа у живого дерева рощи. Пишем её целиком, чтобы после отбраковки у дороги
## или на занятом месте не оставалось одиночных стволов.
func _build_thin_trees() -> void:
	var saved := _rng.state
	# Сетка пояса ещё хранит занятые круги. Дополняем её площадками построек и полей.
	for s: Dictionary in structs:
		for c in s.cells:
			var at := cell_center(c)
			_belt_take(Vector3(at.x, at.z, Defs.CELL))
		if s.kind == "farm":
			var p: Vector3 = s.pos
			var margin := Defs.FARM_HALF + Vector2.ONE * (Defs.CELL + Defs.GATHER_REACH)
			_belt_take(Vector3(p.x, p.z, margin.length()))
	for grove: Dictionary in FORESTS + BELT_FORESTS:
		var center: Vector2 = grove.at
		var anchors: Array[Vector2] = []
		for n: Dictionary in nodes:
			if n.kind != "tree":
				continue
			var p: Vector3 = n.pos
			var at := Vector2(p.x, p.z)
			if at.distance_to(center) <= float(grove.r):
				anchors.append(at)
		if anchors.is_empty():
			continue
		var groups := 0
		for attempt in 32:
			var anchor := anchors[_rng.randi() % anchors.size()]
			var angle := _rng.randf() * TAU
			var mid := anchor + Vector2.from_angle(angle) * _rng.randf_range(4.0, 6.0)
			var spots: Array[Vector2] = []
			for i in Defs.THIN_GROUP_SIZE:
				var a := angle + TAU * i / Defs.THIN_GROUP_SIZE + _rng.randf_range(-0.2, 0.2)
				var spot := mid + Vector2.from_angle(a) * _rng.randf_range(1.3, 1.8)
				if _thin_spot(spot.x, spot.y):
					spots.append(spot)
			if spots.size() < 2:
				continue
			for spot in spots:
				var model := "tree_thin_a" if _rng.randi() % 2 == 0 else "tree_thin_b"
				_node("tree_thin", model, spot.x, spot.y, _rng.randf_range(0.9, 1.1))
			groups += 1
			if groups >= Defs.THIN_GROUPS:
				break
	_rng.state = saved


func _thin_spot(x: float, z: float) -> bool:
	# У стен оставляем прежние места и порядок посадок лесника.
	if maxf(absf(x), absf(z)) <= Defs.PLANT_FAR + Defs.PLANT_GAP:
		return false
	if cells[cell_of(x, z)] != OPEN or _on_enemy_lane(x, z):
		return false
	return _wild_spot(x, z, 1.5, true, 0.0)


func _build_decor() -> void:
	# лагеря врага у точек входа
	for s in Defs.SPAWNS:
		var inward := -Vector2(s.x, s.z).normalized()
		var side := Vector2(-inward.y, inward.x)
		for k in [-1.0, 1.0]:
			var p: Vector2 = Vector2(s.x, s.z) + side * 6.0 * k - inward * 2.0
			_deco("tent", p.x, p.y, atan2(inward.x, inward.y), 1.0, 0.0)
		_deco("campfire", s.x + inward.x * 3.0, s.z + inward.y * 3.0, 0.0, 1.0, 0.0)
	# двор замка
	_deco("well", -6.5, 18.0, 0.0, 1.0, 0.0)
	_deco("cart", 8.0, 19.5, 0.6, 1.0, 0.0)
	_deco("barrel", 14.0, 13.2, 0.0, 1.0, 0.0)
	_deco("barrel", 14.9, 13.9, 1.0, 1.0, 0.0)
	_deco("crate", -14.2, 13.0, 0.3, 1.0, 0.0)
	_deco("crate", -13.2, 13.6, 1.1, 0.8, 0.0)
	_deco("haystack", -22.6, 14.0, 0.0, 1.0, 0.0)
	_deco("haystack", 19.0, -5.0, 0.0, 1.0, 0.0)
	for sx in [-1.0, 1.0]:
		# У южных ворот слоты CASTLE_TORCHES (±3, 29): старые deco там нельзя —
		# днём модель с выпеченным огнём горела бы сама, без lit.
		_deco("brazier", sx * 2.8, 13.0, 0.0, 1.0, 0.0)
		_deco("brazier", sx * 5.2, 6.0, 0.0, 1.0, 0.0)
		_deco("banner_blue" if sx < 0 else "banner_red", sx * 5.0, 13.4, 0.0, 1.0, 0.0)
	_deco("signpost", 2.6, 45.5, 0.4, 1.0, 1.0)
	for i in 5:
		if i != 2:
			_deco("fence", -9.0 + i * 4.2, 33.5 + (0.4 if i % 2 else 0.0), 0.0, 1.0, 0.0)
	# камни, кусты, мелочь
	var rocks := ["rock_a", "rock_a", "rock_b", "rock_b", "rock_c"]
	var count := 0
	var guard := 0
	while count < 90 and guard < 3000:
		guard += 1
		var x := _rng.randf_range(-86, 86)
		var z := _rng.randf_range(-86, 86)
		if not _free_spot(x, z, 2.0):
			continue
		var model: String = rocks[_rng.randi() % rocks.size()]
		_node("rock", model, x, z, _rng.randf_range(0.7, 1.4))
		count += 1
	count = 0
	guard = 0
	while count < 150 and guard < 4000:
		guard += 1
		var x := _rng.randf_range(-86, 86)
		var z := _rng.randf_range(-86, 86)
		if not _free_spot(x, z, 1.0):
			continue
		_deco(_pick_bush(), x, z, _rng.randf() * TAU, _rng.randf_range(0.8, 1.5), 0.0)
		count += 1
	# Скалы на гребне у края. При половине 96 м кольцо стояло на 93 м и шло от -91 до 91:
	# в 3 м от края, не доходя 5 м до угла. С юга их нет — заслоняли бы героя от камеры.
	var step := 7.0
	var edge := Defs.HALF - 3.0
	var limit := floorf((Defs.HALF - 5.0) / step) * step
	var t := -limit
	while t <= limit:
		for side in range(1, 4):
			var jitter := _rng.randf_range(-1.5, 1.5)
			var x := t if side < 2 else (edge + jitter if side == 2 else -edge - jitter)
			var z := (edge + jitter if side == 0 else -edge - jitter) if side < 2 else t
			var yaw := [PI, 0.0, -PI / 2, PI / 2][side] as float
			decor.append({"model": "cliff_a", "pos": Vector3(x, height(x, z) - 3.0, z), "yaw": yaw + _rng.randf_range(-0.2, 0.2), "scale": _rng.randf_range(1.0, 1.5)})
		t += step
	# Лес за краем проходимого поля, на горах севера, запада и востока.
	# Раньше пояс был 100…150 м при половине 96 м: от 4 м за краем и на 50 м вглубь задника.
	var outer := CONIFERS + ["tree_oak_a"] + LARGE_OAKS
	var outer_reach := Defs.HALF + 54.0
	var outer_from := Defs.HALF + 4.0
	count = 0
	guard = 0
	while count < 700 and guard < 12000:
		guard += 1
		var x := _rng.randf_range(-outer_reach, outer_reach)
		var z := _rng.randf_range(-outer_reach, outer_reach)
		# Тот же край, что у гор в рельефе. Южная долина начинается за 9 м до края — туда лес не ставим.
		if maxf(absf(x), -z) < outer_from or z > Defs.HALF - 9.0 or absf(z - river_z(x)) < 10.0 or road_mask(x, z) > 0.05:
			continue
		var h := _raw_height(x, z)
		if absf(_raw_height(x + 2.0, z) - h) + absf(_raw_height(x, z + 2.0) - h) > 1.6:
			continue
		decor.append({"model": outer[_rng.randi() % outer.size()], "pos": Vector3(x, h - 0.4, z), "yaw": _rng.randf() * TAU, "scale": _rng.randf_range(1.1, 1.8)})
		count += 1
	# После залежей и без нового _rng: сервер и клиент получают одну и ту же площадку.
	_place_quarry()
	_place_mine()
	# Палатки баз в конце и без своего генератора: лес и скалы по краю не сдвигаются.
	_place_bases()
	# Пояс последним: всё, что стоит в старом квадрате, не сдвигается.
	_build_belt()
	# Мельницы в самом конце и без генератора: ничего уже стоящее не сдвигается.
	_place_mills()
	# Жизнь мира после всего: новые вызовы _rng не сдвигают деревья, дороги и пути волн.
	_place_world_life()


## Водяные мельницы на южном берегу: дом на сваях над водой, колёса крутит игра.
## Место ищется перебором вдоль реки от желаемой точки: в стороне от мостов, брода,
## баз и всего уже поставленного. Перебор детерминирован, случайность не нужна.
func _place_mills() -> void:
	for x0 in [-100.0, 8.0, 112.0]:
		var x: float = x0
		for attempt in 12:
			if _mill_spot_free(x):
				break
			x += 4.0
		if not _mill_spot_free(x):
			continue
		var z := river_z(x) + 5.0
		# дом держим параллельно берегу: у реки с большим уклоном угол не врежется в воду
		var m := (river_z(x + 2.0) - river_z(x - 2.0)) / 4.0
		decor.append({"model": "mill", "pos": Vector3(x, WATER_Y + 1.35, z), "yaw": -atan(m), "scale": 1.0})


## Мелочь жизни мира: обочины дорог, грибы/ягоды в лесу, камыш и лилии на воде,
## галька и трещины. Без преграды и не на броде/мостах. В конце _build_decor —
## генератор до этого уже всё расставил.
func _place_world_life() -> void:
	var roadside := ["burdock", "grass_tall", "grass_short", "burdock", "grass_tall"]
	var count := 0
	var guard := 0
	while count < 220 and guard < 8000:
		guard += 1
		var x := _rng.randf_range(-Defs.HALF + 8.0, Defs.HALF - 8.0)
		var z := _rng.randf_range(-Defs.HALF + 8.0, Defs.HALF - 8.0)
		var road := road_mask(x, z)
		# Обочина: рядом с дорогой, но не центр полотна.
		if road < 0.04 or road > 0.35:
			continue
		if absf(z - river_z(x)) < 6.0:
			continue
		_deco(roadside[_rng.randi() % roadside.size()], x, z, _rng.randf() * TAU, _rng.randf_range(0.85, 1.35), 0.0)
		count += 1
	count = 0
	guard = 0
	var forest_bits := ["mushroom", "mushroom_brown", "berry_cluster", "mushroom", "berry_cluster"]
	while count < 180 and guard < 6000:
		guard += 1
		var x := _rng.randf_range(-Defs.HALF + 10.0, Defs.HALF - 10.0)
		var z := _rng.randf_range(-Defs.HALF + 10.0, Defs.HALF - 10.0)
		if road_mask(x, z) > 0.05 or absf(z - river_z(x)) < 10.0:
			continue
		if Vector2(x, z).length() < 40.0:
			continue
		# Только у деревьев: иначе россыпь на голом поле.
		var near_tree := false
		for raw in nodes:
			var n: Dictionary = raw
			if String(n["kind"]) != "tree":
				continue
			var p: Vector3 = n["pos"]
			if Vector2(x - p.x, z - p.z).length() < 3.5:
				near_tree = true
				break
		if not near_tree:
			continue
		_deco(forest_bits[_rng.randi() % forest_bits.size()], x, z, _rng.randf() * TAU, _rng.randf_range(0.8, 1.3), 0.0)
		count += 1
	count = 0
	guard = 0
	var water_bits := ["reed", "lily_pad", "lotus", "reed", "lily_pad"]
	while count < 90 and guard < 5000:
		guard += 1
		var x := _rng.randf_range(-Defs.HALF + 12.0, Defs.HALF - 12.0)
		var rz := river_z(x)
		var z := rz + _rng.randf_range(-5.5, 5.5)
		if absf(x - FORD_X) < 10.0:
			continue
		var on_bridge := false
		for bx in BRIDGE_X:
			if absf(x - bx) < 6.0 and absf(z - river_z(bx)) < 10.0:
				on_bridge = true
				break
		if on_bridge:
			continue
		var cell := cell_of(x, z)
		if int(cells[cell]) != WATER:
			continue
		# Декор на воде: чуть выше зеркала, без преграды.
		decor.append({
			"model": water_bits[_rng.randi() % water_bits.size()],
			"pos": Vector3(x, WATER_Y + 0.04, z),
			"yaw": _rng.randf() * TAU,
			"scale": _rng.randf_range(0.85, 1.25),
		})
		count += 1
	count = 0
	guard = 0
	var ground := ["pebble", "ground_crack", "pebble", "pebble"]
	while count < 160 and guard < 5000:
		guard += 1
		var x := _rng.randf_range(-Defs.HALF + 10.0, Defs.HALF - 10.0)
		var z := _rng.randf_range(-Defs.HALF + 10.0, Defs.HALF - 10.0)
		if road_mask(x, z) > 0.2 or absf(z - river_z(x)) < 8.0:
			continue
		if Vector2(x, z).length() < 28.0:
			continue
		_deco(ground[_rng.randi() % ground.size()], x, z, _rng.randf() * TAU, _rng.randf_range(0.7, 1.4), 0.0)
		count += 1


## Свободно ли место мельницы: мосты, брод и базы далеко, в радиусе 7 м пусто.
func _mill_spot_free(x: float) -> bool:
	if absf(x - FORD_X) < 16.0:
		return false
	for bx in BRIDGE_X:
		if absf(x - bx) < 16.0:
			return false
	var z := river_z(x) + 5.0
	for s in Defs.SPAWNS:
		if Vector2(x - s.x, z - s.z).length() < 26.0:
			return false
	for n in nodes:
		var p: Vector3 = n["pos"]
		if Vector2(x - p.x, z - p.z).length() < 7.0:
			return false
	for d in decor:
		var p: Vector3 = d["pos"]
		if Vector2(x - p.x, z - p.z).length() < 7.0:
			return false
	return true


## Каменоломня у каменной залежи, ближайшей к южным воротам.
## Кольца клеток от этой залежи: первая годная и есть площадка. Вода, скала, дорога,
## стоянка ближе 22 м и прямая врагов к замку пропускаются.
func _place_quarry() -> void:
	var gate := Vector2(0.0, Defs.WALL)
	var anchor := Vector2(30.0, 60.0)
	var best := 1.0e9
	for raw in nodes:
		var n: Dictionary = raw
		if String(n.get("kind", "")) != "stone":
			continue
		var p: Vector3 = n["pos"]
		var d := Vector2(p.x, p.z).distance_to(gate)
		if d < best:
			best = d
			anchor = Vector2(p.x, p.z)
	var ctr := cell_center(cell_of(anchor.x, anchor.y))
	var busy := {}
	for raw_s in structs:
		var s: Dictionary = raw_s
		var owned: PackedInt32Array = s["cells"]
		for c in owned:
			busy[int(c)] = true
	var found := Vector2(1.0e9, 1.0e9)
	var found_d := 1.0e9
	for ring in 32:
		var hit := false
		for ix in range(-ring, ring + 1):
			for iz in range(-ring, ring + 1):
				if ring > 0 and maxi(absi(ix), absi(iz)) != ring:
					continue
				var x := ctr.x + float(ix) * Defs.CELL
				var z := ctr.z + float(iz) * Defs.CELL
				if not _quarry_pad_ok(x, z, busy):
					continue
				var dist := Vector2(x - anchor.x, z - anchor.y).length()
				if dist < found_d - 0.01 or (absf(dist - found_d) <= 0.01 and (x < found.x or (is_equal_approx(x, found.x) and z < found.y))):
					found_d = dist
					found = Vector2(x, z)
					hit = true
		if hit:
			break
	if found.x > 1.0e8:
		return
	# Лицо модели смотрит на юг, к камере и к воротам.
	_add("quarry", Vector3(found.x, height(found.x, found.y), found.y), PI, _cells_rect(found.x - 3.0, found.x + 3.0, found.y - 3.0, found.y + 3.0), {"built": false, "blocks": false})


func _quarry_pad_ok(x: float, z: float, busy: Dictionary, slope: float = 1.6) -> bool:
	if maxf(absf(x), absf(z)) > 78.0:
		return false
	for raw in Defs.CAMPS:
		var camp: Dictionary = raw
		var at: Vector3 = camp["at"]
		if Vector2(x - at.x, z - at.z).length() < Defs.QUARRY_CAMP:
			return false
	if _on_enemy_lane(x, z):
		return false
	# Запас вокруг центра, чтобы забой не сел на залежь: рабочий круг около 3 м.
	if not _free_spot(x, z, 3.0):
		return false
	var list := _cells_rect(x - 3.0, x + 3.0, z - 3.0, z + 3.0)
	if list.size() != 9:
		return false
	var h0 := height(x, z)
	for c in list:
		var cell := int(c)
		if busy.has(cell):
			return false
		if cells[cell] != OPEN:
			return false
		var at := cell_center(cell)
		if absf(at.x) <= Defs.WALL + 2.0 and absf(at.z) <= Defs.WALL + 2.0:
			return false
		if road_mask(at.x, at.z) > 0.05:
			return false
		if absf(height(at.x, at.z) - h0) > slope:
			return false
		if not _free_spot(at.x, at.z, 0.8):
			return false
	return true


## Прямая от входа волны к замку. На ней работяг раздавит колонна, и это не «у скал».
func _on_enemy_lane(x: float, z: float) -> bool:
	var p := Vector2(x, z)
	var goal := Vector2(0.0, 0.0)
	for i in Defs.SPAWNS.size():
		var s: Vector3 = Defs.SPAWNS[i]
		var a := Vector2(s.x, s.z)
		var ab := goal - a
		var len2 := ab.length_squared()
		if len2 < 1.0:
			continue
		var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
		if p.distance_to(a + ab * t) < 8.0:
			return true
	return false


## Шахта у большой железной залежи за рекой, на месте бывшего входа.
## Кольца от этой точки: стоянка волков сидит на самой залежи, поэтому площадка
## сдвигается, пока не отойдёт на QUARRY_CAMP. Северный склон круче двора — допуск высоты шире.
func _place_mine() -> void:
	var anchor := Vector2(56.0, -90.0)
	for site in STONE_SITES:
		if String(site["kind"]) != "iron" or int(site["n"]) <= 3:
			continue
		var at: Vector2 = site["at"]
		anchor = Vector2(at.x, at.y - 12.0)
	var ctr := cell_center(cell_of(anchor.x, anchor.y))
	var busy := {}
	for raw_s in structs:
		var s: Dictionary = raw_s
		var owned: PackedInt32Array = s["cells"]
		for c in owned:
			busy[int(c)] = true
	var found := Vector2(1.0e9, 1.0e9)
	var found_d := 1.0e9
	for ring in 40:
		var hit := false
		for ix in range(-ring, ring + 1):
			for iz in range(-ring, ring + 1):
				if ring > 0 and maxi(absi(ix), absi(iz)) != ring:
					continue
				var x := ctr.x + float(ix) * Defs.CELL
				var z := ctr.z + float(iz) * Defs.CELL
				if not _mine_pad_ok(x, z, busy):
					continue
				var dist := Vector2(x - anchor.x, z - anchor.y).length()
				if dist < found_d - 0.01 or (absf(dist - found_d) <= 0.01 and (x < found.x or (is_equal_approx(x, found.x) and z < found.y))):
					found_d = dist
					found = Vector2(x, z)
					hit = true
		if hit:
			break
	if found.x > 1.0e8:
		return
	# Лицо mine_entrance смотрит на юг, к замку и к камере, как прежнее украшение.
	_add("mine", Vector3(found.x, height(found.x, found.y), found.y), PI, _cells_rect(found.x - 3.0, found.x + 3.0, found.y - 3.0, found.y + 3.0), {"built": false, "blocks": false, "model": "mine_entrance"})


func _mine_pad_ok(x: float, z: float, busy: Dictionary) -> bool:
	if not _quarry_pad_ok(x, z, busy, 2.4):
		return false
	# Волки стоят в 4.5 м от центра стоянки. 22 м до центра оставляют зверя ближе 20 м,
	# и работяги по своему же правилу шахту пропускают.
	for raw in Defs.CAMPS:
		var camp: Dictionary = raw
		var at: Vector3 = camp["at"]
		if Vector2(x - at.x, z - at.z).length() < Defs.QUARRY_CAMP + 6.0:
			return false
	var list := _cells_rect(x - 3.0, x + 3.0, z - 3.0, z + 3.0)
	for c in list:
		var at := cell_center(int(c))
		if at.z >= river_z(at.x):
			return false
	return true



## Лагерь у ворот базы: палатки и костёр сбоку, створ к замку пустой. Стены не ставим.
func _place_bases() -> void:
	for i in Defs.BASES.size():
		var base: Dictionary = Defs.BASES[i]
		var gate: Vector3 = base["gate"]
		var away := Vector2(gate.x, gate.z)
		if away.length_squared() < 1.0:
			away = Vector2(0.0, 1.0)
		away = away.normalized()
		var side := Vector2(-away.y, away.x)
		var yaw := atan2(-away.x, -away.y)
		var left := Vector2(gate.x, gate.z) - side * 8.0 + away * 4.0
		var right := Vector2(gate.x, gate.z) + side * 8.0 + away * 4.0
		decor.append({"model": "tent", "pos": Vector3(left.x, height_any(left.x, left.y), left.y), "yaw": yaw, "scale": 1.0})
		decor.append({"model": "tent", "pos": Vector3(right.x, height_any(right.x, right.y), right.y), "yaw": yaw, "scale": 1.0})
		var shelter: Vector3 = base["shelter"]
		var fire := Vector2(shelter.x, shelter.z) + side * 3.5
		decor.append({"model": "campfire", "pos": Vector3(fire.x, height_any(fire.x, fire.y), fire.y), "yaw": 0.0, "scale": 1.0})
		_camp_layout(i, Vector2(gate.x, gate.z), away, side, yaw)


## Площадки построек базы: казарма и мастерская по бокам створа, частокол крыльями
## вдоль створа и двумя сегментами в тылу, дальше — компактный рост с боков и в тыл.
## Ставит их сама база за свой склад. Середина створа свободна: волна выходит из ворот.
## Своего генератора нет: места считаются от ворот, дальний пояс сюда не заходит (BELT_BASE).
func _camp_layout(base_i: int, gate: Vector2, away: Vector2, side: Vector2, yaw: float) -> void:
	var busy := {}
	for raw_s in structs:
		var s: Dictionary = raw_s
		var owned: PackedInt32Array = s["cells"]
		for c in owned:
			busy[int(c)] = true
	_camp_plot("camp_barracks", gate + side * 9.0 + away * 8.0, yaw, base_i, busy, "camp_barracks")
	_camp_plot("camp_workshop", gate - side * 9.0 + away * 8.0, yaw, base_i, busy, "camp_workshop")
	# Крылья вынесены на 15 м: пролёт идёт по клеткам прямо, а база стоит по диагонали,
	# поэтому дальний конец крыла съезжает к створу на пару метров — и он не должен войти в него.
	for lat in [-15.0, 15.0]:
		_camp_wing(gate + side * lat - away * 3.0, away, base_i, busy)
	for lat in [-11.0, 11.0]:
		_camp_palisade(gate + side * lat + away * 18.0, side, base_i, busy)
	_camp_growth(gate, away, side, yaw, base_i, busy)


## Восемь домов роста на всех четырёх базах: бок и тыл от ворот, не ближе 8 м к створу
## и не ближе 4 м к складу и укрытию. Вперёд, на дорогу волны, смещений нет.
## В списке строений они идут после частокола. Дневная стройка берёт слоты с конца,
## поэтому барак носильщиков — последний и начинается первым.
func _camp_growth(gate: Vector2, away: Vector2, side: Vector2, yaw: float, base_i: int, busy: Dictionary) -> void:
	var spots: Array = [
		["camp_barracks", 2.0, 22.0],
		["camp_workshop", -4.0, 10.0],
		["camp_watch", 16.0, 9.5],
		["camp_watch", -16.0, 10.5],
		["camp_builder", 12.0, 14.0],
		["camp_builder", -12.0, 16.0],
		["camp_hauler", 6.0, 18.5],
		["camp_hauler", -6.0, 20.0],
	]
	for raw in spots:
		var spec: Array = raw
		var kind := String(spec[0])
		var at := gate + side * float(spec[1]) + away * float(spec[2])
		_camp_plot(kind, at, yaw, base_i, busy, kind)


## Постройка 2×2 клетки со снапом к сетке: центр — середина четырёх центров.
## Место не годится (не поле или занято) — слот просто не появляется.
func _camp_plot(kind: String, at: Vector2, yaw: float, base_i: int, busy: Dictionary, model: String) -> void:
	var g := Defs.GRID
	var c00 := cell_of(at.x - 1.0, at.y - 1.0)
	# Край сетки: клетки через +1/+g заворачиваются на другой ряд.
	if c00 % g >= g - 1 or c00 / g >= g - 1:
		return
	var list := PackedInt32Array([c00, c00 + 1, c00 + g, c00 + g + 1])
	if not _camp_cells_free(list, busy):
		return
	var pos := Vector3.ZERO
	for c in list:
		pos += cell_center(int(c))
	pos /= 4.0
	pos.y = height(pos.x, pos.z)
	_add(kind, pos, yaw, list, {"built": false, "blocks": false, "camp": base_i, "model": model})
	for c in list:
		busy[int(c)] = true


## Крыло частокола: три сегмента подряд вдоль главной оси направления span, от клетки
## точки at. Сегмент — две клетки, центр между ними; шаг два, чтобы стена была сплошной.
func _camp_wing(at: Vector2, span: Vector2, base_i: int, busy: Dictionary) -> void:
	var g := Defs.GRID
	var along_x := absf(span.x) > absf(span.y)
	var step := 1 if along_x else g
	var c0 := cell_of(at.x, at.y)
	var yaw := atan2(-span.y, span.x)
	for k in 3:
		var first := c0 + step * 2 * k
		if (along_x and first % g >= g - 1) or (not along_x and first / g >= g - 1):
			continue
		var list := PackedInt32Array([first, first + step])
		if not _camp_cells_free(list, busy):
			continue
		var a := cell_center(first)
		var b := cell_center(first + step)
		var pos := Vector3((a.x + b.x) * 0.5, 0.0, (a.z + b.z) * 0.5)
		pos.y = height(pos.x, pos.z)
		_add("camp_palisade", pos, yaw, list, {"built": false, "blocks": false, "camp": base_i, "model": "camp_palisade"})
		for c in list:
			busy[int(c)] = true


## Сегмент частокола: две соседние клетки вдоль оси span, центр — между их центрами.
func _camp_palisade(at: Vector2, span: Vector2, base_i: int, busy: Dictionary) -> void:
	var g := Defs.GRID
	var c0 := cell_of(at.x, at.y)
	var along_x := absf(span.x) > absf(span.y)
	if along_x and c0 % g >= g - 1:
		return
	if not along_x and c0 / g >= g - 1:
		return
	var c1 := c0 + 1 if along_x else c0 + g
	var list := PackedInt32Array([c0, c1])
	if not _camp_cells_free(list, busy):
		return
	var a := cell_center(c0)
	var b := cell_center(c1)
	var pos := Vector3((a.x + b.x) * 0.5, 0.0, (a.z + b.z) * 0.5)
	pos.y = height(pos.x, pos.z)
	# Пролёт модели смотрит вдоль оси, как сегмент стены вдоль своей стороны.
	var yaw := atan2(-span.y, span.x)
	_add("camp_palisade", pos, yaw, list, {"built": false, "blocks": false, "camp": base_i, "model": "camp_palisade"})
	for c in list:
		busy[int(c)] = true


## Клетки площадки — открытое поле и не заняты другим строением.
func _camp_cells_free(list: PackedInt32Array, busy: Dictionary) -> bool:
	for c in list:
		if cells[int(c)] != OPEN or busy.has(int(c)):
			return false
	return true


## Дальний пояс: залежи, рощи, одиночные деревья, валуны и кусты той же густоты, что в старом поле.
func _build_belt() -> void:
	_belt_on = true
	for t in _taken:
		_belt_take(t)
	for site in BELT_SITES:
		var kind: String = site["kind"]
		var at := _belt_anchor(site["at"], 8.0 if kind == "crystal" else 5.0)
		if not at.is_finite():
			continue
		var placed := 0
		var tries := 0
		while placed < int(site["n"]) and tries < 200:
			tries += 1
			var a := _rng.randf() * TAU
			var d := _rng.randf_range(2.0, 9.0)
			var x := at.x + cos(a) * d
			var z := at.y + sin(a) * d
			if not _belt_spot(x, z, 2.4):
				continue
			_node(kind, kind + "_node", x, z, _rng.randf_range(0.9, 1.2))
			placed += 1
		if kind == "crystal":
			_ruins(at)
		_belt_take(Vector3(at.x, at.y, 3.0))
	for forest in BELT_FORESTS:
		var at: Vector2 = forest["at"] + Vector2(_rng.randf_range(-8.0, 8.0), _rng.randf_range(-8.0, 8.0))
		var kinds: Array = forest["kinds"]
		var placed := 0
		var tries := 0
		while placed < int(forest["n"]) and tries < 900:
			tries += 1
			var a := _rng.randf() * TAU
			var d := sqrt(_rng.randf()) * float(forest["r"])
			var x := at.x + cos(a) * d
			var z := at.y + sin(a) * d
			if not _belt_spot(x, z, 1.7):
				continue
			_node("tree", _pick_tree(x, z, kinds), x, z, _rng.randf_range(0.85, 1.25))
			placed += 1
	var reach := Defs.HALF - BELT_EDGE
	var trees := ["tree_oak_a", "tree_oak_b", "tree_birch", "tree_pine_a", "tree_pine_b", "tree_oak_c", "tree_pine_c", "tree_willow", "tree_apple", "tree_pine_bent"]
	var rocks := ["rock_a", "rock_a", "rock_b", "rock_b", "rock_c"]
	var count := 0
	var guard := 0
	while count < int(BELT_LOOSE["tree"]) and guard < 8000:
		guard += 1
		var x := _rng.randf_range(-reach, reach)
		var z := _rng.randf_range(-reach, reach)
		if not _belt_spot(x, z, 2.5):
			continue
		_node("tree", _pick_tree(x, z, trees), x, z, _rng.randf_range(0.8, 1.3))
		count += 1
	count = 0
	guard = 0
	while count < int(BELT_LOOSE["rock"]) and guard < 10000:
		guard += 1
		var x := _rng.randf_range(-reach, reach)
		var z := _rng.randf_range(-reach, reach)
		if not _belt_spot(x, z, 2.0):
			continue
		_node("rock", rocks[_rng.randi() % rocks.size()], x, z, _rng.randf_range(0.7, 1.4))
		count += 1
	count = 0
	guard = 0
	while count < int(BELT_LOOSE["bush"]) and guard < 12000:
		guard += 1
		var x := _rng.randf_range(-reach, reach)
		var z := _rng.randf_range(-reach, reach)
		if not _belt_spot(x, z, 1.0):
			continue
		_deco(_pick_bush(), x, z, _rng.randf() * TAU, _rng.randf_range(0.8, 1.5), 0.0)
		count += 1
	# Хутора последними в поясе: новые вызовы генератора ничего уже стоящее не сдвигают,
	# а место домикам и утвари резервирует та же сетка занятых кругов.
	_build_homesteads()


## Хутор: двор с двумя-тремя домиками и утварью вокруг. Домики — залежи-укрытия
## (виды izba, shed, barn и новые cottage/smokehouse/granary в Defs.NODES), утварь —
## декор без преграды. Центру двора хватает общей проверки места, каждому дому и
## каждой вещи — своей: где тесно, там просто пусто. Целый двор считается за хутор,
## пустой пропуск не тратит попытку.
func _build_homesteads() -> void:
	var kinds := ["izba", "shed", "barn", "cottage", "smokehouse", "granary"]
	var props := ["fence_jug", "haystack", "sack_pile", "trash_heap", "fence_jug", "barrel", "crate"]
	var reach := Defs.HALF - BELT_EDGE - 10.0
	var placed := 0
	var guard := 0
	while placed < HOMESTEADS and guard < 200:
		guard += 1
		var ax := _rng.randf_range(-reach, reach)
		var az := _rng.randf_range(-reach, reach)
		# Двор широкий, но проверять его целиком слишком строго: свободных кругов
		# по 8 м в поясе почти нет. Центру хватает места дома, остальное расходится
		# по своим проверкам: где тесно, там просто пусто.
		if not _belt_spot(ax, az, 3.0, true):
			continue
		var houses := 2 + _rng.randi() % 2
		var base_a := _rng.randf() * TAU
		# Сначала план двора: места домов проверяются и друг против друга. Двор с одним
		# домиком — не хутор: не ставим ничего, иначе пояс зарастал бы одиночными сараями.
		var spots: Array[Vector2] = []
		for i in houses:
			var a := base_a + TAU * i / houses + _rng.randf_range(-0.4, 0.4)
			var d := _rng.randf_range(4.0, 7.0)
			var x := ax + cos(a) * d
			var z := az + sin(a) * d
			if not _belt_spot(x, z, 2.8, true):
				continue
			var clash := false
			for s2 in spots:
				if Vector2(x - s2.x, z - s2.y).length() < 5.6:
					clash = true
					break
			if not clash:
				spots.append(Vector2(x, z))
		if spots.size() < 2:
			continue
		for i in spots.size():
			# Виды по кругу, а не жребий: иначе на малом зерне весь пояс выходил в один вид.
			var kind: String = kinds[(placed + i) % kinds.size()]
			_node(kind, kind, spots[i].x, spots[i].y, 1.0)
		for model in props:
			for _try in 4:
				var a := _rng.randf() * TAU
				var d := _rng.randf_range(2.5, 9.5)
				var x := ax + cos(a) * d
				var z := az + sin(a) * d
				if not _belt_spot(x, z, 1.2):
					continue
				_deco(model, x, z, _rng.randf() * TAU, _rng.randf_range(0.9, 1.1), 0.7)
				break
		placed += 1


## Ближайшее к задуманному годное место: кольца по 6 м, без случайности.
func _belt_anchor(want: Vector2, radius: float) -> Vector2:
	for ring in 6:
		var steps := maxi(ring * 8, 1)
		for k in steps:
			var a := TAU * k / steps
			var p := want + Vector2(cos(a), sin(a)) * 6.0 * ring
			if _belt_spot(p.x, p.y, radius):
				return p
	return Vector2(INF, INF)


func _belt_spot(x: float, z: float, radius: float, off_trail := false) -> bool:
	if maxf(absf(x), absf(z)) <= BELT_FROM:
		return false
	return _wild_spot(x, z, radius, off_trail, 0.05)


func _wild_spot(x: float, z: float, radius: float, off_trail: bool, mask_limit: float) -> bool:
	if maxf(absf(x), absf(z)) > Defs.HALF - BELT_EDGE:
		return false
	# Тропинки в расчёт берут хутора и пролесок: выбраковка диких деревьев и камней
	# меняет преграды пояса, а с ними траектории волн (поймано на night_flow(5)).
	if absf(z - river_z(x)) < 9.0 or road_mask(x, z) > mask_limit or (off_trail and trail_mask(x, z) > mask_limit) or on_base_lane(x, z, BELT_LANE):
		return false
	var p := Vector2(x, z)
	for raw in Defs.BASES:
		var base: Dictionary = raw
		for key in ["gate", "stock", "shelter"]:
			var at: Vector3 = base[key]
			if p.distance_to(Vector2(at.x, at.z)) < BELT_BASE:
				return false
	for raw in Defs.CAMPS:
		var camp: Dictionary = raw
		var at: Vector3 = camp["at"]
		if p.distance_to(Vector2(at.x, at.z)) < 20.0:
			return false
	var h := height(x, z)
	if absf(height(x + 2.0, z) - h) + absf(height(x, z + 2.0) - h) > 1.6:
		return false
	var c := Vector2i(floori(x / 8.0), floori(z / 8.0))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key := Vector2i(c.x + dx, c.y + dz)
			if not _belt_grid.has(key):
				continue
			for t: Vector3 in _belt_grid[key]:
				if Vector2(x - t.x, z - t.y).length() < t.z + radius:
					return false
	return true


## Круг ложится во все квадраты, которые задевает: тогда поиску хватает соседних квадратов,
## пока радиус места не больше 8 м.
func _belt_take(t: Vector3) -> void:
	for cx in range(floori((t.x - t.z) / 8.0), floori((t.x + t.z) / 8.0) + 1):
		for cz in range(floori((t.y - t.z) / 8.0), floori((t.y + t.z) / 8.0) + 1):
			var key := Vector2i(cx, cz)
			if not _belt_grid.has(key):
				_belt_grid[key] = []
			_belt_grid[key].append(t)


## Прямая от ворот базы к замку. Волна идёт по ней, лес и валуны её не перегораживают.
static func on_base_lane(x: float, z: float, width: float) -> bool:
	var p := Vector2(x, z)
	for raw in Defs.BASES:
		var base: Dictionary = raw
		var gate: Vector3 = base["gate"]
		var a := Vector2(gate.x, gate.z)
		var t := clampf(p.dot(a) / a.length_squared(), 0.0, 1.0)
		if p.distance_to(a * t) < width:
			return true
	return false


## Чаша на крыше донжона. Клеток нет: цитадель уже занята донжоном, путь к камню души не меняется.
## В начале партии не построена — игрок покупает её. Зерно не трогаем: своего генератора нет.
func _build_nest() -> void:
	var keep := Vector3(0.0, 0.0, -6.6)
	for item in structs:
		var s: Dictionary = item
		if String(s["kind"]) == "keep":
			keep = s["pos"]
			break
	var top := float(Defs.STRUCT["keep"]["top"])
	_add("griffin_nest", Vector3(keep.x, top, keep.z), 0.0, PackedInt32Array(), {"built": false, "blocks": false, "model": "griffin_nest"})
