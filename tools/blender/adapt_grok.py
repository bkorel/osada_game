"""Адаптация модели от Грока под игру.
tools/blender.sh adapt_grok.py <вход.glb> <имя-в-assets> [цель-треугольников=6000]

- децимация до цели (игровые модели 1–3 тыс. тр., гроковские ~50 тыс.);
- текстуры запекаются в цвет вершин (игра читает только COLOR_0), материалы сводятся к matte/metal;
- кости Head/Hand.L/Hand.R -> head/hand_l/hand_r (соглашение игры);
- анимации -> idle/walk/attack/death: Aim+Shoot склеиваются в attack, Head_Turn -> head_turn.
"""

import os
import sys

import bpy  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import export  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = os.path.abspath(ARGS[0])
NAME = ARGS[1]
TARGET = int(ARGS[2]) if len(ARGS) > 2 else 6000

BONES = {"Head": "head", "Hand.L": "hand_l", "Hand.R": "hand_r"}
ACTIONS = {"Idle": "idle", "Walk": "walk", "Death": "death", "Head_Turn": "head_turn"}
ATTACK_PARTS = ["Aim", "Shoot"]  # склеиваются в attack в этом порядке

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)

arm = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]

# ---------- текстуры -> цвет вершин ----------

import numpy as np  # noqa: E402

def _lin(c):
    # как kit.rgb: игра ждёт линейные значения, а image.pixels отдаёт sRGB
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def slot_source(mat):
    """Картинка базового цвета или ровный цвет из ноды (ровный уже линейный)."""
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


img_cache = {}

def img_pixels(img):
    # полное разрешение: на уменьшенной копии края UV-островов размываются в царапины
    if img not in img_cache:
        w, h = img.size
        arr = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        img_cache[img] = (w, h, arr.reshape(h, w, 4))
    return img_cache[img]


for ob in meshes:
    me = ob.data
    col_attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    me.color_attributes.active_color = col_attr
    uv = me.uv_layers.active
    srcs = [slot_source(s.material) for s in ob.material_slots]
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


# ---------- децимация ----------

# у гроковских мешей вершины на стыках раздублированы: без сварки collapse рвёт дыры
import bmesh  # noqa: E402
for ob in meshes:
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(ob.data)
    bm.free()

total = sum(len(o.data.polygons) for o in meshes)
ratio = min(1.0, TARGET / max(total, 1))
for ob in meshes:
    if ratio < 1.0:
        mod = ob.modifiers.new("_decim", "DECIMATE")
        mod.ratio = ratio
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier=mod.name)
print("ДЕЦИМАЦИЯ: %d -> %d тр." % (total, sum(len(o.data.polygons) for o in meshes)))

# материалы под игру: Models.fix подменяет по имени
matte = bpy.data.materials.new("matte")
metal = bpy.data.materials.new("metal")
for ob in meshes:
    for slot in ob.material_slots:
        src_name = (slot.material.name if slot.material else "").lower()
        slot.material = metal if ("steel" in src_name or "metal" in src_name) else matte

# ---------- кости ----------

for old, new in BONES.items():
    if old in arm.data.bones:
        arm.data.bones[old].name = new

# ---------- анимации ----------

acts = {a.name: a for a in bpy.data.actions}


def all_fcurves(act):
    """Кривые действия и в старом, и в слоёном (Blender 4.4+) виде."""
    out = []
    legacy = getattr(act, "fcurves", None)
    if legacy:
        out.extend(legacy)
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


def first_bag(act):
    for layer in getattr(act, "layers", []) or []:
        for strip in getattr(layer, "strips", []) or []:
            bags = getattr(strip, "channelbags", None)
            if bags and len(bags):
                return bags[0]
            if hasattr(strip, "channelbag"):
                for slot in getattr(act, "slots", []) or []:
                    bag = strip.channelbag(slot)
                    if bag:
                        return bag
    return None


def end_frame(act):
    return max((kp.co.x for fc in all_fcurves(act) for kp in fc.keyframe_points), default=1.0)


attack = None
if all(p in acts for p in ATTACK_PARTS):
    # attack = Aim, потом Shoot: копия первого действия, ключи второго дописаны в хвост
    aim, shoot = acts[ATTACK_PARTS[0]], acts[ATTACK_PARTS[1]]
    attack = aim.copy()
    attack.name = "attack"
    off = end_frame(aim)
    bag = first_bag(attack)
    have = {(fc.data_path, fc.array_index): fc for fc in all_fcurves(attack)}
    for fc in all_fcurves(shoot):
        nfc = have.get((fc.data_path, fc.array_index))
        if nfc is None:
            nfc = bag.fcurves.new(fc.data_path, index=fc.array_index, action_group=fc.group.name if fc.group else "")
            have[(fc.data_path, fc.array_index)] = nfc
        n0 = len(nfc.keyframe_points)
        nfc.keyframe_points.add(len(fc.keyframe_points))
        for i, kp in enumerate(fc.keyframe_points):
            nfc.keyframe_points[n0 + i].co = (kp.co.x + off, kp.co.y)
            nfc.keyframe_points[n0 + i].interpolation = "LINEAR"
        nfc.update()

for old, new in ACTIONS.items():
    if old in acts:
        acts[old].name = new
for part in ATTACK_PARTS:
    if part in acts:
        bpy.data.actions.remove(acts[part])

# всё оставшееся — в NLA, чтобы экспортер ACTIONS подхватил
if arm.animation_data is None:
    arm.animation_data_create()
ad = arm.animation_data
ad.action = None
for act in bpy.data.actions:
    track = ad.nla_tracks.new()
    track.name = act.name
    track.strips.new(act.name, 1, act)
    track.mute = True

export(NAME, arm)
print("АДАПТАЦИЯ ГОТОВА: %s.glb" % NAME)
