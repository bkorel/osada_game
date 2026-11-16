"""Грифон с наездником и гнездо.

tools/blender.sh griffin.py preview

griffin.glb — зверь заметно крупнее человека, крылья около 4–5 м.
Поза покоя уже сидячая: лапы на земле, крылья полураскрыты и подняты над спиной,
всадник на холке перед корнем крыльев. walk — полёт (игра зовёт так любой шаг).
Кадр удара атаки — HIT: клюв вниз, когти впереди, крылья отведены назад.
griffin_nest.glb — чаша из сучьев с плоским дном, не башня.
"""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from beastkit import *  # noqa: E402,F401,F403
from mathutils import Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

HIT = 12

FUR = "#c4923e"
FUR_DARK = "#7a4e22"
BELLY = "#f3e0b8"
FEATHER = "#f4efe4"
FEATHER_DARK = "#d5cbb8"
BEAK = "#e2b143"
SCALE = "#d2b15a"
TALON = "#e8dcc0"
WING = "#e0a030"
WING_EDGE = "#6b3a12"
WING_UNDER = "#f0d7a0"
EYE = "#ffb020"
BLUE = P.cloth_blue
BLUE_DARK = "#1d3f86"
GOLD = P.gold
STEEL = P.steel
PAD = "#2a241c"

# Правое крыло. Корень в наплечнике на спине, полотно сразу вверх — без щели и без прореза туши.
S = (0.44, 0.12, 1.54)
EL = (1.18, 0.00, 1.96)
W = (1.88, -0.08, 2.10)
F1 = (2.24, 0.55, 1.92)
F2 = (2.12, -0.04, 1.72)
F3 = (1.86, -0.66, 1.54)
TE = (0.98, -0.52, 1.52)
HP = (0.30, -0.24, 1.50)

TWIG = "#6b4428"
TWIG_DARK = "#3e2918"
TWIG_LIGHT = "#8d6438"
TWIG_DRY = "#b08a52"

# Плоть, сквозь которую нельзя проводить крылья и всадника. Седло — кость tack.
SOLID = {
	"body", "chest", "neck1", "neck2", "head", "jaw",
	"tail1", "tail2", "tail3",
	"leg_fr", "leg_fl", "shin_fr", "shin_fl",
	"leg_br", "leg_bl", "shin_br", "shin_bl",
}


def mx(p, sx):
	return Vector((p[0] * sx, p[1], p[2]))


def wing(sx, flap, sweep=0.0, twist=0.0):
	"""flap > 0 — крыло вверх; sweep > 0 — концом назад; twist > 0 — передней кромкой вниз."""
	return E(RZ(-sx * sweep), RY(-sx * flap), RX(-twist))


def X(v):
	return (v, 0.0, 0.0)


def rider_joints():
	"""Сидящая фигура: таз на седле, колени врозь, ступни у боков груди, не на земле."""
	j = {
		"hip": Vector((0.0, 0.40, 1.66)),
		"waist": Vector((0.0, 0.44, 1.80)),
		"chest": Vector((0.0, 0.50, 1.98)),
		"head": Vector((0.0, 0.54, 2.16)),
	}
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		j["shoulder_" + s] = Vector((sx * 0.20, 0.50, 1.98))
		j["elbow_" + s] = Vector((sx * 0.32, 0.64, 1.70))
		j["hand_" + s] = Vector((sx * 0.30, 0.76, 1.54))
		# колено шире туши, голень вдоль бока, а не сквозь грудь
		j["thigh_" + s] = Vector((sx * 0.20, 0.36, 1.64))
		j["knee_" + s] = Vector((sx * 0.64, 0.36, 1.44))
		j["foot_" + s] = Vector((sx * 0.58, 0.22, 1.22))
	return j


def build_griffin(show):
	reset()
	R = Rig("griffin")
	eye_mat = glow("griffin_eye", EYE, 4.0)
	J = rider_joints()

	# ----- кости -----
	R.bone("root", (0, 0, 0), (0, 0, 0.3))
	R.bone("body", (0, -0.35, 1.12), (0, 0.22, 1.12), "root")
	R.bone("chest", (0, 0.22, 1.12), (0, 0.92, 1.20), "body")
	R.bone("neck1", (0, 0.92, 1.20), (0, 1.16, 1.40), "chest")
	R.bone("neck2", (0, 1.16, 1.40), (0, 1.38, 1.56), "neck1")
	R.bone("head", (0, 1.38, 1.56), (0, 1.70, 1.58), "neck2")
	R.bone("jaw", (0, 1.46, 1.50), (0, 1.68, 1.44), "head")
	R.bone("tail1", (0, -0.82, 1.04), (0.10, -1.16, 1.02), "body")
	R.bone("tail2", (0.10, -1.16, 1.02), (0.30, -1.38, 1.14), "tail1")
	R.bone("tail3", (0.30, -1.38, 1.14), (0.46, -1.20, 1.34), "tail2")
	R.bone("tack", (0, 0.18, 1.48), (0, 0.46, 1.52), "body")
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		R.bone("wing_a" + s, mx(S, sx), mx(EL, sx), "body")
		R.bone("wing_b" + s, mx(EL, sx), mx(W, sx), "wing_a" + s)
		R.bone("wing_c" + s, mx(W, sx), mx(F1, sx), "wing_b" + s)
		R.bone("leg_f" + s, (sx * 0.26, 0.62, 0.98), (sx * 0.32, 0.78, 0.50), "chest")
		R.bone("shin_f" + s, (sx * 0.32, 0.78, 0.50), (sx * 0.34, 0.92, 0.10), "leg_f" + s)
		R.bone("leg_b" + s, (sx * 0.24, -0.50, 1.02), (sx * 0.36, -0.16, 0.55), "body")
		R.bone("shin_b" + s, (sx * 0.36, -0.16, 0.55), (sx * 0.30, -0.78, 0.08), "leg_b" + s)
	R.bone("ride", J["hip"], J["waist"], "body")
	R.bone("ride_spine", J["waist"], J["chest"], "ride")
	R.bone("ride_head", J["chest"], J["head"] + Vector((0, 0, 0.12)), "ride_spine")
	for s in ("r", "l"):
		R.bone("ride_arm_" + s, J["shoulder_" + s], J["elbow_" + s], "ride_spine")
		R.bone("ride_fore_" + s, J["elbow_" + s], J["hand_" + s], "ride_arm_" + s)
		R.bone("ride_thigh_" + s, J["thigh_" + s], J["knee_" + s], "ride")
		R.bone("ride_shin_" + s, J["knee_" + s], J["foot_" + s], "ride_thigh_" + s)

	# ----- туловище -----
	spine = [
		(0, 1.00, 1.20), (0, 0.72, 1.14), (0, 0.42, 1.12), (0, 0.12, 1.12),
		(0, -0.22, 1.14), (0, -0.52, 1.16), (0, -0.84, 1.04),
	]
	radii = [0.20, 0.32, 0.34, 0.33, 0.34, 0.40, 0.16]
	trunk = tube(spine, radii, seg=14, n=16, aspect=0.96)
	coat(trunk)
	skin(R, trunk, lambda co: {"chest": smoothstep(0.35, 0.72, co.y), "body": 1.0 - smoothstep(0.35, 0.72, co.y)})

	neck = tube([(0, 0.90, 1.20), (0, 1.12, 1.38), (0, 1.34, 1.54)], [0.18, 0.14, 0.12], seg=12, n=6, aspect=0.92)
	countershade(neck, FEATHER_DARK, FEATHER, BELLY, lo=-0.45, hi=0.55)

	def neck_w(co):
		k = smoothstep(1.08, 1.28, co.y)
		return {"neck2": k, "neck1": 1.0 - k}

	skin(R, neck, neck_w)
	for i in range(6):
		a = math.radians(-70 + 28 * i)
		base = Vector((0.10 * math.sin(a), 1.02 + 0.04 * math.cos(a), 1.28 + 0.08 * math.cos(a)))
		R.add(tuft(base, (math.sin(a) * 0.3, 0.15, 0.9), 0.16, 0.045, FEATHER if i % 2 == 0 else FEATHER_DARK, seg=5), "neck1")

	# ----- голова -----
	skull = sphere(1.0, at=(0, 1.50, 1.60), scale=(0.15, 0.20, 0.13), seg=16, col=FEATHER)
	countershade(skull, FEATHER_DARK, FEATHER, BELLY, lo=-0.4, hi=0.5)
	beak = tube([(0, 1.58, 1.56), (0, 1.72, 1.52), (0, 1.86, 1.46)], [0.055, 0.04, 0.018], seg=8, n=4, col=BEAK)
	hook = spike((0, 1.84, 1.46), (0, 1.78, 1.36), 0.022, col=BEAK, seg=6)
	R.add([skull, beak, hook], "head")
	for sx in (1.0, -1.0):
		R.add(sphere(0.028, at=(sx * 0.10, 1.56, 1.66), col=EYE, seg=8, mat=eye_mat, scale=(0.75, 1.05, 0.85)), "head")
		R.add(limb((sx * 0.02, 1.52, 1.70), (sx * 0.13, 1.46, 1.74), 0.018, 0.026, col=FEATHER_DARK, seg=6), "head")
		R.add(spike((sx * 0.08, 1.40, 1.70), (sx * 0.12, 1.30, 1.86), 0.03, col=FEATHER, seg=5, flat=0.4), "head")
	# хохолок читается сверху
	R.add(spike((0, 1.42, 1.70), (0, 1.32, 1.92), 0.035, col=FEATHER, seg=5, flat=0.45), "head")
	R.add(spike((0, 1.46, 1.68), (0.06, 1.36, 1.86), 0.025, col=FEATHER_DARK, seg=5, flat=0.4), "head")
	jaw = tube([(0, 1.50, 1.50), (0, 1.64, 1.46), (0, 1.74, 1.43)], [0.04, 0.03, 0.012], seg=8, n=3, col=BEAK)
	R.add(jaw, "jaw")

	# ----- хвост, загнут к боку, чтобы туша влезала в чашу -----
	t0, t1 = Vector((0, -0.78, 1.05)), Vector((0.10, -1.16, 1.02))
	t2, t3 = Vector((0.30, -1.38, 1.14)), Vector((0.46, -1.18, 1.34))
	for pts, bone, r0, r1 in (
		([t0, t1], "tail1", 0.07, 0.055),
		([t1, t2], "tail2", 0.055, 0.04),
		([t2, t3], "tail3", 0.04, 0.025),
	):
		seg = tube(pts, [r0, r1], seg=8, col=FUR, cap0=False)
		countershade(seg, FUR_DARK, FUR, BELLY)
		R.add(seg, bone)
	R.add(sphere(0.07, at=t3 + Vector((0.02, 0.02, 0.04)), col=FUR_DARK, seg=8, scale=(1.0, 1.1, 0.8)), "tail3")
	for d in ((0.04, 0.08, 0.08), (-0.02, 0.02, 0.10), (0.06, -0.02, 0.06)):
		R.add(tuft(t3, d, 0.14, 0.04, FUR_DARK, seg=5), "tail3")

	# ----- лапы: спереди птичьи, сзади львиные -----
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		hip = Vector((sx * 0.26, 0.58, 0.98))
		knee = Vector((sx * 0.32, 0.78, 0.50))
		ankle = Vector((sx * 0.34, 0.92, 0.10))
		upper = tube([hip, knee], [0.11, 0.065], seg=8, col=FEATHER, cap1=False)
		countershade(upper, FEATHER_DARK, FEATHER, FEATHER)
		R.add([sphere(0.10, at=hip, col=FEATHER, seg=8, scale=(1.0, 1.2, 0.9)), upper], "leg_f" + s)
		lower = tube([knee, ankle], [0.062, 0.04], seg=8, col=SCALE, cap0=False)
		R.add([sphere(0.055, at=knee, col=SCALE, seg=8), lower], "shin_f" + s)
		for dx, dy in ((-0.06, 0.12), (0.0, 0.16), (0.06, 0.12)):
			base = ankle + Vector((dx, 0.02, -0.01))
			tip = ankle + Vector((dx * 1.15, dy, -0.075))
			R.add(spike(base, tip, 0.018, col=TALON, seg=5), "shin_f" + s)
		R.add(spike(ankle + Vector((0, -0.02, 0.01)), ankle + Vector((0, -0.12, -0.04)), 0.016, col=TALON, seg=5), "shin_f" + s)

		hip = Vector((sx * 0.22, -0.50, 1.02))
		knee = Vector((sx * 0.36, -0.16, 0.55))
		hock = Vector((sx * 0.30, -0.55, 0.32))
		paw = Vector((sx * 0.30, -0.76, 0.07))
		haunch = sphere(1.0, at=(sx * 0.20, -0.48, 1.02), scale=(0.16, 0.26, 0.24), seg=10, col=FUR)
		countershade(haunch, FUR_DARK, FUR, FUR)
		thigh = tube([hip, knee], [0.13, 0.07], seg=8, col=FUR, cap1=False)
		countershade(thigh, FUR_DARK, FUR, BELLY)
		R.add([haunch, thigh], "leg_b" + s)
		shank = tube([knee, hock, paw], [0.07, 0.05, 0.045], seg=8, n=4, col=FUR, cap0=False)
		tint(shank, lambda co, n: FUR_DARK if co.z < 0.28 else None)
		R.add([sphere(0.06, at=knee, col=FUR, seg=8), shank, sphere(1.0, at=paw, scale=(0.08, 0.11, 0.045), seg=8, col=PAD)], "shin_b" + s)
		for dx in (-0.045, 0.0, 0.045):
			R.add(spike(paw + Vector((dx, 0.06, 0.02)), paw + Vector((dx * 1.2, 0.14, 0.005)), 0.016, col=TALON, seg=4), "shin_b" + s)

	# ----- крылья -----
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		a, b, c = "wing_a" + s, "wing_b" + s, "wing_c" + s
		ribs = [
			(mx(S, sx), mx(HP, sx), {"body": 1.0}, {"body": 1.0}),
			(mx(EL, sx), mx(TE, sx), {a: 0.55, b: 0.45}, {a: 1.0}),
			(mx(W, sx), mx(F3, sx), {b: 0.45, c: 0.55}, {c: 1.0}),
			(mx(W, sx), mx(F2, sx), {c: 1.0}, {c: 1.0}),
			(mx(W, sx), mx(F1, sx), {c: 1.0}, {c: 1.0}),
		]
		membrane(R, ribs, [(0, 1, a), (1, 2, b), (2, 3, c), (3, 4, c)], WING, WING_EDGE, WING_UNDER, lead_col=FUR_DARK, nsub=4, nv=4, scallop=0.1, billow=0.03, thick=0.014)
		# Наплечник на сбруе, не на плоти: крыло из него выходит, а проверка сквозь тушу его не считает.
		R.add(sphere(1.0, at=(sx * 0.16, 0.18, 1.42), scale=(0.36, 0.28, 0.16), seg=10, col=FUR), "tack")
		R.add(sphere(0.07, at=mx(S, sx), col=FUR, seg=8), a)
		R.add(tube([mx(S, sx), mx(EL, sx)], [0.055, 0.042], seg=7, col=FUR), a)
		R.add(tube([mx(EL, sx), mx(W, sx)], [0.05, 0.038], seg=7, col=FUR), b)
		R.add(sphere(0.055, at=mx(EL, sx), col=FUR_DARK, seg=7), b)
		R.add(sphere(0.048, at=mx(W, sx), col=FUR_DARK, seg=7), c)
		up = Vector((0, 0, 0.02))
		R.add(tube([mx(W, sx) + up, mx(F1, sx) + up], [0.032, 0.012], seg=5, col=FUR_DARK), c)
		R.add(tube([mx(W, sx) + up, mx(F2, sx) + up], [0.028, 0.01], seg=5, col=FUR_DARK), c)
		R.add(tube([mx(W, sx) + up, mx(F3, sx) + up], [0.026, 0.01], seg=5, col=FUR_DARK), c)
		R.add(spike(mx(W, sx), mx(W, sx) + Vector((sx * 0.02, 0.16, 0.08)), 0.028, col=TALON, seg=5), c)
		for p, length in ((F1, 0.26), (F2, 0.22), (F3, 0.20)):
			base = mx(p, sx)
			tip = base + Vector((sx * 0.03, -length, -0.03))
			R.add(spike(base + up, tip, 0.028, col=WING_EDGE, seg=4, flat=0.2), c)

	# ----- седло и попона: наши цвета, всадник сидит на них, а не в туше -----
	blanket = sphere(1.0, at=(0, 0.20, 1.50), scale=(0.46, 0.50, 0.055), seg=12, col=BLUE)
	edge = sphere(1.0, at=(0, 0.20, 1.485), scale=(0.52, 0.56, 0.035), seg=12, col=GOLD, mat=METAL())
	saddle = sphere(1.0, at=(0, 0.28, 1.545), scale=(0.28, 0.34, 0.07), seg=12, col=P.leather)
	pommel = sphere(0.06, at=(0, 0.52, 1.56), col=GOLD, seg=8, mat=METAL(), scale=(1.0, 0.8, 0.7))
	R.add([edge, blanket, saddle, pommel], "tack")

	# ----- всадник -----
	R.add(sphere(1.0, at=J["hip"], scale=(0.15, 0.12, 0.11), seg=10, col=P.leather), "ride")
	torso = limb(J["waist"], J["chest"], 0.13, 0.15, col=BLUE, seg=10)
	R.add(torso, "ride_spine")
	R.add(box((0.16, 0.04, 0.045), at=J["waist"] + Vector((0, 0.12, 0.0)), col=GOLD, bevel=0.0, mat=METAL()), "ride")
	# плащ на спине: сверху синее пятно с золотым крестом
	cape_at = Vector((0, 0.36, 1.96))
	R.add(box((0.46, 0.20, 0.04), at=cape_at, col=BLUE, bevel=0.006), "ride_spine")
	R.add(box((0.05, 0.15, 0.018), at=cape_at + Vector((0, 0, 0.028)), col=GOLD, bevel=0.0, mat=METAL()), "ride_spine")
	R.add(box((0.18, 0.045, 0.018), at=cape_at + Vector((0, 0, 0.034)), col=GOLD, bevel=0.0, mat=METAL()), "ride_spine")
	# крест на груди — спереди
	R.add(box((0.04, 0.016, 0.12), at=(0, 0.64, 1.88), col=GOLD, bevel=0.0, mat=METAL()), "ride_spine")
	R.add(box((0.12, 0.016, 0.04), at=(0, 0.64, 1.90), col=GOLD, bevel=0.0, mat=METAL()), "ride_spine")
	R.add(sphere(0.115, at=J["head"], col=P.skin, seg=12, scale=(0.96, 1.0, 1.04)), "ride_head")
	helm = lathe(
		[(0.12, 0.02), (0.125, 0.06), (0.08, 0.12), (0.0, 0.16)],
		at=J["head"], col=STEEL, seg=12, mat=METAL(), smooth=180, cap=False)
	R.add(helm, "ride_head")
	R.add(box((0.16, 0.025, 0.02), at=J["head"] + Vector((0, 0.10, 0.03)), col=GOLD, bevel=0.0, mat=METAL()), "ride_head")
	R.add(spike(J["head"] + Vector((0, -0.02, 0.12)), J["head"] + Vector((0, -0.06, 0.28)), 0.028, col=BLUE, seg=5, flat=0.45), "ride_head")
	for sx in (1.0, -1.0):
		R.add(sphere(0.016, at=J["head"] + Vector((sx * 0.045, 0.10, 0.0)), col=P.black, seg=6), "ride_head")
	for s in ("r", "l"):
		R.add(limb(J["shoulder_" + s], J["elbow_" + s], 0.055, 0.045, col=BLUE, seg=8), "ride_arm_" + s)
		R.add(sphere(0.055, at=J["shoulder_" + s], col=STEEL, seg=8, scale=(1.15, 0.9, 0.7), mat=METAL()), "ride_arm_" + s)
		R.add(limb(J["elbow_" + s], J["hand_" + s], 0.042, 0.034, col=BLUE, seg=8), "ride_fore_" + s)
		R.add(sphere(0.04, at=J["hand_" + s], col=P.leather, seg=8), "ride_fore_" + s)
		R.add(limb(J["thigh_" + s], J["knee_" + s], 0.07, 0.05, col=P.leather, seg=8), "ride_thigh_" + s)
		R.add(limb(J["knee_" + s], J["foot_" + s], 0.048, 0.038, col=BLUE_DARK, seg=8), "ride_shin_" + s)
		R.add(sphere(1.0, at=J["foot_" + s] + Vector((0, 0.03, -0.02)), scale=(0.05, 0.09, 0.04), seg=8, col=P.leather_dark), "ride_shin_" + s)
	# короткое копьё сбоку от шеи: наконечник правее клюва
	hand = J["hand_r"]
	R.add(limb(hand, hand + Vector((0.12, 0.70, -0.02)), 0.016, 0.014, col=P.wood, seg=6), "ride_fore_r")
	R.add(spike(hand + Vector((0.12, 0.62, -0.02)), hand + Vector((0.16, 0.92, 0.0)), 0.028, col=STEEL, seg=6, mat=METAL()), "ride_fore_r")

	R.build()
	anims(R)
	size(R)
	clips = {}
	for action, frames in (("idle", (0, 8, 15)), ("walk", (0, 5, 10, 15)), ("attack", (8, HIT, 16)), ("death", (40,))):
		check(R, action, frames)
		pose_size(R, action, frames[0] if action != "attack" else HIT)
		if action in ("idle", "walk", "attack"):
			clips[action] = clip(R, action, frames)
	print("HIT griffin attack frame %d" % HIT)
	if show:
		shots(R, [
			("idle_top", dict(yaw=18, pitch=70, action="idle", frame=8)),
			("idle_side", dict(yaw=90, pitch=8, action="idle", frame=8)),
			("idle_front", dict(yaw=28, pitch=16, action="idle", frame=8)),
			("attack", dict(yaw=72, pitch=14, action="attack", frame=HIT)),
			("walk", dict(yaw=58, pitch=22, action="walk", frame=5)),
			("death", dict(yaw=40, pitch=28, action="death", frame=40)),
		])
	export("griffin", R.ob)
	return clips


def coat(ob):
	"""Спина темнее, брюхо светлее; грудь к шее белеет — орлиная половина."""

	def fn(co, n):
		top, side, belly = FUR_DARK, FUR, BELLY
		if co.y > 0.70:
			k = smoothstep(0.70, 1.02, co.y)
			top = mix(FUR_DARK, FEATHER_DARK, k)
			side = mix(FUR, FEATHER, k)
			belly = mix(BELLY, FEATHER, k)
		if n.z >= 0.45:
			return top
		if n.z <= -0.35:
			return belly
		if n.z > 0.0:
			return mix(side, top, n.z / 0.45)
		return mix(side, belly, n.z / -0.35)

	return tint(ob, fn)


def flap_keys(keys, n, amp, mean, fold, twist=0.0, sweep=0.0):
	"""Взмах не опускает корень крыла в тушу: средний угол положительный, амплитуда умеренная."""
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		def fa(t, sx=sx):
			return wing(sx, mean + amp * wave(t), sweep + 5.0 * wave(t, phase=0.25), twist * wave(t, phase=0.2))

		def fb(t, sx=sx):
			rising = max(0.0, wave(t, phase=0.12))
			return wing(sx, mean * 0.35 + amp * 0.6 * wave(t, phase=-0.12), fold * rising)

		def fc(t, sx=sx):
			rising = max(0.0, wave(t, phase=0.05))
			return wing(sx, mean * 0.2 + amp * 0.7 * wave(t, phase=-0.22), fold * 0.85 * rising)

		keys["wing_a" + s] = sample(n, fa)
		keys["wing_b" + s] = sample(n, fb)
		keys["wing_c" + s] = sample(n, fc)
	return keys


def anims(R):
	# ----- idle: сидит, крылья полураскрыты -----
	n = 30
	keys = {
		"body": sample(n, lambda t: X(1.6 * wave(t, phase=0.2))),
		"body.loc": sample(n, lambda t: (0, 0, 0.012 * wave(t, phase=-0.4))),
		"chest": sample(n, lambda t: X(1.2 * wave(t, phase=0.35))),
		"neck1": sample(n, lambda t: (-4 + 2 * wave(t, phase=0.2), 0, 6 * wave(t, phase=0.1))),
		"neck2": sample(n, lambda t: (-3 + 2 * wave(t, phase=0.3), 0, 4 * wave(t))),
		"head": sample(n, lambda t: (-2 + 2 * wave(t, phase=0.15), 0, 7 * wave(t, phase=0.4))),
		"jaw": sample(n, lambda t: X(4)),
		"tail1": sample(n, lambda t: (8, 0, 8 * wave(t))),
		"tail2": sample(n, lambda t: (10, 0, 10 * wave(t, phase=-0.15))),
		"tail3": sample(n, lambda t: (8, 0, 12 * wave(t, phase=-0.3))),
		"ride_spine": sample(n, lambda t: X(-6 + 1.5 * wave(t))),
		"ride_head": sample(n, lambda t: (-8 + 2 * wave(t, phase=0.2), 0, 6 * wave(t, phase=0.15))),
	}
	for s, ph in (("r", 0.0), ("l", 0.5)):
		keys["leg_f" + s] = sample(n, lambda t, ph=ph: X(2 * wave(t, phase=ph)))
		keys["shin_f" + s] = sample(n, lambda t, ph=ph: X(1.5 * wave(t, phase=ph)))
		keys["leg_b" + s] = sample(n, lambda t, ph=ph: X(1.5 * wave(t, phase=ph + 0.2)))
		keys["shin_b" + s] = sample(n, lambda t, ph=ph: X(1.2 * wave(t, phase=ph + 0.2)))
	R.action("idle", n, flap_keys(keys, n, 7.0, 8.0, 8.0, twist=4.0, sweep=10.0))

	# ----- walk: полёт -----
	n = 20
	keys = {
		"body": sample(n, lambda t: X(-3 + 2.0 * wave(t, phase=0.25))),
		"body.loc": sample(n, lambda t: (0, 0, 0.18 + 0.04 * wave(t, phase=-0.5))),
		"chest": sample(n, lambda t: X(-2 + 2 * wave(t, phase=0.4))),
		"neck1": sample(n, lambda t: X(-6 + 2 * wave(t, phase=0.3))),
		"neck2": sample(n, lambda t: X(-4 + 2 * wave(t, phase=0.35))),
		"head": sample(n, lambda t: X(-2 + 2 * wave(t, phase=0.2))),
		"jaw": sample(n, lambda t: X(6)),
		"tail1": sample(n, lambda t: X(6 + 4 * wave(t, phase=-0.1))),
		"tail2": sample(n, lambda t: X(8 + 5 * wave(t, phase=-0.25))),
		"tail3": sample(n, lambda t: X(6 + 6 * wave(t, phase=-0.4))),
		"ride_spine": sample(n, lambda t: X(-14 + 2 * wave(t))),
		"ride_head": sample(n, lambda t: X(-6)),
		"ride_arm_r": sample(n, lambda t: X(4)),
		"ride_arm_l": sample(n, lambda t: X(4)),
	}
	for s, ph in (("r", 0.0), ("l", 0.45)):
		keys["leg_f" + s] = sample(n, lambda t, ph=ph: X(-62 + 8 * wave(t, phase=ph)))
		keys["shin_f" + s] = sample(n, lambda t, ph=ph: X(48 + 4 * wave(t, phase=ph)))
		keys["leg_b" + s] = sample(n, lambda t, ph=ph: X(34 + 4 * wave(t, phase=ph)))
		keys["shin_b" + s] = sample(n, lambda t, ph=ph: X(-36 + 3 * wave(t, phase=ph)))
	R.action("walk", n, flap_keys(keys, n, 12.0, 16.0, 6.0, twist=4.0, sweep=2.0))

	# ----- атака: замах и пике, удар на HIT -----
	n = 24
	keys = {
		"body": [(0, X(-4)), (8, X(4)), (HIT, X(-8)), (16, X(-5)), (24, X(-4))],
		"body.loc": [(0, (0, 0, 0.08)), (8, (0, -0.04, 0.16)), (HIT, (0, 0.16, 0.12)), (16, (0, 0.08, 0.10)), (24, (0, 0, 0.08))],
		"chest": [(0, X(-2)), (8, X(6)), (HIT, X(-6)), (16, X(-4)), (24, X(-2))],
		"neck1": [(0, X(-4)), (8, X(8)), (HIT, X(-14)), (16, X(-8)), (24, X(-4))],
		"neck2": [(0, X(-2)), (8, X(6)), (HIT, X(-10)), (16, X(-6)), (24, X(-2))],
		"head": [(0, X(-2)), (8, X(-4)), (HIT, X(-8)), (16, X(-4)), (24, X(-2))],
		"jaw": [(0, X(6)), (8, X(8)), (HIT, X(26)), (16, X(18)), (20, X(8)), (24, X(6))],
		"tail1": [(0, X(6)), (8, X(14)), (HIT, X(-8)), (24, X(6))],
		"tail2": [(0, X(8)), (8, X(16)), (HIT, X(-6)), (24, X(8))],
		"tail3": [(0, X(6)), (8, X(12)), (HIT, X(-4)), (24, X(6))],
		"ride_spine": [(0, X(-12)), (8, X(-6)), (HIT, X(-24)), (16, X(-16)), (24, X(-12))],
		"ride_head": [(0, X(-6)), (8, X(-4)), (HIT, X(-12)), (24, X(-6))],
		"leg_fr": [(0, X(-50)), (8, X(-20)), (HIT, X(32)), (16, X(8)), (24, X(-50))],
		"leg_fl": [(0, X(-50)), (8, X(-16)), (HIT, X(28)), (16, X(6)), (24, X(-50))],
		"shin_fr": [(0, X(40)), (8, X(36)), (HIT, X(-6)), (16, X(10)), (24, X(40))],
		"shin_fl": [(0, X(40)), (8, X(34)), (HIT, X(-4)), (16, X(12)), (24, X(40))],
		"leg_br": [(0, X(16)), (8, X(8)), (HIT, X(22)), (24, X(16))],
		"leg_bl": [(0, X(16)), (8, X(10)), (HIT, X(20)), (24, X(16))],
		"shin_br": [(0, X(-16)), (HIT, X(-8)), (24, X(-16))],
		"shin_bl": [(0, X(-16)), (HIT, X(-10)), (24, X(-16))],
	}
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		keys["wing_a" + s] = [(0, wing(sx, 10, 4)), (8, wing(sx, 22, 14)), (HIT, wing(sx, 16, 46)), (16, wing(sx, 12, 20)), (24, wing(sx, 10, 4))]
		keys["wing_b" + s] = [(0, wing(sx, 2, 0)), (8, wing(sx, 4, 10)), (HIT, wing(sx, -2, 22)), (16, wing(sx, 0, 8)), (24, wing(sx, 2, 0))]
		keys["wing_c" + s] = [(0, wing(sx, 0, 0)), (8, wing(sx, 4, 12)), (HIT, wing(sx, -4, 26)), (16, wing(sx, 2, 10)), (24, wing(sx, 0, 0))]
	R.action("attack", n, keys)

	# ----- смерть: крылья опускаются по бокам, шея и всадник обвисают -----
	keys = {
		"body": [(0, X(-4)), (14, X(8)), (28, X(12)), (40, X(12))],
		"body.loc": [(0, (0, 0, 0)), (14, (0, 0.04, 0.02)), (28, (0, 0, 0)), (40, (0, 0, 0))],
		"chest": [(0, X(0)), (14, X(6)), (28, X(4)), (40, X(4))],
		"neck1": [(0, X(-4)), (10, X(12)), (24, X(-28)), (40, X(-32))],
		"neck2": [(0, X(-3)), (10, X(10)), (24, X(-18)), (40, X(-20))],
		"head": [(0, X(-2)), (10, X(-6)), (24, X(-16)), (40, X(-18))],
		"jaw": [(0, X(4)), (10, X(20)), (24, X(24)), (40, X(22))],
		"tail1": [(0, X(8)), (16, X(-6)), (40, X(-10))],
		"tail2": [(0, X(10)), (20, X(-4)), (40, X(-6))],
		"tail3": [(0, X(8)), (24, X(4)), (40, X(2))],
		"ride_spine": [(0, X(-8)), (12, X(-4)), (26, (18, 0, 36)), (40, (22, 0, 42))],
		"ride_head": [(0, X(-6)), (12, X(4)), (26, (16, 0, 18)), (40, (18, 0, 22))],
		"ride_arm_r": [(0, X(0)), (20, X(24)), (40, X(30))],
		"ride_arm_l": [(0, X(0)), (20, X(18)), (40, X(22))],
		"ride_fore_r": [(0, X(0)), (20, X(16)), (40, X(20))],
		"ride_fore_l": [(0, X(0)), (20, X(12)), (40, X(16))],
		"leg_fr": [(0, X(0)), (16, X(10)), (40, X(16))],
		"leg_fl": [(0, X(0)), (16, X(-8)), (40, X(-12))],
		"shin_fr": [(0, X(0)), (16, X(18)), (40, X(24))],
		"shin_fl": [(0, X(0)), (16, X(-10)), (40, X(-8))],
		"leg_br": [(0, X(0)), (16, X(-12)), (40, X(-16))],
		"leg_bl": [(0, X(0)), (16, X(8)), (40, X(12))],
		"shin_br": [(0, X(0)), (16, X(10)), (40, X(14))],
		"shin_bl": [(0, X(0)), (16, X(-12)), (40, X(-10))],
	}
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		keys["wing_a" + s] = [(0, wing(sx, 8, 8)), (12, wing(sx, 18, 10)), (26, wing(sx, -70, 18)), (40, wing(sx, -70, 18))]
		keys["wing_b" + s] = [(0, wing(sx, 0, 0)), (26, wing(sx, 4, 6)), (40, wing(sx, 4, 6))]
		keys["wing_c" + s] = [(0, wing(sx, 0, 0)), (26, wing(sx, 2, 4)), (40, wing(sx, 2, 4))]
	R.action("death", 40, keys)


def pose_size(rig, action, frame):
	cos = posed(rig, action, frame)
	lo, hi = bounds(cos)
	print("POSE %s f%02d  span %.2f  length %.2f  height %.2f  z %.2f..%.2f" % (
		action, frame, hi.x - lo.x, hi.y - lo.y, hi.z - lo.z, lo.z, hi.z))
	return lo, hi


def _groups(ob):
	"""Имя кости с наибольшим весом у каждой вершины. Группы живут на объекте, не на сетке."""
	names = [g.name for g in ob.vertex_groups]
	out = []
	for v in ob.data.vertices:
		if not v.groups:
			out.append("")
		else:
			out.append(names[max(v.groups, key=lambda x: x.weight).group])
	return out


def clip(rig, action, frames):
	"""Крыло или всадник внутри туши: ближайшая грань плоти смотрит наружу, точка за ней."""
	groups = _groups(rig.mesh)
	worst = []
	for frame in frames:
		scene = bpy.context.scene
		ad = rig.ob.animation_data
		ad.action = bpy.data.actions[action]
		for tr in ad.nla_tracks:
			tr.mute = True
		scene.frame_set(frame)
		deps = bpy.context.evaluated_depsgraph_get()
		ev = rig.mesh.evaluated_get(deps)
		me = ev.to_mesh()
		mw = ev.matrix_world.copy()
		if len(me.vertices) != len(groups):
			print("CLIP %s f%02d  skip (verts %d != %d)" % (action, frame, len(me.vertices), len(groups)))
			ev.to_mesh_clear()
			ad.action = None
			for tr in ad.nla_tracks:
				tr.mute = False
			continue
		verts = [mw @ v.co for v in me.vertices]
		flesh, rider = [], []
		for poly in me.polygons:
			ids = tuple(poly.vertices)
			kinds = [groups[i] for i in ids]
			if all(k in SOLID for k in kinds):
				flesh.append(ids)
			elif all(k.startswith("ride") for k in kinds):
				rider.append(ids)
		queries_w = [i for i, g in enumerate(groups) if g.startswith("wing_")]
		queries_r = [i for i, g in enumerate(groups) if g.startswith("ride")]
		trees = []
		if flesh:
			trees.append(("flesh", BVHTree.FromPolygons(verts, flesh), queries_w + queries_r))
		if rider:
			trees.append(("rider", BVHTree.FromPolygons(verts, rider), queries_w))
		hits = []
		deep = {"wing": -9.0, "ride": -9.0}
		for label, tree, queries in trees:
			for i in queries:
				loc, normal, _idx, dist = tree.find_nearest(verts[i])
				if loc is None or dist > 0.2:
					continue
				depth = (loc - verts[i]).dot(normal)
				kind = "ride" if groups[i].startswith("ride") else "wing"
				if label == "flesh" and depth > deep[kind]:
					deep[kind] = depth
				if dist < 0.12 and depth > 0.025:
					hits.append((depth, dist, groups[i], label))
		hits.sort(reverse=True)
		shown = ", ".join("%s→%s %.3f" % (g, label, depth) for depth, dist, g, label in hits[:6]) or "clean"
		print("CLIP %s f%02d  %d  wing %.3f  ride %.3f  %s" % (action, frame, len(hits), deep["wing"], deep["ride"], shown))
		worst.append((action, frame, len(hits), hits[:4]))
		ev.to_mesh_clear()
		ad.action = None
		for tr in ad.nla_tracks:
			tr.mute = False
		for pb in rig.ob.pose.bones:
			pb.rotation_quaternion = (1, 0, 0, 0)
			pb.location = (0, 0, 0)
			pb.scale = (1, 1, 1)
	return worst


def build_nest(show):
	"""Чаша: плоский блин снизу, борта из сучьев, внутри место под тушу грифона."""
	reset()
	rng = random.Random(11)
	parts = []
	# Дно — плоский овал. Верхние сучья его не протыкают: все ветки выше z = 0.06.
	floor = cyl(1.0, 0.06, at=(0, 0, 0.03), col=TWIG_DARK, seg=28, bevel=0.0, smooth=25)
	move(floor, scale=(1.28, 1.72, 1.0))
	parts.append(floor)

	def stick(p0, p1, r, col):
		parts.append(limb(p0, p1, r, max(r * 0.62, 0.012), col=col, seg=5))

	def ring(z, rx, ry, n, r, col, phase=0.0):
		pts = []
		for i in range(n):
			a = phase + math.tau * i / n
			lift = 0.02 if i % 2 == 0 else -0.012
			pts.append(Vector((rx * math.cos(a), ry * math.sin(a), z + lift)))
		for a, b in zip(pts, pts[1:] + pts[:1]):
			stick(a, b, r, col)

	for i in range(14):
		a = math.tau * i / 14
		col = TWIG_LIGHT if i % 2 == 0 else TWIG
		stick((0.05 * math.cos(a), 0.05 * math.sin(a), 0.08), (1.05 * math.cos(a), 1.45 * math.sin(a), 0.09), 0.026, col)
	stick((-0.85, -0.15, 0.10), (0.9, 0.4, 0.095), 0.024, TWIG_DRY)
	stick((-0.35, 0.85, 0.09), (0.55, -0.95, 0.10), 0.022, TWIG)

	ring(0.22, 1.08, 1.50, 18, 0.036, TWIG_DARK)
	ring(0.46, 1.26, 1.72, 18, 0.038, TWIG)
	ring(0.70, 1.42, 1.92, 20, 0.04, TWIG_LIGHT, phase=0.09)

	ribs = []
	for i in range(18):
		a = math.tau * i / 18 + 0.05
		col = (TWIG, TWIG_DARK, TWIG_LIGHT, TWIG_DRY)[i % 4]
		p0 = Vector((0.98 * math.cos(a), 1.36 * math.sin(a), 0.09))
		p1 = Vector((1.50 * math.cos(a), 2.02 * math.sin(a), 0.78))
		p1.x += rng.uniform(-0.05, 0.05)
		p1.y += rng.uniform(-0.05, 0.05)
		stick(p0, p1, 0.03 + rng.uniform(0, 0.01), col)
		ribs.append((p0, p1))
	for i, (p0, p1) in enumerate(ribs):
		q0, q1 = ribs[(i + 1) % len(ribs)]
		stick(p0.lerp(p1, 0.45), q0.lerp(q1, 0.62), 0.02, TWIG if i % 2 == 0 else TWIG_DARK)

	for i in range(10):
		a = rng.uniform(0, math.tau)
		base = Vector((1.36 * math.cos(a), 1.86 * math.sin(a), 0.62))
		tip = base + Vector((math.cos(a) * rng.uniform(0.16, 0.36), math.sin(a) * rng.uniform(0.16, 0.38), rng.uniform(0.04, 0.18)))
		stick(base, tip, rng.uniform(0.016, 0.028), TWIG_DRY if i % 2 == 0 else TWIG_LIGHT)

	ob = join(parts, "griffin_nest")
	vs = [v.co for v in ob.data.vertices]
	lo, hi = bounds(vs)
	print("NEST size %.2f x %.2f x %.2f  z %.2f..%.2f  tris %d" % (
		hi.x - lo.x, hi.y - lo.y, hi.z - lo.z, lo.z, hi.z, tris(ob)))
	print("NEST bowl floor 2.56 x 3.44  rim 3.00 x 4.04  depth 0.75")
	if show:
		preview("griffin_nest_top", [ob], yaw=16, pitch=68)
		preview("griffin_nest_side", [ob], yaw=90, pitch=12)
	export("griffin_nest", ob)


ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SHOW = "preview" in ARGS
build_griffin(SHOW)
build_nest(SHOW)
