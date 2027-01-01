extends RefCounted
## Детали в координатах spider.glb. Для каждой кости собираем один меш,
## общий для всех Паучих. Исходная сетка и материалы паука остаются общими.

const SILK := Color("e0faff")
const AMBER := Color("ffac35")
const RUBY := Color("ff2246")
const JADE := Color("38ddce")
static var _parts := {}


static func prime() -> void:
	for key in ["bands", "nest", "eyes", "web"]:
		_mesh(key)


static func adorn(model: Node3D) -> void:
	var rig := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if rig == null:
		return
	model.scale *= float(Defs.ENEMIES.broodmother.h) / 1.55
	for side in ["l", "r"]:
		for i in range(1, 5):
			_attach(rig, "leg%d%s_b" % [i, side], "bands")
	_attach(rig, "abdomen", "nest")
	_attach(rig, "body", "eyes")


static func _attach(rig: Skeleton3D, bone: String, key: String) -> void:
	var hold := BoneAttachment3D.new()
	rig.add_child(hold)
	hold.bone_name = bone
	var item := MeshInstance3D.new()
	hold.add_child(item)
	item.mesh = _mesh(key)
	if key != "bands":
		item.transform = rig.get_bone_global_rest(rig.find_bone(bone)).affine_inverse()


static func sync(view: UnitView, show_web: bool) -> void:
	var web := view.get_node_or_null("Silk") as MeshInstance3D
	if web == null and show_web:
		web = MeshInstance3D.new()
		web.name = "Silk"
		web.mesh = _mesh("web")
		web.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		view.add_child(web)
	if web != null:
		web.visible = show_web


static func _mesh(key: String) -> ArrayMesh:
	if _parts.has(key):
		return _parts[key]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	match key:
		"bands":
			for i in 3:
				var p := Vector3.UP * (0.12 + i * 0.15)
				_thread(surface, p, p + Vector3.UP * 0.084, 0.069 - i * 0.003, AMBER if i != 1 else JADE)
		"eyes":
			for side in [-1.0, 1.0]:
				_egg(surface, Vector3(side * 0.09, 0.87, -0.68), Vector3(0.078, 0.085, 0.062), RUBY)
				_egg(surface, Vector3(side * 0.19, 0.88, -0.57), Vector3.ONE * 0.055, AMBER)
		"nest":
			for side in [-1.0, 1.0]:
				for i in 3:
					var p := Vector3(side * (0.43 - absf(i - 1) * 0.08), 1.02, 0.29 + i * 0.25)
					_egg(surface, p, Vector3(0.145, 0.2, 0.14), SILK)
					_thread(surface, p + Vector3.UP * 0.15, p + Vector3(side * 0.13, 0.43, 0.14), 0.077, JADE, true)
				for i in 2:
					var p := Vector3(0, 1.34, 0.33 + i * 0.24)
					_thread(surface, p, p + Vector3(side * 0.28, -0.085, 0.15), 0.044, AMBER)
		"web":
			# Две встречные спирали, узлы на рёбрах и растяжки от плеч до земли.
			for i in 8:
				var a := TAU * i / 8.0
				var radial := Vector3(cos(a), 0, sin(a))
				_thread(surface, radial * 1.12 + Vector3.UP * 0.04, radial * 0.48 + Vector3.UP * 1.54, 0.027, SILK)
				for j in 4:
					for sign_dir: int in [-1, 1]:
						var y := 0.19 + j * 0.39
						var b := a + sign_dir * TAU / 8.0
						var next := Vector3(cos(b), 0, sin(b))
						_thread(surface, radial * (0.82 - j * 0.083) + Vector3.UP * y, next * (0.737 - j * 0.083) + Vector3.UP * (y + 0.39), 0.024, SILK)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if key in ["eyes", "web"] else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if key == "eyes":
		mat.emission_enabled = true
		mat.emission = RUBY
		mat.emission_energy_multiplier = 3.0
	surface.set_material(mat)
	_parts[key] = surface.commit()
	return _parts[key]


static func _thread(surface: SurfaceTool, a: Vector3, b: Vector3, width: float, color: Color, spike := false) -> void:
	var tube := CylinderMesh.new()
	tube.radial_segments = 8
	tube.rings = 0
	tube.top_radius = 0.0 if spike else width
	tube.bottom_radius = width
	tube.height = a.distance_to(b)
	var basis := Basis(Quaternion(Vector3.UP, a.direction_to(b)))
	_append(surface, tube, Transform3D(basis, (a + b) * 0.5), color)


static func _egg(surface: SurfaceTool, at: Vector3, radii: Vector3, color: Color) -> void:
	var egg := SphereMesh.new()
	egg.radial_segments = 10
	egg.rings = 6
	_append(surface, egg, Transform3D(Basis.from_scale(radii * 2.0), at), color)


static func _append(surface: SurfaceTool, mesh: PrimitiveMesh, pose: Transform3D, color: Color) -> void:
	var data := mesh.get_mesh_arrays()
	var positions: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var normal_basis := pose.basis.inverse().transposed()
	for i in data[Mesh.ARRAY_INDEX]:
		surface.set_color(color)
		surface.set_normal((normal_basis * normals[i]).normalized())
		surface.add_vertex(pose * positions[i])
