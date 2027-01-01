extends Node3D
## Дочерний узел UnitView. Ось колёс идёт за поясом уже сглаженной фигуры.

const RADIUS := 0.39
const TRACK_HALF := 0.66
const DRAWBAR := 1.48

static var _body: ArrayMesh
static var _wheel: ArrayMesh
static var _loads := {}

var _cargo: MeshInstance3D
var _amounts := Vector3i.ZERO
var _wheels: Array[MeshInstance3D] = []
var _axle := Vector3.ZERO
var _back := Vector3.ZERO


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_back = Vector3.ZERO


func _ready() -> void:
	if _body == null:
		_body = _make_body()
		_wheel = _make_wheel()
	_part(_body, 0.0)
	for side in [-1, 1]:
		_wheels.append(_part(_wheel, side * TRACK_HALF))
	_cargo = _part(null, 0.0)


func _part(mesh: Mesh, x: float) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position.x = x
	add_child(part)
	return part


func sync(wood: int, stone: int, iron: int, dt: float) -> void:
	_load_cart(Vector3i(wood, stone, iron))
	var worker := get_parent_node_3d()
	var size := worker.scale.x
	var facing := worker.basis.z.normalized()
	var hitch := worker.position + facing * (0.11 * size)
	var back := facing
	var follow := _back != Vector3.ZERO and dt > 0.0 and hitch.distance_to(_axle) < 3.0 * size
	if follow:
		# На повороте тяга тянет прежнюю ось. При развороте на месте ограничиваем
		# угол шарнира, чтобы тележка не оказалась перед работягой.
		var trail := _axle - hitch
		trail.y = 0.0
		back = facing.rotated(Vector3.UP, clampf(facing.signed_angle_to(trail, Vector3.UP), -0.95, 0.95))
	var axle := hitch + back * (DRAWBAR * size)
	var game := worker.get_parent() as Game
	_place_cart(game.st if game != null else null, axle, back, hitch.y, size, follow, worker.transform.affine_inverse())


## У грузчика ось тянется за поясом, у трофейной тележки её ведёт симуляция.
func _place_cart(st: GameState, axle: Vector3, back: Vector3, hitch_y: float, size: float,
		follow: bool, local: Transform3D = Transform3D.IDENTITY) -> void:
	var right := Vector3.UP.cross(back)
	var half_width := TRACK_HALF * size
	var bank := 0.0
	if st != null:
		var left_pos := axle - right * half_width
		var right_pos := axle + right * half_width
		var left_y := st.ground(left_pos.x, left_pos.z)
		var right_y := st.ground(right_pos.x, right_pos.z)
		axle.y = (left_y + right_y) * 0.5
		bank = atan2(right_y - left_y, half_width * 2.0)
	var slope := atan2(hitch_y - axle.y, DRAWBAR * size)
	axle.y += RADIUS * size
	var frame := Basis(right, Vector3.UP, back) * Basis(Vector3.RIGHT, slope) * Basis(Vector3.BACK, bank)
	transform = local * Transform3D(frame.scaled(Vector3.ONE * size), axle)
	if follow:
		# Путь вдоль колеи со знаком. На дуге внешнее колесо проходит больше.
		var travel := (axle - _axle).dot((_back + back).normalized()) / cos(slope)
		var turn := _back.signed_angle_to(back, Vector3.UP)
		for wheel in _wheels:
			wheel.rotate_x((travel / size - turn * wheel.position.x) / RADIUS)
	_back = back
	_axle = axle


func _load_cart(amounts: Vector3i) -> void:
	if amounts == _amounts:
		return
	_amounts = amounts
	if amounts == Vector3i.ZERO:
		_cargo.mesh = null
		return
	var slots := _distribution(amounts)
	if not _loads.has(slots):
		_loads[slots] = _make_load(slots)
	_cargo.mesh = _loads[slots]


# Каждому ресурсу хотя бы одно место. Следующее отдаём тому, чья доля
# в тележке пока сильнее всего отстаёт от его доли в грузе.
static func _distribution(amounts: Vector3i) -> Vector3i:
	var total := amounts.x + amounts.y + amounts.z
	var count := mini(6, ceili(total / 5.0))
	var slots := amounts.sign()
	for i in range(slots.x + slots.y + slots.z, count):
		var need := amounts * count - slots * total
		slots[need.max_axis_index()] += 1
	return slots


# Ряды пирамидой, дерево сзади, камень ближе к работяге.
static func _make_load(slots: Vector3i) -> ArrayMesh:
	var count := slots.x + slots.y + slots.z
	var pile: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(-1, 0),
		Vector2(0.5, 1), Vector2(-0.5, 1), Vector2(0, 2)]
	pile.resize(count)
	pile.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x > b.x)
	var timber := Models.mesh_of("tree_log")
	var rock := Models.mesh_of("boulder")
	var nuggets := Models.mesh_of("pebble")
	var surface := _start()
	for i in count:
		var p := Vector3(0, 0.23 + pile[i].y * 0.31, pile[i].x * 0.385)
		if i < slots.x:
			var rot := Basis(Vector3.UP, PI * 0.5 if i % 2 == 0 else -PI * 0.5)
			var xf := Transform3D(rot.scaled(Vector3(0.294, 0.57, 0.57)), p)
			_stamp(surface, timber[0], xf * timber[1], Color(1.68, 0.62, 0.55))
		else:
			var ore := i < slots.x + slots.z
			var tint := Color(0.35, 0.53, 0.86) if ore else Color(1.3, 1.53, 1.75)
			for side in [-1, 1]:
				var center := p + Vector3(side * 0.236, 0.18, 0)
				var rot := Basis(Vector3.UP, i * 1.9 + side) * Basis(Vector3.RIGHT, i + side)
				var xf := Transform3D(rot.scaled(Vector3(0.62, 0.50, 0.50)), center)
				_stamp(surface, rock[0], xf * rock[1], tint)
				if ore:
					# Рыжие вкрапления, как у железной жилы на карте.
					var top := center + Vector3(0.05 * side, 0.135, 0)
					var vein := Transform3D(Basis(Vector3.UP, i + side), top)
					_stamp(surface, nuggets[0], vein * nuggets[1], Color(3.2, 0.87, 0.29))
	surface.index()
	return surface.commit()


static func _make_body() -> ArrayMesh:
	var surface := _start()
	var oak := Color("#b4733d").srgb_to_linear()
	var dark := Color("#663823").srgb_to_linear()
	var trim := Color("#e0a75c").srgb_to_linear()
	var iron := Color("#405068").srgb_to_linear()
	_box(surface, Vector3.ZERO, Vector3(1.37, 0.125, 0.125), iron)
	for i in 5:
		_box(surface, Vector3((i - 2) * 0.21, 0.19, 0), Vector3(0.203, 0.08, 1.36), oak if i % 2 else oak.darkened(0.28))
	for s in [-1, 1]:
		var side := float(s)
		_box(surface, Vector3(0, 0.105, side * 0.44), Vector3(1.11, 0.10, 0.10), dark)
		_box(surface, Vector3(0, 0.35, side * 0.65), Vector3(1.05, 0.24, 0.075), oak)
		_box(surface, Vector3(0, 0.49, side * 0.65), Vector3(1.08, 0.05, 0.09), trim)
		for row in 2:
			_box(surface, Vector3(side * 0.54, 0.29 + row * 0.155, 0), Vector3(0.065, 0.138, 1.38), oak if row else dark)
		_box(surface, Vector3(side * 0.54, 0.535, 0), Vector3(0.09, 0.055, 1.41), trim)
		for end in [-1, 1]:
			_box(surface, Vector3(side * 0.56, 0.36, end * 0.58), Vector3(0.10, 0.46, 0.105), iron)
		var start := Vector3(side * 0.43, 0.1, -0.45)
		var tip := Vector3(side * 0.145, 0.53, -DRAWBAR)
		var beam := Basis.looking_at(tip - start)
		_box(surface, (start + tip) * 0.5, Vector3(0.078, 0.078, start.distance_to(tip)), oak, beam)
		_box(surface, tip + beam.z * 0.12, Vector3(0.093, 0.093, 0.24), dark, beam)
	_box(surface, Vector3(0, 0.53, -DRAWBAR), Vector3(0.38, 0.085, 0.085), dark)
	surface.index()
	return surface.commit()


static func _make_wheel() -> ArrayMesh:
	var surface := _start()
	var wood := Color("#d28a42").srgb_to_linear()
	var iron := Color("#353744").srgb_to_linear()
	var rim := TorusMesh.new()
	rim.rings = 18
	rim.ring_segments = 6
	rim.outer_radius = RADIUS
	rim.inner_radius = RADIUS - 0.087
	var axis := Basis(Vector3.FORWARD, PI / 2)
	_stamp(surface, rim, Transform3D(axis, Vector3.ZERO), iron)
	rim.outer_radius -= 0.025
	rim.inner_radius -= 0.025
	_stamp(surface, rim, Transform3D(axis.scaled(Vector3(1.22, 1, 1)), Vector3.ZERO), wood)
	for i in 4:
		_box(surface, Vector3.ZERO, Vector3(0.065, 0.63, 0.056), wood, Basis(Vector3.RIGHT, i * PI / 4))
	var hub := CylinderMesh.new()
	hub.radial_segments = 10
	hub.rings = 0
	hub.top_radius = 0.11
	hub.bottom_radius = 0.11
	hub.height = 0.19
	_stamp(surface, hub, Transform3D(axis, Vector3.ZERO), iron)
	_stamp(surface, hub, Transform3D(axis.scaled(Vector3(1.12, 0.57, 0.57)), Vector3.ZERO), wood)
	surface.index()
	return surface.commit()


# Доски и ободья собираются один раз на все тележки. Всего четыре меша на воз с грузом.
static func _start() -> SurfaceTool:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Оглобли считаются частью фигуры, иначе поверх них светится силуэт ног.
	surface.set_material(UnitView._writer_for(Models.material_for(null)))
	return surface


static func _box(surface: SurfaceTool, pos: Vector3, dims: Vector3, tint: Color, axes: Basis = Basis.IDENTITY) -> void:
	var box := BoxMesh.new()
	box.size = dims
	_stamp(surface, box, Transform3D(axes, pos), tint)


static func _stamp(surface: SurfaceTool, mesh: Mesh, xf: Transform3D, tint: Color) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors := PackedColorArray()
	if arrays[Mesh.ARRAY_COLOR] != null:
		colors = arrays[Mesh.ARRAY_COLOR]
	var normal_basis := xf.basis.inverse().transposed()
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		surface.set_normal((normal_basis * normals[i]).normalized())
		surface.set_color(tint if colors.is_empty() else tint * colors[i])
		surface.add_vertex(xf * vertices[i])
