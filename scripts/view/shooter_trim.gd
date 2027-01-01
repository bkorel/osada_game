extends RefCounted
## Окраска вражеских стрелков. Одна сетка на вид, блик у каждого свой.

const SHADER := preload("res://shaders/shooter_trim.gdshader")
const KINDS := {
	"crossbowman": "crossbowman",
	"fire_archer": "fire_archer",
	"restyle_necro/skel_archer_meshy": "skel_archer",
}
static var _meshes := {}
static var _writers := {}

var _body: MeshInstance3D
var _hit: float
var _glint := 0.0


func _init(body: MeshInstance3D, kind: String) -> void:
	_body = body
	_hit = Defs.ENEMIES[kind]["hit"]
	_apply(body, kind)


## Чтение вершин с видеокарты останавливает кадр. Подготовим общие сетки
## при сборке карты, до первого выхода стрелков из лагеря.
static func prepare() -> void:
	for model: String in KINDS:
		var kind: String = KINDS[model]
		if _meshes.has(kind) or not Models.has(model):
			continue
		var figure := Models.make(model)
		var parts := figure.find_children("*", "MeshInstance3D", true, false)
		if not parts.is_empty():
			_apply(parts[0] as MeshInstance3D, kind)
		figure.free()


static func _apply(body: MeshInstance3D, kind: String) -> void:
	if body.skin == null or not body.mesh is ArrayMesh:
		return
	if not _meshes.has(kind):
		_meshes[kind] = _paint(body.mesh, body.skin, kind)
	body.mesh = _meshes[kind]


## В модели оружие и одежда сшиты в одну поверхность. Размечаем их по костям
## до анимации. Меняем только RGBA8, чтобы сохранить LOD, тени и веса импорта.
static func _paint(source: ArrayMesh, skin: Skin, kind: String) -> ArrayMesh:
	var mesh := source.duplicate() as ArrayMesh
	for s in source.get_surface_count():
		var mat := source.surface_get_material(s)
		if mat == null or mat.resource_name not in ["matte", "metal"]:
			continue
		# У скелета в этом же буфере UV. Маску капюшона считает вершинный шейдер.
		if kind == "skel_archer":
			mesh.surface_set_material(s, _writer(false, true))
			continue
		var arrays := source.surface_get_arrays(s)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		# Если при замене модели добавятся UV или иные атрибуты, оставляем
		# исходную поверхность: шаг буфера уже не равен четырём байтам.
		if arrays[Mesh.ARRAY_COLOR] == null or arrays[Mesh.ARRAY_BONES] == null \
				or RenderingServer.mesh_surface_get_format_attribute_stride(source.surface_get_format(s), points.size()) != 4:
			continue
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var influences := bones.size() / points.size()
		var metal := mat.resource_name == "metal"
		var data := PackedByteArray()
		data.resize(points.size() * 4)
		for i in points.size():
			var joint := skin.get_bind_name(bones[influences * i])
			var col := _dye(joint, points[i], colors[i], kind == "fire_archer", metal)
			data.encode_u32(4 * i, col.to_abgr32())
		mesh.surface_update_attribute_region(s, 0, data)
		mesh.surface_set_material(s, _writer(metal))
	return mesh


## Альфа у непрозрачной сетки свободна. Ею отмечены ткань, чеканка и плечи оружия.
static func _dye(joint: StringName, p: Vector3, col: Color, fire: bool, metal: bool) -> Color:
	col.a = 0.0
	# Два оттенка жёлтой стёганки из foes_rig. Вершинные цвета уже линейные.
	var yellow := col.r > 0.6 and col.g > 0.3 and col.b < 0.03
	if fire:
		# Чёрная ткань капюшона и пелерины. Глаза и брови оставляем тёмными.
		if joint in [&"head", &"chest"] and col.b > col.r and col.b > 0.018 and col.r < 0.03:
			return Color(0.62, 0.012, 0.005, 0.29).lerp(Color(1.0, 0.095, 0.006, 0.72), smoothstep(1.35, 1.88, p.y))
		# Тёмное дерево лука, без кожи рукояти и тетивы.
		if joint == &"hand_l" and col.r > 0.09 and col.r < 0.13:
			return Color(1.0, 0.23, 0.025, 1.0)
		if yellow:
			return Color(col.r, 0.055, 0.007, 0.2)
	else:
		if metal and joint == &"head":
			# Светлый кант, золотые поля и тёмная продольная полоса на куполе.
			if col.r > 0.3:
				return Color(1.0, 0.83, 0.38, 0.72)
			if absf(p.x) < 0.055 and p.y > 1.65:
				return col
			return Color(1.0, 0.54, 0.035, 0.57)
		# Только дуга арбалета сделана из светлой стали DSTEEL_HI.
		if metal and joint == &"hand_r" and col.r > 0.18 and col.r < 0.24:
			return Color(1.0, 0.76, 0.24, 1.0)
		if yellow:
			return Color(col.r, col.g * 0.78, 0.008, 0.32)
	return col


static func _writer(metal: bool, undead: bool = false) -> ShaderMaterial:
	var key := "hood" if undead else ("metal" if metal else "matte")
	if not _writers.has(key):
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.set_shader_parameter("metal", metal)
		mat.set_shader_parameter("undead", undead)
		_writers[key] = mat
	return _writers[key]


func aim(player: AnimationPlayer, busy: String) -> void:
	if busy != "attack" or player == null or player.current_animation.is_empty() or player.current_animation_length <= 0.0:
		if _glint != 0.0:
			set_glint(0.0)
		return
	var phase := player.current_animation_position / player.current_animation_length
	set_glint(smoothstep(_hit - 0.22, _hit, phase) * (1.0 - smoothstep(_hit, _hit + 0.12, phase)))


func set_glint(value: float) -> void:
	if _glint != value:
		_glint = value
		_body.set_instance_shader_parameter("shot_glint", value)
