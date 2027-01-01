extends UnitView
## Солнце Орды. Крыло складывается в запястье, длинные рулевые перья
## движутся следом за корпусом. Геометрия общая у всех птиц.

const Cart := preload("res://scripts/view/cart_view.gd")
const COAL := Color("#471630")
const RED := Color("#ca2140")
const FIRE := Color("#ff5a18")
const AMBER := Color("#ffad19")
const SUN := Color("#fff184")
const IVORY := Color("#ffffda")
static var _parts: Dictionary[String, ArrayMesh] = {}
static var _plumage: StandardMaterial3D

var _bird := Node3D.new()
var _egg := Node3D.new()
var _nest: MeshInstance3D
var _head: MeshInstance3D
var _cap: MeshInstance3D
var _wings: Array[MeshInstance3D] = []
var _tips: Array[MeshInstance3D] = []
var _tail: Array[MeshInstance3D] = []
var _label := Label3D.new()
const MAX_EMBERS := 60
var _coals := MultiMeshInstance3D.new()
var _points := PackedVector3Array()
var _speed := PackedVector3Array()
var _drops := 0.0
var _clock := 0.0
var _claw := 0.0
var _seq := -1


static func prime() -> void:
	for key in ["body", "head", "wing", "tip", "tail", "shell", "cap", "nest"]:
		if not _parts.has(key):
			_parts[key] = _bake(key)


func _init(in_shell := false) -> void:
	model = Node3D.new()
	model.add_child(_bird)
	model.add_child(_egg)
	_part("body", _bird, Vector3.ZERO)
	_head = _part("head", _bird, Vector3(0, 0.38, -0.71))
	for i in 2:
		var side := -1 if i == 0 else 1
		var mirror := Node3D.new()
		_bird.add_child(mirror)
		mirror.scale.x = side
		var arm := _part("wing", mirror, Vector3(0.32, 0.21, -0.43))
		_wings.append(arm)
		_tips.append(_part("tip", arm, Vector3(1.7, 0.23, -0.29)))
	for i in range(-2, 3):
		var plume := _part("tail", _bird, Vector3(i * 0.135, 0.02, 0.64))
		plume.scale.z = 1.0 - absf(i) * 0.19
		_tail.append(plume)
	_nest = _part("nest", model, Vector3.ZERO)
	_nest.visible = in_shell
	_egg.position.y = 0.16
	_part("shell", _egg, Vector3.ZERO)
	_cap = _part("cap", _egg, Vector3.ZERO)
	_egg.visible = in_shell
	_bird.visible = not in_shell
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# За зубцами остаются только подсказка и силуэт уже замеченного яйца.
	_label.no_depth_test = true
	_label.font_size = 38
	_label.pixel_size = 0.012
	_label.outline_size = 11
	_label.modulate = Color("#ffda86")
	_label.position.y = 3.3
	_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_label.hide()
	add_child(_label)
	_coals.top_level = true
	_coals.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = MAX_EMBERS
	mm.visible_instance_count = 0
	mm.mesh = _spark()
	_coals.multimesh = mm
	add_child(_coals)


func _part(key: String, owner_node: Node3D, at: Vector3) -> MeshInstance3D:
	if not _parts.has(key):
		_parts[key] = _bake(key)
	var piece := MeshInstance3D.new()
	piece.mesh = _parts[key]
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	piece.position = at
	owner_node.add_child(piece)
	return piece


## В ночном свете жар идёт из оперения. Затенённую сторону пера
## рисуем тёмно-красной в самой вершине, чтобы сохранить рисунок.
static func _bake(key: String) -> ArrayMesh:
	if _plumage == null:
		_plumage = StandardMaterial3D.new()
		_plumage.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_plumage.vertex_color_use_as_albedo = true
		_plumage.cull_mode = BaseMaterial3D.CULL_DISABLED
	var parts := SurfaceTool.new()
	parts.begin(Mesh.PRIMITIVE_TRIANGLES)
	parts.set_material(_plumage)
	match key:
		"wing", "tip":
			_fan(parts, key == "tip")
		"head":
			_crown(parts)
		"body":
			_body_plumes(parts)
		"tail":
			_quill(parts, Vector3.ZERO, Vector3(0, -0.45, 4.24), 0.32, RED, FIRE, 0.42)
			_quill(parts, Vector3(0, 0.10, 0.1), Vector3(0, -0.26, 3.74), 0.17, AMBER, RED, 0.42)
			_quill(parts, Vector3(0, 0.16, 0.1), Vector3(0, -0.22, 3.19), 0.062, IVORY, AMBER, 0.36)
		"nest":
			# Перья уложены по касательной. Внутренние угли просвечивают между концами.
			for i in 18:
				var a := TAU * i / 18
				var side := Vector3(cos(a), 0, sin(a))
				var along := Vector3(-side.z, 0, side.x)
				var base := side * 0.68 + Vector3.UP * 0.15
				var tip := side * 1.04 + along * 0.89 + Vector3.UP * (0.31 + 0.16 * (i % 3))
				_quill(parts, base - along * 0.57, tip, 0.27, COAL, RED, -0.08)
				_quill(parts, base + Vector3.UP * 0.13 - along * 0.48, tip + Vector3.UP * 0.09, 0.12, FIRE, SUN if i % 3 == 0 else AMBER, -0.05)
		"cap", "shell":
			_shell(parts, key == "cap")
	parts.index()
	return parts.commit()


static func _orb(s: SurfaceTool, at: Vector3, radii: Vector3, tint: Color, tilt := 0.0) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 12
	sphere.rings = 7
	var basis0 := Basis(Vector3.RIGHT, tilt) * Basis.from_scale(radii)
	Cart._stamp(s, sphere, Transform3D(basis0, at), tint.srgb_to_linear())


static func _vertex(s: SurfaceTool, v: Vector3, tint: Color) -> void:
	s.set_normal(Vector3.UP)
	s.set_color(tint.srgb_to_linear())
	s.add_vertex(v)


## Две выпуклые половины и светлый стержень на сгибе.
static func _quill(s: SurfaceTool, start: Vector3, tip: Vector3, width: float,
		root: Color, end: Color, curve: float, side := Vector3.ZERO) -> void:
	var edge := side if side != Vector3.ZERO else Vector3.UP.cross(tip - start).normalized()
	var last := PackedVector3Array()
	var previous := root
	for i in 7:
		var t := i / 6.0
		var radius := width * pow(sin(PI * t) + 0.001, 0.65) * (1.3 - t * 0.58)
		var p := start.lerp(tip, t) + Vector3.UP * sin(t * PI) * curve
		var row := PackedVector3Array([p - edge * radius, p + Vector3.UP * radius * 0.44, p + edge * radius])
		var tint := root.lerp(end, t * t)
		if i > 0:
			for j in 2:
				var shade := 0.81 if j == 0 else 1.0
				var a := previous * shade
				var b := tint * shade
				_vertex(s, last[j], a)
				_vertex(s, last[j + 1], a.lightened(0.09))
				_vertex(s, row[j], b)
				_vertex(s, row[j], b)
				_vertex(s, last[j + 1], a.lightened(0.09))
				_vertex(s, row[j + 1], b.lightened(0.09))
		last = row
		previous = tint


static func _fan(s: SurfaceTool, tip: bool) -> void:
	# Маховые длиннее у переднего края. Кроющие ложатся в два ряда.
	for i in 9:
		var t := i / 8.0
		var root := Vector3(0.06 + t * 0.8, 0, 0.15) if tip else Vector3(1.63 - t * 1.61, 0.22 * (1.0 - t), -0.24 + t * 0.25)
		var end := Vector3(2.98 - t * t * 2.57, 0.38 - t * 0.51, 0.14 + sin(1.47 * t) * 1.84) if tip else Vector3(2.2 - t * 1.79, -0.07, 1.69 - t * 0.07)
		var warm := FIRE if i % 2 else RED
		_quill(s, root, end, 0.29, AMBER, warm, 0.07)
		_quill(s, root + Vector3.UP * 0.05, root.lerp(end, 0.75) + Vector3.UP * 0.065, 0.247, FIRE, AMBER, 0.145)
		_quill(s, root + Vector3.UP * 0.14, root.lerp(end, 0.45) + Vector3.UP * 0.14, 0.201, SUN, FIRE, 0.123)
	var front := Vector3(1.72, 0.25, -0.29)
	_quill(s, Vector3(-0.08, 0.09, 0.08), Vector3(2.52, 0.35, 0.4) if tip else front, 0.34, IVORY, AMBER, 0.13)


static func _body_plumes(s: SurfaceTool) -> void:
	_orb(s, Vector3.ZERO, Vector3(0.55, 0.54, 1.12), FIRE, 0.17)
	_orb(s, Vector3(0, 0.24, -0.56), Vector3(0.53, 0.52, 0.69), AMBER, 0.38)
	for j in range(-2, 3):
		var x := j * 0.151
		_quill(s, Vector3(x, 0.59 - absf(x), -0.61), Vector3(x * 1.7, 0.25, 1.6 - absf(x)), 0.24, SUN, RED, 0.22)
	for sign_x in [-1.0, 1.0]:
		var root := Vector3(0.24 * sign_x, -0.28, 0.1)
		_orb(s, root, Vector3(0.2, 0.24, 0.41), RED, -0.3)
		for i in 3:
			var claw := root + Vector3((i - 1) * 0.117, -0.08, -0.06)
			_quill(s, claw, claw + Vector3((i - 1) * 0.04, -0.33, -0.46), 0.057, AMBER, COAL, -0.09)


static func _crown(s: SurfaceTool) -> void:
	_orb(s, Vector3(0, 0.18, -0.24), Vector3(0.39, 0.4, 0.5), SUN)
	# Крючок клюва, тёмная маска и узкие глаза.
	_orb(s, Vector3(0, 0.14, -0.75), Vector3(0.19, 0.14, 0.32), AMBER, -0.25)
	_orb(s, Vector3(0, 0.02, -1.0), Vector3(0.09, 0.16, 0.102), COAL, 0.3)
	for side in [-1, 1]:
		_orb(s, Vector3(side * 0.282, 0.235, -0.48), Vector3(0.11, 0.112, 0.29), COAL, 0.37)
		_orb(s, Vector3(side * 0.352, 0.24, -0.53), Vector3(0.069, 0.066, 0.104), IVORY, 0.37)
	for j in range(-2, 3):
		var start := Vector3(j * 0.11, 0.46 - absf(j) * 0.055, -0.54)
		var end := Vector3(j * 0.27, 1.24 - absf(j) * 0.37, 0.66)
		_quill(s, start, end, 0.135, FIRE, RED, 0.23)
		_quill(s, start + Vector3.UP * 0.035, start.lerp(end, 0.85) + Vector3.UP * 0.07, 0.057, IVORY, AMBER, 0.21)


static func _shell(s: SurfaceTool, cap: bool) -> void:
	# Зубцы двух половин расходятся вдоль раскалённой трещины.
	var tone := [FIRE, RED, FIRE, AMBER, SUN, IVORY, AMBER, FIRE, RED, SUN]
	var rings := [0.05, 0.22, 0.54, 0.85, 1.09, 1.16, 1.24, 1.47, 1.72, 1.91]
	var radii := [0.15, 0.49, 0.7, 0.745, 0.727, 0.712, 0.689, 0.592, 0.43, 0.001]
	var last := PackedVector3Array()
	for i in range(5 if cap else 0, 10 if cap else 6):
		var row := PackedVector3Array()
		for j in 18:
			var a := TAU * j / 18
			var y := float(rings[i])
			if i in [4, 5, 6]:
				y += 0.106 if j % 2 else -0.106
			row.append(Vector3(cos(a) * float(radii[i]), y, sin(a) * float(radii[i])))
		if not last.is_empty():
			for j in 18:
				var n := (j + 1) % 18
				var shade := 0.22 * (1.0 - cos(TAU * j / 18 - 0.65))
				var a: Color = tone[i - 1].darkened(shade)
				var b: Color = tone[i].darkened(shade)
				if j % 2 == 1:
					a = a.darkened(0.14)
					b = b.darkened(0.14)
				_vertex(s, last[j], a)
				_vertex(s, last[n], a)
				_vertex(s, row[j], b)
				_vertex(s, row[j], b)
				_vertex(s, last[n], a)
				_vertex(s, row[n], b)
		last = row
	if not cap:
		_orb(s, Vector3(0, 0.96, 0), Vector3(0.68, 0.36, 0.68), IVORY)


func animate(st: GameState, e: GameState.Enemy, fog: FogView, dt: float, hints: bool) -> void:
	if _seq < 0:
		_clock = (e.id % 91) * 0.096
	elif _seq != e.act_seq:
		_claw = float(Defs.ENEMIES.phoenix.alen)
	_seq = e.act_seq
	_clock += dt
	_claw = maxf(0.0, _claw - dt)
	var egg := e.egg_time > 0.0 and e.egg_time <= Defs.PHOENIX_HATCH
	var falling := e.egg_time > Defs.PHOENIX_HATCH
	var hatch := 1.0 - smoothstep(0.0, 0.7, e.egg_time) if egg else 0.0
	_nest.visible = egg
	_egg.visible = egg
	_bird.visible = not egg or hatch > 0.0
	if _label.visible != (egg and hints):
		_label.visible = egg and hints
		var tint := Color(1.0, 0.48, 0.08, 0.68) if _label.visible else Color.TRANSPARENT
		for piece: MeshInstance3D in _egg.get_children():
			piece.set_instance_shader_parameter("xray", tint.lightened(0.55) if piece == _cap else tint)
	_bar.position.y = 2.66 if egg else 3.65
	if egg:
		_label.text = "Разбейте яйцо · %d с" % ceili(e.egg_time)
		_egg.rotation.z = sin(_clock * 19.0) * lerpf(0.023, 0.21, 1.0 - smoothstep(0, 3, e.egg_time))
		_egg.scale.y = 1.0 - 0.06 * sin(_clock * 7)
		_cap.position.y = 0.025 + hatch * 0.84
		_cap.rotation.x = hatch * 1.1
		_cap.scale = Vector3.ONE * maxf(0.001, 1.0 - hatch)
	if _light != null:
		_light.position.y = 1.28 if egg else maxf(-2.5, 1.8 - e.lift)
		_light.omni_range = 7.2 if egg else float(Defs.ENEMIES.phoenix.light.range)
		_light_night = 2.25 if egg else float(Defs.ENEMIES.phoenix.light.night)
	_embers(st, fog, dt, not egg and not falling)
	if not _bird.visible:
		return
	var beat := _clock * 7.4
	var claw := sin(PI * _claw / float(Defs.ENEMIES.phoenix.alen))
	var fall := 1.0 - (e.egg_time - Defs.PHOENIX_HATCH) / Defs.PHOENIX_FALL if falling else 0.0
	var spread := (1.0 - fall * 0.78) if not egg else maxf(0.01, hatch)
	_bird.scale = Vector3.ONE * spread
	_bird.position.y = 0.88 - 0.18 * sin(beat - 0.3) - 0.29 * claw
	_bird.rotation.x = -0.42 * claw - 0.77 * fall
	_bird.rotation.z = fall * 1.1
	_head.rotation.x = -0.40 * claw + 0.095 * cos(beat)
	for i in 2:
		_wings[i].rotation.z = 0.15 + 0.52 * sin(beat) + 0.42 * claw + 0.85 * fall
		_tips[i].rotation.z = -0.18 + 0.66 * sin(beat - 1.47) - 0.35 * claw
		_tips[i].rotation.y = -0.14 * sin(beat - 0.8) - 0.67 * fall
	for i in _tail.size():
		var sway := beat * 0.68 - i * 0.73
		_tail[i].rotation.x = 0.13 * cos(sway) + 0.23 * claw
		_tail[i].rotation.y = 0.169 * (i - 2) + 0.082 * sin(sway)
		_tail[i].rotation.z = 0.11 * (i - 2) + sin(sway) * 0.29


func die(bury: bool = true, ground_y: float = NAN, settled: bool = false) -> void:
	_label.hide()
	_coals.hide()
	if _egg.visible:
		_bird.hide()
		_nest.hide()
		_egg.hide()
	super(bury, ground_y, settled)


## Один вытянутый уголь: белая сердцевина спереди, заострённый багровый след.
static func _spark() -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_material(_plumage)
	for i in 5:
		var a := Vector3(0.047, 0.021, 0).rotated(Vector3.UP, TAU * i / 5)
		var b := a.rotated(Vector3.UP, TAU / 5)
		_vertex(s, a, SUN)
		_vertex(s, b, SUN)
		_vertex(s, Vector3.DOWN * 0.084, IVORY)
		_vertex(s, a, SUN)
		_vertex(s, b, SUN)
		_vertex(s, Vector3.UP * 0.58, RED)
	s.index()
	return s.commit()


func set_offscreen(off: bool) -> void:
	if off and not _points.is_empty():
		_points.clear()
		_speed.clear()
		_coals.multimesh.visible_instance_count = 0
	super(off)


## Ветер несёт угли в мировых координатах. Рельеф гасит их по месту,
## туман обрезает шлейф у самой кромки обзора. Один батч без источников света.
func _embers(st: GameState, fog: FogView, dt: float, flying: bool) -> void:
	if flying:
		_drops += dt * 43.0 * GfxSettings.fire_mul()
		for j in mini(floori(_drops), MAX_EMBERS - _points.size()):
			var plume := _tail[randi_range(0, _tail.size() - 1)]
			var start := plume.global_transform * Vector3(0, -0.22, randf_range(1.3, 3.8))
			_points.append(start)
			_speed.append(Vector3(randf_range(-1.34, 1.34), randf_range(-2.4, -0.91), randf_range(-1.34, 1.34)))
		_drops = fmod(_drops, 1.0)
	var n := 0
	for i in range(_points.size() - 1, -1, -1):
		var vel := _speed[i] + Vector3.DOWN * (dt * 11.0)
		var at := _points[i] + vel * dt
		var above := at.y - st.ground(at.x, at.z)
		if above <= 0.0 or not fog.seen(at.x, at.z):
			_points.remove_at(i)
			_speed.remove_at(i)
			continue
		_speed[i] = vel
		_points[i] = at
		var glow := smoothstep(0.0, 1.15, above)
		var y := -vel.normalized()
		var x := y.cross(Vector3.BACK).normalized()
		var stretch := minf(-vel.y * 0.12, 1.18)
		var frame := Basis(x, y * stretch, x.cross(y)).scaled(Vector3.ONE * glow)
		_coals.multimesh.set_instance_transform(n, Transform3D(frame, at))
		_coals.multimesh.set_instance_color(n, Color(1.0, glow, glow * 0.78))
		n += 1
	_coals.multimesh.visible_instance_count = n
