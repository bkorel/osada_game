"""Проверки геометрии и листы поз в Blender без открытой сцены."""

import itertools
import json
import struct
from math import radians
import os

import bmesh
import bpy
import numpy as np
import kit
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree


def visible(kind, obj):
	combat = kind.startswith("attack") or kind in ("guard", "spin", "charge", "shout", "death")
	return obj.name.split(".")[0] in ("KnightBody", "cape") or obj.name.split(".")[0].endswith("_hand") == combat


def coords(mesh):
	p = np.empty(len(mesh.vertices)*3, dtype=np.float32)
	mesh.vertices.foreach_get("co", p)
	return p.reshape(-1, 3)


def sheet(scene, arm, objects, dest, tag, shots, columns, scale=3.12, size=360, other=None):
	rows = (len(shots) + columns - 1) // columns
	deps = bpy.context.evaluated_depsgraph_get()
	for obj in objects:
		obj.hide_render = True
	copies = []
	for i, (name, f, yaw) in enumerate(shots):
		pitch, z = 8, 1.17
		if isinstance(yaw, tuple):
			yaw, pitch, z = yaw
		source, meshes = arm, objects
		if other and i // columns % 2 == 0:
			source, meshes = other
		source.animation_data.action = bpy.data.actions[name if source == arm else name + ".001"]
		scene.frame_set(f)
		for obj in meshes:
			if not visible(name, obj):
				continue
			mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(deps))
			o = bpy.data.objects.new("shot", mesh)
			scene.collection.objects.link(o)
			o.matrix_world = (Matrix.Translation(((columns/2 - i%columns - .5)*scale, 0,
								(rows/2 - i//columns - .5)*scale - z))
							  @ Matrix.Rotation(radians(-pitch), 4, "X") @ Matrix.Rotation(radians(yaw), 4, "Z"))
			if scale < 2:
				bm = bmesh.new()
				bm.from_mesh(mesh)
				orientation = o.matrix_world.to_3x3()
				crop = [v for v in bm.verts if abs((orientation @ v.co).z - z) > scale*.49
						or abs((orientation @ v.co).x) > scale*.49]
				bmesh.ops.delete(bm, geom=crop, context="VERTS")
				bm.to_mesh(mesh)
				bm.free()
			copies.append(o)
	cam = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
	scene.collection.objects.link(cam)
	cam.location = (0, 8, 0)
	cam.rotation_euler = Vector((0, -1, 0)).to_track_quat("-Z", "Y").to_euler()
	cam.data.type = "ORTHO"
	cam.data.ortho_scale = max(rows, columns) * scale
	scene.camera = cam
	sun = bpy.data.objects.new("light", bpy.data.lights.new("light", "SUN"))
	sun.rotation_euler = (radians(48), radians(8), radians(150))
	sun.data.energy = 3.2
	scene.collection.objects.link(sun)
	scene.world = bpy.data.worlds.new("sky")
	scene.world.use_nodes = True
	bg = next(n for n in scene.world.node_tree.nodes if n.type == "BACKGROUND")
	bg.inputs["Color"].default_value = (.5, .62, .78, 1)
	bg.inputs["Strength"].default_value = .9
	scene.render.engine = "BLENDER_EEVEE"
	scene.render.resolution_x = columns*size
	scene.render.resolution_y = rows*size
	scene.view_settings.view_transform = "Standard"
	scene.render.filepath = os.path.join(dest, tag + ".png")
	bpy.ops.render.render(write_still=True)
	for o in [*copies, sun, cam]:
		bpy.data.objects.remove(o, do_unlink=True)


def check_glb(path):
	"""Контракт именно экспортированного ресурса, включая слой цвета экипировки."""
	with open(path, "rb") as stream:
		stream.seek(12)
		size, tag = struct.unpack("<I4s", stream.read(8))
		assert tag == b"JSON"
		data = json.loads(stream.read(size))
	nodes = data["nodes"]
	expect = {"KnightBody", "sword_belt", "sword_hand", "shield_back", "shield_hand", "cape"}
	assert {o["name"] for o in nodes if "mesh" in o and o.get("skin") == 0} == expect
	joints = {nodes[i]["name"] for i in data["skins"][0]["joints"]}
	assert len(joints) == 30 and {"hand_r", "hand_l", "head"} <= joints
	assert not data.get("textures")
	tris = 0
	for mesh in data["meshes"]:
		for p in mesh["primitives"]:
			assert {"COLOR_0", "JOINTS_0", "WEIGHTS_0"} <= p["attributes"].keys(), mesh["name"]
			tris += data["accessors"][p["indices"]]["count"] // 3
	assert tris <= 15000
	clips = {a["name"]: a for a in data["animations"]}
	assert set(clips) == {"idle", "guard", "walk", "run", "attack", "attack2", "attack3",
						  "work", "shoot", "spin", "charge", "shout", "death"}
	for name in ("attack", "attack2", "attack3"):
		index = clips[name]["samplers"][0]["input"]
		assert abs(data["accessors"][index]["max"][0] - .36) < 1e-5
	print(f"GLB {tris} треугольников, {len(joints)} кости, {len(clips)} клипов, COLOR_0 есть")


def inspect(scene, arm, objects):
	"""Сверяем позы на стыках и пересечения видимых предметов с телом.
	Допустимы точки крепления плаща, скоб, подвеса ножен и хват в пальцах.
	"""
	deps = bpy.context.evaluated_depsgraph_get()
	polys = {o.name: [tuple(p.vertices) for p in o.data.polygons] for o in objects}
	rest = coords(objects[0].data)
	assert abs(rest[:, 2].max() - 2.25) < .001
	arm.animation_data.action = bpy.data.actions["guard"]
	scene.frame_set(0)
	ready = coords(objects[0].evaluated_get(deps).data)
	print("Рост в стойке %.3f м" % ready[:, 2].max())
	arm_faces = [face for face in polys["KnightBody"] if abs(rest[face[0],0]) > .566 and rest[face[0],2] > 1.28]
	torso = [face for face in polys["KnightBody"] if abs(rest[face[0],0]) < .27 and rest[face[0],2] > 1.08]
	for action in bpy.data.actions:
		kind = action.name
		arm.animation_data.action = action
		seen = [o for o in objects if visible(kind, o)]
		contacts = {}
		floor = []
		last = round(action.frame_range.y)
		for tick in range(2 * last + 1):
			f = tick / 2
			scene.frame_set(int(f), subframe=f % 1)
			trees = {}
			for obj in seen:
				n = obj.name
				p = coords(obj.evaluated_get(deps).data)
				if obj == objects[0]:
					floor.append(float(p[:, 2].min()))
					torso_tree = BVHTree.FromPolygons(p.tolist(), torso)
					pairs = torso_tree.overlap(BVHTree.FromPolygons(p.tolist(), arm_faces))
					if pairs:
						contacts.setdefault("предплечье/корпус", set()).add(f)
					if f == 0:
						first = p
						if kind not in ("walk", "run"):
							assert np.max(np.abs(first - ready)) < .0001, kind
					if kind.startswith("attack") and f.is_integer():
						feet = rest[:, 2] < .14
						assert np.max(np.abs(first[feet] - p[feet])) < .0001, (kind, f)
					if f == last and kind != "death":
						assert np.max(np.abs(first - p)) < .0001, kind
				if kind == "death" and f == last:
					if n.endswith("_hand"):
						assert abs(p[:, 2].min()) < .002, n
					if n == "KnightBody":
						assert p[rest[:, 0] > .82, 2].min() < .01
						assert p[rest[:, 0] < -.82, 2].min() < .21
				if p[:, 2].min() < -.001:
					contacts.setdefault(n + "/пол", set()).add(f)
				trees[n] = BVHTree.FromPolygons(p.tolist(), polys[n])
			for a, b in itertools.combinations(trees, 2):
				hits = trees[a].overlap(trees[b])
				if b == "shield_back" and a == "KnightBody":
					straps = {(j - len(polys[b])) // 6 for _, j in hits}
					assert {-4, -3, -2, -1} <= straps, (kind, f, straps)
				for i, j in hits:
					if a == "KnightBody":
						x, y, z = rest[polys[a][i][0]]
						if b == "shield_back" and j >= len(polys[b]) - 24 and z > 1.10 and y < -.05 and abs(x) < .24:
							continue
						if b == "sword_belt" and j >= len(polys[b]) - 6 and z > .89 and abs(x) < .36:
							continue
						if b == "cape" and z > 1.4:
							continue
						# У меча первые 25 граней — клинок. У щита в конце скоба и ремешок.
						if b == "sword_hand" and x > .82 and j >= 25:
							continue
						if b == "shield_hand" and x < -.82 and j >= len(polys[b]) - 64:
							continue
					# В конце меша щита скоба (10 граней), две опоры и четыре ремня.
					if a == "shield_back" and b == "cape" and i >= len(polys[a]) - 46:
						continue
					contacts.setdefault(a + "/" + b, set()).add(f)
		issues = {k: sorted(v) if len(v) < 10 else len(v) for k, v in contacts.items()}
		print("%s %d поз с промежуточными, низ %.4f…%.4f м, пересечения %s" %
			  (kind, len(floor), min(floor), max(floor), issues or "нет"), flush=True)
		assert not any("пол" not in k and "cape" not in k for k in contacts), (kind, issues)


def preview(scene, arm, objects, dest):
	os.makedirs(dest, exist_ok=True)
	kit.PREVIEW = dest
	for track in arm.animation_data.nla_tracks:
		track.mute = True
	for kind, frame, yaw in (("guard", 0, 8), ("guard", 0, 80), ("idle", 0, 155),
							 ("attack", 7, 32), ("run", 6, 52), ("run", 14, 93), ("death", 64, 78)):
		arm.animation_data.action = bpy.data.actions[kind]
		for obj in objects:
			obj.hide_render = not visible(kind, obj)
		kit.preview(kind + str(yaw), [o for o in objects if not o.hide_render], yaw=yaw,
					pitch=9, frame=frame, size=(840, 840), zoom=1.16)
	move = [("walk", [0, 12, 23, 37]), ("run", [0, 5, 10, 15]), ("death", [10, 29, 44, 64])]
	for tag, yaw in (("moves", -66), ("front", 14)):
		sheet(scene, arm, objects, dest, tag, [(name, f, yaw) for name, fs in move for f in fs], 4)
	attacks = ("attack", "attack2", "attack3")
	sheet(scene, arm, objects, dest, "swings",
		  [(name, f, 25) for name in attacks for f in (3, 7, 10, 14)], 4, 3.55)
	special = [("charge", [0, 10, 19]), ("shout", [9, 26, 38]), ("spin", [8, 18, 29]),
			   ("shoot", [3, 10, 15]), ("work", [7, 17, 21])]
	sheet(scene, arm, objects, dest, "special",
		  [(name, f, 35) for name, fs in special for f in fs], 3, 4.25, 370)
	inspect(scene, arm, objects)


def grip(scene, arm, objects, dest):
	for track in arm.animation_data.nla_tracks:
		track.mute = True
	angles = [(0, 0, 1.15), (-90, 0, 1.15), (0, 90, .25), (34, 10, 1.15)]
	sheet(scene, arm, objects, dest, "guard", [("guard", 0, a) for a in angles], 2, 2.64, 570)
	sheet(scene, arm, objects, dest, "arms", [("guard", 0, a) for a in
		  [(-106, 19, 1.35), (64, 15, 1.33), (-13, 63, .42), (10, -31, 1.33)]], 2, 1.53, 530)
	sheet(scene, arm, objects, dest, "attack", [("attack", f, a) for a in angles[:3]
		  for f in (0, 4, 7, 11, 14, 18)], 6, 3.32, 312)
	inspect(scene, arm, objects)

	previous = os.path.join(os.path.dirname(dest), "v1", "hero_knight.glb")
	if os.path.isfile(previous):
		all_objects = set(scene.objects)
		bpy.ops.import_scene.gltf(filepath=previous)
		imported = set(scene.objects) - all_objects
		old = next(o for o in imported if o.type == "ARMATURE")
		for track in old.animation_data.nla_tracks:
			track.mute = True
		old_objects = [o for o in imported if o.type == "MESH"]
		for o in old_objects:
			o.hide_render = True
		sheet(scene, arm, objects, dest, "compare", [("guard", 0, a) for a in angles]*2, 4,
			  2.64, 394, (old, old_objects))


def study(scene, arm, objects, dest):
	for track in arm.animation_data.nla_tracks:
		track.mute = True
	angles = [(0, 0, 1.15), (-90, 0, 1.15), (0, 90, .25), (34, 10, 1.15)]
	sheet(scene, arm, objects, dest, "guard", [("guard", 0, a) for a in angles], 2, 2.64, 475)
	sheet(scene, arm, objects, dest, "death", [("death", f, a) for a in [(87, 0, .93), (0, 26, .94), (-63, 10, .94)]
		  for f in (12, 33, 47, 57, 65, 78)], 6, 4.52, 340)
	sheet(scene, arm, objects, dest, "attacks", [(name, f, (50, 12, 1.29)) for name in ("attack", "attack2", "attack3")
		  for f in (0, 3, 5, 7, 10, 14)], 6, 4.12, 316)
	sheet(scene, arm, objects, dest, "charge", [("charge", f, a) for a in angles[:3]
		  for f in (1, 5, 11, 20, 25)], 5, 2.95, 300)
	sheet(scene, arm, objects, dest, "back", [("run", f, (yaw, 7, 1.11)) for yaw in (85, 165)
		  for f in (0, 4, 7, 11, 14)], 5, 2.68, 324)
	sheet(scene, arm, [o for o in objects if o.name != "cape"], dest, "back_bare",
		  [(name, f, (yaw, 7, 1.3)) for name, f in (("idle", 0), ("run", 9)) for yaw in (92, 130, 180)], 3, 2.45, 402)
	sheet(scene, arm, objects, dest, "motion", [(name, f, (24, 6, 1.15))
		  for name, fs in (("run", (0, 3, 5, 9, 12, 16)), ("shoot", (0, 4, 7, 11, 14, 17)),
						   ("work", (0, 7, 11, 17, 21, 26))) for f in fs], 6, 2.85, 250)
	sheet(scene, arm, objects, dest, "ground", [("death", 78, a) for a in
		  [(90, 0, .38), (-90, 0, .38), (0, 0, .38), (0, 76, -.43)]], 2, 4.65, 655)
	sheet(scene, arm, objects, dest, "attack2", [("attack2", f, a) for a in
		  [(5, 6, 1.33), (85, 7, 1.33), (0, 78, .05)] for f in (3, 5, 6, 7, 10, 15)], 6, 3.92, 317)
	inspect(scene, arm, objects)
