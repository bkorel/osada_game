"""Мышь вампира: крупный нетопырь, не лесная мелочь.

Размах около 3.4 м, уши короткие, шерсть тёмно-бордовая. Полёт — idle и walk,
укус в воздухе — attack. Подъёма из земли нет: она и так в воздухе.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from beastkit import *  # noqa: E402,F401,F403

FUR = "#3a1520"
DARK = "#1c0c12"
BELLY = "#6a3040"
WING = "#4a1830"
WING_EDGE = "#2a0c16"
WING_UNDER = "#6e2840"
CLAW = "#e4dcc4"
EYE = "#c41828"

# правое крыло, кончик на x = 1.7 — размах 3.4 м. Хорда шире, чем у мелкой мыши.
S = (0.22, 0.06, 0.78)
EL = (0.7, -0.02, 0.86)
W = (1.15, 0.12, 0.8)
F1 = (1.7, 0.42, 0.74)
F2 = (1.5, -0.22, 0.66)
F3 = (1.15, -0.7, 0.58)
F4 = (0.72, -0.85, 0.52)
ANK = (0.16, -0.28, 0.58)
HP = (0.12, -0.42, 0.5)
HIP = (0.12, -0.06, 0.62)
FOOT = (0.16, -0.32, 0.42)


def mx(p, sx):
	return Vector((p[0] * sx, p[1], p[2]))


def wing(sx, flap, sweep=0.0, twist=0.0):
	return E(RZ(-sx * sweep), RY(-sx * flap), RX(-twist))


def vampire_bat():
	show = "preview" in sys.argv
	reset()
	R = Rig("vampire_bat")
	eye_mat = glow("vampire_bat_eye", EYE, 3.2)

	R.bone("root", (0, 0, 0), (0, 0, 0.2))
	R.bone("body", (0, -0.08, 0.7), (0, 0.16, 0.76), "root")
	R.bone("neck", (0, 0.16, 0.78), (0, 0.28, 0.8), "body")
	R.bone("head", (0, 0.28, 0.8), (0, 0.48, 0.76), "neck")
	R.bone("jaw", (0, 0.34, 0.72), (0, 0.5, 0.68), "head")
	R.bone("tail", (0, -0.22, 0.64), (0, -0.38, 0.58), "body")
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		R.bone("wing_a" + s, mx(S, sx), mx(EL, sx), "body")
		R.bone("wing_b" + s, mx(EL, sx), mx(W, sx), "wing_a" + s)
		R.bone("wing_c" + s, mx(W, sx), mx(F1, sx), "wing_b" + s)
		R.bone("leg_" + s, mx(HIP, sx), mx(ANK, sx), "body")
		R.bone("foot_" + s, mx(ANK, sx), mx(FOOT, sx), "leg_" + s)

	torso = tube(
		[(0, 0.18, 0.78), (0, 0.02, 0.72), (0, -0.14, 0.66), (0, -0.28, 0.6)],
		[0.11, 0.16, 0.14, 0.07], seg=12, n=6, aspect=1.15)
	countershade(torso, DARK, FUR, BELLY)
	R.add(torso, "body")
	neck = tube([(0, 0.14, 0.78), (0, 0.26, 0.8)], [0.08, 0.06], seg=10, col=FUR)
	countershade(neck, DARK, FUR, BELLY)
	R.add(neck, "neck")
	skull = sphere(1.0, at=(0, 0.34, 0.8), scale=(0.1, 0.12, 0.09), seg=12, col=FUR)
	countershade(skull, DARK, FUR, BELLY)
	snout = tube([(0, 0.4, 0.78), (0, 0.5, 0.74)], [0.05, 0.03], seg=8, col=FUR)
	R.add([skull, snout], "head")
	# Носовой листок — короткий вырост, не ухо.
	leaf = lathe([(0.012, 0.0), (0.02, 0.03), (0.0, 0.07)], col=DARK, seg=6, smooth=180)
	aim(leaf, (0, 0.46, 0.76), (0, 0.5, 0.86))
	R.add(leaf, "head")
	for sx in (1.0, -1.0):
		R.add(sphere(0.022, at=(sx * 0.055, 0.36, 0.86), col=EYE, seg=6, mat=eye_mat), "head")
		ear = lathe([(0.03, 0.0), (0.02, 0.03), (0.0, 0.07)], col=DARK, seg=6, smooth=180, scale=(1.0, 0.45, 1.0))
		aim(ear, (sx * 0.06, 0.3, 0.84), (sx * 0.07, 0.26, 0.94))
		R.add(ear, "head")
		R.add(spike((sx * 0.015, 0.46, 0.74), (sx * 0.016, 0.5, 0.7), 0.008, col=CLAW, seg=4), "head")
	jaw = tube([(0, 0.36, 0.72), (0, 0.48, 0.68)], [0.04, 0.02], seg=8, aspect=1.3, col=BELLY)
	R.add(jaw, "jaw")
	for sx in (1.0, -1.0):
		R.add(spike((sx * 0.012, 0.44, 0.7), (sx * 0.014, 0.48, 0.74), 0.006, col=CLAW, seg=4), "jaw")

	for sx, s in ((1.0, "r"), (-1.0, "l")):
		R.add(tube([mx(HIP, sx), mx(ANK, sx)], [0.035, 0.022], seg=6, col=FUR), "leg_" + s)
		R.add(tube([mx(ANK, sx), mx(FOOT, sx)], [0.02, 0.014], seg=6, col=DARK), "foot_" + s)
		R.add(sphere(0.02, at=mx(FOOT, sx), col=DARK, seg=6, scale=(1.2, 1.4, 0.7)), "foot_" + s)

	for sx, s in ((1.0, "r"), (-1.0, "l")):
		a, b, c = "wing_a" + s, "wing_b" + s, "wing_c" + s
		ribs = [
			(mx(S, sx), mx(HP, sx), {"body": 1.0}, {"body": 1.0}),
			(mx(EL, sx), mx(ANK, sx), {a: 0.5, b: 0.5}, {a: 1.0}),
			(mx(W, sx), mx(F4, sx), {b: 0.4, c: 0.6}, {c: 1.0}),
			(mx(W, sx), mx(F3, sx), {c: 1.0}, {c: 1.0}),
			(mx(W, sx), mx(F2, sx), {c: 1.0}, {c: 1.0}),
			(mx(W, sx), mx(F1, sx), {c: 1.0}, {c: 1.0}),
		]
		membrane(R, ribs, [(0, 1, a), (1, 2, b), (2, 3, c), (3, 4, c), (4, 5, c)],
			WING, WING_EDGE, WING_UNDER, lead_col=DARK, nsub=4, nv=3, scallop=0.1, billow=0.02, thick=0.008)
		R.add(tube([mx(S, sx), mx(EL, sx)], [0.04, 0.028], seg=6, col=FUR), a)
		R.add(tube([mx(EL, sx), mx(W, sx)], [0.026, 0.016], seg=6, col=FUR), b)
		R.add(sphere(0.03, at=mx(EL, sx), col=DARK, seg=6), b)
		R.add(sphere(0.024, at=mx(W, sx), col=DARK, seg=6), c)
		for tip, rad in ((F1, 0.014), (F2, 0.012), (F3, 0.01), (F4, 0.009)):
			R.add(tube([mx(W, sx), mx(tip, sx)], [rad, 0.004], seg=5, col=DARK), c)

	R.build()
	anims(R)
	size(R)
	check(R, "idle", (0, 10))
	check(R, "walk", (0, 6))
	check(R, "attack", (3, 7))
	check(R, "death", (28,))
	if show:
		shots(R, [
			("front", dict(yaw=28, pitch=18, action="idle", frame=0)),
			("top", dict(yaw=16, pitch=68, zoom=0.5, action="idle", frame=0)),
			("attack", dict(yaw=60, pitch=16, action="attack", frame=7)),
			("death", dict(yaw=40, pitch=24, action="death", frame=28)),
		])
	print("VAMPIRE_BAT bite f7/16, wingspan ~3.4 m, no rise")
	return export("vampire_bat", R.ob)


def flap_keys(keys, n, amp, mean, fold):
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		keys["wing_a" + s] = sample(n, lambda t, sx=sx: wing(sx, mean + amp * wave(t), 4 * wave(t, phase=0.2)))
		keys["wing_b" + s] = sample(n, lambda t, sx=sx: wing(sx, -2 + amp * 0.4 * wave(t, phase=-0.1), fold * 0.3 * max(0.0, wave(t))))
		keys["wing_c" + s] = sample(n, lambda t, sx=sx: wing(sx, -2 + amp * 0.45 * wave(t, phase=-0.2), fold * 0.4 * max(0.0, wave(t))))
	return keys


def anims(R):
	X = lambda v: (v, 0.0, 0.0)  # noqa: E731
	n = 32
	keys = {
		"body": sample(n, lambda t: X(6 + 3 * wave(t, phase=0.3))),
		"body.loc": sample(n, lambda t: (0, 0, 0.04 * wave(t, phase=-0.4))),
		"neck": sample(n, lambda t: X(-4 + 2 * wave(t))),
		"head": sample(n, lambda t: X(-2 + 2 * wave(t, phase=0.2))),
		"jaw": sample(n, lambda t: X(-8)),
		"tail": sample(n, lambda t: (0, 0, 8 * wave(t))),
	}
	for s in ("r", "l"):
		keys["leg_" + s] = sample(n, lambda t: X(4 * wave(t)))
		keys["foot_" + s] = sample(n, lambda t: X(-8))
	R.action("idle", n, flap_keys(keys, n, 26.0, 8.0, 10.0))

	n = 18
	keys = {
		"body": sample(n, lambda t: X(-12 + 3 * wave(t))),
		"body.loc": sample(n, lambda t: (0, 0, 0.03 * wave(t, phase=-0.3))),
		"neck": sample(n, lambda t: X(8 + 2 * wave(t))),
		"head": sample(n, lambda t: X(6)),
		"jaw": [(0, X(-8)), (n, X(-8))],
		"tail": sample(n, lambda t: X(4 * wave(t))),
	}
	for s in ("r", "l"):
		keys["leg_" + s] = [(0, X(0)), (n, X(0))]
		keys["foot_" + s] = [(0, X(-6)), (n, X(-6))]
	R.action("walk", n, flap_keys(keys, n, 30.0, -2.0, 8.0))

	n = 16
	keys = {
		"body": [(0, X(6)), (4, X(14)), (7, X(-18)), (12, X(-4)), (16, X(6))],
		"body.loc": [(0, (0, 0, 0)), (4, (0, -0.06, 0.04)), (7, (0, 0.35, -0.02)), (16, (0, 0, 0))],
		"neck": [(0, X(-4)), (4, X(12)), (7, X(-20)), (16, X(-4))],
		"head": [(0, X(-2)), (4, X(-6)), (7, X(16)), (16, X(-2))],
		"jaw": [(0, X(-8)), (4, X(-36)), (7, X(-2)), (16, X(-8))],
		"tail": [(0, X(0)), (7, X(-12)), (16, X(0))],
		"leg_r": [(0, X(0)), (7, X(-10)), (16, X(0))],
		"leg_l": [(0, X(0)), (7, X(-8)), (16, X(0))],
		"foot_r": [(0, X(-8)), (16, X(-8))],
		"foot_l": [(0, X(-8)), (16, X(-8))],
	}
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		keys["wing_a" + s] = [(0, wing(sx, 8)), (4, wing(sx, 24)), (7, wing(sx, -12)), (16, wing(sx, 8))]
		keys["wing_b" + s] = [(0, wing(sx, -2)), (4, wing(sx, 8)), (7, wing(sx, -10)), (16, wing(sx, -2))]
		keys["wing_c" + s] = [(0, wing(sx, -2)), (4, wing(sx, 10)), (7, wing(sx, -12)), (16, wing(sx, -2))]
	R.action("attack", n, keys)

	keys = {
		"root": [(0, (0, 0, 0)), (14, (0, 36, 0)), (28, (0, 70, 0))],
		"root.loc": [(0, (0, 0, 0)), (14, (0.04, 0, 0.28)), (28, (0.1, 0, 0.55))],
		"body": [(0, X(6)), (28, X(2))],
		"neck": [(0, X(-4)), (28, X(6))],
		"head": [(0, X(-2)), (28, X(8))],
		"jaw": [(0, X(-8)), (10, X(-30)), (28, X(-22))],
		"tail": [(0, X(0)), (28, X(4))],
		"leg_r": [(0, X(0)), (28, X(-6))],
		"leg_l": [(0, X(0)), (28, X(4))],
		"foot_r": [(0, X(-8)), (28, X(-10))],
		"foot_l": [(0, X(-8)), (28, X(-6))],
	}
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		keys["wing_a" + s] = [(0, wing(sx, 8, 6)), (14, wing(sx, -6, 40)), (28, wing(sx, -12, 62))]
		keys["wing_b" + s] = [(0, wing(sx, -2)), (28, wing(sx, -16, 30))]
		keys["wing_c" + s] = [(0, wing(sx, -2)), (28, wing(sx, -10, 16))]
	R.action("death", 28, keys)


if __name__ == "__main__":
	vampire_bat()
