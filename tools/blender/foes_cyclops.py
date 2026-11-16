"""Циклоп: великан Орды выше огра. Один глаз, рог, дубина из ствола. Глыбу швыряет анимацией throw."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403

SKIN, DARK, PALE = "#a06448", "#6b3d2c", "#e0a888"
EYE = "#c2a84a"
HORN = "#e4d7bc"


def cyclops_club():
	"""Дубина: хват в нуле, ствол вдоль +Y, комлем к руке, утолщением вперёд."""
	parts = [
		tube([(0, -0.28, 0), (0, 0.0, 0), (0, 0.42, 0), (0, 0.78, 0.02), (0, 1.15, 0), (0, 1.32, 0)],
			 [0.055, 0.08, 0.1, 0.16, 0.22, 0.11], col=P.bark, seg=7),
		tube([(0, -0.12, 0), (0, 0.2, 0)], 0.095, col=HIDE, seg=7),
		tube([(0, -0.02, 0), (0, 0.08, 0)], 0.105, col=OCHRE, seg=7),
	]
	return join(parts, "club")


def _limbs(b, col):
	s, J = b.s, b.J
	for side in ("l", "r"):
		b.add(limb(J["shoulder_" + side], J["elbow_" + side], s["arm_r"][0], s["arm_r"][1], col=col, seg=8), "arm_" + side)
		b.add(limb(J["elbow_" + side], J["wrist_" + side], s["arm_r"][1] * 1.05, s["arm_r"][2], col=col, seg=8), "fore_" + side)
		b.add(limb(J["hip_" + side], J["knee_" + side], s["leg_r"][0], s["leg_r"][1], col=col, seg=8), "thigh_" + side)
		b.add(limb(J["knee_" + side], J["ankle_" + side], s["leg_r"][1] * 1.04, s["leg_r"][2], col=col, seg=8), "shin_" + side)
		b.add(sphere(s["arm_r"][0] * 0.95, at=J["shoulder_" + side], col=col, seg=8), "arm_" + side)
		b.add(sphere(s["arm_r"][1] * 0.85, at=J["elbow_" + side] + Vector((0, -0.02, 0)), col=DARK, seg=6), "arm_" + side)
		b.add(sphere(s["leg_r"][1] * 0.95, at=J["knee_" + side] + Vector((0, 0.06, 0)), col=DARK, scale=(1.15, 0.8, 1.2), seg=6), "shin_" + side)


def _hands(b, col):
	"""Варежка с тремя толстыми пальцами — на силуэте читается, а сетка дешевле кулака огра."""
	s, J = b.s, b.J
	hr = s["hand_r"]
	for side, sx in (("l", -1.0), ("r", 1.0)):
		parts = [sphere(hr, col=col, scale=(0.92, 1.15, 0.82), seg=8)]
		for t in (-0.42, 0.0, 0.42):
			parts.append(sphere(hr * 0.4, at=(sx * hr * 0.12, t * hr, -hr * 0.95), col=col, seg=5))
		parts.append(sphere(hr * 0.5, at=(-sx * hr * 0.45, hr * 0.05, hr * 0.05), col=col, scale=(0.75, 1.25, 0.65), seg=5))
		ob = join(parts, "hand")
		ob.data.transform(Matrix.Translation(J["hand_" + side]) @ b.grip_R[side].to_4x4())
		b.add(ob, "hand_" + side)


def _feet(b, col):
	s, J = b.s, b.J
	fw, fl, fh = s["foot"]
	for side in ("l", "r"):
		ank = J["ankle_" + side]
		b.add(sphere(1.0, at=(ank.x, ank.y + fl * 0.12, fh * 0.48), col=col, scale=(fw * 0.48, fl * 0.42, fh * 0.5), seg=8), "foot_" + side)
		b.add(sphere(s["leg_r"][2] * 1.05, at=(ank.x, ank.y - fl * 0.02, ank.z * 0.72), col=col, seg=6), "foot_" + side)
		for t in (-0.34, 0.0, 0.34):
			pos = Vector((ank.x + t * fw * 0.55, ank.y + fl * 0.5, fh * 0.22))
			b.add(spike(pos, pos + Vector((t * 0.05, fl * 0.28, -fh * 0.15)), fw * 0.14, col=HORN, seg=4), "foot_" + side)


def cyclops():
	reset()
	b = Foe("cyclops", hip=1.12, knee=0.6, ankle=0.16, leg_w=0.36, leg_r=(0.30, 0.23, 0.18),
			waist=1.32, chest=1.88, shoulder=2.22, neck=2.3, torso_r=(0.66, 0.76, 0.5), torso_flat=0.92,
			shoulder_w=0.76, arm=(0.78, 0.7), arm_r=(0.24, 0.19, 0.16), arm_out=20.0, hand_r=0.23,
			head_r=0.34, head_z=2.5, head_scale=(1.18, 1.02, 0.9), foot=(0.48, 0.74, 0.22),
			lean=34.0, head_fwd=0.16, neck_r=0.2,
			skin=SKIN, torso=SKIN, legs=SKIN, boots=SKIN, hands=SKIN)
	s, J = b.s, b.J
	hr, w = s["head_r"], s["waist"]
	fl = s["torso_flat"]

	b.add(sphere(1.0, at=J["hips"] + Vector((0, 0, 0.02)), col=SKIN, scale=(s["leg_w"] + 0.22, s["torso_r"][0] * fl * 0.9, 0.26), seg=8), "hips")
	b.torso(col=SKIN, seg=12, prof=[
		(0.5, -0.16), (0.66, 0.0), (0.86, 0.22), (0.72, 0.46), (0.52, 0.72), (0.36, 0.9), (0.2, 1.02), (0.0, 1.08)])
	b.add(sphere(1.0, at=b.tp(0, 0.52, w + 0.16), col=PALE, scale=(0.48, 0.34, 0.4), seg=8), "chest")
	b.add(sphere(1.0, at=b.tp(0, -0.38, s["shoulder"] - 0.16), col=DARK, scale=(0.5, 0.34, 0.36), seg=8), "chest")
	b.add(limb(J["neck"] - Vector((0, 0, 0.04)), J["head"] - Vector((0, 0, hr * 0.45)), s["neck_r"], col=SKIN, seg=7), "head")
	head = b.skull(seg=10)
	paint_faces(head, lambda c, n: DARK if c.z > J["head"].z + 0.08 and n.z > 0.45 else None)
	_limbs(b, SKIN)
	_hands(b, SKIN)
	_feet(b, SKIN)

	# голова: один глаз во лбу, тяжёлая челюсть
	b.add(sphere(1.0, at=b.hd(0, 0.08, -0.16), col=SKIN, scale=(0.26, 0.22, 0.14), seg=8), "head")
	b.add(sphere(1.0, at=b.hd(0, 0.2, -0.2), col=PALE, scale=(0.16, 0.1, 0.07), seg=6), "head")
	b.add(sphere(1.0, at=b.hd(0, 0.28, -0.16), col="#241810", scale=(0.12, 0.045, 0.02), seg=6), "head")
	for sx in (-1.0, 1.0):
		b.add(spike(b.hd(sx * 0.1, 0.22, -0.22), b.hd(sx * 0.14, 0.3, -0.3), 0.035, col=HORN, seg=4), "head")
	eye = b.hd(0, 0.28, 0.16)
	b.add(sphere(1.0, at=eye + Vector((0, -0.04, 0.1)), col=DARK, scale=(0.26, 0.07, 0.05), seg=6), "head")
	b.add(sphere(0.155, at=eye, col=EYE, seg=8, mat=glow("cyclops_eye", EYE, 1.5)), "head")
	b.add(sphere(1.0, at=eye + Vector((0, 0.12, 0.0)), col="#1a140e", scale=(0.035, 0.016, 0.07), seg=5), "head")
	b.add(sphere(1.0, at=b.hd(0, hr * 0.95, -0.04), col=DARK, scale=(0.11, 0.13, 0.08), seg=6), "head")
	b.mark()

	# один рог назад-вверх: сверху это шпиль, а не второй глаз
	b.add(tube([b.hd(0, 0.04, 0.24), b.hd(0, -0.12, 0.46), b.hd(0.0, -0.34, 0.58)], [0.09, 0.06, 0.012], col=HORN, seg=6), "head")

	# повязка и ремни орды
	b.loincloth(OCHRE, 0.64, half=62, flare=1.28, seed=5, z=w - 0.02, r=0.7)
	b.add(lathe([(0.72, w - 0.08), (0.78, w - 0.02), (0.78, w + 0.05), (0.7, w + 0.09)], col=P.leather_dark, seg=10, scale=(1.0, fl, 1.0), cap=False), "hips")
	b.add(sphere(0.07, at=b.surf(0, w + 0.02, 1.08), col=HORN, seg=5), "hips")
	b.add(tube([b.surf(55, w + 0.08, 1.08), b.surf(20, w + 0.35, 1.08), b.surf(-15, s["shoulder"] - 0.08, 1.08)], 0.055, col=OCHRE, seg=5), "chest")
	b.add(tube([b.surf(-55, w + 0.08, 1.08), b.surf(-15, w + 0.32, 1.08), b.surf(25, s["shoulder"] - 0.12, 1.08)], 0.05, col=P.leather_dark, seg=5), "chest")
	for side in ("l", "r"):
		el, wrs = J["elbow_" + side], J["wrist_" + side]
		b.add(band(el.lerp(wrs, 0.35), el.lerp(wrs, 0.55), 0.2, 0.19, col=OCHRE, seg=6), "fore_" + side)
		kn, an = J["knee_" + side], J["ankle_" + side]
		b.add(band(kn.lerp(an, 0.25), kn.lerp(an, 0.55), 0.24, 0.22, col=P.leather_dark, seg=6), "shin_" + side)

	# дубина вешается на кисть, как бревно огра: отдельная кость не наследует замах
	b.equip(cyclops_club(), "r")

	# глыба: в покое спрятана, в throw появляется между ладонями
	RR = 0.38
	rc = Vector((0.0, 0.5, -0.85))
	b.prop("rock", rc, parent="root")
	b.add(move(rock(RR, col=P.stone, seed=9, scale=(1.05, 0.92, 0.88), flat_bottom=False, sub=1, rough=0.24), at=rc), "rock")
	gl = Vector((-RR * 0.9, -0.02, 0.02))
	gr = Vector((RR * 0.9, -0.02, 0.02))
	b.grips["rock_l"] = ("rock", rc + gl)
	b.grips["rock_r"] = ("rock", rc + gr)
	b.build()

	hide = {"rock": [(0, 0.0)]}
	base = dict(hip=(0, -0.05, -0.05), spine=(2, 0, 0), chest=(2, 0, 0), head=(10, 0, 0),
				foot_l=(-0.12, 0.08, 0, 0, 16), foot_r=(0.14, -0.06, 0, 0, -14),
				hand_r=(0.06, -0.22, 0.08), aim_r=(0.25, -0.55, 0.8), up_r=(0.85, 0.15, 0.2), pole_r=(1.0, -0.35, 0.15),
				hand_l=(-0.08, 0.22, -1.05), pole_l=(-1.0, -0.2, -0.4))

	def idle(f):
		t = f / 60.0
		br = math.sin(TAU * t)
		sw = math.sin(TAU * t + 0.8)
		q = dict(base)
		q["hip"] = (0.035 * sw, -0.05, -0.05 - 0.025 * br)
		q["spine"] = (2 - 3.5 * br, 1.5 * sw, 3.5 * sw)
		q["chest"] = (3 * br, 0, 0)
		q["head"] = (10 + 4 * br, 5 * math.sin(TAU * t * 2), -8 * sw)
		q["hand_r"] = (0.06, -0.22, 0.08 + 0.03 * br)
		q["hand_l"] = (-0.08 + 0.03 * sw, 0.22, -1.05)
		return q

	b.act("idle", 60, idle, scales=hide)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		q["hand_l"] = (-0.1, 0.18 + 0.42 * c, -1.0 + 0.06 * abs(c))
		q["hand_r"] = (0.06, -0.22 - 0.05 * c, 0.08)
		q["aim_r"] = (0.25 + 0.06 * c, -0.55, 0.8)

	b.act("walk", 42, b.walk_fn(base, n=42, step=0.9, lift=0.2, duty=0.66, drop=0.07, bob=0.06, sway=0.12,
								yaw=8, roll=6, lean=3, twist=4, toe=16, heel=12, arms=warms, nod=5), scales=hide)

	HIT = 24
	wind = dict(hip=(0, -0.16, 0.04), spine=(30, -4, 6), chest=(10, 0, 4), head=(-14, 0, -6),
				foot_r=(0.14, -0.22, 0, 14, -14), foot_l=(-0.12, 0.0, 0, 0, 16),
				hand_r=(-0.05, -0.2, 1.15), aim_r=(0.05, -0.12, 0.99), up_r=(1.0, 0.0, 0.05), pole_r=(0.8, -0.8, 0.3),
				hand_l=(-0.45, 0.1, -0.45))
	# Удар останавливается перед корпусом: дубина смотрит вперёд-вниз, а не упирается в землю.
	hit_q = dict(base, hip=(0.0, 0.1, -0.06), spine=(-16, 6, -8), chest=(-4, 0, -4), head=(18, 0, 6),
				 foot_l=(-0.12, 0.34, 0, -8, 16), foot_r=(0.14, -0.06, 0, 4, -14),
				 hand_l=(-0.6, 0.15, -0.25), floor_r=False)
	# Кисть далеко впереди, дубина продолжает линию руки вниз — удар читается и сбоку, и сверху.
	h_hand = b.to_chest(hit_q, pt=(0.45, 1.45, 1.25), side="r")
	h_aim = b.to_chest(hit_q, v=(0.15, 0.55, -0.82))
	h_up = b.to_chest(hit_q, v=(0.95, 0.1, 0.2))
	k = Keys(base, [
		(0, {}),
		(8, dict(spine=(10, -2, 3), head=(4, 0, -4), hand_r=(-0.05, -0.3, 0.55), aim_r=(0.05, -0.2, 0.98)), "out"),
		(16, wind, "out"),
		(HIT, dict(hit_q, hand_r=h_hand, aim_r=h_aim, up_r=h_up, pole_r=(0.7, 0.4, -0.3)), "in"),
		(30, dict(spine=(-12, 4, -4), hip=(0.0, 0.08, -0.05), hand_r=h_hand, aim_r=h_aim, floor_r=False)),
		(39, R()),
	])
	b.act("attack", 39, k, scales=hide)
	tip_rest = J["hand_r"] + b.grip_R["r"] @ Vector((0, 1.32, 0))
	tip = b.point(b.pose(k(HIT)), "hand_r", tip_rest)

	p0 = b.pose(base)
	D0 = b.fk(p0)
	hl, hr_ = D0["hand_l"] @ J["hand_l"], D0["hand_r"] @ J["hand_r"]
	mid = (hl + hr_) * 0.5
	off_l = tuple(hl - (mid + gl))
	off_r = tuple(hr_ - (mid + gr))
	REL = 32
	zero = (0, 0, 0)
	tb = dict(base, hand_l="rock_l", hand_r="rock_r", off_l=off_l, off_r=off_r,
			  pole_l=(-1.0, -0.4, -0.2), pole_r=(1.0, -0.4, -0.2), rock_w=(tuple(mid), zero))
	kt = Keys(tb, [
		(0, {}),
		(6, dict(hip=(0, -0.08, -0.08), spine=(-6, 0, 0), head=(16, 0, 0), off_l=zero, off_r=zero,
				 rock_w=((0.05, 0.85, 1.35), (-15, 0, 0)))),
		(16, dict(hip=(0, -0.22, 0.06), spine=(28, 0, 0), chest=(8, 0, 0), head=(-10, 0, 0),
				  aim_r=(1.0, 0.2, 0.4), rock_w=((0.0, -0.15, 2.85), (-80, 0, 0)))),
		(24, dict(hip=(0, -0.3, 0.08), spine=(42, 0, 0), chest=(10, 0, 0), head=(-18, 0, 0),
				  foot_r=(0.14, -0.2, 0, 10, -14), aim_r=(1.0, 0.1, 0.6),
				  rock_w=((0.0, -0.45, 3.4), (-110, 0, 0))), "out"),
		(REL, dict(hip=(0.02, 0.14, -0.16), spine=(-22, 0, 0), chest=(-8, 0, 0), head=(20, 0, 0),
				   foot_l=(-0.12, 0.38, 0, -4, 16), aim_r=(0.2, 0.3, 1.0),
				   rock_w=((0.1, 1.55, 2.55), (-160, 0, 0))), "in"),
		(40, dict(hip=(0.02, 0.14, -0.12), spine=(-22, 0, 0), head=(12, 0, 0),
				  rock_w=((0.2, 1.9, 1.5), (-170, 0, 0)), off_l=(0.12, 0, 0), off_r=(-0.12, 0, 0)), "out"),
		(48, R(hand_l="rock_l", hand_r="rock_r", off_l=off_l, off_r=off_r, rock_w=(tuple(mid), zero))),
	])
	b.act("throw", 48, kt, scales={"rock": [(0, 0.0), (5, 1.0), (REL, 0.0)]})
	rel = b.point(b.pose(kt(REL)), "rock", rc)

	b.act("death", 48, b.death_keys(base, n=48, t_fall=26, head=(6, 0, 18), spin=10,
									lay_r=((0.85, 0.5, 0.08), (0.1, 0.15, 1))), ground=True, scales=hide)

	finish(b, 5.5, base)
	sc = b.info["scale"]
	views(b, HIT, walk_f=(0, 10), extra=[
		("throw", 8, 55, 16, 0.85), ("throw", 24, 50, 18, 0.8), ("throw", REL, 45, 16, 0.8),
		("attack", 16, 55, 18, 0.85), ("attack", HIT, 50, 14, 0.85), ("walk", 10, 75, 12, 0.9)])
	if SHOW:
		shot(b, "side", "idle", 0, 90, 10, 0.75)
		shot(b, "attack", "attack", HIT, 58, 16, 0.8)
		shot(b, "attack_wind", "attack", 16, 55, 20, 0.8)
		shot(b, "throw", "throw", REL, 48, 18, 0.75)
		shot(b, "throw_up", "throw", 24, 40, 22, 0.75)
	b.export(sc)
	report(b, "attack hit f%d, club tip (%.2f, %.2f, %.2f) m; throw release f%d at (%.2f, %.2f, %.2f) m; rock visible f5-f%d" % (
		HIT, tip.x * sc, tip.y * sc, tip.z * sc, REL, rel.x * sc, rel.y * sc, rel.z * sc, REL))
