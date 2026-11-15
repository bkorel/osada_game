"""Осада: враги. Надстройка над Biped — кисти и стопы отдельными костями,
позы через обратную кинематику (рука тянется к точке, стопа стоит на земле),
анимации запекаются покадрово.

Дополнительные кости (сверх стандартных): hand_l/r, foot_l/r и кости реквизита
(бочонок, валун, болт), если персонаж их заводит.

Система углов та же, что в kit.Rig: градусы вокруг осей модели, относительно родителя.
"""

import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from biped import *  # noqa: E402,F401,F403
import kit  # noqa: E402
import bpy  # noqa: E402
from mathutils import Euler, Matrix, Vector  # noqa: E402

TAU = math.tau


# ---------- математика ----------

def rotm(e):
    return Euler([math.radians(a) for a in e], "XYZ").to_matrix()


def eul(m):
    e = m.to_euler("XYZ")
    return (math.degrees(e.x), math.degrees(e.y), math.degrees(e.z))


def basis(aim, up):
    """Матрица поворота: канонический +Y -> aim, +Z -> как можно ближе к up."""
    y = Vector(aim).normalized()
    x = y.cross(Vector(up))
    if x.length < 1e-3:
        x = y.cross(Vector((0, 0, 1)))
        if x.length < 1e-3:
            x = y.cross(Vector((1, 0, 0)))
    x.normalize()
    z = x.cross(y)
    return Matrix((x, y, z)).transposed()


def _num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def lerp(a, b, t):
    if _num(a) and _num(b):
        return a + (b - a) * t
    if isinstance(a, (tuple, list, Vector)) and isinstance(b, (tuple, list, Vector)) and len(a) == len(b):
        return tuple(lerp(x, y, t) for x, y in zip(a, b))
    return a if t < 1.0 else b


def smooth(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


EASE = {
    "io": smooth,
    "in": lambda t: t ** 2.4,
    "out": lambda t: 1.0 - (1.0 - t) ** 2.4,
    "lin": lambda t: t,
}


def R(**kw):
    """Ключ «вернуться к базовой позе» (плюс поправки)."""
    kw["_reset"] = True
    return kw


class Keys:
    """Параметры позы по ключевым кадрам. Каждый ключ наследует предыдущий.
    keys = [(кадр, {параметры}, [плавность "io"|"in"|"out"|"lin"]), ...]"""

    def __init__(self, base, keys):
        self.frames = []
        cur = dict(base)
        for k in keys:
            f, d = k[0], dict(k[1] or {})
            e = k[2] if len(k) > 2 else "io"
            if d.pop("_reset", False) or k[1] is None:
                cur = dict(base)
            else:
                cur = dict(cur)
            cur.update(d)
            self.frames.append((f, cur, e))

    def __call__(self, f):
        fr = self.frames
        if f <= fr[0][0]:
            return dict(fr[0][1])
        for (f0, a, _), (f1, b, e) in zip(fr, fr[1:]):
            if f <= f1:
                t = EASE[e]((f - f0) / float(f1 - f0))
                out = {}
                for k in set(a) | set(b):
                    if k in a and k in b:
                        out[k] = lerp(a[k], b[k], t)
                    else:
                        out[k] = a.get(k, b.get(k))
                return out
        return dict(fr[-1][1])


# ---------- геометрия ----------

def spike(p0, p1, r, col=P.bone, seg=8, mat=None, name="spike"):
    """Конус от p0 (основание) до p1 (остриё)."""
    p0, p1 = Vector(p0), Vector(p1)
    ob = lathe([(r, 0.0), (0.0, (p1 - p0).length)], col=col, seg=seg, mat=mat, smooth=60, name=name)
    quat = Vector((0, 0, 1)).rotation_difference((p1 - p0).normalized())
    ob.data.transform(Matrix.Translation(p0) @ quat.to_matrix().to_4x4())
    return ob


def tube(points, radii, col=P.bone, seg=6, mat=None, caps=True, flat=1.0, smooth=180, name="tube"):
    """Труба переменного радиуса вдоль ломаной — дешёвая замена цепочке капсул (ремни, рога, верёвки)."""
    pts = [Vector(p) for p in points]
    n = len(pts)
    if isinstance(radii, (int, float)):
        radii = [radii] * n
    tan = [(pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized() for i in range(n)]
    ref = Vector((0, 0, 1)) if abs(tan[0].z) < 0.9 else Vector((1, 0, 0))
    u = tan[0].cross(ref).normalized()
    v = tan[0].cross(u)
    bm = bmesh.new()
    rings = []
    for i in range(n):
        if i > 0:
            q = tan[i - 1].rotation_difference(tan[i])
            u, v = q @ u, q @ v
        r = radii[i]
        if r < 1e-5:
            rings.append([bm.verts.new(pts[i])])
        else:
            rings.append([bm.verts.new(pts[i] + (u * math.cos(TAU * k / seg) + v * math.sin(TAU * k / seg) * flat) * r) for k in range(seg)])
    if caps:
        if len(rings[0]) > 1:
            rings.insert(0, [bm.verts.new(pts[0] - tan[0] * radii[0] * 0.45)])
        if len(rings[-1]) > 1:
            rings.append([bm.verts.new(pts[-1] + tan[-1] * radii[-1] * 0.45)])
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
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return kit._finish(bm, name, col, mat, smooth)


def chain(points, radii, col=P.bone, seg=8, mat=None):
    """Изогнутый рог/клык/хвост по точкам."""
    return [tube(points, radii, col=col, seg=seg, mat=mat)]


def band(p0, p1, r0, r1=None, col=P.leather, seg=10, mat=None):
    """Обмотка/наруч/голенище поверх конечности между двумя точками."""
    p0, p1 = Vector(p0), Vector(p1)
    r1 = r0 if r1 is None else r1
    d = (p1 - p0) * 0.12
    return tube([p0 - d, p0, p1, p1 + d], [r0 * 0.8, r0, r1, r1 * 0.8], col=col, seg=seg, mat=mat, caps=False, smooth=50)


def yz(ob):
    """Перевести деталь, построенную в плоскости XY с толщиной по Z, в плоскость YZ (толщина по X)."""
    ob.data.transform(Matrix(((0, 0, 1, 0), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
    return ob


def blade(points, thick, col=P.steel, mat=None, bevel=0.005):
    """Плоский клинок: контур points=[(y, z)], толщина по X, по центру."""
    ob = prism(points, thick, at=(0, 0, -thick * 0.5), col=col, mat=mat, bevel=bevel)
    return yz(ob)


def flap(points, thick, col, at=(0, 0, 0), rot=(0, 0, 0)):
    """Лоскут ткани: контур points=[(x, z)] в вертикальной плоскости, лицом в +Y."""
    ob = prism(points, thick, at=(0, 0, -thick * 0.5), col=col, bevel=min(0.008, thick * 0.3))
    ob.data.transform(Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
    return move(ob, at=at, rot=rot)


def cut(ob, fn):
    """Удалить грани, для которых fn(центр, нормаль) истинно."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    dead = [f for f in bm.faces if fn(f.calc_center_median(), f.normal)]
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    bm.to_mesh(ob.data)
    bm.free()
    return ob


def grid(nx, nz, fn, col=P.steel, mat=None, smooth=180, name="grid"):
    """Поверхность из сетки: fn(u, v) -> (x, y, z), u и v в 0..1."""
    bm = bmesh.new()
    vs = [[bm.verts.new(fn(i / float(nx), j / float(nz))) for i in range(nx + 1)] for j in range(nz + 1)]
    for j in range(nz):
        for i in range(nx):
            bm.faces.new((vs[j][i], vs[j][i + 1], vs[j + 1][i + 1], vs[j + 1][i]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    me = bpy.data.meshes.new(name)
    for f in bm.faces:
        f.smooth = True
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    me.materials.append(mat or MAT())
    paint(ob, col)
    return ob


def ragged(ob, amp, seed=1):
    """Рваный нижний край: вершины нижнего кольца через одну поднимаются."""
    vs = ob.data.vertices
    low = min(v.co.z for v in vs)
    rng = random.Random(seed)
    for i, v in enumerate([v for v in vs if v.co.z < low + 1e-4]):
        v.co.z += amp * ((i % 2) * 0.7 + rng.uniform(0.0, 0.5))
    return ob


def flame(r=0.08, name="fire"):
    """Язык пламени вдоль +Y, основание в нуле."""
    outer = lathe([(0.0, -r * 0.3), (r * 0.8, r * 0.35), (r, r * 1.0), (r * 0.62, r * 2.0), (r * 0.2, r * 2.9), (0.0, r * 3.4)],
                  col=P.fire, seg=10, mat=glow(name, "#ff6a14", 2.0), smooth=180)
    inner = lathe([(0.0, 0.0), (r * 0.5, r * 0.5), (r * 0.55, r * 1.1), (r * 0.25, r * 2.0), (0.0, r * 2.5)],
                  col="#ffd35a", seg=8, mat=glow(name + "_core", "#ffd35a", 3.0), smooth=180)
    move(inner, at=(0, r * 0.5, r * 0.25))
    ob = join([outer, inner], "flame")
    return move(ob, rot=(-90, 0, 0))


# ---------- существо ----------

class Foe(Biped):
    def __init__(self, name, **spec):
        self.pts = []          # (кость, вершины Nx3) — для расчёта касания земли
        self.grips = {}        # имя -> (кость, точка в позе покоя): куда тянется вторая рука
        self.props = {}        # кость реквизита -> (родитель, центр)
        self.lengths = {}
        self.minz = {}
        self.info = {}
        self.measure_n = None
        self.grip_R = {"l": rotm((25, 0, 0)), "r": rotm((25, 0, 0))}
        super().__init__(name, **spec)

    # ----- каркас -----

    def _joints(self):
        super()._joints()
        s, J = self.s, self.J
        if "head_fwd" in s:
            J["head"] = J["head"] + Vector((0, s["head_fwd"], 0))

    def _bones(self):
        super()._bones()
        Rg, J, s = self.rig, self.J, self.s
        for side in ("l", "r"):
            d2 = J["fore_dir_" + side]
            Rg.bone("hand_" + side, J["wrist_" + side], J["hand_" + side] + d2 * s["hand_r"], "fore_" + side)
            ank = J["ankle_" + side]
            Rg.bone("foot_" + side, ank, ank + Vector((0, s["foot"][1] * 0.6, -ank.z * 0.6)), "shin_" + side)

    def prop(self, name, at, parent="chest"):
        """Кость для отдельного предмета (бочонок, валун)."""
        at = Vector(at)
        self.rig.bone(name, at, at + Vector((0, 0, 0.15)), parent)
        self.props[name] = (parent, at)
        return name

    def add(self, ob, bone):
        for o in (ob if isinstance(ob, (list, tuple)) else [ob]):
            if o is None:
                continue
            co = np.empty(len(o.data.vertices) * 3)
            o.data.vertices.foreach_get("co", co)
            self.pts.append((bone, co.reshape(-1, 3)))
        return super().add(ob, bone)

    def mark(self):
        """Всё, что добавлено до этого вызова, считается «ростом» (без ушей, плюмажей, оружия)."""
        self.measure_n = len(self.pts)
        return self

    # ----- точки на теле -----

    def tp(self, x, y, z):
        """Точка туловища с учётом сутулости (координаты как у прямой фигуры)."""
        w = self.s["waist"]
        v = Vector((x, y, z - w))
        if z > w:
            v = rotm((-self.s["lean"], 0, 0)) @ v
        return Vector((0, 0, w)) + v

    def tm(self, ob, x, y, z, rot=(0, 0, 0)):
        """Поставить деталь на туловище (с наклоном сутулости)."""
        move(ob, rot=rot)
        lean = self.s["lean"] if z > self.s["waist"] else 0.0
        return move(ob, at=self.tp(x, y, z), rot=(-lean, 0, 0))

    def surf(self, ang, z, out=1.0):
        """Точка на поверхности туловища: ang — градусы от переда (+Y) к правому боку (+X), z — высота прямой фигуры."""
        zr = z - self.s["waist"]
        prof = self._prof
        r = prof[0][0]
        for (r0, z0), (r1, z1) in zip(prof, prof[1:]):
            if z0 <= zr <= z1 and z1 > z0:
                r = r0 + (r1 - r0) * (zr - z0) / (z1 - z0)
                break
        else:
            if zr > prof[-1][1]:
                r = prof[-1][0]
        a = math.radians(ang)
        return self.tp(math.sin(a) * r * out, math.cos(a) * r * self._flat * out, z)

    def hd(self, x=0.0, y=0.0, z=0.0):
        return self.J["head"] + Vector((x, y, z))

    # ----- тело -----

    def torso(self, col=None, prof=None, seg=20, flat=None, bone="chest", grow=1.0, mat=None):
        s, J = self.s, self.J
        wr, cr, sr = s["torso_r"]
        w = s["waist"]
        if prof is None:
            prof = [(wr * 0.92, -0.06), (wr, 0.0), (cr, s["chest"] - w), (sr, s["shoulder"] - w - 0.03),
                    (sr * 0.8, s["shoulder"] - w + 0.045), (s.get("neck_r", 0.075) * 1.15, s["neck"] - w - 0.01), (0.0, s["neck"] - w)]
        prof = [(r * grow, z) for r, z in prof]
        if bone == "chest" and grow == 1.0:
            self._prof, self._flat = prof, flat or s["torso_flat"]
        ob = lathe(prof, col=col or s["torso"], seg=seg, scale=(1.0, flat or s["torso_flat"], 1.0), smooth=180, mat=mat)
        move(ob, at=J["waist"], rot=(-s["lean"], 0, 0))
        self.add(ob, bone)
        return ob

    def pelvis(self, col=None, h=0.15):
        s, J = self.s, self.J
        ob = sphere(1.0, at=J["hips"] + Vector((0, 0, 0.02)), col=col or s["legs"],
                    scale=(s["leg_w"] + s["leg_r"][0] * 0.9, s["torso_r"][0] * s["torso_flat"] * 0.98, h))
        self.add(ob, "hips")
        return ob

    def loincloth(self, col, length, half=40.0, flare=1.3, back_col=None, z=None, r=None, seed=1, front=True, back=True):
        """Набедренная повязка: два выгнутых по телу лоскута с рваным краем."""
        s = self.s
        wr = (r or s["torso_r"][0]) * 1.08
        fl = s["torso_flat"] * 1.05
        z = s["waist"] - 0.03 if z is None else z
        for sign, c, on in ((1.0, col, front), (-1.0, back_col or mix(col, "#000000", 0.18), back)):
            if not on:
                continue
            ob = lathe([(wr * flare, -length), (wr * (1.0 + (flare - 1.0) * 0.55), -length * 0.5), (wr, 0.0)], col=c, seg=20, scale=(1.0, fl, 1.0), smooth=180, cap=False)
            ragged(ob, length * 0.3, seed=seed + int(sign))
            cut(ob, lambda cc, n: cc.y * sign < 0 or abs(math.atan2(cc.x, abs(cc.y) / fl)) > math.radians(half))
            self.add(move(ob, at=(0, 0, z)), "hips")
        return self

    def neck(self, col=None):
        s, J = self.s, self.J
        r = s.get("neck_r", 0.075)
        self.add(limb(J["neck"] - Vector((0, 0, 0.05)), J["head"] - Vector((0, 0, s["head_r"] * 0.5)), r, col=col or s["skin"]), "head")
        return self

    def skull(self, col=None, seg=20):
        s, J = self.s, self.J
        ob = sphere(s["head_r"], at=J["head"], col=col or s["skin"], scale=s["head_scale"], seg=seg)
        self.add(ob, "head")
        return ob

    def limbs(self, arm=None, fore=None, thigh=None, shin=None, mat=None):
        s, J = self.s, self.J
        arm = arm or s["torso"]
        fore = fore or arm
        thigh = thigh or s["legs"]
        shin = shin or thigh
        for side in ("l", "r"):
            self.add(limb(J["shoulder_" + side], J["elbow_" + side], s["arm_r"][0], s["arm_r"][1], col=arm, seg=10, mat=mat), "arm_" + side)
            self.add(limb(J["elbow_" + side], J["wrist_" + side], s["arm_r"][1] * 1.05, s["arm_r"][2], col=fore, seg=10, mat=mat), "fore_" + side)
            self.add(limb(J["hip_" + side], J["knee_" + side], s["leg_r"][0], s["leg_r"][1], col=thigh, seg=10, mat=mat), "thigh_" + side)
            self.add(limb(J["knee_" + side], J["ankle_" + side], s["leg_r"][1] * 1.04, s["leg_r"][2], col=shin, seg=10, mat=mat), "shin_" + side)
        return self

    def hands(self, col=None, fingers=4, nail=None, mat=None):
        """Кулак: ладонь, ряд костяшек, большой палец. Строится вокруг рукояти (ось +Y хвата)."""
        s, J = self.s, self.J
        col = col or s["hands"]
        hr = s["hand_r"]
        for side, sx in (("l", -1.0), ("r", 1.0)):
            parts = [sphere(hr, col=col, scale=(0.86, 1.0, 0.95), seg=10)]
            span = 0.56
            for i in range(fingers):
                t = (i / float(fingers - 1) - 0.5) * 2.0 * span
                parts.append(sphere(hr * (1.25 / fingers + 0.06), at=(sx * hr * 0.5, t * hr, -hr * 0.52), col=col, seg=6))
                if nail:
                    parts.append(sphere(hr * 0.13, at=(sx * hr * 0.2, t * hr, -hr * 0.92), col=nail, seg=6))
            parts.append(sphere(hr * 0.62, at=(0, 0, -hr * 0.62), col=col, scale=(0.9, 1.25, 0.6), seg=8))
            parts.append(tube([(-sx * hr * 0.55, -hr * 0.2, hr * 0.3), (-sx * hr * 0.6, hr * 0.2, hr * 0.22), (-sx * hr * 0.45, hr * 0.6, hr * 0.05)], [hr * 0.3, hr * 0.3, hr * 0.22], col=col, seg=6))
            ob = join(parts, "hand")
            if mat:
                ob.data.materials.clear()
                ob.data.materials.append(mat)
            ob.data.transform(Matrix.Translation(J["hand_" + side]) @ self.grip_R[side].to_4x4())
            self.add(ob, "hand_" + side)
        return self

    def feet(self, col=None, toes=0, nail=None, toe_col=None, mat=None):
        s, J = self.s, self.J
        col = col or s["boots"]
        fw, fl, fh = s["foot"]
        for side in ("l", "r"):
            ank = J["ankle_" + side]
            self.add(sphere(1.0, at=(ank.x, ank.y + fl * 0.2, fh * 0.5), col=col, scale=(fw * 0.5, fl * 0.5, fh * 0.56), seg=12, mat=mat), "foot_" + side)
            self.add(sphere(s["leg_r"][2] * 1.15, at=(ank.x, ank.y - fl * 0.05, ank.z * 0.85), col=col, seg=8, mat=mat), "foot_" + side)
            for i in range(toes):
                t = (i / float(max(toes - 1, 1)) - 0.5) * 2.0
                r = fw * (0.62 / toes + 0.04)
                pos = Vector((ank.x + t * fw * 0.36, ank.y + fl * 0.64 - abs(t) * fl * 0.07, r * 0.95))
                self.add(sphere(r, at=pos, col=toe_col or col, scale=(1.0, 1.3, 1.0), seg=8), "foot_" + side)
                if nail:
                    self.add(spike(pos + Vector((0, r * 0.9, 0.0)), pos + Vector((0, r * 2.1, -r * 0.4)), r * 0.5, col=nail, seg=6), "foot_" + side)
        return self

    # ----- предметы в руках -----

    def equip(self, ob, side="r", bone=None):
        """Предмет в канонических осях (хват в нуле, вперёд +Y, рабочая кромка -Z) -> в кисть."""
        ob.data.transform(Matrix.Translation(self.J["hand_" + side]) @ self.grip_R[side].to_4x4())
        self.add(ob, bone or ("hand_" + side))
        return ob

    def grip(self, name, side, pt):
        """Запомнить точку на предмете (в его канонических осях) — за неё берётся вторая рука."""
        self.grips[name] = ("hand_" + side, self.J["hand_" + side] + self.grip_R[side] @ Vector(pt))

    def strap(self, ob, side="l", along=0.55, off=0.07):
        """Щит на предплечье. ob: центр в нуле, лицо в +Y, верх +Z.
        Когда предплечье поднято горизонтально вперёд, щит смотрит наружу, верх — вверх."""
        sx = -1.0 if side == "l" else 1.0
        J = self.J
        mid = J["elbow_" + side].lerp(J["wrist_" + side], along)
        # лицо (+Y) -> наружу (sx,0,0), верх (+Z) -> вперёд (0,1,0), X -> (0,0,sx)
        m = Matrix(((0, sx, 0), (0, 0, 1), (sx, 0, 0)))
        ob.data.transform(m.to_4x4())
        quat = Vector((0, 0, -1)).rotation_difference(J["fore_dir_" + side])
        ob.data.transform(Matrix.Translation(mid + Vector((sx * off, 0, 0))) @ quat.to_matrix().to_4x4())
        self.add(ob, "fore_" + side)
        self.info["shield_n_" + side] = quat.to_matrix() @ Vector((sx, 0, 0))
        return ob

    # ----- прямая и обратная кинематика -----

    def fk(self, pose):
        D = {}
        for name, head, tail, parent in self.rig._bones:
            W = rotm(pose.get(name, (0, 0, 0))).to_4x4()
            v = Vector(pose.get(name + ".loc", (0, 0, 0)))
            M = Matrix.Translation(v + head) @ W @ Matrix.Translation(-head)
            D[name] = D[parent] @ M if parent else M
        return D

    def _parent(self, bone):
        return next(b[3] for b in self.rig._bones if b[0] == bone)

    def _ik(self, pose, up, low, j0, j1, j2, target, pole, twist=None):
        D = self.fk(pose)
        Dp = D[self._parent(up)]
        Rp = Dp.to_3x3()
        S = Dp @ j0
        a_rest, b_rest = (j1 - j0), (j2 - j1)
        L1, L2 = a_rest.length, b_rest.length
        to = Vector(target) - S
        d = max(min(to.length, (L1 + L2) * 0.9995), abs(L1 - L2) + 1e-4)
        n = to.normalized()
        a = (L1 * L1 - L2 * L2 + d * d) / (2.0 * d)
        h = math.sqrt(max(L1 * L1 - a * a, 0.0))
        pole = Vector(pole)
        pv = pole - n * pole.dot(n)
        if pv.length < 1e-5:
            pv = Vector((0, 1, 0)) - n * n.y
        pv.normalize()
        E = S + n * a + pv * h
        T = S + n * d
        e_dir, f_dir = (E - S).normalized(), (T - E).normalized()
        A = (Rp @ a_rest.normalized()).rotation_difference(e_dir).to_matrix() @ Rp
        F = (A @ b_rest.normalized()).rotation_difference(f_dir).to_matrix() @ A
        if twist is not None:
            cur = F @ Vector(twist[0])
            cur = cur - f_dir * cur.dot(f_dir)
            want = Vector(twist[1])
            want = want - f_dir * want.dot(f_dir)
            if cur.length > 1e-4 and want.length > 1e-4:
                ang = math.atan2(f_dir.dot(cur.cross(want)), cur.dot(want))
                F = Matrix.Rotation(ang, 3, f_dir) @ F
        pose[up] = eul(Rp.inverted() @ A)
        pose[low] = eul(A.inverted() @ F)
        return F

    def hold(self, pose, side, at, aim=None, up=None, pole=None, twist=None):
        """Поставить ладонь в точку at; aim — куда смотрит предмет в руке (его +Y), up — куда его +Z."""
        J = self.J
        sx = -1.0 if side == "l" else 1.0
        arm, fore, hand = "arm_" + side, "fore_" + side, "hand_" + side
        sh, el, wr, palm = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side], J["hand_" + side]
        if pole is None:
            pole = self.fk(pose)["chest"].to_3x3() @ Vector((sx * 0.7, -0.6, -0.6))
        at = Vector(at)
        F = self._ik(pose, arm, fore, sh, el, palm, at, pole, twist)
        pose[hand] = (0.0, 0.0, 0.0)
        if aim is None:
            return
        off = palm - wr
        d2 = J["fore_dir_" + side]
        for _ in range(3):
            fdir = F @ d2
            Rw = basis(aim, up if up is not None else -fdir)
            H = Rw @ self.grip_R[side].transposed()
            F = self._ik(pose, arm, fore, sh, el, wr, at - H @ off, pole, twist)
        pose[hand] = eul(F.inverted() @ H)

    def plant(self, pose, side, x=0.0, y=0.0, lift=0.0, pitch=0.0, yaw=0.0):
        """Поставить стопу: смещение (x, y) от места покоя, подъём, наклон носка, разворот."""
        J = self.J
        sx = -1.0 if side == "l" else 1.0
        ank = J["ankle_" + side]
        Rd = rotm((pitch, 0, yaw))
        z = ank.z + lift
        foot = [v for b, v in self.pts if b == "foot_" + side]
        if foot:
            rel = np.vstack(foot) - np.array(ank)
            low = float((rel @ np.array(Rd).T)[:, 2].min())
            z = max(z, -low)
        pole = rotm((0, 0, yaw)) @ Vector((sx * 0.12, 1.0, 0.0))
        F = self._ik(pose, "thigh_" + side, "shin_" + side, J["hip_" + side], J["knee_" + side], ank, (ank.x + x, ank.y + y, z), pole)
        pose["foot_" + side] = eul(F.inverted() @ Rd)

    def _place(self, p, q, name, D):
        par, c = self.props[name]
        a, w = q.get(name), q.get(name + "_w")
        if a is None and w is None:
            return
        k = q.get(name + "_k", 0.0 if a is not None else 1.0)
        Dp = D[par]
        Rp = Dp.to_3x3()
        if a is not None:
            pa, Ra = Dp @ Vector(a[0]), Rp @ rotm(a[1])
        if w is not None:
            pw, Rw = Vector(w[0]), rotm(w[1])
        if a is None or (w is not None and k >= 1.0):
            pos, Rm = pw, Rw
        elif w is None or k <= 0.0:
            pos, Rm = pa, Ra
        else:
            pos = pa.lerp(pw, k)
            Rm = Ra.to_quaternion().slerp(Rw.to_quaternion(), k).to_matrix()
        W = Rp.inverted() @ Rm
        v = Dp.inverted() @ pos - c
        p[name] = eul(W)
        p[name + ".loc"] = tuple(v)

    def _arm(self, p, q, side):
        tgt = q.get("hand_" + side)
        if tgt is None:
            fkv = q.get("arm_" + side) or ((0, 0, 0), (0, 0, 0), (0, 0, 0))
            p["arm_" + side], p["fore_" + side] = fkv[0], fkv[1]
            p["hand_" + side] = fkv[2] if len(fkv) > 2 else (0, 0, 0)
            return
        D = self.fk(p)
        aim, up, pole = q.get("aim_" + side), q.get("up_" + side), q.get("pole_" + side)
        twist = q.get("twist_" + side)
        space = q.get("space_" + side, "chest")
        Rc = D["chest"].to_3x3()
        if isinstance(tgt, str):
            bone, pt = self.grips[tgt]
            at = D[bone] @ pt
            off = q.get("off_" + side)
            if off is not None:
                at = at + D[bone].to_3x3() @ Vector(off)
            if aim is not None:
                aim = D[bone].to_3x3() @ Vector(aim)
            if up is not None:
                up = D[bone].to_3x3() @ Vector(up)
            if pole is not None:
                pole = Rc @ Vector(pole)
        elif space == "chest":
            at = D["chest"] @ (self.J["shoulder_" + side] + Vector(tgt))
            aim = Rc @ Vector(aim) if aim is not None else None
            up = Rc @ Vector(up) if up is not None else None
            pole = Rc @ Vector(pole) if pole is not None else None
        else:
            at = Vector(tgt)
        if twist is not None:
            twist = (self.info.get("shield_n_" + side, Vector((1, 0, 0))), Rc @ Vector(twist) if space == "chest" else Vector(twist))
        self.hold(p, side, at, aim, up, pole, twist)
        if isinstance(tgt, str) or q.get("floor_" + side, True) is False:
            return
        # рука с предметом не должна уходить под землю: приподнять цель
        mine = ("hand_" + side, "fore_" + side) + tuple(n for n, (par, _) in self.props.items() if par == "hand_" + side)
        for _ in range(3):
            D = self.fk(p)
            low = 1e9
            for bone, v in self.pts:
                if bone in mine:
                    m = D[bone]
                    low = min(low, float((v @ np.array(m.to_3x3()).T)[:, 2].min()) + m.translation.z)
            if low >= -0.003:
                break
            at = at + Vector((0, 0, -low))
            self.hold(p, side, at, aim, up, pole, twist)

    def pose(self, q):
        """Параметры -> углы костей.
        root, root_at, pelvis, hip, spine, chest, head — углы/сдвиги;
        foot_l/r = (x, y, подъём, наклон, разворот) или leg_l/r = (бедро, голень, стопа) напрямую;
        hand_l/r = точка относительно плеча в осях груди (или имя хвата, или мировая при space_x="world"),
        aim_l/r, up_l/r, pole_l/r, twist_l (куда смотрит щит); arm_l/r = (плечо, предплечье, кисть) напрямую."""
        p = {}
        p["root"] = q.get("root", (0, 0, 0))
        p["root.loc"] = q.get("root_at", (0, 0, 0))
        p["hips"] = q.get("pelvis", (0, 0, 0))
        p["hips.loc"] = q.get("hip", (0, 0, 0))
        for b in ("spine", "chest", "head"):
            p[b] = q.get(b, (0, 0, 0))
        for side in ("l", "r"):
            leg = q.get("leg_" + side)
            if leg is not None:
                p["thigh_" + side], p["shin_" + side] = leg[0], leg[1]
                p["foot_" + side] = leg[2] if len(leg) > 2 else (0, 0, 0)
            else:
                self.plant(p, side, *q.get("foot_" + side, (0, 0, 0, 0, 0)))
        order = q.get("order", "rl")
        for name in self.props:
            if self.props[name][0] not in ("hand_l", "hand_r"):
                self._place(p, q, name, self.fk(p))
        for side in order:
            self._arm(p, q, side)
        for name in self.props:
            if self.props[name][0] in ("hand_l", "hand_r"):
                self._place(p, q, name, self.fk(p))
        return p

    def fk_of(self, q):
        """Те же параметры, но руки и ноги заданы углами (для падения)."""
        p = self.pose(q)
        out = dict(q)
        for side in ("l", "r"):
            out["leg_" + side] = (p["thigh_" + side], p["shin_" + side], p["foot_" + side])
            out["arm_" + side] = (p["arm_" + side], p["fore_" + side], p["hand_" + side])
            out["hand_" + side] = None
            out.pop("foot_" + side, None)
        return out

    def _world(self, pose, n=None):
        D = self.fk(pose)
        cache = {k: (np.array(m.to_3x3()), np.array(m.translation)) for k, m in D.items()}
        out = []
        for bone, v in (self.pts if n is None else self.pts[:n]):
            Rm, t = cache[bone]
            out.append(v @ Rm.T + t)
        return out

    def lowest(self, pose, skip=()):
        D = self.fk(pose)
        low = 1e9
        for bone, v in self.pts:
            if bone in skip:
                continue
            m = D[bone]
            low = min(low, float((v @ np.array(m.to_3x3()).T)[:, 2].min()) + m.translation.z)
        return low

    def to_chest(self, q, v=None, pt=None, side="r"):
        """Перевести мировое направление v (или точку pt) в оси груди для позы q — чтобы задавать цели рук в мире."""
        D = self.fk(self.pose(q))
        if v is not None:
            return tuple(D["chest"].to_3x3().inverted() @ Vector(v))
        return tuple(D["chest"].inverted() @ Vector(pt) - self.J["shoulder_" + side])

    def height(self, pose=None):
        return max(float(w[:, 2].max()) for w in self._world(pose or {}, self.measure_n))

    def point(self, pose, bone, pt):
        return self.fk(pose)[bone] @ Vector(pt)

    # ----- анимации -----

    def act(self, name, length, fn, ground=False, scales=None):
        """Запечь анимацию: fn(кадр) -> параметры позы (см. pose)."""
        names = [b[0] for b in self.rig._bones]
        tracks = {}
        low = 1e9
        hidden = tuple(b for b, sc in (scales or {}).items() if len(sc) == 1)
        for f in range(0, length + 1):
            p = self.pose(fn(f))
            if ground:
                loc = p.get("root.loc", (0, 0, 0))
                p["root.loc"] = (loc[0], loc[1], loc[2] - self.lowest(p, skip=hidden))
            else:
                low = min(low, self.lowest(p, skip=hidden))
            for n in names:
                tracks.setdefault(n, []).append((f, p.get(n, (0, 0, 0))))
                tracks.setdefault(n + ".loc", []).append((f, p.get(n + ".loc", (0, 0, 0))))
        self.minz[name] = 0.0 if ground else low
        self.rig.action(name, length, tracks)
        if scales:
            # масштаб кости реквизита (спрятать/показать предмет) — ключ на каждый кадр, без сглаживания
            ad = self.rig.ob.animation_data
            ad.action = bpy.data.actions[name]
            for bone, keys in scales.items():
                pb = self.rig.ob.pose.bones[bone]
                keys = sorted(keys)
                for f in range(0, length + 1):
                    sc = keys[0][1]
                    for kf, v in keys:
                        if kf <= f:
                            sc = v
                    sc = max(sc, 0.001)
                    pb.scale = (sc, sc, sc)
                    pb.keyframe_insert("scale", frame=f)
                pb.scale = (1, 1, 1)
            ad.action = None
        self.lengths[name] = length
        return self

    def walk_fn(self, base, n=24, cycles=1, step=0.5, lift=0.1, duty=0.6, drop=0.04, bob=0.025, bob_ph=0.0, sway=0.02,
                yaw=6.0, roll=3.0, lean=6.0, twist=8.0, swing=22.0, toe=30.0, heel=14.0, y0=0.0, arms=None, nod=3.0):
        """Цикл шага на месте. Стопа в опоре едет назад на step — без проскальзывания при скорости step/duty за цикл."""
        self.info["walk_dist"] = cycles * step / duty

        def fn(f):
            ph = ((f % n) / float(n)) * cycles
            q = dict(base)
            c1 = math.cos(TAU * ph)
            cs = math.cos(TAU * (ph - duty * 0.5))
            for side, off in (("r", 0.0), ("l", 0.5)):
                bx, _, _, _, byaw = base.get("foot_" + side, (0, 0, 0, 0, 0))
                u = (ph + off) % 1.0
                if u < duty:
                    k = u / duty
                    y, z = step * (0.5 - k), 0.0
                    pitch = heel * max(0.0, 1.0 - k * 5.0) - toe * max(0.0, (k - 0.72) / 0.28) ** 2
                else:
                    k = (u - duty) / (1.0 - duty)
                    ks = smooth(k)
                    y, z = step * (-0.5 + ks), lift * math.sin(math.pi * k) ** 0.8
                    pitch = -toe * (1.0 - ks) + heel * ks
                q["foot_" + side] = (bx, y0 + y, z, pitch, byaw)
            hx, hy, hz = base.get("hip", (0, 0, 0))
            q["hip"] = (hx + sway * cs, hy, hz - drop - bob * math.cos(2.0 * TAU * (ph - bob_ph)))
            px, py, pz = base.get("pelvis", (0, 0, 0))
            q["pelvis"] = (px, py - roll * cs, pz + yaw * c1)
            sx_, sy_, sz_ = base.get("spine", (0, 0, 0))
            q["spine"] = (sx_ - lean, sy_ + roll * cs, sz_ - (yaw + twist) * c1)
            hx_, hy_, hz_ = base.get("head", (0, 0, 0))
            q["head"] = (hx_ + lean * 0.6 + nod * math.cos(2.0 * TAU * (ph - bob_ph)), hy_, hz_ + twist * c1)
            if base.get("hand_r") is None:
                q["arm_r"] = ((-swing * c1, -5, 0), (28 + swing * 0.5 * (1 - c1), 0, 0))
            if base.get("hand_l") is None:
                q["arm_l"] = ((swing * c1, 5, 0), (28 + swing * 0.5 * (1 + c1), 0, 0))
            if arms:
                arms(q, ph)
            return q
        return fn

    def death_keys(self, base, fwd=False, lean=None, n=30, legs=None, arms=None, head=(-8, 0, 20), spin=8.0, t_fall=15, lay_l=None, lay_r=None):
        """Падение навзничь (или ничком). Высоту над землёй подбирает act(ground=True).
        lay_l / lay_r = (куда лежит предмет в руке, куда его «верх») в мировых осях — чтобы оружие легло на землю."""
        b0 = self.fk_of(base)
        lean = self.s["lean"] if lean is None else lean
        sg = -1.0 if fwd else 1.0
        legs = legs or (((6, 0, -12), (-10, 0, 0), (-25, 0, -10)), ((26, 0, 12), (-46, 0, 0), (-20, 0, 12)))
        arms = arms or (((-20, -68, 0), (22, 0, 0), (0, 0, 0)), ((-24, 60, 0), (30, 0, 0), (0, 0, 0)))
        if fwd:
            end = dict(root=(-90, 0, spin), spine=(lean * 0.75, 0, 0), chest=(0, 0, 0), head=(head[0], head[1], head[2]),
                       arm_r=((150, -40, 0), (30, 0, 0), (0, 0, 0)), arm_l=((140, 50, 0), (40, 0, 0), (0, 0, 0)),
                       leg_r=((-6, 0, -10), (-6, 0, 0), (-40, 0, 0)), leg_l=((-4, 0, 14), (-16, 0, 0), (-40, 0, 0)), pelvis=(0, 0, 0), hip=(0, 0, 0))
            jerk = dict(root=(6, 0, 0), spine=(-18, 0, 0), head=(-14, 0, 0), arm_r=((30, -50, 0), (50, 0, 0), (0, 0, 0)), arm_l=((30, 50, 0), (50, 0, 0), (0, 0, 0)))
        else:
            end = dict(root=(90, 0, spin), spine=(lean * 0.85 + 2, 0, 0), chest=(0, 0, 0), head=head,
                       arm_r=arms[0], arm_l=arms[1], leg_r=legs[0], leg_l=legs[1], pelvis=(0, 0, 0), hip=(0, 0, 0))
            jerk = dict(root=(-8, 0, 0), spine=(-16, 0, 0), head=(-16, 0, 0), arm_r=((50, -50, 0), (40, 0, 0), (0, 0, 0)), arm_l=((50, 50, 0), (40, 0, 0), (0, 0, 0)))
        full = dict(b0)
        full.update(end)
        D = self.fk(self.pose(full))
        for side, lay in (("l", lay_l), ("r", lay_r)):
            if lay is None:
                continue
            H = basis(lay[0], lay[1]) @ self.grip_R[side].transposed()
            a = end["arm_" + side]
            end["arm_" + side] = (a[0], a[1], eul(D["fore_" + side].to_3x3().inverted() @ H))
        over = dict(end)
        over["root"] = (sg * 96, 0, spin)
        return Keys(b0, [
            (0, {}),
            (int(t_fall * 0.33), jerk, "out"),
            (t_fall, over, "in"),
            (t_fall + 3, end, "out"),
            (n, end),
        ])


# ---------- общее для всех врагов ----------

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SHOW = "preview" in ARGS
ONLY = [a for a in ARGS if a != "preview"]

# ----- цвета фракций -----
OCHRE = "#b5452a"        # боевая раскраска орды
RUST = "#77645b"         # ржавое железо
RUST_DARK = "#4f4744"
HIDE = "#6e4a2a"
RAG = "#93744a"
YELLOW = "#f0bd1f"       # ливрея людей
BLACK = "#26252b"
DSTEEL = "#5d646e"       # тёмная сталь
DSTEEL_HI = "#7c8591"


def views(b, hit, walk_f=(0, 6), extra=()):
    """Стандартный набор картинок для проверки."""
    if not SHOW:
        return
    shot(b, "idle", "idle", 0, 30, 18)
    shot(b, "back", "idle", 0, 205, 20)
    shot(b, "top", "idle", 10, 15, 55, 0.5)
    v = [(None, 0, 30, 18, 1.0), ("walk", walk_f[0], 70, 15, 1.0), ("walk", walk_f[1], 70, 15, 1.0),
         ("attack", max(hit - 4, 0), 50, 20, 0.9), ("attack", hit, 50, 20, 0.9), ("death", b.lengths["death"], 40, 30, 0.9)]
    strip(b, "anim", v)
    L = b.lengths
    strip(b, "seq", [("idle", L["idle"] // 2, 150, 20, 1.0), ("walk", L["walk"] * 3 // 8, 110, 15, 1.0), ("walk", L["walk"] * 5 // 8, 0, 12, 1.0),
                     ("attack", hit // 2, 130, 20, 0.9), ("attack", hit + 3, 0, 40, 0.9), ("death", L["death"] // 2 - 2, 60, 20, 0.9)])
    if extra:
        strip(b, "extra", list(extra))


# ---------- предпросмотр ----------

def shot(b, suffix, action=None, frame=0, yaw=30.0, pitch=18.0, zoom=1.0, size=(960, 720)):
    """Кадр в .preview/<имя>_<suffix>.png. action=None — поза покоя."""
    ad = b.rig.ob.animation_data
    if action is None:
        for tr in ad.nla_tracks:
            tr.mute = True
        path = preview(b.name + "_" + suffix, yaw=yaw, pitch=pitch, zoom=zoom, size=size)
        for tr in ad.nla_tracks:
            tr.mute = False
        return path
    return preview(b.name + "_" + suffix, yaw=yaw, pitch=pitch, zoom=zoom, rig=b.rig, action=action, frame=frame, size=size)


def sheet(name, paths, cols=3):
    """Склеить несколько картинок в одну контактную полосу."""
    imgs = []
    for path in paths:
        img = bpy.data.images.load(path, check_existing=False)
        w, h = img.size
        px = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        imgs.append(px.reshape(h, w, 4))
        bpy.data.images.remove(img)
    h, w = imgs[0].shape[:2]
    rows = (len(imgs) + cols - 1) // cols
    out = np.zeros((rows * h, cols * w, 4), dtype=np.float32)
    out[..., 3] = 1.0
    for i, im in enumerate(imgs):
        r, c = i // cols, i % cols
        out[(rows - 1 - r) * h:(rows - r) * h, c * w:(c + 1) * w] = im
    res = bpy.data.images.new("_sheet", cols * w, rows * h, alpha=False)
    res.pixels.foreach_set(out.ravel())
    res.filepath_raw = os.path.join(PREVIEW, name + ".png")
    res.file_format = "PNG"
    res.save()
    bpy.data.images.remove(res)
    for path in paths:
        os.remove(path)
    print("SHEET", name)


def strip(b, name, views, cols=3, size=(640, 560)):
    """views = [(action|None, frame, yaw, pitch, zoom), ...] -> одна картинка .preview/<имя>_<name>.png"""
    paths = []
    for i, (action, frame, yaw, pitch, zoom) in enumerate(views):
        paths.append(shot(b, "_t%d" % i, action, frame, yaw, pitch, zoom, size))
    sheet(b.name + "_" + name, paths, cols)


def finish(b, target, idle_q, hits=None):
    """Подогнать масштаб под нужный рост, вывести сводку, сохранить."""
    h = b.height(b.pose(idle_q))
    scale = target / h
    b.rig.ob.scale = (scale, scale, scale)
    b.info["scale"] = scale
    b.info["height"] = target
    return scale


def report(b, hits):
    sc = b.info["scale"]
    n = tris(b.rig.mesh)
    anims = ", ".join("%s %d" % (k, v) for k, v in b.lengths.items())
    print("REPORT %s | height %.2f m (scale %.3f) | %d tris | %s | %s | walk %.2f m/loop" % (
        b.name, b.info["height"], sc, n, anims, hits, b.info.get("walk_dist", 0.0) * sc))
    print("   lowest point per animation, m: " + ", ".join("%s %.3f" % (k, v * sc) for k, v in b.minz.items()))
