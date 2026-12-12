"""Движения гарнизона. Все координаты заданы в пропорциях мечника до масштабирования."""

from math import cos, radians, sin, sqrt, tau

import bpy
from mathutils import Matrix, Vector

HEIGHT = {"guardian": 2.0, "greatsword": 1.94}
SIDES = (("l", -1), ("r", 1))
FPS = 60
HIT = {"guardian": .45, "greatsword": .60}
ATTACK = {"guardian": 39, "greatsword": 63}


def turn(angle, axis="Z"):
	return Matrix.Rotation(radians(angle), 3, axis)


def sample(keys, t):
	"""Кубическая интерполяция с нулевой скоростью на развороте."""
	for i, (start, a) in enumerate(keys[:-1]):
		end, b = keys[i+1]
		if t > end:
			continue
		p, prev = keys[max(0, i-1)]
		q, nxt = keys[min(len(keys)-1, i+2)]
		u = (t-start)/(end-start)
		out = []
		for v, x, y, w in zip(prev, a, b, nxt):
			m = (y-v)*(end-start)/(end-p) if (x-v)*(y-x) > 0 else 0
			n = (w-x)*(end-start)/(q-start) if (w-y)*(y-x) > 0 else 0
			out.append(x + (y-x)*u*u*(3-2*u) + u*(1-u)*((1-u)*m-u*n))
		return out
	return keys[-1][1]


# Разворот корпуса, наклон, сдвиг вперёд и вниз. Далее — центры хватов
# относительно плеч, разворот и подъём. Щит движется отдельно от правой кисти.
BRACE = (-8, -3, 0, -.02,  -.16, .402, -.232, 17, -4,  .366, .272, -.38, -14, 53)
GUARD = (6, -3, 0, -.02,  .066, .404, -.249, -61, 43)
BASH = [
	(0, BRACE),
	(.22, (8, 2, -.049, -.061,  -.203, .346, -.196, 24, -10,  .376, .318, -.32, -19, 61)),
	(.32, (-2, -4, -.004, -.075,  -.18, .42, -.181, 13, -5,  .388, .252, -.31, -22, 58)),
	(.45, (-19, -15, .108, -.066,  -.176, .611, -.146, 19, 1,  .408, .112, -.362, -23, 39)),
	(.51, (-18, -14, .101, -.068,  -.174, .579, -.174, 18, 1,  .405, .119, -.38, -24, 36)),
	(.73, (-8, -6, .031, -.049,  -.168, .412, -.273, 16, -2,  .38, .231, -.396, -15, 44)),
	(1, BRACE),
]
SWEEP = [
	(0, GUARD),
	(.16, (-16, 1, -.036, -.05,  .068, .413, -.138, -69, 65)),
	(.32, (-43, 4, -.07, -.096,  .09, .426, -.016, -102, 47)),
	(.407, (-37, -2, -.038, -.109,  .077, .441, -.012, -96, 35)),
	(.50, (-16, -9, .045, -.104,  .042, .45, -.065, -68, 23)),
	(.60, (28, -14, .104, -.089,  -.018, .475, -.102, -28, 1)),
	(.69, (57, -13, .108, -.091,  -.044, .453, -.138, -19, -12)),
	(.778, (74, -10, .061, -.084,  -.046, .446, -.143, -18, -19)),
	(.862, (63, -7, .028, -.055,  -.043, .447, -.147, -18, -8)),
	(.93, (22, -5, .006, -.03,  -.008, .444, -.18, -25, 24)),
	(1, GUARD),
]


def posture(heavy, clip, t):
	base = BRACE if heavy else GUARD
	if clip == "attack":
		return sample(BASH if heavy else SWEEP, t)
	if clip == "death":
		if heavy:
			end = (0, 0, 0, 0,  -.25, .261, -.369, 6, 0,  .531, .156, -.392, -88, -21)
		else:
			end = (0, 0, 0, 0,  .05, .345, -.396, -70, -18)
		return sample([(0, base), (.49, base), (1, end)], t)
	pose = list(base)
	breath = (1-cos(t*tau))*.5
	if clip == "idle":
		pose[1] += 1.4*breath
		pose[6] += .017*breath
		pose[-1] += 3*breath
	else:
		run = clip == "run"
		step = cos(t*tau)
		bob = sin(t*tau*2)
		pose[0] += (10 if run else 6)*step
		pose[1] -= (10 if run else 4) + 2*bob
		pose[3] = (-.113 if run else -.071) - (.045 if run else .02)*bob
		pose[5] += .02*step + (.083 if heavy else 0)
		pose[6] += .034*bob
		pose[-1] += 5*bob
		if heavy:
			pose[10] -= .121*step
		else:
			pose[7] -= 5*step
			pose[8] -= 7 if run else 3
	return pose


def joint(origin, target, pole, a, b):
	"""Пересечение двух сфер. Цель вне досягаемости — ошибка позы, кость не удлиняем."""
	d = target-origin
	if not abs(a-b) < d.length < a+b:
		raise ValueError(f"Недостижимая поза {d.length:.5f} при длине {a+b:.5f}")
	x = (a*a - b*b + d.length_squared)/(2*d.length)
	return origin + d.normalized()*x + (pole-pole.project(d)).normalized()*sqrt(a*a-x*x)


def gait(t, run, scale):
	# Скорость ходьбы соответствует speed / 2.4 в игре. В опорной фазе
	# подошва движется назад равномерно, в переносе догоняет корпус.
	stance = .35 if run else .47
	step = (3.4*.5 if run else 2.4*32/FPS)/scale
	if t <= stance:
		return step*(stance/2-t), 0, 0
	u = (t-stance)/(1-stance)
	y = step*(u*u*(3-2*u)-t+stance/2)
	return y, (.267 if run else .147)*sin(u*tau/2)**2, -30*sin(u*tau/2)**2


def aim(rest, direction):
	return rest.rotation_difference(direction).to_matrix()


def pose_at(b, clip, t, scale):
	j = b.J
	heavy = b.name == "guardian"
	yaw, lean, dy, dz, *grips = posture(heavy, clip, t)
	hip = j["hips"]
	walk = clip in ("walk", "run")
	fall, recoil = sample([(0, (0, 0)), (.16, (4, 12)), (.34, (27, -8)),
		(.72, (90, 0)), (.81, (86, 2)), (.94, (90, 0)), (1, (90, 0))], t) if clip == "death" else (0, 0)
	tip = turn(fall, "X")
	waist = turn(yaw*.24)
	if walk:
		waist = turn(-7*cos(t*tau))
	shift = Vector((0, dy, dz-.008))
	if clip == "death":
		shift.z -= .676*(1-cos(radians(fall)))
	face = turn(yaw)
	chest = face @ turn(lean + recoil, "X")
	back = hip + waist @ (j["waist"]-hip)
	shoulders = back + chest @ (j["shoulders"]-j["waist"])
	angles = {"root": Matrix.Identity(3), "hips": waist, "spine": chest, "chest": chest,
		"head": turn(yaw*.18) @ turn(lean*.24-recoil*.48-fall*.13, "X")}
	if not heavy:
		x, y, z, az, el = grips
		middle = shoulders + face @ Vector((x, y, z))
		# Взмах идёт по дуге. Гарда поворачивается вместе с кистями.
		roll = sample([(0, (-38,)), (.49, (-28,)), (.665, (74,)), (.78, (74,)), (1, (-38,))], t)[0] if clip == "attack" else -38
		if clip == "death":
			roll -= 47*max(0, 2*t-1)
		hilt = face @ turn(az) @ turn(el-90, "X") @ turn(roll)
		axis = hilt @ Vector((0, 0, 1))
	for side, sx in SIDES:
		arm, fore, hand = "arm_"+side, "fore_"+side, "hand_"+side
		shoulder, elbow = j["shoulder_"+side], j["elbow_"+side]
		start = shoulders + chest @ (shoulder-j["shoulders"])
		if heavy:
			x, y, z, az, el = grips[:5] if sx < 0 else grips[5:]
			target = shoulders + face @ Vector((x, y, z))
			hilt = face @ turn(az) @ turn(el if sx < 0 else el-90, "X")
		else:
			target = middle + axis*(sx*.10)
		pole = face @ Vector((sx*.86, -.62, -1) if heavy else (sx*1.12, -.46, -.93))
		mid = joint(start, target, pole, (elbow-shoulder).length, (j[hand]-elbow).length)
		angles[arm] = aim(elbow-shoulder, mid-start)
		angles[fore] = aim(j[hand]-elbow, target-mid)
		angles[hand] = hilt @ turn(45 if sx > 0 else 0, "X")

		thigh, shin, foot = "thigh_"+side, "shin_"+side, "foot_"+side
		socket, knee, ankle = j["hip_"+side], j["knee_"+side], j["ankle_"+side]
		start = hip + waist @ (socket-hip)
		y, z, pitch = -sx*.098, 0, 0
		if walk:
			y, z, pitch = gait((t + (.5 if sx > 0 else 0)) % 1, clip == "run", scale)
		if clip == "death":
			y, z, pitch = sample([(0, (y, 0, 0)), (.37, (-sx*.14, .17, -14)),
				(.68, (sx*.072, .057, -8)), (1, (-.098+sx*.003, .015, -8))], t)
		target = ankle + Vector((sx*(.018 if walk else .036), y, z)) - Vector((0, dy, dz))
		mid = joint(start, target, Vector((sx*.115, 1, 0)), (knee-socket).length, (ankle-knee).length)
		angles[thigh] = aim(knee-socket, mid-start)
		angles[shin] = aim(ankle-knee, target-mid)
		angles[foot] = turn(pitch, "X")
	for name in angles:
		if name != "root":
			angles[name] = tip @ angles[name]
	return angles, shift*scale


def animate(b, scale):
	scene = bpy.context.scene
	scene.render.fps = FPS
	rig = b.rig
	ad = rig.ob.animation_data
	pose = rig.ob.pose.bones
	rest = {pb.name: pb.bone.matrix_local.to_3x3() for pb in pose}
	for clip, length in [("idle", 120), ("walk", 32), ("run", 30), ("attack", ATTACK[b.name]), ("death", 60)]:
		action = bpy.data.actions.new(clip)
		ad.action = action
		previous = {}
		for frame in range(length+1):
			try:
				angles, shift = pose_at(b, clip, frame/length, scale)
			except ValueError as err:
				raise ValueError(f"{b.name} {clip} {frame}: {err}") from err
			for pb in pose:
				n = pb.name
				rot = angles[n]
				if pb.parent:
					rot = angles[pb.parent.name].transposed() @ rot
				q = (rest[n].transposed() @ rot @ rest[n]).to_quaternion()
				if n in previous and previous[n].dot(q) < 0:
					q.negate()
				previous[n] = q
				pb.rotation_quaternion = q
				pb.keyframe_insert("rotation_quaternion", frame=frame)
			pose["hips"].location = rest["hips"].transposed() @ shift
			pose["hips"].keyframe_insert("location", frame=frame)
		if clip == "death":
			# При падении опора переходит с подошв на пятки, затем на латы.
			# Поправку вносим только в таз, сохраняя углы и длины костей.
			deps = bpy.context.evaluated_depsgraph_get()
			for frame in range(length+1):
				scene.frame_set(frame)
				ev = rig.mesh.evaluated_get(deps)
				low = min(c[2] for c in ev.bound_box)
				pose["hips"].location -= rest["hips"].transposed() @ Vector((0, 0, low))
				pose["hips"].keyframe_insert("location", frame=frame)
		track = ad.nla_tracks.new()
		track.name = clip
		track.strips.new(clip, 0, action)
		track.mute = True
		ad.action = None
	for pb in pose:
		pb.matrix_basis = Matrix.Identity(4)
	for track in ad.nla_tracks:
		track.mute = False
