"""Боевой слон Осаждающих. tools/blender.sh build_elephant.py preview"""
import os
import sys
from math import acos, atan, atan2, cos, degrees, hypot, pi, sin, tau

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit
from beastkit import (Rig, METAL, aim, bounds, box, check, curve, cyl, export,
	lathe, mix, paint_faces, posed, reset, size, skin, smoothstep,
	sphere, spike, spline, tint, tris, tube, tuft)

HIDE, DARK, PINK = "#858894", "#505368", "#c68181"
GOLD, BRONZE, STEEL = "#ffc457", "#bb692e", "#46536a"
RED, WINE, OAK = "#ce2431", "#791527", "#633624"
SIDES = (-1, 1)
LEGS = [(s, f, ("fore" if f > 0 else "hind") + ("_r" if s > 0 else "_l"))
		for s in SIDES for f in SIDES]
STRIDE = 2.0
MUZZLE = 3.65


def surface(rows, col, metal=False, closed=False, smooth=55):
	"""Сшить поперечники. Замкнутые кольца закрываем с обоих торцов."""
	bm = bmesh.new()
	grid = [[bm.verts.new(p) for p in row] for row in rows]
	for a, b in zip(grid, grid[1:]):
		for j in range(0 if closed else 1, len(a)):
			bm.faces.new((a[j-1], a[j], b[j], b[j-1]))
	if closed:
		bm.faces.new(grid[0])
		bm.faces.new(grid[-1])
		bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
	return kit._finish(bm, "shell", col, METAL() if metal else None, smooth)


def stud(p, r=.052):
	return sphere(r, p, GOLD, seg=4, mat=METAL())


def blend(z, points):
	for (h, a), (k, b) in zip(points, points[1:]):
		if z <= k:
			t = smoothstep(h, k, z)
			return {a: 1-t, b: t} if a != b else {a: 1}
	return {points[-1][1]: 1}


def body(r):
	r.bone("root", (0, 0, 2.8), (0, 0, 3.5))
	r.bone("body", (0, 0, 2.8), (0, 1, 2.8), "root")
	back = tube([(0, y, z) for y, z in [(-2, 2.82), (-1.62, 2.89), (-.8, 2.92),
		(.15, 2.89), (1.08, 2.99), (1.68, 3.05), (2, 3.13)]],
		[.43, 1.06, 1.33, 1.39, 1.27, .96, .63], HIDE, seg=22, n=18,
		aspect=[1, .98, .96, .96, .96, .94, 1])
	r.add(tint(back, lambda p, n: mix(DARK, HIDE, smoothstep(1.45, 3.3, p.z))), "body")
	r.bone("tail", (0, -1.97, 3.35), (0, -2.53, 1.3), "body")
	r.add([tube([(0, -1.97, 3.35), (0, -2.43, 2.88), (0, -2.53, 2), (0, -2.6, 1.29)],
		[.145, .092, .058, .05], DARK, seg=7, n=9),
		tuft((0, -2.6, 1.38), (0, -.25, -1), .53, .12, "#302a36")], "tail")
	for s, f, leg in LEGS:
		x, y, bend = .76*s, 1.21*f, -.32*f
		r.bone(leg, (x, y, 2.42), (x, y+bend, 1.42), "root")
		r.bone(leg+"2", (x, y+bend, 1.42), (x, y, .42), leg)
		foot = r.bone(leg+"3", (x, y, .42), (x, y+.35, .12), leg+"2")
		profile = [(0, .414, .05), (.065, .47, .05), (.22, .466, .04),
			(.42, .406, 0), (.68, .365, 0), (1, .385, bend*.55),
			(1.24, .42, bend*.75), (1.42, .445, bend*.82), (1.6, .46, bend*.76),
			(2, .52, bend*.4), (2.47, .62, 0), (2.88, .59, 0), (3.28, .32, 0)]
		ob = surface([[(x+a*cos(tau*i/14), y+d+a*1.13*sin(tau*i/14), z)
			for i in range(14)] for z, a, d in profile], HIDE, closed=True)
		tint(ob, lambda p, n: mix(DARK, HIDE, .3+.65*smoothstep(0, 1.9, p.z)))
		skin(r, ob, lambda p: blend(p.z, [(.7, foot), (1.04, leg+"2"),
			(1.17, leg+"2"), (1.68, leg), (2.4, leg), (3.1, "body")]))
		for a in (-.77, 0, .77):
			r.add(sphere(.145, (x+.408*sin(a), y+.05+.474*cos(a), .153),
				"#c4ad95", (1, .55, .89), seg=8, rot=(0, 0, -degrees(a))), foot)
		cuff = lathe([(.402, .424), (.433, .45), (.433, .496), (.416, .51),
			(.41, .633), (.426, .65), (.426, .69), (.39, .7)],
			(x, y, 0), STEEL, seg=14, scale=(1, 1.15, 1), mat=METAL())
		paint_faces(cuff, lambda p, n: GOLD if p.z < .51 or p.z > .63 else None)
		r.add(cuff, foot)


def ear(r, s):
	name = r.bone("ear"+str(s), (.66*s, 1.99, 3.63), (1.95*s, 1.51, 3.45), "head")
	outline = [(.51, 3.96), (.98, 4.36), (1.56, 4.55), (2.04, 4.49),
		(2.37, 4.21), (2.48, 3.85), (2.4, 3.42), (2.22, 3.2), (2.24, 3.08),
		(1.93, 2.76), (1.79, 2.49), (1.47, 2.25), (1.2, 2.29), (.86, 2.86), (.56, 3.22)]
	rows = []
	for k, depth in [(.18, -.19), (.72, -.12), (1, 0), (.96, .11), (.81, .15),
			(.7, .105), (.39, .055), (.13, .06)]:
		row = []
		for i, (u, v) in enumerate(outline):
			x, z = 1.15+k*(u-1.15), 3.47+k*(v-3.47)
			row.append((s*x, 2.29-.36*(x-.65)+depth+.075*k*sin(i*2.4)+.1*(z-3.5), z))
		rows.append(row)
	ob = surface(rows, HIDE, closed=True, smooth=100)
	colors = [DARK, HIDE, "#99919b", "#a98b94", "#dc9690", PINK, "#a65e68"]
	attr = ob.data.color_attributes["Col"]
	for poly in ob.data.polygons:
		idx = poly.index//len(outline)
		color = colors[idx] if idx < 7 else (DARK if poly.index == 105 else colors[-1])
		for i in poly.loop_indices:
			attr.data[i].color = (*kit.rgb(color), 1)
	skin(r, ob, lambda p: blend(abs(p.x), [(.64, "head"), (1.38, name)]))


def face(r):
	r.bone("head", (0, 1.55, 3.28), (0, 2.67, 3.48), "body")
	skull = sphere(1, (0, 2.26, 3.49), HIDE, (1.055, 1.04, 1.177), seg=24)
	r.add(tint(skull, lambda p, n: mix(DARK, "#9996a0", smoothstep(2.24, 4, p.z))), "head")
	r.add(sphere(1, (0, 2.49, 2.87), DARK, (.74, .72, .61), seg=14), "head")
	for s in SIDES:
		ear(r, s)
		r.add(sphere(1, (.48*s, 2.92, 2.94), HIDE, (.39, .48, .56), seg=14), "head")
		for x, y, z, a, b, c, color in [
			(.748, 2.973, 3.524, .218, .126, .16, DARK),
			(.768, 3.019, 3.523, .163, .113, .117, "#ffdda3"),
			(.787, 3.064, 3.527, .115, .092, .112, "#43231d"),
			(.8, 3.097, 3.534, .083, .071, .09, "#130f1a"),
			(.837, 3.153, 3.578, .031, .023, .03, "#ffffff")]:
			r.add(sphere(1, (s*x, y, z), color, (a, b, c), seg=10, rot=(0, 0, -s*39)), "head")
		r.add(tube([(.54*s, 3.15, 3.62), (.77*s, 3.037, 3.71), (.952*s, 2.82, 3.66)],
			[.057, .105, .039], HIDE, seg=7, n=5), "head")
		path = [(s*x, y, z) for x, y, z in [(.47, 3.05, 2.91), (.62, 3.43, 2.53),
			(.81, 3.88, 2.28), (1, 4.38, 2.25), (1.1, 4.81, 2.47), (1.11, 5.08, 2.89)]]
		ivory = tube(path, [.222, .204, .17, .122, .071, .006], seg=12, n=16,
			up=(1, 0, 0), cap0=False, cap1=False)
		r.add(tint(ivory, lambda p, n: mix("#d3a671", "#fff5d4", smoothstep(3.2, 4, p.y))), "head")
		for i, j, radius in [(0, 1, .231), (1, 2, .213)]:
			a, b = Vector(path[i]), Vector(path[j])
			r.add(aim(cyl(radius, .11, col=GOLD, base=True, seg=12, mat=METAL()),
				a.lerp(b, .61 if not i else .12), b), "head")
	trunk(r)


def trunk(r):
	path = [(0, y, z) for y, z in [(2.83, 3.7), (3.21, 3.25), (3.37, 2.7),
		(3.39, 2.12), (3.33, 1.58), (3.45, 1.07), (3.82, .78), (4.17, .86), (4.34, 1.14)]]
	names = ["head"]
	for i in range(1, 8):
		names.append(r.bone("trunk%d" % i, path[i], path[i+1], names[-1]))
	points = spline(list(map(Vector, path)), 48)
	radii = spline([.49, .43, .344, .287, .25, .215, .181, .148, .152], 48)
	for i in range(5, 44, 3):
		radii[i] *= .935
	ob = tube(points, radii, HIDE, seg=14, up=(1, 0, 0), cap0=False, cap1=False)
	tint(ob, lambda p, n: mix(DARK, HIDE, .43 if min(range(49),
		key=lambda j: (p-points[j]).length_squared)%3 == 2 else 1))
	def weights(p):
		i = min(range(49), key=lambda j: (p-points[j]).length_squared)
		return blend(i/6, [(k+.5, name) for k, name in enumerate(names)])
	skin(r, ob, weights)
	for s in SIDES:
		r.add(sphere(.059, (s*.068, 4.345, 1.142), "#352638", (1, 1, .4),
			seg=7, rot=(-26, 0, 0)), names[-1])


def plate(r, bone, point, flip=False):
	# Латунная окантовка идёт по самому краю каждого выгнутого щитка.
	rows = [[point(i/5, t) for i in range(-5, 6)] for t in (0, .12, .5, .92, 1)]
	if flip:
		rows.reverse()
	ob = surface(rows, STEEL, True)
	for face in ob.data.polygons:
		if face.index//10 in (0, 3) or face.index%10 in (0, 9):
			for i in face.loop_indices:
				ob.data.color_attributes["Col"].data[i].color = (*kit.rgb(GOLD), 1)
	r.add(ob, bone)
	for u in (-.66, .66):
		r.add(stud(point(u, .46)), bone)


def harness(r):
	for i in range(3):
		def brow(u, t):
			a = .03+.43*i+.46*t-.18*(1-u*u)
			b = u*(.555+.21*i)
			return (1.14*sin(b), 2.26+1.17*cos(b)*cos(a)+(.13+.14*(1-t) if i == 0 else .13)*(1-u*u),
				3.49+1.26*cos(b)*sin(a))
		plate(r, "head", brow, True)
	r.add([sphere(1, (0, 3.565, 3.9), GOLD, (.173, .078, .246), seg=8, mat=METAL()),
		sphere(1, (0, 3.617, 3.9), RED, (.117, .059, .183), seg=8)], "head")
	for s in SIDES:
		r.add(sphere(1, (1.21*s, .92, 2.82), "#492634", (.33, .63, .74), seg=10), "body")
		for i in range(3):
			def shoulder(u, t):
				z = 2.13+.367*i+.39*t+.21*u*u
				return (s*(1.433+.059*i-.16*u*u+.072*(1-t)), .923+u*(.53+.03*i), z)
			plate(r, "body", shoulder, s < 0)
		# Попона огибает спину, нижняя кромка провисает между кистями.
		def hem(j):
			return 2.34+.12*cos(j*pi/4)+.08*abs(j/8-1)
		rows = []
		for x, z in [(1.41, 0), (1.42, .09), (1.425, .15), (1.42, .19),
				(1.41, .29), (1.393, .65), (1.29, 1.15), (1.05, 1.55), (.7, 1.88), (0, 2.06)]:
			rows.append([(s*(x+.028*cos(j*pi/2)), -1.82+.16*j,
				z+hem(j)*(1-min(z, 1))+2.32*min(z, 1)) for j in range(17)])
		cloth = surface(rows if s > 0 else rows[::-1], RED)
		for p in cloth.data.polygons:
			k, j = divmod(p.index, 16)
			k = k if s > 0 else 8-k
			color = GOLD if k in (0, 2) or j in (0, 15) else (WINE if k == 1 or j%4 == 2 else RED)
			for li in p.loop_indices:
				cloth.data.color_attributes["Col"].data[li].color = (*kit.rgb(color), 1)
		r.add(cloth, "body")
		for j in (4, 12):
			p = (s*1.44, -1.82+.16*j, hem(j))
			r.add([stud(p, .085), tuft(p, (0, 0, -1), .35, .082, GOLD)], "body")
		for j in (4, 8, 12):
			y = -1.82+.16*j
			for a, color, x in [(.235, GOLD, 1.44), (.154, WINE, 1.46)]:
				r.add(cyl(a, .035, (s*x, y, 2.99), color, seg=4, rot=(0, 90, 0)), "body")


def tower(r):
	r.bone("tower", (0, -.31, 4.17), (0, -.31, 5.5), "body")
	def board(at, dims, col=OAK, bevel=0, metal=False):
		r.add(box(dims, at, col, bevel=bevel, seg=1, mat=METAL() if metal else None), "tower")
	board((0, -.34, 4.22), (2.37, 2.86, .28), OAK, .065)
	board((0, -.34, 4.41), (2.55, 3.01, .14), STEEL, .028, True)
	board((0, -.34, 4.49), (2.54, 3, .046), GOLD)
	for s in SIDES:
		for y in (-1.68, 1):
			board((1.105*s, y, 5.27), (.208, .21, 1.82), OAK, .028)
			for z in (4.65, 5.93):
				board((1.105*s, y, z), (.245, .25, .215), STEEL, .014, True)
				r.add(stud((1.23*s, y, z)), "tower")
		for j in range(6):
			z = 4.623+.247*j
			c = ("#96522c", "#804125", "#ae6536")[j%3]
			# Боковые щели прорезаны насквозь, передняя амбразура шире.
			for y, w in ([(-1.31, .54), (-.34, .79), (.63, .54)] if j in (3, 4) else [(-.34, 2.5)]):
				board((s*1.075, y, z), (.144, w, .238), c)
			if j in (2, 3, 4, 5):
				board((s*.749, 1, z), (.518, .16, .238), c)
			elif s == 1:
				board((0, 1, z), (2.08, .16, .238), c)
			if s == 1:
				board((0, -1.68, z), (2.08, .16, .238), c)
		board((s*1.163, -.34, 5.25), (.08, .146, 1.5), STEEL, .012, True)
		for z in (4.71, 5.09, 5.81):
			r.add(stud((1.21*s, -.34, z)), "tower")
		board((s*.48, .31, 4.9), (.184, 1.23, .79), OAK, .04)
		r.add([cyl(.045, 1.07, (s*1.103, -1.68, 6.39), BRONZE, seg=8, mat=METAL()),
			spike((s*1.103, -1.68, 6.84), (s*1.103, -1.68, 7), .087, GOLD, mat=METAL())], "tower")
		for side in SIDES:
			rows = []
			for i in range(8):
				u = i/7
				rows.append([(s*(1.1+.41*u+.102*sin(6*u)), -1.68-u*1.04,
					6.58+.057*sin(5*u)+side*v*(.236-.046*u)-.17*u*u+
					side*.135*u**6) for v in (0, .83, 1)])
				rows[-1][0] = (rows[-1][0][0], rows[-1][0][1]+.298*u**5, rows[-1][0][2]-side*.135*u**6)
			for grid in (rows, rows[::-1]):
				flag = surface(grid, RED)
				for p in flag.data.polygons:
					if p.index%2:
						for li in p.loop_indices:
							flag.data.color_attributes["Col"].data[li].color = (*kit.rgb(GOLD), 1)
				r.add(flag, "tower")
	board((0, -.34, 6.04), (2.49, 2.99, .135), STEEL, .024, True)
	board((0, -.34, 6.125), (2.55, 3.04, .055), GOLD)
	# Низкая четырёхскатная кровля с гребнем.
	for k in range(3):
		rows = []
		for t in (k/3, (k+1)/3):
			rows.append([(s*(1.34-1.19*t), -.34+f*(1.56-1.02*t), 6.15+.46*t-.027*k)
				for s, f in [(-1, -1), (1, -1), (1, 1), (-1, 1)]])
		r.add(surface(rows, ("#622439", "#902132", "#b52a34")[k], closed=True, smooth=20), "tower")
	board((0, -.34, 6.566), (.35, 1.18, .112), BRONZE, .033, True)
	r.bone("barrel", (0, -.7, 5.5), (0, MUZZLE, 5.5), "tower")
	profile = [(0, -.83), (.27, -.76), (.412, -.56), (.413, .25), (.36, 1.22),
		(.346, 1.31), (.284, 2.98), (.304, 3.21), (.417, 3.48), (.425, 3.6),
		(.398, MUZZLE), (.27, MUZZLE), (.243, 3.59), (.207, 3.3), (.19, 2.76), (0, 2.76)]
	gun = lathe(profile, (0, 0, 5.5), BRONZE, seg=20, rot=(-90, 0, 0), mat=METAL())
	paint_faces(gun, lambda p, n: "#281d24" if p.y > 2.7 and hypot(p.x, p.z-5.5) < .255
		else (GOLD if p.y > 3.49 else None))
	r.add(gun, "barrel")
	for y, a, w in [(-.44, .444, .14), (.44, .421, .14), (1.32, .392, .14),
			(1.55, .358, .058), (2.98, .327, .086), (3.13, .336, .055)]:
		r.add(lathe([(a-.053, -w/2), (a, -w/2), (a, w/2), (a-.053, w/2)],
			(0, y, 5.5), GOLD, seg=17, rot=(-90, 0, 0), mat=METAL(), cap=False), "barrel")


def gait(t, f, s):
	# Задняя нога опережает переднюю той же стороны на четверть периода.
	p = (t-(.5 if s < 0 else 0)-(.25 if f > 0 else 0))%1
	stance = .65
	u = max(0, (p-stance)/(1-stance))
	return STRIDE*(stance/2-p+u*u*(3-2*u)), .245*sin(pi*u)**2


def animate(r, name, frames):
	keys = {}
	def key(bone, *v):
		keys.setdefault(bone, []).append((frame, v))
	strike = curve([(0, (0, 0, 0)), (.31, (9, -.13, -13)), (.42, (6, -.09, -5)),
		(.55, (-14, .32, 40)), (.64, (-8, .24, 31)), (.83, (3, 0, -4)), (1, (0, 0, 0))], False)
	fall = curve([(0, (0, 0)), (.28, (5, .24)), (.49, (24, .49)), (.76, (94, .61)),
		(.86, (87, .58)), (1, (91, .59))], False)
	walk, dead = name == "walk", name == "death"
	for frame in range(frames+1):
		t = frame/frames
		w = tau*t
		nod, reach, swing = strike(t) if name == "attack" else (0, 0, 0)
		roll, sink = fall(t) if dead else (0, 0)
		dy = reach*.58
		dz = (-.034+.031*cos(2*w-.6) if walk else 0)-sink-abs(reach)*.32
		key("root.loc", 0, dy, dz)
		key("root", 0, roll, 0)
		rhythm = sin(w) if walk or name == "idle" else 0
		key("body", nod*.24, rhythm*(2 if walk else .46), 0)
		key("body.loc", 0, 0, .037*rhythm if name == "idle" else 0)
		key("tower", -.17*nod, rhythm*(1.45 if walk else .3), 0)
		key("head", nod+rhythm*2-23*sink, 0, rhythm*2)
		key("head.loc", 0, reach*.42, 0)
		key("tail", -15*sink, rhythm*17, 0)
		for s in SIDES:
			key("ear"+str(s), 0, s*sink*18, s*(rhythm*8-nod*.32+(58 if s < 0 else -98)*sink))
		for i in range(1, 8):
			lag = sin(w-i*.51) if walk or name == "idle" else 0
			key("trunk%d" % i, lag*(2+i*.43)+swing*(.85 if i == 1 else .39 if i < 5 else -.61)
				+sink*(12 if i < 4 else -7), rhythm*2, 0)
		for s, f, leg in LEGS:
			y, z = gait(t, f, s) if walk else (0, 0)
			# Два звена одинаковой длины. Стопа компенсирует оба поворота.
			y -= dy
			h = 2+dz-z
			angle = degrees(atan2(y, h))
			bend = -f*degrees(acos(min(1, hypot(h, y)/(2*hypot(1, .32))))-atan(.32))
			key(leg, angle+bend, 0, 0)
			key(leg+"2", -2*bend, 0, 0)
			key(leg+"3", bend-angle, 0, 0)
	r.action(name, frames, keys)
	if dead:
		# При перевороте точка опоры переходит со стоп на бок и край башни.
		ground = []
		for frame, (x, y, z) in keys["root.loc"]:
			low = min(p.z for p in posed(r, name, frame))
			ground.append((frame, (x, y, z-low)))
		ad = r.ob.animation_data
		ad.action = bpy.data.actions[name]
		root = r.ob.pose.bones["root"]
		for frame, loc in ground:
			root.location = root.bone.matrix_local.to_3x3().inverted() @ Vector(loc)
			root.keyframe_insert("location", frame=frame)
		ad.action = None
		root.location = (0, 0, 0)


def preview(r, specs):
	# Cycles на CPU работает и без устройства Metal.
	scene = bpy.context.scene
	scene.render.engine = "CYCLES"
	scene.cycles.device = "CPU"
	scene.cycles.samples = 5
	scene.cycles.max_bounces = 2
	scene.cycles.use_denoising = True
	scene.view_settings.view_transform = "Standard"
	scene.world = bpy.data.worlds.new("Sky")
	scene.world.color = (.53, .61, .74)
	sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
	scene.collection.objects.link(sun)
	sun.rotation_euler = (.65, .44, 2.55)
	sun.data.energy = 3
	sun.data.angle = .16
	cam = bpy.data.objects.new("View", bpy.data.cameras.new("View"))
	scene.collection.objects.link(cam)
	scene.camera = cam
	cam.data.type = "ORTHO"
	ad = r.ob.animation_data
	for track in ad.nla_tracks:
		track.mute = True
	os.makedirs(kit.PREVIEW, exist_ok=True)
	for label, spec in specs:
		frame = spec.get("frame", 0)
		ad.action = bpy.data.actions[spec.get("action", label)]
		scene.frame_set(frame)
		mesh = r.mesh.evaluated_get(bpy.context.evaluated_depsgraph_get())
		points = [v.co.copy() for v in mesh.data.vertices]
		yaw, pitch = (spec[k]*pi/180 for k in ("yaw", "pitch"))
		direction = Vector((sin(yaw)*cos(pitch), cos(yaw)*cos(pitch), sin(pitch)))
		q = (-direction).to_track_quat("-Z", "Y")
		lo, hi = bounds([q.inverted() @ p for p in points])
		cam.rotation_euler = q.to_euler()
		cam.location = q @ ((lo+hi)/2)+direction*24
		w, h = spec.get("size", (880, 680))
		scene.render.resolution_x, scene.render.resolution_y = w, h
		cam.data.ortho_scale = max(hi.x-lo.x, (hi.y-lo.y)*w/h)*1.1
		scene.render.filepath = os.path.join(kit.PREVIEW, "elephant_"+label+".png")
		bpy.ops.render.render(write_still=True)
		print("PREVIEW", scene.render.filepath)


def verify(r):
	assert tris(r.mesh) <= 15000
	feet = {}
	for s, f, leg in LEGS:
		group = r.mesh.vertex_groups[leg+"3"].index
		feet[s, f] = [v.index for v in r.mesh.data.vertices if v.co.z < .001
			and any(g.group == group for g in v.groups)]
	error = 0
	for frame in range(41):
		points = posed(r, "walk", frame)
		for (s, f), indices in feet.items():
			dy, z = gait(frame/40, f, s)
			error = max(error, *(abs(points[i].z-z) for i in indices),
				*(abs(points[i].y-r.mesh.data.vertices[i].co.y-dy) for i in indices))
	print("WALK max foot error %.6f m" % error)
	assert error < .002
	for name, last in [("idle", 80), ("walk", 40), ("attack", 40)]:
		assert max((p-q).length for p, q in zip(posed(r, name, 0), posed(r, name, last))) < .0001


def main():
	scene = reset()
	scene.render.fps = 25
	r = Rig("elephant")
	for build in (body, face, harness, tower):
		build(r)
		print(build.__name__, sum(tris(ob) for ob in r._parts))
	r.build()
	size(r)
	for name, length in [("idle", 80), ("walk", 40), ("attack", 40), ("death", 50)]:
		animate(r, name, length)
		check(r, name, [0, int(length*.55), length])
	verify(r)
	export(r.name, r.ob)
	if "preview" in sys.argv:
		preview(r, [
			("idle", dict(yaw=36, pitch=16, size=(900, 900))),
			("front", dict(yaw=3, pitch=6, action="idle")),
			("rear", dict(yaw=138, pitch=33, action="walk", frame=24)),
			("walk", dict(yaw=81, pitch=9, frame=3)),
			("attack", dict(yaw=61, pitch=11, frame=22)),
			("death", dict(yaw=-25, pitch=38, frame=50)),
		])


if __name__ == "__main__":
	main()
