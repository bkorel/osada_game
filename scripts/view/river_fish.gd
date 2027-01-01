class_name RiverFish
extends MultiMeshInstance3D
## Стаи держатся стрежня. Одна геометрия на всю реку, в буфер идут только видимые рыбы.

const BORDER := 9.0      # крайние 8 м карты помечены скалой, ещё метр для хвоста
const TURN := 1.9
const LAG := [0.0, 1.36, 2.18, 3.75, 4.65, 6.12]
const LANE := [0.0, 0.81, -0.66, 0.51, -0.8, -0.06]

var _map: WorldMap
var _mat: ShaderMaterial
var _routes: Array[Vector4] = []    # центры разворотов, скорость, начальный путь
var _count := LAG.size()


func setup(map: WorldMap, water: ShaderMaterial) -> void:
	_map = map
	_mat = water.duplicate()
	_mat.set_shader_parameter("shoal", true)
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Путь целиком остаётся в глубокой воде, в том числе после разрушения моста.
	var obstacles: Array[Vector2] = [Vector2(WorldMap.FORD_X, 8.5), Vector2(Defs.HALF, BORDER)]
	for x: float in WorldMap.BRIDGE_X:
		obstacles.append(Vector2(x, 5.0))
	for d: Dictionary in map.decor:
		if d.model == "mill":
			obstacles.append(Vector2(d.pos.x, 7.0))
	obstacles.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = map.seed_value + 347
	var left := -Defs.HALF + BORDER
	for obstacle in obstacles:
		var span := obstacle.x - obstacle.y - left
		if span >= 10.0:
			var groups := maxi(1, roundi(span / 21.5))
			var width := span / groups
			for i in groups:
				var a := left + i * width + 3.1
				var b := left + (i + 1) * width - 3.1
				_routes.append(Vector4(a, b, rng.randf_range(1.28, 1.86), rng.randf_range(0.0, 2.0 * (b - a) + TAU * TURN)))
		left = maxf(left, obstacle.x + obstacle.y)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _fish_mesh()
	multimesh.instance_count = LAG.size() * _routes.size()
	multimesh.visible_instance_count = 0
	extra_cull_margin = 1.5


func set_density(f: float) -> void:
	_count = 2 + roundi(f * (LAG.size() - 2))
	_mat.set_shader_parameter("detail", f)


## Оба разворота — полуокружности. При переходе с прямой на дугу сохраняется касательная.
func _point(route: Vector4, distance: float, lane: float) -> Vector3:
	var span := route.y - route.x
	var half := span + PI * TURN
	var d := fposmod(distance, half * 2.0)
	var sign_x := 1.0
	if d >= half:
		d -= half
		sign_x = -1.0
	var angle := maxf(0.0, d - span) / TURN
	var x := route.x if sign_x > 0.0 else route.y
	x += sign_x * (minf(d, span) + (TURN + lane) * sin(angle))
	var z := WorldMap.river_z(x) - sign_x * (TURN + lane) * cos(angle)
	z += 0.26 * sin(x * 0.61 + route.w)
	return Vector3(x, WorldMap.WATER_Y, z)


func swim(clock: float, camera: Camera3D, fog: FogView, night: float) -> void:
	var drawn := 0
	var eye := camera.global_position
	for route in _routes:
		if absf(eye.x - (route.x + route.y) * 0.5) > 100.0:
			continue
		for i in _count:
			var phase := route.w + i * 2.39
			var distance: float = route.w + clock * route.z - LAG[i] + 0.23 * sin(clock * 1.37 + phase)
			var lane: float = LANE[i] + 0.15 * sin(clock * 1.09 + phase)
			var p := _point(route, distance, lane)
			if eye.distance_squared_to(p) > 10000.0 or not fog.seen(p.x, p.z):
				continue
			var forward := _point(route, distance + 0.12, lane) - _point(route, distance - 0.12, lane)
			var dir := forward.normalized()
			if not _deep(p) or not _deep(p + dir) or not _deep(p - dir):
				continue
			var size := 1.04 if i == 0 else 0.89 + 0.11 * sin(phase * 1.74)
			var basis := Basis.looking_at(dir).scaled(Vector3.ONE * size)
			multimesh.set_instance_transform(drawn, Transform3D(basis, p))
			# Фаза хвоста, окраска и погружение. Вожак крупнее и ярче.
			var depth := 0.36 + 0.105 * sin(clock * 1.47 + phase)
			var gold := 1.0 if i == 0 else 0.43 + 0.42 * sin(phase * 4.7)
			multimesh.set_instance_custom_data(drawn, Color(fposmod(phase, TAU), gold, depth, 1.0))
			drawn += 1
	multimesh.visible_instance_count = drawn
	if drawn > 0:
		_mat.set_shader_parameter("clock", clock)
		_mat.set_shader_parameter("moon", smoothstep(0.0, 1.0, night))


func _deep(p: Vector3) -> bool:
	return _map.cells[WorldMap.cell_of(p.x, p.z)] == WorldMap.WATER and _map.height(p.x, p.z) < WorldMap.WATER_Y - 0.55


## Спина, бока и брюшко — кольца сужающихся сечений. В локальных координатах нос смотрит в −Z.
func _fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv(Vector2.ZERO)
	st.set_uv2(Vector2.ZERO)
	var rings := [Vector3(-0.74, 0.024, 0.024), Vector3(-0.58, 0.136, 0.118),
		Vector3(-0.34, 0.189, 0.164), Vector3(-0.08, 0.184, 0.157),
		Vector3(0.22, 0.123, 0.098), Vector3(0.48, 0.042, 0.051)]
	for i in rings.size() - 1:
		for j in 10:
			for v: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1),
					Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var ring: Vector3 = rings[i + v.x]
				var a := TAU * (j + v.y) / 10.0
				var n := Vector3(sin(a), cos(a), 0.0)
				var tone := 0.36 if n.y > 0.95 else (1.0 if n.y > 0.2 else 0.66)
				st.set_color(Color(tone, tone, tone))
				st.set_normal(n)
				st.add_vertex(Vector3(n.x * ring.y, n.y * ring.z, ring.x))
	st.set_normal(Vector3.UP)
	for side: float in [-1.0, 1.0]:
		# Развилка хвоста, парные плавники и глаз над светлой боковой полосой.
		st.set_color(Color(0.91, 0.47, 0.26))
		for p: Vector3 in [Vector3(-0.038, 0.0, 0.42), Vector3(0.052, 0.0, 0.42), Vector3(0.245, 0.025, 0.82),
				Vector3(-0.038, 0.0, 0.42), Vector3(0.245, 0.025, 0.82), Vector3(0.0, -0.015, 0.66),
				Vector3(0.14, 0.04, -0.35), Vector3(0.32, -0.03, -0.05), Vector3(0.14, 0.01, -0.12),
				Vector3(0.075, 0.02, 0.11), Vector3(0.185, -0.03, 0.30), Vector3(0.055, 0.0, 0.24)]:
			st.add_vertex(Vector3(p.x * side, p.y, p.z))
		st.set_color(Color(0.028, 0.04, 0.052))
		for offset: Vector2 in [Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0), Vector2(1, 0), Vector2(0, 1)]:
			st.add_vertex(Vector3((0.114 + offset.x * 0.043) * side, 0.113 - offset.x * 0.039, -0.52 + offset.y * 0.053))
	st.set_color(Color(1.0, 0.78, 0.46))
	for p: Vector3 in [Vector3(0.0, 0.13, -0.21), Vector3(0.032, 0.235, 0.14), Vector3(0.0, 0.095, 0.24)]:
		st.add_vertex(p)
	# Короткий след на поверхности и тень на дне едут вместе с рыбой.
	st.set_uv2(Vector2(1, 0))
	for p: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 2), Vector2(-1, -1), Vector2(1, 2), Vector2(-1, 2)]:
		st.set_uv(p)
		st.add_vertex(Vector3(p.x, 0, p.y))
	st.index()
	return st.commit()
