"""Цеппелин: zeppelin.glb. Воздушный корабль Осаждающих.

Ноль — под гондолой, на «земле»: игру поднимает модель, как летуна.
Баллон около 11 м, высота с гондолой около 5 м. Огня и дыма в сетке нет.
Сброс бомбы — кадр attack 16 (бочка исчезает, дальше летит снаряд игры).
Лестницы в drop к кадру 60 остаются спущенными ниже нуля: в игре корабль на высоте.
"""

import math

import bpy

from envkit import *  # noqa: F401,F403
from beastkit import (  # noqa: E402
	ARMY_BLACK,
	ARMY_YELLOW,
	IRON,
	PLANK,
	TIMBER,
	TIMBER_DARK,
	bounds,
	posed,
	sample,
	shield,
	shots,
	skin,
	smoothstep,
	tube,
	wave,
)

ROPE = P.rope
BALLOON_Z = 3.62
# лестница в сетке уже короткая (см. _ladder); drop растягивает её вдоль кости вчетверо
FULL = (1.0, 1.0, 1.0)
LONG = (1.0, 4.0, 1.0)
_SHOWN = False


def _balloon():
	"""Веретено вдоль Z, потом ложится носом в +Y. Полотнища — продольные клинья."""
	prof = [
		(0.0, -5.50), (0.32, -5.15), (0.72, -4.35), (1.05, -3.05),
		(1.24, -1.4), (1.32, 0.4), (1.26, 2.0), (1.05, 3.35),
		(0.7, 4.35), (0.28, 5.05), (0.0, 5.45),
	]
	ob = lathe(prof, col=ARMY_YELLOW, seg=14, smooth=180, name="balloon")

	def paint(c, n):
		if c.z > 4.55 or c.z < -4.85:
			return ARMY_BLACK
		sector = (math.atan2(c.y, c.x) + math.pi) / (math.tau / 6.0)
		frac = sector - math.floor(sector)
		if frac < 0.07 or frac > 0.93:
			return mix(ARMY_BLACK, ARMY_YELLOW, 0.25)
		return ARMY_BLACK if int(math.floor(sector)) % 2 == 0 else ARMY_YELLOW

	paint_faces(ob, paint)
	ob.data.transform(Matrix.Rotation(math.radians(-90.0), 4, "X"))
	move(ob, at=(0, 0, BALLOON_Z))
	return ob


def _barrel(at):
	b = cyl(0.15, 0.32, at=at, col=TIMBER_DARK, seg=6, name="barrel")
	paint_faces(b, lambda c, n: ARMY_YELLOW if n.z > 0.65 else (ARMY_BLACK if abs(c.z) < 0.035 else None))
	return b


def _ladder(x, y):
	"""Строится на полную длину и сразу сжимается к борту: стойка покоя не проваливается под ноль.
	drop умножает масштаб кости на 4 и возвращает ту же длину."""
	z_top, z_bot = 0.84, -2.45
	parts = []
	for sx in (-0.11, 0.11):
		parts.append(box((0.03, 0.03, z_top - z_bot), at=(x + sx, y, (z_top + z_bot) * 0.5), col=ROPE, bevel=0, seg=1))
	z = z_top - 0.22
	while z > z_bot + 0.08:
		parts.append(box((0.26, 0.028, 0.022), at=(x, y, z), col=PLANK, bevel=0, seg=1))
		z -= 0.36
	for ob in parts:
		for v in ob.data.vertices:
			v.co.z = z_top + (v.co.z - z_top) * 0.25
	return parts


def _span(rig, action, frame):
	cos = posed(rig, action, frame)
	lo, hi = bounds(cos)
	print("SPAN %s f%02d  x %.2f..%.2f  y %.2f..%.2f  z %.2f..%.2f" % (
		action, frame, lo.x, hi.x, lo.y, hi.y, lo.z, hi.z))


def _scale(act, ob, bone, keys):
	ad = ob.animation_data
	ad.action = act
	pb = ob.pose.bones[bone]
	for frame, s in keys:
		pb.scale = s
		pb.keyframe_insert("scale", frame=frame)
	pb.scale = (1, 1, 1)
	ad.action = None


def _spin(n, turns):
	"""Полные обороты: первый и последний кадры совпадают."""
	return [(f, (0.0, 360.0 * turns * f / float(n), 0.0)) for f in range(n + 1)]


def build(show):
	reset()
	R = Rig("zeppelin")
	# короткие кости в центре детали: масштаб и поворот вокруг своей оси, а не вокруг хвоста корабля
	R.bone("root", (0, 0, 0), (0, 0.4, 0))
	R.bone("balloon", (0, 0, BALLOON_Z), (0, 0.8, BALLOON_Z), "root")
	R.bone("rudder", (0, -3.9, BALLOON_Z), (0, -4.8, BALLOON_Z), "balloon")
	R.bone("canard", (0, 4.35, BALLOON_Z), (0, 5.05, BALLOON_Z), "balloon")
	R.bone("prop", (0, -5.62, BALLOON_Z), (0, -6.15, BALLOON_Z), "balloon")
	R.bone("gondola", (0, 0.15, 0.45), (0, 1.0, 0.45), "root")
	R.bone("bomb", (0.78, 0.85, 0.46), (0.78, 0.85, 0.1), "gondola")
	R.bone("ladder_r", (0.66, -0.15, 0.84), (0.66, -0.15, 0.2), "gondola")
	R.bone("ladder_l", (-0.66, 0.55, 0.84), (-0.66, 0.55, 0.2), "gondola")

	R.add(_balloon(), "balloon")
	# тёмные обручи по швам полотнищ — сбоку читаются лучше, чем только окраска клиньев
	for y, r in ((-2.5, 1.14), (0.2, 1.34), (2.3, 1.18)):
		R.add(ring(r, 0.028, at=(0, y, BALLOON_Z), rot=(90, 0, 0), col=ARMY_BLACK, seg=12, h=0.055), "balloon")
	# знак армии сверху — его видит камера сверху-сбоку; второй на борту гондолы
	R.add(shield(0.62, at=(0, 0.5, BALLOON_Z + 1.28)), "balloon")
	R.add(shield(0.34, at=(0.7, 0.15, 0.58), rot=(0, 90, 0)), "gondola")
	R.add(shield(0.34, at=(-0.7, 0.15, 0.58), rot=(0, -90, 0)), "gondola")

	# оперение: крест на хвосте и передние рули
	fins = [
		box((0.05, 1.15, 0.95), at=(0, -4.7, BALLOON_Z + 0.72), col=ARMY_BLACK, bevel=0, seg=1),
		box((0.04, 0.85, 0.5), at=(0, -4.55, BALLOON_Z - 0.55), col=ARMY_BLACK, bevel=0, seg=1),
		box((2.15, 0.78, 0.05), at=(0, -4.55, BALLOON_Z), col=ARMY_BLACK, bevel=0, seg=1),
		box((0.06, 1.05, 0.1), at=(0, -4.55, BALLOON_Z + 1.05), col=ARMY_YELLOW, bevel=0, seg=1),
	]
	R.add(fins, "rudder")
	# нос здесь уже тонкий — рули торчат из баллона, а не тонут в нём
	canards = [
		box((1.75, 0.5, 0.07), at=(0, 4.72, BALLOON_Z), col=ARMY_BLACK, bevel=0, seg=1),
		box((0.05, 0.42, 0.5), at=(0, 4.68, BALLOON_Z + 0.48), col=ARMY_YELLOW, bevel=0, seg=1),
	]
	R.add(canards, "canard")

	blades = []
	for k in range(4):
		b = box((0.1, 0.035, 0.78), at=(0, 0, 0.46), col=ARMY_YELLOW if k % 2 == 0 else ARMY_BLACK, bevel=0, seg=1)
		move(b, rot=(0, 90.0 * k, 0))
		move(b, at=(0, -5.62, BALLOON_Z))
		blades.append(b)
	blades.append(cyl(0.12, 0.18, at=(0, -5.62, BALLOON_Z), rot=(90, 0, 0), col=IRON, seg=8, mat=METAL()))
	blades.append(cyl(0.05, 0.34, at=(0, -5.5, BALLOON_Z), rot=(90, 0, 0), col=IRON, seg=6, mat=METAL()))
	R.add(blades, "prop")

	# гондола: днище чуть выше нуля, борта, рубка
	g = []
	g.append(box((1.15, 3.15, 0.12), at=(0, 0.15, 0.16), col=TIMBER, bevel=0, seg=1))
	g.append(box((0.08, 3.15, 0.52), at=(0.56, 0.15, 0.46), col=TIMBER, bevel=0, seg=1))
	g.append(box((0.08, 3.15, 0.52), at=(-0.56, 0.15, 0.46), col=TIMBER, bevel=0, seg=1))
	g.append(box((1.15, 0.08, 0.52), at=(0, 1.72, 0.46), col=TIMBER_DARK, bevel=0, seg=1))
	g.append(box((1.15, 0.08, 0.46), at=(0, -1.42, 0.43), col=TIMBER_DARK, bevel=0, seg=1))
	g.append(box((0.1, 3.25, 0.05), at=(0.6, 0.15, 0.78), col=TIMBER_DARK, bevel=0, seg=1))
	g.append(box((0.1, 3.25, 0.05), at=(-0.6, 0.15, 0.78), col=TIMBER_DARK, bevel=0, seg=1))
	g.append(box((0.03, 2.4, 0.08), at=(0.61, 0.15, 0.52), col=ARMY_YELLOW, bevel=0, seg=1))
	g.append(box((0.03, 2.4, 0.08), at=(-0.61, 0.15, 0.52), col=ARMY_YELLOW, bevel=0, seg=1))
	g.append(box((0.72, 1.15, 0.32), at=(0, 0.35, 0.78), col=PLANK, bevel=0, seg=1))
	g.append(box((0.78, 1.25, 0.05), at=(0, 0.35, 0.96), col=TIMBER_DARK, bevel=0, seg=1))
	for y in (-1.1, 0.2, 1.35):
		for x in (-0.6, 0.6):
			g.append(box((0.05, 0.05, 0.22), at=(x, y, 0.88), col=TIMBER_DARK, bevel=0, seg=1))
	R.add(g, "gondola")

	# бомбы на бортах; одна — на своей кости и уходит вниз в attack
	for y in (-0.55, 0.2):
		R.add(_barrel((0.8, y, 0.42)), "gondola")
		R.add(_barrel((-0.8, y, 0.42)), "gondola")
	R.add(_barrel((-0.8, 0.95, 0.42)), "gondola")
	R.add(_barrel((0.78, 0.85, 0.46)), "bomb")

	R.add(_ladder(0.66, -0.15), "ladder_r")
	R.add(_ladder(-0.66, 0.55), "ladder_l")

	# канаты от бортов к брюху баллона, тянутся, когда баллон сминается
	pairs = [
		((0.48, -1.05, 0.8), (0.28, -0.9, 2.35)),
		((-0.48, -1.05, 0.8), (-0.28, -0.9, 2.35)),
		((0.48, 1.35, 0.8), (0.28, 1.15, 2.35)),
		((-0.48, 1.35, 0.8), (-0.28, 1.15, 2.35)),
	]
	for a, b in pairs:
		rope = tube([a, b], 0.028, seg=4, col=ROPE)
		za, zb = a[2], b[2]

		def w(co, za=za, zb=zb):
			k = smoothstep(za, zb, co.z)
			return {"balloon": k, "gondola": 1.0 - k}

		skin(R, rope, w)

	R.build()
	_anims(R)
	lo, hi, n = measure(R.ob)
	print("SIZE zeppelin  %.2f x %.2f x %.2f  z[%.2f..%.2f] y[%.2f..%.2f]  %d tris" % (
		hi.x - lo.x, hi.y - lo.y, hi.z - lo.z, lo.z, hi.z, lo.y, hi.y, n))
	for action, frames in (("idle", (0, 30)), ("walk", (0, 24)), ("attack", (8, 14, 16)), ("drop", (0, 60)), ("death", (24, 50))):
		for f in frames:
			_span(R, action, f)
	print("ZEPPELIN bomb release f16 (scale 0), ladders full at drop f60")
	if show:
		shots(R, [
			("front", dict(yaw=32, pitch=16, action="idle", frame=10)),
			("side", dict(yaw=90, pitch=8, action="idle", frame=10)),
			("top", dict(yaw=18, pitch=62, zoom=0.7, action="idle", frame=10)),
			("attack", dict(yaw=48, pitch=18, action="attack", frame=14)),
			("drop", dict(yaw=42, pitch=14, zoom=0.7, action="drop", frame=60)),
			("death", dict(yaw=40, pitch=22, action="death", frame=50)),
		])
	# предпросмотр оставляет масштаб последней позы — в файл должна уйти стойка покоя
	ad = R.ob.animation_data
	ad.action = None
	for pb in R.ob.pose.bones:
		pb.rotation_quaternion = (1, 0, 0, 0)
		pb.location = (0, 0, 0)
		pb.scale = (1, 1, 1)
	return R


def _hold(n, value):
	return [(0, value), (n, value)]


def _anims(R):
	n = 60
	keys = {
		"root": sample(n, lambda t: (2.0 * wave(t, phase=0.15), 2.6 * wave(t), 1.2 * wave(t, phase=0.4))),
		"rudder": sample(n, lambda t: (3.0 * wave(t, phase=0.2), 0.0, 4.0 * wave(t))),
		"canard": sample(n, lambda t: (3.5 * wave(t, phase=0.35), 0.0, 0.0)),
		"prop": _spin(n, 2),
	}
	act = R.action("idle", n, keys)
	for bone in ("ladder_r", "ladder_l"):
		_scale(act, R.ob, bone, _hold(n, FULL))
	_scale(act, R.ob, "bomb", _hold(n, FULL))
	_scale(act, R.ob, "balloon", _hold(n, FULL))

	n = 48
	keys = {
		"root": sample(n, lambda t: (-2.5 + 1.2 * wave(t), 1.4 * wave(t, phase=0.2), 0.8 * wave(t, phase=0.5))),
		"rudder": sample(n, lambda t: (5.0 * wave(t, phase=0.1, mult=2), 0.0, 9.0 * wave(t, mult=2))),
		"canard": sample(n, lambda t: (8.0 * wave(t, phase=0.25, mult=2), 0.0, 0.0)),
		"prop": _spin(n, 4),
	}
	act = R.action("walk", n, keys)
	for bone in ("ladder_r", "ladder_l"):
		_scale(act, R.ob, bone, _hold(n, FULL))
	_scale(act, R.ob, "bomb", _hold(n, FULL))
	_scale(act, R.ob, "balloon", _hold(n, FULL))

	# бочка срывается с борта и к 16-му кадру исчезает
	n = 30
	keys = {
		"root": [(0, (0, 0, 0)), (30, (0, 0, 0))],
		"bomb.loc": [(0, (0, 0, 0)), (8, (0, 0, 0)), (16, (0.0, 0.15, -1.7)), (30, (0.05, 0.45, -3.4))],
		"prop": _spin(n, 2),
	}
	act = R.action("attack", n, keys)
	for bone in ("ladder_r", "ladder_l"):
		_scale(act, R.ob, bone, _hold(n, FULL))
	_scale(act, R.ob, "bomb", [(0, FULL), (14, FULL), (16, (0.001, 0.001, 0.001)), (30, (0.001, 0.001, 0.001))])
	_scale(act, R.ob, "balloon", _hold(n, FULL))

	# лестницы разматываются и остаются спущенными
	n = 60
	keys = {
		"root": sample(n, lambda t: (1.5 * wave(t), 2.0 * wave(t, phase=0.2), 0.8 * wave(t))),
		"prop": _spin(n, 2),
		"rudder": sample(n, lambda t: (2.0 * wave(t), 0.0, 3.0 * wave(t))),
	}
	act = R.action("drop", n, keys)
	for bone in ("ladder_r", "ladder_l"):
		_scale(act, R.ob, bone, [(0, FULL), (50, LONG), (60, LONG)])
	_scale(act, R.ob, "bomb", _hold(n, FULL))
	_scale(act, R.ob, "balloon", _hold(n, FULL))

	# баллон сминается, корабль кренится и ложится
	n = 50
	spin = []
	ang = 0.0
	for f in range(n + 1):
		spin.append((f, (0.0, ang, 0.0)))
		ang += max(0.0, 1.0 - f / 28.0) * 22.0
	keys = {
		"root": [(0, (0, 0, 0)), (10, (6, -14, 3)), (24, (14, -42, 8)), (36, (12, -64, 6)), (50, (10, -72, 4))],
		"root.loc": [(0, (0, 0, 0)), (10, (0.05, -0.1, 0.25)), (24, (0.35, 0.05, 0.75)), (36, (0.45, 0.1, 1.05)), (50, (0.4, 0.08, 0.9))],
		"rudder": [(0, (0, 0, 0)), (16, (8, 0, 14)), (50, (12, 0, 22))],
		"canard": [(0, (0, 0, 0)), (20, (-16, 0, 0)), (50, (-20, 0, 0))],
		"prop": spin,
	}
	act = R.action("death", n, keys)
	for bone in ("ladder_r", "ladder_l"):
		_scale(act, R.ob, bone, _hold(n, FULL))
	_scale(act, R.ob, "bomb", _hold(n, FULL))
	# местная Y кости — вдоль баллона, Z надеемся вверх; если сомнётся не туда, поменяет первый просмотр
	flat = (1.2, 0.72, 0.4)
	_scale(act, R.ob, "balloon", [(0, FULL), (12, (1.05, 0.92, 0.75)), (30, flat), (50, flat)])


@model("zeppelin", 3500)
def zeppelin():
	"""Точка входа build_siege.run: первый вызов с preview снимает картинки."""
	global _SHOWN
	show = SHOW and not _SHOWN
	_SHOWN = True
	return build(show).ob
