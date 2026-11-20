class_name TerrainView
extends Node3D
## Земля, вода и трава. Земля порезана на куски, чтобы после воронки перестраивать только задетые.

const CHUNK := 24
const GRASS_CHUNK := 48.0
const OUTER := 120.0            # на сколько метров земля продолжается за игровым полем
const OUTER_STEP := 4.0

var map: WorldMap
var noise_tex: NoiseTexture2D

var _chunks := {}
var _scorch := PackedFloat32Array()
var _mat: ShaderMaterial
var _tone := FastNoiseLite.new()
var _grass: Array = []          # по кускам: {"mm": MultiMesh, "pos": PackedVector3Array}
var _rng := RandomNumberGenerator.new()


func build(p_map: WorldMap) -> void:
	map = p_map
	_rng.seed = map.seed_value + 99
	_tone.seed = map.seed_value + 3
	_tone.frequency = 0.02
	_scorch.resize(WorldMap.N * WorldMap.N)
	var noise := FastNoiseLite.new()
	noise.seed = 4
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	noise_tex = NoiseTexture2D.new()
	noise_tex.width = 512
	noise_tex.height = 512
	noise_tex.seamless = true
	noise_tex.noise = noise
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/terrain.gdshader")
	_mat.set_shader_parameter("noise_tex", noise_tex)
	var count := int(ceil((WorldMap.N - 1) / float(CHUNK)))
	for cz in count:
		for cx in count:
			_build_chunk(cx, cz)
	_build_outer()
	_build_water()
	_build_grass()


## Земля за игровым полем: грубая сетка гор и леса. По ней никто не ходит,
## она нужна, чтобы у края карты камера видела мир, а не пустой фон.
func _build_outer() -> void:
	var half := Defs.HALF + OUTER
	var n := int(half * 2.0 / OUTER_STEP) + 1
	var hs := PackedFloat32Array()
	hs.resize(n * n)
	for iz in n:
		for ix in n:
			var x := ix * OUTER_STEP - half
			var z := iz * OUTER_STEP - half
			# вершины под самим полем утоплены: они прячут шов между грубой и подробной сеткой
			var under := maxf(absf(x), absf(z)) < Defs.HALF - 0.5
			hs[iz * n + ix] = map.height_any(x, z) - (2.0 if under else 0.0)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	for iz in n:
		for ix in n:
			var x := ix * OUTER_STEP - half
			var z := iz * OUTER_STEP - half
			var h := hs[iz * n + ix]
			var hx := hs[iz * n + mini(ix + 1, n - 1)] - hs[iz * n + maxi(ix - 1, 0)]
			var hz := hs[mini(iz + 1, n - 1) * n + ix] - hs[maxi(iz - 1, 0) * n + ix]
			var nrm := Vector3(-hx, OUTER_STEP * 2.0, -hz).normalized()
			verts.append(Vector3(x, h, z))
			normals.append(nrm)
			colors.append(_outer_color(x, z, h, 1.0 - nrm.y))
	var hole := Defs.HALF - OUTER_STEP + 0.01
	for iz in n - 1:
		for ix in n - 1:
			var x0 := ix * OUTER_STEP - half
			var z0 := iz * OUTER_STEP - half
			if x0 > -hole and x0 + OUTER_STEP < hole and z0 > -hole and z0 + OUTER_STEP < hole:
				continue
			var a := iz * n + ix
			var b := a + 1
			var c := a + n
			var e := c + 1
			idx.append_array([a, b, c, b, e, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Цвет скалы: слоистый, темнее к подножию обрыва.
func _rock(h: float) -> Color:
	var c := Color("#8a8579").lerp(Color("#5b5750"), smoothstep(-2.0, -15.0, h))
	return c.darkened(0.1 * (0.5 + 0.5 * sin(h * 2.6)))


func _outer_color(x: float, z: float, h: float, slope: float) -> Color:
	var t := _tone.get_noise_2d(x, z) * 0.5 + 0.5
	var c := Color("#4d7333").lerp(Color("#6f9443"), t)
	c = c.lerp(Color("#96774f"), WorldMap.road_mask(x, z) * 0.92)
	c = c.lerp(Color("#8a6d48"), WorldMap.trail_mask(x, z) * 0.75)
	var dr := absf(z - WorldMap.river_z(x))
	if dr < 14.0:
		c = c.lerp(Color("#b9a878"), 1.0 - smoothstep(-0.55, 0.25, h))
		c = c.lerp(Color("#4c5f58"), 1.0 - smoothstep(-1.5, -0.8, h))
	c = c.lerp(_rock(h), smoothstep(0.1, 0.24, slope))
	# каменная кромка поля продолжается наружу и сходит на нет
	var edge := maxf(absf(x), -z)
	c = c.lerp(Color("#7d786e"), smoothstep(Defs.HALF - 10.0, Defs.HALF - 5.0, edge) * (1.0 - smoothstep(Defs.HALF + 1.0, Defs.HALF + 14.0, edge)))
	c = c.lerp(Color("#dfe3e6"), smoothstep(27.0, 36.0, h))
	var lin := c.srgb_to_linear()
	lin.a = 1.0
	return lin


func _build_chunk(cx: int, cz: int) -> void:
	var key := Vector2i(cx, cz)
	var x0 := cx * CHUNK
	var z0 := cz * CHUNK
	var w := mini(CHUNK, WorldMap.N - 1 - x0)
	var d := mini(CHUNK, WorldMap.N - 1 - z0)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	for iz in d + 1:
		for ix in w + 1:
			var gx := x0 + ix
			var gz := z0 + iz
			var x := gx - Defs.HALF
			var z := gz - Defs.HALF
			var h := map.heights[gz * WorldMap.N + gx]
			var hx := map.height(x + 1.0, z) - map.height(x - 1.0, z)
			var hz := map.height(x, z + 1.0) - map.height(x, z - 1.0)
			var n := Vector3(-hx, 2.0, -hz).normalized()
			verts.append(Vector3(x, h, z))
			normals.append(n)
			colors.append(_color(x, z, h, 1.0 - n.y, _scorch[gz * WorldMap.N + gx]))
	for iz in d:
		for ix in w:
			var a := iz * (w + 1) + ix
			var b := a + 1
			var c := a + (w + 1)
			var e := c + 1
			idx.append_array([a, b, c, b, e, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _mat)
	var mi: MeshInstance3D = _chunks.get(key)
	if mi == null:
		mi = MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_chunks[key] = mi
	mi.mesh = mesh


func _color(x: float, z: float, h: float, slope: float, scorch: float) -> Color:
	var t := _tone.get_noise_2d(x, z) * 0.5 + 0.5
	var c := Color("#587f36").lerp(Color("#7fa348"), t)
	var dry := smoothstep(0.55, 0.8, _tone.get_noise_2d(x * 2.3 + 40.0, z * 2.3) * 0.5 + 0.5)
	c = c.lerp(Color("#a09f55"), dry * 0.6)
	var alpha := 1.0
	c = c.lerp(Color("#96774f"), WorldMap.road_mask(x, z) * 0.92)
	c = c.lerp(Color("#8a6d48"), WorldMap.trail_mask(x, z) * 0.75)
	var dr := absf(z - WorldMap.river_z(x))
	if dr < 14.0:
		c = c.lerp(Color("#b9a878"), 1.0 - smoothstep(-0.55, 0.25, h))
		c = c.lerp(Color("#4c5f58"), 1.0 - smoothstep(-1.5, -0.8, h))
	c = c.lerp(_rock(h), smoothstep(0.16, 0.3, slope))
	var edge := maxf(absf(x), -z)       # каменная кромка — у гор; на юге вместо гор обрыв
	c = c.lerp(Color("#7d786e"), smoothstep(Defs.HALF - 10.0, Defs.HALF - 5.0, edge))
	var box := maxf(absf(x), absf(z))
	if box < 31.0:
		c = c.lerp(Color("#84704f"), 1.0 - smoothstep(26.5, 31.0, box))
	if box < 24.2:
		c = Color("#8d877a").lerp(Color("#7f796d"), t)
		alpha = 0.0
	if box < 10.2:
		c = Color("#b4ac9b").lerp(Color("#a59d8d"), t)
	if box > 24.0 and box < 28.5 and absf(x) < 2.4 and z > 0.0:
		c = Color("#8d877a")
		alpha = 0.0
	c = c.lerp(Color("#33291f"), scorch * 0.85)
	var lin := c.srgb_to_linear()
	lin.a = alpha
	return lin


func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2((Defs.HALF + OUTER) * 2.0, 48.0)     # русло гуляет на ±9 м, берега подняты до 34 м от него
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.position = Vector3(0, WorldMap.WATER_Y, -62.0)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	mat.set_shader_parameter("noise_tex", noise_tex)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ---------- трава и мелочь ----------

func _grass_ok(x: float, z: float, lo: float, hi: float) -> bool:
	var far := maxf(absf(x), absf(z))
	if far < lo or far > hi:
		return false
	if WorldMap.road_mask(x, z) > 0.15:
		return false
	if WorldMap.trail_mask(x, z) > 0.3:
		return false
	var h := map.height(x, z)
	if h < -0.15:
		return false
	return absf(map.height(x + 1.0, z) - h) + absf(map.height(x, z + 1.0) - h) < 0.7


func _build_grass() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/grass.gdshader")
	mat.set_shader_parameter("noise_tex", noise_tex)
	_scatter("", _blade_mesh(), 34000, mat, 0.9, 1.9, true)
	# Цветы и грибы тоже режет set_grass_density (track=true): густота от настроек графики.
	for extra in [["flower_red", 900], ["flower_yellow", 900], ["mushroom", 250]]:
		if Models.has(extra[0]):
			_scatter(extra[0], null, int(extra[1]), mat, 0.8, 1.4, true)
	# Дальний пояс той же густоты: попыток больше во столько раз, во сколько шире квадрат.
	# После старого поля, чтобы трава в нём не сдвинулась.
	var reach := Defs.HALF - WorldMap.BELT_EDGE
	var more := (reach * reach) / (86.0 * 86.0)
	_scatter("", _blade_mesh(), int(34000 * more), mat, 0.9, 1.9, true, WorldMap.BELT_FROM, reach)
	for extra in [["flower_red", 900], ["flower_yellow", 900], ["mushroom", 250]]:
		if Models.has(extra[0]):
			_scatter(extra[0], null, int(int(extra[1]) * more), mat, 0.8, 1.4, true, WorldMap.BELT_FROM, reach)


## lo и hi — квадратное кольцо от центра. Пояс за старым полем рисуется только вблизи камеры:
## его травы втрое больше, чем в старом поле.
func _scatter(model: String, fallback: Mesh, total: int, mat: Material, s0: float, s1: float, track: bool, lo: float = 29.0, hi: float = 86.0) -> void:
	var mesh: Mesh = fallback
	var base := Transform3D.IDENTITY
	var got := Models.mesh_of(model) if model != "" else []
	if not got.is_empty():
		mesh = got[0]
		base = got[1]
	if mesh == null:
		return
	var buckets := {}
	for _i in total:
		var x := _rng.randf_range(-hi, hi)
		var z := _rng.randf_range(-hi, hi)
		if not _grass_ok(x, z, lo, hi):
			continue
		var key := Vector2i(int(floor((x + Defs.HALF) / GRASS_CHUNK)), int(floor((z + Defs.HALF) / GRASS_CHUNK)))
		if not buckets.has(key):
			buckets[key] = PackedVector3Array()
		buckets[key].append(Vector3(x, map.height(x, z), z))
	for key in buckets:
		var pts: PackedVector3Array = buckets[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = pts.size()
		for i in pts.size():
			var s := _rng.randf_range(s0, s1)
			var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.8, 1.25), s))
			mm.set_instance_transform(i, Transform3D(basis, pts[i]) * base)
			var v := _rng.randf_range(0.82, 1.15)
			var warm := _rng.randf_range(0.0, 0.22)
			mm.set_instance_custom_data(i, Color(v + warm, v + warm * 0.4, v - warm * 0.5, 1.0))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if lo > 29.0:
			mmi.visibility_range_end = 120.0
			mmi.visibility_range_end_margin = 20.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)
		if track:
			# Ключ куска храним: воронке нужны только пучки задетых кусков, а не вся трава поля.
			_grass.append({"mm": mm, "pos": pts, "key": key})


## Доля видимых пучков от настроек графики. Точки в куске разбросаны случайно,
## поэтому первые N дают ровное прореживание без перестройки.
func set_grass_density(f: float) -> void:
	for item in _grass:
		var mm: MultiMesh = item["mm"]
		mm.visible_instance_count = int(mm.instance_count * f)


func _blade_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var low := Color("#4f7f33").srgb_to_linear()
	var high := Color("#a3cc5a").srgb_to_linear()
	for i in 5:
		var a := i * TAU / 5.0 + 0.3
		var lean := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a)) * 0.045
		var root := lean * 0.07
		var tip := lean * (0.2 + 0.05 * (i % 2)) + Vector3(0, 0.42 + 0.08 * (i % 3), 0)
		st.set_normal(Vector3.UP)
		st.set_color(low)
		st.add_vertex(root - side)
		st.set_color(low)
		st.add_vertex(root + side)
		st.set_color(high)
		st.add_vertex(tip)
	return st.commit()


# ---------- воронки ----------

func crater(x: float, z: float, radius: float, depth: float = 1.0) -> void:
	var r := radius * 1.5
	var x0 := maxi(int(floor(x + Defs.HALF - r)), 0)
	var x1 := mini(int(ceil(x + Defs.HALF + r)), WorldMap.N - 1)
	var z0 := maxi(int(floor(z + Defs.HALF - r)), 0)
	var z1 := mini(int(ceil(z + Defs.HALF + r)), WorldMap.N - 1)
	# Засыпка (depth < 0) гарь не добавляет, а постепенно смывает.
	for iz in range(z0, z1 + 1):
		for ix in range(x0, x1 + 1):
			var d := Vector2(ix - Defs.HALF - x, iz - Defs.HALF - z).length() / r
			if d < 1.0:
				var i := iz * WorldMap.N + ix
				if depth >= 0.0:
					_scorch[i] = maxf(_scorch[i], 1.0 - d * d)
				else:
					_scorch[i] = maxf(0.0, _scorch[i] - 0.4 * (1.0 - d * d))
	for cz in range((z0 - 1) / CHUNK, (z1 + 1) / CHUNK + 1):
		for cx in range((x0 - 1) / CHUNK, (x1 + 1) / CHUNK + 1):
			if _chunks.has(Vector2i(cx, cz)):
				_build_chunk(cx, cz)
	var k0 := Vector2i(int(floor((x - r + Defs.HALF) / GRASS_CHUNK)), int(floor((z - r + Defs.HALF) / GRASS_CHUNK)))
	var k1 := Vector2i(int(floor((x + r + Defs.HALF) / GRASS_CHUNK)), int(floor((z + r + Defs.HALF) / GRASS_CHUNK)))
	for item in _grass:
		var key: Vector2i = item["key"]
		if key.x < k0.x or key.x > k1.x or key.y < k0.y or key.y > k1.y:
			continue
		var pts: PackedVector3Array = item["pos"]
		var mm: MultiMesh = item["mm"]
		for i in pts.size():
			if absf(pts[i].x - x) < r and absf(pts[i].z - z) < r and Vector2(pts[i].x - x, pts[i].z - z).length() < radius * 1.25:
				mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), pts[i]))


## Куда на земле указывает луч из камеры.
func pick(origin: Vector3, dir: Vector3) -> Variant:
	var t := 0.0
	var prev := 0.0
	while t < 260.0:
		var p := origin + dir * t
		if p.y <= map.height(p.x, p.z):
			var lo := prev
			var hi := t
			for _i in 8:
				var mid := (lo + hi) * 0.5
				var q := origin + dir * mid
				if q.y <= map.height(q.x, q.z):
					hi = mid
				else:
					lo = mid
			return origin + dir * hi
		prev = t
		t += 0.6
	return null
