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

var _parts := {}
var _key := ""
var _pose := ""


static func sync(view: UnitView, key: String) -> void:
	var trim: HeroGearView = view.get_meta("forge_trim") if view.has_meta("forge_trim") else null
	if trim == null:
		if key == "":
			return
		trim = HeroGearView.new()
		view.set_meta("forge_trim", trim)
		trim._attach(view)
	trim._show(key, view.get_meta("gear_state", ""))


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
	# Вспышка, трафарет и их сброс при гибели должны охватывать и отделку.
	if not view.is_dead():
		view._bind_shell()


func _show(key: String, pose: String) -> void:
	if _key == key and _pose == pose:
		return
	_key = key
	_pose = pose
	for part: MeshInstance3D in _parts:
		var item: Node3D = _parts[part][1]
		part.visible = _parts[part][0] == key and (item == null or item.visible)
