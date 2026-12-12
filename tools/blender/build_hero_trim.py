"""tools/blender.sh build_hero_trim.py — съёмная отделка кузницы.

Меши в позе привязки adapt_oak и adapt_hero_red. Для обеих поз рыцаря
используем те же матрицы, что и у предметов. Сами герои не пересобираются.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit
from kit import P
from oak_gear import _Surface

ICE = "#16cce4"
SILVER = "#e5faff"
GOLD = "#ffb72a"
AMBER = "#ff7722"
DARK = "#24334a"


def rim(hand):
	# Скос повторяет излом поля, в центре оставляем открытым дубовый лист.
	half = [(0, .39), (.14, .352), (.30, .28), (.296, .081), (.271, -.064),
			(.229, -.18), (.16, -.29), (.085, -.376), (0, -.45)]
	outline = half + [(-x, z) for x, z in half[-2:0:-1]]
	s = _Surface()

	def ring(k, y):
		return [s.point(x*k, y - .145*abs(x)*k, z*k) for x, z in outline]

	first = prev = ring(.95, .088)
	for size, depth, color in [(1.13, .088, DARK), (1.18, .111, P.steel),
							   (1.18, .162, DARK), (1.12, .195, SILVER),
							   (1.04, .195, ICE), (.985, .176, DARK), (.985, .146, P.steel)]:
		cur = ring(size, depth)
		s.strip(prev, cur, color, closed=True)
		prev = cur
	s.strip(prev, first, DARK, closed=True)
	parts = [s.finish("silver", kit.MAT())]
	for x, z in [(0, .394), (0, -.459), (-.297, .274), (.297, .274), (-.239, -.188), (.239, -.188)]:
		parts.append(kit.lathe([(.069, -.023), (.061, .016), (0, .041)],
							  (x, .189 - .145*abs(x), z), GOLD, seg=4, rot=(-90, 0, 0), mat=kit.METAL()))
	obj = kit.join(parts, "rim_hand" if hand else "rim_back")
	if hand:
		obj.data.transform(kit._xf((-.135, .122, -.058)))
		obj.data.transform(kit._xf((-.914, -.009, 1.493), (90, 0, 180)))
	else:
		obj.data.transform(kit._xf((0, -.418, 1.436), (21, 0, 180)))
	return obj


def blade(hand):
	# Крылья гарды и гранат остаются видны и над устьем ножен.
	parts = []
	for sign in (-1, 1):
		wing = [(x*sign, z) for x, z in
				[(.024, -.068), (.136, -.07), (.231, -.164), (.157, -.147), (.124, -.175), (.02, -.15)]]
		parts.append(kit.prism(wing, .094, (0, .047, 0), GOLD, rot=(90, 0, 0), bevel=.009, seg=1))
	parts.append(kit.lathe([(.053, .078), (.068, .14), (.055, .176), (0, .208)], col=GOLD, seg=8, mat=kit.METAL()))
	parts.append(kit.lathe([(0, -.086), (.087, -.053), (.087, .053), (0, .086)],
						  (0, 0, -.118), "#e33919", seg=4, rot=(90, 0, 0)))
	# У клинка светлые грани, у ножен — красная эмаль между золотыми обоймами.
	s = _Surface()
	prev = None
	for z, w, d in [(-.127, .081, .045), (-.252, .081, .041), (-.79, .062, .03),
					(-.935, .044, .025)]:
		cur = [s.point(x*w, y*d, z) for x, y in
			   [(1, 0), (.43, .8), (0, 1), (-.43, .8), (-1, 0), (-.43, -.8), (0, -1), (.43, -.8)]]
		if prev:
			for i in range(8):
				col = GOLD if i % 4 in [0, 1] else (AMBER if hand else "#aa2015")
				if not hand and z != -.79:
					col = GOLD
				s.face((prev[i-1], prev[i], cur[i], cur[i-1]), col)
		else:
			s.face(cur, P.brass)
		prev = cur
	tip = s.point(0, 0, -1.066)
	for i in range(8):
		s.face((prev[i-1], prev[i], tip), P.white if hand else GOLD)
	parts.append(s.finish("inlay", kit.METAL()))
	obj = kit.join(parts, "edge" if hand else "sheath")
	obj.data.transform(kit._xf((.938, -.009, 1.493), (90, 0, 0)) if hand else
					   kit._xf((-.409, -.018, 1.015), (0, 35, 78)))
	return obj


def ranger(swift):
	# Веер лёгких перьев и пара тяжёлых болтов различаются и силуэтом.
	tag = "swift" if swift else "heavy"
	trim, field = (SILVER, "#009f99") if swift else (GOLD, "#cf3509")
	r = .098 if swift else .112
	# Полосы выкрашены на самом корпусе, чтобы при отдалении не мерцали.
	case = kit.lathe([(.065, -.42), (.085, -.36), (.089, -.337), (.091, -.301),
					  (r, -.166), (r, -.13), (r, -.108), (r+.016, -.092),
					  (r+.016, -.02), (r, 0)], col=trim, seg=6)

	def color(c, n):
		if c.z > -.005:
			return DARK
		if -.337 < c.z < -.301 or -.166 < c.z < -.13:
			return P.brass
		if -.36 < c.z < -.11:
			return field

	kit.paint_faces(case, color)
	# Два кожаных крепления входят в спинку колчана и поле круглого щита.
	parts = [case]
	for h, depth in [(-.32, .146), (-.145, .213)]:
		parts.append(kit.box((.092, depth, .046), (0, depth/2, h), P.leather_dark, bevel=0))
	parts.append(kit.lathe([(.066, -.012), (.053, .008), (0, .026)],
						  (0, -r, -.224), trim, seg=4, rot=(90, 0, 0), mat=kit.METAL()))
	for i in ([-1, 0, 1] if swift else [-1, 1]):
		h = .34 if i == 0 else .282
		w = .052 if swift else .072
		fletch = [(-w, h), (0, h-.04), (w, h), (w, h-.12), (0, h-.21), (-w, h-.12)]
		if not swift:
			fletch = [(-w, h), (w, h), (w, h-.165), (0, h-.219), (-w, h-.165)]
		shaft = kit.cyl(.014 if swift else .023, h+.036, (0, 0, h/2-.024), P.wood_dark, seg=5)
		fins = [kit.prism(fletch, .013, (0, .006, 0), field, rot=(90, 0, 0)),
				kit.prism(fletch, .013, (-.006, 0, 0), trim, rot=(90, 0, 90))]
		kit.paint_grad(fins[0], field, ICE if swift else AMBER)
		bolt = kit.join([shaft] + fins, "bolt")
		bolt.data.transform(kit._xf((i*.065, 0, 0), (0, i*(11 if swift else 5), 0)))
		parts.append(bolt)
	obj = kit.join(parts, tag + "_case")
	obj.data.transform(kit._xf((-.294, -.266, 1.642), (8, -38, 0)))
	# Наруч следует за предплечьем даже в клипах, которые убирают предмет из кисти.
	r = .088 if swift else .095
	cuff = kit.lathe([(r, -.095), (r+.011, -.064), (r-.005, -.044), (.074, .059),
					  (.08, .079), (.075, .1)], (.552, -.028, 1.613), trim,
					 seg=6, rot=(0, 94, 0), name=tag + "_cuff")
	kit.paint_faces(cuff, lambda c, n: field if .505 < c.x < .617 else DARK if .485 < c.x < .625 else None)
	return [obj, cuff]


kit.reset()
parts = [rim(True), rim(False), blade(True), blade(False)] + ranger(True) + ranger(False)
for obj in parts:
	colors = obj.data.color_attributes
	colors.active_color = colors["Col"]
	colors.render_color_index = colors.active_color_index
kit.export("hero_trim", parts)
