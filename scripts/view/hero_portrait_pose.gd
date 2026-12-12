extends RefCounted
## Меню и заставка используют ту же стойку и тот же хват, что и модель в бою.

static func stand(view: UnitView) -> void:
	equip(view, true)
	view.show_idle("guard")


static func equip(view: UnitView, drawn: bool) -> void:
	for part: String in ["sword_hand", "shield_hand", "sword_belt", "shield_back"]:
		var node := view.model.find_child(part, true, false) as Node3D
		if node != null:
			node.visible = drawn == part.ends_with("_hand")
