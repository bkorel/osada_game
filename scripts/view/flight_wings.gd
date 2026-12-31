extends RefCounted
## В этих моделях Meshy клипы двигают скелет без привязки к сетке.
## Геометрия общая у заставки и поля боя, кости и поза у каждой фигуры свои.

const GRIFFIN_SHOULDER := Vector2(0.32, 1.45)
const GRIFFIN_WRIST := Vector2(1.05, 2.1)
static var _weighted_meshes: Dictionary = {}


static func flap(rig: Skeleton3D, shoulder: float, wrist: float) -> void:
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		rig.set_bone_pose_rotation(1 + i * 2, Quaternion(Vector3.BACK, side * shoulder))
		rig.set_bone_pose_rotation(2 + i * 2, Quaternion(Vector3.BACK, side * wrist))


static func bind(model: Node3D, kind: String, shoulder: Vector2, wrist: Vector2) -> Skeleton3D:
	var body := model.find_child("geometry_0", true, false) as MeshInstance3D
	if body == null or body.skin != null:
		return null
	var rig := Skeleton3D.new()
	body.add_child(rig)
	rig.add_bone("body")
	for side: int in [-1, 1]:
		var suffix := "_l" if side < 0 else "_r"
		var base := rig.add_bone("shoulder" + suffix)
		var tip := rig.add_bone("wrist" + suffix)
		rig.set_bone_parent(base, 0)
		rig.set_bone_parent(tip, base)
		rig.set_bone_rest(base, Transform3D(Basis.IDENTITY, Vector3(side * shoulder.x, shoulder.y, 0)))
		rig.set_bone_rest(tip, Transform3D(Basis.IDENTITY, Vector3(side * (wrist.x - shoulder.x), wrist.y - shoulder.y, 0)))
	rig.reset_bone_poses()
	if not _weighted_meshes.has(kind):
		_weighted_meshes[kind] = _weight_mesh(body.mesh, shoulder, wrist, kind == "vampire_bat")
	body.mesh = _weighted_meshes[kind]
	body.skin = rig.create_skin_from_rest_transforms()
	body.skeleton = body.get_path_to(rig)
	body.extra_cull_margin = wrist.x
	return rig


## Добавляем веса один раз. Цвета, нормали и материалы берём у исходной сетки.
static func _weight_mesh(source: ArrayMesh, shoulder: Vector2, wrist: Vector2, membrane: bool) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		bones.resize(points.size() * 4)
		weights.resize(points.size() * 4)
		for j in points.size():
			var v := points[j]
			var x := absf(v.x)
			# Ноги ниже плеча, всадник, шея и хвост остаются на корпусе.
			var wing := smoothstep(shoulder.x, shoulder.x * 2.15, x)
			# У мыши низ перепонки доходит до лапок, плечо не годится для отсечения.
			if not membrane:
				wing *= smoothstep(shoulder.y * 0.76, shoulder.y, v.y)
			var tip := smoothstep(wrist.x * 0.75, wrist.x * 1.22, x)
			var k := j * 4
			bones[k + 1] = 1 if v.x < 0.0 else 3
			bones[k + 2] = bones[k + 1] + 1
			weights[k] = 1.0 - wing
			weights[k + 1] = wing * (1.0 - tip)
			weights[k + 2] = wing * tip
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		mesh.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
		mesh.surface_set_material(surface, source.surface_get_material(surface))
	return mesh
