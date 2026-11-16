"""Некромант: живой человек в широком капюшоне, не скелет и не острый капюшон тёмного мага.

Мантия закрыта, тело остаётся человеческим. На ударе те же фиолетовые и зелёные струи,
что у лича. Из земли сам не встаёт.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403
from foes_lich import L, add_streams, flow_mats, scales_cast, scales_off  # noqa: E402

ROBE = "#14302e"
ROBE_DARK = "#0c1c1a"
TRIM = "#8a7048"
WOOD = "#4a3828"
SKIN = "#c9a48a"
BOOT = "#1a1612"
BUTT = 0.4


def _along(ob, direction, at):
	quat = Vector((0, 0, 1)).rotation_difference(Vector(direction).normalized())
	ob.data.transform(Matrix.Translation(Vector(at)) @ quat.to_matrix().to_4x4())
	return ob


def necro_staff():
	"""Развилка с двумя камнями: фиолетовый и зелёный, не один кристалл на острие."""
	d = Vector((0.0, 1.0, 0.0))
	tip = d * L
	tail = -d * BUTT
	purple, green = flow_mats()
	parts = [
		tube([tail, Vector((0.0, 0.0, 0.0)), tip - d * 0.1], [0.026, 0.02, 0.014], col=WOOD, seg=6),
		sphere(0.02, at=tuple(tail), col=WOOD, seg=6),
	]
	for sx, mat, col in ((-1.0, purple, "#e4c8ff"), (1.0, green, "#d4ffc8")):
		end = tip + Vector((sx * 0.055, 0.06, 0.0))
		parts.append(tube([tip - d * 0.08, end], [0.012, 0.008], col=WOOD, seg=5))
		parts.append(sphere(0.02, at=tuple(end), col=col, seg=6, mat=mat))
	return join(parts, "staff")


def necromancer():
	reset()
	b = Foe("necromancer", hip=0.96, knee=0.52, ankle=0.09, leg_w=0.11,
		waist=1.04, chest=1.32, shoulder=1.48, neck=1.58,
		torso_r=(0.17, 0.21, 0.19), torso_flat=0.8, shoulder_w=0.26,
		arm=(0.30, 0.27), arm_r=(0.07, 0.055, 0.045), arm_out=14.0, hand_r=0.062,
		head_r=0.168, head_z=1.74, head_scale=(0.98, 1.02, 1.0),
		foot=(0.12, 0.28, 0.08), lean=5.0, neck_r=0.065,
		skin=SKIN, torso=ROBE, legs=ROBE_DARK, boots=BOOT, hands=SKIN)
	s, J = b.s, b.J
	hr, w = s["head_r"], s["waist"]
	wr = s["torso_r"][0]
	fl = s["torso_flat"]

	b.pelvis(col=ROBE_DARK, h=0.12)
	b.torso(col=ROBE, seg=14)
	b.neck(col=SKIN)
	b.skull(col=SKIN)
	b.limbs(arm=ROBE, fore=ROBE, thigh=ROBE_DARK, shin=ROBE_DARK)
	b.hands(col=SKIN, fingers=4)
	b.feet(col=BOOT)
	length = w - 0.08
	skirt = lathe([(0.28, -length), (0.24, -length * 0.45), (0.2, 0.0)], col=ROBE, seg=14, smooth=180, cap=False)
	ragged(skirt, 0.035, seed=2)
	cut(skirt, lambda c, n: c.y > 0.0 and abs(math.atan2(c.x, max(c.y, 1e-4))) < math.radians(26))
	b.add(move(skirt, at=(0.0, 0.0, w - 0.02)), "hips")
	for side in ("l", "r"):
		el, wrs = J["elbow_" + side], J["wrist_" + side]
		b.add(limb(el, wrs, s["arm_r"][1] * 1.15, s["arm_r"][2] * 1.4, col=ROBE_DARK, seg=8), "fore_" + side)
		an, kn = J["ankle_" + side], J["knee_" + side]
		b.add(band(an, an.lerp(kn, 0.4), s["leg_r"][2] * 1.25, s["leg_r"][1] * 1.05, col=BOOT, seg=8), "shin_" + side)
	# Широкий мягкий капюшон закрывает темя. Сверху это шапка, не игла и не лысина.
	hood_at = b.hd(0.0, -0.03, -0.02)
	hood = lathe([
		(hr * 1.1, -0.2), (hr * 1.5, -0.02), (hr * 1.38, 0.1),
		(hr * 0.95, 0.2), (hr * 0.38, 0.28), (hr * 0.08, 0.33),
	], col=ROBE, seg=14, smooth=180, cap=False)
	move(hood, at=hood_at)
	cut(hood, lambda c, n: c.y > hood_at.y + hr * 0.62 and abs(c.x - hood_at.x) < hr * 0.62 and hood_at.z - hr * 0.15 < c.z < hood_at.z + hr * 0.35)
	b.add(hood, "head")
	b.add(move(lathe([(hr * 1.2, -0.04), (hr * 1.32, -0.02), (hr * 1.2, 0.0)], col=TRIM, seg=12, cap=False, smooth=20), at=hood_at), "head")
	for sx in (-1.0, 1.0):
		eye = b.hd(sx * 0.04, hr * 0.9, 0.01)
		b.add(sphere(0.016, at=eye, col="#f2e6dc", seg=6), "head")
		b.add(sphere(0.008, at=eye + Vector((0.0, 0.008, 0.0)), col="#1c140e", seg=5), "head")
	b.add(sphere(0.02, at=b.hd(0.0, hr * 1.0, -0.03), col=SKIN, scale=(0.8, 1.1, 0.75), seg=6), "head")
	b.add(box((0.07, 0.02, 0.025), at=b.hd(0.0, hr * 0.62, -hr * 0.55), col="#2a241c", bevel=0.004, seg=1), "head")
	b.mark()
	b.add(move(lathe([(wr * 1.05, -0.015), (wr * 1.14, 0.0), (wr * 1.05, 0.015)], col=TRIM, seg=12, cap=False, scale=(1.0, fl, 1.0)), at=(0.0, 0.0, w)), "hips")
	b.equip(necro_staff(), "r")
	bones = []
	bones += add_streams(b, "r", 0.55, 0.22, 4)
	bones += add_streams(b, "l", 0.1, 0.4, 4)
	bones += add_streams(b, "r", 0.12, 0.2, 3)
	b.build()

	AIM_I = Vector((0.08, 0.04, 1.0)).normalized()
	AIM_UP = Vector((0.16, -0.2, 0.96)).normalized()
	AIM_HIT = Vector((0.2, 0.16, 0.96)).normalized()
	UP_W = Vector((-0.92, 0.28, 0.08)).normalized()
	POLE_W = Vector((0.72, -0.18, -1.0))
	HAND_I = Vector((0.5, 0.08, 1.04))
	HAND_UP = Vector((0.58, -0.04, 1.4))
	HAND_HIT = Vector((0.58, 0.14, 1.24))
	LEFT_I = Vector((-0.24, 0.16, 1.12))
	LEFT_UP = Vector((-0.34, 0.04, 1.36))
	LEFT_HIT = Vector((-0.36, 0.2, 1.2))

	base = dict(hip=(0.0, 0.0, -0.02), spine=(2.0, 0.0, 0.0), head=(2.0, 0.0, -4.0),
		foot_l=(-0.03, 0.05, 0, 0, 8), foot_r=(0.04, -0.04, 0, 0, -8))

	def world_staff(q, aim):
		q["aim_r"] = b.to_chest(q, v=tuple(Vector(aim).normalized()))
		q["up_r"] = b.to_chest(q, v=tuple(UP_W))
		q["pole_r"] = b.to_chest(q, v=tuple(POLE_W))

	world_staff(base, AIM_I)
	base["hand_r"] = b.to_chest(base, pt=tuple(HAND_I), side="r")
	base["hand_l"] = b.to_chest(base, pt=tuple(LEFT_I), side="l")
	base["aim_l"] = b.to_chest(base, v=(-0.1, 0.4, 0.48))
	base["up_l"] = b.to_chest(base, v=(0.15, 0.1, 1.0))
	base["pole_l"] = b.to_chest(base, v=(-0.5, -0.25, -1.0))
	off = scales_off(bones)

	def idle(f):
		t = f / 52.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["spine"] = (2.0 - 1.2 * br, 0.0, 2.0 * math.sin(TAU * t))
		q["head"] = (2.0 + br, 0.0, -4.0 + 5.0 * math.sin(TAU * t + 0.5))
		world_staff(q, AIM_I + Vector((0.01 * math.sin(TAU * t), 0.012 * br, 0.0)))
		return q
	b.act("idle", 52, idle, scales=off)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		world_staff(q, AIM_I + Vector((0.015 * c, 0.02 * math.sin(TAU * ph), 0.0)))
		hx, hy, hz = base["hand_r"]
		q["hand_r"] = (hx + 0.01 * c, hy, hz)
	b.act("walk", 24, b.walk_fn(base, n=24, step=0.5, lift=0.09, duty=0.6, drop=0.02, bob=0.016,
		sway=0.016, yaw=4, roll=2, lean=3, twist=3, toe=20, heel=12, arms=warms, nod=2), scales=off)

	HIT = 14
	k = Keys(base, [
		(0, {}),
		(8, dict(spine=(8.0, 0.0, -6.0), head=(-4.0, 0.0, 6.0)), "io"),
		(HIT, dict(spine=(-12.0, 0.0, 8.0), head=(10.0, 0.0, -6.0), hip=(0.0, 0.06, -0.04)), "in"),
		(18, dict(spine=(-8.0, 0.0, 4.0))),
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
		elif f <= 18:
			hand, aim, left = HAND_HIT, AIM_HIT, LEFT_HIT
		else:
			t = smooth((f - 18) / 6.0)
			hand, aim, left = HAND_HIT.lerp(HAND_I, t), AIM_HIT.lerp(AIM_I, t), LEFT_HIT.lerp(LEFT_I, t)
		world_staff(q, aim)
		q["hand_r"] = b.to_chest(q, pt=tuple(hand), side="r")
		q["hand_l"] = b.to_chest(q, pt=tuple(left), side="l")
		q["aim_l"] = b.to_chest(q, v=(-0.45, 0.22, 0.68))
		q["up_l"] = b.to_chest(q, v=(0.12, 0.1, 1.0))
		q["pole_l"] = b.to_chest(q, v=(-0.45, -0.2, -1.0))
		q["floor_r"] = False
		q["floor_l"] = False
		return q
	b.act("attack", 24, attack, scales=scales_cast(bones, 24, 8, 18))

	b0 = b.fk_of(base)
	end = dict(b0)
	end.update(root=(90, 0, 6), spine=(2, 0, 0), head=(-4, 0, 12), hip=(0, 0, 0),
		leg_r=((10, 0, -8), (-16, 0, 0), (-16, 0, -6)),
		leg_l=((18, 0, 8), (-30, 0, 0), (-12, 0, 6)))
	b.act("death", 28, Keys(b0, [(0, {}), (14, end, "in"), (28, end)]), ground=True, scales=off)

	finish(b, 1.86, base)
	sc = b.info["scale"]

	def shaft_gap(q):
		D = b.fk(b.pose(q))
		origin = D["hand_r"] @ J["hand_r"]
		axis = (D["hand_r"].to_3x3() @ b.grip_R["r"] @ Vector((0.0, 1.0, 0.0))).normalized()
		balls = (
			(D["head"] @ J["head"], hr * 1.7, "hood"),
			(D["chest"] @ J["chest"], 0.24, "chest"),
			(D["spine"] @ J["waist"], 0.22, "waist"),
			(D["arm_r"] @ J["elbow_r"], 0.08, "elbow"),
		)
		gap, where = 1e9, "none"
		span = L + BUTT
		for i in range(16):
			p = origin + axis * (-BUTT + span * i / 15.0)
			for c, rad, name in balls:
				g = (p - c).length - rad
				if g < gap:
					gap, where = g, name
		return gap, where

	for label, fn, frame in (("idle", idle, 0), ("hit", attack, HIT)):
		g, w = shaft_gap(fn(frame))
		print("CLEARANCE %s f%d gap %.3f m at %s" % (label, frame, g * sc, w))
	views(b, HIT, walk_f=(0, 6))
	if SHOW:
		shot(b, "cast", "attack", HIT, 58, 14, 0.9)
	b.export(sc)
	report(b, "attack cast f%d/24" % HIT)


if __name__ == "__main__":
	necromancer()
