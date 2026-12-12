"""Движение плаща запекается в клип. В игре остаётся обычный скелет."""
import math
from mathutils import Quaternion

CORNERS = ("hem_l", "hem_r")


def pivots(bones):
	for name, x in zip(CORNERS, (-.21, .21)):
		b = bones.new(name)
		b.parent = bones["mantle"]
		b.head, b.tail = (x, -.325, 1.16), (x, -.37, .78)

	# Средние складки могут опуститься на пояс независимо от плеч и края.
	for parent in ("mantle", "hem", *CORNERS):
		b = bones.new("fold_" + parent)
		b.parent = bones[parent]
		b.head, b.tail = b.parent.head.copy(), b.parent.tail.copy()


def settle(t):
	k = min(1., max(0., (t - .60) / .31))
	return -.080 * k*k*(3 - 2*k)


def weights(cape):
	names = ("mantle", "hem", *CORNERS)
	for prefix in ("", "fold_"):
		for n in names:
			if not cape.vertex_groups.get(prefix + n):
				cape.vertex_groups.new(name=prefix + n)
	for v in cape.data.vertices:
		v.co.x *= 1 - .22 * min(1, max(0, (1.42 - v.co.z) / .38))
		# В середине спины ткань удерживает нижний ремень. Под ним край
		# свободен, по бокам сильнее отходит от голеней на бегу.
		flank = min(1, abs(v.co.x) / .135)
		w = min(1, max(0, (1.19 + .18*flank - v.co.z) / .48))
		if v.co.z < .88:
			v.co.y += .08 * (1-flank)
		if .88 <= v.co.z < 1.2:
			v.co.y = max(v.co.y, -.46)
		x = min(1, abs(v.co.x) / .29)
		# Две широкие складки между лопатками и подолом.
		prefix = "fold_" if .76 < v.co.z < 1.30 else ""
		for n, weight in (("mantle", 1-w), ("hem", w*(1-x)), (CORNERS[int(v.co.x >= 0)], w*x)):
			cape.vertex_groups[prefix + n].add([v.index], weight, "REPLACE")
		if prefix:
			cape.vertex_groups["mantle"].remove([v.index])


def drape(samples, name, fps):
	"""Подол из трёх связанных пружин. На повороте края догоняют плечи
	с запаздыванием. Начало и конец циклов получаем прогревом тех же пружин.
	"""
	dt = 1/fps
	n = len(samples)-1
	loop = name in ("run", "walk", "guard", "idle")
	travel = name in ("run", "walk")
	fall = name == "death"
	sides = (0, -1, 1)
	bend, speed = [0.]*3, [0.]*3
	twist = rate = 0.
	prev = samples[0][1]["spine_03"]
	for i in range(-n*3 if loop else 0, n+1):
		t = i/n
		pos, rot = samples[i%n if i < 0 else i]
		chest = rot["spine_03"]
		delta = prev.rotation_difference(chest)
		if delta.w < 0:
			delta.negate()
		yaw = delta.axis.z * delta.angle / dt
		pitch = delta.axis.x * delta.angle / dt
		prev = chest
		breeze = math.sin(math.tau*t) if loop else 0.
		# Ворот не отрывается от спины, под щитом нет шарнира.
		lift = 0 if not travel else (4.0 if name == "run" else 1.0)
		upper = rot.get("mantle", chest) if fall else chest @ Quaternion((1,0,0), math.radians(-lift))
		baseline = rot.get("hem", upper) if fall else upper
		if fall:
			settle = min(1., max(0., (t-.48)/.44))
			settle *= settle*(3-2*settle)
			upper = upper @ Quaternion((1,0,0), .074*settle)
			baseline = upper @ Quaternion((1,0,0), .98*settle)
		if i >= 0:
			rot["mantle"] = upper
		rate += (-98*twist-15*rate-5*yaw)*dt
		twist += rate*dt
		amount = 0. if fall else (1. if loop else math.sin(math.pi*t)**1.4)
		mean = sum(bend)/3
		for j, side in enumerate(sides):
			target = .035+.028*breeze
			if travel:
				target += (.99 if name == "run" else .13) + (.16 if name == "run" else .075)*math.sin(math.tau*2*t-side*.7)
			elif name == "charge":
				target += .32
			elif name == "spin":
				target += .35
			force = 110*(target-bend[j]) + 27*(mean-bend[j]) - 14*speed[j]
			speed[j] += (force + 3*pitch + 2.4*side*yaw)*dt
			bend[j] += speed[j]*dt
			if i < 0:
				continue
			lift_angle = amount*max(0.,min(1.04,bend[j])) * (.82 if j == 0 and travel else 1.)
			if fall and side:
				lift_angle = .385*settle
			swing = amount*max(-.29,min(.29,twist))
			rot[("hem", *CORNERS)[j]] = baseline @ Quaternion((0,0,1), swing*.53) @ Quaternion((0,1,0), swing*.45) @ Quaternion((1,0,0), -lift_angle)
	if loop:
		for key in ("mantle", "hem", *CORNERS):
			samples[-1][1][key] = samples[0][1][key].copy()
