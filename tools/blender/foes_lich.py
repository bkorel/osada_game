"""Лич: костяной маг в рваной открытой мантии, венец на черепе, не капюшон и не рога.

Посох справа от тела. На ударе из обеих рук и с навершия идут фиолетовые и зелёные
струи — отдельные светящиеся куски, не текстура. Подъём из земли прячет и струи.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403
from foes_skeleton import BONE, BONE_DIM, SOCKET, act_rise, assemble, preview_rise, report_rise  # noqa: E402

ROBE = "#3c3544"
ROBE_DARK = "#241e2a"
CROWN = "#c6b48a"
PURPLE = "#9e38f2"
GREEN = "#59f26b"
L = 0.58
BUTT = 0.36


def _along(ob, direction, at):
	quat = Vector((0, 0, 1)).rotation_difference(Vector(direction).normalized())
	ob.data.transform(Matrix.Translation(Vector(at)) @ quat.to_matrix().to_4x4())
	return ob


def flow_mats():
	return glow("flow_purple", PURPLE, 5.0), glow("flow_green", GREEN, 5.0)


def add_streams(b, side, y0, length, count):
	"""Клубы вдоль +Y хвата. Вниз от кисти не висят, иначе рука поднимается к земле."""
	bones = []
	grip = b.grip_R[side]
	hand = b.J["hand_" + side]
	axis = grip @ Vector((0.0, 1.0, 0.0))
	mats = flow_mats()
	cols = ("#edd8ff", "#dfffd8")
	for i in range(count):
		t = (i + 0.45) / float(count)
		local = Vector((
			math.sin(TAU * 1.35 * t + (0.5 if side == "l" else 0.0)) * 0.04,
			y0 + length * t,
			math.cos(TAU * 1.35 * t) * 0.028,
		))
		world = hand + grip @ local
		bone = "flow%s%d" % (side, i)
		b.prop(bone, world, parent="hand_" + side)
		wisp = lathe([(0.0, -0.028), (0.02 * (1.1 - 0.35 * t), 0.0), (0.008, 0.045), (0.0, 0.075)],
			col=cols[i % 2], seg=5, mat=mats[i % 2], smooth=180)
		b.add(_along(wisp, axis, world), bone)
		bones.append(bone)
	return bones


def scales_off(bones):
	return {bone: [(0, 0.001)] for bone in bones}


def scales_cast(bones, n, a, b):
	"""На ударе клубы пульсируют, чтобы неподвижный кадр всё равно светился."""
	scales = {}
	for i, bone in enumerate(bones):
		keys = [(0, 0.001)]
		for f in range(a, b + 1):
			u = (f - a) / float(max(b - a, 1))
			env = math.sin(math.pi * min(max(u, 0.0), 1.0))
			wave = 0.72 + 0.28 * math.sin(f * 1.6 + i * 1.1)
			keys.append((f, max(0.001, env * wave)))
		keys.append((n, 0.001))
		scales[bone] = keys
	return scales


def lich_staff():
	"""Костяной посох: хват в нуле, древко +Y. Навершие — череп и два камня, не один кристалл."""
	d = Vector((0.0, 1.0, 0.0))
	tip = d * L
	tail = -d * BUTT
	purple, green = flow_mats()
	parts = [
		tube([tail, Vector((0.0, 0.0, 0.0)), tip - d * 0.06], [0.022, 0.016, 0.012], col=BONE, seg=6),
		sphere(0.018, at=tuple(tail), col=BONE_DIM, seg=6),
		sphere(0.04, at=tuple(tip - d * 0.02), col=BONE, seg=8),
	]
	for sx, mat, col in ((-1.0, purple, "#e4c8ff"), (1.0, green, "#d4ffc8")):
		gem = lathe([(0.0, -0.02), (0.016, 0.0), (0.012, 0.03), (0.0, 0.055)], col=col, seg=5, mat=mat, smooth=0)
		parts.append(_along(gem, (Vector((sx * 0.55, 0.15, 0.82))).normalized(), tip + Vector((sx * 0.03, 0.02, 0.0))))
	return join(parts, "staff")


def lich():
	b = assemble("lich", mark=False)
	s, J = b.s, b.J
	hr = s["head_r"]
	eye = glow("lich_eye", "#7a32e0", 2.6)
	crown = lathe([(hr * 0.78, -0.012), (hr * 0.92, 0.0), (hr * 0.78, 0.012)], col=CROWN, seg=12, cap=False, smooth=30)
	b.add(move(crown, at=b.hd(0.0, 0.0, hr * 0.42)), "head")
	for i in range(5):
		a = math.radians(-50 + i * 25)
		p = b.hd(math.sin(a) * hr * 0.82, math.cos(a) * hr * 0.12, hr * 0.48)
		b.add(spike(p, p + Vector((0.0, -0.015, 0.075)), 0.009, col=CROWN, seg=4), "head")
	for sx in (-1.0, 1.0):
		b.add(sphere(0.018, at=b.hd(sx * 0.05, hr * 0.86, 0.02), col="#d8c0ff", seg=6, mat=eye), "head")
	b.mark()

	skirt = lathe([(0.16, -0.34), (0.13, -0.12), (0.1, 0.0)], col=ROBE, seg=12, smooth=180, cap=False)
	ragged(skirt, 0.07, seed=9)
	cut(skirt, lambda c, n: c.y > 0.0 and abs(math.atan2(c.x, max(c.y, 1e-4))) < math.radians(48))
	b.add(move(skirt, at=(0.0, 0.0, s["waist"] - 0.02)), "hips")
	cloak = lathe([(0.26, -0.5), (0.18, -0.2), (0.08, 0.02)], col=ROBE_DARK, seg=12, scale=(1.15, 0.48, 1.0), smooth=180, cap=False)
	cut(cloak, lambda c, n: c.y > -0.02)
	ragged(cloak, 0.08, seed=4)
	b.add(move(cloak, at=J["shoulders"] + Vector((0.0, -0.03, -0.02))), "chest")
	for sx in (-1.0, 1.0):
		p = J["shoulders"] + Vector((sx * 0.12, 0.04, -0.02))
		b.add(spike(p, p + Vector((sx * 0.04, 0.02, -0.22)), 0.012, col=ROBE, seg=4), "chest")
	b.equip(lich_staff(), "r")
	bones = []
	bones += add_streams(b, "r", 0.62, 0.28, 4)
	bones += add_streams(b, "l", 0.1, 0.42, 4)
	bones += add_streams(b, "r", 0.12, 0.22, 3)
	b.build()

	AIM_I = Vector((0.1, 0.02, 1.0)).normalized()
	AIM_UP = Vector((0.2, -0.18, 0.96)).normalized()
	AIM_HIT = Vector((0.22, 0.18, 0.96)).normalized()
	UP_W = Vector((-0.9, 0.3, 0.1)).normalized()
	POLE_W = Vector((0.7, -0.2, -1.0))
	HAND_I = Vector((0.42, 0.08, 1.0))
	HAND_UP = Vector((0.52, -0.04, 1.32))
	HAND_HIT = Vector((0.55, 0.16, 1.22))
	LEFT_I = Vector((-0.22, 0.16, 1.08))
	LEFT_UP = Vector((-0.32, 0.02, 1.28))
	LEFT_HIT = Vector((-0.34, 0.22, 1.16))

	base = dict(hip=(0.0, 0.0, -0.02), spine=(-6.0, 0.0, 0.0), head=(-4.0, 0.0, -6.0),
		foot_l=(-0.03, 0.05, 0, 0, 6), foot_r=(0.04, -0.04, 0, 0, -8))

	def world_staff(q, aim):
		q["aim_r"] = b.to_chest(q, v=tuple(Vector(aim).normalized()))
		q["up_r"] = b.to_chest(q, v=tuple(UP_W))
		q["pole_r"] = b.to_chest(q, v=tuple(POLE_W))

	world_staff(base, AIM_I)
	base["hand_r"] = b.to_chest(base, pt=tuple(HAND_I), side="r")
	base["hand_l"] = b.to_chest(base, pt=tuple(LEFT_I), side="l")
	base["aim_l"] = b.to_chest(base, v=(-0.1, 0.4, 0.5))
	base["up_l"] = b.to_chest(base, v=(0.15, 0.1, 1.0))
	base["pole_l"] = b.to_chest(base, v=(-0.5, -0.25, -1.0))
	off = scales_off(bones)

	def idle(f):
		t = f / 56.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["spine"] = (-6.0 - 1.4 * br, 0.0, 2.0 * math.sin(TAU * t))
		q["head"] = (-4.0 + br, 0.0, -6.0 + 4.0 * math.sin(TAU * t + 0.4))
		world_staff(q, AIM_I + Vector((0.01 * math.sin(TAU * t), 0.012 * br, 0.0)))
		return q
	b.act("idle", 56, idle, scales=off)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		world_staff(q, AIM_I + Vector((0.015 * c, 0.02 * math.sin(TAU * ph), 0.0)))
		hx, hy, hz = base["hand_r"]
		q["hand_r"] = (hx + 0.01 * c, hy, hz)
	b.act("walk", 28, b.walk_fn(base, n=28, step=0.42, lift=0.08, duty=0.62, drop=0.02, bob=0.014,
		sway=0.016, yaw=4, roll=2, lean=3, twist=3, toe=18, heel=10, arms=warms, nod=2), scales=off)

	HIT = 14
	raise_body = dict(spine=(4.0, 0.0, -8.0), head=(-8.0, 0.0, 6.0))
	hit_body = dict(spine=(-14.0, 0.0, 8.0), head=(8.0, 0.0, -6.0), hip=(0.0, 0.06, -0.04))
	k = Keys(base, [(0, {}), (8, raise_body, "io"), (HIT, hit_body, "in"), (18, hit_body), (24, R())])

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
		q["aim_l"] = b.to_chest(q, v=(-0.45, 0.25, 0.7))
		q["up_l"] = b.to_chest(q, v=(0.12, 0.1, 1.0))
		q["pole_l"] = b.to_chest(q, v=(-0.45, -0.2, -1.0))
		q["floor_r"] = False
		q["floor_l"] = False
		return q
	b.act("attack", 24, attack, scales=scales_cast(bones, 24, 8, 18))

	b0 = b.fk_of(base)
	end = dict(b0)
	end.update(root=(90, 0, 8), spine=(-4, 0, 0), head=(-6, 0, 12), hip=(0, 0, 0),
		leg_r=((8, 0, -8), (-14, 0, 0), (-16, 0, -6)),
		leg_l=((18, 0, 8), (-32, 0, 0), (-12, 0, 6)))
	death_k = Keys(b0, [(0, {}), (6, dict(root=(-8, 0, 0), spine=(-10, 0, 0)), "out"), (16, end, "in"), (28, end)])
	b.act("death", 28, death_k, ground=True, scales=off)
	act_rise(b, base, 44,
		start=dict(spine=(-18.0, 0.0, 0.0), head=(-10.0, 0.0, 0.0)),
		mid=dict(spine=(-4.0, 0.0, -6.0), head=(8.0, 0.0, -4.0)),
		scales=off)

	finish(b, 1.90, base)
	sc = b.info["scale"]
	report_rise(b)

	def shaft_gap(q):
		D = b.fk(b.pose(q))
		origin = D["hand_r"] @ J["hand_r"]
		axis = (D["hand_r"].to_3x3() @ b.grip_R["r"] @ Vector((0.0, 1.0, 0.0))).normalized()
		balls = (
			(D["head"] @ J["head"], hr * 1.25, "skull"),
			(D["chest"] @ J["chest"], 0.16, "chest"),
			(D["spine"] @ J["waist"], 0.14, "waist"),
			(D["arm_r"] @ J["elbow_r"], 0.06, "elbow"),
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

	for label, fn in (("idle", idle), ("hit", attack)):
		frame = 0 if label == "idle" else HIT
		g, w = shaft_gap(fn(frame))
		print("CLEARANCE %s f%d gap %.3f m at %s" % (label, frame, g * sc, w))

	views(b, HIT, walk_f=(0, 8), extra=[("rise", 0, 40, 16, 0.8), ("rise", 44, 40, 16, 0.9)])
	preview_rise(b)
	if SHOW:
		shot(b, "cast", "attack", HIT, 58, 14, 0.9)
	b.export(sc)
	report(b, "attack cast f%d/24; rise 44" % HIT)


if __name__ == "__main__":
	lich()
