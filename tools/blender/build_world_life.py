"""Жизнь мира: обочины, галька, трещины, ягоды, лилии, лотос.
Птицы — beast_bird_gull.py / beast_bird_sparrow.py через build_beasts.py.
Blender -b --factory-startup -P tools/blender/build_world_life.py [-- preview only=a,b]
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from envkit import *  # noqa: E402,F401,F403

Z = Vector((0, 0, 1))


def blade(acc, base, a, h, w, lean):
	d = Vector((math.cos(a), math.sin(a), 0))
	s = Vector((-math.sin(a), math.cos(a), 0))
	b = Vector(base)
	v = [b - s * w * 0.5, b + s * w * 0.5,
		 b + d * lean * 0.18 + s * w * 0.42 + Z * h * 0.42, b + d * lean * 0.18 - s * w * 0.42 + Z * h * 0.42,
		 b + d * lean * 0.55 + s * w * 0.26 + Z * h * 0.78, b + d * lean * 0.55 - s * w * 0.26 + Z * h * 0.78,
		 b + d * lean + Z * h]
	acc.add(v, [(0, 1, 2, 3), (3, 2, 4, 5), (5, 4, 6)], P.leaf)


def leaf_quad(acc, base, a, ln, w, rise, col):
	d = Vector((math.cos(a), math.sin(a), 0))
	s = Vector((-math.sin(a), math.cos(a), 0))
	b = Vector(base)
	acc.add([b, b + d * ln * 0.5 + s * w + Z * rise * 0.7, b + d * ln + Z * rise, b + d * ln * 0.5 - s * w + Z * rise * 0.7], [(0, 1, 2, 3)], col)


def flower_head(acc, c, r, n, col, heart, cup=0.35):
	c = Vector(c)
	for k in range(n):
		a = math.tau * k / n
		d = Vector((math.cos(a), math.sin(a), 0))
		dl = Vector((math.cos(a - math.tau / n * 0.42), math.sin(a - math.tau / n * 0.42), 0))
		dr = Vector((math.cos(a + math.tau / n * 0.42), math.sin(a + math.tau / n * 0.42), 0))
		acc.add([c, c + dl * r * 0.62 + Z * r * cup * 0.5, c + d * r + Z * r * cup, c + dr * r * 0.62 + Z * r * cup * 0.5], [(0, 1, 2, 3)], mix(col, P.white, 0.12 * (k % 2)))
	hr = r * 0.3
	acc.add([c + Vector((hr, 0, hr * 0.3)), c + Vector((-hr * 0.5, hr * 0.87, hr * 0.3)), c + Vector((-hr * 0.5, -hr * 0.87, hr * 0.3)), c + Z * hr * 1.5], [(0, 1, 3), (1, 2, 3), (2, 0, 3)], heart)


def shroom(parts, x, y, h, r, seg, cap, stem=P.bone, tilt=(0, 0, 0)):
	st = lathe([(r * 0.3, 0.0), (r * 0.22, h * 0.75)], col=stem, seg=max(seg - 1, 4), smooth=60, cap=False)
	cp = lathe([(r, h * 0.62), (r * 0.72, h * 0.86), (0.0, h)], col=cap, seg=seg, smooth=50)
	paint_faces(cp, lambda c, n: mix(P.bone, P.thatch, 0.3) if n.z < -0.5 else None)
	for o in (st, cp):
		move(o, at=(x, y, 0), rot=tilt)
		parts.append(o)


@model("burdock", 80)
def burdock():
	R = random.Random(201)
	acc = Acc()
	stem = mix(P.leaf, P.leaf_dark, 0.35)
	for i, (a, h, ln, w) in enumerate((
		(0.4, 0.55, 0.42, 0.18),
		(2.1, 0.72, 0.5, 0.22),
		(3.8, 0.48, 0.36, 0.16),
		(5.2, 0.63, 0.44, 0.2),
	)):
		base = (math.cos(a) * 0.04, math.sin(a) * 0.04, 0.0)
		top = (math.cos(a) * ln * 0.35, math.sin(a) * ln * 0.35, h)
		acc.stick(base, top, 0.018, 0.012, 4, stem)
		leaf_quad(acc, top, a + 0.2, ln, w, 0.08, mix(P.leaf, P.leaf_dark, 0.2 * (i % 2)))
		leaf_quad(acc, (top[0] * 0.6, top[1] * 0.6, h * 0.55), a + 1.2, ln * 0.7, w * 0.75, 0.06, mix(P.leaf_dark, P.leaf, 0.3))
	acc.stick((0.02, 0.02, 0.5), (0.04, 0.05, 0.85), 0.014, 0.01, 3, stem)
	flower_head(acc, (0.04, 0.05, 0.88), 0.05, 6, mix(P.wood_dark, P.thatch, 0.4), mix(P.bark, P.black, 0.2), cup=0.2)
	ob = acc.build("burdock", smooth=0)
	paint_grad(ob, mix(P.leaf_dark, P.black, 0.1), mix(P.leaf_light, "#9cbc58", 0.25))
	return ob


@model("grass_tall", 50)
def grass_tall():
	R = random.Random(211)
	acc = Acc()
	n = 9
	for k in range(n):
		a = math.tau * k / n + R.uniform(-0.25, 0.25)
		dist = 0.06 if k else 0.0
		h = 0.78 if k == 0 else R.uniform(0.45, 0.7)
		blade(acc, (math.cos(a) * dist, math.sin(a) * dist, 0), a + R.uniform(-0.4, 0.4), h, 0.07, 0.08 if k == 0 else R.uniform(0.18, 0.32))
	ob = acc.build("grass_tall", smooth=0)
	paint_grad(ob, mix(P.leaf_dark, P.black, 0.12), mix(P.leaf_light, "#c4d868", 0.4))
	return ob


@model("grass_short", 40)
def grass_short():
	R = random.Random(212)
	acc = Acc()
	n = 6
	for k in range(n):
		a = math.tau * k / n + R.uniform(-0.3, 0.3)
		dist = 0.04 if k else 0.0
		h = 0.28 if k == 0 else R.uniform(0.16, 0.26)
		blade(acc, (math.cos(a) * dist, math.sin(a) * dist, 0), a, h, 0.07, R.uniform(0.08, 0.16))
	ob = acc.build("grass_short", smooth=0)
	paint_grad(ob, mix(P.leaf_dark, "#3a5a28", 0.2), mix(P.leaf, "#8aad48", 0.35))
	return ob


@model("pebble", 40)
def pebble():
	parts = []
	for i, (r, at, col) in enumerate((
		(0.09, (0.0, 0.0, 0.0), mix(P.stone, P.stone_light, 0.4)),
		(0.055, (0.12, 0.04, 0.0), mix(P.stone_light, P.white, 0.2)),
		(0.045, (-0.1, 0.06, 0.0), mix(P.stone, "#6a6e78", 0.3)),
		(0.035, (0.05, -0.1, 0.0), mix(P.stone_dark, P.stone, 0.4)),
	)):
		parts.append(boulder(r, at=at, seed=230 + i, sub=1, cuts=2, col=col, light=mix(col, P.white, 0.25), dark=mix(col, P.black, 0.35)))
	ob = join(parts, "pebble")
	lo, hi, _ = measure(ob)
	move(ob, at=(0, 0, -lo.z))
	return ob


@model("ground_crack", 40)
def ground_crack():
	R = random.Random(241)
	acc = Acc()
	dark = mix(P.stone_shadow, P.black, 0.45)
	pts = [(0.0, 0.0), (0.18, 0.04), (0.4, -0.02), (0.62, 0.06), (0.85, 0.0)]
	for i in range(len(pts) - 1):
		a = Vector((pts[i][0] - 0.42, pts[i][1], 0.005))
		b = Vector((pts[i + 1][0] - 0.42, pts[i + 1][1], 0.005))
		d = (b - a).normalized()
		s = Vector((-d.y, d.x, 0)) * R.uniform(0.012, 0.022)
		acc.add([a - s, a + s, b + s, b - s], [(0, 1, 2, 3)], dark)
		if i % 2 == 0:
			side = a + (b - a) * 0.5
			tip = side + s * R.uniform(3.0, 5.0) + d * 0.05
			acc.add([side - s * 0.4, side + s * 0.4, tip], [(0, 1, 2)], mix(dark, P.black, 0.2))
	return acc.build("ground_crack", smooth=0)


@model("berry_cluster", 50)
def berry_cluster():
	acc = Acc()
	stem = mix(P.leaf_dark, P.bark, 0.3)
	acc.stick((0, 0, 0), (0.02, 0.01, 0.18), 0.01, 0.008, 3, stem)
	leaf_quad(acc, (0.0, 0.0, 0.08), 1.2, 0.14, 0.04, 0.05, P.leaf)
	leaf_quad(acc, (0.0, 0.0, 0.1), 4.0, 0.12, 0.035, 0.04, mix(P.leaf, P.leaf_light, 0.3))
	for k in range(7):
		a = math.tau * k / 7
		c = Vector((math.cos(a) * 0.04, math.sin(a) * 0.04, 0.16 + 0.02 * (k % 3)))
		octa = [
			c + Vector((0.025, 0, 0)), c + Vector((-0.025, 0, 0)),
			c + Vector((0, 0.025, 0)), c + Vector((0, -0.025, 0)),
			c + Vector((0, 0, 0.025)), c + Vector((0, 0, -0.02)),
		]
		acc.add(octa, [(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)], mix(C.berry, P.cloth_red, 0.3 * (k % 2)))
	return acc.build("berry_cluster", smooth=0)


@model("mushroom_brown", 100)
def mushroom_brown():
	parts = []
	cap = mix(P.wood, P.thatch, 0.45)
	shroom(parts, 0, 0, 0.16, 0.09, 6, cap, stem=mix(P.bone, P.thatch, 0.3), tilt=(6, -4, 0))
	shroom(parts, 0.1, -0.04, 0.1, 0.055, 5, mix(cap, P.bark, 0.2), tilt=(-5, 8, 0))
	shroom(parts, -0.08, 0.06, 0.08, 0.045, 5, mix(cap, P.stone, 0.25), tilt=(4, 4, 0))
	return join(parts, "mushroom_brown")


@model("lily_pad", 60)
def lily_pad():
	acc = Acc()
	leaf = mix(P.leaf, "#2a6a48", 0.35)
	n = 10
	c = Vector((0, 0, 0.02))
	verts = [c]
	for k in range(n):
		a = math.tau * k / n
		r = 0.28 if k != 0 else 0.22
		verts.append(Vector((math.cos(a) * r, math.sin(a) * r, 0.015 + 0.01 * math.sin(a * 2))))
	acc.add(verts, [(0, 1 + k, 1 + (k + 1) % n) for k in range(n)], leaf)
	flower_head(acc, (0.05, 0.04, 0.06), 0.07, 6, mix(P.white, "#ffe8f0", 0.5), mix(P.gold, P.fire, 0.3), cup=0.5)
	ob = acc.build("lily_pad", smooth=0)
	paint_grad(ob, mix(leaf, P.black, 0.15), mix(leaf, P.leaf_light, 0.35))
	return ob


@model("lotus", 70)
def lotus():
	acc = Acc()
	pad = mix(P.leaf, "#1e5a40", 0.4)
	n = 8
	c = Vector((0, 0, 0.02))
	verts = [c]
	for k in range(n):
		a = math.tau * k / n
		verts.append(Vector((math.cos(a) * 0.32, math.sin(a) * 0.32, 0.02)))
	acc.add(verts, [(0, 1 + k, 1 + (k + 1) % n) for k in range(n)], pad)
	stem = mix(P.leaf, P.thatch, 0.2)
	acc.stick((0, 0, 0.02), (0.02, 0.01, 0.28), 0.014, 0.01, 4, stem)
	flower_head(acc, (0.02, 0.01, 0.32), 0.11, 8, mix(P.cloth_red, "#e8a0c0", 0.55), mix(P.gold, P.white, 0.4), cup=0.7)
	return acc.build("lotus", smooth=0)


SHEETS = [
	("life_road", ["burdock", "grass_tall", "grass_short"], dict(gap=0.35)),
	("life_ground", ["pebble", "ground_crack"], dict(gap=0.3)),
	("life_forest", ["berry_cluster", "mushroom_brown"], dict(gap=0.25)),
	("life_water", ["lily_pad", "lotus"], dict(gap=0.35)),
]

run(SHEETS)
