class_name Models
## Загрузка моделей из assets/models. Цвет лежит в вершинах, поэтому материалы
## glb заменяются общими материалами проекта: «matte», «metal» и светящиеся.

const BroodView := preload("res://scripts/view/brood_view.gd")

static var _scenes := {}
static var _mats := {}
static var _meshes := {}
static var _chunks := {}
static var _foliage: ShaderMaterial


static func soldier_model(kind: String, knives: bool = false) -> String:
	match kind:
		"worker":
			return "worker_knife" if knives else "restyle_necro/worker_meshy"
		"mage":
			return "restyle_necro/mage_meshy"
		"archer":
			return "archer_grok"
		"dark_mage":
			return "restyle_necro/dark_mage_meshy"
		"griffin":
			return "restyle_necro/griffin_meshy"
	return kind


static func scene(model: String) -> PackedScene:
	if model == "broodmother":
		model = "spider"
	if _scenes.has(model):
		return _scenes[model]
	var path := "res://assets/models/%s.glb" % model
	var packed: PackedScene = null
	# Файла нет — это ящик или стрела из кода, предупреждать не о чем.
	# Файл есть, а сцена не открылась — вот это «Нет модели».
	if ResourceLoader.exists(path):
		packed = load(path)
		if packed == null:
			push_warning("Нет модели: " + model)
	_scenes[model] = packed
	return packed


static func make(model: String) -> Node3D:
	if model == "centipede":
		return CentipedeMesh.build()
	var packed := scene(model)
	if packed == null:
		return _placeholder()
	var node: Node3D = packed.instantiate()
	fix(node, model)
	if model == "broodmother":
		BroodView.adorn(node)
	return node


static func has(model: String) -> bool:
	return model == "centipede" or scene(model) != null


## Заменить материалы всех мешей узла на общие.
static func fix(node: Node, model: String = "") -> void:
	var leafy := model in WorldMap.BROADLEAVES or model.begins_with("tree_thin_")
	for item in node.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = item
		var mesh := mi.mesh
		if mesh == null or mesh.has_meta("osada_fixed"):
			continue
		for i in mesh.get_surface_count():
			var src: Material = mesh.surface_get_material(i)
			if leafy and src != null and src.resource_name == "matte":
				mesh.surface_set_material(i, _leaf_material())
			else:
				mesh.surface_set_material(i, material_for(src))
		mesh.set_meta("osada_fixed", true)


## Один рисунок на весь лес. Три сложенных вдоль жилки листа растут из одной
## точки. Повторяем крайние веточки за швом до построения уменьшенных копий.
static func _leaf_material() -> ShaderMaterial:
	if _foliage != null:
		return _foliage
	var rng := RandomNumberGenerator.new()
	rng.seed = 371
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256"><rect width="256" height="256" fill="#555"/>'
	for row in 8:
		for col in 8:
			var x := col * 32 + (row % 2) * 16 + rng.randi_range(-8, 8)
			var y := row * 32 + rng.randi_range(-8, 8)
			var angle := rng.randi_range(-180, 180)
			var scale := rng.randf_range(0.8, 1.19)
			var tone := rng.randf_range(0.0, 0.17)
			var shade := Color.from_hsv(0, 0, 0.37 + tone).to_html(false)
			var sun := Color.from_hsv(0, 0, 0.67 + tone).to_html(false)
			for dx in [-256, 0, 256]:
				for dy in [-256, 0, 256]:
					var p := Vector2i(x + dx, y + dy)
					if p.x < -36 or p.y < -36 or p.x > 292 or p.y > 292:
						continue
					svg += """
						<g transform="translate(%d %d) rotate(%d) scale(%.2f)">
						<path fill="#%s" d="M0 9 Q-19 14 -26 -5 Q-8 -9 0 9 M0 9 Q8 -10 25 -6 Q21 12 0 9 M0 9 Q-16 -7 1 -24 Q16 -9 0 9"/>
						<path fill="#%s" d="M0 9 L-26 -5 Q-8 -9 0 9 M0 9 Q8 -10 25 -6 Z M0 9 Q-16 -7 1 -24 Z"/>
						</g>""" % [p.x, p.y, angle, scale, shade, sun]
	var img := Image.new()
	img.load_svg_from_string(svg + "</svg>")
	img.convert(Image.FORMAT_R8)
	img.generate_mipmaps()
	_foliage = ShaderMaterial.new()
	_foliage.shader = preload("res://shaders/foliage.gdshader")
	_foliage.set_shader_parameter("leaves", ImageTexture.create_from_image(img))
	return _foliage


static func material_for(src: Material) -> Material:
	var key := src.resource_name if src else "matte"
	if _mats.has(key):
		return _mats[key]
	var mat := StandardMaterial3D.new()
	mat.resource_name = key
	var base := src as BaseMaterial3D
	if key == "metal":
		mat.vertex_color_use_as_albedo = true
		mat.metallic = 0.62
		mat.roughness = 0.36
		mat.metallic_specular = 0.6
	elif key == "leather":
		# Кожа: мягкий блик, не зеркало.
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.55
		mat.metallic_specular = 0.5
	elif key == "cloth":
		# Ткань: тонкий светлый обод по контуру, иначе складки сливаются в пятно.
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.82
		mat.metallic_specular = 0.3
		mat.rim_enabled = true
		mat.rim = 0.35
		mat.rim_tint = 0.5
	elif base != null and base.emission_enabled:
		mat.albedo_color = base.albedo_color
		mat.emission_enabled = true
		mat.emission = base.emission
		mat.emission_energy_multiplier = maxf(base.emission_energy_multiplier, 1.5)
		mat.roughness = 0.4
	else:
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.84
		mat.metallic_specular = 0.35
	_mats[key] = mat
	return mat


## Первый меш модели и его положение относительно корня — для MultiMesh.
static func mesh_of(model: String) -> Array:
	if _meshes.has(model):
		return _meshes[model]
	var out: Array = []
	if has(model):
		var node := make(model)
		var holder := Node3D.new()
		holder.add_child(node)
		var best: MeshInstance3D = null
		for item in node.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = item
			if best == null or mi.mesh.get_faces().size() > best.mesh.get_faces().size():
				best = mi
		if best != null:
			var xf := Transform3D.IDENTITY
			var cur: Node = best
			while cur != null and cur != holder:
				if cur is Node3D:
					xf = (cur as Node3D).transform * xf
				cur = cur.get_parent()
			out = [best.mesh, xf]
		holder.free()
	_meshes[model] = out
	return out


## Набор кусков разрушаемой модели: {"whole": Mesh, "chunks": [[Mesh, Transform3D], ...]} сверху вниз.
static func chunk_set(model: String) -> Dictionary:
	if _chunks.has(model):
		return _chunks[model]
	var out := {"whole": null, "chunks": []}
	if has(model):
		var node := make(model)
		var whole := node.find_child("whole", true, false) as MeshInstance3D
		if whole != null:
			out["whole"] = whole.mesh
			out["whole_xf"] = whole.transform
		var holder := node.find_child("chunks", true, false)
		if holder != null:
			var names: Array = []
			for c in holder.get_children():
				if c is MeshInstance3D:
					names.append(c)
			names.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
			for c in names:
				var mi: MeshInstance3D = c
				out["chunks"].append([mi.mesh, (holder as Node3D).transform * mi.transform])
		node.free()
	_chunks[model] = out
	return out


static func animation_player(node: Node) -> AnimationPlayer:
	return node.find_child("AnimationPlayer", true, false) as AnimationPlayer


static func _placeholder() -> Node3D:
	var node := Node3D.new()
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.8, 1.6, 0.8)
	mi.mesh = box
	mi.position.y = 0.8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0, 1)
	mi.material_override = mat
	node.add_child(mi)
	return node
