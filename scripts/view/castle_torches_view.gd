class_name CastleTorchesView
extends Node3D
## Работяги зажигают чаши и настенные держатели. В заставке свой цикл огней.

class Hearth extends Node3D:
	var light := OmniLight3D.new()
	var flames: Array[CPUParticles3D] = []
	var phase := 0.0
	var rate := 0.0
	var heat := 0.0
	var distance := 0.0
	var selected := false

var st: GameState
var _fog: FogView
var _slots: Array[Hearth] = []
var _lit: Array[Hearth] = []
var _pick_left := 0.0
var _shelf_mesh := BoxMesh.new()


func build(p_state: GameState, fog: FogView) -> void:
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.24, 0.18, 0.14)
	iron.metallic = 0.45
	_shelf_mesh.size = Vector3(0.64, 0.12, 1.08)
	_shelf_mesh.material = iron
	st = p_state
	_fog = fog
	_slots.resize(st.torch_lit.size())
	sync()


## Ставим на кладку железную полку. Верхняя выходит во двор из-под крыши
## второго яруса, нижняя выступает наружу. Ось +Z смотрит от стены к чаше.
func _shelf(h: Hearth, mount: GameState.TorchMount) -> void:
	var dir := st._wall_inward(mount.wall) * (-1.0 if mount.outside else 1.0)
	h.rotation.y = atan2(dir.x, dir.z)
	var shelf := MeshInstance3D.new()
	shelf.mesh = _shelf_mesh
	shelf.position = Vector3(0.0, -0.06, -0.24)
	shelf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	h.add_child(shelf)


func _make(i: int) -> Hearth:
	var h := Hearth.new()
	var mount := st.torch_mounts[i]
	var size := 1.0 if mount == null else 0.78
	if mount != null:
		_shelf(h, mount)
	var bowl := Models.make("brazier")
	bowl.scale = Vector3.ONE * size
	for mesh: MeshInstance3D in bowl.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	h.add_child(bowl)
	h.phase = fmod(float(i) * 2.39996, TAU)
	h.rate = 3.2 + 1.6 * sin(float(i) * 7.13)
	for flame: CPUParticles3D in UnitView.make_flames():
		flame.local_coords = true
		flame.position.y = 1.16 * size
		flame.scale = Vector3.ONE * size
		h.add_child(flame)
		h.flames.append(flame)
	h.light.position = Vector3(0.0, 1.55 * size, 0.25 if mount != null else 0.0)
	h.light.light_color = Color(1.0, 0.56 + 0.04 * sin(h.phase), 0.22)
	h.light.omni_range = 7.5 if mount == null else 6.8
	h.light.omni_attenuation = 1.22
	h.light.light_specular = 0.25
	h.light.shadow_enabled = false
	h.light.light_energy = 0.0
	h.add_child(h.light)
	h.visible = false
	add_child(h)
	_slots[i] = h
	return h


## Кладка могла вырасти или исчезнуть, а земля под чашей — просесть от взрыва.
func sync() -> void:
	for i in st.torch_lit.size():
		var h := _slots[i]
		var on := st.torch_lit[i] != 0 and st.torch_slot_open(i)
		if on:
			var at := st.torch_pos(i)
			on = _fog.known(at.x, at.z)
			if on:
				if h == null:
					h = _make(i)
				h.position = at
		if h == null or h.visible == on:
			continue
		h.visible = on
		h.heat = 0.0
		h.light.light_energy = 0.0
		for flame in h.flames:
			flame.emitting = on
			if on:
				flame.restart()
		if on:
			_lit.append(h)
		else:
			_lit.erase(h)
		_pick_left = 0.0


## На низком оставляем сами огни, но камень освещают только ближайшие к центру кадра.
func _pick_lights() -> void:
	var limit := GfxSettings.night_lights()
	if limit >= 0:
		var cam := get_viewport().get_camera_3d()
		var focus := cam.global_position - cam.global_basis.z * (cam.global_position.y / maxf(cam.global_basis.z.y, 0.01))
		for h in _lit:
			h.distance = h.position.distance_squared_to(focus)
		_lit.sort_custom(func(a: Hearth, b: Hearth) -> bool: return a.distance < b.distance)
	for i in _lit.size():
		_lit[i].selected = limit < 0 or i < limit


func _process(dt: float) -> void:
	if _lit.is_empty():
		return
	_pick_left -= dt
	if _pick_left <= 0.0:
		_pick_lights()
		_pick_left = 0.25
	for h in _lit:
		h.phase += dt * h.rate
		var t := h.phase
		# Медленный порыв, быстрые языки и мелкая дрожь отражаются на камне вместе.
		var gust := 0.19 * sin(t) + 0.11 * sin(2.73 * t + sin(t)) + 0.065 * sin(5.41 * t)
		h.flames[0].scale.y = 1.35 + gust * 1.6
		h.flames[0].rotation.z = 0.21 * sin(1.73 * t)
		h.light.visible = h.selected
		if not h.selected:
			h.heat = 0.0
			continue
		h.heat = move_toward(h.heat, 1.0, dt * 4.0)
		h.light.light_energy = 1.65 * UnitView.night * h.heat * (1.0 + gust)
