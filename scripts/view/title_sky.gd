extends RefCounted
## Небо главного меню. Все фазы и направления восстанавливаются по часам заставки.

const _SUNSET := 30.0
const _NIGHTFALL := 44.0
const _DAWN := 78.0
const _PERIOD := 92.0

var _material := ShaderMaterial.new()
var _env: Environment
var _sun: DirectionalLight3D
var _front_period: float
var _quarter: float


func _init(env: Environment, sun: DirectionalLight3D, noise: Texture2D, front_period: float, quarter: float) -> void:
	_env = env
	_sun = sun
	_front_period = front_period
	_quarter = quarter
	_material.shader = preload("res://shaders/title_sky.gdshader")
	_material.set_shader_parameter("mist", noise)
	env.sky.process_mode = Sky.PROCESS_MODE_REALTIME
	env.sky.sky_material = _material
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# Передний план остаётся чистым. Склоны за крепостями уходят в цвет горизонта.
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_density = 0.85
	env.fog_depth_begin = 28.0
	env.fog_depth_end = 190.0
	env.fog_depth_curve = 1.65
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.0


func update(time: float) -> float:
	var t := fposmod(time, _PERIOD)
	var n := smoothstep(_SUNSET, _NIGHTFALL, t) - smoothstep(_DAWN, _PERIOD, t)
	var twilight := 4.0 * n * (1.0 - n)
	twilight *= twilight
	var dawn := t >= _DAWN
	_material.set_shader_parameter("elapsed", time)
	_material.set_shader_parameter("night", n)
	_material.set_shader_parameter("twilight", twilight)
	_material.set_shader_parameter("dawn", dawn)

	# Круг камеры длится 64 с, сутки — 92 с. Выбираем азимут один раз на всю ночь
	# по фронту на 68-й секунде. Во время облёта луна продолжает свою пологую дугу.
	var start := time - t
	var azimuth := floorf((start + 68.0) / _front_period) * _quarter
	var arc := (t - 61.0) / 21.0
	var moon := _direction(azimuth - 0.40 - 0.07 * arc, 13.6 - 2.6 * arc * arc)
	_material.set_shader_parameter("moon_dir", moon)
	var middle := 85.0 if dawn else 37.0
	var sun_azimuth := floorf((start + middle) / _front_period) * _quarter
	var altitude := lerpf(23.0, -5.0, n)
	_material.set_shader_parameter("sun_dir", _direction(sun_azimuth - 0.45, altitude))

	var warm := Color("#ffd2a1") if dawn else Color("#ff995c")
	_sun.light_color = Color("#ffe2bd").lerp(Color("#91baff"), n).lerp(warm, twilight)
	_sun.light_energy = lerpf(1.58, 0.78, n)
	_sun.rotation_degrees.x = lerpf(-48.0, -26.0, n)
	_env.ambient_light_color = Color("#bccce9").lerp(Color("#829ee4"), n).lerp(Color("#debed1"), twilight * 0.65)
	_env.ambient_light_energy = lerpf(0.72, 0.48, n)
	var haze := Color("#ffd3b4") if dawn else Color("#ffaf85")
	_env.fog_light_color = Color("#bfd6ec").lerp(Color("#526699"), n).lerp(haze, twilight * 0.84)
	_env.fog_light_energy = lerpf(0.85, 0.55, n)
	return n


func _direction(yaw: float, elevation: float) -> Vector3:
	var h := deg_to_rad(elevation)
	return Vector3(sin(yaw) * cos(h), sin(h), cos(yaw) * cos(h))
