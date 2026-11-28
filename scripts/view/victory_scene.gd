class_name VictoryScene
extends TitleScene
## Рассвет после осады: замок цел, свои торжествуют у ворот, на поле — обломки.
## Партию не ведёт. Земля, фигуры, огонь и небо — те же куски, что у меню.

signal menu_pressed

## Двое игроков: на переднем плане оба героя. Ключ victory оставляет одного.
var duo := false

var _cheers: Array = []
var _flee: Array = []


func _scene_seed() -> int:
	return 51017


func _torch_night() -> float:
	return 0.4


func _castle_clear(x: float, z: float) -> bool:
	return absf(x) < 16.0 and z > 11.5 and z < 32.0


func _compose() -> void:
	# Тёплое низкое солнце, чистое небо, дымка у земли. Меню эти числа не трогает.
	# Небо синее, горизонт тёплый. Солнце спереди и низко: лица не в тени замка.
	_DUSK = 0.58
	_NIGHT = 0.0
	_SUN_ROT = Vector3(-20.0, 175.0, 0.0)
	_SUN_MUL = 1.65
	_AMBIENT = 0.78
	_FOG_DENSITY = 0.00085
	_FOG_AERIAL = 0.16
	_FOG_SKY = 0.04
	_FOG_HEIGHT = 1.2
	_FOG_HEIGHT_DENSITY = 0.02
	_CAM_AT = Vector3(-0.15, 1.22, -3.55)
	_CAM_LOOK = Vector3(0.15, 1.5, 3.2)
	_CAM_FOV = 48.0
	_build_atmosphere()
	_road = PackedVector2Array([
		Vector2(0.0, 12.6),
		Vector2(0.1, 6.5),
		Vector2(-0.15, 1.5),
		Vector2(0.25, -2.0),
		Vector2(-0.6, -8.0),
	])
	_build_ground(false)
	_build_castle()
	_build_parade()
	_build_debris()
	_build_wreck()
	_build_flight()
	_build_far()
	_build_lawn()
	_build_ui()


func _drift_camera() -> void:
	# Вдоль строя и чуть назад: герой остаётся крупным, шеренга медленно проезжает.
	var along := sin(_time * 0.07) * 0.32
	var back := minf(_time * 0.05, 0.4)
	_cam.position = _CAM_AT + Vector3(along, sin(_time * 0.05) * 0.05, back)
	_cam.look_at(_CAM_LOOK + Vector3(along * 0.4, 0.0, 0.0), Vector3.UP)


func _tick_extra(dt: float) -> void:
	_tick_cheers()
	for item in _flee:
		var rec: Dictionary = item
		var view: UnitView = rec["view"]
		var dir: Vector3 = rec["dir"]
		var pos := view.position + dir * float(rec["speed"]) * dt
		view.follow(pos, float(rec["yaw"]), true, dt)


# ---------- замок и люди ----------

func _build_castle() -> void:
	var pivot := Node3D.new()
	pivot.name = "Castle"
	pivot.position = Vector3(0.0, 0.0, 14.2)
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


## Герой крупно, шеренга за ним. Фигур 17, с красным героем 18 — потолок меню 40.
func _build_parade() -> void:
	# У замаха меча рука идёт поперёк груди. Над головой оружие в кадре 9 ролика work.
	# Почти анфас, чуть вправо: с этого ракурса клинок читается над головой, а не в камеру.
	var blue_at := Vector3(0.0, 0.0, 0.0)
	var blue_yaw := 0.36
	var lead_at := Vector3(1.55, 0.0, 0.95)
	if duo:
		blue_at = Vector3(0.62, 0.0, 0.0)
		blue_yaw = 0.08
		lead_at = Vector3(1.95, 0.0, 1.25)
		var red := _man("hero_red", Vector3(-0.68, 0.0, 0.08), -0.08)
		# Удар кирки красной — кадр 40 из 75, не 9 из 22 как у синего.
		_cheer(red, "work", 75.0, 40.0, 8.4, 0.4)
	var blue := _man("hero_blue", blue_at, blue_yaw)
	_cheer(blue, "work", 22.0, 9.0, 9.0, 0.0)
	var lead := _man("commander", lead_at, 1.35)
	_cheer(lead, "attack", 18.0, 4.0, 6.2, 5.6)
	var swords: Array[Vector3] = [
		Vector3(-1.85, 0.0, 3.45),
		Vector3(-0.75, 0.0, 3.65),
		Vector3(0.3, 0.0, 3.55),
		Vector3(1.35, 0.0, 3.7),
		Vector3(2.2, 0.0, 3.4),
	]
	var syaw: Array[float] = [0.2, -0.08, 0.12, -0.15, 0.22]
	var sphase: Array[float] = [0.0, 0.9, 1.6, 2.5, 3.2]
	for i in swords.size():
		_cheer(_man("swordsman", swords[i], syaw[i]), "attack", 18.0, 4.0, 4.0, sphase[i])
	var archers: Array[Vector3] = [Vector3(-1.2, 0.0, 4.7), Vector3(0.4, 0.0, 4.85), Vector3(1.75, 0.0, 4.6)]
	var ayaw: Array[float] = [0.1, -0.06, 0.14]
	var aphase: Array[float] = [0.0, 1.8, 2.6]
	for i in archers.size():
		_cheer(_man("archer", archers[i], ayaw[i]), "attack", 24.0, 12.0, 4.8, aphase[i])
	var hands: Array[Vector3] = [Vector3(-2.15, 0.0, 2.35), Vector3(2.35, 0.0, 2.45), Vector3(-1.9, 0.0, 4.15)]
	var wyaw: Array[float] = [0.28, -0.22, 0.1]
	var wphase: Array[float] = [0.0, 1.1, 2.3]
	for i in hands.size():
		_cheer(_man("worker", hands[i], wyaw[i]), "work", 22.0, 9.0, 3.4, wphase[i])


func _man(kind: String, at: Vector3, yaw: float) -> UnitView:
	var h := 1.9
	if kind != "hero_blue" and kind != "hero_red":
		var spec: Dictionary = Defs.SOLDIERS[kind]
		h = float(spec["h"])
	_keep(Vector2(at.x, at.z))
	return _actor(kind, at, yaw, h, "", {}, false, false, false)


## Кадр удара, на котором оружие вверху. Длина ролика в секундах — из самого клипа.
func _cheer(view: UnitView, anim: String, frames: float, peak_frame: float, period: float, phase: float) -> void:
	_cheers.append({
		"view": view,
		"anim": anim,
		"peak": peak_frame / frames,
		"period": period,
		"phase": phase,
	})


func _tick_cheers() -> void:
	for item in _cheers:
		var rec: Dictionary = item
		var period := float(rec["period"])
		var u := fposmod(_time + float(rec["phase"]), period) / period
		var peak := float(rec["peak"])
		var pose := peak
		if u < 0.42:
			pose = peak * (u / 0.42)
		elif u >= 0.80:
			pose = lerpf(peak, 0.96, (u - 0.80) / 0.20)
		_hold(rec["view"], String(rec["anim"]), pose)


func _hold(view: UnitView, anim: String, frac: float) -> void:
	if view.player == null or not view.player.has_animation(anim):
		return
	if String(view.get_meta("cheer", "")) != anim:
		view.act(anim)
		view.set_meta("cheer", anim)
	var length := view.player.get_animation(anim).length
	if length <= 0.001:
		return
	view.player.seek(clampf(frac, 0.0, 0.96) * length, true)
	view.player.pause()


func _build_debris() -> void:
	var flag := _prop("banner_red", Vector3(1.15, 0.05, 1.35), 0.35)
	flag.rotation.x = 1.5
	flag.scale = Vector3(0.55, 0.55, 0.55)
	_keep(Vector2(1.15, 1.35))
	_drop("arrow", Vector3(0.72, 0.0, 0.42), 0.9, 0.08)
	_drop("arrow", Vector3(0.95, 0.0, 0.62), 1.7, 0.02)
	_drop("bolt", Vector3(-0.62, 0.0, 0.48), 2.2, 0.1)
	_drop("bolt", Vector3(-0.4, 0.0, 0.7), 0.4, 0.16)


func _drop(model: String, at: Vector3, yaw: float, tilt: float) -> void:
	var node := _prop(model, at, yaw)
	node.rotation.x = tilt
	node.position.y = 0.04
	_keep(Vector2(at.x, at.z))


func _build_wreck() -> void:
	var tower := _prop("siege_tower", Vector3(-5.6, 0.0, 8.4), 2.2)
	tower.rotation.z = 1.05
	tower.rotation.x = 0.2
	_pad(Vector2(-5.6, 8.4), 2.6)
	_prop("wall_rubble", Vector3(-4.2, 0.0, 7.4), 0.6)
	_prop("wall_rubble", Vector3(-6.8, 0.0, 9.2), 1.7, null, 1.1)
	var ram := _prop("ram", Vector3(5.4, 0.0, 7.6), -0.55)
	ram.rotation.z = -1.1
	_pad(Vector2(5.4, 7.6), 2.0)
	_prop("tent", Vector3(-6.6, 0.0, 9.6), 0.4)
	_prop("tent", Vector3(-4.4, 0.0, 10.4), -0.7)
	_prop("tent", Vector3(6.4, 0.0, 9.8), 1.1)
	_prop("tent", Vector3(7.6, 0.0, 11.2), -0.3)
	var tents: Array[Vector2] = [Vector2(-6.6, 9.6), Vector2(-4.4, 10.4), Vector2(6.4, 9.8), Vector2(7.6, 11.2)]
	for spot in tents:
		_keep(spot)
	_campfire(Vector3(-6.0, 0.0, 9.0), 0.7, 0.7)
	_smoke(Vector3(-2.4, 3.1, 6.4))
	_smoke(Vector3(3.4, 2.5, 5.8))


func _pad(at: Vector2, radius: float) -> void:
	var step := 0.9
	var n := int(ceil(radius / step))
	for iz in range(-n, n + 1):
		for ix in range(-n, n + 1):
			var p := at + Vector2(float(ix) * step, float(iz) * step)
			if p.distance_to(at) <= radius:
				_keep(p)


## Спиной к замку, к пятой секунде — уже вдали, мелкие.
func _build_flight() -> void:
	# На открытой траве сбоку от строя: на луче сквозь своих их не было видно.
	_flee_from("goblin", Vector3(2.55, 0.0, 1.2), 1.7)
	_flee_from("orc", Vector3(3.25, 0.0, 2.15), 1.55)
	_flee_from("goblin", Vector3(-2.45, 0.0, 1.15), 1.65)
	_flee_from("orc", Vector3(-3.2, 0.0, 2.05), 1.5)


func _flee_from(kind: String, photo: Vector3, speed: float) -> void:
	# Вбок и чуть к полю: спина остаётся к замку, а с камеры видно, что уходят, а не бегут в кадр.
	var side := 1.0 if photo.x >= 0.0 else -1.0
	var away := Vector3(side * 0.92, 0.0, -0.38).normalized()
	var start := photo - away * speed * 5.0
	start.y = 0.0
	var spec: Dictionary = Defs.ENEMIES[kind]
	var yaw := atan2(-away.x, -away.z)
	var view := _actor(kind, start, yaw, float(spec["h"]), "", {}, false, false, false)
	view.set_meta("march", true)
	view.walk_speed = 1.45
	_keep(Vector2(start.x, start.z))
	_flee.append({"view": view, "dir": away, "yaw": yaw, "speed": speed})


func _build_far() -> void:
	var line: Array[Vector3] = [
		Vector3(-28.0, 0.0, 36.0), Vector3(-20.0, 0.0, 40.0), Vector3(-12.0, 0.0, 43.0),
		Vector3(-4.0, 0.0, 45.0), Vector3(4.0, 0.0, 44.0), Vector3(12.0, 0.0, 42.0),
		Vector3(20.0, 0.0, 39.0), Vector3(28.0, 0.0, 36.0), Vector3(-24.0, 0.0, 32.0),
		Vector3(24.0, 0.0, 33.0), Vector3(-16.0, 0.0, 38.0), Vector3(16.0, 0.0, 37.0),
		Vector3(0.0, 0.0, 47.0), Vector3(-8.0, 0.0, 40.0), Vector3(8.0, 0.0, 41.0),
	]
	var kinds: Array[String] = ["tree_pine_a", "tree_oak_a", "tree_pine_b", "tree_oak_b"]
	for i in line.size():
		_prop(kinds[i % kinds.size()], line[i], float(i) * 0.7, null, 1.15, false)
	_prop("cliff_a", Vector3(-30.0, 0.0, 34.0), 0.4, null, 2.0, false)
	_prop("cliff_a", Vector3(32.0, 0.0, 33.0), -0.5, null, 1.9, false)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var wrap := VBoxContainer.new()
	wrap.set_anchors_preset(Control.PRESET_CENTER_TOP)
	wrap.offset_left = -340.0
	wrap.offset_right = 340.0
	wrap.offset_top = 22.0
	wrap.offset_bottom = 250.0
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(wrap)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.045, 0.03, 0.32)
	style.set_corner_radius_all(12)
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 10
	style.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", style)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	wrap.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(box)
	var title := Label.new()
	title.text = "ПОБЕДА"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 76)
	title.add_theme_color_override("font_color", Color(1.0, 0.94, 0.76))
	_outline(title, 12)
	box.add_child(title)
	var sub := Label.new()
	sub.text = "Все %d ночей позади. Камень души цел." % Defs.NIGHTS
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 22)
	sub.add_theme_color_override("font_color", Color(0.96, 0.91, 0.8))
	_outline(sub, 6)
	box.add_child(sub)
	var button := Button.new()
	button.text = "В меню"
	button.custom_minimum_size = Vector2(220, 46)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 22)
	button.pressed.connect(func() -> void: menu_pressed.emit())
	box.add_child(button)


func _outline(label: Label, size: int) -> void:
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.02, 0.92))
	label.add_theme_constant_override("outline_size", size)
