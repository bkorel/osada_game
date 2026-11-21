"""Починить шов клипа walk у vampire_meshy.

У Meshy-ходьбы таз уезжает вперёд (~1.5 м за цикл): на петле корень прыгает
назад, стопы встают в новую позу. Игра двигает фигуру сама — клип должен быть
на месте. Скрипт снимает ход Hips и замыкает все каналы walk (конец = начало).
idle / attack / death не трогает.

tools/blender.sh adapt_vampire_walk.py [вход.glb] [имя-в-assets] [poses]
По умолчанию: assets/models/restyle_necro/vampire_meshy.glb → restyle_necro/vampire_meshy
"""

import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import export, preview, reset  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
FLAGS = [a for a in ARGS if a == "poses"]
POS = [a for a in ARGS if a != "poses"]
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.abspath(POS[0]) if POS else os.path.join(ROOT, "assets", "models", "restyle_necro", "vampire_meshy.glb")
NAME = POS[1] if len(POS) > 1 else "restyle_necro/vampire_meshy"

reset()
bpy.ops.import_scene.gltf(filepath=SRC)
FPS = bpy.context.scene.render.fps

arms = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
assert arms, "нет арматуры"
arm = arms[0]
assert "walk" in bpy.data.actions, "нет клипа walk; есть %s" % [a.name for a in bpy.data.actions]
# Чужие клипы не меняем — только walk.
KEEP = {"idle", "walk", "attack", "death"}
for act in list(bpy.data.actions):
	if act.name not in KEEP:
		print("КЛИП ЛИШНИЙ, УДАЛЯЮ:", act.name)
		bpy.data.actions.remove(act)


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
	if not out and hasattr(act, "fcurves"):
		out = list(act.fcurves)
	return out


def span(fcs):
	lo = min(kp.co.x for fc in fcs for kp in fc.keyframe_points)
	hi = max(kp.co.x for fc in fcs for kp in fc.keyframe_points)
	return lo, hi


def shift_key(kp, dy):
	kp.co.y += dy
	kp.handle_left.y += dy
	kp.handle_right.y += dy


def set_key_y(kp, y):
	dy = y - kp.co.y
	shift_key(kp, dy)


def strip_hips_travel(act):
	"""Убрать накопленный ход таза, оставив покачивание внутри цикла."""
	fcs = all_fcurves(act)
	lo, hi = span(fcs)
	dur = hi - lo
	assert dur > 1e-4, "пустой клип walk"
	hips = [fc for fc in fcs if "Hips" in fc.data_path and fc.data_path.endswith(".location")]
	report = []
	for fc in hips:
		v0 = fc.evaluate(lo)
		v1 = fc.evaluate(hi)
		travel = v1 - v0
		if abs(travel) < 1e-5:
			report.append("axis%d: ход 0" % fc.array_index)
			continue
		for kp in fc.keyframe_points:
			t = (kp.co.x - lo) / dur
			shift_key(kp, -travel * t)
		fc.update()
		report.append("axis%d: ход %.4f → остаток %.5f" % (
			fc.array_index, travel, fc.evaluate(hi) - fc.evaluate(lo)))
	print("HIPS travel:", "; ".join(report) if report else "каналов location нет")
	return lo, hi


def close_loop(act, lo, hi):
	"""Конец цикла = начало: иначе стопы щёлкают на шве."""
	fcs = all_fcurves(act)
	n_fix = 0
	max_jump = 0.0
	worst = ""
	for fc in fcs:
		v0 = fc.evaluate(lo)
		v1 = fc.evaluate(hi)
		jump = abs(v1 - v0)
		if jump > max_jump:
			max_jump = jump
			worst = "%s[%d]" % (fc.data_path, fc.array_index)
		if jump < 1e-6:
			continue
		# Ключ на конце — к значению начала; если ключа нет — вставить.
		end_keys = [kp for kp in fc.keyframe_points if abs(kp.co.x - hi) < 1e-3]
		if end_keys:
			for kp in end_keys:
				set_key_y(kp, v0)
		else:
			fc.keyframe_points.insert(hi, v0)
		# Ручки у краёв, чтобы петля не выгибалась через шов.
		edge = [kp for kp in fc.keyframe_points if abs(kp.co.x - lo) < 1e-3 or abs(kp.co.x - hi) < 1e-3]
		for kp in edge:
			kp.interpolation = "BEZIER"
			kp.handle_left_type = "AUTO_CLAMPED"
			kp.handle_right_type = "AUTO_CLAMPED"
		fc.update()
		n_fix += 1
	print("LOOP close: каналов %d, был макс. скачок %.5f у %s, теперь %.5f" % (
		n_fix, max_jump, worst, max(abs(fc.evaluate(hi) - fc.evaluate(lo)) for fc in fcs)))


act = bpy.data.actions["walk"]
lo, hi = strip_hips_travel(act)
close_loop(act, lo, hi)

# Проверка после правки
fcs = all_fcurves(act)
hips = [fc for fc in fcs if "Hips" in fc.data_path and fc.data_path.endswith(".location")]
parts = []
for fc in hips:
	ys = [fc.evaluate(lo + (hi - lo) * t) for t in (0.0, 0.25, 0.5, 0.75, 1.0)]
	parts.append("axis%d=[%s] Δ=%.5f" % (
		fc.array_index, ", ".join("%.3f" % y for y in ys), ys[-1] - ys[0]))
print("WALK Hips после правки:", "; ".join(parts))
print("WALK длина: %.3f с (кадры %.1f..%.1f)" % ((hi - lo) / FPS, lo, hi))

# NLA — как в adapt_ai, чтобы экспорт ACTIONS подхватил клипы
ad = arm.animation_data_create()
ad.action = None
for track in list(ad.nla_tracks):
	ad.nla_tracks.remove(track)
for a in bpy.data.actions:
	t = ad.nla_tracks.new()
	t.name = a.name
	t.strips.new(a.name, 1, a)
	t.mute = True

os.makedirs(os.path.join(ROOT, "assets", "models", os.path.dirname(NAME)), exist_ok=True)
export(NAME, arm)
print("ГОТОВО: %s.glb (walk без хода корня)" % NAME)

rig = type("R", (), {"ob": arm})()
ad.action = None


def shot(nm, action=None, frame=None, yaw=30.0, pitch=18.0):
	preview(nm, yaw=yaw, pitch=pitch, rig=rig, action=action, frame=frame, size=(480, 600))


# Кадры шва и середины шага — чтобы глазами сверить петлю
end = int(hi)
for fr, tag in ((int(lo), "a"), (end // 4, "b"), (end // 2, "c"), (end * 3 // 4, "d"), (end, "e")):
	shot("vampire_meshy_walk_%s" % tag, "walk", fr, yaw=210.0, pitch=14.0)
shot("vampire_meshy_walk_side", "walk", end // 4, yaw=90.0, pitch=8.0)

if "poses" in FLAGS:
	for a in bpy.data.actions:
		ae = int(max(kp.co.x for fc in all_fcurves(a) for kp in fc.keyframe_points))
		for i, frac in enumerate((0.0, 0.25, 0.5, 0.75, 1.0)):
			shot("%s_%s_%d" % (NAME.replace("/", "_"), a.name, i), a.name, int(ae * frac), yaw=210.0, pitch=14.0)
