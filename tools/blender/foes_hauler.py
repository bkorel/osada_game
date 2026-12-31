"""Носильщик лагеря: один на все фракции. Не солдат и не свой работяга.

Рубаха — ровный холст, отдельно от кожи и штанов. Плащ одним цветом и без знаков:
цвет ему потом даст игра. В руках мешок. Рабочая поза опускает ношу, это не удар.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403

SKIN = "#d9926a"
CANVAS = "#e7dfc8"
PANTS = "#3a414c"
CLOAK = "#6e655c"
BOOT = "#3f2918"
HAIR = "#3a2c22"
SACK = "#a56b3a"

# Мешок: центр в нуле, горловина вверх (+Z). Хват — по бокам горловины.
SACK_C = Vector((0.0, 0.42, 1.10))
GRIP_L = Vector((-0.10, 0.03, 0.10))
GRIP_R = Vector((0.10, 0.03, 0.10))


def make_sack():
	body = lathe([
		(0.04, 0.18), (0.085, 0.11), (0.135, 0.02), (0.145, -0.07), (0.10, -0.15), (0.04, -0.19),
	], col=SACK, seg=14, smooth=50)
	jitter(body, 0.008, seed=4, freq=2.4)
	lump = sphere(0.05, at=(0.02, 0.09, -0.03), col=SACK, seg=8, scale=(1.05, 0.75, 0.9))
	tie = lathe([(0.05, 0.10), (0.078, 0.135), (0.045, 0.16), (0.07, 0.185), (0.035, 0.21)], col=P.rope, seg=10, smooth=40)
	return join([body, lump, tie], "sack")


def make_cape():
	# Изнанка и подогнутый край замыкают полотно. У одинарной сетки при взгляде
	# спереди пропадали целые грани, по бокам оставались две полоски.
	bm = bmesh.new()
	rows = []
	for z, width, back, curve, fold in [
		(0.092, 0.099, 0.036, 0.030, 0.000),
		(0.063, 0.152, 0.094, 0.063, 0.000),
		(0.014, 0.202, 0.138, 0.086, 0.003),
		(-0.095, 0.241, 0.172, 0.085, 0.012),
		(-0.265, 0.255, 0.207, 0.077, 0.020),
		(-0.451, 0.282, 0.261, 0.060, 0.026),
		(-0.482, 0.279, 0.268, 0.056, 0.024),
	]:
		points = []
		for i in range(-8, 9):
			u = i / 8
			ridge = math.cos(3 * math.pi * u)
			hem = max(0, -z - 0.12) * (0.20 * u * u - 0.035 * ridge)
			points.append(Vector((width * u, -back + curve * u * u - fold * ridge, z + hem)))
		row = [bm.verts.new(p) for p in points]
		row.extend(bm.verts.new(p + Vector((0, 0.013, 0))) for p in reversed(points))
		if rows:
			prev = rows[-1]
			for i in range(len(row)):
				bm.faces.new((prev[i - 1], prev[i], row[i], row[i - 1]))
		rows.append(row)
	for row in (rows[0], rows[-1]):
		for i in range(len(row) // 2 - 1):
			bm.faces.new((row[i], row[i + 1], row[-2 - i], row[-1 - i]))
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
	return kit._finish(bm, "cape", CLOAK, None, 54)


def hauler():
	reset()
	b = Foe("hauler", hip=0.90, shoulder_w=0.27, torso_r=(0.19, 0.235, 0.21), torso_flat=0.80,
		arm=(0.29, 0.26), arm_r=(0.08, 0.066, 0.055), arm_out=16.0,
		leg_w=0.12, leg_r=(0.11, 0.084, 0.064), hand_r=0.074,
		head_r=0.18, head_z=1.72, foot=(0.13, 0.29, 0.095), lean=5.0, neck_r=0.062,
		skin=SKIN, torso=CANVAS, legs=PANTS, boots=BOOT, hands=SKIN)
	s, J = b.s, b.J
	hr, w = s["head_r"], s["waist"]
	wr = s["torso_r"][0]
	fl = s["torso_flat"]

	# --- тело: рубаха одним цветом, штаны и кожа отдельно ---
	b.pelvis(col=PANTS, h=0.13)
	b.torso(col=CANVAS)
	b.neck(col=SKIN)
	b.skull(col=SKIN)
	b.limbs(arm=CANVAS, fore=CANVAS, thigh=PANTS, shin=PANTS)
	b.hands(col=SKIN, fingers=4)
	b.feet(col=BOOT)
	hem = lathe([(wr * 1.18, -0.11), (wr * 1.08, -0.03), (wr * 1.02, 0.02)],
		col=CANVAS, seg=16, scale=(1.0, fl, 1.0), smooth=180, cap=False)
	b.add(move(hem, at=(0.0, 0.0, w - 0.01)), "hips")
	b.add(move(lathe([(wr * 1.12, -0.015), (wr * 1.18, 0.0), (wr * 1.18, 0.028), (wr * 1.12, 0.042)],
		col=P.rope, seg=14, scale=(1.0, fl, 1.0)), at=(0.0, 0.0, w)), "hips")
	for side in ("l", "r"):
		kn, an = J["knee_" + side], J["ankle_" + side]
		b.add(band(an, an.lerp(kn, 0.38), s["leg_r"][2] * 1.35, s["leg_r"][1] * 1.12, col=BOOT, seg=8), "shin_" + side)

	# --- лицо, шапка того же цвета, что плащ ---
	for sx in (-1.0, 1.0):
		# У висков поверхность головы уходит назад. Разворачиваем бровь и зрачок вдоль неё.
		eye = b.hd(sx * 0.058, hr * 0.91, 0.018)
		b.add(sphere(0.028, at=eye, col=P.white, seg=8, scale=(1.0, 0.85, 1.1)), "head")
		b.add(sphere(0.016, at=eye + Vector((sx * 0.002, 0.017, 0.0)), col=P.black, seg=8), "head")
		b.add(box((0.064, 0.019, 0.015), at=eye + Vector((0.0, -0.005, 0.043)),
			col=HAIR, bevel=0.005, seg=1, rot=(8, sx * 9, -sx * 21)), "head")
		b.add(sphere(0.038, at=b.hd(sx * hr * 0.96, 0.0, -0.021), col=SKIN, scale=(0.68, 0.78, 1.12), seg=8), "head")
		b.add(sphere(0.052, at=b.hd(sx * hr * 0.86, 0.047, 0.046), col=HAIR, scale=(0.61, 1.0, 1.4), seg=8), "head")
	b.add(sphere(0.03, at=b.hd(0.0, hr * 0.98, -0.03), col=mix(SKIN, "#a24530", 0.23), scale=(0.85, 1.1, 0.78), seg=8), "head")
	b.add(sphere(1.0, at=b.hd(0.0, hr * 0.87, -0.085), col="#692f24", scale=(0.039, 0.013, 0.009), seg=8), "head")
	# Купол шире и выше черепа: токарный конус оставлял дырку, и кожа торчала в темени.
	crown = b.hd(0.0, 0.02, 0.10)
	cap = sphere(0.22, col=CLOAK, scale=(1.08, 1.02, 0.58), seg=14)
	move(cap, at=crown)
	cut(cap, lambda c, n: c.z < crown.z - 0.015)
	b.add(cap, "head")
	b.mark()

	b.add(move(make_cape(), at=J["shoulders"] + Vector((0.0, -0.045, -0.02)), rot=(-s["lean"], 0, 0)), "chest")

	# --- мешок на своей кости, обе руки на горловине ---
	b.prop("sack", SACK_C, parent="chest")
	b.add(move(make_sack(), at=SACK_C), "sack")
	b.grips["sack_l"] = ("sack", SACK_C + GRIP_L)
	b.grips["sack_r"] = ("sack", SACK_C + GRIP_R)
	b.build()

	carry = (tuple(SACK_C), (-14.0, 0.0, 0.0))
	base = dict(hip=(0.0, 0.0, -0.02), spine=(-3.0, 0.0, 0.0), head=(6.0, 0.0, 0.0),
		foot_l=(-0.04, 0.06, 0, 0, 10), foot_r=(0.05, -0.05, 0, 0, -12),
		sack=carry, hand_l="sack_l", hand_r="sack_r",
		pole_l=(-1.0, -0.4, -0.5), pole_r=(1.0, -0.4, -0.5))

	def idle(f):
		t = f / 48.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["hip"] = (0.008 * math.sin(TAU * t), 0.0, -0.02 - 0.01 * br)
		q["spine"] = (-3.0 - 1.5 * br, 0.0, 2.5 * math.sin(TAU * t))
		q["head"] = (6.0 + 1.5 * br, 0.0, 8.0 * math.sin(TAU * t + 0.4))
		q["sack"] = ((SACK_C.x, SACK_C.y, SACK_C.z + 0.01 * br), (-14.0 + 2.0 * br, 0.0, 0.0))
		return q
	b.act("idle", 48, idle)

	def warms(q, ph):
		# Мешок чуть отстаёт от шага, но не уходит в живот.
		c2 = math.cos(2.0 * TAU * (ph - 0.08))
		q["sack"] = ((SACK_C.x, SACK_C.y, SACK_C.z + 0.016 * c2), (-14.0 + 3.0 * c2, 0.0, 0.0))
	b.act("walk", 24, b.walk_fn(base, n=24, cycles=1, step=0.48, lift=0.10, duty=0.62,
		drop=0.03, bob=0.018, bob_ph=0.08, sway=0.018, yaw=6, roll=3, lean=5, twist=5,
		toe=24, heel=12, arms=warms, nod=2))

	# Опустить мешок перед собой. Без замаха: руки всё время на горловине.
	WORK = 14
	down = ((0.0, 0.52, 0.24), (8.0, 0.0, 0.0))
	k = Keys(dict(base, sack_w=down, sack_k=0.0), [
		(0, {}),
		(6, dict(hip=(0.0, 0.03, -0.08), spine=(-14.0, 0.0, 0.0), chest=(-4.0, 0.0, 0.0), head=(8.0, 0.0, 0.0),
			foot_l=(-0.04, 0.16, 0, 0, 8), foot_r=(0.05, -0.08, 0, -6, -10),
			sack=((SACK_C.x, SACK_C.y + 0.04, SACK_C.z - 0.16), (-22.0, 0.0, 0.0))), "out"),
		(WORK, dict(hip=(0.0, 0.10, -0.36), spine=(-34.0, 0.0, 0.0), chest=(-8.0, 0.0, 0.0), head=(16.0, 0.0, 0.0),
			foot_l=(-0.05, 0.26, 0, 0, 6), foot_r=(0.07, -0.14, 0, -20, -12), sack_k=1.0), "in"),
		(18, {}),
		(24, R()),
	])
	b.act("work", 24, k)

	dk = b.death_keys(base, n=28, t_fall=14, head=(-6, 0, 14),
		arms=(((-22, -68, 0), (24, 0, 0), (0, 0, 0)), ((-20, 62, 0), (28, 0, 0), (0, 0, 0))))
	for i, (f, d, e) in enumerate(dk.frames):
		d["sack_w"] = ((0.55, 0.2, 0.18), (86.0, 12.0, 36.0))
		d["sack_k"] = (0.0, 0.25, 1.0, 1.0, 1.0)[i]
	b.act("death", 28, dk, ground=True)

	finish(b, 1.7, base)
	if SHOW:
		shot(b, "idle", "idle", 0, 32, 16)
		shot(b, "side", "idle", 0, 92, 8, 0.95)
		shot(b, "walk", "walk", 6, 76, 12, 0.95)
		shot(b, "walk_side", "walk", 6, 96, 8, 0.95)
		shot(b, "work", "work", WORK, 58, 16, 0.9)
		shot(b, "work_side", "work", WORK, 102, 10, 0.9)
		L = b.lengths
		strip(b, "anim", [
			("idle", 0, 30, 18, 1.0),
			("walk", 0, 72, 14, 1.0),
			("walk", 6, 72, 14, 1.0),
			("work", 6, 55, 16, 0.9),
			("work", WORK, 55, 16, 0.9),
			("death", L["death"], 40, 26, 0.9),
		])
	b.export(b.info["scale"])
	report(b, "work: sack lowered f%d" % WORK)
