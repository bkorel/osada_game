extends Node3D

var banner := Models.make("banner_red")
var scout := Label3D.new()
var site := Label3D.new()
var ring := MeshInstance3D.new()


func _ready() -> void:
	banner.rotation.y = PI
	add_child(banner)
	for label: Label3D in [scout, site]:
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 42
		label.pixel_size = 0.012
		label.outline_size = 10
		add_child(label)
	scout.modulate = Color("#ff926c")
	site.modulate = Color("#ffdd94")
	site.text = "Ложная стоянка · E"
	var mesh := ImmediateMesh.new()
	ring.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = scout.modulate
	ring.material_override = mat
	add_child(ring)


func sync(st: GameState, fog: FogView) -> void:
	var f := st.false_flag
	visible = st.over == "" and (FalseFlag.available(st) or f.stage in ["carry", "planted"])
	if not visible:
		return
	var carrier: GameState.Hero = st.heroes.get(f.carrier)
	var p := Defs.FLAG_SITE if f.stage == "planted" else Defs.FLAG_POST
	if carrier != null:
		p = carrier.pos + Vector3(0.38, 0.65, 0.2)
	else:
		p.y = st.ground(p.x, p.z)
	banner.visible = (f.stage != "carry" or carrier != null) and fog.seen(p.x, p.z)
	banner.position = p
	banner.scale = Vector3.ONE * (0.69 if carrier != null else 1.0)
	var at := Defs.FLAG_SITE
	site.visible = carrier != null and fog.seen(at.x, at.z)
	site.position = Vector3(at.x, st.ground(at.x, at.z) + 1.6, at.z)
	var e: GameState.Enemy = st.enemies.get(f.scout)
	scout.visible = not st.is_night() and e != null and e.alive and fog.seen(e.pos.x, e.pos.z)
	ring.visible = scout.visible
	if not scout.visible:
		return
	scout.position = e.pos + Vector3.UP * 3.0
	scout.text = "Разведчик · %d м" % int(Defs.FLAG_SIGHT)
	var mesh: ImmediateMesh = ring.mesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in 64:
		var v := e.pos + Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 64.0) * Defs.FLAG_SIGHT
		mesh.surface_add_vertex(Vector3(v.x, st.ground(v.x, v.z) + 0.16, v.z))
	mesh.surface_end()
