class_name LichCloud
extends Node3D
## Один снаряд до конца действия. Снимок может впервые показать его уже на земле.

const MIST := preload("res://shaders/lich_mist.gdshader")
const WISP := preload("res://shaders/lich_wisp.gdshader")

var _mist: ShaderMaterial
var _wisp: ShaderMaterial
var _orb: MeshInstance3D
var _skulls: Array[MeshInstance3D] = []


func _init(fog_tex: Texture2D, noise_tex: Texture2D) -> void:
	_mist = _material(MIST, fog_tex, noise_tex)
	_wisp = _material(WISP, fog_tex, noise_tex)
	var quad := QuadMesh.new()
	quad.size = Vector2(2.6, 2.6)
	_orb = _part(quad, _wisp)


func _material(shader: Shader, fog_tex: Texture2D, noise_tex: Texture2D) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("fog_tex", fog_tex)
	mat.set_shader_parameter("noise_tex", noise_tex)
	mat.set_shader_parameter("half_size", Defs.HALF)
	return mat


func _part(shape: Mesh, mat: ShaderMaterial) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.material_override = mat
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(part)
	return part


func _land(radius: float) -> void:
	# Высота удара не ограничена: проекция должна захватить и настил над землёй.
	var box := BoxMesh.new()
	box.size = Vector3(radius * 2.0, 2.0 * Defs.GATE_TOWER_TOP, radius * 2.0)
	_mist.render_priority = -20
	_mist.set_shader_parameter("radius", radius)
	_part(box, _mist)
	# Сгусток становится первым черепом. На троих один материал и один квадрат.
	_skulls.append(_orb)
	for i in 2:
		_skulls.append(_part(_orb.mesh, _wisp))
	_wisp.set_shader_parameter("landed", true)


func sync(s: GameState.Shot, st: GameState) -> void:
	# TIME шейдера продолжал бы идти в меню паузы.
	_wisp.set_shader_parameter("age", s.t)
	if s.arc > 0.0:
		return
	if _skulls.is_empty():
		_land(s.radius)
	var fade := smoothstep(0.0, 0.55, s.dur - s.t)
	_mist.set_shader_parameter("age", s.t)
	_mist.set_shader_parameter("fade", fade)
	for i in _skulls.size():
		var phase := i * TAU / 3.0
		var angle := phase + s.id * 2.4 + s.t * 0.16
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * s.radius * (0.44 + i * 0.08)
		var at := s.pos + offset
		at.y = st.ground(at.x, at.z) + 1.15 + 0.27 * sin(s.t * 2.4 + phase)
		var skull := _skulls[i]
		skull.position = at - s.pos
		var pulse := 0.5 + 0.5 * sin(phase + s.t * 2.1)
		skull.set_instance_shader_parameter("strength", fade * smoothstep(0.0, 0.4, s.t) * (0.18 + 0.5 * pulse))
