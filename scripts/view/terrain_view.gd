class_name TerrainView
extends Node3D
## Земля, вода и трава. Земля порезана на куски, чтобы после воронки перестраивать только задетые.

const _MoatView := preload("res://scripts/view/moat_view.gd")
const CHUNK := 24
const GRASS_CHUNK := 48.0
const OUTER := 120.0            # на сколько метров земля продолжается за игровым полем
const OUTER_STEP := 4.0
const WATER_HALF := Vector2i(int(Defs.HALF + OUTER), 24)
const WATER_Z := -62

var map: WorldMap
var noise_tex: NoiseTexture2D

var _chunks := {}
var _moats := {}
var _cuts := {}
var _shallow_material: ShaderMaterial
var _scorch := PackedFloat32Array()
var _roads := PackedVector2Array()
var _plots := PackedByteArray()
var _mat: ShaderMaterial
var _tone := FastNoiseLite.new()
const _CliffView := preload("res://scripts/view/cliff_view.gd")
var _cliffs: Array[_CliffView] = []
# Материал рва отдаём стенам отдельно. Руслу нужны глубина и расстояние до стрежня.
var water_material: ShaderMaterial
var _river: ShaderMaterial
var _depth: Image
var _bed: ImageTexture
var _fish: RiverFish
var _grass: Array = []          # по кускам: {"mm": MultiMesh, "pos": PackedVector3Array}
var _rng := RandomNumberGenerator.new()


func prepare_grass(p_map: WorldMap) -> void:
	map = p_map
	_rng.seed = map.seed_value + 99
	_tone.seed = map.seed_value + 3
	_tone.frequency = 0.02
	var noise := FastNoiseLite.new()
	noise.seed = 4
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	noise_tex = NoiseTexture2D.new()
	noise_tex.width = 512
	noise_tex.height = 512
	noise_tex.seamless = true
	noise_tex.noise = noise
	_mark_roads()
	_build_grass()


func build_ground(craters: Array) -> void:
	_scorch.resize(WorldMap.N * WorldMap.N)
	# Высоты уже восстановлены в GameState. До сборки кусков crater только
	# убирает траву и наносит или смывает гарь в порядке событий.
	for c: Array in craters:
		crater(c[0], c[1], c[2], c[3])
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/terrain.gdshader")
	_mat.set_shader_parameter("noise_tex", noise_tex)
	_mat.set_shader_parameter("field_offset", Vector2(map.seed_value % 101, map.seed_value % 137) * 0.071)
	var count := int(ceil((WorldMap.N - 1) / float(CHUNK)))
	for cz in count:
		for cx in count:
			_build_chunk(cx, cz)
	_build_outer()
	var earth := StandardMaterial3D.new()
	earth.vertex_color_use_as_albedo = true
	earth.vertex_color_is_srgb = true
	earth.cull_mode = BaseMaterial3D.CULL_DISABLED
	earth.roughness = 0.94
	for at: Vector3 in map.cliffs:
		var face := _CliffView.new()
		add_child(face)
		face.build(map, at, earth)
		_cliffs.append(face)
	_build_water()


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


## В маске карты середина тракта плоская. Для колей нужно расстояние до оси в метрах.
## Проходим только вдоль отрезков, один раз и для всех кусков, включая будущие воронки.
func _mark_roads() -> void:
	_roads.resize(WorldMap.N * WorldMap.N)
	_roads.fill(Vector2(6.0, 1.0))
	for road: Array in WorldMap.ROADS:
		for i in road.size() - 1:
			var a: Vector2 = road[i]
			var b: Vector2 = road[i + 1]
			var lo := Vector2i((a.min(b) - Vector2.ONE * 6.0).max(-Vector2.ONE * Defs.HALF))
			var hi := Vector2i((a.max(b) + Vector2.ONE * 6.0).min(Vector2.ONE * Defs.HALF))
			for z in range(lo.y, hi.y + 1):
				for x in range(lo.x, hi.x + 1):
					var p := Vector2(x, z)
					var j := int(z + Defs.HALF) * WorldMap.N + int(x + Defs.HALF)
					var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
					# В месте примыкания другой дороги следы колёс затоптаны.
					var end := minf(p.distance_to(road.front()), p.distance_to(road.back()))
					_roads[j] = Vector2(minf(_roads[j].x, d), minf(_roads[j].y, smoothstep(1.6, 4.5, end)))


func _build_chunk(cx: int, cz: int) -> void:
	var key := Vector2i(cx, cz)
	var x0 := cx * CHUNK
	var z0 := cz * CHUNK
	var w := mini(CHUNK, WorldMap.N - 1 - x0)
	var d := mini(CHUNK, WorldMap.N - 1 - z0)
	var uv := PackedVector2Array()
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
			var j := gz * WorldMap.N + gx
			var road := _roads[j]
			var slope := 1.0 - n.y
			var wear := (1.0 - minf(1.0, _scorch[j])) * (1.0 - smoothstep(0.08, 0.2, slope))
			wear *= smoothstep(6.5, 10.0, absf(z - WorldMap.river_z(x)))
			uv.append(Vector2(road.x, road.y * wear))
			colors.append(_color(x, z, h, slope, _scorch[j], road.x))
	for iz in d:
		for ix in w:
			if not _cuts.is_empty() and _cuts.has((z0 + iz) * WorldMap.N + x0 + ix):
				continue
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
	arrays[Mesh.ARRAY_TEX_UV] = uv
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


func _color(x: float, z: float, h: float, slope: float, scorch: float, road_dist: float) -> Color:
	var t := _tone.get_noise_2d(x, z) * 0.5 + 0.5
	var c := Color("#497838").lerp(Color("#85a646"), t)
	var dry := smoothstep(0.55, 0.8, _tone.get_noise_2d(x * 2.3 + 40.0, z * 2.3) * 0.5 + 0.5)
	c = c.lerp(Color("#a09f55"), dry * 0.6)
	var alpha := 1.0
	c = c.lerp(Color("#96774f"), (1.0 - smoothstep(1.8, 4.6, road_dist)) * 0.92)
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
	c = c.lerp(Color("#33291f"), minf(1.0, scorch) * 0.85)
	if scorch > 1.0:
		c = c.lerp(Color("#181a21"), scorch - 1.0)
	var lin := c.srgb_to_linear()
	lin.a = alpha
	return lin


func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(WATER_HALF * 2)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.position = Vector3(0, WorldMap.WATER_Y, WATER_Z)
	water_material = ShaderMaterial.new()
	water_material.shader = load("res://shaders/water.gdshader")
	water_material.set_shader_parameter("noise_tex", noise_tex)
	_depth = Image.create(WATER_HALF.x * 2 + 1, WATER_HALF.y * 2 + 1, false, Image.FORMAT_RGH)
	_update_depth(-WATER_HALF.x, WATER_HALF.x)
	_bed = ImageTexture.create_from_image(_depth)
	_river = water_material.duplicate()
	_river.set_shader_parameter("river", true)
	_river.set_shader_parameter("bed", _bed)
	_river.set_shader_parameter("river_z", float(WATER_Z))
	mi.material_override = _river
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_fish = RiverFish.new()
	_fish.setup(map, _river)
	add_child(_fish)


## Вдоль русла — с шагом сетки карты. R хранит поперечную координату,
## G — расстояние до дна. За игровой границей годится приближённый профиль.
func _update_depth(left: int, right: int) -> void:
	for x in range(maxi(left, -WATER_HALF.x), mini(right, WATER_HALF.x) + 1):
		var center := WorldMap.river_z(x)
		for iz in _depth.get_height():
			var z := iz + WATER_Z - WATER_HALF.y
			var offset := z - center
			var depth := 1.0 - smoothstep(3.5, 7.5, absf(offset))
			if absi(x) <= Defs.HALF:
				depth = WorldMap.WATER_Y - map.heights[int(z + Defs.HALF) * WorldMap.N + int(x + Defs.HALF)]
			_depth.set_pixel(x + WATER_HALF.x, iz, Color(offset, depth, 0))


## Часы партии останавливаются при паузе. Встроенный TIME в шейдерах продолжал бы идти.
func tick_water(clock: float, camera: Camera3D, fog: FogView, night: float) -> void:
	set_moat_clock(clock)
	water_material.set_shader_parameter("clock", clock)
	_river.set_shader_parameter("clock", clock)
	_fish.swim(clock, camera, fog, night)


# ---------- трава и мелочь ----------

func _mark_plots() -> void:
	_plots.resize(Defs.GRID * Defs.GRID)
	for plot: Dictionary in map.structs:
		for cell: int in plot["cells"]:
			_plots[cell] = 1
	# У пашни нет занятых клеток. Оставляем свободным и проход вокруг неё.
	for center: Vector2 in Defs.FARM_CENTERS:
		var margin := Defs.FARM_HALF + Vector2.ONE * Defs.CELL
		for z in range(int(center.y - margin.y), int(center.y + margin.y)):
			for x in range(int(center.x - margin.x), int(center.x + margin.x)):
				_plots[WorldMap.cell_of(x, z)] = 1


func _grass_ok(x: float, z: float, lo: float, hi: float, in_patch: bool) -> bool:
	var far := maxf(absf(x), absf(z))
	if far < lo or far > hi or _plots[WorldMap.cell_of(x, z)] != 0:
		return false
	if far < Defs.RING + 6.0 and minf(absf(x), absf(z)) < 2.6:
		return false
	# Только у обочины уточняем расстояние до оси по всем отрезкам дороги.
	var j := roundi(z + Defs.HALF) * WorldMap.N + roundi(x + Defs.HALF)
	if _roads[j].x < 4.0 and WorldMap.road_mask(x, z) > 0.47:
		return false
	if WorldMap.trail_mask(x, z) > 0.3:
		return false
	var h := map.height(x, z)
	# В сухих низинах у замка оставляем отдельные куртины, у воды — голый берег.
	if h < -0.15 and (not in_patch or absf(z - WorldMap.river_z(x)) < 14.0):
		return false
	return absf(map.height(x + 1.0, z) - h) + absf(map.height(x, z + 1.0) - h) < 0.7


func _build_grass() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/grass.gdshader")
	mat.set_shader_parameter("noise_tex", noise_tex)
	_mark_plots()
	var patches := _meadow_patches()
	_scatter("", _blade_mesh(true), 30000, mat, 0.7, 1.65, patches[""])
	# Цветы и грибы тоже прореживает set_grass_density.
	for extra in [["flower_red", 900], ["flower_yellow", 900], ["mushroom", 250]]:
		if Models.has(extra[0]):
			_scatter(extra[0], null, int(extra[1]), mat, 0.8, 1.4, patches[extra[0]])
	# Дальний пояс той же густоты: попыток больше во столько раз, во сколько шире квадрат.
	# После старого поля, чтобы трава в нём не сдвинулась.
	var reach := Defs.HALF - WorldMap.BELT_EDGE
	var more := (reach * reach) / (86.0 * 86.0)
	_scatter("", _blade_mesh(false), int(34000 * more), mat, 0.9, 1.9, PackedVector2Array(), WorldMap.BELT_FROM, reach)
	for extra in [["flower_red", 900], ["flower_yellow", 900], ["mushroom", 250]]:
		if Models.has(extra[0]):
			_scatter(extra[0], null, int(int(extra[1]) * more), mat, 0.8, 1.4, PackedVector2Array(), WorldMap.BELT_FROM, reach)


## На обочинах куртины вытянуты вдоль дороги. В лугу между ними больше просветов.
func _meadow_patches() -> Dictionary:
	var patches := {"": PackedVector2Array(), "flower_red": PackedVector2Array(),
		"flower_yellow": PackedVector2Array(), "mushroom": PackedVector2Array()}
	for road: Array in WorldMap.ROADS:
		for i in road.size() - 1:
			var a: Vector2 = road[i]
			var b: Vector2 = road[i + 1]
			var along := a.direction_to(b)
			for side: float in [-1.0, 1.0]:
				var offset := _rng.randf_range(0.5, 3.0)
				while offset < a.distance_to(b):
					var p := a + along * offset + along.orthogonal() * (side * _rng.randf_range(3.55, 5.15))
					if maxf(absf(p.x), absf(p.y)) < 68.0:
						_patch(patches, p, along, true)
					offset += _rng.randf_range(1.8, 4.9)
	for i in 370:
		var p := Vector2(_rng.randf_range(-55, 55), _rng.randf_range(-55, 55))
		if maxf(absf(p.x), absf(p.y)) > Defs.RING + 1.0:
			_patch(patches, p, Vector2.RIGHT.rotated(_rng.randf() * TAU), false)
	return patches


func _patch(patches: Dictionary, p: Vector2, along: Vector2, roadside: bool) -> void:
	var span := _rng.randf_range(0.7, 1.8)
	var count := _rng.randi_range(10, 22) if roadside else _rng.randi_range(6, 14)
	for i in count:
		patches[""].append(p + along * _rng.randf_range(-span, span) + along.orthogonal() * _rng.randf_range(-0.55, 0.55))
	if _rng.randf() < (0.68 if roadside else 0.29):
		var kind := "flower_yellow" if _rng.randf() < 0.62 else "flower_red"
		for i in _rng.randi_range(4, 9):
			patches[kind].append(p + along * _rng.randf_range(-span, span) * 0.65 + along.orthogonal() * _rng.randf_range(-0.38, 0.38))


## lo и hi — квадратное кольцо от центра. Пояс за старым полем рисуется только вблизи камеры:
## его травы втрое больше, чем в старом поле.
func _scatter(model: String, fallback: Mesh, total: int, mat: Material, s0: float, s1: float, patches: PackedVector2Array, lo: float = 30.5, hi: float = 86.0) -> void:
	var mesh: Mesh = fallback
	var base := Transform3D.IDENTITY
	var got := Models.mesh_of(model) if model != "" else []
	if not got.is_empty():
		mesh = got[0]
		base = got[1]
	if mesh == null:
		return
	var buckets := {}
	for i in total + patches.size():
		var p := Vector2(_rng.randf_range(-hi, hi), _rng.randf_range(-hi, hi)) if i < total else patches[i - total]
		var x := p.x
		var z := p.y
		if not _grass_ok(x, z, lo, hi, i >= total):
			continue
		var key := Vector2i(int(floor((x + Defs.HALF) / GRASS_CHUNK)), int(floor((z + Defs.HALF) / GRASS_CHUNK)))
		if not buckets.has(key):
			buckets[key] = PackedVector3Array()
		var pos := Vector3(x, map.height(x, z), z)
		if i >= total and not buckets[key].is_empty():
			# Иначе низкое качество скроет все куртины в конце списка.
			var j := _rng.randi_range(0, buckets[key].size() - 1)
			buckets[key].append(buckets[key][j])
			buckets[key][j] = pos
		else:
			buckets[key].append(pos)
	for key in buckets:
		var pts: PackedVector3Array = buckets[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = pts.size()
		for i in pts.size():
			var s := _rng.randf_range(s0, s1)
			var height := _rng.randf_range(0.8, 1.25)
			var v := _rng.randf_range(0.82, 1.15)
			var warm := _rng.randf_range(0.0, 0.22)
			if lo < WorldMap.BELT_FROM:
				if model == "":
					var dry := smoothstep(-0.35, 0.35, _tone.get_noise_2d(pts[i].x * 8.0, pts[i].z * 8.0))
					warm = dry * 0.61
					height *= lerpf(1.1, 0.64, dry)
				elif model.begins_with("flower"):
					s *= 1.34
			var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * height, s))
			mm.set_instance_transform(i, Transform3D(basis, pts[i]) * base)
			mm.set_instance_custom_data(i, Color(v + warm, v + warm * 0.4, v - warm * 0.5, 1.0))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if lo >= WorldMap.BELT_FROM:
			mmi.visibility_range_end = 120.0
			mmi.visibility_range_end_margin = 20.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)
		# Ключ куска храним: воронке нужны только пучки задетых кусков, а не вся трава поля.
		_grass.append({"mm": mm, "pos": pts, "key": key})


## Доля видимых пучков от настроек графики. Точки в куске разбросаны случайно,
## поэтому первые N дают ровное прореживание без перестройки.
func set_grass_density(f: float) -> void:
	if _river != null:
		_river.set_shader_parameter("detail", f)
		_fish.set_density(f)
	for item in _grass:
		var mm: MultiMesh = item["mm"]
		mm.visible_instance_count = int(mm.instance_count * f)


func _blade_mesh(nearby: bool) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var low := Color("#284925").srgb_to_linear()
	var high := Color("#95c353").srgb_to_linear()
	for i in 5:
		var a := i * 2.4
		var lean := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a)) * (0.062 if nearby else 0.045)
		var root := lean * 0.05 - Vector3.UP * 0.025
		var tip := lean * (0.38 - 0.06 * i) + Vector3.UP * (0.26 + 0.085 * i)
		st.set_normal(Vector3.UP)
		if nearby:
			# Широкий лист с перегибом, в дальнем поясе оставляем один треугольник.
			var bend := root + (tip - root) * 0.34 - lean * 0.055
			var leaf := low.lerp(high, 0.1 + 0.03 * i)
			st.set_color(low)
			st.add_vertex(root)
			st.set_color(leaf)
			st.add_vertex(bend - side)
			st.add_vertex(bend + side)
			st.add_vertex(bend - side)
			st.add_vertex(bend + side)
			st.set_color(high)
			st.add_vertex(tip)
			continue
		st.set_color(low)
		st.add_vertex(root - side)
		st.set_color(low)
		st.add_vertex(root + side)
		st.set_color(high)
		st.add_vertex(tip)
	st.index()
	return st.commit()


# ---------- воронки ----------

func crater(x: float, z: float, radius: float, depth: float = 1.0) -> void:
	var r := radius * 1.5
	var charred := 2.0 if is_equal_approx(radius, Defs.POWDER_CRATER) and is_equal_approx(depth, Defs.POWDER_DEPTH) else 1.0
	if _bed != null and absf(z - WATER_Z) <= WATER_HALF.y + r:
		_update_depth(floori(x - r), ceili(x + r))
		_bed.update(_depth)
	for ditch: _MoatView in _moats.values():
		if ditch.touches(x, z, r + 2.0):
			ditch.refresh(true)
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
					_scorch[i] = maxf(_scorch[i], (1.0 - d * d) * charred)
				else:
					_scorch[i] = maxf(0.0, _scorch[i] - 0.4 * (1.0 - d * d))
	for cz in range((z0 - 1) / CHUNK, (z1 + 1) / CHUNK + 1):
		for cx in range((x0 - 1) / CHUNK, (x1 + 1) / CHUNK + 1):
			if _chunks.has(Vector2i(cx, cz)):
				_build_chunk(cx, cz)
	for face in _cliffs:
		if face.touches(x, z, r):
			face.rebuild()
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


## Один раз снимаем землю и траву над выемкой. Глубина, подвоз земли
## и расчистка меняют только сетку самой секции, не всю полосу рельефа.
func sync_moat(st: GameState, wall: GameState.Struct) -> bool:
	var ditch: _MoatView = _moats.get(wall.id)
	if ditch != null:
		ditch.refresh()
		return false
	ditch = _MoatView.new()
	add_child(ditch)
	if _shallow_material == null:
		_shallow_material = water_material.duplicate() as ShaderMaterial
		_shallow_material.set_shader_parameter("deep", Color("397970"))
		_shallow_material.set_shader_parameter("shallow", Color("90b789"))
	ditch.setup(st, wall, water_material, _shallow_material)
	_moats[wall.id] = ditch
	var changed := {}
	for cell: int in st.moat_owner:
		if st.moat_owner[cell] != wall:
			continue
		var pos := WorldMap.cell_center(cell)
		var gx := int(pos.x + Defs.HALF - Defs.CELL * 0.5)
		var gz := int(pos.z + Defs.HALF - Defs.CELL * 0.5)
		for row in int(Defs.CELL):
			for col in int(Defs.CELL):
				_cuts[(gz + row) * WorldMap.N + gx + col] = true
				changed[Vector2i((gx + col) / CHUNK, (gz + row) / CHUNK)] = true
	for key: Vector2i in changed:
		_build_chunk(key.x, key.y)
	ditch.refresh()
	_clear_moat_grass(st, wall)
	return true


func set_moat_clock(t: float) -> void:
	if _shallow_material != null:
		_shallow_material.set_shader_parameter("clock", t)


func _clear_moat_grass(st: GameState, wall: GameState.Struct) -> void:
	var at := Vector2(wall.pos.x, wall.pos.z) + Vector2.ONE * Defs.HALF
	var margin := (wall.cells.size() + Defs.RING_MOAT_DEPTH + 1) * Defs.CELL
	var lo := Vector2i(((at - Vector2.ONE * margin) / GRASS_CHUNK).floor())
	var hi := Vector2i(((at + Vector2.ONE * margin) / GRASS_CHUNK).floor())
	for item: Dictionary in _grass:
		var key: Vector2i = item.key
		if key.x < lo.x or key.x > hi.x or key.y < lo.y or key.y > hi.y:
			continue
		var pts: PackedVector3Array = item.pos
		var mm: MultiMesh = item.mm
		for i in pts.size():
			var p := pts[i]
			if st.moat_at(WorldMap.cell_of(p.x, p.z)):
				mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), p))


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
