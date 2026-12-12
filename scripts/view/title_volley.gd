extends RefCounted
## Один стрелок заставки. Прицел, замах и полёт принадлежат одной стоянке.

var view: UnitView
var kind: String
var _first: float
var _period: float
var _next: float
var _slot: int
var _index: int
var _hit: float
var _duration: float
var _release: float
var _loaded: MeshInstance3D
var _target: UnitView
var _shot: Node3D
var _start: Vector3
var _end: Vector3
var _rise: float
var _flight: float
var _elapsed: float


func _init(actor: UnitView, projectile: String, spec: Dictionary, first: float, period: float, slot: int) -> void:
	view = actor
	kind = projectile
	_slot = slot
	_index = slot
	_first = first
	_next = first
	_period = period
	_duration = float(spec["alen"])
	_hit = float(spec["hit"])
	_release = _hit
	_flight = 1.16
	_rise = 10.1 if kind == "blob" else 9.1
	if kind == "arrow":
		# В archer_grok тетива отпущена на кадре 55 из 78. Совмещаем его с alen × hit.
		_release = 55.0 / 78.0
		_flight = 1.28
		_rise = 10.2 + 0.8 * slot
		_loaded = view.model.find_child("Arrow*", true, false) as MeshInstance3D


func reset() -> void:
	_next = _first
	_index = _slot
	if _target != null:
		_finish()
	if _shot != null:
		_shot.queue_free()
		_shot = null


func _finish() -> void:
	view.remove_meta("aim")
	if kind != "arrow":
		view.charge_spell("")
	if _loaded != null:
		_loaded.show()
	_target = null


## Возвращаем true только в кадре вылета. Положение клипа учитывает скорость
## AnimationPlayer и не тратит первый кадр замаха дважды.
func tick(scene: Node3D, camera: Camera3D, targets: Array, phase: float, left: float, dt: float) -> bool:
	if _target != null:
		if _target not in targets or not _visible(_target, camera):
			reset()
		elif _shot != null:
			_fly(dt)
		elif not _visible(view, camera) or left <= _flight or not view.busy() or view.player.current_animation != "attack":
			_finish()
		elif view.player.current_animation_position >= _release * view.player.current_animation_length:
			_launch(scene)
			return true
		return false
	if phase < _next or view.busy() or left <= _duration * _hit + _flight + 0.1:
		return false
	if not _visible(view, camera):
		return false
	_target = _pick(targets, camera)
	if _target == null:
		return false
	_index += 1
	_next += _period
	# follow ждёт угол в координатах родителя. У противника Army повёрнута и увеличена.
	var offset := view.get_parent_node_3d().to_local(_target.global_position) - view.position
	view.set_meta("aim", atan2(-offset.x, -offset.z))
	view.act("attack", _duration * _hit / _release, true)
	if kind != "arrow":
		view.charge_spell("blob" if kind == "blob" else "ball")
	return false


func _chest(unit: UnitView) -> Vector3:
	return unit.to_global(Vector3.UP * unit.height * 0.6)


func _visible(unit: UnitView, camera: Camera3D) -> bool:
	return unit.is_visible_in_tree() and not unit.is_dead() and not bool(unit.get_meta("distant", false)) \
			and not bool(unit.get_meta("running", false)) and camera.is_position_in_frustum(_chest(unit))


func _pick(targets: Array, camera: Camera3D) -> UnitView:
	# Первые три в строю стоят со стороны открытого поля, перед тылом и декорациями.
	var choices: Array[UnitView] = []
	for unit: UnitView in targets:
		if _visible(unit, camera):
			choices.append(unit)
			if choices.size() == 3:
				break
	if choices.is_empty():
		return null
	return choices[_index % choices.size()]


func _launch(scene: Node3D) -> void:
	var arrow := kind == "arrow"
	_start = view.to_global(Vector3(0.0, view.height * 0.7, -0.5))
	for rig: Skeleton3D in view.model.find_children("*", "Skeleton3D", true, false):
		var bone := rig.find_bone("hand_l" if arrow else "hand_r")
		if bone >= 0:
			_start = rig.to_global(rig.get_bone_global_pose(bone).origin)
			break
	_end = _chest(_target)
	_elapsed = 0.0
	if arrow:
		if _loaded != null:
			_loaded.hide()
		_shot = _make_arrow()
	else:
		view.charge_spell("")
		_shot = _make_title_orb()
	scene.add_child(_shot)
	_fly(0.0)


func _fly(dt: float) -> void:
	_elapsed += dt
	var u := minf(_elapsed / _flight, 1.0)
	_shot.global_position = _start.lerp(_end, u) + Vector3.UP * (4.0 * _rise * u * (1.0 - u))
	if kind == "arrow":
		# Производная параболы поворачивает наконечник вниз после вершины.
		var tangent := _end - _start + Vector3.UP * (4.0 * _rise * (1.0 - 2.0 * u))
		_shot.look_at(_shot.global_position + tangent, Vector3.UP)
		# У кисти стрела ещё короткая, к цели приходит остриём.
		_shot.scale = Vector3.ONE * lerpf(0.42, 1.0, smoothstep(0.0, 0.14, u))
		_shot.global_position -= tangent.normalized() * u
	if u >= 1.0:
		_target.hit_flash(0.38 if kind == "arrow" else 0.54)
		_shot.queue_free()
		_shot = null
		_finish()


func _make_arrow() -> Node3D:
	var node := Node3D.new()
	var arrow := Models.make("arrow")
	arrow.scale = Vector3(3.0, 3.0, 2.5)
	for mesh: GeometryInstance3D in arrow.find_children("*", "GeometryInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(arrow)
	# Светлая сужающаяся полоса за оперением остаётся видна и без свечения графики.
	var trail := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.086
	cone.height = 2.6
	cone.radial_segments = 8
	trail.mesh = cone
	trail.rotation.x = PI * 0.5
	trail.position.z = 2.25
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.86, 0.52, 0.78)
	trail.material_override = mat
	node.add_child(trail)
	return node


## Тот же вид, что Game._make_spell_orb: шар + emission + OmniLight.
func _make_title_orb() -> Node3D:
	var node := Node3D.new()
	var col := Color(1.0, 0.45, 0.12)
	var emit := Color(1.0, 0.35, 0.05)
	var radius := 0.48
	var energy := 3.0
	var reach := 9.0
	var glow := 5.0
	if kind == "blob":
		col = Color(0.62, 0.22, 1.0)
		emit = Color(0.55, 0.15, 1.0)
		radius = 0.38
		energy = 2.2
		reach = 6.5
		glow = 4.5
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	var mi := MeshInstance3D.new()
	mi.mesh = ball
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = emit
	mat.emission_energy_multiplier = glow
	mat.roughness = 0.35
	mi.material_override = mat
	node.add_child(mi)
	var light := OmniLight3D.new()
	light.light_color = col
	light.omni_range = reach
	light.omni_attenuation = 1.35
	light.light_energy = energy
	light.shadow_enabled = false
	node.add_child(light)
	return node
