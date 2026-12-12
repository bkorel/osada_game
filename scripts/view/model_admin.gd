extends Node3D
## Просмотр моделей вне партии: ряд копий, обзор, свет и клипы.
## Карту и симуляцию не поднимает. Модель только через Models.make —
## цвет лежит в вершинах, и без подмены материалов она белая.

const _GAP := 0.45
const _PREVIEW_LIB := "admin_loop"
const _PREVIEW_CLIP := "clip"
const _DRAG_PX := 5.0
const _INK := Color(0.96, 0.92, 0.82)
const _DIM := Color(0.74, 0.7, 0.62)

class Slot:
	extends RefCounted
	## Копия в ряду. Рысканье и масштаб на держателе, чтобы заново прижать ноги.
	var holder: Node3D
	var model: Node3D
	var model_name := ""
	var yaw := 0.0
	var body_scale := 1.0
	var mark: MeshInstance3D

class Bounds:
	extends RefCounted
	var ok := false
	var box := AABB()


var _cam: Camera3D
var _sun: DirectionalLight3D
var _fill: DirectionalLight3D
var _env: Environment
var _sky_mat: ProceduralSkyMaterial
var _ground_mat: StandardMaterial3D
var _grid_mat: StandardMaterial3D
var _stage: Node3D
var _slots: Array[Slot] = []
var _selected := -1
var _model_names := PackedStringArray()

var _pivot := Vector3(0.0, 0.8, 0.0)
var _orbit_yaw := PI
var _pitch := 0.38
var _distance := 9.0

var _pressing := false
var _press_button := 0
var _press_at := Vector2.ZERO
var _press_slot := -1
var _moved := false

var _block_ui := false
var _light := "day"

var _models_title: Label
var _model_list: ItemList
var _search: LineEdit
var _scene_list: ItemList
var _picked: Label
var _yaw_slider: HSlider
var _yaw_value: Label
var _scale_slider: HSlider
var _scale_value: Label
var _remove: Button
var _btn_day: Button
var _btn_dusk: Button
var _btn_night: Button
var _anim_list: ItemList
var _anim_empty: Label
var _play: Button
var _stop: Button
var _loop: CheckButton
var _anim_players: Array[AnimationPlayer] = []
var _anim_keys := PackedStringArray()
var _playing_index := -1
var _slow: CheckButton


func _ready() -> void:
	_build_world()
	_build_stage()
	_build_camera()
	_build_ui()
	_model_names = _scan_models()
	_fill_model_list("")
	_set_light("day")
	_sync_ui()
	_clear_anims()
	_apply_camera()
	var window := get_window()
	if window != null:
		window.title = "Осада — модели"
	_show_requested()
	_arm_shot()


## model=имя ставит эту модель в ряд сразу, не дожидаясь щелчка в списке.
func _show_requested() -> void:
	for raw in OS.get_cmdline_user_args():
		var arg := String(raw).trim_prefix("--")
		if not arg.begins_with("model="):
			continue
		var show_name := arg.trim_prefix("model=")
		if _model_names.has(show_name):
			_add_model(show_name)


## shot= и at= как у партии: иначе кадр админки не снять, не поднимая окно вручную.
func _arm_shot() -> void:
	var path := ""
	var at := 2.0
	for raw in OS.get_cmdline_user_args():
		var arg := String(raw).trim_prefix("--")
		if arg.begins_with("shot="):
			path = arg.trim_prefix("shot=")
		elif arg.begins_with("at="):
			at = float(arg.trim_prefix("at="))
	if path == "":
		return
	var show_name := ""
	if _model_names.has("hero_meshy"):
		show_name = "hero_meshy"
	elif _model_names.size() > 0:
		show_name = _model_names[0]
	if show_name != "" and _slots.is_empty():
		_add_model(show_name)
	await get_tree().create_timer(maxf(at, 0.2)).timeout
	await Game.save_shot(self, path)


# ---------- мир ----------

func _build_world() -> void:
	_env = Environment.new()
	_sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_white = 6.0
	_env.glow_intensity = 0.4
	_env.glow_bloom = 0.04
	_env.glow_hdr_threshold = 1.3
	_env.adjustment_enabled = true
	_env.adjustment_saturation = 1.08
	_env.adjustment_contrast = 1.04
	_env.fog_enabled = false
	GfxSettings.apply_environment(_env)
	var world := WorldEnvironment.new()
	world.environment = _env
	add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.name = "Солнце"
	GfxSettings.apply_sun(_sun)
	# Камера отъезжает от крупной постройки: короткая дистанция партии обрезает тень.
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 160.0
	_sun.directional_shadow_split_1 = 0.12
	_sun.directional_shadow_split_2 = 0.3
	_sun.directional_shadow_split_3 = 0.6
	add_child(_sun)
	_fill = DirectionalLight3D.new()
	_fill.name = "Заливка"
	_fill.shadow_enabled = false
	_fill.light_specular = 0.2
	add_child(_fill)
	_build_ground()
	_build_grid()


func _build_ground() -> void:
	var mesh := PlaneMesh.new()
	# Ряд растёт в +X, поэтому плоскость сдвинута туда же, а не сидит вокруг нуля.
	mesh.size = Vector2(520.0, 240.0)
	_ground_mat = StandardMaterial3D.new()
	_ground_mat.roughness = 1.0
	_ground_mat.metallic_specular = 0.0
	var mi := MeshInstance3D.new()
	mi.name = "Земля"
	mi.mesh = mesh
	mi.material_override = _ground_mat
	mi.position = Vector3(90.0, -0.01, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_grid() -> void:
	var mesh := ImmediateMesh.new()
	_grid_mat = StandardMaterial3D.new()
	_grid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, _grid_mat)
	var y := 0.003
	var x0 := -6.0
	var x1 := 200.0
	var z0 := -20.0
	var z1 := 20.0
	for step in 41:
		var z := z0 + float(step)
		mesh.surface_add_vertex(Vector3(x0, y, z))
		mesh.surface_add_vertex(Vector3(x1, y, z))
	for step in 207:
		var x := x0 + float(step)
		mesh.surface_add_vertex(Vector3(x, y, z0))
		mesh.surface_add_vertex(Vector3(x, y, z1))
	mesh.surface_end()
	var mi := MeshInstance3D.new()
	mi.name = "Сетка"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_stage() -> void:
	_stage = Node3D.new()
	_stage.name = "Ряд"
	add_child(_stage)


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "Камера"
	_cam.fov = 40.0
	_cam.near = 0.04
	_cam.far = 400.0
	_cam.current = true
	add_child(_cam)


## Числа солнца и неба — как у партии в полдень, закат и ночь.
## Заливка с другой стороны, чтобы теневой бок модели не проваливался в чёрное.
func _apply_light(preset: String) -> void:
	_light = preset
	var sun_color := Color(1.0, 0.96, 0.88)
	var sun_energy := 1.08
	var sun_rot := Vector3(-54.0, -34.0, 0.0)
	var fill_color := Color(0.62, 0.74, 0.95)
	var fill_energy := 0.28
	var fill_rot := Vector3(-32.0, 150.0, 0.0)
	var ambient := 0.42
	var background := 1.0
	var top := Color(0.22, 0.42, 0.74)
	var horizon := Color(0.66, 0.76, 0.84)
	var ground_h := Color(0.5, 0.56, 0.5)
	var ground_b := Color(0.22, 0.27, 0.2)
	var floor := Color(0.30, 0.32, 0.26)
	var grid := Color(0.52, 0.46, 0.34)
	if preset == "dusk":
		sun_color = Color(1.0, 0.62, 0.36)
		sun_energy = 0.85
		sun_rot = Vector3(-30.0, -62.0, 0.0)
		fill_color = Color(0.45, 0.48, 0.72)
		fill_energy = 0.22
		fill_rot = Vector3(-24.0, 120.0, 0.0)
		horizon = Color(1.0, 0.66, 0.42)
		floor = Color(0.32, 0.22, 0.16)
		grid = Color(0.58, 0.38, 0.26)
	elif preset == "night":
		sun_color = Color(0.5, 0.63, 1.0)
		sun_energy = 0.52
		sun_rot = Vector3(-18.0, -78.0, 0.0)
		fill_color = Color(0.55, 0.68, 1.0)
		fill_energy = 0.22
		fill_rot = Vector3(-40.0, 30.0, 0.0)
		ambient = 0.5
		background = 0.55
		top = Color(0.1, 0.14, 0.3)
		horizon = Color(0.12, 0.16, 0.3)
		ground_h = Color(0.1, 0.13, 0.22)
		ground_b = Color(0.08, 0.1, 0.18)
		floor = Color(0.06, 0.07, 0.1)
		grid = Color(0.22, 0.26, 0.36)
	_sun.light_color = sun_color
	_sun.light_energy = sun_energy
	_sun.rotation_degrees = sun_rot
	_fill.light_color = fill_color
	_fill.light_energy = fill_energy
	_fill.rotation_degrees = fill_rot
	_env.ambient_light_energy = ambient
	_env.background_energy_multiplier = background
	_sky_mat.sky_top_color = top
	_sky_mat.sky_horizon_color = horizon
	_sky_mat.ground_horizon_color = ground_h
	_sky_mat.ground_bottom_color = ground_b
	_ground_mat.albedo_color = floor
	_grid_mat.albedo_color = grid


func _set_light(preset: String) -> void:
	_apply_light(preset)
	_paint_light()


func _paint_light() -> void:
	if _btn_day == null:
		return
	_paint_button(_btn_day, _light == "day")
	_paint_button(_btn_dusk, _light == "dusk")
	_paint_button(_btn_night, _light == "night")


# ---------- ряд копий ----------

func _scan_models() -> PackedStringArray:
	var names := PackedStringArray()
	var dir := DirAccess.open("res://assets/models")
	if dir == null:
		push_warning("Нет папки res://assets/models")
		return names
	for file_name in dir.get_files():
		var fname := String(file_name)
		if not fname.ends_with(".glb"):
			continue
		names.append(fname.trim_suffix(".glb"))
	names.sort()
	return names


func _add_model(model_name: String) -> void:
	var slot := Slot.new()
	slot.model_name = model_name
	slot.holder = Node3D.new()
	slot.holder.name = model_name
	# Только Models.make: прямой load(.glb) оставляет модель белой.
	slot.model = Models.make(model_name)
	# Дерево анимации каждый кадр затирает плеер. В просмотре клип запускает кнопка.
	for item in slot.model.find_children("*", "AnimationTree", true, false):
		var tree: AnimationTree = item as AnimationTree
		if tree != null:
			tree.active = false
	slot.mark = _make_mark()
	_stage.add_child(slot.holder)
	slot.holder.add_child(slot.model)
	slot.holder.add_child(slot.mark)
	_slots.append(slot)
	_relayout()
	_select(_slots.size() - 1, true)
	if model_name == "hero_knight" or model_name.begins_with("knight_oak_"):
		_equip_knight(slot.model, "guard")
		_pitch = 0.12
		_distance = 4.65
		_pivot.y = 1.12
		_apply_camera()
		_loop.set_pressed_no_signal(true)
		var clip := "guard"
		for raw in OS.get_cmdline_user_args():
			var arg := String(raw).trim_prefix("--")
			if arg.begins_with("clip="):
				clip = arg.trim_prefix("clip=")
		for i in _anim_keys.size():
			if _anim_keys[i].get_file() == clip:
				_play_index(i)
				break


func _equip_knight(model: Node3D, clip: String) -> void:
	if not model.find_child("shield_hand", true, false) or not model.find_child("sword_belt", true, false):
		return
	var armed := clip.get_file() not in ["idle", "run", "walk", "work", "shoot"]
	for part: String in ["sword_hand", "sword_belt", "shield_hand", "shield_back"]:
		var item := model.find_child(part, true, false) as Node3D
		if item != null:
			item.visible = part.ends_with("_hand") == armed


func _relayout() -> void:
	var cursor := 0.0
	for slot: Slot in _slots:
		slot.holder.position = Vector3.ZERO
		slot.holder.rotation = Vector3(0.0, slot.yaw, 0.0)
		slot.holder.scale = Vector3.ONE * slot.body_scale
		_seat(slot)
		var bounds := _bounds(slot.model)
		var width := 0.6
		var left := 0.0
		if bounds.ok:
			width = maxf(bounds.box.size.x, 0.3)
			left = bounds.box.position.x
		slot.holder.position.x = cursor - left
		_fit_mark(slot)
		cursor += width + _GAP


## Опора в файле задумана в нуле, но у части моделей меш выше или ниже.
## Прижимаем нижнюю точку к земле, иначе ряд стоит вразнобой.
func _seat(slot: Slot) -> void:
	slot.model.position = Vector3.ZERO
	slot.holder.force_update_transform()
	slot.model.force_update_transform()
	var bounds := _bounds(slot.model)
	if not bounds.ok:
		return
	var sy := slot.holder.scale.y
	if absf(sy) < 0.0001:
		return
	slot.model.position.y = (slot.holder.global_position.y - bounds.box.position.y) / sy


func _bounds(root: Node) -> Bounds:
	var result := Bounds.new()
	var nodes: Array[MeshInstance3D] = []
	if root is MeshInstance3D:
		nodes.append(root)
	for item in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = item as MeshInstance3D
		if mi != null:
			nodes.append(mi)
	for mi: MeshInstance3D in nodes:
		if mi.mesh == null:
			continue
		var local := mi.get_aabb()
		var xf := mi.global_transform
		for corner in 8:
			var point := xf * local.get_endpoint(corner)
			if not result.ok:
				result.box = AABB(point, Vector3.ZERO)
				result.ok = true
			else:
				result.box = result.box.expand(point)
	return result


func _fit_mark(slot: Slot) -> void:
	slot.holder.force_update_transform()
	var bounds := _bounds(slot.model)
	var reach := 0.45
	var center := slot.holder.global_position
	if bounds.ok:
		reach = maxf(bounds.box.size.x, bounds.box.size.z) * 0.5
		center = bounds.box.get_center()
	var sy := maxf(slot.body_scale, 0.0001)
	var local: Vector3 = slot.holder.global_transform.affine_inverse() * center
	slot.mark.position = Vector3(local.x, 0.03 / sy, local.z)
	slot.mark.mesh = _annulus(maxf(reach / sy, 0.15))
	slot.mark.visible = _slots.find(slot) == _selected


func _make_mark() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Выбор"
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.95, 0.78, 0.32, 0.9)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return mi


func _annulus(radius: float) -> ImmediateMesh:
	var mesh := ImmediateMesh.new()
	var inner := radius * 0.82
	var outer := radius
	var steps := 36
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in steps:
		var a0 := TAU * float(i) / float(steps)
		var a1 := TAU * float(i + 1) / float(steps)
		var i0 := Vector3(cos(a0) * inner, 0.0, sin(a0) * inner)
		var i1 := Vector3(cos(a1) * inner, 0.0, sin(a1) * inner)
		var o0 := Vector3(cos(a0) * outer, 0.0, sin(a0) * outer)
		var o1 := Vector3(cos(a1) * outer, 0.0, sin(a1) * outer)
		mesh.surface_add_vertex(i0)
		mesh.surface_add_vertex(o0)
		mesh.surface_add_vertex(o1)
		mesh.surface_add_vertex(i0)
		mesh.surface_add_vertex(o1)
		mesh.surface_add_vertex(i1)
	mesh.surface_end()
	return mesh


func _select(index: int, fit: bool) -> void:
	if index < 0 or index >= _slots.size():
		index = -1
	_selected = index
	for i in _slots.size():
		_slots[i].mark.visible = i == index
	_sync_ui()
	if index < 0:
		_clear_anims()
		return
	_fill_anims(_slots[index])
	_focus(_slots[index], fit)


func _focus(slot: Slot, fit: bool) -> void:
	var bounds := _bounds(slot.model)
	if bounds.ok:
		_pivot = bounds.box.get_center()
		if fit:
			var extent := maxf(bounds.box.size.x, maxf(bounds.box.size.y, bounds.box.size.z))
			# Панели закрывают края кадра, поэтому запас больше, чем «влезло впритык».
			_distance = clampf(extent * 2.6 + 1.4, 2.2, 110.0)
	else:
		_pivot = slot.holder.global_position + Vector3(0.0, 1.0, 0.0)
	_apply_camera()


func _on_remove() -> void:
	if _selected < 0 or _selected >= _slots.size():
		return
	var slot: Slot = _slots[_selected]
	_slots.remove_at(_selected)
	slot.holder.queue_free()
	var next := _selected
	if next >= _slots.size():
		next = _slots.size() - 1
	_relayout()
	_select(next, false)


# ---------- камера ----------

func _apply_camera() -> void:
	var horiz := cos(_pitch)
	var offset := Vector3(sin(_orbit_yaw) * horiz, sin(_pitch), cos(_orbit_yaw) * horiz)
	_cam.global_position = _pivot + offset * _distance
	if _cam.global_position.distance_squared_to(_pivot) > 0.000001:
		_cam.look_at(_pivot, Vector3.UP)


func _orbit(relative: Vector2) -> void:
	_orbit_yaw -= relative.x * 0.008
	_pitch = clampf(_pitch - relative.y * 0.008, 0.05, 1.45)
	_apply_camera()


func _pan(relative: Vector2) -> void:
	var basis := _cam.global_transform.basis
	var speed := _distance * 0.0015
	_pivot -= basis.x * relative.x * speed
	_pivot += basis.y * relative.y * speed
	_apply_camera()


func _zoom(factor: float) -> void:
	_distance = clampf(_distance * factor, 0.45, 140.0)
	_apply_camera()


func _yaw_slot(slot: Slot, delta: float) -> void:
	slot.yaw = wrapf(slot.yaw + delta, -PI, PI)
	slot.holder.rotation.y = slot.yaw
	if _slots.find(slot) != _selected:
		return
	_block_ui = true
	_yaw_slider.value = rad_to_deg(slot.yaw)
	_yaw_value.text = "%d°" % int(round(rad_to_deg(slot.yaw)))
	_block_ui = false


## Левая кнопка по модели крутит рысканье, по пустому месту — обзор.
## Колесо приближает, средняя сдвигает точку обзора.
func _unhandled_input(event: InputEvent) -> void:
	# Скобки нужны: «not» сильнее «is», иначе клавиша дойдёт до mb.pressed и упадёт.
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		_zoom(0.88)
		get_viewport().set_input_as_handled()
	elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_zoom(1.0 / 0.88)
		get_viewport().set_input_as_handled()
	elif mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_MIDDLE:
		_pressing = true
		_press_button = mb.button_index
		_press_at = mb.position
		_moved = false
		_press_slot = -1
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_press_slot = _pick_slot(mb.position)
			if _press_slot >= 0 and _press_slot != _selected:
				_select(_press_slot, false)
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not _pressing:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not _moved and mm.position.distance_to(_press_at) < _DRAG_PX:
			return
		_moved = true
		if _press_button == MOUSE_BUTTON_MIDDLE:
			_pan(mm.relative)
		elif _press_button == MOUSE_BUTTON_LEFT and _press_slot < 0:
			_orbit(mm.relative)
		elif _press_button == MOUSE_BUTTON_LEFT and _press_slot < _slots.size():
			_yaw_slot(_slots[_press_slot], -mm.relative.x * 0.01)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed or mb.button_index != _press_button:
			return
		_end_press()
		get_viewport().set_input_as_handled()


func _end_press() -> void:
	var slot := _press_slot
	var moved := _moved
	var button := _press_button
	_pressing = false
	_press_slot = -1
	_moved = false
	if button != MOUSE_BUTTON_LEFT or not moved or slot < 0 or slot >= _slots.size():
		return
	_relayout()
	if _selected >= 0 and _selected < _slots.size():
		_focus(_slots[_selected], false)


func _pick_slot(screen: Vector2) -> int:
	var origin := _cam.project_ray_origin(screen)
	var dir := _cam.project_ray_normal(screen)
	var best := -1
	var best_t := INF
	for i in _slots.size():
		var bounds := _bounds(_slots[i].model)
		var ring := _bounds(_slots[i].mark)
		if bounds.ok and ring.ok:
			bounds.box = bounds.box.merge(ring.box)
		elif ring.ok:
			bounds = ring
		if not bounds.ok:
			continue
		var box := bounds.box
		box.position -= Vector3(0.12, 0.12, 0.12)
		box.size += Vector3(0.24, 0.24, 0.24)
		var dist := _ray_aabb(origin, dir, box)
		if dist < best_t:
			best_t = dist
			best = i
	return best


func _ray_aabb(origin: Vector3, dir: Vector3, box: AABB) -> float:
	var tmin := 0.0
	var tmax := 1.0e8
	var b0 := box.position
	var b1 := box.position + box.size
	for axis in 3:
		var origin_a: float = origin[axis]
		var dir_a: float = dir[axis]
		var lo: float = b0[axis]
		var hi: float = b1[axis]
		if absf(dir_a) < 0.0000001:
			if origin_a < lo or origin_a > hi:
				return INF
			continue
		var t1 := (lo - origin_a) / dir_a
		var t2 := (hi - origin_a) / dir_a
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		if t1 > tmin:
			tmin = t1
		if t2 < tmax:
			tmax = t2
		if tmin > tmax:
			return INF
	if tmax < 0.0:
		return INF
	return tmin


# ---------- интерфейс ----------

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Интерфейс"
	add_child(layer)
	var root := Control.new()
	root.name = "Корень"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	root.add_child(_build_left())
	root.add_child(_build_right())
	root.add_child(_build_hint())


func _build_left() -> PanelContainer:
	var panel := _dock(true)
	var box := _column(panel)
	_models_title = _label("Модели", 20, _INK)
	box.add_child(_models_title)
	_search = LineEdit.new()
	_search.placeholder_text = "поиск"
	_search.add_theme_font_size_override("font_size", 16)
	_search.add_theme_color_override("font_color", _INK)
	_search.add_theme_color_override("font_placeholder_color", _DIM)
	var field := _field_style()
	_search.add_theme_stylebox_override("normal", field)
	_search.add_theme_stylebox_override("focus", field)
	_search.text_changed.connect(_on_search)
	box.add_child(_search)
	_model_list = ItemList.new()
	_style_list(_model_list)
	_model_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_model_list.size_flags_stretch_ratio = 3.0
	_model_list.custom_minimum_size = Vector2(0, 200)
	_model_list.item_clicked.connect(_on_model_clicked)
	box.add_child(_model_list)
	box.add_child(_label("На сцене", 16, _DIM))
	_scene_list = ItemList.new()
	_style_list(_scene_list)
	_scene_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scene_list.size_flags_stretch_ratio = 1.2
	_scene_list.custom_minimum_size = Vector2(0, 120)
	_scene_list.item_selected.connect(_on_scene_selected)
	box.add_child(_scene_list)
	return panel


func _build_right() -> PanelContainer:
	var panel := _dock(false)
	var box := _column(panel)
	box.add_child(_label("Выбрано", 16, _DIM))
	_picked = _label("Ничего не выбрано", 18, _INK)
	_picked.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_picked)
	box.add_child(_label("Рысканье", 15, _DIM))
	_yaw_slider = HSlider.new()
	_yaw_slider.min_value = -180.0
	_yaw_slider.max_value = 180.0
	_yaw_slider.step = 1.0
	_yaw_slider.value = 0.0
	_yaw_value = _label("0°", 15, _INK)
	box.add_child(_slider_row(_yaw_slider, _yaw_value))
	_yaw_slider.value_changed.connect(_on_yaw_changed)
	box.add_child(_label("Масштаб", 15, _DIM))
	_scale_slider = HSlider.new()
	_scale_slider.min_value = 0.05
	_scale_slider.max_value = 8.0
	_scale_slider.step = 0.01
	_scale_slider.value = 1.0
	_scale_value = _label("×1.00", 15, _INK)
	box.add_child(_slider_row(_scale_slider, _scale_value))
	_scale_slider.value_changed.connect(_on_scale_changed)
	_remove = _action_button("Убрать")
	_remove.pressed.connect(_on_remove)
	box.add_child(_remove)
	box.add_child(HSeparator.new())
	box.add_child(_label("Свет", 16, _DIM))
	_btn_day = _action_button("День")
	_btn_dusk = _action_button("Закат")
	_btn_night = _action_button("Ночь")
	_btn_day.pressed.connect(_on_day)
	_btn_dusk.pressed.connect(_on_dusk)
	_btn_night.pressed.connect(_on_night)
	var lights := HBoxContainer.new()
	lights.add_theme_constant_override("separation", 6)
	_btn_day.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_dusk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_night.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lights.add_child(_btn_day)
	lights.add_child(_btn_dusk)
	lights.add_child(_btn_night)
	box.add_child(lights)
	box.add_child(HSeparator.new())
	box.add_child(_label("Анимации", 16, _DIM))
	_anim_list = ItemList.new()
	_style_list(_anim_list)
	_anim_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_anim_list.custom_minimum_size = Vector2(0, 140)
	_anim_list.item_activated.connect(_play_index)
	box.add_child(_anim_list)
	_anim_empty = _label("Нет анимаций", 15, _DIM)
	box.add_child(_anim_empty)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_play = _action_button("Играть")
	_stop = _action_button("Стоп")
	_play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play.pressed.connect(_on_play)
	_stop.pressed.connect(_on_stop)
	row.add_child(_play)
	row.add_child(_stop)
	box.add_child(row)
	_loop = CheckButton.new()
	_loop.text = "Зациклить"
	_loop.add_theme_font_size_override("font_size", 16)
	_loop.add_theme_color_override("font_color", _INK)
	_loop.toggled.connect(_on_loop_toggled)
	var playback := HBoxContainer.new()
	playback.add_child(_loop)
	_slow = CheckButton.new()
	_slow.text = "×0,35"
	_slow.tooltip_text = "Замедлить движение для проверки позы"
	_slow.toggled.connect(func(on: bool) -> void:
		if _playing_index >= 0:
			_anim_players[_playing_index].speed_scale = 0.35 if on else 1.0)
	playback.add_child(_slow)
	box.add_child(playback)
	return panel


func _build_hint() -> Label:
	var label := _label("Щелчок по списку ставит копию. По модели — выбор и рысканье, по пустому — обзор. Колесо — ближе и дальше, средняя — сдвиг.", 15, _INK)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.anchor_left = 0.0
	label.anchor_right = 1.0
	label.anchor_top = 1.0
	label.anchor_bottom = 1.0
	label.offset_left = 348.0
	label.offset_right = -348.0
	label.offset_top = -44.0
	label.offset_bottom = -8.0
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.02, 0.92))
	label.add_theme_constant_override("outline_size", 4)
	return label


func _fill_model_list(filter: String) -> void:
	_model_list.clear()
	var needle := filter.strip_edges().to_lower()
	for model_name: String in _model_names:
		if needle != "" and model_name.to_lower().find(needle) < 0:
			continue
		_model_list.add_item(model_name)
	if needle == "":
		_models_title.text = "Модели (%d)" % _model_names.size()
	else:
		_models_title.text = "Модели (%d из %d)" % [_model_list.item_count, _model_names.size()]


func _on_search(text: String) -> void:
	_fill_model_list(text)


func _on_model_clicked(index: int, _at: Vector2, button: int) -> void:
	if button != MOUSE_BUTTON_LEFT:
		return
	if index < 0 or index >= _model_list.item_count:
		return
	_add_model(_model_list.get_item_text(index))


func _on_scene_selected(index: int) -> void:
	if _block_ui:
		return
	_select(index, false)


func _on_yaw_changed(degrees: float) -> void:
	if _block_ui:
		return
	_yaw_value.text = "%d°" % int(round(degrees))
	if _selected < 0 or _selected >= _slots.size():
		return
	_slots[_selected].yaw = deg_to_rad(degrees)
	_relayout()
	_focus(_slots[_selected], false)


func _on_scale_changed(value: float) -> void:
	if _block_ui:
		return
	_scale_value.text = "×%.2f" % value
	if _selected < 0 or _selected >= _slots.size():
		return
	_slots[_selected].body_scale = value
	_relayout()
	_focus(_slots[_selected], false)


func _on_day() -> void:
	_set_light("day")


func _on_dusk() -> void:
	_set_light("dusk")


func _on_night() -> void:
	_set_light("night")


func _sync_ui() -> void:
	_block_ui = true
	var has := _selected >= 0 and _selected < _slots.size()
	_set_controls_enabled(has)
	if has:
		var slot: Slot = _slots[_selected]
		_picked.text = "%d. %s" % [_selected + 1, slot.model_name]
		_yaw_slider.value = rad_to_deg(slot.yaw)
		_scale_slider.value = slot.body_scale
		_yaw_value.text = "%d°" % int(round(rad_to_deg(slot.yaw)))
		_scale_value.text = "×%.2f" % slot.body_scale
	else:
		_picked.text = "Ничего не выбрано"
		_yaw_slider.value = 0.0
		_scale_slider.value = 1.0
		_yaw_value.text = "0°"
		_scale_value.text = "×1.00"
	_fill_scene_list()
	_block_ui = false


func _fill_scene_list() -> void:
	_scene_list.clear()
	for i in _slots.size():
		_scene_list.add_item("%d. %s" % [i + 1, _slots[i].model_name])
	if _selected >= 0 and _selected < _scene_list.item_count:
		_scene_list.select(_selected)
		_scene_list.ensure_current_is_visible()


func _set_controls_enabled(on: bool) -> void:
	_yaw_slider.editable = on
	_scale_slider.editable = on
	_remove.disabled = not on
	_loop.disabled = not on
	_stop.disabled = not on
	_play.disabled = not on


# ---------- анимации ----------

func _players_of(model: Node) -> Array[AnimationPlayer]:
	var out: Array[AnimationPlayer] = []
	if model is AnimationPlayer:
		out.append(model)
	var known: AnimationPlayer = Models.animation_player(model)
	if known != null and not out.has(known):
		out.append(known)
	for item in model.find_children("*", "AnimationPlayer", true, false):
		var player: AnimationPlayer = item as AnimationPlayer
		if player != null and not out.has(player):
			out.append(player)
	return out


func _keys_of(player: AnimationPlayer) -> PackedStringArray:
	var out := PackedStringArray()
	for anim_name in player.get_animation_list():
		var key := String(anim_name)
		# Свой предпросмотр не показываем рядом с клипами файла.
		if key.begins_with(_PREVIEW_LIB + "/"):
			continue
		out.append(key)
	return out


func _fill_anims(slot: Slot) -> void:
	_anim_list.clear()
	_anim_players.clear()
	_anim_keys.clear()
	_playing_index = -1
	var players: Array[AnimationPlayer] = _players_of(slot.model)
	var many := players.size() > 1
	for player: AnimationPlayer in players:
		for key: String in _keys_of(player):
			var label := key
			if many:
				label = "%s: %s" % [String(player.name), key]
			_anim_list.add_item(label)
			_anim_players.append(player)
			_anim_keys.append(key)
	var empty := _anim_list.item_count == 0
	_anim_list.visible = not empty
	_anim_empty.visible = empty
	_play.disabled = empty


func _clear_anims() -> void:
	_anim_list.clear()
	_anim_players.clear()
	_anim_keys.clear()
	_playing_index = -1
	_anim_list.visible = false
	_anim_empty.visible = true
	_play.disabled = true


func _on_play() -> void:
	var picked: PackedInt32Array = _anim_list.get_selected_items()
	if picked.is_empty():
		if _anim_list.item_count == 0:
			return
		_play_index(0)
	else:
		_play_index(int(picked[0]))


func _on_stop() -> void:
	_playing_index = -1
	if _selected < 0 or _selected >= _slots.size():
		return
	for player: AnimationPlayer in _players_of(_slots[_selected].model):
		# Кадр остаётся: так можно рассмотреть позу. «Играть» начинает клип сначала.
		player.stop(true)


func _on_loop_toggled(_on: bool) -> void:
	if _block_ui:
		return
	if _playing_index >= 0:
		_play_index(_playing_index)


## Копия клипа, а не сам ресурс файла: зацикливание не должно переписать
## общий idle/walk, который делят все экземпляры этой модели.
func _play_index(index: int) -> void:
	if index < 0 or index >= _anim_players.size():
		return
	var player: AnimationPlayer = _anim_players[index]
	var key: String = _anim_keys[index]
	var src: Animation = player.get_animation(key)
	if src == null and key.contains("/"):
		src = player.get_animation(key.get_file())
	if src == null:
		push_warning("Нет клипа: %s" % key)
		return
	var copy: Animation = src.duplicate() as Animation
	if copy == null:
		return
	copy.loop_mode = Animation.LOOP_LINEAR if _loop.button_pressed else Animation.LOOP_NONE
	if not player.has_animation_library(_PREVIEW_LIB):
		player.add_animation_library(_PREVIEW_LIB, AnimationLibrary.new())
	var lib: AnimationLibrary = player.get_animation_library(_PREVIEW_LIB)
	player.stop(true)
	if lib.has_animation(_PREVIEW_CLIP):
		lib.remove_animation(_PREVIEW_CLIP)
	lib.add_animation(_PREVIEW_CLIP, copy)
	if _selected >= 0 and _selected < _slots.size():
		for other: AnimationPlayer in _players_of(_slots[_selected].model):
			if other != player:
				other.stop(true)
		_equip_knight(_slots[_selected].model, key)
	player.speed_scale = 0.35 if _slow.button_pressed else 1.0
	player.play(_PREVIEW_LIB + "/" + _PREVIEW_CLIP)
	_playing_index = index
	_anim_list.select(index)


# ---------- оформление ----------

func _dock(left: bool) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _panel_style())
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_top = 12.0
	panel.offset_bottom = -52.0
	if left:
		panel.anchor_left = 0.0
		panel.anchor_right = 0.0
		panel.offset_left = 12.0
		panel.offset_right = 332.0
	else:
		panel.anchor_left = 1.0
		panel.anchor_right = 1.0
		panel.offset_left = -332.0
		panel.offset_right = -12.0
	return panel


func _column(panel: PanelContainer) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(box)
	return box


func _slider_row(slider: HSlider, value: Label) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.custom_minimum_size = Vector2(64, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(slider)
	row.add_child(value)
	return row


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _action_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 16)
	return button


func _style_list(list: ItemList) -> void:
	list.select_mode = ItemList.SELECT_SINGLE
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_font_size_override("font_size", 16)
	list.add_theme_color_override("font_color", _INK)
	list.add_theme_color_override("font_hovered_color", Color(1.0, 0.97, 0.88))
	list.add_theme_color_override("font_selected_color", Color(0.16, 0.12, 0.08))
	list.add_theme_stylebox_override("panel", _field_style())
	var selected := _button_style(true)
	list.add_theme_stylebox_override("selected", selected)
	list.add_theme_stylebox_override("selected_focus", selected)
	list.add_theme_stylebox_override("hovered", _button_style(false))
	list.add_theme_constant_override("v_separation", 2)


func _panel_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.07, 0.06, 0.05, 0.9)
	box.border_color = Color(0.46, 0.36, 0.24, 0.95)
	box.set_border_width_all(1)
	box.set_corner_radius_all(8)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	return box


func _field_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.11, 0.1, 0.09, 0.96)
	box.border_color = Color(0.36, 0.3, 0.22, 0.9)
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	box.content_margin_left = 6
	box.content_margin_right = 6
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box


func _button_style(active: bool) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	if active:
		box.bg_color = Color(0.46, 0.32, 0.16, 0.98)
		box.border_color = Color(0.86, 0.68, 0.38)
	else:
		box.bg_color = Color(0.16, 0.14, 0.12, 0.98)
		box.border_color = Color(0.42, 0.34, 0.24)
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box


func _paint_button(button: Button, active: bool) -> void:
	var style := _button_style(active)
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("hover", style)
	button.add_theme_stylebox_override("pressed", style)
	button.add_theme_stylebox_override("focus", style)
	var color := _INK
	if active:
		color = Color(1.0, 0.95, 0.82)
	button.add_theme_color_override("font_color", color)
	button.add_theme_color_override("font_hover_color", color)
	button.add_theme_color_override("font_pressed_color", color)
	button.add_theme_font_size_override("font_size", 16)
