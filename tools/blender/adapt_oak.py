"""Дубовый страж. tools/blender.sh adapt_oak.py meshy_output [study=/tmp/oak-study]

Источник — knight_oak.{meshyrig,walk,run}.glb. Движения снимаем с исходного
скелета в мировых осях до запекания сантиметров. В игре переключаются сразу
обе пары мешей. В death ручной комплект видим с первого кадра до конца.
study= сохраняет GLB и листы поз вне игры. Без опций собирается игровая модель.
Для портрета достаточно guard без смещения и доворота кисти.
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit
import oak_cloth
import oak_gear
import oak_motion
import oak_motion_check

ARGS = sys.argv[sys.argv.index("--") + 1:]
SOURCE = os.path.abspath(ARGS[0] if ARGS else "meshy_output")
TURN = Matrix.Rotation(math.pi, 4, "Z")
NAMES = {"Hips": "pelvis", "Spine02": "spine_01", "Spine01": "spine_02",
		 "Spine": "spine_03", "Head": "head", "neck": "neck_01"}
for prefix, side in (("Right", "r"), ("Left", "l")):
	for src, dest in zip(("Shoulder", "Arm", "ForeArm", "Hand", "UpLeg", "Leg", "Foot", "ToeBase"),
						 ("clavicle", "upperarm", "lowerarm", "hand", "thigh", "calf", "foot", "ball")):
		NAMES[prefix + src] = dest + "_" + side


def source(kind):
	scene = kit.reset()
	bpy.ops.import_scene.gltf(filepath=os.path.join(SOURCE, "knight_oak." + kind + ".glb"))
	arm = next(o for o in scene.objects if o.type == "ARMATURE")
	body = next(o for o in scene.objects if o.type == "MESH")
	return scene, arm, body


def gait(kind):
	scene, arm, _ = source(kind)
	world = TURN @ arm.matrix_world
	rest = {b.name: (world @ b.matrix_local).to_quaternion().inverted() for b in arm.data.bones}
	frames = []
	for i in range(1, round(arm.animation_data.action.frame_range.y) + 1):
		scene.frame_set(i)
		rot = {NAMES.get(b.name, b.name): (world @ b.matrix).to_quaternion() @ rest[b.name]
			   for b in arm.pose.bones}
		frames.append((world @ arm.pose.bones["Hips"].head, rot))
	return frames


def simplify(body, budget):
	mesh = body.data
	bm = bmesh.new()
	bm.from_mesh(mesh)
	bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=.0003)
	bm.to_mesh(mesh)
	bm.free()
	# Оставляем больше граней под лицо, бороду и пальцы.
	if kit.tris(body) > budget:
		group = body.vertex_groups.new(name="simplify")
		group.add([v.index for v in mesh.vertices if v.co.z < 1.68 and abs(v.co.x) < .84], 1, "REPLACE")
		mod = body.modifiers.new("simplify", "DECIMATE")
		mod.ratio = budget / kit.tris(body)
		mod.vertex_group = group.name
		mod.vertex_group_factor = 3
		bpy.context.view_layer.objects.active = body
		bpy.ops.object.modifier_apply(modifier=mod.name)
	for p in mesh.polygons:
		p.use_smooth = True
	if mesh.has_custom_normals:
		bpy.ops.mesh.customdata_custom_splitnormals_clear()


def paint(mesh):
	image = next(n.image for n in mesh.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")
	w, h = image.size
	raw = np.empty(w * h * 4, dtype=np.float32)
	image.pixels.foreach_get(raw)
	pixels = raw.reshape(h, w, 4)
	uv = np.empty(len(mesh.loops) * 2, dtype=np.float32)
	mesh.uv_layers.active.data.foreach_get("uv", uv)
	uv = uv.reshape(-1, 2)
	# Заходим чуть внутрь грани, чтобы на швах не захватить соседний остров.
	centers = uv.reshape(-1, 3, 2).mean(axis=1).repeat(3, axis=0)
	u, v = (uv * .86 + centers * .14).T
	rgb = pixels[(v * h).astype(int) % h, (u * w).astype(int) % w, :3]
	colors = np.ones((len(uv), 4), dtype=np.float32)
	colors[:, :3] = np.where(rgb < .04045, rgb / 12.92, ((rgb + .055) / 1.055) ** 2.4)
	attr = mesh.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
	attr.data.foreach_set("color", colors.ravel())
	mesh.color_attributes.active_color = attr
	mesh.uv_layers.remove(mesh.uv_layers.active)
	mesh.materials.clear()
	mesh.materials.append(kit.MAT())
	mesh.materials.append(kit.METAL())
	for p, (r, g, b) in zip(mesh.polygons, rgb.reshape(-1, 3, 3).mean(axis=1)):
		if .22 < p.center.z < 1.68 and (r > .48 and g > b * 1.3 or b > .33 and b < r * 1.65):
			p.material_index = 1


def close_hand(v, side):
	# У Meshy кисть расправлена, пальцев на риге нет. Длина дуги отсчитывается
	# от костяшек, большой палец с другой стороны прижимает рукоять.
	x, y, z = v.co
	u = abs(x) - .914
	if side > 0:
		v.co.x += min(.024, max(0, (x - .815) * .32))
		# Край латной перчатки остаётся под гардой.
		if y > .045:
			v.co.y = .045 + .026 * math.tanh((y - .045) / .026)
	if u <= 0:
		return
	if y > .056:
		v.co.x -= side * .56 * u
		v.co.y -= u * .47
		v.co.z -= u * .75
		return
	angle = min(3.9, u / .045)
	radius = .046 + (z - 1.539) * .75
	v.co.x = side * ((.938 if side > 0 else .914) + radius * math.sin(angle))
	v.co.z = 1.493 + radius * math.cos(angle)


def armor(body):
	# Пластины двигаются целиком. На швах оставляем мягкие переходы,
	# исключая влияние соседней руки на кирасу и бороду.
	body.vertex_groups.clear()

	def bind(i, name, weight):
		if weight > 0:
			group = body.vertex_groups.get(name) or body.vertex_groups.new(name=name)
			group.add([i], weight, "REPLACE")

	for v in body.data.vertices:
		x, y, z = v.co
		side = "_r" if x > 0 else "_l"
		# Скругляем внутреннюю кромку левого наруча у сгиба локтя.
		if -.42 < x < -.194 and 1.45 < z < 1.65 and y > .095:
			edge = min(1, (z - 1.45)/.055, (1.65 - z)/.065, (-.194 - x)/.05, (x+.42)/.07)
			v.co.y -= edge * (y - .095) * .63
		if -.68 < x < -.55 and 1.4 < z < 1.52:
			v.co.z += max(0, 1 - abs(x+.595)/.073) * max(0, 1.48-z) * .83
		x = abs(x)
		if x > .83 and z > 1.3:
			close_hand(v, 1 if side == "_r" else -1)
		# Лицевая часть наколенника и верх наплечника следуют за одной костью.
		if .525 < z < .724 and y > .109 and x > .1:
			bind(v.index, "thigh" + side, 1)
			continue
		if z > 1.32 and x > .21 and z < 1.76:
			edge = .362 + .051 * min(1, max(0, (z - 1.54) / .102))
			zones = [(.24, .055, "spine_03"), (edge, .065, "clavicle" + side),
					 (.524, .045, "upperarm" + side), (.812, .035, "lowerarm" + side),
					 (2, 0, "hand" + side)]
			d = x
		elif z < .99:
			zones = [(.206, .05, "foot" + side), (.613, .045, "calf" + side),
					 (.88, .107, "thigh" + side), (2, 0, "pelvis")]
			d = z
		else:
			zones = [(1.19, .055, "pelvis"), (1.29, .046, "spine_01"),
					 (1.67, .044, "spine_03"), (3, 0, "head")]
			d = z
		for i, (end, fade, name) in enumerate(zones):
			if d <= end + fade:
				t = max(0, (d - end + fade) / (2 * fade)) if fade else 0
				bind(v.index, name, 1 - t)
				if t > 0:
					bind(v.index, zones[i + 1][2], t)
				break


def cloth_pivots(arm):
	# Две метки направления взгляда Meshy не имеют весов. Переносим их
	# к вороту и подолу. Края и середина ткани получают свои кости.
	bpy.context.view_layer.objects.active = arm
	bpy.ops.object.mode_set(mode="EDIT")
	bones = arm.data.edit_bones
	for src, name, parent, y, z in (("headfront", "mantle", "spine_03", -.21, 1.7),
								   ("head_end", "hem", "mantle", -.38, 1.17)):
		b = bones[src]
		b.use_connect = False
		b.name = name
		b.parent = bones[parent]
		b.head, b.tail = (0, y, z), (0, y, z - .39)
		b.roll = 0
	oak_cloth.pivots(bones)
	bpy.ops.object.mode_set(mode="OBJECT")


def back_shield():
	# Щит и ремни в системе кирасы, симуляция ткани не меняет ни одной вершины.
	shield = oak_gear.make_shield()
	frame = kit._xf((0, -.418, 1.436), (21, 0, 180))
	shield.data.transform(frame)
	parts = [shield]
	for sign in (-1, 1):
		# Концы входят в тыльную сторону поля на 7 мм, второй конец — в кирасу.
		x = sign * .102
		for h, z in ((.143, 1.57), (-.143, 1.334)):
			end = frame @ Vector((-x, .084, h))
			start = Vector((x, -.151, z))
			axis = start - end
			angle = math.degrees(math.atan2(axis.z, axis.y))
			parts.append(kit.box((.055, axis.length, .027), (end + start) / 2, kit.P.leather_dark,
								 rot=(angle, 0, 0), bevel=0, mat=kit.LEATHER()))
	return kit.join(parts, "shield_back")


def scabbard():
	# Ножны заменяют открытую часть лезвия на поясе.
	obj = oak_gear.make_sword()
	mesh = obj.data
	color = mesh.color_attributes["Col"]
	for p in mesh.polygons:
		if p.center.z < -.16:
			for i in p.loop_indices:
				color.data[i].color = (*kit.rgb(kit.P.brass if p.center.z < -.86 else kit.P.leather_dark), 1)
	for v in mesh.vertices:
		if v.co.z < -.16:
			v.co.x *= 1.21
			v.co.y *= 1.6
	return obj


def forearm_shield():
	# Начало координат — в скобе. Поле сдвинуто к локтю, под наручом
	# оставляем глубину. Последние 22 грани oak_gear — скоба и её опоры.
	shield = oak_gear.make_shield()
	mesh = shield.data
	handle = {i for p in list(mesh.polygons)[-22:] for i in p.vertices}
	for v in mesh.vertices:
		if v.index not in handle:
			v.co.x -= .135
			v.co.y += .122
			v.co.z -= .058
		elif v.co.y > .075:
			v.co.y += .111
	# Кожаная петля на тыльной стороне охватывает середину наруча.
	profile = [(.206, -.115), (.014, -.115), (-.052, -.084), (-.075, -.032),
			   (-.075, .032), (-.05, .087), (.014, .115), (.206, .115)]
	parts = [shield]
	for (a, b), (c, d) in zip(profile, profile[1:]):
		angle = math.degrees(math.atan2(d-b, c-a))
		parts.append(kit.box((.052, math.hypot(d-b, c-a) + .007, .014),
							 (-.193, (a+c)/2, (b+d)/2), kit.P.leather_dark, bevel=0,
							 rot=(angle, 0, 0), mat=kit.LEATHER()))
	return kit.join(parts, "shield_hand")


def gear(arm):
	def mount(obj, name, bone, at, rot):
		obj.name = name
		colors = obj.data.color_attributes
		colors.active_color = colors["Col"]
		colors.render_color_index = colors.active_color_index
		obj.data.transform(kit._xf(at, rot))
		group = obj.vertex_groups.new(name=bone)
		group.add(list(range(len(obj.data.vertices))), 1, "REPLACE")
		obj.parent = arm
		obj.modifiers.new("Armature", "ARMATURE").object = arm
		return obj

	cape = mount(oak_gear.make_cape(), "cape", "mantle", (0, -.185, 1.722), (-3, 0, 0))
	oak_cloth.weights(cape)
	belt = scabbard()
	belt.data.transform(kit._xf((-.409, -.018, 1.015), (0, 35, 78)))
	loop = kit.box((.065, .082, .32), (-.34, -.065, .986), kit.P.leather_dark, bevel=0,
				   rot=(-23, 33, 0), mat=kit.LEATHER())
	belt = kit.join([belt, loop], "sword_belt")
	return [
		mount(oak_gear.make_sword(), "sword_hand", "hand_r", (.938, -.009, 1.493), (90, 0, 0)),
		mount(belt, "sword_belt", "pelvis", (0, 0, 0), (0, 0, 0)),
		mount(forearm_shield(), "shield_hand", "hand_l", (-.914, -.009, 1.493), (90, 0, 180)),
		mount(back_shield(), "shield_back", "spine_03", (0, 0, 0), (0, 0, 0)),
		cape,
	]


def build():
	motion = {kind: gait(kind) for kind in ("walk", "run")}
	scene, arm, body = source("meshyrig")
	arm.animation_data_clear()
	for act in list(bpy.data.actions):
		bpy.data.actions.remove(act)
	for b in arm.pose.bones:
		b.matrix_basis = Matrix.Identity(4)
	arm.name, body.name = "KnightArm", "KnightBody"
	body.modifiers.clear()
	body.data.transform(TURN @ body.matrix_world)
	arm.data.transform(TURN @ arm.matrix_world)
	body.matrix_parent_inverse = arm.matrix_world = body.matrix_basis = Matrix.Identity(4)
	for old, new in NAMES.items():
		arm.data.bones[old].name = new
	cloth_pivots(arm)
	equipment = gear(arm)
	simplify(body, 14990 - sum(kit.tris(o) for o in equipment))
	paint(body.data)
	armor(body)
	body.modifiers.new("Armature", "ARMATURE").object = arm
	scene.frame_set(0)
	assert len(arm.data.bones) == 30
	return scene, arm, body, equipment, motion


scene, arm, body, equipment, motion = build()
oak_motion.animate(scene, arm, motion, body, equipment)
for opt in ARGS[1:]:
	if opt.startswith(("study=", "grip=", "poses=")):
		kit.OUT = os.path.abspath(opt.split("=", 1)[1])
		os.makedirs(kit.OUT, exist_ok=True)
path = kit.export("hero_knight", arm)
oak_motion_check.check_glb(path)
for option in ARGS[1:]:
	if option.startswith("poses="):
		oak_motion_check.preview(scene, arm, [body, *equipment], os.path.abspath(option[6:]))

	if option.startswith("grip="):
		oak_motion_check.grip(scene, arm, [body, *equipment], os.path.abspath(option[5:]))
	if option.startswith("study="):
		oak_motion_check.study(scene, arm, [body, *equipment], os.path.abspath(option[6:]))
