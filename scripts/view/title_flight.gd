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
const _Wings := preload("res://scripts/view/flight_wings.gd")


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
			_rig = _Wings.bind(view.model, kind, _Wings.GRIFFIN_SHOULDER, _Wings.GRIFFIN_WRIST)
		"dragon":
			_beat_hz = 0.72
			_rig = _Wings.bind(view.model, kind, Vector2(0.55, 1.95), Vector2(2.35, 3.05))
		"ice_dragon":
			_beat_hz = 0.61
			_rig = _Wings.bind(view.model, kind, Vector2(0.63, 2.18), Vector2(2.4, 3.65))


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
		_Wings.flap(_rig, shoulder, wrist)
