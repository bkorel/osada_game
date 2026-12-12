"""Орк-знаменосец. Сборка отдельно от рядового: tools/blender.sh foes_banner_orc.py [preview]."""

import math
import os
import sys
from unittest.mock import patch

import bpy
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import foes_orc
from foes_rig import Foe, P, MAT, METAL, RUST_DARK, box, cyl, finish, join, kit, smooth, tris, tube


SOCKET = (0, -0.31, 1.31)
BAR = (0, -0.41, 3.19)
HEM = (0, -0.41, 2.64)
RED = "#cf2424"
BLOOD = "#851628"
TRIM = "#ffb72e"
IVORY = "#fff3c4"


def cloth():
	"""Рисунок входит в саму сетку. При изгибе ни просветов, ни наложенных друг на друга граней."""
	points, faces, colors = [], [], []

	def shape(color, coords):
		# Триангулятор определяет внутреннюю сторону контура по обходу.
		area = sum(x*y1 - y*x1 for (x, y), (x1, y1) in zip(coords, coords[1:] + coords[:1]))
		if area < 0:
			coords.reverse()
		faces.append(list(range(len(points), len(points) + len(coords))))
		points.extend(Vector(p) for p in coords)
		colors.append(color)

	# Координаты на выкройке от середины перекладины, вниз — положительное направление.
	shape(RED, [(-.52, .03), (.52, .03), (.52, .77), (.48, .74), (.50, .98),
				(.33, .85), (.29, .96), (.25, .92), (0, 1.12), (-.28, .90),
				(-.33, .85), (-.51, 1.01), (-.47, .77), (-.52, .81)])
	shape(BLOOD, [(-.52, .03), (.52, .03), (.52, .14), (-.52, .14)])
	shape(TRIM, [(-.48, .10), (.48, .10), (.48, .14), (-.48, .14)])
	for s in (-1, 1):
		shape(TRIM, [(s*x, y) for x, y in [(.48, .10), (.45, .14), (.45, .59), (.48, .71)]])
		shape(IVORY, [(s*x, y) for x, y in [(.16, .40), (.31, .35), (.41, .18),
										  (.39, .42), (.21, .56)]])
		shape(TRIM, [(s*x, y) for x, y in [(.34, .71), (0, .94), (0, 1.01)]])
	shape(IVORY, [(-.24, .38), (-.14, .26), (0, .22), (.14, .26), (.24, .38),
				  (.21, .61), (.15, .64), (.12, .83), (.06, .69), (0, .76),
				  (-.06, .69), (-.12, .83), (-.15, .64), (-.21, .61)])
	for s in (-1, 1):
		shape(P.black, [(s*x, y) for x, y in [(.03, .52), (.18, .43), (.16, .56), (.06, .59)]])
	shape(P.black, [(0, .56), (.044, .65), (-.044, .65)])
	# Промежуточные точки позволяют складкам пройти и через рисунок.
	points.extend(Vector((i*.1, j*.13)) for i in range(-5, 6) for j in range(1, 9))
	verts, _, triangles, _, _, layers = delaunay_2d_cdt(points, [], faces, 0, 1e-5)
	coords, indices, dyes = [], [], []
	for side in (-1, 1):
		offset = len(coords)
		for x, d in verts:
			fold = math.sin(11*x + 3*d) * .045 + math.sin(18*x - 4*d) * .022
			coords.append((x, BAR[1] + side*.004 + d*(fold-.07), BAR[2]-d))
		for tri, layer in zip(triangles, layers):
			if 0 in layer:
				indices.append([i + offset for i in tri[::side]])
				dyes.append(colors[max(layer)])
	me = bpy.data.meshes.new("banner")
	me.from_pydata(coords, [], indices)
	ob = bpy.data.objects.new("banner", me)
	bpy.context.scene.collection.objects.link(ob)
	me.materials.append(MAT())
	attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
	me.color_attributes.active_color = attr
	for poly, dye in zip(me.polygons, dyes):
		poly.use_smooth = True
		for i in poly.loop_indices:
			attr.data[i].color = (*kit.rgb(dye), 1)
	return ob


def streamer(side):
	"""Боковые ленты видны, когда полотно стоит ребром к камере."""
	rows = [(0, 0, .05), (.18, .10, .105), (.34, .27, .112),
			(.43, .32, .114), (.47, .34, .11), (.66, .39, .105)]
	coords, indices = [], []
	for direction in (-1, 1):
		start = len(coords)
		for j, (back, down, width) in enumerate(rows):
			for sign in (-1, 1):
				x = side * (.59 + .13 * back + .035 * math.sin(7 * back)) + direction * .004
				coords.append((x, BAR[1] - back - sign * width * .6, BAR[2] - down + sign * width))
			i = start + 2*j
			if j:
				indices.append([i-2, i, i+1, i-1][::-direction])
	me = bpy.data.meshes.new("streamer")
	me.from_pydata(coords, [], indices)
	ob = bpy.data.objects.new("streamer", me)
	bpy.context.scene.collection.objects.link(ob)
	me.materials.append(MAT())
	kit.paint(ob, RED)
	kit.paint_faces(ob, lambda c, n: TRIM if -.89 < c.y < -.83 else None)
	return ob


def standard(b):
	# Горловина на пересечении спинных ремней. Рогатая развилка оставляет рисунок открытым со спины.
	b.add(box((.24, .15, .33), at=(0, -.227, 1.29), col=P.leather_dark, bevel=.035, seg=1), "chest")
	for z in (1.18, 1.40):
		b.add(box((.185, .19, .053), at=(0, -.295, z), col=P.brass, bevel=0, mat=METAL()), "chest")
	mast = b.prop("standard", SOCKET)
	b.add(tube([(0, -.31, 1.09), (0, -.37, 2.03)], [.048, .058], col=P.wood_dark, seg=8), mast)
	for z in (1.57, 1.67, 1.97):
		b.add(cyl(.064, .06, at=(0, -.31 - .064*(z-1.09), z), col=P.gold, seg=8, mat=METAL()), mast)
	b.add(cyl(.038, 1.31, at=BAR, rot=(0, 90, 0), col=P.wood, seg=8), mast)
	for s in (-1, 1):
		b.add(tube([(0, -.37, 1.99), (.46*s, -.41, 2.13), (.59*s, -.41, 2.33),
					(.59*s, -.41, 3.19)], [.054, .043, .034, .032], col=RUST_DARK, seg=7), mast)
		b.add(tube([(.59*s, -.41, 3.17), (.58*s, -.41, 3.31), (.49*s, -.41, 3.47)],
				   [.072, .052, 0], col=P.bone, seg=7), mast)
		b.add(cyl(.077, .081, at=(.59*s, -.41, 3.19), col=P.gold, seg=8, mat=METAL()), mast)
		for x in (.17, .45):
			b.add(box((.085, .09, .12), at=(x*s, -.41, 3.17), col=RED, bevel=.012, seg=1), mast)
	top = b.prop("banner", BAR, mast)
	end = b.prop("hem", HEM, top)
	tails = b.prop("streamers", BAR, top)
	for side in (-1, 1):
		b.add(streamer(side), tails)
	flag = cloth()
	b.add(flag, top)
	# Верх на петлях, подол подхватывает движение с запозданием.
	hem = flag.vertex_groups.new(name=end)
	for v in flag.data.vertices:
		weight = smooth((HEM[2] + .20 - v.co.z) / .42)
		if weight > 0:
			hem.add([v.index], weight, "REPLACE")
			flag.vertex_groups[top].add([v.index], 1 - weight, "REPLACE")


class BannerOrc(Foe):
	def __init__(self, name, **spec):
		super().__init__("banner_orc", **spec)

	def mark(self):
		# Освобождаем место под знамя только на теле, до добавления морды, доспехов и оружия.
		super().mark()
		body = join(self.rig._parts, "body")
		self.rig._parts = [body]
		mod = body.modifiers.new("body", "DECIMATE")
		mod.ratio = .57
		bpy.context.view_layer.objects.active = body
		bpy.ops.object.modifier_apply(modifier=mod.name)
		return self

	def build(self):
		standard(self)
		super().build()
		assert tris(self.rig.mesh) <= 9000
		return self

	def act(self, name, length, fn, **kwargs):
		def waving(f):
			q = fn(f)
			phase = math.tau * f / length
			fall = smooth((f - 10) / 6) if name == "death" else 0
			amp = (1 - fall) * (3 if name == "idle" else 5)
			# В падении шарнир укладывает раму плашмя. Из-за опоры под спиной пятки нужно опустить.
			if fall:
				q["spine"] = (q["spine"][0] - 13 * fall, 0, 0)
				for leg, drop in (("leg_l", 26.6), ("leg_r", 21.8)):
					(x, y, z), knee, foot = q[leg]
					q[leg] = ((x - drop * fall, y, z), knee, foot)
				tilt = q["root"][0] - 90 + q["spine"][0] + 3
				q["standard"] = (SOCKET, (-fall * tilt, 0, 0))
			q["banner"] = (BAR, (amp * math.sin(phase) + 7 * fall, 0, 0))
			q["streamers"] = (BAR, (amp * 1.5 * math.sin(phase - .8) + 62 * fall, 0, 0))
			q["hem"] = (HEM, (amp * 2 * math.sin(phase - 1.4), 0, amp * math.sin(phase - .7)))
			return q
		return super().act(name, length, waving, **kwargs)


def banner_orc():
	# orc() собирает тело и запекает все четыре клипа за один вызов.
	# Подменяем класс и рост только на время этой сборки. Обычный orc.glb не экспортируется.
	with patch.multiple(foes_orc, Foe=BannerOrc, finish=lambda b, h, pose: finish(b, 2.1, pose)):
		foes_orc.orc()


if __name__ == "__main__":
	banner_orc()
