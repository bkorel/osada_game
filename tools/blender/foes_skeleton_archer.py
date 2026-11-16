"""Скелет-лучник: тот же костяк, костяной лук. Выстрел — кадр attack.

Лук в левой руке, стрела в правой. Рост по-прежнему до черепа: лук в него не входит.
Подъём тот же, что у скелета, лук остаётся в руках и уходит под землю вместе с телом.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403
from foes_skeleton import BONE, BONE_DIM, SOCKET, act_rise, assemble, body_gap, preview_rise, report_rise  # noqa: E402

STRING_Y = -0.15
ARROW_LEN = 0.62
SHOT = 16
BOW_TOP = 0.70
BOW_BOT = -0.56


def bone_bow():
	"""Лук: рукоять в нуле, выстрел +Y, верхнее плечо +Z. Сверху это дуга, не арбалет."""
	arc = [(0.0, -0.01, BOW_BOT), (0.0, 0.03, BOW_BOT * 0.5), (0.0, 0.045, 0.0), (0.0, 0.03, BOW_TOP * 0.5), (0.0, -0.01, BOW_TOP)]
	return join([
		tube(arc, [0.012, 0.016, 0.02, 0.016, 0.012], col=BONE, seg=5, smooth=40),
		tube([(0.0, STRING_Y, BOW_BOT + 0.03), (0.0, STRING_Y, 0.0), (0.0, STRING_Y, BOW_TOP - 0.03)], 0.004, col=BONE_DIM, seg=4, caps=False),
		cyl(0.02, 0.1, col=BONE_DIM, seg=6, at=(0.0, 0.03, 0.0)),
		sphere(0.012, at=arc[0], col=BONE_DIM, seg=5),
		sphere(0.012, at=arc[-1], col=BONE_DIM, seg=5),
	], "bow")


def bone_arrow():
	return join([
		cyl(0.006, ARROW_LEN, col=BONE, seg=4, rot=(-90, 0, 0), at=(0, ARROW_LEN * 0.5, 0)),
		spike((0, ARROW_LEN - 0.01, 0), (0, ARROW_LEN + 0.05, 0), 0.012, col=BONE_DIM, seg=4),
		sphere(0.01, at=(0, 0.02, 0), col=SOCKET, seg=4),
	], "arrow")


def quiver():
	parts = [cyl(0.04, 0.36, col=BONE_DIM, seg=6, r2=0.048)]
	for x, y in ((0.012, 0.008), (-0.012, 0.006), (0.0, -0.012)):
		parts.append(cyl(0.005, 0.22, col=BONE, seg=4, at=(x, y, 0.26)))
	return join(parts, "quiver")


def skeleton_archer():
	b = assemble("skeleton_archer")
	b.add(move(quiver(), at=(-0.02, -0.14, 1.05), rot=(18, 0, 6)), "chest")
	b.equip(bone_bow(), "l")
	b.grip("string", "l", (0.0, STRING_Y, 0.02))
	bp = b.J["hand_r"]
	b.prop("arrow", bp, parent="hand_r")
	arr = bone_arrow()
	arr.data.transform(Matrix.Translation(bp) @ b.grip_R["r"].to_4x4())
	b.add(arr, "arrow")
	b.build()

	base = dict(hip=(0.0, 0.0, -0.012), spine=(2.0, 0.0, -4.0), head=(-4.0, 0.0, 4.0),
		foot_l=(-0.02, 0.05, 0, 0, 6), foot_r=(0.03, -0.04, 0, 0, -8),
		hand_l=(0.12, 0.40, 0.02), pole_l=(-0.9, -0.2, -0.25),
		hand_r="string", aim_r=(0.0, 1.0, 0.0), up_r=(0.0, 0.0, 1.0), pole_r=(0.9, -0.3, -0.2),
		order="lr")
	base["aim_l"] = b.to_chest(base, v=(0.0, 1.0, 0.05))
	base["up_l"] = b.to_chest(base, v=(0.0, 0.0, 1.0))
	held = b.fk(b.pose(base))
	nock = held["hand_l"] @ b.grips["string"][1]
	base["hand_r"] = b.to_chest(base, pt=nock, side="r")
	base["aim_r"] = b.to_chest(base, v=(0.0, 1.0, 0.0))
	base["up_r"] = b.to_chest(base, v=(0.0, 0.0, 1.0))

	def idle(f):
		t = f / 48.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["hip"] = (0.008 * math.sin(TAU * t), 0.0, -0.012 - 0.006 * br)
		q["spine"] = (2.0 - 1.2 * br, 0.0, -4.0)
		q["head"] = (-4.0 + br, 0.0, 4.0 + 6.0 * math.sin(TAU * t + 0.4))
		hl, hr = base["hand_l"], base["hand_r"]
		q["hand_l"] = (hl[0], hl[1], hl[2] + 0.008 * br)
		q["hand_r"] = (hr[0], hr[1], hr[2] + 0.008 * br)
		return q
	b.act("idle", 48, idle)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		hl, hr = base["hand_l"], base["hand_r"]
		q["hand_l"] = (hl[0], hl[1] + 0.01 * c, hl[2])
		q["hand_r"] = (hr[0], hr[1] - 0.008 * c, hr[2])
	b.act("walk", 26, b.walk_fn(base, n=26, step=0.44, lift=0.07, duty=0.64, drop=0.02, bob=0.014,
		sway=0.016, yaw=5, roll=2, lean=5, twist=4, toe=16, heel=10, arms=warms, nod=2))

	def reach(q, pt, side):
		return b.to_chest(q, pt=pt, side=side)

	drawn = dict(base, hip=(0.0, -0.02, -0.04), spine=(-6.0, 0.0, -8.0), head=(2.0, 0.0, 8.0),
		foot_l=(-0.02, 0.12, 0, 0, 6), foot_r=(0.04, -0.06, 0, 0, -10))
	drawn["hand_l"] = reach(drawn, (-0.02, 0.48, 1.15), "l")
	drawn["hand_r"] = reach(drawn, (0.06, 0.16, 1.28), "r")
	drawn["aim_l"] = b.to_chest(drawn, v=(0.0, 1.0, 0.08))
	drawn["up_l"] = b.to_chest(drawn, v=(0.0, 0.0, 1.0))
	drawn["aim_r"] = drawn["aim_l"]
	drawn["up_r"] = drawn["up_l"]
	half = dict(base)
	for key in ("hand_l", "hand_r", "aim_l", "aim_r", "up_l", "up_r", "spine", "head", "hip"):
		half[key] = lerp(base[key], drawn[key], 0.45)
	loose = dict(drawn)
	loose["hand_r"] = reach(drawn, (0.02, 0.34, 1.2), "r")
	loose["spine"] = (2.0, 0.0, -4.0)
	k = Keys(base, [
		(0, {}),
		(8, half, "out"),
		(15, drawn, "out"),
		(SHOT, dict(drawn)),
		(21, loose, "out"),
		(30, R()),
	])
	b.act("attack", 30, k, scales={"arrow": [(0, 1.0), (SHOT, 0.001), (28, 1.0)]})
	b.act("death", 30, b.death_keys(base, n=30, t_fall=14, head=(-8, 0, -10), spin=-8,
		lay_l=((0.15, 0.45, 0.2), (0.0, 0.15, 1.0)),
		lay_r=((0.35, 0.4, 0.05), (0.0, 0.0, 1.0))), ground=True)
	# Лук не опускаем: иначе дуга на кадре подъёма входит в рёбра. Под землю уходит вся фигура.
	act_rise(b, base, 42,
		start=dict(spine=(-8.0, 0.0, -4.0), head=(-14.0, 0.0, 4.0)),
		mid=dict(spine=(0.0, 0.0, -6.0), head=(6.0, 0.0, 2.0)))

	finish(b, 1.70, base)
	sc = b.info["scale"]
	report_rise(b)
	for label, q in (("idle", base), ("shot", k(SHOT))):
		gap, where = body_gap(b, q, ("hand_l", "hand_r", "arrow"))
		print("CLEARANCE %s gap %.3f m at %s" % (label, gap * sc, where))
	views(b, SHOT, walk_f=(0, 8))
	preview_rise(b)
	shot(b, "shot", "attack", SHOT, 58, 16, 0.9)
	b.export(sc)
	report(b, "attack release f%d/30; rise 42" % SHOT)


if __name__ == "__main__":
	skeleton_archer()
