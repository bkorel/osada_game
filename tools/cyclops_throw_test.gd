extends SceneTree
## Запуск после импорта с --fixed-fps 30 -s tools/cyclops_throw_test.gd -- [каталог кадров] [front].
## Два дальних броска с обычной перезарядкой, затем удар по воротам в упор.

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failed = true
		push_error(msg)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var output := args[0] if args.size() > 0 else ""
	var game := Game.new()
	root.add_child(game)
	game.args = {"cam": "0,47,13", "day": "11", "reveal": true}
	game.start("solo", 7)
	game.hud.hide()
	game.set_process(false)
	var actor := game.sim.spawn_enemy("cyclops", Vector3(0, 0, 47))
	actor.pos = Vector3(0, game.st.ground(0, 47), 47)
	actor.yaw = 0.0
	actor.cd = 0.4
	game.ready_view()
	var view: UnitView = game._enemies[actor.id]
	var rock := view.model.find_child("rock", true, false) as MeshInstance3D
	var seq := 0
	var frame := -1
	var launches := 0
	var last_hp := 0.0
	for tick in 520:
		await process_frame
		game._process(Defs.TICK)
		var front := args.size() > 1 and args[1] == "front" and seq < 3
		game.cam.global_position = actor.pos + (Vector3(0, 5, -13.5) if front else Vector3(13, 5, -1.8))
		game.cam.look_at(actor.pos + Vector3(0, 3.4, -0.5))
		game.cam.fov = 34
		await RenderingServer.frame_post_draw
		if actor.act_seq == 0:
			continue
		if seq != actor.act_seq:
			seq = actor.act_seq
			frame = 0
			var clip := "attack" if seq == 3 else "throw"
			_check(view.player.current_animation == clip, "Атака %d без %s" % [seq, clip])
			last_hp = game.st.structs[actor.target_struct].hp
			print("Атака %d, клип %s" % [seq, view.player.current_animation])
		if seq <= 2 and frame >= 7 and frame < 32:
			_check(rock.is_visible_in_tree() and rock.global_basis.x.length() > 0.99, "Глыба пропала до выпуска")
		if seq == 3 or frame >= 32:
			_check(not rock.visible, "Второй камень в руках")
		for shot: GameState.Shot in game.st.shots.values():
			if shot.foe_kind != "cyclops" or shot.owner != actor.id or shot.t > Defs.TICK:
				continue
			launches += 1
			var node: Node3D = game._shots[shot.id]
			var gap := rock.global_position.distance_to(node.global_position)
			print("Выпуск на кадре %d, разрыв %.5f м" % [frame, gap])
			_check(seq < 3 and frame == 32 and gap < 0.01, "Снаряд разошёлся с камнем в руках")
		if output != "" and ((seq == 1 and frame <= 49) or seq >= 2 and frame in [8, 24, 31, 32, 34]):
			var err := root.get_texture().get_image().save_png("%s/%d-%02d.png" % [output, seq, frame])
			_check(err == OK, "Не записался кадр")
		frame += 1
		if seq == 2 and frame == 105:
			var wall := game.st.structs[actor.target_struct]
			actor.pos = wall.pos + Vector3(0, 0, 3.25)
			actor.pos.y = game.st.ground(actor.pos.x, actor.pos.z)
			actor.cd = 0.5
		if seq == 3 and frame == 45:
			_check(game.st.structs[actor.target_struct].hp < last_hp, "Нет ближнего удара по стене")
			break
	_check(seq == 3 and launches == 2, "Нужны два броска и один удар")
	game.queue_free()
	# При --fixed-fps кадры идут быстрее звукового потока, даём ему отпустить ресурсы.
	var finish := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < finish:
		await process_frame
	print("CYCLOPS FAIL" if failed else "CYCLOPS ok")
	quit(1 if failed else 0)
