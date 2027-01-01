class_name Fx
extends Node3D
## Эффекты: всплески частиц, летящие обломки, всплывающие надписи, вспышки, тряска камеры.

const MAX_DEBRIS := 260
const MAX_IMPACTS := 12
const FLECKS := 10

class Impact:
	var at: Vector3
	var metal: bool
	var stone: bool
	var age := 0.0
	var velocity := PackedVector3Array()

var ground: Callable
var seen: Callable
var shake := 0.0

var _debris: Array = []
var _texts: Array = []
var _impacts: Array[Impact] = []
var _flecks := MultiMesh.new()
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
	# Вся схватка рисуется одним набором частиц, без огней и таймеров на каждый удар.
	_flecks.mesh = QuadMesh.new()
	_flecks.transform_format = MultiMesh.TRANSFORM_3D
	_flecks.use_colors = true
	_flecks.instance_count = MAX_IMPACTS * FLECKS
	_flecks.visible_instance_count = 0
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = _flecks
	var mat := _glow_mat(1.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var soft := GradientTexture2D.new()
	soft.width = 32
	soft.height = 32
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	soft.gradient = Gradient.new()
	soft.gradient.colors = PackedColorArray([Color.WHITE, Color(Color.WHITE, 0.0)])
	soft.gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	mat.albedo_texture = soft
	batch.material_override = mat
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)


## Событие даёт высоту груди, но не направление прилёта. Веер раскрывается от щита.
func armor_hit(pos: Vector3, yaw: float) -> void:
	var front := Vector3.FORWARD.rotated(Vector3.UP, yaw)
	_impact(pos + front * 0.32, front, true)


## У кладки летим наружу, на открытой земле — во все стороны от точки падения.
func dust_hit(pos: Vector3, outward := Vector3.ZERO) -> void:
	_impact(pos, outward, false)


func _impact(pos: Vector3, outward: Vector3, metal: bool) -> void:
	var density := GfxSettings.fire_mul()
	if _impacts.size() >= roundi(MAX_IMPACTS * density):
		return
	for other in _impacts:
		if other.metal == metal and other.age < 0.12 and other.at.distance_squared_to(pos) < 2.25:
			return
	var hit := Impact.new()
	hit.at = pos
	hit.metal = metal
	hit.stone = not metal and not outward.is_zero_approx()
	var count := roundi(FLECKS * density)
	var fan := not outward.is_zero_approx()
	var axis := outward.normalized() if fan else Vector3.FORWARD
	var spread := 1.25 if fan else PI
	for i in count:
		var angle := lerpf(-spread, spread, (i + randf()) / count)
		var v := axis.rotated(Vector3.UP, angle)
		if metal:
			v *= randf_range(3.4, 6.8)
			v.y = randf_range(-0.6, 5.2)
		else:
			v *= randf_range(1.3, 3.1)
			v.y = randf_range(1.4, 3.2)
		hit.velocity.append(v)
	_impacts.append(hit)


func _tick_impacts(dt: float) -> void:
	if _impacts.is_empty():
		return
	var camera := get_viewport().get_camera_3d().global_basis
	var count := 0
	for i in range(_impacts.size() - 1, -1, -1):
		var hit := _impacts[i]
		hit.age += dt
		var t := hit.age / (0.23 if hit.metal else 0.38)
		if t >= 1.0 or not _visible_at(hit.at):
			_impacts.remove_at(i)
			continue
		for j in hit.velocity.size():
			var v := hit.velocity[j]
			var p := hit.at + v * hit.age
			var basis := camera
			var color: Color
			if hit.metal:
				# Раскалённые штрихи вытягиваются по касательной, остывают и укорачиваются.
				p.y -= 8.0 * hit.age * hit.age
				v.y -= 16.0 * hit.age
				var width := 0.11 * (1.0 - t * 0.7)
				var along := Vector2(camera.x.dot(v), camera.y.dot(v))
				basis = camera * Basis(Vector3.BACK, atan2(-along.x, along.y))
				basis = basis.scaled_local(Vector3(width, maxf(width, along.length() * 0.105 * (1.0 - t)), 1))
				color = Color(5.0, 2.5, 0.45).lerp(Color(1.6, 0.32, 0.035, 0.0), t * t)
			else:
				color = Color("cbbda6") if hit.stone else Color("c59c6c")
				if j % 2 == 0:
					# Мелкая взвесь тормозит и расползается. Тяжёлые крупинки падают сквозь неё.
					p = hit.at.lerp(p, 0.85 - 0.4 * t)
					basis = basis.scaled_local(Vector3(1.0, 0.74, 1.0) * (0.26 + 0.85 * t))
					color.a = 0.63 * (1.0 - t)
				else:
					p.y -= 9.8 * hit.age * hit.age
					basis = basis.scaled_local(Vector3(0.17, 0.13, 1.0) * (1.0 - t * t))
					color = color.darkened(0.35).srgb_to_linear()
			if not _visible_at(p):
				continue
			_flecks.set_instance_transform(count, Transform3D(basis, p))
			_flecks.set_instance_color(count, color)
			count += 1
	_flecks.visible_instance_count = count


func _visible_at(pos: Vector3) -> bool:
	return not seen.is_valid() or seen.call(pos.x, pos.z)


## Разовый всплеск частиц.
func burst(pos: Vector3, color: Color, amount: int, speed: float, size: float, life: float, gravity: float = -9.0, spread: float = 180.0, chips: bool = false, glow: float = 0.0, direction: Vector3 = Vector3.UP) -> void:
	var p := CPUParticles3D.new()
	p.mesh = _chip if chips else _dot
	p.material_override = _pmat if glow <= 0.0 else _glow_mat(glow)
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = amount
	p.lifetime = life
	p.direction = direction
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


func cannon_fire(pos: Vector3, dir: Vector3) -> void:
	flash(pos + dir * 0.45, Color("ffb754"), 10.0, 8.0, 0.19)
	burst(pos, Color("ffab39"), 13, 10.0, 0.48, 0.17, 0.0, 20.0, false, 3.5, dir)
	burst(pos, Color("ffe28c"), 10, 14.0, 0.10, 0.30, -6.5, 28.0, false, 2.8, dir)
	puff(pos + dir * 0.9, Color("918578"), 13, 1.55, 1.65)


## Тёмное чугунное ядро с коротким огненным следом. Локальный нос смотрит в −Z.
static func enemy_ball() -> Node3D:
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.25
	sphere.height = 0.5
	sphere.radial_segments = 16
	sphere.rings = 8
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color("494345")
	iron.metallic = 0.75
	iron.roughness = 0.32
	iron.emission_enabled = true
	iron.emission = Color("612313")
	sphere.material = iron
	ball.mesh = sphere
	var trail := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.18
	cone.bottom_radius = 0.0
	cone.height = 1.65
	cone.radial_segments = 10
	var ember := StandardMaterial3D.new()
	ember.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ember.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ember.albedo_color = Color(2.4, 0.52, 0.08, 0.72)
	cone.material = ember
	trail.mesh = cone
	trail.rotation.x = -PI * 0.5
	trail.position.z = cone.height * 0.5 + 0.16
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball.add_child(trail)
	return ball


func boom(pos: Vector3, power: float) -> void:
	flash(pos + Vector3(0, 1.5, 0), Color(1.0, 0.7, 0.35), 9.0 * power, 14.0 * power, 0.35)
	burst(pos + Vector3(0, 0.4, 0), Color(1.0, 0.62, 0.2), int(22 * power), 11.0 * power, 0.5 * power, 0.45, -4.0, 70.0, false, 2.6)
	burst(pos + Vector3(0, 0.3, 0), Color(0.36, 0.28, 0.2), int(26 * power), 13.0 * power, 0.32 * power, 1.3, -20.0, 60.0, true)
	puff(pos + Vector3(0, 0.8, 0), Color(0.3, 0.28, 0.26, 1.0), int(16 * power), 2.6 * power, 1.9)
	shake = maxf(shake, 0.5 * power)


func _process(dt: float) -> void:
	_tick_impacts(dt)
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
