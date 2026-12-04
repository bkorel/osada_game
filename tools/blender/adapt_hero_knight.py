"""Рыцарь в партии: тело afk, щит и меч отдельными мешами.

tools/blender.sh adapt_hero_knight.py <тело.afk.glb> <knight_with_gear.glb> [poses]

Экран выбора остаётся на hero_meshy. Здесь собирается hero_knight:
синий плюмаж и лист уже на теле, щит на спине, меч на бедре и второй
экземпляр того же меча в правой руке. Игра сама прячет поясной меч на время
удара (узлы sword_belt / sword_hand). Рост — до плюмажа, из таблицы моделей.
"""

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import MAT, METAL, export, preview, tris  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
BODY_SRC = os.path.abspath(ARGS[0])
GEAR_SRC = os.path.abspath(ARGS[1])
NAME = "hero_knight"
# Гребень hero_meshy около 2,02 м. В партии рыцарь выше: 2,25 м до плюмажа.
CREST = 2.25
# Урон меча на 0,14 с из ролика 0,36 с. Кирка — кадр 17 из 32.
SWORD_HIT = 0.14 / 0.36
WORK_HIT = 17.0 / 32.0

# Несколько разных ударов с рига, не один. Доля — куда должен попасть замах.
CLIPS = (
	("Idle_A", "idle", None),
	("Walk", "walk", None),
	("Walk_Large", "walk2", None),
	("Run", "run", None),
	("Sword_Regular_A", "attack", SWORD_HIT),
	("Sword_Regular_B", "attack2", SWORD_HIT),
	("Sword_Attack", "attack3", SWORD_HIT),
	("Sword_Thrust", "attack4", SWORD_HIT),
	("Sword_Regular_C", "attack5", SWORD_HIT),
	("Bow_Draw", "shoot", None),
	("Chop_Tree", "work", WORK_HIT),
	("Death_Backward", "death", None),
	("Death_Forward", "death2", None),
	("Death_Left", "death3", None),
)

def all_fcurves(act):
	out = []
	for layer in getattr(act, "layers", []) or []:
		for strip in getattr(layer, "strips", []) or []:
			bags = getattr(strip, "channelbags", None)
			if bags:
				for bag in bags:
					out.extend(bag.fcurves)
			elif hasattr(strip, "channelbag"):
				for slot in getattr(act, "slots", []) or []:
					bag = strip.channelbag(slot)
					if bag:
						out.extend(bag.fcurves)
	return out


def rest_pose(arm):
	ad = arm.animation_data
	if ad:
		ad.action = None
		for track in ad.nla_tracks:
			track.mute = True
	view = bpy.context.view_layer
	view.objects.active = arm
	if bpy.context.mode != "OBJECT":
		bpy.ops.object.mode_set(mode="OBJECT")
	bpy.ops.object.mode_set(mode="POSE")
	bpy.ops.pose.select_all(action="SELECT")
	bpy.ops.pose.transforms_clear()
	bpy.ops.object.mode_set(mode="OBJECT")
	scene.frame_set(0)
	view.update()


def strike_frame(arm, act):
	"""Кадр, где правая кисть дальше всего вперёд. Вперёд до разворота — это −Y."""
	ad = arm.animation_data
	ad.action = act
	for track in ad.nla_tracks:
		track.mute = True
	hand = arm.pose.bones["hand_r"]
	start = int(round(act.frame_range[0]))
	end = int(round(act.frame_range[1]))
	best_y = 1e9
	frames = []
	for frame in range(start, end + 1):
		scene.frame_set(frame)
		bpy.context.view_layer.update()
		y = (arm.matrix_world @ hand.head).y
		frames.append(y)
		if y < best_y:
			best_y = y
	# Середина плато: удар часто держится несколько кадров.
	near = [i for i, y in enumerate(frames) if y < best_y + 0.03]
	mid = near[len(near) // 2]
	rest_pose(arm)
	return start + mid


def crop_action(act, start, end):
	for fc in all_fcurves(act):
		kps = fc.keyframe_points
		if len(kps) == 0:
			continue
		v_lo, v_hi = fc.evaluate(start), fc.evaluate(end)
		for i in range(len(kps) - 1, -1, -1):
			x = kps[i].co.x
			if x < start - 0.05 or x > end + 0.05:
				kps.remove(kps[i])
		fc.keyframe_points.insert(start, v_lo)
		fc.keyframe_points.insert(end, v_hi)
		for kp in fc.keyframe_points:
			kp.co.x -= start
			kp.handle_left.x -= start
			kp.handle_right.x -= start
		fc.update()


def window_for_hit(act, hit, fraction):
	"""Обрезать клип так, чтобы кадр удара пришёлся на долю fraction."""
	start = float(act.frame_range[0])
	end = float(act.frame_range[1])
	before = max(hit - start, 1.0)
	after = max(end - hit, 1.0)
	need_after = before * (1.0 - fraction) / fraction
	need_before = after * fraction / (1.0 - fraction)
	if after > need_after:
		new_start = hit - before
		new_end = hit + need_after
	else:
		new_start = hit - need_before
		new_end = hit + after
	new_start = max(start, new_start)
	new_end = min(end, new_end)
	if new_end - new_start < 8.0:
		mid_need = 8.0
		new_start = max(start, min(hit - fraction * mid_need, new_start))
		new_end = min(end, max(hit + (1.0 - fraction) * mid_need, new_end))
	return new_start, new_end


def kill_drift(act):
	"""Убрать чистый сдвиг таза по горизонтали: клип остаётся на месте."""
	for fc in all_fcurves(act):
		if not fc.data_path.endswith("location") or "pelvis" not in fc.data_path:
			continue
		if fc.array_index == 2:
			continue
		kps = fc.keyframe_points
		if len(kps) < 2:
			continue
		y0, y1 = kps[0].co.y, kps[-1].co.y
		if abs(y1 - y0) < 0.015:
			continue
		x0, x1 = kps[0].co.x, kps[-1].co.x
		span = x1 - x0
		if abs(span) < 1e-6:
			continue
		for kp in kps:
			t = (kp.co.x - x0) / span
			shift = (y1 - y0) * t
			kp.co.y -= shift
			kp.handle_left.y -= shift
			kp.handle_right.y -= shift
		fc.update()


def rename_color(me):
	attr = me.color_attributes.get("Col") or me.color_attributes.get("Color")
	if attr is None:
		return
	if attr.name != "Col":
		attr.name = "Col"
	me.color_attributes.active_color = attr


def use_game_mats(me):
	rename_color(me)
	for i, mat in enumerate(list(me.materials)):
		if mat is not None and "metal" in mat.name:
			me.materials[i] = METAL()
		else:
			me.materials[i] = MAT()


def skin(ob, arm, bone):
	me = ob.data
	ob.vertex_groups.clear()
	group = ob.vertex_groups.new(name=bone)
	group.add(list(range(len(me.vertices))), 1.0, "REPLACE")
	ob.parent = arm
	ob.matrix_parent_inverse = Matrix.Identity(4)
	mod = ob.modifiers.new("Armature", "ARMATURE")
	mod.object = arm
	return ob


def sword_mesh_from(src, scale):
	"""Рукоять в нуле, клинок вдоль −Z. Тот же меш, что висел в файле снаряжения."""
	me = src.data.copy()
	me.transform(src.matrix_world)
	tip_i = min(range(len(me.vertices)), key=lambda i: me.vertices[i].co.z)
	pom_i = max(range(len(me.vertices)), key=lambda i: me.vertices[i].co.z)
	pom = me.vertices[pom_i].co.copy()
	tip = me.vertices[tip_i].co.copy()
	grip = pom.lerp(tip, 0.11)
	blade = (tip - grip).normalized()
	rot = blade.rotation_difference(Vector((0.0, 0.0, -1.0))).to_matrix().to_4x4()
	me.transform(rot @ Matrix.Translation(-grip))
	guard = None
	best = -1.0
	for v in me.vertices:
		if v.co.z < -0.18 or v.co.z > 0.04:
			continue
		flat = v.co.x * v.co.x + v.co.y * v.co.y
		if flat > best:
			best = flat
			guard = v.co.copy()
	if guard is not None and best > 1e-8:
		ang = math.atan2(guard.y, guard.x)
		me.transform(Matrix.Rotation(-ang, 4, "Z"))
	me.transform(Matrix.Scale(scale, 4))
	use_game_mats(me)
	length = max((-v.co.z) for v in me.vertices)
	print("МЕЧ: длина %.2f м, треугольников %d" % (length, tris_mesh(me)))
	return me, length


def tris_mesh(me):
	return sum(len(p.vertices) - 2 for p in me.polygons)


def warmth_of(me, sign):
	attr = me.color_attributes.get("Col") or me.color_attributes.get("Color")
	if attr is None:
		return 0.0
	colors = {}
	for poly in me.polygons:
		for li in poly.loop_indices:
			vi = me.loops[li].vertex_index
			if vi not in colors:
				colors[vi] = attr.data[li].color
	picked = sorted(me.vertices, key=lambda v: sign * v.co.y, reverse=True)[:24]
	acc = 0.0
	n = 0
	for v in picked:
		c = colors.get(v.index)
		if c is None:
			continue
		acc += float(c[0]) + float(c[1]) - float(c[2])
		n += 1
	return acc / n if n else 0.0


def point_sword(arm, me, bone_name, world_dir, at):
	"""Клинок (локальный −Z) смотрит в world_dir. У кисти рукоять в кости, у бедра — в at."""
	bone = arm.data.bones[bone_name]
	ob = bpy.data.objects.new("sword_tmp", me)
	scene.collection.objects.link(ob)
	skin(ob, arm, bone_name)
	if bone_name == "hand_r":
		local_dir = bone.matrix_local.to_3x3().inverted() @ world_dir.normalized()
		corr = Vector((0.0, 0.0, -1.0)).rotation_difference(local_dir).to_matrix().to_4x4()
		ob.matrix_basis = bone.matrix_local @ corr
	else:
		corr = Vector((0.0, 0.0, -1.0)).rotation_difference(world_dir.normalized()).to_matrix().to_4x4()
		ob.matrix_basis = Matrix.Translation(at) @ corr
	return ob


def tip_world(ob, tip_index):
	dg = bpy.context.evaluated_depsgraph_get()
	ev = ob.evaluated_get(dg)
	shaped = ev.to_mesh()
	co = ev.matrix_world @ shaped.vertices[tip_index].co
	ev.to_mesh_clear()
	return co


def choose_hand_sword(arm, me, hit_act, hit_frame):
	"""Перебрать оси кисти и оставить ту, где на ударе клинок смотрит вперёд."""
	bone = arm.data.bones["hand_r"]
	axes = []
	rot = bone.matrix_local.to_3x3()
	for i in range(3):
		axis = rot.col[i].normalized()
		axes.append(axis)
		axes.append(-axis)
	tip_index = min(range(len(me.vertices)), key=lambda i: me.vertices[i].co.z)
	best = None
	best_ob = None
	ad = arm.animation_data
	for axis in axes:
		ob = point_sword(arm, me, "hand_r", axis, None)
		ad.action = hit_act
		for track in ad.nla_tracks:
			track.mute = True
		scene.frame_set(int(round(hit_frame)))
		bpy.context.view_layer.update()
		tip = tip_world(ob, tip_index)
		# До разворота лица в +Y вперёд — меньший Y.
		score = -tip.y
		print("ОСЬ МЕЧА score %.2f кончик (%.2f %.2f %.2f)" % (score, tip.x, tip.y, tip.z))
		if best is None or score > best[0]:
			if best_ob is not None:
				bpy.data.objects.remove(best_ob, do_unlink=True)
			best = (score, axis)
			best_ob = ob
		else:
			bpy.data.objects.remove(ob, do_unlink=True)
	rest_pose(arm)
	best_ob.name = "sword_hand"
	print("МЕЧ В РУКЕ: ось", tuple(round(float(c), 2) for c in best[1]))
	return best_ob


def belt_sword(arm, body, me, length):
	"""Меч на кости pelvis, снаружи правого бедра.

	До разворота лица право модели — это −X. Кадр сбоку (yaw=90) смотрит
	как раз на этот бок после поворота в +Y. Клинок вдоль ноги, на пару
	сантиметров снаружи икры, плоскостью к камере, не за голенью.
	"""
	pelvis = arm.data.bones["pelvis"].head_local
	groups = {g.name: g.index for g in body.vertex_groups}
	leg = [groups[n] for n in ("thigh_r", "calf_r") if n in groups]
	pts = []
	for v in body.data.vertices:
		weight = 0.0
		for g in v.groups:
			if g.group in leg:
				weight = max(weight, g.weight)
		if weight > 0.45 and v.co.z > 0.2:
			pts.append(v.co.copy())
	outer_x = min(p.x for p in pts)
	thigh = [p for p in pts if p.z > pelvis.z - 0.45 and p.x < outer_x + 0.06]
	if not thigh:
		thigh = pts
	side_y = sum(p.y for p in thigh) / len(thigh)
	# Снаружи бедра и чуть впереди оси ноги: −Y до разворота — это грудь.
	grip = Vector((outer_x - 0.06, side_y - 0.04, pelvis.z + 0.05))
	aim = Vector((outer_x - 0.09, side_y - 0.02, 0.14))
	blade = aim - grip
	if blade.length < 0.2:
		blade = Vector((-0.04, 0.0, -1.0))
	blade.normalize()
	# Плоскость клинка смотрит наружу (−X), чтобы сбоку был виден весь клинок, не ребро.
	normal = Vector((-1.0, 0.0, 0.0))
	normal = (normal - blade * normal.dot(blade)).normalized()
	z_axis = -blade
	width = normal.cross(z_axis).normalized()
	normal = z_axis.cross(width).normalized()
	rot = Matrix((width, normal, z_axis)).transposed().to_4x4()
	ob = bpy.data.objects.new("sword_belt", me)
	scene.collection.objects.link(ob)
	skin(ob, arm, "pelvis")
	ob.matrix_basis = Matrix.Translation(grip) @ rot
	bpy.context.view_layer.update()
	tip_index = min(range(len(me.vertices)), key=lambda i: me.vertices[i].co.z)
	tip = tip_world(ob, tip_index)
	off = grip - pelvis
	print("МЕЧ НА БЕДРЕ: кость pelvis, смещение (%.2f %.2f %.2f), длина %.2f" % (
		off.x, off.y, off.z, length))
	print("МЕЧ НА БЕДРЕ: рукоять (%.2f %.2f %.2f) остриё (%.2f %.2f %.2f), нога снаружи x=%.2f" % (
		grip.x, grip.y, grip.z, tip.x, tip.y, tip.z, outer_x))
	return ob


def bake_body(body):
	import numpy as np

	def lin(c):
		return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

	me = body.data
	attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
	me.color_attributes.active_color = attr
	uv = me.uv_layers.active
	img = None
	for mat in me.materials:
		if not mat or not mat.use_nodes:
			continue
		for node in mat.node_tree.nodes:
			if node.type == "TEX_IMAGE" and node.image:
				img = node.image
	assert img is not None and uv is not None, "у тела нет текстуры"
	w, h = img.size
	buf = np.empty(w * h * 4, dtype=np.float32)
	img.pixels.foreach_get(buf)
	arr = buf.reshape(h, w, 4)
	for poly in me.polygons:
		for li in poly.loop_indices:
			u, v = uv.data[li].uv
			x = min(int((u % 1.0) * w), w - 1)
			y = min(int((v % 1.0) * h), h - 1)
			attr.data[li].color = (lin(float(arr[y, x, 0])), lin(float(arr[y, x, 1])), lin(float(arr[y, x, 2])), 1.0)
	matte, metal = MAT(), METAL()
	me.materials.clear()
	me.materials.append(matte)
	me.materials.append(metal)
	steel = 0
	for poly in me.polygons:
		r = g = b = 0.0
		n = 0
		for li in poly.loop_indices:
			c = attr.data[li].color
			r += c[0]
			g += c[1]
			b += c[2]
			n += 1
		r, g, b = r / n, g / n, b / n
		hi, lo = max(r, g, b), min(r, g, b)
		# Серый доспех. Синий плащ и коричневая кожа остаются матовыми.
		if hi - lo < 0.16 and hi > 0.38 and abs(r - g) < 0.1 and abs(g - b) < 0.12:
			poly.material_index = 1
			steel += 1
	print("СТАЛЬНЫХ ГРАНЕЙ: %d из %d" % (steel, len(me.polygons)))


def scale_locations(factor):
	for act in bpy.data.actions:
		for fc in all_fcurves(act):
			if not fc.data_path.endswith(".location"):
				continue
			for kp in fc.keyframe_points:
				kp.co.y *= factor
				kp.handle_left.y *= factor
				kp.handle_right.y *= factor
			fc.update()


def body_height(body):
	zs = [v.co.z for v in body.data.vertices]
	return max(zs) - min(zs), min(zs)


# ---------- тело ----------

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=BODY_SRC)
arm = next(o for o in scene.objects if o.type == "ARMATURE")
body = next(o for o in scene.objects if o.type == "MESH")
arm.name = "KnightArm"
body.name = "KnightBody"
rest_pose(arm)
for check in ("head", "hand_l", "hand_r", "pelvis", "spine_02"):
	assert check in arm.data.bones, "нет кости " + check

hits = {}
for src, _dst, fraction in CLIPS:
	if fraction is None:
		continue
	act = bpy.data.actions.get(src)
	assert act is not None, "нет клипа " + src
	hits[src] = strike_frame(arm, act)
	print("УДАР %s кадр %d" % (src, hits[src]))

bake_body(body)
bpy.ops.object.select_all(action="DESELECT")
body.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.remove_doubles(threshold=0.0005)
bpy.ops.object.mode_set(mode="OBJECT")

height, low = body_height(body)
print("РОСТ ДО: %.3f м, низ %.3f" % (height, low))

# ---------- щит и меч, чтобы знать бюджет треугольников ----------

kept_actions = {a.name for a in bpy.data.actions}
bpy.ops.import_scene.gltf(filepath=GEAR_SRC)
sword_src = bpy.data.objects["sword_hand"]
shield_src = bpy.data.objects["shield_back"]
# Масштаб ещё не запечён: мечи вырастут вместе с телом одним числом.
sword_me, sword_len = sword_mesh_from(sword_src, 1.0)
shield_me = shield_src.data.copy()
shield_me.transform(shield_src.matrix_world)
sword_me.use_fake_user = True
shield_me.use_fake_user = True

gear_tris = tris_mesh(sword_me) * 2 + tris_mesh(shield_me)
body_cap = 15000 - gear_tris
have = len(body.data.polygons)
if have > body_cap:
	ratio = body_cap / float(have)
	mod = body.modifiers.new("budget", "DECIMATE")
	mod.ratio = ratio
	bpy.ops.object.select_all(action="DESELECT")
	body.select_set(True)
	bpy.context.view_layer.objects.active = body
	while body.modifiers[0].name != mod.name:
		bpy.ops.object.modifier_move_up(modifier=mod.name)
	bpy.ops.object.modifier_apply(modifier=mod.name)
	print("ТЕЛО: %d → %d треугольников (потолок с оружием 15000)" % (have, len(body.data.polygons)))
else:
	print("ТЕЛО: %d треугольников, резать не нужно" % have)

for ob in list(scene.objects):
	if ob in (arm, body):
		continue
	bpy.data.objects.remove(ob, do_unlink=True)
for act in list(bpy.data.actions):
	if act.name not in kept_actions:
		bpy.data.actions.remove(act)

rest_pose(arm)
height, low = body_height(body)
factor = CREST / height
arm.scale = (factor, factor, factor)
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
body.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
scale_locations(factor)
rest_pose(arm)
height, low = body_height(body)
arm.location.z -= low
bpy.context.view_layer.update()
print("РОСТ ПОСЛЕ: %.3f м, множитель %.3f" % (height, factor))

sword_me.transform(Matrix.Scale(factor, 4))
shield_me.transform(Matrix.Scale(factor, 4))
sword_len *= factor
use_game_mats(shield_me)
# Тёплый бок — золотой умбон. Он должен смотреть от спины (+Y до разворота лица).
if warmth_of(shield_me, 1.0) < warmth_of(shield_me, -1.0):
	center = sum((v.co for v in shield_me.vertices), Vector()) / len(shield_me.vertices)
	spin = Matrix.Translation(center) @ Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Translation(-center)
	shield_me.transform(spin)
	print("ЩИТ: умбон смотрел в грудь, развернул наружу")
torso = [v.co for v in body.data.vertices if abs(v.co.x) < 0.28 and height * 0.48 < v.co.z < height * 0.78]
back_y = max(v.y for v in torso)
min_y = min(v.co.y for v in shield_me.vertices)
center = sum((v.co for v in shield_me.vertices), Vector()) / len(shield_me.vertices)
spine_z = arm.data.bones["spine_02"].head_local.z
shield_me.transform(Matrix.Translation(Vector((
	-center.x,
	(back_y + 0.02) - min_y,
	spine_z - center.z,
))))
print("ЩИТ сел: центр z %.2f, спина y %.2f" % (spine_z, back_y))

shield = bpy.data.objects.new("shield_back", shield_me)
scene.collection.objects.link(shield)
skin(shield, arm, "spine_02")
shield.matrix_basis = Matrix.Identity(4)

hand_act = bpy.data.actions["Sword_Attack"]
sword_hand = choose_hand_sword(arm, sword_me, hand_act, hits["Sword_Attack"])
belt_me = sword_me.copy()
use_game_mats(belt_me)
belt = belt_sword(arm, body, belt_me, sword_len)

# Лицо исходника смотрит в −Y. Игровые модели — в +Y. Поворот арматуры
# экспорт сохраняет (так же собран hero_meshy).
arm.matrix_world = Matrix.Rotation(math.pi, 4, "Z") @ arm.matrix_world
bpy.context.view_layer.update()

# ---------- клипы ----------

for src, dst, fraction in CLIPS:
	act = bpy.data.actions[src]
	if fraction is not None:
		hit = hits[src]
		lo, hi = window_for_hit(act, hit, fraction)
		crop_action(act, lo, hi)
		print("ОКНО %s → %s  %.1f..%.1f, удар на %.0f%%" % (src, dst, lo, hi, fraction * 100))
	if dst.startswith("attack") or dst == "work":
		kill_drift(act)
	act.name = dst

for act in list(bpy.data.actions):
	if act.name not in {dst for _s, dst, _f in CLIPS}:
		print("КЛИП ЛИШНИЙ, УДАЛЯЮ:", act.name)
		bpy.data.actions.remove(act)

if arm.animation_data is None:
	arm.animation_data_create()
ad = arm.animation_data
ad.action = None
for track in list(ad.nla_tracks):
	ad.nla_tracks.remove(track)
for act in bpy.data.actions:
	track = ad.nla_tracks.new()
	track.name = act.name
	track.strips.new(act.name, 1, act)
	track.mute = True

fps = scene.render.fps
for act in bpy.data.actions:
	fcs = all_fcurves(act)
	if not fcs:
		print("КЛИП", act.name, "пуст")
		continue
	last = max(kp.co.x for fc in fcs for kp in fc.keyframe_points)
	print("КЛИП %s: %.2f с" % (act.name, last / fps))

total = tris(body) + tris(sword_hand) + tris(belt) + tris(shield)
print("ТРЕУГОЛЬНИКОВ: %d" % total)
print("РОСТ ГРЕБЕНЬ: %.3f м" % height)

for ob in (sword_hand, belt, shield):
	ob.hide_render = False

export(NAME, arm)
print("АДАПТАЦИЯ ГОТОВА: %s.glb" % NAME)

if "poses" in ARGS:
	rig = type("R", (), {"ob": arm})()

	def show(hand):
		sword_hand.hide_render = not hand
		belt.hide_render = hand
		shield.hide_render = False

	def shot(nm, action, frame, yaw=150, pitch=12, hand=False):
		show(hand)
		preview(nm, yaw=yaw, pitch=pitch, rig=rig, action=action, frame=frame, size=(480, 640))

	shot("hero_knight_idle", "idle", 8, yaw=25, hand=False)
	shot("hero_knight_back", "idle", 8, yaw=190, pitch=10, hand=False)
	shot("hero_knight_side", "idle", 8, yaw=90, pitch=8, hand=False)
	shot("hero_knight_walk", "walk", 8, yaw=40, hand=False)
	for dst in ("attack", "attack2", "attack3", "attack4", "attack5"):
		act = bpy.data.actions[dst]
		fcs = all_fcurves(act)
		last = max(kp.co.x for fc in fcs for kp in fc.keyframe_points)
		shot("hero_knight_" + dst, dst, int(last * SWORD_HIT), yaw=35, hand=True)
	show(False)
