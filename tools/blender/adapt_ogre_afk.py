"""Огр afk: цвет вершин и бревно в правой руке.

Исходник — риг afk после починки растяжения (меш тот же, дубины в нём не было:
картинка заказывалась с пустыми руками). Бревно старого огра висит на правой
кисти толстым концом вниз и чуть назад: одной руки довольно, тяжесть читается
тем, что комель почти достаёт до земли.

tools/blender.sh adapt_ogre_afk.py
"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_ogre import ogre_log  # noqa: E402
from kit import MAT, export, reset, tris  # noqa: E402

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
			col_attr.data[li].color = (_lin(float(arr[y, x, 0])), _lin(float(arr[y, x, 1])), _lin(float(arr[y, x, 2])), 1.0)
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


def hang_log(arm):
	"""Толстый конец вниз и чуть за спину. Хват — тонкий конец, в кулаке."""
	log = ogre_log()
	log.name = "log"
	hb = arm.data.bones["hand_r"]
	# В покое кисть смотрит вбок. Мир: Z вверх, спина в +Y.
	heavy = Vector((0.0, 0.28, -1.0)).normalized()
	bone = hb.matrix_local.to_3x3()
	shaft = (bone.inverted() @ heavy).normalized()
	fingers = Vector((0.0, 1.0, 0.0))
	side = shaft.cross(fingers)
	if side.length < 1e-4:
		side = shaft.cross(Vector((1.0, 0.0, 0.0)))
	side.normalize()
	up = side.cross(shaft).normalized()
	# Ствол бревна вдоль +Y объекта. Несколько сантиметров в ладонь, не в запястье.
	rot = Matrix((side, shaft, up)).transposed().to_4x4()
	corr = Matrix.Translation(Vector((0.0, 0.06, 0.0))) @ rot
	vg = log.vertex_groups.new(name="hand_r")
	vg.add(list(range(len(log.data.vertices))), 1.0, "REPLACE")
	log.parent = arm
	log.matrix_basis = hb.matrix_local @ corr
	mod = log.modifiers.new("Armature", "ARMATURE")
	mod.object = arm
	return log, shaft


# Длина до тяжёлого конца. Мир Blender: Z вверх, спина +Y, право модели −X.
LOG_LEN = 2.05
DRAGS = ("GS_Idle", "GS_Walk", "Mutant_Walk", "Walk_Carry", "Walk_Large")
OVERHEAD = ("Club_Combo", "Axe_Downward", "GS_Downward")
LEFT_ARM = ("clavicle_l", "upperarm_l", "lowerarm_l", "hand_l")


def drag_for(hand):
	"""Комель у земли справа и чуть сзади, не в пузе и не в полу."""
	drop = min(max(hand.z - 0.12, 0.35), LOG_LEN * 0.92)
	side = math.sqrt(max(LOG_LEN * LOG_LEN - drop * drop, 0.04))
	# Кисть перед животом — уводим комель далеко вправо. Уже сбоку — только чуть наружу.
	reach = 0.55 if hand.x > -0.75 else 0.28
	out = Vector((min(hand.x, -0.9) - reach - hand.x, 0.42, 0.0))
	if out.length < 1e-4:
		out = Vector((-1.0, 0.3, 0.0))
	return (out.normalized() * side + Vector((0.0, 0.0, -drop))).normalized()


def _away(hand, desired):
	"""Не целиться древком в собственный хребет."""
	to_body = Vector((-hand.x, -hand.y, 0.0))
	if to_body.length < 0.25:
		return desired
	to_body.normalize()
	into = desired.dot(to_body)
	if into <= 0.05:
		return desired
	out = desired - to_body * (into - 0.05)
	if out.length < 1e-4:
		return drag_for(hand)
	return out.normalized()


def _aim(pb, shaft, desired, prev_q):
	"""Довернуть кисть, чтобы ствол бревна смотрел в desired. Хват остаётся на месте."""
	current = (pb.matrix.to_3x3() @ shaft).normalized()
	turn = current.rotation_difference(desired.normalized())
	M = pb.matrix.copy()
	rot = turn.to_matrix() @ M.to_3x3()
	pb.matrix = Matrix.LocRotScale(M.translation, rot.to_quaternion(), M.to_scale())
	bpy.context.view_layer.update()
	if prev_q is not None and pb.rotation_quaternion.dot(prev_q) < 0.0:
		pb.rotation_quaternion = -pb.rotation_quaternion
	return pb.rotation_quaternion.copy()


def _widen_shoulders(arm, frame, bases):
	"""GS_Idle сжимает и роняет правое плечо. Разводим плечи и поднимаем правое."""
	ul = arm.pose.bones["upperarm_l"]
	ur = arm.pose.bones["upperarm_r"]
	cr = arm.pose.bones["clavicle_r"]
	loc_l, loc_r, quat_r = bases[frame]
	ul.location = loc_l
	ur.location = loc_r
	ul.location.y += 0.16
	ur.location.y += 0.16
	lift = Quaternion((1.0, 0.0, 0.0), math.radians(42.0))
	back = Quaternion((0.0, 0.0, 1.0), math.radians(-16.0))
	cr.rotation_quaternion = quat_r @ lift @ back
	ul.keyframe_insert("location", frame=frame)
	ur.keyframe_insert("location", frame=frame)
	cr.keyframe_insert("rotation_quaternion", frame=frame)


def _remember_shoulders(arm, start, end):
	scene = bpy.context.scene
	bases = {}
	for frame in range(start, end + 1):
		scene.frame_set(frame)
		bases[frame] = (
			arm.pose.bones["upperarm_l"].location.copy(),
			arm.pose.bones["upperarm_r"].location.copy(),
			arm.pose.bones["clavicle_r"].rotation_quaternion.copy(),
		)
	return bases


def _overhead(hand, _vel):
	"""Пока кисть сзади или над головой — комель за затылком. Когда кисть вышла вперёд — удар вниз."""
	if hand.y < -0.2:
		return Vector((-0.1, -0.78, -0.72)).normalized()
	if hand.y > 0.05 or hand.z > 2.55:
		return Vector((-0.18, 0.7, 0.78)).normalized()
	return Vector((-0.15, -0.25, -0.95)).normalized()


def _flop(hand):
	"""Падение: бревно к земле, без проворота вокруг кисти."""
	if hand.z < 0.55:
		side = 1.0 if hand.x >= 0.0 else -1.0
		return Vector((side * 0.9, 0.15, -0.25)).normalized()
	side = 0.2 if hand.x > 0.0 else -0.2
	return Vector((side, 0.0, -1.0)).normalized()


def _snap_quats(arm, bones, start, end):
	scene = bpy.context.scene
	out = {}
	for frame in range(start, end + 1):
		scene.frame_set(frame)
		out[frame] = tuple(arm.pose.bones[b].rotation_quaternion.copy() for b in bones)
	return out


def _level_bone(pb, snap_quat, frame, back_limit, lift):
	pb.rotation_quaternion = snap_quat
	bpy.context.view_layer.update()
	M = pb.matrix.copy()
	up = (M.to_3x3() @ Vector((0.0, 1.0, 0.0))).normalized()
	if up.y > back_limit:
		target = Vector((up.x * 0.3, back_limit, max(up.z, lift))).normalized()
		turn = up.rotation_difference(target)
		rot = turn.to_matrix() @ M.to_3x3()
		pb.matrix = Matrix.LocRotScale(M.translation, rot.to_quaternion(), M.to_scale())
		bpy.context.view_layer.update()
	pb.keyframe_insert("rotation_quaternion", frame=frame)


def _level_head(arm, snaps, frame):
	"""Сначала шея, потом голова: GS_Walk запрокидывает лицо назад."""
	_level_bone(arm.pose.bones["neck_01"], snaps[frame][1], frame, 0.05, 0.45)
	_level_bone(arm.pose.bones["head"], snaps[frame][0], frame, -0.12, 0.5)


def _calm_left_arm(arm, snaps, ref, frame):
	"""Левая рука двуручного захвата уходит через грудь и выворачивает локоть."""
	bones = [arm.pose.bones[b] for b in LEFT_ARM]
	for pb, quat in zip(bones, snaps[frame]):
		pb.rotation_quaternion = quat
	bpy.context.view_layer.update()
	hx = (arm.matrix_world @ arm.pose.bones["hand_l"].head).x
	fore = arm.matrix_world @ arm.pose.bones["hand_l"].head - (arm.matrix_world @ arm.pose.bones["lowerarm_l"].head)
	fore_z = fore.normalized().z if fore.length > 1e-4 else 0.0
	t = 0.0
	if hx < 0.16:
		t = max(t, min(1.0, (0.16 - hx) / 0.4))
	if fore_z > 0.05:
		t = max(t, min(1.0, (fore_z - 0.05) / 0.45))
	blend = 1.0 if t > 0.82 else t
	for pb, quat, calm in zip(bones, snaps[frame], snaps[ref]):
		pb.rotation_quaternion = quat.slerp(calm, blend)
		pb.keyframe_insert("rotation_quaternion", frame=frame)


def _walk_reference(arm, snaps, start, end):
	"""Кадр, где левая кисть ещё слева и предплечье не торчит вверх."""
	scene = bpy.context.scene
	best = start
	best_x = -99.0
	for frame in range(start, end + 1):
		scene.frame_set(frame)
		for pb, quat in zip((arm.pose.bones[b] for b in LEFT_ARM), snaps[frame]):
			pb.rotation_quaternion = quat
		bpy.context.view_layer.update()
		hand = arm.matrix_world @ arm.pose.bones["hand_l"].head
		elbow = arm.matrix_world @ arm.pose.bones["lowerarm_l"].head
		fore = hand - elbow
		if fore.length > 1e-4 and fore.normalized().z < 0.05 and hand.x > best_x:
			best_x = hand.x
			best = frame
	return best


def _drop_clip(arm, name):
	ad = arm.animation_data
	for track in list(ad.nla_tracks):
		acts = [s.action for s in track.strips if s.action]
		if track.name == name or any(a.name == name for a in acts):
			ad.nla_tracks.remove(track)
	act = bpy.data.actions.get(name)
	if act is not None:
		bpy.data.actions.remove(act)
	print("УБРАН КЛИП", name)


def _drive(arm, name, shaft, desired_fn, head=None, left=None, left_ref=None, shoulders=None):
	ad = arm.animation_data
	ad.action = bpy.data.actions[name]
	scene = bpy.context.scene
	act = ad.action
	start = int(round(act.frame_range[0]))
	end = int(round(act.frame_range[1]))
	hand = arm.pose.bones["hand_r"]
	prev_h = None
	prev_q = None
	smooth = None
	for frame in range(start, end + 1):
		scene.frame_set(frame)
		if shoulders is not None:
			_widen_shoulders(arm, frame, shoulders)
			bpy.context.view_layer.update()
		h = arm.matrix_world @ hand.head
		vel = (h - prev_h) if prev_h is not None else Vector((0.0, 0.0, 0.0))
		desired = desired_fn(h, vel)
		if name not in OVERHEAD:
			desired = _away(h, desired)
		if smooth is None:
			smooth = desired
		else:
			keep = 0.18 if name in OVERHEAD else 0.3
			smooth = (smooth * keep + desired * (1.0 - keep)).normalized()
		prev_q = _aim(hand, shaft, smooth, prev_q)
		hand.keyframe_insert("rotation_quaternion", frame=frame)
		if head is not None:
			_level_head(arm, head, frame)
		if left is not None:
			_calm_left_arm(arm, left, left_ref, frame)
		prev_h = h.copy()
	print("ПОЗА %s кадры %d..%d" % (name, start, end))


def correct_poses(arm, shaft):
	"""Походки волокут бревно. Удары идут дугой сверху, а не апперкотом."""
	ad = arm.animation_data
	for track in ad.nla_tracks:
		track.mute = True
	for name in DRAGS:
		ad.action = bpy.data.actions[name]
		act = ad.action
		start = int(round(act.frame_range[0]))
		end = int(round(act.frame_range[1]))
		shoulders = _remember_shoulders(arm, start, end) if name == "GS_Idle" else None
		head = left = left_ref = None
		if name == "GS_Walk":
			head = _snap_quats(arm, ("head", "neck_01"), start, end)
			left = _snap_quats(arm, LEFT_ARM, start, end)
			left_ref = _walk_reference(arm, left, start, end)
			print("GS_Walk левая рука держится кадра %d" % left_ref)
		_drive(arm, name, shaft, lambda h, _v: drag_for(h), head, left, left_ref, shoulders)
	for name in OVERHEAD:
		_drive(arm, name, shaft, _overhead)
	_drive(arm, "Death_Left", shaft, lambda h, _v: _flop(h))
	_drop_clip(arm, "Shoulder_Throw")


reset()
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=SRC)
arm = next(o for o in scene.objects if o.type == "ARMATURE")
body = next(o for o in scene.objects if o.type == "MESH" and o.parent == arm)
rest_pose(arm)
bake_colors(body)
log, shaft = hang_log(arm)
correct_poses(arm, shaft)
bpy.context.view_layer.update()
print("ТРЕУГОЛЬНИКИ тело %d, бревно %d" % (tris(body), tris(log)))

# Игра ищет idle/walk/attack/death. Лишние номера она берёт сама: walk2, attack2, death2.
# Удар режется вокруг опускания дубины, чтобы середина клипа совпала с hit = 0.5.
STRIKES = ("Club_Combo", "Axe_Downward", "GS_Downward", "Heavy_Swing")
RENAMES = (
	("GS_Idle", "idle"),
	("Mutant_Walk", "walk"),
	("Walk_Large", "walk2"),
	("Orc_Walk", "walk3"),
	("GS_Walk", "walk4"),
	("Walk_Carry", "walk5"),
	("Death_Forward", "death"),
	("Death_Backward", "death2"),
	("Death_Left", "death3"),
	("OverhandThrow", "throw"),
)


def _rename(old, new):
	act = bpy.data.actions.get(old)
	if act is None:
		print("НЕТ КЛИПА", old)
		return
	act.name = new


def _fit_strike(arm, src, dst):
	"""Окно вокруг удара: замах и добивание одной длины, опускание ровно посередине."""
	ad = arm.animation_data
	ad.action = bpy.data.actions[src]
	act = ad.action
	scene = bpy.context.scene
	start = int(round(act.frame_range[0]))
	end = int(round(act.frame_range[1]))
	hand = arm.pose.bones["hand_r"]
	best = start
	best_y = 1e9
	hands = {}
	for frame in range(start, end + 1):
		scene.frame_set(frame)
		bpy.context.view_layer.update()
		h = arm.matrix_world @ hand.head
		hands[frame] = h.copy()
		# Вперёд — это −Y. Самая дальняя кисть впереди и есть удар.
		if h.y < best_y:
			best_y = h.y
			best = frame
	# От удара назад до верха замаха, и ещё до кадра, где кисть только ушла назад.
	# Иначе клип начинается уже с дубиной за головой, и она появляется там.
	behind = None
	for frame in range(best - 1, start - 1, -1):
		h = hands[frame]
		if h.y > 0.15 and h.z > 2.0:
			behind = frame
			break
	lead = max(start, best - 18)
	if behind is not None:
		lead = behind
		for frame in range(behind, start - 1, -1):
			if hands[frame].y < 0.0:
				lead = frame
				break
	span = max(best - lead, 10)
	f0 = best - span
	f1 = best + span
	made = bpy.data.actions.new(dst)
	bones = list(arm.pose.bones)
	prev = [None] * len(bones)
	out = 1
	for frame in range(f0, f1 + 1):
		ad.action = bpy.data.actions[src]
		scene.frame_set(min(max(frame, start), end))
		bpy.context.view_layer.update()
		snap = [(pb.rotation_quaternion.copy(), pb.location.copy()) for pb in bones]
		ad.action = made
		for i, pb in enumerate(bones):
			quat, loc = snap[i]
			if prev[i] is not None and quat.dot(prev[i]) < 0.0:
				quat.negate()
			prev[i] = quat.copy()
			pb.rotation_mode = "QUATERNION"
			pb.rotation_quaternion = quat
			pb.location = loc
			pb.keyframe_insert("rotation_quaternion", frame=out)
			pb.keyframe_insert("location", frame=out)
		out += 1
	_drop_clip(arm, src)
	frac = span / max(f1 - f0, 1)
	print("УДАР %s ← %s кадры %d..%d удар %d доля %.2f" % (dst, src, f0, f1, best, frac))


def _fit_strikes(arm):
	for i, src in enumerate(STRIKES):
		_fit_strike(arm, src, "attack" if i == 0 else "attack%d" % (i + 1))
	for old, new in RENAMES:
		_rename(old, new)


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
	print("РОСТ %.2f → 3.90, низ был %.3f" % (height, low))
	return turn


_fit_strikes(arm)
root = _stand_for_game(arm, body)
print("КЛИПЫ", sorted(a.name for a in bpy.data.actions))
export(NAME, root)
print("АДАПТАЦИЯ ГОТОВА")
