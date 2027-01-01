extends UnitView
## Хребет тянется за головой по уже пройденной земле. У каждой пары
## ног своя фаза шага и высота опоры по обе стороны от корпуса.

var _state: GameState
var _id: int
var _trail := PackedVector3Array()
var _clock := 0.0
var _stride := 0.0
var _pace := 0.0
var _bite := 0.0
var _bite_len := 1.0
var _was_buried := false
var _surface := 0.0


func _init(st: GameState, id: int) -> void:
	_state = st
	_id = id
	_clock = id * 0.18


func act(name: String, seconds: float = -1.0, _exact: bool = false) -> void:
	if name == "attack":
		_bite_len = maxf(seconds, 0.01)
		_bite = _bite_len


func follow(pos: Vector3, yaw: float, moving: bool, dt: float) -> void:
	var old := position
	super.follow(pos, yaw, moving, dt)
	var traveled := Vector2(position.x - old.x, position.z - old.z).length()
	if _was_buried:
		_was_buried = false
		_trail.clear()
		_surface = 1.0
	_surface = maxf(0.0, _surface - dt * 0.48)
	_stride += minf(traveled, 0.55) * 3.95
	_pace = move_toward(_pace, 1.0 if moving else 0.0, dt * 7.0)
	var hole: Dictionary = _state.burrows.get(_id, {})
	var digging: bool = not hole.is_empty() and hole.sent == 0
	_bend(dt, digging, 0.0)


## В симуляции под землёй уже нет цели. Видимый хвост затягивается
## вслед за головой в ту же горловину, без полоски и силуэта сквозь стену.
func dive(hole: Dictionary, dt: float) -> void:
	set_marks(false)
	_was_buried = true
	var t := clampf((_state.time - float(hole.opens)) / Defs.BURROW_TRAVEL, 0.0, 1.0)
	_stride += dt * 14.0
	_pace = 1.0
	_bend(dt, false, t)


func _joint(rig: Skeleton3D, bone: int, p: Vector3, basis: Basis, scale_factor: float) -> void:
	rig.set_bone_pose_position(bone, p)
	rig.set_bone_pose_rotation(bone, basis.get_rotation_quaternion())
	rig.set_bone_pose_scale(bone, Vector3.ONE * maxf(scale_factor, 0.001))


func _bend(dt: float, digging: bool, dive_t: float) -> void:
	var rig := model as Skeleton3D
	_clock += dt
	_bite = maxf(0.0, _bite - dt)
	var bite_t := 1.0 - _bite / _bite_len
	var snap := maxf(0.0, 1.0 - absf(bite_t - 0.48) * 4.0)
	var scoop := 0.5 + 0.5 * sin(_clock * 10.0) if digging else 0.0
	var local := Basis(Vector3.UP, -rotation.y)
	var back := Vector3.BACK.rotated(Vector3.UP, rotation.y)
	var pivot := position - back * (snap * 0.84 + scoop * 0.21)
	if _trail.is_empty() or _trail[0].distance_to(pivot) > 2.5:
		_trail.resize(CentipedeMesh.RINGS)
		for j in CentipedeMesh.RINGS:
			_trail[j] = pivot + back * CentipedeMesh.PITCH * j
	_trail[0] = pivot
	for i in CentipedeMesh.RINGS:
		var width := CentipedeMesh.width_at(i)
		var phase := _stride - i * 0.89
		if i > 0:
			var rel := _trail[i] - pivot
			rel.y = 0.0
			var turn := clampf(back.signed_angle_to(rel, Vector3.UP), -0.52, 0.52)
			back = back.rotated(Vector3.UP, turn)
			# Вышедший зверь расправляет хвост вдоль кладки. Прямая
			# от головы до последнего звена пересекала бы целую стену.
			if _state.inside_walls(position):
				var normal := Vector3(signf(pivot.x), 0, 0) if absf(pivot.x) >= absf(pivot.z) else Vector3(0, 0, signf(pivot.z))
				var room := clampf((Defs.WALL - 2.65 - pivot.dot(normal)) * 0.55, -0.9, 1.0)
				if back.dot(normal) > room:
					var tangent := Vector3(normal.z, 0, -normal.x)
					if back.dot(tangent) < -0.01:
						tangent = -tangent
					back = normal * room + tangent * sqrt(1.0 - room * room)
			pivot += back * CentipedeMesh.PITCH * (0.2 + 0.8 * width)
			_trail[i] = pivot
		var across := Vector3.UP.cross(back)
		var at := pivot + across * sin(phase * 0.57) * _pace * 0.085
		var height_here := _state.ground(at.x, at.z)
		at.y = height_here + CentipedeMesh.height_at(i) + 0.06 * sin(_clock * 2.4 - 0.68 * i)
		var body := local * Basis(across, Vector3.UP, back)
		if i < 3:
			var bow := (scoop + 0.38 * snap) * (1.0 - float(i) / 3.0)
			at.y -= bow * 0.57
			body *= Basis(Vector3.RIGHT, -0.48 * bow)
		var size := width
		if dive_t > 0.0 or _surface > 0.0:
			var behind := float(i) / (CentipedeMesh.RINGS - 1)
			var under := smoothstep(0.0, 0.15, dive_t - 0.82 * behind) if dive_t > 0.0 else smoothstep(0.0, 0.15, _surface + 0.82 * behind - 1.0)
			# За кромкой отверстия хвост исчезает, а не торчит из кладки.
			at = at.lerp(position, under)
			at.y -= 1.5 * under
			size *= 1.0 - under
		var p := local * (at - position)
		var bone := i * 3
		_joint(rig, bone, p, body, size)
		for flank in 2:
			var side := 1.0 if flank == 0 else -1.0
			var step := phase + PI * flank
			var foot := at + across * side * (2.1 * width)
			var slope := clampf((_state.ground(foot.x, foot.z) - height_here) / (2.1 * width), -0.48, 0.48)
			var lift := maxf(sin(step), 0.0) * 0.25 * _pace
			var sweep := cos(step) * 0.28 * _pace
			if digging and i < 3:
				sweep = sin(_clock * 10.0 + i + flank * PI) * 0.48
			var leg := body * Basis(Vector3.UP, side * sweep) * Basis(Vector3.BACK, side * (lift + slope))
			_joint(rig, bone + flank + 1, p, leg, size)
			if i == 0:
				var fan := 0.14 * sin(_clock * 3.4 + flank * 2.3)
				_joint(rig, CentipedeMesh.FEELER + flank, p, body * Basis(Vector3.UP, fan), size)
				var wide := 0.11 + 0.04 * sin(_clock * 4.0) + 0.21 * sin(bite_t * PI) - 0.32 * snap + 0.2 * scoop
				_joint(rig, CentipedeMesh.FANG + flank, p, body * Basis(Vector3.UP, -side * wide), size)
