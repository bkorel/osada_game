extends RefCounted
## Локальный полёт заставки. Скелет и сетка с весами нужны только трём моделям Meshy.

var _view: UnitView
var _center: Vector3
var _radius: float
var _rate: float
var _phase: float
var _ship: bool
var _rig: Skeleton3D
var _beat_hz: float
# Порядок костей в сетке общий. Сетка делится между показами фракции, поза — своя.
static var _weighted_meshes: Dictionary = {}


func _init(view: UnitView, kind: String, center: Vector3, radius: float, rate: float, phase: float) -> void:
	_view = view
	_center = center
	_radius = radius
	_phase = phase
	_ship = kind == "zeppelin"
	_rate = rate if _ship else signf(rate) * maxf(absf(rate), 3.1 / radius)
	if _ship:
		return
	if kind == "wyvern":
		# В клипе работают три сустава каждого крыла, шея и хвост.
		view.player.play("walk", 0.0, 0.9 + phase * 0.035)
		view.player.seek(phase / TAU * view.player.current_animation_length, true)
		return
	# В GLB этих трёх моделей клипы есть, но у геометрии нет JOINTS и WEIGHTS.
	# Указываем плечо и запястье в координатах меша, симметрично для обеих сторон.
	view.player.stop()
	match kind:
		"griffin":
			_beat_hz = 1.12
			_bind_wings(kind, Vector2(0.32, 1.45), Vector2(1.05, 2.1))
		"dragon":
			_beat_hz = 0.72
			_bind_wings(kind, Vector2(0.55, 1.95), Vector2(2.35, 3.05))
		"ice_dragon":
			_beat_hz = 0.61
			_bind_wings(kind, Vector2(0.63, 2.18), Vector2(2.4, 3.65))


func pose(time: float) -> void:
	var p := time * _rate + _phase
	var depth := _radius * (0.76 if _ship else 0.86)
	var rise := 0.18 if _ship else 0.36
	# Касательная даёт и курс, и тангаж. Высота и скорость совпадают на стыке круга.
	_view.position = _center + Vector3(_radius * cos(p), rise * sin(2.0 * p + _phase), depth * sin(p))
	var velocity := _rate * Vector3(-_radius * sin(p), 2.0 * rise * cos(2.0 * p + _phase), depth * cos(p))
	var horizontal := Vector2(velocity.x, velocity.z).length()
	# Боковое ускорение эллипса задаёт крен внутрь поворота, в том числе на обратном круге.
	var lateral := -_radius * depth * _rate * _rate * _rate / horizontal
	_view.rotation = Vector3(atan2(velocity.y, horizontal), atan2(-velocity.x, -velocity.z), atan(lateral / 9.81))
	if _rig != null:
		var beat := time * TAU * _beat_hz + _phase
		# Несколько взмахов переходят в короткое планирование. Кисть отстаёт от плеча.
		var strength := smoothstep(-0.88, -0.15, sin(beat * 0.18 + _phase))
		var shoulder := deg_to_rad(-22.0 + strength * 40.0 * sin(beat))
		var wrist := deg_to_rad(-8.0 + strength * 23.0 * sin(beat - 0.9))
		for i in 2:
			var side := -1.0 if i == 0 else 1.0
			_rig.set_bone_pose_rotation(1 + i * 2, Quaternion(Vector3.BACK, side * shoulder))
			_rig.set_bone_pose_rotation(2 + i * 2, Quaternion(Vector3.BACK, side * wrist))


func _bind_wings(kind: String, shoulder: Vector2, wrist: Vector2) -> void:
	var body := _view.model.find_child("geometry_0", true, false) as MeshInstance3D
	_rig = Skeleton3D.new()
	body.add_child(_rig)
	_rig.add_bone("body")
	for side: int in [-1, 1]:
		var suffix := "_l" if side < 0 else "_r"
		var base := _rig.add_bone("shoulder" + suffix)
		var tip := _rig.add_bone("wrist" + suffix)
		_rig.set_bone_parent(base, 0)
		_rig.set_bone_parent(tip, base)
		_rig.set_bone_rest(base, Transform3D(Basis.IDENTITY, Vector3(side * shoulder.x, shoulder.y, 0)))
		_rig.set_bone_rest(tip, Transform3D(Basis.IDENTITY, Vector3(side * (wrist.x - shoulder.x), wrist.y - shoulder.y, 0)))
	_rig.reset_bone_poses()
	if not _weighted_meshes.has(kind):
		_weighted_meshes[kind] = _weight_mesh(body.mesh, shoulder, wrist)
	body.mesh = _weighted_meshes[kind]
	body.skin = _rig.create_skin_from_rest_transforms()
	body.skeleton = body.get_path_to(_rig)
	body.extra_cull_margin = wrist.x


## Добавляем веса один раз. Цвета, нормали и материалы берём у исходной сетки.
func _weight_mesh(source: ArrayMesh, shoulder: Vector2, wrist: Vector2) -> ArrayMesh:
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
			var wing := smoothstep(shoulder.x, shoulder.x * 2.15, x) * smoothstep(shoulder.y * 0.76, shoulder.y, v.y)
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
