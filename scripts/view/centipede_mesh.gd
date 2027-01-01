class_name CentipedeMesh
extends RefCounted
## Панцирь, ворс, усы и суставы собраны в одну общую сетку.
## У каждой фигуры только свой скелет. Кости идут вдоль локальной +Z от головы.

const RINGS := 13
const PITCH := 0.84
const FEELER := RINGS * 3
const FANG := FEELER + 2
const BONES := FANG + 2
const SHELL := Color("294457")
const SHADE := Color("251b32")
const RIDGE := Color("57868b")
const COPPER := Color("bb4932")
const AMBER := Color("ffad4e")
const PALE := Color("ffdf92")
const CLAW := Color("ffe0ac")

static var _shared: ArrayMesh
var _pos := PackedVector3Array()
var _normal := PackedVector3Array()
var _color := PackedColorArray()
var _bones := PackedInt32Array()
var _weights := PackedFloat32Array()
var _tri := PackedInt32Array()


static func prime() -> void:
	if _shared == null:
		_shared = CentipedeMesh.new()._make()


static func build() -> Skeleton3D:
	prime()
	var rig := Skeleton3D.new()
	var skin := Skin.new()
	for i in BONES:
		rig.add_bone("chitin%d" % i)
		skin.add_bind(i, Transform3D.IDENTITY)
		if i < FEELER:
			var j := int(i / 3)
			rig.set_bone_pose_position(i, Vector3(0, height_at(j), PITCH * j))
			rig.set_bone_pose_scale(i, Vector3.ONE * width_at(j))
		else:
			rig.set_bone_pose_position(i, Vector3.UP * height_at(0))
	var body := MeshInstance3D.new()
	body.name = "Carapace"
	body.mesh = _shared
	body.skeleton = NodePath("..")
	body.skin = skin
	# Позиции вершин локальны относительно суставов. При развороте
	# длинный хвост может оказаться с любой стороны от головы.
	var r := RINGS * PITCH + 2.0
	body.custom_aabb = AABB(Vector3(-r, -6, -r), Vector3(2 * r, 13, 2 * r))
	rig.add_child(body)
	return rig


static func width_at(i: int) -> float:
	return 1.0 - 0.53 * pow(float(i) / (RINGS - 1), 3.5)


static func height_at(i: int) -> float:
	return 1.08 * width_at(i) + 0.6 * exp(-0.8 * i)


func _make() -> ArrayMesh:
	for i in RINGS:
		_ring(i)
	_head()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays())
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.49
	mat.metallic = 0.13
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	var eyes := CentipedeMesh.new()
	for flank in 2:
		for k in 3:
			var side := 1.0 if flank == 0 else -1.0
			var center := Vector3(side * (0.49 + k * 0.25), 0.45 + 0.07 * k, -1.04 + k * 0.23)
			var axis := Vector3(side * 0.52, 0.5, -0.8)
			var w := 0.26 - 0.036 * k
			eyes._tube(0, [center + axis * w * 0.35, center + axis * w * 0.61, center + axis * w * 0.94],
				[w * 0.71, w * 0.64, 0.01], [COPPER, AMBER, PALE], 8)
	var glow := mat.duplicate() as StandardMaterial3D
	glow.emission_enabled = true
	glow.emission = Color(1.8, 0.38, 0.04)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, eyes._arrays())
	mesh.surface_set_material(1, glow)
	return mesh


func _arrays() -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _pos
	arrays[Mesh.ARRAY_NORMAL] = _normal
	arrays[Mesh.ARRAY_COLOR] = _color
	arrays[Mesh.ARRAY_BONES] = _bones
	arrays[Mesh.ARRAY_WEIGHTS] = _weights
	arrays[Mesh.ARRAY_INDEX] = _tri
	return arrays


## Овал вдоль ломаной. Продольная рамка даёт плавный изгиб даже тонким усам.
func _tube(bone: int, line: Array, radii: Array, colors: Array, sides: int, squash: float = 1.0) -> void:
	var across := Vector3.ZERO
	for i in line.size():
		var p: Vector3 = line[i]
		var dir: Vector3 = (line[mini(i + 1, line.size() - 1)] - line[maxi(0, i - 1)]).normalized()
		if i == 0:
			across = (Vector3.UP if absf(dir.y) < 0.95 else Vector3.FORWARD).cross(dir).normalized()
		else:
			across = (across - dir * across.dot(dir)).normalized()
		var high := dir.cross(across)
		var n := _pos.size()
		var radius := float(radii[i])
		var c: Color = colors[mini(i, colors.size() - 1)]
		var tilt := 0.0
		if i == 0:
			tilt = -1.0
		elif i == line.size() - 1:
			tilt = 1.0
		for k in sides:
			var a := TAU * k / sides
			var x := across * cos(a)
			var y := high * sin(a)
			_pos.append(p + (x + y * squash) * radius)
			_normal.append((x + y / squash + dir * tilt).normalized())
			_color.append(c.darkened(0.28 * maxf(-sin(a), 0.0)))
			_bones.append_array(PackedInt32Array([bone, 0, 0, 0]))
			_weights.append_array(PackedFloat32Array([1, 0, 0, 0]))
			if i == 0:
				continue
			var j := n + k
			var l := n + (k + 1) % sides
			_tri.append_array(PackedInt32Array([j - sides, j, l, j - sides, l, l - sides]))


func _ring(i: int) -> void:
	var bone := i * 3
	# Снизу тёмные складки, поверх них налегающие друг на друга щитки.
	_tube(bone, [Vector3(0, 0, -0.74), Vector3(0, -0.04, -0.39), Vector3(0, -0.05, 0.32), Vector3(0, 0, 0.85)],
		[0.25, 0.84, 0.82, 0.27], [SHADE, Color("51303a"), SHADE], 10, 0.76)
	var plate := SHELL.lerp(RIDGE, 0.18 if i % 2 == 0 else 0.0)
	_tube(bone, [Vector3(0, 0.16, -0.58), Vector3(0, 0.23, -0.34), Vector3(0, 0.26, 0.1), Vector3(0, 0.20, 0.44), Vector3(0, 0.16, 0.53), Vector3(0, 0.12, 0.58)],
		[0.23, 0.84, 1.01, 0.94, 0.86, 0.26], [SHADE, plate, plate, RIDGE, SHADE, SHADE], 12, 0.62)
	_tube(bone, [Vector3(0, 0.74, -0.24), Vector3(0, 0.83, 0.09), Vector3(0, 0.84, 0.41), Vector3(0, 0.95, 0.72)],
		[0.04, 0.20, 0.13, 0.005], [COPPER, AMBER, COPPER, PALE], 6, 0.6)
	for flank in 2:
		var side := 1.0 if flank == 0 else -1.0
		var mul := Vector3(side, 1, 1)
		# Ноги с высоким коленом и тёмным крючком на конце.
		var rise := height_at(i) / width_at(i)
		var leg := [Vector3(0.45, -0.14, -0.1), Vector3(0.91, 0.0, -0.17), Vector3(1.38, 0.21, -0.12), Vector3(1.62, 0.16, 0), Vector3(1.93, -0.24, 0.1), Vector3(2.06, -rise + 0.15, 0.28), Vector3(2.22, -rise, 0.46)]
		for k in leg.size():
			leg[k] *= mul
		_tube(bone + 1 + flank, leg, [0.15, 0.25, 0.14, 0.18, 0.105, 0.066, 0.005],
			[SHADE, COPPER, AMBER, COPPER, Color("7e3036"), SHADE, CLAW], 7)
		# Неровные пучки жёсткой шерсти, концы смотрят к хвосту.
		for k in 12:
			var a := 0.12 + 1.34 * ((k * 7) % 12) / 12.0
			var fur := Vector3(side * cos(a), sin(a), 0.0)
			var root := Vector3(fur.x * 0.84, 0.18 + fur.y * 0.56, -0.26 + k * 0.053)
			var length := 0.33 + 0.21 * sin(13.53 * k + i * 4.2)
			var tip := root + fur * length + Vector3(0, 0.04, 0.48 + 0.21 * sin(i + 2.6 * k))
			var hue := Color("b66038") if k % 3 == 0 else Color("704043")
			_tube(bone, [root, root.lerp(tip, 0.56) + fur * 0.12, tip], [0.095, 0.055, 0.002], [SHADE, hue, AMBER], 3)
		if i == RINGS - 1:
			_tube(bone, [Vector3(side * 0.3, 0, 0.2), Vector3(side * 0.83, 0.2, 1.0), Vector3(side, 0.5, 1.9), Vector3(side * 0.38, 0.85, 2.85)],
				[0.27, 0.28, 0.13, 0.01], [COPPER, AMBER, COPPER, PALE], 7)


func _head() -> void:
	_tube(0, [Vector3(0, -0.28, -1.18), Vector3(0, -0.04, -0.92), Vector3(0, 0.1, -0.46), Vector3(0, 0.16, 0.16), Vector3(0, 0.04, 0.61)],
		[0.25, 0.88, 1.2, 1.18, 0.4], [SHADE, COPPER, Color("a63d32"), Color("742c37"), SHADE], 14, 0.82)
	for flank in 2:
		var side := 1.0 if flank == 0 else -1.0
		var mul := Vector3(side, 1, 1)
		for k in 3:
			var center := Vector3(side * (0.49 + k * 0.25), 0.45 + 0.07 * k, -1.04 + k * 0.23)
			var axis := Vector3(side * 0.52, 0.5, -0.8)
			var w := 0.26 - 0.036 * k
			_tube(0, [center - axis * w, center, center + axis * w * 0.49, center + axis * w * 0.65],
				[w * 0.8, w, w * 0.75, 0.008], [SHADE], 8)
		for k in 3:
			var base := Vector3(side * (0.22 + k * 0.3), 0.67 - k * 0.075, -0.5)
			_tube(0, [base, base + Vector3(side * 0.1, 0.32, 0.18), base + Vector3(side * 0.28, 0.53, 0.8)],
				[0.24, 0.19, 0.003], [SHADE, COPPER, AMBER], 7)
		var feel := [Vector3(0.58, 0.54, -0.68), Vector3(0.78, 0.75, -1.03), Vector3(1.05, 1.01, -1.41), Vector3(1.48, 1.16, -1.73), Vector3(1.87, 1.12, -2.26), Vector3(2.1, 0.94, -2.96)]
		var tusk := [Vector3(0.46, -0.21, -0.6), Vector3(0.87, -0.37, -0.93), Vector3(1.02, -0.48, -1.37), Vector3(0.86, -0.53, -1.77), Vector3(0.45, -0.5, -2.01), Vector3(0.1, -0.38, -1.94)]
		for j in feel.size():
			feel[j] *= mul
			tusk[j] *= mul
		_tube(FEELER + flank, feel, [0.13, 0.105, 0.084, 0.063, 0.044, 0.009], [SHADE, COPPER, AMBER, COPPER, AMBER, PALE], 6)
		_tube(FANG + flank, tusk, [0.19, 0.33, 0.27, 0.18, 0.09, 0.002], [SHADE, COPPER, CLAW, CLAW, PALE], 9)
