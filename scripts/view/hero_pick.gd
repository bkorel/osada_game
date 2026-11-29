extends Node3D
## Экран выбора перед партией. Две фигуры, щелчок выбирает, наведение крутит удар.
## Анимацию по сети не шлём: это только местный показ. reel не ставим —
## UnitView сам берёт случайный attack*, удар играется в свою длину.

signal go(look: String)
signal wait_friend(look: String)
signal cancelled

const _GAP := 5.0
const _TITLES := {
	"hero_meshy": "Рыцарь",
	"hero_red": "Следопытка",
}
const _X := {
	"hero_meshy": -0.95,
	"hero_red": 0.95,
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


## Хост нажал «Ждать друга»: выбор заперт, на экране адрес для поля «Присоединиться».
func lock(address: String) -> void:
	_locked = true
	if _go != null:
		_go.visible = false
	if _note != null:
		_note.text = "Друг вписывает в «Присоединиться»: %s" % address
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
	# Без секунд: клип в свою длину, не под alen боя. reel не задан — клип случайный.
	view.act("attack")
	_gear(view, "sword")


func _rest(look: String) -> void:
	var got: Variant = _views.get(look)
	if not is_instance_valid(got):
		return
	var view := got as UnitView
	view.show_idle()
	_gear(view, "stow")


func _build_stage() -> void:
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.15, 0.22, 0.36)
	sky_mat.sky_horizon_color = Color(0.76, 0.62, 0.44)
	sky_mat.ground_horizon_color = Color(0.30, 0.24, 0.18)
	sky_mat.ground_bottom_color = Color(0.06, 0.05, 0.045)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 24, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	add_child(sun)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(18, 12)
	floor.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.20, 0.18, 0.15)
	mat.roughness = 0.94
	floor.material_override = mat
	floor.position.y = -0.03
	add_child(floor)
	_ring = MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.62
	disc.bottom_radius = 0.62
	disc.height = 0.03
	disc.radial_segments = 28
	_ring.mesh = disc
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(1.0, 0.78, 0.32, 0.92)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(0.95, 0.68, 0.22)
	ring_mat.emission_energy_multiplier = 0.45
	_ring.material_override = ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	_cam = Camera3D.new()
	_cam.name = "Cam"
	_cam.fov = 36.0
	_cam.current = true
	# Дальше и выше: под фигурами остаются подписи и кнопки, ноги не уезжают за край.
	_cam.position = Vector3(0.0, 1.45, 5.05)
	add_child(_cam)
	_cam.look_at(Vector3(0.0, 1.05, 0.0), Vector3.UP)


func _build_figures() -> void:
	for look in ["hero_meshy", "hero_red"]:
		var view := UnitView.new()
		add_child(view)
		var knight: bool = String(look) == "hero_meshy"
		view.setup(look, Color(0.3, 0.5, 0.9), Color(0.3, 0.8, 0.35), 1.9, Color(0.35, 0.65, 1.0, 0.55) if knight else Color(1.0, 0.45, 0.35, 0.55))
		# Перёд модели смотрит в −Z, камера стоит в +Z: разворот к зрителю.
		view.place(Vector3(float(_X[look]), 0.0, 0.0), PI)
		_gear(view, "stow")
		_views[look] = view


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	for look in ["hero_meshy", "hero_red"]:
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		label.add_theme_font_size_override("font_size", 28)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_outline(label, 6)
		root.add_child(label)
		_names[look] = label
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


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(210, 52)
	b.add_theme_font_size_override("font_size", 22)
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
		label.text = (title + "\nзанят") if key == _taken else title
		var gold: bool = key == _selected
		label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42) if gold else Color(0.82, 0.78, 0.7))


func _place_names() -> void:
	if _cam == null:
		return
	for look in _views:
		var got: Variant = _views[look]
		if not is_instance_valid(got):
			continue
		var view := got as UnitView
		var label: Label = _names[look]
		var at := _cam.unproject_position(view.global_position + Vector3(0.0, view.height + 0.12, 0.0))
		label.position = at + Vector2(-110, -40)
		label.size = Vector2(220, 72)


func _move_ring() -> void:
	if _ring == null:
		return
	_ring.position = Vector3(float(_X[_selected]), 0.02, 0.0)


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


## Как в партии: меч в руке только на замахе, иначе в укладке. У следопытки ножен нет.
func _gear(view: UnitView, state: String) -> void:
	if view.model == null:
		return
	var sword_stows: bool = view.model.find_child("sword_belt", true, false) != null
	var want := {
		"sword_hand": state == "sword" or (not sword_stows and state != "pick" and state != "crossbow"),
		"sword_belt": sword_stows and state != "sword",
		"crossbow_hand": state == "crossbow",
		"crossbow_back": state != "crossbow",
		"pick_hand": state == "pick",
		"pick_back": state != "pick",
	}
	for node_name: String in want:
		var n: Node3D = view.model.find_child(node_name, true, false)
		if n != null:
			n.visible = want[node_name]
