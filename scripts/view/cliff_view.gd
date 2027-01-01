extends MeshInstance3D
## Кромка среза остаётся в сетке WorldMap. На каждом уступе один общий меш
## слоёв, обломков породы, торчащих корней и останков древнего зверя.
const STRATA := [0.0, 0.075, 0.19, 0.32, 0.55, 0.61, 0.81, 1.0]
const SOILS := ["#81a441", "#503827", "#84502c", "#b66b41", "#da9965", "#935133", "#695247"]
const STONE := ["#8c7a6a", "#574740", "#987866", "#b0917a", "#8f8b7a"]
var _map: WorldMap
var _at: Vector3
var _rng := RandomNumberGenerator.new()
var _v := PackedVector3Array()
var _c := PackedColorArray()
var _n := PackedVector3Array()


func build(world: WorldMap, at: Vector3, material: Material) -> void:
	_map = world
	_at = at
	material_override = material
	rebuild()


func touches(x: float, z: float, r: float) -> bool:
	return absf(x - _at.x) <= 14.0 + r and absf(z - _at.z + 1.0) <= 3.0 + r


func rebuild() -> void:
	_rng.seed = hash([_map.seed_value, _at, 527])
	var prev := PackedVector3Array()
	for i in range(-13, 14):
		var x := _at.x + i
		var edge := PackedVector3Array()
		for j in STRATA.size():
			var t: float = STRATA[j]
			var u := 0.0
			if t > 0 and t < 1:
				# Прослойка песчаника то сходит на нет, то выходит целой линзой.
				u = sin(x * 0.47 + _at.z + t) * 0.072 * sin(t * PI)
				u += _rng.randf_range(-0.015, 0.015)
				if j == 5:
					u += 0.042 * sin(x * 0.71 + _at.z)
			var p := _face(x, t + u)
			if j > 0 and j < STRATA.size() - 1:
				p.z += _rng.randf_range(-0.035, 0.11)
			if j == 0:
				p.y += 0.025
				p.z -= 0.06
			if j == STRATA.size() - 1:
				p.y -= 0.12
			edge.append(p)
			if j > 0 and not prev.is_empty():
				var col := Color(SOILS[j - 1]).lerp(Color("#6f4737"), (0.5 + 0.5 * sin(x * 0.42 + _at.z + t)) * 0.28)
				if j == 5:
					col = col.lerp(Color("#935133"), smoothstep(0.08, 0.83, cos(x * 0.68 + _at.z)))
				col *= _rng.randf_range(0.87, 1.08)
				_tri(prev[j - 1], prev[j], edge[j - 1], col)
				_tri(edge[j - 1], prev[j], edge[j], col * 0.97)
		prev = edge
		if i == 13:
			continue
		for k in 4:
			var ax := x + _rng.randf()
			var turf := _face(ax, 0.0)
			var tip := turf + Vector3(_rng.randf_range(-0.23, 0.23), _rng.randf_range(0.18, 0.53), _rng.randf_range(-0.10, 0.19))
			_tri(turf - Vector3(0.12, 0.04, 0), turf + Vector3(0.12, -0.04, 0), tip, Color("#91b84b") * _rng.randf_range(0.73, 1.15))
		if _rng.randf() < 0.62:
			_stick(_face(x, 0.07), _face(x + 0.12, 0.19), 0.038, Color("#493323"))
			_stick(_face(x + 0.12, 0.19), _face(x - 0.08, 0.23), 0.025, Color("#493323"))
		var pile := 0.5 + 0.5 * sin(1.3 * x + _at.z)
		for k in (4 if pile > 0.7 else 2):
			var d := _rng.randf_range(0.10, 0.30) + 0.18 * pile
			var where := _face(x + _rng.randf(), _rng.randf_range(0.38, 0.94))
			if k == 0 or k > 1:
				where.z = _at.z + _rng.randf_range(-0.2, 0.45 + pile * 0.93)
				where.y = _map.height(where.x, where.z)
				d *= 1.55 if k == 0 else 0.52
			_rock(where, Vector3(1.4, 0.85, 0.89) * d, Color(STONE[_rng.randi() % STONE.size()]))
	if int(_at.x / 2) % 3 != 0 and _at.y >= 5.5:
		_fossil()
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = _v
	data[Mesh.ARRAY_NORMAL] = _n
	data[Mesh.ARRAY_COLOR] = _c
	var stone := ArrayMesh.new()
	stone.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	mesh = stone
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_c = PackedColorArray()


## Вершины сетки через метр. Выступ наружу не даёт земле перекрывать срез.
func _face(x: float, t: float) -> Vector3:
	var high := _map.height(x, _at.z - 2.0)
	var low := _map.height(x, _at.z)
	var mid := _map.height(x, _at.z - 1.0)
	var h := lerpf(high, low, t)
	var z := _at.z - 1.0
	if h > mid:
		z -= (h - mid) / maxf(high - mid, 0.01)
	else:
		z += (mid - h) / maxf(mid - low, 0.01)
	var edge := sin(PI * t)
	return Vector3(x, h, z + 0.08 + edge * (0.35 + 0.09 * sin(x * 4.7 + t * 12.3)))


func _tri(a: Vector3, b: Vector3, c: Vector3, ink: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	var dye := Color(ink.r, ink.g, ink.b)
	for v: Vector3 in [a, c, b]:
		_v.append(v)
		_n.append(n)
		_c.append(dye)


func _rock(p: Vector3, r: Vector3, ink: Color) -> void:
	var start := _rng.randf() * PI
	var prev := Vector3.ZERO
	var first := Vector3.ZERO
	for j in 7:
		var a := start + TAU * j / 6.0
		var point := p + Vector3(sin(a), _rng.randf_range(-0.25, 0.26), cos(a)) * r
		if j == 0:
			first = point
		else:
			if j == 6:
				point = first
			_tri(prev, point, p + r * Vector3(0.18, 1, 0.15), ink)
			_tri(point, prev, p - r * Vector3(0.06, 0.88, 0), ink * 0.78)
		prev = point


func _stick(a: Vector3, b: Vector3, thickness: float, ink: Color) -> void:
	var axis := (b - a).normalized()
	var edge := axis.cross(Vector3.BACK).normalized() * thickness
	var last := edge
	for i in range(1, 6):
		var next := edge.rotated(axis, i * TAU / 5.0)
		_tri(a + last, a + next, b + last, ink)
		_tri(b + last, a + next, b + next, ink)
		last = next


## Череп, позвоночник и рёбра должны читаться со штатной камеры.
func _fossil() -> void:
	var ivory := Color("#e4c99d")
	var x := _at.x + _rng.randf_range(-3.6, -1.2)
	var head := _face(x - 0.58, 0.37) + Vector3.BACK * 0.23
	_rock(head, Vector3(0.69, 0.50, 0.39), ivory)
	_rock(head + Vector3(-0.55, -0.16, 0.05), Vector3(0.57, 0.21, 0.29), ivory)
	_rock(head + Vector3(-0.12, 0.03, 0.32), Vector3(0.19, 0.20, 0.09), Color("#4c382f"))
	_stick(head + Vector3(-0.97, -0.47, 0.24), head + Vector3(0.18, -0.38, 0.20), 0.089, ivory)
	var last := head
	for i in 11:
		var ax := x + i * 0.43
		var d := 0.38 + 0.055 * sin(i * 0.48) + i * 0.009
		var bone := _face(ax, d) + Vector3.BACK * 0.24
		_rock(bone, Vector3(0.21, 0.19, 0.15), ivory)
		_stick(last, bone, 0.085, ivory.darkened(0.15))
		last = bone
		if i > 0 and i < 8:
			var rib := bone
			for j in range(1, 5):
				var t := j / 4.0
				var p := _face(ax + 0.21 * sin(t * PI) + 0.08 * t, d + t * (0.32 - i * 0.024))
				p.z += 0.24 + 0.1 * sin(t * PI)
				_stick(rib, p, 0.088 - 0.04 * t, ivory)
				rib = p
