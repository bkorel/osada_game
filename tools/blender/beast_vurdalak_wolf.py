"""Волк вурдалака: крупнее лесного, бочка вместо поджарого корпуса, короткий хвост и уши.

Шерсть серо-бурая, глаза янтарные. Это не перекрас лютоволка: другие размеры и морда.
Подъёма из земли нет.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from beastkit import *  # noqa: E402,F401,F403

FUR = "#6e5e4c"
DARK = "#3a3228"
LIGHT = "#b3a48e"
RUFF = "#4a3c30"
EYE = "#e2a04a"
GUM = "#6a3030"


def build(show):
	reset()
	R = Rig("vurdalak_wolf")
	eye_mat = glow("vurdalak_wolf_eye", EYE, 3.4)

	R.bone("root", (0, 0, 0), (0, 0, 0.3))
	R.bone("body", (0, -0.55, 0.86), (0, 0.05, 0.9), "root")
	R.bone("chest", (0, 0.05, 0.9), (0, 0.62, 0.96), "body")
	R.bone("neck", (0, 0.66, 1.02), (0, 0.92, 1.16), "chest")
	R.bone("head", (0, 0.92, 1.16), (0, 1.28, 1.1), "neck")
	R.bone("jaw", (0, 1.05, 1.02), (0, 1.32, 0.92), "head")
	R.bone("tail1", (0, -1.05, 0.9), (0, -1.35, 0.78), "body")
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		R.bone("leg_f" + s, (sx * 0.24, 0.42, 0.78), (sx * 0.26, 0.5, 0.42), "chest")
		R.bone("shin_f" + s, (sx * 0.26, 0.5, 0.42), (sx * 0.24, 0.58, 0.06), "leg_f" + s)
		R.bone("leg_b" + s, (sx * 0.22, -0.72, 0.78), (sx * 0.24, -0.48, 0.46), "body")
		R.bone("shin_b" + s, (sx * 0.24, -0.48, 0.46), (sx * 0.22, -0.78, 0.06), "leg_b" + s)

	torso = tube(
		[(0, 0.85, 0.98), (0, 0.55, 0.92), (0, 0.15, 0.86), (0, -0.25, 0.88), (0, -0.65, 0.86), (0, -1.05, 0.84)],
		[0.2, 0.34, 0.4, 0.36, 0.32, 0.2], seg=14, n=14, aspect=[0.95, 0.92, 0.9, 0.92, 0.95, 0.9])
	countershade(torso, DARK, FUR, LIGHT)

	def trunk_w(co):
		k = smoothstep(-0.15, 0.25, co.y)
		return {"chest": k, "body": 1.0 - k}

	skin(R, torso, trunk_w)

	neck = tube([(0, 0.62, 0.96), (0, 0.82, 1.1), (0, 1.0, 1.16)], [0.22, 0.18, 0.15], seg=12, n=5, aspect=1.05)
	countershade(neck, DARK, FUR, LIGHT)
	R.add(neck, "neck")
	skull = sphere(1.0, at=(0, 1.05, 1.16), scale=(0.2, 0.22, 0.16), seg=14, col=FUR)
	countershade(skull, DARK, FUR, LIGHT, hi=0.55)
	snout = tube([(0, 1.16, 1.1), (0, 1.38, 1.04), (0, 1.55, 1.0)], [0.13, 0.1, 0.07], seg=12, n=4, aspect=1.05)
	countershade(snout, FUR, FUR, LIGHT, lo=-0.15)
	R.add([skull, snout], "head")
	R.add(sphere(0.045, at=(0, 1.58, 1.02), col=P.black, seg=8, scale=(1.2, 0.85, 0.8)), "head")
	for sx in (1.0, -1.0):
		R.add(sphere(0.055, at=(sx * 0.11, 1.16, 1.26), col=EYE, seg=8, mat=eye_mat, scale=(0.85, 1.05, 0.8)), "head")
		R.add(limb((sx * 0.03, 1.2, 1.26), (sx * 0.16, 1.1, 1.28), 0.028, 0.032, col=DARK, seg=6), "head")
		ear = lathe([(0.055, 0.0), (0.04, 0.04), (0.0, 0.09)], col=DARK, seg=6, smooth=180, scale=(1.0, 0.55, 1.0))
		aim(ear, (sx * 0.1, 1.0, 1.22), (sx * 0.12, 0.96, 1.34))
		R.add(ear, "head")
		R.add(spike((sx * 0.055, 1.4, 1.0), (sx * 0.06, 1.42, 0.9), 0.022, col=P.white, seg=5), "head")
		R.add(tuft((sx * 0.14, 0.95, 1.08), (sx * 0.6, -0.4, -0.2), 0.12, 0.04, RUFF), "neck")

	jaw = tube([(0, 1.08, 1.0), (0, 1.28, 0.94), (0, 1.46, 0.92)], [0.08, 0.06, 0.04], seg=10, n=4, aspect=1.2, col=LIGHT)
	R.add(jaw, "jaw")
	R.add(sphere(1.0, at=(0, 1.22, 0.98), col=GUM, seg=6, scale=(0.05, 0.12, 0.02)), "jaw")
	for sx in (1.0, -1.0):
		R.add(spike((sx * 0.04, 1.36, 0.94), (sx * 0.042, 1.38, 1.02), 0.016, col=P.white, seg=5), "jaw")

	tail = tube([(0, -1.0, 0.9), (0, -1.22, 0.82), (0, -1.42, 0.74)], [0.09, 0.07, 0.03], seg=10, n=4, col=DARK)
	R.add(tail, "tail1")

	def claws(x, y, bone):
		for dx in (-0.05, 0.0, 0.05):
			R.add(spike((x + dx, y + 0.06, 0.04), (x + dx * 1.2, y + 0.14, 0.015), 0.02, col="#1a1612", seg=4), bone)

	for sx, s in ((1.0, "r"), (-1.0, "l")):
		x = sx * 0.24
		upper = tube([(x, 0.42, 0.74), (x, 0.5, 0.42)], [0.13, 0.08], seg=10, col=FUR, up=(0, 1, 0), aspect=0.9)
		countershade(upper, DARK, FUR, FUR)
		R.add(upper, "leg_f" + s)
		R.add(sphere(0.1, at=(x, 0.42, 0.74), col=DARK, seg=8), "leg_f" + s)
		lower = tube([(x, 0.5, 0.42), (x, 0.56, 0.08)], [0.08, 0.06], seg=10, col=FUR, up=(0, 1, 0))
		paw = sphere(1.0, at=(x, 0.6, 0.06), scale=(0.09, 0.13, 0.06), seg=10, col=DARK)
		R.add([lower, paw], "shin_f" + s)
		claws(x, 0.62, "shin_f" + s)
		thigh = tube([(sx * 0.22, -0.72, 0.74), (x, -0.48, 0.46)], [0.16, 0.09], seg=10, col=FUR, up=(0, 1, 0), aspect=0.85)
		countershade(thigh, DARK, FUR, FUR)
		R.add(thigh, "leg_b" + s)
		shank = tube([(x, -0.48, 0.46), (x, -0.72, 0.28), (x, -0.66, 0.08)], [0.09, 0.06, 0.055], seg=10, n=4, col=FUR, up=(0, 1, 0))
		paw = sphere(1.0, at=(x, -0.6, 0.06), scale=(0.09, 0.13, 0.06), seg=10, col=DARK)
		R.add([shank, paw], "shin_b" + s)
		claws(x, -0.55, "shin_b" + s)

	R.build()
	anims(R)
	size(R)
	check(R, "idle", (0, 20))
	check(R, "walk", (0, 6, 12))
	check(R, "attack", (4, 8))
	check(R, "death", (24,))
	if show:
		shots(R, [
			("front", dict(yaw=32, pitch=16, action="idle", frame=0)),
			("side", dict(yaw=90, pitch=8, action="idle", frame=0)),
			("top", dict(yaw=20, pitch=58, zoom=0.55, action="idle", frame=0)),
			("attack", dict(yaw=55, pitch=14, action="attack", frame=8)),
			("death", dict(yaw=40, pitch=28, action="death", frame=24)),
		])
	print("VURDALAK_WOLF bite f8/16, no rise")
	return export("vurdalak_wolf", R.ob)


def anims(R):
	X = lambda v: (v, 0.0, 0.0)  # noqa: E731
	n = 40
	R.action("idle", n, {
		"chest": sample(n, lambda t: X(1.2 * wave(t)), step=4),
		"neck": sample(n, lambda t: (-6 + 2 * wave(t, phase=0.2), 0, 5 * wave(t)), step=4),
		"head": sample(n, lambda t: (-4 + 2 * wave(t, phase=0.3), 0, 4 * wave(t, phase=0.1)), step=4),
		"jaw": sample(n, lambda t: X(-6 - 3 * wave(t, phase=0.4)), step=4),
		"tail1": sample(n, lambda t: (0, 0, 8 * wave(t)), step=4),
	})
	n = 16
	R.action("walk", n, {
		"body": sample(n, lambda t: X(4 * wave(t, phase=0.1))),
		"body.loc": [(0, (0, 0, 0.1)), (n, (0, 0, 0.1))],
		"chest": sample(n, lambda t: X(3 * wave(t, phase=0.2))),
		"neck": sample(n, lambda t: X(-8 + 3 * wave(t))),
		"head": sample(n, lambda t: X(-4 + 2 * wave(t, phase=0.15))),
		"jaw": [(0, X(-8)), (n, X(-8))],
		"tail1": sample(n, lambda t: X(-10 + 6 * wave(t))),
		"leg_fr": sample(n, lambda t: X(16 * wave(t))),
		"leg_fl": sample(n, lambda t: X(16 * wave(t, phase=0.5))),
		"leg_br": sample(n, lambda t: X(14 * wave(t, phase=0.5))),
		"leg_bl": sample(n, lambda t: X(14 * wave(t))),
		"shin_fr": sample(n, lambda t: X(-6 - 8 * max(0.0, wave(t, phase=0.15)))),
		"shin_fl": sample(n, lambda t: X(-6 - 8 * max(0.0, wave(t, phase=0.65)))),
		"shin_br": sample(n, lambda t: X(-4 - 6 * max(0.0, wave(t, phase=0.65)))),
		"shin_bl": sample(n, lambda t: X(-4 - 6 * max(0.0, wave(t, phase=0.15)))),
	})
	R.action("attack", 16, {
		"body.loc": [(0, (0, 0, 0.02)), (4, (0, -0.08, 0.06)), (8, (0, 0.28, 0.06)), (16, (0, 0, 0.02))],
		"chest": [(0, X(0)), (4, X(8)), (8, X(-6)), (16, X(0))],
		"neck": [(0, X(-6)), (4, X(12)), (8, X(-24)), (12, X(-10)), (16, X(-6))],
		"head": [(0, X(-4)), (4, X(8)), (8, X(-8)), (16, X(-4))],
		"jaw": [(0, X(-8)), (4, X(-40)), (8, X(4)), (12, X(-10)), (16, X(-8))],
		"tail1": [(0, X(0)), (8, X(-16)), (16, X(0))],
		"leg_fr": [(0, X(0)), (4, X(20)), (8, X(36)), (16, X(0))],
		"leg_fl": [(0, X(0)), (4, X(16)), (8, X(30)), (16, X(0))],
		"shin_fr": [(0, X(-10)), (8, X(-8)), (16, X(-10))],
		"shin_fl": [(0, X(-10)), (8, X(-12)), (16, X(-10))],
		"leg_br": [(0, X(0)), (8, X(-18)), (16, X(0))],
		"leg_bl": [(0, X(0)), (8, X(-14)), (16, X(0))],
		"shin_br": [(0, X(-8)), (16, X(-8))],
		"shin_bl": [(0, X(-8)), (16, X(-8))],
	})
	R.action("death", 24, {
		"root": [(0, (0, 0, 0)), (8, (0, -40, 0)), (16, (0, -84, 0)), (24, (0, -88, 0))],
		"root.loc": [(0, (0, 0, 0)), (8, (0.1, 0, 0.12)), (16, (0.35, 0, 0.28)), (24, (0.38, 0, 0.3))],
		"neck": [(0, X(-6)), (10, X(8)), (24, (4, 0, -8))],
		"head": [(0, X(-4)), (10, X(-16)), (24, (2, 0, -6))],
		"jaw": [(0, X(-8)), (8, X(-36)), (24, X(-24))],
		"tail1": [(0, X(0)), (24, (0, 0, -10))],
		"leg_fr": [(0, X(0)), (24, (16, 0, 8))],
		"leg_fl": [(0, X(0)), (24, (-8, 0, -10))],
		"leg_br": [(0, X(0)), (24, (-10, 0, 8))],
		"leg_bl": [(0, X(0)), (24, (6, 0, -8))],
		"shin_fr": [(0, X(-10)), (24, X(-20))],
		"shin_fl": [(0, X(-10)), (24, X(-16))],
		"shin_br": [(0, X(-8)), (24, X(-6))],
		"shin_bl": [(0, X(-8)), (24, X(-14))],
	})


if __name__ == "__main__":
	build("preview" in sys.argv)
