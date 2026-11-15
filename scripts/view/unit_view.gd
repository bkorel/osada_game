class_name UnitView
extends Node3D
## Фигура героя или врага: модель, анимации, полоска здоровья, вспышка при ударе.

static var _looped := {}
static var _overlay: ShaderMaterial
static var _bar_mesh: QuadMesh
static var _bar_mat: ShaderMaterial
static var night := 0.0            # 0 — день, 1 — ночь; выставляет Game, от этого зависит яркость огоньков

var model: Node3D
var player: AnimationPlayer
var height := 2.0
var walk_speed := 1.0

var _busy := ""
var _dead := false
var _bar: MeshInstance3D
var _meshes: Array = []
var _flash := 0.0
var _goal := Vector3.ZERO
var _goal_yaw := 0.0
var _placed := false
var _lean: Node3D
var _light: OmniLight3D
var _light_hold: Node3D
var _light_phase := 0.0
var _light_off := Vector3.ZERO
var _light_shadow := true
var _light_day := 0.0
var _light_night := 0.0
var _flick_hz := 0.0
var _flick_base := 1.0
var _flick_a := 0.0
var _flick_b := 0.0
var _flick_k := 1.0
var _xray := Color(1.0, 0.25, 0.2, 0.26)


func setup(model_name: String, tint: Color, bar_color: Color, fallback_height: float = 1.8, xray: Color = Color(1.0, 0.25, 0.2, 0.26), forced_height: bool = false) -> void:
	_lean = Node3D.new()
	_xray = xray
	add_child(_lean)
	if Models.has(model_name):
		model = Models.make(model_name)
		_lean.add_child(model)
		player = Models.animation_player(model)
		for item in model.find_children("*", "MeshInstance3D", true, false):
			_meshes.append(item)
		var box := AABB()
		var first := true
		for mi: MeshInstance3D in _meshes:
			var bb := mi.get_aabb()
			box = bb if first else box.merge(bb)
			first = false
		height = clampf(box.position.y + box.size.y, 0.8, 9.0) * model.scale.y
		if height < 0.9 or forced_height:
			height = fallback_height
		if player != null and not _looped.has(model_name):
			_looped[model_name] = true
			for name in ["idle", "walk"]:
				if player.has_animation(name):
					player.get_animation(name).loop_mode = Animation.LOOP_LINEAR
	else:
		model = Node3D.new()
		_lean.add_child(model)
		var mi := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = fallback_height * 0.2
		cap.height = fallback_height
		mi.mesh = cap
		mi.position.y = fallback_height * 0.5
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tint
		mi.material_override = mat
		model.add_child(mi)
		height = fallback_height
	if _bar_mesh == null:
		_bar_mesh = QuadMesh.new()
		_bar_mesh.size = Vector2(1.5, 0.17)
		_bar_mat = ShaderMaterial.new()
		_bar_mat.shader = load("res://shaders/bar.gdshader")
		_overlay = ShaderMaterial.new()
		_overlay.shader = load("res://shaders/unit_overlay.gdshader")
	for mi: MeshInstance3D in _meshes:
		mi.material_overlay = _overlay
		mi.set_instance_shader_parameter("xray", _xray)
		mi.set_instance_shader_parameter("flash", 0.0)
	_bar = MeshInstance3D.new()
	_bar.mesh = _bar_mesh
	_bar.material_override = _bar_mat
	_bar.position.y = height + 0.45
	_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bar.set_instance_shader_parameter("tint", bar_color)
	_bar.visible = false
	_bar.scale = Vector3.ONE * clampf(height / 2.0, 0.8, 1.9)
	add_child(_bar)
	if player != null:
		player.animation_finished.connect(_on_finished)
		_play("idle", 1.0)


## Свет из записи Defs: висит на кости и мерцает. Тень включает Game, и только у ближайших.
func add_light(spec: Dictionary) -> void:
	_light = OmniLight3D.new()
	var col: Color = spec["color"]
	_light.light_color = col
	_light.omni_range = float(spec["range"])
	_light.omni_attenuation = float(spec["atten"])
	# Двойной параболоид — два прохода вместо шести граней куба.
	_light.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
	_light.shadow_enabled = false
	_light.light_energy = 0.0
	_light_shadow = bool(spec.get("shadow", true))
	var off: Vector3 = spec["off"]
	_light_off = off
	_light_day = float(spec["day"])
	_light_night = float(spec["night"])
	var flick: Dictionary = spec["flick"]
	_flick_hz = float(flick["hz"])
	_flick_base = float(flick["base"])
	_flick_a = float(flick["a"])
	_flick_b = float(flick["b"])
	_flick_k = float(flick["k"])
	_light_phase = randf() * TAU
	_light.position = Vector3(0, height * 0.95, 0)
	add_child(_light)
	var bone: String = spec["bone"]
	if model == null:
		return
	for item in model.find_children("*", "Skeleton3D", true, false):
		var skeleton: Skeleton3D = item
		if skeleton.find_bone(bone) >= 0:
			var hold := BoneAttachment3D.new()
			skeleton.add_child(hold)
			hold.bone_name = bone
			_light_hold = hold
			break


## Может ли свет этой фигуры бросать тень (сам свет есть и в его записи нет shadow: false).
func can_shadow() -> bool:
	return _light != null and _light_shadow


func set_light_shadow(on: bool) -> void:
	if _light != null and _light.shadow_enabled != on:
		_light.shadow_enabled = on


func place(pos: Vector3, yaw: float) -> void:
	_goal = pos
	_goal_yaw = yaw
	position = pos
	rotation.y = yaw
	_placed = true


## Каждый кадр: подтянуть фигуру к положению из состояния и выбрать анимацию.
func follow(pos: Vector3, yaw: float, moving: bool, dt: float) -> void:
	if not _placed:
		place(pos, yaw)
	_goal = pos
	_goal_yaw = yaw
	if _dead:
		return
	if position.distance_to(_goal) > 9.0:
		position = _goal
	else:
		position = position.lerp(_goal, minf(dt * 16.0, 1.0))
	rotation.y = lerp_angle(rotation.y, _goal_yaw, minf(dt * 14.0, 1.0))
	if _busy == "":
		_play("walk" if moving else "idle", walk_speed if moving else 1.0)
	if _light != null:
		if _light_hold != null:
			# Смещение едет вместе с фигурой: у машины факелы на носу, и при развороте свет должен идти за ними.
			_light.global_position = _light_hold.global_position + Basis(Vector3.UP, rotation.y) * _light_off
		_light_phase += dt * _flick_hz
		var flicker := _flick_base + _flick_a * sin(_light_phase) + _flick_b * sin(_light_phase * _flick_k)
		_light.light_energy = lerpf(_light_day, _light_night, night) * maxf(flicker, 0.0)
	if _flash > 0.0:
		_flash -= dt
		if _flash <= 0.0:
			for mi: MeshInstance3D in _meshes:
				mi.set_instance_shader_parameter("flash", 0.0)


func set_hp(frac: float, show_full: bool = false) -> void:
	_bar.visible = not _dead and (frac < 0.999 or show_full)
	_bar.set_instance_shader_parameter("frac", clampf(frac, 0.0, 1.0))


## Разовая анимация. seconds > 0 растягивает её на заданное время.
func act(name: String, seconds: float = -1.0) -> void:
	if _dead or player == null or not player.has_animation(name):
		return
	var speed := 1.0
	if seconds > 0.0:
		speed = player.get_animation(name).length / seconds
	_busy = name
	player.stop()
	player.play(name, 0.06, speed)


## bury — утопить фигуру и удалить. Так уходят враги; герой остаётся лежать до revive().
func die(bury: bool = true) -> void:
	if _dead:
		return
	_dead = true
	_bar.visible = false
	if _light != null:
		_light.shadow_enabled = false
		create_tween().tween_property(_light, "light_energy", 0.0, 0.5)
	for mi: MeshInstance3D in _meshes:
		mi.material_overlay = null
	if player != null and player.has_animation("death"):
		player.play("death", 0.08, 1.15)
	else:
		var tw := create_tween()
		tw.tween_property(_lean, "rotation:x", -PI / 2, 0.4)
	if not bury:
		return
	var sink := create_tween()
	sink.tween_interval(2.6)
	sink.tween_property(self, "position:y", position.y - height * 0.5 - 0.6, 1.4)
	sink.tween_callback(queue_free)


func revive() -> void:
	_dead = false
	_busy = ""
	_flash = 0.0
	_lean.rotation.x = 0.0
	for mi: MeshInstance3D in _meshes:
		mi.material_overlay = _overlay
		mi.set_instance_shader_parameter("xray", _xray)
		mi.set_instance_shader_parameter("flash", 0.0)
	if player != null:
		player.play("idle")


func is_dead() -> bool:
	return _dead


func busy() -> bool:
	return _busy != ""


func hit_flash() -> void:
	if _dead:
		return
	_flash = 0.09
	for mi: MeshInstance3D in _meshes:
		mi.set_instance_shader_parameter("flash", 0.7)


func _play(name: String, speed: float) -> void:
	if player == null or not player.has_animation(name):
		return
	if player.current_animation != name:
		player.play(name, 0.14, speed)
	elif absf(player.get_playing_speed() - speed) > 0.01:
		player.play(name, -1.0, speed)


func _on_finished(_name: StringName) -> void:
	if not _dead:
		_busy = ""
