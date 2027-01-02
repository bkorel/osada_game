"""Перезамах throw у restyle_necro/cyclops_meshy: один замах, камень сходит на кадре удара.

tools/blender.sh adapt_cyclops_throw.py [poses]

Вход — уже адаптированный assets/models/restyle_necro/cyclops_meshy.glb.
Не трогает attack/idle/walk/death. hit остаётся 32/48, длина клипа 48 кадров (1.6 с).
Служебный Icosphere убирается; добавляется кость rock и глыба, как у тролля.

Повторный запуск идемпотентен: старые rock-меш и кость снимаются.
"""
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import P, export, preview, reset, rock  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
FLAGS = [a for a in ARGS if "=" not in a]

SRC = os.path.abspath("assets/models/restyle_necro/cyclops_meshy.glb")
NAME = "restyle_necro/cyclops_meshy"
FPS = 30
LENGTH = 48
REL = 32  # кадр удара = hit 32/48 из Defs
RR = 0.42  # радиус глыбы, м (циклоп 5.5 м)

reset()
scene = bpy.context.scene
scene.render.fps = FPS
bpy.ops.import_scene.gltf(filepath=SRC)

arm = next(o for o in scene.objects if o.type == "ARMATURE")
# тело — скинутый меш (char1), не глыба
body = next(
	o for o in scene.objects
	if o.type == "MESH" and o.parent == arm and o.parent_type == "OBJECT"
	and any(m.type == "ARMATURE" for m in o.modifiers)
)
for o in [o for o in scene.objects if o.type == "MESH" and o != body]:
	print("ЛИШНИЙ МЕШ, УДАЛЯЮ:", o.name)
	bpy.data.objects.remove(o, do_unlink=True)


def all_fcurves(act):
	out = []
	for layer in getattr(act, "layers", []) or []:
		for strip in getattr(layer, "strips", []) or []:
			bags = getattr(strip, "channelbags", None)
			if bags:
				for bag in bags:
					out.extend(bag.fcurves)
			elif hasattr(strip, "channelbag"):
				for slot in getattr(act, "slots", []) or []:
					bag = strip.channelbag(slot)
					if bag:
						out.extend(bag.fcurves)
	return out


# ---------- кость и меш глыбы ----------

bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
eb = arm.data.edit_bones
if "rock" in eb:
	eb.remove(eb["rock"])
hips = eb["Hips"]
# точка покоя: перед животом — глыба спрятана масштабом
rest = hips.head + Vector((0.0, 0.55, 0.35))
rb = eb.new("rock")
rb.head = rest
rb.tail = rest + Vector((0.0, 0.0, 0.25))
rb.parent = hips
bpy.ops.object.mode_set(mode="POSE")

rock_mesh = rock(RR, col=P.stone, seed=11, scale=(1.05, 0.95, 0.9), flat_bottom=False, sub=2, rough=0.22, name="rock")
rock_mesh.parent = arm
rock_mesh.parent_type = "BONE"
rock_mesh.parent_bone = "rock"
rock_mesh.location = (0.0, -arm.data.bones["rock"].length, 0.0)
rock_mesh.rotation_euler = (0.0, 0.0, 0.0)
rock_mesh.scale = (1.0, 1.0, 1.0)
arm.pose.bones["rock"].scale = (0.001, 0.001, 0.001)


def ensure_nla(act_name, act):
	ad = arm.animation_data
	if ad is None:
		ad = arm.animation_data_create()
	for t in list(ad.nla_tracks):
		if t.name == act_name:
			ad.nla_tracks.remove(t)
	t = ad.nla_tracks.new()
	t.name = act_name
	t.strips.new(act_name, 0, act)
	t.mute = True


def hide_rock_in(act_name):
	"""В чужих клипах глыба всегда спрятана."""
	act = bpy.data.actions.get(act_name)
	if act is None:
		return
	ad = arm.animation_data
	ad.action = act
	pb = arm.pose.bones["rock"]
	end = 0
	fcs = all_fcurves(act)
	if fcs:
		end = int(max(kp.co.x for fc in fcs for kp in fc.keyframe_points))
	for f in (0, max(end, 1)):
		pb.scale = (0.001, 0.001, 0.001)
		pb.location = (0.0, 0.0, 0.0)
		pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
		pb.keyframe_insert("scale", frame=f)
		pb.keyframe_insert("location", frame=f)
		pb.keyframe_insert("rotation_quaternion", frame=f)
	ad.action = None
	ensure_nla(act_name, act)


for nm in ("idle", "walk", "attack", "death"):
	hide_rock_in(nm)


# ---------- новый throw ----------
old = bpy.data.actions.get("throw")
ad = arm.animation_data
if old:
	if ad and ad.action == old:
		ad.action = None
	for t in list(ad.nla_tracks):
		if t.name == "throw" or (t.strips and t.strips[0].action == old):
			ad.nla_tracks.remove(t)
	bpy.data.actions.remove(old)

act = bpy.data.actions.new("throw")
ad.action = act


# Камень идёт от пояса наружу, затем над головой. Отдельная дуга возврата
# разводит руки мимо лица и грудной клетки. Координаты в метрах в мире Blender.
# Кадр, вынос и высота глыбы, наклон ладони, полуширина захвата,
# наклон спины, подъём ключиц, направление локтей (вперёд и вверх).
KEYS = [
	(0, 0.89, 2.92, -28, 0.73, 0, 0, -0.4, -0.6),
	(7, 1.25, 3.16, -14, 0.52, 15, 0, -0.3, -0.8),
	(11, 1.43, 3.91, 22, 0.51, 10, 1, 0.0, -1.0),
	(15, 1.47, 4.84, 52, 0.51, 0, 7, 0.1, -1.0),
	(19, 1.04, 5.68, 72, 0.51, -9, 16, 0.65, -0.68),
	(23, 0.16, 6.00, 93, 0.51, -14, 22, 1.0, 0),
	(26, -0.53, 5.96, 118, 0.51, -16, 23, 1.25, 0.2),
	(28, -0.64, 5.92, 122, 0.51, -15, 23, 1.2, 0.2),
	(30, -0.18, 6.02, 108, 0.51, -8, 24, 1.15, 0.15),
	(REL, 0.85, 6.13, 74, 0.51, 3, 24, 0.95, -0.3),
	(35, 1.97, 5.06, 20, 0.75, 19, 9, 0.15, -0.8),
	(39, 1.63, 3.79, -21, 1.02, 23, -3, -0.34, -0.75),
	(44, 1.09, 2.93, -38, 1.10, 10, -5, -0.65, -0.5),
	(LENGTH, 0.92, 2.78, -43, 1.06, 0, 0, -0.65, -0.5),
]


def sample(frame):
	i = next(i for i in range(len(KEYS) - 1) if frame <= KEYS[i + 1][0])
	a, b = KEYS[i], KEYS[i + 1]
	before, after = KEYS[max(i - 1, 0)], KEYS[min(i + 2, len(KEYS) - 1)]
	span = b[0] - a[0]
	t = (frame - a[0]) / span
	# Общая касательная в соседних интервалах, включая короткий разгон на выпуске.
	for j in range(1, len(a)):
		m = span * (b[j] - before[j]) / (b[0] - before[0])
		n = span * (after[j] - a[j]) / (after[0] - a[0])
		yield a[j] + (b[j] - a[j]) * t*t*(3 - 2*t) + t*(1-t) * ((1-t)*m - t*n)


def axes(along, across):
	"""+Y идёт вдоль кости. Общая ось сгиба +X не даёт предплечью крутиться вокруг себя."""
	y = along.normalized()
	z = across.cross(y).normalized()
	return Matrix((y.cross(z), y, z)).transposed().to_quaternion()


def rotate(bn, q):
	pb = arm.pose.bones[bn]
	parent = pb.parent
	local = parent.bone.matrix_local.inverted() @ pb.bone.matrix_local
	rest_q = (arm.matrix_world @ parent.matrix @ local).to_quaternion()
	pb.rotation_quaternion = rest_q.rotation_difference(q)
	bpy.context.view_layer.update()


def rotation(deg, axis="X"):
	return Matrix.Rotation(math.radians(deg), 3, axis).to_quaternion()


def aim_arm(side, hand, sign, center, angle, spread, front, up, weight):
	upper, fore = side + "Arm", side + "ForeArm"
	arm_bone = arm.pose.bones[upper]
	s = arm.matrix_world @ arm_bone.head
	a, b = arm_bone.length, arm.pose.bones[fore].length
	tilt = math.radians(angle)
	fingers = Vector((-0.16 * sign, math.cos(tilt), math.sin(tilt))).normalized()
	wrist = center + Vector((sign * spread, 0, -0.04)) - fingers * (0.50 if sign < 0 else 0.45)
	# Начало и конец совпадают с покоем. Правая кисть в покое за спиной,
	# поэтому по пути к камню обходит бок снаружи.
	wrist = base[hand].translation.lerp(wrist, weight)
	wrist.x += sign * 0.40 * math.sin(math.pi * weight)
	axis = (wrist - s).normalized()
	dist = min((wrist - s).length, a + b - 0.025)
	wrist = s + axis * dist
	# Пересечение сфер с центрами в плече и запястье. Проекция опоры
	# на плоскость сгиба оставляет локоть с наружной стороны корпуса.
	pole = Vector((0.72 * sign, front, up))
	pole = (base[fore].translation - base[upper].translation).normalized().lerp(pole, weight)
	bend = (pole - axis * pole.dot(axis)).normalized()
	along = (a*a + dist*dist - b*b) / (2*dist)
	elbow = s + axis * along + bend * math.sqrt(max(0, a*a - along*along))
	hinge = bend.cross(axis)
	rotate(upper, base[upper].to_quaternion().slerp(axes(elbow - s, hinge), weight))
	rotate(fore, base[fore].to_quaternion().slerp(axes(wrist - elbow, hinge), weight))
	rotate(hand, base[hand].to_quaternion().slerp(axes(fingers, Vector((1, 0, 0))), weight))


ad.action = bpy.data.actions["idle"]
scene.frame_set(0)
bpy.context.view_layer.update()
base = {pb.name: arm.matrix_world @ pb.matrix for pb in arm.pose.bones}
ad.action = act
for pb in arm.pose.bones:
	pb.rotation_mode = "QUATERNION"

for frame in range(LENGTH + 1):
	y, z, angle, spread, pitch, lift, front, up = sample(frame)
	center = Vector((0, y, z))
	phase = min(1.0, frame / 7.0, (LENGTH - frame) / 9.0)
	weight = phase * phase * (3 - 2 * phase)
	# Поворачивается грудная клетка, опорная нога остаётся на месте.
	for bone, part in (("Spine02", 0.36), ("Spine01", 0.72), ("Spine", 1.0), ("neck", 0.64), ("head", 0.35)):
		rot = rotation(-pitch * part) @ rotation(18 * weight * part, "Z")
		rotate(bone, rot @ base[bone].to_quaternion())
	for side, hand, sign in (("Left", "hand_l", -1), ("Right", "hand_r", 1)):
		name = side + "Shoulder"
		rot = rotation(-pitch) @ rotation(18 * weight, "Z") @ rotation(-sign * lift, "Y")
		rotate(name, rot @ base[name].to_quaternion())
		aim_arm(side, hand, sign, center, angle, spread, front, up, weight)
	pb = arm.pose.bones["rock"]
	pb.matrix = arm.matrix_world.inverted() @ Matrix.Translation(center)
	# Глыба остаётся полноразмерной между кадрами 31 и 32. Когда
	# снаряд появляется, CyclopsView скрывает её в том же кадре.
	size = 1.0 if 7 <= frame <= REL else 0.001
	pb.scale = (size, size, size)
	for pb in arm.pose.bones:
		for path in ("location", "rotation_quaternion", "scale"):
			pb.keyframe_insert(path, frame=frame)

for fc in all_fcurves(act):
	for kp in fc.keyframe_points:
		kp.interpolation = "LINEAR"

ad.action = None
ensure_nla("throw", act)

ad.action = act
for fr in (0, 5, 24, REL, 40):
	scene.frame_set(fr)
	bpy.context.view_layer.update()
	pb = arm.pose.bones["rock"]
	rw = arm.matrix_world @ pb.head
	hl = arm.matrix_world @ arm.pose.bones["hand_l"].head
	hr = arm.matrix_world @ arm.pose.bones["hand_r"].head
	mid = (hl + hr) * 0.5
	print("ПРОВЕРКА f%d rock_sc=%.3f rock_w=(%.2f,%.2f,%.2f) hands_w=(%.2f,%.2f,%.2f) dist=%.2f" % (
		fr, pb.scale.x, rw.x, rw.y, rw.z, mid.x, mid.y, mid.z, (rw - mid).length))
ad.action = None

bpy.ops.object.mode_set(mode="OBJECT")
export(NAME, arm)
print("THROW ГОТОВ: %s.glb  release f%d/%d" % (NAME, REL, LENGTH))

rig = type("R", (), {"ob": arm})()


def shot(nm, action=None, frame=None, yaw=40.0, pitch=12.0):
	preview(nm, yaw=yaw, pitch=pitch, rig=rig, action=action, frame=frame, size=(480, 600), zoom=0.85)


if "poses" in FLAGS:
	for fr in (0, 5, 14, 24, REL, 40, LENGTH):
		shot("cyclops_throw_f%02d" % fr, "throw", fr, yaw=125.0, pitch=8.0)
	shot("cyclops_throw_side_wind", "throw", 24, yaw=90.0, pitch=6.0)
	shot("cyclops_throw_side_hit", "throw", REL, yaw=90.0, pitch=6.0)
	shot("cyclops_attack_hit", "attack", 24, yaw=125.0, pitch=8.0)
