"""Щитоносец осаждающих. Сборка отдельно: tools/blender.sh foes_shieldbearer.py [preview]."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_knight import longsword
from foes_rig import *


def pavise():
	"""Павеза с башней. Хват в начале координат, лицевая сторона в +Y."""
	def plate(w, h, cut, y, depth, col, mat=None):
		x, z = w - cut, h - cut
		return prism([(-x, -h), (x, -h), (w, -z), (w, z), (x, h), (-x, h), (-w, z), (-w, -z)],
		             depth, at=(0, y, 0), rot=(90, 0, 0), col=col, mat=mat,
		             bevel=min(0.012, depth * 0.3), seg=1)

	metal = METAL()
	parts = [
		plate(0.49, 0.695, 0.09, 0.187, 0.085, DSTEEL_HI, metal),
		plate(0.462, 0.667, 0.08, 0.199, 0.018, BLACK),
		plate(0.406, 0.611, 0.06, 0.212, 0.017, P.gold, metal),
		plate(0.387, 0.592, 0.05, 0.222, 0.016, YELLOW),
		plate(0.45, 0.655, 0.08, 0.11, 0.022, P.wood_dark),
		tube([(0, 0.102, -0.145), (0, 0.036, -0.103), (0, 0, -0.066),
		      (0, 0, 0.066), (0, 0.036, 0.103), (0, 0.102, 0.145)],
		     0.021, col=P.leather, seg=8),
	]
	# Крупная прорезь ворот и зубцы остаются видны на удалении.
	tower = [(-0.26, 0.36), (-0.14, 0.36), (-0.14, 0.25), (-0.06, 0.25),
	         (-0.06, 0.36), (0.06, 0.36), (0.06, 0.25), (0.14, 0.25),
	         (0.14, 0.36), (0.26, 0.36), (0.26, 0.15), (0.19, 0.09),
	         (0.22, -0.17), (0.27, -0.21), (0.27, -0.28), (0.078, -0.28),
	         (0.078, -0.09), (0, -0.02), (-0.078, -0.09), (-0.078, -0.28),
	         (-0.27, -0.28), (-0.27, -0.21), (-0.22, -0.17), (-0.19, 0.09), (-0.26, 0.15)]
	parts.append(prism(tower, 0.009, at=(0, 0.229, 0), rot=(90, 0, 0), col=BLACK))
	for sign in (-1, 1):
		parts.append(flap([(-0.38, sign * 0.40), (0, sign * 0.50), (0.38, sign * 0.40),
		                   (0.38, sign * 0.48), (0, sign * 0.58), (-0.38, sign * 0.48)],
		                  0.008, BLACK, at=(0, 0.223, 0)))
		parts.append(box((0.79, 0.034, 0.078), at=(0, 0.078, sign * 0.36),
		                 col=P.brass, mat=metal, bevel=0.01, seg=1))
		parts.append(box((0.068, 0.04, 0.069), at=(0, 0.079, sign * 0.145),
		                 col=DSTEEL, mat=metal, bevel=0.008, seg=1))
		for z in (-0.54, 0, 0.54):
			parts.append(cyl(0.025, 0.023, at=(sign * 0.433, 0.201, z), rot=(90, 0, 0),
			                 col=P.gold, mat=metal, seg=8))
		for x in (-0.29, 0, 0.29):
			parts.append(cyl(0.025, 0.023, at=(x, 0.201, sign * 0.64), rot=(90, 0, 0),
			                 col=P.gold, mat=metal, seg=8))
	return join(parts, "pavise")


def helmet(b):
	# Низкая шапель с широкими полями и жёлтой полосой через макушку.
	def shell(profile, col, mat=METAL()):
		return b.add(lathe(profile, at=b.J["head"], col=col, mat=mat, seg=20,
		                   scale=(0.96, 1.06, 1)), "head")

	shell([(0.13, -0.18), (0.177, -0.11), (0.175, 0.1)], BLACK, MAT())
	shell([(0.12, -0.17), (0.185, -0.085), (0.196, 0.003), (0.17, 0.014)], DSTEEL_HI)
	shell([(0.166, 0.066), (0.267, 0.053), (0.268, 0.072), (0.18, 0.106)], DSTEEL)
	shell([(0.263, 0.052), (0.273, 0.055), (0.273, 0.069), (0.263, 0.074)], P.gold)
	dome = shell([(0.19, 0.087), (0.174, 0.152), (0.122, 0.211), (0.054, 0.235), (0, 0.24)], DSTEEL_HI)
	paint_faces(dome, lambda c, n: YELLOW if abs(c.x) < abs(c.y) * 0.32 else None)
	b.add(box((0.033, 0.039, 0.158), at=b.hd(0, 0.19, 0.013), col=P.brass,
	          mat=METAL(), bevel=0.008, seg=1), "head")
	for sx in (-1, 1):
		for i in range(3):
			b.add(box((0.014, 0.028, 0.058), at=b.hd(sx * (0.05 + i * 0.03), 0.19 - i * 0.017, -0.04),
			          col=BLACK, bevel=0.003, seg=1), "head")


def armour(b):
	metal = METAL()
	b.pelvis(col=BLACK)
	b.torso(col=DSTEEL, mat=metal)
	b.neck(col=BLACK)
	b.limbs(arm=BLACK, thigh=BLACK, shin=DSTEEL)
	b.hands(col=DSTEEL, mat=metal)
	b.feet(col=DSTEEL, mat=metal)
	helmet(b)
	b.mark()
	b.skirt(BLACK, length=0.196, flare=1.45)
	b.belt()
	b.add(lathe([(0.23, -0.05), (0.224, 0.014), (0.145, 0.076), (0.13, 0.117)],
	            at=b.J["shoulders"], col=DSTEEL_HI, scale=(1, 0.9, 1), mat=metal), "chest")
	b.add(lathe([(0.232, -0.05), (0.236, -0.042), (0.233, -0.023), (0.226, -0.02)],
	            at=b.J["shoulders"], col=P.gold, scale=(1, 0.9, 1), mat=metal, cap=False), "chest")
	b.add(cyl(0.061, 0.036, at=(0, 0.21, 1.395), rot=(90, 0, 0), col=P.gold,
	          seg=10, mat=metal, bevel=0.005), "chest")
	b.add(box((0.053, 0.018, 0.053), at=(0, 0.229, 1.395), rot=(0, 45, 0), col=BLACK,
	          bevel=0.004, seg=1), "chest")
	# Половинная ливрея продолжается на спине.
	for face in (-1, 1):
		tab = grid(10, 4, lambda u, v: b.surf(90 - face * 90 - (u - 0.5) * 105, 1.05 + v * 0.37, 1.06),
		           col=YELLOW)
		paint_faces(tab, lambda c, n: BLACK if c.x < 0 else None)
		b.add(tab, "chest")
	for side, sx in (("l", -1), ("r", 1)):
		sh, el, wr = (b.J[j + side] for j in ("shoulder_", "elbow_", "wrist_"))
		kn, an = b.J["knee_" + side], b.J["ankle_" + side]
		pos = sh + Vector((sx * 0.035, 0, 0.025))
		for profile, col, mat in (
			([(0.165, -0.06), (0.154, 0.029), (0.11, 0.096), (0.05, 0.12), (0, 0.125)], DSTEEL, metal),
			([(0.16, -0.066), (0.174, -0.06), (0.167, -0.022), (0.157, -0.016)], YELLOW, MAT()),
		):
			b.add(lathe(profile, at=pos, rot=(0, sx * 20, 0), col=col, seg=12,
			            mat=mat, scale=(1, 1.05, 1), cap=False), "chest")
		b.add(band(sh.lerp(el, 0.25), sh.lerp(el, 0.56), 0.121, 0.11, col=DSTEEL_HI, mat=metal), "arm_" + side)
		b.add(sphere(0.104, at=el, col=DSTEEL, seg=8, mat=metal), "arm_" + side)
		b.add(band(el.lerp(wr, 0.23), wr, 0.113, 0.085, col=DSTEEL_HI, mat=metal), "fore_" + side)
		b.add(sphere(0.121, at=kn + Vector((0, 0.042, 0)), scale=(1, 0.84, 1.15),
		             col=DSTEEL_HI, seg=8, mat=metal), "shin_" + side)
		b.add(band(el.lerp(wr, 0.82), wr, 0.096, 0.093, col=P.brass, mat=metal), "fore_" + side)
		b.add(box((0.173, 0.297, 0.055), at=(an.x, 0.065, 0.03), col=BLACK,
		          bevel=0.025, seg=1), "foot_" + side)
		b.add(band(kn.lerp(an, 0.22), kn.lerp(an, 0.91), 0.116, 0.089,
		           col=DSTEEL, mat=metal), "shin_" + side)


def stance(opened):
	# Вертикальная рукоять идёт по aim_l, лицевая сторона щита смотрит против up_l.
	q = dict(hip=(0, 0, -0.035), spine=(-3, 0, -6), head=(3, 0, 6),
	         foot_l=(-0.05, 0.11, 0, 0, 9), foot_r=(0.06, -0.08, 0, 0, -14),
	         hand_r=(0.17, 0.19, -0.51), aim_r=(0.12, 0.81, 0.54),
	         pole_l=(-0.8, -0.35, -0.65))
	if opened:
		# Нижний край вперёд, чтобы при смешивании клипов не зацепить колено.
		q.update(hand_l=(-0.22, 0.17, -0.54), aim_l=(0, -0.68, 0.6), up_l=(1, -0.6, 0.2),
		         pole_l=(0.35, -1, -0.2))
	else:
		q.update(hand_l=(0.15, 0.4, -0.23), aim_l=(0, -0.36, 1), up_l=(0.13, -1, -0.36))
	return q


def cycles(b, opened):
	base = stance(opened)
	suffix = "_open" if opened else ""
	x, y, z = base["hand_l"]

	def idle(f):
		t = TAU * f / 60
		br = math.sin(t)
		return dict(base, hip=(0, 0, -0.035 + 0.007 * br), spine=(-3 - br, 0, -6),
		            head=(3 + br, 0, 6 + 6 * math.sin(t)), hand_l=(x, y, z + 0.009 * br),
		            aim_r=(0.12, 0.81, 0.54 + 0.04 * br))

	def arms(q, ph):
		c = math.cos(TAU * ph)
		q["hand_l"] = (x, y + (0.067 if opened else 0.018) * c, z)
		q["hand_r"] = (0.17, 0.19 - 0.083 * c, -0.51)
		q["aim_r"] = (0.12, 0.81, 0.54 - 0.08 * c)

	b.act("idle" + suffix, 60, idle)
	b.act("walk" + suffix, 24, b.walk_fn(base, step=0.675, duty=0.59, lift=0.115, drop=0.032,
	      bob=0.018, sway=0.024, yaw=5, roll=2, lean=2, twist=3, toe=24, heel=14, arms=arms, nod=1))


def shieldbearer():
	reset()
	b = Foe("shieldbearer", shoulder_w=0.296, torso_r=(0.2, 0.265, 0.24), torso_flat=0.76,
	        arm_r=(0.098, 0.078, 0.065), leg_r=(0.125, 0.097, 0.079), head_r=0.175, head_z=1.77,
	        hand_r=0.082, foot=(0.165, 0.32, 0.11), neck_r=0.09)
	armour(b)
	b.equip(move(pavise(), rot=(-90, 0, 0)), "l")
	b.equip(longsword(0.82), "r")
	b.build()

	cycles(b, False)
	cycles(b, True)
	base = stance(True)
	hit = 9
	b.act("attack", 20, Keys(base, [
		(0, {}),
		(5, dict(hip=(0.02, -0.04, -0.06), spine=(3, 0, -27), head=(0, 0, 22),
		         hand_r=(0.19, 0.04, 0.23), aim_r=(0.2, -0.6, 0.78)), "out"),
		(hit, dict(hip=(-0.01, 0.13, -0.10), spine=(-13, 0, 21), head=(9, 0, -19),
		           foot_l=(-0.05, 0.32, 0, 0, 8), hand_r=(-0.05, 0.56, -0.16),
		           aim_r=(0.2, 0.99, 0.06), hand_l=(-0.23, -0.01, -0.47)), "in"),
		(12, dict(spine=(-14, 0, 26), hand_r=(-0.14, 0.42, -0.32), aim_r=(-0.39, 0.8, -0.16))),
		(20, R()),
	]))
	# Широкая павеза при падении уходит в сторону, ложится на ребро рядом с рукой.
	fall = b.death_keys(base, spin=0, arms=(((-18, -65, 0), (19, 0, 0), (0, 0, 0)),
	                                        ((-14, 80, 0), (10, 0, 0), (0, 0, 0))),
	                    lay_l=((0, -1, 0), (0.99, 0, -1)), lay_r=((0.9, 0.4, 0), (0.4, -0.9, 0.12)))
	recoil = b.fk_of(base)
	recoil.update(root=(-4, 0, 0), spine=(-11, 0, 0), head=(-10, 0, 0),
	              arm_l=((18, 38, 0), (7, 0, 0), (33, 16, 49)),
	              arm_r=((10, -38, 0), (36, 0, 0), (-19, 0, -23)))
	b.act("death", 30, Keys(fall(0), [
		(0, {}), (5, recoil, "out"), (16, fall(15), "in"), (19, fall(18), "out"), (30, {}),
	]), ground=True)
	finish(b, 2.0, stance(False))
	if SHOW:
		strip(b, "poses", [("idle", 0, 22, 12, 0.95), ("idle_open", 0, 22, 12, 0.95),
		                   ("walk", 9, 85, 15, 0.95), ("attack", 5, 45, 18, 0.92),
		                   ("attack", hit, 70, 18, 0.93), ("death", 30, 30, 55, 0.92)])
		strip(b, "game", [(clip, 6, yaw, 56, 0.88) for clip in ("walk", "walk_open")
		                  for yaw in (15, -75, 155)], size=(380, 340))
	b.export(b.info["scale"])
	report(b, "attack hit f%d" % hit)


if __name__ == "__main__":
	shieldbearer()
