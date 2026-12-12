class_name Models
## Загрузка моделей из assets/models. Цвет лежит в вершинах, поэтому материалы
## glb заменяются общими материалами проекта: «matte», «metal» и светящиеся.

static var _scenes := {}
static var _mats := {}
static var _meshes := {}
static var _chunks := {}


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
	var packed := scene(model)
	if packed == null:
		return _placeholder()
	var node: Node3D = packed.instantiate()
	fix(node)
	return node


static func has(model: String) -> bool:
	return scene(model) != null


## Заменить материалы всех мешей узла на общие.
static func fix(node: Node) -> void:
	for item in node.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = item
		var mesh := mi.mesh
		if mesh == null or mesh.has_meta("osada_fixed"):
			continue
		for i in mesh.get_surface_count():
			var src: Material = mesh.surface_get_material(i)
			mesh.surface_set_material(i, material_for(src))
		mesh.set_meta("osada_fixed", true)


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
