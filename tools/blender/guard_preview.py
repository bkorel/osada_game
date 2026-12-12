"""Проверка поз повторным импортом готового GLB. Запуск через build_guard_figures.py preview."""

import os
from math import radians, sin, cos

import bpy
from mathutils import Vector

from guard_motion import FPS, ATTACK, HIT, HEIGHT, turn
from kit import OUT, PREVIEW, reset


def check(rig, mesh, name, scale):
	scene = bpy.context.scene
	bones = rig.pose.bones
	ad = rig.animation_data
	for track in ad.nla_tracks:
		track.mute = True
	heavy = name == "guardian"
	hand = bones["hand_r"]
	left = bones["hand_l"]
	# Смещение второй ладони вдоль оси клинка в исходной позе привязки.
	offset = hand.bone.matrix_local.to_3x3().inverted() @ turn(-45, "X") @ Vector((0, 0, -.2*scale))
	assert all(len(v.groups) == 1 and v.groups[0].weight == 1 for v in mesh.data.vertices)
	deps = bpy.context.evaluated_depsgraph_get()
	for clip, length in [("idle", 120), ("walk", 32), ("run", 30), ("attack", ATTACK[name]), ("death", 60)]:
		ad.action = bpy.data.actions[clip]
		assert abs(ad.action.frame_range[1] - length) < .001
		error = between = 0
		floor = []
		reach = []
		for i in range(length+1):
			scene.frame_set(i)
			if not heavy:
				error = max(error, (hand.matrix @ offset - left.head).length)
			if i == 0:
				first = [p.matrix.copy() for p in bones]
			assert bones["root"].head.length < .0001
			assert all((p.matrix.to_scale() - Vector((1, 1, 1))).length < .0001 for p in bones)
			ev = mesh.evaluated_get(deps)
			floor.append(min(c[2] for c in ev.bound_box))
			if clip == "idle" and i == 0:
				head = mesh.vertex_groups["head"].index
				h = max(v.co.z for v in ev.data.vertices if any(g.group == head for g in v.groups))
				print(f"{name} высота в стойке {h:.4f} м")
				assert abs(h-HEIGHT[name]) < .01
			if clip == "attack":
				reach.append(max(c[1] for c in ev.bound_box))
			if not heavy and i < length:
				scene.frame_set(i, subframe=.5)
				between = max(between, (hand.matrix @ offset - left.head).length)
		if clip in ("idle", "walk", "run"):
			assert max((a-b).length for p, q in zip(bones, first) for a, b in zip(p.matrix, q)) < .0001
		assert min(floor) > -.001
		assert error < .0001 and between < .002
		grip = "жёсткая привязка" if heavy else f"хват {error*1000:.4f} мм, полукадр {between*1000:.3f} мм"
		print(f"{name} {clip} {length/FPS:.4f} с, низ {min(floor):.4f}…{max(floor):.4f} м, {grip}")
		if reach:
			frame = reach.index(max(reach))
			print(f"{name} максимум выноса {frame}/{length}, hit {HIT[name]:.2f}")
			assert abs(frame-length*HIT[name]) <= 1


def sheet(name, scale):
	scene = reset()
	scene.render.fps = FPS
	bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, name+".glb"), bone_heuristic="BLENDER")
	rig = bpy.data.objects[name]
	mesh = bpy.data.objects[name+"_mesh"]
	check(rig, mesh, name, scale)
	heavy = name == "guardian"
	attack = ATTACK[name]
	poses = [
		("idle", 0, 22), ("idle", 55, 144), ("walk", 1, 62), ("run", 7, -47),
		("attack", round(attack*(.22 if heavy else .32)), 42),
		("attack", round(attack*HIT[name]), 72),
		("attack", round(attack*(.71 if heavy else .74)), -16), ("death", 60, 53),
	]
	deps = bpy.context.evaluated_depsgraph_get()
	for index, (clip, frame, yaw) in enumerate(poses):
		rig.animation_data.action = bpy.data.actions[clip]
		scene.frame_set(frame)
		# Весь лист снимается за один проход. Стопы стоят на общем полу.
		data = bpy.data.meshes.new_from_object(mesh.evaluated_get(deps), preserve_all_data_layers=True, depsgraph=deps)
		ob = bpy.data.objects.new(clip+str(frame), data)
		scene.collection.objects.link(ob)
		data.transform(turn(yaw).to_4x4())
		x = [v.co.x for v in data.vertices]
		ob.location = ((1.5-index%4)*2.65 - (max(x)+min(x))*.5, -3.2 if index < 4 else 3.2, 0)
	mesh.hide_render = True
	bpy.ops.mesh.primitive_plane_add(size=70, location=(0, 0, -.005))
	floor = bpy.data.materials.new("пол")
	floor.diffuse_color = (.18, .225, .255, 1)
	bpy.context.object.data.materials.append(floor)
	world = bpy.data.worlds.new("небо")
	world.color = (.56, .64, .79)
	scene.world = world
	for yaw, power, color in [(128, 3.4, (1, .87, .7)), (-38, 2.2, (.68, .84, 1))]:
		bpy.ops.object.light_add(type="SUN", rotation=(radians(41), 0, radians(yaw)))
		sun = bpy.context.object.data
		sun.energy, sun.angle, sun.color = power, radians(14), color
	pitch = radians(26)
	bpy.ops.object.camera_add(location=(0, 16*cos(pitch), 1.04+16*sin(pitch)))
	cam = bpy.context.object
	cam.rotation_euler = (Vector((0, 0, 1.04))-cam.location).to_track_quat("-Z", "Y").to_euler()
	cam.data.type = "ORTHO"
	cam.data.ortho_scale = 10.8
	scene.camera = cam
	scene.render.engine = "CYCLES"
	scene.cycles.samples = 6
	scene.cycles.max_bounces = 2
	scene.cycles.use_denoising = True
	scene.render.resolution_x, scene.render.resolution_y = 1920, 1050
	scene.view_settings.view_transform = "AgX"
	scene.view_settings.look = "AgX - Medium High Contrast"
	os.makedirs(PREVIEW, exist_ok=True)
	scene.render.filepath = os.path.join(PREVIEW, name+"_poses.png")
	bpy.ops.render.render(write_still=True)
	print("PREVIEW", scene.render.filepath)
