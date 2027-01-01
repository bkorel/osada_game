extends Node3D
## Ложе заменяет вырезанный прямоугольник земли. Вершины кромки совпадают
## с метровой сеткой карты, поэтому после попадания стык не расходится.

var wall: GameState.Struct
var _state: GameState
var _clay := false
var _map: WorldMap
var _origin: Vector3
var _along: Vector3
var _out: Vector3
var _lane: float
var _length := int(Defs.RING - Defs.CELL * 0.5)
var _width := int(Defs.RING_MOAT_DEPTH * Defs.CELL)
var _bed: MeshInstance3D
var _pool: MeshInstance3D
var _shallow_water: ShaderMaterial
var _deep_water: ShaderMaterial
var _bank: MeshInstance3D
var _soil: StandardMaterial3D
var _tier := -1
var _loads := -1
var _builder: SurfaceTool


func setup(st: GameState, s: GameState.Struct, water: ShaderMaterial, shallow: ShaderMaterial) -> void:
	wall = s
	_deep_water = water
	_shallow_water = shallow
	_state = st
	_map = st.map
	var x := Vector3.RIGHT * signf(s.pos.x)
	var z := Vector3.BACK * signf(s.pos.z)
	var horizontal := absf(s.pos.z) > absf(s.pos.x)
	_along = x if horizontal else z
	_out = z if horizontal else x
	_origin = _out * (Defs.RING + Defs.CELL * 0.5) + _along * Defs.CELL
	_lane = (WorldMap.cell_center(st.moat_lane(s)) - _origin).dot(_along)
	_soil = StandardMaterial3D.new()
	_soil.vertex_color_use_as_albedo = true
	_soil.roughness = 0.96
	_soil.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bed = _surface(_soil)
	_pool = _surface(water)
	_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bank = _surface(_soil)


func _surface(mat: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.material_override = mat
	add_child(part)
	return part


func touches(x: float, z: float, r: float) -> bool:
	var v := Vector3(x, 0.0, z) - _origin
	var u := v.dot(_along)
	var d := v.dot(_out)
	return u >= -r and u <= _length + r and d >= -r and d <= _width + r


func refresh(ground_changed := false) -> void:
	var clay := _state.clay_protects(wall)
	if _clay != clay:
		_clay = clay
		ground_changed = true
	if not ground_changed and _tier == wall.tier and _loads == wall.moat_fill:
		return
	if ground_changed or _tier != wall.tier:
		_tier = wall.tier
		_begin()
		if wall.tier == 2:
			_shallows()
		else:
			_cliff()
		_shore()
		_finish(_bed)
		_pool.material_override = _shallow_water if wall.tier == 2 else _deep_water
		_begin()
		_water()
		_finish(_pool)
	_loads = wall.moat_fill
	_bank.visible = _loads > 0
	if _bank.visible:
		_begin()
		_embankment()
		_finish(_bank)


func _begin() -> void:
	_builder = SurfaceTool.new()
	_builder.begin(Mesh.PRIMITIVE_TRIANGLES)


func _finish(part: MeshInstance3D) -> void:
	_builder.generate_normals()
	_builder.index()
	part.mesh = _builder.commit()
	_builder = null


func _vertex(at: Vector3, color: Color) -> void:
	_builder.set_color(color)
	_builder.add_vertex(at)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	var t := color.srgb_to_linear()
	if _along.cross(_out).y > 0.0:
		var swap := b
		b = d
		d = swap
	_vertex(a, t)
	_vertex(b, t)
	_vertex(c, t)
	_vertex(a, t)
	_vertex(c, t)
	_vertex(d, t)


func _point(u: float, v: float, drop := 0.0) -> Vector3:
	var p := _origin + _along * u + _out * v
	p.y = _map.height(p.x, p.z) - drop
	return p


func _shallow(u: float, v: float) -> Vector3:
	var p := _point(u, v)
	p.y -= GameState.moat_drop(p.x, p.z, GameState.SHALLOW)
	return p


func _shallows() -> void:
	for u in _length:
		for v in _width:
			var color := Color("907550").lerp(Color("b09b68"), 0.5 + 0.4 * sin(u * 57 + v * 9))
			_quad(_shallow(u, v), _shallow(u + 1, v), _shallow(u + 1, v + 1), _shallow(u, v + 1), color)


## На уступах меняем наклон и цвет породы. Внешние рёбра остаются на
## исходной высоте, у воды видна более тёмная полоса сырой земли.
func _cliff() -> void:
	var layers := [Vector2(0, 0), Vector2(0.18, 0.21), Vector2(0.20, 0.58),
		Vector2(0.37, 0.77), Vector2(0.42, 1.24), Vector2(0.55, 1.46), Vector2(0.65, Defs.RING_CLIFF)]
	var colors := [Color("927348"), Color("785a42"), Color("947354"), Color("624d3d"), Color("40332a"), Color("312b2a")]
	if _clay:
		colors = [Color("ff9c58"), Color("db6637"), Color("ec7840"), Color("ae482d"), Color("803c28"), Color("522a20")]
	var last := _rim(layers[0])
	for j in range(1, layers.size()):
		var row := _rim(layers[j])
		for i in row.size():
			var next := (i + 1) % row.size()
			var color: Color = colors[j - 1]
			_quad(last[i], last[next], row[next], row[i], color.darkened(0.11 + 0.1 * sin(i * 52 + j * 13)))
		last = row
	for u in _length:
		var opposite := _length * 2 + _width - u
		_quad(last[u], last[u + 1], last[opposite - 1], last[opposite], Color("50463b"))


func _rim(layer: Vector2) -> PackedVector3Array:
	var points := PackedVector3Array()
	var corners := [Vector2.ZERO, Vector2(_length, 0), Vector2(_length, _width), Vector2(0, _width)]
	for side in 4:
		var n := _length if side % 2 == 0 else _width
		var start: Vector2 = corners[side]
		var finish: Vector2 = corners[(side + 1) % 4]
		for i in n:
			var uv := start.lerp(finish, float(i) / n)
			var t := sin(points.size() * 14.7 + layer.y * 3.7)
			var inset := layer.x * (1.0 + 0.21 * t)
			var u := lerpf(inset, _length - inset, uv.x / _length)
			var v := lerpf(inset, _width - inset, uv.y / _width)
			points.append(_point(u, v, layer.y * (1.0 + t * 0.13)))
	return points


func _shore() -> void:
	for i in _length * 2:
		var t := sin(17.5 * i + 2.3 * i * i + wall.id)
		var u := 0.3 + 0.5 * i + 0.18 * t
		if _clay and wall.tier == 3:
			_stone(u, _width - 0.08, 0.32 + 0.05 * t, Color("ef7842"))
		if t > 0.1:
			_stone(u, 0.11, 0.11 + 0.19 * t, Color("766648"))
		if t < 0.25:
			_stone(u, _width - 0.08, 0.11 - 0.13 * t, Color("927752"))


## Скошенные грани на гребне насыпи и вывороченные камни у берега.
func _stone(u: float, v: float, r: float, tint: Color) -> void:
	var p := _point(u, v)
	var a := _along * r
	var b := _out * (0.72 * r)
	var h := Vector3.UP * (0.6 * r)
	var left := p - a - b - h
	var right := p + a - b - h
	var far := p + a + b - h
	var near := p - a + b - h
	var cap := p + h * (0.6 + 0.55 * sin(39.0 * v + 31.0 * u))
	var l := cap - 0.72 * a - 0.42 * b
	var r1 := cap + 0.51 * a - 0.68 * b
	var f := cap + 0.68 * a + 0.42 * b
	var n := cap - 0.36 * a + 0.78 * b
	_quad(l, r1, f, n, tint.lightened(0.16))
	_quad(left, right, r1, l, tint)
	_quad(right, far, f, r1, tint)
	_quad(far, near, n, f, tint)
	_quad(near, left, l, n, tint)


func _water_point(u: float, v: float) -> Vector3:
	var p := _point(u, v, 0.32 if wall.tier == 2 else 1.37)
	# Воронка меняет дно, не утягивая за собой поверхность воды.
	p.y += _map.crater_depth(p.x, p.z)
	return p


func _water() -> void:
	for i in _length:
		_quad(_water_point(i, 0), _water_point(i + 1, 0), _water_point(i + 1, _width), _water_point(i, _width), Color.WHITE)


## Вал растёт от внешнего берега. В пролёте видны насыпанные камни,
## узкая плоская середина ведёт к конкретному месту удара по секции.
func _embankment() -> void:
	var steps := Defs.RING_LOADS
	var stride := float(_width) / steps
	for i in _loads:
		var v := _width - (i + 1) * stride
		for j in 4:
			var u := _lane - 1.0 + j * 0.5
			var tone := Color("896440").lerp(Color("b38a54"), 0.5 + 0.44 * sin(i * 137 + j * 53))
			_quad(_crown(u, v), _crown(u + 0.5, v), _crown(u + 0.5, v + stride), _crown(u, v + stride), tone)
		for side: float in [-1.0, 1.0]:
			var u := _lane + side
			var foot := _lane + side * 1.45
			_quad(_crown(u, v), _point(foot, v, 2.1), _point(foot, v + stride, 2.1), _crown(u, v + stride), Color("96744e"))
			_stone(u - side * 0.09, v + 0.20, 0.31 + 0.10 * sin(17 * i + side), Color("88765a"))
	var end := _width - _loads * stride
	if end > 0.0:
		for j in 4:
			var u := _lane - 1.0 + j * 0.5
			var toe := maxf(0.0, end - 0.85)
			_quad(_crown(u + 0.5, end), _crown(u, end), _point(u, toe, 2.1), _point(u + 0.5, toe, 2.1), Color("87603e"))
			_stone(u + 0.24, end, 0.27 + 0.10 * j, Color("997c53"))


func _crown(u: float, v: float) -> Vector3:
	return _point(u, v, -0.085 - 0.07 * sin(u * 93.0 + v * 73.0))
