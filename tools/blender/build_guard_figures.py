"""Две специализации мечника. tools/blender.sh build_guard_figures.py [preview] [guardian|greatsword]"""

import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bmesh
from mathutils import Matrix, Vector

from biped import Biped
from kit import (
	METAL, P, _finish, box, cyl, export, join, lathe, move, paint_faces,
	paint_grad, prism, reset, tris,
)
from sword_guard import BLUE, BRASS, EDGE, HIDE, IRON, NAVY, STEEL, _body, _head, _legs, _mail, _shell
from guard_motion import animate, HEIGHT, SIDES


def shield():
	"""Лицевая сторона в +Y. На боковых сгибах и герб, и кант следуют за доской."""
	parts = []
	outline = [(0, .48), (.29, .43), (.407, .326), (.394, -.42), (.329, -.688),
		(.176, -.827), (0, -.912), (-.176, -.827), (-.329, -.688), (-.394, -.42),
		(-.407, .326), (-.29, .43)]

	def depth(x):
		return .214 - max(0, abs(x) - .216) * .46

	def panel(points, y, thick, color, metal=False):
		ob = prism(points, thick, at=(0, y, 0), rot=(90, 0, 0),
			col=color, mat=METAL() if metal else None)
		# Дополнительные вершины на сгибах сохраняют плоские грани при триангуляции.
		bm = bmesh.new()
		bm.from_mesh(ob.data)
		if thick < .06:
			# Оборот накладки утоплен в основе.
			hidden = [f for f in bm.faces if f.normal.y*y < -.0001]
			bmesh.ops.delete(bm, geom=hidden, context="FACES")
		for x in (-.216, .216):
			bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces],
				plane_co=(x, 0, 0), plane_no=(1, 0, 0), dist=.00001)
		for v in bm.verts:
			v.co.y += depth(v.co.x)
		bm.to_mesh(ob.data)
		bm.free()
		parts.append(ob)
		return ob

	for w, h, offset, thick, col, metal in [
		(1, 1, 0, .065, STEEL, True), (.946, .963, .009, .014, NAVY, False),
		(.902, .937, .018, .013, BRASS, True), (.868, .917, .024, .01, BLUE, False),
		(.92, .95, -.062, .013, P.wood_dark, False),
	]:
		ob = panel([(x * w, (z + .21) * h - .21) for x, z in outline], offset, thick, col, metal)
		if col == BLUE:
			paint_grad(ob, "#122e6e", "#4288f4")
		if col == STEEL:
			paint_grad(ob, IRON, EDGE)

	# Знак замка как у мечника, без шевронов ветерана. Под воротами — длинный ромб.
	tower = [(0, .217), (.043, .217), (.043, .156), (.111, .156), (.111, .217),
		(.201, .217), (.201, .106), (.155, .066), (.159, -.108), (.202, -.162),
		(.202, -.196), (.052, -.196), (.052, -.064), (0, -.024)]
	panel(tower + [(-x, z) for x, z in reversed(tower[1:-1])], .036, .015, P.white)
	panel([(0, -.675), (.071, -.359), (0, -.249), (-.071, -.359)], .035, .014, BRASS, True)
	panel([(0, -.51), (.033, -.355), (0, -.302), (-.033, -.355)], .04, .008, NAVY)
	for sx in (-1, 1):
		for x, z in [(.288, .358), (.35, -.393), (.16, -.753)]:
			parts.append(cyl(.019, .018, at=(sx*x, depth(x) + .014, z), rot=(90, 0, sx*24 if x > .216 else 0),
				seg=6, col=EDGE, mat=METAL()))
		parts.append(box((.055, .15, .043), at=(0, .068, sx*.117), col=IRON, mat=METAL(), bevel=0))
		parts.append(box((.431, .024, .052), at=(0, .131, sx*.117), col=P.wood, bevel=0))
	parts.append(cyl(.024, .22, col=HIDE, seg=8))
	return join(parts, "tower_shield")


def sword(long):
	"""Центр правой ладони в начале координат. Светлые грани остаются видны сверху."""
	length = 1.32 if long else .731
	end = -.218 if long else -.136
	width = .075 if long else .05
	parts = []
	bm = bmesh.new()
	last = []
	for z, factor in [(.099, .76), (.209, .8), (.255, 1), (.34, .93), (.84*length, .61), (length, .018)]:
		ring = [bm.verts.new((width * factor * u, .024 * factor * v, z))
			for u, v in [(1, 0), (.67, .81), (0, 1.1), (-.67, .81), (-1, 0), (-.67, -.81), (0, -1.1), (.67, -.81)]]
		if last:
			for i in range(8):
				bm.faces.new((last[i-1], last[i], ring[i], ring[i-1]))
		last = ring
	bm.faces.new(last)
	blade = _finish(bm, "blade", STEEL, METAL(), 0)
	paint_faces(blade, lambda p, n: EDGE if abs(n.x) > .4 else
		IRON if p.z < .22 else "#c1d9ef" if p.x * p.y > 0 else "#7797bf")
	parts.append(blade)
	parts.append(cyl(.021 if long else .026, .112-end, at=(0, 0, end), seg=8, base=True, col=HIDE))
	# У двуручника навершие скрыто внутри левой рукавицы.
	if not long:
		pommel = lathe([(.019, end-.04), (.036, end-.023), (.034, end-.009), (.026, end+.005)],
			seg=8, mat=METAL())
		parts.append(paint_grad(pommel, P.brass, BRASS))
	wing = [(0, .146), (.146, .135), (.204, .164), (.241, .14), (.212, .093), (.139, .094), (.041, .082), (0, .06)]
	guard = prism(wing + [(-x, z) for x, z in reversed(wing[1:-1])], .048, at=(0, .024, 0),
		rot=(90, 0, 0), mat=METAL(), bevel=.007, seg=1)
	parts.append(move(paint_grad(guard, P.brass, BRASS), scale=(1 if long else .67, 1, 1)))
	parts.append(prism([(0, .068), (.048, .117), (0, .191), (-.048, .117)], .074,
		at=(0, .037, 0), rot=(90, 0, 0), col=BLUE, mat=METAL()))
	if long:
		parts.append(cyl(.024, .023, at=(0, 0, -.10), col=BRASS, seg=8, mat=METAL()))
	return join(parts, "sword")


def arms(b, side, sx, heavy):
	shoulder, elbow = b.J["shoulder_"+side], b.J["elbow_"+side]
	arm, fore, hand = "arm_"+side, "fore_"+side, "hand_"+side
	grip = b.J[hand]
	b.rig.bone(hand, grip, grip + Vector((0, 0, .107)), fore)
	sleeve = _mail([(.066, -.34), (.083, -.298), (.09, -.258), (.098, -.211), (.101, 0)], 8)
	b.add(move(sleeve, at=shoulder, rot=(0, -11*sx, 0)), arm)
	# Наплечники заходят за кольчугу у шеи, нижняя лопасть прикрывает рукав.
	cap = _shell([
		(-.152, .134, .137, sx*.044, 0), (-.131, .136, .139, sx*.043, 0),
		(-.096, .138, .144, sx*.038, 0), (-.068, .14, .146, sx*.034, 0),
		(.027, .131, .139, -.013*sx, 0), (.095, .097, .112, -.044*sx, 0),
		(.119, .042, .07, -.069*sx, 0),
	], BLUE, seg=9, metal=True, smooth=44)
	paint_grad(cap, NAVY, "#599aff")
	paint_faces(cap, lambda p, n: EDGE if p.z < -.13 else IRON if p.z < -.095 else
		BRASS if heavy and p.z < -.067 else None)
	for v in cap.data.vertices:
		p = v.co
		p.z += (.068 * abs(p.y / .146) - .037 * sx * p.x / .18) * max(0, (-p.z + .08) / .23)
	b.add(move(cap, at=shoulder, scale=1.13 if heavy else 1), arm)
	if heavy:
		plate = lathe([(.116, -.234), (.119, -.216), (.109, -.105)], seg=8, cap=False,
			scale=(1, 1.14, 1), mat=METAL())
		b.add(move(paint_grad(plate, STEEL, IRON), at=shoulder, rot=(0, -14*sx, 0)), arm)

	cuff = lathe([(.034, -.281), (.051, -.249), (.057, -.232), (.09, -.124),
		(.097, -.101), (.087, -.079), (.079, -.068), (.077, .012), (.048, .05)],
		seg=8, cap=False, mat=METAL())
	paint_grad(cuff, IRON, EDGE)
	paint_faces(cuff, lambda p, n: HIDE if p.z < -.249 or p.z > -.078 else
		BRASS if p.z < -.232 or -.124 < p.z < -.101 else None)
	axis = Vector((0, 0, -1)).rotation_difference(b.J["fore_dir_"+side])
	cuff.data.transform(Matrix.Translation(elbow) @ axis.to_matrix().to_4x4())
	b.add(cuff, fore)
	glove = lathe([(.05, -.077), (.068, -.043), (.061, -.037), (.07, -.009),
		(.064, -.003), (.07, .033), (.065, .039), (.066, .068), (.049, .077)],
		seg=6, scale=(.92, 1, 1))
	b.add(move(paint_grad(glove, P.leather_dark, HIDE), at=grip), hand)
	thumb = lathe([(.02, -.057), (.031, -.019), (.028, .032), (.018, .048)], seg=6, col=P.leather)
	b.add(move(thumb, at=grip + Vector((-.045*sx, .033, .018)), rot=(-32, sx*16, 0)), hand)


def figure(name):
	heavy = name == "guardian"
	b = Biped(name, hip=.88, leg_w=.111, knee=.473, ankle=.092, waist=.985, chest=1.238,
		shoulder=1.398, neck=1.49, head_z=1.667, shoulder_w=.278 if heavy else .248, arm=(.315, .279))
	_head(b, heavy)
	_body(b, heavy)
	if not heavy:
		# Низкий синий гребень, отведённый назад. Не повторяет плюмаж героя.
		ridge = [(.174, .102), (.128, .166), (.034, .201), (-.108, .219), (-.241, .181),
			(-.18, .155), (-.267, .104), (-.124, .103), (0, .154), (.133, .092)]
		crest = prism(ridge, .063, rot=(90, 0, 90), at=(-.0315, 0, 0))
		b.add(move(paint_grad(crest, NAVY, "#438aff"), at=b.J["head"]), "head")
	for side, sx in SIDES:
		arms(b, side, sx, heavy)
		_legs(b, side, sx, BRASS if heavy else P.steel)
		ankle = b.J["ankle_"+side]
		b.rig.bone("foot_"+side, ankle, ankle + Vector((0, .16, 0)), "shin_"+side)
	# В позе привязки клинок наклонён, чтобы не завышать рамку модели для UnitView.
	b.add(move(sword(not heavy), at=b.J["hand_r"], rot=(-45, 0, 0)), "hand_r")
	if heavy:
		b.add(move(shield(), at=b.J["hand_l"]), "hand_l")
	b.rig.build()
	mesh = b.rig.mesh
	for side, _ in SIDES:
		shin = mesh.vertex_groups["shin_"+side]
		foot = mesh.vertex_groups.new(name="foot_"+side)
		sole = [v.index for v in mesh.data.vertices if v.co.z < .16 and
			any(g.group == shin.index for g in v.groups)]
		shin.remove(sole)
		foot.add(sole, 1, "REPLACE")
	return b


def build(name, show):
	reset()
	b = figure(name)
	# Запекаем единый масштаб в меш и каркас, оставляя единичные трансформации узлов.
	scale = HEIGHT[name] / (1.8297 if name == "guardian" else 1.8587)
	b.rig.mesh.data.transform(Matrix.Scale(scale, 4))
	b.rig.arm.transform(Matrix.Scale(scale, 4))
	animate(b, scale)
	if tris(b.rig.mesh) > 5000:
		raise ValueError(f"{name}: {tris(b.rig.mesh)} треугольников")
	export(name, b.rig.ob)
	if show:
		from guard_preview import sheet
		sheet(name, scale)


if __name__ == "__main__":
	args = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
	for role in HEIGHT:
		if role in args or not set(args).intersection(HEIGHT):
			build(role, "preview" in args)
