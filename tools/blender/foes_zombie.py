"""Зомби: шире скелета, гнилая плоть, медленный шаг. Рост до макушки, около 1,8 м.

Подъём из земли медленнее, чем у скелета: руки вытаскивает раньше груди.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403
from foes_skeleton import act_rise, body_gap, preview_rise, report_rise  # noqa: E402

FLESH = "#748454"
FLESH_DARK = "#4a5536"
WOUND = "#7a3034"
BONE = "#ddd6c4"
RAG = "#3c4436"
RAG_DARK = "#2a3028"
EYE = "#d9d4c6"


def zombie():
	reset()
	b = Foe("zombie", hip=0.90, knee=0.48, ankle=0.08, leg_w=0.13,
		waist=1.00, chest=1.26, shoulder=1.42, neck=1.52,
		torso_r=(0.22, 0.27, 0.24), torso_flat=0.9, shoulder_w=0.32,
		arm=(0.30, 0.27), arm_r=(0.10, 0.084, 0.07), arm_out=14.0, hand_r=0.082,
		head_r=0.185, head_z=1.70, head_scale=(0.98, 1.02, 1.0),
		foot=(0.13, 0.28, 0.09), lean=12.0, neck_r=0.07,
		skin=FLESH, torso=FLESH, legs=RAG, boots=RAG_DARK, hands=FLESH)
	s, J = b.s, b.J
	hr, w = s["head_r"], s["waist"]
	wr, cr, sr = s["torso_r"]

	b.pelvis(col=RAG_DARK, h=0.14)
	body = b.torso(col=FLESH, seg=16)
	paint_faces(body, lambda c, n: WOUND if c.y > 0.05 and 1.14 < c.z < 1.34 and c.x > 0.02 else None)
	b.neck(col=FLESH_DARK)
	b.skull(col=FLESH)
	b.limbs(arm=FLESH, fore=FLESH, thigh=RAG, shin=FLESH_DARK)
	b.hands(col=FLESH, fingers=4, nail=BONE)
	b.feet(col=RAG_DARK, toes=3, nail=BONE, toe_col=FLESH_DARK)
	# Рваная рубаха короче колен и с дырой на животе — шире скелета и не мантия.
	shirt = lathe([(wr * 1.15, -0.22), (wr * 1.22, -0.08), (cr * 1.08, s["chest"] - w), (sr * 1.05, s["shoulder"] - w)],
		col=RAG, seg=14, scale=(1.0, s["torso_flat"] * 1.02, 1.0), smooth=180, cap=False)
	ragged(shirt, 0.06, seed=4)
	cut(shirt, lambda c, n: c.y > 0.02 and c.z > 0.06 and abs(c.x) < 0.08)
	b.add(move(shirt, at=J["waist"], rot=(-s["lean"], 0, 0)), "chest")
	for side, sx in (("l", -1.0), ("r", 1.0)):
		el, wrs = J["elbow_" + side], J["wrist_" + side]
		kn, an = J["knee_" + side], J["ankle_" + side]
		# Левое предплечье облезло до кости — правая рука ещё в плоти.
		fore = BONE if side == "l" else FLESH
		b.add(limb(el, wrs, s["arm_r"][1] * 1.15, s["arm_r"][2] * 1.2, col=fore, seg=8), "fore_" + side)
		if side == "r":
			b.add(band(el.lerp(wrs, 0.15), el.lerp(wrs, 0.7), s["arm_r"][1] * 1.25, s["arm_r"][2] * 1.15, col=RAG, seg=8), "fore_" + side)
		b.add(band(an, an.lerp(kn, 0.35), s["leg_r"][2] * 1.25, s["leg_r"][1] * 1.05, col=RAG_DARK, seg=8), "shin_" + side)
	# Рёбра в ране, мутные глаза, отвисшая челюсть.
	for z, rx in ((1.18, 0.09), (1.26, 0.1)):
		pts = [b.tp(math.sin(math.radians(a)) * rx, 0.2, z) for a in range(-36, 42, 16)]
		b.add(tube(pts, 0.014, col=BONE, seg=4), "chest")
	for sx in (-1.0, 1.0):
		eye = b.hd(sx * 0.048, hr * 1.02, 0.02)
		b.add(sphere(0.034, at=eye, col=EYE, seg=8), "head")
		b.add(sphere(0.014, at=eye + Vector((0.0, 0.02, -0.004)), col="#4a4830", seg=6), "head")
	b.add(sphere(0.03, at=b.hd(0.0, hr * 0.9, -0.07), col=FLESH_DARK, scale=(0.9, 0.7, 0.6), seg=6), "head")
	b.add(sphere(0.04, at=b.hd(0.0, hr * 0.55, -0.11), col="#3a1818", scale=(1.1, 0.7, 0.55), seg=6), "head")
	b.mark()
	b.build()

	base = dict(hip=(0.0, 0.02, -0.03), spine=(-8.0, 0.0, 0.0), head=(8.0, 0.0, -6.0),
		foot_l=(-0.04, 0.06, 0, 0, 8), foot_r=(0.05, -0.02, 0, 0, -10),
		hand_r=(0.16, 0.22, -0.28), aim_r=(0.15, 0.45, -0.55), pole_r=(0.55, -0.35, -0.4),
		hand_l=(-0.08, 0.26, -0.16), aim_l=(-0.1, 0.5, -0.45), pole_l=(-0.5, -0.3, -0.4))

	def idle(f):
		t = f / 56.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["hip"] = (0.012 * math.sin(TAU * t), 0.02, -0.03 - 0.01 * br)
		q["spine"] = (-8.0 - 1.5 * br, 0.0, 2.0 * math.sin(TAU * t))
		q["head"] = (8.0 + 2.0 * br, 0.0, -6.0 + 4.0 * math.sin(TAU * t + 0.6))
		return q
	b.act("idle", 56, idle)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		hx, hy, hz = base["hand_r"]
		lx, ly, lz = base["hand_l"]
		q["hand_r"] = (hx, hy - 0.04 * c, hz - 0.02 * c)
		q["hand_l"] = (lx, ly + 0.04 * c, lz)
	# Короткий шаг и долгая опора: походка тяжёлая, даже если правила зададут свою скорость.
	walk = b.walk_fn(base, n=36, step=0.30, lift=0.045, duty=0.74, drop=0.035, bob=0.012,
		sway=0.02, yaw=4, roll=2, lean=8, twist=3, swing=8, toe=12, heel=8, arms=warms, nod=4)
	b.act("walk", 36, walk)

	HIT = 24
	k = Keys(base, [
		(0, {}),
		(14, dict(spine=(6.0, 0.0, -8.0), head=(-4.0, 0.0, 6.0), hip=(0.0, -0.04, -0.02),
			hand_r=(0.2, -0.05, 0.42), aim_r=(0.15, -0.2, 0.85),
			hand_l=(-0.16, -0.02, 0.4), aim_l=(-0.1, -0.15, 0.85)), "out"),
		(HIT, dict(spine=(-18.0, 0.0, 10.0), head=(16.0, 0.0, -4.0), hip=(0.0, 0.12, -0.08),
			foot_l=(-0.04, 0.2, 0, 0, 8), foot_r=(0.05, -0.04, 0, -8, -8),
			hand_r=(0.1, 0.48, -0.05), aim_r=(0.05, 0.85, -0.4),
			hand_l=(-0.08, 0.46, -0.02), aim_l=(-0.05, 0.85, -0.35)), "in"),
		(30, dict(spine=(-14.0, 0.0, 6.0), hand_r=(0.12, 0.36, -0.16), hand_l=(-0.06, 0.34, -0.1))),
		(40, R()),
	])
	b.act("attack", 40, k)
	b.act("death", 34, b.death_keys(base, n=34, t_fall=18, spin=-10, head=(10, 0, 18), lean=12), ground=True)
	act_rise(b, base, 52,
		start=dict(spine=(-18.0, 0.0, 0.0), head=(-12.0, 0.0, 0.0),
			hand_r=(0.14, 0.08, 0.02), aim_r=(0.15, 0.1, 0.15),
			hand_l=(-0.12, 0.08, 0.02), aim_l=(-0.1, 0.1, 0.15)),
		mid=dict(spine=(-6.0, 0.0, -8.0), head=(14.0, 0.0, -6.0),
			hand_r=(0.18, 0.12, 0.62), aim_r=(0.1, 0.1, 0.9),
			hand_l=(-0.14, 0.14, 0.55), aim_l=(-0.08, 0.15, 0.88)))

	finish(b, 1.80, base)
	sc = b.info["scale"]
	report_rise(b)
	gap, where = body_gap(b, k(HIT), ("hand_r", "hand_l"))
	print("CLEARANCE attack f%d gap %.3f m at %s" % (HIT, gap * sc, where))
	views(b, HIT, walk_f=(0, 12))
	preview_rise(b)
	b.export(sc)
	report(b, "attack slam f%d/40; rise 52; walk 36 frames step %.2f m" % (HIT, b.info.get("walk_dist", 0.0) * sc))


if __name__ == "__main__":
	zombie()
