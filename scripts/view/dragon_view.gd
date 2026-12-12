extends UnitView
## У обоих драконов Meshy клипы двигают пустой скелет. Как на заставке,
## сетку с весами делим между фигурами, а кости и позу оставляем каждой свои.

enum { BODY, NECK, TAIL, TIP, LEFT, WRIST_L, RIGHT, WRIST_R, LEG_L, LEG_R }
static var _skins := {}

var _state: GameState
var _ice: bool
var _rig := Skeleton3D.new()
var _walls: Array[StructView]
var _clock := 0.0
var _land := 0.0
var _legs := 0.0
var _contact := -1.0
var _wing := Vector3.ZERO
var _neck := 0.0
var _tail := Vector2.ZERO
var _drop := 0.0
var _from_y := 0.0
var _floor_y := 0.0
var _duration := 0.0
var _start_yaw := 0.0
var _end_yaw := 0.0
var _start_pose := Transform3D.IDENTITY
var _wall: GameState.Struct
var _wall_hp := 0.0
var _slip := Vector3.ZERO
var _collapse := 0.0
var _impact := 0.0
var _muzzle: Node3D


func _init(state: GameState, enemy: GameState.Enemy, walls: Array[StructView]) -> void:
	_state = state
	_walls = walls
	_ice = enemy.kind == "ice_dragon"
	_clock = enemy.id * 0.73


func bind_body() -> void:
	var body := model.find_child("geometry_0", true, false) as MeshInstance3D
	body.add_child(_rig)
	# В координатах самой сетки морда смотрит в +Z, разворот на 180° у родителя.
	_bone("body", Vector3.ZERO)
	_bone("neck", Vector3(0, 1.75, 2.15 if _ice else 2.65))
	_bone("tail", Vector3(0, 1.22, 0.0))
	_bone("tip", Vector3(0, 0, -2.0), TAIL)
	var shoulder := Vector3(0.63, 2.18, 1.4) if _ice else Vector3(0.55, 1.95, 1.85)
	var wrist := Vector3(2.4, 3.65, 1.85) if _ice else Vector3(2.35, 3.05, 2.45)
	for side in [-1, 1]:
		var mirror := Vector3(side, 1, 1)
		var base := _bone("wing%d" % side, shoulder * mirror)
		_bone("wrist%d" % side, (wrist - shoulder) * mirror, base)
	for side in [-1, 1]:
		_bone("legs%d" % side, Vector3(side * 0.55, 1.1, 1.0))
	_rig.reset_bone_poses()
	if not _skins.has(_ice):
		_skins[_ice] = _weight_mesh(body.mesh, shoulder, wrist)
	body.mesh = _skins[_ice]
	body.skin = _rig.create_skin_from_rest_transforms()
	body.skeleton = body.get_path_to(_rig)
	body.extra_cull_margin = 4.0


func _bone(key: String, origin: Vector3, parent: int = BODY) -> int:
	var i := _rig.add_bone(key)
	if i != BODY:
		_rig.set_bone_parent(i, parent)
	_rig.set_bone_rest(i, Transform3D(Basis.IDENTITY, origin))
	return i


func _weight_mesh(source: ArrayMesh, shoulder: Vector3, wrist: Vector3) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		for v in points:
			var x := absf(v.x)
			var wing := smoothstep(shoulder.x, shoulder.x * 2.15, x) * smoothstep(shoulder.y * 0.76, shoulder.y, v.y)
			var joint := NECK
			var weight := smoothstep(2.3, 3.2, v.z)
			var end := 0.0
			if wing > 0.0:
				joint = LEFT if v.x < 0 else RIGHT
				weight = wing
				end = smoothstep(wrist.x * 0.75, wrist.x * 1.22, x)
			elif v.z < 0.0 and x < 0.55:
				joint = TAIL
				weight = smoothstep(0.0, 1.0, -v.z)
				end = smoothstep(1.45, 2.55, -v.z)
			elif v.y < 1.45 and v.z < 2.8 and x > 0.3:
				joint = LEG_L if v.x < 0 else LEG_R
				weight = smoothstep(0.3, 0.55, x) * (1.0 - smoothstep(0.75, 1.45, v.y))
			bones.append_array(PackedInt32Array([BODY, joint, joint + 1 if end > 0.0 else BODY, BODY]))
			weights.append_array(PackedFloat32Array([1.0 - weight, weight * (1.0 - end), weight * end, 0.0]))
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		mesh.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
		mesh.surface_set_material(surface, source.surface_get_material(surface))
	return mesh


func _pose_body(left: Vector3, right: Vector3, neck: float, tail: Vector2, legs: float, bend: float = 0.0) -> void:
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var base := LEFT if i == 0 else RIGHT
		var wing := left if i == 0 else right
		_rig.set_bone_pose_rotation(base, Quaternion(Vector3.UP, side * wing.y) * Quaternion(Vector3.BACK, side * wing.x))
		_rig.set_bone_pose_rotation(base + 1, Quaternion(Vector3.BACK, side * wing.z))
		_rig.set_bone_pose_rotation(LEG_L + i, Quaternion(Vector3.BACK, side * legs))
	_rig.set_bone_pose_rotation(NECK, Quaternion(Vector3.UP, bend) * Quaternion(Vector3.RIGHT, neck))
	_rig.set_bone_pose_rotation(TAIL, Quaternion(Vector3.UP, tail.y) * Quaternion(Vector3.RIGHT, tail.x))
	_rig.set_bone_pose_rotation(TIP, Quaternion(Vector3.UP, tail.y * 0.6) * Quaternion(Vector3.RIGHT, tail.x * 0.65))


## Стены в правилах заканчиваются на уровне настила, в кадре выше ещё зубцы
## или крыша. Когда блоки выбиты, ищем верх среди оставшихся обломков.
func _surface(at: Vector3) -> float:
	var ground := _state.ground(at.x, at.z)
	var s := _state.struct_at(WorldMap.cell_of(at.x, at.z))
	if s == null or not s.blocks or not s.alive() or s.kind not in ["wall", "cwall", "rwall"]:
		return ground
	var wall := _walls[s.id]
	if s.kind == "rwall":
		return wall.position.y + Defs.WALL_TOP + 1.36
	if wall._whole.visible:
		return wall.position.y + wall._whole.get_aabb().end.y
	var top := 0.0
	for part: MeshInstance3D in wall._pieces:
		if part != null:
			var bounds := part.transform * part.get_aabb()
			top = maxf(top, bounds.end.y)
	return wall.position.y + top


## Между лапами середина корпуса, в исходной сетке начало координат у хвоста.
func _center() -> float:
	return 1.1 if _ice else 1.65


## Передние лапы пересекают кладку раньше, чем центр фигуры.
func _approach(at: Vector3, yaw: float) -> float:
	var forward := Vector3.FORWARD.rotated(Vector3.UP, yaw)
	var top := _surface(at)
	for i in range(1, 5):
		top = maxf(top, _surface(at + forward * float(i)))
	return top + 1.25


func _breath_muzzle(at_lips: Vector3) -> Node3D:
	_muzzle = super._breath_muzzle(at_lips)
	return _muzzle


func follow(pos: Vector3, yaw: float, moving: bool, dt: float) -> void:
	var floor_y := _surface(pos)
	var gap := maxf(pos.y - floor_y, 0.0)
	# Пока летит к точке, не волочит лапы даже на длинном заходе.
	if moving:
		pos.y = maxf(pos.y, _approach(pos, yaw))
	else:
		pos.y = maxf(pos.y, floor_y)
	super.follow(pos, yaw, moving, dt)
	position.y = maxf(position.y, floor_y)
	_clock += dt
	var beat := _clock * TAU * (0.61 if _ice else 0.72)
	var near := 1.0 - smoothstep(0.0, 3.4, position.y - floor_y)
	var down := not moving and gap < 0.15 and position.y < floor_y + 0.35
	if down and _contact < 0.0:
		_contact = 0.0
	elif not down:
		_contact = -1.0
	if down:
		_contact += dt
	_land = move_toward(_land, 1.0 if down else 0.0, dt * 2.4)
	var fold := smoothstep(0.0, 1.0, _land)
	var brace := near * (1.0 - fold)
	var dip := sin(PI * clampf(_contact / 0.36, 0.0, 1.0))
	var flap := Vector3(-0.3 + 0.55 * sin(beat), 0.12, -0.15 + 0.32 * sin(beat - 0.95))
	_wing = flap.lerp(Vector3(0.36, 0.24, -0.38), near).lerp(Vector3(-0.42, 1.02, -0.68), fold)
	_tail = Vector2(-0.10 * fold, 0.1 * sin(beat * 0.45))
	_neck = -0.12 * brace + 0.05 * sin(beat * 0.63)
	if _busy == "attack" and player.current_animation_length > 0.0:
		var t := player.current_animation_position / player.current_animation_length
		var bite := smoothstep(0.28, 0.47, t) - smoothstep(0.48, 0.78, t)
		_neck += (0.45 if _ice else 0.16) * bite - 0.3 * sin(PI * smoothstep(0.0, 0.45, t))
	if _muzzle != null and _breath_live:
		var mouth := Vector3(0, 1.48, 4.18) if _ice else Vector3(0, 0.87, 4.52)
		var neck := _rig.get_bone_rest(NECK).origin
		var point := neck + (mouth - neck).rotated(Vector3.RIGHT, _neck)
		_muzzle.position = Vector3(0, point.y, _center() - point.z)
	_lean.rotation.x = 0.16 * brace
	_lean.position = Vector3(0, -0.23 * dip + 0.11 * sin(beat - 1.0) * (1.0 - near), _center())
	_legs = 0.57 * dip
	_pose_body(_wing, _wing, _neck, _tail, _legs)


## К моменту смерти lift уже нулевой. Начинаем с последней позиции в кадре,
## а штатную гибель используем для сброса эффекта попадания, выдоха и полоски.
func die(_bury: bool = true, _ground_y: float = NAN, settled: bool = false) -> void:
	if is_dead():
		return
	super.die(false, NAN, true)
	_start_pose = _lean.transform
	_start_yaw = rotation.y
	_end_yaw = _start_yaw
	_wall = _state.struct_at(WorldMap.cell_of(position.x, position.z))
	_floor_y = _surface(position)
	if _floor_y > _state.ground(position.x, position.z) + 0.1:
		# Поперёк узкой стены ни голова, ни хвост не найдут опоры.
		_wall_hp = _wall.hp
		_end_yaw = _wall.yaw + PI * 0.5
		if cos(_end_yaw - _start_yaw) < 0.0:
			_end_yaw += PI
	else:
		_wall = null
	_from_y = maxf(position.y, _floor_y)
	_duration = sqrt(2.0 * (_from_y - _floor_y) / _FALL_G)
	_impact = _duration
	if settled:
		_collapse = _impact + 1.0
		_drop = _duration + 1.0
		_lie(1.0, 1.0)
		position.y = _floor_y


func fall_step(dt: float) -> void:
	if _wall != null and (_wall.hp != _wall_hp or not _wall.alive()):
		# Опора может исчезнуть и под давно лежащим телом.
		_wall_hp = _wall.hp
		if not _wall.alive():
			# В пролёте шириной 4 м тело не помещается. Соскальзывает наружу
			# до падения, чтобы шея и хвост не прошли сквозь соседние зубцы.
			_slip = Vector3.FORWARD.rotated(Vector3.UP, _wall.yaw) * 3.8
			_wall = null
		var next := _surface(position + _slip)
		if next < _floor_y:
			_from_y = position.y
			_floor_y = next
			_duration = sqrt(2.0 * (_from_y - _floor_y) / _FALL_G)
			_drop = 0.0
	if _drop >= _duration and _collapse >= _impact + 0.6:
		return
	if _slip != Vector3.ZERO:
		var step := _slip.limit_length(9.0 * dt)
		position += step
		_slip -= step
		if _slip.length() > 1.6:
			return
	var before := _drop
	_drop += dt
	position.y = maxf(_floor_y, _from_y - 0.5 * _FALL_G * _drop * _drop)
	if _drop >= _duration and before < _duration and visible:
		landed.emit(position)
	if _collapse < _impact + 0.6:
		_collapse += dt
		var turn := smoothstep(0.0, _impact + 0.36, _collapse)
		var fold := smoothstep(maxf(0.0, _impact - 0.24), _impact + 0.6, _collapse)
		_lie(turn, fold)


func _lie(turn: float, fold: float) -> void:
	rotation.y = lerp_angle(_start_yaw, _end_yaw, turn)
	var roll := 1.25 * turn
	var pitch := -0.22 * sin(PI * turn) * minf(_impact * 2.0, 1.0)
	var pivot := Vector3(0, 1.45, -_center())
	var basis_pose := Basis.from_euler(Vector3(pitch, 0, roll))
	var rest := 0.91 if _ice else 0.82
	var center := Vector3.UP * (lerpf(1.45, rest, turn) + 0.14 * sin(PI * turn))
	_lean.transform = _start_pose.interpolate_with(Transform3D(basis_pose, center - basis_pose * pivot), smoothstep(0.0, 0.35, turn))
	var loose := _wing.lerp(Vector3(0.1, 0.58, 0.1), turn)
	var left := loose.lerp(Vector3(-1.99 if _ice else -1.71, 0.7, -0.8), fold)
	var right := _wing.lerp(Vector3(0.46 if _ice else 0.71, 0.85, 0.06), sqrt(turn))
	var tail := _tail.lerp(Vector2(-0.08 if _ice else -0.14, -0.12), turn)
	var neck := lerpf(_neck, 0.33 if _ice else 0.22, turn)
	# Голова тяжелее шеи. В конце падения щека ложится на ту же сторону, что и плечо.
	var bend := (0.38 if _ice else 0.18) * fold
	_pose_body(left, right, neck, tail, lerpf(_legs, -0.98, turn), bend)
