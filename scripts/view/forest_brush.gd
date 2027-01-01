class_name ForestBrush
extends RefCounted
## Низкие гибкие деревца под пологом леса. В мире нет ни их коллизий, ни запаса древесины.

class Stem:
	var pos: Vector3
	var basis: Basis
	var tone: Color
	var mesh: MultiMesh
	var index: int
	var on_plot := false
	var covered := false
	var bend := Vector2.ZERO
	var speed := Vector2.ZERO
	var target := Vector2.ZERO

const REACH := 1.24
const HEIGHT := 1.84

var _cells: Dictionary[int, Stem] = {}
var _bent: Dictionary[int, Stem] = {}
var _batches: Array[MultiMesh] = []
var _plots := 0


func build(parent: Node3D, st: GameState) -> void:
	# На месте срубленного дерева остаётся пень. Даже при позднем входе
	# поросль вокруг него должна совпасть с той, что была до первого взмаха.
	var map := st.map
	var reserved := PackedByteArray()
	reserved.resize(Defs.GRID * Defs.GRID)
	for n: Dictionary in map.nodes:
		_reserve(reserved, n.pos, 2.65 if n.kind == "tree" else 2.1)
	for d: Dictionary in map.decor:
		if not NatureView.LIFE_MODELS.has(d.model):
			_reserve(reserved, d.pos, 1.85)
	for plot: Dictionary in map.structs:
		for cell: int in plot.cells:
			_reserve(reserved, WorldMap.cell_center(cell), 2.7)
		if plot.has("watch_alt"):
			_reserve(reserved, plot.watch_alt, 2.7)
	_plots = map.structs.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = map.seed_value + 1139
	var groups := {}
	for grove: Dictionary in WorldMap.FORESTS + WorldMap.BELT_FORESTS:
		for n: Dictionary in map.nodes:
			if n.kind != "tree":
				continue
			var anchor := Vector2(n.pos.x, n.pos.z)
			if anchor.distance_to(grove.at) > grove.r:
				continue
			for i in 7:
				var p := anchor + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(3.1, 6.1)
				var cell := WorldMap.cell_of(p.x, p.y)
				if reserved[cell] != 0 or map.cells[cell] != WorldMap.OPEN:
					continue
				var center := WorldMap.cell_center(cell)
				var x := center.x + rng.randf_range(-0.39, 0.39)
				var z := center.z + rng.randf_range(-0.39, 0.39)
				if not _woodland(x, z):
					continue
				reserved[cell] = 1
				var stem := Stem.new()
				stem.pos = Vector3(x, 0, z)
				var width := rng.randf_range(0.76, 1.12)
				stem.basis = Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(width, rng.randf_range(0.74, 1.19), width))
				stem.tone = Color(0, 0, rng.randf(), rng.randf_range(0.82, 1.12))
				_cells[cell] = stem
				var key := Vector2i((Vector2(x, z) / TerrainView.CHUNK).floor())
				if not groups.has(key):
					groups[key] = []
				groups[key].append(stem)
	var mesh := _sapling()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/forest_brush.gdshader")
	mat.set_shader_parameter("height", HEIGHT)
	for group: Array in groups.values():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = group.size()
		mm.visible_instance_count = group.size()
		for i in group.size():
			var stem: Stem = group[i]
			stem.index = i
			stem.mesh = mm
			mm.set_instance_custom_data(i, stem.tone)
			_place(st, stem)
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = mm
		batch.material_override = mat
		batch.extra_cull_margin = 1.8
		batch.visibility_range_end = 110.0
		batch.visibility_range_end_margin = 10.0
		parent.add_child(batch)
		_batches.append(mm)
	_new_plots(st)


func _reserve(mask: PackedByteArray, pos: Vector3, radius: float) -> void:
	var cell := WorldMap.cell_of(pos.x, pos.z)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var i := cell + dz * Defs.GRID + dx
			if i >= 0 and i < mask.size():
				var p := WorldMap.cell_center(i)
				if Vector2(p.x - pos.x, p.z - pos.z).length_squared() < radius * radius:
					mask[i] = 1


func _woodland(x: float, z: float) -> bool:
	var far := maxf(absf(x), absf(z))
	if far <= Defs.PLANT_FAR + Defs.PLANT_GAP or far > Defs.HALF - WorldMap.BELT_EDGE:
		return false
	if absf(z - WorldMap.river_z(x)) < 10.0 or WorldMap.on_base_lane(x, z, WorldMap.BELT_LANE):
		return false
	return WorldMap.road_mask(x, z) == 0.0 and WorldMap.trail_mask(x, z) == 0.0


func set_density(f: float) -> void:
	for mm in _batches:
		mm.visible_instance_count = roundi(mm.instance_count * f)


func _place(st: GameState, stem: Stem) -> void:
	var x := stem.pos.x
	var z := stem.pos.z
	stem.pos.y = st.ground(x, z)
	stem.covered = stem.on_plot or st.map.crater_depth(x, z) > 0.16
	var basis := stem.basis.scaled(Vector3.ZERO) if stem.covered else stem.basis
	stem.mesh.set_instance_transform(stem.index, Transform3D(basis, stem.pos))


## Мини-склад появляется посреди партии. Для его площадки хватит местной проверки.
func _new_plots(st: GameState) -> void:
	for i in range(_plots, st.structs.size()):
		for cell: int in st.structs[i].cells:
			var center := WorldMap.cell_center(cell)
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var stem: Stem = _cells.get(cell + dz * Defs.GRID + dx)
					if stem != null and Vector2(stem.pos.x - center.x, stem.pos.z - center.z).length_squared() < 4.0:
						stem.on_plot = true
						_place(st, stem)
	_plots = st.structs.size()


func crater(st: GameState, x: float, z: float, radius: float) -> void:
	var reach := radius * 1.5 + Defs.CELL
	var lo := WorldMap.cell_of(x - reach, z - reach)
	var hi := WorldMap.cell_of(x + reach, z + reach)
	for row in range(lo / Defs.GRID, hi / Defs.GRID + 1):
		for column in range(lo % Defs.GRID, hi % Defs.GRID + 1):
			var cell := row * Defs.GRID + column
			if _cells.has(cell):
				_place(st, _cells[cell])


## После прохода продолжают качаться только задетые стволы. Шаг пружины
## дробим независимо от частоты кадров, чтобы она не расходилась при просадках.
func step(st: GameState, fog: FogView, dt: float) -> void:
	if st.structs.size() != _plots:
		_new_plots(st)
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount >= 0 or not h.pos.is_finite() or not fog.seen(h.pos.x, h.pos.z):
			continue
		var cell := WorldMap.cell_of(h.pos.x, h.pos.z)
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var key := cell + dz * Defs.GRID + dx
				var stem: Stem = _cells.get(key)
				if stem == null or stem.covered or stem.index >= stem.mesh.visible_instance_count:
					continue
				var d := Vector2(stem.pos.x - h.pos.x, stem.pos.z - h.pos.z)
				if d.length_squared() > REACH * REACH or absf(stem.pos.y - h.pos.y) > 1.0:
					continue
				var dir := d.normalized() if d.length_squared() > 0.001 else Vector2.from_angle(-h.yaw)
				stem.target += dir * (1.25 * (1.0 - smoothstep(0.18, REACH, d.length())))
				_bent[key] = stem
	if _bent.is_empty():
		return
	var steps := clampi(ceili(dt * 90.0), 1, 12)
	var step_time := minf(dt, 0.12) / steps
	for key: int in _bent.keys():
		var stem := _bent[key]
		var target := stem.target.limit_length(1.25)
		stem.target = Vector2.ZERO
		for i in steps:
			stem.speed += ((target - stem.bend) * 280.0 - stem.speed * 16.0) * step_time
			stem.bend += stem.speed * step_time
		var settled := target == Vector2.ZERO and stem.bend.length_squared() + stem.speed.length_squared() < 0.0001
		if stem.covered or not fog.seen(stem.pos.x, stem.pos.z) or settled:
			stem.speed = Vector2.ZERO
			stem.bend = Vector2.ZERO
			_bent.erase(key)
		var data := stem.tone
		data.r = stem.bend.x
		data.g = stem.bend.y
		stem.mesh.set_instance_custom_data(stem.index, data)


## Открытая тонкая развилка с отдельными сложенными листьями. У добываемых
## tree_thin крона сплошная, а высота почти вдвое больше.
func _sapling() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stem := Vector3(0, -0.09, 0)
	for i in 9:
		var t := i / 8.0
		var height := lerpf(0.45, HEIGHT, t)
		var tip := Vector3(0.13 * t + 0.044 * sin(t * TAU), height, 0.07 * sin(t * PI))
		var radius := lerpf(0.051, 0.012, t)
		_twig(st, stem, tip, radius + 0.005, radius)
		stem = tip
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.39)
		var end := tip + axis * (0.48 - t * 0.31) + Vector3.UP * (0.18 + t * 0.13)
		_twig(st, tip, end, 0.021, 0.008)
		for j in 3:
			var root := tip.lerp(end, 0.61 + j * 0.18)
			var dir := axis.rotated(Vector3.UP, [1.17, -1.06, 0.0][j]) + Vector3.UP * (0.35 + 0.26 * sin(i * 2.7 + j))
			_leaf(st, root, dir * (0.39 - t * 0.11), lerpf(0.26, 0.95, t))
	_leaf(st, stem, Vector3(-0.17, 0.35, 0.09), 1.0)
	st.index()
	return st.commit()


func _twig(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float) -> void:
	var axis := a.direction_to(b)
	var cross := axis.cross(Vector3.FORWARD).normalized()
	for i in 5:
		var n := cross.rotated(axis, TAU * i / 5.0)
		var m := cross.rotated(axis, TAU * (i + 1) / 5.0)
		var tint := Color("#925c33").srgb_to_linear().lerp(Color("#d7a86b").srgb_to_linear(), b.y / HEIGHT)
		st.set_color(tint)
		st.set_normal((n + m).normalized())
		for p: Vector3 in [a + n * r0, b + n * r1, b + m * r1, b + m * r1, a + m * r0, a + n * r0]:
			st.add_vertex(p)


func _leaf(st: SurfaceTool, root: Vector3, length: Vector3, light: float) -> void:
	var side := length.cross(Vector3.UP) * 0.355
	var mid := root + length * 0.47
	var rib := mid + Vector3.UP * 0.071
	var tip := root + length
	var tint := Color("#40773b").srgb_to_linear().lerp(Color("#b5d74d").srgb_to_linear(), light)
	for edge: Vector3 in [mid + side, mid - side]:
		var n := length.cross(edge - rib).normalized()
		st.set_normal(n if n.y > 0.0 else -n)
		for p: Vector3 in [root, edge, rib, rib, edge, tip]:
			st.set_color(tint * (0.62 if p == root else 1.18 if p == rib else 1.0))
			st.add_vertex(p)
