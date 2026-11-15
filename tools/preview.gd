extends SceneTree

const ModelsLib := preload("res://scripts/view/models.gd")
# Снимок моделей в самом Godot: godot --path . -s tools/preview.gd -- out.png model[:анимация[:секунда]] ...
# Необязательные ключи: yaw=35 pitch=30 dist=1.0

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	var yaw := 35.0
	var pitch := 30.0
	var dist := 1.0
	var root3 := Node3D.new()
	root.add_child(root3)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.25, 0.42, 0.72)
	sky_mat.sky_horizon_color = Color(0.66, 0.74, 0.82)
	sky_mat.ground_horizon_color = Color(0.5, 0.52, 0.45)
	sky_mat.ground_bottom_color = Color(0.2, 0.24, 0.18)
	sky.sky_material = sky_mat
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.ssao_enabled = true
	env.environment = e
	root3.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -40, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	root3.add_child(sun)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200, 200)
	floor.mesh = plane
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.30, 0.42, 0.22)
	floor.material_override = fm
	root3.add_child(floor)
	var x := 0.0
	var box := AABB()
	var first := true
	for i in range(1, args.size()):
		var a: String = args[i]
		if a.begins_with("yaw="):
			yaw = float(a.substr(4)); continue
		if a.begins_with("pitch="):
			pitch = float(a.substr(6)); continue
		if a.begins_with("dist="):
			dist = float(a.substr(5)); continue
		var parts := a.split(":")
		var packed: PackedScene = load("res://assets/models/%s.glb" % parts[0])
		if packed == null:
			print("НЕТ МОДЕЛИ ", parts[0]); continue
		var node: Node3D = packed.instantiate()
		ModelsLib.fix(node)
		root3.add_child(node)
		var bb := _aabb(node)
		node.position.x = x - bb.position.x
		x += bb.size.x + 0.6
		var player: AnimationPlayer = node.find_child("AnimationPlayer", true, false)
		var names := player.get_animation_list() if player else PackedStringArray()
		print(parts[0], " узлы=", _count(node), " анимации=", names, " размер=", bb.size)
		if player and parts.size() > 1 and player.has_animation(parts[1]):
			player.play(parts[1])
			player.seek(float(parts[2]) if parts.size() > 2 else 0.0, true)
			player.pause()
		bb.position.x += node.position.x
		box = bb if first else box.merge(bb)
		first = false
	var cam := Camera3D.new()
	cam.fov = 35
	root3.add_child(cam)
	var center := box.get_center()
	var r := maxf(box.size.length() * 0.5, 0.5)
	var ya := deg_to_rad(yaw)
	var pa := deg_to_rad(pitch)
	cam.position = center + Vector3(sin(ya) * cos(pa), sin(pa), -cos(ya) * cos(pa)) * r * 3.4 * dist
	cam.look_at(center)
	cam.current = true
	for _i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print("СНИМОК ", out)
	quit()


func _aabb(node: Node) -> AABB:
	var out := AABB()
	var first := true
	for m in node.find_children("*", "MeshInstance3D", true, false):
		var bb: AABB = m.global_transform * m.get_aabb()
		out = bb if first else out.merge(bb)
		first = false
	return out


func _count(node: Node) -> int:
	var n := 1
	for c in node.get_children():
		n += _count(c)
	return n
