class_name UnitView
extends Node3D
## Фигура героя или врага: модель, анимации, полоска здоровья, вспышка при ударе.

## Тело, падавшее выше земли, коснулось её в своей точке. Игра вешает пыль.
signal landed(at: Vector3)

static var _looped := {}
static var _bar_mesh: QuadMesh
static var _bar_mat: ShaderMaterial
static var night := 0.0            # 0 — день, 1 — ночь; выставляет Game, от этого зависит яркость огоньков
# Все фигуры пишут в трафарет один номер. Накладка одна на всех.
static var _writers := {}
static var _overlay: ShaderMaterial

var model: Node3D
var player: AnimationPlayer
var height := 2.0
var walk_speed := 1.0

var _busy := ""
var _pose := false
var _frozen := false
var _freeze_lock := false
var _dead := false
var _fall: Tween
var _bar: MeshInstance3D
var _meshes: Array = []
var _flash := 0.0
var _marks := true             # полоска, силуэт и вспышка; в серой зоне у врага выключены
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
var _fires: Array[CPUParticles3D] = []
var _fire_off: Array[Vector3] = []
var _fire_lit := false
var _xray := Color(1.0, 0.25, 0.2, 0.26)

# Общие на всех факелы: меш, материал, цвет по жизни. Создаются один раз.
static var _flame_mesh: QuadMesh
static var _spark_mesh: QuadMesh
static var _flame_mat: StandardMaterial3D
static var _spark_mat: StandardMaterial3D
static var _flame_ramp: Gradient
static var _spark_ramp: Gradient
static var _fuse_ramp: Gradient
static var _flame_curve: Curve
static var _spark_curve: Curve


func setup(model_name: String, _tint: Color, bar_color: Color, fallback_height: float = 1.8, xray: Color = Color(1.0, 0.25, 0.2, 0.26), forced_height: bool = false) -> void:
	_lean = Node3D.new()
	_xray = xray
	add_child(_lean)
	# Файла нет — make отдаёт розовую коробку. Отдельную заглушку не заводим.
	var known := Models.has(model_name)
	model = Models.make(model_name)
	_lean.add_child(model)
	player = Models.animation_player(model)
	for item in model.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(item)
	if known and not _meshes.is_empty():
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
		height = fallback_height
	if _bar_mesh == null:
		_bar_mesh = QuadMesh.new()
		_bar_mesh.size = Vector2(1.5, 0.17)
		_bar_mat = ShaderMaterial.new()
		_bar_mat.shader = load("res://shaders/bar.gdshader")
	_bind_shell()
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


## Одна копия на исходный материал, не на фигуру. Номер 1 — тот же, что в шейдерах накладки.
static func _writer_for(src: Material) -> Material:
	var key := src.get_instance_id()
	if _writers.has(key):
		var cached: Material = _writers[key]
		return cached
	var mat: StandardMaterial3D = src.duplicate() as StandardMaterial3D
	mat.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
	mat.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
	mat.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_ALWAYS
	mat.stencil_reference = 1
	_writers[key] = mat
	return mat


static func _ensure_overlay() -> void:
	if _overlay != null:
		return
	var xray := ShaderMaterial.new()
	xray.shader = load("res://shaders/unit_overlay.gdshader")
	_overlay = ShaderMaterial.new()
	_overlay.shader = load("res://shaders/unit_flash.gdshader")
	_overlay.next_pass = xray


## Базовый проход отмечает видимые пиксели любой фигуры, накладка рисует силуэт в остальных.
func _bind_shell() -> void:
	if _meshes.is_empty():
		return
	_ensure_overlay()
	for mi: MeshInstance3D in _meshes:
		var mesh := mi.mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var src: Material = mesh.surface_get_material(s)
			if src == null:
				continue
			mi.set_surface_override_material(s, _writer_for(src))
		mi.material_overlay = _overlay
		mi.set_instance_shader_parameter("xray", _xray)
		mi.set_instance_shader_parameter("flash", 0.0)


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
	_add_fire(spec)


## Огонь из light.fire. Точки — в тех же осях, что off.
## Языки живут в мире: пока носитель идёт, уже выпущенные остаются сзади и пламя тянется назад.
## Искры живут дольше и должны взлететь вверх у самого факела. В мировых осях бегущий гоблин
## оставил бы хвост в несколько метров, поэтому искра держится системы факела.
## CPUParticles3D, а не GPU: излучателей десятки, частиц в каждом мало. Отдельный проход
## видеокарты на каждый факел дороже самих частиц. Скрытая фигура (туман) не видна —
## у её излучателей emitting выключен, и Godot их не считает.
func _add_fire(spec: Dictionary) -> void:
	if not spec.has("fire"):
		return
	var fire: Dictionary = spec["fire"]
	var kind: String = fire["kind"]
	var points: Array = fire["at"]
	_fire_assets()
	for i in points.size():
		var at: Vector3 = points[i]
		if kind == "flame":
			# Язык и искры — те же, что у горящего строения и стрелы: правка вида факела идёт в одно место.
			for p in make_flames():
				var flame: CPUParticles3D = p
				_fires.append(flame)
				_fire_off.append(at)
		elif kind == "sparks":
			_fires.append(_emitter_sparks(true))
			_fire_off.append(at)
	for p: CPUParticles3D in _fires:
		add_child(p)


## Язык и искры факела. Строение и стрела берут тот же вид и меняют только размер и срок жизни.
static func make_flames() -> Array:
	_fire_assets()
	return [_emitter_flame(), _emitter_sparks(false)]


static func _emitter_flame() -> CPUParticles3D:
	var p := _emitter(_flame_mesh, _flame_mat, _flame_ramp, _flame_curve)
	# За жизнь язык поднимается примерно на полметра. Хвост не гасим рано:
	# иначе видна только жёлтая пятка у факела, а отставшая часть уже прозрачна.
	# У бегущего гоблина видимый хвост около метра, у стоящего огонь идёт вверх.
	p.amount = 14
	p.lifetime = 0.28
	p.lifetime_randomness = 0.18
	p.randomness = 0.3
	p.local_coords = false
	p.spread = 9.0
	p.initial_velocity_min = 1.55
	p.initial_velocity_max = 2.25
	p.gravity = Vector3(0, 0.35, 0)
	p.damping_min = 0.1
	p.damping_max = 0.3
	p.scale_amount_min = 0.85
	p.scale_amount_max = 1.15
	p.angle_min = -14.0
	p.angle_max = 14.0
	p.hue_variation_min = -0.02
	p.hue_variation_max = 0.03
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.028
	p.lifetime *= randf_range(0.94, 1.06)
	p.preprocess = p.lifetime
	return p


static func _emitter_sparks(fuse: bool) -> CPUParticles3D:
	var p := _emitter(_spark_mesh, _spark_mat, (_fuse_ramp if fuse else _spark_ramp), _spark_curve)
	p.local_coords = true
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	if fuse:
		# Фитиль: мельче и чаще, красно-оранжевые, взлетают на треть метра, не на полтора.
		p.amount = 10
		p.lifetime = 0.34
		p.lifetime_randomness = 0.3
		p.randomness = 0.55
		p.spread = 48.0
		p.initial_velocity_min = 0.55
		p.initial_velocity_max = 1.4
		p.gravity = Vector3(0, -1.5, 0)
		p.damping_min = 0.35
		p.damping_max = 0.9
		p.scale_amount_min = 0.2
		p.scale_amount_max = 0.4
		p.emission_sphere_radius = 0.01
		p.hue_variation_min = -0.02
		p.hue_variation_max = 0.04
	else:
		# 6 искр сразу, живут ~0.9 с и за это время набирают 1.2–1.5 м.
		p.amount = 6
		p.lifetime = 0.9
		p.lifetime_randomness = 0.12
		p.randomness = 0.28
		p.spread = 13.0
		p.initial_velocity_min = 1.55
		p.initial_velocity_max = 2.15
		p.gravity = Vector3(0, -0.65, 0)
		p.damping_min = 0.08
		p.damping_max = 0.28
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.0
		p.emission_sphere_radius = 0.018
		p.hue_variation_min = -0.01
		p.hue_variation_max = 0.025
	p.preprocess = p.lifetime
	return p


static func _emitter(mesh: Mesh, mat: Material, ramp: Gradient, curve: Curve) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = mesh
	p.material_override = mat
	p.color = Color.WHITE
	p.color_ramp = ramp
	p.scale_amount_curve = curve
	p.emitting = false
	p.one_shot = false
	p.explosiveness = 0.0
	p.direction = Vector3.UP
	p.gravity = Vector3.ZERO
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return p


func _place_fires() -> void:
	if _fires.is_empty() or _dead:
		return
	var on := is_visible_in_tree()
	if on or _fire_lit:
		var origin := global_position
		if _light_hold != null:
			origin = _light_hold.global_position
		var basis := Basis(Vector3.UP, rotation.y)
		for i in _fires.size():
			var p: CPUParticles3D = _fires[i]
			p.global_position = origin + basis * _fire_off[i]
	if on == _fire_lit:
		return
	_fire_lit = on
	for p: CPUParticles3D in _fires:
		p.emitting = on
		if on:
			p.restart()


## Новых частиц больше нет. Уже вылетевшие догорают, пока жив узел фигуры.
func _douse_fire() -> void:
	if _fires.is_empty():
		return
	_fire_lit = false
	for p: CPUParticles3D in _fires:
		p.emitting = false


static func _fire_assets() -> void:
	if _flame_mat != null:
		return
	_flame_mesh = QuadMesh.new()
	_flame_mesh.size = Vector2(0.16, 0.28)
	_spark_mesh = QuadMesh.new()
	_spark_mesh.size = Vector2(0.05, 0.05)
	_flame_mat = _fire_mat(_soft_tex(40, 64, false), BaseMaterial3D.BILLBOARD_FIXED_Y, Color(0.7, 0.62, 0.5))
	_spark_mat = _fire_mat(_soft_tex(24, 24, true), BaseMaterial3D.BILLBOARD_ENABLED, Color(1.7, 1.55, 1.3))
	_flame_ramp = _ramp(0.28, Color(1.0, 0.95, 0.48, 1.0), Color(1.0, 0.55, 0.08, 0.95), 0.72, Color(0.95, 0.28, 0.04, 0.8), Color(0.55, 0.06, 0.01, 0.0))
	_spark_ramp = _ramp(0.3, Color(1.0, 0.97, 0.8, 1.0), Color(1.0, 0.75, 0.2, 1.0), 0.7, Color(1.0, 0.35, 0.05, 0.55), Color(0.85, 0.12, 0.02, 0.0))
	_fuse_ramp = _ramp(0.12, Color(1.0, 0.45, 0.08, 1.0), Color(1.0, 0.32, 0.05, 0.95), 0.55, Color(0.9, 0.16, 0.02, 0.5), Color(0.55, 0.05, 0.01, 0.0))
	_flame_curve = Curve.new()
	_flame_curve.add_point(Vector2(0.0, 0.65))
	_flame_curve.add_point(Vector2(0.16, 1.0))
	_flame_curve.add_point(Vector2(0.78, 0.9))
	_flame_curve.add_point(Vector2(1.0, 0.0))
	_spark_curve = _life_curve(0.35, 1.0, 0.0)


static func _fire_mat(tex: Texture2D, billboard: BaseMaterial3D.BillboardMode, energy: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = billboard
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	mat.albedo_color = energy
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.disable_receive_shadows = true
	return mat


static func _ramp(a_at: float, base: Color, a: Color, b_at: float, b: Color, tip: Color) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, base)
	g.set_color(1, tip)
	g.add_point(a_at, a)
	g.add_point(b_at, b)
	return g


static func _life_curve(born: float, mid: float, tip: float) -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, born))
	c.add_point(Vector2(0.22, mid))
	c.add_point(Vector2(1.0, tip))
	return c


static func _soft_tex(w: int, h: int, spark: bool) -> Texture2D:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var u := (float(x) + 0.5) / float(w) * 2.0 - 1.0
			var v := (float(y) + 0.5) / float(h)
			var alpha := 0.0
			if spark:
				var r := sqrt(u * u + (v * 2.0 - 1.0) * (v * 2.0 - 1.0))
				alpha = clampf(1.0 - r, 0.0, 1.0)
				alpha *= alpha
			else:
				# Остриё сверху, шире к основанию: карточка читается языком, а не квадратом.
				var width := 0.15 + 0.85 * pow(maxf(v, 0.02), 0.55)
				var nx := u / width
				var along := (v - 0.8) / 0.55
				var d := nx * nx + along * along
				alpha = clampf(1.0 - d, 0.0, 1.0)
				alpha = alpha * alpha * (3.0 - 2.0 * alpha)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)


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
	_place_fires()
	if _flash > 0.0:
		_flash -= dt
		if _flash <= 0.0:
			for mi: MeshInstance3D in _meshes:
				mi.set_instance_shader_parameter("flash", 0.0)


func set_hp(frac: float, show_full: bool = false) -> void:
	_bar.visible = _marks and not _dead and (frac < 0.999 or show_full)
	_bar.set_instance_shader_parameter("frac", clampf(frac, 0.0, 1.0))


## Полоска, силуэт сквозь преграду и красная вспышка. В серой зоне их нет: они рисуются поверх тумана.
func set_marks(on: bool) -> void:
	if _marks != on:
		_marks = on
		if on:
			_bind_shell()
		else:
			_flash = 0.0
			for mi: MeshInstance3D in _meshes:
				mi.material_overlay = null
				mi.set_instance_shader_parameter("flash", 0.0)
	if not _marks and _bar != null:
		_bar.visible = false


## Разовая анимация. seconds > 0 растягивает её на заданное время.
## Пока фигура держит позу, повторный attack не сбрасывает уже опущенный кадр.
func act(name: String, seconds: float = -1.0) -> void:
	if _dead or player == null or not player.has_animation(name):
		return
	if _pose and name == "attack" and (_frozen or _busy == "attack"):
		return
	var speed := 1.0
	if seconds > 0.0:
		speed = player.get_animation(name).length / seconds
	_busy = name
	_frozen = false
	player.stop()
	player.play(name, 0.06, speed)


## Держать позу удара: attack доигрывается и замирает на последнем кадре, пока признак стоит.
func set_pose(hold: bool) -> void:
	if hold == _pose:
		if hold and not _frozen and _busy != "attack":
			_freeze_attack()
		return
	_pose = hold
	if not hold:
		_frozen = false
		if _busy == "attack":
			_busy = ""
		return
	if _busy != "attack":
		_freeze_attack()


func _freeze_attack() -> void:
	if _freeze_lock or _dead or player == null or not player.has_animation("attack"):
		return
	_freeze_lock = true
	var anim := player.get_animation("attack")
	if player.current_animation != "attack":
		player.play("attack", 0.0, 1.0)
	var end := anim.length
	if end > 0.001:
		end -= 0.001
	player.seek(end, true)
	player.pause()
	_frozen = true
	_busy = "attack"
	_freeze_lock = false


## Подъём из земли. Клипа нет — ничего не трогаем: простой уже играет, смерть остаётся обычной.
func play_rise() -> void:
	if _dead or player == null or not player.has_animation("rise"):
		return
	_frozen = false
	_pose = false
	_busy = "rise"
	player.stop()
	player.play("rise", 0.0, 1.0)


## Ускорение падения трупа, м/с². С 4 м (нетопырь) до земли ровно 0.5 с: sqrt(2h/g).
const _FALL_G := 32.0
## Ниже этого зазора тело уже на земле. Идущая фигура отстаёт от склона
## на десятки сантиметров — из‑за такого отставания падать она не должна.
const _FALL_GAP := 0.8


## bury — утопить фигуру и удалить. Трупу это не нужно: он лежит, пока жива запись.
## settled — фигуру увидели уже мёртвой: сразу последний кадр, без второго падения.
## ground_y — высота земли в точке фигуры. Выше неё тело падает сюда же, закапывание считается от земли.
func die(bury: bool = true, ground_y: float = NAN, settled: bool = false) -> void:
	if _dead:
		return
	_dead = true
	_frozen = false
	_pose = false
	_busy = ""
	_bar.visible = false
	_douse_fire()
	if _light != null:
		_light.shadow_enabled = false
		if settled:
			_light.light_energy = 0.0
		else:
			create_tween().tween_property(_light, "light_energy", 0.0, 0.5)
	for mi: MeshInstance3D in _meshes:
		mi.material_overlay = null
	if settled:
		_lie_still(ground_y)
		return
	if player != null and player.has_animation("death"):
		player.play("death", 0.08, 1.15)
	else:
		var lean := create_tween()
		lean.tween_property(_lean, "rotation:x", -PI / 2, 0.4)
	var falling := not is_nan(ground_y) and position.y > ground_y + _FALL_GAP
	if not bury and not falling:
		return
	var from_y := position.y
	var floor_y := from_y
	if falling:
		floor_y = ground_y
	var tw := create_tween()
	var wait := 2.6
	if falling:
		var dur := sqrt(2.0 * (from_y - ground_y) / _FALL_G)
		_fall = tw
		# Квадрат по времени — падение с нуля с постоянным ускорением, анимация гибели уже играет.
		tw.tween_method(_fall_y.bind(from_y, ground_y), 0.0, 1.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(_fallen.bind(ground_y))
		wait = maxf(2.6 - dur, 0.0)
	if not bury:
		return
	tw.tween_interval(wait)
	tw.tween_property(self, "position:y", floor_y - height * 0.5 - 0.6, 1.4)
	tw.tween_callback(queue_free)


func _lie_still(ground_y: float) -> void:
	if player != null and player.has_animation("death"):
		var anim := player.get_animation("death")
		player.play("death", 0.0, 1.0)
		var end := anim.length
		if end > 0.001:
			end -= 0.001
		player.seek(end, true)
		player.pause()
	else:
		_lean.rotation.x = -PI / 2.0
	if not is_nan(ground_y) and position.y > ground_y:
		position.y = ground_y


func _fall_y(k: float, from_y: float, ground_y: float) -> void:
	position.y = lerpf(from_y, ground_y, k)


func _fallen(ground_y: float) -> void:
	position.y = ground_y
	landed.emit(Vector3(position.x, ground_y, position.z))


func revive() -> void:
	if _fall != null and _fall.is_valid():
		_fall.kill()
	_fall = null
	_dead = false
	_busy = ""
	_frozen = false
	_pose = false
	_flash = 0.0
	_lean.rotation.x = 0.0
	_bind_shell()
	if player != null:
		player.play("idle")


func is_dead() -> bool:
	return _dead


func busy() -> bool:
	return _busy != ""


func hit_flash() -> void:
	if _dead or not _marks:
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


func _on_finished(name: StringName) -> void:
	if _dead or _freeze_lock:
		return
	if _pose and String(name) == "attack":
		_freeze_attack()
		return
	_busy = ""
