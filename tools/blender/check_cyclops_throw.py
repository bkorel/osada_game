"""Проверка броска циклопа после импорта из готовой модели.

tools/blender.sh check_cyclops_throw.py
"""
import math
import os
import sys

import bpy
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import reset

reset()
scene = bpy.context.scene
scene.render.fps = 30
args = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
bpy.ops.import_scene.gltf(filepath=os.path.abspath(args[0] if args else "assets/models/restyle_necro/cyclops_meshy.glb"))
arm = next(o for o in scene.objects if o.type == "ARMATURE")
body = next(o for o in scene.objects if o.type == "MESH" and len(o.data.vertices) > 1000)
stone = next(o for o in scene.objects if o.type == "MESH" and o != body)
arm.animation_data.action = bpy.data.actions["throw"]
bones = arm.pose.bones
# На одном скинненом меше треугольники плеч и груди сшиты.
# Пропускаем стык и отдельно проверяем кисти, предплечья и локти.
weights = [body.vertex_groups[max(v.groups, key=lambda g: g.weight).group].name
		   if v.groups else "" for v in body.data.vertices]


def region(groups):
	return [tuple(face.vertices) for face in body.data.polygons
			if all(weights[i] in groups for i in face.vertices)]


torso = region({"Spine02", "Spine01", "Spine", "neck", "head", "Hips", "LeftUpLeg", "RightUpLeg"})
for i, bone in enumerate(weights):
	if bone in {"LeftArm", "RightArm"}:
		rest = arm.data.bones[bone]
		at = (body.data.vertices[i].co - rest.head_local).dot(rest.vector.normalized())
		if at > rest.length * 0.4:
			weights[i] = "distal"
arms = region({"hand_l", "hand_r", "LeftForeArm", "RightForeArm", "distal"})
assert torso and arms
angles = []
hinges = []
rotations = []
sizes = []
contacts = []
clashes = []
previous = {}
worst_bend = []
for half in range(97):
	frame = half / 2
	scene.frame_set(int(frame), subframe=frame % 1)
	ob = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
	points = [v.co.copy() for v in ob.data.vertices]
	chest = BVHTree.FromPolygons(points, torso, all_triangles=True)
	sleeve = BVHTree.FromPolygons(points, arms, all_triangles=True)
	if 7 <= frame <= 32:
		sizes.append(stone.matrix_world.to_scale().x)
	if chest.overlap(sleeve):
		clashes.append(frame)
	for side, hand in (("Left", "hand_l"), ("Right", "hand_r")):
		a = bones[side + "Arm"]
		b = bones[side + "ForeArm"]
		angles.append((math.degrees(a.vector.angle(b.vector)), frame, side))
		axis = a.vector.cross(b.vector).normalized()
		hinges.append((a.x_axis.dot(axis), frame, side))
		worst_bend.append((math.degrees(b.vector.angle(bones[hand].vector)), frame, side))
		for bn in (a, b, bones[hand]):
			q = bn.matrix.to_quaternion()
			if bn.name in previous:
				angle = previous[bn.name].rotation_difference(q).angle
				rotations.append((math.degrees(min(angle, 2 * math.pi - angle)), frame, bn.name))
			previous[bn.name] = q
		if 7 <= frame <= 32:
			mid = arm.matrix_world @ (bones[hand].head + bones[hand].vector * 0.59)
			contacts.append(((stone.matrix_world.translation - mid).length, frame, side))
print("Проверка 97 положений, шаг 1/60 с, пересечения с телом:", clashes)
print("Сгиб локтя:", min(angles), max(angles), "ось:", min(hinges))
print("Поворот за полкадра:", max(rotations), "кисть:", max(worst_bend))
print("От центра глыбы до ладоней:", min(contacts), max(contacts))

assert not clashes, "Рука пересекла корпус"
assert min(angles)[0] > 10 and max(angles)[0] < 150, "Локоть разогнут до упора или согнут вдвое"
assert min(hinges)[0] > 0.8, "Вывернут локоть"
assert max(worst_bend)[0] < 65 and max(rotations)[0] < 18, "Излом запястья или рывок"
assert min(contacts)[0] > 0.40 and max(contacts)[0] < 0.60, "Кисть ушла с камня"
assert min(sizes) > 0.99 and max(sizes) < 1.01, "Глыба меняет размер в руках"
print("CYCLOPS POSE ok")
