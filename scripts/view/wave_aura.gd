extends MultiMeshInstance3D
## Один проход для всех кругов в кадре. Свечение оружия идёт в существующую
## накладку фигуры, а само оружие размечаем один раз для каждой сетки.

const COLORS := [Color("53dcff"), Color("cf87ff"), Color("ff537b"), Color("60f5b9"), Color("9fa4ff")]
const WEAPON_BONES := [&"hand_r", &"rock", &"ram", &"fangs", &"jaw", &"keg"]
static var _weapons := {}
var _count := 0


func setup(fog: FogView) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/wave_aura.gdshader")
	mat.set_shader_parameter("fog_tex", fog.tex)
	mat.set_shader_parameter("half_size", Defs.HALF)
	mat.render_priority = -12
	var plane := PlaneMesh.new()
	plane.material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = plane
	multimesh.instance_count = Defs.WAVE_CAP
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func tint(rank: int) -> Color:
	return COLORS[(rank - 1) % COLORS.size()].srgb_to_linear()


func add_ring(at: Vector3, radius: float, rank: int) -> void:
	if _count >= multimesh.instance_count:
		return
	var span := clampf(radius * 1.45, 0.82, 2.7)
	var axes := Basis.from_scale(Vector3(span, 1.0, span))
	multimesh.set_instance_transform(_count, Transform3D(axes, at + Vector3.UP * 0.12))
	multimesh.set_instance_color(_count, tint(rank))
	_count += 1


func finish() -> void:
	multimesh.visible_instance_count = _count
	_count = 0


static func mark(view: UnitView, e: GameState.Enemy) -> void:
	var col := tint(e.wave_rank)
	view.mark_rank(e.wave_rank, col)
	for mi: MeshInstance3D in view._meshes:
		var mask := 1.0
		if mi.name in [&"log", &"rock"]:
			mask = 3.0
		elif e.kind in ["fire_archer", "crossbowman"] or _mark_weapon(mi):
			mask = 2.0
		mi.set_instance_shader_parameter("rank_light", Vector4(col.r, col.g, col.b, mask))


## У старых моделей клинок и доспех сшиты вместе. Как у стрелков, свободная
## альфа вершин хранит маску. Остальным сеткам оставляем контур тела.
static func _mark_weapon(mi: MeshInstance3D) -> bool:
	if mi.skin == null or not mi.mesh is ArrayMesh:
		return false
	var src := mi.mesh as ArrayMesh
	if not _weapons.has(src):
		_weapons[src] = _paint(src, mi.skin)
	if _weapons[src] == null:
		return false
	mi.mesh = _weapons[src]
	return true


static func _paint(src: ArrayMesh, skin: Skin) -> ArrayMesh:
	var marked := PackedByteArray()
	for bone in skin.get_bind_count():
		marked.append(int(skin.get_bind_name(bone) in WEAPON_BONES))
	if not marked.has(1):
		return null
	for s in src.get_surface_count():
		var format := src.surface_get_format(s)
		if (format & Mesh.ARRAY_FORMAT_COLOR) == 0 or (format & Mesh.ARRAY_FORMAT_BONES) == 0:
			return null
		if RenderingServer.mesh_surface_get_format_attribute_stride(format, src.surface_get_array_len(s)) != 4:
			return null
	var copy := src.duplicate() as ArrayMesh
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var stride := bones.size() / colors.size()
		var data := PackedByteArray()
		data.resize(colors.size() * 4)
		for i in colors.size():
			var col := colors[i]
			col.a = marked[bones[i * stride]]
			data.encode_u32(i * 4, col.to_abgr32())
		copy.surface_update_attribute_region(s, 0, data)
	return copy
