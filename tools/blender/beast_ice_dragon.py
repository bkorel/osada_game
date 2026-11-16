"""Ледяной дракон: белый с синим, широкое крыло, холодное дыхание на attack.

Сверху это не красный дракон: корпус короче и толще, хорда крыла глубже.
Почти не садится — отдельной посадки нет. Полёт это idle и walk. Из земли не встаёт.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from beastkit import *  # noqa: E402,F401,F403

SCALE = "#d5e2ee"
SCALE_DARK = "#6d8ca6"
BELLY = "#f4f8fb"
WING = "#c9d8ea"
WING_EDGE = "#2c6e96"
WING_UNDER = "#e7f1f8"
HORN = "#d7f4ff"
EYE = "#9fd8ff"

# правое крыло, кончик на x = 4 — размах 8 м. Задняя кромка уходит далеко назад.
S = (0.72, 0.1, 1.4)
EL = (1.75, 0.15, 1.52)
W = (2.9, -0.35, 1.36)
F1 = (4.0, 0.05, 1.2)
F2 = (3.4, -1.25, 1.05)
F3 = (2.35, -1.95, 0.96)
TE = (1.4, -1.6, 0.92)
HP = (0.4, -1.25, 0.88)

LEGS = {
	"f": dict(hip=(0.55, 0.32, 0.98), knee=(0.88, 0.72, 0.55), ankle=(0.7, 0.32, 0.4), toe=(0.76, 0.58, 0.32)),
	"h": dict(hip=(0.58, -0.95, 0.92), knee=(0.98, -0.48, 0.5), ankle=(0.74, -1.05, 0.36), toe=(0.8, -0.78, 0.28)),
}


def mx(p, sx):
	return Vector((p[0] * sx, p[1], p[2]))


def wing(sx, flap, sweep=0.0, twist=0.0):
	return E(RZ(-sx * sweep), RY(-sx * flap), RX(-twist))


def build(show):
	reset()
	R = Rig("ice_dragon")
	eye_mat = glow("ice_dragon_eye", EYE, 3.0)
	crystal = glow("ice_spine", "#7ad4ff", 2.2)
	frost = glow("ice_breath", "#b9f4ff", 6.0)
	core = glow("ice_breath_core", "#f7feff", 9.0)

	R.bone("root", (0, 0, 0), (0, 0, 0.3))
	R.bone("body", (0, -0.25, 1.02), (0, 0.5, 1.12), "root")
	R.bone("neck1", (0, 0.7, 1.18), (0, 1.1, 1.34), "body")
	R.bone("neck2", (0, 1.1, 1.34), (0, 1.5, 1.46), "neck1")
	R.bone("neck3", (0, 1.5, 1.46), (0, 1.85, 1.52), "neck2")
	R.bone("head", (0, 1.85, 1.52), (0, 2.3, 1.46), "neck3")
	R.bone("jaw", (0, 1.9, 1.4), (0, 2.28, 1.32), "head")
	R.bone("tail1", (0, -1.25, 0.96), (0, -1.9, 0.94), "body")
	R.bone("tail2", (0, -1.9, 0.94), (0, -2.55, 0.98), "tail1")
	R.bone("tail3", (0, -2.55, 0.98), (0, -3.25, 1.04), "tail2")
	R.bone("breath", (0, 2.4, 1.38), (0, 3.0, 1.34), "head")
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		R.bone("wing_a" + s, mx(S, sx), mx(EL, sx), "body")
		R.bone("wing_b" + s, mx(EL, sx), mx(W, sx), "wing_a" + s)
		R.bone("wing_c" + s, mx(W, sx), mx(F1, sx), "wing_b" + s)
		for part, spec in LEGS.items():
			hip, knee, ankle, toe = (mx(spec[k], sx) for k in ("hip", "knee", "ankle", "toe"))
			tag = part + s
			R.bone("leg_" + tag, hip, knee, "body")
			R.bone("shin_" + tag, knee, ankle, "leg_" + tag)
			R.bone("foot_" + tag, ankle, toe, "shin_" + tag)

	spine = [
		(0, 2.15, 1.5), (0, 1.8, 1.52), (0, 1.45, 1.44), (0, 1.05, 1.32),
		(0, 0.6, 1.18), (0, 0.1, 1.08), (0, -0.45, 1.05), (0, -1.05, 1.0),
		(0, -1.6, 0.98), (0, -2.15, 0.98), (0, -2.7, 1.02), (0, -3.2, 1.06),
	]
	radii = [0.16, 0.22, 0.24, 0.3, 0.42, 0.62, 0.66, 0.5, 0.36, 0.24, 0.14, 0.05]
	trunk = tube(spine, radii, seg=10, n=24, aspect=1.05)
	countershade(trunk, SCALE_DARK, SCALE, BELLY, lo=-0.4, hi=0.5)

	def trunk_w(co):
		y = co.y
		if y > 1.7:
			k = smoothstep(1.85, 2.05, y)
			return {"head": k, "neck3": 1.0 - k}
		if y > 1.3:
			k = smoothstep(1.4, 1.65, y)
			return {"neck3": k, "neck2": 1.0 - k}
		if y > 0.85:
			k = smoothstep(0.95, 1.25, y)
			return {"neck2": k, "neck1": 1.0 - k}
		if y > 0.35:
			k = smoothstep(0.45, 0.75, y)
			return {"neck1": k, "body": 1.0 - k}
		if y > -1.45:
			k = smoothstep(-1.15, -1.5, y)
			return {"tail1": k, "body": 1.0 - k}
		if y > -2.3:
			k = smoothstep(-1.85, -2.25, y)
			return {"tail2": k, "tail1": 1.0 - k}
		k = smoothstep(-2.5, -2.9, y)
		return {"tail3": k, "tail2": 1.0 - k}

	skin(R, trunk, trunk_w)

	for y, z, h, bone in (
		(1.55, 1.62, 0.16, "neck2"), (0.95, 1.48, 0.22, "neck1"),
		(0.25, 1.55, 0.28, "body"), (-0.4, 1.48, 0.24, "body"),
		(-1.05, 1.28, 0.18, "tail1"), (-1.8, 1.16, 0.14, "tail2"),
		(-2.55, 1.12, 0.1, "tail3"),
	):
		sp = spike((0, y, z - 0.02), (0, y - h * 0.4, z + h), h * 0.22, col="#e8fbff", seg=4, flat=0.4)
		sp.data.materials.clear()
		sp.data.materials.append(crystal)
		R.add(sp, bone)

	skull = sphere(1.0, at=(0, 2.0, 1.52), scale=(0.28, 0.34, 0.22), seg=10, col=SCALE)
	countershade(skull, SCALE_DARK, SCALE, BELLY, lo=-0.5, hi=0.55)
	snout = tube([(0, 2.15, 1.46), (0, 2.4, 1.4), (0, 2.62, 1.36)], [0.16, 0.11, 0.06], seg=8, n=4, aspect=1.2)
	countershade(snout, SCALE_DARK, SCALE, BELLY, lo=-0.5, hi=0.55)
	R.add([skull, snout], "head")
	for sx in (1.0, -1.0):
		R.add(sphere(0.05, at=(sx * 0.16, 2.05, 1.64), col=EYE, seg=6, mat=eye_mat), "head")
		R.add(spike((sx * 0.1, 1.9, 1.68), (sx * 0.22, 1.65, 1.88), 0.04, col=HORN, seg=4), "head")
		R.add(spike((sx * 0.05, 2.45, 1.38), (sx * 0.06, 2.5, 1.28), 0.018, col=P.white, seg=4), "head")
	jaw = tube([(0, 2.0, 1.36), (0, 2.28, 1.3), (0, 2.5, 1.28)], [0.1, 0.07, 0.04], seg=8, n=4, aspect=1.35, col=BELLY)
	R.add(jaw, "jaw")

	# Дыхание: конус вперёд от пасти. На кадрах без выдоха кость почти нулевая.
	for i, (mat, col, rad) in enumerate((
		(core, "#f7feff", 0.04),
		(frost, "#c8f6ff", 0.09),
		(frost, "#9ee0ff", 0.14),
	)):
		off = Vector((0.0, 0.08 + i * 0.22, 0.04))
		cone = lathe([(0.0, 0.0), (rad * 0.7, 0.08), (rad, 0.22), (rad * 0.25, 0.36)], col=col, seg=6, mat=mat, smooth=0)
		aim(cone, Vector((0, 2.42, 1.42)) + off, Vector((0, 2.9, 1.48)) + off)
		R.add(cone, "breath")

	for sx, s in ((1.0, "r"), (-1.0, "l")):
		for part, spec in LEGS.items():
			hip, knee, ankle, toe = (mx(spec[k], sx) for k in ("hip", "knee", "ankle", "toe"))
			tag = part + s
			thigh = tube([hip, knee], [0.16, 0.1], seg=6, col=SCALE, aspect=0.9)
			countershade(thigh, SCALE_DARK, SCALE, SCALE)
			R.add(thigh, "leg_" + tag)
			shin = tube([knee, ankle], [0.1, 0.06], seg=6, col=SCALE)
			R.add(shin, "shin_" + tag)
			for dx in (-0.08, 0.0, 0.08):
				tip = toe + Vector((sx * dx, 0.1 if part == "f" else -0.08, -0.04))
				R.add(spike(ankle.lerp(toe, 0.4), tip, 0.03, col=HORN, seg=4), "foot_" + tag)

	for sx, s in ((1.0, "r"), (-1.0, "l")):
		a, b, c = "wing_a" + s, "wing_b" + s, "wing_c" + s
		ribs = [
			(mx(S, sx), mx(HP, sx), {"body": 1.0}, {"body": 1.0}),
			(mx(EL, sx), mx(TE, sx), {a: 0.5, b: 0.5}, {a: 1.0}),
			(mx(W, sx), mx(F3, sx), {b: 0.4, c: 0.6}, {c: 1.0}),
			(mx(W, sx), mx(F2, sx), {c: 1.0}, {c: 1.0}),
			(mx(W, sx), mx(F1, sx), {c: 1.0}, {c: 1.0}),
		]
		membrane(R, ribs, [(0, 1, a), (1, 2, b), (2, 3, c), (3, 4, c)],
			WING, WING_EDGE, WING_UNDER, lead_col=WING_EDGE, nsub=4, nv=3, scallop=0.08, billow=0.03, thick=0.02)
		R.add(tube([mx(S, sx), mx(EL, sx)], [0.12, 0.08], seg=5, col=SCALE), a)
		R.add(tube([mx(EL, sx), mx(W, sx)], [0.08, 0.05], seg=5, col=SCALE), b)
		R.add(sphere(0.1, at=mx(EL, sx), col=SCALE_DARK, seg=6), b)
		R.add(tube([mx(W, sx), mx(F1, sx)], [0.04, 0.012], seg=5, col=SCALE_DARK), c)
		R.add(tube([mx(W, sx), mx(F2, sx)], [0.03, 0.01], seg=5, col=SCALE_DARK), c)

	R.build()
	anims(R)
	_breath(R)
	size(R)
	check(R, "idle", (0, 12))
	check(R, "walk", (0, 16))
	check(R, "attack", (16, 26))
	check(R, "death", (40,))
	if show:
		shots(R, [
			("front", dict(yaw=32, pitch=18, action="idle", frame=4)),
			("top", dict(yaw=16, pitch=62, zoom=0.48, action="idle", frame=4)),
			("attack", dict(yaw=55, pitch=16, action="attack", frame=26)),
			("death", dict(yaw=40, pitch=24, action="death", frame=40)),
		])
	print("ICE_DRAGON breath f16-f34, no land, no rise")
	return export("ice_dragon", R.ob)


def _breath(R):
	"""Кость дыхания спрятана везде, кроме выдоха."""
	for name, n, on in (("idle", 36, None), ("walk", 40, None), ("death", 40, None), ("attack", 42, (16, 34))):
		if on is None:
			keys = [(0, 0.001), (n, 0.001)]
		else:
			a, b = on
			keys = [(0, 0.001), (a, 0.15), ((a + b) // 2, 1.0), (b, 0.2), (n, 0.001)]
		scale_keys(R, bpy.data.actions[name], "breath", keys)


def flap_keys(keys, n, amp, mean, fold):
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		keys["wing_a" + s] = sample(n, lambda t, sx=sx: wing(sx, mean + amp * wave(t), 3 * wave(t, phase=0.2)))
		keys["wing_b" + s] = sample(n, lambda t, sx=sx: wing(sx, -2 + amp * 0.35 * wave(t, phase=-0.12), fold * 0.35 * max(0.0, wave(t))))
		keys["wing_c" + s] = sample(n, lambda t, sx=sx: wing(sx, -2 + amp * 0.4 * wave(t, phase=-0.22), fold * 0.45 * max(0.0, wave(t))))
	return keys


def anims(R):
	X = lambda v: (v, 0.0, 0.0)  # noqa: E731

	def legs(n, bob=0.0):
		keys = {}
		for s in ("fr", "fl", "hr", "hl"):
			phase = 0.1 if s[0] == "f" else -0.15
			keys["leg_" + s] = sample(n, lambda t, phase=phase: X(14 + bob * wave(t, phase=phase)))
			keys["shin_" + s] = sample(n, lambda t, phase=phase: X(-18 + bob * 0.4 * wave(t, phase=phase)))
			keys["foot_" + s] = [(0, X(6)), (n, X(6))]
		return keys

	n = 36
	keys = {
		"body": sample(n, lambda t: X(6 + 2 * wave(t, phase=0.3))),
		"body.loc": sample(n, lambda t: (0, 0, 0.06 * wave(t, phase=-0.4))),
		"neck1": sample(n, lambda t: X(-4 + 2 * wave(t))),
		"neck2": sample(n, lambda t: X(-3 + 2 * wave(t, phase=0.15))),
		"neck3": sample(n, lambda t: X(-2 * wave(t, phase=0.2))),
		"head": sample(n, lambda t: (-2 + wave(t), 0, 4 * wave(t))),
		"jaw": sample(n, lambda t: X(-8)),
		"tail1": sample(n, lambda t: (-6 + 3 * wave(t), 0, 8 * wave(t))),
		"tail2": sample(n, lambda t: (-4 + 4 * wave(t, phase=-0.2), 0, 10 * wave(t, phase=-0.15))),
		"tail3": sample(n, lambda t: (2 + 4 * wave(t, phase=-0.35), 0, 12 * wave(t, phase=-0.25))),
	}
	keys.update(legs(n, 2))
	R.action("idle", n, flap_keys(keys, n, 16.0, 14.0, 8.0))

	n = 40
	keys = {
		"body": sample(n, lambda t: X(2 + 2 * wave(t))),
		"body.loc": sample(n, lambda t: (0, 0, 0.08 * wave(t, phase=-0.4))),
		"neck1": sample(n, lambda t: X(-2 + 2 * wave(t, phase=0.2))),
		"neck2": sample(n, lambda t: X(-2 + wave(t))),
		"neck3": sample(n, lambda t: X(wave(t, phase=0.1))),
		"head": sample(n, lambda t: X(wave(t))),
		"jaw": [(0, X(-6)), (n, X(-6))],
		"tail1": sample(n, lambda t: X(-4 + 4 * wave(t))),
		"tail2": sample(n, lambda t: X(-2 + 5 * wave(t, phase=-0.2))),
		"tail3": sample(n, lambda t: X(2 + 6 * wave(t, phase=-0.35))),
	}
	keys.update(legs(n, 2))
	R.action("walk", n, flap_keys(keys, n, 22.0, 10.0, 6.0))

	n = 42
	keys = {
		"body": [(0, X(4)), (10, X(12)), (16, X(-2)), (26, X(-4)), (34, X(0)), (42, X(4))],
		"neck1": [(0, X(-2)), (10, X(8)), (16, X(-6)), (26, X(-8)), (34, X(-4)), (42, X(-2))],
		"neck2": [(0, X(-2)), (10, X(6)), (16, X(-4)), (26, X(-6)), (42, X(-2))],
		"neck3": [(0, X(0)), (10, X(4)), (16, X(-2)), (26, X(-4)), (42, X(0))],
		"head": [(0, X(2)), (10, X(-4)), (16, X(8)), (26, X(10)), (34, X(4)), (42, X(2))],
		"jaw": [(0, X(-6)), (10, X(-8)), (16, X(-48)), (26, X(-54)), (34, X(-30)), (42, X(-6))],
		"tail1": [(0, X(-4)), (26, X(-6)), (42, X(-4))],
		"tail2": [(0, X(-2)), (42, X(-2))],
		"tail3": [(0, X(2)), (42, X(2))],
	}
	keys.update(legs(n))
	R.action("attack", n, flap_keys(keys, n, 12.0, 12.0, 6.0))

	keys = {
		"root": [(0, (0, 0, 0)), (12, (8, 20, 0)), (24, (4, 55, 0)), (40, (0, 80, 0))],
		"root.loc": [(0, (0, 0, 0)), (12, (0.1, 0, 0.4)), (24, (0.3, 0.05, 0.85)), (40, (0.45, 0.06, 1.05))],
		"body": [(0, X(4)), (40, X(2))],
		"neck1": [(0, X(-2)), (16, X(12)), (40, (-20, 0, 12))],
		"neck2": [(0, X(-2)), (40, (-14, 0, 10))],
		"neck3": [(0, X(0)), (40, (-8, 0, 8))],
		"head": [(0, X(0)), (40, (4, 0, 10))],
		"jaw": [(0, X(-6)), (16, X(-30)), (40, X(-18))],
		"tail1": [(0, X(-4)), (40, (-4, 0, -12))],
		"tail2": [(0, X(-2)), (40, (-2, 0, -16))],
		"tail3": [(0, X(2)), (40, (2, 0, -18))],
	}
	keys.update({
		"leg_fr": [(0, X(14)), (40, (6, 0, 12))],
		"leg_fl": [(0, X(14)), (40, (-6, 0, -10))],
		"leg_hr": [(0, X(14)), (40, (4, 0, 10))],
		"leg_hl": [(0, X(14)), (40, (-4, 0, -8))],
		"shin_fr": [(0, X(-18)), (40, X(6))],
		"shin_fl": [(0, X(-18)), (40, X(-4))],
		"shin_hr": [(0, X(-18)), (40, X(8))],
		"shin_hl": [(0, X(-18)), (40, X(-4))],
		"foot_fr": [(0, X(6)), (40, X(6))],
		"foot_fl": [(0, X(6)), (40, X(6))],
		"foot_hr": [(0, X(6)), (40, X(6))],
		"foot_hl": [(0, X(6)), (40, X(6))],
	})
	for sx, s in ((1.0, "r"), (-1.0, "l")):
		keys["wing_a" + s] = [(0, wing(sx, 12, 8)), (12, wing(sx, 18, 36)), (24, wing(sx, 6, 70)), (40, wing(sx, 4, 82))]
		keys["wing_b" + s] = [(0, wing(sx, -2)), (40, wing(sx, 2, 12))]
		keys["wing_c" + s] = [(0, wing(sx, -2)), (40, wing(sx, 0, 8))]
	R.action("death", 40, keys)


if __name__ == "__main__":
	build("preview" in sys.argv)
