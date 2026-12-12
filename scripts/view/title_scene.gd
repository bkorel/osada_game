class_name TitleScene
extends Node3D
## Главное меню. Четыре армии стоят у своих крепостей вокруг одного замка.
## У победы своя композиция, камера и свет. Земля, модели и огонь общие.
const _PortraitPose := preload("res://scripts/view/hero_portrait_pose.gd")
const _TitleSky := preload("res://scripts/view/title_sky.gd")
const _TitleFlight := preload("res://scripts/view/title_flight.gd")

var _CAM_AT := Vector3(0.0, 3.2, -13.2)
var _CAM_LOOK := Vector3(0.0, 2.45, 7.0)
var _CAM_FOV := 46.0
const _FACE_DEF := PI * 0.5
const _FACE_FOE := -PI * 0.5
const _CASTLE_AT := Vector3(14.5, 0.0, 19.5)
const _FRONT_COUNT := 4
const _QUARTER := -TAU / _FRONT_COUNT
const _FOE_PERIOD := 9.0
const _TURN_SEC := 7.0
const _SHADOW_CAP := 4

var _DUSK := 0.22
var _NIGHT := 0.0
var _SUN_ROT := Vector3(-48.0, -155.0, 0.0)
var _SUN_MUL := 1.55
var _AMBIENT := 0.72
var _FOG_DENSITY := 0.0007
var _FOG_AERIAL := 0.18
var _FOG_SKY := 0.06
var _FOG_HEIGHT := 0.0
var _FOG_HEIGHT_DENSITY := 0.0

var _rng := RandomNumberGenerator.new()
var _cam: Camera3D
var _env: Environment
var _sun: DirectionalLight3D
var _sky: _TitleSky
var _braziers: Array[CastleBrazier] = []
var _time := 0.0
var _shadows := 0
var _figures: Array[UnitView] = []
var _ours: Node3D
var _escort_air: Node3D
var _stage: Node3D
var _foe_home: Node3D
var _front := 0
var _progress := 0.0
var _changing_front := false
var _knight: UnitView
var _ranger: UnitView
var _runners: Array[UnitView] = []
var _cull_in := 0.0

var _acts: Array = []
var _bolts: Array = []
var _bolt_wait: Array = []
var _air: Array[_TitleFlight] = []
var _lamps: Array[OmniLight3D] = []
var _lamp_energy: Array[float] = []
var _lamp_phase: Array[float] = []
var _lamp_flick: Array[bool] = []
var _smoke_mesh: QuadMesh
var _smoke_mat: StandardMaterial3D
var _smoke_ramp: Gradient
var _tone := FastNoiseLite.new()
var _noise_tex: NoiseTexture2D
var _road := PackedVector2Array()
var _clear: Array[Vector2] = []


func _ready() -> void:
	_prepare()
	_compose()
	_build_camera()
	_warm()


func _prepare() -> void:
	_rng.seed = _scene_seed()
	_tone.seed = 11
	_tone.frequency = 0.02


func _scene_seed() -> int:
	return 16016


func _torch_night() -> float:
	return _NIGHT


## Положения в постановке заданы для первого фронта. Каждая следующая
## площадка занимает свою четверть вокруг общего донжона.
func _orbit(angle: float) -> Transform3D:
	var basis := Basis(Vector3.UP, angle)
	return Transform3D(basis, _CASTLE_AT - basis * _CASTLE_AT)


func _compose() -> void:
	_build_atmosphere()
	_env.adjustment_saturation = 1.04
	_env.adjustment_contrast = 1.02
	_build_ground()
	_sky = _TitleSky.new(_env, _sun, _noise_tex, _FOE_PERIOD + _TURN_SEC, _QUARTER)
	_NIGHT = _sky.update(_time)
	_build_castle()
	_ours = Node3D.new()
	_ours.name = "Defenders"
	add_child(_ours)
	_escort_air = Node3D.new()
	_ours.add_child(_escort_air)
	_stage = _ours
	_build_defenders()
	_stage = null
	for i in _FRONT_COUNT:
		_foe_home = Node3D.new()
		_foe_home.name = "Front%d" % (i + 1)
		_foe_home.transform = _orbit(i * _QUARTER)
		add_child(_foe_home)
		_lamp(Vector3(4.0, 3.5, -8.0), Color("#ffdfbb"), 0.8, 8.0, false)
		_build_fort(i)
		var army := Node3D.new()
		army.name = "Army"
		_foe_home.add_child(army)
		army.position = Vector3(-17.5, 0.0, 34.0)
		army.scale = Vector3.ONE * 1.55
		_foe_home = army
		match i:
			0: _build_horde()
			1: _build_beasts()
			2: _build_besiegers()
			3: _build_necropolis()
	_foe_home = null
	_build_horizon()
	_build_lawn()


func _process(dt: float) -> void:
	_time += dt
	if _sky != null:
		_NIGHT = _sky.update(_time)
		for brazier in _braziers:
			brazier.update(_time, _NIGHT)
	# UnitView читает общую долю ночи в follow. Меню уходит через queue_free,
	# и до его удаления в дереве уже может жить другая сцена.
	var previous_night := UnitView.night
	UnitView.night = _torch_night()
	if _ours != null:
		var period := _FOE_PERIOD + _TURN_SEC
		var clock := fposmod(_time, period * _FRONT_COUNT)
		_front = int(clock / period)
		var phase := fposmod(clock, period)
		# Шар должен долететь до начала перебежки, иначе маг стреляет в спины своим.
		_changing_front = phase >= _FOE_PERIOD - 1.8
		_progress = clampf((phase - _FOE_PERIOD) / _TURN_SEC, 0.0, 1.0)
		_escort_air.transform = _orbit((_front + smoothstep(0.0, 1.0, _progress)) * _QUARTER)
		_tick_runners(dt)
	_drift_camera()
	if _ours != null:
		_cull_in -= dt
		if _cull_in <= 0.0:
			_cull_in = 0.18
			_cull_foes()
	_tick_acts(dt)
	_tick_bolt_wait(dt)
	_tick_bolts(dt)
	for v in _figures:
		if bool(v.get_meta("air", false)) or bool(v.get_meta("march", false)) or bool(v.get_meta("distant", false)):
			continue
		v.follow(v.position, v.rotation.y, false, dt)
	_tick_air(dt)
	_tick_lamps(dt)
	_tick_extra(dt)
	UnitView.night = previous_night


## Даже в середине облёта видимость определяется настоящим положением фигур.
## Запас в несколько метров учитывает крылья, оружие и время до следующей проверки.
func _cull_foes() -> void:
	var planes := _cam.get_frustum()
	for v in _figures:
		if _ours.is_ancestor_of(v):
			continue
		var center := v.global_position + Vector3.UP * v.height * 0.5
		var outside := false
		for plane: Plane in planes:
			if plane.distance_to(center) > maxf(4.0, v.height):
				outside = true
				break
		v.set_offscreen(outside)
		v.set_meta("distant", outside)


func _tick_runners(dt: float) -> void:
	for v in _runners:
		var home: Vector3 = v.get_meta("post")
		var delay := float(v.get_meta("delay"))
		var t := clampf((_progress - delay) / 0.88, 0.0, 1.0)
		var moving := t > 0.0 and t < 1.0
		# Короткий разгон и торможение оставляют большую часть пути ровному бегу.
		var ramp := 0.18
		var distance := t - ramp * 0.5
		if t < ramp:
			distance = t * t / (2.0 * ramp)
		elif t > 1.0 - ramp:
			distance = 1.0 - ramp - (1.0 - t) * (1.0 - t) / (2.0 * ramp)
		var u := distance / (1.0 - ramp)
		var angle := (_front + u) * _QUARTER
		var radial := (home - _CASTLE_AT).rotated(Vector3.UP, angle)
		var facing := float(v.get_meta("face")) + angle
		if moving:
			var tangent := radial.cross(Vector3.UP)
			var into_run := smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.86, 1.0, t))
			facing = lerp_angle(facing, atan2(-tangent.x, -tangent.z), into_run)
		if v == _knight:
			v.place(_CASTLE_AT + radial, facing)
			_tick_knight(moving, radial.length() * absf(_QUARTER) * u)
			continue
		if v == _ranger:
			# В walk подошвы выше, чем в idle. Сводим высоту за время смешивания клипов.
			var lift := -0.052 if moving else 0.035
			v.model.position.y = move_toward(v.model.position.y, lift, dt * 0.62)
		if moving != bool(v.get_meta("running", false)):
			v.show_idle()
		v.set_meta("running", moving)
		if moving and bool(v.get_meta("has_run")) and not v.busy():
			v.act("run")
		v.follow(_CASTLE_AT + radial, facing, moving, dt)


## follow на стоянке включает idle и сбивает портретную стойку.
func _tick_knight(moving: bool, distance: float) -> void:
	var v := _knight
	if moving != bool(v.get_meta("running", false)):
		v.set_meta("running", moving)
		if moving:
			_PortraitPose.equip(v, false)
			v.player.play("run", 0.0)
			v.player.pause()
		else:
			_PortraitPose.stand(v)
	if moving:
		# За цикл бега рыцарь проходит 3,28 м. Привязываем шаг к дуге даже на разгоне.
		var phase := fposmod(distance / 3.28, 1.0)
		v.player.seek(phase * v.player.get_animation("run").length, true)


func _tick_extra(_dt: float) -> void:
	pass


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
	env.glow_intensity = 0.45
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.2
	GfxSettings.apply_environment(env)
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.2
	env.adjustment_contrast = 1.08
	var dusk := _DUSK
	var n := _NIGHT
	var day_col := Color(1.0, 0.96, 0.88).lerp(Color(1.0, 0.62, 0.36), dusk)
	var amb := lerpf(0.48, 0.55, n)
	if _AMBIENT >= 0.0:
		amb = _AMBIENT
	env.ambient_light_energy = amb
	env.background_energy_multiplier = lerpf(1.0, 0.55, n)
	sky_mat.sky_top_color = Color(0.22, 0.42, 0.74).lerp(Color(0.1, 0.14, 0.3), n)
	sky_mat.sky_horizon_color = Color(0.66, 0.76, 0.84).lerp(Color(1.0, 0.66, 0.42), dusk).lerp(Color(0.12, 0.16, 0.3), n)
	sky_mat.ground_horizon_color = Color(0.5, 0.56, 0.5).lerp(Color(0.1, 0.13, 0.22), n)
	sky_mat.ground_bottom_color = Color(0.22, 0.27, 0.2).lerp(Color(0.08, 0.1, 0.18), n)
	# Дымка только у травы и на горизонте. Прежняя плотность гасила цвет уже в 20 м.
	env.fog_enabled = true
	env.fog_light_color = Color(0.5, 0.48, 0.55).lerp(Color(0.78, 0.52, 0.36), dusk * 0.55)
	env.fog_light_energy = 0.38
	env.fog_density = _FOG_DENSITY
	env.fog_sky_affect = _FOG_SKY
	env.fog_aerial_perspective = _FOG_AERIAL
	env.fog_height = _FOG_HEIGHT
	env.fog_height_density = _FOG_HEIGHT_DENSITY
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	_env = env
	var sun := DirectionalLight3D.new()
	sun.light_color = day_col.lerp(Color(0.5, 0.63, 1.0), n)
	sun.light_energy = lerpf(lerpf(1.08, 0.82, dusk), 0.5, n) * _SUN_MUL
	# Низко со стороны лагеря: тёплый бок у орды, холодная тень на стене.
	sun.rotation_degrees = _SUN_ROT
	sun.shadow_enabled = true
	# На среднем/высоком заставка короче партии (90 м); на низком — общий потолок GfxSettings.
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_split_1 = 0.12
	sun.directional_shadow_split_2 = 0.32
	sun.directional_shadow_split_3 = 0.6
	GfxSettings.apply_render()
	GfxSettings.apply_sun(sun)
	if GfxSettings.level != GfxSettings.LOW:
		sun.directional_shadow_max_distance = 90.0
	add_child(sun)
	_sun = sun


## Смена уровня в меню: те же SSAO/glow/мягкость, что у партии.
func apply_gfx() -> void:
	GfxSettings.apply_render()
	GfxSettings.apply_environment(_env)
	GfxSettings.apply_sun(_sun)
	if _sun != null and GfxSettings.level != GfxSettings.LOW:
		_sun.directional_shadow_max_distance = 90.0


func _build_ground(menu_road: bool = true) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 4
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	_noise_tex = NoiseTexture2D.new()
	_noise_tex.width = 256
	_noise_tex.height = 256
	_noise_tex.seamless = true
	_noise_tex.noise = noise
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("noise_tex", _noise_tex)
	var x0 := -112.0 if menu_road else -80.0
	var x1 := 142.0 if menu_road else 80.0
	var z0 := -112.0 if menu_road else -24.0
	var z1 := 142.0 if menu_road else 120.0
	var nx := 144 if menu_road else 90
	var nz := 144 if menu_road else 80
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	for iz in nz:
		for ix in nx:
			var x := lerpf(x0, x1, float(ix) / float(nx - 1))
			var z := lerpf(z0, z1, float(iz) / float(nz - 1))
			var nx1 := _tone.get_noise_2d(x + 3.0, z) - _tone.get_noise_2d(x - 3.0, z)
			var nz1 := _tone.get_noise_2d(x, z + 3.0) - _tone.get_noise_2d(x, z - 3.0)
			var y := 0.0
			var color := _ground_color(x, z)
			if menu_road:
				y = _hill(x, z)
				nx1 += (_hill(x + 1.0, z) - _hill(x - 1.0, z)) * 0.8
				nz1 += (_hill(x, z + 1.0) - _hill(x, z - 1.0)) * 0.8
				var distance := Vector2(x - _CASTLE_AT.x, z - _CASTLE_AT.z).length()
				color = color.lerp(Color("#75939b").srgb_to_linear(), smoothstep(59.0, 115.0, distance) * 0.84)
			verts.append(Vector3(x, y, z))
			normals.append(Vector3(-nx1, 1.6, -nz1).normalized())
			colors.append(color)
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


func _hill(x: float, z: float) -> float:
	var radius := Vector2(x - _CASTLE_AT.x, z - _CASTLE_AT.z).length()
	return smoothstep(72.0, 110.0, radius) * (12.0 + 16.0 * _tone.get_noise_2d(x * 1.4, z * 1.4))


## Те же тона, что TerrainView._color: зелень поля, сухие пятна и пыль дороги.
func _ground_color(x: float, z: float) -> Color:
	var t := _tone.get_noise_2d(x, z) * 0.5 + 0.5
	var c := Color("#587f36").lerp(Color("#7fa348"), t)
	var dry_n := _tone.get_noise_2d(x * 2.3 + 40.0, z * 2.3) * 0.5 + 0.5
	c = c.lerp(Color("#a09f55"), smoothstep(0.55, 0.8, dry_n) * 0.6)
	var far := smoothstep(24.0, 70.0, Vector2(x, z - 8.0).length())
	c = c.lerp(Color("#4d7333").lerp(Color("#6f9443"), t), far * 0.5)
	var road := _road_w(x, z)
	c = c.lerp(Color("#96774f"), road * 0.92)
	c = c.lerp(Color("#6a5140"), smoothstep(0.6, 1.0, road) * 0.35)
	var lin := c.srgb_to_linear()
	lin.a = 1.0
	return lin


func _road_w(x: float, z: float) -> float:
	if _road.size() < 2:
		var q := Vector2(x - _CASTLE_AT.x, z - _CASTLE_AT.z)
		var outward := maxf(absf(q.x), absf(q.y))
		var across := -signf(q.x) * q.y if absf(q.x) > absf(q.y) else signf(q.y) * q.x
		var bend := maxf(outward - 14.0, 0.0)
		var spoke := (1.0 - smoothstep(1.2, 3.4, absf(across - bend))) * (1.0 - smoothstep(48.0, 55.0, outward))
		var ring := 1.0 - smoothstep(0.9, 3.2, absf(q.length() - 15.0))
		return maxf(ring, spoke)
	var p := Vector2(x, z)
	var best := 1e9
	for i in range(1, _road.size()):
		var a: Vector2 = _road[i - 1]
		var b: Vector2 = _road[i]
		var ab := b - a
		var denom := ab.length_squared()
		var t := 0.0
		if denom > 0.0001:
			t = clampf((p - a).dot(ab) / denom, 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return 1.0 - smoothstep(1.8, 4.6, best)


func _build_castle() -> void:
	var castle := Node3D.new()
	castle.name = "Castle"
	castle.position = _CASTLE_AT
	castle.scale = Vector3.ONE * 0.60
	add_child(castle)
	_prop("keep", Vector3.ZERO, 0.0, castle)
	for i in _FRONT_COUNT:
		var side := Node3D.new()
		castle.add_child(side)
		side.rotation.y = i * _QUARTER
		# У ворот башни выступают на 2,5 м, у стены — только лицевая кладка.
		for j in 2:
			var bowl := CastleBrazier.new(i * 2 + j)
			bowl.position = Vector3(-4.2 if j == 0 else 4.2, 0.0, -15.1 if i == 0 else -13.4)
			side.add_child(bowl)
			_braziers.append(bowl)
		if i == 0:
			_prop("gatehouse", Vector3(0, 0, -11), 0.0, side)
		else:
			for x: float in [-4.0, 0.0, 4.0]:
				_wall(Vector3(x, 0, -11), side)
			if i == 2:
				_prop("banner_blue", Vector3(0, 2.0, -12.0), 0.0, side)
		for x: float in [-8.0, 8.0]:
			_wall(Vector3(x, 0, -11), side)
		_prop("tower", Vector3(11, 0, -11), 0.0, side)
		match i:
			1: _prop("ballista", Vector3(11, Defs.TOWER_TOP, -11), -0.5, side)
			3: _prop("catapult", Vector3(11, Defs.TOWER_TOP, -11), 0.3, side)
			_: _prop("banner_blue", Vector3(11, Defs.TOWER_TOP, -11), 0.2, side)


## У блока стены есть также набор обломков для разрушения в партии.
## На заставке каждой секции достаточно единственного целого меша.
func _wall(at: Vector3, parent: Node3D) -> void:
	var wall := Models.chunk_set("wall_t1")
	var mi := MeshInstance3D.new()
	mi.mesh = wall["whole"]
	parent.add_child(mi)
	mi.transform = Transform3D(Basis.IDENTITY, at) * (wall["whole_xf"] as Transform3D)


func _build_fort(front: int) -> void:
	var fort := Node3D.new()
	_foe_home.add_child(fort)
	fort.position = Vector3(-37.0, 0.0, 61.0)
	fort.scale = Vector3.ONE * 1.65
	fort.rotation.y = -0.94
	match front:
		0:
			_prop("camp_barracks", Vector3(-1, 0, 3), 0.1, fort, 1.4)
			for side: float in [-1.0, 1.0]:
				_prop("camp_palisade", Vector3(side * 4.2, 0, 0), side * -0.12, fort, 1.35)
				_prop("camp_watch", Vector3(side * 6.4, 0, 1.4), 0.0, fort, 1.55)
			_prop("banner_red", Vector3(3.2, 0, -0.6), 0.0, fort, 1.25)
		1:
			_prop("mine_entrance", Vector3.ZERO, 0.0, fort, 1.55)
			_prop("cliff_a", Vector3(-4.3, 0, 3), 0.55, fort, 1.6)
			_prop("cliff_a", Vector3(4.7, 0, 2.2), -0.7, fort, 1.18)
			_prop("crystal_node", Vector3(3.5, 0, -1.5), 0.2, fort, 1.6)
		2:
			_prop("gatehouse", Vector3.ZERO, 0.0, fort, 0.75)
			_prop("watchtower", Vector3(-5.3, 0, 2), 0.0, fort)
			_prop("banner_red", Vector3(3, 7.4, 0), 0.1, fort, 0.7)
		3:
			_prop("ruin_arch", Vector3.ZERO, 0.0, fort, 1.85)
			_prop("ruin_wall", Vector3(-5.4, 0, 1), -0.3, fort, 1.5)
			_prop("ruin_pillar", Vector3(5, 0, 0.5), -0.2, fort, 2.0)
			_prop("mage_tower", Vector3(-3.2, 0, 6), 0.0, fort)


## Свет едет с героем. Второй слой оставляет землю и соседние ряды без подсветки.
func _hero_fill(view: UnitView, energy: float) -> void:
	for mesh: MeshInstance3D in view.model.find_children("*", "MeshInstance3D", true, false):
		mesh.set_layer_mask_value(2, true)
	var light := OmniLight3D.new()
	light.light_cull_mask = 2
	light.position = Vector3(0.45, 1.95, -1.65)
	light.light_color = Color("#fff0df")
	light.light_energy = energy
	light.omni_range = 3.2
	view.add_child(light)


func _build_defenders() -> void:
	_knight = _ally("hero_knight", Vector3(4.28, 0.0, -4.85), _FACE_DEF - 0.64, false)
	_ranger = _ally("hero_red", Vector3(3.46, 0.0, -3.32), _FACE_DEF - 0.83, false)
	_hero_fill(_knight, 1.0)
	_hero_fill(_ranger, 3.2)
	_ally("commander", Vector3(7.7, 0.0, 1.4))
	_ally("musketeer", Vector3(6.6, 0.0, 2.9))
	_ally("doctor", Vector3(9.2, 0.0, 4.8))
	_ally("swordsman", Vector3(5.8, 0.0, 3.9))
	_ally("swordsman", Vector3(6.65, 0.0, 5.3))
	_ally("swordsman", Vector3(7.4, 0.0, 6.6))
	_ally("archer", Vector3(8.35, 0.0, 3.8))
	_ally("archer", Vector3(8.8, 0.0, 6.2))
	_ally("mage", Vector3(5.05, 0.0, -0.25))

	# Грифон сопровождает отряд при смене фронта.
	_stage = _escort_air
	_flyer("griffin", Models.soldier_model("griffin"), Vector3(7.3, 5.52, 7.0), 2.65, 0.95)


## Орда — первая фракция круга. Летуна у неё нет: небо над строем пустое.
func _build_horde() -> void:
	var gz: Array[float] = [0.15, 1.55, 2.95, 4.35]
	for i in 4:
		_foe("goblin", Vector3(-1.0 - i * 1.2, 0.0, gz[i]), i < 2)
	var oz: Array[float] = [0.7, 2.3, 3.9, 5.6]
	for z in oz:
		_foe("orc", Vector3(-8.0 - z * 0.65, 0.0, z), false)
	# Огр выше строя, но не у самого края: вплотную к камере его срезало рамкой.
	# Циклоп ещё выше — стоит глубже, иначе рамка срезает голову.
	_foe_model("ogre", "ogre_afk", Vector3(-5.8, 0.0, 4.7), false, _FACE_FOE + 0.5)
	_foe("troll", Vector3(-3.6, 0.0, 3.35), false)
	_foe("shaman", Vector3(-7.7, 0.0, 6.5), false)
	_foe_model("cyclops", "restyle_necro/cyclops_meshy", Vector3(-11.5, 0.0, 6.15), false)
	# Второй эшелон с костром в тылу: без лагеря осаждающих глубина поля пустела.
	_foe("goblin", Vector3(-8.7, 0.0, 8.4), false)
	_foe("orc", Vector3(-9.6, 0.0, 9.9), false)
	_foe("goblin", Vector3(-8.3, 0.0, 11.1), false)
	_prop("banner_red", Vector3(-9.1, 0.0, 7.5), 0.45)
	_keep(Vector2(-9.1, 7.5))
	_campfire(Vector3(-10.6, 0.0, 8.9))
	_smoke(Vector3(-12.2, 1.5, 11.0))


## Чудовища — зверьё без лагеря и знамён, над строем кружит дракон.
func _build_beasts() -> void:
	var wz: Array[float] = [0.3, 1.5, 2.7, 3.9, 5.1]
	for i in wz.size():
		_foe("wolf", Vector3(-2.2 - float(i) * 1.7, 0.0, wz[i]), i < 2)
	_foe("spider", Vector3(-7.5, 0.0, 1.1), false)
	_foe("spider", Vector3(-11.5, 0.0, 3.4), false)
	_foe("spider", Vector3(-14.0, 0.0, 5.8), false)
	_foe("wolf", Vector3(-9.3, 0.0, 7.6), false)
	_foe("spider", Vector3(-9.9, 0.0, 9.2), false)
	_foe("wolf", Vector3(-8.6, 0.0, 10.6), false)
	# Виверны держатся на дальнем круге, за траекторией камеры соседнего фронта.
	_flyer("dragon", "restyle_necro/dragon_meshy", Vector3(-9.0, 6.9, 8.5), 4.5, 0.22)
	_flyer("wyvern", "wyvern", Vector3(-8.0, 11.6, 20.0), 3.3, -0.98)
	_flyer("wyvern", "wyvern", Vector3(-18.0, 10.1, 20.5), 3.8, 0.88)


## Осаждающие — лагерь с осадной техникой, над ним дрейфует цеппелин.
func _build_besiegers() -> void:
	var z0 := 4.1
	for i in 3:
		_foe("knight", Vector3(-3.5 - i * 1.9, 0.0, z0 + float(i) * 1.4), false)
	_foe("fire_archer", Vector3(-9.9, 0.0, z0 + 0.35), false)
	_foe_model("dark_mage", "restyle_necro/dark_mage_meshy", Vector3(-10.15, 0.0, z0 + 4.55), false)
	_prop("banner_red", Vector3(-10.35, 0.0, 6.3), 0.45)
	_keep(Vector2(-10.35, 6.3))
	_foe("torchbearer", Vector3(-7.65, 0.0, 3.15), true)
	_foe("torchbearer", Vector3(-8.55, 0.0, 5.05), true)
	var spec: Dictionary = Defs.ENEMIES["siege_tower"]
	var light: Dictionary = spec["light"]
	# У башни idle уже качает флаг. attack опускает мостик — на заставке это не нужно.
	var tower_at := Vector3(-16.2, 0.0, 17.5)
	_actor("siege_tower", tower_at, _FACE_FOE, float(spec["h"]), "", light, false, false, false)
	_keep(Vector2(tower_at.x, tower_at.z))
	_prop("tent", Vector3(-11.4, 0.0, 3.2), -0.6)
	_prop("tent", Vector3(-12.6, 0.0, 7.4), -1.4)
	_prop("tent", Vector3(-14.2, 0.0, 11.6), 0.4)
	_prop("tent", Vector3(-11.8, 0.0, 13.8), -0.9)
	_prop("tent", Vector3(-15.6, 0.0, 15.2), 1.1)
	var tents: Array[Vector2] = [Vector2(-11.4, 3.2), Vector2(-12.6, 7.4), Vector2(-14.2, 11.6), Vector2(-11.8, 13.8), Vector2(-15.6, 15.2)]
	for tent_at in tents:
		_keep(tent_at)
	_campfire(Vector3(-10.4, 0.0, 4.6))
	var trebuchet_at := Vector3(-13.4, 0.0, 23.5)
	_prop("trebuchet", trebuchet_at, _FACE_FOE + 0.25)
	_keep(Vector2(trebuchet_at.x, trebuchet_at.z))
	_smoke(Vector3(-14.8, 1.6, 16.5))
	# Один летун фракции. Нетопыри ушли вместе с общей толпой: круг над лагерем
	# уже, чем у дракона, — цеппелин длинный и у края кадра цеплял рамку.
	_flyer("zeppelin", "zeppelin", Vector3(-13.0, 9.25, 22.0), 4.5, 0.07)


## Некрополис — мертвечина у руин, над ней кружит ледяной дракон.
func _build_necropolis() -> void:
	# Передний ряд у пустой полосы: низкие фигуры, крупные — глубже, иначе слипаются.
	_foe_model("skeleton", "restyle_necro/skeleton_meshy", Vector3(-3.0, 0.0, -1.7), false)
	_foe_model("skeleton", "restyle_necro/skeleton_meshy", Vector3(-8.55, 0.0, -0.45), false)
	_foe_model("skel_archer", "restyle_necro/skel_archer_meshy", Vector3(-5.2, 0.0, 0.35), false)
	_foe_model("zombie", "zombie_meshy", Vector3(-11.1, 0.0, 1.05), false)
	_foe_model("vampire", "restyle_necro/vampire_meshy", Vector3(-7.55, 0.0, 1.7), false)
	_foe("lich", Vector3(-8.7, 0.0, 2.45), false)
	# Глубина: некромант с охраной у руин.
	_foe_model("zombie", "zombie_meshy", Vector3(-9.4, 0.0, 4.6), false)
	_foe_model("skeleton", "restyle_necro/skeleton_meshy", Vector3(-8.5, 0.0, 5.6), false)
	_foe_model("necromancer", "restyle_necro/necromancer_meshy", Vector3(-9.8, 0.0, 6.7), false)
	_prop("ruin_pillar", Vector3(-10.9, 0.0, 5.5), 0.5)
	_prop("ruin_arch", Vector3(-11.8, 0.0, 7.8), -0.4)
	_prop("ruin_wall", Vector3(-10.2, 0.0, 8.9), 0.9)
	_keep(Vector2(-10.9, 5.5))
	_keep(Vector2(-11.8, 7.8))
	_keep(Vector2(-10.2, 8.9))
	_flyer("ice_dragon", "restyle_necro/ice_dragon_meshy", Vector3(-9.0, 7.1, 8.5), 4.5, 0.2)


func _build_horizon() -> void:
	var trees := ["tree_pine_a", "tree_oak_a", "tree_birch", "tree_pine_b"]
	for i in 32:
		var angle := TAU * i / 32.0 + _rng.randf_range(-0.06, 0.06)
		var distance := _rng.randf_range(74.0, 83.0)
		var grove := _CASTLE_AT + Vector3(cos(angle), 0.0, sin(angle)) * distance
		for j in 3:
			var spot := grove + Vector3(_rng.randf_range(-3.5, 3.5), 0, _rng.randf_range(-3.5, 3.5))
			spot.y = _hill(spot.x, spot.z)
			_prop(trees[(i + j) % trees.size()], spot, _rng.randf() * TAU, null, _rng.randf_range(0.8, 1.45), false)
		if i % 4 == 0:
			grove.y = _hill(grove.x, grove.z)
			_prop("cliff_a", grove, angle, null, 1.65, false)


func _build_lawn() -> void:
	_scatter_model("grass_tuft", 110, 0.85, 0.75, 1.35, true)
	_scatter_model("flower_red", 14, 0.9, 0.85, 1.25, false)
	_scatter_model("flower_yellow", 14, 0.9, 0.85, 1.25, false)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/grass.gdshader")
	mat.set_shader_parameter("noise_tex", _noise_tex)
	var mesh := _blade_mesh()
	var points: Array[Transform3D] = []
	var tints: Array[Color] = []
	var guard := 0
	# Ближние травинки закрывают полкадра и сажают частоту. Внизу остаются пучки и цвет земли.
	var count := 3000 if _ours != null else 1400
	while points.size() < count and guard < count * 4:
		guard += 1
		var x := _rng.randf_range(-26.0, 28.0)
		var z := _rng.randf_range(-6.0, 36.0)
		if _rng.randf() < 0.5:
			z = _rng.randf_range(-5.5, 8.0)
			x = _rng.randf_range(-16.0, 16.0)
		if _ours != null:
			var spot := _meadow_spot()
			x = spot.x
			z = spot.y
		if not _open(x, z, 0.45):
			continue
		var s := _rng.randf_range(0.7, 1.15)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.8, 1.05), s))
		points.append(Transform3D(basis, Vector3(x, 0.0, z)))
		var v := _rng.randf_range(0.82, 1.15)
		var warm := _rng.randf_range(0.0, 0.22)
		tints.append(Color(v + warm, v + warm * 0.4, v - warm * 0.5, 1.0))
	_place_multi(mesh, Transform3D.IDENTITY, mat, points, tints)


func _scatter_model(model: String, count: int, gap: float, s0: float, s1: float, near: bool) -> void:
	var got: Array = Models.mesh_of(model)
	if got.is_empty():
		return
	var mesh: Mesh = got[0]
	var base: Transform3D = got[1]
	var points: Array[Transform3D] = []
	var tints: Array[Color] = []
	var guard := 0
	if _ours != null:
		count *= 3
	while points.size() < count and guard < count * 14:
		guard += 1
		var x := _rng.randf_range(-24.0, 26.0)
		var z := _rng.randf_range(-9.0, 32.0)
		if near and _rng.randf() < 0.6:
			z = _rng.randf_range(-8.5, 6.0)
		if _ours != null:
			var spot := _meadow_spot()
			x = spot.x
			z = spot.y
		if not _open(x, z, gap):
			continue
		var s := _rng.randf_range(s0, s1)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.85, 1.2), s))
		points.append(Transform3D(basis, Vector3(x, 0.0, z)))
		tints.append(Color(1, 1, 1, 1))
	_place_multi(mesh, base, null, points, tints)


func _meadow_spot() -> Vector2:
	var angle := _rng.randf() * TAU
	var radius := _rng.randf_range(9.0, 37.0)
	return Vector2(_CASTLE_AT.x, _CASTLE_AT.z) + Vector2.from_angle(angle) * radius


func _place_multi(mesh: Mesh, base: Transform3D, mat: Material, points: Array[Transform3D], tints: Array[Color]) -> void:
	if points.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = points.size()
	for i in points.size():
		var xf: Transform3D = points[i]
		mm.set_instance_transform(i, xf * base)
		mm.set_instance_custom_data(i, tints[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _blade_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var low := Color("#4f7f33").srgb_to_linear()
	var high := Color("#a3cc5a").srgb_to_linear()
	for i in 5:
		var a := i * TAU / 5.0 + 0.3
		var lean := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a)) * 0.045
		var root := lean * 0.07
		var tip := lean * (0.2 + 0.05 * (i % 2)) + Vector3(0, 0.42 + 0.08 * (i % 3), 0)
		st.set_normal(Vector3.UP)
		st.set_color(low)
		st.add_vertex(root - side)
		st.set_color(low)
		st.add_vertex(root + side)
		st.set_color(high)
		st.add_vertex(tip)
	return st.commit()


## Дорога и пятачки под ногами без пучков: иначе трава торчит из сапог и из пыли.
func _castle_clear(x: float, z: float) -> bool:
	return absf(x - _CASTLE_AT.x) < 8.5 and absf(z - _CASTLE_AT.z) < 8.5


func _open(x: float, z: float, gap: float) -> bool:
	if _castle_clear(x, z):
		return false
	if _road_w(x, z) > 0.32:
		return false
	var p := Vector2(x, z)
	for spot in _clear:
		if spot.distance_to(p) < gap:
			return false
	return true


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.fov = _CAM_FOV
	_cam.near = 0.3
	_cam.far = 420.0
	_cam.current = true
	add_child(_cam)
	_cam.position = _CAM_AT
	_cam.look_at(_CAM_LOOK, Vector3.UP)
	if _ours != null:
		_drift_camera()


func _warm() -> void:
	var previous_night := UnitView.night
	UnitView.night = _torch_night()
	for v in _figures:
		if bool(v.get_meta("air", false)):
			continue
		v.follow(v.position, v.rotation.y, false, 0.016)
	UnitView.night = previous_night
	if _knight != null:
		_PortraitPose.stand(_knight)
	_tick_air(0.016)


func _keep(at: Vector2) -> void:
	if _foe_home != null:
		var world := to_local(_foe_home.to_global(Vector3(at.x, 0, at.y)))
		at = Vector2(world.x, world.z)
	_clear.append(at)


# ---------- фигуры и огонь ----------

func _ally(kind: String, at: Vector3, yaw: float = _FACE_DEF, jitter: bool = true) -> UnitView:
	return _ally_model(kind, Models.soldier_model(kind), at, yaw, jitter)


## Имя файла не всегда совпадает с видом: рестайл Meshy лежит в restyle_necro/.
func _ally_model(kind: String, model: String, at: Vector3, yaw: float = _FACE_DEF, jitter: bool = true) -> UnitView:
	var h := 1.9
	if kind == "hero_knight":
		h = 2.25
	elif kind == "hero_red":
		h = 2.05
	elif kind != "hero_blue":
		var spec: Dictionary = Defs.SOLDIERS[kind]
		h = float(spec["h"])
	_keep(Vector2(at.x, at.z))
	var view := _actor(model, at, yaw, h, "attack", {}, false, false, jitter)
	view.set_meta("march", true)
	view.set_meta("post", at)
	view.set_meta("has_run", view.player != null and view.player.has_animation("run"))
	view.set_meta("delay", _rng.randf_range(0.0, 0.10))
	view.walk_speed = clampf(at.distance_to(_CASTLE_AT) * 0.10, 1.3, 2.1)
	_runners.append(view)
	if kind == "hero_red":
		view.model.position.y = 0.035
		for gear: String in ["pick_hand", "pick_back"]:
			view.model.find_child(gear, true, false).hide()
	# Наш маг на заставке кидает видимый шар в момент hit клипа.
	if kind == "mage":
		view.set_meta("title_spell", "fireball")
		view.set_meta("title_alen", float(Defs.SOLDIERS["mage"]["alen"]))
		view.set_meta("title_hit", float(Defs.SOLDIERS["mage"]["hit"]))
		# Первый выстрел раньше случайного окна — чтобы снимок at≈2 ловил шар.
		_hastening_title_cast(view, 1.15)
	return view


func _foe(kind: String, at: Vector3, shadow: bool, yaw: float = _FACE_FOE) -> void:
	_foe_model(kind, kind, at, shadow, yaw)


## Для обновлённых моделей врагов имя файла отличается от ключа в правилах.
func _foe_model(kind: String, model: String, at: Vector3, shadow: bool, yaw: float = _FACE_FOE) -> void:
	var spec: Dictionary = Defs.ENEMIES[kind]
	var light: Dictionary = {}
	if spec.has("light"):
		light = spec["light"]
	var attack := "attack"
	if spec.has("anim_attack"):
		attack = String(spec["anim_attack"])
	_keep(Vector2(at.x, at.z))
	var view := _actor(model, at, yaw, float(spec["h"]), attack, light, shadow, false, true)
	if kind == "dark_mage":
		view.set_meta("title_spell", "blob")
		view.set_meta("title_alen", float(spec["alen"]))
		view.set_meta("title_hit", float(spec["hit"]))
		_hastening_title_cast(view, 1.55)


func _hastening_title_cast(view: UnitView, when: float) -> void:
	for i in range(_acts.size() - 1, -1, -1):
		var rec: Dictionary = _acts[i]
		if rec.get("view") == view:
			rec["t"] = when
			return


## Центр маршрута задан в координатах строя: при смене летун уходит со своей фракцией.
func _flyer(kind: String, model: String, center: Vector3, radius: float, speed: float) -> void:
	var spec: Dictionary = Defs.SOLDIERS[kind] if kind == "griffin" else Defs.ENEMIES[kind]
	var view := _actor(model, center, 0.0, float(spec["h"]), "", spec.get("light", {}), false, true, false)
	var flight := _TitleFlight.new(view, kind, center, radius, speed, _rng.randf() * TAU)
	_air.append(flight)
	flight.pose(_time)


## Силуэт сквозь стену на заставке выключен: здесь нет тумана войны, цветной призрак читался бы как ошибка.
func _actor(model_name: String, at: Vector3, yaw: float, height: float, attack: String, light: Dictionary, shadow: bool, air: bool, jitter: bool = true) -> UnitView:
	var view := UnitView.new()
	view.name = model_name
	_attach(view, null)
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
	view.set_meta("face", spin)
	if view.player != null and view.player.has_animation("idle"):
		var clip := view.player.get_animation("idle")
		view.player.seek(_rng.randf() * clip.length, true)
	if attack != "" and view.player != null and view.player.has_animation(attack):
		_acts.append({"view": view, "anim": attack, "t": _rng.randf_range(2.4, 8.0)})
	if air:
		view.set_meta("air", true)
	_figures.append(view)
	return view


func _prop(model: String, at: Vector3, yaw: float, parent: Node = null, scale: float = 1.0, shade: bool = true) -> Node3D:
	var node := Models.make(model)
	node.position = at
	node.rotation.y = yaw
	node.scale = Vector3.ONE * scale
	if not shade:
		_no_shadow(node)
	_attach(node, parent)
	return node


func _no_shadow(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for sub in node.find_children("*", "GeometryInstance3D", true, false):
		var geom: GeometryInstance3D = sub
		geom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## В модели жаровни уже есть пламя. Как в партии, днём убираем и саму чашу.
## Порядок розжига и фаза мерцания не расходуют случайные числа постановки.
class CastleBrazier:
	extends Node3D

	var _light := OmniLight3D.new()
	var _flames: Array[CPUParticles3D] = []
	var _index: int

	func _init(index: int) -> void:
		_index = index
		visible = false
		add_child(Models.make("brazier"))
		for flame: CPUParticles3D in UnitView.make_flames():
			flame.position.y = 1.18
			flame.scale = Vector3.ONE * 0.85
			flame.emitting = false
			add_child(flame)
			_flames.append(flame)
		_light.position.y = 1.55
		_light.light_color = Defs.TORCH_COLOR
		# Замок уменьшен до 60%, радиус OmniLight3D задаётся в метрах мира.
		_light.omni_range = Defs.CASTLE_TORCH_RANGE * 0.60
		_light.omni_attenuation = 1.3
		_light.shadow_enabled = false
		add_child(_light)

	func update(time: float, night: float) -> void:
		var start := 0.36 + _index * 0.045
		var strength := smoothstep(start, start + 0.20, night)
		var lit := strength > 0.0
		if lit != visible:
			visible = lit
			for flame in _flames:
				flame.emitting = lit
				if lit:
					flame.restart()
		if lit:
			var flick: Dictionary = Defs.CASTLE_TORCH_FLICK
			var phase := time * float(flick["hz"]) + _index * 1.7
			var wave := float(flick["base"]) + float(flick["a"]) * sin(phase) + float(flick["b"]) * sin(phase * float(flick["k"]))
			_light.light_energy = Defs.CASTLE_TORCH_ENERGY * strength * maxf(wave, 0.0)


func _brazier(at: Vector3, parent: Node = null, energy: float = 1.9) -> void:
	_prop("brazier", at, _rng.randf_range(-0.4, 0.4), parent)
	_flames(at + Vector3(0, 1.18, 0), 0.85, parent)
	_lamp(at + Vector3(0, 1.55, 0), Defs.TORCH_COLOR, energy, 9.0, true, parent)


func _campfire(at: Vector3, energy: float = 2.1, flame: float = 1.15) -> void:
	_prop("campfire", at, _rng.randf() * TAU)
	_keep(Vector2(at.x, at.z))
	_flames(at + Vector3(0, 0.42, 0), flame)
	_lamp(at + Vector3(0, 0.9, 0), Defs.TORCH_COLOR, energy, 11.0, true)
	_smoke(at + Vector3(0, 0.5, 0))


func _flames(at: Vector3, scale: float, parent: Node = null) -> void:
	for item in UnitView.make_flames():
		var flame: CPUParticles3D = item
		flame.position = at
		flame.scale = Vector3.ONE * scale
		_attach(flame, parent)
		flame.emitting = true
		flame.restart()


func _lamp(at: Vector3, color: Color, energy: float, reach: float, flick: bool, parent: Node = null) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	light.omni_attenuation = 1.35
	light.shadow_enabled = false
	_attach(light, parent)
	_lamps.append(light)
	_lamp_energy.append(energy)
	_lamp_phase.append(_rng.randf() * TAU)
	_lamp_flick.append(flick)


## Пока собирается фракция (_foe_home задан), узлы без явного родителя идут в её контейнер.
func _attach(node: Node, parent: Node) -> void:
	if parent != null:
		parent.add_child(node)
	elif _foe_home != null:
		_foe_home.add_child(node)
	elif _stage != null:
		_stage.add_child(node)
	else:
		add_child(node)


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
	_attach(p, null)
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


# ---------- кадр ----------

func _drift_camera() -> void:
	var u := smoothstep(0.0, 1.0, _progress)
	var arc := _orbit((_front + u) * _QUARTER)
	var pull := sin(PI * _progress)
	pull *= pull
	var back := (_CAM_AT - _CASTLE_AT).slide(Vector3.UP).normalized()
	_cam.position = arc * (_CAM_AT + (back * 6.0 + Vector3.UP * 5.0) * pull)
	# Небольшое упреждение взгляда оставляет обоих героев слева и на верхней точке дуги.
	var focus := (_knight.position + _ranger.position) * 0.5 + Vector3.UP
	var to_heroes := focus - _cam.position
	var flat := to_heroes.slide(Vector3.UP)
	var ray := flat.normalized().rotated(Vector3.UP, -0.415)
	ray.y = tan(atan2(to_heroes.y, flat.length()) + 0.16 + 0.045 * pull)
	_cam.look_at(_cam.position + ray, Vector3.UP)


func _tick_acts(dt: float) -> void:
	for item in _acts:
		var rec: Dictionary = item
		rec["t"] = float(rec["t"]) - dt
		if float(rec["t"]) > 0.0:
			continue
		var view: UnitView = rec["view"]
		# Сохраняем ритм случайных действий отряда, но герои остаются в стойках.
		var ready := view != _knight and view != _ranger and not view.busy()
		if _changing_front and view.has_meta("title_spell"):
			ready = false
		if ready and not bool(view.get_meta("distant", false)) and not bool(view.get_meta("running", false)):
			view.act(String(rec["anim"]))
			_maybe_cast_title(view)
		rec["t"] = _rng.randf_range(7.5, 15.0)


## Замах сгустком у кисти и отложенный вылет шара в долю hit.
func _maybe_cast_title(view: UnitView) -> void:
	if not view.has_meta("title_spell"):
		return
	var kind := String(view.get_meta("title_spell"))
	var charge := "blob" if kind == "blob" else "ball"
	view.charge_spell(charge)
	var alen := float(view.get_meta("title_alen"))
	var hit := float(view.get_meta("title_hit"))
	_bolt_wait.append({
		"view": view,
		"kind": kind,
		"left": maxf(alen * hit, 0.05),
	})


func _tick_bolt_wait(dt: float) -> void:
	var keep: Array = []
	for item in _bolt_wait:
		var rec: Dictionary = item
		rec["left"] = float(rec["left"]) - dt
		if float(rec["left"]) > 0.0:
			keep.append(rec)
			continue
		var view: UnitView = rec["view"]
		if is_instance_valid(view):
			view.charge_spell("")
			_launch_title_bolt(view, String(rec["kind"]))
	_bolt_wait = keep


func _launch_title_bolt(view: UnitView, kind: String) -> void:
	var start := view.global_position + Vector3(0.0, view.height * 0.72, 0.0)
	# Правая кисть, если кость есть — иначе грудь.
	if view.model != null:
		for item in view.model.find_children("*", "Skeleton3D", true, false):
			var skeleton: Skeleton3D = item
			var bi := skeleton.find_bone("hand_r")
			if bi >= 0:
				start = skeleton.to_global(skeleton.get_bone_global_pose(bi).origin)
				break
	var forward := -view.global_transform.basis.z
	forward.y = 0.0
	if forward.length() < 0.01:
		forward = Vector3(0, 0, 1)
	else:
		forward = forward.normalized()
	var dist := _rng.randf_range(8.0, 12.0)
	var flight := _rng.randf_range(0.6, 0.9)
	var node := _make_title_orb(kind)
	add_child(node)
	node.global_position = start
	_bolts.append({
		"node": node,
		"from": start,
		"to": start + forward * dist + Vector3(0, 0.4, 0),
		"t": 0.0,
		"dur": flight,
	})


func _tick_bolts(dt: float) -> void:
	var keep: Array = []
	for item in _bolts:
		var rec: Dictionary = item
		var node: Node3D = rec["node"]
		if not is_instance_valid(node):
			continue
		rec["t"] = float(rec["t"]) + dt
		var u := clampf(float(rec["t"]) / float(rec["dur"]), 0.0, 1.0)
		node.global_position = (rec["from"] as Vector3).lerp(rec["to"] as Vector3, u)
		if u < 1.0:
			keep.append(rec)
		else:
			node.queue_free()
	_bolts = keep


## Тот же вид, что Game._make_spell_orb: шар + emission + OmniLight.
func _make_title_orb(kind: String) -> Node3D:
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


func _tick_air(_dt: float) -> void:
	for flight in _air:
		flight.pose(_time)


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
			# Мягкое заполнение перед строем сохраняет лица под затемнением меню.
			var fill := 1.0 + 0.65 * _NIGHT
			_lamps[i].light_energy = _lamp_energy[i] * fill * (1.0 + 0.05 * sin(_time * 0.6 + _lamp_phase[i]))
