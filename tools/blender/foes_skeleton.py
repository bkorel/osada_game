"""Скелет некрополиса: хрупкий костяк, белые кости, пустые глазницы.

Рост меряется по черепу. Подъём `rise` — фигура под землёй, снаружи только макушка,
к концу кадра стоит в той же стойке, что и idle. Кости рук не заводятся в грудную клетку.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403

BONE = "#f4f1e8"
BONE_DIM = "#d9d0b8"
SOCKET = "#100e0c"
RAG = "#2c2a28"


def _span(b, q):
	"""Нижняя и верхняя точка позы, без струй колдовства: их масштаб в кадре другой."""
	D = b.fk(b.pose(q))
	lo, hi = 1e9, -1e9
	for bone, v in b.pts:
		if bone.startswith("flow"):
			continue
		m = D[bone]
		zz = (v @ np.array(m.to_3x3()).T)[:, 2] + m.translation.z
		lo = min(lo, float(zz.min()))
		hi = max(hi, float(zz.max()))
	return lo, hi


def _legs_of(b, q):
	"""Углы ног уже поставленной стойки. В подъёме стопы нельзя вести обратной кинематикой:
	она держит подошву на нуле и вытаскивает ноги из могилы."""
	p = b.pose(q)
	return {side: (p["thigh_" + side], p["shin_" + side], p["foot_" + side]) for side in ("l", "r")}


def act_rise(b, base, n, start, mid, scales=None):
	"""Вылезает из земли. start и mid — поправки к стойке, без root_at.

	Глубина считается по самой верхней точке стартовой позы, поэтому снаружи
	остаётся около 5 см, чем бы эта точка ни была: череп, капюшон или лук.
	Кисти не поднимаются к земле сами: иначе из могилы торчат руки.
	"""
	stand = _legs_of(b, base)
	curl = {
		"r": ((58.0, 0.0, 12.0), (-95.0, 0.0, 0.0), (24.0, 0.0, 0.0)),
		"l": ((52.0, 0.0, -10.0), (-88.0, 0.0, 0.0), (20.0, 0.0, 0.0)),
	}
	if "leg_r" in start:
		curl["r"] = start["leg_r"]
	if "leg_l" in start:
		curl["l"] = start["leg_l"]

	def legs(t):
		out = {"floor_r": False, "floor_l": False}
		for side in ("l", "r"):
			out["leg_" + side] = lerp(curl[side], stand[side], t)
		return out

	q0 = dict(base)
	q0.update(start)
	q0.update(legs(0.0))
	q0["root_at"] = (0.0, 0.0, 0.0)
	top = _span(b, q0)[1]
	depth = top - 0.05
	start_q = dict(start)
	start_q.update(legs(0.0))
	start_q["root_at"] = (0.0, 0.0, -depth)
	mid_q = dict(mid)
	mid_q.update(legs(0.35))
	mid_q["root_at"] = (0.0, 0.06, -depth * 0.46)
	late = legs(0.78)
	late["root_at"] = (0.0, 0.02, -depth * 0.12)
	end = legs(1.0)
	end["root_at"] = (0.0, 0.0, 0.0)
	for key in list(start) + list(mid):
		if key not in ("root_at", "floor_r", "floor_l") and not key.startswith("leg_") and key in base:
			end[key] = base[key]
	b.act("rise", n, Keys(base, [
		(0, start_q),
		(int(n * 0.38), mid_q, "out"),
		(int(n * 0.70), late, "in"),
		(n, end),
	]), scales=scales)
	posed = dict(q0)
	posed["root_at"] = (0.0, 0.0, -depth)
	b.info["rise_start"] = posed
	end_pose = dict(base)
	end_pose.update(legs(1.0))
	end_pose["root_at"] = (0.0, 0.0, 0.0)
	b.info["rise_end"] = end_pose
	lo, hi = _span(b, posed)
	print("RISE start local z %.3f..%.3f depth %.3f" % (lo, hi, depth))
	return depth


def report_rise(b):
	sc = b.info["scale"]
	for label in ("rise_start", "rise_end"):
		q = b.info.get(label)
		if q is None:
			continue
		lo, hi = _span(b, q)
		print("RISE %s world z %.3f..%.3f m" % (label, lo * sc, hi * sc))


def preview_rise(b):
	"""Плита земли только на кадре: в игре тело закрывает рельеф, в превью его нет."""
	if not SHOW or "rise" not in b.lengths:
		return
	n = b.lengths["rise"]
	slab = box((2.4, 2.4, 0.04), at=(0.0, 0.0, -0.02), col="#3e6a36", bevel=0.0, seg=1, name="_rise_ground")
	for f in (0, int(n * 0.38), n):
		preview(b.name + "_rise%d" % f, objs=[b.rig.mesh, slab], yaw=48, pitch=14, zoom=0.84,
			rig=b.rig, action="rise", frame=f, size=(960, 720))
	bpy.data.objects.remove(slab, do_unlink=True)


def body_gap(b, q, bones):
	"""Зазор вершин кости до головы и клетки. Отрицательный — деталь внутри."""
	D = b.fk(b.pose(q))
	s = b.s
	centers = (
		("head", D["head"] @ b.J["head"], s["head_r"] * 1.2),
		("chest", D["chest"] @ b.J["chest"], max(s["torso_r"][1], 0.12)),
		("waist", D["spine"] @ b.J["waist"], max(s["torso_r"][0], 0.10)),
	)
	worst, where = 1e9, "none"
	for bone in bones:
		m = D[bone]
		rot = np.array(m.to_3x3())
		pts = [v for bn, v in b.pts if bn == bone]
		if not pts:
			continue
		world = np.vstack(pts) @ rot.T + np.array(m.translation)
		for label, c, rad in centers:
			gap = float(np.linalg.norm(world - np.array(c), axis=1).min() - rad)
			if gap < worst:
				worst, where = gap, "%s/%s" % (bone, label)
	return worst, where


def _rib(b, z, rx, ry):
	pts = []
	n = 8
	for i in range(n + 1):
		a = math.radians(-105 + 210.0 * i / n)
		pts.append(b.tp(math.sin(a) * rx, math.cos(a) * ry, z))
	b.add(tube(pts, 0.015, col=BONE, seg=4, smooth=35), "chest")


def _hands(b):
	hr = b.s["hand_r"]
	for side, sx in (("l", -1.0), ("r", 1.0)):
		parts = [sphere(hr * 0.42, col=BONE, seg=6)]
		for i in range(3):
			t = (i - 1) * hr * 0.62
			parts.append(tube(
				[(t, 0.0, 0.0), (t * 0.8, hr * 0.22, -hr * 0.32), (t * 0.35, hr * 0.08, -hr * 0.95)],
				[hr * 0.22, hr * 0.15, hr * 0.07], col=BONE, seg=4))
		parts.append(tube(
			[(-sx * hr * 0.12, -hr * 0.05, hr * 0.08), (-sx * hr * 0.55, hr * 0.18, -hr * 0.22)],
			[hr * 0.2, hr * 0.08], col=BONE, seg=4))
		ob = join(parts, "hand")
		ob.data.transform(Matrix.Translation(b.J["hand_" + side]) @ b.grip_R[side].to_4x4())
		b.add(ob, "hand_" + side)


def _feet(b):
	fl = b.s["foot"][1]
	for side in ("l", "r"):
		ank = b.J["ankle_" + side]
		ball = Vector((ank.x, ank.y + fl * 0.62, 0.016))
		b.add(limb(ank, Vector((ank.x, ank.y - 0.015, 0.02)), 0.016, 0.02, col=BONE, seg=5), "foot_" + side)
		b.add(limb(Vector((ank.x, ank.y, ank.z * 0.4)), ball, 0.014, 0.011, col=BONE, seg=5), "foot_" + side)
		b.add(sphere(0.016, at=ball, col=BONE, scale=(1.5, 1.7, 0.65), seg=6), "foot_" + side)
		for dx in (-0.016, 0.0, 0.016):
			b.add(spike(ball + Vector((dx, 0.01, 0.006)), ball + Vector((dx, 0.04, 0.0)), 0.006, col=BONE_DIM, seg=4), "foot_" + side)


def assemble(name, mark=True):
	"""Костяк без оружия и без сборки скелета: лучник добавляет лук до build()."""
	reset()
	b = Foe(name, hip=0.88, knee=0.46, ankle=0.07, leg_w=0.105,
		waist=0.98, chest=1.20, shoulder=1.34, neck=1.46,
		torso_r=(0.11, 0.13, 0.12), torso_flat=0.72, shoulder_w=0.25,
		arm=(0.28, 0.25), arm_r=(0.034, 0.026, 0.02), arm_out=18.0, hand_r=0.048,
		head_r=0.158, head_z=1.62, head_scale=(0.90, 1.02, 1.06),
		foot=(0.08, 0.20, 0.05), lean=8.0, neck_r=0.035,
		skin=BONE, torso=BONE, legs=BONE, boots=BONE, hands=BONE)
	s, J = b.s, b.J
	hr = s["head_r"]

	b.add(sphere(1.0, at=J["hips"], col=BONE, scale=(0.11, 0.075, 0.045), seg=8), "hips")
	b.add(limb(J["hips"], J["waist"], 0.03, 0.026, col=BONE, seg=6), "spine")
	for t, bone in ((0.2, "spine"), (0.45, "spine"), (0.7, "chest"), (0.92, "chest")):
		p = J["waist"].lerp(J["chest"], t)
		b.add(sphere(0.026, at=p + Vector((0.0, -0.015, 0.0)), col=BONE, scale=(1.15, 0.75, 0.9), seg=6), bone)
	b.add(limb(J["chest"], J["neck"], 0.022, 0.02, col=BONE, seg=6), "chest")
	for z, rx, ry in ((1.05, 0.085, 0.062), (1.12, 0.11, 0.078), (1.19, 0.12, 0.084), (1.26, 0.112, 0.078), (1.32, 0.09, 0.064)):
		_rib(b, z, rx, ry)
	b.add(tube([b.tp(0.0, 0.078, 1.06), b.tp(0.0, 0.086, 1.18), b.tp(0.0, 0.07, 1.30)], 0.012, col=BONE_DIM, seg=4), "chest")
	# Тёмная пустота за рёбрами, иначе клетка читается сплошным торсом.
	b.add(sphere(0.045, at=b.tp(0.0, 0.0, 1.18), col=SOCKET, seg=8), "chest")
	for side, sx in (("l", -1.0), ("r", 1.0)):
		sh = J["shoulder_" + side]
		b.add(sphere(0.03, at=sh, col=BONE_DIM, seg=6), "arm_" + side)
		b.add(tube([J["neck"] + Vector((0.0, 0.0, -0.03)), sh + Vector((-sx * 0.03, 0.0, -0.015))], 0.013, col=BONE, seg=4), "chest")
		el, wrs = J["elbow_" + side], J["wrist_" + side]
		b.add(limb(sh, el, 0.026, 0.018, col=BONE, seg=6), "arm_" + side)
		b.add(sphere(0.022, at=el, col=BONE_DIM, seg=6), "fore_" + side)
		b.add(limb(el, wrs, 0.018, 0.014, col=BONE, seg=6), "fore_" + side)
		hp, kn, an = J["hip_" + side], J["knee_" + side], J["ankle_" + side]
		b.add(sphere(0.028, at=hp, col=BONE_DIM, seg=6), "thigh_" + side)
		b.add(limb(hp, kn, 0.03, 0.022, col=BONE, seg=6), "thigh_" + side)
		b.add(sphere(0.024, at=kn, col=BONE_DIM, seg=6), "shin_" + side)
		b.add(limb(kn, an, 0.02, 0.015, col=BONE, seg=6), "shin_" + side)
	_hands(b)
	_feet(b)
	b.add(limb(J["neck"], J["head"] + Vector((0.0, -0.01, -hr * 0.55)), 0.026, 0.032, col=BONE, seg=6), "head")
	b.add(sphere(hr * 0.92, at=J["head"] + Vector((0.0, -0.02, 0.03)), col=BONE, scale=(0.88, 0.96, 1.0), seg=14), "head")
	b.add(sphere(hr * 0.46, at=b.hd(0.0, hr * 0.42, -hr * 0.62), col=BONE, scale=(0.95, 1.2, 0.46), seg=10), "head")
	b.add(sphere(hr * 0.22, at=b.hd(0.0, hr * 0.72, -hr * 0.28), col=SOCKET, scale=(1.15, 0.45, 0.35), seg=8), "head")
	for x in (-0.03, -0.01, 0.01, 0.03):
		b.add(box((0.012, 0.014, 0.02), at=b.hd(x, hr * 0.95, -hr * 0.22), col=BONE, bevel=0.002, seg=1), "head")
	# Глазницы крупные и вынесены на поверхность, иначе на белом черепе остаются точки.
	for sx in (-1.0, 1.0):
		b.add(sphere(0.046, at=b.hd(sx * 0.05, hr * 0.78, 0.012), col=SOCKET, seg=8), "head")
	b.add(box((0.036, 0.028, 0.05), at=b.hd(0.0, hr * 0.98, -0.03), col=SOCKET, bevel=0.004, seg=1), "head")
	b.add(tube([b.hd(-0.075, hr * 0.7, 0.055), b.hd(0.0, hr * 0.82, 0.07), b.hd(0.075, hr * 0.7, 0.055)],
		0.012, col=BONE_DIM, seg=4), "head")
	if mark:
		b.mark()
	b.loincloth(RAG, 0.18, half=46, flare=1.15, seed=3)
	return b


def _stand():
	return dict(
		hip=(0.0, 0.0, -0.012), spine=(2.0, 0.0, 0.0), head=(-6.0, 0.0, 0.0),
		foot_l=(-0.02, 0.03, 0, 0, 5), foot_r=(0.03, -0.02, 0, 0, -6),
		hand_r=(0.10, 0.04, -0.40), aim_r=(0.12, 0.28, -0.82), pole_r=(0.7, -0.45, -0.3),
		hand_l=(-0.08, 0.05, -0.38), aim_l=(-0.1, 0.26, -0.82), pole_l=(-0.65, -0.4, -0.3),
	)


def skeleton():
	b = assemble("skeleton")
	b.build()
	base = _stand()

	def idle(f):
		t = f / 48.0
		br = math.sin(TAU * t)
		q = dict(base)
		q["hip"] = (0.01 * math.sin(TAU * t), 0.0, -0.012 - 0.008 * br)
		q["spine"] = (2.0 - 1.4 * br, 0.0, 3.0 * math.sin(TAU * t))
		q["head"] = (-6.0 + 1.5 * br, 0.0, 8.0 * math.sin(TAU * t + 0.4))
		hx, hy, hz = base["hand_r"]
		q["hand_r"] = (hx, hy, hz + 0.012 * br)
		lx, ly, lz = base["hand_l"]
		q["hand_l"] = (lx, ly, lz + 0.01 * math.sin(TAU * t + 0.5))
		return q
	b.act("idle", 48, idle)

	def warms(q, ph):
		c = math.cos(TAU * ph)
		hx, hy, hz = base["hand_r"]
		lx, ly, lz = base["hand_l"]
		q["hand_r"] = (hx + 0.02 * c, hy - 0.06 * c, hz)
		q["hand_l"] = (lx - 0.02 * c, ly + 0.06 * c, lz)
	b.act("walk", 26, b.walk_fn(base, n=26, step=0.46, lift=0.07, duty=0.64, drop=0.02, bob=0.016,
		sway=0.02, yaw=6, roll=3, lean=6, twist=6, toe=18, heel=10, arms=warms, nod=3))

	HIT = 10
	k = Keys(base, [
		(0, {}),
		(6, dict(spine=(-10.0, 0.0, -16.0), head=(-2.0, 0.0, 14.0),
			hand_r=(0.30, -0.14, 0.20), aim_r=(0.4, -0.45, 0.55),
			hand_l=(-0.02, 0.12, 0.02), aim_l=(-0.05, 0.35, 0.15)), "out"),
		(HIT, dict(spine=(6.0, 0.0, 22.0), head=(4.0, 0.0, -12.0), hip=(0.0, 0.1, -0.04),
			foot_l=(-0.02, 0.16, 0, 0, 6), foot_r=(0.03, -0.05, 0, -6, -6),
			hand_r=(0.04, 0.56, 0.06), aim_r=(0.0, 0.94, -0.12),
			hand_l=(0.0, 0.2, 0.0)), "in"),
		(15, dict(hand_r=(-0.08, 0.38, -0.06), aim_r=(-0.3, 0.72, -0.2))),
		(20, R()),
	])
	b.act("attack", 20, k)
	b.act("death", 30, b.death_keys(base, n=30, t_fall=14, spin=14, head=(16, 0, 24)), ground=True)
	act_rise(b, base, 42,
		start=dict(spine=(-16.0, 0.0, 0.0), head=(-18.0, 0.0, 0.0),
			hand_r=(0.12, 0.06, -0.02), aim_r=(0.2, 0.1, -0.25),
			hand_l=(-0.10, 0.06, -0.02), aim_l=(-0.15, 0.1, -0.25)),
		mid=dict(spine=(-4.0, 0.0, -12.0), head=(12.0, 0.0, -8.0),
			hand_r=(0.14, 0.16, 0.58), aim_r=(0.08, 0.15, 0.92),
			hand_l=(-0.04, 0.14, 0.16), aim_l=(-0.05, 0.3, 0.4)))

	finish(b, 1.70, base)
	sc = b.info["scale"]
	report_rise(b)
	gap, where = body_gap(b, k(HIT), ("hand_r", "hand_l"))
	print("CLEARANCE attack f%d gap %.3f m at %s" % (HIT, gap * sc, where))
	views(b, HIT, walk_f=(0, 8), extra=[("rise", 0, 40, 16, 0.8), ("rise", 16, 48, 16, 0.85), ("rise", 42, 40, 16, 0.9)])
	preview_rise(b)
	b.export(sc)
	report(b, "attack claw f%d/20; rise 42" % HIT)


if __name__ == "__main__":
	skeleton()
