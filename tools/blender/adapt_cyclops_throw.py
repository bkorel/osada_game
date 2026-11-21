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
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import P, export, preview, reset, rock  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
FLAGS = [a for a in ARGS if "=" not in a]

SRC = os.path.abspath("assets/models/restyle_necro/cyclops_meshy.glb")
NAME = "restyle_necro/cyclops_meshy"
FPS = 30
LENGTH = 48
REL = 32  # кадр удара = hit 32/48 из Defs
RR = 0.55  # радиус глыбы, м (циклоп 5.5 м)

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
rock_mesh.location = (0.0, 0.0, 0.0)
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
# У этого рига (Meshy + поворот 180°) локальный −X позвоночника = замах назад.
# Мировые цели: +Y вперёд (после поворота арматуры).

KEY_ROCK = [
	# frame, rock_world (x,y,z), scale, spine_pitch_deg (− назад / + вперёд), hip_dz
	(0, Vector((0.0, 0.50, 3.50)), 0.001, 0.0, 0.0),
	(5, Vector((0.0, 0.60, 3.70)), 1.0, -4.0, 0.0),
	(14, Vector((0.0, 0.05, 4.95)), 1.0, -16.0, -0.06),
	(24, Vector((0.0, -0.55, 5.55)), 1.0, -26.0, -0.10),
	(REL, Vector((0.0, 2.20, 4.40)), 0.001, 14.0, 0.08),
	(40, Vector((0.0, 2.35, 3.70)), 0.001, 8.0, 0.04),
	(LENGTH, Vector((0.0, 0.50, 3.50)), 0.001, 0.0, 0.0),
]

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


def empty(nm, loc):
	o = bpy.data.objects.new(nm, None)
	o.empty_display_size = 0.15
	scene.collection.objects.link(o)
	o.location = loc
	return o


tgt_l = empty("ik_hand_l", Vector((-0.6, 0.5, 3.5)))
tgt_r = empty("ik_hand_r", Vector((0.6, 0.5, 3.5)))
pole_l = empty("ik_pole_l", Vector((-1.4, 0.0, 3.8)))
pole_r = empty("ik_pole_r", Vector((1.4, 0.0, 3.8)))


def clear_ik():
	for bn in ("hand_l", "hand_r"):
		pb = arm.pose.bones[bn]
		for c in list(pb.constraints):
			pb.constraints.remove(c)


def setup_ik():
	clear_ik()
	for bn, tgt, pole in (("hand_l", tgt_l, pole_l), ("hand_r", tgt_r, pole_r)):
		pb = arm.pose.bones[bn]
		c = pb.constraints.new("IK")
		c.target = tgt
		c.pole_target = pole
		c.chain_count = 3
		c.influence = 1.0


def set_spine_pitch(deg, hip_dz):
	"""deg < 0 — замах назад, deg > 0 — бросок вперёд (локальный X этого рига)."""
	w = (0.30, 0.40, 0.30)
	rad = math.radians(deg)
	for name, k in zip(("Spine02", "Spine01", "Spine"), w):
		pb = arm.pose.bones.get(name)
		if pb is None:
			continue
		pb.rotation_mode = "XYZ"
		pb.rotation_euler = (rad * k, 0.0, 0.0)
	arm.pose.bones["Hips"].location = (0.0, 0.0, hip_dz)
	head = arm.pose.bones.get("head")
	if head:
		head.rotation_mode = "XYZ"
		# голова чуть против наклона, чтобы глаз смотрел на цель, а не уходил в грудь
		head.rotation_euler = (-rad * 0.25, 0.0, 0.0)
	neck = arm.pose.bones.get("neck")
	if neck:
		neck.rotation_mode = "XYZ"
		neck.rotation_euler = (-rad * 0.15, 0.0, 0.0)


def set_rock_world(world, sc):
	pb = arm.pose.bones["rock"]
	arm_space = arm.matrix_world.inverted() @ world
	M = pb.matrix.copy()
	M.translation = arm_space
	pb.matrix = M
	sc = max(float(sc), 0.001)
	pb.scale = (sc, sc, sc)
	pb.rotation_mode = "QUATERNION"
	pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
	M = pb.matrix.copy()
	M.translation = arm_space
	pb.matrix = M
	pb.scale = (sc, sc, sc)


IK_CHAIN = (
	"LeftShoulder", "RightShoulder",
	"LeftArm", "RightArm",
	"LeftForeArm", "RightForeArm",
	"hand_l", "hand_r",
)


def bake_ik_visual():
	bpy.context.view_layer.update()
	mats = {}
	for bn in IK_CHAIN:
		pb = arm.pose.bones.get(bn)
		if pb:
			mats[bn] = pb.matrix.copy()
	clear_ik()
	for bn in IK_CHAIN:
		pb = arm.pose.bones.get(bn)
		if pb and bn in mats:
			pb.matrix = mats[bn]
	bpy.context.view_layer.update()


def key_all(frame):
	for pb in arm.pose.bones:
		pb.rotation_mode = "QUATERNION"
		pb.keyframe_insert("location", frame=frame)
		pb.keyframe_insert("rotation_quaternion", frame=frame)
		pb.keyframe_insert("scale", frame=frame)


idle = bpy.data.actions.get("idle")
base_pose = {}
if idle:
	ad.action = idle
	scene.frame_set(0)
	bpy.context.view_layer.update()
	for pb in arm.pose.bones:
		base_pose[pb.name] = (
			pb.location.copy(),
			pb.rotation_quaternion.copy(),
			pb.scale.copy(),
		)
	ad.action = act


def restore_base():
	for name, (loc, quat, sc) in base_pose.items():
		pb = arm.pose.bones.get(name)
		if pb is None:
			continue
		pb.location = loc
		pb.rotation_mode = "QUATERNION"
		pb.rotation_quaternion = quat
		pb.scale = sc


setup_ik()

for frame, rock_w, sc, pitch, hip_dz in KEY_ROCK:
	restore_base()
	set_spine_pitch(pitch, hip_dz)
	set_rock_world(rock_w, sc)
	half = RR * 0.92
	# кисти по бокам глыбы, чуть снизу — читаемый захват
	tgt_l.location = rock_w + Vector((-half, 0.05, -0.08))
	tgt_r.location = rock_w + Vector((half, 0.05, -0.08))
	pole_l.location = rock_w + Vector((-1.5, -0.5, -0.1))
	pole_r.location = rock_w + Vector((1.5, -0.5, -0.1))
	bpy.context.view_layer.update()
	if frame >= REL:
		# выпуск: кисти чуть впереди и врозь от исчезнувшей глыбы
		tgt_l.location = rock_w + Vector((-half * 1.2, 0.25, -0.12))
		tgt_r.location = rock_w + Vector((half * 1.2, 0.25, -0.12))
		bpy.context.view_layer.update()
	for bn in ("Spine02", "Spine01", "Spine", "head", "neck", "Hips"):
		pb = arm.pose.bones.get(bn)
		if pb is None:
			continue
		if pb.rotation_mode != "QUATERNION":
			q = pb.rotation_euler.to_quaternion()
			pb.rotation_mode = "QUATERNION"
			pb.rotation_quaternion = q
	bake_ik_visual()
	key_all(frame)
	setup_ik()
	print("КЛЮЧ throw f%d rock=(%.2f,%.2f,%.2f) sc=%.3f pitch=%.0f" % (
		frame, rock_w.x, rock_w.y, rock_w.z, sc, pitch))

clear_ik()
for o in (tgt_l, tgt_r, pole_l, pole_r):
	bpy.data.objects.remove(o, do_unlink=True)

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
