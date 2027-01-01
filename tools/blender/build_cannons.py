"""Пушки Осаждающих и двора. tools/blender.sh build_cannons.py [preview] [cannon|yard_cannon]"""
import math
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from beastkit import ARMY_BLACK, ARMY_YELLOW
from kit import (METAL, P, Rig, box, cone, cyl, empty, export, join, lathe, limb,
	move, paint_faces, paint_grad, parent, pivot, preview, prism, reset, sphere, tris)

AXLE = (0, 90, 0)
FORWARD = (-90, 0, 0)
SIDE = (90, 0, 90)
DARK = "#30313b"
EDGE = "#92929a"
BRONZE = "#bb7039"
GILT = "#ffcc67"
SIDES = (-1, 1)


def stud(at, rot=AXLE, r=.044, col=EDGE):
	return cyl(r, .034, at, col, r2=r*.78, seg=6, rot=rot, mat=METAL())


def barrel(z, yard=False):
	"""Раструб и канал — один профиль. Внутри цвет доходит до сажи за срезом."""
	profile = [(0, -1.16), (.15, -1.16), (.18, -1.1), (.17, -1.02), (.13, -.98),
		(.35, -.9), (.43, -.79), (.46, -.63), (.45, -.35), (.404, .23),
		(.344, .69), (.31, 1.48), (.34, 1.73), (.45, 1.97), (.49, 2.03),
		(.49, 2.15), (.45, 2.2), (.307, 2.2), (.274, 2.155), (.25, 1.95),
		(.23, 1.43), (0, 1.43)]
	tube = lathe(profile, seg=32, col=BRONZE, mat=METAL(), smooth=38)

	def patina(c, n):
		r = math.hypot(c.x, c.y)
		if c.z > 1.42 and r < .30:
			return "#62321f" if c.z > 2.15 else "#160f16"
		if c.z > 2.14:
			return GILT if c.z < 2.195 else "#d69145"
		if c.z > 2 or -.92 < c.z < -.78:
			return P.brass
		return "#d68c45" if yard else BRONZE

	parts = [move(paint_faces(tube, patina), (0, 0, z), FORWARD)]
	for y, r, w in [(-.63, .50, .16), (-.38, .477, .055), (.27, .447, .14),
			(.69, .38, .065), (1.54, .365, .12), (1.73, .38, .05)]:
		color = (P.roof_blue if yard else DARK) if w > .1 else P.gold
		parts.append(lathe([(r-.049, -w/2), (r, -w/2), (r, w/2), (r-.049, w/2)],
			(0, y, z), color, seg=24, rot=FORWARD, mat=METAL(), cap=False))
		if w > .1:
			for i in range(12):
				a = i*math.tau/12
				parts.append(stud((r*math.sin(a), y, z+r*math.cos(a)), (0, i*30, 0), .029, GILT))
	# Литые рукояти над казёнником.
	for s in SIDES:
		points = [(s*.17, y, z+h) for y, h in [(-.3, .37), (-.24, .55), (.08, .55), (.15, .35)]]
		for a, b in zip(points, points[1:]):
			parts.append(limb(a, b, .048, col=P.gold, seg=8, mat=METAL()))
	return join(parts, "barrel")


def wheel(s):
	center = (s*.99, 0, .9)
	parts = []
	for profile, color, mat in [
		([(.66, -.12), (.69, -.15), (.84, -.15), (.84, .15), (.69, .15), (.66, .12), (.66, -.12)], P.wood, None),
		([(.826, -.165), (.874, -.165), (.9, -.135), (.9, .135), (.874, .165), (.826, .165)], DARK, METAL()),
		([(.19, -.225), (.24, -.18), (.24, .18), (.19, .225)], P.wood_light, None)]:
		parts.append(lathe(profile, center, color, seg=24, rot=AXLE, mat=mat, cap=mat is None and color == P.wood_light))
	for i in range(12):
		a = math.tau*i/12
		y, z = math.sin(a), math.cos(a)
		parts.append(box((.145, .103, .51), (s*.99, .45*y, .9+.45*z),
			P.wood_light if i%2 else P.wood, .015, 1, rot=(-30*i, 0, 0)))
		parts.append(stud((s*1.147, .755*y, .9+.755*z), (0, s*90, 0), .044, P.brass))
		parts.append(box((.285, .075, .019), (s*.99, .8905*y, .9+.8905*z),
			P.iron, 0, rot=(-30*i, 0, 0), mat=METAL()))
	for x, r, w, color in [(1.18, .225, .09, DARK), (1.23, .165, .06, P.brass), (1.28, .108, .07, P.iron)]:
		parts.append(cyl(r, w, (s*x, 0, .9), color, seg=8, rot=AXLE, mat=METAL()))
	return join(parts, "wheel")


def flag(s):
	# Четвертованный щит как на цеппелине, на обеих сторонах полотнища.
	parts = [prism([(0, 0), (.94, .055), (.69, .31), (1, .59), (0, .62)],
		.022, (0, 0, -.011), P.cloth_red)]
	paint_grad(parts[0], "#97132a", "#fa4131", axis=1)
	for face in SIDES:
		ob = cyl(.215, .012, (.34, .31, face*.014), ARMY_YELLOW, seg=20)
		# Треугольный веер даёт отдельный цвет каждой четверти.
		disk = lathe([(0, 0), (.195, 0), (.195, .006), (0, .006)], seg=20, col=ARMY_YELLOW)
		paint_faces(disk, lambda c, n: ARMY_BLACK if c.x*c.y < 0 else None)
		parts.extend([ob, move(disk, (.34, .31, face*.023)), stud((.34, .31, face*.03), (0, 0, 0), .045)])
	return move(join(parts, "pennant"), (s*.62, -1.01, 1.69), (90, 0, -90+s*23))


def carriage():
	parts = [cyl(.13, 2.18, (0, 0, .9), DARK, rot=AXLE, mat=METAL()),
		box((1.53, .32, .28), (0, .57, .87), P.wood_dark, .034, 1),
		box((1.46, .45, .24), (0, -1.83, .21), P.wood, .035, 1),
		box((1.26, .76, .13), (0, -1.5, .54), P.wood_dark, .02, 1)]
	for s in SIDES:
		outline = [(-2.04, .08), (-1.74, .08), (-.36, .69), (.73, .69), (.83, 1.13),
			(.35, 1.48), (-.35, 1.48), (-.96, .93), (-2.04, .38)]
		parts.append(paint_grad(prism(outline, .27, (s*.62-.135, 0, 0), P.wood,
			rot=SIDE, bevel=.032, seg=1), P.wood_dark, P.wood_light))
		for y, z, h in [(.59, .98, .61), (-1.03, .65, .48), (-1.87, .24, .4)]:
			parts.append(box((.31, .16, h), (s*.62, y, z), DARK, .014, 1, mat=METAL()))
			for dz in (-.12, .12):
				parts.append(stud((s*.78, y, z+dz), (0, s*90, 0)))
		parts.extend([cyl(.045, 1.57, (s*.62, -1.01, 1.53), P.wood_light, seg=10),
			cone(.087, .19, (s*.62, -1.01, 2.31), P.gold, seg=6, mat=METAL()),
			box((.3, .83, .12), (s*.62, -.09, 1.46), DARK, .025, 1, mat=METAL())])
		for z in (.93, 1.7, 2.29):
			parts.append(cyl(.068, .077, (s*.62, -1.01, z), P.brass, seg=10, mat=METAL()))
	# Ядра в гнёздах и банник поперёк хобота лафета.
	for x in (-.34, 0, .34):
		parts.extend([cyl(.174, .08, (x, -1.44, .63), P.brass, seg=12, mat=METAL()),
			sphere(.163, (x, -1.44, .725), DARK, seg=12, mat=METAL())])
	parts.extend([cyl(.042, 1.96, (0, -1.84, .56), P.wood_light, seg=10, rot=AXLE),
		cyl(.13, .33, (.92, -1.84, .56), P.rope, seg=12, rot=AXLE, bevel=.024),
		cyl(.14, .06, (.81, -1.84, .56), P.iron, seg=12, rot=AXLE, mat=METAL())])
	return join(parts, "carriage")


def cannon(show):
	scene = reset()
	scene.render.fps = 100  # 77-й кадр — ровно 55% от 1,4 с.
	rig = Rig("cannon")
	rig.bone("root", (0, 0, 0), (0, 0, .3))
	rig.bone("frame", (0, 0, .9), (0, 0, 1.2), "root")
	rig.bone("barrel", (0, 0, 1.55), (0, 0, 1.8), "frame")
	rig.add(carriage(), "frame")
	rig.add(barrel(1.55), "barrel")
	idle, walk, attack, death = {}, {}, {}, {}
	for s, suffix in zip(SIDES, ("l", "r")):
		w, f = "wheel_"+suffix, "flag_"+suffix
		rig.bone(w, (s*.99, 0, .9), (s*.99, 0, 1.2), "root")
		rig.bone(f, (s*.62, -1.01, 1.69), (s*.62, -1.01, 2.31), "frame")
		rig.add(wheel(s), w)
		rig.add(flag(s), f)
		rig.add(cyl(.152, .4, (s*.55, 0, 1.55), P.brass, seg=16, rot=AXLE, mat=METAL()), "barrel")
		idle[f] = [(t, (0, 0, a*s)) for t, a in [(0, 0), (57, 9), (116, -4), (166, 5), (220, 0)]]
		walk[f] = [(i*30, (0, 0, s*9*math.sin(i*math.pi/2))) for i in range(13)]
		walk[w] = [(i*30, (-30*i, 0, 0)) for i in range(13)]
		attack[f] = [(77, (0, 0, 0)), (89, (0, 0, -24*s)), (110, (0, 0, 9*s)), (140, (0, 0, 0))]
		death[w+".loc"] = [(0, (0, 0, 0)), (29, (.44*s, .1*s, .08)),
			(65, (.77*s, .31*s, -.50)), (100, (.85*s, .37*s, -.55))]
		death[w] = [(0, (0, 0, 0)), (29, (-18, 28*s, 0)), (65, (-42, 88*s, 0)), (100, (-46, 90*s, 0))]
	rig.build()
	walk["frame"] = [(i*15, (1.4*math.sin(i*math.pi/2), .95*math.sin(i*math.pi/3), 0)) for i in range(25)]
	attack["barrel.loc"] = [(77, (0, 0, 0)), (85, (0, -.35, 0)), (97, (0, -.29, 0)), (140, (0, 0, 0))]
	attack["frame"] = [(77, (0, 0, 0)), (87, (2, 0, 0)), (104, (-1, 0, 0)), (140, (0, 0, 0))]
	death["frame.loc"] = [(0, (0, 0, 0)), (20, (0, 0, .09)), (56, (0, 0, -.43)), (100, (0, 0, -.43))]
	death["frame"] = [(0, (0, 0, 0)), (56, (-13, 0, 0)), (100, (-13, 0, 0))]
	death["barrel"] = [(0, (0, 0, 0)), (32, (19, 0, 0)), (74, (4, 0, 15)), (100, (4, 0, 15))]
	death["barrel.loc"] = [(0, (0, 0, 0)), (32, (0, .3, .24)), (74, (0, .75, -.03)), (100, (0, .75, -.03))]
	for name, length, keys in [("idle", 220, idle), ("walk", 360, walk), ("attack", 140, attack), ("death", 100, death)]:
		rig.action(name, length, keys)
	print("CANNON", tris(rig.mesh), flush=True)
	export("cannon", rig.ob)
	if show:
		for name, frame in [("idle", 57), ("walk", 38), ("attack", 85), ("death", 100)]:
			preview("cannon_"+name, [rig.mesh], yaw=52, pitch=24, action=name, frame=frame, rig=rig)


def crest(s, top=False):
	"""Щит с зубчатой башней. С высоты камеры виднее знак на казённике."""
	outline = [(-.39, .29), (0, .38), (.39, .29), (.34, -.21), (0, -.5), (-.34, -.21)]
	half = [(0, .21), (.05, .21), (.05, .15), (.12, .15), (.12, .21), (.21, .21),
		(.21, .1), (.17, .055), (.17, -.09), (.21, -.14), (.21, -.18), (.055, -.18), (.055, -.06), (0, -.02)]
	parts = []
	for shape, scale, x, color in [(outline, 1, .81, P.gold), (outline, .88, .84, P.cloth_blue),
			(half + [(-a, b) for a, b in reversed(half[1:-1])], 1, .87, GILT)]:
		span = scale * (1.26 if top else 1.0)
		at = (0, -.93, 1.89 + x - .81) if top else (s*x-.016, 0, 1.12)
		ob = prism([(a*span, b*span) for a, b in shape], .032, at, color,
			rot=(0, 0, 0) if top else SIDE, mat=METAL() if color != P.cloth_blue else None)
		if color == P.cloth_blue:
			paint_grad(ob, "#132760", "#3879e6")
		parts.append(ob)
	return join(parts, "crest")


def yard_cannon(show):
	reset()
	root = empty("yard_cannon")
	# Только погон станка. Нулевая плоскость ложится на верх подиума.
	base = [cyl(1.07, .16, (0, 0, .08), DARK, seg=32, mat=METAL(), bevel=.024),
		cyl(.99, .08, (0, 0, .19), P.gold, seg=32, mat=METAL())]
	turn = [cyl(.95, .19, (0, 0, .32), P.roof_blue, seg=32, bevel=.025),
		cyl(.96, .042, (0, 0, .4), P.brass, seg=32, mat=METAL())]
	for i in range(20):
		a = math.tau*i/20
		turn.append(stud((.94*math.sin(a), .94*math.cos(a), .31), (-90, 0, -18*i), .039, GILT))
	for s in SIDES:
		shape = [(-.89, .42), (.89, .42), (.89, .59), (.48, .92), (.31, 1.53),
			(.18, 1.7), (-.18, 1.7), (-.31, 1.53), (-.48, .92), (-.89, .59)]
		turn.extend([prism(shape, .3, (s*.65-.15, 0, 0), P.wood, rot=SIDE, bevel=.035, seg=1),
			box((.38, 1.9, .18), (s*.65, 0, .49), P.roof_blue, .03, 1),
			cyl(.24, .45, (s*.65, 0, 1.5), DARK, seg=16, rot=AXLE, mat=METAL()),
			cyl(.155, .11, (s*.9, 0, 1.5), P.gold, seg=12, rot=AXLE, mat=METAL()),
			stud((s*.964, 0, 1.5), (0, 90*s, 0), .096, DARK), crest(s)])
		for y in (-.78, .78):
			turn.append(box((.405, .14, .21), (s*.65, y, .5), P.gold, .015, 1, mat=METAL()))
	arm = join([barrel(1.5, True), box((.46, .39, .22), (0, -.9, 1.79), DARK, .04),
		crest(1, top=True), cyl(.15, 1.28, (0, 0, 1.5), P.brass, rot=AXLE, mat=METAL())], "arm")
	parent(join(base, "base"), root)
	turret = parent(pivot(join(turn, "turret"), (0, 0, .23)), root)
	parent(pivot(arm, (0, 0, 1.5)), turret)
	parent(empty("muzzle", (0, 2.2, 1.5)), arm)
	export("yard_cannon", root)
	if show:
		preview("yard_cannon", yaw=55, pitch=22)
		preview("yard_cannon_top", yaw=25, pitch=56)


args = sys.argv[sys.argv.index("--")+1:]
for build in (cannon, yard_cannon):
	if not set(args).intersection({"cannon", "yard_cannon"}) or build.__name__ in args:
		build("preview" in args)
