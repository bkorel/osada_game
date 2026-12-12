extends "res://tools/ability_auto_test.gd"
## -s tools/camera_walk_test.gd после импорта, с блокировкой Godot и пределом времени.

const DT := 0.05


func _run() -> void:
	_setup(false)
	game.cam = Camera3D.new()
	game.add_child(game.cam)
	game.fx = Fx.new()
	game.add_child(game.fx)
	game._aim_mark = MeshInstance3D.new()
	game._aim_mark.mesh = ImmediateMesh.new()
	game.add_child(game._aim_mark)
	game._kb_aim = true
	game._cam_at = START
	await process_frame
	for degrees: int in [0, 45, -45, 90, -90, 180]:
		game._cam_yaw = deg_to_rad(degrees)
		game._cam_yaw_goal = game._cam_yaw
		game._yaw_back = 10.0
		game._update_camera(0.0)
		_walk()
	# Поворот и возврат проходят через разные углы между фиксированными положениями.
	game._cam_yaw = 0.0
	game._cam_yaw_goal = PI / 4.0
	game._update_camera(0.5)
	_check(is_equal_approx(game._cam_yaw, deg_to_rad(22.5)), "нет промежуточного угла")
	_walk()
	game._yaw_back = 0.0
	game._update_camera(0.2)
	_check(is_equal_approx(game._cam_yaw, deg_to_rad(13.5)), "нет плавного возврата")
	_walk()
	game._update_camera(1.0)
	_check(is_zero_approx(game._cam_yaw), "камера не вернулась")
	_walk()
	_tower_input()
	_dash()
	game.free()
	print("CAMERA_WALK ok" if failures == 0 else "CAMERA_WALK FAIL")
	quit(0 if failures == 0 else 1)


func _walk() -> void:
	for h: GameState.Hero in [hero, partner]:
		game.my_id = h.id
		step = "%s, %.1f°" % [h.look, rad_to_deg(game._cam_yaw)]
		_step(h, [KEY_W], Vector2.UP)
		_step(h, [KEY_UP], Vector2.UP)
		_step(h, [KEY_S], Vector2.DOWN)
		_step(h, [KEY_DOWN], Vector2.DOWN)
		_step(h, [KEY_A], Vector2.LEFT)
		_step(h, [KEY_LEFT], Vector2.LEFT)
		_step(h, [KEY_D], Vector2.RIGHT)
		_step(h, [KEY_RIGHT], Vector2.RIGHT)
		_step(h, [KEY_W, KEY_D], Vector2(1, -1))
		_step(h, [KEY_DOWN, KEY_LEFT], Vector2(-1, 1))
		_check(game._movement_input() == Vector3.ZERO, "шаг после отпускания клавиш")
	game.my_id = hero.id


func _step(h: GameState.Hero, keys: Array[Key], expected: Vector2) -> void:
	h.pos = START
	h.pos.y = game.st.ground(START.x, START.z)
	h.mark = h.pos
	for key: Key in keys:
		_key_down(key, true)
	game._input_frame(DT)
	for key: Key in keys:
		_key_down(key, false)
	_project(h.pos - START, expected, Defs.HERO_SPEED * DT)


func _project(delta: Vector3, expected: Vector2, distance: float) -> void:
	# Высоту задаёт рельеф. Сравниваем горизонтальный шаг в центре кадра,
	# учитывая сокращение вертикальной оси экрана из-за наклона камеры.
	delta.y = 0.0
	_check(absf(delta.length() - distance) < 0.0001, "длина шага %s вместо %s" % [delta.length(), distance])
	var center := game._cam_at
	var screen := game.cam.unproject_position(center + delta) - game.cam.unproject_position(center)
	expected.y *= game.cam.global_basis.z.y
	_check(screen.normalized().distance_to(expected.normalized()) < 0.001,
		"на экране %s вместо %s" % [screen.normalized(), expected.normalized()])


func _tower_input() -> void:
	step = "Выбор и прицел башни"
	game._cam_yaw = -PI / 2.0
	for tower: GameState.Struct in game.st.structs:
		if tower.weapon == "":
			continue
		hud.open_choice(tower)
		_key_down(KEY_UP, true)
		_check(game._movement_input() == Vector3.ZERO, "стрелка в меню двигает героя")
		_key_down(KEY_UP, false)
		hud.close_choice()
		hero.mount = tower.id
		hero.pos = tower.pos
		game._aim = tower.pos
		game._cam_at = tower.pos
		game._update_camera(0.0)
		_key_down(KEY_UP, true)
		game._input_frame(DT)
		_key_down(KEY_UP, false)
		_project(game._aim - tower.pos, Vector2.UP, 34.0 * DT)
		_check(hero.pos == tower.pos, "прицел сдвинул героя")
		game.terrain = TerrainView.new()
		game.terrain.map = game.map
		game.add_child(game.terrain)
		var motion := InputEventMouseMotion.new()
		motion.position = root.get_visible_rect().get_center()
		root.push_input(motion, true)
		game._input_frame(DT)
		var cursor := game.get_viewport().get_mouse_position()
		_check(not game._kb_aim and game.cam.unproject_position(game._aim).distance_to(cursor) < 0.1,
			"после движения мыши прицел не вернулся к курсору")
		hero.mount = -1
		return
	_check(false, "нет башни с орудием")


func _dash() -> void:
	step = "Рывок со щитом"
	hero.ability_levels[1] = 1
	hero.pos = Vector3(1, game.st.ground(1, 41), 41)
	hero.mark = hero.pos
	var start := hero.pos
	game._cam_at = start
	game._cam_yaw = PI / 2.0
	game._update_camera(0.0)
	paused = true
	_key_down(KEY_DOWN, true)
	_key_down(KEY_2, true)
	_key_down(KEY_2, false)
	_key_down(KEY_DOWN, false)
	_check(hero.pos == start and hero.ability_cd[1] == 0.0, "рывок на паузе")
	paused = false
	_key_down(KEY_DOWN, true)
	_key_down(KEY_2, true)
	_key_down(KEY_2, false)
	_key_down(KEY_DOWN, false)
	_check(hero.ability_cd[1] > 0.0, "рывок не сработал")
	_project(hero.pos - start, Vector2.DOWN, Defs.SHIELD_RANGE)
