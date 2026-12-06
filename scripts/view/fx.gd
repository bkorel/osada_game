class_name Fx
extends Node3D
## Эффекты: всплески частиц, летящие обломки, всплывающие надписи, вспышки, тряска камеры.

const MAX_DEBRIS := 260

var ground: Callable
var shake := 0.0

var _debris: Array = []
var _texts: Array = []
var _nums: Array = []  # урон и лечение: дольше добычи и в сторону, не через text()
var _dot: Mesh
var _chip: Mesh
var _pmat: StandardMaterial3D


func _ready() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 8
	sphere.rings = 4
	_dot = sphere
	var box := BoxMesh.new()
	box.size = Vector3(1, 0.6, 0.8)
	_chip = box
	_pmat = StandardMaterial3D.new()
	_pmat.vertex_color_use_as_albedo = true
	_pmat.roughness = 1.0


## Разовый всплеск частиц.
func burst(pos: Vector3, color: Color, amount: int, speed: float, size: float, life: float, gravity: float = -9.0, spread: float = 180.0, chips: bool = false, glow: float = 0.0) -> void:
	var p := CPUParticles3D.new()
	p.mesh = _chip if chips else _dot
	p.material_override = _pmat if glow <= 0.0 else _glow_mat(glow)
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = amount
	p.lifetime = life
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, gravity, 0)
	p.damping_min = 0.6
	p.damping_max = 1.6
	p.scale_amount_min = size * 0.5
	p.scale_amount_max = size
	p.color = color
	if chips:
		p.angular_velocity_min = -400.0
		p.angular_velocity_max = 400.0
		p.particle_flag_rotate_y = true
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1.0))
	curve.add_point(Vector2(0.6, 0.85))
	curve.add_point(Vector2(1, 0.0))
	p.scale_amount_curve = curve
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.emitting = true
	get_tree().create_timer(life + 0.4).timeout.connect(p.queue_free)


func _glow_mat(energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(energy, energy, energy)
	return mat


## Клуб пыли или дыма: частицы растут и медленно поднимаются.
func puff(pos: Vector3, color: Color, amount: int, radius: float, life: float) -> void:
	var p := CPUParticles3D.new()
	p.mesh = _dot
	p.material_override = _pmat
	p.one_shot = true
	p.explosiveness = 0.8
	p.amount = amount
	p.lifetime = life
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius * 0.45
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = radius * 0.3
	p.initial_velocity_max = radius * 1.1
	p.gravity = Vector3(0, 0.9, 0)
	p.damping_min = 1.5
	p.damping_max = 2.6
	p.scale_amount_min = radius * 0.35
	p.scale_amount_max = radius * 0.8
	p.color = color
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.35))
	curve.add_point(Vector2(0.25, 1.0))
	curve.add_point(Vector2(1, 0.0))
	p.scale_amount_curve = curve
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.emitting = true
	get_tree().create_timer(life + 0.4).timeout.connect(p.queue_free)


## Отправить кусок в полёт: он падает, отскакивает от земли и исчезает.
func debris(mesh: Mesh, xf: Transform3D, vel: Vector3, life: float = 4.5) -> void:
	if _debris.size() >= MAX_DEBRIS:
		var old: Dictionary = _debris.pop_front()
		old["node"].queue_free()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	mi.global_transform = xf
	_debris.append({"node": mi, "vel": vel, "spin": Vector3(randf_range(-5, 5), randf_range(-5, 5), randf_range(-5, 5)), "life": life, "rest": false})


func text(pos: Vector3, value: String, color: Color, size: int = 56) -> void:
	var label := Label3D.new()
	label.text = value
	label.font_size = size
	label.pixel_size = 0.012
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = color
	label.outline_size = 14
	label.outline_modulate = Color(0.05, 0.04, 0.03)
	label.position = pos
	add_child(label)
	_texts.append({"node": label, "t": 0.0})


## Цифра урона и лечения. text() не трогаем: «+N» добычи остаётся коротким.
## Сдвиг в отрисовке, чтобы несколько чисел в одной точке не слипались.
func num(pos: Vector3, value: String, color: Color) -> void:
	var label := Label3D.new()
	label.text = value
	label.font_size = 56
	label.pixel_size = 0.012
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = color
	label.outline_size = 14
	label.outline_modulate = Color(0.05, 0.04, 0.03)
	var ang := randf() * TAU
	label.position = pos + Vector3(cos(ang) * 0.35, 0.0, sin(ang) * 0.35)
	add_child(label)
	_nums.append({"node": label, "t": 0.0})


func flash(pos: Vector3, color: Color, energy: float, reach: float, time: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	light.position = pos
	add_child(light)
	var tw := create_tween()
	tw.tween_property(light, "light_energy", 0.0, time)
	tw.tween_callback(light.queue_free)


func boom(pos: Vector3, power: float) -> void:
	flash(pos + Vector3(0, 1.5, 0), Color(1.0, 0.7, 0.35), 9.0 * power, 14.0 * power, 0.35)
	burst(pos + Vector3(0, 0.4, 0), Color(1.0, 0.62, 0.2), int(22 * power), 11.0 * power, 0.5 * power, 0.45, -4.0, 70.0, false, 2.6)
	burst(pos + Vector3(0, 0.3, 0), Color(0.36, 0.28, 0.2), int(26 * power), 13.0 * power, 0.32 * power, 1.3, -20.0, 60.0, true)
	puff(pos + Vector3(0, 0.8, 0), Color(0.3, 0.28, 0.26, 1.0), int(16 * power), 2.6 * power, 1.9)
	shake = maxf(shake, 0.5 * power)


func _process(dt: float) -> void:
	shake = maxf(shake - dt * 1.6, 0.0)
	var i := 0
	while i < _debris.size():
		var d: Dictionary = _debris[i]
		var node: MeshInstance3D = d["node"]
		d["life"] = float(d["life"]) - dt
		if float(d["life"]) <= 0.0:
			node.queue_free()
			_debris.remove_at(i)
			continue
		if float(d["life"]) < 0.6:
			node.scale = Vector3.ONE * maxf(float(d["life"]) / 0.6, 0.01)
		if not d["rest"]:
			var vel: Vector3 = d["vel"]
			vel.y -= 24.0 * dt
			var pos := node.global_position + vel * dt
			var floor_y := (float(ground.call(pos.x, pos.z)) if ground.is_valid() else 0.0) + 0.22
			if pos.y < floor_y:
				pos.y = floor_y
				if absf(vel.y) < 2.2:
					d["rest"] = true
				vel = Vector3(vel.x * 0.55, -vel.y * 0.32, vel.z * 0.55)
				d["spin"] = (d["spin"] as Vector3) * 0.5
			d["vel"] = vel
			node.global_position = pos
			var spin: Vector3 = d["spin"]
			node.rotate_x(spin.x * dt)
			node.rotate_y(spin.y * dt)
			node.rotate_z(spin.z * dt)
		i += 1
	i = 0
	while i < _texts.size():
		var t: Dictionary = _texts[i]
		var label: Label3D = t["node"]
		t["t"] = float(t["t"]) + dt
		label.position.y += dt * 1.8
		label.modulate.a = clampf(2.2 - float(t["t"]) * 2.0, 0.0, 1.0)
		if float(t["t"]) > 1.1:
			label.queue_free()
			_texts.remove_at(i)
			continue
		i += 1
	i = 0
	while i < _nums.size():
		var n: Dictionary = _nums[i]
		var digit: Label3D = n["node"]
		n["t"] = float(n["t"]) + dt
		var age: float = float(n["t"])
		# 1,4 м за 1,6 с: сначала читается, к концу растворяется.
		digit.position.y += dt * (1.4 / 1.6)
		digit.modulate.a = clampf((1.6 - age) / 0.7, 0.0, 1.0)
		if age >= 1.6:
			digit.queue_free()
			_nums.remove_at(i)
			continue
		i += 1
