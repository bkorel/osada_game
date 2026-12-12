"""Свои люди замка: мечник, ветеран, командир, лучник, работяга, лекарь, работяга с ножом, мушкетёр, маг.

Та же сборка, что у героя (Biped): синий и золото, светлая сталь.
Чего в Biped нет — лук, колчан, знамя, высокий плюмаж, шапка, топор в плоскости удара,
маска чумного доктора, нож, мушкет и посох мага — собрано здесь. Оружие висит на fore_l/fore_r, как меч героя.

Без имён собираются все; с именами — только названные, как у build_foes.py:

tools/blender.sh build_allies.py preview
tools/blender.sh build_allies.py swordsman swordsman_veteran
tools/blender.sh build_allies.py preview doctor worker_knife
tools/blender.sh build_allies.py preview musketeer
"""

import math
import sys
import os

import bmesh

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from biped import *  # noqa: E402,F401,F403
from mathutils import Euler, Matrix, Vector  # noqa: E402

# Аргументы после «--»: blender.sh кладёт их туда сам.
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SHOW = "preview" in ARGS
ONLY = [a for a in ARGS if a != "preview"]

TEAM = P.cloth_blue
DARK = "#1f3f86"
MAIL = "#8d949c"
LINEN = "#c4b18a"
PANTS = "#6a4b32"
FPS = 30.0
# Кадры удара: замах меча (biped slash), выпуск стрелы, нижняя точка топора (biped work),
# верх жеста лечения, выпад ножом, выстрел мушкета (из 30 кадров, ровно секунда),
# удар посохом мага (из 24 кадров).
SLASH_HIT = 8
SHOT_HIT = 14
WORK_HIT = 13
HEAL_HIT = 12
KNIFE_HIT = 8
MUSKET_HIT = 14
MAGE_HIT = 12

# Доктор тёмный сам по себе: вощёный плащ почти чёрный, чтобы синий знак замка читался сверху.
WAX = "#141210"
WAX_FOLD = "#2a261f"
MASK = "#d9d2bc"
MASK_TIP = "#b7ad98"


def proportions(height, shoulder=1.0, bulk=1.0):
	"""Пропорции Biped так, чтобы макушка (без шлема) была на заданной высоте."""
	crown0 = DEFAULT["head_z"] + DEFAULT["head_r"] * DEFAULT["head_scale"][2]
	k = height / crown0
	spec = {}
	for key in ("hip", "knee", "ankle", "leg_w", "waist", "chest", "shoulder", "neck", "shoulder_w", "hand_r", "head_r", "head_z"):
		spec[key] = DEFAULT[key] * k
	for key in ("leg_r", "torso_r", "arm", "arm_r", "foot"):
		spec[key] = tuple(v * k for v in DEFAULT[key])
	spec["shoulder_w"] *= shoulder
	spec["torso_r"] = tuple(v * bulk for v in spec["torso_r"])
	return spec


def scale_of(b):
	return b.s["head_z"] / DEFAULT["head_z"]


def add_hands(b):
	"""Кисти отдельными костями: у героя их нет (оружие на предплечье), игре они нужны по имени."""
	J, s = b.J, b.s
	for side in ("l", "r"):
		d = J["fore_dir_" + side]
		b.rig.bone("hand_" + side, J["wrist_" + side], J["hand_" + side] + d * s["hand_r"], "fore_" + side)


def surcoat(b, col):
	"""Синяя накидка поверх кольчуги, без золотой каймы — тот же крой, что у героя."""
	s = b.s
	tab = lathe(
		[
			(s["torso_r"][0] * 1.07, 0.0),
			(s["torso_r"][1] * 1.05, s["chest"] - s["waist"]),
			(s["torso_r"][2] * 1.04, s["shoulder"] - s["waist"] - 0.04),
			(s["torso_r"][2] * 0.86, s["shoulder"] - s["waist"] + 0.035),
		],
		col=col, seg=18, scale=(0.8, s["torso_flat"] * 1.06, 1.0), smooth=180)
	move(tab, at=b.J["waist"])
	b.add(tab, "chest")


def device(b, scale=1.0):
	"""Золотой крест замка на груди, чуть впереди накидки, чтобы не утонул в ней."""
	s = b.s
	y = s["torso_r"][1] * s["torso_flat"] * 1.22 + 0.02
	z = (s["chest"] + s["shoulder"]) * 0.5 - 0.04
	k = scale
	b.add(box((0.046 * k, 0.016, 0.13 * k), at=(0, y, z), col=P.gold, bevel=0.004, mat=METAL()), "chest")
	b.add(box((0.13 * k, 0.016, 0.046 * k), at=(0, y, z + 0.012 * k), col=P.gold, bevel=0.004, mat=METAL()), "chest")


def cap(b, col, point=0.16, brim=True):
	"""Шапка выше глаз: нижнее кольцо на лбу, лицо не закрыто."""
	hr, h = b.s["head_r"], b.J["head"]
	z0 = hr * 0.28
	b.add(lathe(
		[
			(hr * 0.9, z0),
			(hr * 1.02, z0 + hr * 0.18),
			(hr * 0.7, z0 + point * 0.55),
			(hr * 0.22, z0 + point * 0.85),
			(0.0, z0 + point),
		],
		at=h, col=col, seg=16, smooth=180, cap=False), "head")
	if brim:
		b.add(lathe(
			[(hr * 0.88, z0 - 0.008), (hr * 1.08, z0 + 0.004), (hr * 0.9, z0 + 0.02)],
			at=h, col=mix(col, "#000000", 0.22), seg=16, cap=False), "head")


def soft_cap(b, col):
	"""Шапка поверх всей макушки. cap() уже головы: сфера торчит дырой сверху."""
	hr, h = b.s["head_r"], b.J["head"]
	z0 = hr * 0.42
	b.add(lathe(
		[
			(hr * 1.18, z0),
			(hr * 1.28, z0 + hr * 0.18),
			(hr * 1.05, hr * 0.85),
			(hr * 0.45, hr * 1.12),
			(0.0, hr * 1.28),
		],
		at=h, col=col, seg=16, smooth=180, cap=True), "head")
	b.add(lathe(
		[(hr * 1.12, z0 - 0.006), (hr * 1.38, z0 + 0.012), (hr * 1.12, z0 + 0.03)],
		at=h, col=mix(col, "#000000", 0.2), seg=16, cap=False), "head")


def pointed_hood(b, col):
	"""Капюшон лучника: острый верх и хвост на затылок, лицо открыто."""
	cap(b, col, point=b.s["head_r"] * 1.35, brim=False)
	hr, h = b.s["head_r"], b.J["head"]
	b.add(limb(
		h + Vector((0, -hr * 0.5, hr * 0.15)),
		b.J["neck"] + Vector((0, -hr * 0.45, -0.02)),
		hr * 0.58, hr * 0.26, col=col, seg=8), "head")
	s = b.s
	b.add(lathe(
		[(s["torso_r"][2] * 1.35, -0.03), (s["torso_r"][2] * 1.0, 0.05), (0.1, 0.12)],
		at=b.J["shoulders"], col=col, seg=16, scale=(1.02, 0.78, 1.0), smooth=180, cap=False), "chest")


def floppy_hat(b, col):
	"""Мягкий колпак следопыта: короткая тулья и большой мягкий верх, падающий
	назад-вбок почти до плеча. Тулью держим низкой — иначе силуэт читается горшком."""
	hr, h = b.s["head_r"], b.J["head"]
	cloth = CLOTH()
	dark = mix(col, "#000000", 0.2)
	z0 = hr * 0.22
	# Короткая тулья: узкая у лба, чуть расширяется кверху; верх закрыт вокруг
	# приплюснутой шапки волос (её верх 0.78 hr, экватор 1.0 hr над центром головы).
	b.add(lathe(
		[
			(hr * 1.1, z0),
			(hr * 1.2, z0 + hr * 0.22),
			(hr * 1.06, z0 + hr * 0.45),
			(hr * 0.8, z0 + hr * 0.58),
			(hr * 0.55, z0 + hr * 0.68),
			(hr * 0.22, z0 + hr * 0.8),
			(0.0, z0 + hr * 0.92),
		],
		at=h, col=col, seg=16, smooth=180, cap=False, mat=cloth), "head")
	# Валик над лбом и светлый кант по его краю.
	b.add(lathe(
		[(hr * 1.06, z0 - 0.008), (hr * 1.3, z0 + 0.02), (hr * 1.1, z0 + 0.05)],
		at=h, col=dark, seg=16, cap=False, mat=cloth), "head")
	b.add(lathe(
		[(hr * 1.28, z0 + 0.018), (hr * 1.32, z0 + 0.014), (hr * 1.28, z0 + 0.01)],
		at=h, col=mix(col, "#ffffff", 0.25), seg=16, cap=False, mat=cloth), "head")
	# Мягкий верх: толстый мешок из двух колен, висит назад-вбок до плеча.
	root = h + Vector((0.0, -hr * 0.15, z0 + hr * 0.4))
	kink = h + Vector((hr * 0.28, -hr * 0.5, z0 + hr * 0.88))
	end = h + Vector((hr * 0.6, -hr * 1.05, z0 - hr * 0.05))
	b.add(limb(root, kink, hr * 0.6, hr * 0.56, col=col, seg=10, mat=cloth), "head")
	b.add(limb(kink, end, hr * 0.56, hr * 0.38, col=col, seg=10, mat=cloth), "head")
	b.add(sphere(hr * 0.38, at=end, col=col, seg=10, mat=cloth), "head")


def tunic(b, col):
	"""Гладкая туника следопыта: тот же крой, что стёганка, но без полос."""
	s = b.s
	wr, cr, sr = s["torso_r"]
	w = s["waist"]
	# Низ уже пояса (b.belt до wr*1.1), иначе ремень тонет в тунике; ворот повыше.
	ob = lathe(
		[
			(wr * 1.0, -0.025), (wr * 1.05, 0.05),
			(cr * 1.1, s["chest"] - w), (cr * 1.14, s["chest"] - w + 0.07),
			(sr * 1.1, s["shoulder"] - w - 0.02), (sr * 0.9, s["shoulder"] - w + 0.045),
			(0.095, s["neck"] - w + 0.02), (0.0, s["neck"] - w + 0.03),
		],
		col=col, seg=18, scale=(1.0, s["torso_flat"] * 1.06, 1.0), smooth=180, mat=CLOTH())
	move(ob, at=b.J["waist"])
	b.add(ob, "chest")
	# Ворот-стойка поверх края туники.
	b.add(lathe(
		[(0.085, 0.0), (0.108, 0.024), (0.096, 0.055)],
		at=b.J["neck"], col=mix(col, "#000000", 0.14), seg=16,
		scale=(1.0, s["torso_flat"], 1.0), cap=False, mat=CLOTH()), "chest")


def tunic_sleeves(b, col):
	"""Рукава туники до запястья: тоньше стёганных, чтобы наручи сели сверху. Манжета тёмной."""
	s, J = b.s, b.J
	cloth = CLOTH()
	cuff = mix(col, "#000000", 0.18)
	for side in ("l", "r"):
		sh, el, wr = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
		b.add(limb(sh, el, s["arm_r"][0] * 1.22, s["arm_r"][1] * 1.14, col=col, seg=10, mat=cloth), "arm_" + side)
		b.add(limb(el, wr, s["arm_r"][1] * 1.12, s["arm_r"][2] * 1.08, col=col, seg=10, mat=cloth), "fore_" + side)
		b.add(limb(wr.lerp(el, 0.14), wr, s["arm_r"][2] * 1.14, s["arm_r"][2] * 1.1, col=cuff, seg=10, mat=cloth), "fore_" + side)


def tunic_skirt(b, col, length, flare):
	"""Подол туники со складками: затенение волной по кругу, как у gambeson полосы."""
	s = b.s
	wr = s["torso_r"][0]
	z = s["waist"] - 0.02
	prof = [(wr * flare, z - length), (wr * (1.0 + (flare - 1.0) * 0.5), z - length * 0.5), (wr * 1.06, z)]
	ob = lathe(prof, col=col, seg=28, scale=(1.0, s["torso_flat"] * 1.05, 1.0), smooth=180, mat=CLOTH())

	def folds(c, _n):
		wave = math.sin(math.atan2(c.y, c.x) * 7.0)
		if wave > 0.15:
			return mix(col, "#000000", 0.18 * wave)
		return None

	paint_faces(ob, folds)
	b.add(ob, "hips")
	# Разрез подола спереди: тёмная полоса от низа вверх по складке.
	flat = s["torso_flat"] * 1.05
	slit = mix(col, "#000000", 0.4)
	p_low = Vector((0.0, wr * flare * flat * 1.01, z - length + 0.012))
	p_high = Vector((0.0, wr * (1.0 + (flare - 1.0) * 0.5) * flat * 1.01, z - length * 0.35))
	b.add(limb(p_low, p_high, 0.016, 0.011, col=slit, seg=8, mat=CLOTH()), "hips")
	# Кайма по низу подола.
	hem = mix(col, "#000000", 0.16)
	b.add(lathe([(wr * flare * 0.99, z - length - 0.012), (wr * flare * 1.015, z - length + 0.004), (wr * flare * 0.99, z - length + 0.024)], col=hem, seg=28, scale=(1.0, s["torso_flat"] * 1.05, 1.0), cap=False, mat=CLOTH()), "hips")


def bracers(b, col):
	"""Широкие кожаные наручи от запястья почти до локтя, с тёмным краем и ремешками."""
	s, J = b.s, b.J
	leather = LEATHER()
	edge = mix(col, "#000000", 0.25)
	strap = mix(col, "#000000", 0.45)
	for side in ("l", "r"):
		el, wr = J["elbow_" + side], J["wrist_" + side]
		top = wr.lerp(el, 0.72)
		b.add(limb(top, wr, s["arm_r"][2] * 1.4, s["arm_r"][2] * 1.26, col=col, mat=leather), "fore_" + side)
		b.add(limb(top, top.lerp(wr, 0.14), s["arm_r"][2] * 1.5, s["arm_r"][2] * 1.42, col=edge, mat=leather), "fore_" + side)
		# Два ремешка поверх наруча.
		for t in (0.32, 0.64):
			b.add(limb(wr.lerp(top, t), wr.lerp(top, t + 0.055), s["arm_r"][2] * 1.44, s["arm_r"][2] * 1.44, col=strap, mat=leather), "fore_" + side)


def cuffed_boots(b, col):
	"""Высокие сапоги с широким отворотом и светлой подошвой, как у следопыта."""
	s, J = b.s, b.J
	leather = LEATHER()
	edge = mix(col, "#000000", 0.2)
	fw, fl, fh = s["foot"]
	sole = mix(col, "#ffffff", 0.35)
	for side in ("l", "r"):
		knee, ank = J["knee_" + side], J["ankle_" + side]
		top = ank.lerp(knee, 0.62)
		b.add(limb(ank, top, s["leg_r"][2] * 1.3, s["leg_r"][1] * 1.18, col=col, mat=leather), "shin_" + side)
		b.add(limb(top, top.lerp(ank, 0.16), s["leg_r"][1] * 1.42, s["leg_r"][1] * 1.3, col=edge, mat=leather), "shin_" + side)
		# Светлая подошва чуть шире стопы, чтобы читалась сбоку.
		b.add(sphere(1.0, at=(ank.x, ank.y + fl * 0.22, fh * 0.42), col=sole, scale=(fw * 0.58, fl * 0.56, fh * 0.3), seg=12, mat=leather), "shin_" + side)


def chest_strap(b, k):
	"""Перекидной ремень колчана через грудь: от правого плеча к левому бедру."""
	s = b.s
	y = s["torso_r"][1] * s["torso_flat"] * 1.18 + 0.015
	z = (s["chest"] + s["waist"]) * 0.5
	b.add(box((0.58 * k, 0.018, 0.055 * k), at=(0.0, y, z), col=P.leather_dark, bevel=0.006, rot=(0, 52, 0), mat=LEATHER()), "chest")
	b.add(box((0.055 * k, 0.026, 0.07 * k), at=(0.0, y + 0.012, z), col=P.gold, bevel=0.008, rot=(0, 52, 0), mat=METAL()), "chest")


def ranger_face(b, brow="#4a3428", hair="#5a3a22"):
	"""Лицо следопыта: большие тёмные глаза с бликом (без белков — на маленькой
	голове белки дают сову), брови, улыбка, уши, пряди у висков."""
	s, J = b.s, b.J
	hr, h = s["head_r"], J["head"]
	fy = hr * s["head_scale"][1]
	gap = hr * 0.5
	for sx in (-1.0, 1.0):
		pos = h + Vector((sx * gap, fy * 0.86, hr * 0.06))
		# Миндальный тёмный глаз, влипший в лицо; блик у верхнего края.
		b.add(sphere(hr * 0.19, at=pos, col="#241f1c", scale=(0.85, 0.45, 1.3), seg=12), "head")
		b.add(sphere(hr * 0.05, at=pos + Vector((hr * 0.05, hr * 0.09, hr * 0.09)), col="#ffffff", seg=6), "head")
		b.add(box((hr * 0.3, 0.03, 0.024), at=pos + Vector((0.0, 0.014, hr * 0.27)), col=brow, bevel=0.007, rot=(0, sx * 12, 0)), "head")
		b.add(sphere(hr * 0.2, at=h + Vector((sx * hr * 0.95, 0.0, -hr * 0.02)), col=s["skin"], seg=8), "head")
	b.add(sphere(hr * 0.16, at=h + Vector((0.0, fy * 0.98, -hr * 0.26)), col=mix(s["skin"], "#804030", 0.25), seg=10, scale=(0.9, 1.1, 1.0)), "head")
	# Улыбка двумя дольками: концы приподняты.
	mz = -hr * 0.44
	for sx in (-1.0, 1.0):
		b.add(box((hr * 0.2, 0.014, 0.02), at=h + Vector((sx * hr * 0.1, fy * 0.94, mz + hr * 0.05)), col="#8a4a3a", bevel=0.006, rot=(0, -sx * 28, 0)), "head")
	# Пряди у висков из-под колпака.
	for sx in (-1.0, 1.0):
		b.add(sphere(hr * 0.16, at=h + Vector((sx * hr * 0.78, fy * 0.62, hr * 0.12)), col=hair, seg=8, scale=(0.7, 0.8, 1.2)), "head")


def hip_pouch(b, k):
	"""Подсумок на поясе слева, поверх подола."""
	s = b.s
	x = -s["torso_r"][0] * 1.24
	z = s["waist"] - 0.1 * k
	b.add(box((0.1 * k, 0.055 * k, 0.12 * k), at=Vector((x, 0.0, z)), col=P.leather_dark, bevel=0.018, rot=(0, 0, 6), mat=LEATHER()), "hips")
	b.add(box((0.1 * k, 0.05 * k, 0.03 * k), at=Vector((x, 0.012, z + 0.05 * k)), col=P.leather, bevel=0.008, rot=(0, 0, 6), mat=LEATHER()), "hips")
	b.add(box((0.028 * k, 0.02 * k, 0.024 * k), at=Vector((x, 0.035, z + 0.02 * k)), col=P.gold, bevel=0.005, mat=METAL()), "hips")


def tall_plume(b, col):
	"""Высокий плюмаж. Штатный plume у шлема — низкий гребень, в строю сверху его не видно."""
	hr, h = b.s["head_r"], b.J["head"]
	base = h + Vector((0.0, -0.02, hr * 1.2))
	rise = hr * 2.3
	b.add(sphere(hr * 0.18, at=base, col=P.gold, seg=8, mat=METAL()), "head")
	fans = ((0.0, 0.0, 1.0, 1.0, col), (-1.0, -0.02, 0.78, 0.72, mix(col, DARK, 0.35)), (1.0, -0.02, 0.78, 0.72, mix(col, DARK, 0.35)))
	for sx, back, ht, rad, feather in fans:
		tip = base + Vector((sx * hr * 0.7, back - 0.06, rise * ht))
		mid = base.lerp(tip, 0.5) + Vector((sx * hr * 0.12, -0.015, 0))
		r = hr * 0.22 * rad
		b.add(limb(base, mid, r * 0.65, r, col=feather, seg=7), "head")
		b.add(limb(mid, tip, r, r * 0.22, col=feather, seg=7), "head")


def gambeson(b, col):
	"""Стёганка: пухлее кольчуги, горизонтальные полосы."""
	s = b.s
	wr, cr, sr = s["torso_r"]
	w = s["waist"]
	ob = lathe(
		[
			(wr * 1.1, -0.02), (wr * 1.18, 0.05), (wr * 1.08, 0.1),
			(cr * 1.12, s["chest"] - w), (cr * 1.18, s["chest"] - w + 0.08),
			(sr * 1.12, s["shoulder"] - w - 0.02), (sr * 0.92, s["shoulder"] - w + 0.04),
			(0.09, s["neck"] - w - 0.01), (0.0, s["neck"] - w),
		],
		col=col, seg=18, scale=(1.0, s["torso_flat"] * 1.08, 1.0), smooth=180)
	move(ob, at=b.J["waist"])

	def stripes(c, _n):
		return mix(col, DARK, 0.22) if int(math.floor(c.z / 0.055)) % 2 == 0 else None

	paint_faces(ob, stripes)
	b.add(ob, "chest")


def padded_sleeves(b, col):
	s, J = b.s, b.J
	for side in ("l", "r"):
		sh, el, wr = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
		b.add(limb(sh, el, s["arm_r"][0] * 1.28, s["arm_r"][1] * 1.18, col=col, seg=10), "arm_" + side)
		b.add(limb(el, el.lerp(wr, 0.85), s["arm_r"][1] * 1.16, s["arm_r"][2] * 1.2, col=col, seg=10), "fore_" + side)


def shirt_sleeves(b, col):
	"""Рукава до локтя: предплечья работяги голые. Манжета, чтобы обрез не выглядел рваным."""
	s, J = b.s, b.J
	cuff = mix(col, "#000000", 0.18)
	for side in ("l", "r"):
		sh, el = J["shoulder_" + side], J["elbow_" + side]
		end = sh.lerp(el, 0.72)
		b.add(limb(sh, end, s["arm_r"][0] * 1.15, s["arm_r"][1] * 1.02, col=col, seg=10), "arm_" + side)
		b.add(sphere(s["arm_r"][1] * 1.18, at=end, col=cuff, scale=(1.25, 1.25, 0.4), seg=8), "arm_" + side)


# ----- то, чего нет у Biped -----

def make_bow(k):
	"""Длинный лук: рукоять в нуле, выстрел +Y, тетива сзади.

	Прогиб около 20 см. Прежний, в несколько сантиметров, сбоку читался прямой палкой,
	а нижнее плечо упиралось в землю у сапога.
	"""
	upper, lower = 0.72 * k, 0.42 * k
	sag = 0.20 * k
	pts = [
		(0.0, -sag * 0.9, -lower),
		(0.0, -sag * 0.28, -lower * 0.5),
		(0.0, 0.01 * k, 0.0),
		(0.0, -sag * 0.28, upper * 0.5),
		(0.0, -sag * 1.0, upper),
	]
	radii = [0.010 * k, 0.015 * k, 0.021 * k, 0.015 * k, 0.009 * k]
	parts = [limb(pts[i], pts[i + 1], radii[i], radii[i + 1], col=P.wood, seg=7) for i in range(4)]
	parts.append(cyl(0.026 * k, 0.12 * k, col=P.leather, seg=8, mat=LEATHER()))
	parts.append(cyl(0.030 * k, 0.036 * k, col=P.leather_dark, seg=8, mat=LEATHER()))
	# Тёмные обмотки у концов плеч.
	parts.append(limb(pts[0], Vector(pts[0]).lerp(Vector(pts[1]), 0.4), 0.012 * k, col=P.leather_dark, seg=5, mat=LEATHER()))
	parts.append(limb(pts[4], Vector(pts[4]).lerp(Vector(pts[3]), 0.4), 0.011 * k, col=P.leather_dark, seg=5, mat=LEATHER()))
	parts.append(limb(pts[0], pts[-1], 0.008 * k, col=P.rope, seg=5))
	parts.append(sphere(0.016 * k, at=pts[0], col=P.steel, seg=6, mat=METAL()))
	parts.append(sphere(0.016 * k, at=pts[-1], col=P.steel, seg=6, mat=METAL()))
	return join(parts, "bow")


def make_arrow(k):
	"""Стрела вдоль +Y: оперение у тетивы, наконечник вперёд. Без жёлтого — это цвет осаждающих."""
	length = 0.66 * k
	y0 = -0.17 * k
	shaft = cyl(0.008 * k, length, col=P.wood_light, seg=6, rot=(-90, 0, 0), at=(0, y0 + length * 0.5, 0))
	head = cone(0.014 * k, 0.07 * k, at=(0, y0 + length - 0.012 * k, 0), col=P.steel, seg=6, rot=(-90, 0, 0), mat=METAL())
	parts = [shaft, head]
	for ang in (0, 120, 240):
		fin = box((0.004 * k, 0.07 * k, 0.02 * k), col=P.cloth_white, bevel=0)
		parts.append(move(fin, rot=(0, ang, 0), at=(0, y0 + 0.04 * k, 0)))
	return join(parts, "arrow")


def add_quiver(b, k):
	"""Колчан наискось за спиной: горловина к левому плечу, оперение торчит над ним."""
	leather = LEATHER()
	parts = [
		cyl(0.055 * k, 0.44 * k, col=P.leather_dark, seg=8, mat=leather),
		cyl(0.066 * k, 0.032 * k, at=(0, 0, 0.21 * k), col=P.leather, seg=8, mat=leather),
		cyl(0.06 * k, 0.03 * k, at=(0, 0, -0.2 * k), col=P.leather, seg=8, mat=leather),
		# Петля лямки на горловине.
		box((0.02 * k, 0.03 * k, 0.07 * k), at=(0, 0.062 * k, 0.14 * k), col=P.leather, bevel=0.005, mat=leather),
	]
	for x, y in ((0.018, 0.012), (-0.018, 0.01), (0.0, -0.018), (0.015, -0.012)):
		base = Vector((x * k, y * k, 0.22 * k))
		parts.append(cyl(0.0055 * k, 0.22 * k, at=base + Vector((0, 0, 0.08 * k)), col=P.wood_light, seg=4))
		parts.append(box((0.005 * k, 0.024 * k, 0.034 * k), at=base + Vector((0, 0, 0.2 * k)), col=P.cloth_white, bevel=0))
	q = join(parts, "quiver")
	s = b.s
	back = -s["torso_r"][1] * s["torso_flat"] - 0.09 * k
	move(q, rot=(0, -28, 0), at=Vector((s["shoulder_w"] * 0.1, back, s["chest"])))
	b.add(q, "chest")


def make_banner(k):
	"""Знамя за спиной: древко вдоль Z от нуля, полотнище наклонено назад, чтобы сверху была плоскость, а не ребро."""
	pole_h = 1.5 * k
	bar_z = pole_h - 0.05 * k
	pole = cyl(0.018 * k, pole_h, at=(0, 0, pole_h * 0.5), col=P.wood_dark, seg=8)
	finial = sphere(0.04 * k, at=(0, 0, pole_h), col=P.gold, seg=8, mat=METAL())
	bar = cyl(0.014 * k, 0.54 * k, at=(0, 0, bar_z), col=P.wood, seg=6, rot=(0, 90, 0))
	caps = [sphere(0.026 * k, at=(sx * 0.27 * k, 0, bar_z), col=P.gold, seg=6, mat=METAL()) for sx in (-1.0, 1.0)]
	# Рамка, а не золотая плита: сзади тоже синее полотнище и крест.
	w, h, t = 0.50 * k, 0.56 * k, 0.04 * k
	frame = [
		box((w, 0.02 * k, t), at=(0, 0, h * 0.5 - t * 0.5), col=P.gold, bevel=0.002, mat=METAL()),
		box((w, 0.02 * k, t), at=(0, 0, -h * 0.5 + t * 0.5), col=P.gold, bevel=0.002, mat=METAL()),
		box((t, 0.02 * k, h), at=(-w * 0.5 + t * 0.5, 0, 0), col=P.gold, bevel=0.002, mat=METAL()),
		box((t, 0.02 * k, h), at=(w * 0.5 - t * 0.5, 0, 0), col=P.gold, bevel=0.002, mat=METAL()),
	]

	def flag_face(y):
		cloth = box((w - t * 2.4, 0.01 * k, h - t * 2.4), at=(0, y, 0), col=TEAM, bevel=0.002)
		cv = box((0.062 * k, 0.016 * k, 0.26 * k), at=(0, y, 0.02 * k), col=P.gold, bevel=0.002, mat=METAL())
		ch = box((0.22 * k, 0.016 * k, 0.058 * k), at=(0, y, 0.05 * k), col=P.gold, bevel=0.002, mat=METAL())
		return [cloth, cv, ch]

	panel = join(frame + flag_face(0.014 * k) + flag_face(-0.014 * k), "panel")
	# Наклон назад: сверху полотнище — синее пятно с золотым крестом, и оно не лезет в затылок.
	move(panel, rot=(34, 0, 0), at=(0, -0.06 * k, bar_z - 0.16 * k))
	return join([pole, finial, bar, panel] + caps, "banner")


def add_banner(b, k):
	s = b.s
	y = -s["torso_r"][1] * s["torso_flat"] - 0.30 * k
	base = Vector((0.0, y, s["shoulder"] - 0.16 * k))
	b.rig.bone("banner", base, base + Vector((0, -0.06 * k, 0.42 * k)), "chest")
	ban = make_banner(k)
	move(ban, at=base)
	b.add(ban, "banner")
	# Гнездо на спине не качается: древко крутится внутри него.
	b.add(cyl(0.045 * k, 0.1 * k, at=base + Vector((0, 0.02 * k, 0.04 * k)), col=P.leather_dark, seg=8, rot=(20, 0, 0)), "chest")


def make_axe(k):
	"""Топор в плоскости удара (YZ): Biped.axe развёрнут боком и в замахе бьёт плашмя."""
	length = 0.7 * k
	handle = cyl(0.02 * k, length * 0.86, col=P.wood_dark, seg=8, rot=(90, 0, 0), at=(0, length * 0.34, 0))
	wrap = cyl(0.026 * k, 0.1 * k, col=P.leather, seg=8, rot=(90, 0, 0), at=(0, 0.06 * k, 0))
	butt = sphere(0.028 * k, at=(0, -0.05 * k, 0), col=P.iron, seg=8, mat=METAL())
	eye = box((0.045 * k, 0.07 * k, 0.04 * k), at=(0, length * 0.74, 0), col=P.iron, bevel=0.006, mat=METAL())
	# Контур в XY, толщина по Z; поворот Y на 90° кладёт лезвие в плоскость YZ.
	bit = prism(
		[(0.0, -0.02), (0.16, -0.06), (0.2, 0.04), (0.12, 0.12), (0.0, 0.08)],
		0.02 * k, col=P.steel, mat=METAL(), bevel=0.004)
	move(bit, rot=(0, 90, 0), at=(0, length * 0.78, 0.02 * k))
	return join([handle, wrap, butt, eye, bit], "axe")


def add_crate(b, k):
	s = b.s
	y = -s["torso_r"][1] * s["torso_flat"] - 0.2 * k
	z = s["chest"] + 0.02 * k
	body = box((0.36 * k, 0.22 * k, 0.26 * k), at=(0, y, z), col=P.wood, bevel=0.008)
	slat_a = box((0.38 * k, 0.03 * k, 0.04 * k), at=(0, y - 0.1 * k, z + 0.06 * k), col=P.wood_dark, bevel=0.003)
	slat_b = box((0.38 * k, 0.03 * k, 0.04 * k), at=(0, y - 0.1 * k, z - 0.06 * k), col=P.wood_dark, bevel=0.003)
	# Тряпица на крышке: сверху короб — коричневый прямоугольник с синим пятном.
	rag = box((0.16 * k, 0.14 * k, 0.018 * k), at=(0.02 * k, y - 0.01 * k, z + 0.14 * k), col=TEAM, bevel=0.002)
	rope = cyl(0.01 * k, 0.3 * k, at=(0, y, z + 0.02 * k), col=P.rope, seg=6, rot=(0, 90, 0))
	b.add(join([body, slat_a, slat_b, rag, rope], "crate"), "chest")


def _drop_faces(ob, fn):
	"""Удалить грани, для которых fn(центр) истинно. Разрез плаща, чтобы ноги не резали ткань."""
	bm = bmesh.new()
	bm.from_mesh(ob.data)
	dead = [f for f in bm.faces if fn(f.calc_center_median())]
	if dead:
		bmesh.ops.delete(bm, geom=dead, context="FACES")
	bm.to_mesh(ob.data)
	bm.free()
	return ob


def make_knife(k):
	"""Короткий нож вдоль +Z: рукоять у нуля, клинок вперёд. +Z кладётся вдоль предплечья."""
	blade = 0.22 * k
	return join([
		cyl(0.013 * k, 0.08 * k, at=(0, 0, -0.02 * k), col=P.wood_dark, seg=6),
		sphere(0.018 * k, at=(0, 0, -0.06 * k), col=P.iron, seg=6, mat=METAL()),
		box((0.055 * k, 0.012 * k, 0.014 * k), at=(0, 0, 0.02 * k), col=P.iron, bevel=0.002, mat=METAL()),
		box((0.032 * k, 0.008 * k, blade), at=(0, 0, 0.03 * k + blade * 0.5), col=P.steel, bevel=0, mat=METAL()),
		cone(0.016 * k, 0.04 * k, at=(0, 0, 0.03 * k + blade), col=P.steel, seg=4, mat=METAL()),
	], "knife")


def make_staff(k, length):
	"""Трость вдоль +Z. Хват в нуле, кадило на расстоянии length — тот конец, который в покое у земли.

	Жест лечения поднимает руку вперёд-вверх, и конец, смотревший вниз, описывает дугу вверх.
	Поэтому фонарь сидит на нижнем конце, а не на набалдашнике.
	"""
	glow_col = "#c6ee62"
	mat = glow("doctor_censer", glow_col, 8.0)
	core = glow("doctor_core", "#f4ffc8", 14.0)
	z = length
	return join([
		cyl(0.015 * k, length + 0.12 * k, at=(0, 0, length * 0.5 - 0.05 * k), col=P.wood_dark, seg=8),
		cyl(0.024 * k, 0.1 * k, at=(0, 0, 0.01 * k), col=P.leather_dark, seg=8),
		cyl(0.028 * k, 0.024 * k, at=(0, 0, 0.04 * k), col=TEAM, seg=8),
		sphere(0.03 * k, at=(0, 0, -0.07 * k), col=P.brass, seg=8, mat=METAL()),
		sphere(0.05 * k, at=(0, 0, z), col=glow_col, seg=10, mat=mat),
		sphere(0.026 * k, at=(0, 0, z), col="#f4ffc8", seg=8, mat=core),
		cyl(0.056 * k, 0.01 * k, at=(0, 0, z), col=P.brass, seg=8, mat=METAL()),
		sphere(0.018 * k, at=(0, 0, z + 0.04 * k), col=P.brass, seg=6, mat=METAL()),
	], "staff")


def doctor_hat(b):
	"""Широкие поля и синяя лента на тулье. Поля шире плеч — сверху это тёмный диск с синим кольцом."""
	hr, h = b.s["head_r"], b.J["head"]
	col = "#100e0c"
	# Поля выше маски: глаза и клюв под ними, а не в тени ребра.
	z0 = hr * 0.46
	b.add(lathe(
		[
			(hr * 0.92, z0),
			(hr * 1.05, z0 + hr * 0.22),
			(hr * 0.72, z0 + hr * 0.95),
			(hr * 0.22, z0 + hr * 1.22),
			(0.0, z0 + hr * 1.38),
		],
		at=h, col=col, seg=16, smooth=180), "head")
	b.add(lathe(
		[
			(hr * 0.88, z0 - 0.012),
			(hr * 2.15, z0 - 0.018),
			(hr * 2.22, z0 + 0.004),
			(hr * 0.9, z0 + 0.012),
		],
		at=h, col=col, seg=22, cap=False), "head")
	# Лента лежит на тулье над полями и выступает наружу, иначе сверху её закрывает поле.
	b.add(lathe(
		[
			(hr * 1.08, z0 + 0.014),
			(hr * 1.24, z0 + 0.022),
			(hr * 1.24, z0 + hr * 0.38),
			(hr * 1.06, z0 + hr * 0.44),
		],
		at=h, col=TEAM, seg=16, cap=False), "head")


def doctor_mask(b):
	"""Клюв длиннее полей шляпы и почти горизонтальный: вниз — не достаёт груди, вперёд — виден сверху."""
	hr, h = b.s["head_r"], b.J["head"]
	plate = h + Vector((0.0, hr * 0.55, -0.04))
	b.add(sphere(hr * 0.58, at=plate, col=MASK, scale=(1.3, 0.78, 1.2), seg=12), "head")
	tilt = -102.0
	axis = Vector((0.0, -math.sin(math.radians(tilt)), math.cos(math.radians(tilt))))
	length = hr * 2.45
	base = h + Vector((0.0, hr * 0.9, -0.03))
	beak = lathe(
		[
			(hr * 0.28, 0.0),
			(hr * 0.2, length * 0.22),
			(hr * 0.1, length * 0.55),
			(hr * 0.04, length * 0.82),
			(0.0, length),
		],
		col=MASK, seg=10, smooth=180)
	paint_grad(beak, MASK, MASK_TIP, axis=2)
	b.add(move(beak, at=base, rot=(tilt, 0, 0)), "head")
	tip = base + axis * length
	b.add(sphere(hr * 0.03, at=tip + Vector((0.012, 0.008, -0.012)), col="#2c2822", seg=6), "head")
	b.add(sphere(hr * 0.03, at=tip + Vector((-0.012, 0.008, -0.012)), col="#2c2822", seg=6), "head")
	for sx in (-1.0, 1.0):
		eye = h + Vector((sx * hr * 0.46, hr * 1.4, -hr * 0.34))
		b.add(cyl(hr * 0.22, hr * 0.05, at=eye, col=P.brass, seg=14, rot=(90, 0, 0), mat=METAL()), "head")
		b.add(sphere(hr * 0.16, at=eye + Vector((0, hr * 0.04, 0)), col="#d5eee8", scale=(1.0, 0.36, 1.0), seg=12, mat=METAL()), "head")


def doctor_coat(b):
	"""Плащ до щиколоток. Перед открыт, низ сзади уведён за мах ноги: шаг идёт в разрез, а не сквозь ткань.

	Ниже колена ткань сидит на бедре и голени и ходит вместе с ногой.
	"""
	s, J = b.s, b.J
	w = s["waist"]
	wr, cr, sr = s["torso_r"]
	hem = 0.10
	length = w - hem
	robe = lathe(
		[
			(wr * 1.35, -0.22),
			(wr * 1.5, 0.02),
			(cr * 1.28, s["chest"] - w),
			(sr * 1.35, s["shoulder"] - w - 0.02),
			(sr * 1.0, s["shoulder"] - w + 0.05),
			(0.09, s["neck"] - w),
			(0.06, s["neck"] - w + 0.05),
			(0.0, s["neck"] - w + 0.08),
		],
		col=WAX, seg=16, scale=(1.04, s["torso_flat"] * 1.12, 1.0), smooth=180)
	b.add(move(robe, at=J["waist"]), "chest")
	# Пелерина на плечах — силуэт плаща сверху, не достаёт до маха колена.
	capelet = lathe(
		[
			(sr * 1.65, -0.01),
			(sr * 1.85, 0.05),
			(sr * 1.2, 0.12),
			(0.08, 0.16),
		],
		col=WAX, seg=16, scale=(1.12, 0.9, 1.0), smooth=180, cap=False)
	b.add(move(capelet, at=J["shoulders"] + Vector((0, 0.02, 0.02))), "chest")
	skirt = lathe(
		[
			(0.36, -length),
			(0.31, -length * 0.62),
			(0.26, -length * 0.28),
			(wr * 1.5, 0.02),
		],
		col=WAX, seg=20, scale=(1.0, 1.06, 1.0), smooth=180, cap=False)
	# Сдвиг назад до выреза: задний край оказывается за пяткой в шаге, перед остаётся открытым.
	move(skirt, at=(0.0, -0.06, w))
	_drop_faces(skirt, lambda c: c.y > -0.02)
	paint_faces(skirt, lambda c, _n: WAX_FOLD if c.z < w - length + 0.035 else None)
	b.add(skirt, "hips")
	for side, sx in (("l", -1.0), ("r", 1.0)):
		hip, knee, ank = J["hip_" + side], J["knee_" + side], J["ankle_" + side]
		fwd = Vector((0.0, 0.05, 0.0))
		out = Vector((sx * 0.025, 0.0, 0.0))
		b.add(limb(hip + fwd + out, knee + fwd * 0.85 + out, s["leg_r"][0] * 1.35, s["leg_r"][1] * 1.25, col=WAX, seg=8, flat=0.42), "thigh_" + side)
		b.add(limb(knee + fwd * 0.65 + out, ank + Vector((0.0, 0.025, 0.015)) + out, s["leg_r"][1] * 1.22, s["leg_r"][2] * 1.55, col=WAX, seg=8, flat=0.4), "shin_" + side)


def doctor_sash(b):
	"""Широкая синяя перевязь с правого плеча на левый бок, поверх плаща."""
	s, J = b.s, b.J
	a = J["shoulder_r"] + Vector((0.03, 0.1, 0.04))
	c = Vector((-s["torso_r"][0] * 0.9, s["torso_r"][0] * 1.15, s["waist"] - 0.08))
	b.add(limb(a, c, 0.07, 0.055, col=TEAM, seg=8, flat=0.36), "chest")
	b.add(box((0.08, 0.02, 0.045), at=tuple(a.lerp(c, 0.48) + Vector((0, 0.03, 0))), col=P.gold, bevel=0.004, mat=METAL()), "chest")


def doctor_sleeves(b):
	s, J = b.s, b.J
	for side in ("l", "r"):
		sh, el, wr = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
		b.add(limb(sh, el, s["arm_r"][0] * 1.4, s["arm_r"][1] * 1.25, col=WAX, seg=8), "arm_" + side)
		b.add(limb(el, wr, s["arm_r"][1] * 1.22, s["arm_r"][2] * 1.5, col=WAX, seg=8), "fore_" + side)
	b.gloves("#241c16")


def add_satchel(b, k):
	"""Сумка с травами на левом боку, снаружи плаща."""
	s = b.s
	origin = Vector((-s["torso_r"][0] * 1.35, 0.1, s["waist"] - 0.04))
	parts = [
		box((0.13 * k, 0.07 * k, 0.15 * k), at=origin, col=P.leather, bevel=0.01),
		box((0.12 * k, 0.045 * k, 0.035 * k), at=origin + Vector((0, 0.015 * k, 0.08 * k)), col=P.leather_dark, bevel=0.005),
		cyl(0.008 * k, 0.16 * k, at=origin + Vector((0, 0.01 * k, 0.1 * k)), col=P.leather_dark, seg=6, rot=(0, 90, 0)),
		cyl(0.012 * k, 0.055 * k, at=origin + Vector((0.035 * k, 0.03 * k, 0.1 * k)), col="#8fbfb0", seg=6),
	]
	for i, col in enumerate((P.leaf, P.leaf_dark, P.leaf_light, "#7ea04a")):
		ang = i * 1.35
		parts.append(sphere(
			0.02 * k,
			at=origin + Vector((math.sin(ang) * 0.03 * k, 0.025 * k, 0.1 * k)),
			col=col, scale=(0.7, 0.45, 1.35), seg=6))
	b.add(join(parts, "satchel"), "hips")


# ----- анимации поверх набора Biped -----

def _with_action(rig, name):
	ad = rig.ob.animation_data
	muted = [tr.mute for tr in ad.nla_tracks]
	for tr in ad.nla_tracks:
		tr.mute = True
	ad.action = bpy.data.actions[name]
	return ad, muted


def _restore(rig, ad, muted):
	ad.action = None
	for tr, was in zip(ad.nla_tracks, muted):
		tr.mute = was
	for pb in rig.ob.pose.bones:
		pb.rotation_quaternion = (1, 0, 0, 0)
		pb.location = (0, 0, 0)
		pb.scale = (1, 1, 1)


def key_euler(rig, action, bone, keys):
	"""Дописать поворот кости в уже собранное действие. Углы — как в Rig.action."""
	ad, muted = _with_action(rig, action)
	pb = rig.ob.pose.bones[bone]
	rest = pb.bone.matrix_local.to_3x3()
	prev = None
	for frame, value in keys:
		world = Euler((math.radians(value[0]), math.radians(value[1]), math.radians(value[2])), "XYZ").to_matrix()
		quat = (rest.inverted() @ world @ rest).to_quaternion()
		if prev is not None and quat.dot(prev) < 0.0:
			quat.negate()
		prev = quat.copy()
		pb.rotation_quaternion = quat
		pb.keyframe_insert("rotation_quaternion", frame=frame)
	_restore(rig, ad, muted)


def key_scale(rig, action, bone, length, fn):
	ad, muted = _with_action(rig, action)
	pb = rig.ob.pose.bones[bone]
	for frame in range(length + 1):
		s = max(float(fn(frame)), 0.001)
		pb.scale = (s, s, s)
		pb.keyframe_insert("scale", frame=frame)
	_restore(rig, ad, muted)


def rest_pose(rig):
	ad = rig.ob.animation_data
	if ad is None:
		return
	ad.action = None
	for tr in ad.nla_tracks:
		tr.mute = False
	for pb in rig.ob.pose.bones:
		pb.rotation_quaternion = (1, 0, 0, 0)
		pb.location = (0, 0, 0)
		pb.scale = (1, 1, 1)
	bpy.context.view_layer.update()


def bounds(b, action, frame):
	ad, muted = _with_action(b.rig, action)
	bpy.context.scene.frame_set(frame)
	bpy.context.view_layer.update()
	deps = bpy.context.evaluated_depsgraph_get()
	ev = b.rig.mesh.evaluated_get(deps)
	mw = ev.matrix_world
	me = ev.to_mesh()
	zs = [(mw @ v.co).z for v in me.vertices]
	ev.to_mesh_clear()
	_restore(b.rig, ad, muted)
	return (min(zs), max(zs)) if zs else (0.0, 0.0)


def loop_delta(rig, name):
	"""Насколько поза кадра 0 отличается от последнего. 0 — цикл замкнут."""
	act = bpy.data.actions[name]
	end = int(round(act.frame_range[1]))
	ad, muted = _with_action(rig, name)

	def snap(frame):
		bpy.context.scene.frame_set(frame)
		bpy.context.view_layer.update()
		poses = []
		for pb in rig.ob.pose.bones:
			q = pb.rotation_quaternion
			poses.append((abs(q.dot(q)), tuple(round(c, 4) for c in pb.location), tuple(round(c, 4) for c in pb.scale)))
		return [pb.rotation_quaternion.copy() for pb in rig.ob.pose.bones], poses

	qa, _a = snap(0)
	qb, pb = snap(end)
	_restore(rig, ad, muted)
	rot = max(1.0 - abs(a.dot(b)) for a, b in zip(qa, qb))
	return rot


def common_shots(extra):
	base = [
		("idle", dict(action="idle", frame=8, yaw=32, pitch=16, zoom=0.92)),
		("back", dict(action="idle", frame=8, yaw=208, pitch=20, zoom=0.92)),
		("top", dict(action="idle", frame=0, yaw=18, pitch=66, zoom=0.82)),
		("walk", dict(action="walk", frame=6, yaw=50, pitch=18, zoom=0.9)),
	]
	return base + extra


def publish(b, hit, shots):
	if SHOW:
		for suffix, kw in shots:
			preview("%s_%s" % (b.name, suffix), rig=b.rig, **kw)
	crown = b.s["head_z"] + b.s["head_r"] * b.s["head_scale"][2]
	z_idle = bounds(b, "idle", 0)
	z_walk = min(bounds(b, "walk", 6)[0], bounds(b, "walk", 18)[0])
	anims = []
	for act in sorted(bpy.data.actions, key=lambda a: a.name):
		end = int(round(act.frame_range[1]))
		anims.append("%s %d/%.2fs" % (act.name, end, end / FPS))
	loops = "idle %.5f walk %.5f" % (loop_delta(b.rig, "idle"), loop_delta(b.rig, "walk"))
	bones = [pb.name for pb in b.rig.ob.pose.bones]
	need = ",".join(n for n in ("hand_l", "hand_r", "head") if n in bones)
	n = tris(b.rig.mesh)
	print("REPORT %s | crown %.3f | z_idle %.3f..%.3f | z_walk_min %.3f | %d tris | %s | hit %s | loop %s | %s" % (
		b.name, crown, z_idle[0], z_idle[1], z_walk, n, ", ".join(anims), hit, loops, need))
	rest_pose(b.rig)
	b.export()


def deform(rig, action, frame, bone):
	"""Как кость переносит точку из позы привязки в мир на этом кадре."""
	ad, muted = _with_action(rig, action)
	bpy.context.scene.frame_set(frame)
	bpy.context.view_layer.update()
	pb = rig.ob.pose.bones[bone]
	M = pb.matrix @ pb.bone.matrix_local.inverted()
	_restore(rig, ad, muted)
	return M


def place_along(ob, origin, direction):
	"""Объект собран вдоль +Z: повернуть +Z в direction и поставить начало в origin."""
	quat = Vector((0, 0, 1)).rotation_difference(Vector(direction).normalized())
	ob.data.transform(Matrix.Translation(Vector(origin)) @ quat.to_matrix().to_4x4())
	return ob


def attach(b, ob, bone):
	"""Вклеить деталь в уже собранный меш. Поза к этому моменту известна, привязка — нет."""
	group = ob.vertex_groups.new(name=bone)
	group.add(range(len(ob.data.vertices)), 1.0, "REPLACE")
	mesh = b.rig.mesh
	name = mesh.name
	parent = mesh.parent
	joined = join([mesh, ob], name)
	joined.parent = parent
	b.rig.mesh = joined
	return joined


def key_loop(rig, action, bone, euler, length, mid=None):
	"""Замкнуть цикл: кадры 0 и length совпадают. mid затирает уже существующий средний ключ."""
	keys = [(0, euler), (length, euler)]
	if length >= 12:
		keys.insert(1, (length // 2, euler if mid is None else mid))
	key_euler(rig, action, bone, keys)


# Покой лекаря. Кадр 0 лечения и падения совпадает с ним, трость в этой позе стоит у земли.
DOC_IDLE = {
	"spine": (-8, 0, 3),
	"head": (-10, 0, -4),
	"arm_r": (12, 28, 0),
	"fore_r": (16, 0, 0),
	"arm_l": (8, 16, -4),
	"fore_l": (24, 0, 0),
}


def pose_doctor_loops(b):
	A = DOC_IDLE
	key_loop(b.rig, "idle", "spine", A["spine"], 60, (-10, 0, 2))
	key_loop(b.rig, "idle", "head", A["head"], 60, (-8, 0, -6))
	key_loop(b.rig, "idle", "arm_r", A["arm_r"], 60)
	key_loop(b.rig, "idle", "fore_r", A["fore_r"], 60)
	key_loop(b.rig, "idle", "arm_l", A["arm_l"], 60, (10, 18, -4))
	key_loop(b.rig, "idle", "fore_l", A["fore_l"], 60)
	# Трость качается мало: большой мах руки зарывает нижний конец в землю.
	key_euler(b.rig, "walk", "arm_r", [(0, (-4, 26, 0)), (12, (28, 26, 0)), (24, (-4, 26, 0))])
	key_euler(b.rig, "walk", "fore_r", [(0, (12, 0, 0)), (12, (22, 0, 0)), (24, (12, 0, 0))])
	key_euler(b.rig, "walk", "arm_l", [(0, (22, 12, 0)), (12, (-12, 12, 0)), (24, (22, 12, 0))])
	key_euler(b.rig, "death", "arm_r", [(0, A["arm_r"])])
	key_euler(b.rig, "death", "fore_r", [(0, A["fore_r"])])
	key_euler(b.rig, "death", "spine", [(0, A["spine"])])
	key_euler(b.rig, "death", "head", [(0, A["head"])])


def doctor_attack_keys():
	A = DOC_IDLE
	return {
		"spine": [(0, A["spine"]), (6, (-2, 0, -2)), (12, (8, 0, -2)), (18, (0, 0, 0)), (24, A["spine"])],
		"head": [(0, A["head"]), (6, (-2, 0, 2)), (12, (16, 0, 4)), (18, (4, 0, 0)), (24, A["head"])],
		"arm_r": [(0, A["arm_r"]), (6, (72, 30, 0)), (12, (150, 34, 0)), (18, (46, 28, 0)), (24, A["arm_r"])],
		"fore_r": [(0, A["fore_r"]), (6, (10, 0, 0)), (12, (6, 0, 0)), (18, (14, 0, 0)), (24, A["fore_r"])],
		"arm_l": [(0, A["arm_l"]), (12, (22, 18, -6)), (24, A["arm_l"])],
		"fore_l": [(0, A["fore_l"]), (12, (14, 0, 0)), (24, A["fore_l"])],
		"thigh_r": [(0, (-4, 0, -6)), (24, (-4, 0, -6))],
		"thigh_l": [(0, (6, 0, 6)), (24, (6, 0, 6))],
		"shin_l": [(0, (-10, 0, 0)), (24, (-10, 0, 0))],
		"hips.loc": [(0, (0, 0, -0.012)), (12, (0, -0.02, -0.016)), (24, (0, 0, -0.012))],
	}


def _segment_gap(p, a, b):
	ab = b - a
	denom = ab.length_squared
	t = 0.0 if denom < 1e-8 else max(0.0, min(1.0, (p - a).dot(ab) / denom))
	return ((a + ab * t) - p).length


def _staff_at_frame(b, origin, local, length):
	"""Кадр уже включён: хват, кадило, зазор древка до головы и предплечья до клюва."""
	bpy.context.view_layer.update()
	pb = b.rig.ob.pose.bones["fore_r"]
	M = pb.matrix @ pb.bone.matrix_local.inverted()
	grip = M @ Vector(origin)
	direction = M.to_3x3() @ Vector(local).normalized()
	tip = grip + direction * length
	butt = grip - direction * 0.1
	hp = b.rig.ob.pose.bones["head"]
	head_m = hp.matrix @ hp.bone.matrix_local.inverted()
	head = head_m @ b.J["head"]
	gap = min(_segment_gap(head, butt, tip), _segment_gap(head, grip, tip))
	hr = b.s["head_r"]
	tilt = math.radians(-102.0)
	axis = Vector((0.0, -math.sin(tilt), math.cos(tilt)))
	beak = head_m @ (Vector(b.J["head"]) + Vector((0.0, hr * 0.9, -0.03)) + axis * (hr * 2.45 * 0.42))
	shoulder = b.rig.ob.pose.bones["arm_r"].matrix.translation.copy()
	elbow = pb.matrix.translation.copy()
	arm_gap = min(_segment_gap(beak, shoulder, elbow), _segment_gap(beak, elbow, grip))
	return grip, tip, gap, arm_gap


def _to_hat(b, p):
	"""Поза уже включена: точка в системе шляпы, поля лежат в плоскости z = hr*0.46."""
	hp = b.rig.ob.pose.bones["head"]
	M = (hp.matrix @ hp.bone.matrix_local.inverted()).inverted()
	return M @ Vector(p) - Vector(b.J["head"])


def _disc_clear(a, c, z, radius):
	"""Насколько ось отрезка промахивается мимо диска. Отрицательное — сечёт."""
	best = 1.0
	dz = c.z - a.z
	if abs(dz) >= 1e-5:
		u = (z - a.z) / dz
		if 0.0 <= u <= 1.0:
			hit = a.lerp(c, u)
			best = math.hypot(hit.x, hit.y) - radius
	for p in (a, c):
		if abs(p.z - z) < 0.03:
			best = min(best, math.hypot(p.x, p.y) - radius)
	return best


def _hat_clearance(b, grip, tip):
	"""Зазор древка и руки до полей и тульи. Поля шире плеч, вертикальная трость у головы их протыкает."""
	hr = b.s["head_r"]
	z0 = hr * 0.46
	brim = hr * 2.24
	g = _to_hat(b, grip)
	t = _to_hat(b, tip)
	elbow = _to_hat(b, b.rig.ob.pose.bones["fore_r"].matrix.translation)
	shoulder = _to_hat(b, b.rig.ob.pose.bones["arm_r"].matrix.translation)
	staff = _disc_clear(g, t, z0, brim + 0.02)
	arm = min(
		_disc_clear(shoulder, elbow, z0, brim + 0.07),
		_disc_clear(elbow, g, z0, brim + 0.06),
	)
	crown_top = z0 + hr * 1.42
	for u in (0.3, 0.5, 0.7, 0.9):
		p = g.lerp(t, u)
		if z0 + 0.02 < p.z < crown_top:
			tnorm = (p.z - z0) / (hr * 1.38)
			envelope = hr * 1.15 * max(0.0, 1.0 - tnorm) + 0.03
			staff = min(staff, math.hypot(p.x, p.y) - envelope)
	return staff, arm


def choose_heal(b, origin, local, length):
	"""Кадило выше шляпы и сбоку от полей: жест читается как подъём, рука не сечёт клюв."""
	idle_arm = DOC_IDLE["arm_r"]
	idle_fore = DOC_IDLE["fore_r"]
	best = None
	near = None

	def mix(a, c, t):
		return tuple(a[i] + (c[i] - a[i]) * t for i in range(3))

	def measure(arm_e, fore_e):
		key_euler(b.rig, "attack", "arm_r", [
			(0, idle_arm), (6, mix(idle_arm, arm_e, 0.45)), (12, arm_e),
			(18, mix(idle_arm, arm_e, 0.4)), (24, idle_arm),
		])
		key_euler(b.rig, "attack", "fore_r", [
			(0, idle_fore), (6, mix(idle_fore, fore_e, 0.45)), (12, fore_e),
			(18, mix(idle_fore, fore_e, 0.4)), (24, idle_fore),
		])
		worst = 1.0
		peak = None
		for frame in (6, 9, 12, 18):
			ad, muted = _with_action(b.rig, "attack")
			bpy.context.scene.frame_set(frame)
			grip, tip, gap, arm_gap = _staff_at_frame(b, origin, local, length)
			staff_c, arm_c = _hat_clearance(b, grip, tip)
			_restore(b.rig, ad, muted)
			worst = min(worst, staff_c, arm_c, gap - 0.26, arm_gap - 0.11)
			if frame == 12:
				peak = (tip.z, gap, grip.x, arm_gap, staff_c, arm_c)
		return worst, peak

	for ax in (96, 122, 146, 166):
		for ay in (36, 58, 82, 104, -36, -58):
			for fx in (-16, 10, 40, 72):
				arm_e = (float(ax), float(ay), 0.0)
				fore_e = (float(fx), 0.0, 0.0)
				worst, peak = measure(arm_e, fore_e)
				tip_z, _gap, hand_x, _arm, staff_c, arm_c = peak
				if hand_x < 0.08:
					continue
				rank = (min(tip_z, 2.45), min(worst, 0.14))
				if tip_z > 1.9 and worst > 0.0 and (near is None or rank > near[0]):
					near = (rank, arm_e, fore_e, peak, worst)
				if tip_z < 2.0 or worst < 0.035:
					continue
				score = min(tip_z, 2.45) + min(worst, 0.12) * 3.0
				if best is None or score > best[0]:
					best = (score, arm_e, fore_e, peak, worst)
	if best is None and near is not None:
		best = (0.0, near[1], near[2], near[3], near[4])
		print("HEAL relaxed")
	if best is None:
		arm_e, fore_e = (146.0, 58.0, 0.0), (10.0, 0.0, 0.0)
		print("HEAL fallback")
	else:
		arm_e, fore_e = best[1], best[2]
		tip_z, gap, hand_x, arm_gap, staff_c, arm_c = best[3]
		print("HEAL arm (%.0f %.0f) fore %.0f tip_z %.2f gap %.2f hand_x %.2f arm %.2f brim %.2f armbrim %.2f" % (
			arm_e[0], arm_e[1], fore_e[0], tip_z, gap, hand_x, arm_gap, staff_c, arm_c))
	key_euler(b.rig, "attack", "arm_r", [
		(0, idle_arm), (6, mix(idle_arm, arm_e, 0.45)), (12, arm_e),
		(18, mix(idle_arm, arm_e, 0.4)), (24, idle_arm),
	])
	key_euler(b.rig, "attack", "fore_r", [
		(0, idle_fore), (6, mix(idle_fore, fore_e, 0.45)), (12, fore_e),
		(18, mix(idle_fore, fore_e, 0.4)), (24, idle_fore),
	])
	for frame in (0, 6, 9, 12, 18, 24):
		ad, muted = _with_action(b.rig, "attack")
		bpy.context.scene.frame_set(frame)
		grip, tip, gap, arm_gap = _staff_at_frame(b, origin, local, length)
		staff_c, arm_c = _hat_clearance(b, grip, tip)
		_restore(b.rig, ad, muted)
		print("HEAL f%d tip_z %.2f gap %.2f hand_x %.2f arm %.2f brim %.2f" % (
			frame, tip.z, gap, grip.x, arm_gap, min(staff_c, arm_c)))


def plant_staff(b, k):
	"""Поставить трость так, чтобы в покое кадило было у земли снаружи плаща."""
	M = deform(b.rig, "idle", 0, "fore_r")
	R = M.to_3x3()
	hand_w = M @ b.grip("r")
	grip_w = hand_w + Vector((0.07, 0.06, 0.02))
	origin = M.inverted() @ grip_w
	down = Vector((0.38, 0.1, -1.0)).normalized()
	local = R.inverted() @ down
	L = (grip_w.z - 0.06) / max(-down.z, 0.2)
	length = max(L, 0.35)
	staff = make_staff(k, length)
	place_along(staff, origin, local)
	attach(b, staff, "fore_r")
	return origin, local, length


def plant_knife(b, k):
	"""Нож в левой руке вдоль предплечья. В покое рука опущена — остриё вниз; выпад выпрямляет её вперёд."""
	direction = Vector(b.J["fore_dir_l"]).normalized()
	knife = make_knife(k)
	# Гарда у края кулака, клинок торчит дальше кисти, чуть снаружи ладони.
	g = Vector(b.grip("l")) + direction * (0.045 * k)
	place_along(knife, g, direction)
	outward = Vector((-1.0, 0.0, 0.15))
	outward = (outward - direction * outward.dot(direction)).normalized()
	knife.data.transform(Matrix.Translation(outward * 0.02 * k))
	attach(b, knife, "fore_l")
	for name, frame in (("idle", 0), ("attack", KNIFE_HIT), ("work", WORK_HIT)):
		M = deform(b.rig, name, frame, "fore_l")
		d = (M.to_3x3() @ direction).normalized()
		tip = M @ (g + direction * (0.24 * k))
		print("KNIFE %s f%d dir (%.2f %.2f %.2f) tip (%.2f %.2f %.2f)" % (
			name, frame, d.x, d.y, d.z, tip.x, tip.y, tip.z))


def knife_attack_keys():
	"""Выпад левой. Правая с топором остаётся внизу и чуть отводится назад. Кадр 0 совпадает с покоем."""
	return {
		"spine": [(0, (-2, 0, 0)), (4, (6, 0, 10)), (8, (-8, 0, -12)), (11, (-4, 0, -4)), (15, (-2, 0, 0))],
		"head": [(0, (0, 0, 4)), (4, (2, 0, -6)), (8, (4, 0, 6)), (15, (0, 0, 4))],
		"arm_l": [(0, (4, 5, 0)), (4, (-20, 16, 0)), (8, (84, 6, 0)), (11, (50, 4, 0)), (15, (4, 5, 0))],
		"fore_l": [(0, (30, 0, 0)), (4, (72, 0, 0)), (8, (6, 0, 0)), (11, (18, 0, 0)), (15, (30, 0, 0))],
		"arm_r": [(0, (4, -5, 0)), (4, (-6, -12, 0)), (8, (-22, -10, 0)), (11, (-10, -8, 0)), (15, (4, -5, 0))],
		"fore_r": [(0, (38, 0, 0)), (4, (48, 0, 0)), (8, (58, 0, 0)), (11, (48, 0, 0)), (15, (38, 0, 0))],
		"thigh_l": [(0, (6, 0, 6)), (8, (30, 0, 6)), (15, (6, 0, 6))],
		"shin_l": [(0, (-10, 0, 0)), (8, (-36, 0, 0)), (15, (-10, 0, 0))],
		"thigh_r": [(0, (-4, 0, -6)), (8, (-20, 0, -6)), (15, (-4, 0, -6))],
		"hips.loc": [(0, (0, 0, -0.012)), (8, (0, 0.1, -0.04)), (15, (0, 0, -0.012))],
	}


def soldier_body(b):
	b.body().face(brow="#5a3a22")
	add_hands(b)
	surcoat(b, TEAM)
	return b


def swordsman(veteran=False):
	from sword_guard import dress

	reset()
	name = "swordsman_veteran" if veteran else "swordsman"
	b = Biped(name, **proportions(1.85, 0.96, 0.98))
	add_hands(b)
	dress(b, veteran)
	b.sword("r", length=0.76 * scale_of(b), guard=P.gold)
	b.build().anims("slash")
	count = tris(b.rig.mesh)
	if count > 5000:
		raise ValueError(f"{name}: {count} треугольников, у мечника предел 5000")
	publish(b, "attack f%d" % SLASH_HIT, common_shots([
		("attack", dict(action="attack", frame=SLASH_HIT, yaw=62, pitch=14, zoom=0.9)),
		("windup", dict(action="attack", frame=4, yaw=62, pitch=16, zoom=0.9)),
	]))


def commander():
	reset()
	b = Biped("commander", torso=MAIL, legs="#3b3f4a", boots=P.leather, hands=P.leather, **proportions(1.95, 1.08, 1.02))
	soldier_body(b)
	k = scale_of(b)
	b.beard("#6b4326", size=0.72)
	b.boots().gloves().skirt(TEAM, length=0.38 * k, flare=1.3).belt(buckle=P.gold)
	b.helmet(P.steel)
	tall_plume(b, TEAM)
	b.pauldrons(P.steel, 0.9)
	b.cape(DARK, length=0.88, trim=P.gold)
	device(b, 0.95)
	add_banner(b, k)
	b.sword("r", length=0.82 * k, guard=P.gold)
	b.build().anims("slash")
	# Знамя отстаёт на шаг. Кадры 0 и 24 совпадают — цикл шага не рвётся.
	key_euler(b.rig, "walk", "banner", [
		(0, (-4, 0, -5)),
		(6, (2, 0, 5)),
		(12, (-4, 0, -5)),
		(18, (2, 0, 5)),
		(24, (-4, 0, -5)),
	])
	publish(b, "attack f%d" % SLASH_HIT, common_shots([
		("attack", dict(action="attack", frame=SLASH_HIT, yaw=58, pitch=16, zoom=0.78)),
		("walk_b", dict(action="walk", frame=18, yaw=140, pitch=22, zoom=0.78)),
	]))


def archer_attack_keys():
	# Кадр 0 совпадает с покоем лучника (почти прямая левая рука — лук висит вертикально).
	# К кадру 12 рука поднята: вертикальный лук наклоняется вместе с ней, стрела смотрит вверх-вперёд.
	return {
		"spine": [(0, (-2, 0, 0)), (6, (2, 0, -6)), (12, (4, 0, -8)), (15, (2, 0, -4)), (20, (0, 0, -2)), (24, (-2, 0, 0))],
		"head": [(0, (0, 0, 4)), (6, (12, 0, 8)), (12, (22, 0, 10)), (15, (16, 0, 6)), (20, (6, 0, 4)), (24, (0, 0, 4))],
		"arm_l": [(0, (6, 6, 0)), (6, (34, 2, 4)), (12, (62, -4, 8)), (15, (62, -4, 8)), (20, (18, 2, 4)), (24, (6, 6, 0))],
		"fore_l": [(0, (12, 0, 0)), (6, (10, 0, 0)), (12, (8, 0, 0)), (15, (8, 0, 0)), (20, (12, 0, 0)), (24, (12, 0, 0))],
		"arm_r": [(0, (4, -5, 0)), (6, (30, -20, 10)), (12, (52, -24, 14)), (15, (68, -6, 6)), (20, (18, -6, 2)), (24, (4, -5, 0))],
		"fore_r": [(0, (38, 0, 0)), (6, (78, 0, 0)), (12, (100, 0, 0)), (15, (18, 0, 0)), (20, (28, 0, 0)), (24, (38, 0, 0))],
		"hips.loc": [(0, (0, 0, -0.012)), (12, (0, -0.02, -0.025)), (24, (0, 0, -0.012))],
		"thigh_l": [(0, (6, 0, 6)), (12, (12, 0, 6)), (24, (6, 0, 6))],
		"thigh_r": [(0, (-4, 0, -6)), (24, (-4, 0, -6))],
		"shin_l": [(0, (-10, 0, 0)), (24, (-10, 0, 0))],
	}


def arrow_visible(frame):
	# Натянута к кадру удара и пропадает в сам кадр выпуска.
	if frame < 5:
		return 0.001
	if frame < 8:
		return (frame - 5) / 3.0
	if frame < SHOT_HIT:
		return 1.0
	return 0.001


def archer():
	reset()
	# Следопыт с референса: синяя туника с крестом, мягкий колпак, ремень и колчан
	# наискось, наручи и сапоги с отворотами. Кисти голые — наручи их не закрывают.
	b = Biped("archer", torso=DARK, legs=PANTS, boots=P.leather, hands=P.skin, **proportions(1.85, 0.9, 0.94))
	b.body()
	# Волосы под колпаком: штатный шар 1.07 hr пролезает сквозь низкую тулью,
	# поэтому приплюснутый: экватор чуть шире головы, верх до 0.75 hr. Сдвиг
	# назад-вниз, чтобы сзади из-под полей читалась полоса волос, а не зигзаг.
	hr, hh = b.s["head_r"], b.J["head"]
	b.add(sphere(hr * 1.02, at=hh + Vector((0, -0.05, -0.03)), col="#5a3a22", scale=(1.0, 0.95, 0.78), seg=16), "head")
	ranger_face(b)
	add_hands(b)
	k = scale_of(b)
	tunic(b, TEAM)
	tunic_sleeves(b, TEAM)
	floppy_hat(b, TEAM)
	cuffed_boots(b, P.leather)
	bracers(b, P.leather)
	tunic_skirt(b, TEAM, length=0.26 * k, flare=1.18)
	b.belt(buckle=P.gold)
	device(b, 1.15)
	chest_strap(b, k)
	hip_pouch(b, k)
	add_quiver(b, k)
	g = b.grip("l")
	bow = make_bow(k)
	move(bow, at=g)
	b.add(bow, "fore_l")
	b.rig.bone("arrow", g, g + Vector((0, 0.22 * k, 0)), "fore_l")
	arrow = make_arrow(k)
	move(arrow, at=g)
	b.add(arrow, "arrow")
	b.build().anims("none")
	# Левая рука почти прямая: иначе сгиб локтя из общего idle заваливает лук.
	key_euler(b.rig, "idle", "arm_l", [(0, (6, 6, 0)), (30, (8, 8, 0)), (60, (6, 6, 0))])
	key_euler(b.rig, "idle", "fore_l", [(0, (12, 0, 0)), (30, (15, 0, 0)), (60, (12, 0, 0))])
	key_euler(b.rig, "walk", "arm_l", [(0, (10, 4, 0)), (12, (-6, 4, 0)), (24, (10, 4, 0))])
	key_euler(b.rig, "walk", "fore_l", [(0, (14, 0, 0)), (12, (10, 0, 0)), (24, (14, 0, 0))])
	b.rig.action("attack", 24, archer_attack_keys())
	hidden = lambda _f: 0.001
	for name, length in (("idle", 60), ("walk", 24), ("death", 30)):
		key_scale(b.rig, name, "arrow", length, hidden)
	key_scale(b.rig, "attack", "arrow", 24, arrow_visible)
	publish(b, "attack f%d" % SHOT_HIT, common_shots([
		("draw", dict(action="attack", frame=12, yaw=58, pitch=18, zoom=0.85)),
		("attack", dict(action="attack", frame=SHOT_HIT, yaw=58, pitch=18, zoom=0.85)),
		("raise", dict(action="attack", frame=6, yaw=70, pitch=16, zoom=0.85)),
	]))


def _worker_body(name):
	"""Общая фигура работяги. Нож к ней добавляется отдельно и модель worker не меняет."""
	reset()
	b = Biped(name, torso=LINEN, legs=PANTS, boots=P.leather, hands=P.skin, skin=P.skin, **proportions(1.75, 1.02, 1.06))
	b.body(bare_arms=True).face(brow="#5a3a22")
	b.beard("#6b4326", size=0.88)
	add_hands(b)
	k = scale_of(b)
	shirt_sleeves(b, LINEN)
	soft_cap(b, TEAM)
	b.boots().belt(buckle=P.iron)
	add_crate(b, k)
	axe = make_axe(k)
	move(axe, at=b.grip("r"), rot=(34, 0, 0))
	b.add(axe, "fore_r")
	return b, k


def worker():
	b, _k = _worker_body("worker")
	b.build().anims("none", extra=("work",))
	publish(b, "work f%d" % WORK_HIT, common_shots([
		("windup", dict(action="work", frame=9, yaw=68, pitch=16, zoom=0.9)),
		("work", dict(action="work", frame=WORK_HIT, yaw=68, pitch=14, zoom=0.9)),
	]))


def doctor():
	reset()
	b = Biped("doctor", torso=WAX, legs=WAX, boots="#241910", hands="#241c16", skin="#161311", **proportions(1.85, 0.96, 0.94))
	b.body()
	add_hands(b)
	k = scale_of(b)
	doctor_coat(b)
	doctor_sleeves(b)
	doctor_sash(b)
	doctor_hat(b)
	doctor_mask(b)
	b.boots("#241910")
	add_satchel(b, k)
	b.build().anims("none")
	pose_doctor_loops(b)
	origin, local, length = plant_staff(b, k)
	b.rig.action("attack", 24, doctor_attack_keys())
	choose_heal(b, origin, local, length)
	publish(b, "attack f%d" % HEAL_HIT, common_shots([
		("front", dict(action="idle", frame=0, yaw=0, pitch=8, zoom=0.86)),
		("side", dict(action="idle", frame=0, yaw=92, pitch=6, zoom=0.8)),
		("walk0", dict(action="walk", frame=0, yaw=78, pitch=12, zoom=0.8)),
		("walk18", dict(action="walk", frame=18, yaw=78, pitch=12, zoom=0.8)),
		("heal", dict(action="attack", frame=HEAL_HIT, yaw=62, pitch=14, zoom=0.75)),
		("heal_up", dict(action="attack", frame=9, yaw=62, pitch=18, zoom=0.78)),
		("heal_side", dict(action="attack", frame=HEAL_HIT, yaw=108, pitch=10, zoom=0.72)),
	]))


def worker_knife():
	b, k = _worker_body("worker_knife")
	b.build().anims("none", extra=("work",))
	b.rig.action("attack", 15, knife_attack_keys())
	# Замах топора — правой. Левая с ножом остаётся у бедра, иначе клинок входит в живот.
	key_euler(b.rig, "work", "arm_l", [
		(0, (4, 5, 0)), (9, (8, 10, 0)), (13, (4, 6, 0)), (22, (4, 5, 0)),
	])
	key_euler(b.rig, "work", "fore_l", [
		(0, (30, 0, 0)), (9, (34, 0, 0)), (13, (30, 0, 0)), (22, (30, 0, 0)),
	])
	plant_knife(b, k)
	publish(b, "attack f%d" % KNIFE_HIT, common_shots([
		("windup", dict(action="work", frame=9, yaw=68, pitch=16, zoom=0.9)),
		("work", dict(action="work", frame=WORK_HIT, yaw=68, pitch=14, zoom=0.9)),
		("stab", dict(action="attack", frame=KNIFE_HIT, yaw=-72, pitch=8, zoom=1.0)),
		("stab_f", dict(action="attack", frame=KNIFE_HIT, yaw=16, pitch=10, zoom=1.0)),
	]))


# Мушкет около 1.4 м, прямая ось. Хват правой — у замка, левая на цевье.
# Ствол привязан к правому предплечью, поэтому в любой позе остаётся в правой руке;
# левая только догоняет цевьё. Залп — кадр MUSKET_HIT из 30.
GUN_LEN = 1.40
GRIP_ALONG = 0.22
OFF_ALONG = 0.54
OFF_LIFT = -0.034
BUFF = "#e6d3b0"
NAVY = "#24324e"
HAT_COL = "#1a3e86"
BOOT_COL = "#241810"
CUFF_COL = "#d2b48a"
STOCK_COL = mix(P.wood, P.wood_dark, 0.55)
BARREL_COL = mix(P.iron, P.steel, 0.28)
MUZZLE_COL = mix(P.brass, P.gold, 0.45)


def _mk_axes(forward, up_hint):
	"""Правая тройка: вправо, вверх, вдоль ствола. Вверх — подсказка, не обязана быть перпендикулярна."""
	z = Vector(forward).normalized()
	x = z.cross(Vector(up_hint))
	if x.length < 1e-6:
		x = z.cross(Vector((1.0, 0.0, 0.0)))
		if x.length < 1e-6:
			x = z.cross(Vector((0.0, 1.0, 0.0)))
	x.normalize()
	y = x.cross(z).normalized()
	return x, y, z


def _mk_up_hint(fwd):
	# У вертикального ствола «верх» приклада — назад, иначе тройка вырождается.
	if abs(fwd.z) > 0.82:
		return Vector((0.15, -1.0, 0.0))
	return Vector((0.0, 0.0, 1.0))


def _mk_rolled(fwd, roll):
	right, up, z = _mk_axes(fwd, _mk_up_hint(fwd))
	if abs(roll) > 1e-6:
		up = Matrix.Rotation(roll, 3, z) @ up
		right, up, z = _mk_axes(z, up)
	return right, up, z


def _mk_dir(yaw, pitch):
	cp = math.cos(pitch)
	return Vector((math.sin(yaw) * cp, math.cos(yaw) * cp, math.sin(pitch)))


def _mk_rolls(shoulder, grip, fwd, vg, l1):
	"""Крен, при котором локоть оказывается ровно на длине плеча. Сетка его почти не ловит."""
	r0, u0, f = _mk_rolled(fwd, 0.0)
	vx, vy, vz = vg.x, vg.y, vg.z
	d = Vector(grip) - Vector(shoulder) - f * vz
	perp2 = vx * vx + vy * vy
	target = (d.length_squared + perp2 - l1 * l1) * 0.5
	p = d.dot(r0) * vx + d.dot(u0) * vy
	q = d.dot(r0) * vy - d.dot(u0) * vx
	s = math.hypot(p, q)
	if s < 1e-8:
		return [0.0] if abs(target) < 1e-4 else []
	if abs(target) > s + 1e-4:
		return []
	alpha = math.atan2(q, p)
	delta = math.acos(max(-1.0, min(1.0, target / s)))
	if delta < 1e-3:
		return [alpha]
	return [alpha - delta, alpha + delta]


def _mk_quat(pb, euler):
	rest = pb.bone.matrix_local.to_3x3()
	world = Euler((math.radians(euler[0]), math.radians(euler[1]), math.radians(euler[2])), "XYZ").to_matrix()
	return (rest.inverted() @ world @ rest).to_quaternion()


def _mk_loc(pb, loc):
	rest = pb.bone.matrix_local.to_3x3()
	return rest.inverted() @ Vector(loc)


def _mk_iso(rig):
	ad = rig.ob.animation_data
	prev = ad.action
	muted = [tr.mute for tr in ad.nla_tracks]
	ad.action = None
	for tr in ad.nla_tracks:
		tr.mute = True
	return ad, prev, muted


def _mk_release(rig, ad, prev, muted):
	ad.action = prev
	for tr, was in zip(ad.nla_tracks, muted):
		tr.mute = was
	for pb in rig.ob.pose.bones:
		pb.rotation_quaternion = (1, 0, 0, 0)
		pb.location = (0, 0, 0)
		pb.scale = (1, 1, 1)
	bpy.context.view_layer.update()


def _mk_body(b, spec):
	"""Поставить корпус без действия, чтобы плечи встали туда, куда их поставит та же ключ-кривая."""
	pose = b.rig.ob.pose.bones
	for pb in pose:
		pb.rotation_quaternion = (1, 0, 0, 0)
		pb.location = (0, 0, 0)
	for name in ("hips", "spine", "chest", "head"):
		if spec.get(name):
			pose[name].rotation_quaternion = _mk_quat(pose[name], spec[name])
	if spec.get("hips_loc"):
		pose["hips"].location = _mk_loc(pose["hips"], spec["hips_loc"])
	bpy.context.view_layer.update()
	hp = pose["head"]
	cp = pose["chest"]
	wp = pose["hips"]
	hd = hp.matrix @ hp.bone.matrix_local.inverted()
	cd = cp.matrix @ cp.bone.matrix_local.inverted()
	wd = wp.matrix @ wp.bone.matrix_local.inverted()
	return {
		"sr": pose["arm_r"].head.copy(),
		"sl": pose["arm_l"].head.copy(),
		"head": hd @ b.J["head"],
		"head_rot": hd.to_3x3().copy(),
		"chest": cd @ b.J["chest"],
		"waist": wd @ Vector((0.0, 0.0, b.s["waist"])),
	}


def _mk_peek(b, spec, cache):
	key = tuple(sorted((k, tuple(v)) for k, v in spec.items()))
	if key in cache:
		return cache[key]
	ad, prev, muted = _mk_iso(b.rig)
	bpy.context.scene.frame_set(0)
	got = _mk_body(b, spec)
	_mk_release(b.rig, ad, prev, muted)
	cache[key] = got
	return got


def _mk_reach(s, t, l1, l2):
	d = (Vector(t) - Vector(s)).length
	return abs(l1 - l2) + 0.05 <= d <= l1 + l2 - 0.012


def _mk_elbow(shoulder, target, l1, l2, pole):
	d = Vector(target) - Vector(shoulder)
	dist = d.length
	hi = l1 + l2 - 1e-4
	lo = abs(l1 - l2) + 1e-4
	if dist < 1e-6:
		d = Vector((0.0, -lo, 0.0))
		dist = lo
	if dist > hi:
		d *= hi / dist
		dist = hi
	elif dist < lo:
		d *= lo / dist
		dist = lo
	a = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	h = math.sqrt(max(l1 * l1 - a * a, 0.0))
	n = d.normalized()
	side = Vector(pole) - n * n.dot(Vector(pole))
	if side.length < 1e-6:
		side = n.cross(Vector((0.0, 0.0, 1.0)))
		if side.length < 1e-6:
			side = n.cross(Vector((1.0, 0.0, 0.0)))
	side.normalize()
	return Vector(shoulder) + n * a + side * h


def _mk_bone_world(head, direction, roll_up):
	y = Vector(direction).normalized()
	z = Vector(roll_up) - y * y.dot(Vector(roll_up))
	if z.length < 1e-6:
		z = y.cross(Vector((1.0, 0.0, 0.0)))
		if z.length < 1e-6:
			z = y.cross(Vector((0.0, 1.0, 0.0)))
	z.normalize()
	x = y.cross(z).normalized()
	z = x.cross(y).normalized()
	m = Matrix((x, y, z)).transposed().to_4x4()
	m.translation = Vector(head)
	return m


def _mk_assign(pb, world):
	if pb.parent is None:
		basis = pb.bone.matrix_local.inverted() @ world
	else:
		rel = pb.parent.bone.matrix_local.inverted() @ pb.bone.matrix_local
		basis = rel.inverted() @ pb.parent.matrix.inverted() @ world
	pb.rotation_quaternion = basis.to_quaternion()
	pb.location = (0, 0, 0)
	return basis.to_translation().length


def _mk_hat_pen(local, hr):
	"""Штраф, если точка в голове или в полях. Справа поле загнуто — там ствол может пройти."""
	z0 = hr * 0.22
	radial = math.hypot(local.x, local.y)
	pen = 0.0
	if -0.02 < local.z < z0 + hr * 1.05 and radial < hr * 0.78:
		pen += hr
	if local.z > z0 - 0.01:
		crown = hr * 1.02 * max(0.0, 1.0 - max(local.z - z0, 0.0) / (hr * 1.25))
		if radial < crown:
			pen += crown - radial
	brim = hr * 1.2 if local.x > 0.03 else hr * 1.7
	if abs(local.z - z0) < (0.07 if local.x > 0.03 else 0.035) and radial < brim:
		pen += (brim - radial) * 0.35
	return pen


def _mk_clears_hat(butt, muzzle, body, hr, margin=2.05):
	"""Поля шире плеча. Вертикальный ствол у головы их протыкает, даже если ось чуть в стороне."""
	inv = body["head_rot"].inverted()
	head = body["head"]
	limit = hr * margin
	for i in range(13):
		local = inv @ (butt.lerp(muzzle, i / 12.0) - head)
		if -0.04 < local.z < hr * 1.25 and math.hypot(local.x, local.y) < limit:
			return False
	return True


def _mk_gun_pen(samples, body, hr):
	pen = 0.0
	rot = body["head_rot"]
	head = body["head"]
	inv = rot.inverted()
	for p in samples:
		if p.z < 0.02:
			pen += 2.0
		pen += _mk_hat_pen(inv @ (p - head), hr)
		for c, r, w in ((body["chest"], 0.16, 1.0), (body["waist"], 0.15, 0.6)):
			gap = (p - c).length
			if gap < r:
				pen += (r - gap) * w
	return pen


def _mk_pose_arm(b, side, shoulder, target, pole, roll_up):
	"""Локоть через IK, кисть в target. Возвращает, насколько базис просит сдвиг кости."""
	pose = b.rig.ob.pose.bones
	l1 = (b.J["elbow_" + side] - b.J["shoulder_" + side]).length
	l2 = (b.J["hand_" + side] - b.J["elbow_" + side]).length
	elbow = _mk_elbow(shoulder, target, l1, l2, pole)
	arm = pose["arm_" + side]
	slip = _mk_assign(arm, _mk_bone_world(arm.head, elbow - arm.head, pole))
	bpy.context.view_layer.update()
	fore = pose["fore_" + side]
	slip += _mk_assign(fore, _mk_bone_world(fore.head, Vector(target) - fore.head, roll_up))
	bpy.context.view_layer.update()
	return slip


def _mk_live(b, bone):
	pb = b.rig.ob.pose.bones[bone]
	return pb.matrix @ pb.bone.matrix_local.inverted()


def make_musket():
	"""Прямой мушкет вдоль +Z: приклад в нуле, дуло на GUN_LEN, замок на +X (справа стрелка)."""
	wood = STOCK_COL
	grip = mix(wood, "#2a1a10", 0.35)
	parts = [
		box((0.062, 0.13, 0.20), at=(0, -0.012, 0.10), col=wood, bevel=0.005),
		box((0.058, 0.02, 0.012), at=(0, -0.012, 0.006), col=BARREL_COL, bevel=0.001, mat=METAL()),
		box((0.036, 0.05, 0.14), at=(0, 0.006, 0.25), col=grip, bevel=0.003),
		box((0.05, 0.046, 0.40), at=(0, 0.004, 0.52), col=wood, bevel=0.003),
		cyl(0.023, 0.90, at=(0, 0.012, 0.93), col=BARREL_COL, seg=10, mat=METAL()),
		cyl(0.031, 0.05, at=(0, 0.012, 1.375), col=MUZZLE_COL, seg=10, mat=METAL()),
		box((0.03, 0.058, 0.09), at=(0.04, 0.012, 0.33), col=BARREL_COL, bevel=0.002, mat=METAL()),
		box((0.012, 0.042, 0.016), at=(0.052, 0.034, 0.36), col=P.iron, bevel=0, mat=METAL()),
		box((0.018, 0.014, 0.07), at=(0, -0.04, 0.30), col=MUZZLE_COL, bevel=0.001, mat=METAL()),
		box((0.016, 0.036, 0.012), at=(0, -0.026, 0.268), col=MUZZLE_COL, bevel=0, mat=METAL()),
		box((0.016, 0.036, 0.012), at=(0, -0.026, 0.332), col=MUZZLE_COL, bevel=0, mat=METAL()),
	]
	for z in (0.58, 0.86, 1.12):
		parts.append(cyl(0.031, 0.02, at=(0, 0.01, z), col=MUZZLE_COL, seg=8, mat=METAL()))
	return join(parts, "musket")


def _mk_place_gun(hand, right, up, fwd):
	gun = make_musket()
	rot = Matrix((right, up, fwd)).transposed().to_4x4()
	rot.translation = Vector(hand) - rot.to_3x3() @ Vector((0.0, 0.0, GRIP_ALONG))
	gun.data.transform(rot)
	return gun


def make_hanger():
	"""Короткая шпага в ножнах: эфес в нуле, остриё к +Z. На поясе это только силуэт."""
	return join([
		box((0.026, 0.015, 0.40), at=(0, 0, 0.24), col="#3a2a22", bevel=0.002),
		box((0.032, 0.018, 0.03), at=(0, 0, 0.44), col=P.gold, bevel=0.002, mat=METAL()),
		box((0.09, 0.014, 0.014), at=(0, 0, 0.0), col=P.gold, bevel=0.002, mat=METAL()),
		cyl(0.012, 0.07, at=(0, 0, -0.04), col=P.leather_dark, seg=6),
		sphere(0.02, at=(0, 0, -0.078), col=P.gold, seg=6, mat=METAL()),
	], "hanger")


def _mk_hat(b):
	"""Широкополая шляпа. Правое поле загнуто вверх — туда ложится мушкет, лицо открыто."""
	hr, h = b.s["head_r"], b.J["head"]
	z0 = hr * 0.22
	b.add(lathe(
		[
			(hr * 0.9, z0),
			(hr * 1.02, z0 + hr * 0.12),
			(hr * 0.96, z0 + hr * 0.5),
			(hr * 0.5, z0 + hr * 0.66),
			(0.0, z0 + hr * 0.72),
		],
		at=h, col=HAT_COL, seg=16, smooth=180), "head")
	b.add(lathe(
		[
			(hr * 1.02, z0 + 0.01),
			(hr * 1.14, z0 + 0.02),
			(hr * 1.14, z0 + hr * 0.16),
			(hr * 1.0, z0 + hr * 0.2),
		],
		at=h, col=P.gold, seg=14, mat=METAL(), cap=False), "head")
	brim = lathe(
		[
			(hr * 0.92, z0 - 0.004),
			(hr * 1.7, z0 - 0.01),
			(hr * 1.78, z0 + 0.006),
			(hr * 0.96, z0 + 0.014),
		],
		at=h, col=HAT_COL, seg=22, cap=False)
	for v in brim.data.vertices:
		p = v.co - h
		flat = math.hypot(p.x, p.y)
		edge = flat - hr * 0.75
		if edge <= 0.0 or flat < 1e-6:
			continue
		side = p.x / flat
		front = p.y / flat
		v.co.z += edge * (max(side, 0.0) ** 1.25) * 0.95
		v.co.z -= edge * max(front, 0.0) * 0.18
	brim.data.update()
	b.add(brim, "head")
	base = h + Vector((-hr * 0.2, -hr * 0.25, hr * 0.62))
	mid = base + Vector((-0.01, -0.11, 0.13))
	tip = base + Vector((0.05, -0.2, 0.26))
	b.add(sphere(0.018, at=base, col=P.gold, seg=6, mat=METAL()), "head")
	b.add(limb(base, mid, 0.012, 0.04, col=P.white, seg=6), "head")
	b.add(limb(mid, tip, 0.04, 0.006, col=P.cloth_white, seg=6), "head")
	b.add(limb(base, mid + Vector((0.045, 0.01, 0.01)), 0.008, 0.028, col=P.white, seg=5), "head")
	b.add(limb(mid + Vector((0.02, 0.0, 0.0)), tip, 0.026, 0.004, col=P.cloth_white, seg=5), "head")


def _mk_boots(b):
	"""Сапоги до колена. Отворот светлее и шире — его видно и сбоку, и сверху."""
	s, J = b.s, b.J
	for side, sx in (("l", -1.0), ("r", 1.0)):
		knee, ank = J["knee_" + side], J["ankle_" + side]
		top = ank.lerp(knee, 0.88)
		calf = s["leg_r"][1]
		b.add(limb(ank + Vector((0, 0, 0.012)), top, s["leg_r"][2] * 1.25, calf * 1.05, col=BOOT_COL, seg=12), "shin_" + side)
		# Отворот свисает с верхнего края наружу, а не раздувает голень до рваного конуса.
		lip = top + Vector((sx * 0.01, 0.008, -0.04))
		b.add(limb(top + Vector((0, 0, 0.006)), lip, calf * 1.02, calf * 1.28, col=CUFF_COL, seg=16), "shin_" + side)


def _mk_bandolier(b):
	"""Перевязь с зарядами с левого плеча на правый бок. Колпачки латунные, как оковка мушкета у казармы."""
	s, J = b.s, b.J
	a = J["shoulder_l"] + Vector((0.03, 0.1, -0.01))
	c = Vector((s["torso_r"][0] * 0.9, s["torso_r"][1] * s["torso_flat"] * 0.9, s["waist"] + 0.05))
	b.add(limb(a, c, 0.028, 0.02, col=P.leather_dark, seg=8), "chest")
	cap = mix(P.brass, P.gold, 0.35)
	for i in range(8):
		p = a.lerp(c, 0.14 + 0.72 * i / 7.0) + Vector((0.0, 0.015, 0.0))
		b.add(cyl(0.02, 0.052, at=p + Vector((0, 0.02, 0)), col=mix(P.wood, P.wood_dark, 0.3), seg=6, rot=(-90, 0, 0)), "chest")
		b.add(sphere(0.022, at=p + Vector((0, 0.048, 0)), col=cap, seg=6, mat=METAL()), "chest")


def _mk_clothes(b):
	"""Светлый колет, синяя пелерина с разрезом спереди, плащ с крестом. Сверху это шляпа и синие плечи, не капюшон."""
	s, J = b.s, b.J
	_mk_hat(b)
	hair = "#4a3020"
	h, hr = J["head"], s["head_r"]
	b.add(box((0.072, 0.02, 0.014), at=h + Vector((0, hr * 0.98, -0.055)), col=hair, bevel=0.003, rot=(18, 0, 0)), "head")
	b.add(box((0.016, 0.016, 0.045), at=h + Vector((0, hr * 0.9, -0.092)), col=hair, bevel=0.003), "head")
	neck = J["neck"]
	b.add(lathe(
		[(0.055, -0.01), (0.078, 0.03), (0.062, 0.07), (0.05, 0.09)],
		at=neck, col=TEAM, seg=14, smooth=180), "head")
	b.add(lathe(
		[(0.064, 0.055), (0.074, 0.072)],
		at=neck, col=P.cloth_white, seg=12, cap=False), "head")
	sr = s["torso_r"][2]
	capelet = lathe(
		[
			(sr * 1.4, -0.015),
			(sr * 1.65, 0.03),
			(sr * 1.1, 0.085),
			(0.07, 0.11),
		],
		col=TEAM, seg=16, scale=(1.06, 0.84, 1.0), smooth=180, cap=False)
	move(capelet, at=J["shoulders"] + Vector((0, 0.01, 0.02)))
	_drop_faces(capelet, lambda c: c.y > 0.03 and abs(math.degrees(math.atan2(c.x, max(c.y, 1e-4)))) < 50.0)
	b.add(capelet, "chest")
	b.skirt(BUFF, length=0.2, flare=1.22, trim=P.gold)
	cape_len = 0.8
	b.cape(TEAM, length=cape_len, width=0.42, trim=P.gold)
	# Крест на внешней стороне полотна: у самой спины его закрывает плащ.
	cape_back = -s["torso_r"][1] * s["torso_flat"] - 0.035
	cape_top = J["shoulders"] + Vector((0, cape_back, 0.03))
	# Наклон полотна уносит низ назад, поэтому крест ставим заметно позади центра.
	outer = cape_top.y - cape_len * 0.22
	cz = cape_top.z - cape_len * 0.36
	b.add(box((0.045, 0.012, 0.22), at=(0, outer, cz), col=P.gold, bevel=0.002, mat=METAL()), "chest")
	b.add(box((0.16, 0.012, 0.042), at=(0, outer, cz + 0.02), col=P.gold, bevel=0.002, mat=METAL()), "chest")
	y = s["torso_r"][1] * s["torso_flat"] + 0.012
	for i in range(5):
		b.add(sphere(0.012, at=(0, y, s["waist"] + 0.08 + i * 0.07), col=P.gold, seg=6, mat=METAL()), "chest")
	_mk_boots(b)
	_mk_bandolier(b)
	hanger = make_hanger()
	place_along(hanger, Vector((-s["torso_r"][0] - 0.06, -0.03, s["waist"] - 0.02)), Vector((-0.3, -0.16, -1.0)))
	b.add(hanger, "hips")


def _mk_samples(butt, muzzle, n=7):
	return [butt.lerp(muzzle, i / float(n - 1)) for i in range(n)]


def _mk_ends(hand, fwd):
	f = Vector(fwd).normalized()
	return hand - f * GRIP_ALONG, hand + f * (GUN_LEN - GRIP_ALONG)


def _mk_linear(act):
	"""Без этого Безье на компонентах кватерниона проносит длинный ствол сквозь тело между ключами."""
	groups = []
	legacy = getattr(act, "fcurves", None)
	if legacy:
		groups.append(legacy)
	for layer in getattr(act, "layers", []) or []:
		for strip in getattr(layer, "strips", []) or []:
			bags = getattr(strip, "channelbags", None)
			if bags:
				for bag in bags:
					groups.append(bag.fcurves)
			elif hasattr(strip, "channelbag"):
				for slot in getattr(act, "slots", []) or []:
					bag = strip.channelbag(slot)
					if bag:
						groups.append(bag.fcurves)
	n = 0
	for fcs in groups:
		for fc in fcs:
			if "rotation_quaternion" not in fc.data_path:
				continue
			if not any(x in fc.data_path for x in ("arm_l", "arm_r", "fore_l", "fore_r")):
				continue
			for kp in fc.keyframe_points:
				kp.interpolation = "LINEAR"
				n += 1
	return n


def _mk_fit(b):
	"""Подобрать позы так, чтобы ствол был в обеих руках и не входил в шляпу. Прикладка задаёт приварку."""
	l1 = (b.J["elbow_r"] - b.J["shoulder_r"]).length
	lh = (b.J["hand_r"] - b.J["elbow_r"]).length
	hr = b.s["head_r"]
	h_rest = b.J["hand_r"].copy()
	e_rest = b.J["elbow_r"].copy()
	v_hand = h_rest - e_rest
	cache = {}
	poles_r = (
		Vector((1.15, 0.05, -0.2)),
		Vector((0.85, 0.4, -0.5)),
		Vector((1.25, -0.2, -0.1)),
	)
	poles_l = (
		Vector((-0.85, 0.2, -0.6)),
		Vector((-0.15, 0.35, -1.0)),
	)

	def aim_score(body, grip, fwd, pole):
		if not _mk_reach(body["sr"], grip, l1, lh):
			return None
		right, up, f = _mk_rolled(fwd, 0.0)
		butt, muzzle = _mk_ends(grip, f)
		left = grip + f * (OFF_ALONG - GRIP_ALONG) + up * OFF_LIFT
		if not _mk_reach(body["sl"], left, l1, lh):
			return None
		# Прямой ствол у правого плеча левой руке не достать: цевьё уходит к центру.
		if muzzle.y < 0.7 or f.y < 0.72:
			return None
		samples = _mk_samples(butt, muzzle)
		pen = _mk_gun_pen(samples, body, hr)
		if pen > 1.2:
			return None
		elbow = _mk_elbow(body["sr"], grip, l1, lh, pole)
		gap = _segment_gap(elbow, butt, muzzle)
		if gap < 0.09:
			return None
		if (elbow - body["chest"]).length < 0.12:
			return None
		# Вперёд и чуть вверх, приклад у правого плеча, локоть наружу.
		shoulder = body["sr"] + Vector((0.02, 0.06, 0.02))
		return (
			f.y * 5.0
			+ min(muzzle.y, 1.35)
			- abs(f.x) * 1.4
			- max(0.0, 0.05 - f.z) * 0.8
			- max(0.0, f.z - 0.28) * 1.5
			- (butt - shoulder).length * 2.2
			- pen * 2.5
			+ min(gap, 0.28)
			+ max(0.0, elbow.x - body["sr"].x)
		)

	best = None
	n_aim = 0
	for sz in (-40, -28, -16, -4, 8):
		for sx in (-4, 4):
			spec = {
				"spine": (sx, 0, sz),
				"chest": (0, 0, 0),
				"head": (-5, 0, -sz * 0.62),
				"hips": (0, 0, 0),
				"hips_loc": (0, 0.04, -0.02),
			}
			body = _mk_peek(b, spec, cache)
			for dx in (-0.22, -0.12, -0.02, 0.1):
				for dy in (0.1, 0.2, 0.3):
					for dz in (-0.08, 0.02, 0.1):
						grip = body["sr"] + Vector((dx, dy, dz))
						for yaw in (-0.55, -0.32, -0.12, 0.05):
							for pitch in (0.0, 0.14, 0.26):
								fwd = _mk_dir(yaw, pitch)
								for pole in poles_r:
									sc = aim_score(body, grip, fwd, pole)
									if sc is None:
										continue
									n_aim += 1
									if best is None or sc > best[0]:
										best = (sc, spec, grip, fwd, pole)
	if best is None:
		raise RuntimeError("нет позы приклада")
	_, aim_spec, aim_grip, aim_fwd, aim_pole = best
	ad, prev, muted = _mk_iso(b.rig)
	bpy.context.scene.frame_set(0)
	body = _mk_body(b, aim_spec)
	right, up, fwd = _mk_rolled(aim_fwd, 0.0)
	slip = _mk_pose_arm(b, "r", body["sr"], aim_grip, aim_pole, up)
	m_fore = _mk_live(b, "fore_r")
	hand = m_fore @ h_rest
	print("MUSKET aim slip %.3f hand_err %.3f" % (slip, (hand - aim_grip).length))
	# Ствол ставим по фактической кисти: если IK чуть промахнулся, ружьё всё равно в руке.
	gun = _mk_place_gun(hand, right, up, fwd)
	gun.data.transform(m_fore.inverted())
	attach(b, gun, "fore_r")
	g_aim = m_fore.to_3x3()
	r_rest = g_aim.inverted() @ right
	u_rest = g_aim.inverted() @ up
	f_rest = g_aim.inverted() @ fwd
	r_rest_m = Matrix((r_rest, u_rest, f_rest)).transposed()
	butt_w, muzzle_w = _mk_ends(hand, fwd)
	butt_rest = m_fore.inverted() @ butt_w
	muzzle_rest = m_fore.inverted() @ muzzle_w
	left_w = hand + fwd * (OFF_ALONG - GRIP_ALONG) + up * OFF_LIFT
	left_rest = m_fore.inverted() @ left_w
	_mk_pose_arm(b, "l", body["sl"], left_w, poles_l[0], Vector((-0.2, 0.2, 1.0)))
	quats = {n: b.rig.ob.pose.bones[n].rotation_quaternion.copy() for n in ("arm_r", "fore_r", "arm_l", "fore_l")}
	_mk_release(b.rig, ad, prev, muted)
	print("MUSKET weld det %.3f len %.3f candidates %d aim (%.2f %.2f %.2f)" % (
		r_rest_m.determinant(), (muzzle_w - butt_w).length, n_aim,
		aim_fwd.x, aim_fwd.y, aim_fwd.z))
	vg = r_rest_m.inverted() @ v_hand

	def weld_ok(body, grip, fwd0, roll):
		right_a, up_a, f = _mk_rolled(fwd0, roll)
		r_new = Matrix((right_a, up_a, f)).transposed()
		g = r_new @ r_rest_m.inverted()
		elbow = grip - g @ v_hand
		err = abs((elbow - body["sr"]).length - l1)
		if err > 0.03 or not _mk_reach(body["sr"], grip, l1, lh):
			return None
		left = grip + f * (OFF_ALONG - GRIP_ALONG) + up_a * OFF_LIFT
		if not _mk_reach(body["sl"], left, l1, lh):
			return None
		butt, muzzle = _mk_ends(grip, f)
		pen = _mk_gun_pen(_mk_samples(butt, muzzle), body, hr)
		gap = _segment_gap(elbow, butt, muzzle)
		if gap < 0.08 or pen > 1.6:
			return None
		return {
			"f": f, "butt": butt, "muzzle": muzzle, "pen": pen, "gap": gap,
			"elbow": elbow, "left": left, "err": err,
		}

	idle_spec = {
		"spine": (-2, 0, 0), "chest": (0, 0, 0), "head": (0, 0, 4),
		"hips": (0, 0, 0), "hips_loc": (0, 0, -0.012),
	}
	idle_body = _mk_peek(b, idle_spec, cache)
	best_idle = None
	n_idle = 0
	for dx in (-0.16, -0.04, 0.08, 0.18):
		for dy in (0.0, 0.14, 0.28):
			for dz in (-0.5, -0.34, -0.18):
				grip = idle_body["sr"] + Vector((dx, dy, dz))
				for yaw in (-1.25, -0.9, -0.55, -0.25):
					for pitch in (0.02, 0.22, 0.42):
						fwd = _mk_dir(yaw, pitch)
						for roll in _mk_rolls(idle_body["sr"], grip, fwd, vg, l1):
							got = weld_ok(idle_body, grip, fwd, roll)
							if got is None or got["f"].y < 0.55:
								continue
							horiz = math.hypot((got["muzzle"] - got["butt"]).x, (got["muzzle"] - got["butt"]).y)
							if horiz < 0.95 or got["muzzle"].y < got["butt"].y + 0.55:
								continue
							n_idle += 1
							score = (
								horiz * 2.2
								+ min(got["muzzle"].y, 1.25)
								- abs(got["butt"].z - 1.02) * 2.0
								+ max(0.0, got["butt"].x - 0.12)
								- got["pen"] * 2.0
								- max(0.0, got["muzzle"].z - 1.55) * 1.5
							)
							if best_idle is None or score > best_idle[0]:
								best_idle = (score, grip, fwd, roll)
	if best_idle is None:
		raise RuntimeError("нет позы покоя")

	walk_spec = {
		"spine": (-8, 0, 9), "chest": (0, 0, 0), "head": (5, 0, -4),
		"hips": (0, 0, -6), "hips_loc": (0, 0, -0.04),
	}
	walk_body = _mk_peek(b, walk_spec, cache)
	# Ствол вверх у правого плеча, где поле задрано. Слишком вперёд — и он закрывает лицо.
	best_walk = None
	n_walk = 0
	for dx in (-0.22, -0.08, 0.06, 0.16):
		for dy in (0.06, 0.18, 0.32):
			for dz in (-0.32, -0.16, 0.0):
				grip = walk_body["sr"] + Vector((dx, dy, dz))
				for yaw in (-0.15, 0.2, 0.5, 0.8):
					for pitch in (0.7, 0.95, 1.2):
						fwd = _mk_dir(yaw, pitch)
						for roll in _mk_rolls(walk_body["sr"], grip, fwd, vg, l1):
							got = weld_ok(walk_body, grip, fwd, roll)
							if got is None or got["f"].z < 0.75 or got["muzzle"].x < 0.22:
								continue
							if not _mk_clears_hat(got["butt"], got["muzzle"], walk_body, hr, 2.05):
								continue
							rest = _segment_gap(
								walk_body["sr"] + Vector((0.08, 0.04, 0.06)), got["butt"], got["muzzle"])
							n_walk += 1
							score = got["f"].z * 2.4 + min(got["muzzle"].x, 0.55) - rest * 2.2 - got["pen"] * 2.0
							if best_walk is None or score > best_walk[0]:
								best_walk = (score, grip, fwd, roll)
	if best_walk is None:
		raise RuntimeError("нет позы шага")

	port_spec = {
		"spine": (aim_spec["spine"][0] * 0.4, 0, aim_spec["spine"][2] * 0.4),
		"chest": (0, 0, 0),
		"head": (-2, 0, -aim_spec["spine"][2] * 0.25),
		"hips": (0, 0, 0),
		"hips_loc": (0, 0.02, -0.016),
	}
	port_body = _mk_peek(b, port_spec, cache)
	best_port = None
	for dx in (0.0, 0.1, 0.18):
		for dy in (0.12, 0.24):
			for dz in (-0.2, -0.05, 0.08):
				grip = port_body["sr"] + Vector((dx, dy, dz))
				for yaw in (-0.7, -0.35, 0.0):
					for pitch in (0.45, 0.7, 0.95):
						fwd = _mk_dir(yaw, pitch)
						for roll in _mk_rolls(port_body["sr"], grip, fwd, vg, l1):
							got = weld_ok(port_body, grip, fwd, roll)
							if got is None or got["f"].z < 0.35 or got["f"].y < 0.35:
								continue
							score = got["f"].y + got["f"].z - got["pen"] * 2.0 - abs(got["butt"].x) * 0.2
							if best_port is None or score > best_port[0]:
								best_port = (score, grip, fwd, roll)
	if best_port is None:
		best_port = best_idle

	recoil_spec = {
		"spine": (12, 0, aim_spec["spine"][2] * 0.45),
		"chest": (0, 0, 0),
		"head": (8, 0, -aim_spec["spine"][2] * 0.25),
		"hips": (0, 0, 0),
		"hips_loc": (0, -0.04, -0.02),
	}
	recoil_body = _mk_peek(b, recoil_spec, cache)
	aim_anchor = _mk_peek(b, aim_spec, cache)
	aim_off = Vector(aim_grip) - aim_anchor["sr"]
	best_recoil = None
	for dx in (-0.08, 0.0, 0.08):
		for dy in (-0.08, 0.0, 0.08):
			for dz in (-0.06, 0.04):
				grip = recoil_body["sr"] + aim_off + Vector((dx, dy, dz))
				for deg in (14, 24, 34):
					fwd = Matrix.Rotation(math.radians(deg), 3, Vector((1.0, 0.0, 0.0))) @ Vector(aim_fwd).normalized()
					for roll in _mk_rolls(recoil_body["sr"], grip, fwd, vg, l1):
						got = weld_ok(recoil_body, grip, fwd, roll)
						if got is None or got["f"].z < 0.2 or got["f"].y < 0.55:
							continue
						if not _mk_clears_hat(got["butt"], got["muzzle"], recoil_body, hr):
							continue
						score = got["f"].z * 3.0 + got["f"].y - got["pen"] * 2.0 - got["err"]
						if best_recoil is None or score > best_recoil[0]:
							best_recoil = (score, grip, fwd, roll)
	if best_recoil is None:
		raise RuntimeError("нет позы отдачи")

	def capture(spec, grip, fwd0, roll, pole_l):
		ad, prev, muted = _mk_iso(b.rig)
		bpy.context.scene.frame_set(0)
		body = _mk_body(b, spec)
		right_a, up_a, f = _mk_rolled(fwd0, roll)
		r_new = Matrix((right_a, up_a, f)).transposed()
		g = r_new @ r_rest_m.inverted()
		elbow = grip - g @ v_hand
		pose = b.rig.ob.pose.bones
		arm = pose["arm_r"]
		slip = _mk_assign(arm, _mk_bone_world(arm.head, elbow - arm.head, Vector((1.0, 0.2, -0.4))))
		bpy.context.view_layer.update()
		fore = pose["fore_r"]
		rot = (g @ fore.bone.matrix_local.to_3x3()).to_4x4()
		rot.translation = fore.head.copy()
		slip += _mk_assign(fore, rot)
		bpy.context.view_layer.update()
		live = _mk_live(b, "fore_r")
		got_hand = live @ h_rest
		got_dir = (live.to_3x3() @ f_rest).normalized()
		# Точка на уже приваренном ружье, а не заново собранная: так левая рука садится на цевьё.
		left = live @ left_rest
		if _mk_reach(body["sl"], left, l1, lh):
			_mk_pose_arm(b, "l", body["sl"], left, pole_l, Vector((-0.2, 0.3, 1.0)))
		else:
			_mk_pose_arm(b, "l", body["sl"], grip + f * 0.2 + up_a * OFF_LIFT, pole_l, Vector((0, 0.2, 1)))
		qs = {n: pose[n].rotation_quaternion.copy() for n in ("arm_r", "fore_r", "arm_l", "fore_l")}
		err = (got_hand - Vector(grip)).length
		ang = math.degrees(math.acos(max(-1.0, min(1.0, got_dir.dot(f)))))
		_mk_release(b.rig, ad, prev, muted)
		return qs, err, ang, got_dir

	idle_q, idle_err, idle_ang, idle_dir = capture(idle_spec, best_idle[1], best_idle[2], best_idle[3], poles_l[0])
	walk_q, walk_err, walk_ang, walk_dir = capture(walk_spec, best_walk[1], best_walk[2], best_walk[3], poles_l[1])
	port_q, port_err, port_ang, _pd = capture(port_spec, best_port[1], best_port[2], best_port[3], poles_l[0])
	recoil_q, rec_err, rec_ang, rec_dir = capture(recoil_spec, best_recoil[1], best_recoil[2], best_recoil[3], poles_l[0])
	print("MUSKET idle err %.3f ang %.1f dir (%.2f %.2f %.2f) n %d" % (
		idle_err, idle_ang, idle_dir.x, idle_dir.y, idle_dir.z, n_idle))
	print("MUSKET walk err %.3f ang %.1f dir (%.2f %.2f %.2f) n %d" % (
		walk_err, walk_ang, walk_dir.x, walk_dir.y, walk_dir.z, n_walk))
	print("MUSKET port err %.3f ang %.1f | recoil err %.3f ang %.1f dir (%.2f %.2f %.2f)" % (
		port_err, port_ang, rec_err, rec_ang, rec_dir.x, rec_dir.y, rec_dir.z))

	pack = {
		"idle": (idle_spec, idle_q, {
			"thigh_r": (-4, 0, -6), "thigh_l": (6, 0, 6), "shin_l": (-10, 0, 0), "shin_r": (0, 0, 0),
		}),
		"aim": (aim_spec, quats, {
			"thigh_l": (22, 0, 8), "shin_l": (-30, 0, 0), "thigh_r": (-14, 0, -8), "shin_r": (-8, 0, 0),
		}),
		"port": (port_spec, port_q, {
			"thigh_l": (12, 0, 6), "shin_l": (-16, 0, 0), "thigh_r": (-8, 0, -6), "shin_r": (0, 0, 0),
		}),
		"recoil": (recoil_spec, recoil_q, {
			"thigh_l": (14, 0, 6), "shin_l": (-18, 0, 0), "thigh_r": (-6, 0, -6), "shin_r": (-4, 0, 0),
		}),
		"walk": (walk_spec, walk_q, None),
		"rest": (butt_rest, muzzle_rest, left_rest, f_rest, u_rest),
	}
	return pack


def _mk_key_quat(rig, action, bone, keys):
	ad, muted = _with_action(rig, action)
	pb = rig.ob.pose.bones[bone]
	prev = None
	for frame, quat in keys:
		q = quat.copy()
		if prev is not None and q.dot(prev) < 0.0:
			q.negate()
		prev = q.copy()
		pb.rotation_quaternion = q
		pb.keyframe_insert("rotation_quaternion", frame=frame)
	_restore(rig, ad, muted)


def _mk_anim(b, pack):
	idle_q = pack["idle"][1]
	walk_q = pack["walk"][1]
	for bone in ("arm_r", "fore_r", "arm_l", "fore_l"):
		_mk_key_quat(b.rig, "idle", bone, [(0, idle_q[bone]), (30, idle_q[bone]), (60, idle_q[bone])])
		_mk_key_quat(b.rig, "walk", bone, [(0, walk_q[bone]), (12, walk_q[bone]), (24, walk_q[bone])])
		_mk_key_quat(b.rig, "death", bone, [(0, idle_q[bone]), (8, idle_q[bone]), (18, idle_q[bone]), (30, idle_q[bone])])
	order = ((0, "idle"), (6, "port"), (11, "aim"), (14, "aim"), (17, "recoil"), (23, "port"), (30, "idle"))
	body_keys = {name: [] for name in ("spine", "head", "hips.loc", "thigh_l", "thigh_r", "shin_l", "shin_r")}
	arm_keys = {name: [] for name in ("arm_r", "fore_r", "arm_l", "fore_l")}
	for frame, kind in order:
		spec, qs, legs = pack[kind]
		body_keys["spine"].append((frame, spec["spine"]))
		body_keys["head"].append((frame, spec["head"]))
		body_keys["hips.loc"].append((frame, spec["hips_loc"]))
		for bone, euler in legs.items():
			body_keys[bone].append((frame, euler))
		for bone in arm_keys:
			arm_keys[bone].append((frame, qs[bone]))
	b.rig.action("attack", 30, body_keys)
	for bone, keys in arm_keys.items():
		_mk_key_quat(b.rig, "attack", bone, keys)
	# Смерть начинается с той же головы, что покой, иначе при переключении действия дёргается шляпа.
	key_euler(b.rig, "death", "head", [(0, (0, 0, 4))])
	n = 0
	for name in ("idle", "walk", "attack", "death"):
		n += _mk_linear(bpy.data.actions[name])
	print("MUSKET interp %d" % n)
	return order


def _mk_audit(b, pack):
	butt_rest, muzzle_rest, left_rest, _f, _u = pack["rest"]
	h_rest = b.J["hand_l"]

	def line(action, frame):
		bpy.context.scene.frame_set(frame)
		bpy.context.view_layer.update()
		mr = _mk_live(b, "fore_r")
		ml = _mk_live(b, "fore_l")
		butt = mr @ butt_rest
		muzzle = mr @ muzzle_rest
		left_on_gun = mr @ left_rest
		left_hand = ml @ h_rest
		hp = b.rig.ob.pose.bones["head"]
		head = (hp.matrix @ hp.bone.matrix_local.inverted()) @ b.J["head"]
		samples = _mk_samples(butt, muzzle, 8)
		head_d = min((p - head).length for p in samples)
		chest_p = b.rig.ob.pose.bones["chest"]
		chest = (chest_p.matrix @ chest_p.bone.matrix_local.inverted()) @ b.J["chest"]
		chest_d = min((p - chest).length for p in samples)
		z0 = min(p.z for p in samples)
		horiz = math.hypot((muzzle - butt).x, (muzzle - butt).y)
		hand_d = (left_hand - left_on_gun).length
		print("MUSKET %s f%d horiz %.2f zmin %.2f head %.2f chest %.2f offhand %.2f" % (
			action, frame, horiz, z0, head_d, chest_d, hand_d))

	for action, frames in (("idle", (0, 30)), ("walk", (0, 6, 12, 18)), ("attack", (0, 3, 6, 11, 14, 17, 23, 30)), ("death", (0, 16, 26))):
		ad, muted = _with_action(b.rig, action)
		for frame in frames:
			line(action, frame)
		_restore(b.rig, ad, muted)


def musketeer():
	reset()
	b = Biped("musketeer", torso=BUFF, legs=NAVY, boots=BOOT_COL, hands=P.leather, **proportions(1.9, 1.02, 0.98))
	b.body().face(brow="#5a3a22")
	add_hands(b)
	b.belt(buckle=P.gold).gloves(P.leather)
	_mk_clothes(b)
	b.build().anims("none")
	pack = _mk_fit(b)
	_mk_anim(b, pack)
	_mk_audit(b, pack)
	publish(b, "attack f%d" % MUSKET_HIT, common_shots([
		("front", dict(action="idle", frame=0, yaw=0, pitch=10, zoom=0.9)),
		("side", dict(action="idle", frame=0, yaw=92, pitch=8, zoom=0.86)),
		("aim", dict(action="attack", frame=MUSKET_HIT, yaw=72, pitch=12, zoom=0.82)),
		("aim_side", dict(action="attack", frame=MUSKET_HIT, yaw=110, pitch=8, zoom=0.8)),
		("aim_front", dict(action="attack", frame=MUSKET_HIT, yaw=16, pitch=8, zoom=0.84)),
		("recoil", dict(action="attack", frame=17, yaw=72, pitch=12, zoom=0.82)),
		("down", dict(action="death", frame=26, yaw=40, pitch=18, zoom=0.85)),
	]))


# Посох вдоль +Z: хват в нуле, центр кристалла на MAGE_UP, низ не длиннее MAGE_DOWN_MAX.
# Кристалл холодный голубой — не зелёный огонь шамана и не фиолетовый огонь тёмных магов.
MAGE_UP = 0.98
MAGE_EXTRA = 0.10
# Низ короткий: длинный хвост при замахе ложится поперёк туловища и сбоку выглядит как протыкание.
MAGE_DOWN_MAX = 0.42
MAGE_BUTT = 0.10
MAGE_SHAFT_R = 0.02
MAGE_GEM_R = 0.068
MAGE_GRIP = Vector((0.015, 0.02, 0.005))

# Замах и удар. Те же числа идут в ключи атаки, чтобы поиск и клип совпадали.
MAGE_WIND = {
	"spine": (4.0, 0.0, -14.0),
	"head": (-2.0, 0.0, 8.0),
	"arm_l": (26.0, 30.0, 0.0),
	"fore_l": (16.0, 0.0, 0.0),
	"hips.loc": (0.0, -0.02, -0.008),
}
MAGE_STRIKE = {
	"spine": (-8.0, 0.0, 16.0),
	"head": (6.0, 0.0, -10.0),
	"arm_l": (-6.0, 14.0, 0.0),
	"fore_l": (32.0, 0.0, 0.0),
	"thigh_l": (16.0, 0.0, 6.0),
	"thigh_r": (-12.0, 0.0, -6.0),
	"shin_l": (-22.0, 0.0, 0.0),
	"hips.loc": (0.0, 0.045, -0.03),
}


def _prof_r(z, pts):
	if z <= pts[0][1]:
		return pts[0][0]
	if z >= pts[-1][1]:
		return pts[-1][0]
	for i in range(len(pts) - 1):
		r0, z0 = pts[i]
		r1, z1 = pts[i + 1]
		if (z0 <= z <= z1) or (z1 <= z <= z0):
			span = z1 - z0
			t = 0.0 if abs(span) < 1e-6 else (z - z0) / span
			return r0 + (r1 - r0) * t
	return pts[-1][0]


def _lathe_gap(local, prof, scale_y, shift_y):
	"""Насколько точка снаружи тела вращения. Отрицательное — внутри ткани."""
	z = local.z
	if z < prof[0][1] - 0.03 or z > prof[-1][1] + 0.04:
		return 1.0
	rx = max(_prof_r(z, prof), 1e-4)
	ry = max(rx * scale_y, 1e-4)
	rad = math.hypot(local.x / rx, (local.y - shift_y) / ry)
	return (rad - 1.0) * min(rx, ry)


def mage_hat_pts(hr):
	"""Оболочка шляпы в осях головы: золотая лента шире тульи, верх — остриё."""
	z0 = hr * 0.40
	return [
		(hr * 1.18, z0 - 0.012),
		(hr * 1.10, z0 + hr * 0.18),
		(hr * 0.58, z0 + hr * 0.95),
		(hr * 0.18, z0 + hr * 1.55),
		(0.02, z0 + hr * 2.05),
	]


def mage_clothes(b):
	"""Мантия до щиколоток с разрезом спереди: шаг проходит в разрез, а не сквозь ткань.

	Снизу подол шире плеч — сверху это синий круг с золотым краем, не солдатский плащ.
	"""
	s, J = b.s, b.J
	w = s["waist"]
	wr, cr, sr = s["torso_r"]
	hem = 0.10
	length = w - hem
	shift_y = -0.045
	skirt_sy = 1.06
	bodice_sy = 0.90
	hem_r = 0.42
	waist_r = wr * 1.72
	slit = 36.0
	skirt_rel = [
		(hem_r, -length),
		(hem_r * 0.86, -length * 0.58),
		(waist_r * 0.92, -length * 0.18),
		(wr * 1.50, 0.10),
	]
	bodice_rel = [
		(wr * 1.58, -0.04),
		(wr * 1.38, 0.05),
		(cr * 1.26, s["chest"] - w),
		(sr * 1.32, s["shoulder"] - w - 0.02),
		(sr * 0.92, s["shoulder"] - w + 0.05),
		(0.075, s["neck"] - w),
	]
	spec = {
		"slit": slit,
		"skirt": [(r, z + w) for r, z in skirt_rel],
		"skirt_sy": skirt_sy,
		"skirt_shift": shift_y,
		"bodice": [(r, z + w) for r, z in bodice_rel],
		"bodice_sy": bodice_sy,
		"bodice_shift": 0.0,
	}
	slit_rad = math.radians(slit)

	def open_front(c):
		return c.y > 0.02 and abs(math.atan2(c.x, max(c.y, 1e-4))) < slit_rad

	robe = lathe(bodice_rel, col=TEAM, seg=16, scale=(1.0, bodice_sy, 1.0), smooth=180)
	move(robe, at=J["waist"])
	b.add(robe, "chest")
	skirt = lathe(skirt_rel, col=TEAM, seg=20, scale=(1.0, skirt_sy, 1.0), smooth=180, cap=False)
	move(skirt, at=(0.0, shift_y, w))
	_drop_faces(skirt, open_front)

	def folds(c, _n):
		ang = math.atan2(c.x, c.y)
		if int(math.floor((ang + math.pi) / 0.62)) % 2 == 0:
			return DARK
		return None

	paint_faces(skirt, folds)
	b.add(skirt, "hips")
	hem_ring = lathe(
		[(hem_r * 0.98, -0.006), (hem_r * 1.045, 0.006), (hem_r * 1.045, 0.026), (hem_r * 0.98, 0.038)],
		col=P.gold, seg=24, scale=(1.0, skirt_sy, 1.0), mat=METAL(), cap=False)
	move(hem_ring, at=(0.0, shift_y, hem))
	_drop_faces(hem_ring, open_front)
	b.add(hem_ring, "hips")
	cord_r = wr * 1.64
	cord = lathe(
		[(cord_r, -0.012), (cord_r * 1.06, 0.0), (cord_r, 0.012)],
		col=P.gold, seg=18, scale=(1.0, bodice_sy, 1.0), mat=METAL(), cap=False)
	move(cord, at=J["waist"])
	b.add(cord, "chest")
	# Малый крест замка, чтобы маг читался своим, но не латником.
	y = cr * 1.26 * bodice_sy + 0.016
	z = (s["chest"] + s["shoulder"]) * 0.5 - 0.03
	b.add(box((0.026, 0.012, 0.082), at=(0.0, y, z), col=P.gold, bevel=0.002, mat=METAL()), "chest")
	b.add(box((0.082, 0.012, 0.026), at=(0.0, y, z + 0.004), col=P.gold, bevel=0.002, mat=METAL()), "chest")
	return spec


def mage_hat(b):
	"""Острый колпак без широких полей: лицо открыто, посох не обязан обходить диск шляпы."""
	s, J = b.s, b.J
	hr, h = s["head_r"], J["head"]
	z0 = hr * 0.40
	b.add(lathe(
		[
			(hr * 1.02, z0),
			(hr * 1.10, z0 + hr * 0.16),
			(hr * 0.62, z0 + hr * 0.9),
			(hr * 0.20, z0 + hr * 1.5),
			(0.0, z0 + hr * 2.05),
		],
		at=h, col=TEAM, seg=16, smooth=180), "head")
	b.add(lathe(
		[
			(hr * 1.05, z0 - 0.004),
			(hr * 1.18, z0 + 0.006),
			(hr * 1.18, z0 + hr * 0.22),
			(hr * 1.02, z0 + hr * 0.28),
		],
		at=h, col=P.gold, seg=14, mat=METAL(), cap=False), "head")
	neck = J["neck"]
	b.add(lathe(
		[(0.052, -0.02), (0.086, 0.012), (0.068, 0.05), (0.046, 0.072)],
		at=neck, col=TEAM, seg=14, smooth=180), "head")
	b.add(lathe(
		[(0.074, 0.038), (0.092, 0.05), (0.074, 0.062)],
		at=neck, col=P.gold, seg=12, mat=METAL(), cap=False), "head")
	hair = "#3a2a22"
	for sx in (-1.0, 1.0):
		b.add(limb(
			h + Vector((sx * hr * 0.82, -0.02, hr * 0.12)),
			h + Vector((sx * hr * 0.62, 0.04, -hr * 0.28)),
			hr * 0.16, hr * 0.07, col=hair, seg=6), "head")


def mage_sleeves(b):
	"""Широкий рукав обрывается до кисти: посох выходит из ладони, а не из ткани."""
	s, J = b.s, b.J
	for side in ("l", "r"):
		sh, el, wr = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
		b.add(limb(sh, el, s["arm_r"][0] * 1.45, s["arm_r"][1] * 1.2, col=TEAM, seg=8), "arm_" + side)
		cuff_at = el.lerp(wr, 0.74)
		b.add(limb(el, cuff_at, s["arm_r"][1] * 1.28, s["arm_r"][2] * 1.55, col=TEAM, seg=8), "fore_" + side)
		d = (wr - el).normalized()
		cuff = cyl(s["arm_r"][2] * 1.75, 0.022, col=P.gold, seg=10, mat=METAL())
		place_along(cuff, cuff_at, d)
		b.add(cuff, "fore_" + side)


def make_mage_staff(up, down, k):
	"""Древко вдоль +Z. Хват в нуле, кристалл вокруг +up, нижний конец в −down."""
	gem_h = 0.16 * k
	top = up - 0.04 * k
	length = top + down
	crystal = "#3ec8f0"
	# Свечение слабое, иначе в превью кристалл выгорает в белый.
	gem_mat = glow("mage_crystal", crystal, 1.5)
	core_mat = glow("mage_core", "#c9f4ff", 2.4)
	parts = [
		cyl(0.015 * k, length, at=(0.0, 0.0, (top - down) * 0.5), col=P.wood_dark, seg=8),
		cyl(0.022 * k, 0.11 * k, at=(0.0, 0.0, 0.0), col=P.leather_dark, seg=8),
		cyl(0.026 * k, 0.018 * k, at=(0.0, 0.0, 0.065 * k), col=TEAM, seg=8),
		sphere(0.028 * k, at=(0.0, 0.0, -down), col=P.gold, seg=8, mat=METAL()),
		cyl(0.022 * k, 0.05 * k, at=(0.0, 0.0, up - 0.055 * k), col=P.gold, seg=8, mat=METAL()),
	]
	for z in (-down * 0.42, up * 0.42):
		parts.append(cyl(0.023 * k, 0.016 * k, at=(0.0, 0.0, z), col=P.gold, seg=8, mat=METAL()))
	gem = lathe(
		[
			(0.0, -gem_h * 0.42),
			(0.032 * k, -gem_h * 0.16),
			(0.056 * k, 0.02 * k),
			(0.038 * k, gem_h * 0.28),
			(0.0, gem_h * 0.52),
		],
		col=crystal, seg=6, mat=gem_mat, smooth=0)
	move(gem, at=(0.0, 0.0, up))
	parts.append(gem)
	parts.append(sphere(0.016 * k, at=(0.0, 0.0, up), col="#c9f4ff", seg=8, mat=core_mat))
	for i in range(4):
		ang = math.tau * i / 4.0 + 0.4
		c, s = math.cos(ang), math.sin(ang)
		base = Vector((c * 0.018 * k, s * 0.018 * k, up - 0.02 * k))
		tip = Vector((c * 0.046 * k, s * 0.046 * k, up + 0.045 * k))
		parts.append(limb(base, tip, 0.007 * k, 0.0025 * k, col=P.gold, seg=4))
	return join(parts, "staff")


def mage_pose(arm, fore):
	"""Покой: правая держит посох сбоку, левая чуть приподнята — это не стойка солдата."""
	return {
		"spine": (-6.0, 0.0, 2.0),
		"head": (2.0, 0.0, -2.0),
		"arm_r": arm,
		"fore_r": fore,
		"arm_l": (16.0, 22.0, -4.0),
		"fore_l": (24.0, 0.0, 0.0),
		"thigh_r": (-4.0, 0.0, -6.0),
		"thigh_l": (6.0, 0.0, 6.0),
		"shin_l": (-10.0, 0.0, 0.0),
		"hips.loc": (0.0, 0.0, -0.012),
	}


def _mage_quat(pb, euler):
	rest = pb.bone.matrix_local.to_3x3()
	world = Euler((math.radians(euler[0]), math.radians(euler[1]), math.radians(euler[2])), "XYZ").to_matrix()
	return (rest.inverted() @ world @ rest).to_quaternion()


def _mage_apply(b, spec):
	pose = b.rig.ob.pose.bones
	for pb in pose:
		pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
		pb.location = (0.0, 0.0, 0.0)
	for name, value in spec.items():
		if name.endswith(".loc"):
			pb = pose[name[:-4]]
			pb.location = pb.bone.matrix_local.to_3x3().inverted() @ Vector(value)
		else:
			pose[name].rotation_quaternion = _mage_quat(pose[name], value)
	bpy.context.view_layer.update()


def _mage_hold(rig):
	ad = rig.ob.animation_data
	state = (ad.action, [tr.mute for tr in ad.nla_tracks])
	ad.action = None
	for tr in ad.nla_tracks:
		tr.mute = True
	bpy.context.scene.frame_set(0)
	bpy.context.view_layer.update()
	return state


def _mage_unhold(rig, state):
	ad = rig.ob.animation_data
	ad.action = state[0]
	for tr, was in zip(ad.nla_tracks, state[1]):
		tr.mute = was
	for pb in rig.ob.pose.bones:
		pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
		pb.location = (0.0, 0.0, 0.0)
	bpy.context.view_layer.update()


def _mage_bone_mat(b, name):
	pb = b.rig.ob.pose.bones[name]
	return pb.matrix @ pb.bone.matrix_local.inverted()


def _staff_pts(a, c):
	span = max((c - a).length, 1e-4)
	n = max(int(span / 0.055) + 1, 6)
	return [a.lerp(c, i / float(n - 1)) for i in range(n)]


def _bone_clear(b, bone, samples, butt, gem, grip, pad, ignore):
	pb = b.rig.ob.pose.bones[bone]
	worst = 1.0
	for t in samples:
		p = pb.head.lerp(pb.tail, t)
		ab = gem - butt
		denom = ab.length_squared
		u = 0.0 if denom < 1e-8 else max(0.0, min(1.0, (p - butt).dot(ab) / denom))
		closest = butt + ab * u
		if (closest - grip).length >= ignore:
			worst = min(worst, (closest - p).length - pad - MAGE_SHAFT_R)
		worst = min(worst, (gem - p).length - pad - MAGE_GEM_R)
	return worst


def _cloth_gap(b, pts, pack, bone, key, grip, gem):
	spec = pack["spec"]
	prof = spec[key]
	inv = _mage_bone_mat(b, bone).inverted()
	slit = spec["slit"] if key == "skirt" else None
	worst = 1.0
	for p in pts:
		if (p - grip).length < 0.12:
			continue
		local = inv @ p
		gap = _lathe_gap(local, prof, spec[key + "_sy"], spec[key + "_shift"])
		pad = MAGE_GEM_R if (p - gem).length < 0.12 else MAGE_SHAFT_R
		gap -= pad
		if slit is not None and local.y > 0.02 and abs(math.atan2(local.x, max(local.y, 1e-4))) < math.radians(slit):
			gap = max(gap, 0.08)
		worst = min(worst, gap)
	return worst


def _hat_gap(b, pts, thick):
	inv = _mage_bone_mat(b, "head").inverted()
	head = Vector(b.J["head"])
	prof = mage_hat_pts(b.s["head_r"])
	worst = 1.0
	for p in pts:
		local = inv @ p - head
		if local.z < prof[0][1] - 0.02 or local.z > prof[-1][1] + 0.03:
			continue
		worst = min(worst, math.hypot(local.x, local.y) - _prof_r(local.z, prof) - thick)
	return worst


def _foot_clear(b, butt, gem):
	worst = 1.0
	for side in ("l", "r"):
		mat = _mage_bone_mat(b, "shin_" + side)
		ank = Vector(b.J["ankle_" + side])
		fl = b.s["foot"][1]
		for extra in ((0.0, fl * 0.16, 0.03), (0.0, fl * 0.42, 0.035), (0.0, -0.04, 0.03)):
			p = mat @ (ank + Vector(extra))
			worst = min(worst, _segment_gap(p, butt, gem) - 0.06 - MAGE_SHAFT_R)
			worst = min(worst, (gem - p).length - 0.06 - MAGE_GEM_R)
	return worst


def _mage_gaps(b, grip, gem, butt, tip, pack):
	head_m = _mage_bone_mat(b, "head")
	head = head_m @ b.J["head"]
	hr = b.s["head_r"] * 1.06
	neck = b.rig.ob.pose.bones["head"].head
	pts = _staff_pts(butt, tip)
	return {
		"head": min(
			_segment_gap(head, butt, gem) - hr - MAGE_SHAFT_R,
			(gem - head).length - hr - MAGE_GEM_R,
			(tip - head).length - hr - 0.025,
		),
		"hat": min(_hat_gap(b, pts, MAGE_SHAFT_R), _hat_gap(b, [gem, tip], MAGE_GEM_R)),
		"neck": min(
			_segment_gap(neck, butt, gem) - 0.10 - MAGE_SHAFT_R,
			(gem - neck).length - 0.10 - MAGE_GEM_R,
		),
		"bodice": _cloth_gap(b, pts, pack, "chest", "bodice", grip, gem),
		"skirt": _cloth_gap(b, pts, pack, "hips", "skirt", grip, gem),
		"arm": min(
			_bone_clear(b, "arm_r", (0.35, 0.65), butt, gem, grip, b.s["arm_r"][0] * 1.55, 0.12),
			_bone_clear(b, "fore_r", (0.35, 0.6), butt, gem, grip, b.s["arm_r"][1] * 1.5, 0.13),
		),
		"leg": min(
			_bone_clear(b, "thigh_l", (0.35, 0.7), butt, gem, grip, b.s["leg_r"][0], 0.0),
			_bone_clear(b, "thigh_r", (0.35, 0.7), butt, gem, grip, b.s["leg_r"][0], 0.0),
			_bone_clear(b, "shin_l", (0.3, 0.75), butt, gem, grip, b.s["leg_r"][1], 0.0),
			_bone_clear(b, "shin_r", (0.3, 0.75), butt, gem, grip, b.s["leg_r"][1], 0.0),
			_foot_clear(b, butt, gem),
		),
		"ground": min(butt.z, gem.z, tip.z) - 0.035,
	}


def _crosses_body(butt, gem):
	"""Древко на виде сбоку проходит сквозь грудь: не сбоку от неё, а через её силуэт."""
	for i in range(9):
		p = butt.lerp(gem, i / 8.0)
		if 0.78 < p.z < 1.62 and p.y < 0.20:
			return True
	return False


def _staff_idle_world(b, dx, dy):
	"""Поза уже включена. Кристалл вперёд-вверх, короткий низ остаётся перед мантией."""
	mat = _mage_bone_mat(b, "fore_r")
	hand = mat @ b.grip("r")
	grip = hand + MAGE_GRIP
	direction = Vector((dx, dy, 0.85)).normalized()
	if direction.z < 0.35:
		return None
	down = MAGE_DOWN_MAX
	gem = grip + direction * MAGE_UP
	butt = grip - direction * down
	tip = gem + direction * MAGE_EXTRA
	if butt.z < MAGE_BUTT:
		return None
	return grip, gem, butt, tip, down


def _idle_ok(hand, gem, butt, gaps, strict):
	if hand.x < (0.28 if strict else 0.18):
		return False
	lo_z, hi_z = (0.86, 1.30) if strict else (0.75, 1.42)
	if not lo_z < hand.z < hi_z:
		return False
	if gem.y < (0.32 if strict else 0.14) or gem.z < (1.50 if strict else 1.28):
		return False
	if not (0.40 <= butt.z <= 1.05) or butt.x < (0.10 if strict else 0.0):
		return False
	if _crosses_body(butt, gem):
		return False
	need = {
		"head": 0.06 if strict else 0.0,
		"hat": 0.04 if strict else 0.0,
		"neck": 0.03 if strict else 0.0,
		"bodice": 0.015 if strict else -0.01,
		"skirt": 0.0 if strict else -0.01,
		"arm": 0.015 if strict else -0.01,
		"leg": 0.015 if strict else 0.0,
		"ground": 0.035 if strict else 0.0,
	}
	for key, lim in need.items():
		if gaps[key] < lim:
			return False
	return True


def _idle_score(hand, gem, butt, gaps):
	score = 1.6
	score -= abs(hand.z - 1.02) * 1.3
	score -= abs(hand.y - 0.12) * 0.7
	score -= abs(hand.x - 0.40) * 0.45
	score += min(gem.y, 0.9) * 0.8
	score += 0.35 if gem.x > 0.18 else 0.0
	score += 0.35 if butt.y > -0.02 else -0.4
	score += min(gaps["head"], 0.2) + min(gaps["hat"], 0.12)
	return score


def choose_mage_idle(b, spec):
	"""Рука сбоку и чуть впереди, посох диагональю: сверху палка с кристаллом рядом с мантией."""
	pack = {"spec": spec}
	found = []
	max_x = -9.0
	state = _mage_hold(b.rig)
	try:
		for ax in (16.0, 32.0, 48.0):
			for ay in (-64.0, -40.0, -18.0, 28.0, 52.0):
				for fx in (12.0, 30.0):
					arm = (ax, ay, 0.0)
					fore = (fx, 0.0, 0.0)
					_mage_apply(b, mage_pose(arm, fore))
					hand = _mage_bone_mat(b, "fore_r") @ b.grip("r")
					max_x = max(max_x, hand.x)
					if hand.x < 0.12 or not (0.7 < hand.z < 1.45):
						continue
					for dx in (0.06, 0.18):
						for dy in (0.48, 0.72):
							got = _staff_idle_world(b, dx, dy)
							if got is None:
								continue
							grip, gem, butt, tip, down = got
							gaps = _mage_gaps(b, grip, gem, butt, tip, pack)
							found.append({
								"arm": arm, "fore": fore, "dx": dx, "dy": dy, "down": down,
								"hand": hand.copy(), "gem": gem.copy(), "butt": butt.copy(), "gaps": gaps,
							})
	finally:
		_mage_unhold(b.rig, state)
	good = [it for it in found if _idle_ok(it["hand"], it["gem"], it["butt"], it["gaps"], True)]
	if not good:
		good = [it for it in found if _idle_ok(it["hand"], it["gem"], it["butt"], it["gaps"], False)]
		print("MAGE idle relaxed")
	print("MAGE idle candidates %d hands_max_x %.2f" % (len(found), max_x))
	if not good:
		near = max(found, key=lambda it: it["gaps"]["head"]) if found else None
		if near:
			g = near["gaps"]
			print("MAGE idle none hand (%.2f %.2f %.2f) gem (%.2f %.2f %.2f) head %.2f hat %.2f sk %.2f bd %.2f" % (
				near["hand"].x, near["hand"].y, near["hand"].z, near["gem"].x, near["gem"].y, near["gem"].z,
				g["head"], g["hat"], g["skirt"], g["bodice"]))
		raise RuntimeError("нет позы покоя мага")
	best = max(good, key=lambda it: _idle_score(it["hand"], it["gem"], it["butt"], it["gaps"]))
	g = best["gaps"]
	print("MAGE idle arm (%.0f %.0f) fore %.0f dx %.2f dy %.2f hand (%.2f %.2f %.2f) gem (%.2f %.2f %.2f) butt (%.2f %.2f %.2f) head %.2f hat %.2f" % (
		best["arm"][0], best["arm"][1], best["fore"][0], best["dx"], best["dy"],
		best["hand"].x, best["hand"].y, best["hand"].z, best["gem"].x, best["gem"].y, best["gem"].z,
		best["butt"].x, best["butt"].y, best["butt"].z, g["head"], g["hat"]))
	return best


def mage_key_hold(b, pose):
	"""Рука с посохом почти неподвижна: большой мах на шаге пронёс бы древко сквозь голову."""
	arm, fore = pose["arm_r"], pose["fore_r"]
	key_euler(b.rig, "idle", "spine", [(0, pose["spine"]), (30, (pose["spine"][0] - 1.5, 0.0, pose["spine"][2])), (60, pose["spine"])])
	key_euler(b.rig, "idle", "head", [(0, pose["head"]), (30, (pose["head"][0] + 1.0, 0.0, pose["head"][2])), (60, pose["head"])])
	key_euler(b.rig, "idle", "arm_r", [(0, arm), (30, arm), (60, arm)])
	key_euler(b.rig, "idle", "fore_r", [(0, fore), (30, fore), (60, fore)])
	key_euler(b.rig, "idle", "arm_l", [(0, pose["arm_l"]), (30, (pose["arm_l"][0] + 2.0, pose["arm_l"][1], pose["arm_l"][2])), (60, pose["arm_l"])])
	key_euler(b.rig, "idle", "fore_l", [(0, pose["fore_l"]), (30, pose["fore_l"]), (60, pose["fore_l"])])
	# Дыхание груди из общего покоя наклоняло бы посох. Дышит только спина.
	key_euler(b.rig, "idle", "chest", [(0, (0.0, 0.0, 0.0)), (30, (0.0, 0.0, 0.0)), (60, (0.0, 0.0, 0.0))])
	# Поворот бёдер и спины из общего шага заносит древко в силуэт груди.
	key_euler(b.rig, "walk", "hips", [(0, (0.0, 0.0, 0.0)), (12, (0.0, 0.0, 0.0)), (24, (0.0, 0.0, 0.0))])
	key_euler(b.rig, "walk", "spine", [(0, pose["spine"]), (12, pose["spine"]), (24, pose["spine"])])
	key_euler(b.rig, "walk", "head", [(0, pose["head"]), (12, pose["head"]), (24, pose["head"])])
	key_euler(b.rig, "walk", "arm_r", [(0, arm), (12, arm), (24, arm)])
	key_euler(b.rig, "walk", "fore_r", [(0, fore), (12, fore), (24, fore)])
	la = pose["arm_l"]
	key_euler(b.rig, "walk", "arm_l", [(0, (la[0] + 8.0, la[1], 0.0)), (12, (la[0] - 12.0, la[1], 0.0)), (24, (la[0] + 8.0, la[1], 0.0))])
	key_euler(b.rig, "walk", "fore_l", [(0, pose["fore_l"]), (12, (pose["fore_l"][0] + 8.0, 0.0, 0.0)), (24, pose["fore_l"])])
	key_euler(b.rig, "death", "arm_r", [(0, arm), (8, arm), (18, arm), (30, arm)])
	key_euler(b.rig, "death", "fore_r", [(0, fore), (8, fore), (18, fore), (30, fore)])
	key_euler(b.rig, "death", "spine", [(0, pose["spine"])])
	# Кивок слабее солдатского: длинный колпак иначе достаёт кристалл.
	key_euler(b.rig, "death", "head", [
		(0, pose["head"]), (6, (-12.0, 0.0, 0.0)), (16, (14.0, 0.0, 8.0)), (30, (10.0, 0.0, 12.0)),
	])


def plant_mage_staff(b, k, dx, dy, spec):
	mat = deform(b.rig, "idle", 0, "fore_r")
	hand = mat @ b.grip("r")
	grip = hand + MAGE_GRIP
	direction = Vector((dx, dy, 0.85)).normalized()
	down = MAGE_DOWN_MAX
	origin = mat.inverted() @ grip
	local = (mat.to_3x3().inverted() @ direction).normalized()
	staff = make_mage_staff(MAGE_UP, down, k)
	place_along(staff, origin, local)
	attach(b, staff, "fore_r")
	return {
		"origin": origin, "local": local, "up": MAGE_UP, "down": down,
		"extra": MAGE_EXTRA, "spec": spec,
	}


def _staff_from_pack(b, pack):
	mat = _mage_bone_mat(b, "fore_r")
	grip = mat @ Vector(pack["origin"])
	direction = (mat.to_3x3() @ Vector(pack["local"])).normalized()
	gem = grip + direction * pack["up"]
	butt = grip - direction * pack["down"]
	tip = gem + direction * pack["extra"]
	return grip, gem, butt, tip


def _hit_why(gem, idle_gem, gaps, butt):
	"""Почему поза не годится в кадр удара. Пустой список — годится."""
	why = []
	if gaps["head"] < 0.0:
		why.append("head")
	if gaps["hat"] < 0.0:
		why.append("hat")
	if gaps["neck"] < 0.0:
		why.append("neck")
	if gaps["bodice"] < -0.01:
		why.append("bd")
	if gaps["skirt"] < -0.01:
		why.append("sk")
	if gaps["arm"] < -0.01:
		why.append("arm")
	if gaps["leg"] < 0.0:
		why.append("leg")
	if gaps["ground"] < 0.0:
		why.append("gnd")
	# Посох в покое уже смотрит вперёд-вверх. Удар — кристалл ещё дальше перед магом.
	if gem.y < idle_gem.y + 0.16:
		why.append("fwd")
	if not (0.85 < gem.z < 1.95):
		why.append("z")
	if gem.x < -0.05:
		why.append("x")
	if _crosses_body(butt, gem):
		why.append("cross")
	return why


def _swing_ok(gem, idle_gem, gaps, kind, butt):
	if kind == "hit":
		return not _hit_why(gem, idle_gem, gaps, butt)
	if gaps["head"] < 0.0 or gaps["hat"] < 0.0 or gaps["neck"] < 0.0:
		return False
	if gaps["bodice"] < -0.01 or gaps["skirt"] < -0.01 or gaps["arm"] < -0.01 or gaps["leg"] < 0.0:
		return False
	if gaps["ground"] < 0.0 or _crosses_body(butt, gem):
		return False
	# Замах — кристалл выше, чем в покое, и ещё не в точке удара.
	if gem.z < idle_gem.z + 0.05 or gem.y > idle_gem.y + 0.04:
		return False
	return True


def choose_mage_swing(b, pack, pose):
	"""Удар — замах посохом вперёд. Кадр MAGE_HIT: кристалл дальше всего перед магом."""
	state = _mage_hold(b.rig)
	try:
		_mage_apply(b, pose)
		_idle_grip, idle_gem, _butt, _tip = _staff_from_pack(b, pack)
		winds = []
		wind_near = []
		for ax in (-20.0, 0.0, 16.0, 36.0, 58.0):
			for ay in (-58.0, -40.0, -22.0):
				for fx in (12.0, 30.0, 46.0):
					arm = (ax, ay, 0.0)
					fore = (fx, 0.0, 0.0)
					spec = mage_pose(pose["arm_r"], pose["fore_r"])
					spec.update(MAGE_WIND)
					spec["arm_r"] = arm
					spec["fore_r"] = fore
					_mage_apply(b, spec)
					grip, gem, butt, tip = _staff_from_pack(b, pack)
					gaps = _mage_gaps(b, grip, gem, butt, tip, pack)
					if _swing_ok(gem, idle_gem, gaps, "wind", butt):
						score = (gem.z - idle_gem.z) + (idle_gem.y - gem.y) * 0.4 + min(gaps["head"], 0.15)
						winds.append((score, arm, fore, gem.copy()))
					else:
						wind_near.append((gem.z, arm, fore, gem.copy(), _crosses_body(butt, gem), gaps["head"], gaps["hat"]))
		hits = []
		near = []
		# Плюс по X у висящей руки несёт кисть вперёд, но кристалл при этом закидывает назад.
		# Поэтому удар ищем и в обратную сторону: древко выравнивается вперёд.
		for ax in (-90.0, -55.0, -20.0, 10.0, 40.0, 70.0, 100.0):
			for ay in (-70.0, -40.0, -10.0, 20.0):
				for az in (-24.0, 0.0, 24.0):
					for fx in (6.0, 22.0):
						arm = (ax, ay, az)
						fore = (fx, 0.0, 0.0)
						spec = mage_pose(pose["arm_r"], pose["fore_r"])
						spec.update(MAGE_STRIKE)
						spec["arm_r"] = arm
						spec["fore_r"] = fore
						_mage_apply(b, spec)
						grip, gem, butt, tip = _staff_from_pack(b, pack)
						gaps = _mage_gaps(b, grip, gem, butt, tip, pack)
						why = _hit_why(gem, idle_gem, gaps, butt)
						if not why:
							score = (gem.y - idle_gem.y) + min(gaps["head"], 0.16) + min(gaps["hat"], 0.1)
							hits.append((score, arm, fore, gem.copy()))
						else:
							near.append((gem.y, arm, fore, gem.copy(), gaps, why))
	finally:
		_mage_unhold(b.rig, state)
	winds.sort(key=lambda it: it[0], reverse=True)
	hits.sort(key=lambda it: it[0], reverse=True)
	print("MAGE swing winds %d hits %d idle_gem (%.2f %.2f %.2f)" % (
		len(winds), len(hits), idle_gem.x, idle_gem.y, idle_gem.z))
	if winds:
		arm, fore, gem = winds[0][1], winds[0][2], winds[0][3]
		print("MAGE wind best arm (%.0f %.0f %.0f) fore %.0f gem (%.2f %.2f %.2f)" % (
			arm[0], arm[1], arm[2], fore[0], gem.x, gem.y, gem.z))
	elif wind_near:
		wind_near.sort(key=lambda it: it[0], reverse=True)
		for gem_z, arm, fore, gem, crossed, head, hat in wind_near[:4]:
			print("MAGE wind near arm (%.0f %.0f) fore %.0f gem (%.2f %.2f %.2f) cross %d head %.2f hat %.2f" % (
				arm[0], arm[1], fore[0], gem.x, gem.y, gem.z, 1 if crossed else 0, head, hat))
	if not hits:
		near.sort(key=lambda it: it[0], reverse=True)
		for gem_y, arm, fore, gem, gaps, why in near[:5]:
			print("MAGE hit near arm (%.0f %.0f %.0f) fore %.0f gem (%.2f %.2f %.2f) head %.2f hat %.2f bd %.2f sk %.2f gnd %.2f %s" % (
				arm[0], arm[1], arm[2], fore[0], gem.x, gem.y, gem.z,
				gaps["head"], gaps["hat"], gaps["bodice"], gaps["skirt"], gaps["ground"], ",".join(why)))
	if not winds or not hits:
		best = near[0][0] if near else idle_gem.y
		raise RuntimeError("нет замаха посоха best_y %.2f" % best)
	pairs = []
	for wind in winds[:3]:
		for hit in hits[:4]:
			pairs.append((wind[0] + hit[0], wind, hit))
	pairs.sort(key=lambda it: it[0], reverse=True)
	return idle_gem, pairs


def _mix3(a, c, t):
	return tuple(a[i] + (c[i] - a[i]) * t for i in range(3))


def mage_attack_keys(pose, wind_arm, wind_fore, hit_arm, hit_fore):
	keys = {}
	for bone in ("spine", "head", "arm_l", "fore_l"):
		wind = MAGE_WIND.get(bone, pose[bone])
		hit = MAGE_STRIKE.get(bone, pose[bone])
		keys[bone] = [
			(0, pose[bone]), (7, wind), (MAGE_HIT, hit),
			(17, _mix3(hit, pose[bone], 0.42)), (24, pose[bone]),
		]
	keys["arm_r"] = [
		(0, pose["arm_r"]), (7, wind_arm), (MAGE_HIT, hit_arm),
		(17, _mix3(hit_arm, pose["arm_r"], 0.4)), (24, pose["arm_r"]),
	]
	keys["fore_r"] = [
		(0, pose["fore_r"]), (7, wind_fore), (MAGE_HIT, hit_fore),
		(17, _mix3(hit_fore, pose["fore_r"], 0.4)), (24, pose["fore_r"]),
	]
	for bone in ("thigh_l", "thigh_r", "shin_l"):
		keys[bone] = [(0, pose[bone]), (MAGE_HIT, MAGE_STRIKE.get(bone, pose[bone])), (24, pose[bone])]
	keys["hips.loc"] = [
		(0, pose["hips.loc"]),
		(7, MAGE_WIND["hips.loc"]),
		(MAGE_HIT, MAGE_STRIKE["hips.loc"]),
		(24, pose["hips.loc"]),
	]
	return keys


def mage_linear(act, bones):
	"""Прямые ключи: Безье между замахом и ударом проносит посох сквозь тело."""
	want = tuple('["%s"]' % name for name in bones)
	groups = []
	legacy = getattr(act, "fcurves", None)
	if legacy:
		groups.append(legacy)
	for layer in getattr(act, "layers", []) or []:
		for strip in getattr(layer, "strips", []) or []:
			bags = getattr(strip, "channelbags", None)
			if bags:
				for bag in bags:
					groups.append(bag.fcurves)
			elif hasattr(strip, "channelbag"):
				for slot in getattr(act, "slots", []) or []:
					bag = strip.channelbag(slot)
					if bag:
						groups.append(bag.fcurves)
	n = 0
	for fcs in groups:
		for fc in fcs:
			if "rotation_quaternion" not in fc.data_path and "location" not in fc.data_path:
				continue
			if not any(tok in fc.data_path for tok in want):
				continue
			for kp in fc.keyframe_points:
				kp.interpolation = "LINEAR"
				n += 1
	return n


def _mage_discard(rig, name):
	ad = rig.ob.animation_data
	if ad.action is not None:
		ad.action = None
	for tr in list(ad.nla_tracks):
		if tr.name == name:
			ad.nla_tracks.remove(tr)
	for act in list(bpy.data.actions):
		if act.name == name or act.name.startswith(name + "."):
			bpy.data.actions.remove(act)


def mage_problems(b, pack, actions):
	"""Кадры, где посох входит в голову, ткань, руку, ногу или землю."""
	bad = []
	peak_y = -9.0
	peak_f = 0
	for action, frames, need_ground in actions:
		ad, muted = _with_action(b.rig, action)
		for frame in frames:
			bpy.context.scene.frame_set(frame)
			bpy.context.view_layer.update()
			grip, gem, butt, tip = _staff_from_pack(b, pack)
			gaps = _mage_gaps(b, grip, gem, butt, tip, pack)
			if action == "attack" and gem.y > peak_y:
				peak_y = gem.y
				peak_f = frame
			print("MAGE %s f%d gem (%.2f %.2f %.2f) butt_z %.2f head %.2f hat %.2f neck %.2f bd %.2f sk %.2f arm %.2f leg %.2f gnd %.2f" % (
				action, frame, gem.x, gem.y, gem.z, butt.z,
				gaps["head"], gaps["hat"], gaps["neck"], gaps["bodice"], gaps["skirt"],
				gaps["arm"], gaps["leg"], gaps["ground"]))
			names = []
			for key, lim in (("head", 0.0), ("hat", 0.0), ("neck", 0.0), ("bodice", -0.012), ("skirt", -0.012), ("arm", -0.008), ("leg", 0.0)):
				if gaps[key] < lim:
					names.append(key)
			if need_ground and gaps["ground"] < 0.0:
				names.append("ground")
			if action != "death" and _crosses_body(butt, gem):
				names.append("cross")
			if names:
				bad.append("%s f%d %s" % (action, frame, ",".join(names)))
			if action == "idle" and frame == 0:
				deps = bpy.context.evaluated_depsgraph_get()
				ev = b.rig.mesh.evaluated_get(deps)
				me = ev.to_mesh()
				mw = ev.matrix_world
				hi_y = max((mw @ v.co).y for v in me.vertices)
				ev.to_mesh_clear()
				print("MAGE mesh y %.2f gem_y %.2f" % (hi_y, gem.y))
				if hi_y < gem.y - 0.12:
					bad.append("idle f0 mesh")
		_restore(b.rig, ad, muted)
	if peak_y > -8.0:
		print("MAGE peak f%d y %.2f" % (peak_f, peak_y))
	return bad


def mage():
	"""Хрупкий человек в синей мантии с золотом. Посох с холодным голубым кристаллом.

	Плечи уже, чем у мечника. Сверху читаются широкий подол и посох сбоку от тела.
	"""
	reset()
	b = Biped(
		"mage", torso="#e6e0d2", legs="#243044", boots="#2a2118", hands=P.skin, skin=P.skin,
		**proportions(1.80, 0.76, 0.82))
	b.body().face(brow="#4a3428")
	add_hands(b)
	k = scale_of(b)
	spec = mage_clothes(b)
	mage_hat(b)
	mage_sleeves(b)
	b.boots("#2a2118")
	b.build().anims("none")
	chosen = choose_mage_idle(b, spec)
	pose = mage_pose(chosen["arm"], chosen["fore"])
	mage_key_hold(b, pose)
	for name in ("idle", "walk", "death"):
		print("MAGE linear %s %d" % (name, mage_linear(bpy.data.actions[name], ("arm_r", "fore_r", "spine", "head", "chest"))))
	pack = plant_mage_staff(b, k, chosen["dx"], chosen["dy"], spec)
	base = (
		("idle", (0, 30, 60), True),
		("walk", (0, 3, 6, 9, 12, 15, 18, 21, 24), True),
		("death", (0, 6, 10, 16, 22, 30), False),
	)
	base_bad = mage_problems(b, pack, base)
	if base_bad:
		raise RuntimeError("посох в покое или на шаге: " + "; ".join(base_bad[:8]))
	_idle_gem, pairs = choose_mage_swing(b, pack, pose)
	attack_frames = tuple(range(0, 25))
	kept = None
	last = None
	for score, wind, hit in pairs:
		_mage_discard(b.rig, "attack")
		act = b.rig.action("attack", 24, mage_attack_keys(pose, wind[1], wind[2], hit[1], hit[2]))
		print("MAGE linear %d" % mage_linear(act, ("arm_r", "fore_r", "arm_l", "fore_l", "spine", "head", "hips")))
		bad = mage_problems(b, pack, (("attack", attack_frames, True),))
		if not bad:
			kept = (wind, hit, score)
			break
		last = bad
		print("MAGE swing retry %s" % "; ".join(bad[:4]))
	if kept is None:
		raise RuntimeError("замах посоха пересекает фигуру: " + "; ".join((last or ["пусто"])[:8]))
	wind, hit, _score = kept
	print("MAGE hit f%d wind (%.0f %.0f / %.0f) strike (%.0f %.0f / %.0f)" % (
		MAGE_HIT, wind[1][0], wind[1][1], wind[2][0], hit[1][0], hit[1][1], hit[2][0]))
	sword_w = proportions(1.85, 0.96, 0.98)["shoulder_w"]
	print("MAGE shoulder %.3f swordsman %.3f" % (b.s["shoulder_w"], sword_w))
	publish(b, "attack f%d" % MAGE_HIT, [
		("front", dict(action="idle", frame=0, yaw=0, pitch=10, zoom=0.88)),
		("attack", dict(action="attack", frame=MAGE_HIT, yaw=90, pitch=8, zoom=0.84)),
		("side", dict(action="idle", frame=0, yaw=90, pitch=8, zoom=0.86)),
		("top", dict(action="idle", frame=0, yaw=16, pitch=68, zoom=0.8)),
		("windup", dict(action="attack", frame=7, yaw=70, pitch=16, zoom=0.84)),
		("walk", dict(action="walk", frame=6, yaw=48, pitch=14, zoom=0.86)),
	])


for _name, _fn in (
	("swordsman", swordsman),
	("swordsman_veteran", lambda: swordsman(True)),
	("commander", commander),
	("archer", archer),
	("worker", worker),
	("doctor", doctor),
	("worker_knife", worker_knife),
	("musketeer", musketeer),
	("mage", mage),
):
	if ONLY and _name not in ONLY:
		continue
	_fn()
