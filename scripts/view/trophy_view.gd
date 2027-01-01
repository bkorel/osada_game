extends "res://scripts/view/cart_view.gd"
## Тот же ход колёс, что у грузчиков. У станка остаются только щеки
## лафета, скобы и ось цапфы. Самого ствола после ночного боя нет.

var _mark := Label3D.new()


func _ready() -> void:
	super()
	_cargo.mesh = _carriage()
	_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark.font_size = 40
	_mark.pixel_size = 0.011
	_mark.outline_size = 10
	_mark.modulate = Color("#ffdd94")
	_mark.position.y = 2.16
	add_child(_mark)


func sync_trophy(st: GameState, fog: FogView, dt: float) -> void:
	var task := st.trophy
	visible = st.over == "" and not st.cannon_unlocked and not task.is_empty() and fog.seen(task.pos.x, task.pos.z)
	if not visible:
		return
	var driver: GameState.Hero = st.heroes.get(task.carrier)
	var at: Vector3 = task.pos
	var follow := _back != Vector3.ZERO and dt > 0 and _axle.distance_to(at) < 3.0
	var back := _back if follow else Vector3(0.64, 0, 0.77).normalized()
	if driver != null:
		var delta := at - driver.pos
		delta.y = 0
		if delta.length_squared() > 0.09:
			back = delta.normalized()
		if follow:
			at.x = lerpf(_axle.x, at.x, 1 - exp(-24 * dt))
			at.z = lerpf(_axle.z, at.z, 1 - exp(-24 * dt))
	var hitch := at - back * DRAWBAR
	_place_cart(st, at, back, st.ground(hitch.x, hitch.z), 1.0, follow)
	_mark.visible = driver == null and not st.is_night()
	if _mark.visible:
		_mark.text = "[J]  Трофейный станок" if task.foes.is_empty() else "Охрана станка · %d" % task.foes.size()


func _carriage() -> ArrayMesh:
	var surface := _start()
	var steel := Color("#415771").srgb_to_linear()
	var brass := Color("#ffbe4a").srgb_to_linear()
	var red := Color("#b33527").srgb_to_linear()
	var shaft := CylinderMesh.new()
	shaft.radial_segments = 12
	shaft.rings = 0
	shaft.top_radius = 0.12
	shaft.bottom_radius = 0.12
	shaft.height = 1.14
	var axis := Basis(Vector3.BACK, PI / 2)
	_stamp(surface, shaft, Transform3D(axis, Vector3(0, 0.91, -0.18)), steel)
	var rim := TorusMesh.new()
	rim.rings = 16
	rim.ring_segments = 6
	rim.inner_radius = 0.12
	rim.outer_radius = 0.21
	for side in [-1, 1]:
		var x: float = side * 0.32
		_box(surface, Vector3(x, 0.56, 0), Vector3(0.21, 0.64, 1.13), red, Basis(Vector3.RIGHT, 0.23))
		_box(surface, Vector3(x, 0.89, 0), Vector3(0.25, 0.1, 1.18), steel, Basis(Vector3.RIGHT, 0.23))
		for z in [-0.45, 0.39]:
			_box(surface, Vector3(x, 0.61 - 0.22 * z, z), Vector3(0.236, 0.68, 0.075), brass, Basis(Vector3.RIGHT, 0.23))
		_stamp(surface, rim, Transform3D(axis, Vector3(side * 0.46, 0.91, -0.18)), brass)
		_stamp(surface, shaft, Transform3D(axis.scaled(Vector3(0.085, 0.62, 0.62)), Vector3(side * 0.56, 0.91, -0.18)), brass)
	_box(surface, Vector3(0, 0.61, 0.45), Vector3(0.76, 0.15, 0.22), steel)
	_box(surface, Vector3(0, 0.65, 0.45), Vector3(0.22, 0.18, 0.24), brass)
	surface.index()
	return surface.commit()
