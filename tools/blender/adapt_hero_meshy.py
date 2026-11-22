"""Адаптация рыцаря от Meshy под главного героя игры.
tools/blender.sh adapt_hero_meshy.py <вход.glb> <имя-в-assets> [-- poses]

- рост ×1,12 (GROW) над исходником: 1,8 м читались мелко рядом с ордой;
- текстура запекается в цвет вершин (игра читает COLOR_0), стальные грани -> материал metal;
- кости Head/LeftHand/RightHand -> head/hand_l/hand_r (соглашение игры);
- оружие и инструменты — ОТДЕЛЬНЫЕ меши, привязанные к костям: sword_hand/pick_hand
  (в руках) и sword_belt/crossbow_back/pick_back (укладка на теле). Игра показывает
  пару в зависимости от действия: attack -> sword_hand, shoot -> crossbow_hand,
  work -> pick_hand, иначе укладка;
- анимации: Walking -> walk, Running -> run; authored: idle/attack/shoot/work/death
  (в исходнике их нет — только бег и ходьба);
- ключ "poses" рисует пробные кадры всех анимаций в .preview/.
"""

import math
import os
import sys

import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import (  # noqa: E402
    MAT, METAL, P, box, cone, cyl, export, join, limb, move, paint, preview,
    prism, reset, sphere,
)

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = os.path.abspath(ARGS[0])
NAME = ARGS[1]

reset()
scene = bpy.context.scene
scene.render.fps = 30
bpy.ops.import_scene.gltf(filepath=SRC)

arm = next(o for o in scene.objects if o.type == "ARMATURE")
body = next(o for o in scene.objects if o.type == "MESH" and o.name.startswith("char"))
for o in [o for o in scene.objects if o.type == "MESH" and o != body]:
    print("ЛИШНИЙ МЕШ, УДАЛЯЮ:", o.name)
    bpy.data.objects.remove(o, do_unlink=True)

dim = body.dimensions
print("РАЗМЕРЫ ТЕЛА: %.2f x %.2f x %.2f м" % (dim.x, dim.y, dim.z))

# Рост героя поднят на 12%: рядом с ордой (орк 2,1 м, рыцарь 2,0 м) человек
# в 1,8 м читался мелким. Множитель запекается в данные тем же transform_apply,
# что и импортный 0.01 ниже, поэтому скининг не страдает; сдвиги костей в
# готовых клипах и авторские сдвиги таза растим тем же числом (см. ниже).
GROW = 1.12
arm.scale *= GROW

# Модель от Meshy идёт с масштабом 0.01 на арматуре — при переносе в Godot
# разваливается скининг. Запекаем преобразование объекта в данные: масштаб 1,
# кости и геометрия в метрах (как у всех игровых моделей).
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
body.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# у готовых действий (Walking/Running) сдвиги костей — в старых единицах,
# их тоже в метры, и сразу под множитель роста: таз в клипах ходит пропорционально телу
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
                kp.co.y *= 0.01 * GROW
                kp.handle_left.y *= 0.01 * GROW
                kp.handle_right.y *= 0.01 * GROW
            fc.update()

# Модель смотрит в -Y (проверено кадрами), а игровые модели — в +Y:
# переворачиваем объект арматуры вместе с детьми; кости, анимации и привязки не трогаем.
FLIP = Matrix.Rotation(math.radians(180.0), 4, "Z")
arm.matrix_world = FLIP @ arm.matrix_world
F3 = FLIP.to_3x3()

# ---------- текстуры -> цвет вершин (как adapt_grok) ----------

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

# ---------- материалы: стальные грани -> metal ----------

# серый и яркий = сталь (шлем, наплечники, кольчуга); цветное (синий плюмаж,
# сюрко, кожа, лицо) остаётся matte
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

# ---------- кости ----------

for old, new in {"Head": "head", "LeftHand": "hand_l", "RightHand": "hand_r"}.items():
    if old in arm.data.bones:
        arm.data.bones[old].name = new
    vg = body.vertex_groups.get(old)  # сварка с именами групп: подстраховка
    if vg:
        vg.name = new
for check in ("head", "hand_l", "hand_r"):
    assert check in body.vertex_groups, "нет группы " + check
print("КОСТИ: head/hand_l/hand_r на месте, группы вершин совпали:",
      "hand_r" in body.vertex_groups, "hand_l" in body.vertex_groups, "head" in body.vertex_groups)

# повороты в покое: правая рука должна быть с минусом X (модель смотрит в +Y)
for bn in ("Hips", "hand_r", "hand_l", "head", "RightArm", "Spine", "Spine02"):
    b = arm.data.bones[bn]
    w = arm.matrix_world @ b.matrix_local.translation
    print("КОСТЬ %s: (%.2f %.2f %.2f)" % (bn, w.x, w.y, w.z))

# ---------- снаряжение ----------
# импортированное действие (Walking) держит скелет в ходьбе: убрать, чтобы
# поза совпала с покоем, пока ставим предметы
if arm.animation_data and arm.animation_data.action:
    arm.animation_data.action = None
    bpy.context.scene.frame_set(0)
    bpy.context.view_layer.update()

# Углы поворота предмета относительно кости/точки укладки (градусы, оси
# арматуры: X — наклон вперёд, Y — рыскание, Z — крен) — крутить по кадрам.
SWORD_CORR = (15.0, 0.0, 0.0)     # меч в кисти: клинок вниз, чуть вперёд
PICK_CORR = (195.0, 0.0, 0.0)     # кирка в той же кисти: древко вверх, головой за плечо
CROSS_CORR = (90.0, 0.0, 0.0)     # арбалет: древко вдоль кисти, лук вперёд


def sword_parts():
    return [
        cyl(0.022, 0.2, col=P.leather_dark, seg=10, rot=(90, 0, 0), at=(0, 0.0, 0)),
        sphere(0.035, at=(0, -0.115, 0), col=P.gold, seg=10, mat=MET),
        box((0.24, 0.045, 0.05), at=(0, 0.115, 0), col=P.gold, bevel=0.012, mat=MET),
        prism([(-0.03, 0), (0.03, 0), (0.03, 0.68), (0, 0.78), (-0.03, 0.68)], 0.018,
              at=(0, 0.13, -0.009), col=P.steel, mat=MET, bevel=0.006),
    ]


def crossbow_parts():
    parts = [
        box((0.05, 0.5, 0.055), at=(0, 0.12, 0.02), col=P.wood, bevel=0.012),
        box((0.52, 0.04, 0.03), at=(0, 0.33, 0.03), col=P.iron, bevel=0.01, mat=MET),
        box((0.012, 0.012, 0.012), at=(0, 0.1, 0.05), col=P.rope, bevel=0),
    ]
    for sx in (-1.0, 1.0):
        parts.append(limb((sx * 0.26, 0.33, 0.03), (0, 0.1, 0.05), 0.006, col=P.rope, seg=5))
        parts.append(box((0.06, 0.035, 0.035), at=(sx * 0.25, 0.3, 0.03),
                         col=P.iron, bevel=0.008, rot=(0, 0, sx * 25), mat=MET))
    parts.append(cyl(0.01, 0.34, col=P.steel, seg=6, rot=(90, 0, 0), at=(0, 0.26, 0.055), mat=MET))
    return parts


def pick_parts():
    # рукоять целиком вокруг начала координат: кисть держит середину древка,
    # головка наверху у +Y
    parts = [
        cyl(0.021, 0.85, col=P.wood_dark, seg=10, rot=(90, 0, 0), at=(0, 0.0, 0)),
        cone(0.05, 0.28, at=(-0.2, 0.34, 0), rot=(0, -90, 0), col=P.iron, mat=MET),
        cone(0.05, 0.28, at=(0.2, 0.34, 0), rot=(0, 90, 0), col=P.iron, mat=MET),
        cyl(0.034, 0.07, col=P.iron, seg=10, rot=(90, 0, 0), at=(0, 0.34, 0), mat=MET),
    ]
    return parts


def skin(ob, bone):
    """Привязать готовый меш к кости: группа 1.0 и модификатор арматуры."""
    g = ob.vertex_groups.new(name=bone)
    g.add(range(len(ob.data.vertices)), 1.0, "REPLACE")
    ob.parent = arm
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    return ob


def corr_mat(deg):
    return Euler([math.radians(a) for a in deg], "XYZ").to_matrix().to_4x4()


# Арматура от Meshy импортируется с масштабом 0.01: работаем в её локальных
# единицах (сантиметроподобных), иначе смещения и геометрия сжимаются в 100 раз.
S = 1.0 / arm.matrix_world.to_scale().x
print("МАСШТАБ АРМАТУРЫ: %.4f, работаем в её единицах x%.0f" % (1.0 / S, S))


def place_hand(parts, bone, corr):
    ob = join(parts, bone + "_tool")
    skin(ob, bone)
    ob.matrix_basis = arm.data.bones[bone].matrix_local @ corr_mat(corr) @ \
        Matrix.Diagonal((S, S, S, 1.0))
    return ob


def place_stow(parts, name, base_bone, offset, corr):
    # offset — смещение в метрах в осях АРМАТУРЫ (X вправо, Y вперёд, Z вверх)
    # от головы кости-носителя; растим с телом (GROW), чтобы укладка сидела
    # относительно корпуса так же, как сидела на прежнем росте
    ob = join(parts, name)
    skin(ob, base_bone)
    at = arm.data.bones[base_bone].matrix_local.translation + Vector(offset) * (S * GROW)
    ob.matrix_basis = Matrix.Translation(at) @ corr_mat(corr) @ \
        Matrix.Diagonal((S, S, S, 1.0))
    return ob


place_hand(sword_parts(), "hand_r", SWORD_CORR).name = "sword_hand"
pick_ob = place_hand(pick_parts(), "hand_r", PICK_CORR)
pick_ob.name = "pick_hand"
place_hand(crossbow_parts(), "hand_l", CROSS_CORR).name = "crossbow_hand"
# укладка: меч на левом бедре, арбалет и кирка на спине.
# Оси арматуры: после FLIP спина у +Y, низ у -Z; углы — как в world, но corr
# у stow применяется в осях арматуры (Z-наклон визуально зеркалится).
place_stow(sword_parts(), "sword_belt", "Hips", (0.17, 0.0, -0.10), (-90.0, 0.0, -8.0))
place_stow(crossbow_parts(), "crossbow_back", "Hips", (0.0, 0.16, 0.20), (65.0, 0.0, -40.0))
place_stow(pick_parts(), "pick_back", "Hips", (0.0, 0.14, 0.10), (55.0, 0.0, 35.0))

for ob in scene.objects:
    if ob.type == "MESH" and ob.name in (
            "sword_hand", "pick_hand", "crossbow_hand", "sword_belt",
            "crossbow_back", "pick_back"):
        dg = bpy.context.evaluated_depsgraph_get()
        ev = ob.evaluated_get(dg)
        bb = [ev.matrix_world @ Vector(c) for c in ev.bound_box]
        c = sum(bb, Vector()) / 8
        print("ОРУЖИЕ %s: центр (%.2f %.2f %.2f), лок (%.2f %.2f %.2f), scale %s" % (
            ob.name, c.x, c.y, c.z, ob.location.x, ob.location.y, ob.location.z,
            tuple(round(s, 3) for s in ob.scale)))

# ---------- анимации ----------

def pose_action(name, length, keys, loop=True):
    """По образцу kit.Rig.action: углы вокруг осей МОДЕЛИ (как в Rig: +X — конечность
    вперёд, +Z — влево), 'Hips.loc' — сдвиг таза в метрах исходного роста
    (подгонялся по кадрам до GROW, поэтому растим вместе с телом)."""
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
                pb.location = rest.inverted() @ (F3 @ Vector(value) * GROW)
                pb.keyframe_insert("location", frame=frame)
            else:
                # углы задаём в мировых осях (модель после FLIP смотрит в +Y),
                # в пространство арматуры переводим сопряжением поворотом F3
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


acts = {a.name: a for a in bpy.data.actions}
if "Walking" in acts:
    acts["Walking"].name = "walk"
if "Running" in acts:
    acts["Running"].name = "run"

pose_action("idle", 40, {
    "Spine": [(0, (0, 0, 0)), (20, (2.5, 0, 1.5)), (40, (0, 0, 0))],
    "Spine02": [(0, (0, 0, 0)), (20, (2, 0, -1)), (40, (0, 0, 0))],
    "head": [(0, (0, 0, 0)), (20, (-2, 0, 0)), (40, (0, 0, 0))],
    "RightArm": [(0, (0, 0, 0)), (20, (3, 0, 2)), (40, (0, 0, 0))],
    "LeftArm": [(0, (0, 0, 0)), (20, (3, 0, -2)), (40, (0, 0, 0))],
})

pose_action("attack", 18, {
    "RightArm": [(0, (0, 0, 0)), (4, (-155, 0, -15)), (8, (45, 0, -5)), (12, (38, 0, 0)), (18, (0, 0, 0))],
    "RightForeArm": [(0, (0, 0, 0)), (4, (-30, 0, 0)), (8, (-8, 0, 0)), (18, (0, 0, 0))],
    "Spine02": [(0, (0, 0, 0)), (4, (-10, 0, -20)), (8, (14, 0, 14)), (18, (0, 0, 0))],
    "Hips": [(0, (0, 0, 0)), (4, (0, 0, -18)), (8, (0, 0, 10)), (18, (0, 0, 0))],
    "LeftArm": [(0, (0, 0, 0)), (4, (-20, 0, 10)), (8, (15, 0, 0)), (18, (0, 0, 0))],
})

pose_action("shoot", 24, {
    "LeftArm": [(0, (0, 0, 0)), (6, (82, 0, -8)), (16, (82, 0, -8)), (20, (74, 0, -8)), (24, (0, 0, 0))],
    "LeftForeArm": [(0, (0, 0, 0)), (6, (-12, 0, 0)), (24, (0, 0, 0))],
    "RightArm": [(0, (0, 0, 0)), (6, (62, 0, 25)), (16, (62, 0, 25)), (18, (50, 0, 25)), (24, (0, 0, 0))],
    "RightForeArm": [(0, (0, 0, 0)), (6, (-45, 0, 0)), (24, (0, 0, 0))],
    "head": [(0, (0, 0, 0)), (6, (-8, 0, 0)), (24, (0, 0, 0))],
})

pose_action("work", 32, {
    "RightArm": [(0, (0, 0, 0)), (10, (-170, 0, -10)), (17, (60, 0, 0)), (22, (55, 0, 0)), (32, (0, 0, 0))],
    "RightForeArm": [(0, (0, 0, 0)), (10, (-25, 0, 0)), (17, (-5, 0, 0)), (32, (0, 0, 0))],
    "LeftArm": [(0, (0, 0, 0)), (10, (-125, 0, 25)), (17, (30, 0, 10)), (32, (0, 0, 0))],
    "Spine02": [(0, (0, 0, 0)), (10, (-14, 0, 0)), (17, (30, 0, 0)), (32, (0, 0, 0))],
    "Hips.loc": [(0, (0, 0, 0)), (17, (0, 0, -0.05)), (32, (0, 0, 0))],
})

pose_action("death", 36, {
    "Hips": [(0, (0, 0, 0)), (10, (0, 0, 0)), (30, (-75, 0, 0)), (36, (-78, 0, 0))],
    "Hips.loc": [(0, (0, 0, 0)), (30, (0, -0.42, -0.62)), (36, (0, -0.45, -0.68))],
    "Spine02": [(0, (0, 0, 0)), (20, (-25, 0, 0)), (36, (-12, 0, 0))],
    "RightLeg": [(0, (0, 0, 0)), (12, (-40, 0, 0)), (36, (15, 0, 0))],
    "LeftLeg": [(0, (0, 0, 0)), (12, (-40, 0, 0)), (36, (15, 0, 0))],
    "RightArm": [(0, (0, 0, 0)), (24, (-55, 0, -35)), (36, (-60, 0, -40))],
    "LeftArm": [(0, (0, 0, 0)), (24, (-55, 0, 35)), (36, (-60, 0, 40))],
    "head": [(0, (0, 0, 0)), (30, (20, 0, 0)), (36, (20, 0, 0))],
}, loop=False)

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

    shot("hero_meshy_rest")
    shot("hero_meshy_attack", "attack", 7, yaw=45, pitch=25)
    shot("hero_meshy_shoot", "shoot", 12, yaw=20, pitch=15)
    shot("hero_meshy_work", "work", 14, yaw=45, pitch=25)
    shot("hero_meshy_death", "death", 33, yaw=30, pitch=45)
    shot("hero_meshy_walk", "walk", 8, yaw=60, pitch=18)

if "gear" in ARGS:
    # по одному предмету крупно, чтобы настроить укладку
    WEAPONS = ["sword_hand", "pick_hand", "crossbow_hand",
               "sword_belt", "crossbow_back", "pick_back"]
    allw = [o for o in scene.objects if o.type == "MESH" and o.name in WEAPONS]
    for ob in allw:
        for o in allw:
            o.hide_render = o != ob
        if ob.name.endswith("_back") or ob.name.endswith("_belt"):
            preview("hero_meshy_gear_" + ob.name, objs=[body, ob], yaw=200.0, pitch=14.0, zoom=1.3)
            preview("hero_meshy_gear_" + ob.name + "_side", objs=[body, ob], yaw=90.0, pitch=10.0, zoom=1.3)
        else:
            preview("hero_meshy_gear_" + ob.name, objs=[body, ob], yaw=35.0, pitch=14.0, zoom=1.3)
    for o in allw:
        o.hide_render = False
