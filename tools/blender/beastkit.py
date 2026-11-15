"""Осада: добавки к kit.py для зверей и осадных машин.

- tube(): гладкая труба по ломаной/сплайну с переменным радиусом (шеи, хвосты, лапы, рога);
- spike()/tuft(): шипы и клочья шерсти;
- skin(): мягкая привязка — веса вершин задаёт функция (хвост, цепи, перепонка крыла);
- tint(): плавная раскраска по положению и нормали вершины;
- E()/RX()/RY()/RZ()/RA(): собрать поворот из нескольких и выдать углы для Rig.action;
- curve()/sample(): периодические дорожки ключей со сдвигом фазы;
- posed()/check(): где оказалась сетка в заданном кадре (чтобы поза смерти лежала на земле).
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
from kit import *  # noqa: E402,F401,F403

import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402


# ---------- повороты ----------

def RX(a):
    return Matrix.Rotation(math.radians(a), 3, "X")


def RY(a):
    return Matrix.Rotation(math.radians(a), 3, "Y")


def RZ(a):
    return Matrix.Rotation(math.radians(a), 3, "Z")


def RA(axis, a):
    return Matrix.Rotation(math.radians(a), 3, Vector(axis).normalized())


def E(*mats):
    """Произведение поворотов (последний применяется первым) -> (rx, ry, rz) в градусах для Rig.action."""
    m = Matrix.Identity(3)
    for x in mats:
        m = m @ x
    e = m.to_euler("XYZ")
    return (math.degrees(e.x), math.degrees(e.y), math.degrees(e.z))


# ---------- дорожки ключей ----------

def _lerp(a, b, k):
    if isinstance(a, (int, float)):
        return a + (b - a) * k
    return tuple(x + (y - x) * k for x, y in zip(a, b))


def curve(pts, loop=True, ease=True):
    """pts = [(t, значение), ...], t в долях цикла. Возвращает функцию f(t) с плавными переходами."""
    pts = sorted(pts, key=lambda p: p[0])

    def fn(t):
        if loop:
            t = t % 1.0
            seq = [(pts[-1][0] - 1.0, pts[-1][1])] + pts + [(pts[0][0] + 1.0, pts[0][1])]
        else:
            seq = pts
            if t <= seq[0][0]:
                return seq[0][1]
            if t >= seq[-1][0]:
                return seq[-1][1]
        for (t0, v0), (t1, v1) in zip(seq, seq[1:]):
            if t0 <= t <= t1:
                k = (t - t0) / (t1 - t0) if t1 > t0 else 0.0
                if ease:
                    k = k * k * (3.0 - 2.0 * k)
                return _lerp(v0, v1, k)
        return seq[-1][1]

    return fn


def sample(length, fn, phase=0.0, step=1):
    """Ключи на каждый кадр: [(кадр, fn(доля цикла + фаза))]."""
    frames = list(range(0, length + 1, step))
    if frames[-1] != length:
        frames.append(length)
    return [(f, fn(f / float(length) + phase)) for f in frames]


def wave(t, amp=1.0, phase=0.0, mult=1.0):
    return amp * math.sin(math.tau * (t * mult + phase))


def scale_keys(rig, act, bone, keys):
    """Ключи масштаба кости в уже созданном действии: [(кадр, s)]."""
    ad = rig.ob.animation_data
    ad.action = act
    pb = rig.ob.pose.bones[bone]
    for frame, s in keys:
        pb.scale = (s, s, s)
        pb.keyframe_insert("scale", frame=frame)
    pb.scale = (1, 1, 1)
    ad.action = None


# ---------- геометрия ----------

def _cr(p0, p1, p2, p3, t):
    return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t)


def spline(vals, n):
    """Сплайн Катмулла—Рома через значения (числа или Vector) -> n+1 точек."""
    m = len(vals) - 1
    out = []
    for k in range(n + 1):
        u = k / float(n) * m
        i = min(int(u), m - 1)
        t = u - i
        out.append(_cr(vals[max(i - 1, 0)], vals[i], vals[i + 1], vals[min(i + 2, m)], t))
    return out


def tube(pts, radii, col=P.skin, seg=10, n=0, aspect=1.0, up=(0, 0, 1), mat=None, cap0=True, cap1=True, smooth=180, name="tube"):
    """Труба по точкам pts с радиусами radii. n>0 — сгладить сплайном в n отрезков.
    aspect — ширина поперёк (вдоль оси side = касательная × up) относительно высоты."""
    pts = [Vector(p) for p in pts]
    if isinstance(radii, (int, float)):
        radii = [float(radii)] * len(pts)
    radii = [float(r) for r in radii]
    if isinstance(aspect, (int, float)):
        aspect = [float(aspect)] * len(pts)
    aspect = [float(a) for a in aspect]
    if n and len(pts) > 2:
        pts = spline(pts, n)
        radii = [max(r, 1e-3) for r in spline(radii, n)]
        aspect = spline(aspect, n)
    upv = Vector(up).normalized()
    frames = []
    prev = None
    last = len(pts) - 1
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, last)] - pts[max(i - 1, 0)]).normalized()
        side = t.cross(upv)
        if side.length < 1e-3:
            side = prev.copy() if prev is not None else t.orthogonal()
        side.normalize()
        if prev is not None and side.dot(prev) < 0.0:
            side.negate()
        prev = side
        nrm = side.cross(t).normalized()
        frames.append((p, t, side, nrm, radii[i], aspect[i]))
    rings = []  # (центр, side, nrm, r, aspect) или (точка,)
    if cap0:
        p, t, side, nrm, r, a = frames[0]
        rings.append((p - t * r,))
        rings.append((p - t * r * 0.8, side, nrm, r * 0.6, a))
        rings.append((p - t * r * 0.42, side, nrm, r * 0.9, a))
    for p, t, side, nrm, r, a in frames:
        rings.append((p, side, nrm, r, a))
    if cap1:
        p, t, side, nrm, r, a = frames[-1]
        rings.append((p + t * r * 0.42, side, nrm, r * 0.9, a))
        rings.append((p + t * r * 0.8, side, nrm, r * 0.6, a))
        rings.append((p + t * r,))
    bm = bmesh.new()
    loops = []
    for ring in rings:
        if len(ring) == 1:
            loops.append([bm.verts.new(ring[0])])
        else:
            c, side, nrm, r, a = ring
            loops.append([bm.verts.new(c + (side * (math.cos(math.tau * k / seg) * a) + nrm * math.sin(math.tau * k / seg)) * r) for k in range(seg)])
    for a, b in zip(loops, loops[1:]):
        for i in range(seg):
            j = (i + 1) % seg
            if len(a) == 1:
                bm.faces.new((a[0], b[i], b[j]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[j], b[0]))
            else:
                bm.faces.new((a[i], a[j], b[j], b[i]))
    if len(loops[0]) > 1:
        bm.faces.new(loops[0])
    if len(loops[-1]) > 1:
        bm.faces.new(loops[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return kit._finish(bm, name, col, mat, smooth)


def aim(ob, p0, p1, roll=0.0):
    """Деталь, построенную вдоль +Z от нуля, поставить в p0 и направить на p1."""
    p0, p1 = Vector(p0), Vector(p1)
    q = Vector((0, 0, 1)).rotation_difference((p1 - p0).normalized())
    ob.data.transform(Matrix.Translation(p0) @ q.to_matrix().to_4x4() @ Matrix.Rotation(math.radians(roll), 4, "Z"))
    return ob


def spike(base, tip, r, col=P.bone, seg=6, mat=None, flat=1.0, bulge=0.72, name="spike"):
    """Шип/клык/коготь от base к tip."""
    base, tip = Vector(base), Vector(tip)
    length = (tip - base).length
    ob = lathe([(r, 0.0), (r * bulge, length * 0.42), (r * 0.3, length * 0.82), (0.0, length)], col=col, seg=seg, mat=mat, smooth=180, scale=(1.0, flat, 1.0), name=name)
    return aim(ob, base, tip)


def tuft(base, direction, length, r, col, seg=6, name="tuft"):
    """Клок шерсти: толстый у основания, острый на конце; основание утоплено в тело."""
    base = Vector(base)
    d = Vector(direction).normalized()
    prof = [(0.0, -r * 0.6), (r * 0.8, -r * 0.3), (r, length * 0.12), (r * 0.78, length * 0.45), (r * 0.36, length * 0.8), (0.0, length)]
    ob = lathe(prof, col=col, seg=seg, smooth=180, name=name)
    return aim(ob, base, base + d)


def patch(outline, radii, col, centre=(0.0, 0.0), lift=0.012, rings=2, sub=4, mat=None, name="patch"):
    """Метка на верхней стороне эллипсоида radii=(a, b, c) с центром в нуле: плоский контур [(x, y), ...]
    (звёздный относительно centre) натягивается на поверхность."""
    a, b, c = radii
    pts = []
    count = len(outline)
    for i in range(count):
        p0, p1 = Vector(outline[i]), Vector(outline[(i + 1) % count])
        for k in range(sub):
            pts.append(p0.lerp(p1, k / float(sub)))
    mid = Vector(centre)

    def proj(p):
        q = 1.0 - (p.x / a) ** 2 - (p.y / b) ** 2
        v = Vector((p.x, p.y, c * math.sqrt(max(q, 0.0))))
        nrm = Vector((v.x / a ** 2, v.y / b ** 2, v.z / c ** 2)).normalized()
        return v + nrm * lift

    bm = bmesh.new()
    cv = bm.verts.new(proj(mid))
    loops = [[bm.verts.new(proj(mid.lerp(p, r / float(rings)))) for p in pts] for r in range(1, rings + 1)]
    m = len(pts)
    for i in range(m):
        j = (i + 1) % m
        bm.faces.new((cv, loops[0][i], loops[0][j]))
        for A, B in zip(loops, loops[1:]):
            bm.faces.new((A[i], B[i], B[j], A[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    if sum(f.normal.z for f in bm.faces) < 0.0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
    return kit._finish(bm, name, col, mat, 180)


def tint(ob, fn):
    """fn(точка, нормаль) -> цвет '#rrggbb' или None; цвет ставится по вершинам (плавно)."""
    me = ob.data
    attr = me.color_attributes.get("Col")
    cache = {}
    for loop in me.loops:
        vi = loop.vertex_index
        if vi not in cache:
            v = me.vertices[vi]
            c = fn(v.co, v.normal)
            cache[vi] = rgb(c) if c is not None else None
        c = cache[vi]
        if c is not None:
            attr.data[loop.index].color = (c[0], c[1], c[2], 1.0)
    return ob


def countershade(ob, top, side, belly, lo=-0.35, hi=0.45):
    """Спина темнее, брюхо светлее — по нормали."""
    def fn(co, n):
        if n.z >= hi:
            return top
        if n.z <= lo:
            return belly
        if n.z > 0.0:
            return mix(side, top, n.z / hi)
        return mix(side, belly, n.z / lo)
    return tint(ob, fn)


def smoothstep(a, b, x):
    if a == b:
        return 1.0 if x >= b else 0.0
    k = min(max((x - a) / (b - a), 0.0), 1.0)
    return k * k * (3.0 - 2.0 * k)


def skin(rig, ob, fn):
    """Мягкая привязка: fn(точка) -> {кость: вес}."""
    groups = {}
    for v in ob.data.vertices:
        ws = {b: w for b, w in fn(v.co).items() if w > 1e-4}
        total = sum(ws.values())
        for b, w in ws.items():
            g = groups.get(b)
            if g is None:
                g = groups[b] = ob.vertex_groups.new(name=b)
            g.add([v.index], w / total, "REPLACE")
    rig._parts.append(ob)
    return ob


def _wlerp(a, b, k):
    out = {}
    for name in set(a) | set(b):
        out[name] = a.get(name, 0.0) * (1.0 - k) + b.get(name, 0.0) * k
    return out


def membrane(rig, ribs, panels, top, edge, under, lead_col=None, nsub=4, nv=4, scallop=0.12, billow=0.05, thick=0.02, name="membrane"):
    """Перепонка крыла с мягкой привязкой.
    ribs = [(начало, конец, веса_начала, веса_конца)] — «спицы» от передней кромки к задней;
    panels = [(i, j, кость_передней_кромки)] — полотнища между спицами i и j.
    Передняя кромка целиком следует за своей костью, остальное гнётся плавно."""
    bm = bmesh.new()
    verts = {}
    weights = []
    params = []

    def vert(p, w, v):
        key = (round(p.x, 4), round(p.y, 4), round(p.z, 4))
        if key not in verts:
            verts[key] = bm.verts.new(p)
            weights.append(w)
            params.append(v)
        return verts[key]

    faces = []
    for i, j, lead in panels:
        s0, e0, ws0, we0 = ribs[i]
        s1, e1, ws1, we1 = ribs[j]
        s0, e0, s1, e1 = Vector(s0), Vector(e0), Vector(s1), Vector(e1)
        fan = (s0 - s1).length < 1e-6
        grid = []
        for k in range(nsub + 1):
            u = k / float(nsub)
            start = s0.lerp(s1, u)
            end = e0.lerp(e1, u)
            end = end + (start - end) * (scallop * math.sin(math.pi * u))
            ws, we = _wlerp(ws0, ws1, u), _wlerp(we0, we1, u)
            row = []
            for m in range(nv + 1):
                v = m / float(nv)
                p = start.lerp(end, v)
                p.z += billow * math.sin(math.pi * u) * math.sin(math.pi * min(v * 1.15, 1.0))
                row.append(vert(p, {lead: 1.0} if m == 0 else _wlerp(ws, we, v), v))
            grid.append(row)
        for k in range(nsub):
            for m in range(nv):
                a, b, c, d = grid[k][m], grid[k + 1][m], grid[k + 1][m + 1], grid[k][m + 1]
                loop = [a, d, c] if (fan and m == 0) or a is b else [a, b, c, d]
                if len(set(loop)) >= 3:
                    faces.append(loop)
    made = []
    for loop in faces:
        try:
            made.append(bm.faces.new(loop))
        except ValueError:
            pass
    bm.normal_update()
    for f in made:
        if f.normal.z < 0.0:
            f.normal_flip()
    # нижняя сторона
    top_verts = list(bm.verts)
    twin = {}
    for v in top_verts:
        twin[v] = bm.verts.new(v.co - Vector((0, 0, thick)))
    for f in made:
        bm.faces.new([twin[v] for v in reversed(f.verts)])
    count = len(top_verts)
    weights = weights + weights
    params = params + params
    ob = kit._finish(bm, name, top, None, 180)
    me = ob.data
    attr = me.color_attributes.get("Col")
    ct, ce, cu, cl = rgb(top), rgb(edge), rgb(under), rgb(lead_col or top)
    for loop in me.loops:
        vi = loop.vertex_index
        v = params[vi]
        base = ct if vi < count else cu
        k = smoothstep(0.45, 1.0, v)
        c = [base[n] + (ce[n] - base[n]) * k for n in range(3)]
        k = 1.0 - smoothstep(0.0, 0.3, v)
        c = [c[n] + (cl[n] - c[n]) * k for n in range(3)]
        attr.data[loop.index].color = (c[0], c[1], c[2], 1.0)
    groups = {}
    for vi, ws in enumerate(weights):
        total = sum(ws.values())
        for b, w in ws.items():
            if w <= 1e-4:
                continue
            g = groups.get(b)
            if g is None:
                g = groups[b] = ob.vertex_groups.new(name=b)
            g.add([vi], w / total, "REPLACE")
    rig._parts.append(ob)
    return ob


def sides(fn):
    """fn(sx, имя_стороны) вызывается для правой (+X, 'r') и левой (-X, 'l') стороны."""
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        fn(sx, s)


# ---------- осадные машины ----------

TIMBER = "#573d2d"
TIMBER_DARK = "#3f2c20"
PLANK = "#80603f"
IRON = "#2b2c32"
ARMY_YELLOW = "#ecb520"
ARMY_BLACK = "#1c1b1f"


def _orient(p0, p1, up=(0, 0, 1)):
    y = (p1 - p0).normalized()
    x = y.cross(Vector(up))
    if x.length < 1e-4:
        x = Vector((1, 0, 0))
    x.normalize()
    z = x.cross(y)
    return Matrix.Translation((p0 + p1) * 0.5) @ Matrix((x, y, z)).transposed().to_4x4()


def beam(p0, p1, w, h, col=TIMBER, bevel=0.025, seg=1, mat=None, up=(0, 0, 1), name="beam"):
    """Брус от p0 к p1 сечением w (вбок) на h (вверх)."""
    p0, p1 = Vector(p0), Vector(p1)
    ob = box((w, (p1 - p0).length, h), col=col, bevel=bevel, seg=seg, mat=mat, name=name)
    ob.data.transform(_orient(p0, p1, up))
    return ob


def band(p0, p1, t, w, h, width=0.08, col=IRON, up=(0, 0, 1)):
    """Железная обойма на брусе beam(p0, p1, w, h) в доле t его длины."""
    p0, p1 = Vector(p0), Vector(p1)
    ob = box((w + 0.035, width, h + 0.035), col=col, bevel=0.01, seg=1, mat=METAL(), name="band")
    m = _orient(p0, p1, up)
    m.translation = p0.lerp(p1, t)
    ob.data.transform(m)
    return ob


def wheel(r, width=0.16, at=(0, 0, 0), spokes=8, col=TIMBER, rim=IRON, seg=16):
    """Колесо со спицами, ось вдоль X."""
    w = width * 0.5
    parts = [
        lathe([(r - 0.03, -w - 0.012), (r, -w - 0.012), (r, w + 0.012), (r - 0.03, w + 0.012), (r - 0.03, -w - 0.012)], col=rim, seg=seg, mat=METAL(), cap=False, smooth=40),
        lathe([(r - 0.14, -w), (r - 0.025, -w), (r - 0.025, w), (r - 0.14, w), (r - 0.14, -w)], col=col, seg=seg, cap=False, smooth=40),
        cyl(0.125, width + 0.1, col=TIMBER_DARK, seg=10, r2=0.11),
        cyl(0.065, width + 0.17, col=rim, seg=8, mat=METAL()),
    ]
    length = r - 0.2
    for k in range(spokes):
        spoke = box((0.07, length, width * 0.5), at=(0, 0.09 + length * 0.5, 0), col=PLANK, bevel=0.0)
        move(spoke, rot=(0, 0, 360.0 * k / spokes))
        parts.append(spoke)
    ob = join(parts, "wheel")
    move(ob, at=at, rot=(0, 90, 0))
    return ob


def shield(r, at=(0, 0, 0), rot=(0, 0, 0), a=ARMY_YELLOW, b=ARMY_BLACK):
    """Круглый щит армии людей: чёрно-жёлтые четверти, железный умбон. Лицом по +Z до поворота."""
    dome = lathe([(r * 0.93, 0.0), (r * 0.93, 0.03), (r * 0.55, 0.07), (0.0, 0.085)], col=a, seg=16, smooth=180)
    paint_faces(dome, lambda c, n: b if c.x * c.y < 0 else None)
    edge = lathe([(r * 0.9, 0.05), (r, 0.04), (r, -0.005), (r * 0.9, -0.005)], col=IRON, seg=16, mat=METAL(), cap=False)
    boss = sphere(r * 0.24, at=(0, 0, 0.08), col=IRON, seg=8, scale=(1, 1, 0.6), mat=METAL())
    ob = join([dome, edge, boss], "shield")
    move(ob, at=at, rot=rot)
    return ob


def pennant(at, length=1.0, height=0.5, a=ARMY_YELLOW, b=ARMY_BLACK):
    """Вымпел «ласточкин хвост»: древко в точке at, полотнище тянется назад (-Y)."""
    h2 = height * 0.5
    top = prism([(0, h2), (length * 0.72, h2), (length, height * 0.8), (0, height)], 0.025, col=a, bevel=0.006, seg=1)
    low = prism([(0, 0), (length, height * 0.2), (length * 0.72, h2), (0, h2)], 0.025, col=b, bevel=0.006, seg=1)
    ob = join([top, low], "pennant")
    m = Matrix(((0, 0, -1, 0), (-1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    ob.data.transform(Matrix.Translation(Vector(at) + Vector((0.0125, 0, 0))) @ m)
    return ob


# ---------- проверки ----------

def posed(rig, action=None, frame=0):
    """Мировые координаты вершин сетки в заданном кадре действия."""
    scene = bpy.context.scene
    ad = rig.ob.animation_data
    if action:
        ad.action = bpy.data.actions[action]
    for tr in ad.nla_tracks:
        tr.mute = True
    scene.frame_set(frame)
    deps = bpy.context.evaluated_depsgraph_get()
    ev = rig.mesh.evaluated_get(deps)
    me = ev.to_mesh()
    mw = ev.matrix_world.copy()
    cos = [mw @ v.co for v in me.vertices]
    ev.to_mesh_clear()
    ad.action = None
    for tr in ad.nla_tracks:
        tr.mute = False
    for pb in rig.ob.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
        pb.scale = (1, 1, 1)
    return cos


def bounds(cos):
    lo = Vector((min(c.x for c in cos), min(c.y for c in cos), min(c.z for c in cos)))
    hi = Vector((max(c.x for c in cos), max(c.y for c in cos), max(c.z for c in cos)))
    return lo, hi


def check(rig, action, frames):
    """Напечатать габариты и нижнюю точку в кадрах — видно, не тонет ли модель в земле."""
    names = [g.name for g in rig.mesh.vertex_groups]
    verts = rig.mesh.data.vertices
    for f in frames:
        cos = posed(rig, action, f)
        lo, hi = bounds(cos)
        low = {}
        for v, c in zip(verts, cos):
            g = names[max(v.groups, key=lambda x: x.weight).group]
            if c.z < low.get(g, 1e9):
                low[g] = c.z
        worst = sorted(low.items(), key=lambda kv: kv[1])[:4]
        print("CHECK %s %s f%02d  x %.2f..%.2f  y %.2f..%.2f  z %.2f..%.2f  low: %s" % (
            rig.name, action, f, lo.x, hi.x, lo.y, hi.y, lo.z, hi.z, ", ".join("%s %.2f" % kv for kv in worst)))


def size(rig):
    lo, hi = bounds([v.co for v in rig.mesh.data.vertices])
    print("SIZE %s  length(Y) %.2f  width(X) %.2f  height(Z) %.2f  (z %.2f..%.2f, y %.2f..%.2f)  tris %d" % (
        rig.name, hi.y - lo.y, hi.x - lo.x, hi.z - lo.z, lo.z, hi.z, lo.y, hi.y, tris(rig.mesh)))


def shots(rig, specs):
    """specs: [(суффикс, dict(yaw=, pitch=, action=, frame=, zoom=))]."""
    for suffix, kw in specs:
        kw = dict(kw)
        kw.setdefault("action", "idle")
        kw.setdefault("frame", 0)
        preview(rig.name + "_" + suffix, rig=rig, **kw)
