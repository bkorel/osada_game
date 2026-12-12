"""Природа и месторождения. Blender -b --factory-startup -P tools/blender/build_nature.py [-- preview only=a,b]"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from envkit import *  # noqa: E402,F401,F403

import forest  # noqa: E402

Z = Vector((0, 0, 1))


def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def fit_height(ob, h):
    zs = [v.co.z for v in ob.data.vertices]
    k = h / (max(zs) - min(zs))
    move(ob, scale=(k, k, k))
    return ob


# ---------- части деревьев ----------

def trunk(h, r, R, lean=(0.0, 0.0), col=P.bark, top=0.35, flare=1.9, seg=8, wob=0.05, rings=None, light=0.25):
    fr = rings or [(0.0, flare), (0.045, 1.38), (0.13, 1.1), (0.3, 0.96), (0.52, 0.84), (0.76, 0.66), (1.0, top)]
    pts, rad = [], []
    for t, k in fr:
        w = wob if t > 0.1 else 0.0
        pts.append(Vector((lean[0] * t * t + R.uniform(-w, w), lean[1] * t * t + R.uniform(-w, w), h * t)))
        rad.append(r * k)
    ob = tube(pts, rad, col=col, seg=seg, smooth=80)
    paint_grad(ob, mix(col, P.black, 0.38), mix(col, P.wood_light, light))
    return ob, pts, rad


def roots(r, n, R, col=P.bark, spread=3.0, seg=5, z0=1.5):
    out = []
    for k in range(n):
        a = math.tau * k / n + R.uniform(-0.3, 0.3)
        d = Vector((math.cos(a), math.sin(a), 0))
        s = spread * R.uniform(0.8, 1.15)
        ob = tube([d * r * 0.6 + Z * r * z0, d * r * 1.7 + Z * r * z0 * 0.3, d * r * s - Z * r * 0.35], [r * 0.5, r * 0.38, r * 0.2], col=mix(col, P.black, 0.3), seg=seg, smooth=80)
        out.append(ob)
    return out


def branch(p, to, r, col=P.bark, sag=0.25, seg=5):
    p, to = Vector(p), Vector(to)
    mid = (p + to) * 0.5 - Z * sag * (to - p).length * 0.3 + Z * 0.0
    return tube([p, mid, to], [r, r * 0.72, r * 0.4], col=mix(col, P.black, 0.15), seg=seg, smooth=80)


def leafy(ob, dark, light, R, vary=0.06):
    paint_grad(ob, dark, light)
    shade(ob, vary, R)
    return ob


# ---------- хвойные ----------

def pine_tier(r, h, z, R, seg=12, droop=0.3, c=(0.0, 0.0), dark=C.pine_dark, tip=C.pine_tip, rot=0.0):
    verts = [(c[0], c[1], z + h)]

    def ringv(rad, zz, alt=False):
        for k in range(seg):
            a = math.tau * k / seg + rot
            rr, zk = rad * R.uniform(0.94, 1.06), zz
            if alt:
                if k % 2 == 0:
                    rr, zk = rad * R.uniform(0.94, 1.12), zz - droop * R.uniform(0.7, 1.25)
                else:
                    rr, zk = rad * 0.7, zz + droop * 0.2
            verts.append((c[0] + math.cos(a) * rr, c[1] + math.sin(a) * rr, zk))

    ringv(r * 0.3, z + h * 0.62)
    ringv(r * 0.68, z + h * 0.2)
    ringv(r, z, True)
    verts.append((c[0], c[1], z + h * 0.3))
    under = len(verts) - 1
    faces = []
    for k in range(seg):
        j = (k + 1) % seg
        faces.append((0, 1 + k, 1 + j))
        faces.append((1 + k, 1 + seg + k, 1 + seg + j, 1 + j))
        faces.append((1 + seg + k, 1 + 2 * seg + k, 1 + 2 * seg + j, 1 + seg + j))
        faces.append((1 + 2 * seg + k, under, 1 + 2 * seg + j))
    ob = raw(verts, faces, col=dark, smooth=48, name="tier")
    paint_verts(ob, lambda co: mix(dark, tip, clamp(math.hypot(co.x - c[0], co.y - c[1]) / r) ** 1.5))
    paint_faces(ob, lambda cc, n: mix(dark, P.black, 0.35) if n.z < -0.05 else None)
    return ob


def pine(seed, height, base_r, tiers, lean=(0.0, 0.0), bare=1.7, seg=12, slim=1.0):
    R = random.Random(seed)
    th = height * 0.94
    bark = mix(P.bark, "#7a5038", 0.35)
    tr, pts, rad = trunk(th, 0.3, R, lean, col=bark, top=0.12, flare=1.75, wob=0.03)
    parts = [tr] + roots(0.3, 4, R, col=bark, spread=2.6)

    def centre(z):
        t = z / th
        return (lean[0] * t * t, lean[1] * t * t)

    top_z = height - 1.25
    for i in range(tiers):
        t = i / (tiers - 1)
        z = lerp(bare, top_z, t ** 0.92)
        r = lerp(base_r, 0.62 * slim, t ** 0.8) * R.uniform(0.93, 1.07)
        hh = lerp(2.0, 1.25, t)
        k = R.uniform(-0.05, 0.05)
        parts.append(pine_tier(r, hh, z, R, seg=seg, droop=lerp(0.42, 0.18, t), c=centre(z), rot=R.uniform(0, 1),
                               dark=mix(C.pine_dark, P.black, max(-k, 0) * 2 + 0.12 * (1 - t)), tip=mix(C.pine_tip, P.leaf_light, max(k, 0) * 3 + 0.12 * t)))
    # сухие сучки на голом стволе
    for k in range(2):
        z = bare * R.uniform(0.45, 0.8)
        a = R.uniform(0, math.tau)
        c = centre(z)
        p = Vector((c[0], c[1], z))
        parts.append(tube([p, p + Vector((math.cos(a), math.sin(a), 0.25)) * 0.55, p + Vector((math.cos(a), math.sin(a), 0.5)) * 0.95], [0.07, 0.045, 0.0], col=mix(bark, P.black, 0.2), seg=4))
    ob = join(parts, "pine")
    return fit_height(ob, height)


@model("tree_pine_a", 2500)
def tree_pine_a():
    return pine(3, 9.6, 2.35, 7, lean=(0.15, -0.1))


@model("tree_pine_b", 2500)
def tree_pine_b():
    return pine(8, 8.2, 1.75, 6, lean=(-0.35, 0.2), bare=2.3, slim=0.85)


@model("tree_pine_c", 2500)
def tree_pine_c():
    return pine(17, 11.2, 3.0, 8, lean=(0.4, 0.1), bare=1.2, slim=1.15)


# ---------- лиственные ----------

def oak(seed, height, width, lean=(0.0, 0.0), n_ring=5, n_top=6):
    R = random.Random(seed)
    th = height * 0.5
    tr, pts, rad = trunk(th, 0.38, R, lean, col=P.bark, top=0.6, flare=2.0, wob=0.07)
    parts = [tr] + roots(0.38, 4, R)
    top = pts[-1]
    cz = height * 0.63
    core = blob(width * 0.3, (top.x, top.y, cz), C.oak_dark, seed, scale=(1.15, 1.15, 0.8), sub=2)
    leafy(core, mix(C.oak_dark, P.black, 0.25), C.oak_dark, R)
    parts.append(core)
    a0 = R.uniform(0, math.tau)
    tones = [C.oak, mix(C.oak, P.leaf, 0.6), mix(C.oak, "#86993a", 0.45), mix(C.oak, P.leaf_dark, 0.35), mix(C.oak, "#5f9a3e", 0.5)]
    for k in range(n_ring):
        a = a0 + math.tau * k / n_ring + R.uniform(-0.25, 0.25)
        dist = width * 0.275 * R.uniform(0.85, 1.1)
        rr = width * 0.225 * R.uniform(0.85, 1.12)
        z = cz + R.uniform(-0.65, 0.15)
        c = Vector((top.x + math.cos(a) * dist, top.y + math.sin(a) * dist, z))
        b = blob(rr, c, C.oak, seed * 10 + k, scale=(1.0, 1.0, R.uniform(0.72, 0.86)), sub=3, rough=0.3)
        leafy(b, mix(C.oak_dark, P.black, 0.2), tones[k % len(tones)], R)
        parts.append(b)
        if k % 2 == 0:
            parts.append(branch(pts[-3] + Z * R.uniform(0.0, 0.5), c - Z * rr * 0.35, 0.15))
    # мелкие светлые комья поверх — разбивают силуэт и дают пестроту сверху
    for k in range(n_top):
        a = a0 + math.tau * k / n_top * 1.9 + R.uniform(-0.3, 0.3)
        t = k / max(n_top - 1, 1)
        dist = width * lerp(0.08, 0.4, t) * R.uniform(0.85, 1.1)
        rr = width * lerp(0.16, 0.105, t) * R.uniform(0.9, 1.12)
        zz = cz + width * lerp(0.2, 0.06, t) * R.uniform(0.9, 1.15)
        c = Vector((top.x + math.cos(a) * dist, top.y + math.sin(a) * dist, zz))
        b = blob(rr, c, C.oak_light, seed * 20 + k, scale=(1.0, 1.0, 0.8), sub=2, rough=0.22)
        leafy(b, mix(C.oak, C.oak_dark, 0.3), mix(C.oak_light, C.oak, 0.45 * R.random()), R, 0.04)
        parts.append(b)
    parts.append(branch(pts[-2], pts[-1] + Z * 0.9, 0.2, sag=0))
    ob = join(parts, "oak")
    return fit_height(ob, height)


@model("tree_oak_a", 2500)
def tree_oak_a():
    return oak(2, 7.4, 5.4)


@model("tree_oak_b", 2500)
def tree_oak_b():
    return oak(11, 6.3, 5.9, lean=(0.5, 0.25), n_ring=4, n_top=8)


@model("tree_oak_c", 2500)
def tree_oak_c():
    return oak(23, 8.6, 6.6, lean=(-0.3, 0.15), n_ring=5, n_top=5)


@model("tree_birch", 2500)
def tree_birch():
    R = random.Random(5)
    rings = [(0.0, 1.9), (0.03, 1.3), (0.08, 1.05)] + [(0.08 + 0.92 * i / 11, 1.0 - 0.72 * (i / 11)) for i in range(1, 12)]
    tr, pts, rad = trunk(6.3, 0.17, R, lean=(0.45, -0.25), col=C.birch_bark, top=0.3, rings=rings, wob=0.035)
    paint(tr, C.birch_bark)
    off = Vector((4.2, 1.1, 7.7))

    def marks(c, n):
        if c.z < 0.35:
            return mix("#3b352f", C.birch_bark, clamp(c.z / 0.35) * 0.4)
        v = mnoise.noise(Vector((c.x * 9, c.y * 9, c.z * 2.3)) + off)
        if v > 0.22:
            return "#3b352f" if v > 0.34 else "#8d877b"
        return mix(C.birch_bark, "#cfc8b8", R.uniform(0, 0.6))

    paint_faces(tr, marks)
    parts = [tr]
    for ob in roots(0.17, 4, R, col="#5a5248", spread=2.6):
        parts.append(ob)
    crown = [(0.35, 3.1, 0.85, 0.85), (1.25, 4.0, 0.95, 1.0), (2.2, 3.5, 0.8, 0.9), (3.4, 4.7, 1.0, 0.95), (4.4, 4.2, 0.85, 0.9),
             (5.3, 5.3, 0.95, 0.8), (0.9, 5.5, 0.9, 0.65), (2.9, 6.1, 0.85, 0.4), (5.0, 6.4, 0.7, 0.25), (1.9, 5.0, 0.6, 1.25), (4.0, 3.2, 0.55, 1.2)]
    for k, (a, z, rr, dist) in enumerate(crown):
        t = z / 6.3
        cx, cy = 0.45 * t * t, -0.25 * t * t
        c = Vector((cx + math.cos(a) * dist, cy + math.sin(a) * dist, z))
        b = blob(rr * 0.92, c, C.birch_leaf, 40 + k, scale=(1.0, 1.0, 1.12), sub=3 if k in (1, 3, 5, 7) else 2, rough=0.3)
        leafy(b, mix(C.birch_leaf_dark, P.leaf_dark, 0.35), mix(C.birch_leaf, C.birch_leaf_dark, (0.0, 0.45, 0.2)[k % 3]), R, 0.05)
        parts.append(b)
        if k in (0, 2, 4):
            base = Vector((cx * 0.6, cy * 0.6, z - 0.9))
            br = branch(base, c - Z * 0.3, 0.06, col=C.birch_bark, sag=0.0, seg=4)
            paint(br, "#d8d2c4")
            parts.append(br)
    ob = join(parts, "birch")
    return fit_height(ob, 7.0)


def dead_branch(p, d, length, r, depth, R, parts, col):
    n = 4 if depth == 0 else 3
    pts, cur = [Vector(p)], Vector(p)
    d = Vector(d).normalized()
    for i in range(n):
        d = (d + Vector((R.uniform(-0.5, 0.5), R.uniform(-0.5, 0.5), R.uniform(-0.15, 0.45)))).normalized()
        cur = cur + d * length / n
        pts.append(cur.copy())
    radii = [r * (1.0 - 0.85 * i / n) for i in range(n + 1)]
    radii[-1] = 0.0
    ob = tube(pts, radii, col=col, seg=6 if depth == 0 else 4, smooth=80)
    paint_grad(ob, mix(col, P.black, 0.25), mix(col, P.stone_light, 0.35))
    parts.append(ob)
    if depth < 2:
        for k in range(2):
            idx = 1 + (k % (n - 1))
            side = Vector((R.uniform(-1, 1), R.uniform(-1, 1), R.uniform(0.1, 0.8)))
            dead_branch(pts[idx], (d * 0.4 + side).normalized(), length * 0.62, radii[idx] * 0.75, depth + 1, R, parts, col)


@model("tree_dead", 2500)
def tree_dead():
    R = random.Random(14)
    col = C.dead
    pts = [(0, 0, 0), (0.03, 0.0, 0.22), (0.12, 0.05, 0.75), (-0.08, 0.2, 1.5), (0.12, 0.08, 2.25), (0.32, -0.12, 2.9), (0.4, -0.2, 3.3)]
    rad = [0.62, 0.4, 0.3, 0.26, 0.22, 0.15, 0.06]
    tr = tube(pts, rad, col=col, seg=8, smooth=80)
    paint_grad(tr, mix(col, P.black, 0.45), mix(col, P.stone_light, 0.2))
    # дупло
    paint_faces(tr, lambda c, n: P.black if (1.0 < c.z < 1.45 and n.y > 0.55) else None)
    parts = [tr] + roots(0.32, 5, R, col=col, spread=3.4)
    dead_branch(pts[3], (-1, 0.3, 0.6), 2.3, 0.17, 0, R, parts, col)
    dead_branch(pts[4], (0.9, 0.5, 0.5), 2.6, 0.17, 0, R, parts, col)
    dead_branch(pts[5], (-0.3, -1, 0.7), 2.0, 0.13, 0, R, parts, col)
    dead_branch(pts[6], (0.2, 0.1, 1), 2.2, 0.1, 1, R, parts, col)
    ob = join(parts, "dead")
    return fit_height(ob, 5.2)


@model("tree_stump", 800)
def tree_stump():
    R = random.Random(21)
    col = P.bark
    pts = [(0, 0, 0), (0, 0, 0.07), (0.01, 0, 0.22), (0.0, 0.01, 0.5)]
    rad = [0.66, 0.5, 0.41, 0.38]
    tr = tube(pts, rad, col=col, seg=10, smooth=80, caps=False)
    paint_grad(tr, mix(col, P.black, 0.4), mix(col, P.wood_light, 0.15))
    shade_faces(tr, 0.08, 3)
    top = disc_rings(0.385, 0.5, mix(C.cut, P.wood, 0.45), C.cut, seg=10, rings=5, seed=2, bark=mix(col, P.black, 0.1))
    move(top, at=(0.0, 0.01, 0))
    parts = [tr] + roots(0.4, 5, R, col=col, spread=2.3, z0=0.6)
    # щепа-отщеп на краю
    parts.append(tube([(0.3, -0.12, 0.42), (0.34, -0.14, 0.62), (0.33, -0.1, 0.78)], [0.07, 0.05, 0.0], col=mix(C.cut, P.wood, 0.3), seg=4))
    ob = join(parts, "stump")
    moss(ob, nz=0.35, seed=4, amount=0.5, freq=2.2)
    return join([ob, top], "stump")


@model("tree_log", 800)
def tree_log():
    R = random.Random(31)
    col = P.bark
    ys = [-1.75, -1.0, -0.2, 0.6, 1.3, 1.75]
    rad = [0.34, 0.33, 0.31, 0.3, 0.28, 0.27]
    pts = [(R.uniform(-0.03, 0.03), y, rad[i] - 0.03) for i, y in enumerate(ys)]
    tr = tube(pts, rad, col=col, seg=10, smooth=80, caps=False)
    paint_grad(tr, mix(col, P.black, 0.35), mix(col, P.wood_light, 0.2))
    shade_faces(tr, 0.07, 5)
    parts = [tr]
    for i, sgn in ((0, -1), (-1, 1)):
        d = disc_rings(rad[i], 0.0, mix(C.cut, P.wood, 0.45), C.cut, seg=10, rings=4, seed=i + 7, bark=mix(col, P.black, 0.1))
        orient(d, (0, 0, 1), (0, sgn, 0), at=pts[i])
        parts.append(d)
    for (y, a, ln) in ((-0.55, 0.9, 0.34), (0.75, 2.3, 0.28)):
        d = Vector((math.cos(a), 0.15, math.sin(a))).normalized()
        p = Vector((0, y, 0.3)) + d * 0.22
        parts.append(log(p, p + d * ln, 0.1, col=mix(col, P.black, 0.1), seg=6, r2=0.085, end=C.cut))
    ob = join(parts, "log")
    moss(ob, nz=0.55, seed=9, amount=0.36, freq=1.5)
    return ob


# ---------- кусты ----------

def octa(acc, c, r, col):
    c = Vector(c)
    v = [c + Vector(d) * r for d in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))]
    f = [(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)]
    acc.add(v, f, col)


def bush(seed, w, h, dark, light, n=6, berries=None):
    R = random.Random(seed)
    parts = []
    blobs = []
    for k in range(n):
        if k == 0:
            c, rr = Vector((0, 0, h * 0.5)), w * 0.36
        else:
            a = math.tau * k / (n - 1) + R.uniform(-0.3, 0.3)
            dist = w * 0.3 * R.uniform(0.8, 1.1)
            rr = w * 0.25 * R.uniform(0.8, 1.15)
            c = Vector((math.cos(a) * dist, math.sin(a) * dist, rr * 0.75 + R.uniform(0, h * 0.18)))
        b = blob(rr, c, light, seed * 10 + k, scale=(1, 1, 0.92 if k == 0 else 0.85), sub=3 if k == 0 else 2, rough=0.28)
        leafy(b, dark, mix(light, P.leaf_light, 0.25 if k == 0 else 0.0), R, 0.07)
        parts.append(b)
        blobs.append((c, rr))
    # пара веточек у земли
    for k in range(3):
        a = R.uniform(0, math.tau)
        parts.append(tube([(0, 0, 0), (math.cos(a) * w * 0.2, math.sin(a) * w * 0.2, h * 0.3)], [0.045, 0.025], col=P.bark, seg=4))
    if berries:
        acc = Acc()
        for k in range(16):
            c, rr = blobs[k % len(blobs)]
            d = Vector((R.uniform(-1, 1), R.uniform(-1, 1), R.uniform(0.1, 1))).normalized()
            octa(acc, c + Vector((d.x * rr, d.y * rr, d.z * rr * 0.85)) * 0.97, 0.065, mix(berries, P.white, R.uniform(0, 0.15)))
        parts.append(acc.build("berries", smooth=0, recalc=True))
    ob = join(parts, "bush")
    lo = min(v.co.z for v in ob.data.vertices)
    for v in ob.data.vertices:
        v.co.z = max(v.co.z, 0.0)
    return ob


@model("bush_a", 1000)
def bush_a():
    return bush(4, 1.5, 1.05, C.oak_dark, C.oak, n=6)


@model("bush_b", 1000)
def bush_b():
    return bush(9, 1.3, 1.2, mix(P.leaf_dark, "#1f4a3a", 0.4), mix(P.leaf, "#3a8a5a", 0.4), n=5, berries=C.berry)


# ---------- камни ----------

@model("rock_a", 1500)
def rock_a():
    a = boulder(0.52, seed=3, scale=(1.05, 0.9, 0.85), mossy=0.5)
    b = boulder(0.24, at=(0.5, 0.32, 0), seed=5, sub=2, cuts=4, mossy=0.3)
    return join([a, b], "rock_a")


@model("rock_b", 1500)
def rock_b():
    a = boulder(0.95, seed=6, scale=(1.1, 0.9, 0.9), mossy=0.55, cuts=12)
    b = boulder(0.6, at=(-0.95, 0.5, 0), seed=7, scale=(1, 1, 0.8), cuts=8, mossy=0.45)
    c = boulder(0.34, at=(0.8, 0.8, 0), seed=8, sub=2, cuts=4, mossy=0.2)
    d = boulder(0.25, at=(0.95, -0.6, 0), seed=9, sub=2, cuts=4)
    return join([a, b, c, d], "rock_b")


@model("rock_c", 1500)
def rock_c():
    a = boulder(1.0, seed=12, scale=(1.0, 0.9, 2.5), mossy=0.6, cuts=12, rot=(5, -8, 20), boxy=0.55, zbias=(-0.2, 0.5))
    b = boulder(0.8, at=(1.15, 0.3, 0), seed=13, scale=(0.85, 0.9, 2.0), cuts=10, rot=(-7, 13, 50), mossy=0.5, boxy=0.55, zbias=(-0.2, 0.5))
    c = boulder(0.75, at=(-1.0, 0.55, 0), seed=14, scale=(1, 1, 1.15), cuts=8, mossy=0.5, boxy=0.4)
    d = boulder(0.45, at=(0.35, 1.2, 0), seed=15, sub=2, cuts=4, mossy=0.3)
    e = boulder(0.4, at=(-0.6, -1.0, 0), seed=16, sub=2, cuts=4, mossy=0.3)
    ob = join([a, b, c, d, e], "rock_c")
    return fit_height(ob, 4.0)


def strata_column(w, d, h, at=(0, 0), seed=0, seg=12, layers=5, taper=0.12, step=0.07, pw=0.45, rough=0.1, dome=0.12,
                  col=P.stone, light=P.stone_light, dark=P.stone_dark, mossy=0.0, moss_zmin=None):
    """Слоистый каменный столб: пояса с уступами (уступы ловят свет и мох). Основа скал и карьера."""
    R = random.Random(seed)
    hs = [R.uniform(0.7, 1.3) for _ in range(layers)]
    tot = sum(hs)
    hs = [x * h / tot for x in hs]
    colj = [R.uniform(1 - rough, 1 + rough) for _ in range(seg)]
    rot = R.uniform(0, math.tau / seg)
    verts, rings = [], []

    def ring(z, sc, ox, oy, wob):
        idx = []
        for k in range(seg):
            a = math.tau * k / seg + rot
            c, sn = math.cos(a), math.sin(a)
            x = math.copysign(abs(c) ** pw, c) * w / 2 * sc * colj[k] * (1 + R.uniform(-wob, wob))
            y = math.copysign(abs(sn) ** pw, sn) * d / 2 * sc * colj[k] * (1 + R.uniform(-wob, wob))
            idx.append(len(verts))
            verts.append((at[0] + ox + x, at[1] + oy + y, z + (R.uniform(-wob, wob) * h * 0.12 if z > 0 else 0.0)))
        return idx

    z, sc, ox, oy = 0.0, 1.0 + taper, 0.0, 0.0
    for i in range(layers):
        rings.append(ring(z, sc, ox, oy, 0.02))
        z += hs[i]
        sc -= taper / layers * 0.6
        rings.append(ring(z, sc, ox, oy, 0.035))
        sc -= step * R.uniform(0.3, 1.4)
        ox += R.uniform(-step, step) * w * 0.35
        oy += R.uniform(-step, step) * d * 0.35
    faces = []
    for ra, rb in zip(rings, rings[1:]):
        for k in range(seg):
            j = (k + 1) % seg
            faces.append((ra[k], ra[j], rb[j], rb[k]))
    cen = len(verts)
    last = rings[-1]
    cx = sum(verts[i][0] for i in last) / seg
    cy = sum(verts[i][1] for i in last) / seg
    verts.append((cx, cy, z + dome * min(w, d) * 0.3))
    for k in range(seg):
        faces.append((last[k], last[(k + 1) % seg], cen))
    ob = raw(verts, faces, col=col, smooth=28, name="column")
    stone_paint(ob, col, light, dark, seed)
    # у каждого пласта свой тон
    attr = ob.data.color_attributes.get("Col")
    tones = [R.choice(((1.0, 1.0, 1.0), (1.1, 1.04, 0.94), (0.86, 0.87, 0.9), (1.05, 1.0, 0.9), (0.93, 0.93, 0.93))) for _ in range(layers)]
    for poly in ob.data.polygons:
        band = poly.index // seg
        if band >= 2 * layers - 1 or band % 2:
            continue
        k = tones[band // 2]
        for li in poly.loop_indices:
            c = attr.data[li].color
            attr.data[li].color = (min(c[0] * k[0], 1), min(c[1] * k[1], 1), min(c[2] * k[2], 1), 1.0)
    if mossy > 0:
        moss(ob, nz=0.45, seed=seed, amount=mossy, zmin=moss_zmin)
    return ob


@model("cliff_a", 1500)
def cliff_a():
    parts = [
        strata_column(3.1, 3.2, 5.5, (-2.5, -0.3), seed=61, layers=6, mossy=0.8, moss_zmin=1.2),
        strata_column(3.3, 3.6, 6.0, (0.2, -0.2), seed=62, layers=6, mossy=0.8, moss_zmin=1.2),
        strata_column(2.9, 3.0, 5.1, (2.7, -0.4), seed=63, layers=5, mossy=0.8, moss_zmin=1.2),
        strata_column(2.0, 1.6, 3.3, (-1.3, 1.15), seed=64, seg=10, layers=3, mossy=0.75, moss_zmin=0.8),
        strata_column(1.7, 1.4, 2.0, (1.6, 1.3), seed=65, seg=10, layers=3, mossy=0.75, moss_zmin=0.5),
        strata_column(1.2, 1.0, 1.1, (-3.3, 1.3), seed=66, seg=8, layers=2, mossy=0.6),
        boulder(0.42, at=(0.2, 1.95, 0), seed=43, sub=2, cuts=4, mossy=0.3),
        boulder(0.32, at=(3.2, 1.3, 0), seed=44, sub=2, cuts=3),
        boulder(0.26, at=(-2.4, 2.1, 0), seed=45, sub=1, cuts=2),
    ]
    ob = join(parts, "cliff_a")
    lo, hi, _ = measure(ob)
    move(ob, at=(-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, 0))
    move(ob, scale=(8.0 / (hi.x - lo.x), 4.0 / (hi.y - lo.y), 6.0 / (hi.z - lo.z)))
    return ob


# ---------- месторождения ----------

@model("stone_node", 1500)
def stone_node():
    R = random.Random(51)
    pale = dict(col=mix(P.stone_light, C.fresh, 0.45), light=C.fresh, dark=mix(P.stone, P.stone_light, 0.4))
    parts = [
        strata_column(1.9, 1.5, 0.95, (-0.2, -0.2), seed=52, seg=8, layers=2, pw=0.3, step=0.16, taper=0.05, rough=0.07, dome=0.0, **pale),
        strata_column(1.1, 1.0, 1.45, (-0.55, -0.4), seed=53, seg=8, layers=3, pw=0.3, step=0.1, taper=0.04, rough=0.06, dome=0.0, **pale),
    ]
    fresh = [((0.72, 0.52, 0.46), (0.3, 0.05, 0.9), (4, -5, 18)), ((0.6, 0.5, 0.4), (0.78, -0.35, 0.0), (0, 0, 62)),
             ((0.66, 0.5, 0.44), (-0.2, 0.72, 0.0), (0, 0, -12)), ((0.5, 0.42, 0.36), (-0.15, 0.7, 0.44), (3, 4, 20)),
             ((0.56, 0.46, 0.4), (0.62, 0.45, 0.0), (0, 0, 30))]
    for i, (size, at, rot) in enumerate(fresh):
        parts.append(block(size, at=at, rot=rot, col=mix(C.fresh, "#e8dcc0", 0.4 * (i % 3) / 2), seed=60 + i, bevel=0.045, jit=0.025, vary=0.07))
    loose = [((0.4, 0.3, 0.24), (1.12, 0.1, 0), (0, 0, 25)), ((0.36, 0.28, 0.22), (0.3, -1.0, 0), (0, 0, -40)),
             ((0.3, 0.24, 0.2), (-1.15, 0.5, 0), (0, 0, 70)), ((0.34, 0.26, 0.2), (0.6, 0.4, 0.4), (5, 3, 50))]
    for i, (size, at, rot) in enumerate(loose):
        parts.append(block(size, at=at, rot=rot, col=mix(C.fresh, P.stone_light, 0.4), seed=70 + i, bevel=0.035, jit=0.015))
    for i in range(6):
        a = R.uniform(0, math.tau)
        parts.append(boulder(R.uniform(0.08, 0.13), at=(math.cos(a) * 1.2, math.sin(a) * 1.0, 0), seed=80 + i, sub=1, cuts=0, col=C.fresh, light=P.white, dark=P.stone_light))
    return join(parts, "stone_node")


def surface_points(ob, R, n, zmin=0.25):
    me = ob.data
    cand = [v for v in me.vertices if v.co.z > zmin and v.normal.z > -0.1]
    R.shuffle(cand)
    out = []
    for v in cand:
        if all((v.co - p).length > 0.3 for p, _ in out):
            out.append((v.co.copy(), v.normal.copy()))
        if len(out) >= n:
            break
    return out


@model("iron_node", 1500)
def iron_node():
    R = random.Random(91)
    dark, col = mix(C.rock_dark, P.black, 0.25), C.rock_dark
    a = boulder(0.95, at=(-0.1, 0, 0), seed=92, scale=(1.1, 0.95, 1.0), cuts=11, col=col, light=mix(col, P.stone, 0.45), dark=dark)
    b = boulder(0.55, at=(0.75, 0.35, 0), seed=93, scale=(1, 1, 0.9), cuts=6, col=col, light=mix(col, P.stone, 0.45), dark=dark, sub=2)
    c = boulder(0.36, at=(-0.9, 0.55, 0), seed=94, cuts=4, col=col, light=mix(col, P.stone, 0.45), dark=dark, sub=2)
    off = Vector((3.1, 9.2, 5.5))

    def vein(co):
        v = mnoise.noise(Vector((co.x * 1.0, co.y * 1.0, co.z * 2.6)) + off)
        t = clamp(1.0 - abs(v - 0.12) / 0.11)
        return t

    for o in (a, b, c):
        me = o.data
        attr = me.color_attributes.get("Col")
        ru, rl = rgb(C.rust), rgb(C.rust_light)
        for loop in me.loops:
            co = me.vertices[loop.vertex_index].co
            t = vein(co)
            if t > 0:
                k = mnoise.noise(co * 4.0) * 0.5 + 0.5
                tgt = [ru[i] + (rl[i] - ru[i]) * k for i in range(3)]
                cc = attr.data[loop.index].color
                attr.data[loop.index].color = (cc[0] + (tgt[0] - cc[0]) * t, cc[1] + (tgt[1] - cc[1]) * t, cc[2] + (tgt[2] - cc[2]) * t, 1.0)
    parts = [a, b, c]
    a.data.update()
    for i, (p, n) in enumerate(surface_points(a, R, 9) + surface_points(b, R, 3, 0.2)):
        r = R.uniform(0.11, 0.2)
        metal = i % 3 == 0
        nug = rock(r, col=P.steel if metal else C.rust, seed=100 + i, scale=(1, 1, 1), rough=0.3, sub=2, flat_bottom=False, smooth=25, mat=METAL() if metal else None)
        chop(nug, 8, 100 + i, lo=0.5, hi=0.8, zbias=(-1, 1))
        if metal:
            paint(nug, mix(P.steel, "#d8c0a0", 0.3))
            shade_faces(nug, 0.12, i)
        else:
            stone_paint(nug, C.rust, C.rust_light, mix(C.rust, P.black, 0.35), seed=i)
        move(nug, at=p - n * r * 0.35)
        parts.append(nug)
    return join(parts, "iron_node")


def crystal(h, r, at, tilt=(0, 0, 0), mat=None, col=P.crystal, seg=6):
    return lathe([(r * 0.7, 0.0), (r, h * 0.7), (r * 0.55, h * 0.9), (0.0, h)], at=at, rot=tilt, col=col, seg=seg, mat=mat, smooth=0, name="crystal")


@model("crystal_node", 1500)
def crystal_node():
    R = random.Random(111)
    col = mix(C.rock_dark, "#2a3350", 0.4)
    kw = dict(col=col, light=mix(col, P.stone, 0.4), dark=mix(col, P.black, 0.4))
    parts = [boulder(0.75, seed=112, scale=(1.2, 1.05, 0.6), cuts=8, **kw),
             boulder(0.4, at=(0.7, 0.3, 0), seed=113, sub=2, cuts=4, **kw),
             boulder(0.35, at=(-0.65, -0.4, 0), seed=114, sub=2, cuts=4, **kw),
             boulder(0.3, at=(-0.45, 0.6, 0), seed=115, sub=2, cuts=4, **kw)]
    g = glow("crystal", P.crystal, 5.0)
    spec = [(1.5, 0.2, (0.0, 0.0, 0.28), (4, -5, 10)), (1.15, 0.17, (0.32, 0.1, 0.25), (-6, 22, 40)), (1.0, 0.16, (-0.3, 0.12, 0.25), (8, -24, 0)),
            (0.85, 0.14, (0.05, -0.32, 0.22), (26, 4, 20)), (0.8, 0.14, (-0.1, 0.36, 0.22), (-28, -6, 50)), (0.6, 0.11, (0.62, -0.2, 0.15), (14, 34, 0)),
            (0.55, 0.1, (-0.62, -0.25, 0.15), (10, -36, 30))]
    for h, r, at, tilt in spec:
        parts.append(crystal(h, r, at, tilt, mat=g))
        # матовое тёмное основание — чтобы кристалл «рос» из камня, а не висел пятном света
        parts.append(crystal(h * 0.34, r * 1.12, (at[0], at[1], at[2] - 0.02), tilt, col=mix(P.crystal, "#1d4a66", 0.7)))
    for k in range(4):
        a = R.uniform(0, math.tau)
        parts.append(crystal(R.uniform(0.2, 0.32), 0.06, (math.cos(a) * 0.85, math.sin(a) * 0.7, 0.05), (R.uniform(-30, 30), R.uniform(-30, 30), 0), mat=g))
    return join(parts, "crystal_node")


# ---------- мелочь на земле ----------

def blade(acc, base, a, h, w, lean):
    d = Vector((math.cos(a), math.sin(a), 0))
    s = Vector((-math.sin(a), math.cos(a), 0))
    b = Vector(base)
    v = [b - s * w * 0.5, b + s * w * 0.5,
         b + d * lean * 0.18 + s * w * 0.42 + Z * h * 0.42, b + d * lean * 0.18 - s * w * 0.42 + Z * h * 0.42,
         b + d * lean * 0.55 + s * w * 0.26 + Z * h * 0.78, b + d * lean * 0.55 - s * w * 0.26 + Z * h * 0.78,
         b + d * lean + Z * h]
    acc.add(v, [(0, 1, 2, 3), (3, 2, 4, 5), (5, 4, 6)], P.leaf)


@model("grass_tuft", 40)
def grass_tuft():
    R = random.Random(121)
    acc = Acc()
    n = 7
    for k in range(n):
        a = math.tau * k / n + R.uniform(-0.3, 0.3)
        dist = 0.05 if k else 0.0
        h = 0.45 if k == 0 else R.uniform(0.27, 0.42)
        blade(acc, (math.cos(a) * dist, math.sin(a) * dist, 0), a + R.uniform(-0.5, 0.5), h, 0.085, 0.06 if k == 0 else R.uniform(0.14, 0.26))
    ob = acc.build("grass_tuft", smooth=0)
    paint_grad(ob, mix(P.leaf_dark, P.black, 0.15), mix(P.leaf_light, "#b8d060", 0.35))
    return ob


def leaf_quad(acc, base, a, ln, w, rise, col):
    d = Vector((math.cos(a), math.sin(a), 0))
    s = Vector((-math.sin(a), math.cos(a), 0))
    b = Vector(base)
    acc.add([b, b + d * ln * 0.5 + s * w + Z * rise * 0.7, b + d * ln + Z * rise, b + d * ln * 0.5 - s * w + Z * rise * 0.7], [(0, 1, 2, 3)], col)


def flower_head(acc, c, r, n, col, heart, cup=0.35):
    c = Vector(c)
    for k in range(n):
        a = math.tau * k / n
        a2 = a + math.tau / n * 0.5
        d = Vector((math.cos(a), math.sin(a), 0))
        dl = Vector((math.cos(a - math.tau / n * 0.42), math.sin(a - math.tau / n * 0.42), 0))
        dr = Vector((math.cos(a + math.tau / n * 0.42), math.sin(a + math.tau / n * 0.42), 0))
        acc.add([c, c + dl * r * 0.62 + Z * r * cup * 0.5, c + d * r + Z * r * cup, c + dr * r * 0.62 + Z * r * cup * 0.5], [(0, 1, 2, 3)], mix(col, P.white, 0.12 * (k % 2)))
    hr = r * 0.3
    acc.add([c + Vector((hr, 0, hr * 0.3)), c + Vector((-hr * 0.5, hr * 0.87, hr * 0.3)), c + Vector((-hr * 0.5, -hr * 0.87, hr * 0.3)), c + Z * hr * 1.5], [(0, 1, 3), (1, 2, 3), (2, 0, 3)], heart)


@model("flower_red", 60)
def flower_red():
    acc = Acc()
    stem = mix(P.leaf, P.leaf_dark, 0.4)
    for (x, y, h, r, lean) in ((0.0, 0.0, 0.36, 0.085, (0.03, 0.02)), (0.09, -0.06, 0.24, 0.07, (0.05, -0.04))):
        top = (x + lean[0], y + lean[1], h)
        acc.stick((x, y, 0), top, 0.012, 0.009, 3, stem)
        flower_head(acc, top, r, 5, mix(P.cloth_red, "#e8443a", 0.5), P.gold)
    leaf_quad(acc, (0, 0, 0.02), 2.2, 0.16, 0.035, 0.07, P.leaf)
    leaf_quad(acc, (0.05, -0.03, 0.02), 5.0, 0.14, 0.03, 0.06, mix(P.leaf, P.leaf_light, 0.4))
    leaf_quad(acc, (0.02, 0.0, 0.02), 0.6, 0.13, 0.03, 0.08, P.leaf)
    return acc.build("flower_red", smooth=0)


@model("flower_yellow", 60)
def flower_yellow():
    acc = Acc()
    stem = mix(P.leaf, P.leaf_dark, 0.3)
    for i, (x, y, h, r) in enumerate(((0.0, 0.0, 0.3, 0.07), (-0.08, 0.05, 0.2, 0.06), (0.07, 0.07, 0.24, 0.06))):
        top = (x * 1.5, y * 1.5, h)
        acc.stick((x * 0.4, y * 0.4, 0), top, 0.011, 0.008, 3, stem)
        flower_head(acc, top, r, 4, mix(P.gold, "#ffd84a", 0.6), mix(P.fire, P.roof_red, 0.4), cup=0.6)
    leaf_quad(acc, (0, 0, 0.02), 3.6, 0.15, 0.035, 0.06, P.leaf)
    leaf_quad(acc, (0, 0, 0.02), 5.4, 0.13, 0.03, 0.05, mix(P.leaf, P.leaf_light, 0.4))
    return acc.build("flower_yellow", smooth=0)


@model("reed", 60)
def reed():
    acc = Acc()
    g = mix(P.leaf, P.thatch, 0.3)
    stalks = [((0.0, 0.0), (0.04, 0.02), 1.05, True), ((0.07, -0.05), (0.14, -0.1), 0.82, True), ((-0.06, 0.05), (-0.16, 0.1), 0.7, False)]
    for (bx, by), (tx, ty), h, head in stalks:
        acc.stick((bx, by, 0), (tx, ty, h), 0.014, 0.01, 3, g)
        if head:
            p0, p1 = Vector((tx, ty, h - 0.02)), Vector((tx, ty, h + 0.2))
            brown = mix(P.wood_dark, P.leather, 0.5)
            acc.stick(p0, p1, 0.036, 0.034, 3, brown)
            acc.stick(p1, p1 + Z * 0.1, 0.034, sides=3, col=mix(g, P.thatch, 0.4), tip=True)
            acc.stick(p0, p0 - Z * 0.05, 0.036, sides=3, col=brown, tip=True)
    for a, h, ln in ((0.8, 0.7, 0.26), (2.9, 0.6, 0.24), (4.9, 0.8, 0.2)):
        blade(acc, (math.cos(a) * 0.04, math.sin(a) * 0.04, 0), a, h, 0.05, ln)
        acc.c[-3:] = [mix(P.leaf_dark, P.leaf, 0.5), mix(P.leaf, g, 0.5), mix(P.leaf_light, P.thatch, 0.3)]
    return acc.build("reed", smooth=0)


def shroom(parts, x, y, h, r, seg, cap, stem=P.bone, tilt=(0, 0, 0)):
    st = lathe([(r * 0.3, 0.0), (r * 0.22, h * 0.75)], col=stem, seg=max(seg - 1, 4), smooth=60, cap=False)
    cp = lathe([(r, h * 0.62), (r * 0.72, h * 0.86), (0.0, h)], col=cap, seg=seg, smooth=50)
    paint_faces(cp, lambda c, n: mix(P.bone, P.thatch, 0.3) if n.z < -0.5 else None)
    for o in (st, cp):
        move(o, at=(x, y, 0), rot=tilt)
        parts.append(o)


@model("mushroom", 60)
def mushroom():
    parts = []
    cap = mix(P.roof_red, P.cloth_red, 0.5)
    shroom(parts, 0, 0, 0.2, 0.11, 6, cap, tilt=(4, -6, 0))
    shroom(parts, 0.12, 0.05, 0.11, 0.065, 5, mix(cap, P.fire, 0.25), tilt=(-8, 10, 0))
    ob = join(parts, "mushroom")
    # снять невидимые донышки ножек
    return ob


SHEETS = [
    *forest.SHEETS,
    ("nat_conifers", ["tree_pine_a", "tree_pine_b", "tree_pine_c", "tree_birch", "tree_dead"], dict(gap=1.2)),
    ("nat_oaks", ["tree_oak_a", "tree_oak_b", "tree_oak_c", "bush_a", "bush_b"], dict(gap=1.0)),
    ("nat_wood", ["tree_stump", "tree_log", "rock_a", "rock_b"], dict(gap=0.6)),
    ("nat_rocks", ["rock_c", "cliff_a"], dict(gap=1.2)),
    ("nat_nodes", ["stone_node", "iron_node", "crystal_node"], dict(gap=0.7)),
    ("nat_tiny", ["grass_tuft", "flower_red", "flower_yellow", "reed", "mushroom"], dict(gap=0.25)),
]

run(SHEETS)
