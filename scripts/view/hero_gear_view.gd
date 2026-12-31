class_name HeroGearView
extends RefCounted
## Отделка кузницы. Координаты деталей — в исходной позе каждой модели.

# Имя детали, кость, предмет, вместе с которым она убирается.
const KNIGHT := {
	"shield": [["rim_hand", "hand_l", "shield_hand"], ["rim_back", "spine_03", "shield_back"]],
	"blade": [["edge", "hand_r", "sword_hand"], ["sheath", "pelvis", "sword_belt"]],
}
const RANGER := {
	"speed": [["swift_case", "Spine02", ""], ["swift_cuff", "RightForeArm", ""]],
	"power": [["heavy_case", "Spine02", ""], ["heavy_cuff", "RightForeArm", ""]],
}

static var _brooch_meshes := {}
var _brooches := [[], []]
var _stages := [0, 0]
var _parts := {}
var _key := "-"
var _pose := ""


static func sync(view: UnitView, key: String, hero: GameState.Hero = null) -> void:
	var trim: HeroGearView = view.get_meta("forge_trim") if view.has_meta("forge_trim") else null
	if trim == null:
		if key == "" and (hero == null or hero.relics.is_empty()):
			return
		trim = HeroGearView.new()
		view.set_meta("forge_trim", trim)
		trim._attach(view)
	trim._show(key, view.get_meta("gear_state", ""))
	if hero != null:
		for i in 2:
			var stage := HeroRelics.stage(hero, i)
			if stage != trim._stages[i]:
				trim._stages[i] = stage
				for j in trim._brooches[i].size():
					trim._brooches[i][j].visible = j < stage


func _attach(view: UnitView) -> void:
	var shield := view.model.find_child("shield_back", true, false) as MeshInstance3D
	if shield == null or shield.skin == null:
		return
	var rig := shield.get_node(shield.skeleton) as Skeleton3D
	# У следопытки в Skin запечён ещё и разворот относительно скелета.
	var binds := {}
	for i in shield.skin.get_bind_count():
		binds[shield.skin.get_bind_name(i)] = shield.skin.get_bind_pose(i)
	var kit := Models.make("hero_trim")
	var sets := KNIGHT if view.get_meta("model") == "hero_knight" else RANGER
	for key: String in sets:
		for spec: Array in sets[key]:
			var part := kit.find_child(spec[0], true, false) as MeshInstance3D
			var bone: String = spec[1]
			if part == null or not binds.has(bone):
				continue
			var item: Node3D
			if spec[2] != "":
				item = view.model.find_child(spec[2], true, false) as Node3D
				if item == null:
					continue
			var hold := BoneAttachment3D.new()
			rig.add_child(hold)
			hold.bone_name = bone
			part.owner = null
			part.reparent(hold, false)
			part.transform = binds[bone]
			view._meshes.append(part)
			_parts[part] = [key, item]
	kit.free()
	_attach_brooches(view, rig, binds, view.get_meta("model") == "hero_knight")
	# Вспышка, трафарет и их сброс при гибели должны охватывать и отделку.
	if not view.is_dead():
		view._bind_shell()


## Слева и справа по застёжке. С даром появляется чеканка, с усилением — самоцвет.
func _attach_brooches(view: UnitView, rig: Skeleton3D, binds: Dictionary, knight: bool) -> void:
	var bones := ["clavicle_l", "clavicle_r"] if knight else ["LeftShoulder", "RightShoulder"]
	for i in 2:
		var bone: String = bones[i]
		if not binds.has(bone):
			continue
		var hold := BoneAttachment3D.new()
		rig.add_child(hold)
		hold.bone_name = bone
		var side := -1.0 if i == 0 else 1.0
		var pin := Vector3(side * .29, 1.72, -.095) if knight else Vector3(side * .20, 1.755, -.03)
		var face := Basis(Vector3.RIGHT, -.58).rotated(Vector3.BACK, -side * .24)
		for layer in 3:
			var part := MeshInstance3D.new()
			part.name = "relic_%d_%d" % [i, layer]
			part.mesh = _brooch_mesh(i, layer)
			var offset: float = [0.0, .026, .052][layer]
			part.transform = binds[bone] * Transform3D(face, pin + face.y * offset)
			part.hide()
			hold.add_child(part)
			view._meshes.append(part)
			_brooches[i].append(part)


static func _brooch_mesh(slot: int, layer: int) -> CylinderMesh:
	var key := slot * 3 + layer
	if _brooch_meshes.has(key):
		return _brooch_meshes[key]
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 4 if slot == 0 else 6
	mesh.rings = 0
	mesh.bottom_radius = [.115, .09, .066][layer]
	mesh.top_radius = [.098, .078, .022][layer]
	mesh.height = [.046, .025, .044][layer]
	var mat := StandardMaterial3D.new()
	var gem := Color("57f4ff") if slot == 0 else Color("ff6340")
	mat.albedo_color = [Color("bb7031"), Color("ffda64"), gem][layer]
	mat.metallic = .35
	mat.roughness = .34
	if layer == 2:
		mat.emission_enabled = true
		mat.emission = gem * .7
	mesh.material = mat
	_brooch_meshes[key] = mesh
	return mesh


func _show(key: String, pose: String) -> void:
	if _key == key and _pose == pose:
		return
	_key = key
	_pose = pose
	for part: MeshInstance3D in _parts:
		var item: Node3D = _parts[part][1]
		part.visible = _parts[part][0] == key and (item == null or item.visible)
