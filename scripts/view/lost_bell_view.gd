extends Node3D

var _tree: Node3D
var _names: Label3D
var _tags := {}


func _label(parent: Node3D, height: float) -> Label3D:
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 36
	label.pixel_size = 0.012
	label.outline_size = 10
	label.modulate = Color("ffe1a0")
	label.position.y = height
	parent.add_child(label)
	return label


func _token() -> Node3D:
	var root := Node3D.new()
	var plate := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.3
	disc.bottom_radius = 0.3
	disc.height = 0.1
	disc.radial_segments = 8
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color("e9aa45")
	gold.emission_enabled = true
	gold.emission = Color("86500c")
	disc.material = gold
	plate.mesh = disc
	plate.rotation.x = 1.0
	plate.position.y = 0.85
	root.add_child(plate)
	add_child(root)
	return root


func sync(st: GameState, fog: FogView, clock: float, hero: GameState.Hero) -> void:
	visible = st.over == ""
	var at := st.bell_point()
	if at.is_finite() and _tree == null:
		_tree = Models.make("tree_apple")
		_tree.scale *= 0.43
		add_child(_tree)
		_names = _label(self, 0.0)
		_names.no_depth_test = true
	if _tree != null:
		_tree.visible = at.is_finite() and fog.known(at.x, at.z)
		_names.visible = _tree.visible
		if _tree.visible:
			_tree.position = at
			_names.position = at + Vector3.UP * 3.6
			var text := "Колокол пропавших"
			if not st.bell_names.is_empty():
				var count := mini(4, st.bell_names.size())
				var first := int(clock / 3.0) * count if st.bell_names.size() > count else 0
				for i in count:
					text += "\n" + st.bell_names[(first + i) % st.bell_names.size()]
			_names.text = text
			_names.visible = hero != null and hero.pos.distance_to(at) < 15.0
	for id: int in _tags.keys():
		if not st.bell_tags.has(id) or st.bell_tags[id].rest or st.bell_tags[id].carrier != 0:
			_tags[id].queue_free()
			_tags.erase(id)
	if st.is_night():
		for mark: Node3D in _tags.values():
			mark.hide()
		return
	for id: int in st.bell_tags:
		var tag: Dictionary = st.bell_tags[id]
		if tag.rest or tag.carrier != 0 or tag.day != st.day:
			continue
		if not _tags.has(id):
			_tags[id] = _token()
			_label(_tags[id], 1.6).text = tag.who
		var mark: Node3D = _tags[id]
		mark.visible = fog.seen(tag.pos.x, tag.pos.z)
		mark.position = tag.pos + Vector3.UP * (0.12 * sin(clock * 3.0))
