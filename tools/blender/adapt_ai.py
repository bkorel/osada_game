"""Адаптация модели от Meshy под игру.
tools/blender.sh adapt_ai.py <вход.glb> <имя-в-assets> [ключ=значение ...] [poses] [sheet=клип]

Персонаж со скелетом — как раньше (нужны clips=…).
Статичный проп (дерево, куст, домик, зверёк без рига): нет арматуры или static=1.
  tris=4000   потолок треугольников после децимации
  h=8.5       высота в метрах (опора на z=0)
  yaw=180     доп. поворот вокруг Z в градусах (по умолчанию 180: Meshy −Y → игра +Y)

- текстура запекается в цвет вершин (COLOR_0), материал matte;
- кости Head/LeftHand/RightHand -> head/hand_l/hand_r;
- клипы переименовываются по clips=, обрезаются crop= и растягиваются до fit=.
"""

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import MAT, METAL, export, preview, reset, tris  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = os.path.abspath(ARGS[0])
NAME = ARGS[1]
OPT = {}
for a in ARGS[2:]:
	if "=" in a:
		k, v = a.split("=", 1)
		OPT[k] = v
FLAGS = [a for a in ARGS[2:] if "=" not in a]

CLIPS = dict(p.split(":") for p in OPT["clips"].split(",")) if "clips" in OPT else {}
CROP = {}
for p in OPT.get("crop", "").split(","):
	if p:
		n, r = p.split(":")
		lo, hi = r.split("-")
		CROP[n] = (float(lo), float(hi))
FIT = {}
for p in OPT.get("fit", "").split(","):
	if p:
		n, s = p.split(":")
		FIT[n] = float(s)

reset()
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=SRC)
FPS = scene.render.fps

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


def bake_colors(body):
	me = body.data
	col_attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
	me.color_attributes.active_color = col_attr
	uv = me.uv_layers.active
	srcs = [slot_source(s.material) for s in body.material_slots]
	for poly in me.polygons:
		img, flat = srcs[poly.material_index] if poly.material_index < len(srcs) else (None, (0.8, 0.8, 0.8, 1.0))
		for li in poly.loop_indices:
			if img and uv:
				w, h, arr = img_pixels(img)
				u, v = uv.data[li].uv
				x = min(int((u % 1.0) * w), w - 1)
				y = min(int((v % 1.0) * h), h - 1)
				col_attr.data[li].color = (_lin(float(arr[y, x, 0])), _lin(float(arr[y, x, 1])), _lin(float(arr[y, x, 2])), 1.0)
			else:
				col_attr.data[li].color = flat
	MATTE = MAT()
	me.materials.clear()
	me.materials.append(MATTE)
	return col_attr


def weld_and_decimate(body, budget):
	"""Сварка дублей, потом децимация до budget треугольников."""
	bpy.ops.object.select_all(action="DESELECT")
	body.select_set(True)
	bpy.context.view_layer.objects.active = body
	bpy.ops.object.mode_set(mode="EDIT")
	bpy.ops.mesh.select_all(action="SELECT")
	bpy.ops.mesh.remove_doubles(threshold=0.0005)
	bpy.ops.object.mode_set(mode="OBJECT")
	n = tris(body)
	if budget and n > budget:
		mod = body.modifiers.new("decimate", "DECIMATE")
		mod.ratio = float(budget) / float(n)
		bpy.ops.object.modifier_apply(modifier=mod.name)
		print("ДЕЦИМАЦИЯ: %d -> %d тр. (потолок %d)" % (n, tris(body), budget))
	else:
		print("ТРЕУГОЛЬНИКОВ: %d (потолок %s)" % (n, budget or "—"))


def ground_and_scale(body, height):
	"""Опора на z=0 по центру XY, при желании — высота height метров."""
	bpy.context.view_layer.update()
	mw = body.matrix_world
	coords = [mw @ v.co for v in body.data.vertices]
	lo = Vector((min(c.x for c in coords), min(c.y for c in coords), min(c.z for c in coords)))
	hi = Vector((max(c.x for c in coords), max(c.y for c in coords), max(c.z for c in coords)))
	cx, cy = (lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5
	body.location -= Vector((cx, cy, lo.z))
	bpy.ops.object.select_all(action="DESELECT")
	body.select_set(True)
	bpy.context.view_layer.objects.active = body
	bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
	if height:
		bpy.context.view_layer.update()
		zs = [v.co.z for v in body.data.vertices]
		hz = max(zs) - min(zs)
		if hz > 1e-4:
			k = float(height) / hz
			body.scale = (k, k, k)
			bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
			zs = [v.co.z for v in body.data.vertices]
			body.location.z -= min(zs)
			bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)


def adapt_static():
	"""Проп без скелета: склеить меши, цвет вершин, децимация, опора."""
	meshes = [o for o in scene.objects if o.type == "MESH"]
	assert meshes, "нет мешей"
	# снять родителей и склеить
	for o in meshes:
		o.parent = None
	bpy.ops.object.select_all(action="DESELECT")
	for o in meshes:
		o.select_set(True)
	bpy.context.view_layer.objects.active = meshes[0]
	if len(meshes) > 1:
		bpy.ops.object.join()
	body = bpy.context.view_layer.objects.active
	# арматуры и пустышки — прочь
	for o in [o for o in scene.objects if o.type != "MESH"]:
		bpy.data.objects.remove(o, do_unlink=True)
	bpy.ops.object.select_all(action="DESELECT")
	body.select_set(True)
	bpy.context.view_layer.objects.active = body
	bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
	yaw = float(OPT.get("yaw", "180"))
	body.rotation_euler[2] += math.radians(yaw)
	bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
	bake_colors(body)
	weld_and_decimate(body, int(OPT["tris"]) if "tris" in OPT else 0)
	ground_and_scale(body, float(OPT["h"]) if "h" in OPT else 0.0)
	dim = body.dimensions
	print("РАЗМЕРЫ: %.2f x %.2f x %.2f м" % (dim.x, dim.y, dim.z))
	export(NAME, body)
	print("АДАПТАЦИЯ ГОТОВА: %s.glb" % NAME)
	preview(NAME, [body], yaw=35.0, pitch=18.0, size=(480, 600))
	preview("%s_side" % NAME, [body], yaw=90.0, pitch=10.0, size=(480, 600))


arms = [o for o in scene.objects if o.type == "ARMATURE"]
want_static = OPT.get("static") == "1" or not arms or not CLIPS
if want_static and (OPT.get("static") == "1" or not arms):
	adapt_static()
	sys.exit(0)

arm = arms[0]
bodies = [o for o in scene.objects if o.type == "MESH" and o.parent == arm]
assert len(bodies) == 1, "ожидался один меш на скелете, нашлось %d" % len(bodies)
body = bodies[0]
for o in [o for o in scene.objects if o.type == "MESH" and o != body]:
	print("ЛИШНИЙ МЕШ, УДАЛЯЮ:", o.name)
	bpy.data.objects.remove(o, do_unlink=True)

# ---------- масштаб в данные ----------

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


# сдвиги костей в клипах — в старых единицах (см), в метры
for act in bpy.data.actions:
	for fc in all_fcurves(act):
		if fc.data_path.endswith(".location"):
			for kp in fc.keyframe_points:
				kp.co.y *= 0.01
				kp.handle_left.y *= 0.01
				kp.handle_right.y *= 0.01
			fc.update()

# Meshy смотрит в -Y, игра — в +Y: поворачиваем объект скелета, кости и клипы не трогаем.
arm.matrix_world = Matrix.Rotation(math.radians(180.0), 4, "Z") @ arm.matrix_world

col_attr = bake_colors(body)

# ---------- материалы (металл опционально) ----------

if OPT.get("metal") == "1":
	me = body.data
	MET = METAL()
	me.materials.append(MET)
	metal_faces = 0
	for poly in me.polygons:
		r = g = b = 0.0
		for li in poly.loop_indices:
			c = col_attr.data[li].color
			r, g, b = r + c[0], g + c[1], b + c[2]
		n = len(poly.loop_indices)
		r, g, b = r / n, g / n, b / n
		if max(r, g, b) - min(r, g, b) < 0.085 and max(r, g, b) > 0.42:
			poly.material_index = 1
			metal_faces += 1
	print("СТАЛЬНЫХ ГРАНЕЙ: %d из %d" % (metal_faces, len(me.polygons)))

# ---------- кости ----------

for old, new in {"Head": "head", "LeftHand": "hand_l", "RightHand": "hand_r"}.items():
	if old in arm.data.bones:
		arm.data.bones[old].name = new
	vg = body.vertex_groups.get(old)
	if vg:
		vg.name = new
for check in ("head", "hand_l", "hand_r"):
	assert check in body.vertex_groups, "нет группы " + check

# ---------- клипы ----------


def retime(act, lo, hi, seconds):
	"""Оставить кадры lo..hi (None — весь клип) и уложить в seconds секунд."""
	fcs = all_fcurves(act)
	if lo is None:
		lo = min(kp.co.x for fc in fcs for kp in fc.keyframe_points)
		hi = max(kp.co.x for fc in fcs for kp in fc.keyframe_points)
	factor = (seconds * FPS) / (hi - lo) if seconds else 1.0
	for fc in fcs:
		v_lo, v_hi = fc.evaluate(lo), fc.evaluate(hi)
		for i in range(len(fc.keyframe_points) - 1, -1, -1):
			x = fc.keyframe_points[i].co.x
			if x < lo - 1e-4 or x > hi + 1e-4:
				fc.keyframe_points.remove(fc.keyframe_points[i])
		fc.keyframe_points.insert(lo, v_lo)
		fc.keyframe_points.insert(hi, v_hi)
		for kp in fc.keyframe_points:
			for pt in (kp.co, kp.handle_left, kp.handle_right):
				pt.x = (pt.x - lo) * factor
		fc.update()


for act in list(bpy.data.actions):
	new = CLIPS.get(act.name)
	if new is None:
		print("КЛИП ЛИШНИЙ, УДАЛЯЮ:", act.name)
		bpy.data.actions.remove(act)
		continue
	act.name = new
for want in CLIPS.values():
	assert want in bpy.data.actions, "нет клипа " + want

for act in bpy.data.actions:
	crop = CROP.get(act.name)
	if crop or act.name in FIT:
		retime(act, crop[0] if crop else None, crop[1] if crop else None, FIT.get(act.name))

ad = arm.animation_data
ad.action = None
for track in list(ad.nla_tracks):
	ad.nla_tracks.remove(track)
for act in bpy.data.actions:
	t = ad.nla_tracks.new()
	t.name = act.name
	t.strips.new(act.name, 1, act)
	t.mute = True

for act in bpy.data.actions:
	fcs = all_fcurves(act)
	length = max(kp.co.x for fc in fcs for kp in fc.keyframe_points) / FPS
	hips = [fc for fc in fcs if "Hips" in fc.data_path and fc.data_path.endswith(".location")]
	travel = ""
	if hips:
		parts = []
		for fc in hips:
			ys = [kp.co.y for kp in fc.keyframe_points]
			parts.append("%.2f" % (max(ys) - min(ys)))
		travel = " ход таза по осям: " + "/".join(parts)
	print("КЛИП %s: %.2f с%s" % (act.name, length, travel))

dim = body.dimensions
print("РАЗМЕРЫ: %.2f x %.2f x %.2f м" % (dim.x, dim.y, dim.z))

export(NAME, arm)
print("АДАПТАЦИЯ ГОТОВА: %s.glb" % NAME)

rig = type("R", (), {"ob": arm})()
ad.action = None


def shot(nm, action=None, frame=None, yaw=30.0, pitch=18.0):
	preview(nm, yaw=yaw, pitch=pitch, rig=rig, action=action, frame=frame, size=(480, 600))


if "poses" in FLAGS:
	for act in bpy.data.actions:
		end = int(max(kp.co.x for fc in all_fcurves(act) for kp in fc.keyframe_points))
		for i, frac in enumerate((0.0, 0.25, 0.5, 0.75, 1.0)):
			shot("%s_%s_%d" % (NAME, act.name, i), act.name, int(end * frac), yaw=210.0, pitch=14.0)

if "sheet" in OPT:
	act = bpy.data.actions[OPT["sheet"]]
	end = int(max(kp.co.x for fc in all_fcurves(act) for kp in fc.keyframe_points))
	for f in range(0, end + 1, max(1, end // 8)):
		shot("%s_sheet_%s_%03d" % (NAME, act.name, f), act.name, f, yaw=125.0, pitch=10.0)
