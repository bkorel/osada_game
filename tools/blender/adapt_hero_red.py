"""Красная следопытка: риг Meshy, щит на спине, меч в руке, кирка для работы.
tools/blender.sh adapt_hero_red.py <вход.glb> <имя-в-assets> [-- poses]

Клипы уже на этом риге (боевая стойка, шаг с оружием, четыре удара мечом,
два замаха инструментом, падение). Адаптер запекает цвет, растит на 12%
как синего героя, разворачивает лицом в +Y и вешает снаряжение отдельными
мешами. Меч остаётся в руке (узла sword_belt нет), кирка — в руке только
на время work, щит на спине не прячется.
"""

import math
import os
import sys

import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import (  # noqa: E402
	MAT, METAL, P, box, cone, cyl, export, join, lathe, preview, prism, reset, sphere,
)

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = os.path.abspath(ARGS[0])
NAME = ARGS[1]

reset()
scene = bpy.context.scene
scene.render.fps = 24
bpy.ops.import_scene.gltf(filepath=SRC)

arm = next(o for o in scene.objects if o.type == "ARMATURE")
body = next(o for o in scene.objects if o.type == "MESH" and o.name.startswith("char"))
for o in [o for o in scene.objects if o.type == "MESH" and o != body]:
	print("ЛИШНИЙ МЕШ, УДАЛЯЮ:", o.name)
	bpy.data.objects.remove(o, do_unlink=True)

# Тот же рост, что у синего: рядом с ордой 1,8 м читались мелко.
GROW = 1.12
arm.scale *= GROW
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
body.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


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


for act in bpy.data.actions:
	for fc in all_fcurves(act):
		if fc.data_path.endswith(".location"):
			for kp in fc.keyframe_points:
				kp.co.y *= 0.01 * GROW
				kp.handle_left.y *= 0.01 * GROW
				kp.handle_right.y *= 0.01 * GROW
			fc.update()

# Meshy смотрит в −Y, игровые модели — в +Y.
FLIP = Matrix.Rotation(math.radians(180.0), 4, "Z")
arm.matrix_world = FLIP @ arm.matrix_world

import numpy as np  # noqa: E402


def _lin(c):
	return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def slot_source(mat):
	if not mat or not mat.use_nodes:
		return None, (0.8, 0.8, 0.8, 1.0)
	img = None
	flat = (0.8, 0.8, 0.8, 1.0)
	for n in mat.node_tree.nodes:
		if n.type == "BSDF_PRINCIPLED":
			flat = tuple(n.inputs["Base Color"].default_value)
			for link in n.inputs["Base Color"].links:
				if link.from_node.type == "TEX_IMAGE" and link.from_node.image:
					img = link.from_node.image
		elif n.type == "TEX_IMAGE" and n.image and img is None:
			img = n.image
	return img, flat


_img_cache = {}


def img_pixels(img):
	if img not in _img_cache:
		w, h = img.size
		arr = np.empty(w * h * 4, dtype=np.float32)
		img.pixels.foreach_get(arr)
		_img_cache[img] = (w, h, arr.reshape(h, w, 4))
	return _img_cache[img]


me = body.data
col_attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
me.color_attributes.active_color = col_attr
uv = me.uv_layers.active
srcs = [slot_source(s.material) for s in body.material_slots]
for poly in me.polygons:
	img, flat = srcs[poly.material_index] if poly.material_index < len(srcs) else (None, (0.8, 0.8, 0.8, 1.0))
	if img and uv:
		w, h, arr = img_pixels(img)
		for li in poly.loop_indices:
			u, v = uv.data[li].uv
			x = min(int((u % 1.0) * w), w - 1)
			y = min(int((v % 1.0) * h), h - 1)
			r, g, b = arr[y, x, 0], arr[y, x, 1], arr[y, x, 2]
			col_attr.data[li].color = (_lin(float(r)), _lin(float(g)), _lin(float(b)), 1.0)
	else:
		for li in poly.loop_indices:
			col_attr.data[li].color = flat

MATTE, MET = MAT(), METAL()
me.materials.clear()
me.materials.append(MATTE)
me.materials.append(MET)
metal_faces = 0
for poly in me.polygons:
	r = g = b = 0.0
	n = 0
	for li in poly.loop_indices:
		c = col_attr.data[li].color
		r, g, b = r + c[0], g + c[1], b + c[2]
		n += 1
	r, g, b = r / n, g / n, b / n
	hi, lo = max(r, g, b), min(r, g, b)
	if hi - lo < 0.085 and hi > 0.42:
		poly.material_index = 1
		metal_faces += 1
print("СТАЛЬНЫХ ГРАНЕЙ: %d из %d" % (metal_faces, len(me.polygons)))

for old, new in {"Head": "head", "LeftHand": "hand_l", "RightHand": "hand_r"}.items():
	if old in arm.data.bones:
		arm.data.bones[old].name = new
	vg = body.vertex_groups.get(old)
	if vg:
		vg.name = new
for check in ("head", "hand_l", "hand_r"):
	assert check in body.vertex_groups, "нет группы " + check

# Импорт оставляет позу первого клипа: кости уезжают на десяток метров,
# а сетка покоя остаётся на месте. В Godot камера смотрит на сетку,
# фигура рисуется у костей — в кадре пусто. Сбрасываем позу в покой.
if arm.animation_data:
	arm.animation_data.action = None
	for track in list(arm.animation_data.nla_tracks):
		track.mute = True
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="POSE")
bpy.ops.pose.select_all(action="SELECT")
bpy.ops.pose.transforms_clear()
bpy.ops.object.mode_set(mode="OBJECT")
scene.frame_set(0)
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
ev = body.evaluated_get(dg)
shaped = ev.to_mesh()
zs = [(ev.matrix_world @ v.co).z for v in shaped.vertices]
ev.to_mesh_clear()
drop = min(zs)
if abs(drop) > 2.0:
	raise RuntimeError("поза покоя не на земле: низ %.3f" % drop)
arm.location.z -= drop
bpy.context.view_layer.update()
print("ОПОРА: низ был %.3f, арматура на %.3f" % (drop, arm.location.z))

# Потолок героини 15 тыс. вместе с мечом, щитом и двумя кирками.
body_tris = len(body.data.polygons)
if body_tris > 13800:
	dec = body.modifiers.new("budget", "DECIMATE")
	dec.ratio = 13800 / body_tris
	bpy.ops.object.select_all(action="DESELECT")
	body.select_set(True)
	bpy.context.view_layer.objects.active = body
	bpy.ops.object.modifier_apply(modifier="budget")
	print("ТЕЛО: %d → %d треугольников" % (body_tris, len(body.data.polygons)))

# Углы — как у синего рыцаря на том же риге Meshy: клинок вниз из кисти,
# древко кирки вдоль руки. Щит висит на верхней спине, низ отогнут от тела.
# Клинок и головка кирки лежат вдоль +Y и смотрят из кулака туда, куда бьёт рука.
SWORD_CORR = (15.0, 0.0, 0.0)
PICK_CORR = (15.0, 0.0, 0.0)
# Спина после разворота в +Y. Щит цепляется у плеч и отходит низом.
# Лицо щита (+Z, умбон) смотрит от спины: без разворота на 180 наружу была деревянная спинка.
SHIELD_OFF = (-0.04, 0.10, 0.02)
SHIELD_CORR = (258.0, 8.0, -16.0)
# Кирка у левого бедра: древко вверх к поясу, головка у колена, зубцы в стороны.
# По центру спины они протыкали щит.
PICK_STOW_OFF = (-0.20, 0.08, 0.02)
PICK_STOW_CORR = (90.0, 0.0, 0.0)
PICK_STOW_SCALE = 0.5

S = 1.0 / arm.matrix_world.to_scale().x


def sword_parts():
	return [
		cyl(0.022, 0.2, col=P.leather_dark, seg=10, rot=(90, 0, 0), at=(0, 0.0, 0)),
		sphere(0.035, at=(0, -0.115, 0), col=P.brass, seg=10, mat=MET),
		box((0.22, 0.04, 0.045), at=(0, 0.11, 0), col=P.brass, bevel=0.01, mat=MET),
		prism([(-0.028, 0), (0.028, 0), (0.028, 0.62), (0, 0.72), (-0.028, 0.62)], 0.016,
			at=(0, 0.12, -0.008), col=P.steel, mat=MET, bevel=0.005),
	]


def pick_parts():
	parts = [
		cyl(0.021, 0.85, col=P.wood_dark, seg=10, rot=(90, 0, 0), at=(0, 0.0, 0)),
		cone(0.05, 0.28, at=(-0.2, 0.34, 0), rot=(0, -90, 0), col=P.iron, mat=MET),
		cone(0.05, 0.28, at=(0.2, 0.34, 0), rot=(0, 90, 0), col=P.iron, mat=MET),
		cyl(0.034, 0.07, col=P.iron, seg=10, rot=(90, 0, 0), at=(0, 0.34, 0), mat=MET),
	]
	return parts


def shield_parts():
	# Круглый щит лицом в +Z. На спине его ставят на ребро и чуть отводят низ.
	r = 0.30
	red = "#9a2e28"
	return [
		lathe([(r, 0.0), (r, 0.028), (r * 0.55, 0.05), (0.0, 0.058)], col=red, seg=16),
		lathe([(r * 1.07, -0.004), (r * 1.07, 0.032), (r * 0.9, 0.042), (r * 0.9, -0.004)],
			col=P.brass, seg=14, mat=MET),
		lathe([(r * 0.9, -0.012), (0.0, -0.012)], col=P.wood_dark, seg=14),
		sphere(r * 0.22, at=(0, 0, 0.055), col=P.gold, seg=8, scale=(1, 1, 0.55), mat=MET),
	]


def corr_mat(deg):
	return Euler([math.radians(a) for a in deg], "XYZ").to_matrix().to_4x4()


def skin(ob, bone):
	g = ob.vertex_groups.new(name=bone)
	g.add(range(len(ob.data.vertices)), 1.0, "REPLACE")
	ob.parent = arm
	mod = ob.modifiers.new("Armature", "ARMATURE")
	mod.object = arm
	return ob


def place_hand(parts, bone, corr):
	ob = join(parts, bone + "_tool")
	skin(ob, bone)
	ob.matrix_basis = arm.data.bones[bone].matrix_local @ corr_mat(corr) @ Matrix.Diagonal((S, S, S, 1.0))
	return ob


def place_stow(parts, name, base_bone, offset, corr, scale=1.0):
	ob = join(parts, name)
	skin(ob, base_bone)
	at = arm.data.bones[base_bone].matrix_local.translation + Vector(offset) * (S * GROW)
	sc = S * scale
	ob.matrix_basis = Matrix.Translation(at) @ corr_mat(corr) @ Matrix.Diagonal((sc, sc, sc, 1.0))
	return ob


place_hand(sword_parts(), "hand_r", SWORD_CORR).name = "sword_hand"
pick_ob = place_hand(pick_parts(), "hand_r", PICK_CORR)
pick_ob.name = "pick_hand"
place_stow(shield_parts(), "shield_back", "Spine02", SHIELD_OFF, SHIELD_CORR)
place_stow(pick_parts(), "pick_back", "Hips", PICK_STOW_OFF, PICK_STOW_CORR, PICK_STOW_SCALE)


def crop_action(act, start, end):
	"""Окно кадра: удар должен попасть на долю, которую ждёт игра."""
	for fc in all_fcurves(act):
		kps = fc.keyframe_points
		for i in range(len(kps) - 1, -1, -1):
			x = kps[i].co.x
			if x < start - 0.05 or x > end + 0.05:
				kps.remove(kps[i])
		for kp in kps:
			kp.co.x -= start
			kp.handle_left.x -= start
			kp.handle_right.x -= start
		fc.update()


def hold_end(act, until):
	"""Додержать последнюю позу, чтобы удар пришёлся на долю 17/32."""
	for fc in all_fcurves(act):
		if len(fc.keyframe_points) == 0:
			continue
		last = fc.keyframe_points[-1]
		if last.co.x >= until - 0.05:
			continue
		fc.keyframe_points.insert(until, last.co.y)
		fc.update()


# Доли удара. Меч: урон на 0,14 с из 0,36 с ролика (~39%).
# Кирка: кадр 17 из 32, ролик растягивается так, чтобы этот кадр был на 0,14 с.
acts = {a.name: a for a in bpy.data.actions}
crop_action(acts["Thrust_Slash"], 8, 36)
crop_action(acts["Charged_Slash"], 0, 32)
crop_action(acts["Sword_Judgment"], 12, 40)
hold_end(acts["Heavy_Hammer_Swing"], 75)
crop_action(acts["Charged_Axe_Chop"], 72, 144)

RENAME = {
	"Combat_Stance": "idle",
	"Walk_Fight_Forward": "walk",
	"Right_Hand_Sword_Slash": "attack",
	"Thrust_Slash": "attack2",
	"Charged_Slash": "attack3",
	"Sword_Judgment": "attack4",
	"Heavy_Hammer_Swing": "work",
	"Charged_Axe_Chop": "work2",
	"Fall_Dead_from_Abdominal_Injury": "death",
}
for src, dst in RENAME.items():
	acts[src].name = dst
	lo, hi = acts[src].frame_range
	print("КЛИП %s: %.0f кадров" % (dst, hi - lo))

if arm.animation_data is None:
	arm.animation_data_create()
ad = arm.animation_data
ad.action = None
for act in bpy.data.actions:
	if any(t.name == act.name for t in ad.nla_tracks):
		continue
	track = ad.nla_tracks.new()
	track.name = act.name
	track.strips.new(act.name, 1, act)
	track.mute = True

keep = {arm.name, body.name, "sword_hand", "pick_hand", "pick_back", "shield_back"}
for ob in list(scene.objects):
	if ob.name in keep:
		continue
	print("ЛИШНИЙ, УДАЛЯЮ:", ob.name, ob.type)
	bpy.data.objects.remove(ob, do_unlink=True)

export(NAME, arm)
print("АДАПТАЦИЯ ГОТОВА: %s.glb" % NAME)

if "poses" in ARGS:
	rig = type("R", (), {"ob": arm})()
	gear = {"sword_hand", "pick_hand", "pick_back", "shield_back"}

	def show(names):
		for ob in scene.objects:
			if ob.type == "MESH" and ob.name in gear:
				ob.hide_render = ob.name not in names

	def shot(nm, action=None, frame=None, yaw=30.0, pitch=16.0, tools=()):
		show(tools)
		preview(nm, yaw=yaw, pitch=pitch, rig=rig, action=action, frame=frame)

	worn = ("sword_hand", "shield_back", "pick_back")
	shot("hero_red_idle", "idle", 8, tools=worn)
	shot("hero_red_back", "idle", 8, yaw=200, pitch=12, tools=worn)
	shot("hero_red_walk", "walk", 10, yaw=50, tools=worn)
	shot("hero_red_attack", "attack", 14, yaw=40, pitch=18, tools=("sword_hand", "shield_back"))
	shot("hero_red_attack2", "attack2", 12, yaw=40, pitch=18, tools=("sword_hand", "shield_back"))
	shot("hero_red_attack3", "attack3", 12, yaw=40, pitch=18, tools=("sword_hand", "shield_back"))
	shot("hero_red_attack4", "attack4", 12, yaw=40, pitch=18, tools=("sword_hand", "shield_back"))
	shot("hero_red_work", "work", 40, yaw=50, pitch=16, tools=("pick_hand", "shield_back"))
	shot("hero_red_work2", "work2", 38, yaw=50, pitch=16, tools=("pick_hand", "shield_back"))
	shot("hero_red_death", "death", 70, yaw=40, pitch=20, tools=("sword_hand", "shield_back"))
	for ob in scene.objects:
		if ob.type == "MESH" and ob.name in gear:
			ob.hide_render = False
