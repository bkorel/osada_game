extends "res://scripts/view/cart_view.gd"
## Обоз за пушками. Число ядер видно и на самой телеге, и издалека.

var _mark := Label3D.new()
var _balls: Array[MeshInstance3D] = []
var _hauler := UnitView.new()


func _ready() -> void:
	super()
	_cargo.mesh = _keg()
	var shell := SphereMesh.new()
	shell.radial_segments = 16
	shell.rings = 8
	shell.radius = 0.245
	shell.height = shell.radius * 2.0
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color("#323848")
	iron.metallic = 0.52
	iron.roughness = 0.26
	iron.rim_enabled = true
	iron.rim = 0.55
	shell.material = iron
	for pos: Vector3 in [Vector3(-0.255, 0.72, 0.25), Vector3(0.255, 0.72, 0.25), Vector3(0, 1.11, 0.25)]:
		var ball := _part(shell, pos.x)
		ball.position = pos
		_balls.append(ball)
	_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark.font_size = 38
	_mark.pixel_size = 0.010
	_mark.outline_size = 10
	_mark.position.y = 2.6
	add_child(_mark)
	add_child(_hauler)
	_hauler.top_level = true
	_hauler.setup("hauler", Color.WHITE, Color.WHITE, 1.7)
	_hauler.set_marks(false)


func sync_wagon(st: GameState, fog: FogView, dt: float) -> void:
	var task := st.powder
	visible = st.over == "" and task.get("status") in ["supply", "towed", "dropped"] and fog.seen(task.pos.x, task.pos.z)
	if not visible:
		_hauler.hide()
		return
	var at: Vector3 = task.pos
	var follow := _back != Vector3.ZERO and dt > 0 and _axle.distance_to(at) < 3.0
	var back: Vector3 = _back if follow else -task.axis
	var driver: GameState.Hero = st.heroes.get(task.carrier)
	var delta := at - driver.pos if driver != null else _axle - at
	delta.y = 0
	if driver != null and delta.length_squared() > 0.09:
		back = delta.normalized()
	elif follow and delta.length_squared() > 0.01:
		back = back.rotated(Vector3.UP, clampf(back.signed_angle_to(delta, Vector3.UP), -dt * 6, dt * 6))
	if follow:
		at.x = lerpf(_axle.x, at.x, 1 - exp(-24 * dt))
		at.z = lerpf(_axle.z, at.z, 1 - exp(-24 * dt))
	var size := 1.15 if task.status == "supply" else 1.03
	var hitch := at - back * (DRAWBAR * size)
	hitch.y = st.ground(hitch.x, hitch.z)
	_place_cart(st, at, back, hitch.y, size, follow)
	_hauler.visible = task.status == "supply" and fog.seen(hitch.x, hitch.z)
	if _hauler.visible:
		var yaw := atan2(back.x, back.z)
		if not follow:
			_hauler.place(hitch, yaw)
		_hauler.follow(hitch, yaw, follow and delta.length_squared() > 0.002, dt)
	for i in _balls.size():
		_balls[i].visible = i < task.rounds
	_mark.modulate = Color("#ffda8a") if task.status == "supply" else Color("#8ef1c4")
	match task.status:
		"supply":
			_mark.text = "Ядра  %d/%d\nУдар — взрыв  ·  [E] Забрать" % [task.rounds, task.total]
		"towed":
			_mark.text = "Боезапас · во двор"
		"dropped":
			_mark.text = "[E] Подхватить боезапас"


static func _keg() -> ArrayMesh:
	var surface := _start()
	var red := Color("#d23e26").srgb_to_linear()
	var brass := Color("#ffd06e").srgb_to_linear()
	var iron := Color("#465375").srgb_to_linear()
	_box(surface, Vector3(0, 0.36, 0.25), Vector3(0.97, 0.25, 0.64), iron)
	for z in [0.02, 0.48]:
		_box(surface, Vector3(0, 0.53, z), Vector3(1.1, 0.13, 0.07), brass)
	var barrel := CylinderMesh.new()
	barrel.radial_segments = 14
	barrel.rings = 0
	var axis := Basis(Vector3.BACK, PI / 2)
	for i in 4:
		var band := i > 0
		barrel.top_radius = 0.317 if band else 0.305
		barrel.bottom_radius = barrel.top_radius
		barrel.height = 0.068 if band else 0.99
		var p := Vector3((i - 2) * 0.38 if band else 0.0, 0.6, -0.305)
		_stamp(surface, barrel, Transform3D(axis, p), brass if band else red)
	surface.index()
	return surface.commit()
