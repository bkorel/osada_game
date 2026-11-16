"""Вурдалак: человек с мечом, шире вампира. Меч в правой руке и виден в покое.

Удар держит клинок справа от тела: в грудь и в голову он не входит. Подъёма из земли нет.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403
from foes_skeleton import body_gap  # noqa: E402

SKIN = "#cbbda8"
HAIR = "#3a342c"
COAT = "#3a332c"
COAT_DARK = "#241e1a"
FUR = "#6a5644"
FUR_DARK = "#3e3228"
BOOT = "#1c1612"
STEEL = "#8a929c"


def vurdalak_sword(length=0.92):
	"""Меч: хват в нуле, клинок вдоль +Y, кромка -Z. В стойке смотрит вниз и вправо."""
	return join([
		cyl(0.018, 0.22, col="#2a241c", seg=6, rot=(90, 0, 0), at=(0, 0.02, 0)),
		sphere(0.032, at=(0, -0.11, 0), col=FUR_DARK, seg=6),
		box((0.035, 0.035, 0.22), at=(0, 0.12, 0), col=STEEL, bevel=0.008, seg=1, mat=METAL()),
		blade([(0.14, -0.035), (length - 0.04, -0.022), (length + 0.08, 0.0), (length - 0.04, 0.022), (0.14, 0.035)],
			0.014, col=STEEL, mat=METAL()),
	], "sword")


def vurdalak():
	reset()
	b = Foe("vurdalak", hip=0.94, knee=0.50, ankle=0.09, leg_w=0.125,
		waist=1.04, chest=1.32, shoulder=1.48, neck=1.58,
		torso_r=(0.20, 0.245, 0.22), torso_flat=0.82, shoulder_w=0.30,
		arm=(0.30, 0.26), arm_r=(0.09, 0.072, 0.06), arm_out=12.0, hand_r=0.078,
		head_r=0.175, head_z=1.74, head_scale=(1.0, 1.02, 1.0),
		foot=(0.13, 0.30, 0.09), lean=6.0, neck_r=0.075,
		skin=SKIN, torso=COAT, legs=COAT_DARK, boots=BOOT, hands=SKIN)
	s, J = b.s, b.J
	hr, w = s["head_r"], s["waist"]
	wr, cr = s["torso_r"][0], s["torso_r"][1]
	fl = s["torso_flat"]

	b.pelvis(col=COAT_DARK, h=0.14)
	b.torso(col=COAT, seg=14)
	b.neck(col=SKIN)
	b.skull(col=SKIN)
	b.limbs(arm=COAT, fore=COAT, thigh=COAT_DARK, shin=COAT_DARK)
	b.hands(col=SKIN, fingers=4, nail="#d9d0c0")
	b.feet(col=BOOT)
	# Кафтан до колена, шире вампирского камзола. Спереди щель, чтобы шаг не резал ткань.
	length = 0.48
	skirt = lathe([(wr * 1.45, -length), (wr * 1.28, -length * 0.5), (wr * 1.08, 0.0)],
		col=COAT, seg=14, scale=(1.0, fl * 1.02, 1.0), smooth=180, cap=False)
	ragged(skirt, 0.06, seed=6)
	cut(skirt, lambda c, n: c.y > 0.0 and abs(math.atan2(c.x, max(c.y, 1e-4))) < math.radians(22))
	b.add(move(skirt, at=(0.0, 0.0, w - 0.02)), "hips")
	# Меховой ворот — силуэт плеч, не капюшон и не грива шамана.
	for i in range(7):
		a = math.radians(-70 + i * 22)
		p = b.tp(math.sin(a) * 0.16, math.cos(a) * 0.12, s["neck"] - 0.02)
		d = Vector((math.sin(a) * 0.4, math.cos(a) * 0.2, 0.85))
		b.add(spike(p, p + d * (0.07 + (i % 2) * 0.02), 0.018, col=FUR if i % 2 else FUR_DARK, seg=4), "chest")
	for side in ("l", "r"):
		sh, el, wrs = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
		b.add(limb(el, wrs, s["arm_r"][1] * 1.15, s["arm_r"][2] * 1.35, col=COAT_DARK, seg=8), "fore_" + side)
		kn, an = J["knee_" + side], J["ankle_" + side]
		b.add(band(an, an.lerp(kn, 0.42), s["leg_r"][2] * 1.3, s["leg_r"][1] * 1.05, col=BOOT, seg=8), "shin_" + side)
	for sx in (-0.06, -0.02, 0.03, 0.07):
		b.add(tube([
			b.hd(sx, hr * 0.25, hr * 0.9),
			b.hd(sx * 1.15, -hr * 0.15, hr * 0.75),
			b.hd(sx * 0.7, -hr * 0.85, hr * 0.25),
		], [0.028, 0.022, 0.01], col=HAIR, seg=4), "head")
	for sx in (-1.0, 1.0):
		eye = b.hd(sx * 0.048, hr * 0.98, 0.02)
		b.add(sphere(0.028, at=eye, col="#efe6d4", seg=8), "head")
		b.add(sphere(0.013, at=eye + Vector((0.0, 0.016, 0.0)), col="#3a1814", seg=6), "head")
		b.add(box((0.05, 0.012, 0.012), at=eye + Vector((0.0, 0.01, 0.03)), col=HAIR, bevel=0.002, seg=1), "head")
	b.add(sphere(0.02, at=b.hd(0.0, hr * 1.0, -0.03), col=SKIN, scale=(0.85, 1.1, 0.8), seg=6), "head")
	b.add(box((0.07, 0.02, 0.016), at=b.hd(0.0, hr * 0.7, -hr * 0.5), col=HAIR, bevel=0.003, seg=1), "head")
	b.mark()
	belt = lathe([(wr * 1.08, -0.02), (wr * 1.16, 0.0), (wr * 1.08, 0.02)], col="#1a1612", seg=12, scale=(1.0, fl, 1.0), cap=False)
	b.add(move(belt, at=(0.0, 0.0, w)), "hips")
	b.equip(vurdalak_sword(), "r")
	b.build()

	# Меч справа, остриё ниже кисти и впереди бедра — на виде спереди клинок не прячется за кафтан.
	base = dict(hip=(0.0, 0.0, -0.02), spine=(-2.0, 0.0, 0.0), head=(2.0, 0.0, -3.0),
		foot_l=(-0.04, 0.06, 0, 0, 8), foot_r=(0.05, -0.04, 0, 0, -10),
		hand_r=(0.28, 0.12, -0.38), aim_r=(0.55, 0.35, -0.75), up_r=(-0.35, 0.15, 0.85),
		pole_r=(0.85, -0.25, -0.45),
		hand_l=(-0.06, 0.1, -0.28), aim_l=(-0.1, 0.25, -0.7), pole_l=(-0.55, -0.3, -0.4))

	def idle(f):
		t = f / 48.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["hip"] = (0.008 * math.sin(TAU * t), 0.0, -0.02 - 0.006 * br)
		q["spine"] = (-2.0 - br, 0.0, 2.0 * math.sin(TAU * t))
		q["head"] = (2.0 + br, 0.0, -3.0 + 5.0 * math.sin(TAU * t + 0.4))
		hx, hy, hz = base["hand_r"]
		q["hand_r"] = (hx, hy, hz + 0.01 * br)
		q["aim_r"] = (0.55, 0.35 + 0.03 * br, -0.75)
		return q
	b.act("idle", 48, idle)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		hx, hy, hz = base["hand_r"]
		q["hand_r"] = (hx, hy - 0.03 * c, hz)
		q["aim_r"] = (0.55, 0.35, -0.75)
	b.act("walk", 24, b.walk_fn(base, n=24, step=0.62, lift=0.1, duty=0.58, drop=0.03, bob=0.02,
		sway=0.02, yaw=6, roll=2.5, lean=4, twist=5, toe=24, heel=14, arms=warms, nod=2))

	HIT = 10
	k = Keys(base, [
		(0, {}),
		(6, dict(spine=(6.0, 0.0, -18.0), head=(0.0, 0.0, 12.0),
			hand_r=(0.36, -0.08, 0.28), aim_r=(0.7, -0.35, 0.55), up_r=(-0.2, 0.1, 0.9)), "out"),
		(HIT, dict(spine=(-12.0, 0.0, 16.0), head=(6.0, 0.0, -10.0), hip=(0.0, 0.12, -0.06),
			foot_l=(-0.04, 0.28, 0, 0, 8), foot_r=(0.05, -0.08, 0, -8, -10),
			hand_r=(0.22, 0.52, 0.02), aim_r=(0.42, 0.88, -0.18), up_r=(-0.15, 0.05, 0.95)), "in"),
		(14, dict(hand_r=(0.1, 0.4, -0.2), aim_r=(0.25, 0.7, -0.55))),
		(20, R()),
	])
	b.act("attack", 20, k)
	b.act("death", 30, b.death_keys(base, n=30, t_fall=14, spin=8, head=(-4, 0, 14),
		lay_r=((0.85, 0.35, 0.05), (0.2, -0.15, 0.9))), ground=True)

	finish(b, 1.88, base)
	sc = b.info["scale"]
	for label, q in (("idle", base), ("hit", k(HIT))):
		gap, where = body_gap(b, q, ("hand_r",))
		print("CLEARANCE %s gap %.3f m at %s" % (label, gap * sc, where))
	views(b, HIT, walk_f=(0, 6))
	shot(b, "cut", "attack", HIT, 70, 16, 0.9)
	b.export(sc)
	report(b, "attack cut f%d/20" % HIT)


if __name__ == "__main__":
	vurdalak()
