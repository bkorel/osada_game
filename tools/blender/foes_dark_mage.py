"""Тёмный маг Осаждающих: человек в длинной тёмной мантии и остром капюшоне.

Посох в правой руке стоит справа от фигуры и почти отвесно. Древко тогда снаружи
мантии и капюшона, а сверху фиолетовое навершие лежит отдельно от острия капюшона.
Рост меряется до острия капюшона, как у рыцаря до шлема: посох в рост не входит.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403

ROBE = "#221c2a"
ROBE_DARK = "#100e14"
WOOD = "#3a3228"
SKIN = "#d7b09a"
BOOT = "#1a1614"
# Фиолетовый, не зелень шамана и не синий с золотом наших.
PURPLE = (0.64, 0.26, 0.98)
PURPLE_CORE = (0.93, 0.84, 1.0)
L = 0.96
BUTT = 0.92
HEM = 0.33


def _along(ob, direction, at):
	"""Повернуть деталь, построенную вдоль +Z, в направлении direction и сдвинуть в at."""
	quat = Vector((0, 0, 1)).rotation_difference(Vector(direction).normalized())
	ob.data.transform(Matrix.Translation(Vector(at)) @ quat.to_matrix().to_4x4())
	return ob


def dark_staff(length, butt):
	"""Посох: хват в нуле, древко вдоль +Y, навершие у (0, length, 0)."""
	tip = Vector((0.0, length, 0.0))
	d = Vector((0.0, 1.0, 0.0))
	tail = -d * butt
	gem = glow("dark_mage_staff", PURPLE, 5.5)
	core = glow("dark_mage_core", PURPLE_CORE, 9.0)
	wisp = glow("dark_mage_wisp", PURPLE, 2.6)
	M = METAL()
	parts = [
		tube([tail, tail + d * (butt * 0.4), Vector((0.0, 0.0, 0.0)), d * (length * 0.55), tip - d * 0.06],
			[0.024, 0.032, 0.028, 0.020, 0.014], col=WOOD, seg=8, smooth=40),
		cyl(0.036, 0.11, at=(0.0, 0.0, 0.0), col=P.leather_dark, seg=8, rot=(90, 0, 0)),
		cyl(0.030, 0.055, at=tuple(tail + d * 0.035), col=DSTEEL, seg=8, rot=(90, 0, 0), mat=M),
		sphere(0.020, at=tuple(tail), col=DSTEEL_HI, seg=6, mat=M),
		cyl(0.032, 0.024, at=(0.0, 0.12, 0.0), col=DSTEEL_HI, seg=8, rot=(90, 0, 0), mat=M),
		cyl(0.024, 0.02, at=tuple(d * (length * 0.48)), col=DSTEEL, seg=8, rot=(90, 0, 0), mat=M),
	]
	cup = tip - d * 0.05
	cradle = lathe([(0.012, -0.025), (0.042, -0.006), (0.046, 0.016), (0.024, 0.04), (0.012, 0.05)],
		col=DSTEEL, seg=8, mat=M, smooth=25)
	parts.append(_along(cradle, d, cup))
	crystal = lathe([(0.0, -0.045), (0.030, -0.016), (0.044, 0.018), (0.026, 0.05), (0.0, 0.082)],
		col="#d2b0ff", seg=6, mat=gem, smooth=0)
	parts.append(_along(crystal, d, tip - d * 0.012))
	parts.append(sphere(0.026, at=tuple(tip + d * 0.012), col="#f6f0ff", seg=8, mat=core))
	for i in range(3):
		side = Vector((math.cos(TAU * i / 3.0), 0.0, math.sin(TAU * i / 3.0)))
		parts.append(spike(cup + side * 0.018, tip + side * 0.05 + d * 0.01, 0.007, col=DSTEEL_HI, seg=4, mat=M))
		flame = lathe([(0.0, 0.0), (0.014, 0.016), (0.008, 0.042), (0.0, 0.062)], col="#c9a4ff", seg=4, mat=wisp, smooth=180)
		parts.append(_along(flame, (side * 0.42 + d * 0.91).normalized(), tip + side * 0.036 + d * 0.01))
	return join(parts, "staff")


def dark_mage():
	reset()
	b = Foe("dark_mage", shoulder_w=0.24, torso_r=(0.16, 0.20, 0.185), torso_flat=0.78,
		arm_r=(0.072, 0.058, 0.048), leg_r=(0.10, 0.078, 0.060), hand_r=0.070,
		head_r=0.175, head_z=1.74, head_scale=(0.98, 1.06, 1.02), foot=(0.12, 0.28, 0.09), neck_r=0.065,
		skin=SKIN, torso=ROBE, legs=ROBE_DARK, boots=BOOT, hands=SKIN)
	s, J = b.s, b.J
	hr, w = s["head_r"], s["waist"]
	wr, cr, sr = s["torso_r"]
	fl = s["torso_flat"]
	M = METAL()

	# --- тело под мантией. Рост закроется остриём капюшона, не посохом ---
	b.pelvis(col=ROBE_DARK, h=0.12)
	pr = [(wr * 1.08, -0.04), (wr * 1.16, 0.04), (cr * 1.10, s["chest"] - w),
		(sr * 1.14, s["shoulder"] - w - 0.02), (sr * 0.70, s["shoulder"] - w + 0.05),
		(0.085, s["neck"] - w - 0.01), (0.0, s["neck"] - w)]
	b.torso(col=ROBE, prof=pr, seg=16)
	b.neck(col=SKIN)
	b.skull(col=SKIN)
	b.limbs(arm=ROBE, fore=ROBE, thigh=ROBE_DARK, shin=ROBE_DARK)
	b.hands(col=SKIN, fingers=4)
	b.feet(col=BOOT)
	length = w - 0.09
	skirt = lathe([(HEM, -length), (HEM * 0.86, -length * 0.5), (0.24, -length * 0.16), (0.205, 0.0)],
		col=ROBE, seg=16, smooth=180, cap=False)
	ragged(skirt, 0.03, seed=5)
	# Разрез спереди: ноги шагают в него, а не сквозь ткань.
	cut(skirt, lambda c, n: c.y > 0.0 and abs(math.atan2(c.x, max(c.y, 1e-4))) < math.radians(32))
	paint_faces(skirt, lambda c, n: ROBE_DARK if c.z < -length * 0.84 else None)
	b.add(move(skirt, at=(0.0, 0.0, w - 0.02)), "hips")
	for side in ("l", "r"):
		sh, el, wrs = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
		b.add(sphere(0.055, at=sh, col=ROBE, seg=8), "arm_" + side)
		b.add(limb(sh, el, s["arm_r"][0] * 1.28, s["arm_r"][1] * 1.4, col=ROBE_DARK, seg=8), "arm_" + side)
		b.add(limb(el, wrs, s["arm_r"][1] * 1.2, s["arm_r"][2] * 1.9, col=ROBE, seg=8), "fore_" + side)
		b.add(band(el.lerp(wrs, 0.78), wrs, s["arm_r"][2] * 1.65, s["arm_r"][2] * 1.45, col=DSTEEL, seg=8, mat=M), "fore_" + side)
		kn, an = J["knee_" + side], J["ankle_" + side]
		b.add(band(an, an.lerp(kn, 0.45), s["leg_r"][2] * 1.4, s["leg_r"][1] * 1.15, col=BOOT, seg=8), "shin_" + side)

	# Капюшон закрывает темя и виски. Окно узкое, иначе лицо торчит лысой сферой.
	hood_at = b.hd(0.0, -0.04, -0.01)
	hood = lathe([(hr * 1.15, -0.20), (hr * 1.62, -0.02), (hr * 1.48, 0.08), (hr * 0.92, 0.16), (hr * 0.38, 0.26), (0.0, 0.36)],
		col=ROBE, seg=16, smooth=180, cap=False)
	move(hood, at=hood_at)
	cut(hood, lambda c, n: c.y > hood_at.y + hr * 0.70 and abs(c.x - hood_at.x) < hr * 0.62 and hood_at.z - hr * 0.55 < c.z < hood_at.z + hr * 0.42)
	paint_faces(hood, lambda c, n: ROBE_DARK if c.z < hood_at.z + 0.08 else None)
	b.add(hood, "head")
	# Обод сидит на ткани у основания острия, выше окна, и читается сверху кольцом.
	ring = lathe([(hr * 0.78, 0.175), (hr * 0.86, 0.198), (hr * 0.78, 0.220)], col=DSTEEL_HI, seg=12, mat=M, cap=False, smooth=30)
	b.add(move(ring, at=hood_at), "head")
	for sx in (-1.0, 1.0):
		eye = b.hd(sx * 0.042, hr * 0.98, 0.012)
		b.add(sphere(0.020, at=eye, col=P.white, seg=6), "head")
		b.add(sphere(0.011, at=eye + Vector((0.0, 0.012, 0.0)), col="#1a120e", seg=5), "head")
		b.add(box((0.046, 0.012, 0.010), at=eye + Vector((0.0, 0.006, 0.026)), col="#1a1618", bevel=0.003, seg=1), "head")
	b.add(sphere(0.022, at=b.hd(0.0, hr * 1.08, -0.018), col=SKIN, scale=(0.72, 1.15, 0.8), seg=6), "head")
	b.add(box((0.05, 0.016, 0.012), at=b.hd(0.0, hr * 0.92, -0.04), col="#1a1618", bevel=0.003, seg=1), "head")
	b.add(sphere(0.038, at=b.hd(0.0, hr * 0.58, -0.058), col="#1a1618", scale=(1.05, 0.72, 1.2), seg=8), "head")
	mantle = lathe([(0.32, -0.24), (0.27, -0.08), (0.16, 0.05), (0.07, 0.12)],
		col=ROBE_DARK, seg=14, scale=(1.08, 0.88, 1.0), smooth=180, cap=False)
	cut(mantle, lambda c, n: c.y > 0.02 and abs(math.atan2(c.x, max(c.y, 1e-4))) < math.radians(58))
	b.add(move(mantle, at=J["shoulders"]), "chest")
	b.mark()

	belt = lathe([(0.198, -0.014), (0.214, 0.0), (0.198, 0.014)], col=P.leather_dark, seg=14, scale=(1.02, 0.98, 1.0), cap=False)
	b.add(move(belt, at=(0.0, 0.0, w + 0.005)), "hips")
	b.add(box((0.052, 0.016, 0.04), at=(0.0, 0.218, w + 0.005), col=DSTEEL_HI, bevel=0.006, seg=1, mat=M), "hips")
	b.add(box((0.044, 0.014, 0.052), at=(0.0, 0.168, s["chest"] + 0.02), col=DSTEEL, bevel=0.005, seg=1, mat=M), "chest")
	b.equip(dark_staff(L, BUTT), "r")
	b.build()

	# Посох справа и почти вверх: локоть наружу-вниз, чтобы рука не заносила древко в грудь.
	AIM_I = Vector((0.08, 0.04, 1.0)).normalized()
	AIM_UP = Vector((0.16, -0.22, 0.96)).normalized()
	AIM_HIT = Vector((0.04, 0.55, 0.83)).normalized()
	UP_W = Vector((-0.92, 0.28, 0.08)).normalized()
	POLE_W = Vector((0.72, -0.18, -1.0))
	HAND_I = Vector((0.52, 0.10, 1.02))
	HAND_UP = Vector((0.60, -0.02, 1.52))
	HAND_HIT = Vector((0.52, 0.40, 1.28))
	LEFT_I = Vector((-0.18, 0.22, 1.14))
	LEFT_UP = Vector((-0.22, 0.10, 1.48))
	LEFT_HIT = Vector((-0.10, 0.48, 1.28))

	base = dict(hip=(0.0, 0.0, -0.02), spine=(1.5, 0.0, 0.0), head=(4.0, 0.0, -5.0),
		foot_l=(-0.035, 0.06, 0, 0, 8), foot_r=(0.04, -0.05, 0, 0, -10))

	def world_staff(q, aim):
		q["aim_r"] = b.to_chest(q, v=tuple(Vector(aim).normalized()))
		q["up_r"] = b.to_chest(q, v=tuple(UP_W))
		q["pole_r"] = b.to_chest(q, v=tuple(POLE_W))

	world_staff(base, AIM_I)
	base["hand_r"] = b.to_chest(base, pt=tuple(HAND_I), side="r")
	base["hand_l"] = b.to_chest(base, pt=tuple(LEFT_I), side="l")
	base["aim_l"] = b.to_chest(base, v=(-0.12, 0.42, 0.45))
	base["up_l"] = b.to_chest(base, v=(0.15, 0.1, 1.0))
	base["pole_l"] = b.to_chest(base, v=(-0.5, -0.25, -1.0))

	def idle(f):
		t = f / 60.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["hip"] = (0.008 * math.sin(TAU * t + 0.5), 0.0, -0.02 - 0.007 * br)
		q["spine"] = (1.2 - 1.3 * br, 0.0, 2.0 * math.sin(TAU * t))
		q["chest"] = (0.8 * br, 0.0, 0.0)
		q["head"] = (4.0 + 1.0 * br, 0.0, -5.0 + 5.0 * math.sin(TAU * t + 0.6))
		world_staff(q, AIM_I + Vector((0.012 * math.sin(TAU * t), 0.015 * br, 0.0)))
		hx, hy, hz = base["hand_r"]
		q["hand_r"] = (hx, hy, hz + 0.008 * br)
		lx, ly, lz = base["hand_l"]
		q["hand_l"] = (lx, ly + 0.01 * math.sin(TAU * t), lz + 0.01 * br)
		return q
	b.act("idle", 60, idle)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		s1 = math.sin(TAU * ph)
		world_staff(q, AIM_I + Vector((0.02 * c, 0.025 * s1, 0.0)))
		hx, hy, hz = base["hand_r"]
		q["hand_r"] = (hx + 0.012 * c, hy + 0.01 * s1, hz + 0.01 * c)
		lx, ly, lz = base["hand_l"]
		q["hand_l"] = (lx - 0.02 * c, ly + 0.03 * c, lz + 0.015 * s1)
	walk = b.walk_fn(base, n=24, step=0.52, lift=0.09, duty=0.62, drop=0.025, bob=0.016, sway=0.018,
		yaw=4, roll=2, lean=3, twist=3, toe=22, heel=12, arms=warms, nod=2)
	b.act("walk", 24, walk)

	# Замах в сторону-вверх, на ударе посох уходит вперёд, но остаётся справа от тела.
	raise_body = dict(hip=(0.0, -0.03, -0.02), spine=(8.0, 0.0, -6.0), head=(-6.0, 0.0, 6.0),
		foot_l=(-0.03, 0.06, 0, 0, 6), foot_r=(0.04, -0.02, 0, 0, -8))
	hit_body = dict(hip=(0.0, 0.08, -0.05), spine=(-12.0, 0.0, 8.0), chest=(4.0, 0.0, 0.0), head=(12.0, 0.0, -8.0),
		foot_l=(-0.04, 0.20, 0, 0, 8), foot_r=(0.05, -0.08, 0, -6, -10))
	HIT = 12
	k = Keys(base, [
		(0, {}),
		(8, dict(raise_body), "io"),
		(HIT, dict(hit_body), "in"),
		(17, dict(hit_body)),
		(24, R()),
	])

	def attack(f):
		q = dict(k(f))
		if f <= 8:
			t = smooth(f / 8.0)
			hand, aim, left = HAND_I.lerp(HAND_UP, t), AIM_I.lerp(AIM_UP, t), LEFT_I.lerp(LEFT_UP, t)
		elif f <= HIT:
			t = smooth((f - 8) / float(HIT - 8))
			hand, aim, left = HAND_UP.lerp(HAND_HIT, t), AIM_UP.lerp(AIM_HIT, t), LEFT_UP.lerp(LEFT_HIT, t)
		elif f <= 17:
			hand, aim, left = HAND_HIT, AIM_HIT, LEFT_HIT
		else:
			t = smooth((f - 17) / 7.0)
			hand, aim, left = HAND_HIT.lerp(HAND_I, t), AIM_HIT.lerp(AIM_I, t), LEFT_HIT.lerp(LEFT_I, t)
		world_staff(q, aim)
		q["hand_r"] = b.to_chest(q, pt=tuple(hand), side="r")
		q["hand_l"] = b.to_chest(q, pt=tuple(left), side="l")
		q["aim_l"] = b.to_chest(q, v=(-0.05, 0.4, 0.55))
		q["up_l"] = b.to_chest(q, v=(0.15, 0.1, 1.0))
		q["pole_l"] = b.to_chest(q, v=(-0.45, -0.2, -1.0))
		return q
	b.act("attack", 24, attack)

	# Падение как у людей, но без рывка руки из death_keys: тот заносит посох в капюшон.
	# Хват не меняется, поэтому древко так и стоит справа от мантии, пока тело ложится.
	b0 = b.fk_of(base)
	end = dict(b0)
	end.update(root=(90, 0, 6), spine=(2, 0, 0), chest=(0, 0, 0), head=(-6, 0, 14),
		pelvis=(0, 0, 0), hip=(0, 0, 0),
		leg_r=((8, 0, -10), (-12, 0, 0), (-18, 0, -6)),
		leg_l=((20, 0, 10), (-36, 0, 0), (-14, 0, 8)))
	over = dict(end)
	over["root"] = (96, 0, 6)
	death_k = Keys(b0, [
		(0, {}),
		(5, dict(root=(-6, 0, 0), spine=(-8, 0, 0), head=(-10, 0, 4)), "out"),
		(15, over, "in"),
		(18, end, "out"),
		(30, end),
	])
	b.act("death", 30, death_k, ground=True)

	finish(b, 1.9, base)
	sc = b.info["scale"]

	def shaft_gap(q):
		"""Зазор древка до капюшона, торса, локтя и подола. Отрицательный — древко внутри."""
		D = b.fk(b.pose(q))
		origin = D["hand_r"] @ J["hand_r"]
		axis = (D["hand_r"].to_3x3() @ b.grip_R["r"] @ Vector((0.0, 1.0, 0.0))).normalized()
		inv = D["hips"].inverted()
		balls = (
			(D["head"] @ J["head"], hr * 1.62, "hood"),
			(D["chest"] @ J["chest"], 0.22, "chest"),
			(D["spine"] @ J["waist"], 0.22, "waist"),
			(D["arm_r"] @ J["elbow_r"], 0.09, "elbow"),
		)
		gap, where, low = 1e9, "none", 1e9
		span = L + BUTT + 0.08
		for i in range(18):
			p = origin + axis * (-BUTT + span * i / 17.0)
			low = min(low, p.z)
			for c, rad, name in balls:
				g = (p - c).length - rad
				if g < gap:
					gap, where = g, name
			local = inv @ p
			if local.z < s["waist"]:
				g = math.hypot(local.x, local.y) - HEM
				if g < gap:
					gap, where = g, "hem"
		return gap, where, low, origin + axis * L

	for label, fn, n, step in (("idle", idle, 60, 4), ("walk", walk, 24, 2), ("attack", attack, 24, 2), ("death", death_k, 30, 2)):
		worst = (1e9, "none", 0, 0.0)
		trace = []
		for f in range(0, n + 1, step):
			g, w, low, _tip = shaft_gap(fn(f))
			if g < worst[0]:
				worst = (g, w, f, low)
			if label == "death":
				trace.append("%d:%+.2f" % (f, g * sc))
		print("CLEARANCE %s worst f%d gap %.3f m at %s, sample z %.3f" % (label, worst[2], worst[0] * sc, worst[1], worst[3] * sc))
		if trace:
			print("DEATH", " ".join(trace))

	D0 = b.fk(b.pose(base))
	wrist = D0["hand_r"] @ J["wrist_r"]
	tip = D0["hand_r"] @ (J["hand_r"] + b.grip_R["r"] @ Vector((0.0, L, 0.0)))
	head = D0["head"] @ J["head"]
	off = (tip - wrist) * sc
	print("PLACE idle tip (%.2f, %.2f, %.2f) head (%.2f, %.2f, %.2f) m" % (
		tip.x * sc, tip.y * sc, tip.z * sc, head.x * sc, head.y * sc, head.z * sc))
	print("STAFF tip vs wrist, figure m (x right, y up, z=-forward): (%.3f, %.3f, %.3f)" % (off.x, off.z, -off.y))
	_g, _w, _low, hit_tip = shaft_gap(attack(HIT))
	print("PLACE hit tip (%.2f, %.2f, %.2f) m" % (hit_tip.x * sc, hit_tip.y * sc, hit_tip.z * sc))

	views(b, HIT)
	if SHOW:
		shot(b, "front", "idle", 0, 0, 8, 0.92)
		shot(b, "cast", "attack", HIT, 62, 14, 0.9)
		shot(b, "fall", "death", 16, 50, 22, 0.9)
	b.export(sc)
	report(b, "attack cast f%d/%d" % (HIT, 24))


if __name__ == "__main__":
	dark_mage()
