"""Два участка за рвом и страховочные грядки во дворе.
tools/blender.sh build_fields.py preview
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from envkit import *  # noqa: E402,F401,F403


def rail(parts, x, y, burnt):
	# Только у углов. В поле можно войти с любой стороны.
	wood = "#49342c" if burnt else P.wood
	for dx in (0, 1, 2):
		h = 0.62 if not burnt else 0.22 + 0.08 * dx
		parts.append(cyl(0.083, h, at=(x*(3.74-dx), y*2.7, 0), col=wood, seg=6, base=True))
	for z in ([0.18] if burnt else [0.19, 0.43]):
		parts.append(slab((2.26, 0.065, 0.12), at=(x*2.74, y*2.78, z), col=mix(wood, P.wood_light, 0.2)))


def plot(burnt):
	rng = random.Random(184)
	soil = "#402e29" if burnt else "#84502b"
	parts = [slab((7.92, 5.94, 0.09), at=(0, 0, 0), col=soil)]
	for x in [-1, 1]:
		for y in [-1, 1]:
			rail(parts, x, y, burnt)
	for i in range(10):
		x = (i - 4.5) * 0.73
		parts.append(slab((0.59, 4.94, 0.115), at=(x, 0, 0.07), col=mix(soil, P.dirt, 0.29)))
		for j in range(12):
			y = (j - 5.5) * 0.395
			if not burnt and i >= 8 and j < 5:
				continue
			h = rng.uniform(0.035, 0.15) if burnt else rng.uniform(0.42, 0.66)
			col = mix("#272024", "#766560", rng.random()) if burnt else mix("#bf7026", "#f7cd61", rng.random())
			parts.append(cyl(0.196, h, at=(x, y, 0.12), col=col, r2=0.28, seg=5, rot=(0, 0, rng.randrange(72)), base=True))
			if not burnt:
				# Группы колосьев с разным наклоном для мелкого силуэта сверху.
				for side in (-1, 1):
					parts.append(cyl(0.12, 0.23, at=(x+side*0.115, y, h+0.16), col=mix(col, "#fff09a", rng.uniform(0.2, 0.64)), r2=0.038, seg=4, rot=(rng.randrange(-15, 16), side*18, 30)))
	if not burnt:
		for x, y in ((2.34, -1.6), (3.15, -1.5), (2.79, -0.78)):
			parts.append(lathe([(0.38, 0.09), (0.21, 0.68), (0.36, 1.07), (0.15, 1.16)], at=(x, y, 0), col=P.thatch, seg=9))
			parts.append(cyl(0.25, 0.105, at=(x, y, 0.65), col=P.wood_dark, seg=9))
			for j in range(7):
				a = j * math.tau / 7
				parts.append(cyl(0.096, 0.2, at=(x+0.23*math.cos(a), y+0.23*math.sin(a), 1.08), col="#ffcf63", r2=0.035, seg=5))
	return join(parts, "farm_burnt" if burnt else "farm")


@model("farm", 6500)
def farm():
	return plot(False)


@model("farm_burnt", 3500)
def farm_burnt():
	return plot(True)


@model("kitchen_garden", 2400)
def kitchen_garden():
	parts = []
	rng = random.Random(830)
	for x in (-0.5, 0.5):
		parts.append(slab((0.85, 2.5, 0.13), at=(x, 0, 0.04), col=P.dirt))
		for s in (-1, 1):
			parts.append(slab((0.07, 2.55, 0.18), at=(x+s*0.4, 0, 0.09), col=P.wood))
			parts.append(slab((0.82, 0.06, 0.18), at=(x, s*1.25, 0.09), col=P.wood_light))
		for j in range(5):
			y = (j-2) * 0.47
			for i in range(5):
				a = i * math.tau / 5 + rng.uniform(-0.2, 0.2)
				parts.append(blob(0.135, at=(x+0.12*math.cos(a), y+0.12*math.sin(a), 0.2), col=mix(P.leaf_dark, P.leaf_light, rng.random()), scale=(1, 1, 0.74), sub=1, seed=i))
			parts.append(blob(0.165, at=(x, y, 0.31), col=P.leaf_light if x < 0 else "#ef8627", seed=j, sub=1))
	return join(parts, "kitchen_garden")


run([("farm_plots", ["farm", "farm_burnt", "kitchen_garden"], dict(gap=0.75))])
