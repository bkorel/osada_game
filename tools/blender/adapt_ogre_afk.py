"""Огр AFK с дубиной в правой руке. Сборка через tools/blender.sh adapt_ogre_afk.py.

Исходник без оружия. Сохраняем рисунок шага и направления падений, задаём хват, опору,
встречное движение плеч и четыре замаха с ударом на середине клипа.
"""

import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_ogre import ogre_log
from kit import MAT, export, reset

SRC = os.path.abspath("meshy_output/ogre_longarms.afk-v2.glb")
NAME = "ogre_afk"


def _lin(c):
	return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def bake_colors(body):
	"""Текстура afk в цвет вершин: лаба подменяет материал и читает только Col."""
	me = body.data
	col_attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
	me.color_attributes.active_color = col_attr
	uv = me.uv_layers.active
	img = None
	for mat in me.materials:
		if not mat or not mat.use_nodes:
			continue
		for n in mat.node_tree.nodes:
			if n.type == "TEX_IMAGE" and n.image:
				img = n.image
	assert img is not None and uv is not None, "у тела нет текстуры, красить нечем"
	w, h = img.size
	buf = np.empty(w * h * 4, dtype=np.float32)
	img.pixels.foreach_get(buf)
	arr = buf.reshape(h, w, 4)
	for poly in me.polygons:
		for li in poly.loop_indices:
			u, v = uv.data[li].uv
			x = min(int((u % 1.0) * w), w - 1)
			y = min(int((v % 1.0) * h), h - 1)
			col_attr.data[li].color = (
				_lin(float(arr[y, x, 0])),
				_lin(float(arr[y, x, 1])),
				_lin(float(arr[y, x, 2])),
				1.0,
			)
	me.materials.clear()
	me.materials.append(MAT())


def rest_pose(arm):
	ad = arm.animation_data
	if ad:
		ad.action = None
		for track in ad.nla_tracks:
			track.mute = True
	for pb in arm.pose.bones:
		pb.location = (0.0, 0.0, 0.0)
		pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
		pb.rotation_euler = (0.0, 0.0, 0.0)
		pb.scale = (1.0, 1.0, 1.0)
	bpy.context.view_layer.update()


# Векторы позы задаются в игровых метрах после разворота огра лицом в +Y.
X = Vector((1, 0, 0))
Y = Vector((0, 1, 0))
Z = Vector((0, 0, 1))
# Костяшки модели стоят по диагонали от указательного к мизинцу.
SHAFT = Vector((0, -0.66, 0.75)).normalized()
PALM = SHAFT.cross(X)
GRIP = X * 0.158 + PALM * 0.133
SLANT = Quaternion(PALM, math.radians(20))
WALKS = ("Mutant_Walk", "Walk_Large", "Orc_Walk", "GS_Walk", "Walk_Carry")
FALLS = ("Death_Forward", "Death_Backward", "Death_Left")
# Плоскость взмаха, отвод локтя, угол замаха, наклон корпуса, доля до вершины, присед.
BLOWS = (
	(0, 0.05, 113, 19, 0.28, 0.07),
	(16, 0.14, 142, 30, 0.27, 0.21),
	(-17, 0.11, 126, 25, 0.265, 0.14),
	(35, 0.37, 105, 33, 0.27, 0.24),
)


def turn(axis, degrees):
	return Quaternion(axis, math.radians(degrees))


def smooth(t):
	t = min(max(t, 0.0), 1.0)
	return t * t * (3.0 - 2.0 * t)


def basis(x, y, z):
	return Matrix((x, y, z)).transposed()


def hang_log(arm):
	log = ogre_log()
	log.name = "log"
	# Сужаем только хват старой двуручной дубины, сохраняя обручи и шипы.
	for vertex in log.data.vertices:
		if vertex.co.y < 0:
			vertex.co.y *= 0.34
		k = 0.38 + 0.62 * smooth((vertex.co.y - 0.24) / 0.58)
		vertex.co.x *= k
		vertex.co.z *= k
	# Вершины жёстко привязаны к одной кости. Общий хват не меняется от клипа к клипу.
	rest = arm.matrix_world @ arm.data.bones["hand_r"].head_local
	rot = SLANT.to_matrix() @ basis(X, SHAFT, -PALM)
	log.data.transform(
		arm.matrix_world.inverted()
		@ Matrix.Translation(rest + GRIP)
		@ rot.to_4x4()
		@ Matrix.Scale(arm.scale.x, 4)
		@ log.matrix_world
	)
	log.parent = arm
	log.matrix_basis = Matrix.Identity(4)
	log.vertex_groups.new(name="hand_r").add(list(range(len(log.data.vertices))), 1.0, "REPLACE")
	log.modifiers.new("Armature", "ARMATURE").object = arm
	return log


def snapshot(arm, frame):
	bpy.context.scene.frame_set(frame)
	return {b.name: (b.location.copy(), b.rotation_quaternion.copy()) for b in arm.pose.bones}


def mix(a, b, t):
	return {k: (p.lerp(b[k][0], t), q.slerp(b[k][1], t)) for k, (p, q) in a.items()}


def source_poses(arm, name):
	rest_pose(arm)
	act = bpy.data.actions[name]
	arm.animation_data.action = act
	n = round(act.frame_range[1])
	poses = [snapshot(arm, i) for i in range(n + 1)]
	if name == "Walk_Large":
		# У Walk_Large разные крайние ключи. Сводим оба края к общей позе.
		seam = mix(poses[0], poses[-1], 0.5)
		for i in range(6):
			for j in (i, n - i):
				poses[j] = mix(poses[j], seam, 1.0 - smooth(i / 6))
	return poses


class Pose:
	"""Повороты в мировых осях относительно Т-позы. Ключи остаются локальными."""

	def __init__(self, arm):
		self.arm = arm
		self.rest = {b.name: (arm.matrix_world @ b.matrix_local).to_quaternion() for b in arm.data.bones}
		self.origin = {b.name: arm.matrix_world @ b.head_local for b in arm.data.bones}
		self.bones = arm.pose.bones

	def set(self, name, q):
		b = self.bones[name]
		parent = b.parent
		self.delta[name] = q
		prev = self.delta[parent.name] if parent else Quaternion()
		rest = self.rest[name]
		b.rotation_quaternion = rest.inverted() @ prev.inverted() @ q @ rest

	def joint(self, name):
		parent = self.bones[name].parent
		if not parent:
			return self.origin[name].copy()
		return self.pos[parent.name] + self.delta[parent.name] @ (self.origin[name] - self.origin[parent.name])

	def apply(self, src):
		self.delta = {}
		self.pos = {}
		for b in self.bones:
			loc, q = src[b.name]
			b.location = loc
			b.rotation_quaternion = q
			prev = self.delta[b.parent.name] if b.parent else Quaternion()
			rest = self.rest[b.name]
			self.delta[b.name] = prev @ rest @ q @ rest.inverted()
			self.pos[b.name] = self.joint(b.name) + prev @ rest @ (loc * self.arm.scale.x)

	def shift(self, offset):
		# Сдвиг в метрах, хотя дорожка таза записана в осях родительской кости.
		base = self.delta["root"] @ self.rest["pelvis"]
		self.bones["pelvis"].location += base.inverted() @ offset / self.arm.scale.x

	def plant(self, shift):
		# Подать вес тела за ударом и согнуть колени, не сдвигая подошвы.
		self.shift(shift)
		for side in ("l", "r"):
			thigh, calf, foot = (p + side for p in ("thigh_", "calf_", "foot_"))
			upper = self.pos[calf] - self.pos[thigh]
			lower = self.pos[foot] - self.pos[calf]
			reach = upper + lower - shift
			d = reach.length
			axis = reach.normalized()
			pole = (upper - axis * upper.dot(axis)).normalized()
			proj = (upper.length_squared + d * d - lower.length_squared) / (2 * d)
			knee = axis * proj + pole * math.sqrt(max(0, upper.length_squared - proj * proj))
			self.set(thigh, upper.rotation_difference(knee) @ self.delta[thigh])
			self.set(calf, lower.rotation_difference(reach - knee) @ self.delta[calf])
			self.set(foot, self.delta[foot])

	def clear_floor(self, log):
		# Край обруча и шипы меняют нижнюю точку при вращении. Упираем в землю
		# именно их, поворачивая кисть без переноса плеча и без отрыва стоп.
		for _ in range(3):
			z = lowest(log)
			if z >= 0.012:
				return
			q = self.delta["hand_r"]
			direction = q @ (SLANT @ SHAFT)
			axis = direction.cross(Z).normalized()
			self.set("hand_r", Quaternion(axis, (0.023 - z) / 2.5) @ q)
			bpy.context.view_layer.update()
		if lowest(log) < -0.005:
			raise ValueError("Дубина ниже уровня земли")

	def torso(self, lean, twist, roll, gaze):
		# Пояс и ступни сохраняют опору, грудь опережает бросок руки.
		chest = turn(Z, twist) @ turn(Y, roll) @ turn(X, -lean)
		for name, frac in (
			("spine_01", 0.35),
			("spine_02", 0.7),
			("spine_03", 1.0),
		):
			self.pos[name] = self.joint(name)
			self.set(name, self.delta["pelvis"].slerp(chest, frac))
		head = turn(Z, twist * 0.25) @ turn(X, -gaze)
		self.set("neck_01", chest.slerp(head, 0.5))
		self.set("head", head)

	def shoulder(self, side, lift, forward):
		# Подъём руки начинается с ключицы. Вращение самого плеча отсчитываем
		# от грудной клетки и при падении поворачиваем его вместе с ней.
		sign = 1 if side == "r" else -1
		q = self.delta["spine_03"] @ turn(Z, sign * forward) @ turn(Y, -sign * lift)
		self.set("clavicle_" + side, q)

	def arm_to(self, side, offset, pole, hand=None):
		# Решение треугольника плечо–локоть–кисть без удлинения костей.
		u, f, h = (prefix + side for prefix in ("upperarm_", "lowerarm_", "hand_"))
		upper = self.origin[f] - self.origin[u]
		fore = self.origin[h] - self.origin[f]
		d = min(offset.length, upper.length + fore.length - 0.018)
		axis = offset.normalized()
		out = (pole - axis * pole.dot(axis)).normalized()
		dist = (upper.length_squared + d * d - fore.length_squared) / (2 * d)
		elbow = axis * dist + out * math.sqrt(max(0, upper.length_squared - dist * dist))
		base = self.delta["clavicle_" + side]
		self.set(u, (base @ upper).rotation_difference(elbow) @ base)
		q = self.delta[u]
		flex = (q @ fore).rotation_difference(axis * d - elbow) @ q
		if hand is not None:
			# Пронация распределена по предплечью, запястье не выкручиваем.
			axis = (axis * d - elbow).normalized()
			twist = hand @ flex.inverted()
			if twist.w < 0:
				twist.negate()
			angle = 2 * math.atan2(Vector(twist[1:]).dot(axis), twist.w)
			flex = Quaternion(axis, angle * 0.55) @ flex
		self.set(f, flex)
		self.set(h, self.delta[f] if hand is None else hand)

	def fist(self):
		# Кисть четырёхпалая, а риг пятипалый. Две группы весов ведут один палец.
		for finger, angles in (
			("index", (27, 37, 58)),
			("middle", (18, 28, 52)),
			("ring", (71, 20, 38)),
			("pinky", (88, 20, 40)),
			("thumb", (30, 5, 25)),
		):
			for i, angle in enumerate(angles, 1):
				name = f"{finger}_{i:02d}_r"
				axis = X if finger == "thumb" else SHAFT
				rest = self.rest[name]
				self.bones[name].rotation_quaternion = rest.inverted() @ turn(axis, angle) @ rest

	def weapon(self, offset, yaw, pitch, elbow):
		# Непрерывная дуга вместо переключения направления по координате кисти.
		rot = turn(Z, -yaw) @ turn(X, pitch) @ turn(Y, -15)
		hand = rot @ basis(-Z, -X, Y).to_quaternion() @ basis(X, PALM, SHAFT).to_quaternion().inverted()
		self.arm_to("r", Vector(offset), Vector(elbow), hand @ SLANT.inverted())
		self.fist()

	def walk(self, name, t):
		breath = math.sin(t * math.tau)
		swing = self.pos["foot_l"].y - self.pos["foot_r"].y
		if name == "idle":
			swing = 0.10 * breath
			lean, spread, lift, yaw = 9 + 2 * breath, 0.0, 0.06 * breath, 52
		else:
			lean, spread, lift, yaw = (
				(22, 0.06, 0.00, 65),
				(14, 0.05, 0.03, 54),
				(18, 0.11, 0.13, 72),
				(11, 0.0, 0.19, 46),
				(12, 0.12, 0.06, 57),
			)[WALKS.index(name)]
		self.torso(lean + 2 * abs(swing), 10 * swing, 4 * swing, 6 + lean * 0.25)
		self.shoulder("r", -4, 5 * swing)
		self.shoulder("l", 0, -8 * swing)
		self.weapon(
			(1.00 + spread, 0.30 + 0.35 * swing, -0.98 + lift + 0.09 * swing),
			yaw - 7 * swing,
			-27 + swing - lift * 7,
			(1, -1, 0.33),
		)
		self.arm_to("l", Vector((-0.81, 0.38 - 0.65 * swing, -1.03)), Vector((-1, -1, 0)))

	def strike(self, variant, t):
		slant, width, peak, lean, apex, depth = BLOWS[variant]
		up = smooth(t / apex)
		down = smooth((t - apex) / (0.5 - apex))
		back = smooth((t - 0.56) / 0.44)
		load = up - down
		hit = down - back
		drive = smooth((t - apex + 0.065) / (0.54 - apex)) - back
		self.plant(
			Vector((0.07 * load - 0.06 * hit, -0.075 * load + depth * hit, -depth * drive - 0.025 * load))
		)
		self.torso(
			9 - 14 * (up - back) + (lean + 5) * drive,
			-(21 + slant / 3) * (up - back) + (46 + slant / 3) * drive,
			-6 * load + 4 * hit,
			8.25 + 7 * hit,
		)
		# На развороте локоть ведёт, тяжёлый конец отстаёт и приходит к цели на доле hit=0,5.
		raise_arm = smooth(t / (apex - 0.02))
		slam = smooth((t - apex + 0.03) / (0.53 - apex))
		high = raise_arm - slam
		low = slam - back
		offset = (
			1.0 + (width - 0.19) * high - 0.68 * low + 0.24 * math.sin(math.pi * back),
			0.30 - 0.51 * high + 0.90 * low + 0.63 * math.sin(math.pi * slam),
			-0.98 + 2.11 * high + (0.22 + 0.07 * math.cos(variant * 2)) * low + 0.38 * math.sin(math.pi * slam),
		)
		self.shoulder("r", -4 + 21 * high + 4 * low, -6 * high + 14 * low)
		self.shoulder("l", 6 * load, 11 * load - 4 * hit)
		self.weapon(
			offset,
			52 * (1 - up + back) + slant * load - (12 + slant * 0.43) * hit,
			-27 + (peak + 27) * load - 4 * hit + 3 * math.sin(math.pi * back),
			(1 - 0.35 * (up - back), -1, 0.33 + 0.72 * hit),
		)
		self.arm_to(
			"l",
			Vector(
				(
					-0.81 - 0.12 * hit,
					0.38 + (0.46 + width * 0.6) * load - 0.91 * hit,
					-1.03 + 0.7 * load + 0.16 * hit,
				)
			),
			Vector((-1, -1, 0)),
		)

	def fall(self, variant, t):
		# После удара о землю даём тяжёлому животу и ногам лечь. У исходных
		# падений на этом теле опорой оставались один шлем или пятка.
		land = smooth((t - 0.05) / (0.33 if variant == 1 else 0.42))
		settle = smooth((t - 0.30) / (0.36 if variant != 1 else 0.30))
		for name, angles in LANDING.items():
			x, y, z = angles[variant]
			rot = turn(Z, z) @ turn(Y, y) @ turn(X, x)
			self.set(name, self.delta[name].slerp(rot, settle))
		self.shoulder("r", -4, 6 * land)
		self.shoulder("l", 0, 8 * land)
		free = ((-1.19, 0.58, -0.44), (-1.27, 0.60, -0.34), (-0.24, 1.32, -0.28))[variant]
		left = Vector((-0.81, 0.38, -1.03)).lerp(Vector(free), land)
		pole = Vector((-1, -1, 0)).lerp(
			Vector(((-0.5, -1, -0.15), (-0.4, -1, -0.12), (1, 0, 0.15))[variant]), land
		)
		if variant == 2:
			# На боку ведём локоть под кистью, не пересекая ось вытянутой руки.
			pole.z -= 0.70 * math.sin(math.pi * land)
		self.arm_to("l", left, pole)
		offset = Vector((1.0, 0.30, -0.98)).lerp(
			Vector(((1.32, -0.23, -0.40), (1.31, 0.42, -0.21), (0.30, -1.33, -0.34))[variant]), land
		)
		if variant == 2:
			offset.x += 0.19 * math.sin(math.pi * min(t / 0.23, 1.0)) + 0.44 * math.sin(math.pi * land)
		yaw = (91, 79, 161)[variant]
		self.weapon(offset, 52 + (yaw - 52) * land, -27 + 26 * land, (0.5, -1, 0.33 - 0.42 * land))


# Повороты костей при укладке на живот, спину и левый бок. Углы XYZ в градусах.
LANDING = {
	"pelvis": ((-85, -7, 5), (96, 7, 9), (95, -59, -84)),
	"spine_01": ((-105, -7, 12), (97, 6, 9), (96, -47, -81)),
	"spine_02": ((-111, -6, 14), (90, 2, 9), (103, -33, -80)),
	"spine_03": ((-115, -5, 15), (82, -4, 8), (96, -20, -83)),
	"neck_01": ((-135, 5, 4), (125, -13, 11), (141, -30, -95)),
	"head": ((-119, 33, -7), (119, -26, 10), (126, -36, -107)),
	"thigh_l": ((-48, 0, -12), (94, -43, 31), (83, -76, -42)),
	"calf_l": ((-58, 12, -11), (90, -54, 32), (-47, -88, -6)),
	"foot_l": ((-151, 29, -9), (60, 5, 37), (-98, -88, -2)),
	"ball_l": ((-132, 29, -9), (62, 5, 37), (-79, -88, -6)),
	"thigh_r": ((-52, 4, 8), (102, -7, -26), (112, -116, -49)),
	"calf_r": ((-60, -12, 11), (52, 22, -8), (-57, -19, 13)),
	"foot_r": ((-146, -40, 17), (58, 25, -32), (-85, -62, 19)),
	"ball_r": ((-134, -40, 17), (60, 25, -32), (-75, -62, 19)),
}


def lowest(obj):
	ev = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
	verts = ev.data.vertices
	co = np.empty(3 * len(verts), dtype=np.float32)
	verts.foreach_get("co", co)
	row = ev.matrix_world[2]
	return float((co.reshape((-1, 3)) @ np.array(row[:3])).min()) + row[3]


def bake(arm, body, log, rig, name, poses, move):
	ad = arm.animation_data
	act = bpy.data.actions.new(name)
	ad.action = act
	act.use_fake_user = True
	previous = {}
	for frame, src in enumerate(poses):
		rig.apply(src)
		move(frame / (len(poses) - 1))
		bpy.context.view_layer.update()
		# Опора по подошве, а у лежащего огра — по самой нижней точке тела.
		rig.shift(Z * (0.004 - lowest(body)))
		bpy.context.view_layer.update()
		rig.clear_floor(log)
		for shoulder in ("upperarm_l", "upperarm_r"):
			if abs(rig.bones[shoulder].rotation_quaternion.w) < math.cos(math.radians(70) / 2):
				raise ValueError(f"{name}, кадр {frame}: вывернуто плечо {shoulder}")
		if "hand_r" in previous:
			dot = abs(previous["hand_r"].dot(rig.bones["hand_r"].rotation_quaternion))
			if dot < math.cos(math.radians(55) / 2):
				raise ValueError(f"{name}, кадр {frame}: скачок поворота кисти")
		for b in rig.bones:
			if b.name in previous and previous[b.name].dot(b.rotation_quaternion) < 0:
				b.rotation_quaternion.negate()
			previous[b.name] = b.rotation_quaternion.copy()
			b.keyframe_insert("rotation_quaternion", frame=frame)
			b.keyframe_insert("location", frame=frame)
	ad.action = None
	print("ПОЗА", name, len(poses))


def animate(arm, body, log):
	rig = Pose(arm)
	ad = arm.animation_data
	for track in list(ad.nla_tracks):
		ad.nla_tracks.remove(track)
	originals = list(bpy.data.actions)
	base = source_poses(arm, "GS_Idle")[0]
	bake(arm, body, log, rig, "idle", [base] * 97, lambda t: rig.walk("idle", t))
	for i, name in enumerate(WALKS):
		bake(
			arm,
			body,
			log,
			rig,
			"walk" + (str(i + 1) if i else ""),
			source_poses(arm, name),
			lambda t, name=name: rig.walk(name, t),
		)
	for i in range(len(BLOWS)):
		bake(
			arm,
			body,
			log,
			rig,
			"attack" + (str(i + 1) if i else ""),
			[base] * 35,
			lambda t, i=i: rig.strike(i, t),
		)
	for i, name in enumerate(FALLS):
		bake(
			arm,
			body,
			log,
			rig,
			"death" + (str(i + 1) if i else ""),
			source_poses(arm, name),
			lambda t, i=i: rig.fall(i, t),
		)
	for act in originals:
		if act.name == "OverhandThrow":
			act.name = "throw"
			act.use_fake_user = True
		else:
			bpy.data.actions.remove(act)


def _stand_for_game(arm, body):
	"""Перёд в +Y, макушка на росте из Defs. Иначе в Godot он смотрит назад и ниже полоски."""
	rest_pose(arm)
	bpy.context.view_layer.update()
	deps = bpy.context.evaluated_depsgraph_get()
	ev = body.evaluated_get(deps)
	me = ev.to_mesh()
	zs = [(ev.matrix_world @ v.co).z for v in me.vertices]
	ev.to_mesh_clear()
	height = max(zs) - min(zs)
	low = min(zs)
	k = 3.9 / height
	arm.scale = (k, k, k)
	arm.location.z = -low * k
	# Поворот самой арматуры glTF не сохраняет. Крутим пустого родителя: перёд был −Y.
	turn = bpy.data.objects.new("facing", None)
	bpy.context.scene.collection.objects.link(turn)
	arm.parent = turn
	turn.rotation_euler = (0.0, 0.0, math.pi)
	print(f"РОСТ {height:.2f} → 3.90, низ был {low:.3f}")
	return turn


reset()
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=SRC)
arm = next(o for o in scene.objects if o.type == "ARMATURE")
body = next(o for o in scene.objects if o.type == "MESH" and o.parent == arm)
bake_colors(body)
root = _stand_for_game(arm, body)
bpy.context.view_layer.update()
log = hang_log(arm)
animate(arm, body, log)
rest_pose(arm)
export(NAME, root)
