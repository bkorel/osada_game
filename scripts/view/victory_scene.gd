class_name VictoryScene
extends TitleScene
## На рассвете перед воротами гарнизон встречает победителей.

signal menu_pressed
signal continue_pressed

const _RAISED := 3.35
const EscortView := preload("res://scripts/view/escort_view.gd")


## Снимок до затемнения. Выход напарника уже не меняет состав строя и итоги.
class Result:
	var restart_caption := "В меню"
	var can_continue := false
	var guest := false
	var ending := []
	var last_choice := 0
	var rescued: Array[int] = []
	var keepsakes := {}
	var nights := Defs.NIGHTS
	var levels: Dictionary[String, int] = {}
	var gear: Dictionary[String, String] = {}
	var hp := 0
	var max_hp := 0

	func _init(st: GameState = null) -> void:
		if st == null:
			return
		ending = st.epilogue()
		last_choice = st.chronicle.routes.back()
		for i in st.rescued.size():
			rescued.append(-st.chronicle.routes[i] if st.rescued[i] > 0 else 0)
		nights = st.day
		for h: GameState.Hero in st.heroes.values():
			levels[h.look] = h.level
			gear[h.look] = h.gear
			keepsakes[h.look] = h.relics.duplicate()
		hp = ceili(st.sanctuary.hp)
		max_hp = int(st.sanctuary.max_hp)


var result: Result
var _cloth: Node3D


func _scene_seed() -> int:
	return 51017


func _torch_night() -> float:
	return 0.4


func _castle_clear(x: float, z: float) -> bool:
	return absf(x) < 16.0 and z > 16.0 and z < 40.0


func _compose() -> void:
	_DUSK = 0.52
	_SUN_ROT = Vector3(-23.0, 142.0, 0.0)
	_SUN_MUL = 1.45
	_AMBIENT = 0.86
	_FOG_DENSITY = 0.008
	_FOG_AERIAL = 0.58
	_FOG_HEIGHT = 1.2
	_FOG_HEIGHT_DENSITY = 0.015
	_CAM_AT = Vector3(0, 1.08, -5.3)
	_CAM_LOOK = Vector3(0, 1.55, 3.2)
	_CAM_FOV = 47.0
	_build_atmosphere()
	_env.fog_light_color = Color("#ffc88d")
	_env.fog_light_energy = 0.72
	_env.adjustment_saturation = 1.1
	_env.adjustment_contrast = 1.04
	var sky := _env.sky.sky_material as ProceduralSkyMaterial
	sky.sky_top_color = Color("#477ebe")
	sky.sky_horizon_color = Color("#ffcf85")
	sky.sky_curve = 0.30
	_road = PackedVector2Array([Vector2(0, 20), Vector2(0, -8)])
	_build_ground(false)
	_build_castle()
	_build_parade()
	_build_standard()
	_golden_petals()
	_build_lawn()
	for side: int in [-1, 1]:
		for i in 8:
			_prop("tree_oak_a" if i % 2 == 0 else "tree_pine_b", Vector3(side * (12 + i * 2), 0, 24 - i), i * 0.7, null, 0.75)
	_build_ui()


func _build_camera() -> void:
	super()
	if GfxSettings.level != GfxSettings.LOW:
		var focus := CameraAttributesPractical.new()
		focus.dof_blur_far_enabled = true
		focus.dof_blur_far_distance = 8.5
		focus.dof_blur_far_transition = 18.0
		focus.dof_blur_amount = 0.082
		_cam.attributes = focus
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()


func _fit_camera() -> void:
	# На узком экране оставляем в кадре оба хвоста знамени и место над ними.
	var aspect := get_viewport().get_visible_rect().size.aspect()
	var zoom := maxf(1.0, 1.70 / maxf(aspect, 0.1))
	_cam.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(_CAM_FOV * 0.5)) * zoom))


func _drift_camera() -> void:
	var push := smoothstep(0.0, 5.2, _time)
	_cam.position = _CAM_AT + Vector3(0.14 * sin(_time * 0.23), 0.015 * sin(_time * 0.33), 0.32 * push)
	_cam.look_at(_CAM_LOOK, Vector3.UP)


func _tick_extra(_dt: float) -> void:
	var lift := smoothstep(0.65, _RAISED, _time)
	_cloth.position.y = lerpf(2.0, 3.94, lift)


func _build_castle() -> void:
	var pivot := Node3D.new()
	pivot.name = "Castle"
	pivot.position = Vector3(0.0, 0.0, 19.5)
	add_child(pivot)
	_prop("gatehouse", Vector3(0.0, 0.0, 2.5), 0.0, pivot)
	_prop("wall_t1", Vector3(8.4, 0.0, 0.7), 0.0, pivot)
	_prop("wall_t1", Vector3(-8.4, 0.0, 0.7), 0.0, pivot)
	_prop("tower", Vector3(12.4, 0.0, 1.3), 0.0, pivot)
	_prop("tower", Vector3(-12.4, 0.0, 1.3), 0.0, pivot)
	_prop("keep", Vector3(0.0, 0.0, 12.0), 0.0, pivot)
	_prop("banner_blue", Vector3(-4.0, Defs.GATE_TOWER_TOP, 0.3), 0.15, pivot)
	_prop("banner_blue", Vector3(4.0, Defs.GATE_TOWER_TOP, 0.3), -0.12, pivot)
	_prop("banner_blue", Vector3(-12.4, Defs.TOWER_TOP, 1.3), 0.2, pivot)
	_prop("banner_blue", Vector3(12.4, Defs.TOWER_TOP, 1.3), -0.18, pivot)
	_brazier(Vector3(-4.1, Defs.GATE_TOWER_TOP, -0.4), pivot, 0.55)
	_brazier(Vector3(4.1, Defs.GATE_TOWER_TOP, -0.4), pivot, 0.5)


func _build_parade() -> void:
	if result.last_choice == -1:
		_prop("cart", Vector3(-3.2, 0.0, 8.8), 0.42, null, 0.9)
		_prop("sack_pile", Vector3(-2.0, 0.0, 8.3), 0.35)
		_prop("banner_red", Vector3(3.5, 0.0, 8.0), -0.30)
	elif result.last_choice == -2:
		for side: int in [-1, 1]:
			_prop("banner_blue", Vector3(side * 3.2, 0.0, 8.0), side * 0.22)
			_campfire(Vector3(side * 4.6, 0.0, 8.7), 1.2, 0.8)
	var pair := result.levels.size() > 1
	if result.levels.has("hero_meshy"):
		var at := Vector3(0.74 if pair else 0.0, 0, 0)
		var knight := _actor("hero_knight", at, 0.21, 2.25, "", {}, false, false, false)
		_PortraitPose.equip(knight, false)
		_dress(knight, "hero_meshy", 1.0)
	if result.levels.has("hero_red"):
		var at := Vector3(-0.74 if pair else 0.0, 0, 0)
		var ranger := _actor("hero_red", at, 0.17, 2.05, "", {}, false, false, false)
		ranger.model.position = Vector3(0.35, 0.035, 0.06)
		for part: String in ["pick_hand", "pick_back"]:
			ranger.model.find_child(part, true, false).hide()
		_dress(ranger, "hero_red", 2.8)
	for side: int in [-1, 1]:
		var inner := 2.45 if pair else 1.7
		_guard("swordsman", side * inner, 1.72, side * 0.27, true)
		_guard("swordsman", side * (inner + 1.62), 2.62, side * 0.38)
		_guard("swordsman", side * (inner + 3.13), 3.72, side * 0.54)
		_guard("archer", side * (inner + 2.22) - 0.1, 5.42, side * 0.28)
	# Между героями и строем видно по одному человеку от каждой спасённой группы.
	for chapter in result.rescued.size():
		var route := result.rescued[chapter]
		if route == 0:
			continue
		var side := -1.0 if chapter % 2 == 0 else 1.0
		var x := side * ((2.2 if pair else 1.25) + (0.94 if chapter >= 2 else 0.0))
		var z := 5.6 if chapter < 2 else 5.0
		_keep(Vector2(x, z))
		var person := EscortView.resident(self, chapter, route, 0 if chapter == 0 and route == 1 else 1)
		person.set_marks(false)
		person.place(Vector3(x, 0, z), side * 0.34)
		_figures.append(person)


func _dress(view: UnitView, look: String, energy: float) -> void:
	# Оставляем дыхание и перенос веса из idle. Левую руку к сердцу,
	# правую опускаем. У следопытки ещё расправляем плечи и поднимаем взгляд.
	var pose := {"lowerarm_r": Vector3(-1.03, 0, 0), "lowerarm_l": Vector3(0, -0.18, 0.15)}
	if look == "hero_red":
		pose = {"Spine02": Vector3(0.41, 0, 0), "neck": Vector3(0.15, 0, 0),
			"LeftForeArm": Vector3(0, -0.58, 0.15), "RightArm": Vector3(0.24, 0, 0), "hand_r": Vector3(0, 0, -0.25)}
	_salute(view, pose)
	view.set_meta("model", String(view.name))
	var hero := GameState.Hero.new()
	hero.look = look
	hero.relics = result.keepsakes.get(look, {})
	HeroGearView.sync(view, result.gear.get(look, ""), hero)
	_hero_fill(view, energy)
	_keep(Vector2(view.position.x, view.position.z))


## Поправки заданы в осях фигуры, ключи клипа — в осях родительской кости.
## Библиотека у моделей общая, поэтому правим только местную копию idle.
func _salute(view: UnitView, pose: Dictionary) -> void:
	var player := view.player
	var idle := player.get_animation("idle").duplicate() as Animation
	var bow := idle.duplicate() as Animation
	var rig := view.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for track in idle.get_track_count():
		if idle.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := String(idle.track_get_path(track).get_subname(0))
		var neck := bone in ["neck", "neck_01"]
		if not neck and not pose.has(bone):
			continue
		var parent := rig.get_bone_parent(rig.find_bone(bone))
		var basis := view.global_basis.inverse() * rig.global_basis * rig.get_bone_global_pose(parent).basis
		var frame := basis.get_rotation_quaternion()
		var turn := frame.inverse() * Quaternion.from_euler(pose.get(bone, Vector3.ZERO)) * frame
		var nod := frame.inverse() * Quaternion(Vector3.RIGHT, -0.32) * frame if neck else Quaternion.IDENTITY
		for i in idle.track_get_key_count(track):
			var q: Quaternion = idle.track_get_key_value(track, i)
			idle.track_set_key_value(track, i, turn * q)
			bow.track_set_key_value(track, i, nod * turn * q)
	var library := AnimationLibrary.new()
	library.add_animation("idle", idle)
	library.add_animation("bow", bow)
	var time := player.current_animation_position
	player.stop()
	player.remove_animation_library("")
	player.add_animation_library("", library)
	# К подъёму знамени поднимают голову. Обе позы дышат в одной фазе.
	player.play("bow")
	player.seek(time, true)
	player.play("idle", _RAISED)
	player.seek(time, true)


func _guard(kind: String, x: float, z: float, yaw: float, veteran := false) -> void:
	_keep(Vector2(x, z))
	var model := "swordsman_veteran" if veteran else Models.soldier_model(kind)
	_actor(model, Vector3(x, 0, z), yaw, Defs.SOLDIERS[kind]["h"], "", {}, false, false)


## Кромка у древка закреплена. Волна нарастает к свободным концам,
## а вышивка движется вместе с полотном в его исходных координатах.
const _SILK := """
shader_type spatial;
render_mode cull_disabled;
varying vec2 cloth;

void vertex() {
	float u = VERTEX.x / 2.45 + 0.5;
	float v = 0.5 - VERTEX.y / 1.48;
	cloth = vec2(u, v);
	float phase = 10.0 * u - 3.8 * TIME + 1.4 * v;
	float flutter = 21.0 * u - 6.1 * TIME - 2.5 * v;
	float billow = 0.15 * sin(phase) + 0.045 * sin(flutter);
	VERTEX.z += u * billow;
	VERTEX.y += u * (0.10 * sin(phase * 0.8) - 0.15) - 0.12 * sin(u * PI);
	VERTEX.x -= 0.43 * max(0.0, 1.0 - 2.0 * abs(v - 0.5)) * (u * u * u * u);
	NORMAL = -normalize(vec3((billow + u * (1.5 * cos(phase) + 0.945 * cos(flutter))) / 2.45,
		-u * (0.21 * cos(phase) - 0.1125 * cos(flutter)) / 1.48, -1.0));
}

float box(vec2 p, vec2 half_size) {
	vec2 d = abs(p) - half_size;
	return max(d.x, d.y);
}

void fragment() {
	vec2 p = (cloth - vec2(0.42, 0.5)) * vec2(1.65, 1.0);
	p.x = abs(p.x);
	float edge = min(min(cloth.x, 1.0 - cloth.x) * 1.65, 0.5 - abs(p.y));
	float hem = min(edge - 0.031, abs(edge - 0.064) - 0.006);
	// Зубчатая башня с аркой, как на щитах гарнизона.
	float tower = box(p - vec2(0.0, 0.032), vec2(0.155, 0.158));
	tower = min(tower, box(p + vec2(0.0, 0.13), vec2(0.19, 0.038)));
	tower = min(tower, box(vec2(min(p.x, abs(p.x - 0.148)), p.y + 0.185), vec2(0.042, 0.04)));
	float gate = length(vec2(p.x, min(0.0, p.y - 0.087))) - 0.066;
	tower = max(tower, -gate);
	float jewel = p.x + abs(p.y + 0.309) * 0.72 - 0.04;
	float shield = max(p.x - 0.275, max(abs(p.y) - 0.28, p.y + 0.56 * p.x - 0.338));
	float trim = abs(shield) - 0.011;
	float gold = 1.0 - smoothstep(-0.004, 0.004, min(min(hem, tower), min(trim, jewel)));
	ALBEDO = mix(mix(vec3(0.009, 0.038, 0.24), vec3(0.02, 0.16, 0.67), cloth.y),
		vec3(1.0, 0.62, 0.145), gold);
	EMISSION = ALBEDO * 0.22;
	ROUGHNESS = 0.68 - 0.3 * gold;
	METALLIC = gold * 0.32;
}
"""


func _build_standard() -> void:
	# Древко за первой шеренгой, иначе полотно при подъёме проходит сквозь строй.
	var standard := Node3D.new()
	standard.position = Vector3(2.86, 0, 4.12)
	standard.scale = Vector3.ONE * 1.18
	add_child(standard)
	_pole_piece(standard, 2.07, 4.14, 0.042, 0.035, Color("#633820"))
	for y: float in [0.2, 1.32, 4.10]:
		_pole_piece(standard, y, 0.11, 0.064, 0.064)
	_pole_piece(standard, 4.22, 0.14, 0.035, 0.107)
	_pole_piece(standard, 4.42, 0.26, 0.107, 0.0)
	_cloth = Node3D.new()
	standard.add_child(_cloth)
	for y: float in [-0.04, -1.44]:
		_pole_piece(_cloth, y, 0.06, 0.055, 0.055)
	var silk := PlaneMesh.new()
	silk.orientation = PlaneMesh.FACE_Z
	silk.size = Vector2(2.45, 1.48)
	silk.subdivide_width = 56
	silk.subdivide_depth = 24
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = _SILK
	var flag := MeshInstance3D.new()
	flag.mesh = silk
	flag.material_override = mat
	flag.position = Vector3(1.26, -0.74, 0)
	flag.extra_cull_margin = 0.6
	_cloth.add_child(flag)


func _pole_piece(parent: Node3D, y: float, h: float, bottom: float, top: float, color := Color("#ffc863")) -> void:
	var shape := CylinderMesh.new()
	shape.height = h
	shape.bottom_radius = bottom
	shape.top_radius = top
	shape.radial_segments = 12
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = 0.42
	mat.roughness = 0.33
	var piece := MeshInstance3D.new()
	piece.mesh = shape
	piece.material_override = mat
	piece.position.y = y
	parent.add_child(piece)


## Лёгкие лепестки в одном ветре с полотном. Держим их за спинами героев.
func _golden_petals() -> void:
	var flutter := CPUParticles3D.new()
	flutter.amount = 110
	flutter.lifetime = 7.0
	flutter.preprocess = 6.0
	flutter.position = Vector3(-2.0, 5.3, 3.5)
	flutter.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	flutter.emission_box_extents = Vector3(7, 0.5, 2.5)
	flutter.direction = Vector3(1, -0.7, 0)
	flutter.spread = 27.0
	flutter.initial_velocity_min = 0.65
	flutter.initial_velocity_max = 1.35
	flutter.gravity = Vector3(0.06, -0.13, 0)
	flutter.particle_flag_rotate_y = true
	flutter.angle_min = -180.0
	flutter.angle_max = 180.0
	flutter.angular_velocity_min = -170.0
	flutter.angular_velocity_max = 170.0
	flutter.scale_amount_min = 0.32
	flutter.scale_amount_max = 1.0
	flutter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var petal := BoxMesh.new()
	petal.size = Vector3(0.042, 0.085, 0.008)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#ffb833")
	mat.emission_enabled = true
	mat.emission = Color("#ff900c")
	mat.emission_energy_multiplier = 0.6
	petal.material = mat
	flutter.mesh = petal
	add_child(flutter)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var honours := Honours.new()
	honours.result = result
	layer.add_child(honours)
	honours.back.pressed.connect(func() -> void: menu_pressed.emit())
	if result.can_continue:
		honours.proceed.pressed.connect(func() -> void: continue_pressed.emit())


class Honours extends Control:
	const Mobile := preload("res://scripts/view/mobile_ui.gd")
	const GOLD := Color("#f3c470")
	const CREAM := Color("#fff1cc")
	var result: Result
	var back := Button.new()
	var proceed: Button
	var heading := FontVariation.new()
	var shade := GradientTexture2D.new()

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		heading.base_font = get_theme_default_font()
		heading.variation_embolden = 0.6
		heading.spacing_glyph = 7
		shade.fill_to = Vector2.DOWN
		shade.gradient = Gradient.new()
		shade.gradient.offsets = PackedFloat32Array([0.0, 0.26, 0.73, 0.87, 1.0])
		shade.gradient.colors = PackedColorArray([
			Color("#091428ee"), Color("#09142800"), Color("#09142800"),
			Color("#091428b5"), Color("#081224ff")])
		back.text = result.restart_caption
		back.add_theme_font_size_override("font_size", 20 if back.text.length() > 12 else 25)
		for state: String in ["normal", "hover", "pressed"]:
			var style := StyleBoxFlat.new()
			style.bg_color = {"normal": Color("#e6b365"), "hover": CREAM, "pressed": Color("#bc8445")}[state]
			style.set_corner_radius_all(7)
			style.set_border_width_all(2)
			style.border_color = CREAM
			back.add_theme_stylebox_override(state, style)
		for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			back.add_theme_color_override(state, Color("#24190f"))
		back.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		add_child(back)
		back.size = Vector2(188, 58)
		var focus := StyleBoxFlat.new()
		focus.draw_center = false
		focus.set_expand_margin_all(4)
		focus.set_corner_radius_all(10)
		focus.set_border_width_all(1)
		focus.border_color = GOLD
		back.add_theme_stylebox_override("focus", focus)
		if result.can_continue:
			proceed = back.duplicate() as Button
			proceed.text = "Продолжить"
			proceed.tooltip_text = "День 21. Тот же замок и герои. Каждые пять ночей враг сильнее, а герои выбирают усиление."
			proceed.add_theme_font_size_override("font_size", 23)
			add_child(proceed)
			back.add_theme_font_size_override("font_size", 18)
			back.flat = true
			for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
				back.add_theme_color_override(state, GOLD if state == "font_color" else Color("#24190f"))
			proceed.grab_focus()
		else:
			back.grab_focus()
		if Mobile.enabled:
			Mobile.button(back)
			back.flat = false
			back.add_theme_font_size_override("font_size", 29)
			for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
				back.add_theme_color_override(state, CREAM)
			if result.can_continue:
				Mobile.button(proceed, true)
				proceed.add_theme_font_size_override("font_size", 30)
				for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
					proceed.add_theme_color_override(state, CREAM)
		resized.connect(_fit)
		_fit()

	func _fit() -> void:
		if Mobile.enabled:
			var width := maxf(320, back.get_combined_minimum_size().x)
			var height := Mobile.height()
			var left := (size.x - width - (340 if result.can_continue else 0)) * 0.5
			back.size = Vector2(width, height)
			back.position = Vector2(left, size.y - height - 20)
			if result.can_continue:
				proceed.size = Vector2(320, height)
				proceed.position = back.position + Vector2(width + 20, 0)
		elif result.can_continue:
			proceed.size = Vector2(244, 48)
			proceed.position = Vector2(size.x * 0.5 + 330, size.y - 103)
			back.size = Vector2(244, 36)
			back.position = Vector2(size.x * 0.5 + 330, size.y - 49)
		else:
			back.position = Vector2(size.x * 0.5 + 350, size.y - 91)
		queue_redraw()

	func _draw() -> void:
		draw_texture_rect(shade, Rect2(Vector2.ZERO, size), false)
		var center := Vector2(size.x * 0.5, 95)
		for side: int in [-1, 1]:
			draw_set_transform(center, 0, Vector2(side, 1))
			_laurel()
		draw_set_transform(center)
		_text(heading, "ПОБЕДА", Vector2(3, 29), 82, CREAM, 5)
		if result.can_continue or result.guest:
			var note := "Замок выстоял! Впереди бесконечные волны." if result.can_continue else "Замок выстоял! Продолжить осаду может ведущий."
			_text(get_theme_default_font(), note, Vector2(0, 75), 22, CREAM, 3)
		var buttons := Mobile.height() + 16 if Mobile.enabled else 0
		draw_set_transform(Vector2(size.x * 0.5, size.y - 62 - buttons))
		if not result.ending.is_empty():
			draw_rect(Rect2(-621, -191, 1242, 141), Color("#0b1722e8"))
			_text(get_theme_default_font(), result.ending[0], Vector2(0, -159), 26, GOLD, 2)
			_text(get_theme_default_font(), result.ending[1], Vector2(0, -130), 21, CREAM, 2)
			_text(get_theme_default_font(), result.ending[2], Vector2(0, -96), 21, GOLD, 2)
			_text(get_theme_default_font(), result.ending[3], Vector2(0, -67), 19, CREAM, 2)
		var facts := [["Пережито ночей", str(result.nights)]]
		for look: String in ["hero_meshy", "hero_red"]:
			if not result.levels.has(look):
				continue
			var who := "Рыцарь" if look == "hero_meshy" else "Следопытка"
			var level := result.levels[look]
			if level > 0:
				facts.append([who, "Уровень %d" % level])
			else:
				facts.append(["Защитник" if look == "hero_meshy" else "Защитница", who])
		facts.append(["Камень души", "%d / %d" % [result.hp, result.max_hp] if result.max_hp > 0 else "Устоял"])
		var step := 884.0 / facts.size()
		for i in facts.size():
			var x := (-442.0 if Mobile.enabled else -588.0) + (i + 0.5) * step
			_text(get_theme_default_font(), facts[i][0], Vector2(x, -10), 20, GOLD, 2)
			_text(get_theme_default_font(), facts[i][1], Vector2(x, 26), 29, CREAM, 2)
			if i > 0:
				var line := Vector2(x - step * 0.5, 0)
				draw_line(line + Vector2.UP * 24, line + Vector2.DOWN * 24, Color("#f3c47088"), 1.5, true)
				draw_colored_polygon(PackedVector2Array([line + Vector2.UP * 6, line + Vector2.RIGHT * 4,
					line + Vector2.DOWN * 6, line + Vector2.LEFT * 4]), GOLD)

	func _text(font: Font, message: String, center: Vector2, height: int, color: Color, outline: int) -> void:
		var pos := center - Vector2(font.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, height).x * 0.5, 0)
		draw_string_outline(font, pos, message, HORIZONTAL_ALIGNMENT_LEFT, -1, height, outline, Color("#081120ab"))
		draw_string(font, pos, message, HORIZONTAL_ALIGNMENT_LEFT, -1, height, color)

	func _laurel() -> void:
		var origin := Vector2(173, -34)
		draw_arc(origin, 90, 0.06, 1.31, 24, GOLD, 2.5, true)
		for i in 8:
			var angle := 1.21 - 0.15 * i
			var radial := Vector2.from_angle(angle)
			var base := origin + radial * 90
			for side: int in [-1, 1]:
				var axis := radial.rotated(-PI / 2 + side * 0.58)
				var tip := base + axis * (24 - 0.65 * i)
				var mid := base.lerp(tip, 0.48)
				var w := axis.orthogonal() * 4
				draw_colored_polygon(PackedVector2Array([base, mid + w, tip, mid - w]), GOLD)
