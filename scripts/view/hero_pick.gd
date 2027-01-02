extends Node3D
## Экран выбора перед партией. Две фигуры, щелчок выбирает, наведение крутит удар.
## Анимацию по сети не шлём: это только местный показ. reel не ставим —
## UnitView сам берёт случайный attack*, удар играется в свою длину.

signal go(look: String)
signal wait_friend(look: String)
signal cancelled

const _Mobile := preload("res://scripts/view/mobile_ui.gd")
const PortraitPose := preload("res://scripts/view/hero_portrait_pose.gd")
const _GAP := 5.0
const _TITLES := {
	"hero_meshy": "Рыцарь",
	"hero_red": "Следопытка",
}
const _SKILLS := {
	"hero_meshy": "Бьёт по кругу и ускоряет атаки отряда.",
	"hero_red": "Стреляет веером и вызывает дождь стрел.",
}
const _X := {
	"hero_meshy": -0.95,
	"hero_red": 1.29,
}

var _role := "solo"
var _taken := ""
var _mine := ""
var _selected := "hero_meshy"
var _locked := false
var _cam: Camera3D
var _ring: MeshInstance3D
var _views := {}
var _names := {}
var _plaques := {}
var _go: Button
var _note: Label
var _hot := ""
var _gap := 0.0
var _in_swing := false


func setup(role: String, taken: String, mine: String) -> void:
	_role = role
	_taken = taken
	_mine = mine


func release() -> void:
	if _cam != null:
		_cam.current = false


## Хост нажал «Ждать друга»: выбор заперт, на экране адрес для ручного входа.
func lock(address: String) -> void:
	_locked = true
	if _go != null:
		_go.visible = false
	if _note != null:
		_note.text = "Ждём друга в локальной сети\nАдрес для входа вручную · %s" % address
		_note.visible = true


func show_error(text: String) -> void:
	if _note == null:
		return
	_note.text = text
	_note.visible = true


func hold_button() -> void:
	if _go == null:
		return
	_go.disabled = true
	_go.text = "Входим…"


func _ready() -> void:
	if _role == "guest" and (_mine == "hero_meshy" or _mine == "hero_red") and _mine != _taken:
		_selected = _mine
	elif _taken == "hero_meshy":
		_selected = "hero_red"
	else:
		_selected = "hero_meshy"
	_build_stage()
	_build_yard()
	_build_figures()
	_build_ui()
	_move_ring()
	_refresh_names()


func _process(dt: float) -> void:
	_place_names()
	var on := _figure_at_mouse()
	if on != _hot:
		if _hot != "":
			_rest(_hot)
		_hot = on
		_gap = 0.0
		_in_swing = false
		if on != "":
			_swing(on)
			_in_swing = true
		return
	if on == "":
		return
	var got: Variant = _views.get(on)
	if not is_instance_valid(got):
		return
	var view := got as UnitView
	if view.busy():
		return
	if _in_swing:
		_in_swing = false
		_gap = _GAP
		_rest(on)
		return
	_gap -= dt
	if _gap <= 0.0:
		_swing(on)
		_in_swing = true


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	_choose(_figure_at_mouse())


func _choose(look: String) -> void:
	if _locked or look == "" or look == _taken or look == _selected:
		return
	_selected = look
	_move_ring()
	_refresh_names()


func _on_go() -> void:
	if _role == "host":
		if not _locked:
			wait_friend.emit(_selected)
		return
	go.emit(_selected)


func _on_back() -> void:
	cancelled.emit()


func _swing(look: String) -> void:
	var got: Variant = _views.get(look)
	if not is_instance_valid(got):
		return
	var view := got as UnitView
	# На каждом наведении показываем следующий взмах, начиная с первого в серии.
	if look == "hero_meshy":
		var step := int(view.get_meta("next_swing", 0))
		view.act(["attack", "attack2", "attack3"][step], -1.0, true)
		view.set_meta("next_swing", (step + 1) % 3)
		return
	view.act("attack")
	if look == "hero_red":
		# У выпадов разное начало отсчёта. Оставляем место для шага перед кнопками.
		match view.player.current_animation:
			"attack2":
				view.model.position = Vector3(-0.47, 0.035, 1.12)
			"attack4":
				view.model.position = Vector3(-0.2, 0.035, 0.66)
			_:
				view.model.position = Vector3(-0.06, 0.035, 0.10)


func _rest(look: String) -> void:
	var got: Variant = _views.get(look)
	if not is_instance_valid(got):
		return
	var view := got as UnitView
	if look == "hero_meshy":
		PortraitPose.stand(view)
	else:
		view.model.position = Vector3(0.35, 0.035, 0.06)
		view.show_idle()


func _build_stage() -> void:
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#6598b5")
	sky_mat.sky_horizon_color = Color("#f4dfbb")
	sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#e7efff")
	env.ambient_light_energy = 0.48
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 5.2
	env.fog_enabled = true
	env.fog_light_color = Color("#bacbd1")
	env.fog_depth_begin = 5.0
	env.fog_depth_end = 65.0
	env.fog_sky_affect = 0.08
	env.fog_depth_curve = 1.5
	env.fog_mode = Environment.FOG_MODE_DEPTH
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	_light(Vector3(-33, -32, 0), Color("#ffe4ba"), 1.15, true)
	_light(Vector3(-12, 35, 0), Color("#daeaff"), 0.46)
	_light(Vector3(-30, 152, 0), Color("#fff1cf"), 0.92)
	# Низкий отражённый свет под капюшоном раскрывает глаза следопытки.
	var bounce := OmniLight3D.new()
	bounce.position = Vector3(1.05, 1.24, 1.65)
	bounce.omni_range = 3.2
	bounce.light_color = Color("#ffeddb")
	bounce.light_energy = 1.25
	add_child(bounce)
	_ring = MeshInstance3D.new()
	var band := TorusMesh.new()
	band.inner_radius = 0.65
	band.outer_radius = 0.68
	band.rings = 64
	band.ring_segments = 8
	_ring.mesh = band
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color("#e4b466")
	gold.metallic = 0.46
	_ring.material_override = gold
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	_cam = Camera3D.new()
	_cam.name = "Cam"
	_cam.fov = 36.0
	var focus := CameraAttributesPractical.new()
	focus.dof_blur_far_enabled = true
	focus.dof_blur_far_distance = 8.0
	focus.dof_blur_far_transition = 17.0
	focus.dof_blur_amount = 0.055
	_cam.attributes = focus
	_cam.current = true
	# Дальше и выше: под фигурами остаются подписи и кнопки, ноги не уезжают за край.
	_cam.position = Vector3(0.0, 1.45, 5.05)
	add_child(_cam)
	_cam.look_at(Vector3(0.0, 1.05, 0.0), Vector3.UP)


func _light(angles: Vector3, color: Color, energy: float, shadows := false) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = angles
	light.light_color = color
	light.light_energy = energy
	light.shadow_enabled = shadows
	add_child(light)


func _build_yard() -> void:
	# Дальние ворота замыкают перспективу мощения; башни обрамляют двор по краям.
	_prop("gatehouse", Vector3(0, 0, -25), PI, 0.64)
	_prop("keep", Vector3(-1, 0, -38), PI + 0.13, 0.62)
	for side: int in [-1, 1]:
		_prop("keep", Vector3(10.8 * side, 0, -21), PI + side * 0.18, 0.52)
		_planter(side)
		for i in 4:
			_prop("wall_t1", Vector3(side * (5.9 + i * 4.0), 0, -25), 0.0, 1.0)
	_ground()


func _planter(side: int) -> void:
	var trough := BoxMesh.new()
	trough.size = Vector3(1.64, 0.35, 5.95)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("#a39984")
	trough.material = stone
	var base := MeshInstance3D.new()
	base.mesh = trough
	base.position = Vector3(side * 5.8, 0.175, -8.87)
	add_child(base)
	for i in 4:
		_prop("bush_a", Vector3(side * 5.8, 0.32, -6.8 - i * 1.38), side * (0.32 + i), 0.65)


func _prop(model: String, at: Vector3, yaw: float, factor: float) -> void:
	var node := Models.make(model)
	node.position = at
	node.rotation.y = yaw
	node.scale = Vector3.ONE * factor
	var chunks := node.find_child("chunks", true, false) as Node3D
	if chunks != null:
		chunks.hide()
	add_child(node)


func _ground() -> void:
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(70, 60)
	var floor_view := MeshInstance3D.new()
	floor_view.mesh = floor_mesh
	floor_view.position = Vector3(0, 0, -17)
	# Швы кладки затихают с расстоянием, чтобы дорожка не рябила за фигурами.
	var paving := Shader.new()
	paving.code = """
shader_type spatial;
varying vec2 tile;
void vertex() {
	tile = VERTEX.xz / vec2(1.05, 0.63);
}
void fragment() {
	vec2 cell = vec2(tile.x + 0.5 * mod(floor(tile.y), 2.0), tile.y);
	vec2 edge = 0.5 - abs(fract(cell) - 0.5);
	vec2 seam = smoothstep(vec2(0.0), vec2(0.012) + fwidth(tile), edge);
	float grain = fract(sin(dot(floor(cell), vec2(12.9898, 78.233))) * 43758.5453);
	ALBEDO = mix(vec3(0.145, 0.125, 0.105), vec3(0.29, 0.25, 0.203),
		min(seam.x, seam.y) * (0.74 + 0.26 * grain));
	ROUGHNESS = 0.92;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = paving
	floor_view.material_override = mat
	add_child(floor_view)


func _build_figures() -> void:
	for look: String in ["hero_meshy", "hero_red"]:
		var view := UnitView.new()
		add_child(view)
		var knight := look == "hero_meshy"
		var model_name := "hero_knight" if knight else look
		view.setup(model_name, Color.WHITE, Color.WHITE, 2.25 if knight else 2.05, Color.TRANSPARENT, true)
		view.place(Vector3(float(_X[look]), 0, 0), PI + (0.36 if knight else -0.18))
		_views[look] = view
		if not knight:
			_fit_jump(view.player)
			for gear: String in ["pick_hand", "pick_back"]:
				view.model.find_child(gear, true, false).hide()
		_rest(look)


## В прыжке голова выходила за верх портрета. Снижаем только подъём таза
## в копии клипа для меню. Движение стоп при приземлении остаётся прежним.
func _fit_jump(player: AnimationPlayer) -> void:
	if not player.has_animation("attack4"):
		return
	var library := player.get_animation_library("").duplicate() as AnimationLibrary
	var jump := player.get_animation("attack4").duplicate() as Animation
	for track in jump.get_track_count():
		if jump.track_get_type(track) != Animation.TYPE_POSITION_3D or not String(jump.track_get_path(track)).ends_with(":Hips"):
			continue
		for i in jump.track_get_key_count(track):
			var pos: Vector3 = jump.track_get_key_value(track, i)
			if pos.y > 1.08:
				pos.y = 1.08 + (pos.y - 1.08) * 0.14
				jump.track_set_key_value(track, i, pos)
	library.remove_animation("attack4")
	library.add_animation("attack4", jump)
	player.remove_animation_library("")
	player.add_animation_library("", library)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var face := SystemFont.new()
	face.font_names = PackedStringArray(["Georgia", "Liberation Serif", "DejaVu Serif"])
	for look in ["hero_meshy", "hero_red"]:
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var plaque := StyleBoxFlat.new()
		plaque.bg_color = Color("#283841ee")
		plaque.border_color = Color("#baa273")
		plaque.border_width_top = 1
		plaque.border_width_bottom = 2
		plaque.set_corner_radius_all(3)
		plaque.content_margin_bottom = 9
		panel.add_theme_stylebox_override("panel", plaque)
		root.add_child(panel)
		if _Mobile.enabled:
			panel.mouse_filter = Control.MOUSE_FILTER_STOP
			panel.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed:
					_choose(look)
			)
		_plaques[look] = panel
		var column := VBoxContainer.new()
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 0)
		panel.add_child(column)
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", face)
		label.add_theme_font_size_override("font_size", 36)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(label)
		_names[look] = label
		var skills := Label.new()
		skills.text = _SKILLS[look]
		skills.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		skills.add_theme_font_size_override("font_size", 19)
		skills.add_theme_color_override("font_color", Color("#f4ebd7"))
		skills.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(skills)
	var note := Label.new()
	note.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	note.offset_left = -360
	note.offset_right = 360
	note.offset_top = -168
	note.offset_bottom = -120
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 20)
	note.add_theme_color_override("font_color", Color(0.96, 0.9, 0.76))
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	note.visible = false
	_outline(note, 5)
	root.add_child(note)
	_note = note
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	row.offset_left = -280
	row.offset_right = 280
	row.offset_top = -108
	row.offset_bottom = -36
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(row)
	var go_text := "Ждать друга" if _role == "host" else "В бой"
	_go = _button(go_text, _on_go)
	row.add_child(_go)
	row.add_child(_button("Назад", _on_back))
	if _Mobile.enabled:
		row.offset_left = -420
		row.offset_right = 420
		row.offset_top = -_Mobile.height() - 34
		row.offset_bottom = -34
		note.offset_top = row.offset_top - 82
		note.offset_bottom = row.offset_top - 4
		note.add_theme_font_size_override("font_size", 28)
		_Mobile.log_button(_go, "GO")


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(210, 52)
	if _Mobile.enabled:
		_Mobile.button(b, action == _on_go)
		b.custom_minimum_size.x = 360
		b.pressed.connect(action)
		return b
	b.add_theme_font_size_override("font_size", 22)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var panel := StyleBoxFlat.new()
		var primary := action == _on_go
		panel.bg_color = Color("#264b58") if primary else Color("#353d41")
		if state == "hover":
			panel.bg_color = panel.bg_color.lightened(0.15)
		elif state == "pressed" or state == "disabled":
			panel.bg_color = panel.bg_color.darkened(0.18)
		panel.border_color = Color("#c4a56e") if primary else Color("#92938a")
		panel.set_border_width_all(2)
		panel.set_corner_radius_all(4)
		b.add_theme_stylebox_override(state, panel)
	b.pressed.connect(action)
	return b


func _outline(label: Label, size: int) -> void:
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.025, 0.02, 0.92))
	label.add_theme_constant_override("outline_size", size)


func _refresh_names() -> void:
	for look in _names:
		var label: Label = _names[look]
		var title := String(_TITLES[look])
		var key := String(look)
		if key == _taken:
			title += " · занята" if key == "hero_red" else " · занят"
		label.text = title
		var gold: bool = key == _selected
		label.add_theme_color_override("font_color", Color("#ffe3a2") if gold else Color("#fff9ea"))


func _place_names() -> void:
	if _cam == null:
		return
	for look in _views:
		var got: Variant = _views[look]
		if not is_instance_valid(got):
			continue
		var view := got as UnitView
		var panel: PanelContainer = _plaques[look]
		var at := _cam.unproject_position(view.global_position + Vector3(0.0, 2.26, 0.0))
		panel.size = Vector2(448, panel.get_minimum_size().y)
		panel.position = at - Vector2(panel.size.x * 0.5, panel.size.y + 18.0)


func _move_ring() -> void:
	if _ring == null:
		return
	_ring.position = Vector3(float(_X[_selected]), 0.013, 0.0)


func _figure_at_mouse() -> String:
	if _cam == null:
		return ""
	var mouse := get_viewport().get_mouse_position()
	var from := _cam.project_ray_origin(mouse)
	var dir := _cam.project_ray_normal(mouse)
	var best := ""
	var best_d := 1.0e12
	for look in _views:
		var got: Variant = _views[look]
		if not is_instance_valid(got):
			continue
		var view := got as UnitView
		var mid := view.global_position + Vector3(0.0, view.height * 0.46, 0.0)
		var half := Vector3(0.7, view.height * 0.5, 0.55)
		var box := AABB(mid - half, half * 2.0)
		var hit: Variant = box.intersects_ray(from, dir)
		# Попадание — точка Vector3. Мимо — null. С bool сравнивать нельзя: Vector3 так не сравнивается.
		if typeof(hit) != TYPE_VECTOR3:
			continue
		var dist := from.distance_squared_to(mid)
		if dist < best_d:
			best_d = dist
			best = String(look)
	return best
