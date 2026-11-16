"""Вампир: худой человек в тёмном, бледная кожа. Не мантия — камзол до колена, плащ только сзади.

Укус — бросок вперёд, кадр attack. Подъём из земли тот же приём, что у скелета.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403
from foes_skeleton import act_rise, body_gap, preview_rise, report_rise  # noqa: E402

SKIN = "#e6d3c4"
HAIR = "#14120f"
COAT = "#1a1520"
COAT_DARK = "#0e0c12"
LINING = "#4a2030"
BOOT = "#14110e"
EYE = "#c41828"


def vampire():
	reset()
	b = Foe("vampire", hip=0.92, knee=0.50, ankle=0.08, leg_w=0.10,
		waist=1.02, chest=1.28, shoulder=1.44, neck=1.54,
		torso_r=(0.145, 0.178, 0.16), torso_flat=0.72, shoulder_w=0.22,
		arm=(0.30, 0.27), arm_r=(0.052, 0.042, 0.034), arm_out=12.0, hand_r=0.055,
		head_r=0.162, head_z=1.72, head_scale=(0.92, 1.04, 1.02),
		foot=(0.10, 0.27, 0.07), lean=4.0, neck_r=0.055,
		skin=SKIN, torso=COAT, legs=COAT_DARK, boots=BOOT, hands=SKIN)
	s, J = b.s, b.J
	hr, w = s["head_r"], s["waist"]
	wr, cr, sr = s["torso_r"]
	fl = s["torso_flat"]
	eye_mat = glow("vampire_eye", EYE, 3.2)

	b.pelvis(col=COAT_DARK, h=0.11)
	b.torso(col=COAT, seg=16)
	b.neck(col=SKIN)
	b.skull(col=SKIN)
	b.limbs(arm=COAT, fore=COAT, thigh=COAT_DARK, shin=COAT_DARK)
	b.hands(col=SKIN, fingers=4, nail="#e8e4dc")
	b.feet(col=BOOT)
	# Камзол кончается выше колена, спереди разрез: ноги в штанах, не в подоле мантии.
	length = 0.34
	skirt = lathe([(wr * 1.28, -length), (wr * 1.16, -length * 0.45), (wr * 1.05, 0.0)],
		col=COAT, seg=14, scale=(1.0, fl * 1.04, 1.0), smooth=180, cap=False)
	cut(skirt, lambda c, n: c.y > 0.0 and abs(math.atan2(c.x, max(c.y, 1e-4))) < math.radians(28))
	paint_faces(skirt, lambda c, n: LINING if c.y > -0.02 else None)
	b.add(move(skirt, at=(0.0, 0.0, w - 0.02)), "hips")
	for side in ("l", "r"):
		sh, el, wrs = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
		b.add(limb(sh, el, s["arm_r"][0] * 1.2, s["arm_r"][1] * 1.25, col=COAT, seg=8), "arm_" + side)
		b.add(limb(el, wrs, s["arm_r"][1] * 1.15, s["arm_r"][2] * 1.35, col=COAT_DARK, seg=8), "fore_" + side)
		kn, an = J["knee_" + side], J["ankle_" + side]
		b.add(band(an, an.lerp(kn, 0.55), s["leg_r"][2] * 1.35, s["leg_r"][1] * 1.1, col=BOOT, seg=8), "shin_" + side)
	# Высокий ворот, не капюшон: сверху это кольцо у шеи, а не остриё.
	collar = lathe([(0.075, -0.02), (0.105, 0.03), (0.07, 0.09)], col=COAT, seg=12, smooth=40, cap=False)
	move(collar, at=J["neck"])
	cut(collar, lambda c, n: c.y > J["neck"].y + 0.02 and abs(c.x) < 0.06)
	b.add(collar, "head")
	# Плащ только со спины, до пояса.
	cape = lathe([(0.26, -0.38), (0.2, -0.14), (0.1, 0.02)], col=COAT_DARK, seg=12, scale=(1.15, 0.5, 1.0), smooth=180, cap=False)
	cut(cape, lambda c, n: c.y > -0.01)
	ragged(cape, 0.05, seed=4)
	b.add(move(cape, at=J["shoulders"] + Vector((0.0, -0.04, -0.02)), rot=(-s["lean"], 0, 0)), "chest")
	# Волосы снаружи черепа: шапка сверху и хвост назад, иначе на белом лице их не видно.
	for sx in (-0.05, 0.0, 0.05):
		b.add(tube([
			b.hd(sx, 0.02, hr * 0.95),
			b.hd(sx * 0.7, -hr * 0.75, hr * 0.65),
			b.hd(sx * 0.35, -hr * 1.75, hr * 0.05),
		], [0.042, 0.032, 0.014], col=HAIR, seg=5), "head")
	for sx in (-1.0, 1.0):
		eye = b.hd(sx * 0.045, hr * 0.98, 0.018)
		b.add(sphere(0.028, at=eye, col="#f3e6de", seg=8), "head")
		b.add(sphere(0.014, at=eye + Vector((0.0, 0.016, 0.0)), col=EYE, seg=6, mat=eye_mat), "head")
		b.add(box((0.05, 0.01, 0.01), at=eye + Vector((0.0, 0.008, 0.03)), col=HAIR, bevel=0.002, seg=1), "head")
		b.add(spike(b.hd(sx * 0.016, hr * 0.82, -hr * 0.28), b.hd(sx * 0.018, hr * 1.08, -hr * 0.48), 0.008, col="#f7f3ee", seg=4), "head")
	b.add(sphere(0.02, at=b.hd(0.0, hr * 1.05, -0.02), col=SKIN, scale=(0.7, 1.2, 0.75), seg=6), "head")
	b.mark()
	b.add(box((0.04, 0.012, 0.05), at=(0.0, wr * fl + 0.02, s["chest"]), col=LINING, bevel=0.004, seg=1), "chest")
	b.add(sphere(0.012, at=(0.0, wr * fl + 0.03, s["chest"] - 0.01), col="#6a1820", seg=5), "chest")
	b.build()

	base = dict(hip=(0.0, 0.0, -0.015), spine=(-2.0, 0.0, 0.0), head=(-2.0, 0.0, -4.0),
		foot_l=(-0.03, 0.05, 0, 0, 8), foot_r=(0.035, -0.04, 0, 0, -10),
		hand_r=(0.08, 0.1, -0.34), aim_r=(0.1, 0.35, -0.7), pole_r=(0.55, -0.35, -0.45),
		hand_l=(-0.06, 0.06, -0.3), aim_l=(-0.08, 0.3, -0.72), pole_l=(-0.5, -0.3, -0.45))

	def idle(f):
		t = f / 50.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["hip"] = (0.006 * math.sin(TAU * t), 0.0, -0.015 - 0.006 * br)
		q["spine"] = (-2.0 - 1.2 * br, 0.0, 2.5 * math.sin(TAU * t))
		q["head"] = (-2.0 + br, 0.0, -4.0 + 7.0 * math.sin(TAU * t + 0.5))
		return q
	b.act("idle", 50, idle)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		hx, hy, hz = base["hand_r"]
		lx, ly, lz = base["hand_l"]
		q["hand_r"] = (hx, hy - 0.05 * c, hz)
		q["hand_l"] = (lx, ly + 0.04 * c, lz)
	b.act("walk", 24, b.walk_fn(base, n=24, step=0.58, lift=0.09, duty=0.6, drop=0.02, bob=0.016,
		sway=0.016, yaw=5, roll=2, lean=3, twist=4, toe=22, heel=12, arms=warms, nod=2))

	HIT = 9
	k = Keys(base, [
		(0, {}),
		(5, dict(spine=(8.0, 0.0, -6.0), head=(-8.0, 0.0, 4.0), hip=(0.0, -0.04, -0.02),
			hand_r=(0.16, -0.05, 0.15), aim_r=(0.2, -0.2, 0.7),
			hand_l=(-0.14, -0.02, 0.12), aim_l=(-0.15, -0.15, 0.7)), "out"),
		(HIT, dict(spine=(-30.0, 0.0, 2.0), head=(-24.0, 0.0, 0.0), hip=(0.0, 0.2, -0.08),
			foot_l=(-0.03, 0.28, 0, 0, 6), foot_r=(0.04, -0.08, 0, -12, -8),
			hand_r=(0.08, 0.3, 0.06), aim_r=(0.1, 0.5, 0.25),
			hand_l=(-0.08, 0.3, 0.05), aim_l=(-0.1, 0.5, 0.22)), "in"),
		(13, dict(spine=(-16.0, 0.0, 2.0), head=(-8.0, 0.0, 0.0))),
		(18, R()),
	])
	b.act("attack", 18, k)
	b.act("death", 30, b.death_keys(base, n=30, t_fall=14, spin=6, head=(-10, 0, 16)), ground=True)
	act_rise(b, base, 40,
		start=dict(spine=(-14.0, 0.0, 0.0), head=(-12.0, 0.0, 0.0),
			hand_r=(0.1, 0.08, 0.02), aim_r=(0.12, 0.15, 0.1),
			hand_l=(-0.08, 0.08, 0.02), aim_l=(-0.1, 0.12, 0.1)),
		mid=dict(spine=(-4.0, 0.0, -6.0), head=(8.0, 0.0, -4.0),
			hand_r=(0.12, 0.2, 0.5), aim_r=(0.08, 0.25, 0.85),
			hand_l=(-0.08, 0.16, 0.22), aim_l=(-0.06, 0.3, 0.4)))

	finish(b, 1.84, base)
	sc = b.info["scale"]
	report_rise(b)
	gap, where = body_gap(b, k(HIT), ("hand_r", "hand_l"))
	print("CLEARANCE bite f%d gap %.3f m at %s" % (HIT, gap * sc, where))
	views(b, HIT, walk_f=(0, 8))
	preview_rise(b)
	shot(b, "bite", "attack", HIT, 62, 12, 0.95)
	b.export(sc)
	report(b, "attack bite f%d/18; rise 40" % HIT)


if __name__ == "__main__":
	vampire()
