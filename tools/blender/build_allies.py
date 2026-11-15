"""Свои люди замка: мечник, командир, лучник, работяга.

Та же сборка, что у героя (Biped): синий и золото, светлая сталь.
Чего в Biped нет — лук, колчан, знамя, высокий плюмаж, шапка, топор в плоскости удара —
собрано здесь. Оружие висит на fore_l/fore_r, как меч героя.

tools/blender.sh build_allies.py preview
"""

import math
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from biped import *  # noqa: E402,F401,F403
from mathutils import Euler, Vector  # noqa: E402

SHOW = "preview" in sys.argv

TEAM = P.cloth_blue
DARK = "#1f3f86"
MAIL = "#8d949c"
LINEN = "#c4b18a"
PANTS = "#6a4b32"
FPS = 30.0
# Кадры удара: замах меча (biped slash), выпуск стрелы, нижняя точка топора (biped work).
SLASH_HIT = 8
SHOT_HIT = 14
WORK_HIT = 13


def proportions(height, shoulder=1.0, bulk=1.0):
	"""Пропорции Biped так, чтобы макушка (без шлема) была на заданной высоте."""
	crown0 = DEFAULT["head_z"] + DEFAULT["head_r"] * DEFAULT["head_scale"][2]
	k = height / crown0
	spec = {}
	for key in ("hip", "knee", "ankle", "leg_w", "waist", "chest", "shoulder", "neck", "shoulder_w", "hand_r", "head_r", "head_z"):
		spec[key] = DEFAULT[key] * k
	for key in ("leg_r", "torso_r", "arm", "arm_r", "foot"):
		spec[key] = tuple(v * k for v in DEFAULT[key])
	spec["shoulder_w"] *= shoulder
	spec["torso_r"] = tuple(v * bulk for v in spec["torso_r"])
	return spec


def scale_of(b):
	return b.s["head_z"] / DEFAULT["head_z"]


def add_hands(b):
	"""Кисти отдельными костями: у героя их нет (оружие на предплечье), игре они нужны по имени."""
	J, s = b.J, b.s
	for side in ("l", "r"):
		d = J["fore_dir_" + side]
		b.rig.bone("hand_" + side, J["wrist_" + side], J["hand_" + side] + d * s["hand_r"], "fore_" + side)


def surcoat(b, col):
	"""Синяя накидка поверх кольчуги, без золотой каймы — тот же крой, что у героя."""
	s = b.s
	tab = lathe(
		[
			(s["torso_r"][0] * 1.07, 0.0),
			(s["torso_r"][1] * 1.05, s["chest"] - s["waist"]),
			(s["torso_r"][2] * 1.04, s["shoulder"] - s["waist"] - 0.04),
			(s["torso_r"][2] * 0.86, s["shoulder"] - s["waist"] + 0.035),
		],
		col=col, seg=18, scale=(0.8, s["torso_flat"] * 1.06, 1.0), smooth=180)
	move(tab, at=b.J["waist"])
	b.add(tab, "chest")


def device(b, scale=1.0):
	"""Золотой крест замка на груди, чуть впереди накидки, чтобы не утонул в ней."""
	s = b.s
	y = s["torso_r"][1] * s["torso_flat"] * 1.22 + 0.02
	z = (s["chest"] + s["shoulder"]) * 0.5 - 0.04
	k = scale
	b.add(box((0.046 * k, 0.016, 0.13 * k), at=(0, y, z), col=P.gold, bevel=0.004, mat=METAL()), "chest")
	b.add(box((0.13 * k, 0.016, 0.046 * k), at=(0, y, z + 0.012 * k), col=P.gold, bevel=0.004, mat=METAL()), "chest")


def cap(b, col, point=0.16, brim=True):
	"""Шапка выше глаз: нижнее кольцо на лбу, лицо не закрыто."""
	hr, h = b.s["head_r"], b.J["head"]
	z0 = hr * 0.28
	b.add(lathe(
		[
			(hr * 0.9, z0),
			(hr * 1.02, z0 + hr * 0.18),
			(hr * 0.7, z0 + point * 0.55),
			(hr * 0.22, z0 + point * 0.85),
			(0.0, z0 + point),
		],
		at=h, col=col, seg=16, smooth=180, cap=False), "head")
	if brim:
		b.add(lathe(
			[(hr * 0.88, z0 - 0.008), (hr * 1.08, z0 + 0.004), (hr * 0.9, z0 + 0.02)],
			at=h, col=mix(col, "#000000", 0.22), seg=16, cap=False), "head")


def soft_cap(b, col):
	"""Шапка поверх всей макушки. cap() уже головы: сфера торчит дырой сверху."""
	hr, h = b.s["head_r"], b.J["head"]
	z0 = hr * 0.42
	b.add(lathe(
		[
			(hr * 1.18, z0),
			(hr * 1.28, z0 + hr * 0.18),
			(hr * 1.05, hr * 0.85),
			(hr * 0.45, hr * 1.12),
			(0.0, hr * 1.28),
		],
		at=h, col=col, seg=16, smooth=180, cap=True), "head")
	b.add(lathe(
		[(hr * 1.12, z0 - 0.006), (hr * 1.38, z0 + 0.012), (hr * 1.12, z0 + 0.03)],
		at=h, col=mix(col, "#000000", 0.2), seg=16, cap=False), "head")


def pointed_hood(b, col):
	"""Капюшон лучника: острый верх и хвост на затылок, лицо открыто."""
	cap(b, col, point=b.s["head_r"] * 1.35, brim=False)
	hr, h = b.s["head_r"], b.J["head"]
	b.add(limb(
		h + Vector((0, -hr * 0.5, hr * 0.15)),
		b.J["neck"] + Vector((0, -hr * 0.45, -0.02)),
		hr * 0.58, hr * 0.26, col=col, seg=8), "head")
	s = b.s
	b.add(lathe(
		[(s["torso_r"][2] * 1.35, -0.03), (s["torso_r"][2] * 1.0, 0.05), (0.1, 0.12)],
		at=b.J["shoulders"], col=col, seg=16, scale=(1.02, 0.78, 1.0), smooth=180, cap=False), "chest")


def tall_plume(b, col):
	"""Высокий плюмаж. Штатный plume у шлема — низкий гребень, в строю сверху его не видно."""
	hr, h = b.s["head_r"], b.J["head"]
	base = h + Vector((0.0, -0.02, hr * 1.2))
	rise = hr * 2.3
	b.add(sphere(hr * 0.18, at=base, col=P.gold, seg=8, mat=METAL()), "head")
	fans = ((0.0, 0.0, 1.0, 1.0, col), (-1.0, -0.02, 0.78, 0.72, mix(col, DARK, 0.35)), (1.0, -0.02, 0.78, 0.72, mix(col, DARK, 0.35)))
	for sx, back, ht, rad, feather in fans:
		tip = base + Vector((sx * hr * 0.7, back - 0.06, rise * ht))
		mid = base.lerp(tip, 0.5) + Vector((sx * hr * 0.12, -0.015, 0))
		r = hr * 0.22 * rad
		b.add(limb(base, mid, r * 0.65, r, col=feather, seg=7), "head")
		b.add(limb(mid, tip, r, r * 0.22, col=feather, seg=7), "head")


def gambeson(b, col):
	"""Стёганка: пухлее кольчуги, горизонтальные полосы."""
	s = b.s
	wr, cr, sr = s["torso_r"]
	w = s["waist"]
	ob = lathe(
		[
			(wr * 1.1, -0.02), (wr * 1.18, 0.05), (wr * 1.08, 0.1),
			(cr * 1.12, s["chest"] - w), (cr * 1.18, s["chest"] - w + 0.08),
			(sr * 1.12, s["shoulder"] - w - 0.02), (sr * 0.92, s["shoulder"] - w + 0.04),
			(0.09, s["neck"] - w - 0.01), (0.0, s["neck"] - w),
		],
		col=col, seg=18, scale=(1.0, s["torso_flat"] * 1.08, 1.0), smooth=180)
	move(ob, at=b.J["waist"])

	def stripes(c, _n):
		return mix(col, DARK, 0.22) if int(math.floor(c.z / 0.055)) % 2 == 0 else None

	paint_faces(ob, stripes)
	b.add(ob, "chest")


def padded_sleeves(b, col):
	s, J = b.s, b.J
	for side in ("l", "r"):
		sh, el, wr = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
		b.add(limb(sh, el, s["arm_r"][0] * 1.28, s["arm_r"][1] * 1.18, col=col, seg=10), "arm_" + side)
		b.add(limb(el, el.lerp(wr, 0.85), s["arm_r"][1] * 1.16, s["arm_r"][2] * 1.2, col=col, seg=10), "fore_" + side)


def shirt_sleeves(b, col):
	"""Рукава до локтя: предплечья работяги голые. Манжета, чтобы обрез не выглядел рваным."""
	s, J = b.s, b.J
	cuff = mix(col, "#000000", 0.18)
	for side in ("l", "r"):
		sh, el = J["shoulder_" + side], J["elbow_" + side]
		end = sh.lerp(el, 0.72)
		b.add(limb(sh, end, s["arm_r"][0] * 1.15, s["arm_r"][1] * 1.02, col=col, seg=10), "arm_" + side)
		b.add(sphere(s["arm_r"][1] * 1.18, at=end, col=cuff, scale=(1.25, 1.25, 0.4), seg=8), "arm_" + side)


# ----- то, чего нет у Biped -----

def make_bow(k):
	"""Длинный лук: рукоять в нуле, выстрел +Y, тетива сзади.

	Прогиб около 20 см. Прежний, в несколько сантиметров, сбоку читался прямой палкой,
	а нижнее плечо упиралось в землю у сапога.
	"""
	upper, lower = 0.72 * k, 0.42 * k
	sag = 0.20 * k
	pts = [
		(0.0, -sag * 0.9, -lower),
		(0.0, -sag * 0.28, -lower * 0.5),
		(0.0, 0.01 * k, 0.0),
		(0.0, -sag * 0.28, upper * 0.5),
		(0.0, -sag * 1.0, upper),
	]
	radii = [0.010 * k, 0.015 * k, 0.021 * k, 0.015 * k, 0.009 * k]
	parts = [limb(pts[i], pts[i + 1], radii[i], radii[i + 1], col=P.wood_dark, seg=7) for i in range(4)]
	parts.append(cyl(0.026 * k, 0.12 * k, col=P.leather, seg=8))
	parts.append(cyl(0.030 * k, 0.036 * k, col=TEAM, seg=8))
	parts.append(limb(pts[0], pts[-1], 0.008 * k, col=P.rope, seg=5))
	parts.append(sphere(0.016 * k, at=pts[0], col=P.steel, seg=6, mat=METAL()))
	parts.append(sphere(0.016 * k, at=pts[-1], col=P.steel, seg=6, mat=METAL()))
	return join(parts, "bow")


def make_arrow(k):
	"""Стрела вдоль +Y: оперение у тетивы, наконечник вперёд. Без жёлтого — это цвет осаждающих."""
	length = 0.66 * k
	y0 = -0.17 * k
	shaft = cyl(0.008 * k, length, col=P.wood_light, seg=6, rot=(-90, 0, 0), at=(0, y0 + length * 0.5, 0))
	head = cone(0.014 * k, 0.07 * k, at=(0, y0 + length - 0.012 * k, 0), col=P.steel, seg=6, rot=(-90, 0, 0), mat=METAL())
	parts = [shaft, head]
	for ang in (0, 120, 240):
		fin = box((0.004 * k, 0.07 * k, 0.02 * k), col=P.cloth_white, bevel=0)
		parts.append(move(fin, rot=(0, ang, 0), at=(0, y0 + 0.04 * k, 0)))
	return join(parts, "arrow")


def add_quiver(b, k):
	s = b.s
	origin = Vector((s["shoulder_w"] * 0.72, -s["torso_r"][1] * s["torso_flat"] - 0.1 * k, s["chest"] - 0.04 * k))
	parts = [
		cyl(0.05 * k, 0.42 * k, at=origin, col=P.leather_dark, seg=8),
		cyl(0.062 * k, 0.028 * k, at=origin + Vector((0, 0, 0.2 * k)), col=P.leather, seg=8),
	]
	for x, y in ((0.015, 0.01), (-0.016, 0.008), (0.0, -0.016)):
		base = origin + Vector((x * k, y * k, 0.24 * k))
		parts.append(cyl(0.0055 * k, 0.2 * k, at=base + Vector((0, 0, 0.08 * k)), col=P.wood_light, seg=4))
		parts.append(box((0.004 * k, 0.02 * k, 0.028 * k), at=base + Vector((0, 0, 0.2 * k)), col=P.cloth_white, bevel=0))
	b.add(join(parts, "quiver"), "chest")


def make_banner(k):
	"""Знамя за спиной: древко вдоль Z от нуля, полотнище наклонено назад, чтобы сверху была плоскость, а не ребро."""
	pole_h = 1.5 * k
	bar_z = pole_h - 0.05 * k
	pole = cyl(0.018 * k, pole_h, at=(0, 0, pole_h * 0.5), col=P.wood_dark, seg=8)
	finial = sphere(0.04 * k, at=(0, 0, pole_h), col=P.gold, seg=8, mat=METAL())
	bar = cyl(0.014 * k, 0.54 * k, at=(0, 0, bar_z), col=P.wood, seg=6, rot=(0, 90, 0))
	caps = [sphere(0.026 * k, at=(sx * 0.27 * k, 0, bar_z), col=P.gold, seg=6, mat=METAL()) for sx in (-1.0, 1.0)]
	# Рамка, а не золотая плита: сзади тоже синее полотнище и крест.
	w, h, t = 0.50 * k, 0.56 * k, 0.04 * k
	frame = [
		box((w, 0.02 * k, t), at=(0, 0, h * 0.5 - t * 0.5), col=P.gold, bevel=0.002, mat=METAL()),
		box((w, 0.02 * k, t), at=(0, 0, -h * 0.5 + t * 0.5), col=P.gold, bevel=0.002, mat=METAL()),
		box((t, 0.02 * k, h), at=(-w * 0.5 + t * 0.5, 0, 0), col=P.gold, bevel=0.002, mat=METAL()),
		box((t, 0.02 * k, h), at=(w * 0.5 - t * 0.5, 0, 0), col=P.gold, bevel=0.002, mat=METAL()),
	]

	def flag_face(y):
		cloth = box((w - t * 2.4, 0.01 * k, h - t * 2.4), at=(0, y, 0), col=TEAM, bevel=0.002)
		cv = box((0.062 * k, 0.016 * k, 0.26 * k), at=(0, y, 0.02 * k), col=P.gold, bevel=0.002, mat=METAL())
		ch = box((0.22 * k, 0.016 * k, 0.058 * k), at=(0, y, 0.05 * k), col=P.gold, bevel=0.002, mat=METAL())
		return [cloth, cv, ch]

	panel = join(frame + flag_face(0.014 * k) + flag_face(-0.014 * k), "panel")
	# Наклон назад: сверху полотнище — синее пятно с золотым крестом, и оно не лезет в затылок.
	move(panel, rot=(34, 0, 0), at=(0, -0.06 * k, bar_z - 0.16 * k))
	return join([pole, finial, bar, panel] + caps, "banner")


def add_banner(b, k):
	s = b.s
	y = -s["torso_r"][1] * s["torso_flat"] - 0.30 * k
	base = Vector((0.0, y, s["shoulder"] - 0.16 * k))
	b.rig.bone("banner", base, base + Vector((0, -0.06 * k, 0.42 * k)), "chest")
	ban = make_banner(k)
	move(ban, at=base)
	b.add(ban, "banner")
	# Гнездо на спине не качается: древко крутится внутри него.
	b.add(cyl(0.045 * k, 0.1 * k, at=base + Vector((0, 0.02 * k, 0.04 * k)), col=P.leather_dark, seg=8, rot=(20, 0, 0)), "chest")


def make_axe(k):
	"""Топор в плоскости удара (YZ): Biped.axe развёрнут боком и в замахе бьёт плашмя."""
	length = 0.7 * k
	handle = cyl(0.02 * k, length * 0.86, col=P.wood_dark, seg=8, rot=(90, 0, 0), at=(0, length * 0.34, 0))
	wrap = cyl(0.026 * k, 0.1 * k, col=P.leather, seg=8, rot=(90, 0, 0), at=(0, 0.06 * k, 0))
	butt = sphere(0.028 * k, at=(0, -0.05 * k, 0), col=P.iron, seg=8, mat=METAL())
	eye = box((0.045 * k, 0.07 * k, 0.04 * k), at=(0, length * 0.74, 0), col=P.iron, bevel=0.006, mat=METAL())
	# Контур в XY, толщина по Z; поворот Y на 90° кладёт лезвие в плоскость YZ.
	bit = prism(
		[(0.0, -0.02), (0.16, -0.06), (0.2, 0.04), (0.12, 0.12), (0.0, 0.08)],
		0.02 * k, col=P.steel, mat=METAL(), bevel=0.004)
	move(bit, rot=(0, 90, 0), at=(0, length * 0.78, 0.02 * k))
	return join([handle, wrap, butt, eye, bit], "axe")


def add_crate(b, k):
	s = b.s
	y = -s["torso_r"][1] * s["torso_flat"] - 0.2 * k
	z = s["chest"] + 0.02 * k
	body = box((0.36 * k, 0.22 * k, 0.26 * k), at=(0, y, z), col=P.wood, bevel=0.008)
	slat_a = box((0.38 * k, 0.03 * k, 0.04 * k), at=(0, y - 0.1 * k, z + 0.06 * k), col=P.wood_dark, bevel=0.003)
	slat_b = box((0.38 * k, 0.03 * k, 0.04 * k), at=(0, y - 0.1 * k, z - 0.06 * k), col=P.wood_dark, bevel=0.003)
	# Тряпица на крышке: сверху короб — коричневый прямоугольник с синим пятном.
	rag = box((0.16 * k, 0.14 * k, 0.018 * k), at=(0.02 * k, y - 0.01 * k, z + 0.14 * k), col=TEAM, bevel=0.002)
	rope = cyl(0.01 * k, 0.3 * k, at=(0, y, z + 0.02 * k), col=P.rope, seg=6, rot=(0, 90, 0))
	b.add(join([body, slat_a, slat_b, rag, rope], "crate"), "chest")


# ----- анимации поверх набора Biped -----

def _with_action(rig, name):
	ad = rig.ob.animation_data
	muted = [tr.mute for tr in ad.nla_tracks]
	for tr in ad.nla_tracks:
		tr.mute = True
	ad.action = bpy.data.actions[name]
	return ad, muted


def _restore(rig, ad, muted):
	ad.action = None
	for tr, was in zip(ad.nla_tracks, muted):
		tr.mute = was
	for pb in rig.ob.pose.bones:
		pb.rotation_quaternion = (1, 0, 0, 0)
		pb.location = (0, 0, 0)
		pb.scale = (1, 1, 1)


def key_euler(rig, action, bone, keys):
	"""Дописать поворот кости в уже собранное действие. Углы — как в Rig.action."""
	ad, muted = _with_action(rig, action)
	pb = rig.ob.pose.bones[bone]
	rest = pb.bone.matrix_local.to_3x3()
	prev = None
	for frame, value in keys:
		world = Euler((math.radians(value[0]), math.radians(value[1]), math.radians(value[2])), "XYZ").to_matrix()
		quat = (rest.inverted() @ world @ rest).to_quaternion()
		if prev is not None and quat.dot(prev) < 0.0:
			quat.negate()
		prev = quat.copy()
		pb.rotation_quaternion = quat
		pb.keyframe_insert("rotation_quaternion", frame=frame)
	_restore(rig, ad, muted)


def key_scale(rig, action, bone, length, fn):
	ad, muted = _with_action(rig, action)
	pb = rig.ob.pose.bones[bone]
	for frame in range(length + 1):
		s = max(float(fn(frame)), 0.001)
		pb.scale = (s, s, s)
		pb.keyframe_insert("scale", frame=frame)
	_restore(rig, ad, muted)


def rest_pose(rig):
	ad = rig.ob.animation_data
	if ad is None:
		return
	ad.action = None
	for tr in ad.nla_tracks:
		tr.mute = False
	for pb in rig.ob.pose.bones:
		pb.rotation_quaternion = (1, 0, 0, 0)
		pb.location = (0, 0, 0)
		pb.scale = (1, 1, 1)
	bpy.context.view_layer.update()


def bounds(b, action, frame):
	ad, muted = _with_action(b.rig, action)
	bpy.context.scene.frame_set(frame)
	bpy.context.view_layer.update()
	deps = bpy.context.evaluated_depsgraph_get()
	ev = b.rig.mesh.evaluated_get(deps)
	mw = ev.matrix_world
	me = ev.to_mesh()
	zs = [(mw @ v.co).z for v in me.vertices]
	ev.to_mesh_clear()
	_restore(b.rig, ad, muted)
	return (min(zs), max(zs)) if zs else (0.0, 0.0)


def loop_delta(rig, name):
	"""Насколько поза кадра 0 отличается от последнего. 0 — цикл замкнут."""
	act = bpy.data.actions[name]
	end = int(round(act.frame_range[1]))
	ad, muted = _with_action(rig, name)

	def snap(frame):
		bpy.context.scene.frame_set(frame)
		bpy.context.view_layer.update()
		poses = []
		for pb in rig.ob.pose.bones:
			q = pb.rotation_quaternion
			poses.append((abs(q.dot(q)), tuple(round(c, 4) for c in pb.location), tuple(round(c, 4) for c in pb.scale)))
		return [pb.rotation_quaternion.copy() for pb in rig.ob.pose.bones], poses

	qa, _a = snap(0)
	qb, pb = snap(end)
	_restore(rig, ad, muted)
	rot = max(1.0 - abs(a.dot(b)) for a, b in zip(qa, qb))
	return rot


def common_shots(extra):
	base = [
		("idle", dict(action="idle", frame=8, yaw=32, pitch=16, zoom=0.92)),
		("back", dict(action="idle", frame=8, yaw=208, pitch=20, zoom=0.92)),
		("top", dict(action="idle", frame=0, yaw=18, pitch=66, zoom=0.82)),
		("walk", dict(action="walk", frame=6, yaw=50, pitch=18, zoom=0.9)),
	]
	return base + extra


def publish(b, hit, shots):
	if SHOW:
		for suffix, kw in shots:
			preview("%s_%s" % (b.name, suffix), rig=b.rig, **kw)
	crown = b.s["head_z"] + b.s["head_r"] * b.s["head_scale"][2]
	z_idle = bounds(b, "idle", 0)
	z_walk = min(bounds(b, "walk", 6)[0], bounds(b, "walk", 18)[0])
	anims = []
	for act in sorted(bpy.data.actions, key=lambda a: a.name):
		end = int(round(act.frame_range[1]))
		anims.append("%s %d/%.2fs" % (act.name, end, end / FPS))
	loops = "idle %.5f walk %.5f" % (loop_delta(b.rig, "idle"), loop_delta(b.rig, "walk"))
	bones = [pb.name for pb in b.rig.ob.pose.bones]
	need = ",".join(n for n in ("hand_l", "hand_r", "head") if n in bones)
	n = tris(b.rig.mesh)
	print("REPORT %s | crown %.3f | z_idle %.3f..%.3f | z_walk_min %.3f | %d tris | %s | hit %s | loop %s | %s" % (
		b.name, crown, z_idle[0], z_idle[1], z_walk, n, ", ".join(anims), hit, loops, need))
	rest_pose(b.rig)
	b.export()


def soldier_body(b):
	b.body().face(brow="#5a3a22")
	add_hands(b)
	surcoat(b, TEAM)
	return b


def swordsman():
	reset()
	b = Biped("swordsman", torso=MAIL, legs="#3b3f4a", boots=P.leather, hands=P.leather, **proportions(1.85, 0.96, 0.98))
	soldier_body(b)
	k = scale_of(b)
	b.boots().gloves().skirt(TEAM, length=0.36 * k, flare=1.28).belt(buckle=P.steel)
	b.helmet(P.steel)
	device(b, 0.85 * k / 0.95)
	b.shield("arm", col=TEAM, rim=P.steel, boss=P.gold, r=0.30 * k)
	b.sword("r", length=0.76 * k, guard=P.gold)
	b.build().anims("slash")
	publish(b, "attack f%d" % SLASH_HIT, common_shots([
		("attack", dict(action="attack", frame=SLASH_HIT, yaw=62, pitch=14, zoom=0.9)),
		("windup", dict(action="attack", frame=4, yaw=62, pitch=16, zoom=0.9)),
	]))


def commander():
	reset()
	b = Biped("commander", torso=MAIL, legs="#3b3f4a", boots=P.leather, hands=P.leather, **proportions(1.95, 1.08, 1.02))
	soldier_body(b)
	k = scale_of(b)
	b.beard("#6b4326", size=0.72)
	b.boots().gloves().skirt(TEAM, length=0.38 * k, flare=1.3).belt(buckle=P.gold)
	b.helmet(P.steel)
	tall_plume(b, TEAM)
	b.pauldrons(P.steel, 0.9)
	b.cape(DARK, length=0.88, trim=P.gold)
	device(b, 0.95)
	add_banner(b, k)
	b.sword("r", length=0.82 * k, guard=P.gold)
	b.build().anims("slash")
	# Знамя отстаёт на шаг. Кадры 0 и 24 совпадают — цикл шага не рвётся.
	key_euler(b.rig, "walk", "banner", [
		(0, (-4, 0, -5)),
		(6, (2, 0, 5)),
		(12, (-4, 0, -5)),
		(18, (2, 0, 5)),
		(24, (-4, 0, -5)),
	])
	publish(b, "attack f%d" % SLASH_HIT, common_shots([
		("attack", dict(action="attack", frame=SLASH_HIT, yaw=58, pitch=16, zoom=0.78)),
		("walk_b", dict(action="walk", frame=18, yaw=140, pitch=22, zoom=0.78)),
	]))


def archer_attack_keys():
	# Кадр 0 совпадает с покоем лучника (почти прямая левая рука — лук висит вертикально).
	# К кадру 12 рука поднята: вертикальный лук наклоняется вместе с ней, стрела смотрит вверх-вперёд.
	return {
		"spine": [(0, (-2, 0, 0)), (6, (2, 0, -6)), (12, (4, 0, -8)), (15, (2, 0, -4)), (20, (0, 0, -2)), (24, (-2, 0, 0))],
		"head": [(0, (0, 0, 4)), (6, (12, 0, 8)), (12, (22, 0, 10)), (15, (16, 0, 6)), (20, (6, 0, 4)), (24, (0, 0, 4))],
		"arm_l": [(0, (6, 6, 0)), (6, (34, 2, 4)), (12, (62, -4, 8)), (15, (62, -4, 8)), (20, (18, 2, 4)), (24, (6, 6, 0))],
		"fore_l": [(0, (12, 0, 0)), (6, (10, 0, 0)), (12, (8, 0, 0)), (15, (8, 0, 0)), (20, (12, 0, 0)), (24, (12, 0, 0))],
		"arm_r": [(0, (4, -5, 0)), (6, (30, -20, 10)), (12, (52, -24, 14)), (15, (68, -6, 6)), (20, (18, -6, 2)), (24, (4, -5, 0))],
		"fore_r": [(0, (38, 0, 0)), (6, (78, 0, 0)), (12, (100, 0, 0)), (15, (18, 0, 0)), (20, (28, 0, 0)), (24, (38, 0, 0))],
		"hips.loc": [(0, (0, 0, -0.012)), (12, (0, -0.02, -0.025)), (24, (0, 0, -0.012))],
		"thigh_l": [(0, (6, 0, 6)), (12, (12, 0, 6)), (24, (6, 0, 6))],
		"thigh_r": [(0, (-4, 0, -6)), (24, (-4, 0, -6))],
		"shin_l": [(0, (-10, 0, 0)), (24, (-10, 0, 0))],
	}


def arrow_visible(frame):
	# Натянута к кадру удара и пропадает в сам кадр выпуска.
	if frame < 5:
		return 0.001
	if frame < 8:
		return (frame - 5) / 3.0
	if frame < SHOT_HIT:
		return 1.0
	return 0.001


def archer():
	reset()
	b = Biped("archer", torso=DARK, legs=PANTS, boots=P.leather, hands=P.leather, **proportions(1.85, 0.9, 0.94))
	b.body().face(brow="#4a3428")
	add_hands(b)
	k = scale_of(b)
	gambeson(b, TEAM)
	padded_sleeves(b, TEAM)
	pointed_hood(b, DARK)
	b.boots().gloves().skirt(TEAM, length=0.26 * k, flare=1.18).belt(buckle=P.iron)
	device(b, 0.7)
	add_quiver(b, k)
	g = b.grip("l")
	bow = make_bow(k)
	move(bow, at=g)
	b.add(bow, "fore_l")
	b.rig.bone("arrow", g, g + Vector((0, 0.22 * k, 0)), "fore_l")
	arrow = make_arrow(k)
	move(arrow, at=g)
	b.add(arrow, "arrow")
	b.build().anims("none")
	# Левая рука почти прямая: иначе сгиб локтя из общего idle заваливает лук.
	key_euler(b.rig, "idle", "arm_l", [(0, (6, 6, 0)), (30, (8, 8, 0)), (60, (6, 6, 0))])
	key_euler(b.rig, "idle", "fore_l", [(0, (12, 0, 0)), (30, (15, 0, 0)), (60, (12, 0, 0))])
	key_euler(b.rig, "walk", "arm_l", [(0, (10, 4, 0)), (12, (-6, 4, 0)), (24, (10, 4, 0))])
	key_euler(b.rig, "walk", "fore_l", [(0, (14, 0, 0)), (12, (10, 0, 0)), (24, (14, 0, 0))])
	b.rig.action("attack", 24, archer_attack_keys())
	hidden = lambda _f: 0.001
	for name, length in (("idle", 60), ("walk", 24), ("death", 30)):
		key_scale(b.rig, name, "arrow", length, hidden)
	key_scale(b.rig, "attack", "arrow", 24, arrow_visible)
	publish(b, "attack f%d" % SHOT_HIT, common_shots([
		("draw", dict(action="attack", frame=12, yaw=58, pitch=18, zoom=0.85)),
		("attack", dict(action="attack", frame=SHOT_HIT, yaw=58, pitch=18, zoom=0.85)),
		("raise", dict(action="attack", frame=6, yaw=70, pitch=16, zoom=0.85)),
	]))


def worker():
	reset()
	b = Biped("worker", torso=LINEN, legs=PANTS, boots=P.leather, hands=P.skin, skin=P.skin, **proportions(1.75, 1.02, 1.06))
	b.body(bare_arms=True).face(brow="#5a3a22")
	b.beard("#6b4326", size=0.88)
	add_hands(b)
	k = scale_of(b)
	shirt_sleeves(b, LINEN)
	soft_cap(b, TEAM)
	b.boots().belt(buckle=P.iron)
	add_crate(b, k)
	axe = make_axe(k)
	move(axe, at=b.grip("r"), rot=(34, 0, 0))
	b.add(axe, "fore_r")
	b.build().anims("none", extra=("work",))
	publish(b, "work f%d" % WORK_HIT, common_shots([
		("windup", dict(action="work", frame=9, yaw=68, pitch=16, zoom=0.9)),
		("work", dict(action="work", frame=WORK_HIT, yaw=68, pitch=14, zoom=0.9)),
	]))


swordsman()
commander()
archer()
worker()
