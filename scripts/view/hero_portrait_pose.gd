extends RefCounted
## Стойка для портрета hero_knight на выборе героя и заставке.

static func stand(view: UnitView) -> void:
	view.show_idle()
	var player := view.player
	if player == null or not player.has_animation("attack3"):
		return
	player.play("attack3", 0.0)
	player.seek(player.current_animation_length * 0.72, true)
	player.pause()
	# В этом кадре подошвы на 15,7 см ниже начала координат скелета.
	view.model.position.y = 0.157
	var sword := view.model.find_child("sword_hand", true, false) as MeshInstance3D
	var skeleton := sword.get_node(sword.skeleton) as Skeleton3D
	var wrist := skeleton.find_bone("hand_r")
	if not sword.has_meta("portrait_grip"):
		sword.set_meta("attack_grip", sword.skin)
		var grip: Skin = sword.skin.duplicate()
		# В исходнике рукоять вытянута вдоль ладони. Кладём её поперёк
		# согнутых пальцев между проксимальными и средними фалангами.
		var turn := Basis(Vector3.RIGHT, PI / 2.0)
		var old_center := Vector3(-0.005, 0.042, -0.013)
		var palm := Vector3(-0.036, 0.068, 0.0)
		var correction := Transform3D(turn, palm - turn * old_center)
		for i in grip.get_bind_count():
			if grip.get_bind_name(i) == "hand_r":
				grip.set_bind_pose(i, correction * grip.get_bind_pose(i))
				break
		sword.set_meta("portrait_grip", grip)
	sword.skin = sword.get_meta("portrait_grip")
	var twist := Quaternion(Vector3.UP, deg_to_rad(52.0))
	skeleton.set_bone_pose_rotation(wrist, skeleton.get_bone_pose_rotation(wrist) * twist)
	sword.show()
	view.model.find_child("sword_belt", true, false).hide()


static func leave_stance(view: UnitView) -> void:
	view.model.position.y = 0.0
	var sword := view.model.find_child("sword_hand", true, false) as MeshInstance3D
	if sword != null and sword.has_meta("attack_grip"):
		sword.skin = sword.get_meta("attack_grip")
