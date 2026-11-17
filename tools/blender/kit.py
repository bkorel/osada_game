"""Осада: общий набор для сборки моделей в Blender без окна.

Соглашения
- Метры. Z вверх. Перёд модели смотрит в +Y (в Godot это -Z), право модели — +X.
- Опорная точка модели — на земле, в центре.
- Цвет хранится в вершинах (атрибут "Col"), материалов три: матовый, металл, свечение.
- Каждая функция-примитив возвращает объект с геометрией уже в нужном месте
  (у объекта единичное преобразование), их потом склеивает join().

Запуск: Blender -b --factory-startup -P tools/blender/<скрипт>.py
"""

import math
import os
import random

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils import noise as mnoise

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "models")
PREVIEW = os.path.join(ROOT, ".preview")
os.makedirs(OUT, exist_ok=True)


# ---------- цвет ----------

def _lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def rgb(col):
    """'#rrggbb' или (r, g, b) в sRGB -> линейный (r, g, b)."""
    if isinstance(col, str):
        col = col.lstrip("#")
        col = tuple(int(col[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    return tuple(_lin(c) for c in col[:3])


def mix(a, b, t):
    """Смешать два цвета sRGB, вернуть '#rrggbb'."""
    def parse(c):
        if isinstance(c, str):
            c = c.lstrip("#")
            return [int(c[i:i + 2], 16) for i in (0, 2, 4)]
        return [int(x * 255) for x in c[:3]]
    pa, pb = parse(a), parse(b)
    return "#%02x%02x%02x" % tuple(int(round(pa[i] + (pb[i] - pa[i]) * t)) for i in range(3))


class P:
    """Палитра проекта."""
    stone_light = "#a8a297"
    stone = "#8b867c"
    stone_dark = "#6a665f"
    stone_shadow = "#4c4945"
    moss = "#66783f"
    wood = "#8c5c35"
    wood_light = "#b4844f"
    wood_dark = "#5c3a22"
    thatch = "#c9a455"
    roof_red = "#9c3b2c"
    roof_blue = "#34507e"
    iron = "#4d5258"
    steel = "#b3bac2"
    gold = "#dba63e"
    brass = "#b0823a"
    leather = "#74492b"
    leather_dark = "#4a2e1c"
    cloth_blue = "#2e62c4"
    cloth_red = "#c0352b"
    cloth_white = "#e6dfd0"
    cloth_dark = "#33313a"
    skin = "#e2aa84"
    skin_dark = "#a8714e"
    bone = "#e3dcc4"
    rope = "#b39a63"
    leaf = "#4c8a3a"
    leaf_dark = "#2f6230"
    leaf_light = "#7fb04a"
    pine = "#2f5d3c"
    bark = "#5a4030"
    dirt = "#7a5d3f"
    black = "#1c1b1f"
    white = "#f2efe6"
    fire = "#ff9a2e"
    crystal = "#6fe3ff"


# ---------- материалы ----------

def _material(name, metallic, rough):
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    vc = tree.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    tree.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    return mat


def MAT():
    return _material("matte", 0.0, 0.82)


def METAL():
    return _material("metal", 0.85, 0.38)


def LEATHER():
    """Кожа: мягкий блеск между матом и металлом. В Godot пару пишет Models.fix."""
    return _material("leather", 0.0, 0.55)


def CLOTH():
    """Ткань: в Godot к ней добавляется светлый обод по контуру (Models.fix)."""
    return _material("cloth", 0.0, 0.8)


def glow(name, col, strength=4.0):
    """Светящийся материал постоянного цвета (кристаллы, глаза, огонь)."""
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    c = rgb(col)
    bsdf.inputs["Base Color"].default_value = (c[0], c[1], c[2], 1.0)
    bsdf.inputs["Emission Color"].default_value = (c[0], c[1], c[2], 1.0)
    bsdf.inputs["Emission Strength"].default_value = strength
    bsdf.inputs["Roughness"].default_value = 0.3
    return mat


# ---------- сцена ----------

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30
    scene.unit_settings.system = "METRIC"
    return scene


def _xf(at=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    if isinstance(scale, (int, float)):
        scale = (scale, scale, scale)
    r = Euler([math.radians(a) for a in rot], "XYZ").to_matrix().to_4x4()
    s = Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
    return Matrix.Translation(at) @ r @ s


def _finish(bm, name, col, mat, smooth, at=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    bm.normal_update()
    thr = math.radians(smooth) if smooth else 0.0
    for f in bm.faces:
        f.smooth = bool(smooth)
    if smooth:
        for e in bm.edges:
            if len(e.link_faces) == 2:
                e.smooth = e.calc_face_angle(0.0) <= thr
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.transform(_xf(at, rot, scale))
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    me.materials.append(mat or MAT())
    paint(ob, col)
    return ob


def paint(ob, col):
    """Залить весь объект одним цветом."""
    me = ob.data
    attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    c = rgb(col)
    attr.data.foreach_set("color", [c[0], c[1], c[2], 1.0] * len(me.loops))
    me.color_attributes.active_color = attr
    return ob


def paint_faces(ob, fn):
    """fn(центр_грани: Vector, нормаль: Vector) -> цвет или None (оставить)."""
    me = ob.data
    attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for poly in me.polygons:
        col = fn(poly.center, poly.normal)
        if col is None:
            continue
        c = rgb(col)
        for li in poly.loop_indices:
            attr.data[li].color = (c[0], c[1], c[2], 1.0)
    return ob


def paint_grad(ob, low, high, axis=2):
    """Плавный переход цвета вдоль оси (по вершинам)."""
    me = ob.data
    attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    vals = [v.co[axis] for v in me.vertices]
    lo, hi = min(vals), max(vals)
    span = (hi - lo) or 1.0
    a, b = rgb(low), rgb(high)
    for loop in me.loops:
        t = (me.vertices[loop.vertex_index].co[axis] - lo) / span
        attr.data[loop.index].color = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, 1.0)
    return ob


def shade(ob, value, rng=None):
    """Случайно осветлить/затемнить цвет объекта целиком: value 0.1 = ±10%."""
    rng = rng or random
    k = 1.0 + rng.uniform(-value, value)
    attr = ob.data.color_attributes.get("Col")
    for d in attr.data:
        c = d.color
        d.color = (min(c[0] * k, 1.0), min(c[1] * k, 1.0), min(c[2] * k, 1.0), 1.0)
    return ob


# ---------- примитивы ----------

def box(size, at=(0, 0, 0), col=P.stone, bevel=0.02, seg=2, rot=(0, 0, 0), mat=None, base=False, smooth=40, name="box"):
    """Брусок size=(x, y, z). base=True: at — центр нижней грани."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    if bevel > 0:
        b = min(bevel, min(size) * 0.45)
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=b, offset_type="OFFSET", segments=seg, profile=0.5, affect="EDGES")
    if base:
        bmesh.ops.translate(bm, vec=(0, 0, size[2] * 0.5), verts=bm.verts)
    return _finish(bm, name, col, mat, smooth, at, rot)


def cyl(r, h, at=(0, 0, 0), col=P.stone, r2=None, seg=20, rot=(0, 0, 0), mat=None, base=False, bevel=0.0, smooth=40, name="cyl"):
    """Цилиндр/усечённый конус вдоль Z. r — нижний радиус, r2 — верхний."""
    bm = bmesh.new()
    top = r if r2 is None else r2
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=seg, radius1=r, radius2=max(top, 0.0001), depth=h)
    if bevel > 0:
        rim = [e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-6]
        bmesh.ops.bevel(bm, geom=rim, offset=bevel, offset_type="OFFSET", segments=2, profile=0.5, affect="EDGES")
    if base:
        bmesh.ops.translate(bm, vec=(0, 0, h * 0.5), verts=bm.verts)
    return _finish(bm, name, col, mat, smooth, at, rot)


def sphere(r, at=(0, 0, 0), col=P.stone, scale=(1, 1, 1), seg=16, rot=(0, 0, 0), mat=None, smooth=180, name="sphere"):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=max(seg // 2, 4), radius=r)
    return _finish(bm, name, col, mat, smooth, at, rot, scale)


def lathe(profile, at=(0, 0, 0), col=P.stone, seg=20, rot=(0, 0, 0), scale=(1, 1, 1), mat=None, smooth=50, name="lathe", cap=True):
    """Тело вращения вокруг Z. profile = [(радиус, z), ...] снизу вверх; радиус 0 закрывает торец в точку.
    cap=False оставляет торцы открытыми (кольца, трубы, замкнутые профили)."""
    bm = bmesh.new()
    rings = []
    for r, z in profile:
        if r <= 1e-6:
            rings.append([bm.verts.new((0, 0, z))])
        else:
            rings.append([bm.verts.new((r * math.cos(math.tau * i / seg), r * math.sin(math.tau * i / seg), z)) for i in range(seg)])
    for a, b in zip(rings, rings[1:]):
        if len(a) == 1 and len(b) == 1:
            continue
        for i in range(seg):
            j = (i + 1) % seg
            if len(a) == 1:
                bm.faces.new((a[0], b[i], b[j]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[j], b[0]))
            else:
                bm.faces.new((a[i], a[j], b[j], b[i]))
    if cap and len(rings[0]) > 1:
        bm.faces.new(rings[0])
    if cap and len(rings[-1]) > 1:
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return _finish(bm, name, col, mat, smooth, at, rot, scale)


def limb(p0, p1, r0, r1=None, col=P.skin, seg=12, mat=None, flat=1.0, name="limb"):
    """Капсула-конечность от точки p0 к p1 с радиусами r0 и r1. flat<1 сплющивает по толщине."""
    p0, p1 = Vector(p0), Vector(p1)
    r1 = r0 if r1 is None else r1
    length = (p1 - p0).length
    prof = []
    steps = 4
    for k in range(steps + 1):
        a = -math.pi / 2 + (math.pi / 2) * k / steps
        prof.append((r0 * math.cos(a), r0 * math.sin(a)))
    for k in range(steps + 1):
        a = (math.pi / 2) * k / steps
        prof.append((r1 * math.cos(a), length + r1 * math.sin(a)))
    prof[0] = (0.0, prof[0][1])
    prof[-1] = (0.0, prof[-1][1])
    ob = lathe(prof, col=col, seg=seg, mat=mat, smooth=180, name=name, scale=(1.0, flat, 1.0))
    quat = Vector((0, 0, 1)).rotation_difference((p1 - p0).normalized())
    ob.data.transform(Matrix.Translation(p0) @ quat.to_matrix().to_4x4())
    return ob


def cone(r, h, at=(0, 0, 0), col=P.roof_red, seg=20, rot=(0, 0, 0), mat=None, base=True, name="cone"):
    return lathe([(r, 0.0), (0.0, h)], at=at if base else (at[0], at[1], at[2] - h * 0.5), col=col, seg=seg, rot=rot, mat=mat, smooth=40, name=name)


def prism(points, h, at=(0, 0, 0), col=P.wood, rot=(0, 0, 0), mat=None, bevel=0.0, smooth=40, name="prism", seg=2):
    """Выдавить плоский многоугольник points=[(x, y), ...] вверх на h."""
    bm = bmesh.new()
    low = [bm.verts.new((x, y, 0.0)) for x, y in points]
    high = [bm.verts.new((x, y, h)) for x, y in points]
    n = len(points)
    bm.faces.new(low)
    bm.faces.new(high)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((low[i], low[j], high[j], high[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, offset_type="OFFSET", segments=seg, profile=0.5, affect="EDGES")
    return _finish(bm, name, col, mat, smooth, at, rot)


def rock(r, at=(0, 0, 0), col=P.stone, seed=0, scale=(1, 1, 0.75), rough=0.28, sub=2, flat_bottom=True, rot=(0, 0, 0), smooth=35, mat=None, name="rock"):
    """Валун: икосфера с шумом. Низ срезан, чтобы стоял на земле."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    off = Vector((seed * 13.7, seed * 7.3, seed * 3.1))
    for v in bm.verts:
        n = mnoise.noise(v.co * 1.4 + off) * rough + mnoise.noise(v.co * 3.1 + off) * rough * 0.35
        v.co = v.co * (1.0 + n)
        if flat_bottom and v.co.z < -0.45:
            v.co.z = -0.45
    bmesh.ops.scale(bm, vec=(r * scale[0], r * scale[1], r * scale[2]), verts=bm.verts)
    if flat_bottom:
        bmesh.ops.translate(bm, vec=(0, 0, 0.45 * r * scale[2]), verts=bm.verts)
    return _finish(bm, name, col, mat, smooth, at, rot)


def jitter(ob, amount, seed=0, freq=2.0):
    """Сдвинуть вершины по шуму — для неровного камня, дерева, ткани."""
    off = Vector((seed * 5.1, seed * 9.7, seed * 2.3))
    for v in ob.data.vertices:
        v.co += Vector(mnoise.noise_vector(v.co * freq + off)) * amount
    return ob


def move(ob, at=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    """Запечь перенос/поворот/масштаб в геометрию."""
    ob.data.transform(_xf(at, rot, scale))
    return ob


def copy(ob, at=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    dup = ob.copy()
    dup.data = ob.data.copy()
    bpy.context.scene.collection.objects.link(dup)
    return move(dup, at, rot, scale)


def mirror(ob):
    """Зеркальная копия по X (левая-правая сторона)."""
    dup = ob.copy()
    dup.data = ob.data.copy()
    bpy.context.scene.collection.objects.link(dup)
    dup.data.transform(Matrix.Diagonal((-1.0, 1.0, 1.0, 1.0)))
    dup.data.flip_normals()
    return dup


def join(objs, name):
    """Склеить объекты в один меш."""
    objs = [o for o in objs if o is not None]
    if len(objs) > 1:
        with bpy.context.temp_override(active_object=objs[0], object=objs[0], selected_objects=objs, selected_editable_objects=objs):
            bpy.ops.object.join()
    objs[0].name = name
    objs[0].data.name = name
    return objs[0]


def pivot(ob, at):
    """Перенести опорную точку объекта в точку at; геометрия остаётся на месте.
    Нужно для деталей, которые игра будет вращать сама (башня орудия, рычаг, створка)."""
    at = Vector(at)
    ob.data.transform(Matrix.Translation(-at))
    ob.location = ob.location + at
    return ob


def empty(name, at=(0, 0, 0)):
    """Пустой узел — корень составной модели."""
    ob = bpy.data.objects.new(name, None)
    ob.location = at
    bpy.context.scene.collection.objects.link(ob)
    return ob


def parent(child, par):
    """Сделать child потомком par, не сдвигая его в мире (у обоих только перенос, без поворота)."""
    bpy.context.view_layer.update()
    world = child.matrix_world.translation.copy()
    child.parent = par
    child.location = world - par.matrix_world.translation
    bpy.context.view_layer.update()
    return child


def named(ob, name):
    ob.name = name
    if ob.data:
        ob.data.name = name
    return ob


def tris(ob):
    ob.data.calc_loop_triangles()
    return len(ob.data.loop_triangles)


# ---------- скелет и анимация ----------

class Rig:
    """Скелет с жёсткой привязкой: каждая деталь целиком следует за одной костью.

    rig = Rig("hero"); rig.bone("hips", (0,0,.9), (0,0,1.1)); rig.add(obj, "hips"); rig.build()
    rig.action("walk", 24, {"thigh_r": [(0, (30,0,0)), (12, (-30,0,0)), (24, (30,0,0))]})
    Углы в градусах вокруг осей модели: +X — конечность, висящая вниз, идёт вперёд;
    +Z — поворот влево; у стоячих костей (спина, голова) наклон вперёд — это -X.
    """

    def __init__(self, name):
        self.name = name
        self.arm = bpy.data.armatures.new(name + "_arm")
        self.ob = bpy.data.objects.new(name, self.arm)
        bpy.context.scene.collection.objects.link(self.ob)
        self._bones = []
        self._parts = []
        self.mesh = None

    def bone(self, name, head, tail, parent=None):
        self._bones.append((name, Vector(head), Vector(tail), parent))
        return name

    def add(self, ob, bone):
        """Привязать объект (или список) к кости."""
        for o in (ob if isinstance(ob, (list, tuple)) else [ob]):
            if o is None:
                continue
            group = o.vertex_groups.new(name=bone)
            group.add(range(len(o.data.vertices)), 1.0, "REPLACE")
            self._parts.append(o)
        return ob

    def build(self):
        bpy.context.view_layer.objects.active = self.ob
        bpy.ops.object.mode_set(mode="EDIT")
        made = {}
        for name, head, tail, parent in self._bones:
            eb = self.arm.edit_bones.new(name)
            eb.head = head
            eb.tail = tail
            eb.roll = 0.0
            if parent:
                eb.parent = made[parent]
            made[name] = eb
        bpy.ops.object.mode_set(mode="OBJECT")
        self.mesh = join(self._parts, self.name + "_mesh")
        self.mesh.parent = self.ob
        mod = self.mesh.modifiers.new("Armature", "ARMATURE")
        mod.object = self.ob
        for pb in self.ob.pose.bones:
            pb.rotation_mode = "QUATERNION"
        self.ob.animation_data_create()
        return self

    def action(self, name, length, keys):
        """keys: {кость: [(кадр, (rx, ry, rz)), ...]}, ключ "кость.loc" задаёт сдвиг (x, y, z) в метрах."""
        ad = self.ob.animation_data
        act = bpy.data.actions.new(name)
        ad.action = act
        pose = self.ob.pose.bones
        for pb in pose:
            for frame in (0, length):
                pb.rotation_quaternion = (1, 0, 0, 0)
                pb.location = (0, 0, 0)
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                pb.keyframe_insert("location", frame=frame)
        for key, track in keys.items():
            is_loc = key.endswith(".loc")
            pb = pose[key[:-4] if is_loc else key]
            rest = pb.bone.matrix_local.to_3x3()
            prev = None
            for frame, value in track:
                if is_loc:
                    pb.location = rest.inverted() @ Vector(value)
                    pb.keyframe_insert("location", frame=frame)
                else:
                    world = Euler([math.radians(a) for a in value], "XYZ").to_matrix()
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


# ---------- экспорт и предпросмотр ----------

def export(name, objs):
    """Сохранить объекты (со всеми потомками) в assets/models/<name>.glb."""
    objs = objs if isinstance(objs, (list, tuple)) else [objs]
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objs:
        ob.select_set(True)
        for child in ob.children_recursive:
            child.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=False,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_optimize_animation_size=False,
    )
    count = sum(tris(o) for ob in objs for o in [ob] + list(ob.children_recursive) if o.type == "MESH")
    print("EXPORT %s  %d tris  %.0f kB" % (name, count, os.path.getsize(path) / 1024.0))
    return path


def preview(name, objs=None, yaw=35.0, pitch=28.0, size=(960, 720), frame=None, zoom=1.0, action=None, rig=None):
    """Снять картинку в .preview/<name>.png — чтобы посмотреть результат глазами."""
    os.makedirs(PREVIEW, exist_ok=True)
    scene = bpy.context.scene
    objs = objs or [o for o in scene.objects if o.type == "MESH"]
    if rig is not None and action is not None:
        ad = rig.ob.animation_data
        ad.action = bpy.data.actions[action]
        for track in ad.nla_tracks:
            track.mute = True
    if frame is not None:
        scene.frame_set(frame)
    bpy.context.view_layer.update()
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    deps = bpy.context.evaluated_depsgraph_get()
    for ob in objs:
        ev = ob.evaluated_get(deps)
        for corner in ev.bound_box:
            w = ev.matrix_world @ Vector(corner)
            lo = Vector((min(lo.x, w.x), min(lo.y, w.y), min(lo.z, w.z)))
            hi = Vector((max(hi.x, w.x), max(hi.y, w.y), max(hi.z, w.z)))
    center = (lo + hi) * 0.5
    radius = max((hi - lo).length * 0.5, 0.3)
    for old in [o for o in scene.objects if o.name.startswith("_pv")]:
        bpy.data.objects.remove(old, do_unlink=True)
    cam_data = bpy.data.cameras.new("_pv_cam")
    cam_data.lens = 60
    cam = bpy.data.objects.new("_pv_cam", cam_data)
    scene.collection.objects.link(cam)
    dist = radius * 3.6 / zoom
    ya, pa = math.radians(yaw), math.radians(pitch)
    # камера стоит спереди-сбоку: модель смотрит в +Y
    cam.location = center + Vector((math.sin(ya) * math.cos(pa), math.cos(ya) * math.cos(pa), math.sin(pa))) * dist
    cam.rotation_euler = (center - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    sun_data = bpy.data.lights.new("_pv_sun", "SUN")
    sun_data.energy = 3.2
    sun_data.angle = math.radians(8)
    sun = bpy.data.objects.new("_pv_sun", sun_data)
    sun.rotation_euler = (math.radians(48), math.radians(8), math.radians(150 - yaw))
    scene.collection.objects.link(sun)
    floor_me = bpy.data.meshes.new("_pv_floor")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=radius * 12)
    bm.to_mesh(floor_me)
    bm.free()
    floor = bpy.data.objects.new("_pv_floor", floor_me)
    floor.location = (center.x, center.y, lo.z - 0.002)
    fmat = bpy.data.materials.new("_pv_floor")
    fmat.use_nodes = True
    next(n for n in fmat.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (0.19, 0.25, 0.14, 1)
    floor_me.materials.append(fmat)
    scene.collection.objects.link(floor)
    world = scene.world or bpy.data.worlds.new("_pv_world")
    scene.world = world
    world.use_nodes = True
    bg = next((n for n in world.node_tree.nodes if n.type == "BACKGROUND"), None)
    if bg:
        bg.inputs["Color"].default_value = (0.5, 0.62, 0.78, 1)
        bg.inputs["Strength"].default_value = 0.9
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "Standard"
    scene.render.filepath = os.path.join(PREVIEW, name + ".png")
    bpy.ops.render.render(write_still=True)
    for old in (cam, sun, floor):
        bpy.data.objects.remove(old, do_unlink=True)
    if rig is not None and action is not None:
        rig.ob.animation_data.action = None
        for track in rig.ob.animation_data.nla_tracks:
            track.mute = False
        for pb in rig.ob.pose.bones:
            pb.rotation_quaternion = (1, 0, 0, 0)
            pb.location = (0, 0, 0)
    print("PREVIEW", scene.render.filepath)
    return scene.render.filepath
