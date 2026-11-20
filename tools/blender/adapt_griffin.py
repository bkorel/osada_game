"""Адаптация грифона от Meshy: уменьшить полигоны, запечь текстуру, добавить кости крыльев и анимации.
tools/blender.sh adapt_griffin.py <вход.glb> <имя-в-assets>
"""
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import MAT, export, preview, reset

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = os.path.abspath(ARGS[0])
NAME = ARGS[1]

reset()
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=SRC)

meshes = [o for o in scene.objects if o.type == "MESH"]
assert len(meshes) == 1, "ожидался один меш, нашлось %d" % len(meshes)
body = meshes[0]

# уменьшаем полигоны
mod = body.modifiers.new("decimate", "DECIMATE")
mod.ratio = 10000.0 / len(body.data.polygons)
bpy.context.view_layer.objects.active = body
bpy.ops.object.modifier_apply(modifier=mod.name)
print("УМЕНЬШЕНО: %d полигонов" % len(body.data.polygons))

# запекаем текстуру в цвет вершин
import numpy as np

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
    for li in poly.loop_indices:
        if img and uv:
            w, h, arr = img_pixels(img)
            u, v = uv.data[li].uv
            x = min(int((u % 1.0) * w), w - 1)
            y = min(int((v % 1.0) * h), h - 1)
            col_attr.data[li].color = (_lin(float(arr[y, x, 0])), _lin(float(arr[y, x, 1])), _lin(float(arr[y, x, 2])), 1.0)
        else:
            col_attr.data[li].color = flat

MATTE = MAT()
me.materials.clear()
me.materials.append(MATTE)

# масштабируем до размаха крыльев ~5 м
body_bound = [body.matrix_world @ Vector(c) for c in body.bound_box]
lo = Vector((min(v.x for v in body_bound), min(v.y for v in body_bound), min(v.z for v in body_bound)))
hi = Vector((max(v.x for v in body_bound), max(v.y for v in body_bound), max(v.z for v in body_bound)))
size = hi - lo
if size.x < 3.0:
    scale = 5.0 / size.x
    body.scale = (scale, scale, scale)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    body_bound = [body.matrix_world @ Vector(c) for c in body.bound_box]
    lo = Vector((min(v.x for v in body_bound), min(v.y for v in body_bound), min(v.z for v in body_bound)))
    hi = Vector((max(v.x for v in body_bound), max(v.y for v in body_bound), max(v.z for v in body_bound)))
    size = hi - lo
    print("МАСШТАБ: %.2f, новый размер %.2f x %.2f x %.2f" % (scale, size.x, size.y, size.z))
center = (lo + hi) * 0.5

# создаём скелет
bpy.ops.object.select_all(action="DESELECT")
arm_data = bpy.data.armatures.new("Armature")
arm = bpy.data.objects.new("Armature", arm_data)
scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
arm.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")

def add_bone(name, head, tail, parent=None):
    b = arm_data.edit_bones.new(name)
    b.head = head
    b.tail = tail
    if parent:
        b.parent = parent
    return b

print("РАЗМЕР: %.2f x %.2f x %.2f, центр %.2f %.2f %.2f" % (size.x, size.y, size.z, center.x, center.y, center.z))

root = add_bone("root", (0, 0, center.z), (0, 0, center.z + size.z * 0.1))
wing_l = add_bone("wing_l", (0, 0, center.z), (-size.x * 0.25, 0, center.z), root)
wing_r = add_bone("wing_r", (0, 0, center.z), (size.x * 0.25, 0, center.z), root)
bpy.ops.object.mode_set(mode="OBJECT")

# привязываем крылья
body.parent = arm
body.parent_type = "ARMATURE"
vg_root = body.vertex_groups.new(name="root")
vg_l = body.vertex_groups.new(name="wing_l")
vg_r = body.vertex_groups.new(name="wing_r")

threshold = size.x * 0.15
for v in body.data.vertices:
    wco = body.matrix_world @ v.co
    if abs(wco.x - center.x) < threshold:
        vg_root.add([v.index], 1.0, "REPLACE")
    elif wco.x < center.x:
        vg_l.add([v.index], 1.0, "REPLACE")
    else:
        vg_r.add([v.index], 1.0, "REPLACE")

# анимации
scene.render.fps = 30

def insert_rot(bone_name, frame, angle_deg, axis="Y"):
    pbone = arm.pose.bones[bone_name]
    pbone.rotation_mode = "XYZ"
    if axis == "Y":
        pbone.rotation_euler = (0, math.radians(angle_deg), 0)
    elif axis == "X":
        pbone.rotation_euler = (math.radians(angle_deg), 0, 0)
    pbone.keyframe_insert("rotation_euler", frame=frame)

def insert_loc(bone_name, frame, offset):
    pbone = arm.pose.bones[bone_name]
    pbone.location = offset
    pbone.keyframe_insert("location", frame=frame)

def make_act(name, keys):
    act = bpy.data.actions.new(name)
    arm.animation_data_create()
    arm.animation_data.action = act
    for frame, wl, wr, rx, rz in keys:
        insert_rot("wing_l", frame, wl)
        insert_rot("wing_r", frame, wr)
        insert_rot("root", frame, rx, axis="X")
        insert_loc("root", frame, (0, 0, rz))
    return act

# idle: медленные взмахи
keys_idle = []
for f in (0, 10, 20, 30, 40):
    t = f / 40.0 * 2 * math.pi
    keys_idle.append((f, -math.sin(t) * 10, math.sin(t) * 10, 0, math.sin(t * 2) * 0.05))
act_idle = make_act("idle", keys_idle)

# walk: быстрые взмахи
keys_walk = []
for f in (0, 5, 10, 15, 20):
    t = f / 20.0 * 2 * math.pi
    keys_walk.append((f, -math.sin(t) * 30, math.sin(t) * 30, 0, math.sin(t * 2) * 0.1))
act_walk = make_act("walk", keys_walk)

# attack: пике — наклон вперёд, крылья назад, потом резко вниз. 24 кадра = 0.8 с, удар на 12-м.
keys_attack = [
    (0, 0, 0, 0, 0),
    (4, -20, 20, 15, 0.2),
    (8, -40, 40, 45, -0.5),
    (12, -60, 60, 60, -1.0),
    (16, 0, 0, 30, -1.2),
    (20, -10, 10, 10, -0.5),
    (24, 0, 0, 0, 0),
]
act_attack = make_act("attack", keys_attack)

# death: падение — наклон вниз, крылья раскрыты
keys_death = [
    (0, 0, 0, 0, 0),
    (10, -10, 10, 30, -0.5),
    (20, -20, 20, 60, -1.0),
    (30, -15, 15, 90, -2.0),
]
act_death = make_act("death", keys_death)

# NLA
ad = arm.animation_data
ad.action = None
for track in list(ad.nla_tracks):
    ad.nla_tracks.remove(track)
for act in (act_idle, act_walk, act_attack, act_death):
    t = ad.nla_tracks.new()
    t.name = act.name
    t.strips.new(act.name, 1, act)
    t.mute = True
print("ACTIONS:", [a.name for a in bpy.data.actions])
print("NLA:", [(t.name, len(t.strips)) for t in ad.nla_tracks])

# разворачиваем в +Y (Meshy смотрит в -Y)
arm.matrix_world = Matrix.Rotation(math.radians(180.0), 4, "Z") @ arm.matrix_world

export(NAME, arm)
print("АДАПТАЦИЯ ГОТОВА: %s.glb" % NAME)

# превью
rig = type("R", (), {"ob": arm})()
ad.action = None
for act_name in ("idle", "walk", "attack", "death"):
    preview(NAME + "_" + act_name, rig=rig, action=act_name, frame=0, yaw=30.0, pitch=18.0, size=(480, 600))
