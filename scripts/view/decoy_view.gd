extends Node3D
## Бочки вместо ствола, колесо от старой телеги и сигнальный фонарь.

const Cart := preload("res://scripts/view/cart_view.gd")
const LAMP := Vector3(0, 1.74, 0.61)

var _battery := MeshInstance3D.new()
var _flame := MeshInstance3D.new()
var _light := OmniLight3D.new()
var _mark := Label3D.new()


func _ready() -> void:
	rotation.y = -0.85
	var mesh := Cart._start()
	var wood := Color("bd7033").srgb_to_linear()
	var iron := Color("48404c").srgb_to_linear()
	var brass := Color("e49d37").srgb_to_linear()
	var axis := Basis(Vector3.RIGHT, PI * 0.5)
	var cask := CylinderMesh.new()
	cask.radial_segments = 12
	cask.rings = 0
	for side in [-1, 1]:
		var z: float = side * 0.48
		Cart._box(mesh, Vector3(0, 0.24, z), Vector3(0.87, 0.48, 0.32), wood.darkened(0.42))
		cask.height = 0.92
		cask.top_radius = 0.43
		cask.bottom_radius = 0.43
		Cart._stamp(mesh, cask, Transform3D(axis, Vector3(0, 0.85, z)), wood)
		cask.height = 0.095
		cask.top_radius = 0.46
		cask.bottom_radius = 0.46
		for offset in [-0.34, 0.34]:
			Cart._stamp(mesh, cask, Transform3D(axis, Vector3(0, 0.85, z + offset)), iron)
		Cart._box(mesh, LAMP + Vector3(0, 0.28 * side, 0), Vector3(0.52, 0.1, 0.52), brass)
		for x in [-0.19, 0.19]:
			Cart._box(mesh, LAMP + Vector3(x, 0, side * 0.19), Vector3(0.05, 0.54, 0.05), iron)
	Cart._stamp(mesh, Cart._make_wheel(), Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 1.68), Vector3(0.53, 0.63, 0)), Color.WHITE)
	Cart._box(mesh, LAMP + Vector3.DOWN * 0.37, Vector3(0.21, 0.24, 0.21), iron)
	Cart._box(mesh, LAMP + Vector3.UP * 0.37, Vector3(0.25, 0.13, 0.25), iron)
	mesh.index()
	_battery.mesh = mesh.commit()
	add_child(_battery)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color("ffcc4c")
	glass.emission_enabled = true
	glass.emission = Color("ffac29")
	glass.emission_energy_multiplier = 4.0
	_flame.material_override = glass
	_flame.mesh = SphereMesh.new()
	_flame.position = LAMP
	_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flame)
	_light.light_color = Color("ff8e29")
	_light.omni_range = 6.5
	_light.position = LAMP
	add_child(_light)
	_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark.font_size = 40
	_mark.pixel_size = 0.011
	_mark.outline_size = 10
	_mark.modulate = Color("ffdc88")
	_mark.position.y = 2.7
	add_child(_mark)


func sync(st: GameState, fog: FogView) -> void:
	var p := Defs.DECOY_POS
	visible = st.over == "" and not st.decoy.is_empty() and fog.seen(p.x, p.z)
	if not visible:
		return
	position = Vector3(p.x, st.ground(p.x, p.z), p.z)
	var mode: String = st.decoy.mode
	_battery.visible = mode != "caught"
	_light.visible = mode == "lit" or mode == "lure"
	_flame.visible = _light.visible
	if _light.visible:
		var flicker := sin(st.time * 12.3) + 0.5 * sin(st.time * 19.8)
		_light.light_energy = 3.6 + flicker * 0.3
		_flame.scale = Vector3(0.39, 0.55 + 0.1 * flicker, 0.39)
	if mode == "ready":
		_mark.text = "Ложная батарея" if st.is_night() else "Ложная батарея · огонь ночью"
	else:
		var title := "Бейте мечом" if mode == "caught" else "Сигнальный огонь"
		_mark.text = "%s · %d с" % [title, maxi(0, ceili(st.decoy.until - st.time))]
