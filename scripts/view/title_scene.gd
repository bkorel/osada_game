class_name TitleScene
extends Node3D
## Живая заставка меню: защитники у стены и осаждающие через пустую полосу поля.
## Партию не ведёт — ни GameState, ни Sim. Фигуры и огонь те же, что в игре (UnitView, Models).

# Широкий кадр вдоль полосы. Вертикальный fov: на 16:10 горизонт уже, чем на 16:9,
# поэтому обе шеренги держатся ближе к середине, а не на самом краю.
const _CAM_AT := Vector3(0.0, 5.15, -21.5)
const _CAM_LOOK := Vector3(0.0, 2.15, 7.5)
const _CAM_FOV := 46.0
# Камера смотрит в +Z, поэтому левый край кадра — это +X.
# Модель смотрит в −Z: защитники (слева) глядят в −X, осаждающие (справа) — в +X.
const _FACE_DEF := PI * 0.5
const _FACE_FOE := -PI * 0.5
# Небо — ранний вечер (как _update_light при dusk 0.8 и ночи 0.18).
# Яркость факелов выше: иначе на заставке огонь не читается. Партия при старте
# перезаписывает UnitView.night своим значением.
const _DUSK := 0.8
const _NIGHT := 0.18
const _TORCH_NIGHT := 0.75
# Столько же точечных теней, сколько партия включает у врагов (Game.ENEMY_SHADOW_LIGHTS).
const _SHADOW_CAP := 4

var _rng := RandomNumberGenerator.new()
var _cam: Camera3D
var _time := 0.0
var _shadows := 0
var _figures: Array[UnitView] = []
var _acts: Array = []
var _air: Array = []
var _lamps: Array[OmniLight3D] = []
var _lamp_energy: Array[float] = []
var _lamp_phase: Array[float] = []
var _lamp_flick: Array[bool] = []
var _smoke_mesh: QuadMesh
var _smoke_mat: StandardMaterial3D
var _smoke_ramp: Gradient


func _ready() -> void:
	_rng.seed = 16016
	UnitView.night = _TORCH_NIGHT
	_build_atmosphere()
	_build_ground()
	_build_castle()
	_build_defenders()
	_build_horde()
	_build_besiegers()
	_build_dressing()
	_build_camera()
	_warm()


func _process(dt: float) -> void:
	_time += dt
	_drift_camera()
	_tick_acts(dt)
	for v in _figures:
		if bool(v.get_meta("air", false)):
			continue
		v.follow(v.position, v.rotation.y, false, dt)
	_tick_air(dt)
	_tick_lamps(dt)


func _exit_tree() -> void:
	if _cam != null:
		_cam.current = false


# ---------- мир ----------

func _build_atmosphere() -> void:
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.2
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.2
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.06
	var dusk := _DUSK
	var n := _NIGHT
	var day_col := Color(1.0, 0.96, 0.88).lerp(Color(1.0, 0.62, 0.36), dusk)
	env.ambient_light_energy = lerpf(0.48, 0.55, n)
	env.background_energy_multiplier = lerpf(1.0, 0.55, n)
	sky_mat.sky_top_color = Color(0.22, 0.42, 0.74).lerp(Color(0.1, 0.14, 0.3), n)
	sky_mat.sky_horizon_color = Color(0.66, 0.76, 0.84).lerp(Color(1.0, 0.66, 0.42), dusk).lerp(Color(0.12, 0.16, 0.3), n)
	sky_mat.ground_horizon_color = Color(0.5, 0.56, 0.5).lerp(Color(0.1, 0.13, 0.22), n)
	sky_mat.ground_bottom_color = Color(0.22, 0.27, 0.2).lerp(Color(0.08, 0.1, 0.18), n)
	# Низкий туман — дымка у травы, дальние фигуры не тонут.
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.78, 0.84).lerp(Color(0.95, 0.7, 0.5), dusk).lerp(Color(0.1, 0.14, 0.26), n)
	env.fog_light_energy = 0.85
	env.fog_density = 0.0024
	env.fog_sky_affect = 0.3
	env.fog_aerial_perspective = 0.35
	env.fog_height = 2.4
	env.fog_height_density = 0.42
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = day_col.lerp(Color(0.5, 0.63, 1.0), n)
	sun.light_energy = lerpf(lerpf(1.08, 0.82, dusk), 0.5, n)
	sun.rotation_degrees = Vector3(lerpf(lerpf(-54.0, -30.0, dusk), -58.0, n), lerpf(lerpf(-34.0, -62.0, dusk), 38.0, n), 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_split_1 = 0.12
	sun.directional_shadow_split_2 = 0.32
	sun.directional_shadow_split_3 = 0.6
	sun.shadow_blur = 1.4
	add_child(sun)
	# Холодный свет на защитниках — отдельно от факелов орды. Тени ему не нужны.
	_lamp(Vector3(6.4, 3.3, -1.2), Color(0.42, 0.58, 1.0), 1.7, 11.0, false)
	_lamp(Vector3(10.6, 6.2, 4.0), Color(0.32, 0.48, 0.95), 0.85, 16.0, false)


func _build_ground() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 0.02
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("noise_tex", tex)
	var x0 := -180.0
	var x1 := 180.0
	var z0 := -80.0
	var z1 := 220.0
	var nx := 19
	var nz := 17
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	for iz in nz:
		for ix in nx:
			var x := lerpf(x0, x1, float(ix) / float(nx - 1))
			var z := lerpf(z0, z1, float(iz) / float(nz - 1))
			var nx1 := noise.get_noise_2d(x + 3.0, z) - noise.get_noise_2d(x - 3.0, z)
			var nz1 := noise.get_noise_2d(x, z + 3.0) - noise.get_noise_2d(x, z - 3.0)
			verts.append(Vector3(x, 0.0, z))
			normals.append(Vector3(-nx1, 1.4, -nz1).normalized())
			var t := noise.get_noise_2d(x * 0.7, z * 0.7) * 0.5 + 0.5
			var c := Color("#587f36").lerp(Color("#7fa348"), t)
			c = c.lerp(Color("#a09858"), smoothstep(10.0, 0.0, absf(x)) * 0.55)
			c = c.lerp(Color("#6d634c"), smoothstep(14.0, 3.0, absf(x - 8.0)) * 0.35)
			var lin := c.srgb_to_linear()
			lin.a = 1.0
			colors.append(lin)
	for iz in nz - 1:
		for ix in nx - 1:
			var a := iz * nx + ix
			var b := a + 1
			var c := a + nx
			var e := c + 1
			idx.append_array([a, b, c, b, e, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_castle() -> void:
	# Сегмент стены — 4 м вдоль своей X, наружу смотрит −Z. После _FACE_DEF
	# наружная грань на x = 10, поле (и строй) — в сторону −X, к центру кадра.
	var face := 10.0
	var wall_x := face + 0.8
	var gate_x := face + 2.5
	var gate_z := 4.0
	_prop("gatehouse", Vector3(gate_x, 0.0, gate_z), _FACE_DEF)
	var wall_z: Array[float] = [-8.0, -4.0, 12.0]
	for z in wall_z:
		_prop("wall_t1", Vector3(wall_x, 0.0, z), _FACE_DEF)
	var tower_at := Vector3(face + 2.85, 0.0, 16.2)
	_prop("tower", tower_at, _FACE_DEF)
	# Камера почти на уровне хода: огонь за зубцами не виден, поэтому жаровни
	# стоят у внешней кромки и чуть выше хода — языки торчат над зубцами.
	var crest: Array[float] = [-2.6, 1.8, 6.2]
	for z in crest:
		_brazier(Vector3(10.65, Defs.WALL_TOP + 0.4, z))
	_brazier(Vector3(10.55, Defs.GATE_TOWER_TOP, gate_z - 4.0))


func _build_defenders() -> void:
	# 11 фигур: герой впереди, командир со знаменем, шеренга, лучники у стены.
	_ally("hero_blue", Vector3(5.85, 0.0, -1.45))
	_ally("commander", Vector3(7.05, 0.0, 1.15))
	_prop("banner_blue", Vector3(7.7, 0.0, 2.85), -0.45)
	var z0 := -3.5
	for i in 6:
		_ally("swordsman", Vector3(7.65, 0.0, z0 + float(i) * 1.58))
	var archer_z: Array[float] = [-1.15, 1.55, 4.15]
	for z in archer_z:
		_ally("archer", Vector3(8.95, 0.0, z))


func _build_horde() -> void:
	# 11 фигур: гоблины и орки впереди, за ними тролль, огр и шаман.
	var gz: Array[float] = [1.7, 3.15, 4.6, 6.05]
	for i in 4:
		_foe("goblin", Vector3(-6.55, 0.0, gz[i]), i < 2)
	var oz: Array[float] = [1.35, 3.15, 4.95, 6.75]
	for z in oz:
		_foe("orc", Vector3(-7.55, 0.0, z), false)
	_foe("troll", Vector3(-9.15, 0.0, 6.7), false)
	_foe("ogre", Vector3(-9.35, 0.0, 0.85), false)
	_foe("shaman", Vector3(-8.7, 0.0, 3.85), false)


func _build_besiegers() -> void:
	# Отдельная группа: рыцари, красное знамя, факелы. Башня — силуэт сзади.
	var z0 := -6.3
	for i in 4:
		_foe("knight", Vector3(-7.85, 0.0, z0 + float(i) * 1.58), false)
	_prop("banner_red", Vector3(-9.25, 0.0, -3.55), 0.5)
	_foe("torchbearer", Vector3(-6.45, 0.0, -5.45), true)
	_foe("torchbearer", Vector3(-6.55, 0.0, -0.95), true)
	var spec: Dictionary = Defs.ENEMIES["siege_tower"]
	var light: Dictionary = spec["light"]
	# У башни idle уже качает флаг. attack опускает мостик — на заставке это не нужно.
	_actor("siege_tower", Vector3(-13.4, 0.0, 11.5), _FACE_FOE, float(spec["h"]), "", light, false, false, false)
	_prop("tent", Vector3(-12.1, 0.0, -5.2), -0.7)
	_prop("tent", Vector3(-12.6, 0.0, -1.6), -1.5)
	_campfire(Vector3(-10.6, 0.0, -3.8))
	_smoke(Vector3(-13.2, 1.4, 10.6))
	_bat(Vector3(-10.5, 7.6, 2.5), 3.4, 0.42)
	_bat(Vector3(-12.2, 10.4, 8.0), 4.2, 0.28)


func _build_dressing() -> void:
	_prop("tree_pine_a", Vector3(16.8, 0.0, 1.5), 0.4)
	_prop("tree_pine_b", Vector3(15.4, 0.0, 20.0), 1.2)
	_prop("tree_oak_a", Vector3(-17.2, 0.0, -7.0), 0.5)
	_prop("tree_dead", Vector3(-16.4, 0.0, 8.5), 0.3)
	_prop("tree_birch", Vector3(15.5, 0.0, -8.0), 1.8)
	_prop("bush_a", Vector3(13.2, 0.0, -6.5), 0.6)
	_prop("bush_b", Vector3(-14.6, 0.0, 5.5), 2.1)
	_prop("rock_a", Vector3(13.8, 0.0, 8.5), 0.9)
	_prop("rock_b", Vector3(-15.0, 0.0, -0.4), 1.3)
	_prop("rock_a", Vector3(-11.2, 0.0, -8.2), 2.4)
	_scatter_grass()


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.fov = _CAM_FOV
	_cam.near = 0.35
	_cam.far = 420.0
	_cam.current = true
	add_child(_cam)
	_cam.position = _CAM_AT
	_cam.look_at(_CAM_LOOK, Vector3.UP)


func _warm() -> void:
	for v in _figures:
		if bool(v.get_meta("air", false)):
			continue
		v.follow(v.position, v.rotation.y, false, 0.016)
	_tick_air(0.016)


# ---------- фигуры и огонь ----------

func _ally(kind: String, at: Vector3) -> void:
	var h := 1.9
	if kind != "hero_blue":
		var spec: Dictionary = Defs.SOLDIERS[kind]
		h = float(spec["h"])
	_actor(kind, at, _FACE_DEF, h, "attack", {}, false, false)


func _foe(kind: String, at: Vector3, shadow: bool) -> void:
	var spec: Dictionary = Defs.ENEMIES[kind]
	var light: Dictionary = {}
	if spec.has("light"):
		light = spec["light"]
	var attack := "attack"
	if spec.has("anim_attack"):
		attack = String(spec["anim_attack"])
	_actor(kind, at, _FACE_FOE, float(spec["h"]), attack, light, shadow, false)


func _bat(center: Vector3, radius: float, speed: float) -> void:
	var spec: Dictionary = Defs.ENEMIES["bat"]
	var ph := _rng.randf() * TAU
	var pos := Vector3(center.x + cos(ph) * radius, center.y, center.z + sin(ph) * radius * 0.55)
	var view := _actor("bat", pos, _air_yaw(ph), float(spec["h"]), "attack", {}, false, true, false)
	_air.append({
		"view": view,
		"c": center,
		"r": radius,
		"w": speed,
		"ph": ph,
		"bob": _rng.randf_range(0.35, 0.75),
	})


## Силуэт сквозь стену на заставке выключен: здесь нет тумана войны, цветной призрак читался бы как ошибка.
func _actor(model_name: String, at: Vector3, yaw: float, height: float, attack: String, light: Dictionary, shadow: bool, air: bool, jitter: bool = true) -> UnitView:
	var view := UnitView.new()
	view.name = model_name
	add_child(view)
	view.setup(model_name, Color(0.65, 0.65, 0.65), Color(0.8, 0.2, 0.15), height, Color(0, 0, 0, 0), true)
	if not light.is_empty():
		view.add_light(light)
	if shadow and view.can_shadow() and _shadows < _SHADOW_CAP:
		view.set_light_shadow(true)
		_shadows += 1
	var spin := yaw
	if jitter:
		spin += _rng.randf_range(-0.07, 0.07)
	view.place(at, spin)
	if view.player != null and view.player.has_animation("idle"):
		var clip := view.player.get_animation("idle")
		view.player.seek(_rng.randf() * clip.length, true)
	if attack != "" and view.player != null and view.player.has_animation(attack):
		_acts.append({"view": view, "anim": attack, "t": _rng.randf_range(2.4, 8.0)})
	if air:
		view.set_meta("air", true)
	_figures.append(view)
	return view


func _prop(model: String, at: Vector3, yaw: float) -> Node3D:
	var node := Models.make(model)
	node.position = at
	node.rotation.y = yaw
	add_child(node)
	return node


func _brazier(at: Vector3) -> void:
	_prop("brazier", at, _rng.randf_range(-0.4, 0.4))
	_flames(at + Vector3(0, 1.18, 0), 0.85)
	_lamp(at + Vector3(0, 1.55, 0), Defs.TORCH_COLOR, 1.9, 9.0, true)


func _campfire(at: Vector3) -> void:
	_prop("campfire", at, _rng.randf() * TAU)
	_flames(at + Vector3(0, 0.42, 0), 1.15)
	_lamp(at + Vector3(0, 0.9, 0), Defs.TORCH_COLOR, 2.1, 11.0, true)
	_smoke(at + Vector3(0, 0.5, 0))


func _flames(at: Vector3, scale: float) -> void:
	for item in UnitView.make_flames():
		var flame: CPUParticles3D = item
		flame.position = at
		flame.scale = Vector3.ONE * scale
		add_child(flame)
		flame.emitting = true
		flame.restart()


func _lamp(at: Vector3, color: Color, energy: float, reach: float, flick: bool) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	light.omni_attenuation = 1.35
	light.shadow_enabled = false
	add_child(light)
	_lamps.append(light)
	_lamp_energy.append(energy)
	_lamp_phase.append(_rng.randf() * TAU)
	_lamp_flick.append(flick)


func _smoke(at: Vector3) -> void:
	_ensure_smoke()
	var p := CPUParticles3D.new()
	p.mesh = _smoke_mesh
	p.material_override = _smoke_mat
	p.color_ramp = _smoke_ramp
	p.amount = 18
	p.lifetime = 4.8
	p.preprocess = 4.8
	p.explosiveness = 0.0
	p.local_coords = true
	p.direction = Vector3.UP
	p.spread = 18.0
	p.initial_velocity_min = 0.25
	p.initial_velocity_max = 0.7
	p.gravity = Vector3(0.35, 0.15, 0.05)
	p.damping_min = 0.15
	p.damping_max = 0.4
	p.scale_amount_min = 1.3
	p.scale_amount_max = 2.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.35
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	p.position = at
	add_child(p)
	p.emitting = true
	p.restart()


func _ensure_smoke() -> void:
	if _smoke_mat != null:
		return
	_smoke_mesh = QuadMesh.new()
	_smoke_mesh.size = Vector2(1.15, 1.15)
	_smoke_mat = StandardMaterial3D.new()
	_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_smoke_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_smoke_mat.albedo_color = Color(0.55, 0.48, 0.42)
	_smoke_mat.albedo_texture = _soft_disc()
	_smoke_mat.vertex_color_use_as_albedo = true
	_smoke_mat.disable_receive_shadows = true
	_smoke_ramp = Gradient.new()
	_smoke_ramp.set_color(0, Color(0.45, 0.34, 0.26, 0.0))
	_smoke_ramp.set_color(1, Color(0.22, 0.2, 0.18, 0.0))
	_smoke_ramp.add_point(0.14, Color(0.5, 0.4, 0.32, 0.2))
	_smoke_ramp.add_point(0.5, Color(0.32, 0.28, 0.26, 0.1))


func _soft_disc() -> Texture2D:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (float(x) + 0.5) / float(n) * 2.0 - 1.0
			var v := (float(y) + 0.5) / float(n) * 2.0 - 1.0
			var a := clampf(1.0 - sqrt(u * u + v * v), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)


func _scatter_grass() -> void:
	var got: Array = Models.mesh_of("grass_tuft")
	if got.is_empty():
		return
	var mesh: Mesh = got[0]
	var base: Transform3D = got[1]
	var points: Array[Transform3D] = []
	var guard := 0
	while points.size() < 34 and guard < 220:
		guard += 1
		var x := _rng.randf_range(-22.0, 24.0)
		var z := _rng.randf_range(-12.0, 22.0)
		if absf(x) < 4.4:
			continue
		if x > 6.0 and x < 11.5 and z > -8.0 and z < 12.0:
			continue
		if x < -5.2 and x > -11.5 and z > -8.0 and z < 10.0:
			continue
		var yaw := _rng.randf() * TAU
		var s := _rng.randf_range(0.75, 1.3)
		points.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), Vector3(x, 0.0, z)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = points.size()
	for i in points.size():
		var xf: Transform3D = points[i]
		mm.set_instance_transform(i, xf * base)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# ---------- кадр ----------

func _drift_camera() -> void:
	var sway := Vector3(sin(_time * 0.11) * 0.85, sin(_time * 0.07) * 0.16, cos(_time * 0.09) * 0.6)
	var look := _CAM_LOOK + Vector3(sin(_time * 0.06) * 0.4, sin(_time * 0.05) * 0.1, cos(_time * 0.05) * 0.3)
	_cam.position = _CAM_AT + sway
	_cam.look_at(look, Vector3.UP)


func _tick_acts(dt: float) -> void:
	for item in _acts:
		var rec: Dictionary = item
		rec["t"] = float(rec["t"]) - dt
		if float(rec["t"]) > 0.0:
			continue
		var view: UnitView = rec["view"]
		if not view.busy():
			view.act(String(rec["anim"]))
		rec["t"] = _rng.randf_range(7.5, 15.0)


func _tick_air(dt: float) -> void:
	for item in _air:
		var rec: Dictionary = item
		var ph: float = float(rec["ph"]) + _time * float(rec["w"])
		var center: Vector3 = rec["c"]
		var radius: float = float(rec["r"])
		var bob: float = float(rec["bob"])
		var pos := Vector3(
			center.x + cos(ph) * radius,
			center.y + sin(_time * 0.85 + ph) * bob,
			center.z + sin(ph) * radius * 0.55
		)
		var view: UnitView = rec["view"]
		view.follow(pos, _air_yaw(ph), false, dt)


func _air_yaw(ph: float) -> float:
	var vx := -sin(ph)
	var vz := cos(ph) * 0.55
	return atan2(-vx, -vz)


func _tick_lamps(dt: float) -> void:
	var flick: Dictionary = Defs.TORCH_FLICK
	var hz := float(flick["hz"])
	var base := float(flick["base"])
	var amp := float(flick["a"])
	var amp2 := float(flick["b"])
	var k := float(flick["k"])
	for i in _lamps.size():
		if _lamp_flick[i]:
			_lamp_phase[i] += dt * hz
			var ph: float = _lamp_phase[i]
			var wave := base + amp * sin(ph) + amp2 * sin(ph * k)
			_lamps[i].light_energy = _lamp_energy[i] * maxf(wave, 0.0)
		else:
			_lamps[i].light_energy = _lamp_energy[i] * (1.0 + 0.05 * sin(_time * 0.6 + _lamp_phase[i]))
