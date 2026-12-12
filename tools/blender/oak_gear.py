"""Сменные части стража с дубовым листом (рост с плюмажем 2,25 м).

Каждый вызов создаёт один независимый объект без родителя с единичной
матрицей. Координаты в метрах, Z вверх, герой смотрит в +Y.
Предпросмотр без экспорта: tools/blender.sh oak_gear.py /tmp/osada-g1/gear.png
"""

import math
import os
import sys

import bmesh
import bpy

if __name__ == "__main__":
	sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import kit
from kit import P, mix


_BLUE = mix(P.cloth_blue, P.roof_blue, .38)
_NAVY = mix(P.roof_blue, P.black, .45)
_LIGHT = mix(P.gold, P.white, .36)
_SHADE = mix(P.brass, P.leather_dark, .38)


class _Surface:
	"""Грани с разными оттенками одного материала, без текстур и лишних слотов."""

	def __init__(self):
		self.bm = bmesh.new()
		self.colors = self.bm.loops.layers.float_color.new("Col")

	def point(self, x, y, z):
		return self.bm.verts.new((x, y, z))

	def face(self, verts, color):
		f = self.bm.faces.new(verts)
		for loop in f.loops:
			tint = color[loop.vert] if isinstance(color, dict) else color
			loop[self.colors] = (*kit.rgb(tint), 1.0)

	def strip(self, a, b, color, closed=False):
		for i in range(len(a) if closed else len(a) - 1):
			j = (i + 1) % len(a)
			self.face((a[i], a[j], b[j], b[i]), color)

	def finish(self, name, material, smooth=0):
		bm = self.bm
		bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
		if smooth:
			for f in bm.faces:
				f.smooth = True
			for e in bm.edges:
				e.smooth = e.calc_face_angle(0) < math.radians(smooth)
		mesh = bpy.data.meshes.new(name)
		bm.to_mesh(mesh)
		bm.free()
		mesh.color_attributes.active_color = mesh.color_attributes["Col"]
		mesh.materials.append(material)
		ob = bpy.data.objects.new(name, mesh)
		bpy.context.scene.collection.objects.link(ob)
		return ob


def _oak_leaf():
	# У каждой лопасти своя грань с узкой тёмной прожилкой от центрального сгиба.
	# Точки идут от черенка к макушке, в миллиметрах в плоскости щита.
	lobes = (
		(-143, [(31, -138), (61, -124), (76, -112), (78, -99), (69, -91), (45, -94)]),
		(-87, [(60, -82), (122, -49), (148, -25), (153, 0), (139, 14),
				(113, 15), (74, 3), (68, 11)]),
		(-7, [(83, 33), (126, 62), (141, 88), (138, 110), (121, 121),
			  (98, 118), (62, 100), (55, 107)]),
		(92, [(63, 126), (87, 155), (88, 178), (77, 194), (61, 196), (31, 186)]),
	)
	s = _Surface()

	def front(x, z):
		# Рельеф повторяет изгиб щита, с более высоким ребром по центру.
		return s.point(x / 1000, .165 - abs(x) * .000215, z / 1000)

	base = front(0, -221)
	top = front(0, 254)
	mid = [(front(0, z - 4), front(0, z + 4)) for z, _ in lobes]
	sides = []
	for sign, gold in ((1, mix(P.gold, _LIGHT, .55)), (-1, P.gold)):
		edge = [front(10 * sign, -216), front(13 * sign, -155)]
		s.face((base, *edge, mid[0][0]), gold)
		for k, (_, points) in enumerate(lobes):
			lo, hi = mid[k]
			for i, (x, z) in enumerate(points):
				v = front(sign * x, z)
				if i == 2:
					s.face((lo, hi, edge[-1]), _SHADE)
				s.face((lo if i < 2 else hi, edge[-1], v), gold)
				edge.append(v)
			if k + 1 < len(mid):
				s.face((hi, mid[k + 1][0], edge[-1]), gold)
		crown = [front(sign * x, z) for x, z in ((33, 224), (23, 245))]
		s.face((mid[-1][1], edge[-1], *crown, top), gold)
		sides.append(edge + crown)
	outline = [base] + sides[0] + [top] + sides[1][::-1]
	back = [s.point(v.co.x, v.co.y - .030, v.co.z) for v in outline]
	s.strip(outline, back, P.brass, closed=True)
	n = len(back) // 2
	s.face(back[:n + 1], _SHADE)
	s.face(back[n:] + [back[0]], _SHADE)
	leaf = s.finish("oak_leaf", kit.METAL())
	rib = kit.lathe([(0, -.207), (.007, -.122), (.005, .102), (0, .246)],
					(0, .165, 0), P.brass, seg=4, mat=kit.METAL(), smooth=0)
	return kit.join([leaf, rib], "oak_leaf")


def make_shield():
	"""Ноль в центре скобы, лист смотрит в +Y, верх +Z. На спине развернуть вокруг Z на 180°."""
	half = [(0, .39), (.14, .352), (.30, .28),
			(.296, .081), (.271, -.064), (.229, -.18), (.16, -.29),
			(.085, -.376), (0, -.45)]
	outline = half + [(-x, z) for x, z in half[-2:0:-1]]
	s = _Surface()

	def ring(scale, y):
		return [s.point(x * scale, y - .145 * abs(x) * scale, z * scale)
				for x, z in outline]

	# Поле и кайма образуют одну оболочку. Сгиб по оси Z проходит от вершины до носка.
	rear = ring(.973, .092)
	prev = rear
	for scale, depth, color in ((1, .104, _SHADE), (1, .148, P.brass), (.974, .159, _LIGHT),
								(.88, .159, P.gold), (.855, .15, P.brass), (.855, .14, _SHADE)):
		cur = ring(scale, depth)
		s.strip(prev, cur, color, closed=True)
		prev = cur
	# Поле светлее у верхней кромки, внизу синяя эмаль уходит в тень.
	enamel = {v: mix(_NAVY, P.cloth_blue, .65 + .85 * v.co.z) for v in prev}
	for loop, color in ((rear, _NAVY), (prev, enamel)):
		n = len(half)
		s.face(loop[:n], color)
		s.face(loop[n - 1:] + [loop[0]], color)
	parts = [s.finish("oak_panel", kit.METAL()), _oak_leaf()]
	for x, z in [(0, .36), (0, -.414)] + [
		(sign * x, z) for sign in (-1, 1)
		for x, z in ((.133, .322), (.27, .253), (.27, .07), (.214, -.145), (.12, -.295))
	]:
		parts.append(kit.lathe([(.015, -.003), (0, .012)],
							   (x, .159 - .145 * abs(x), z), _LIGHT, seg=6,
							   rot=(-90, 0, 0), mat=kit.METAL()))
	parts.append(kit.cyl(.024, .226, col=P.leather_dark, seg=8, mat=kit.LEATHER()))
	for z in (-.097, .097):
		parts.append(kit.box((.052, .111, .032), (0, .043, z), P.brass, bevel=0, mat=kit.METAL()))
	return kit.join(parts, "shield_back")


def _blade():
	s = _Surface()
	steel = mix(P.steel, P.white, .48)
	shadow = mix(P.steel, P.iron, .23)
	edge = mix(P.steel, P.white, .79)
	colors = (edge, edge, steel, shadow, edge, edge, steel, shadow)
	section = ((1, 0), (.76, .46), (0, 1), (-.76, .46),
			   (-1, 0), (-.76, -.46), (0, -1), (.76, -.46))
	prev = None
	for z, width, depth in ((-.116, .054, .021), (-.82, .041, .014), (-.947, .026, .011)):
		cur = [s.point(x * width, y * depth, z) for x, y in section]
		if prev is None:
			s.face(cur, P.steel)
		else:
			for i, color in enumerate(colors):
				s.face((prev[i - 1], prev[i], cur[i], cur[i - 1]), color)
		prev = cur
	tip = s.point(0, 0, -1.04)
	for i, color in enumerate(colors):
		s.face((prev[i - 1], prev[i], tip), color)
	return s.finish("oak_steel", kit.METAL())


def _guard():
	s = _Surface()
	half = [(0, -.107, .031), (.109, -.12, .02), (.126, -.12, .037), (.151, -.135, .012)]
	prev = None
	for x, z, h in [(-x, z, h) for x, z, h in half[:0:-1]] + half:
		cur = [s.point(x, y, z + dz * h) for y, dz in
			   ((0, 1), (.032, .57), (.032, -.57), (0, -1), (-.032, -.57), (-.032, .57))]
		if prev is None:
			s.face(cur, P.brass)
		else:
			for i, color in enumerate((_LIGHT, _LIGHT, P.gold, P.brass, P.brass, P.gold)):
				s.face((prev[i - 1], prev[i], cur[i], cur[i - 1]), color)
		prev = cur
	s.face(prev, P.brass)
	return s.finish("oak_guard", kit.METAL())


def make_sword():
	"""Ноль в середине хвата, остриё вдоль −Z, гарда по X. Для пояса вызвать повторно."""
	metal = kit.METAL()
	grip = kit.lathe([(.036 - .004 * abs(i - 2) / 3, -.087 + i * .034) for i in range(6)],
					 col=P.leather, seg=6, mat=kit.LEATHER(), smooth=70)
	kit.paint_faces(grip, lambda c, n: P.leather_dark if round(c.z / .034) % 2 else None)
	pommel = kit.lathe([(.035, .074), (.048, .111), (.05, .139), (.035, .168), (0, .18)],
					   col=P.gold, seg=8, mat=metal, smooth=75)
	stud = kit.lathe([(0, -.045), (.017, -.031), (.017, .031), (0, .045)],
					 (0, 0, -.107), _LIGHT, seg=6, rot=(90, 0, 0), mat=metal)
	return kit.join([_blade(), _guard(), stud, grip, pommel], "sword_hand")


def make_cape():
	"""Ноль в середине верхнего края у спины. Плечи по X, ткань уходит назад (−Y) и вниз."""
	# Полуширина, отступ от спины, спуск плеч, провис середины, глубина складок.
	# У ворота складки поперечные, к подолу расходятся веером.
	rows = (
		(.225, .000, .018, -.018, .000),
		(.248, .084, .046, .066, .006),
		(.256, .044, .07, .099, .010),
		(.267, .135, .096, .151, .014),
		(.28, .082, .128, .18, .018),
		(.322, .145, .36, .18, .042),
		(.357, .213, .69, .125, .06),
		(.4, .313, 1.01, .07, .079),
	)
	s = _Surface()
	layers = []
	# Запекаем тени в ложбинах и под напуском ворота, чтобы складки читались издали.
	shades = (.32, .03, .81, .02, .91, .26, .08, .08)
	tints = {}
	for lining in (False, True):
		layer = []
		for (width, offset, drop, sag, folds), shade in zip(rows, shades):
			line = []
			for i in range(-8, 9):
				u = i / 8
				drape = 1 - abs(u) ** 1.5
				wave = math.cos(4 * math.pi * u + .36 * u)
				y = -offset * (.47 + .53 * drape) - folds * wave
				z = -drop - sag * drape + .18 * folds * wave
				line.append(s.point(width * u, y + (.012 if lining else 0), z))
				dark = min(1, shade + (1 - wave) * min(.29, folds * 6))
				tints[line[-1]] = _NAVY if lining else mix(_BLUE, _NAVY, dark)
			if layer:
				s.strip(layer[-1], line, tints)
			layer.append(line)
		layers.append(layer)
	outer, inner = layers
	for i in (0, -1):
		s.strip(outer[i], inner[i], tints)
		s.strip([r[i] for r in outer], [r[i] for r in inner], tints)
	return s.finish("cape", kit.CLOTH(), smooth=78)


def _preview(path):
	scene = kit.reset()
	shield, sword, cape = make_shield(), make_sword(), make_cape()
	belt = make_sword()
	belt.name = "sword_belt"
	assert belt.data != sword.data and kit.tris(belt) == kit.tris(sword)
	belt.hide_render = True
	parts = [shield, sword, cape, belt]
	assert set(scene.objects) == set(parts)
	assert all(a.co == b.co for a, b in zip(sword.data.vertices, belt.data.vertices, strict=True))
	total = sum(kit.tris(ob) for ob in parts)
	assert total <= 1800, total
	for ob in parts:
		col = ob.data.color_attributes.active_color
		assert col.name == "Col" and col.domain == "CORNER" and col.data_type == "FLOAT_COLOR"
		assert all(d.color[3] == 1 for d in col.data)
		assert all(m.name in ("metal", "leather", "cloth") for m in ob.data.materials)
		assert ob.matrix_basis.is_identity and not ob.parent and not ob.modifiers
		assert not ob.data.validate()
		bm = bmesh.new()
		bm.from_mesh(ob.data)
		assert all(e.is_manifold and e.is_contiguous for e in bm.edges), ob.name
		assert bm.calc_volume(signed=True) > 0
		bm.free()
		assert all(t.area > 1e-10 for t in ob.data.loop_triangles), ob.name

	light = bpy.data.lights.new("softbox", "AREA")
	light.energy = 25
	light.shape = "RECTANGLE"
	light.size, light.size_y = .55, 2
	lamp = bpy.data.objects.new("softbox", light)
	scene.collection.objects.link(lamp)
	lamp.location = (1.42, 1.65, 1.27)
	lamp.rotation_euler = (-lamp.location).to_track_quat("-Z", "Y").to_euler()
	shield.location = (.684, 0, .62)
	shield.rotation_euler.z = math.radians(-12)
	sword.location = (.128, .06, 1.08)
	cape.location = (-.56, 0, 1.166)
	cape.rotation_euler.z = math.radians(195)
	kit.PREVIEW, name = os.path.split(os.path.abspath(path))
	kit.preview(os.path.splitext(name)[0], [shield, sword, cape], yaw=0, pitch=10, size=(1440, 960), zoom=1.18)
	for ob in parts:
		print(ob.name, kit.tris(ob), "tris", tuple(round(v, 3) for v in ob.dimensions))
		print("  XYZ:", " ".join("%.3f..%.3f" % (min(a), max(a)) for a in zip(*ob.bound_box)))
	print("Два независимых экземпляра меча с одинаковыми вершинами: OK")
	print("Col, материалы, привязки, замкнутость, площади, объём: OK")
	print("С двумя мечами:", total, "треугольников")


if __name__ == "__main__":
	args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	if args:
		_preview(args[0])
