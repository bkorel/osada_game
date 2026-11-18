"""Адаптация колдуна (warlock_final.glb от Грока) под игру.
tools/blender.sh adapt_warlock.py <вход.glb> <имя-в-assets> [-- poses]

Вход уже проходит через tools/try_import.py (починенные семплеры), см. warlock_fixed.

- Icosphere (служебный шар генератора) удаляется; тело char1, посох WarlockStaff
  и шар MagicBlob остаются;
- текстура тела запекается в цвет вершин (игра читает COLOR_0), посох и шар
  красятся в ровные цвета: древко — дерево, кристалл и шар — светящийся фиолет;
- посох и шар перепривязываются к кости правой руки (в glTF посох болтается
  узлом-потомком кости — Blender такую связь теряет), шар ставится к навершию;
- кости mixamorig:* укорачиваются, Head/LeftHand/RightHand -> head/hand_l/hand_r;
- анимации из файла: Attack->attack, Death->death, Walking->walk, Running->run;
  authored: idle (в исходнике нет);
- проверка разворота: если кадры покажут, что модель смотрит не в +Y, раскомментировать
  блок FLIP и пересобрать;
- ключ "poses" рисует пробные кадры всех анимаций в .preview/.
"""

import math
import os
import sys

import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import MAT, glow, export, preview, reset  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = os.path.abspath(ARGS[0])
NAME = ARGS[1]

reset()
scene = bpy.context.scene
scene.render.fps = 30
bpy.ops.import_scene.gltf(filepath=SRC)

arm = next(o for o in scene.objects if o.type == "ARMATURE")
body = next(o for o in scene.objects if o.type == "MESH" and o.name.startswith("char"))
staff = next(o for o in scene.objects if o.type == "MESH" and "Staff" in o.name)
blob = next(o for o in scene.objects if o.type == "MESH" and "Blob" in o.name)
for o in [o for o in scene.objects if o.type == "MESH" and o not in (body, staff, blob)]:
    print("ЛИШНИЙ МЕШ, УДАЛЯЮ:", o.name)
    bpy.data.objects.remove(o, do_unlink=True)

print("РАЗМЕРЫ ТЕЛА: %.2f x %.2f x %.2f м" % tuple(body.dimensions))
print("МАТЕРИАЛЫ ТЕЛА:", [s.material.name if s.material else None for s in body.material_slots])
print("МАТЕРИАЛЫ ПОСОХА:", [s.material.name if s.material else None for s in staff.material_slots])
print("МАТЕРИАЛ ШАРА:", [s.material.name if s.material else None for s in blob.material_slots])
print("РОДИТЕЛЬ ПОСОХА:", staff.parent.name if staff.parent else None,
      "положение:", tuple(round(v, 3) for v in staff.matrix_world.translation))
print("РОДИТЕЛЬ ШАРА:", blob.parent.name if blob.parent else None,
      "положение:", tuple(round(v, 3) for v in blob.matrix_world.translation))

# Масштаб 0.01 на арматуре (как у Meshy) — запекаем в данные, чтобы скининг
# не разваливался в Godot в 100 раз.
bpy.ops.object.select_all(action="DESELECT")
for o in (arm, body, staff, blob):
    o.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# сдвиги костей в готовых действиях — в сантиметрах, переводим в метры
SC = 0.01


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


for act in bpy.data.actions:
    for fc in all_fcurves(act):
        if fc.data_path.endswith(".location"):
            for kp in fc.keyframe_points:
                kp.co.y *= SC
                kp.handle_left.y *= SC
                kp.handle_right.y *= SC
            fc.update()

# ---------- кости: снимаем префикс, дальше по соглашению игры ----------
for b in list(arm.data.bones):
    if b.name.startswith("mixamorig:"):
        b.name = b.name[len("mixamorig:"):]
for old, new in {"Head": "head", "LeftHand": "hand_l", "RightHand": "hand_r"}.items():
    if old in arm.data.bones:
        arm.data.bones[old].name = new
    for vg_name in (old, "mixamorig:" + old):
        vg = body.vertex_groups.get(vg_name)
        if vg:
            vg.name = new
for check in ("head", "hand_l", "hand_r"):
    assert check in body.vertex_groups, "нет группы " + check

# покой: убрать импортированное действие, чтобы поза совпала с покоем,
# пока переставляем посох и шар
if arm.animation_data and arm.animation_data.action:
    arm.animation_data.action = None
bpy.context.scene.frame_set(0)
bpy.context.view_layer.update()

for bn in ("Hips", "head", "hand_r", "hand_l", "RightArm", "Spine"):
    b = arm.data.bones[bn]
    w = arm.matrix_world @ b.matrix_local.translation
    print("КОСТЬ %s: (%.2f %.2f %.2f)" % (bn, w.x, w.y, w.z))

# ---------- посох и шар: жёсткая привязка к правой кисти ----------
def skin_to(ob, bone):
    # импортер glTF сам цепляет узлы-потомки костей parent_type='BONE' — снимаем,
    # иначе экспорт уйдёт узлом под кость без скина и с мусорным смещением
    ob.parent = arm
    ob.parent_type = "OBJECT"
    ob.parent_bone = ""
    ob.matrix_parent_inverse = Matrix.Identity(4)
    g = ob.vertex_groups.new(name=bone)
    g.add(range(len(ob.data.vertices)), 1.0, "REPLACE")
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    return ob


# Генератор оставил посох далеко от тела (плохая точка опоры при экспорте):
# древко лежит вдоль Z, длина ~2.2 м, кристалл у -Z. Данные посоха в пространство
# модели, в кисть правой руки в покое — как снаряжение героя (sword_hand):
# данные на месте покоя, узел чистый, кость несёт vgroup.
# Кристалл определяем по материалу ДО очистки слотов, навершие — там.
xs = [v.co.x for v in staff.data.vertices]
ys = [v.co.y for v in staff.data.vertices]
zs = [v.co.z for v in staff.data.vertices]
cent = Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, (min(zs) + max(zs)) / 2))
AXIS = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # (x,y,z) -> (x,-z,y)
ARM_INV = arm.matrix_world.inverted()
hand_rest = arm.matrix_world @ arm.data.bones["hand_r"].matrix_local

crystal_vs = []
for poly in staff.data.polygons:
    slot = staff.material_slots[poly.material_index].material if staff.material_slots else None
    if slot and "Crystal" in slot.name:
        crystal_vs.extend(staff.data.vertices[vi].co.copy() for vi in poly.vertices)
crystal_local = sum(crystal_vs, Vector()) / len(crystal_vs)  # в исходных данных
tip_local = AXIS @ (crystal_local - cent)                     # навершие в локали посоха у кисти

staff.data.transform(ARM_INV @ hand_rest @ AXIS @ Matrix.Translation(-cent))
skin_to(staff, "hand_r")
staff.matrix_basis = Matrix.Identity(4)

# шар магии: данные к центру, масштаб до ~12 см, запекаем у навершия посоха
cur = sum((v.co for v in blob.data.vertices), Vector()) / len(blob.data.vertices)
dir_out = tip_local.normalized()
blob.data.transform(ARM_INV @ hand_rest @ Matrix.Translation(tip_local + dir_out * 0.32)
                    @ Matrix.Diagonal((12.0, 12.0, 12.0, 1.0)) @ Matrix.Translation(-cur))
skin_to(blob, "hand_r")
blob.matrix_basis = Matrix.Identity(4)
tip = hand_rest @ (tip_local + dir_out * 0.32)
print("ШАР МАГИИ У НАВЕРШИЯ: мир (%.2f %.2f %.2f)" % (tip.x, tip.y, tip.z))

# ---------- цвет тела: текстура -> вершины ----------
import numpy as np  # noqa: E402


def _lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def slot_source(mat):
    if not mat or not mat.use_nodes:
        return None, (0.8, 0.8, 0.8, 1.0)
    img = None
    flat = (0.8, 0.8, 0.8, 1.0)
    for n in mat.node_tree.nodes:
        if n.type == "BSDF_PRINCIPLED":
            flat = tuple(n.inputs["Base Color"].default_value)
            for link in n.inputs["Base Color"].links:
                if link.from_node.type == "TEX_IMAGE" and link.from_node.image:
                    img = link.from_node.image
        elif n.type == "TEX_IMAGE" and n.image and img is None:
            img = n.image
    return img, flat


_img_cache = {}


def img_pixels(img):
    if img not in _img_cache:
        w, h = img.size
        arr = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        _img_cache[img] = (w, h, arr.reshape(h, w, 4))
    return _img_cache[img]


me = body.data
col_attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
me.color_attributes.active_color = col_attr
uv = me.uv_layers.active
srcs = [slot_source(s.material) for s in body.material_slots]
for poly in me.polygons:
    img, flat = srcs[poly.material_index] if poly.material_index < len(srcs) else (None, (0.8, 0.8, 0.8, 1.0))
    if img and uv:
        w, h, arr = img_pixels(img)
        for li in poly.loop_indices:
            u, v = uv.data[li].uv
            x = min(int((u % 1.0) * w), w - 1)
            y = min(int((v % 1.0) * h), h - 1)
            r, g, b = arr[y, x, 0], arr[y, x, 1], arr[y, x, 2]
            col_attr.data[li].color = (_lin(float(r)), _lin(float(g)), _lin(float(b)), 1.0)
    else:
        for li in poly.loop_indices:
            col_attr.data[li].color = flat

# тело: серое и яркое = металл (фурнитура мантии), остальное matte
from kit import METAL  # noqa: E402

MATTE, MET = MAT(), METAL()
me.materials.clear()
me.materials.append(MATTE)
me.materials.append(MET)
metal_faces = 0
for poly in me.polygons:
    r = g = b = 0.0
    n = 0
    for li in poly.loop_indices:
        c = col_attr.data[li].color
        r, g, b = r + c[0], g + c[1], b + c[2]
        n += 1
    r, g, b = r / n, g / n, b / n
    hi, lo = max(r, g, b), min(r, g, b)
    if hi - lo < 0.085 and hi > 0.42:
        poly.material_index = 1
        metal_faces += 1
print("СТАЛЬНЫХ ГРАНЕЙ: %d из %d" % (metal_faces, len(me.polygons)))

# ---------- посох и шар: ровные цвета ----------
# какие грани кристалл: имена исходных слотов ДО очистки материалов
crystal_faces = set()
for poly in staff.data.polygons:
    slot = staff.material_slots[poly.material_index].material if staff.material_slots else None
    if slot and "Crystal" in slot.name:
        crystal_faces.add(poly.index)
for ob in (staff, blob):
    if ob.data.color_attributes.get("Col") is None:
        ob.data.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
crystal_glow = glow("staff_crystal", (0.55, 0.2, 0.95), 2.5)
blob_glow = glow("magic_blob", (0.6, 0.28, 0.95), 2.2)
staff.data.materials.clear()
staff.data.materials.append(MAT())
staff.data.materials.append(crystal_glow)
WOOD_DARK = (0.16, 0.12, 0.10, 1.0)
for poly in staff.data.polygons:
    is_crystal = poly.index in crystal_faces
    poly.material_index = 1 if is_crystal else 0
    col = (0.7, 0.35, 1.0, 1.0) if is_crystal else WOOD_DARK
    for li in poly.loop_indices:
        staff.data.color_attributes["Col"].data[li].color = col
blob.data.materials.clear()
blob.data.materials.append(blob_glow)
for v in blob.data.color_attributes["Col"].data:
    v.color = (0.7, 0.35, 1.0, 1.0)

# ---------- разворот ----------
# Если пробные кадры покажут, что модель смотрит в -Y (спиной к камере спереди),
# раскомментировать:
# FLIP = Matrix.Rotation(math.radians(180.0), 4, "Z")
# arm.matrix_world = FLIP @ arm.matrix_world

# ---------- анимации ----------
acts = {a.name: a for a in bpy.data.actions}
RENAME = {"Attack": "attack", "Death": "death", "Walking": "walk", "Running": "run"}
for old, new in RENAME.items():
    if old in acts:
        acts[old].name = new

F3 = Matrix.Identity(3)


def pose_action(name, length, keys, loop=True):
    """Авторская анимация. Углы — вокруг осей МОДЕЛИ (+X вперёд, +Z влево),
    '<кость>.loc' — сдвиг таза в метрах."""
    ad = arm.animation_data or arm.animation_data_create()
    act = bpy.data.actions.new(name)
    ad.action = act
    pose = arm.pose.bones
    edge = (0, length) if loop else (0,)
    for pb in pose:
        pb.rotation_mode = "QUATERNION"
        for f in edge:
            pb.rotation_quaternion = (1, 0, 0, 0)
            pb.location = (0, 0, 0)
            pb.keyframe_insert("rotation_quaternion", frame=f)
            pb.keyframe_insert("location", frame=f)
    for key, track in keys.items():
        is_loc = key.endswith(".loc")
        pb = pose[key[:-4] if is_loc else key]
        rest = pb.bone.matrix_local.to_3x3()
        prev = None
        for frame, value in track:
            if is_loc:
                pb.location = rest.inverted() @ (F3 @ Vector(value))
                pb.keyframe_insert("location", frame=frame)
            else:
                world = F3 @ Euler([math.radians(a) for a in value], "XYZ").to_matrix() @ F3
                quat = (rest.inverted() @ world @ rest).to_quaternion()
                if prev is not None and quat.dot(prev) < 0.0:
                    quat.negate()
                prev = quat.copy()
                pb.rotation_quaternion = quat
                pb.keyframe_insert("rotation_quaternion", frame=frame)
    track = ad.nla_tracks.new()
    track.name = name
    track.strips.new(name, 0, act)
    ad.action = None
    for pb in pose:
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
    return act


# покой: лёгкое дыхание, посох в правой руке почти неподвижен
pose_action("idle", 48, {
    "Spine": [(0, (0, 0, 0)), (24, (2.0, 0, 1.2)), (48, (0, 0, 0))],
    "Spine1": [(0, (0, 0, 0)), (24, (1.5, 0, -0.8)), (48, (0, 0, 0))],
    "head": [(0, (0, 0, 0)), (16, (-1.5, 0, 2.0)), (32, (-1.0, 0, -2.0)), (48, (0, 0, 0))],
    "LeftArm": [(0, (0, 0, 0)), (24, (2.5, 0, -2.0)), (48, (0, 0, 0))],
    "RightArm": [(0, (0, 0, 0)), (24, (1.5, 0, 1.5)), (48, (0, 0, 0))],
})

if arm.animation_data is None:
    arm.animation_data_create()
ad = arm.animation_data
ad.action = None
for act in bpy.data.actions:
    if any(t.name == act.name for t in ad.nla_tracks):
        continue
    track = ad.nla_tracks.new()
    track.name = act.name
    track.strips.new(act.name, 1, act)
    track.mute = True

export(NAME, arm)
print("АДАПТАЦИЯ ГОТОВА: %s.glb" % NAME)

if "poses" in ARGS:
    rig = type("R", (), {"ob": arm})()

    def shot(nm, action=None, frame=None, yaw=30.0, pitch=18.0):
        preview(nm, yaw=yaw, pitch=pitch, rig=rig, action=action, frame=frame)

    shot(NAME + "_rest")
    shot(NAME + "_idle", "idle", 24)
    shot(NAME + "_attack", "attack", 12, yaw=45, pitch=22)
    shot(NAME + "_death", "death", 40, yaw=30, pitch=40)
    shot(NAME + "_walk", "walk", 10, yaw=60, pitch=18)
