"""Постановка клипов стража в метрах и градусах. Кости Meshy не масштабируем."""

import math
import oak_cloth

import bpy
from mathutils import Matrix, Quaternion, Vector
import numpy as np

X, Y, Z = (Vector(a) for a in ((1, 0, 0), (0, 1, 0), (0, 0, 1)))
FPS = 50
HIT = 7 / 18


def turn(axis, degrees):
	return Quaternion(axis, math.radians(degrees))


def sample(keys, t):
	"""Кубическая интерполяция без перелёта в точках смены направления."""
	if t <= keys[0][0]:
		return keys[0][1:]
	if t >= keys[-1][0]:
		return keys[-1][1:]
	i = next(j for j in range(len(keys) - 1) if t <= keys[j + 1][0])
	a, b = keys[i:i + 2]
	d = b[0] - a[0]
	u = (t - a[0]) / d

	def tangent(j, k):
		if j == 0 or j == len(keys) - 1:
			return 0
		l, m, r = keys[j - 1:j + 2]
		v = (m[k] - l[k]) / (m[0] - l[0])
		w = (r[k] - m[k]) / (r[0] - m[0])
		return 2 * v * w / (v + w) if v * w > 0 else 0

	return [a[k] + (b[k] - a[k]) * u*u*(3 - 2*u)
			+ d*u*(1-u)*((1-u)*tangent(i, k) - u*tangent(i+1, k))
			for k in range(1, len(a))]


# Поворот груди, наклон, снижение таза, запястье относительно плеча,
# азимут и подъём клинка. Для щита — смещение запястья и поворот наружу.
READY = (-6, 3, 0, .13, .29, -.285, 25, 55)
HOLD = (-.07, .36, -.239, -32)
OPEN = (-.166, .21, -.29, -65)
POSES = {
	"attack": [
		(.15, -28, 1, .032, .35, .21, -.07, 68, 61),
		(HIT, 23, 9, .065, -.192, .477, -.124, -1, -6),
		(.59, 32, 10, .08, -.286, .36, -.284, -41, -9),
		(.8, 8, 5, .032, -.039, .362, -.337, -12, 18)],
	"attack2": [
		(.16, -24, -2, .032, .245, .208, .118, 54, 95),
		(.255, -14, 1, .037, .182, .324, .156, 48, 81),
		(HIT, 21, 11, .073, -.17, .495, -.093, -1, -6),
		(.54, 32, 16, .109, -.245, .41, -.365, -27, -25),
		(.67, 25, 13, .091, -.174, .37, -.378, -23, -21),
		(.84, 3, 5, .035, .074, .342, -.311, 7, 17)],
	"attack3": [
		(.166, -13, -4, .005, .125, .306, .242, 13, 113),
		(HIT, 17, 11, .049, -.132, .49, -.076, 2, -7),
		(.56, 23, 14, .086, -.081, .395, -.324, 1, -26),
		(.78, 4, 7, .044, .127, .328, -.335, 18, 8)],
	"work": [
		(.235, -19, -2, .005, .207, .377, .20, 15, 108),
		(17/32, 13, 21, .095, -.088, .427, -.335, -7, -38),
		(.66, 14, 22, .1, -.071, .401, -.36, -8, -45)],
	"shoot": [
		(.31, -17, 6, .026, .093, .406, -.092, 0, 67),
		(.53, -20, 7, .029, .145, .413, -.081, 0, 68),
		(.62, -21, 5, .026, .191, .392, -.045, 1, 73)],
	"spin": [
		(.15, -29, 6, .061, .31, .213, -.184, 67, 25),
		(.32, 14, 9, .042, .382, .314, -.146, 50, 2),
		(.65, 27, 7, .027, .307, .362, -.165, 34, -5),
		(.83, 31, 9, .075, -.24, .41, -.231, -27, -12)],
	"charge": [
		(.19, -13, 12, .087, .19, .182, -.312, 44, 44),
		(.39, -26, 19, .093, .215, .065, -.33, 54, 29),
		(.67, -24, 16, .075, .226, .082, -.304, 57, 34)],
	"shout": [
		(.16, 5, 6, .06, .111, .363, -.146, 3, 60),
		(.38, -9, -6, .002, .173, .221, .405, 20, 77),
		(.52, -13, -8, .0, .198, .186, .445, 27, 82),
		(.69, -11, -4, .006, .185, .241, .348, 28, 73)],
	"death": [
		(.14, 8, -6, .045, .211, .206, -.212, 46, 37),
		(.29, 13, 17, .238, .21, .235, -.319, 36, 16),
		(.43, 16, 29, .656, .269, .244, -.316, 26, -7),
		(.56, 6, 32, .687, .303, .255, -.336, 17, -13),
		(.74, 3, 68, .732, .353, .165, -.316, 10, -5),
		(.845, 0, 103, .81, .324, .112, -.278, 5, -2.83),
		(.91, 1, 101, .807, .328, .103, -.296, 6, -3.0),
		(1, 0, 104, .816, .32, .092, -.2725, 5, -3.05)],
}
# Свободная рука на работе и при выстреле.
SHIELD = {
	"shoot": [(.31, .18, .46, -.136, -4), (.57, .197, .457, -.141, -5)],
}


def two_links(start, middle, end, target, pole, arm=False):
	"""Сохраняем обе длины. Направление колена или локтя задаёт плоскость."""
	a, b = middle - start, end - middle
	axis = target.normalized()
	maximum = a.length + b.length - .003
	d = min(target.length, maximum)
	if arm:
		# Перед полным разгибанием не защёлкиваем локоть за один кадр.
		d = maximum - .065 * math.log1p(math.exp((maximum - target.length) / .065))
	reach = (d*d + a.length_squared - b.length_squared) / (2*d)
	joint = axis * reach + (pole - axis * pole.dot(axis)).normalized() * math.sqrt(
		max(0, a.length_squared - reach*reach))
	upper = a.rotation_difference(joint)
	if arm:
		# Ведём сгиб от плеча, чтобы перекрёстный взмах не выкручивал наруч.
		return upper, (upper @ b).rotation_difference(axis*d - joint) @ upper
	return upper, b.rotation_difference(axis*d - joint)


def hand(yaw, pitch, sign):
	# В исходной Т-позе большой палец направлен вперёд, ладонь вниз.
	return turn(Z, -yaw) @ turn(X, pitch) @ turn(Y, 90 * sign)


# Отведение плеча, опускание локтя, поворот поля наружу, подъём предплечья.
COVER = (22, 38, 27, -7)
CLEAR = (42, 23, 54, -10)
BUCKLER = {
	"attack": [(.16, 35, 57, 34, 3), (.38, *CLEAR), (.62, *CLEAR), (.81, 35, 52, 33, 1)],
	"attack2": [(.25, 28, 33, 38, -7), (.43, *CLEAR), (.65, *CLEAR), (.84, 28, 35, 38, -6)],
	"attack3": [(.2, 26, 52, 31, 0), (.4, 54, 53, 50, -6), (.6, 48, 52, 48, -5)],
	"spin": [(.2, 38, 48, 44, -3), (.52, 40, 48, 44, 1), (.8, *CLEAR)],
	"charge": [(.18, 13, 32, 12, -6), (.32, 9, 15, 0, -3), (.72, 9, 15, 0, -3), (.87, 12, 19, 19, -5)],
	"death": [(.18, 24, 35, 35, -6), (.42, 33, 26, 34, -9), (.65, 26, 36, 21, -6),
			  (.84, 17, 25.8, 0, 0), (.915, 19, 30.65, 0, 0), (1, 20, 25.22, 0, 0)],
	"shout": [(.17, 40, 51, 44, 0), (.43, 9, 43, 20, -1), (.69, 13, 46, 20, 1)],
}


def shield_arm(heads, kind, t):
	# Ладонь и предплечье образуют единую опору щита. Сначала ставим
	# локоть, затем разворачиваем весь наруч вместе с кулаком.
	keys = [(0, *COVER), *BUCKLER.get(kind, [])]
	if kind != "death":
		keys.append((1, *COVER))
	out, down, yaw, lift = sample(keys, t)
	if kind in ("idle", "guard"):
		lift += 1.6 * math.sin(math.tau*t)
		yaw += 1.2 * (1 - math.cos(math.tau*t))
	if kind not in ("idle", "guard", "death"):
		down = min(down, 38 - min(1, t*7, (1-t)*7)*15)
	out = min(43, out)
	direction = turn(Z, out) @ turn(X, -down) @ Y
	upper = (heads["lowerarm_l"] - heads["upperarm_l"]).rotation_difference(direction)
	along = turn(Z, yaw) @ turn(Y, -lift) @ X
	normal = turn(Z, yaw) @ Y
	up = along.cross(normal)
	lower = Matrix((-along, up, normal)).transposed().to_quaternion()
	if kind == "death":
		pitch, = sample([(0, 0), (.22, 3), (.46, 19), (.61, 36), (.84, 89), (1, 90)], t)
		side, = sample([(0, 0), (.38, 0), (.60, 22), (.82, 85), (1, 100)], t)
		lower = turn(Z, side) @ turn(X, -pitch) @ lower
	return upper, lower


def transfer(kind, t):
	# Поворот таза опережает плечи. Опора уходит с задней ноги на переднюю.
	wind = .18 if kind == "attack2" else .13
	mul = {"attack": 1, "attack2": 1.12, "attack3": .62}[kind]
	dx, dy, twist = sample([(0, 0, 0, 0), (wind, .052, -.034, -8),
							(.335, -.026, .043, 9), (.52, -.074, .064, 14),
							(.69, -.048, .044, 8), (1, 0, 0, 0)], t)
	return Vector((dx*mul, dy*mul, 0)), twist * mul


def stance(heads, kind, t):
	key = POSES.get(kind, [])
	keys = [(0, *READY), *key]
	if kind != "death":
		keys.append((1, *READY))
	shield = [(0, *HOLD), *SHIELD.get(kind, [(.27, *OPEN), (.59, *OPEN)] if key else [])]
	if kind != "death":
		shield.append((1, *HOLD))
	yaw, lean, drop, x, y, z, az, el = sample(keys, t)
	lx, ly, lz, face = sample(shield, t)
	if kind in ("idle", "guard"):
		breath = (1 - math.cos(math.tau*t)) * .5
		sway = math.sin(math.tau*t)
		lean -= 1.55 * breath
		yaw += 1.6 * sway
		drop += .006 * breath
		z += .019 * breath
		el += 4 * sway
		lz += .012 * breath
		face -= 3 * sway
	spin = 0
	if kind == "spin":
		spin, = sample([(0, 0), (.19, 0), (.39, 68), (.7, 302), (.85, 360), (1, 360)], t)
	base = turn(Z, spin)
	chest = turn(Z, yaw) @ turn(X, -lean)
	shift, twist = transfer(kind, t) if kind.startswith("attack") else (Vector(), 0)
	hips = turn(Z, yaw * .31 + twist)
	rot = {"pelvis": hips, "spine_01": hips.slerp(chest, .48),
		   "spine_02": hips.slerp(chest, .84), "spine_03": chest}
	look = -lean * .25
	if kind == "shout":
		look -= 10 * math.sin(math.pi*t)**4
	if kind == "death":
		look = -lean * (.25 + .75 * min(1, t / .18))
		hips = rot["pelvis"] = hips.slerp(turn(X, -84), max(0, min(1, (lean-3)/84)))
		lift, = sample([(0, 0), (.22, 1), (.46, 26), (.61, 21), (.78, 0), (1, -2)], t)
		rot["mantle"] = chest @ turn(X, -lift)
		rot["hem"] = rot["mantle"] @ turn(X, -lift*.4 + max(0, lean-61)*.55)
	rot["head"] = turn(Z, yaw * .22) @ turn(X, look)
	if kind == "death":
		head, = sample([(0, 0), (.45, 11), (.71, 23), (.87, 54), (1, 63)], t)
		rot["head"] = rot["head"] @ turn(Z, head)
	rot["neck_01"] = chest.slerp(rot["head"], .6)
	pos = heads["pelvis"] + shift + Vector((-.00095 * yaw, .0017 * lean, -drop))
	for side, sign in (("_r", 1), ("_l", -1)):
		upper, lower, wrist = [n + side for n in ("upperarm", "lowerarm", "hand")]
		if sign == 1:
			target = Vector((x, y, z))
			rot[wrist] = hand(az, el, sign)
			if kind == "death":
				roll, = sample([(0, 0), (.34, 11), (.55, 33), (.82, 82), (1, 88)], t)
				rot[wrist] = rot[wrist] @ turn(Y, -roll)
		else:
			target = Vector((lx, ly, lz))
			rot[wrist] = hand(face, 90, sign)
		pole = Vector((sign * .7, -.42, -1))
		if sign > 0 and kind == "death":
			pole.z += sample([(0, 0), (.3, 0), (.5, .76), (.73, .42), (1, 0)], t)[0]
		if sign > 0 and kind.startswith(("attack", "spin", "work")):
			pole.z += min(1.02, max(0, (41-el)/38))
		rot[upper], rot[lower] = two_links(heads[upper], heads[lower], heads[wrist], target, pole, arm=True)
		if sign < 0:
			shoulder, forearm = shield_arm(heads, kind, t)
			weight = 1
			if kind in ("work", "shoot"):
				weight = sample([(0, 1), (.25, 0), (.73, 0), (1, 1)], t)[0]
			rot[upper] = rot[upper].slerp(shoulder, weight)
			rot[lower] = rot[lower].slerp(forearm, weight)
			rot[wrist] = rot[wrist].slerp(forearm, weight)
		rot["clavicle" + side] = chest.slerp(rot[upper], .19)
		if sign < 0:
			rot["clavicle_l"] = turn(Z, -24 * weight) @ rot["clavicle_l"]
		thigh, calf, foot = [n + side for n in ("thigh", "calf", "foot")]
		anchor = heads[foot] + Vector((-.019 * sign, -.074 * sign, 0))
		if kind == "spin":
			# Шаг под центр тяжести, разворот на правой стопе, выход на левую.
			if sign > 0:
				mix, up = sample([(0, 0, 0), (.1, .45, .076), (.19, 1, 0),
								  (.85, 1, 0), (.92, .42, .084), (1, 0, 0)], t)
				anchor = anchor.lerp(Vector((0, 0, anchor.z)), mix)
			else:
				up, = sample([(0, 0), (.19, 0), (.41, .15), (.63, .21), (.85, 0), (1, 0)], t)
			anchor.z += up
		start = pos + hips @ (heads[thigh] - heads["pelvis"])
		rot[thigh], rot[calf] = two_links(heads[thigh], heads[calf], heads[foot], anchor-start, Y)
		rot[foot] = Quaternion()
		if kind == "death":
			kneel = .425 if sign > 0 else .56
			bend, fall = sample([(0, 0, 0), (.18 if sign > 0 else .4, 0, 0), (kneel, 1, 0),
								 (.69, 1, 26), (.84, 1, 82), (.92, 1, 80), (1, 1, 84)], t)
			rot[thigh] = rot[thigh].slerp(turn(X, -fall - 6 + max(0, fall - 52) * .31), bend)
			# Левая голень подбирается раньше стопы, давая опуститься на правое колено.
			fold = bend if sign > 0 else bend**.48 + .129 * math.sin(math.pi * bend)**2
			rot[calf] = rot[calf].slerp(turn(X, -114 + fall * .56), fold)
			rot[foot] = turn(X, bend * (-92 - fall * .95) * (1 if sign > 0 else bend**.55))
	if kind == "death":
		# Поворачиваемся вокруг опорного колена, пока грудь движется к земле.
		pos.y += sample([(0, 0), (.29, 0), (.42, .09), (.56, .16),
						 (.69, .33), (.81, .54), (1, .55)], t)[0]
	return base @ pos, {name: base @ r for name, r in rot.items()}


def stride(frames, t, run):
	f = t * len(frames)
	i = int(f)
	a, r = frames[i % len(frames)]
	b, s = frames[(i + 1) % len(frames)]
	pos = a.lerp(b, f - i)
	rot = {n: q.slerp(s[n], f - i) for n, q in r.items()}
	flutter = math.sin(2 * math.tau*t - .8)
	rot["mantle"] = rot["spine_03"] @ turn(X, -19 + 1.2*flutter if run else -3 + .8*flutter)
	rot["hem"] = rot["mantle"] @ turn(X, -19 + 2*flutter if run else -4 + 2*flutter)
	for n in ("upperarm_l", "lowerarm_l", "hand_l"):
		lift = 30 + 7*math.cos(math.tau*(t-.1)) if run else 6
		# Оставляем мах Meshy, но проводим перчатку над навершием ножен.
		out = 26 + 5*math.cos(math.tau*(t-.3))
		if run:
			out = 31 + 9*max(0, math.cos(math.tau*(t-.86)))**4 if n == "upperarm_l" else -6
		rot[n] = turn(Y, out) @ turn(X, lift if n != "upperarm_l" else 0) @ rot[n]
	if run:
		rot["upperarm_r"] = turn(Y, -21) @ rot["upperarm_r"]
		# Ведём наручи мимо края кирасы, сохраняя исходный сгиб кисти.
		for suffix in ("_l", "_r"):
			for segment in ("upperarm", "lowerarm"):
				name = segment + suffix
				q = rot[name]
				correction = turn(Z, (-28 if suffix == "_r" else -21) * (q @ X).y)
				rot[name] = correction @ q
				if segment == "lowerarm":
					rot["hand" + suffix] = correction @ rot["hand" + suffix]
	return pos, rot


def plant(heads, pos, rot, t, kind, sole):
	# Скорость в метрах за цикл и фаза контакта по клипам Meshy.
	# Опорная стопа идёт назад равномерно, в переносе возвращаем исходную дугу.
	run = kind == "run"
	for side, sign in (("_r", 1), ("_l", -1)):
		thigh, calf, foot = [n + side for n in ("thigh", "calf", "foot")]
		start = pos + rot["pelvis"] @ (heads[thigh] - heads["pelvis"])
		ankle = (start + rot[thigh] @ (heads[calf]-heads[thigh])
				 + rot[calf] @ (heads[foot]-heads[calf]))
		phase = (t + (.12 if run else 0) + (0 if sign == 1 else .5) + .5) % 1 - .5
		d = abs(phase)
		contact = .093 if run else .25
		w = min(1, max(0, (contact + .115 - d) / .115))
		w = w*w*(3 - 2*w)
		# В середине опоры подошва плоская, носок опускается при отрыве пятки.
		pitch = 0 if run else sample([(-.5, 14), (-.25, 12), (-.16, 0), (.135, 0), (.25, -27), (.5, -40)], phase)[0]
		flat = turn(Z, 12 * sign)
		lock_rot = turn(X, pitch) @ flat
		rot[foot] = rot[foot].slerp(lock_rot, w)
		low = min((rot[foot] @ p).z for p in sole[side])
		locked = Vector((sign * (.118 if run else .156), -.044 - phase * (3.28 if run else 1.56), -low))
		pivot = Vector((0, .29 if pitch < 0 else -.132, -heads[foot].z))
		locked.y += pivot.y - (turn(X, pitch) @ pivot).y
		ankle = ankle.lerp(locked, w)
		# При линейном смешивании двух поз носок проходит чуть ниже
		# хорды. Подбираем его на границе фазы опоры.
		margin = (.005 + .036 * min(1, (d / .128)**4)) if run else .003
		ankle.z = max(ankle.z, -low + margin)
		rot[thigh], rot[calf] = two_links(heads[thigh], heads[calf], heads[foot],
											ankle-start, Y + X * (.14*sign))


def animate(scene, arm, motion, body, equipment):
	scene.render.fps = FPS
	ad = arm.animation_data_create()
	bones = arm.pose.bones
	heads = {b.name: b.head_local.copy() for b in arm.data.bones}
	rest = {b.name: b.matrix_local.to_quaternion() for b in arm.data.bones}
	sole = {s: [v.co-heads["foot"+s] for v in body.data.vertices if v.co.x*k > 0 and v.co.z < .22]
			for s, k in (("_l", -1), ("_r", 1))}
	for name, length in dict(idle=160, guard=130, walk=54, run=20, attack=18, attack2=18,
							 attack3=18, shoot=20, work=32, death=78, spin=42, charge=27, shout=56).items():
		action = bpy.data.actions.new(name)
		ad.action = action
		previous = {}
		samples = []
		for frame in range(length + 1):
			t = frame / length
			if name in motion:
				pos, rot = stride(motion[name], t, name == "run")
				pos.z -= .043 if name == "run" else .053
				plant(heads, pos, rot, t, name, sole)
			else:
				pos, rot = stance(heads, name, t)
			samples.append((pos, rot))
		oak_cloth.drape(samples, name, FPS)
		for frame, (pos, rot) in enumerate(samples):
			for bone in bones:
				n = bone.name
				parent = rot[bone.parent.name] if bone.parent else Quaternion()
				world = rot.setdefault(n, parent)
				q = rest[n].inverted() @ parent.inverted() @ world @ rest[n]
				if n in previous and previous[n].dot(q) < 0:
					q.negate()
				previous[n] = q
				bone.rotation_mode = "QUATERNION"
				bone.rotation_quaternion = q.normalized()
				bone.keyframe_insert("rotation_quaternion", frame=frame)
				if n.startswith("fold_"):
					drop = Z * (oak_cloth.settle(frame / length) if name == "death" else 0)
					bone.location = rest[n].inverted() @ (parent.inverted() @ drop)
					bone.keyframe_insert("location", frame=frame)
				if not bone.parent:
					bone.location = rest[n].inverted() @ (pos - heads[n])
					bone.keyframe_insert("location", frame=frame)
		if name == "death":
			# При смене опоры решаем высоту по видимым мешам, включая оружие.
			for frame in range(length + 1):
				scene.frame_set(frame)
				deps = bpy.context.evaluated_depsgraph_get()
				low = 10
				for o in [body, *equipment]:
					if o == body or o.name.endswith("_hand"):
						mesh = o.evaluated_get(deps).data
						points = np.empty(3 * len(mesh.vertices), dtype=np.float32)
						mesh.vertices.foreach_get("co", points)
						low = min(low, float(points[2::3].min()))
				pelvis = bones["pelvis"]
				pelvis.location -= rest["pelvis"].inverted() @ (Z * low)
				pelvis.keyframe_insert("location", frame=frame)
		# В GLB между запечёнными ключами нет кубических касательных.
		for curve in action.layers[0].strips[0].channelbags[0].fcurves:
			for point in curve.keyframe_points:
				point.interpolation = "LINEAR"
		track = ad.nla_tracks.new()
		track.name = name
		track.strips.new(name, 0, action)
		ad.action = None
