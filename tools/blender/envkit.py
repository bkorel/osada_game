"""Осада: помощники для статичного окружения (природа, постройки, осадные машины).

Надстройка над kit.py: трубы по кривой, брусья между точками, рубленый камень,
черепичные скаты, колёса и общий запуск «собрать -> сохранить -> снять лист».

Запуск любого build_*.py:
  Blender -b --factory-startup -P tools/blender/build_x.py -- [preview] [only=a,b] [noexport]
"""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
from kit import *  # noqa: E402,F401,F403
from mathutils import Matrix, Vector  # noqa: E402
from mathutils import noise as mnoise  # noqa: E402

SHOW = "preview" in sys.argv
NOEXPORT = "noexport" in sys.argv
ONLY = None
for _a in sys.argv:
    if _a.startswith("only="):
        ONLY = set(_a[5:].split(","))


# ---------- цвета сверх палитры ----------

class C:
    pale = mix(P.stone_light, P.white, 0.38)        # древний светлый камень
    pale_dark = mix(P.stone_light, P.stone_dark, 0.35)
    fresh = mix(P.stone_light, P.white, 0.55)       # свежий скол
    rock_dark = mix(P.stone_shadow, "#3a3f4a", 0.5)
    rust = "#c4622a"
    rust_light = "#e08a3c"
    moss_light = mix(P.moss, P.leaf_light, 0.45)
    moss_dark = mix(P.moss, P.leaf_dark, 0.5)
    pine_dark = mix(P.pine, "#14303a", 0.5)
    pine_tip = mix(P.pine, "#5fa58a", 0.42)
    oak_dark = mix(P.leaf_dark, "#2a4a22", 0.3)
    oak = mix(P.leaf, "#7a9030", 0.22)
    oak_light = mix(P.leaf_light, "#c4c850", 0.3)
    birch_leaf = mix(P.leaf, "#b9c655", 0.55)
    birch_leaf_dark = mix(P.leaf_dark, "#8aa23c", 0.4)
    birch_bark = "#ece7da"
    dead = mix(P.bark, P.stone_dark, 0.45)
    cut = mix(P.wood_light, P.thatch, 0.45)          # свежий спил
    plaster = "#d9cdb4"
    plaster_white = "#ece6d6"
    slate = "#474c5c"
    roof_green = "#3f7a4a"
    hide = "#4a3a30"
    hide_dark = "#33261f"
    ember = "#ff5a1e"
    berry = "#c8282e"
    soot = "#2a2624"


# ---------- сырая геометрия ----------

def raw(verts, faces, col=P.stone, smooth=40, mat=None, name="raw", face_cols=None, recalc=True):
    """Меш из списков вершин и граней. face_cols — цвет на каждую грань."""
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in verts]
    for f in faces:
        bm.faces.new([vs[i] for i in f])
    if recalc:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    ob = kit._finish(bm, name, col, mat, smooth)
    if face_cols:
        attr = ob.data.color_attributes.get("Col")
        for poly, fc in zip(ob.data.polygons, face_cols):
            c = rgb(fc)
            for li in poly.loop_indices:
                attr.data[li].color = (c[0], c[1], c[2], 1.0)
    return ob


def paint_verts(ob, fn):
    """fn(координата вершины) -> цвет; плавная раскраска по вершинам."""
    me = ob.data
    attr = me.color_attributes.get("Col")
    cache = {}
    for loop in me.loops:
        vi = loop.vertex_index
        if vi not in cache:
            cache[vi] = rgb(fn(me.vertices[vi].co))
        c = cache[vi]
        attr.data[loop.index].color = (c[0], c[1], c[2], 1.0)
    return ob


def shade_faces(ob, value, seed=0):
    """Случайно осветлить/затемнить каждую грань отдельно."""
    rng = random.Random(seed)
    attr = ob.data.color_attributes.get("Col")
    for poly in ob.data.polygons:
        k = 1.0 + rng.uniform(-value, value)
        for li in poly.loop_indices:
            c = attr.data[li].color
            attr.data[li].color = (min(c[0] * k, 1.0), min(c[1] * k, 1.0), min(c[2] * k, 1.0), 1.0)
    return ob


def tint(ob, k):
    """Умножить яркость объекта на k."""
    attr = ob.data.color_attributes.get("Col")
    for d in attr.data:
        c = d.color
        d.color = (min(c[0] * k, 1.0), min(c[1] * k, 1.0), min(c[2] * k, 1.0), 1.0)
    return ob


def lerp(a, b, t):
    return a + (b - a) * t


def vmix(a, b, t):
    a, b = Vector(a), Vector(b)
    return a + (b - a) * t


# ---------- трубы, брёвна, брусья ----------

def tube(pts, radii, col=P.bark, seg=8, caps=True, smooth=70, mat=None, flat=1.0, name="tube"):
    """Труба вдоль ломаной pts с радиусами radii (число или список). Радиус 0 на конце — остриё."""
    pts = [Vector(p) for p in pts]
    if isinstance(radii, (int, float)):
        radii = [radii] * len(pts)
    bm = bmesh.new()
    rings = []
    prev_n = None
    for i, p in enumerate(pts):
        if i == 0:
            t = pts[1] - pts[0]
        elif i == len(pts) - 1:
            t = pts[-1] - pts[-2]
        else:
            t = pts[i + 1] - pts[i - 1]
        t.normalize()
        if prev_n is None:
            ref = Vector((1, 0, 0)) if abs(t.x) < 0.9 else Vector((0, 1, 0))
            n = (ref - t * ref.dot(t)).normalized()
        else:
            n = prev_n - t * prev_n.dot(t)
            if n.length < 1e-5:
                ref = Vector((1, 0, 0)) if abs(t.x) < 0.9 else Vector((0, 1, 0))
                n = ref - t * ref.dot(t)
            n.normalize()
        b = t.cross(n)
        prev_n = n
        r = radii[i]
        if r <= 1e-6:
            rings.append([bm.verts.new(p)])
        else:
            rings.append([bm.verts.new(p + (n * math.cos(math.tau * k / seg) + b * math.sin(math.tau * k / seg) * flat) * r) for k in range(seg)])
    for a, b2 in zip(rings, rings[1:]):
        if len(a) == 1 and len(b2) == 1:
            continue
        for k in range(seg):
            j = (k + 1) % seg
            if len(a) == 1:
                bm.faces.new((a[0], b2[k], b2[j]))
            elif len(b2) == 1:
                bm.faces.new((a[k], a[j], b2[0]))
            else:
                bm.faces.new((a[k], a[j], b2[j], b2[k]))
    if caps:
        if len(rings[0]) > 1:
            bm.faces.new(rings[0])
        if len(rings[-1]) > 1:
            bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return kit._finish(bm, name, col, mat, smooth)


def log(p0, p1, r, col=P.wood, seg=8, r2=None, end=None, mat=None, name="log"):
    """Бревно между точками; торцы красятся в цвет спила end."""
    p0, p1 = Vector(p0), Vector(p1)
    ob = tube([p0, p1], [r, r if r2 is None else r2], col=col, seg=seg, smooth=50, mat=mat, name=name)
    if end:
        d = (p1 - p0).normalized()
        paint_faces(ob, lambda c, n: end if abs(n.dot(d)) > 0.9 else None)
    return ob


def beam(p0, p1, w, h=None, col=P.wood, bevel=0.0, up=(0, 0, 1), mat=None, name="beam"):
    """Брус сечением w (по горизонтали) x h (по вертикали) между двумя точками."""
    p0, p1 = Vector(p0), Vector(p1)
    h = w if h is None else h
    d = p1 - p0
    length = d.length
    z = d.normalized()
    x = Vector(up).cross(z)
    if x.length < 1e-4:
        x = Vector((1, 0, 0))
    x.normalize()
    y = z.cross(x)
    ob = box((w, h, length), col=col, bevel=bevel, seg=1, mat=mat, name=name)
    m = Matrix((x, y, z)).transposed().to_4x4()
    m.translation = (p0 + p1) * 0.5
    ob.data.transform(m)
    return ob


def plank(size, at=(0, 0, 0), col=P.wood, rot=(0, 0, 0), bevel=0.015, base=False, mat=None):
    """Доска/брусок со снятой фаской (дешёвый по треугольникам)."""
    return box(size, at=at, col=col, bevel=bevel, seg=1, rot=rot, base=base, mat=mat, name="plank")


def slab(size, at=(0, 0, 0), col=P.wood, rot=(0, 0, 0), base=False, mat=None):
    """Брусок без фаски: 12 треугольников."""
    return box(size, at=at, col=col, bevel=0.0, rot=rot, base=base, mat=mat, name="slab")


def ring(r, tube_r, at=(0, 0, 0), col=P.iron, seg=12, rot=(0, 0, 0), mat=None, h=None):
    """Обруч вокруг оси Z: лента высотой h (или 2*tube_r) толщиной tube_r, внутри пусто."""
    h = tube_r * 2 if h is None else h
    return lathe([(r, -h / 2), (r + tube_r, -h / 2), (r + tube_r, h / 2), (r, h / 2)], at=at, col=col, seg=seg, rot=rot, mat=mat, smooth=50, name="ring", cap=False)


def hexa(lo, hi, col=P.stone, bevel=0.04, jit=0.0, seed=0, vary=0.0, smooth=30, mat=None):
    """Шестигранник по восьми углам: lo — 4 нижних угла по кругу, hi — 4 верхних над ними. Клинья арок, косые блоки."""
    bm = bmesh.new()
    a = [bm.verts.new(v) for v in lo]
    b = [bm.verts.new(v) for v in hi]
    bm.faces.new(a)
    bm.faces.new(b)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((a[i], a[j], b[j], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES")
    ob = kit._finish(bm, "hexa", col, mat, smooth)
    if jit:
        jitter(ob, jit, seed=seed, freq=1.7)
    if vary:
        shade(ob, vary, random.Random(seed))
    return ob


# ---------- камень и листва ----------

def blob(r, at=(0, 0, 0), col=P.leaf, seed=0, scale=(1, 1, 0.8), rough=0.22, sub=3, smooth=75, rot=(0, 0, 0)):
    """Мягкий ком листвы."""
    return rock(r, at=at, col=col, seed=seed, scale=scale, rough=rough, sub=sub, flat_bottom=False, rot=rot, smooth=smooth, name="blob")


def chop(ob, n=6, seed=0, lo=0.7, hi=0.95, zbias=(-0.3, 1.0)):
    """Срезать камень случайными плоскостями — появляются плоские грани-сколы."""
    rng = random.Random(seed * 7919 + 13)
    me = ob.data
    cen = sum((v.co for v in me.vertices), Vector()) / len(me.vertices)
    for _ in range(n):
        d = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(*zbias)))
        if d.length < 0.1:
            continue
        d.normalize()
        ext = max((v.co - cen).dot(d) for v in me.vertices)
        t = ext * rng.uniform(lo, hi)
        for v in me.vertices:
            s = (v.co - cen).dot(d)
            if s > t:
                v.co -= d * (s - t)
    return ob


def _hash01(*vals):
    return random.Random(hash(tuple(vals)) & 0xFFFFFF).random()


def stone_paint(ob, base=P.stone, light=P.stone_light, dark=P.stone_dark, seed=0, vary=0.07):
    """Камень: верхние грани светлее, нижние темнее; грани одной плоскости получают один оттенок."""
    zs = [v.co.z for v in ob.data.vertices]
    z0, z1 = min(zs), max(zs)
    span = (z1 - z0) or 1.0

    def fn(c, n):
        t = n.z * 0.5 + 0.5
        col = mix(dark, base, min(t * 1.6, 1.0)) if t < 0.62 else mix(base, light, min((t - 0.62) / 0.3, 1.0))
        h = (c.z - z0) / span
        if h < 0.2:
            col = mix(col, dark, 0.55 * (1 - h / 0.2))
        k = (_hash01(round(n.x * 5), round(n.y * 5), round(n.z * 5), seed) - 0.5) * 2 * vary
        return mix(col, P.white if k > 0 else P.black, abs(k))

    return paint_faces(ob, fn)


def moss(ob, col=None, nz=0.5, seed=0, amount=0.55, freq=1.3, zmin=None):
    """Мох на поверхностях, смотрящих вверх: мягкие пятна по шуму (смешивание по вершинам)."""
    col = rgb(col or P.moss)
    hi = rgb(C.moss_light)
    off = Vector((seed * 3.3, seed * 1.7, seed * 5.9))
    me = ob.data
    me.update()
    attr = me.color_attributes.get("Col")
    cache = {}
    for poly in me.polygons:
        for li in poly.loop_indices:
            vi = me.loops[li].vertex_index
            if vi not in cache:
                v = me.vertices[vi]
                up = v.normal.z
                t = 0.0
                if up > nz and (zmin is None or v.co.z >= zmin):
                    nv = mnoise.noise(v.co * freq + off) * 0.5 + 0.5
                    t = (nv + (up - nz) * 0.8 - (1.0 - amount)) / 0.12
                    t = max(0.0, min(1.0, t))
                k = mnoise.noise(v.co * freq * 2.7 + off) * 0.5 + 0.5
                cache[vi] = (t, k)
            t, k = cache[vi]
            if t <= 0.0 or poly.normal.z < nz * 0.6:
                continue
            c = attr.data[li].color
            m = [col[i] + (hi[i] - col[i]) * k * 0.7 for i in range(3)]
            attr.data[li].color = (c[0] + (m[0] - c[0]) * t, c[1] + (m[1] - c[1]) * t, c[2] + (m[2] - c[2]) * t, 1.0)
    return ob


def boulder(r, at=(0, 0, 0), seed=0, scale=(1, 1, 0.8), col=P.stone, rough=0.16, sub=3, cuts=10, rot=(0, 0, 0), flat_bottom=True,
            light=P.stone_light, dark=P.stone_dark, mossy=0.0, smooth=30, lo=0.6, hi=0.9, boxy=0.3, zbias=(-0.3, 1.0)):
    """Рубленый валун: шар, подтянутый к кубу (boxy 0..1), шум, срезы плоскостями, раскраска, мох.
    Размер примерно 2r*scale; геометрия уже стоит в точке at на земле."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    off = Vector((seed * 13.7, seed * 7.3, seed * 3.1))
    for v in bm.verts:
        m = max(abs(v.co.x), abs(v.co.y), abs(v.co.z))
        p = v.co / (m ** boxy)
        n = mnoise.noise(v.co * 1.3 + off) * rough + mnoise.noise(v.co * 2.9 + off) * rough * 0.4
        v.co = p * (1.0 + n)
    bmesh.ops.scale(bm, vec=(r * scale[0], r * scale[1], r * scale[2]), verts=bm.verts)
    ob = kit._finish(bm, "boulder", col, None, smooth)
    if cuts:
        chop(ob, cuts, seed, lo=lo, hi=hi, zbias=zbias)
    if rot != (0, 0, 0):
        move(ob, rot=rot)
    zs = [v.co.z for v in ob.data.vertices]
    if flat_bottom:
        zcut = min(zs) + 0.16 * (max(zs) - min(zs))
        for v in ob.data.vertices:
            if v.co.z < zcut:
                v.co.z = zcut
        move(ob, at=(0, 0, -zcut))
    ob.data.update()
    stone_paint(ob, col, light, dark, seed)
    if mossy > 0:
        moss(ob, seed=seed, amount=mossy)
    move(ob, at=at)
    return ob


def block(size, at=(0, 0, 0), col=P.stone, rot=(0, 0, 0), seed=0, bevel=0.05, jit=0.02, base=True, vary=0.08):
    """Тёсаный каменный блок: фаска, лёгкая неровность, свой оттенок."""
    rng = random.Random(seed)
    ob = box(size, col=col, bevel=bevel, seg=1, base=base, smooth=30, name="block")
    if jit:
        jitter(ob, jit, seed=seed, freq=1.7)
    shade(ob, vary, rng)
    move(ob, at=at, rot=rot)
    return ob


# ---------- крыши ----------

def shingles(e0, e1, r0, r1, rows=5, cols=7, col=P.roof_red, thick=0.06, seed=0, vary=0.14, ragged=0.08, over=0.35, under=None, lift=0.02):
    """Скат крыши из рядов черепицы/дранки.
    e0, e1 — концы карниза (нижний край), r0, r1 — концы конька (верхний край), в том же порядке слева направо.
    Черепицы лежат рядами внахлёст, у каждой свой оттенок. under — цвет подложки (по умолчанию тёмный col)."""
    rng = random.Random(seed)
    e0, e1, r0, r1 = Vector(e0), Vector(e1), Vector(r0), Vector(r1)
    nrm = (e1 - e0).cross(r0 - e0)
    if nrm.length < 1e-6:
        nrm = (e1 - e0).cross(r1 - e0)
    nrm.normalize()
    if nrm.z < 0:
        nrm = -nrm

    def S(u, v):
        return vmix(vmix(e0, e1, u), vmix(r0, r1, u), v)

    verts, faces, fcols = [], [], []
    under = under or mix(col, P.black, 0.55)
    # подложка
    verts += [S(0, 0) + nrm * lift * 0.2, S(1, 0) + nrm * lift * 0.2, S(1, 1) + nrm * lift * 0.2, S(0, 1) + nrm * lift * 0.2]
    faces.append((0, 1, 2, 3))
    fcols.append(under)
    dv = 1.0 / rows
    for i in range(rows):
        v0 = i * dv - (dv * over if i > 0 else dv * 0.12)
        v1 = (i + 1) * dv
        # ширина ряда сужается к коньку — подгоняем число черепиц
        wr = ((vmix(e0, r0, (i + 0.5) * dv)) - (vmix(e1, r1, (i + 0.5) * dv))).length
        we = (e1 - e0).length or 1.0
        n = max(1, int(round(cols * wr / we)))
        stag = 0.5 if i % 2 else 0.0
        edges = [0.0] + [(j + stag) / n for j in range(0 if stag == 0 else 0, n) if 0.0 < (j + stag) / n < 1.0] + [1.0]
        edges = sorted(set(edges))
        row_k = 1.0 - 0.10 * (i / max(rows - 1, 1)) + rng.uniform(-0.03, 0.03)
        for a, b in zip(edges, edges[1:]):
            gap = 0.012 / max(n, 1) * cols * 0.5
            ua, ub = a + (gap if a > 0 else 0), b - (gap if b < 1 else 0)
            jv = rng.uniform(-ragged, ragged) * dv
            va = v0 + jv
            base = len(verts)
            lo_l, lo_r = S(ua, va), S(ub, va)
            hi_l, hi_r = S(ua, v1), S(ub, v1)
            t_lo, t_hi = thick * 1.0, thick * 0.35
            verts += [lo_l + nrm * (lift + t_lo * 0.4), lo_r + nrm * (lift + t_lo * 0.4), hi_r + nrm * lift, hi_l + nrm * lift,
                      lo_l + nrm * (lift + t_lo * 1.4), lo_r + nrm * (lift + t_lo * 1.4), hi_r + nrm * (lift + t_hi), hi_l + nrm * (lift + t_hi)]
            k = row_k * (1.0 + rng.uniform(-vary, vary))
            c = mix(col, P.white if k > 1 else P.black, min(abs(k - 1.0) * 1.2, 0.9))
            cd = mix(c, P.black, 0.3)
            faces += [(base + 4, base + 5, base + 6, base + 7), (base, base + 1, base + 5, base + 4),
                      (base, base + 4, base + 7, base + 3), (base + 1, base + 2, base + 6, base + 5)]
            fcols += [c, cd, cd, cd]
    return raw(verts, faces, col=col, smooth=0, face_cols=fcols, name="shingles")


def gable_roof(w, d, z, rise, col=P.roof_red, over=0.3, rows=5, cols=7, thick=0.07, seed=0, ridge_col=None, ragged=0.08, vary=0.14, barge=P.wood_dark, gable_col=None, at=(0, 0)):
    """Двускатная крыша, конёк вдоль X. w — длина по X (с выносом), d — ширина по Y (с выносом),
    z — высота карниза, rise — подъём до конька. Возвращает список деталей."""
    x0, x1 = at[0] - w / 2, at[0] + w / 2
    y0, y1 = at[1] - d / 2, at[1] + d / 2
    yc = at[1]
    parts = [
        shingles((x0, y1, z), (x1, y1, z), (x0, yc, z + rise), (x1, yc, z + rise), rows, cols, col, thick, seed, vary, ragged),
        shingles((x1, y0, z), (x0, y0, z), (x1, yc, z + rise), (x0, yc, z + rise), rows, cols, col, thick, seed + 1, vary, ragged),
    ]
    rc = ridge_col or mix(col, P.black, 0.25)
    parts.append(beam((x0 - 0.05, yc, z + rise + thick * 0.6), (x1 + 0.05, yc, z + rise + thick * 0.6), 0.2, 0.14, col=rc, bevel=0.03))
    if barge:
        for x in (x0 + 0.03, x1 - 0.03):
            for y in (y0, y1):
                parts.append(beam((x, y, z - 0.03), (x, yc, z + rise - 0.03), 0.09, 0.16, col=barge))
    return parts


def hip_roof(w, d, z, rise, col=P.roof_red, rows=4, cols=5, thick=0.07, seed=0, ridge=0.0, at=(0, 0), vary=0.14, ragged=0.08):
    """Шатровая (ridge=0) или вальмовая крыша: ridge — длина конька по X."""
    x0, x1 = at[0] - w / 2, at[0] + w / 2
    y0, y1 = at[1] - d / 2, at[1] + d / 2
    ra, rb = (at[0] - ridge / 2, at[1], z + rise), (at[0] + ridge / 2, at[1], z + rise)
    parts = [
        shingles((x0, y1, z), (x1, y1, z), ra, rb, rows, cols, col, thick, seed, vary, ragged),
        shingles((x1, y0, z), (x0, y0, z), rb, ra, rows, cols, col, thick, seed + 1, vary, ragged),
        shingles((x1, y1, z), (x1, y0, z), rb, rb, rows, max(2, int(cols * d / w)), col, thick, seed + 2, vary, ragged),
        shingles((x0, y0, z), (x0, y1, z), ra, ra, rows, max(2, int(cols * d / w)), col, thick, seed + 3, vary, ragged),
    ]
    rc = mix(col, P.black, 0.3)
    for (ex, ey), rp in (((x0, y0), ra), ((x0, y1), ra), ((x1, y0), rb), ((x1, y1), rb)):
        parts.append(beam((ex, ey, z + thick), (rp[0], rp[1], rp[2] + thick), 0.12, 0.1, col=rc))
    if ridge > 0:
        parts.append(beam((ra[0], ra[1], ra[2] + thick), (rb[0], rb[1], rb[2] + thick), 0.16, 0.12, col=rc))
    return parts


# ---------- колёса, верёвки, мелочи ----------

def wheel(r, w=0.12, at=(0, 0, 0), col=P.wood, spokes=6, seg=12, hub=P.iron, iron=True, phase=0.2):
    """Колесо со спицами, ось вдоль X, центр в at."""
    rim_t = r * 0.2
    parts = []
    felloe = lathe([(r - rim_t, -w / 2), (r, -w / 2), (r, w / 2), (r - rim_t, w / 2), (r - rim_t, -w / 2)], col=col, seg=seg, smooth=40, cap=False)
    shade_faces(felloe, 0.07, seed=int(r * 100))
    parts.append(felloe)
    if iron:
        parts.append(lathe([(r, -w * 0.42), (r + 0.015, -w * 0.42), (r + 0.015, w * 0.42), (r, w * 0.42)], col=P.iron, seg=seg, mat=METAL(), smooth=40, cap=False))
    parts.append(cyl(r * 0.2, w * 1.5, col=mix(col, P.black, 0.25), seg=8))
    parts.append(cyl(r * 0.09, w * 1.9, col=hub, seg=6, mat=METAL()))
    for i in range(spokes):
        a = math.tau * i / spokes + phase
        parts.append(beam((math.cos(a) * r * 0.15, math.sin(a) * r * 0.15, 0), (math.cos(a) * (r - rim_t * 0.8), math.sin(a) * (r - rim_t * 0.8), 0), w * 0.42, r * 0.09, col=mix(col, P.wood_light, 0.3), up=(0, 0, 1)))
    ob = join(parts, "wheel")
    move(ob, rot=(0, 90, 0))
    move(ob, at=at)
    return ob


def rope(pts, r=0.02, col=P.rope, seg=5):
    return tube(pts, r, col=col, seg=seg, smooth=80, name="rope")


def coil(p0, p1, r, turns=5, col=P.rope, seg=8, thick=None):
    """Верёвочная обмотка вокруг оси p0->p1: ребристый валик."""
    p0, p1 = Vector(p0), Vector(p1)
    length = (p1 - p0).length
    thick = thick or length / turns / 2
    prof = [(r * 0.6, 0.0)]
    for i in range(turns):
        z0 = length * i / turns
        z1 = length * (i + 1) / turns
        prof += [(r, z0 + (z1 - z0) * 0.08), (r + thick, (z0 + z1) / 2), (r, z1 - (z1 - z0) * 0.08)]
    prof.append((r * 0.6, length))
    ob = lathe(prof, col=col, seg=seg, smooth=70, name="coil")
    shade_faces(ob, 0.08, seed=turns)
    q = Vector((0, 0, 1)).rotation_difference((p1 - p0).normalized())
    ob.data.transform(Matrix.Translation(p0) @ q.to_matrix().to_4x4())
    return ob


def disc_rings(r, z, col_a, col_b, seg=10, rings=4, at=(0, 0), seed=0, bark=None):
    """Спил с годовыми кольцами: концентрические полосы двух цветов, нормаль вверх."""
    rng = random.Random(seed)
    verts, faces, fcols = [], [], []
    radii = [r * (1.0 - i / rings) for i in range(rings)]
    for ri, rad in enumerate(radii):
        for k in range(seg):
            a = math.tau * k / seg
            j = 1.0 + (rng.uniform(-0.05, 0.05) if ri else 0.0)
            verts.append((at[0] + math.cos(a) * rad * j, at[1] + math.sin(a) * rad * j, z))
    verts.append((at[0], at[1], z))
    for ri in range(rings - 1):
        for k in range(seg):
            j = (k + 1) % seg
            faces.append((ri * seg + k, ri * seg + j, (ri + 1) * seg + j, (ri + 1) * seg + k))
            fcols.append(bark if (bark and ri == 0) else (col_a if ri % 2 else col_b))
    last = (rings - 1) * seg
    for k in range(seg):
        faces.append((last + k, last + (k + 1) % seg, len(verts) - 1))
        fcols.append(col_a if (rings - 1) % 2 else col_b)
    return raw(verts, faces, col=col_a, smooth=0, face_cols=fcols, name="rings")


def orient(ob, axis_from, axis_to, at=(0, 0, 0)):
    """Повернуть геометрию так, чтобы направление axis_from стало axis_to, и перенести в at."""
    q = Vector(axis_from).normalized().rotation_difference(Vector(axis_to).normalized())
    ob.data.transform(Matrix.Translation(at) @ q.to_matrix().to_4x4())
    return ob


# ---------- готовые мелкие предметы (идут и в постройки) ----------

def barrel(r=0.3, h=0.8, at=(0, 0, 0), col=P.wood, seg=12, rot=(0, 0, 0), seed=0, hoops=(0.2, 0.8), lid=True):
    """Бочка стоймя: клёпки разных оттенков, железные обручи, утопленная крышка."""
    R = random.Random(seed)
    tones = [col, mix(col, P.wood_light, 0.35), mix(col, P.wood_dark, 0.3), mix(col, P.wood_light, 0.15)]
    body = lathe([(r * 0.8, 0.0), (r * 0.94, h * 0.2), (r, h * 0.5), (r * 0.94, h * 0.8), (r * 0.8, h)], col=col, seg=seg, smooth=32, cap=False)
    st = [R.choice(tones) for _ in range(seg)]
    paint_faces(body, lambda c, n: st[int((math.atan2(c.y, c.x) % math.tau) / math.tau * seg) % seg])
    parts = [body]
    if lid:
        parts.append(cyl(r * 0.805, 0.03, at=(0, 0, h - 0.045), col=mix(col, P.wood_light, 0.5), seg=seg))
    for t in hoops:
        rr = r * (0.8 + 0.2 * math.sin(math.pi * t) ** 0.8) * 0.985
        parts.append(ring(rr, 0.022, at=(0, 0, h * t), h=h * 0.07, col=P.iron, seg=seg, mat=METAL()))
    ob = join(parts, "barrel")
    return move(ob, at=at, rot=rot)


def crate(s=0.7, at=(0, 0, 0), rot=(0, 0, 0), col=P.wood_light, seed=0, h=None):
    """Ящик: тёмные доски внутри рамы из брусков, укосины на боках."""
    R = random.Random(seed)
    h = h or s
    t = s * 0.11
    dark = mix(col, P.wood, 0.55)
    parts = [slab((s - t * 0.8, s - t * 0.8, h - t * 0.8), at=(0, 0, h / 2), col=dark)]
    shade_faces(parts[0], 0.06, seed)
    a, b = s / 2 - t / 2, h - t / 2
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(slab((t, t, h), at=(sx * a, sy * a, h / 2), col=col))
        for z in (t / 2, b):
            parts.append(slab((t * 0.9, s - t, t * 0.9), at=(sx * a, 0, z), col=mix(col, P.wood_light, 0.2)))
            parts.append(slab((s - t, t * 0.9, t * 0.9), at=(0, sx * a, z), col=mix(col, P.wood_light, 0.2)))
    for sx in (-1, 1):
        parts.append(beam((sx * (a + t * 0.2), -a + t / 2, t), (sx * (a + t * 0.2), a - t / 2, h - t), t * 0.5, t * 0.8, col=mix(col, P.wood, 0.25), up=(1, 0, 0)))
        parts.append(beam((-a + t / 2, sx * (a + t * 0.2), t), (a - t / 2, sx * (a + t * 0.2), h - t), t * 0.5, t * 0.8, col=mix(col, P.wood, 0.25), up=(0, 1, 0)))
    for o in parts[1:]:
        shade(o, 0.07, R)
    ob = join(parts, "crate")
    return move(ob, at=at, rot=rot)


def sack(r=0.28, h=0.6, at=(0, 0, 0), rot=(0, 0, 0), col=None, seed=0, seg=8, tie=True):
    """Мешок: пузатый, с перетянутой горловиной."""
    col = col or mix(P.thatch, P.leather, 0.45)
    body = lathe([(r * 0.55, 0.0), (r * 0.96, h * 0.1), (r, h * 0.38), (r * 0.78, h * 0.66), (r * 0.3, h * 0.84), (r * 0.42, h)], col=col, seg=seg, smooth=70)
    jitter(body, r * 0.07, seed=seed, freq=3.0)
    paint_grad(body, mix(col, P.black, 0.3), mix(col, P.white, 0.12))
    parts = [body]
    if tie:
        parts.append(ring(r * 0.27, r * 0.07, at=(0, 0, h * 0.84), h=r * 0.14, col=P.rope, seg=6))
    ob = join(parts, "sack")
    return move(ob, at=at, rot=rot)


def lantern(at=(0, 0, 0), s=0.14, name="lantern", strength=4.0):
    """Фонарь: железная клетка со светящимся стеклом. at — точка подвеса (верх)."""
    x, y, z = at
    h = s * 1.5
    parts = [
        slab((s * 0.72, s * 0.72, h * 0.72), at=(x, y, z - s * 0.5 - h * 0.45), col=P.fire, mat=glow(name, P.fire, strength)),
        lathe([(s * 0.62, 0.0), (s * 0.2, s * 0.4), (0.0, s * 0.5)], at=(x, y, z - s * 0.5), col=P.iron, seg=4, rot=(0, 0, 45), mat=METAL(), smooth=0),
        slab((s * 0.95, s * 0.95, s * 0.14), at=(x, y, z - s * 0.5 - h * 0.86), col=P.iron, mat=METAL()),
    ]
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(slab((s * 0.1, s * 0.1, h * 0.8), at=(x + sx * s * 0.4, y + sy * s * 0.4, z - s * 0.5 - h * 0.43), col=P.iron, mat=METAL()))
    parts.append(ring(s * 0.12, s * 0.05, at=(x, y, z + s * 0.08), rot=(90, 0, 0), col=P.iron, seg=6, mat=METAL()))
    return join(parts, "lantern")


def flames(at=(0, 0, 0), r=0.2, h=0.5, n=3, seed=0, name="fire", strength=6.0, col=None):
    """Языки пламени: несколько гранёных светящихся конусов."""
    R = random.Random(seed)
    col = col or P.fire
    g = glow(name, col, strength)
    parts = []
    for k in range(n):
        a = math.tau * k / max(n, 1) + R.uniform(-0.4, 0.4)
        d = r * 0.45 if k else 0.0
        hh = h if k == 0 else h * R.uniform(0.5, 0.75)
        rr = r * (0.6 if k == 0 else 0.42)
        parts.append(lathe([(rr * 0.6, 0.0), (rr, hh * 0.28), (rr * 0.45, hh * 0.68), (0.0, hh)], at=(at[0] + math.cos(a) * d, at[1] + math.sin(a) * d, at[2]),
                           rot=(R.uniform(-10, 10), R.uniform(-10, 10), R.uniform(0, 90)), col=col, seg=5, mat=g, smooth=0, cap=False))
    return join(parts, "flames")


RUNES = [
    [((0, -1), (0, 1)), ((0, 1), (0.6, 0.5)), ((0, 0.2), (0.6, -0.3))],
    [((-0.5, -1), (-0.5, 1)), ((-0.5, 1), (0.5, 0.3)), ((0.5, 0.3), (0.5, -1))],
    [((0, -1), (0, 1)), ((-0.5, 0.4), (0.5, -0.4)), ((-0.5, -0.4), (0.5, 0.4))],
    [((-0.5, 1), (0.5, 0)), ((0.5, 0), (-0.5, -1)), ((-0.5, 0), (0.1, 0.5))],
    [((0, -1), (0, 1)), ((0, 1), (0.55, 0.45)), ((0.55, 0.45), (0, 0))],
    [((-0.5, -1), (0, 1)), ((0, 1), (0.5, -1)), ((-0.3, -0.2), (0.3, -0.2))],
]


def rune(kind, at, size=0.2, yaw=0.0, mat=None, thick=0.035, up=(0, 0, 1), right=None, raise_=0.012, col=P.crystal):
    """Руна из светящихся штрихов. Лежит в плоскости с нормалью up; right — направление «вправо» в этой плоскости."""
    up = Vector(up).normalized()
    if right is None:
        right = Vector((math.cos(yaw), math.sin(yaw), 0.0))
    right = Vector(right).normalized()
    fwd = up.cross(right)
    at = Vector(at)
    parts = []
    for (x0, y0), (x1, y1) in RUNES[kind % len(RUNES)]:
        p0 = at + right * x0 * size * 0.5 + fwd * y0 * size * 0.5 + up * raise_
        p1 = at + right * x1 * size * 0.5 + fwd * y1 * size * 0.5 + up * raise_
        parts.append(beam(p0, p1, thick, raise_ * 2.2, col=col, up=up, mat=mat))
    return join(parts, "rune")


class Acc:
    """Накопитель мелкой геометрии с цветом на грань — для травы, цветов и прочей мелочи."""

    def __init__(self):
        self.v, self.f, self.c = [], [], []

    def add(self, verts, faces, col):
        base = len(self.v)
        self.v += [tuple(v) for v in verts]
        self.f += [tuple(base + i for i in f) for f in faces]
        self.c += [col] * len(faces) if isinstance(col, str) else list(col)
        return self

    def stick(self, p0, p1, r0, r1=None, sides=3, col=P.leaf, tip=False, phase=0.0):
        """Гранёный стебель без торцов; tip=True — сходится в остриё."""
        p0, p1 = Vector(p0), Vector(p1)
        r1 = r0 if r1 is None else r1
        d = (p1 - p0).normalized()
        ref = Vector((1, 0, 0)) if abs(d.x) < 0.9 else Vector((0, 1, 0))
        n = (ref - d * ref.dot(d)).normalized()
        b = d.cross(n)
        lo = [p0 + (n * math.cos(math.tau * k / sides + phase) + b * math.sin(math.tau * k / sides + phase)) * r0 for k in range(sides)]
        if tip:
            faces = [(k, (k + 1) % sides, sides) for k in range(sides)]
            return self.add(lo + [p1], faces, col)
        hi = [p1 + (n * math.cos(math.tau * k / sides + phase) + b * math.sin(math.tau * k / sides + phase)) * r1 for k in range(sides)]
        faces = [(k, (k + 1) % sides, sides + (k + 1) % sides, sides + k) for k in range(sides)]
        return self.add(lo + hi, faces, col)

    def build(self, name="acc", smooth=0, mat=None, recalc=False):
        return raw(self.v, self.f, smooth=smooth, face_cols=self.c, name=name, mat=mat, recalc=recalc)


# ---------- запуск: сборка, экспорт, листы предпросмотра ----------

REG = []
BUDGET = {}


def model(name, budget):
    def deco(fn):
        REG.append((name, fn))
        BUDGET[name] = budget
        return fn
    return deco


def meshes_of(ob):
    return [o for o in [ob] + list(ob.children_recursive) if o.type == "MESH"]


def measure(ob):
    bpy.context.view_layer.update()
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    n = 0
    for o in meshes_of(ob):
        mw = o.matrix_world
        for v in o.data.vertices:
            w = mw @ v.co
            lo = Vector((min(lo.x, w.x), min(lo.y, w.y), min(lo.z, w.z)))
            hi = Vector((max(hi.x, w.x), max(hi.y, w.y), max(hi.z, w.z)))
        n += tris(o)
    return lo, hi, n


def run(sheets=()):
    """Собрать и сохранить все зарегистрированные модели; с ключом preview — снять листы.
    sheets: [(имя_листа, [модели], {опции: gap, zoom, yaw, pitches, size})]"""
    fns = dict(REG)
    lines = []
    for name, fn in REG:
        if ONLY and name not in ONLY:
            continue
        reset()
        ob = fn()
        lo, hi, n = measure(ob)
        flag = "" if n <= BUDGET[name] else "  !!! OVER %d" % BUDGET[name]
        lines.append("SIZE %-16s %5.2f x %5.2f x %5.2f  z[%.2f..%.2f] y[%.2f..%.2f] %5d tris%s" % (name, hi.x - lo.x, hi.y - lo.y, hi.z - lo.z, lo.z, hi.z, lo.y, hi.y, n, flag))
        if not NOEXPORT:
            export(name, ob)
    if SHOW:
        for sheet_name, names, opt in sheets:
            if ONLY and not (set(names) & ONLY):
                continue
            reset()
            x = 0.0
            gap = opt.get("gap", 0.6)
            for nm in reversed(names):
                ob = fns[nm]()
                lo, hi, _ = measure(ob)
                ob.location.x += x - lo.x
                ob.location.y -= (lo.y + hi.y) / 2
                x += (hi.x - lo.x) + gap
            bpy.context.view_layer.update()
            size = opt.get("size", (1280, 720))
            for pitch in opt.get("pitches", (24, 55)):
                preview("%s_p%d" % (sheet_name, pitch), yaw=opt.get("yaw", 32), pitch=pitch, zoom=opt.get("zoom", 0.85), size=size)
    print("\n".join(lines))
