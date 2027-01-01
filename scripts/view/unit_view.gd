class_name UnitView
extends Node3D
## Фигура героя или врага: модель, анимации, полоска здоровья, вспышка при ударе.

## Тело, падавшее выше земли, коснулось её в своей точке. Игра вешает пыль.
signal landed(at: Vector3)

static var _looped := {}
static var _bar_mesh: QuadMesh
static var _crest_mesh: QuadMesh
static var _bar_mat: ShaderMaterial
# Доля ночи общая для огней и накладки. На закате обновляем один материал на всю стаю.
static var night := 0.0:
	set(value):
		if night == value:
			return
		night = value
		if _overlay != null:
			_overlay.set_shader_parameter("night", night)
		if _metal != null:
			_shade_metal()
# Все фигуры пишут в трафарет один номер. Накладка одна на всех.
static var _writers := {}
static var _metal: StandardMaterial3D
static var _overlay: ShaderMaterial
const _ShooterTrim := preload("res://scripts/view/shooter_trim.gd")
var _shooter: _ShooterTrim

var model: Node3D
var player: AnimationPlayer
var hero_tools: HeroTools
var height := 2.0
var walk_speed := 1.0
var run_on_move := false
var shield_down := false
var moon_rim := 0.0

var _busy := ""
var _swing := "attack"
var _pose := false
var _frozen := false
var _freeze_lock := false
var _dead := false
var _fall: Tween
var _fall_hold := false
## За кадром скелет и частицы стоят. Желание света помним отдельно: его включают после синхрона.
var _offscreen := false
var _shadow_want := false
var _bar: MeshInstance3D
var _ranked := false
var _meshes: Array = []
var _flash := 0.0
var _flash_peak := 0.0
var _in_reach := false
const FLASH_TIME := 0.14
var _reaction: HitReaction
var _howdah: HowdahRecoil
var _ladder: LadderPose
var _marks := true             # полоска, силуэт и вспышка; в серой зоне у врага выключены
var _goal := Vector3.ZERO
var _goal_yaw := 0.0
var _placed := false
var _stride_time := -1.0
var _stride_age := 0.0
var _stride_ratio := 1.0
var _lean: Node3D
var _light: OmniLight3D
var _light_hold: Node3D
var _light_phase := 0.0
var _light_off := Vector3.ZERO
var _light_local := false
var _light_shadow := true
var _light_active := true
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
var _breath_live := false
var _breath_on := false
var _breath_kind := ""
var _breath_light: OmniLight3D
var _breath_parts: Array[CPUParticles3D] = []
var _breath_phase := 0.0
var _breath_hz := 0.0
var _breath_day := 0.0
var _breath_night := 0.0
var _xray := Color(1.0, 0.25, 0.2, 0.26)
var _bow_tint := Color.TRANSPARENT
var _is_hero := false
var _infantry_side := 0.0
var _charge: Node3D                 # сгусток заклинания у кистей на замахе
var _charge_kind := ""
var _charge_grow := 0.0
var _charge_hold: BoneAttachment3D
var _reel := -1                 # id фигуры: один и тот же набор клипов у обоих игроков
var _gait := ""                 # походка выбирается один раз и не меняется на каждом шаге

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
static var _breath_flame_mat: StandardMaterial3D
static var _breath_flame_ramp: Gradient
static var _breath_flame_mesh: QuadMesh
static var _snow_mesh: QuadMesh
static var _mist_mesh: QuadMesh
static var _snow_mat: StandardMaterial3D
static var _mist_mat: StandardMaterial3D
static var _snow_ramp: Gradient
static var _mist_ramp: Gradient
static var _snow_curve: Curve


func setup(model_name: String, _tint: Color, bar_color: Color, fallback_height: float = 1.8, xray: Color = Color(1.0, 0.25, 0.2, 0.26), forced_height: bool = false) -> void:
	_lean = Node3D.new()
	_xray = xray
	# У следопытки красный силуэт, но на броне тот же тёплый свет, что у рыцаря.
	_is_hero = model_name.begins_with("hero_")
	if moon_rim > 0.0 and xray.a > 0.0 and not _is_hero \
			and model_name not in ["wolf", "bat", "vurdalak_wolf", "restyle_necro/vampire_bat_meshy", "restyle_necro/griffin_meshy"]:
		_infantry_side = signf(xray.b - xray.r)
	add_child(_lean)
	# Процедурная фигура может принести готовые меши. Трафарет, полоса
	# здоровья и свет у неё такие же, как у загруженной модели.
	var known := model != null or Models.has(model_name)
	if model == null:
		model = Models.make(model_name)
	_lean.add_child(model)
	player = Models.animation_player(model)
	for item in model.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(item)
	if known and not _meshes.is_empty():
		if _ShooterTrim.KINDS.has(model_name):
			_shooter = _ShooterTrim.new(_meshes[0], _ShooterTrim.KINDS[model_name])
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
			for name in player.get_animation_list():
				var clip := String(name).get_file()
				if clip in ["idle", "idle_open"] or clip.begins_with("walk") or (model_name == "hero_knight" and clip in ["run", "guard"]):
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
	if src is ShaderMaterial and src.shader == _ShooterTrim.SHADER:
		return src
	var key := src.get_instance_id()
	if _writers.has(key):
		var cached: Material = _writers[key]
		return cached
	var mat: StandardMaterial3D = src.duplicate() as StandardMaterial3D
	mat.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
	mat.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
	mat.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_ALWAYS
	mat.stencil_reference = 1
	if src.resource_name == "metal":
		_metal = mat
		_shade_metal()
	_writers[key] = mat
	return mat


## На маленьком шлеме узкое отражение факела теряется между пикселями.
## Меняем только копию материала фигур, у построек и реквизита свой металл.
static func _shade_metal() -> void:
	_metal.roughness = lerpf(0.36, 0.45, night)
	_metal.metallic = lerpf(0.62, 0.54, night)


static func _ensure_overlay() -> void:
	if _overlay != null:
		return
	var xray := ShaderMaterial.new()
	xray.shader = load("res://shaders/unit_overlay.gdshader")
	_overlay = ShaderMaterial.new()
	_overlay.shader = load("res://shaders/unit_flash.gdshader")
	_overlay.set_shader_parameter("night", night)
	_overlay.next_pass = xray


## Общий материал живёт и между партиями. Заставке маска ушедшей карты не нужна.
static func bind_fog(fog: FogView) -> void:
	_ensure_overlay()
	for mat: ShaderMaterial in [_overlay, _overlay.next_pass]:
		mat.set_shader_parameter("half_size", Defs.HALF)
		mat.set_shader_parameter("fog_tex", fog.tex)
	fog.tree_exiting.connect(_unbind_fog.bind(fog.tex), CONNECT_ONE_SHOT)


static func _unbind_fog(texture: Texture2D) -> void:
	if _overlay.get_shader_parameter("fog_tex") == texture:
		for mat: ShaderMaterial in [_overlay, _overlay.next_pass]:
			mat.set_shader_parameter("fog_tex", null)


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
		mi.material_overlay = _overlay if _marks else null
		mi.set_instance_shader_parameter("xray", _silhouette())
		mi.set_instance_shader_parameter("infantry_side", _infantry_side)
		mi.set_instance_shader_parameter("flash", _flash_peak * smoothstep(0.0, FLASH_TIME, _flash))
		if moon_rim > 0.0:
			mi.set_instance_shader_parameter("moon_rim", moon_rim)
			if _is_hero:
				mi.set_instance_shader_parameter("is_hero", true)


func _silhouette() -> Color:
	return _bow_tint if _bow_tint.a > 0.0 else _xray


## Трафарет пропускает цвет чар только за преградой. На виду остаются доспех и вспышка удара.
func set_bow_tint(tint: Color) -> void:
	if _bow_tint == tint:
		return
	_bow_tint = tint
	for mi: MeshInstance3D in _meshes:
		mi.set_instance_shader_parameter("xray", _silhouette())


## Киянка на правой кисти идёт вместе с обычным замахом скелета.
func add_mallet() -> void:
	for rig: Skeleton3D in model.find_children("*", "Skeleton3D", true, false):
		if rig.find_bone("hand_r") < 0:
			continue
		var hold := BoneAttachment3D.new()
		hold.bone_name = "hand_r"
		rig.add_child(hold)
		var parts := MultiMesh.new()
		parts.transform_format = MultiMesh.TRANSFORM_3D
		parts.use_colors = true
		parts.mesh = BoxMesh.new()
		parts.instance_count = 4
		parts.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3(0.08, 0.63, 0.08)), Vector3(0, 0.11, 0)))
		parts.set_instance_color(0, Color("b47b47").srgb_to_linear())
		parts.set_instance_transform(1, Transform3D(Basis.from_scale(Vector3(0.21, 0.22, 0.45)), Vector3(0, 0.4, 0)))
		parts.set_instance_color(1, Color("de9f59").srgb_to_linear())
		for i in 2:
			parts.set_instance_transform(i + 2, Transform3D(Basis.from_scale(Vector3(0.23, 0.24, 0.05)), Vector3(0, 0.4, i * 0.3 - 0.15)))
			parts.set_instance_color(i + 2, Color("513c37").srgb_to_linear())
		var mallet := MultiMeshInstance3D.new()
		mallet.multimesh = parts
		mallet.material_override = Models.material_for(null)
		mallet.position.y = 0.09
		mallet.rotation = Vector3(-0.22, 0, -0.53)
		hold.add_child(mallet)
		return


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
	_light_local = spec.get("local", false)
	var bone: String = spec["bone"]
	if _light_shadow:
		# Вплотную к древку и объёмному пламени их грани заслоняют целые
		# секторы земли. Выносим только свет, искры остаются на наконечнике.
		if bone == "hand_l":
			_light_off += Vector3(-0.22, 0.18, 0.10)
		elif bone == "hand_r":
			_light_off += Vector3(0.0, 0.16, -0.15)
		# У пламени есть ширина: рядом с ногами тень плотнее, вдали расплывается.
		_light.light_size = 0.16
		_light.shadow_blur = 1.2
		_light.shadow_opacity = 0.58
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
	# На низком меньше языков сразу: множитель из настроек графики.
	p.amount = maxi(2, int(round(14.0 * GfxSettings.fire_mul())))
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
	var fire_mul := GfxSettings.fire_mul()
	if fuse:
		# Фитиль: мельче и чаще, красно-оранжевые, взлетают на треть метра, не на полтора.
		p.amount = maxi(2, int(round(10.0 * fire_mul)))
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
		p.amount = maxi(1, int(round(6.0 * fire_mul)))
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
	# На низком дальние огни гасятся вместе со светом: искры тоже не считаем.
	var on := not _offscreen and is_visible_in_tree() and _light_active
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


## Кадры attack, где пасть открыта. У красного и ледяного клип один и тот же: 16..34 из 42.
const _BREATH_FROM := 16.0 / 42.0
const _BREATH_TO := 34.0 / 42.0


## Удар дыханием. Укус сюда не приходит: его отсекает высота в Game.
func breathe(kind: String) -> void:
	if _dead or _offscreen:
		return
	_ensure_breath(kind)
	_breath_live = true


func _tick_breath(dt: float) -> void:
	if not _breath_live:
		return
	if player == null or player.current_animation != "attack" or not player.is_playing():
		_breath_stop()
		return
	var k := _breath_mouth()
	var seen := not _offscreen and is_visible_in_tree()
	_breath_set_emit(seen and k > 0.04)
	_breath_set_glow(k if seen else 0.0, dt)


## 0 — пасть закрыта, 1 — середина выдоха. Доля клипа, не секунды: скорость удара её не сдвигает.
func _breath_mouth() -> float:
	var length := player.current_animation_length
	if length <= 0.001:
		return 0.0
	var frac := player.current_animation_position / length
	if frac <= _BREATH_FROM or frac >= _BREATH_TO:
		return 0.0
	var u := (frac - _BREATH_FROM) / (_BREATH_TO - _BREATH_FROM)
	return sin(u * PI)


func _breath_set_emit(on: bool) -> void:
	if on == _breath_on:
		return
	_breath_on = on
	for p: CPUParticles3D in _breath_parts:
		p.emitting = on
		if on:
			p.restart()


func _breath_set_glow(k: float, dt: float) -> void:
	if _breath_light == null:
		return
	if k <= 0.0:
		_breath_light.light_energy = 0.0
		return
	_breath_phase += dt * _breath_hz
	var flick := 0.94 + 0.06 * sin(_breath_phase)
	if _breath_kind == "fire":
		flick = 0.86 + 0.1 * sin(_breath_phase) + 0.06 * sin(_breath_phase * 2.7)
	_breath_light.light_energy = lerpf(_breath_day, _breath_night, night) * k * maxf(flick, 0.0)


func _breath_stop() -> void:
	_breath_live = false
	_breath_set_emit(false)
	if _breath_light != null:
		_breath_light.light_energy = 0.0


func _ensure_breath(kind: String) -> void:
	if not _breath_parts.is_empty():
		return
	_breath_kind = "frost" if kind == "frost" else "fire"
	# Смещение в осях кости головы: +Y вдоль морды, −Z вниз, в щель пасти.
	var at_lips := Vector3(0, 0.82, -0.16) if _breath_kind == "fire" else Vector3(0, 0.70, -0.10)
	var muzzle := _breath_muzzle(at_lips)
	if _breath_kind == "fire":
		_build_fire_breath(muzzle)
		_breath_lamp(muzzle, Defs.TORCH_COLOR, 32.0, 0.9, 2.2, 14.0, 13.0)
	else:
		_build_frost_breath(muzzle)
		_breath_lamp(muzzle, Color(0.64, 0.88, 1.0), 30.0, 0.95, 1.6, 11.0, 2.4)


## Дуло на кости головы, чтобы струя ехала за мордой. Без кости — вперёд модели.
func _breath_muzzle(at_lips: Vector3) -> Node3D:
	var muzzle := Node3D.new()
	muzzle.position = at_lips
	var skel: Skeleton3D = null
	if model != null:
		skel = model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel != null and skel.find_bone("head") >= 0:
		var hold := BoneAttachment3D.new()
		skel.add_child(hold)
		hold.bone_name = "head"
		hold.add_child(muzzle)
		return muzzle
	muzzle.position = Vector3(0, 1.55, -3.0)
	muzzle.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	add_child(muzzle)
	return muzzle


## Свет в струе, не в глотке: изнутри туши пятно на земле почти не видно.
## Тени нет — выдох короткий, а тень от своей туши съела бы середину пятна.
func _breath_lamp(muzzle: Node3D, color: Color, reach: float, atten: float, day: float, night_e: float, hz: float) -> void:
	var light := OmniLight3D.new()
	light.position = Vector3(0, 3.4, 0)
	light.light_color = color
	light.omni_range = reach
	light.omni_attenuation = atten
	light.shadow_enabled = false
	light.light_energy = 0.0
	muzzle.add_child(light)
	_breath_light = light
	_breath_day = day
	_breath_night = night_e
	_breath_hz = hz


## Языки факела, но летят из пасти, а не вверх. Узкий слой — сердцевина, широкий — объём конуса.
func _build_fire_breath(muzzle: Node3D) -> void:
	_fire_assets()
	if _breath_flame_mat == null:
		# Свой материал, не копия факела: у того карточка вертикальная, сверху от неё остаётся торец.
		_breath_flame_mat = _fire_mat(_flame_mat.albedo_texture, BaseMaterial3D.BILLBOARD_ENABLED, Color(1.05, 0.96, 0.62))
		# Сложение на уже оранжевой земле не даёт языка, только ещё света. Форму рисуем плотно, лампа отдельно.
		_breath_flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		# Долго жёлтые: оранжевый хвост факела сливается и с землёй, и с огнями ворот.
		_breath_flame_ramp = _ramp(0.42, Color(1.0, 0.98, 0.78, 1.0), Color(1.0, 0.94, 0.4, 1.0), 0.8, Color(1.0, 0.62, 0.1, 0.75), Color(0.95, 0.28, 0.02, 0.0))
		# Факельный квад 16 см даже с большим множителем остаётся искрой. Здесь язык соразмерен туше.
		_breath_flame_mesh = QuadMesh.new()
		_breath_flame_mesh.size = Vector2(1.35, 2.5)
	_add_fire_jet(muzzle, true)
	_add_fire_jet(muzzle, false)


func _add_fire_jet(muzzle: Node3D, fast: bool) -> void:
	# Сзади струя смотрит в камеру и схлопывается в точку у ворот. Широкий конус занимает воздух перед пастью.
	var tongue := _emitter(_breath_flame_mesh, _breath_flame_mat, _breath_flame_ramp, _flame_curve)
	tongue.local_coords = false
	tongue.visibility_aabb = AABB(Vector3(-8, -6, -8), Vector3(16, 20, 16))
	tongue.damping_min = 0.35
	tongue.damping_max = 1.2
	tongue.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	if fast:
		tongue.amount = 12
		tongue.lifetime = 0.62
		tongue.spread = 16.0
		tongue.initial_velocity_min = 5.0
		tongue.initial_velocity_max = 7.5
		tongue.gravity = Vector3(0, -0.8, 0)
		tongue.scale_amount_min = 0.95
		tongue.scale_amount_max = 1.35
		tongue.angle_min = -20.0
		tongue.angle_max = 20.0
		tongue.emission_sphere_radius = 0.16
	else:
		tongue.amount = 16
		tongue.lifetime = 0.84
		tongue.spread = 42.0
		tongue.initial_velocity_min = 2.8
		tongue.initial_velocity_max = 4.8
		tongue.gravity = Vector3(0, -0.45, 0)
		tongue.scale_amount_min = 1.15
		tongue.scale_amount_max = 1.6
		tongue.angle_min = -34.0
		tongue.angle_max = 34.0
		tongue.emission_sphere_radius = 0.24
	tongue.preprocess = 0.2
	muzzle.add_child(tongue)
	_breath_parts.append(tongue)
	var spark := _emitter_sparks(false)
	spark.local_coords = false
	spark.visibility_aabb = AABB(Vector3(-8, -6, -8), Vector3(16, 20, 16))
	spark.amount = 18 if fast else 12
	spark.lifetime = 0.7
	spark.spread = 36.0 if fast else 58.0
	spark.initial_velocity_min = 4.0 if fast else 2.4
	spark.initial_velocity_max = 7.0 if fast else 4.5
	spark.gravity = Vector3(0, -1.2, 0)
	spark.scale_amount_min = 2.4
	spark.scale_amount_max = 4.2
	spark.preprocess = 0.16
	muzzle.add_child(spark)
	_breath_parts.append(spark)


## Снег и муть. Огня нет: языки факела сюда не подмешиваются.
func _build_frost_breath(muzzle: Node3D) -> void:
	_snow_assets()
	_add_snow(muzzle, true)
	_add_snow(muzzle, false)
	var mist := _emitter(_mist_mesh, _mist_mat, _mist_ramp, _snow_curve)
	mist.local_coords = false
	mist.amount = 28
	mist.lifetime = 0.8
	mist.lifetime_randomness = 0.2
	mist.spread = 26.0
	mist.initial_velocity_min = 4.0
	mist.initial_velocity_max = 7.5
	mist.gravity = Vector3(0, -1.0, 0)
	mist.damping_min = 0.4
	mist.damping_max = 1.2
	mist.scale_amount_min = 3.2
	mist.scale_amount_max = 5.6
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	mist.emission_sphere_radius = 0.18
	mist.preprocess = 0.16
	mist.visibility_aabb = AABB(Vector3(-5, -4, -5), Vector3(10, 18, 10))
	muzzle.add_child(mist)
	_breath_parts.append(mist)


func _add_snow(muzzle: Node3D, fast: bool) -> void:
	var p := _emitter(_snow_mesh, _snow_mat, _snow_ramp, _snow_curve)
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-5, -4, -5), Vector3(10, 18, 10))
	p.angular_velocity_min = -220.0
	p.angular_velocity_max = 220.0
	p.damping_min = 0.5
	p.damping_max = 1.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	if fast:
		p.amount = 84
		p.lifetime = 0.9
		p.lifetime_randomness = 0.22
		p.spread = 22.0
		p.initial_velocity_min = 7.0
		p.initial_velocity_max = 12.0
		p.gravity = Vector3(0, -3.5, 0)
		p.scale_amount_min = 0.9
		p.scale_amount_max = 2.0
		p.emission_sphere_radius = 0.16
		p.preprocess = 0.2
	else:
		p.amount = 46
		p.lifetime = 1.1
		p.lifetime_randomness = 0.25
		p.spread = 38.0
		p.initial_velocity_min = 3.2
		p.initial_velocity_max = 6.2
		p.gravity = Vector3(0, -1.8, 0)
		p.scale_amount_min = 1.4
		p.scale_amount_max = 2.8
		p.emission_sphere_radius = 0.22
		p.preprocess = 0.22
	muzzle.add_child(p)
	_breath_parts.append(p)


static func _snow_assets() -> void:
	if _snow_mat != null:
		return
	_snow_mesh = QuadMesh.new()
	_snow_mesh.size = Vector2(0.42, 0.42)
	_mist_mesh = QuadMesh.new()
	_mist_mesh.size = Vector2(0.9, 0.9)
	_snow_mat = _fire_mat(_soft_tex(32, 32, true), BaseMaterial3D.BILLBOARD_ENABLED, Color(0.95, 0.98, 1.05))
	_snow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_mist_mat = _fire_mat(_soft_tex(40, 40, true), BaseMaterial3D.BILLBOARD_ENABLED, Color(0.55, 0.78, 1.05))
	_snow_ramp = _ramp(0.18, Color(1.0, 1.0, 1.0, 0.95), Color(0.86, 0.94, 1.0, 0.9), 0.62, Color(0.7, 0.84, 1.0, 0.4), Color(0.62, 0.78, 1.0, 0.0))
	_mist_ramp = _ramp(0.2, Color(0.8, 0.92, 1.0, 0.28), Color(0.7, 0.86, 1.0, 0.22), 0.6, Color(0.6, 0.78, 1.0, 0.1), Color(0.55, 0.72, 1.0, 0.0))
	_snow_curve = _life_curve(0.45, 1.0, 0.0)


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


func has_light() -> bool:
	return _light != null


func light_active() -> bool:
	return _light_active


func light_shadow_active() -> bool:
	return _shadow_want


func set_light_shadow(on: bool) -> void:
	_shadow_want = on
	# За кадром только запоминаем: иначе тик теней снова зажёг бы факел за экраном.
	if _offscreen or _light == null:
		return
	if _light.shadow_enabled != on:
		_light.shadow_enabled = on


## Потолок ночных огней: дальние гаснут, искры с ними.
func set_light_active(on: bool) -> void:
	if _offscreen:
		_light_active = on
		_quench_light()
		return
	if _light_active == on:
		return
	_light_active = on
	if _light != null and not on:
		_light.light_energy = 0.0
		_light.shadow_enabled = false
	# Сразу выключить/включить частицы, не ждать следующего follow.
	if not _fires.is_empty():
		_fire_lit = not on
		_place_fires()


## Пока фигуры нет в кадре, плеер и падение стоят. Вернулась — желание света применяется.
func set_offscreen(off: bool) -> void:
	if _offscreen == off:
		return
	_offscreen = off
	if player != null:
		player.active = not off
	if _fall != null and _fall.is_valid():
		if off:
			if not _fall_hold:
				_fall.pause()
				_fall_hold = true
		elif _fall_hold:
			_fall.play()
			_fall_hold = false
	if off:
		_clear_impact()
		_quench_light()
		_breath_set_emit(false)
		if _breath_light != null:
			_breath_light.light_energy = 0.0
		if _charge != null and is_instance_valid(_charge):
			_charge.visible = false
	elif not _dead:
		_relight()


func _quench_light() -> void:
	if _light != null:
		_light.light_energy = 0.0
		_light.shadow_enabled = false
	if not _fires.is_empty():
		_fire_lit = false
		for p: CPUParticles3D in _fires:
			p.emitting = false


func _relight() -> void:
	if _charge != null and is_instance_valid(_charge):
		_charge.visible = true
	if _light != null:
		if _light_active:
			_light.shadow_enabled = _shadow_want
		else:
			_light.light_energy = 0.0
			_light.shadow_enabled = false
	if not _fires.is_empty():
		_fire_lit = not _light_active
		_place_fires()


func place(pos: Vector3, yaw: float) -> void:
	if hero_tools != null:
		hero_tools.reset_actions()
	_stride_time = -1.0
	_goal = pos
	_goal_yaw = yaw
	position = pos
	rotation.y = yaw
	_placed = true


func follow_hero(pos: Vector3, yaw: float, walking: bool, remote: bool, dt: float) -> void:
	if hero_tools != null:
		# Берём две позиции из состояния. Сглаженный хвост у стены не добавит шага.
		walk_speed = hero_tools.pace(pos - _goal, walking and _placed, remote, dt)
		walking = walk_speed > 0.0
	follow(pos, yaw, walking, dt)


## Время состояния меняется раз за тик или снимок. Между ними держим темп,
## при упоре не считаем дотягивание модели к цели ещё одним шагом.
func follow_ground(pos: Vector3, yaw: float, moving: bool, dt: float, now: float, spec: Dictionary) -> void:
	var elapsed := now - _stride_time
	_stride_age += dt
	if not moving or _stride_time < 0.0 or elapsed < 0.0 or elapsed > 0.25:
		_stride_ratio = 0.0
	elif elapsed > 0.0:
		var step := pos - _goal
		if spec["move"] != "climb":
			step.y = 0.0
		var ratio := step.length() / (float(spec["speed"]) * elapsed)
		# Паук карабкается быстрее, чем ходит. Переброс через стену шагом не считаем.
		_stride_ratio = ratio if ratio <= 2.5 else 0.0
	elif _stride_age > 2.5 * NetSession.SNAP_EVERY:
		_stride_ratio = 0.0
	if elapsed != 0.0:
		_stride_age = 0.0
	_stride_time = now
	follow(pos, yaw, _stride_ratio > 0.0, dt)


## Каждый кадр: подтянуть фигуру к положению из состояния и выбрать анимацию.
func follow(pos: Vector3, yaw: float, moving: bool, dt: float) -> void:
	if _offscreen:
		if not _dead:
			place(pos, yaw)
		return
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
		if moving:
			if _gait == "":
				_gait = "run" if run_on_move and player != null and player.has_animation("run") else _variant("walk")
			_play("walk_open" if shield_down else _gait, walk_speed * _stride_ratio)
		else:
			_play("idle_open" if shield_down else "idle", 1.0)
	if _light != null:
		if _light_hold != null:
			# Смещение едет вместе с фигурой: у машины факелы на носу, и при развороте свет должен идти за ними.
			if _light_local:
				_light.global_position = _light_hold.to_global(_light_off)
			else:
				_light.global_position = _light_hold.global_position + Basis(Vector3.UP, rotation.y) * _light_off
		if _light_active:
			_light_phase += dt * _flick_hz
			var flicker := _flick_base + _flick_a * sin(_light_phase) + _flick_b * sin(_light_phase * _flick_k)
			_light.light_energy = lerpf(_light_day, _light_night, night) * maxf(flicker, 0.0)
		else:
			_light.light_energy = 0.0
	_place_fires()
	_tick_breath(dt)
	if _shooter != null and _marks:
		_shooter.aim(player, _busy)
	if _charge != null and is_instance_valid(_charge):
		_charge_grow = minf(_charge_grow + dt * 2.2, 1.0)
		var s := lerpf(0.15, 1.0, _charge_grow)
		_charge.scale = Vector3(s, s, s)
		if not _is_swing(_busy):
			_charge_clear()
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - dt)
		_show_flash()
	if _reaction != null and _reaction.active:
		_reaction.advance(dt, busy())


## Лестница нужна только тем, кто сейчас на ней виден. Шаг привязан к высоте
## фигуры после сглаживания, поэтому при спуске движение идёт точно в обратную сторону.
func ladder_pose(active: bool, rise: float) -> void:
	if not active or _dead or _offscreen:
		if _ladder != null:
			_ladder.active = false
		return
	if _ladder == null:
		var rig := model.find_child("Skeleton3D", true, false) as Skeleton3D
		if rig == null:
			return
		_ladder = LadderPose.new()
		if not _ladder.bind_rig(rig, model.name == "longbow"):
			_ladder.free()
			_ladder = null
			return
		rig.add_child(_ladder)
	# На крайних перекладинах постепенно передаём руки и оружие между
	# походкой и хватом. Высота даёт ту же позу при смене направления.
	var edge := minf(rise, Defs.WALL2_TOP - rise)
	_ladder.grip_weight = smoothstep(0.06, LadderPose.STEP * 3.0, edge)
	_ladder.rise = rise
	_ladder.active = true


class LadderPose extends SkeletonModifier3D:
	const STEP := Defs.WALL2_TOP / Defs.LADDER_RUNGS
	const SLOPE := (Defs.LADDER_BASE - Defs.LADDER_LIP) / Defs.WALL2_TOP
	var rise: float
	var grip_weight := 1.0
	var walk_pos := PackedVector3Array()
	var walk_scale := PackedVector3Array()
	var walk_rot: Array[Quaternion] = []
	var hips: int
	var spine: int
	var head: int
	var bow: int
	var arrow: int
	var mage: bool
	var sling: Transform3D
	var legs: Array[int]
	var arms: Array[int]

	func bind_rig(rig: Skeleton3D, longbow: bool) -> bool:
		walk_pos.resize(rig.get_bone_count())
		walk_scale.resize(rig.get_bone_count())
		walk_rot.resize(rig.get_bone_count())
		hips = rig.find_bone("Hips")
		head = rig.find_bone("head")
		bow = rig.find_bone("Bow")
		arrow = rig.find_bone("Arrow_2")
		# У длинного лука плечо выше головы, отводим его вбок от капюшона.
		sling.basis = Basis(Vector3.BACK, -0.28 if longbow else 0.0) * Basis(Vector3.UP, PI * 0.5)
		sling.basis = Basis(Vector3.RIGHT, -0.11) * sling.basis
		sling.origin = Vector3(-0.23, 0.80, 0.57 if longbow else 0.425)
		mage = rig.find_bone("Spine02") >= 0
		spine = rig.find_bone("Spine02" if mage else "Spine")
		for foot: String in (["LeftFoot", "RightFoot"] if mage else ["Foot.L", "Foot.R"]):
			legs.append(rig.find_bone(foot))
		arms = [rig.find_bone("hand_l"), rig.find_bone("hand_r")]
		# При смене модели с другой арматурой сохраняем обычную походку.
		for tip: int in arms + legs:
			if tip < 0 or rig.get_bone_parent(tip) < 0 or rig.get_bone_parent(rig.get_bone_parent(tip)) < 0:
				return false
		return hips >= 0 and spine >= 0 and head >= 0

	func _process_modification_with_delta(_delta: float) -> void:
		var rig := get_skeleton()
		# В походке невидимая стрела сжата в ноль. Из такой матрицы Godot
		# не может получить поворот, поэтому смешиваем каналы по отдельности.
		if grip_weight <= 0.0:
			return
		if grip_weight < 1.0:
			for i in walk_pos.size():
				walk_pos[i] = rig.get_bone_pose_position(i)
				walk_scale[i] = rig.get_bone_pose_scale(i)
				walk_rot[i] = rig.get_bone_pose_rotation(i)
		var step := rise / STEP
		# До полного хвата работают также повороты костей походки.
		# Подводим ладони и подошвы к дереву только по мере переноса веса.
		var pressure := smoothstep(0.20, 1.0, grip_weight)
		var reach := smoothstep(2.5 * STEP, 3.5 * STEP, rise) * pressure
		var ankle := 0.12 + (0.0 if mage else 0.033 * pressure)
		var toe := (0.09 if mage else 0.135) + 0.075 * pressure
		var wrist := (0.085 + 0.12 * reach) if mage else 0.045
		# У мага скелет развёрнут вокруг вертикали, руки в исходной Т-позе.
		var back := -0.28 if mage else 0.33
		rig.reset_bone_poses()
		rig.set_bone_pose_position(hips, rig.get_bone_rest(hips).origin + Vector3(0, -0.055, back))
		_turn(rig, spine, -0.23 if mage else -0.25, 0.0)
		_turn(rig, head, 0.13, 0.0)
		for side in 2:
			var foot := fposmod(step + side - 0.12, 2.0)
			var hand := fposmod(step + side + (1.0 if mage else 1.26), 2.0)
			var y := (0.88 - foot + 2.0 * smoothstep(1.0, 2.0, foot)) * STEP
			var z := toe - y * SLOPE + _swing(foot)
			_bend(rig, legs[side], y + ankle, z, false, side)
			y = ((4.0 if mage else 3.74) - hand + 2.0 * smoothstep(1.0, 2.0, hand)) * STEP
			# При выходе на настил отпускаем верхнюю перекладину.
			var top := Defs.WALL2_TOP - rise
			y = minf(y, top + 0.48 * (1.0 - reach))
			z = wrist - y * SLOPE + _swing(hand)
			var grip := y - 0.055 + 0.05 * reach
			_bend(rig, arms[side], grip, z, true, side)
		# Тетива и древко едут вместе с луком, пока обе руки заняты.
		if bow >= 0:
			if arrow >= 0:
				rig.set_bone_pose_scale(arrow, Vector3.ONE * 0.001)
			rig.set_bone_global_pose(bow, sling)
		if grip_weight < 1.0:
			for i in walk_pos.size():
				rig.set_bone_pose_position(i, walk_pos[i].lerp(rig.get_bone_pose_position(i), grip_weight))
				rig.set_bone_pose_scale(i, walk_scale[i].lerp(rig.get_bone_pose_scale(i), grip_weight))
				rig.set_bone_pose_rotation(i, walk_rot[i].slerp(rig.get_bone_pose_rotation(i), grip_weight))
			# Между спиной и ладонью плечо лука обходит капюшон сбоку.
			if bow >= 0:
				var carried := rig.get_bone_global_pose(bow)
				carried.origin.x -= 0.38 * sin(PI * grip_weight)
				rig.set_bone_global_pose(bow, carried)

	# Первую половину цикла держимся за перекладину, вторую проносим руку
	# или ногу мимо соседней, чтобы не задевать её при перехвате.
	func _swing(t: float) -> float:
		return 0.12 * sin(PI * maxf(0.0, t - 1.0))

	func _bend(rig: Skeleton3D, tip: int, y: float, z: float, arm: bool, side: int) -> void:
		var joint := rig.get_bone_parent(tip)
		var base := rig.get_bone_parent(joint)
		var start := rig.get_bone_global_pose(base).origin
		var dy := start.y - y
		var dz := (-start.z if mage else start.z) - z
		var a := rig.get_bone_rest(joint).origin.length()
		var b := rig.get_bone_rest(tip).origin.length()
		# Решаем треугольник в плоскости шага. За пределом досягаемости
		# локоть или колено распрямляется, длина костей остаётся исходной.
		var d := clampf(Vector2(dy, dz).length(), absf(a - b) + 0.01, a + b - 0.003)
		var angle := atan2(dz, dy)
		var bend := -1.0 if arm else 1.0
		var first := angle + bend * acos(clampf((d * d + a * a - b * b) / (2.0 * d * a), -1.0, 1.0))
		var last := angle - bend * acos(clampf((d * d + b * b - a * a) / (2.0 * d * b), -1.0, 1.0))
		if arm:
			var s := 1.0 if side == 0 else -1.0
			_turn(rig, base, first, s * (1.14 if mage else 0.10))
			_turn(rig, joint, last, s * (1.57 if mage else 0.11))
			_turn(rig, tip, 2.05, s * (1.58 if mage else 0.0))
		else:
			_turn(rig, base, first - (0.15 if mage else 0.0), 0.0)
			_turn(rig, joint, last + (0.16 if mage else 0.0), 0.0)
			_turn(rig, tip, -0.10, 0.0)

	func _turn(rig: Skeleton3D, bone: int, pitch: float, roll: float) -> void:
		var pose := rig.get_bone_global_pose(bone)
		var axis := -1.0 if mage else 1.0
		var turn := Basis(Vector3.RIGHT, pitch * axis) * Basis(Vector3.BACK, roll * axis)
		pose.basis = turn * rig.get_bone_global_rest(bone).basis
		rig.set_bone_global_pose(bone, pose)


## Знак и полоска делят один прямоугольник. Не добавляем узлов над каждым бойцом.
func mark_rank(rank: int, color: Color) -> void:
	_ranked = true
	if _crest_mesh == null:
		_crest_mesh = QuadMesh.new()
		_crest_mesh.size = Vector2(1.5, 0.52)
	_bar.mesh = _crest_mesh
	_bar.position.y = height + 0.625
	_bar.set_instance_shader_parameter("crest", Vector4(color.r, color.g, color.b, rank))


## В bar.gdshader базис фигуры заменён осями камеры, размер задаёт сама сетка.
func health_rect(cam: Camera3D) -> Rect2:
	if _bar == null or not _bar.is_visible_in_tree():
		return Rect2()
	var center := _bar.global_position
	if cam.is_position_behind(center):
		return Rect2()
	var basis_cam := cam.get_camera_transform().basis
	var span := (_bar.mesh as QuadMesh).size
	var half := (basis_cam.x * span.x - basis_cam.y * span.y) * 0.5
	var start := cam.unproject_position(center - half)
	return Rect2(start, cam.unproject_position(center + half) - start).abs()


func set_hp(frac: float, show_full: bool = false) -> void:
	var show_bar := frac < 0.999 or show_full
	_bar.visible = _marks and not _dead and (show_bar or _ranked)
	_bar.set_instance_shader_parameter("frac", clampf(frac, 0.0, 1.0) if show_bar else -1.0)


## Полоска, силуэт, лунный свет и вспышка. В серой зоне их нет: они рисуются поверх тумана.
func sword_light(on: bool) -> void:
	if _in_reach == on:
		return
	_in_reach = on
	for mi: MeshInstance3D in _meshes:
		mi.set_instance_shader_parameter("in_reach", on)


func set_marks(on: bool) -> void:
	if _marks != on:
		_marks = on
		if _shooter != null:
			_shooter.set_glint(0.0 if on else -1.0)
		if on:
			_bind_shell()
		else:
			_clear_impact()
			for mi: MeshInstance3D in _meshes:
				mi.material_overlay = null
	if not _marks and _bar != null:
		_bar.visible = false


## Сгусток у рук на замахе: fire / frost / blob. Пустая строка — погасить.
func charge_spell(kind: String) -> void:
	if kind == "":
		_charge_clear()
		return
	if _offscreen:
		return
	if kind == _charge_kind and _charge != null:
		return
	_charge_clear()
	_charge_kind = kind
	_charge_grow = 0.0
	var col := Color(1.0, 0.45, 0.12)
	var emit := Color(1.0, 0.35, 0.05)
	match kind:
		"frost":
			col = Color(0.55, 0.85, 1.0)
			emit = Color(0.35, 0.75, 1.0)
		"blob":
			col = Color(0.62, 0.22, 1.0)
			emit = Color(0.55, 0.15, 1.0)
	_charge = Node3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.18
	ball.height = 0.36
	var mi := MeshInstance3D.new()
	mi.mesh = ball
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = emit
	mat.emission_energy_multiplier = 3.8
	mi.material_override = mat
	_charge.add_child(mi)
	var light := OmniLight3D.new()
	light.light_color = col
	light.omni_range = 3.2
	light.omni_attenuation = 1.4
	light.light_energy = 1.1
	light.shadow_enabled = false
	_charge.add_child(light)
	_charge.scale = Vector3(0.15, 0.15, 0.15)
	# На правой кисти; если кости нет — грудь.
	var parent: Node3D = self
	if model != null:
		for item in model.find_children("*", "Skeleton3D", true, false):
			var skeleton: Skeleton3D = item
			if skeleton.find_bone("hand_r") >= 0:
				var hold := BoneAttachment3D.new()
				skeleton.add_child(hold)
				hold.bone_name = "hand_r"
				_charge_hold = hold
				parent = hold
				break
	parent.add_child(_charge)
	if parent == self:
		_charge.position = Vector3(0.25, height * 0.72, -0.35)


func _charge_clear() -> void:
	_charge_kind = ""
	_charge_grow = 0.0
	if _charge != null and is_instance_valid(_charge):
		_charge.queue_free()
	_charge = null
	if _charge_hold != null and is_instance_valid(_charge_hold):
		_charge_hold.queue_free()
	_charge_hold = null


## Какой клип из набора показывать. Без reel каждый раз наугад (герой, заставка).
## С reel выбор считается из id, поэтому у обоих игроков один и тот же замах.
func reel(n: int) -> void:
	_reel = n
	_gait = ""


## walk2, attack2, death2, если они есть у модели. Иначе одно имя.
func _variant(base: String) -> String:
	if player == null:
		return base
	var names: Array[String] = []
	var candidate := base
	var i := 1
	while player.has_animation(candidate):
		names.append(candidate)
		i += 1
		candidate = "%s%d" % [base, i]
	if names.is_empty():
		return base
	if names.size() == 1 or _reel < 0:
		return names[randi() % names.size()] if names.size() > 1 else names[0]
	var salt := _reel
	if base == "attack" or base == "work":
		salt = _reel + int(get_meta("seq", 0))
	elif base == "death":
		salt = _reel * 5 + 2
	elif base == "walk":
		salt = _reel * 3 + 1
	return names[posmod(salt, names.size())]


func _is_swing(name: String) -> bool:
	return name == "attack" or name.begins_with("attack")


## Разовая анимация. seconds > 0 растягивает её на заданное время.
## Пока фигура держит позу, повторный attack не сбрасывает уже опущенный кадр.
func act(name: String, seconds: float = -1.0, exact: bool = false) -> void:
	if _dead or player == null:
		return
	if not exact and (name == "attack" or name == "work"):
		name = _variant(name)
	if not player.has_animation(name):
		return
	if _pose and _is_swing(name) and (_frozen or _is_swing(_busy)):
		return
	var speed := 1.0
	if seconds > 0.0:
		speed = player.get_animation(name).length / seconds
	if _is_swing(name):
		_swing = name
	_busy = name
	_frozen = false
	# Между взмахами сохраняем последнюю позу для смешивания с новой.
	if not exact or player.current_animation == name:
		player.stop()
	if hero_tools != null and name.begins_with("shoot"):
		# Снаряд уже в этом кадре. Смешивание с предыдущей позой снова опустило бы руки.
		player.play(name, 0.0, speed)
		player.advance(0.0)
	else:
		player.play(name, 0.06, speed)


## Сразу простой. Экран выбора сбрасывает удар, когда курсор ушёл; бой сюда не зовёт.
func show_idle(stance: String = "idle") -> void:
	if _dead or player == null:
		return
	_busy = ""
	_frozen = false
	_pose = false
	_play(stance, 1.0)


## Держать позу удара: attack доигрывается и замирает на последнем кадре, пока признак стоит.
func set_pose(hold: bool) -> void:
	if hold == _pose:
		if hold and not _frozen and not _is_swing(_busy):
			_freeze_attack()
		return
	_pose = hold
	if not hold:
		_frozen = false
		if _is_swing(_busy):
			_busy = ""
		return
	if not _is_swing(_busy):
		_freeze_attack()


func _freeze_attack() -> void:
	if _freeze_lock or _dead or player == null or not player.has_animation(_swing):
		return
	_freeze_lock = true
	var anim := player.get_animation(_swing)
	if player.current_animation != _swing:
		player.play(_swing, 0.0, 1.0)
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
	sword_light(false)
	if _dead:
		return
	if hero_tools != null:
		hero_tools.reset_actions()
	_dead = true
	if _ranked:
		for mi: MeshInstance3D in _meshes:
			mi.set_instance_shader_parameter("rank_light", Vector4.ZERO)
	if _ladder != null:
		_ladder.active = false
	_clear_impact()
	if _shooter != null:
		_shooter.set_glint(-1.0)
	_frozen = false
	_pose = false
	_busy = ""
	_bar.visible = false
	_douse_fire()
	_breath_stop()
	_charge_clear()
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
		player.play(_variant("death"), 0.08, 1.15)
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
		_fall_hold = false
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
	var clip := _variant("death")
	# Кадр трупа нужен сразу, даже если плеер уже стоял: камера приедет к лежащему телу.
	if player != null:
		player.active = true
	if player != null and player.has_animation(clip):
		var anim := player.get_animation(clip)
		player.play(clip, 0.0, 1.0)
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
	_fall_hold = false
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


func hit_flash(strength: float = 0.7, push: Vector3 = Vector3.ZERO) -> void:
	if _dead or not _marks or _offscreen:
		return
	_flash_peak = maxf(strength, _flash_peak * smoothstep(0.0, FLASH_TIME, _flash))
	_flash = FLASH_TIME
	_show_flash()
	if _reaction == null:
		_enable_infantry_reaction()
	if _reaction != null:
		push.y = 0.0
		# В событии удара по врагу нет направления. Отшатываемся назад
		# относительно стойки в момент контакта, в том числе при развороте.
		_reaction.kick(global_basis.z if push.is_zero_approx() else push, busy())


func _show_flash() -> void:
	var amount := _flash_peak * smoothstep(0.0, FLASH_TIME, _flash)
	for mi: MeshInstance3D in _meshes:
		mi.set_instance_shader_parameter("flash", amount)


func _clear_impact() -> void:
	if _flash > 0.0:
		_flash = 0.0
		_show_flash()
	if _reaction != null:
		_reaction.active = false


## Ствол выдвинут вдоль +Y кости barrel. Модификатор накладывает откат
## на свежую позу будки, не вмешиваясь в клипы ног, бивней и падения.
class HowdahRecoil extends SkeletonModifier3D:
	var barrel := -1
	var age := 0.0

	func _process_modification_with_delta(delta: float) -> void:
		var rig := get_skeleton()
		age += delta
		if age >= 0.46:
			active = false
			return
		var kick := smoothstep(0.0, 0.075, age) * (1.0 - smoothstep(0.09, 0.46, age))
		var back := rig.get_bone_pose_rotation(barrel) * Vector3.DOWN
		rig.set_bone_pose_position(barrel, rig.get_bone_pose_position(barrel) + back * (0.58 * kick))


func howdah_recoil() -> void:
	if _howdah == null:
		var rig := model.find_child("Skeleton3D", true, false) as Skeleton3D
		if rig == null:
			return
		var bone := rig.find_bone("barrel")
		if bone < 0:
			return
		_howdah = HowdahRecoil.new()
		_howdah.barrel = bone
		rig.add_child(_howdah)
	_howdah.age = 0.0
	_howdah.active = true


func enable_reaction(rig: Skeleton3D, knight: bool) -> void:
	_reaction = HitReaction.new()
	_reaction.active = false
	_reaction.waist = rig.find_bone("spine_01" if knight else "Spine02")
	_reaction.chest = rig.find_bone("spine_03" if knight else "Spine")
	if knight:
		_reaction.shield = model.find_child("shield_hand", true, false) as MeshInstance3D
		_reaction.arm = rig.find_bone("upperarm_l")
		_reaction.hand = rig.find_bone("hand_l")
	rig.add_child(_reaction)


## Создаём модификатор только при первом видимом попадании в бою.
## Модель в метаданных задаёт Game. На заставке есть своя вспышка без урона.
func _enable_infantry_reaction() -> void:
	var weight: float
	match String(get_meta("model", "")):
		"goblin", "torchbearer", "crossbowman", "fire_archer", "restyle_necro/skeleton_meshy", "restyle_necro/skel_archer_meshy":
			weight = 0.0
		"orc", "banner_orc", "sapper", "vurdalak":
			weight = 0.5
		"knight", "shieldbearer", "zombie_meshy":
			weight = 1.0
		_:
			return
	# Обе цепочки начинаются выше таза. Шаг и опора остаются у клипа.
	for rig: Skeleton3D in model.find_children("*", "Skeleton3D", true, false):
		var waist := rig.find_bone("spine")
		var chest := rig.find_bone("chest")
		if waist < 0:
			waist = rig.find_bone("Spine02")
			chest = rig.find_bone("Spine")
		if waist < 0 or chest < 0:
			continue
		_reaction = HitReaction.new()
		_reaction.active = false
		_reaction.waist = waist
		_reaction.chest = chest
		_reaction.amplitude = lerpf(1.45, 0.85, weight)
		_reaction.peak = lerpf(0.05, 0.08, weight)
		_reaction.settle = lerpf(0.26, 0.38, weight)
		_reaction.lead = 0.02
		rig.add_child(_reaction)
		return


## Скелет даёт модификатору уже смешанный кадр и сам снимает поправки после отрисовки.
## Направление толчка остаётся в мире, даже если фигура во время удара развернулась.
class HitReaction extends SkeletonModifier3D:
	var waist: int
	var chest: int
	var shield: MeshInstance3D
	var arm: int
	var hand: int
	var amplitude := 1.0
	var peak := 0.055
	var settle := 0.25
	var lead := 0.0
	var _age := 0.0
	var _scale := 1.0
	var _axis := Vector3.ZERO
	var _start := Vector3.ZERO
	var _bend := Vector3.ZERO
	var _chest_start := Vector3.ZERO
	var _chest_bend := Vector3.ZERO

	func kick(push: Vector3, attacking: bool) -> void:
		# Несколько стрел одного залпа не должны каждый кадр сбрасывать разгон.
		if lead > 0.0 and active and _age < peak:
			return
		_start = _bend if active else Vector3.ZERO
		_chest_start = _chest_bend if active else Vector3.ZERO
		_axis = Vector3.UP.cross(push).normalized() * amplitude
		_age = 0.0
		_scale = 0.58 if attacking else 1.0
		active = true

	func advance(dt: float, attacking: bool) -> void:
		_age += dt
		if _age >= maxf(0.28, settle):
			active = false
			return
		_scale = move_toward(_scale, 0.58 if attacking else 1.0, dt * 8.0)
		# Грудь принимает удар первой, поясница догоняет и дольше держит вес.
		_bend = _deflection(_start, peak, settle)
		_chest_bend = _deflection(_chest_start, peak - lead, settle - lead)

	func _deflection(start: Vector3, rise: float, end: float) -> Vector3:
		var bend := start.lerp(_axis * _scale, smoothstep(0.0, rise, _age))
		return bend * (1.0 - smoothstep(rise + lead, end, _age))

	func _process_modification_with_delta(_delta: float) -> void:
		var rig := get_skeleton()
		var local := rig.global_basis.orthonormalized().inverse()
		_turn(rig, waist, local * _bend, 12.0)
		_turn(rig, chest, local * _chest_bend, 7.0)
		# За спиной щит уже едет с позвоночником. В руке он подаётся
		# с локтем чуть позже корпуса. Обе руки на арбалете остаются в хвате.
		if shield != null and shield.visible:
			var lag := smoothstep(0.015, 0.075, _age) * (1.0 - smoothstep(0.075, 0.28, _age))
			var recoil := local * _axis * lag * _scale
			_turn(rig, arm, recoil, -13.0)
			_turn(rig, hand, recoil, 18.0)

	func _turn(rig: Skeleton3D, bone: int, bend: Vector3, degrees: float) -> void:
		if bone < 0 or bend.is_zero_approx():
			return
		var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone))
		var axis := parent.basis.orthonormalized().inverse() * bend
		var delta := Quaternion(axis.normalized(), deg_to_rad(degrees) * axis.length())
		rig.set_bone_pose_rotation(bone, delta * rig.get_bone_pose_rotation(bone))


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
	if _pose and _is_swing(String(name)):
		_freeze_attack()
		return
	_busy = ""
