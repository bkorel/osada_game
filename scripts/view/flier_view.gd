extends UnitView
## Грифон и летучая форма вампира. Наклон и взмахи не сдвигают игровую фигуру.

const _Wings := preload("res://scripts/view/flight_wings.gd")

static var _bat_bar: QuadMesh

var _state: GameState
var _bat: bool
var _rig: Skeleton3D
var _beat: float
var _air := 0.0
var _shoulder := 0.0
var _wrist := 0.0


func _init(state: GameState, id: int, bat: bool) -> void:
	_state = state
	_bat = bat
	_beat = fmod(float(id) * 2.4, TAU)


func setup(model_name: String, tint: Color, bar_color: Color, fallback_height: float = 1.8, xray: Color = Color(1.0, 0.25, 0.2, 0.26), forced_height: bool = false) -> void:
	super.setup(model_name, tint, bar_color, fallback_height, xray, forced_height)
	if _bat:
		# Полоска у мыши над перепонкой, иначе висит на высоте взрослого вампира.
		_bar.position.y = 1.0
		if _bat_bar == null:
			_bat_bar = QuadMesh.new()
			_bat_bar.size = Vector2(0.84, 0.13)
		_bar.mesh = _bat_bar
		_rig = _Wings.bind(model, "vampire_bat", Vector2(0.08, 0.25), Vector2(0.27, 0.39))
	else:
		_rig = _Wings.bind(model, "griffin", _Wings.GRIFFIN_SHOULDER, _Wings.GRIFFIN_WRIST)
	if _rig != null:
		_bind_shell()


func follow(pos: Vector3, yaw: float, moving: bool, dt: float) -> void:
	var last_yaw := rotation.y
	var last_y := position.y
	var placed := _placed
	super.follow(pos, yaw, moving, dt)
	if _rig == null or _dead or _offscreen or dt <= 0.0:
		return
	var lift := pos.y - _state.ground(pos.x, pos.z)
	var target := 1.0 if _bat else smoothstep(0.1, 1.1, lift)
	var blend := 1.0 - exp(-9.0 * dt)
	_air = move_toward(_air, target, dt * 5.0) if placed else target
	var bank := clampf(angle_difference(last_yaw, rotation.y) * 0.085 / dt, -0.38, 0.38) if placed else 0.0
	var climb := clampf((position.y - last_y) / dt / 10.0, -1.0, 1.0) if placed else 0.0
	# В пикировании крыло планирует, к моменту удара корпус подбирается для выхода вверх.
	var strike := 0.0
	if not _bat and _busy == "attack" and player.current_animation_length > 0.0:
		var phase := player.current_animation_position / player.current_animation_length
		strike = sin(phase * PI)
	var effort := clampf(1.0 + minf(0.0, climb) * 0.75 - strike * 0.54, 0.22, 1.0)
	var hz := 4.35 if _bat else 1.24 + maxf(0.0, climb) * 0.4
	_beat = fmod(_beat + dt * TAU * hz, TAU)
	# Сначала движется плечо, затем кисть догоняет маховые перья или перепонку.
	var sweep := 0.72 if _bat else 0.62
	var rest := -0.34 if _bat else -0.47
	_shoulder = lerpf(-0.16, rest + sweep * sin(_beat) * effort, _air)
	_wrist = lerpf(-1.35, -0.09 + 0.38 * sin(_beat - 0.92) * effort, _air)
	_Wings.flap(_rig, _shoulder, _wrist)
	var pitch := (-0.66 if _bat else -0.06) + 0.34 * climb + 0.21 * strike
	_lean.rotation.x = lerpf(_lean.rotation.x, pitch * _air, blend)
	_lean.rotation.z = lerpf(_lean.rotation.z, bank * _air, blend)
	_lean.position.y = (-0.025 if _bat else -0.085) * cos(_beat) * _air * effort


func die(bury: bool = true, ground_y: float = NAN, settled: bool = false) -> void:
	if _dead:
		return
	# В отличие от стрелка на стене грифон не должен остаться висеть над полем.
	if is_nan(ground_y):
		ground_y = _state.ground(position.x, position.z)
	super.die(bury, ground_y, settled)
	if _rig != null:
		if settled:
			_fold(1.0)
		else:
			create_tween().tween_method(_fold, 0.0, 1.0, 0.38).set_trans(Tween.TRANS_SINE)


func _fold(t: float) -> void:
	_Wings.flap(_rig, lerpf(_shoulder, -0.94, t), lerpf(_wrist, -0.96, t))
