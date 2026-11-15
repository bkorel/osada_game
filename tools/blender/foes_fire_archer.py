"""Огненный лучник осаждающих: капюшон, длинный лук, колчан за спиной, горшок с углями, горящая стрела."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403

# Тетива позади рукояти (хват в нуле, выстрел +Y, древко +Z). Стрела из правой руки вдоль +Y.
STRING_Y = -0.16
ARROW_LEN = 0.7
SHOT = 16


def longbow():
	"""Лук: рукоять в нуле, выстрел +Y, верхнее плечо +Z. Сверху читается длинная дуга, а не арбалет."""
	M = METAL()
	top, bot = 0.96, -0.72
	arc = [(0.0, -0.01, bot), (0.0, 0.035, bot * 0.5), (0.0, 0.05, 0.0), (0.0, 0.035, top * 0.5), (0.0, -0.01, top)]
	return join([
		tube(arc, [0.011, 0.015, 0.02, 0.015, 0.011], col=P.wood_dark, seg=6, smooth=50),
		cyl(0.026, 0.14, col=P.leather, seg=8, at=(0.0, 0.045, 0.0)),
		box((0.012, 0.014, 0.28), at=(0.0, 0.04, 0.38), col=YELLOW, bevel=0.002, seg=1),
		tube([(0.0, STRING_Y, bot + 0.03), (0.0, STRING_Y, 0.0), (0.0, STRING_Y, top - 0.03)], 0.004, col=P.rope, seg=4, caps=False),
		sphere(0.014, at=arc[0], col=P.brass, seg=6, mat=M),
		sphere(0.014, at=arc[-1], col=P.brass, seg=6, mat=M),
	], "bow")


def burning_arrow():
	"""Стрела вдоль +Y от кулака. Пламя на наконечнике — отдельная кость, в кадре выстрела её масштаб падает в ноль."""
	parts = [
		cyl(0.007, ARROW_LEN, col="#c4a574", seg=5, rot=(-90, 0, 0), at=(0, ARROW_LEN * 0.5, 0)),
		spike((0, ARROW_LEN - 0.015, 0), (0, ARROW_LEN + 0.06, 0), 0.016, col=P.steel, seg=5, mat=METAL()),
	]
	for ang in (0, 120, 240):
		fin = blade([(0.0, 0.0), (0.055, 0.0), (0.04, 0.016), (0.0, 0.014)], 0.004, col=YELLOW, bevel=0.0)
		parts.append(move(fin, rot=(0, ang, 0)))
	parts.append(move(flame(0.038, "fire_archer_arrow"), at=(0, ARROW_LEN + 0.01, 0)))
	return join(parts, "arrow")


def coal_pot():
	"""Горшок на поясе: угли светятся своим материалом, маленький язык — чтобы пятно читалось сверху."""
	pot = lathe([(0.032, 0.0), (0.05, 0.012), (0.058, 0.045), (0.046, 0.078), (0.054, 0.088), (0.038, 0.094)],
				col="#3a2e28", seg=10, smooth=50)
	coals = sphere(0.03, at=(0, 0, 0.078), col="#ff5a18", seg=8, scale=(1.0, 1.0, 0.42),
				mat=glow("fire_archer_coals", "#ff5a12", 2.6))
	tongue = move(flame(0.026, "fire_archer_pot"), at=(0, 0, 0.09), rot=(90, 0, 0))
	return join([pot, coals, tongue], "pot")


def quiver():
	"""Колчан стоймя: сверху это пучок древков за плечом, не сумка на бедре как у арбалетчика."""
	parts = [
		cyl(0.05, 0.46, col=P.leather_dark, seg=8, r2=0.062),
		cyl(0.066, 0.028, at=(0, 0, 0.22), col=YELLOW, seg=8),
	]
	for i, (x, y) in enumerate(((0.018, 0.012), (-0.016, 0.008), (0.0, -0.018))):
		parts.append(cyl(0.006, 0.28, col="#c4a574", seg=4, at=(x, y, 0.36)))
		parts.append(box((0.004, 0.022, 0.035), at=(x, y, 0.46), col=YELLOW, bevel=0.0, seg=1))
	return join(parts, "quiver")


def fire_archer():
	reset()
	skin = "#dba17a"
	b = Foe("fire_archer", shoulder_w=0.25, torso_r=(0.18, 0.22, 0.195), torso_flat=0.78, arm_r=(0.082, 0.064, 0.052),
			leg_r=(0.102, 0.078, 0.06), hand_r=0.072, head_r=0.178, head_z=1.72, foot=(0.12, 0.28, 0.095),
			skin=skin, torso=YELLOW, legs=BLACK, boots=P.leather, hands=P.leather)
	s, J = b.s, b.J
	hr, w = s["head_r"], s["waist"]
	wr, cr, sr = s["torso_r"]
	fl = s["torso_flat"]

	def livery(ob):
		"""Та же чёрно-жёлтая стёганка, что у арбалетчика и факелоносца."""
		def fn(c, n):
			col = YELLOW if c.x > 0 else BLACK
			seg = int(math.floor(math.degrees(math.atan2(c.x, c.y)) / 18.0))
			return mix(col, "#000000" if col == YELLOW else "#ffffff", 0.13) if seg % 2 else col
		return paint_faces(ob, fn)

	b.pelvis(col=BLACK)
	pr = [(wr * 0.96, -0.04), (wr * 1.08, 0.0), (wr * 1.0, 0.08), (cr * 1.02, 0.16), (cr * 1.08, 0.26),
			(cr * 0.98, 0.34), (sr * 1.06, 0.4), (sr * 0.9, 0.48), (0.09, s["neck"] - w - 0.01), (0.0, s["neck"] - w)]
	livery(b.torso(col=YELLOW, prof=pr, seg=16))
	skirt = lathe([(wr * 1.3, -0.28), (wr * 1.36, -0.18), (wr * 1.14, -0.06), (wr * 1.08, 0.02)],
				col=YELLOW, seg=14, scale=(1.0, fl * 1.04, 1.0), smooth=180, cap=False)
	livery(skirt)
	b.add(move(skirt, at=(0, 0, w - 0.02)), "hips")
	b.neck()
	b.skull()
	b.limbs(arm=YELLOW, thigh=BLACK)
	for side, sx in (("l", -1.0), ("r", 1.0)):
		col = BLACK if sx > 0 else YELLOW
		sh, el, wrs = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
		b.add(limb(sh, sh.lerp(el, 0.7), s["arm_r"][0] * 1.25, s["arm_r"][0] * 1.08, col=col, seg=8), "arm_" + side)
		b.add(limb(el, el.lerp(wrs, 0.65), s["arm_r"][1] * 1.16, s["arm_r"][1] * 1.0, col=col, seg=8), "fore_" + side)
		b.add(band(el.lerp(wrs, 0.58), wrs, s["arm_r"][2] * 1.35, s["arm_r"][2] * 1.5, col=P.leather, seg=8), "fore_" + side)
		kn, an = J["knee_" + side], J["ankle_" + side]
		b.add(limb(an, an.lerp(kn, 0.5), s["leg_r"][2] * 1.22, s["leg_r"][1] * 1.1, col=P.leather, seg=8), "shin_" + side)
	b.hands(col=P.leather, fingers=4)
	b.feet(col=P.leather)

	# Капюшон без полей: сверху это острый тёмный клин, а не блин шлема арбалетчика.
	hood = lathe([(hr * 1.25, -0.16), (hr * 1.12, -0.02), (hr * 1.02, 0.12), (hr * 0.7, 0.28), (hr * 0.22, 0.4), (0.0, 0.46)],
				col=BLACK, seg=14, smooth=180)
	move(hood, at=b.hd(0, -0.03, -0.06))
	# Проём лица: без него капюшон закрывает глаза, а отдельный обод садился кольцом поперёк.
	cut(hood, lambda c, n: c.y > J["head"].y + hr * 0.15 and c.z < J["head"].z + hr * 0.55)
	b.add(hood, "head")
	for sx in (-1.0, 1.0):
		eye = b.hd(sx * 0.05, hr * 1.2, 0.03)
		b.add(sphere(0.024, at=eye, col=P.black, seg=6), "head")
		b.add(box((0.055, 0.016, 0.012), at=eye + Vector((0, 0.01, 0.03)), col="#2a241c", bevel=0.003, seg=1), "head")
	b.add(sphere(0.026, at=b.hd(0, hr * 1.25, -0.03), col=mix(skin, "#804030", 0.25), seg=6, scale=(0.8, 1.1, 0.85)), "head")
	cowl = lathe([(sr * 1.45, -0.02), (sr * 1.15, 0.06), (0.1, 0.14)], col=BLACK, seg=12, scale=(1.0, 0.82, 1.0), smooth=180, cap=False)
	b.add(move(cowl, at=J["shoulders"]), "chest")
	b.mark()

	b.add(lathe([(wr * 1.1, w - 0.03), (wr * 1.16, w - 0.012), (wr * 1.16, w + 0.018), (wr * 1.1, w + 0.034)],
				col=P.leather_dark, seg=14, scale=(1.0, fl * 1.04, 1.0), cap=False), "hips")
	b.add(move(coal_pot(), at=(wr * 1.45, 0.1, w + 0.01)), "hips")
	b.add(move(quiver(), at=(0.12, -0.16, 1.22), rot=(16, 6, -8)), "chest")

	b.equip(longbow(), "l")
	b.grip("string", "l", (0.0, STRING_Y, 0.02))
	bp = J["hand_r"]
	b.prop("arrow", bp, parent="hand_r")
	arr = burning_arrow()
	arr.data.transform(Matrix.Translation(bp) @ b.grip_R["r"].to_4x4())
	b.add(arr, "arrow")
	b.build()

	# Лук в левой, тетива у правой. Локти в стороны: иначе кисть выворачивается при натяжении.
	base = dict(hip=(0, 0.0, -0.02), spine=(0, 0, -4), head=(2, 0, 4),
				foot_l=(-0.04, 0.08, 0, 0, 10), foot_r=(0.05, -0.06, 0, 0, -14),
				hand_l=(0.1, 0.38, -0.08), pole_l=(-0.95, -0.25, -0.35),
				hand_r="string", aim_r=(0.0, 1.0, 0.0), up_r=(0.0, 0.0, 1.0), pole_r=(0.95, -0.35, -0.25),
				order="lr")
	base["aim_l"] = b.to_chest(base, v=(0.0, 1.0, 0.0))
	base["up_l"] = b.to_chest(base, v=(0.0, 0.0, 1.0))
	# Правую руку замораживаем точкой: на выстреле её надо отвести к щеке, а имя хвата не интерполируется.
	held = b.fk(b.pose(base))
	nock = held["hand_l"] @ b.grips["string"][1]
	base["hand_r"] = b.to_chest(base, pt=nock, side="r")
	base["aim_r"] = b.to_chest(base, v=(0.0, 1.0, 0.0))
	base["up_r"] = b.to_chest(base, v=(0.0, 0.0, 1.0))

	def idle(f):
		t = f / 60.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["hip"] = (0.006 * math.sin(TAU * t + 0.4), 0, -0.02 - 0.006 * br)
		q["spine"] = (-1.2 * br, 0, -4)
		q["head"] = (2, 0, 4 + 8 * math.sin(TAU * t + 0.5))
		hl, hrgt = base["hand_l"], base["hand_r"]
		q["hand_l"] = (hl[0], hl[1], hl[2] + 0.008 * br)
		q["hand_r"] = (hrgt[0], hrgt[1], hrgt[2] + 0.008 * br)
		return q
	b.act("idle", 60, idle)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		hl, hrgt = base["hand_l"], base["hand_r"]
		q["hand_l"] = (hl[0], hl[1] + 0.012 * c, hl[2])
		q["hand_r"] = (hrgt[0], hrgt[1] - 0.01 * c, hrgt[2] + 0.008 * c)
	b.act("walk", 24, b.walk_fn(base, n=24, step=0.55, lift=0.1, duty=0.6, drop=0.03, bob=0.02, sway=0.02,
								yaw=5, roll=2.5, lean=4, twist=4, toe=24, heel=12, arms=warms, nod=2))

	def reach(q, pt, side):
		return b.to_chest(q, pt=pt, side=side)

	drawn = dict(base, hip=(0.0, -0.02, -0.05), spine=(-4, 0, -6), head=(6, -4, 8),
				foot_l=(-0.03, 0.14, 0, 0, 8), foot_r=(0.06, -0.08, 0, 0, -18))
	drawn["hand_l"] = reach(drawn, (-0.06, 0.5, 1.4), "l")
	drawn["hand_r"] = reach(drawn, (0.07, 0.18, 1.5), "r")
	drawn["aim_l"] = b.to_chest(drawn, v=(0.0, 1.0, 0.05))
	drawn["up_l"] = b.to_chest(drawn, v=(0.0, 0.0, 1.0))
	drawn["aim_r"] = drawn["aim_l"]
	drawn["up_r"] = drawn["up_l"]
	drawn["pole_l"] = (-0.9, -0.15, -0.2)
	drawn["pole_r"] = (0.85, -0.65, 0.15)
	half = dict(base)
	for key in ("hand_l", "hand_r", "aim_l", "aim_r", "up_l", "up_r", "spine", "head", "hip"):
		half[key] = lerp(base[key], drawn[key], 0.45)
	loose = dict(drawn)
	loose["hand_r"] = reach(drawn, (0.02, 0.36, 1.42), "r")
	loose["spine"] = (2, 0, -4)
	k = Keys(base, [
		(0, {}),
		(8, half, "out"),
		(15, drawn, "out"),
		(SHOT, dict(drawn)),
		(21, loose, "out"),
		(27, {}),
		(30, R()),
	])
	b.act("attack", 30, k, scales={"arrow": [(0, 1.0), (SHOT, 0.0), (28, 1.0)]})

	b.act("death", 30, b.death_keys(base, n=30, t_fall=15, head=(-6, 0, -12), spin=-6,
									lay_l=((-0.15, 0.5, 0.06), (0.0, 0.0, 1.0)),
									lay_r=((0.4, 0.35, 0.05), (0.0, 0.0, 1.0)),
									arms=(((-18, -48, 0), (16, 0, 0), (0, 0, 16)),
											((-16, 52, 0), (18, 0, 0), (0, 0, 0)))), ground=True)

	finish(b, 1.9, base)
	sc = b.info["scale"]
	flame_rest = J["hand_r"] + b.grip_R["r"] @ Vector((0.0, ARROW_LEN + 0.02, 0.0))
	posed = b.fk(b.pose(base))["hand_r"]
	delta = (posed @ flame_rest - posed @ J["wrist_r"]) * sc
	views(b, SHOT, extra=[("attack", 8, 35, 16, 0.85), ("attack", 15, 50, 18, 0.8),
							("attack", SHOT, 70, 14, 0.8), ("idle", 0, 20, 55, 0.55)])
	b.export(sc)
	report(b, "attack release f%d; flame godot (%.2f, %.2f, %.2f) m" % (SHOT, delta.x, delta.z, -delta.y))
