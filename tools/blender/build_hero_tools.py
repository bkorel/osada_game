"""tools/blender.sh build_hero_tools.py — реквизит для игровых клипов героев.
Начало обоих мешей в правой ладони, направление движения вдоль +Y.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit
from kit import P
from oak_gear import _Surface

GOLD = "#fbc457"
JADE = "#12b9bb"
INK = "#263451"
IVORY = "#fff1bd"


def clasp(at, rot):
	# Общая для обоих предметов ромбовидная застёжка.
	return kit.lathe([(.073, -.024), (.073, 0), (.05, .017), (0, .034)],
					 at, GOLD, seg=4, rot=rot, smooth=0, mat=kit.METAL())


def crossbow():
	# Широкие крылья и яркая вставка читаются сверху даже на бегу.
	parts = [
		kit.prism([(-.06, -.19), (.06, -.19), (.043, .576), (0, .638), (-.043, .576)],
				  .092, (0, 0, .015), P.wood_dark),
		kit.prism([(-.044, -.2), (.044, -.2), (.028, .52), (0, .606), (-.028, .52)],
				  .02, (0, 0, .106), GOLD),
		kit.box((.065, .074, .174), (0, 0, -.047), P.leather, bevel=0),
		kit.box((.094, .145, .09), (0, .229, -.012), P.wood, bevel=0),
		kit.box((.136, .043, .132), (0, -.164, .063), GOLD, bevel=0),
		clasp((0, .436, .143), (0, 0, 0)),
		kit.prism([(0, .062), (.023, .112), (0, .38), (-.023, .112)], .013,
				  (0, 0, .126), JADE),
	]
	for sign in (-1, 1):
		wing = [(x*sign, y) for x, y in [(.012, .37), (.221, .314), (.406, .188),
				(.505, .206), (.424, .266), (.263, .414), (.113, .49), (.012, .48)]]
		parts.append(kit.prism(wing, .078, (0, 0, .042), INK, mat=kit.METAL()))
		lip = [(x*sign, y) for x, y in [(.035, .415), (.245, .364), (.438, .216),
			   (.26, .405), (.109, .487), (.035, .478)]]
		parts.append(kit.prism(lip, .017, (0, 0, .119), JADE))
		for x, y, angle, width in [(.13, .412, 17, .157), (.414, .236, 40, .092)]:
			parts.append(kit.box((.044, width, .112), (sign*x, y, .085), GOLD, bevel=0,
								 rot=(0, 0, -angle*sign)))
		parts.append(kit.box((.429, .014, .014), (.212*sign, .137, .083), IVORY, bevel=0,
							 rot=(0, 0, sign*21)))
	return kit.join(parts, "crossbow_hand")


def pick():
	parts = [
		kit.lathe([(.036, -.204), (.048, -.186), (.038, .08), (.03, .52), (.047, .843)],
				  col=P.wood, rot=(-90, 0, 0), seg=8),
		kit.cyl(.044, .24, col=P.leather_dark, rot=(-90, 0, 0), seg=8),
		kit.box((.144, .154, .161), (0, .806, 0), INK, bevel=.022, seg=1, mat=kit.METAL()),
	]
	for y in [-.171, .134, .66, .72]:
		parts.append(kit.cyl(.052, .034, (0, y, 0), GOLD, seg=8, rot=(-90, 0, 0)))
	# Грани по-разному ловят свет на замахе и в нижней точке.
	for sign in (-1, 1):
		s = _Surface()
		prev = None
		for z, y, w, d in [(.056, .806, .062, .072), (.158, .787, .051, .067),
						   (.302, .719, .033, .045), (.431, .594, .005, .006)]:
			cur = [s.point(x*w, y+dy*d, z*sign) for x, dy in [(1, 0), (0, 1), (-1, 0), (0, -1)]]
			if prev:
				for i, col in enumerate([P.steel, IVORY, P.white, P.iron]):
					s.face((prev[i-1], prev[i], cur[i], cur[i-1]), col)
			else:
				s.face(cur, P.iron)
			prev = cur
		s.face(prev, P.white)
		parts.append(s.finish("facet", kit.METAL()))
		parts.append(clasp((.081*sign, .806, 0), (0, sign*90, 0)))
	return kit.join(parts, "pick_hand")


kit.reset()
tools = [crossbow(), pick()]
for tool in tools:
	colors = tool.data.color_attributes
	colors.active_color = colors["Col"]
	colors.render_color_index = colors.active_color_index
kit.export("hero_tools", tools)
