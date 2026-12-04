"""Постройки замкового двора: кузница, осадная мастерская, лазарет, склад, стройплощадка,
казарма мечников, казарма лучников, казарма мушкетёров, хижина работяг и её выросший вид,
каменоломня, башня магов; плюс постройки баз врагов — казарма, мастерская, сегмент частокола,
барак носильщиков, дозорная башня лагеря и дом строителя.
Дворовые дома вписаны в участок 6 x 6 м, лагерные — в 4 x 4 м (2×2 клетки), вход со стороны +Y.
Руины любого такого дома — ruins_yard на тот же участок; упавшая дозорная вышка — ruins_small.
Blender -b --factory-startup -P tools/blender/build_buildings.py [-- preview only=a,b]"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from envkit import *  # noqa: E402,F401,F403

Z = Vector((0, 0, 1))
DK = mix(P.wood, P.wood_dark, 0.55)
LT = mix(P.wood, P.wood_light, 0.5)
WOODS = [P.wood, mix(P.wood, P.wood_light, 0.45), mix(P.wood, P.wood_dark, 0.3), mix(P.wood, P.stone, 0.3), mix(P.wood_light, P.thatch, 0.25)]
YAW = {"+y": 0, "-x": 90, "-y": 180, "+x": -90}


def on_ground(ob):
    """Нижняя точка на землю. Поворот вокруг центра низа утапливает угол, толщина балки висит ниже оси."""
    lo, _, _ = measure(ob)
    if abs(lo.z) > 0.002:
        move(ob, at=(0, 0, -lo.z))
    return ob


def fit_plot(ob, half=3.0):
    """Сдвинуть готовую постройку так, чтобы она не вылезала за участок 6 x 6 (если по размеру влезает)."""
    lo, hi, _ = measure(ob)
    dx = dy = 0.0
    if hi.x > half or lo.x < -half:
        dx = -(lo.x + hi.x) / 2
    if hi.y > half or lo.y < -half:
        dy = -(lo.y + hi.y) / 2 if (hi.y - lo.y) > 2 * half - 0.3 else (half - 0.02 - hi.y if hi.y > half else -half + 0.02 - lo.y)
    if dx or dy:
        move(ob, at=(dx, dy, 0))
    return ob


def place(parts, at=(0, 0, 0), face="+y"):
    """Детали собраны лицом к +Y в начале координат; повернуть к стороне face и перенести."""
    if not isinstance(parts, (list, tuple)):
        parts = [parts]
    for o in parts:
        if YAW[face]:
            move(o, rot=(0, 0, YAW[face]))
        move(o, at=at)
    return list(parts)


# ---------- части домов ----------

def stone_ring(x0, x1, y0, y1, h, col=P.stone, seed=0, depth=0.36):
    """Цоколь: ряд тёсаных камней по периметру прямоугольника и тёмная сердцевина."""
    R = random.Random(seed)
    parts = []

    def run(a, b, fixed, axis):
        t = a
        while t < b - 0.05:
            ln = min(R.uniform(0.62, 1.0), b - t)
            if b - (t + ln) < 0.32:
                ln = b - t
            c = t + ln / 2
            hh = h + R.uniform(-0.04, 0.03)
            tone = mix(col, R.choice((P.stone_light, P.stone_dark, "#8f8672")), R.uniform(0, 0.45))
            size = (ln - 0.015, depth, hh) if axis == "x" else (depth, ln - 0.015, hh)
            at = (c, fixed, 0) if axis == "x" else (fixed, c, 0)
            parts.append(block(size, at=at, col=tone, seed=R.randint(0, 999), bevel=0.045, jit=0.018, vary=0.05))
            t += ln

    run(x0, x1, y1 - depth / 2, "x")
    run(x0, x1, y0 + depth / 2, "x")
    run(y0 + depth, y1 - depth, x0 + depth / 2, "y")
    run(y0 + depth, y1 - depth, x1 - depth / 2, "y")
    parts.append(slab((x1 - x0 - depth, y1 - y0 - depth, h - 0.06), at=((x0 + x1) / 2, (y0 + y1) / 2, 0), col=P.stone_shadow, base=True))
    return parts


def house(w, d, wall_h, rise, roof_col, wall_col=C.plaster, foot_h=0.55, over=0.36, over_x=0.22, seed=0, rows=6, cols=8, frame=DK,
          thick=0.07, ragged=0.08, vary=0.14, posts=(), rail=True, braces=True, foot_col=P.stone, gable_col=None, ridge_col=None,
          roof="gable", hip_ridge=0.0):
    """Фахверковый дом: каменный цоколь, стены с каркасом, крыша с коньком вдоль X.
    roof="gable" — два ската, roof="hip" — вальма. Возвращает (детали, размеры)."""
    R = random.Random(seed)
    hx, hy = w / 2, d / 2
    parts = stone_ring(-hx - 0.12, hx + 0.12, -hy - 0.12, hy + 0.12, foot_h, foot_col, seed)
    z0, z1 = foot_h, foot_h + wall_h
    body = slab((w, d, wall_h), at=(0, 0, z0), col=wall_col, base=True)
    paint_grad(body, mix(wall_col, P.dirt, 0.3), mix(wall_col, P.white, 0.05))
    parts.append(body)
    ze = z1 + 0.03 - rise * over / (hy + over)
    apex = ze + rise - 0.05
    gc = gable_col or wall_col
    if roof != "hip":
        for sx in (-1, 1):
            xa, xb = sx * hx, sx * (hx - 0.12)
            g = raw([(xa, -hy, z1), (xa, hy, z1), (xa, 0, apex), (xb, -hy, z1), (xb, hy, z1), (xb, 0, apex)],
                    [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)], col=gc, smooth=0)
            parts.append(g)
    # каркас
    t, e = 0.18, 0.05
    fr = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            fr.append(slab((t, t, wall_h), at=(sx * (hx - t / 2 + e), sy * (hy - t / 2 + e), z0), col=frame, base=True))
    for sy in (-1, 1):
        y = sy * (hy + e - 0.03)
        fr.append(slab((w + 2 * e, 0.06, 0.16), at=(0, y, z0 + 0.08), col=frame))
        fr.append(slab((w + 2 * e, 0.06, 0.18), at=(0, y, z1 - 0.09), col=frame))
        if rail:
            fr.append(slab((w, 0.05, 0.12), at=(0, y, z0 + wall_h * 0.52), col=frame))
        for x in posts:
            fr.append(slab((0.14, 0.06, wall_h), at=(x, y, z0), col=frame, base=True))
        if braces:
            for sx in (-1, 1):
                fr.append(beam((sx * (hx - 0.12), y, z0 + 0.12), (sx * (hx - 0.75), y, z0 + wall_h * 0.5), 0.12, 0.05, col=frame, up=(0, 1, 0)))
    for sx in (-1, 1):
        x = sx * (hx + e - 0.03)
        fr.append(slab((0.06, d + 2 * e, 0.16), at=(x, 0, z0 + 0.08), col=frame))
        fr.append(slab((0.06, d + 2 * e, 0.18), at=(x, 0, z1 - 0.09), col=frame))
        if rail:
            fr.append(slab((0.05, d, 0.12), at=(x, 0, z0 + wall_h * 0.52), col=frame))
        if roof != "hip":
            # фронтон: стойка и раскосы
            fr.append(slab((0.06, 0.14, apex - z1 - 0.1), at=(x, 0, z1), col=frame, base=True))
            for sy in (-1, 1):
                fr.append(beam((x, sy * hy * 0.62, z1 + 0.05), (x, 0.0, z1 + (apex - z1) * 0.55), 0.11, 0.05, col=frame, up=(1, 0, 0)))
    for o in fr:
        shade(o, 0.07, R)
    parts += fr
    rw, rd = w + 2 * over_x, d + 2 * over
    if roof == "hip":
        ridge_len = hip_ridge if hip_ridge > 0.0 else max(0.45, w * 0.24)
        parts += hip_roof(rw, rd, ze, rise, col=roof_col, rows=rows, cols=cols, thick=thick, seed=seed + 5, ridge=ridge_len, vary=vary, ragged=ragged)
    else:
        parts += gable_roof(rw, rd, ze, rise, col=roof_col, rows=rows, cols=cols, thick=thick, seed=seed + 5, ragged=ragged, vary=vary, ridge_col=ridge_col)
    return parts, dict(hx=hx, hy=hy, z0=z0, z1=z1, ze=ze, ridge=ze + rise, apex=apex)


def door(w=0.95, h=1.8, col=P.wood, double=False, seed=0, frame=DK, ajar=0.0):
    """Дверь лицом к +Y, низ в нуле. double — две створки; ajar — на сколько градусов приоткрыта правая."""
    R = random.Random(seed)
    parts = [slab((w + 0.06, 0.1, h + 0.03), at=(0, -0.02, 0), col=mix(P.black, P.wood_dark, 0.3), base=True)]
    for sx in (-1, 1):
        parts.append(slab((0.14, 0.12, h + 0.08), at=(sx * (w / 2 + 0.07), 0.04, 0), col=frame, base=True))
    parts.append(slab((w + 0.42, 0.14, 0.18), at=(0, 0.045, h + 0.09), col=frame))
    leaves = [(-w / 2, 0.0, w)] if not double else [(-w / 2, -0.01, w / 2), (0.01, w / 2, w / 2)]
    for li, (xa, xb, lw) in enumerate(leaves if double else [(-w / 2, w / 2, w)]):
        leaf = []
        n = max(2, int(round((xb - xa) / 0.24)))
        bw = (xb - xa) / n
        for i in range(n):
            leaf.append(shade(slab((bw - 0.012, 0.045, h - 0.04), at=(xa + bw * (i + 0.5), 0.06, 0.02), col=col, base=True), 0.09, R))
        for z in (h * 0.22, h * 0.76):
            leaf.append(slab((xb - xa - 0.03, 0.02, 0.07), at=((xa + xb) / 2, 0.092, z), col=P.iron, mat=METAL()))
        if double:
            leaf.append(beam((xa + 0.05, 0.088, h * 0.26), (xb - 0.05, 0.088, h * 0.72), 0.08, 0.025, col=mix(col, P.wood_dark, 0.35), up=(0, 1, 0)))
        hx = xb - 0.1 if (not double or li == 0) else xa + 0.1
        leaf.append(ring(0.035, 0.012, at=(hx, 0.105, h * 0.5), rot=(90, 0, 0), h=0.015, col=P.iron, seg=6, mat=METAL()))
        if ajar and li == len(leaves) - 1:
            hinge = Vector((xb, 0.06, 0))
            m = Matrix.Translation(hinge) @ Matrix.Rotation(math.radians(-ajar), 4, "Z") @ Matrix.Translation(-hinge)
            for o in leaf:
                o.data.transform(m)
        parts += leaf
    return parts


def window(w=0.6, h=0.7, shutters=None, lit=False, frame=DK, name="window"):
    """Окно лицом к +Y, центр в нуле. shutters — цвет ставен; lit — тёплый свет внутри."""
    pane = slab((w, 0.05, h), at=(0, 0.0, 0), col=mix(P.roof_blue, P.black, 0.55))
    if lit:
        pane = slab((w, 0.05, h), at=(0, 0.0, 0), col=P.fire, mat=glow(name, mix(P.fire, P.gold, 0.4), 2.0))
    parts = [pane]
    for sx in (-1, 1):
        parts.append(slab((0.08, 0.1, h + 0.16), at=(sx * (w / 2 + 0.04), 0.03, 0), col=frame))
    parts.append(slab((w + 0.24, 0.12, 0.08), at=(0, 0.04, h / 2 + 0.04), col=frame))
    parts.append(slab((w + 0.3, 0.16, 0.07), at=(0, 0.06, -h / 2 - 0.035), col=mix(frame, P.wood_light, 0.3)))
    parts.append(slab((0.035, 0.07, h), at=(0, 0.03, 0), col=frame))
    parts.append(slab((w, 0.07, 0.035), at=(0, 0.03, 0.02), col=frame))
    if shutters:
        for sx in (-1, 1):
            parts.append(slab((w * 0.48, 0.04, h + 0.04), at=(sx * (w / 2 + 0.08 + w * 0.24), 0.05, 0), col=shutters))
            parts.append(slab((w * 0.48, 0.05, 0.05), at=(sx * (w / 2 + 0.08 + w * 0.24), 0.055, h * 0.25), col=mix(shutters, P.black, 0.3)))
            parts.append(slab((w * 0.48, 0.05, 0.05), at=(sx * (w / 2 + 0.08 + w * 0.24), 0.055, -h * 0.25), col=mix(shutters, P.black, 0.3)))
    return parts


def chimney(x, y, z0, z1, s=0.8, col=P.stone, seed=0, course=0.46, glow_top=None):
    """Каменная труба из рядов блоков (по два камня в ряду, вперевязку)."""
    R = random.Random(seed)
    parts = []
    n = max(1, int(round((z1 - z0) / course)))
    ch = (z1 - z0) / n
    for i in range(n):
        tone = lambda: mix(col, R.choice((P.stone_light, P.stone_dark, "#8f8672")), R.uniform(0, 0.4))
        if i % 2 == 0:
            for sy in (-1, 1):
                parts.append(block((s, s / 2 - 0.01, ch - 0.01), at=(x, y + sy * s / 4, z0 + i * ch), col=tone(), seed=seed * 31 + i * 2 + sy, bevel=0.04, jit=0.015, vary=0.05))
        else:
            for sx in (-1, 1):
                parts.append(block((s / 2 - 0.01, s, ch - 0.01), at=(x + sx * s / 4, y, z0 + i * ch), col=tone(), seed=seed * 31 + i * 2 + sx, bevel=0.04, jit=0.015, vary=0.05))
    parts.append(block((s + 0.22, s + 0.22, 0.14), at=(x, y, z1), col=mix(col, P.stone_dark, 0.4), seed=seed + 77, bevel=0.04, jit=0.01))
    parts.append(slab((s * 0.6, s * 0.6, 0.05), at=(x, y, z1 + 0.125), col=C.soot) if not glow_top else
                 slab((s * 0.6, s * 0.6, 0.05), at=(x, y, z1 + 0.125), col=C.ember, mat=glow(glow_top, C.ember, 3.0)))
    return parts


def pennant(x, y, z, h=1.0, col=P.cloth_white, mark=None, yaw=0.0):
    """Шест с флажком над коньком."""
    parts = [log((x, y, z - 0.2), (x, y, z + h), 0.03, col=P.wood_dark, seg=5), sphere(0.05, at=(x, y, z + h + 0.03), col=P.gold, seg=6, mat=METAL())]
    d = Vector((math.cos(yaw), math.sin(yaw), 0))
    p = Vector((x, y, z + h))
    verts = [p + d * 0.03, p + d * 0.03 - Z * 0.42, p + d * 0.38 - Z * 0.02 + Vector((0, 0.03, 0)), p + d * 0.38 - Z * 0.4 + Vector((0, 0.03, 0)), p + d * 0.72 - Z * 0.08, p + d * 0.6 - Z * 0.22, p + d * 0.72 - Z * 0.36]
    cloth = raw(verts, [(0, 1, 3, 2), (2, 3, 5), (2, 5, 4), (3, 6, 5)], col=col, smooth=0, recalc=False)
    parts.append(cloth)
    if mark:
        c = p + d * 0.24 - Z * 0.21
        parts.append(beam(c - d * 0.11, c + d * 0.11, 0.07, 0.03, col=mark, up=(-d.y, d.x, 0)))
        parts.append(beam(c - Z * 0.13, c + Z * 0.13, 0.07, 0.03, col=mark, up=(-d.y, d.x, 0)))
    return parts


def forge_arms_mast(branch, x, y, z, col, mark, yaw=0.0):
    """Флагшток ветки кузницы: шест всегда, flag_*_1 — ур.1, flag_*_2 — гребень ур.2.
    Имена узлов читает StructView._sync_forge_arms."""
    h = 1.05
    root = empty("arms_%s" % branch)
    pole = named(join([
        log((x, y, z - 0.15), (x, y, z + h), 0.028, col=P.wood_dark, seg=5),
        sphere(0.045, at=(x, y, z + h + 0.03), col=P.gold, seg=6, mat=METAL()),
    ], "pole_%s" % branch), "pole_%s" % branch)
    d = Vector((math.cos(yaw), math.sin(yaw), 0))
    tip = Vector((x, y, z + h))
    cloth_verts = [
        tip + d * 0.03, tip + d * 0.03 - Z * 0.4,
        tip + d * 0.36 - Z * 0.02 + Vector((0, 0.03, 0)), tip + d * 0.36 - Z * 0.38 + Vector((0, 0.03, 0)),
        tip + d * 0.7 - Z * 0.08, tip + d * 0.58 - Z * 0.2, tip + d * 0.7 - Z * 0.34,
    ]
    flag1 = named(join([
        raw(cloth_verts, [(0, 1, 3, 2), (2, 3, 5), (2, 5, 4), (3, 6, 5)], col=col, smooth=0, recalc=False),
        beam(tip + d * 0.22 - Z * 0.2 - d * 0.1, tip + d * 0.22 - Z * 0.2 + d * 0.1, 0.06, 0.025, col=mark, up=(-d.y, d.x, 0)),
        beam(tip + d * 0.22 - Z * 0.2 - Z * 0.12, tip + d * 0.22 - Z * 0.2 + Z * 0.12, 0.06, 0.025, col=mark, up=(-d.y, d.x, 0)),
    ], "flag_%s_1" % branch), "flag_%s_1" % branch)
    # Второй уровень — короткий вымпел выше и чуть в сторону, читается с камеры как гребень.
    crest_z = tip + Z * 0.12 + d * 0.02
    crest = [
        crest_z, crest_z - Z * 0.22,
        crest_z + d * 0.28 - Z * 0.02, crest_z + d * 0.28 - Z * 0.2,
        crest_z + d * 0.48 - Z * 0.08,
    ]
    flag2 = named(join([
        raw(crest, [(0, 1, 3, 2), (2, 3, 4)], col=mix(col, P.gold, 0.25), smooth=0, recalc=False),
    ], "flag_%s_2" % branch), "flag_%s_2" % branch)
    for o in (pole, flag1, flag2):
        o.parent = root
    return root


# ---------- кузница ----------

def anvil(at=(0, 0, 0), yaw=0.0):
    met = dict(col=mix(P.iron, P.black, 0.15), mat=METAL())
    parts = [log((0, 0, 0), (0, 0, 0.46), 0.3, col=P.bark, seg=9, r2=0.27, end=C.cut),
             slab((0.34, 0.2, 0.07), at=(0, 0, 0.46), base=True, **met),
             slab((0.16, 0.12, 0.13), at=(0, 0, 0.53), base=True, **met),
             plank((0.5, 0.19, 0.12), at=(0.0, 0, 0.72), bevel=0.015, **met)]
    horn = lathe([(0.075, 0.0), (0.0, 0.26)], seg=6, smooth=40, **met)
    orient(horn, (0, 0, 1), (1, 0, 0.12), at=(0.24, 0, 0.72))
    parts.append(horn)
    # молот на наковальне
    parts.append(beam((-0.18, -0.03, 0.8), (0.2, 0.1, 0.82), 0.03, 0.03, col=P.wood_light))
    parts.append(slab((0.09, 0.16, 0.09), at=(-0.18, -0.03, 0.82), rot=(0, 0, 20), col=mix(P.iron, P.steel, 0.4), mat=METAL()))
    ob = join(parts, "anvil")
    return move(ob, at=at, rot=(0, 0, yaw))


def trough(at=(0, 0, 0), yaw=0.0):
    c = mix(P.wood, P.wood_dark, 0.35)
    parts = [slab((0.56, 1.2, 0.08), at=(0, 0, 0.1), col=c),
             slab((0.06, 1.2, 0.42), at=(-0.28, 0, 0.3), col=c, rot=(0, -6, 0)), slab((0.06, 1.2, 0.42), at=(0.28, 0, 0.3), col=mix(c, P.wood_light, 0.2), rot=(0, 6, 0)),
             slab((0.62, 0.06, 0.44), at=(0, -0.6, 0.3), col=mix(c, P.wood_light, 0.3)), slab((0.62, 0.06, 0.44), at=(0, 0.6, 0.3), col=c),
             slab((0.5, 1.14, 0.03), at=(0, 0, 0.42), col=mix(P.roof_blue, P.crystal, 0.3)),
             slab((0.1, 0.1, 0.14), at=(-0.2, -0.45, 0), col=DK, base=True), slab((0.1, 0.1, 0.14), at=(0.2, -0.45, 0), col=DK, base=True),
             slab((0.1, 0.1, 0.14), at=(-0.2, 0.45, 0), col=DK, base=True), slab((0.1, 0.1, 0.14), at=(0.2, 0.45, 0), col=DK, base=True)]
    for y in (-0.35, 0.35):
        parts.append(slab((0.68, 0.05, 0.05), at=(0, y, 0.2), col=P.iron, mat=METAL()))
    ob = join(parts, "trough")
    return move(ob, at=at, rot=(0, 0, yaw))


def hanging_tools(x0, x1, y, z):
    """Инструменты на перекладине: молот, клещи, подкова, кочерга."""
    met = dict(col=mix(P.iron, P.steel, 0.25), mat=METAL())
    parts = []
    xs = [lerp(x0, x1, t) for t in (0.14, 0.38, 0.62, 0.86)]
    for x in xs:
        parts.append(slab((0.02, 0.02, 0.1), at=(x, y, z - 0.05), **met))
    x = xs[0]
    parts.append(slab((0.035, 0.035, 0.42), at=(x, y, z - 0.3), col=P.wood_light))
    parts.append(slab((0.2, 0.09, 0.09), at=(x, y, z - 0.52), **met))
    x = xs[1]
    parts.append(beam((x - 0.02, y, z - 0.1), (x + 0.07, y, z - 0.62), 0.025, 0.025, up=(0, 1, 0), **met))
    parts.append(beam((x + 0.02, y, z - 0.1), (x - 0.07, y, z - 0.62), 0.025, 0.025, up=(0, 1, 0), **met))
    x = xs[2]
    shoe = tube([(x - 0.08, y, z - 0.34), (x - 0.1, y, z - 0.2), (x, y, z - 0.1), (x + 0.1, y, z - 0.2), (x + 0.08, y, z - 0.34)], 0.022, seg=4, **met)
    parts.append(shoe)
    x = xs[3]
    parts.append(slab((0.025, 0.025, 0.6), at=(x, y, z - 0.4), **met))
    parts.append(slab((0.1, 0.025, 0.025), at=(x + 0.04, y, z - 0.7), **met))
    return parts


@model("forge", 6000)
def forge():
    R = random.Random(301)
    slate = C.slate
    parts, hs = house(3.5, 3.2, 2.15, 1.5, slate, seed=11, rows=6, cols=7, posts=(0.35,), vary=0.13, over_x=0.14)
    off = (-1.05, -1.05, 0)
    for o in parts:
        move(o, at=off)
    hx, hy = hs["hx"], hs["hy"]
    fy = off[1] + hy   # плоскость фасада
    parts += place(door(0.9, 1.75, col=P.wood, seed=2), (off[0] - 0.85, fy + 0.02, hs["z0"] - 0.05), "+y")
    parts += place(window(0.55, 0.6, lit=True, name="forge_win"), (off[0] + 1.05, fy + 0.03, hs["z0"] + 1.25), "+y")
    parts += place(window(0.6, 0.65), (off[0] - hx - 0.03, off[1] + 0.2, hs["z0"] + 1.25), "-x")
    parts += place(window(0.6, 0.65), (off[0] - 0.5, off[1] - hy - 0.03, hs["z0"] + 1.25), "-y")
    parts.append(block((1.1, 0.5, 0.16), at=(off[0] - 0.85, fy + 0.4, 0), col=P.stone_light, seed=3, bevel=0.04))

    # --- большая каменная труба с горном ---
    cx, cy = 1.72, -1.55
    bw, bd, bh = 1.7, 1.5, 2.3
    course = bh / 5
    for i in range(5):
        k = 1.0 - 0.035 * i
        segs = [(-1, 0.5), (1, 0.5)] if i % 2 == 0 else [(-1, 0.34), (0, 0.32), (1, 0.34)]
        xs = -bw * k / 2
        for j, (_, fr_) in enumerate(segs):
            ln = bw * k * fr_
            tone = mix(P.stone, R.choice((P.stone_light, P.stone_dark, "#8f8672")), R.uniform(0, 0.4))
            parts.append(block((ln - 0.012, bd * k, course - 0.01), at=(cx + xs + ln / 2, cy, i * course), col=tone, seed=400 + i * 5 + j, bevel=0.05, jit=0.02, vary=0.05))
            xs += ln
    # плечи и ствол трубы
    parts.append(hexa([(cx - 0.8, cy - 0.7, bh), (cx + 0.8, cy - 0.7, bh), (cx + 0.8, cy + 0.7, bh), (cx - 0.8, cy + 0.7, bh)],
                      [(cx - 0.5, cy - 0.5, bh + 0.55), (cx + 0.5, cy - 0.5, bh + 0.55), (cx + 0.5, cy + 0.5, bh + 0.55), (cx - 0.5, cy + 0.5, bh + 0.55)],
                      col=mix(P.stone, P.stone_dark, 0.3), bevel=0.05, jit=0.02, seed=5))
    parts += chimney(cx, cy, bh + 0.5, 5.75, s=0.92, seed=6, course=0.5, glow_top="forge")
    # устье горна (смотрит на +Y)
    my = cy + bd / 2
    g = glow("forge", C.ember, 3.0)
    parts.append(slab((0.96, 0.12, 0.95), at=(cx, my - 0.0, 0.72), col=P.black, base=True))
    parts.append(slab((0.84, 0.1, 0.55), at=(cx, my + 0.03, 0.74), col=C.ember, mat=g, base=True))
    for sx in (-1, 1):
        parts.append(block((0.2, 0.2, 1.0), at=(cx + sx * 0.56, my + 0.06, 0.7), col=P.stone_dark, seed=20 + sx, bevel=0.04))
    n = 5
    for i in range(n):
        a0, a1 = math.pi * i / n + 0.03, math.pi * (i + 1) / n - 0.03

        def pt(r, a, y):
            return (cx + math.cos(a) * r, y, 1.68 + math.sin(a) * r * 0.62)

        parts.append(hexa([pt(0.44, a0, my - 0.02), pt(0.44, a1, my - 0.02), pt(0.44, a1, my + 0.17), pt(0.44, a0, my + 0.17)],
                          [pt(0.7, a0, my - 0.02), pt(0.7, a1, my - 0.02), pt(0.7, a1, my + 0.17), pt(0.7, a0, my + 0.17)], col=mix(P.stone_dark, P.stone_shadow, 0.3 * (i % 2)), bevel=0.03))
    # под горна с углями
    parts.append(block((1.35, 0.6, 0.72), at=(cx, my + 0.3, 0), col=P.stone_dark, seed=30, bevel=0.05))
    parts.append(lathe([(0.34, 0.0), (0.22, 0.09), (0.0, 0.13)], at=(cx, my + 0.3, 0.71), col=C.ember, seg=7, mat=g, smooth=0, cap=False, scale=(1.3, 0.7, 1)))
    parts.append(flames((cx, my + 0.26, 0.76), r=0.16, h=0.34, n=3, seed=3, name="forge_fire", strength=6.0))
    for k in range(3):
        parts.append(boulder(0.08, at=(cx - 0.4 + 0.38 * k, my + 0.42, 0.74), seed=k + 40, sub=1, cuts=0, col=C.soot, light=P.stone_shadow, dark=P.black, flat_bottom=False))
    # мехи
    bel = hexa([(-0.22, 0, -0.05), (0.22, 0, -0.05), (0.22, 0.75, -0.03), (-0.22, 0.75, -0.03)], [(-0.22, 0, 0.05), (0.22, 0, 0.05), (0.3, 0.75, 0.2), (-0.3, 0.75, 0.2)], col=P.leather, bevel=0.03)
    move(bel, rot=(0, 0, 100))
    move(bel, at=(cx - 0.7, my + 0.3, 0.86))
    parts.append(bel)
    parts.append(slab((0.3, 0.3, 0.8), at=(cx - 1.15, my + 0.22, 0), col=DK, base=True))

    # --- навес ---
    x0, x1 = 0.72, 2.9
    yb, yf = my - 0.1, 1.1
    zb, zf = 2.72, 2.2
    parts.append(shingles((x0, yf, zf), (x1, yf, zf), (x0, yb, zb), (x1, yb, zb), rows=3, cols=5, col=slate, thick=0.07, seed=21, vary=0.13))
    for x in (x0 + 0.14, x1 - 0.14):
        parts.append(plank((0.16, 0.16, zf - 0.02), at=(x, yf - 0.2, 0), col=DK, base=True, bevel=0.025))
        parts.append(block((0.3, 0.3, 0.14), at=(x, yf - 0.2, 0), col=P.stone, seed=int(x * 10), bevel=0.03))
        parts.append(beam((x, yf - 0.2, zf - 0.05), (x, yb + 0.05, zb - 0.07), 0.1, 0.12, col=P.wood))
        parts.append(beam((x, yf - 0.2, zf - 0.55), (x, yf - 0.75, zf + 0.06), 0.08, 0.08, col=LT))
    parts.append(beam((x0, yf - 0.2, zf - 0.08), (x1, yf - 0.2, zf - 0.08), 0.12, 0.14, col=DK))
    parts += hanging_tools(x0 + 0.35, x1 - 0.35, yf - 0.2, zf - 0.15)
    parts.append(anvil((1.5, 1.75, 0), yaw=20))
    parts.append(slab((0.34, 0.045, 0.035), at=(1.56, 1.83, 0.86), rot=(0, 0, 65), col=P.fire, mat=glow("forge_fire", P.fire, 6.0)))
    parts.append(trough((2.5, 1.75, 0), yaw=0))
    # уголь, заготовки, бочка
    parts.append(boulder(0.34, at=(0.98, 0.1, 0), seed=50, sub=2, cuts=5, scale=(1.2, 1.0, 0.6), col=C.soot, light=P.stone_shadow, dark=P.black))
    parts.append(barrel(0.27, 0.7, at=(0.55, 0.95, 0), seed=4))
    for k in range(3):
        parts.append(slab((0.05, 0.9, 0.05), at=(1.45 + 0.05 * k, 2.55 + 0.09 * k, 0.03), rot=(0, 0, 84 + 6 * k), col=mix(P.iron, P.steel, 0.3 * k / 2), mat=METAL()))
    # Три флагштока на коньке дома (не на трубе): мечи / луки / мушкеты.
    ridge_x = off[0]
    ridge_y = off[1]
    ridge_z = hs["ridge"]
    # Цвета с игровой камеры: синий — мечи, зелёный — луки, бронза — мушкеты.
    masts = [
        forge_arms_mast("sword", ridge_x - 0.85, ridge_y + 0.05, ridge_z, P.cloth_blue, P.steel, yaw=math.radians(-18)),
        forge_arms_mast("bow", ridge_x + 0.05, ridge_y - 0.02, ridge_z, P.leaf, P.gold, yaw=math.radians(12)),
        forge_arms_mast("musket", ridge_x + 0.95, ridge_y + 0.04, ridge_z, mix(P.brass, P.leather_dark, 0.35), P.gold, yaw=math.radians(28)),
    ]
    body = join(parts, "body")
    # Сдвиг участка — и дому, и штокам одинаково, иначе флаги уедут с крыши.
    lo, hi, _ = measure(body)
    half = 3.0
    dx = dy = 0.0
    if hi.x > half or lo.x < -half:
        dx = -(lo.x + hi.x) / 2
    if hi.y > half or lo.y < -half:
        dy = -(lo.y + hi.y) / 2 if (hi.y - lo.y) > 2 * half - 0.3 else (half - 0.02 - hi.y if hi.y > half else -half + 0.02 - lo.y)
    if dx or dy:
        move(body, at=(dx, dy, 0))
        for mast in masts:
            for o in mast.children_recursive:
                if o.type == "MESH":
                    move(o, at=(dx, dy, 0))
    root = empty("forge")
    body.parent = root
    for mast in masts:
        mast.parent = root
    return root


# ---------- осадная мастерская ----------

def half_wheel(r=0.62, w=0.1):
    """Недоделанное колесо: ступица, спицы и половина обода. Ось вдоль Y, стоит на земле."""
    parts = [cyl(r * 0.2, w * 1.6, col=DK, seg=8, rot=(90, 0, 0), at=(0, 0, r)), cyl(r * 0.08, w * 2.0, col=P.iron, seg=6, rot=(90, 0, 0), at=(0, 0, r), mat=METAL())]
    n = 10
    for i in range(n):
        a = math.tau * i / n - 0.6
        if i < 7:
            parts.append(beam((math.cos(a) * r * 0.16, 0, r + math.sin(a) * r * 0.16), (math.cos(a) * r * 0.86, 0, r + math.sin(a) * r * 0.86), w * 0.45, 0.05, col=LT, up=(0, 1, 0)))
        if i < 5:
            a1 = math.tau * (i + 1) / n - 0.6
            ra, rb = r * 0.82, r

            def pt(rr, ang, y):
                return (math.cos(ang) * rr, y, r + math.sin(ang) * rr)

            parts.append(hexa([pt(ra, a, -w / 2), pt(ra, a1, -w / 2), pt(ra, a1, w / 2), pt(ra, a, w / 2)], [pt(rb, a, -w / 2), pt(rb, a1, -w / 2), pt(rb, a1, w / 2), pt(rb, a, w / 2)],
                              col=mix(P.wood, P.wood_light, 0.25 + 0.15 * (i % 2)), bevel=0.012))
    return join(parts, "half_wheel")


@model("workshop", 6000)
def workshop():
    R = random.Random(302)
    tile = P.roof_red
    parts, hs = house(3.9, 4.1, 2.75, 1.7, tile, seed=12, rows=7, cols=7, posts=(), braces=True, wall_col=mix(C.plaster, P.thatch, 0.15), vary=0.15, over_x=0.2)
    # конёк вдоль Y: поворачиваем дом на 90°
    for o in parts:
        move(o, rot=(0, 0, 90))
        move(o, at=(0, -0.85, 0))
    cyy = -0.85
    fy = cyy + hs["hx"]           # фасад-фронтон на +Y
    hw = hs["hy"]                 # половина ширины по X
    z0, z1, ridge = hs["z0"], hs["z1"], hs["ridge"]
    # высокие двустворчатые ворота
    parts += place(door(2.0, 2.55, col=mix(P.wood, P.wood_light, 0.2), double=True, seed=5, ajar=22), (0, fy + 0.03, z0 - 0.1), "+y")
    parts.append(block((2.5, 0.55, 0.14), at=(0, fy + 0.42, 0), col=P.stone_light, seed=3, bevel=0.04))
    parts += place(window(0.5, 0.5), (0, fy + 0.03, z1 + 0.55), "+y")
    parts += place(window(0.65, 0.7, shutters=mix(P.roof_red, P.wood_dark, 0.4)), (-hw - 0.03, cyy + 0.3, z0 + 1.5), "-x")
    parts += place(window(0.65, 0.7, shutters=mix(P.roof_red, P.wood_dark, 0.4)), (hw + 0.03, cyy - 0.4, z0 + 1.5), "+x")
    # --- кран на коньке ---
    py = fy - 0.25
    parts.append(plank((0.2, 0.2, 1.45), at=(0, py, ridge - 0.15), col=DK, base=True, bevel=0.03))
    top = ridge + 1.2
    tip = Vector((0, fy + 1.3, top - 0.02))
    parts.append(beam((0, py - 0.75, top - 0.12), tip, 0.16, 0.18, col=P.wood, bevel=0.02))
    parts.append(beam((0, py + 0.1, ridge + 0.25), (0, fy + 0.85, top - 0.12), 0.11, 0.12, col=LT))
    parts.append(beam((0, py - 0.7, top - 0.15), (0, py - 1.6, ridge + 0.02), 0.1, 0.1, col=LT))
    parts.append(iron_plate((0.2, 0.08, 0.22), (0, py, top - 0.08)))
    parts.append(iron_plate((0.2, 0.08, 0.22), (0, tip.y - 0.14, top - 0.04)))
    parts.append(cyl(0.13, 0.07, at=(0, tip.y - 0.02, top - 0.2), rot=(0, 90, 0), col=DK, seg=8))
    parts.append(cyl(0.04, 0.2, at=(0, tip.y - 0.02, top - 0.2), rot=(0, 90, 0), col=P.iron, seg=6, mat=METAL()))
    hz = z1 + 0.35
    parts.append(rope([(0, tip.y + 0.07, top - 0.22), (0, tip.y + 0.07, hz + 0.3)], r=0.022, seg=5))
    parts.append(tube([(0, tip.y + 0.07, hz + 0.32), (0, tip.y + 0.07, hz + 0.16), (0, tip.y + 0.15, hz + 0.08), (0, tip.y + 0.17, hz + 0.2)], 0.022, col=P.iron, seg=5, mat=METAL()))
    # подвешенный брус
    by = tip.y + 0.07
    parts.append(plank((1.5, 0.2, 0.2), at=(0, by, hz - 0.28), col=mix(P.wood_light, P.thatch, 0.3), bevel=0.02, rot=(0, 5, 12)))
    for sx in (-1, 1):
        parts.append(rope([(0, by, hz + 0.12), (sx * 0.45, by + sx * 0.09, hz - 0.2)], r=0.016, seg=4))
    # --- штабель брусьев слева от ворот ---
    sx0 = -2.15
    for lvl, n in enumerate((3, 2, 1)):
        for i in range(n):
            y = fy + 0.55 + 0.27 * i + 0.135 * lvl
            c = R.choice(WOODS)
            lg = plank((1.5 + R.uniform(-0.15, 0.1), 0.24, 0.22), at=(sx0 + R.uniform(-0.05, 0.05) + 0.1, y, 0.12 + 0.225 * lvl), col=c, bevel=0.025, rot=(0, 0, R.uniform(-2, 2)))
            paint_faces(lg, lambda cc, nn: C.cut if abs(nn.x) > 0.9 else None)
            parts.append(lg)
    for x in (-2.6, -1.6):
        parts.append(slab((0.14, 0.95, 0.07), at=(x, fy + 0.95, 0.035), col=DK))
    # --- недоделанное колесо у стены справа и козлы ---
    wh = half_wheel(0.62, 0.11)
    move(wh, rot=(-14, 0, 0))
    move(wh, at=(1.72, fy + 0.34, 0.0))
    parts.append(wh)
    for k in range(3):
        a = 0.4 + k * 0.5
        parts.append(hexa([(-0.12, -0.05, 0), (0.12, -0.05, 0), (0.12, 0.05, 0), (-0.12, 0.05, 0)], [(-0.14, -0.05, 0.1), (0.14, -0.05, 0.1), (0.14, 0.05, 0.1), (-0.14, 0.05, 0.1)], col=LT, bevel=0.01))
        move(parts[-1], rot=(0, 0, R.uniform(0, 180)))
        move(parts[-1], at=(1.2 + 0.35 * k, fy + 1.15 + 0.12 * (k % 2), 0))
    # козлы с доской
    kx, ky = 1.7, fy + 1.45
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(beam((kx + sx * 0.5, ky + sy * 0.28, 0), (kx + sx * 0.42, ky + sy * 0.06, 0.62), 0.06, 0.06, col=DK))
    parts.append(plank((1.2, 0.14, 0.1), at=(kx, ky, 0.64), col=P.wood, bevel=0.015))
    parts.append(plank((1.55, 0.32, 0.06), at=(kx + 0.05, ky + 0.02, 0.72), col=mix(P.wood_light, P.thatch, 0.3), bevel=0.012, rot=(0, 0, 14)))
    parts.append(slab((0.04, 0.3, 0.05), at=(kx - 0.3, ky - 0.02, 0.78), rot=(0, 0, 50), col=P.wood_dark))
    parts.append(slab((0.12, 0.09, 0.09), at=(kx - 0.42, ky - 0.11, 0.8), rot=(0, 0, 50), col=LT))
    return fit_plot(join(parts, "workshop"))


def iron_plate(size, at, rot=(0, 0, 0)):
    return slab(size, at=at, rot=rot, col=mix(P.iron, P.black, 0.1), mat=METAL())


# ---------- лазарет ----------

def herb_bed(x0, x1, y0, y1, seed=0):
    R = random.Random(seed)
    parts = []
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    soil = slab((x1 - x0 - 0.1, y1 - y0 - 0.1, 0.16), at=(cx, cy, 0), col=mix(P.dirt, P.black, 0.35), base=True)
    parts.append(soil)
    for y in (y0, y1):
        parts.append(shade(plank((x1 - x0 + 0.1, 0.08, 0.24), at=(cx, y, 0), col=R.choice(WOODS), base=True, bevel=0.015), 0.06, R))
    for x in (x0, x1):
        parts.append(shade(plank((0.08, y1 - y0, 0.24), at=(x, cy, 0), col=R.choice(WOODS), base=True, bevel=0.015), 0.06, R))
    acc = Acc()
    greens = [P.leaf, P.leaf_light, mix(P.leaf, P.pine, 0.5), mix(P.leaf_light, P.thatch, 0.3)]
    blooms = [P.white, "#b77bd6", P.gold, "#e06a8a"]
    rows = 3
    for r in range(rows):
        y = lerp(y0 + 0.25, y1 - 0.25, r / (rows - 1))
        n = 5
        for i in range(n):
            x = lerp(x0 + 0.25, x1 - 0.25, i / (n - 1)) + R.uniform(-0.05, 0.05)
            g = greens[r % len(greens)]
            h = R.uniform(0.22, 0.34)
            for k in range(3):
                a = math.tau * k / 3 + R.uniform(0, 1)
                b = Vector((x, y, 0.15))
                tip = b + Vector((math.cos(a) * 0.14, math.sin(a) * 0.14, h))
                s = Vector((-math.sin(a), math.cos(a), 0)) * 0.07
                acc.add([b - s * 0.5, b + s * 0.5, b + (tip - b) * 0.6 + s, tip, b + (tip - b) * 0.6 - s], [(0, 1, 2, 3, 4)], mix(g, P.leaf_dark, R.uniform(0, 0.4)))
            c = Vector((x, y, 0.15 + h + 0.03))
            col = blooms[r % len(blooms)]
            v = [c + Vector(dd) * 0.06 for dd in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))]
            acc.add(v, [(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)], col)
    parts.append(acc.build("herbs", smooth=0, recalc=True))
    return parts


def cross_sign(at, face="+y", s=0.5, round_=True):
    """Белый щит с зелёным крестом лицом к +Y."""
    green = mix(C.roof_green, P.leaf, 0.3)
    parts = [cyl(s / 2, 0.05, col=P.cloth_white, seg=10, rot=(90, 0, 0)) if round_ else slab((s, 0.05, s), col=P.cloth_white),
             slab((s * 0.2, 0.07, s * 0.62), at=(0, 0.0, 0), col=green), slab((s * 0.62, 0.07, s * 0.2), at=(0, 0.0, 0), col=green)]
    if round_:
        parts.append(ring(s / 2, 0.03, rot=(90, 0, 0), h=0.07, col=DK, seg=10))
    return place(parts, at, face)


@model("infirmary", 6000)
def infirmary():
    R = random.Random(303)
    green = C.roof_green
    parts, hs = house(4.5, 3.25, 2.25, 1.6, green, wall_col=C.plaster_white, seed=13, rows=6, cols=9, posts=(-0.2,), frame=mix(P.wood, P.wood_dark, 0.35), vary=0.13, over=0.34)
    off = (0.0, -1.05, 0)
    for o in parts:
        move(o, at=off)
    hx, hy, z0, z1 = hs["hx"], hs["hy"], hs["z0"], hs["z1"]
    fy = off[1] + hy
    shut = mix(C.roof_green, P.leaf_dark, 0.3)
    dx = -0.95
    parts += place(door(0.95, 1.8, col=mix(P.wood_light, P.thatch, 0.2), seed=7), (dx, fy + 0.02, z0 - 0.05), "+y")
    parts += place(window(0.6, 0.7, shutters=shut, lit=True, name="inf_win"), (1.05, fy + 0.03, z0 + 1.2), "+y")
    parts += place(window(0.6, 0.7, shutters=shut), (-hx - 0.03, off[1], z0 + 1.2), "-x")
    parts += place(window(0.6, 0.7, shutters=shut), (hx + 0.03, off[1], z0 + 1.2), "+x")
    parts += place(window(0.6, 0.7, shutters=shut), (0.6, off[1] - hy - 0.03, z0 + 1.2), "-y")
    parts += place(window(0.45, 0.45), (-hx - 0.03, off[1], z1 + 0.5), "-x")
    # крыльцо с двускатным козырьком
    pz, py1 = 2.45, fy + 1.15
    porch = gable_roof(1.3, 1.75, pz, 0.55, col=green, rows=3, cols=3, thick=0.06, seed=31, vary=0.13)
    for o in porch:
        move(o, rot=(0, 0, 90))
        move(o, at=(dx, fy + 0.55, 0))
    parts += porch
    for sx in (-1, 1):
        parts.append(plank((0.13, 0.13, pz + 0.1), at=(dx + sx * 0.72, py1 - 0.12, 0), col=DK, base=True, bevel=0.02))
        parts.append(beam((dx + sx * 0.72, py1 - 0.12, pz + 0.02), (dx + sx * 0.72, fy, pz + 0.02), 0.09, 0.1, col=DK))
        parts.append(beam((dx + sx * 0.72, py1 - 0.12, pz - 0.45), (dx + sx * 0.4, py1 - 0.12, pz + 0.0), 0.07, 0.07, col=LT, up=(0, 1, 0)))
    parts.append(beam((dx - 0.8, py1 - 0.12, pz + 0.04), (dx + 0.8, py1 - 0.12, pz + 0.04), 0.1, 0.12, col=DK))
    g = raw([(dx - 0.78, py1 - 0.1, pz + 0.08), (dx + 0.78, py1 - 0.1, pz + 0.08), (dx, py1 - 0.1, pz + 0.56)], [(0, 1, 2)], col=C.plaster_white, smooth=0, recalc=False)
    parts.append(g)
    parts += cross_sign((dx, py1 - 0.06, pz + 0.26), s=0.36)
    parts.append(block((1.7, 1.0, 0.18), at=(dx, fy + 0.6, 0), col=P.stone_light, seed=3, bevel=0.04))
    parts.append(block((1.3, 0.4, 0.09), at=(dx, fy + 1.25, 0), col=P.stone, seed=4, bevel=0.03))
    parts.append(lantern((dx + 0.72, py1 + 0.0, pz - 0.28), s=0.17, name="inf_lantern"))
    parts.append(beam((dx + 0.72, py1 - 0.1, pz - 0.25), (dx + 0.72, py1 + 0.03, pz - 0.25), 0.03, 0.03, col=P.iron, mat=METAL()))
    # знамя с бело-зелёным знаком у стены
    bx = 2.05
    parts.append(beam((bx, fy + 0.02, z1 - 0.25), (bx, fy + 0.62, z1 - 0.2), 0.05, 0.05, col=P.iron, mat=METAL()))
    cloth = raw([(bx, fy + 0.1, z1 - 0.26), (bx, fy + 0.6, z1 - 0.24), (bx + 0.03, fy + 0.6, z1 - 1.3), (bx + 0.04, fy + 0.35, z1 - 1.12), (bx + 0.03, fy + 0.1, z1 - 1.32)],
                [(0, 1, 2, 3, 4)], col=P.cloth_white, smooth=0, recalc=False)
    parts.append(cloth)
    gcol = mix(C.roof_green, P.leaf, 0.3)
    parts.append(slab((0.06, 0.1, 0.38), at=(bx + 0.015, fy + 0.35, z1 - 0.72), col=gcol))
    parts.append(slab((0.06, 0.34, 0.1), at=(bx + 0.015, fy + 0.35, z1 - 0.68), col=gcol))
    parts.append(slab((0.05, 0.5, 0.06), at=(bx + 0.012, fy + 0.35, z1 - 0.3), col=gcol))
    # грядка с травами и скамья
    parts += herb_bed(0.25, 2.65, fy + 0.75, fy + 2.05, seed=5)
    parts.append(plank((1.0, 0.3, 0.06), at=(-2.2, fy + 0.4, 0.42), col=P.wood, bevel=0.015))
    for sx in (-1, 1):
        parts.append(slab((0.07, 0.26, 0.42), at=(-2.2 + sx * 0.38, fy + 0.4, 0), col=DK, base=True))
    parts.append(barrel(0.24, 0.6, at=(-2.35, fy + 1.1, 0), seed=6, col=mix(P.wood, P.wood_light, 0.3)))
    # труба и флажок
    parts += chimney(1.45, off[1] - 0.45, hs["ridge"] - 0.75, hs["ridge"] + 0.55, s=0.6, seed=8, course=0.42)
    parts += pennant(-hx + 0.25, off[1], hs["ridge"] + 0.02, h=1.0, col=P.cloth_white, mark=gcol, yaw=math.radians(-20))
    return fit_plot(join(parts, "infirmary"))


# ---------- склад ----------

@model("storehouse", 6000)
def storehouse():
    R = random.Random(304)
    wall = mix(P.wood, P.wood_light, 0.35)
    parts, hs = house(4.9, 3.4, 1.65, 2.05, P.thatch, wall_col=wall, seed=14, rows=4, cols=16, posts=(), frame=DK, thick=0.16, ragged=0.38, vary=0.1,
                      over=0.3, over_x=0.26, rail=False, braces=False, gable_col=mix(wall, P.wood_dark, 0.2), ridge_col=mix(P.thatch, P.wood, 0.35))
    off = (0.0, -0.95, 0)
    for o in parts:
        move(o, at=off)
    hx, hy, z0, z1 = hs["hx"], hs["hy"], hs["z0"], hs["z1"]
    fy = off[1] + hy
    # дощатая обшивка: нащельники по стенам
    for sy in (-1, 1):
        for i in range(7):
            x = -hx + 0.3 + (2 * hx - 0.6) * i / 6
            if sy > 0 and abs(x) < 1.15:
                continue
            parts.append(shade(slab((0.07, 0.05, z1 - z0 - 0.3), at=(x, off[1] + sy * (hy + 0.02), z0 + 0.15), col=mix(wall, P.wood_dark, 0.35), base=True), 0.1, R))
    for sx in (-1, 1):
        for i in range(4):
            y = off[1] - hy + 0.3 + (2 * hy - 0.6) * i / 3
            parts.append(shade(slab((0.05, 0.07, z1 - z0 - 0.3), at=(sx * (hx + 0.02), y, z0 + 0.15), col=mix(wall, P.wood_dark, 0.35), base=True), 0.1, R))
    # толстый соломенный конёк и прижимные жерди
    ridge = hs["ridge"]
    rc = lathe([(0.1, -2.72), (0.2, -2.58), (0.21, 0.0), (0.2, 2.58), (0.1, 2.72)], col=mix(P.thatch, P.wood, 0.3), seg=8, smooth=50)
    jitter(rc, 0.03, seed=3, freq=2.0)
    shade_faces(rc, 0.08, 4)
    move(rc, rot=(0, 90, 0))
    move(rc, at=(0, off[1], ridge + 0.1))
    parts.append(rc)
    for x in (-2.1, -1.05, 0.0, 1.05, 2.1):
        for sy in (-1, 1):
            parts.append(beam((x, off[1] + sy * 0.5, ridge - 0.28), (x, off[1] - sy * 0.22, ridge + 0.5), 0.05, 0.05, col=DK))
    # широкие ворота, одна створка приоткрыта
    parts += place(door(2.0, 1.55, col=mix(P.wood, P.wood_dark, 0.2), double=True, seed=9, ajar=38), (0, fy + 0.03, z0 - 0.1), "+y")
    parts.append(block((2.6, 0.6, 0.12), at=(0, fy + 0.4, 0), col=P.stone_light, seed=3, bevel=0.04))
    # люк на фронтоне и балка с блоком
    parts += place(door(0.7, 0.8, col=mix(P.wood, P.wood_dark, 0.3), seed=10), (hx + 0.02, off[1], z1 + 0.1), "+x")
    parts.append(beam((hx - 0.1, off[1], z1 + 1.25), (hx + 0.58, off[1], z1 + 1.25), 0.12, 0.12, col=DK))
    parts.append(rope([(hx + 0.42, off[1], z1 + 1.2), (hx + 0.42, off[1], z1 + 0.35)], r=0.02, seg=4))
    parts.append(sack(0.19, 0.42, at=(hx + 0.42, off[1], z1 - 0.05), seed=2, seg=7))
    # --- припасы у ворот ---
    parts.append(barrel(0.3, 0.8, at=(-1.75, fy + 0.5, 0), seed=1))
    parts.append(barrel(0.3, 0.8, at=(-2.25, fy + 0.85, 0), seed=2, col=mix(P.wood, P.wood_dark, 0.25)))
    parts.append(barrel(0.28, 0.75, at=(-1.9, fy + 1.2, 0), seed=3, col=mix(P.wood, P.wood_light, 0.3)))
    b = barrel(0.26, 0.7, seed=4)
    move(b, rot=(90, 0, 25))
    move(b, at=(-2.05, fy + 0.95, 1.06))
    parts.append(b)
    parts.append(crate(0.75, at=(1.8, fy + 0.5, 0), rot=(0, 0, 6), seed=1))
    parts.append(crate(0.62, at=(2.1, fy + 1.25, 0), rot=(0, 0, -12), seed=2, col=mix(P.wood_light, P.thatch, 0.3)))
    parts.append(crate(0.55, at=(1.85, fy + 0.52, 0.75), rot=(0, 0, 28), seed=3, col=mix(P.wood_light, P.wood, 0.3)))
    sk = [(0.6, fy + 1.25, 0, (0, 0, 0), 0), (1.05, fy + 1.5, 0, (0, 0, 40), 1), (0.25, fy + 1.65, 0, (0, 0, 80), 2)]
    tones = [mix(P.thatch, P.leather, 0.45), mix(P.thatch, P.cloth_white, 0.35), mix(P.thatch, P.leather, 0.25)]
    for x, y, z, rot, k in sk:
        parts.append(sack(0.27, 0.58, at=(x, y, z), rot=rot, seed=k, col=tones[k % 3], seg=7))
    s = sack(0.25, 0.6, seed=7, col=tones[1], seg=7)
    move(s, rot=(78, 0, 60))
    move(s, at=(0.9, fy + 1.3, 0.72))
    parts.append(s)
    s = sack(0.25, 0.6, seed=8, col=tones[0], seg=7)
    move(s, rot=(84, 0, -30))
    move(s, at=(-0.55, fy + 1.5, 0.24))
    parts.append(s)
    return fit_plot(join(parts, "storehouse"))


# ---------- водяная мельница ----------

@model("mill", 9000)
def mill():
	"""Мельница на сваях над рекой: каменный низ, деревянный верх, колесо на передней
	стене (+Y, к воде). Дом — объект house, колесо — wheel с опорой на оси: игра крутит
	его сама. Корень — пустой mill, ноль на уровне пола; сваи уходят ниже нуля."""
	w, d = 4.6, 3.4
	hx, hy = w / 2, d / 2
	daub = mix(C.plaster, P.dirt, 0.42)
	turf = mix(P.thatch, P.moss, 0.25)
	house = stone_ring(-hx, hx, -hy, hy, 1.5, mix(P.stone, P.dirt, 0.25), seed=61, depth=0.3)
	body = slab((w - 0.2, d - 0.2, 1.35), at=(0, 0, 1.5), col=daub, base=True)
	paint_grad(body, mix(daub, P.dirt, 0.35), daub)
	house.append(body)
	for sx in (-1, 1):
		for sy in (-1, 1):
			house.append(slab((0.13, 0.13, 1.35), at=(sx * (hx - 0.17), sy * (hy - 0.17), 1.5), col=DK, base=True))
	for sy in (-1, 1):
		house.append(slab((w - 0.3, 0.05, 0.08), at=(0, sy * (hy - 0.09), 1.62), col=DK))
		house.append(slab((w - 0.3, 0.05, 0.08), at=(0, sy * (hy - 0.09), 2.74), col=DK))
	house += gable_roof(w + 1.0, d + 1.0, 2.85, 1.35, col=turf, rows=4, cols=6, thick=0.12, seed=67, vary=0.1, ragged=0.16)
	# дверь со стороны берега (−Y) с крыльцом на столбиках
	house += place(door(0.8, 1.4, col=mix(P.wood, P.wood_dark, 0.25), seed=14), (-0.9, -hy - 0.02, 0.0), "-y")
	house.append(slab((1.6, 0.8, 0.1), at=(-0.9, -hy - 0.4, -0.06), col=mix(P.wood, P.wood_dark, 0.2), base=True))
	for px in (-1.55, -0.25):
		house.append(log((px, -hy - 0.7, -1.3), (px, -hy - 0.7, 0.0), 0.06, col=DK, seg=6))
	house.append(slab((1.0, 0.4, 0.07), at=(-0.9, -hy - 1.0, -0.5), col=P.wood, base=True))
	# окно под крышей со стороны воды
	house += place(window(0.55, 0.6, shutters=DK), (-1.1, hy + 0.02, 2.1), "+y")
	# сваи: дом стоит над водой
	for px in (-1.9, 0.0, 1.9):
		for py in (-1.3, 1.3):
			house.append(log((px, py, -1.8), (px, py, 0.06), 0.09, col=mix(DK, P.black, 0.3), seg=6))
	house = join(house, "house")

	# колесо: ось вдоль Y на передней стене, за углом — с юга (от камеры) виден
	# большой кусок обода, лопасти черпают воду снизу; дерево светлое: сторона теневая
	C0 = Vector((2.6, hy + 0.65, 0.25))
	r_out = 1.9
	rim_col = mix(P.wood, P.wood_light, 0.45)
	wheel = []
	for py in (C0.y - 0.28, C0.y + 0.28):
		ring = lathe([(r_out - 0.18, -0.05), (r_out, -0.05), (r_out, 0.05), (r_out - 0.18, 0.05), (r_out - 0.18, -0.05)],
		             col=rim_col, seg=14, cap=False, smooth=40)
		move(ring, rot=(90, 0, 0))
		move(ring, at=(C0.x, py, C0.z))
		wheel.append(ring)
	for i in range(8):
		a = math.tau * i / 8
		dx, dz = math.cos(a), math.sin(a)
		wheel.append(log((C0.x + dx * 0.12, C0.y, C0.z + dz * 0.12), (C0.x + dx * (r_out - 0.1), C0.y, C0.z + dz * (r_out - 0.1)), 0.05, col=rim_col, seg=5))
		pad = plank((0.36, 0.62, 0.05), col=mix(P.wood_light, P.thatch, 0.3), bevel=0.01)
		move(pad, rot=(0, -math.degrees(a), 0))
		move(pad, at=(C0.x + dx * (r_out - 0.12), C0.y, C0.z + dz * (r_out - 0.12)))
		wheel.append(pad)
	wheel.append(cyl(0.15, 0.8, at=C0, rot=(90, 0, 0), col=mix(P.wood_dark, P.black, 0.3), seg=10))
	wheel = join(wheel, "wheel")
	pivot(wheel, C0)
	# ось и подкос в стену дома — к дому, не к колесу: крутить их не надо
	house2 = [
		log((C0.x, hy - 0.1, C0.z), (C0.x, C0.y + 0.2, C0.z), 0.075, col=DK, seg=8),
		log((C0.x, hy - 0.05, -0.8), (C0.x, C0.y + 0.1, C0.z - 0.1), 0.055, col=DK, seg=6),
	]
	for o in house2:
		o.parent = house
	root = empty("mill")
	house.parent = root
	wheel.parent = root
	return root


# ---------- стройплощадка ----------

@model("build_site", 6000)
def build_site():
    R = random.Random(305)
    parts = []
    A = 2.72
    H = 3.7
    pole = mix(P.wood_light, P.wood, 0.4)
    posts = [(-A, -A), (0, -A), (A, -A), (-A, 0), (A, 0), (-A, A), (0, A), (A, A)]
    for i, (x, y) in enumerate(posts):
        h = H + R.uniform(-0.25, 0.3)
        lean = (R.uniform(-0.04, 0.04), R.uniform(-0.04, 0.04))
        p = log((x, y, 0), (x + lean[0], y + lean[1], h), 0.085, col=R.choice((pole, P.wood, DK)), seg=6, r2=0.07, end=C.cut)
        parts.append(p)
    # горизонтальные жерди в два яруса
    for z in (1.55, 3.05):
        for (xa, ya, xb, yb) in ((-A, -A, A, -A), (-A, A, A, A), (-A, -A, -A, A), (A, -A, A, A)):
            if z < 2 and ya == A and yb == A:
                # спереди внизу оставляем проход
                parts.append(log((xa - 0.2, ya + 0.09, z), (-0.0 + 0.15, yb + 0.09, z + 0.03), 0.055, col=R.choice(WOODS), seg=5, end=C.cut))
                continue
            dx, dy = (0, 0.09) if ya == yb else (0.09, 0)
            sgn = 1 if (ya + xa) > 0 or (ya == yb and ya > 0) else -1
            parts.append(log((xa - (0.2 if ya == yb else 0) + dx * sgn, ya - (0.2 if xa == xb else 0) + dy * sgn, z + R.uniform(-0.04, 0.04)),
                             (xb + (0.2 if ya == yb else 0) + dx * sgn, yb + (0.2 if xa == xb else 0) + dy * sgn, z + R.uniform(-0.04, 0.04)), 0.055, col=R.choice(WOODS), seg=5, end=C.cut))
    # раскосы
    parts.append(log((-A, -A - 0.1, 0.1), (0, -A - 0.1, 1.55), 0.045, col=LT, seg=5))
    parts.append(log((A, -A - 0.1, 0.1), (0, -A - 0.1, 1.55), 0.045, col=LT, seg=5))
    parts.append(log((-A - 0.1, -A, 1.6), (-A - 0.1, 0, 3.0), 0.045, col=LT, seg=5))
    parts.append(log((A + 0.1, 0, 0.1), (A + 0.1, A, 1.55), 0.045, col=LT, seg=5))
    parts.append(log((A + 0.1, -A, 1.6), (A + 0.1, 0, 3.0), 0.045, col=LT, seg=5))
    # верёвочные вязки на узлах
    for (x, y) in posts:
        for z in (1.55, 3.05):
            if z < 2 and y == A and x > 0.1:
                continue
            parts.append(coil((x, y, z - 0.07), (x, y, z + 0.07), 0.085, turns=2, col=P.rope, seg=6, thick=0.02))
    # настилы
    def deck(x0, x1, y0, y1, z, along_x=True, n=3):
        for i in range(n):
            if along_x:
                wy = (y1 - y0) / n
                ob = plank((x1 - x0 + R.uniform(-0.1, 0.2), wy - 0.03, 0.06), at=((x0 + x1) / 2 + R.uniform(-0.1, 0.1), y0 + wy * (i + 0.5), z), col=R.choice(WOODS), bevel=0.012, rot=(0, 0, R.uniform(-1.5, 1.5)))
            else:
                wx = (x1 - x0) / n
                ob = plank((wx - 0.03, y1 - y0 + R.uniform(-0.1, 0.2), 0.06), at=(x0 + wx * (i + 0.5), (y0 + y1) / 2 + R.uniform(-0.1, 0.1), z), col=R.choice(WOODS), bevel=0.012, rot=(0, 0, R.uniform(-1.5, 1.5)))
            parts.append(shade(ob, 0.06, R))

    # поперечины под настил и сами доски
    for x in (-A, -A / 2, 0, A / 2, A):
        parts.append(log((x, -A - 0.15, 1.62), (x, -A + 0.95, 1.62), 0.045, col=DK, seg=5))
    parts.append(log((-A - 0.2, -A + 0.85, 1.55), (A + 0.2, -A + 0.85, 1.55), 0.055, col=P.wood, seg=5, end=C.cut))
    deck(-A - 0.1, A + 0.1, -A - 0.1, -A + 0.9, 1.7, True, 3)
    for y in (-A + 0.9, -0.9, 0.0):
        parts.append(log((-A - 0.15, y, 3.12), (-A + 0.95, y, 3.12), 0.045, col=DK, seg=5))
    parts.append(log((-A + 0.85, -A - 0.2, 3.05), (-A + 0.85, 0.2, 3.05), 0.055, col=P.wood, seg=5, end=C.cut))
    deck(-A - 0.1, -A + 0.9, -A + 0.2, 0.1, 3.2, False, 3)
    # начатая кладка: два ряда по задней и левой сторонам
    k = 0
    for c, (xe, ye) in enumerate(((1.6, 0.3), (0.2, -0.9))):
        x = -2.3
        while x < xe:
            ln = R.uniform(0.6, 0.95)
            parts.append(block((ln - 0.02, 0.5, 0.42), at=(x + ln / 2, -2.2, c * 0.43), col=mix(P.stone, R.choice((P.stone_light, P.stone_dark)), R.uniform(0, 0.4)), seed=600 + k, bevel=0.045, jit=0.018))
            x += ln
            k += 1
        y = -1.9
        while y < ye:
            ln = R.uniform(0.6, 0.95)
            parts.append(block((0.5, ln - 0.02, 0.42), at=(-2.2, y + ln / 2, c * 0.43), col=mix(P.stone, R.choice((P.stone_light, P.stone_dark)), R.uniform(0, 0.4)), seed=600 + k, bevel=0.045, jit=0.018))
            y += ln
            k += 1
    # штабель камня
    sx0, sy0 = 1.55, 1.35
    for lvl, n in enumerate((3, 2, 1)):
        for i in range(n):
            for j in range(2 if lvl < 2 else 1):
                parts.append(block((0.5, 0.42, 0.34), at=(sx0 + 0.52 * i + 0.26 * lvl + R.uniform(-0.02, 0.02), sy0 + 0.45 * j + 0.2 * (lvl == 2), 0.35 * lvl), rot=(0, 0, R.uniform(-5, 5)),
                                   col=mix(P.stone_light, R.choice((P.stone, C.fresh)), R.uniform(0, 0.6)), seed=700 + lvl * 10 + i * 2 + j, bevel=0.04, jit=0.015))
    # брёвна и доски
    for lvl, n in enumerate((3, 2)):
        for i in range(n):
            y = 1.35 + 0.3 * i + 0.15 * lvl
            parts.append(log((-2.35 + R.uniform(-0.1, 0.1), y, 0.14 + 0.26 * lvl), (-0.6 + R.uniform(-0.1, 0.1), y + R.uniform(-0.04, 0.04), 0.14 + 0.26 * lvl), 0.14, col=R.choice((P.bark, mix(P.bark, P.wood, 0.4))), seg=7, r2=0.125, end=C.cut))
    for i in range(3):
        parts.append(shade(plank((0.3, 2.2, 0.05), at=(0.45 + 0.06 * i, 1.7 - 0.05 * i, 0.03 + 0.055 * i), col=R.choice(WOODS), rot=(0, 0, 8 - 5 * i), bevel=0.012), 0.06, R))
    # куча песка и корыто с раствором
    sand = lathe([(0.7, 0.0), (0.45, 0.25), (0.0, 0.42)], at=(0.8, -0.6, 0), col=mix(P.thatch, P.stone_light, 0.35), seg=9, smooth=50, cap=False)
    jitter(sand, 0.05, seed=2, freq=2.0)
    for v in sand.data.vertices:
        v.co.z = max(v.co.z, 0.0)
    paint_grad(sand, mix(P.thatch, P.dirt, 0.4), mix(P.thatch, P.white, 0.25))
    parts.append(sand)
    parts.append(beam((0.55, -0.45, 0.2), (1.1, -0.2, 0.75), 0.04, 0.04, col=P.wood_light))
    parts.append(slab((0.2, 0.03, 0.24), at=(0.5, -0.47, 0.12), rot=(-25, 0, 25), col=P.iron, mat=METAL()))
    # лестница к настилу
    lx = 1.3
    for sx in (-1, 1):
        parts.append(beam((lx + sx * 0.25, -A + 1.9, 0), (lx + sx * 0.25, -A + 0.95, 2.25), 0.06, 0.08, col=P.wood))
    for i in range(6):
        t = (i + 0.7) / 7
        parts.append(slab((0.5, 0.045, 0.045), at=(lx, lerp(-A + 1.9, -A + 0.95, t), 2.25 * t), col=R.choice(WOODS)))
    # ведро на настиле и молот
    parts.append(lathe([(0.11, 0.0), (0.15, 0.26)], at=(-1.2, -A + 0.4, 1.73), col=P.wood, seg=7, smooth=30))
    parts.append(ring(0.135, 0.012, at=(-1.2, -A + 0.4, 1.9), h=0.03, col=P.iron, seg=7, mat=METAL()))
    parts.append(block((0.45, 0.36, 0.3), at=(0.3, -A + 0.42, 1.73), col=P.stone_light, seed=801, bevel=0.04, rot=(0, 0, 12)))
    parts.append(block((0.42, 0.34, 0.28), at=(-A + 0.42, -1.0, 3.23), col=C.fresh, seed=802, bevel=0.04, rot=(0, 0, -20)))
    return fit_plot(join(parts, "build_site"))


# ---------- казармы и хижина ----------

def castle_shield(s=0.52, kite=True):
	"""Щит в цветах замка, лицом к +Y, центр в нуле. kite — миндаль, иначе круг."""
	blue, gold = P.cloth_blue, P.gold
	if not kite:
		return [
			cyl(s * 0.5, 0.04, rot=(90, 0, 0), col=gold, seg=10, mat=METAL()),
			cyl(s * 0.4, 0.045, at=(0, 0.016, 0), rot=(90, 0, 0), col=blue, seg=10),
			slab((s * 0.11, 0.02, s * 0.48), at=(0, 0.04, 0), col=gold, mat=METAL()),
			slab((s * 0.48, 0.02, s * 0.11), at=(0, 0.04, 0), col=gold, mat=METAL()),
			sphere(s * 0.07, at=(0, 0.05, 0), col=gold, seg=6, mat=METAL()),
		]
	outline = [(-0.42, 0.4), (0.42, 0.4), (0.48, 0.02), (0.16, -0.28), (0.0, -0.56), (-0.16, -0.28), (-0.48, 0.02)]
	n = len(outline)

	def volume(y0, y1, sc, col, mat=None):
		verts = [(x * s * sc, y0, z * s * sc) for x, z in outline] + [(x * s * sc, y1, z * s * sc) for x, z in outline]
		faces = [(0, i + 1, i) for i in range(1, n - 1)]
		faces += [(n, n + i, n + i + 1) for i in range(1, n - 1)]
		for i in range(n):
			j = (i + 1) % n
			faces.append((i, j, n + j, n + i))
		return raw(verts, faces, col=col, smooth=0, mat=mat, name="shield")

	return [
		volume(-0.02, 0.012, 1.08, gold, METAL()),
		volume(0.01, 0.046, 0.9, blue),
		slab((s * 0.12, 0.02, s * 0.5), at=(0, 0.055, -0.04), col=gold, mat=METAL()),
		slab((s * 0.4, 0.02, s * 0.12), at=(0, 0.055, 0.04), col=gold, mat=METAL()),
	]


def hung_sword():
	"""Меч клинком вниз: гарда в нуле, остриё около z=-0.72, навершие торчит вверх."""
	blade = mix(P.steel, P.white, 0.25)
	return [
		slab((0.05, 0.012, 0.56), at=(0, 0, -0.34), col=blade, mat=METAL()),
		slab((0.016, 0.01, 0.14), at=(0, 0, -0.66), col=blade, mat=METAL()),
		slab((0.18, 0.016, 0.032), at=(0, 0, -0.02), col=P.gold, mat=METAL()),
		slab((0.026, 0.026, 0.13), at=(0, 0, 0.07), col=P.leather_dark),
		sphere(0.03, at=(0, 0, 0.16), col=P.gold, seg=6, mat=METAL()),
	]


def sword_rack():
	"""Стойка у входа: мечи на перекладине и два круглых щита у столбов."""
	parts = []
	for sx in (-1, 1):
		parts.append(slab((0.08, 0.08, 1.25), at=(sx * 0.58, 0, 0), col=DK, base=True))
		parts.append(block((0.2, 0.16, 0.08), at=(sx * 0.58, 0, 0), col=P.stone_dark, seed=11 + sx, bevel=0.03))
	parts.append(slab((1.28, 0.06, 0.07), at=(0, 0, 1.18), col=DK))
	for i, x in enumerate((-0.36, -0.12, 0.12, 0.36)):
		for o in hung_sword():
			move(o, at=(x, 0.05, 1.16), rot=(10, 0, -8 + i * 5))
			parts.append(o)
	for sx in (-1, 1):
		for o in castle_shield(0.5, kite=False):
			move(o, at=(sx * 0.78, 0.3, 0.2), rot=(48, 0, 0))
			parts.append(o)
	return parts


def training_dummy():
	"""Столб-чучело: крестовина, соломенная голова, щит замка на груди."""
	straw = mix(P.thatch, P.leather, 0.25)
	parts = [
		log((0, 0, 0), (0, 0, 0.16), 0.16, col=P.bark, seg=7, r2=0.14, end=C.cut),
		log((0, 0, 0.14), (0, 0, 1.18), 0.065, col=mix(P.wood, P.bark, 0.4), seg=6, r2=0.055),
		log((-0.4, 0, 0.96), (0.4, 0, 0.96), 0.04, col=P.wood, seg=5),
		lathe([(0.11, 0.42), (0.16, 0.72), (0.12, 1.02)], col=straw, seg=7, smooth=20),
		sphere(0.14, at=(0, 0, 1.3), col=straw, seg=8, scale=(1, 0.82, 1.05)),
		ring(0.15, 0.012, at=(0, 0, 0.58), h=0.028, col=P.rope, seg=7),
		ring(0.145, 0.012, at=(0, 0, 0.9), h=0.028, col=P.rope, seg=7),
	]
	for o in castle_shield(0.34, kite=False):
		move(o, at=(0, 0.2, 0.72))
		parts.append(o)
	return parts


def bow_curve():
	"""Лук в плоскости XZ, дуга к +X: силуэт открыт фасаду, а сверху видна ширина дуги."""
	pts = []
	for i in range(7):
		t = i / 6
		pts.append((math.sin(math.pi * t) * 0.4, 0.0, (t - 0.5) * 0.92))
	return [
		tube(pts, 0.018, col=mix(P.wood_light, P.wood, 0.2), seg=5, smooth=30),
		beam((0.0, 0, -0.46), (0.0, 0, 0.46), 0.009, 0.009, col=mix(P.rope, P.white, 0.25)),
		slab((0.05, 0.02, 0.1), at=(0.18, 0, 0), col=P.leather_dark),
	]


def bow_rack():
	"""Стойка с тремя луками в ряд, без нахлёста."""
	parts = []
	for sx in (-1, 1):
		parts.append(slab((0.07, 0.07, 1.08), at=(sx * 0.78, 0, 0), col=DK, base=True))
	parts.append(slab((1.7, 0.06, 0.06), at=(0, 0.02, 1.0), col=DK))
	parts.append(slab((1.45, 0.12, 0.04), at=(0, 0.02, 0.02), col=DK))
	for x in (-0.5, 0.0, 0.5):
		for o in bow_curve():
			move(o, at=(x, 0.0, 0.48))
			parts.append(o)
	return parts


def arrow_barrel():
	"""Бочка, из которой торчат стрелы с синим и белым оперением."""
	parts = [barrel(0.26, 0.56, seed=12, col=mix(P.wood, P.wood_dark, 0.2), seg=10)]
	for i in range(8):
		a = math.tau * i / 8
		x, y = math.cos(a) * 0.06, math.sin(a) * 0.06
		tilt = 7 if i % 2 == 0 else -6
		parts.append(cyl(0.007, 0.64, at=(x, y, 0.6), rot=(tilt, 0, math.degrees(a)), col=P.wood_light, seg=4))
		col = P.cloth_blue if i % 2 == 0 else P.cloth_white
		parts.append(slab((0.03, 0.006, 0.07), at=(x, y, 0.9), col=col))
		parts.append(slab((0.006, 0.03, 0.07), at=(x, y, 0.9), col=col))
	return parts


def archery_target():
	"""Соломенная мишень на треноге. Круги наклонены кверху — так их видно сверху."""
	layers = [
		(0.5, 0.07, 0.0, mix(P.thatch, P.wood_light, 0.2)),
		(0.38, 0.02, 0.04, P.cloth_white),
		(0.26, 0.02, 0.055, P.cloth_red),
		(0.15, 0.02, 0.07, P.cloth_blue),
		(0.06, 0.015, 0.085, P.gold),
	]
	face = [cyl(r, h, at=(0, y, 0), rot=(90, 0, 0), col=col, seg=12) for r, h, y, col in layers]
	face.append(ring(0.48, 0.016, rot=(90, 0, 0), h=0.04, col=P.rope, seg=12))
	for o in face:
		move(o, at=(0, 0.02, 1.15), rot=(52, 0, 0))
	hub = Vector((0, -0.18, 1.0))
	for a in (0.3, 2.4, 4.4):
		foot = Vector((math.cos(a) * 0.78, math.sin(a) * 0.62, 0.02))
		face.append(beam(foot, hub, 0.042, 0.042, col=mix(P.wood, P.wood_dark, 0.3)))
	face.append(sphere(0.055, at=hub, col=P.rope, seg=6))
	return face


def woodpile():
	"""Поленница между кольями: три ряда, торцы светлее коры."""
	R = random.Random(17)
	parts = []
	for y, h in ((-0.22, 0.7), (0.22, 0.52)):
		for x in (-0.42, 0.42):
			parts.append(log((x, y, 0), (x, y, h), 0.035, col=DK, seg=5))
	for lvl, n in enumerate((3, 2, 1)):
		for i in range(n):
			x = (i - (n - 1) / 2.0) * 0.18
			z = 0.075 + lvl * 0.145
			tone = R.choice((P.bark, mix(P.bark, P.wood, 0.45), mix(P.bark, P.wood_dark, 0.35)))
			parts.append(log((x, -0.32, z), (x, 0.32, z), 0.068, col=tone, seg=6, end=C.cut))
	return parts


def chop_block():
	"""Колода с топором, воткнутым в торец."""
	return [
		log((0, 0, 0), (0, 0, 0.4), 0.19, col=P.bark, seg=8, r2=0.16, end=C.cut),
		beam((0.0, 0.0, 0.34), (0.14, -0.1, 0.92), 0.032, 0.028, col=P.wood_light),
		slab((0.16, 0.022, 0.075), at=(0.01, 0.0, 0.36), rot=(22, 0, 18), col=P.iron, mat=METAL()),
		slab((0.05, 0.02, 0.09), at=(0.07, -0.02, 0.33), rot=(22, 0, 18), col=mix(P.iron, P.black, 0.25), mat=METAL()),
	]


def pick_tool():
	"""Кирка уже лёжа: древко вдоль Y, низ на земле, головка у дальнего конца."""
	return [
		slab((0.034, 0.9, 0.03), at=(0, 0.05, 0), col=P.wood, base=True),
		beam((-0.26, 0.5, 0.035), (0.26, 0.5, 0.035), 0.03, 0.02, col=P.iron, mat=METAL()),
		beam((-0.26, 0.5, 0.035), (-0.4, 0.62, 0.015), 0.018, 0.016, col=P.iron, mat=METAL()),
		beam((0.26, 0.5, 0.035), (0.38, 0.58, 0.015), 0.018, 0.016, col=P.iron, mat=METAL()),
	]


def barrow():
	"""Тачка: колесо спереди (−Y), ручки к +Y, в корыте камень."""
	parts = [wheel(0.2, 0.07, at=(0, -0.34, 0.2), col=P.wood, spokes=4, seg=8, iron=False)]
	for sx in (-1, 1):
		parts.append(beam((sx * 0.18, 0.28, 0.02), (sx * 0.14, -0.02, 0.3), 0.035, 0.035, col=DK))
		parts.append(beam((sx * 0.16, 0.22, 0.32), (sx * 0.2, 0.78, 0.5), 0.03, 0.03, col=P.wood_light))
		parts.append(slab((0.035, 0.56, 0.1), at=(sx * 0.22, 0.08, 0.36), col=P.wood, rot=(0, sx * 5, 0)))
	parts.append(slab((0.44, 0.56, 0.04), at=(0, 0.08, 0.3), col=mix(P.wood, P.wood_light, 0.25)))
	parts.append(slab((0.46, 0.04, 0.1), at=(0, -0.2, 0.36), col=P.wood))
	parts.append(slab((0.46, 0.04, 0.08), at=(0, 0.34, 0.34), col=mix(P.wood, P.wood_dark, 0.2)))
	parts.append(beam((0, -0.34, 0.2), (0, -0.12, 0.3), 0.04, 0.04, col=DK))
	parts.append(boulder(0.11, at=(-0.06, 0.02, 0.32), seed=21, sub=1, cuts=2, scale=(1.1, 0.85, 0.6), col=P.stone))
	parts.append(boulder(0.09, at=(0.1, 0.12, 0.32), seed=22, sub=1, cuts=2, scale=(0.9, 1.0, 0.55), col=P.stone_light))
	return parts


@model("barracks_sword", 6000)
def barracks_sword():
	"""Приземистый каменный дом с тёмной тёсовой крышей. Конёк вдоль X — низкий клин."""
	boards = mix(P.wood_dark, P.black, 0.28)
	stone = mix(P.stone, P.stone_dark, 0.28)
	parts, hs = house(4.25, 2.65, 1.58, 0.9, boards, wall_col=stone, foot_h=0.74, foot_col=mix(P.stone_dark, P.stone_shadow, 0.3),
		seed=21, rows=4, cols=5, posts=(), braces=False, rail=False, frame=mix(P.wood_dark, P.stone_shadow, 0.62),
		vary=0.08, ragged=0.04, thick=0.09, over=0.32, over_x=0.16, gable_col=mix(stone, P.stone_shadow, 0.25),
		ridge_col=mix(boards, P.black, 0.35))
	off = (0.0, -1.22, 0)
	for o in parts:
		move(o, at=off)
	hx, hy, z0 = hs["hx"], hs["hy"], hs["z0"]
	fy = off[1] + hy
	dx = -0.55
	parts += place(door(0.92, 1.52, col=mix(P.wood_dark, P.black, 0.15), seed=4), (dx, fy + 0.02, z0 - 0.06), "+y")
	parts.append(block((1.15, 0.46, 0.14), at=(dx, fy + 0.38, 0), col=P.stone, seed=6, bevel=0.04))
	parts += place(window(0.32, 0.62), (hx + 0.02, off[1] - 0.15, z0 + 0.85), "+x")
	parts += place(window(0.32, 0.55), (-hx - 0.02, off[1] + 0.25, z0 + 0.9), "-x")
	for sx in (-1, 1):
		parts.append(block((0.4, 0.48, 1.15), at=(sx * (hx - 0.08), fy + 0.1, 0), col=mix(stone, P.stone_shadow, 0.2), seed=30 + sx, bevel=0.04))
	# щиты вынесены перед свес: иначе сверху их закрывает крыша
	for x, z, s in ((-1.5, 1.5, 0.64), (0.52, 1.58, 0.58), (1.48, 1.42, 0.54)):
		parts.append(beam((x, fy + 0.04, z), (x, fy + 0.4, z), 0.045, 0.045, col=mix(P.wood_dark, P.black, 0.2)))
		for o in castle_shield(s, kite=True):
			move(o, at=(x, fy + 0.5, z), rot=(42, 0, 0))
			parts.append(o)
	for o in sword_rack():
		move(o, at=(1.2, 1.45, 0))
		parts.append(o)
	for o in training_dummy():
		move(o, at=(-1.3, 1.8, 0))
		parts.append(o)
	parts += pennant(1.05, off[1], hs["ridge"] + 0.02, h=0.95, col=P.cloth_blue, mark=P.gold, yaw=math.radians(16))
	return fit_plot(join(parts, "barracks_sword"))


@model("barracks_bow", 6000)
def barracks_bow():
	"""Деревянный дом на низком цоколе, выше казармы мечников. Конёк вдоль Y: фронтон смотрит на вход."""
	cedar = mix(P.thatch, P.roof_red, 0.42)
	timber = mix(P.wood_light, P.thatch, 0.22)
	parts, hs = house(3.1, 3.4, 2.5, 1.95, cedar, wall_col=timber, foot_h=0.4, foot_col=P.stone,
		seed=22, rows=7, cols=6, posts=(), braces=True, frame=DK, vary=0.12, ragged=0.06, thick=0.06,
		over=0.36, over_x=0.18, gable_col=mix(P.wood, P.wood_light, 0.3), ridge_col=mix(cedar, P.wood_dark, 0.35))
	for o in parts:
		move(o, rot=(0, 0, 90))
		move(o, at=(0, -1.18, 0))
	cyy = -1.18
	fy = cyy + hs["hx"]
	hw = hs["hy"]
	z0, z1, ridge = hs["z0"], hs["z1"], hs["ridge"]
	parts += place(door(1.02, 2.0, col=mix(P.wood, P.wood_light, 0.15), seed=6), (0, fy + 0.03, z0 - 0.06), "+y")
	parts.append(block((1.35, 0.42, 0.12), at=(0, fy + 0.32, 0), col=P.stone_light, seed=8, bevel=0.04))
	parts += place(window(0.48, 0.5, lit=True, name="bow_win"), (0, fy + 0.03, z1 + 0.48), "+y")
	parts += place(window(0.55, 0.7, shutters=mix(cedar, P.wood_dark, 0.35)), (-hw - 0.02, cyy + 0.35, z0 + 1.35), "-x")
	parts += place(window(0.55, 0.7, shutters=mix(cedar, P.wood_dark, 0.35)), (hw + 0.02, cyy - 0.45, z0 + 1.35), "+x")
	for o in bow_rack():
		move(o, at=(-1.15, 1.48, 0))
		parts.append(o)
	for o in arrow_barrel():
		move(o, at=(1.5, 1.28, 0))
		parts.append(o)
	for o in archery_target():
		move(o, at=(0.1, 1.95, 0))
		parts.append(o)
	# шест выше крутого ската, полотнище поперёк взгляда, а не ребром
	parts += pennant(0.15, cyy + 0.2, ridge + 0.02, h=1.35, col=P.cloth_blue, mark=P.gold, yaw=math.radians(20))
	return fit_plot(join(parts, "barracks_bow"))


@model("hut", 6000)
def hut():
	"""Низкая хижина под шатровой дерновой крышей. Без флага: самая скромная постройка двора."""
	w, d = 2.5, 2.2
	hx, hy = w / 2, d / 2
	foot, wall_h = 0.24, 1.1
	z0, z1 = foot, foot + wall_h
	daub = mix(C.plaster, P.dirt, 0.48)
	turf = mix(P.moss, P.thatch, 0.33)
	parts = stone_ring(-hx - 0.05, hx + 0.05, -hy - 0.05, hy + 0.05, foot, mix(P.stone, P.dirt, 0.4), seed=41, depth=0.24)
	body = slab((w, d, wall_h), at=(0, 0, z0), col=daub, base=True)
	paint_grad(body, mix(daub, P.dirt, 0.4), mix(daub, P.thatch, 0.12))
	parts.append(body)
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(slab((0.11, 0.11, wall_h), at=(sx * (hx - 0.06), sy * (hy - 0.06), z0), col=mix(P.bark, P.wood_dark, 0.35), base=True))
	for sy in (-1, 1):
		parts.append(slab((w - 0.1, 0.045, 0.07), at=(0, sy * (hy + 0.01), z0 + 0.28), col=mix(P.wood, P.bark, 0.45)))
		parts.append(slab((w - 0.1, 0.045, 0.07), at=(0, sy * (hy + 0.01), z1 - 0.1), col=mix(P.wood, P.bark, 0.35)))
	parts += hip_roof(w + 0.75, d + 0.65, z1 - 0.02, 0.9, col=turf, rows=3, cols=4, thick=0.13, seed=48, ridge=0.45, vary=0.12, ragged=0.2)
	off = (-0.35, -1.0, 0)
	for o in parts:
		move(o, at=off)
	fy = off[1] + hy
	parts += place(door(0.72, 1.02, col=mix(P.wood, P.wood_dark, 0.25), seed=9, ajar=14), (off[0] - 0.18, fy + 0.02, z0 - 0.04), "+y")
	parts.append(block((0.9, 0.36, 0.08), at=(off[0] - 0.18, fy + 0.28, 0), col=mix(P.stone, P.dirt, 0.3), seed=9, bevel=0.03))
	parts += place(window(0.36, 0.34), (off[0] + 0.62, fy + 0.02, z0 + 0.62), "+y")
	for o in woodpile():
		move(o, at=(1.95, -0.65, 0))
		parts.append(o)
	for o in chop_block():
		move(o, at=(1.4, 1.3, 0))
		parts.append(o)
	pick = join(pick_tool(), "pick")
	move(pick, at=(0.85, 2.05, 0), rot=(0, 0, 75))
	parts.append(pick)
	cart = join(barrow(), "barrow")
	move(cart, at=(-0.4, 1.7, 0), rot=(0, 0, -18))
	parts.append(cart)
	return fit_plot(join(parts, "hut"))


def musket():
	"""Мушкет: широкий приклад в нуле, толстый ствол вдоль Z. Сверху это клинья, а не волоски."""
	wood = mix(P.wood, P.wood_dark, 0.12)
	iron = mix(P.iron, P.steel, 0.28)
	return [
		slab((0.11, 0.06, 0.46), at=(0, 0, 0), col=wood, base=True),
		slab((0.065, 0.048, 0.14), at=(0.01, 0, 0.44), col=mix(wood, P.wood_light, 0.3), base=True),
		cyl(0.028, 0.42, at=(0, 0, 0.54), col=iron, seg=6, mat=METAL(), base=True),
		slab((0.06, 0.024, 0.07), at=(0, 0.042, 0.62), col=mix(P.iron, P.black, 0.15), mat=METAL()),
		cyl(0.038, 0.05, at=(0, 0, 0.92), col=mix(P.brass, P.gold, 0.45), seg=6, mat=METAL(), base=True),
	]


def musket_pyramid():
	"""Пять мушкетов конусом, сильнее развалены: сверху звезда из прикладов и стволов."""
	parts = []
	lean, radius = 40.0, 0.58
	for i in range(5):
		a = math.tau * i / 5 + 0.15
		axis = Vector((-math.sin(a), math.cos(a), 0.0))
		butt = Vector((math.cos(a) * radius, math.sin(a) * radius, 0.045))
		m = Matrix.Translation(butt) @ Matrix.Rotation(math.radians(-lean), 4, axis)
		for o in musket():
			o.data.transform(m)
			parts.append(o)
	parts.append(ring(0.2, 0.014, at=(0, 0, 0.46), h=0.03, col=P.rope, seg=8))
	return parts


def powder_shed():
	"""Навес из редких досок над тремя бочонками: щели оставляют круглые крышки видными сверху."""
	dark = mix(P.wood_dark, P.black, 0.35)
	parts = []
	for x, y in ((-0.62, -0.28), (0.62, -0.28), (-0.62, 0.46), (0.62, 0.46)):
		h = 1.12 if y < 0.0 else 0.9
		parts.append(slab((0.07, 0.07, h), at=(x, y, 0), col=DK, base=True))
		parts.append(block((0.16, 0.14, 0.07), at=(x, y, 0), col=P.stone_dark, seed=80 + int(x * 4 + y * 3), bevel=0.02, jit=0.008))
	parts.append(beam((-0.62, -0.28, 1.08), (0.62, -0.28, 1.08), 0.07, 0.07, col=DK))
	parts.append(beam((-0.62, 0.46, 0.86), (0.62, 0.46, 0.86), 0.07, 0.07, col=DK))
	parts.append(beam((-0.62, -0.28, 1.08), (-0.62, 0.46, 0.86), 0.06, 0.06, col=DK))
	parts.append(beam((0.62, -0.28, 1.08), (0.62, 0.46, 0.86), 0.06, 0.06, col=DK))
	for i in range(5):
		t = i / 4.0
		parts.append(slab((1.42, 0.09, 0.032), at=(0, lerp(-0.42, 0.6, t), lerp(1.14, 0.82, t)), col=dark if i % 2 == 0 else mix(dark, P.wood, 0.4)))
	for i, x in enumerate((-0.32, 0.0, 0.32)):
		parts.append(barrel(0.16, 0.36, at=(x, 0.06, 0), seed=33 + i, seg=8, col=mix(P.wood_dark, P.black, 0.28)))
	parts.append(lathe([(0.06, 0.0), (0.04, 0.035), (0.0, 0.06)], at=(0.0, 0.06, 0.34), col=P.black, seg=6, smooth=16))
	return parts


def shot_shield():
	"""Деревянный круг с синим яблоком и пробоинами. Наклон кверху — так мишень видна сверху, не как соломенный круг лучников."""
	board = mix(P.wood, P.wood_light, 0.2)
	face = [
		cyl(0.44, 0.05, rot=(90, 0, 0), col=board, seg=10),
		cyl(0.28, 0.018, at=(0, 0.028, 0), rot=(90, 0, 0), col=mix(P.cloth_white, P.thatch, 0.2), seg=10),
		cyl(0.12, 0.018, at=(0, 0.044, 0), rot=(90, 0, 0), col=P.cloth_blue, seg=8),
		ring(0.42, 0.012, rot=(90, 0, 0), h=0.028, col=mix(P.iron, P.black, 0.15), seg=10, mat=METAL()),
	]
	for x, z, r in ((-0.1, 0.08, 0.032), (0.15, -0.03, 0.038), (0.02, 0.16, 0.026), (-0.16, -0.09, 0.03), (0.08, -0.15, 0.024), (-0.02, -0.02, 0.028)):
		face.append(cyl(r, 0.018, at=(x, 0.055, z), rot=(90, 0, 0), col=P.black, seg=5))
	for o in face:
		move(o, at=(0, 0.04, 1.08), rot=(56, 0, 7))
	hub = Vector((0, -0.12, 0.92))
	for a in (0.4, 2.45, 4.45):
		foot = Vector((math.cos(a) * 0.58, math.sin(a) * 0.42, 0.02))
		face.append(beam(foot, hub, 0.038, 0.038, col=mix(P.wood, P.wood_dark, 0.3)))
	face.append(sphere(0.045, at=hub, col=P.rope, seg=5))
	return face


@model("barracks_musket", 6000)
def barracks_musket():
	"""Поздняя казарма: каменный низ, штукатурка сверху, крутая черепичная вальма с трубой.
	Конёк короткий и вдоль X — сверху не клином, как у мечников, и не ребром к входу, как у лучников."""
	tile = P.roof_red
	masonry = mix(P.stone, P.stone_light, 0.12)
	plaster = mix(C.plaster, P.white, 0.16)
	quoin = mix(P.stone_light, P.white, 0.2)
	w, d, wall_h = 3.5, 2.48, 1.46
	parts, hs = house(w, d, wall_h, 1.82, tile, wall_col=masonry, foot_h=0.58, foot_col=mix(P.stone_dark, P.stone_shadow, 0.2),
		seed=23, rows=6, cols=7, posts=(), braces=False, rail=False, frame=quoin, vary=0.08, ragged=0.04, thick=0.05,
		over=0.3, over_x=0.26, roof="hip", hip_ridge=0.85)
	off = (0.0, -1.24, 0.0)
	for o in parts:
		move(o, at=off)
	# штукатурка закрывает верх каменной стены, низ и русты по углам остаются камнем
	jacket = slab((w + 0.03, d + 0.03, wall_h * 0.52), at=(off[0], off[1], hs["z0"] + wall_h * 0.48), col=plaster, base=True)
	paint_grad(jacket, mix(plaster, P.dirt, 0.16), mix(plaster, P.white, 0.1))
	parts.append(jacket)
	hx, hy, z0 = hs["hx"], hs["hy"], hs["z0"]
	fy = off[1] + hy
	dx = -0.48
	parts += place(door(0.9, 1.32, col=mix(P.wood_dark, P.black, 0.12), seed=7), (dx, fy + 0.03, z0 - 0.04), "+y")
	parts.append(block((1.15, 0.44, 0.12), at=(dx, fy + 0.34, 0), col=P.stone, seed=7, bevel=0.04))
	shut = mix(P.cloth_blue, P.roof_blue, 0.25)
	parts += place(window(0.46, 0.5, shutters=shut), (0.82, fy + 0.03, z0 + wall_h * 0.74), "+y")
	parts += place(window(0.42, 0.48, shutters=shut), (hx + 0.03, off[1] + 0.15, z0 + wall_h * 0.74), "+x")
	parts.append(beam((off[0] - 0.28, off[1], hs["ridge"] + 0.08), (off[0] + 0.32, off[1], hs["ridge"] + 0.08), 0.09, 0.05, col=P.gold, mat=METAL()))
	parts += chimney(off[0] - 0.55, off[1] - 0.08, hs["ridge"] - 0.28, hs["ridge"] + 1.12, s=0.5, seed=24, course=0.38, glow_top="musket")
	parts += pennant(off[0] + 0.62, off[1], hs["ridge"] + 0.02, h=1.05, col=P.cloth_blue, mark=P.gold, yaw=math.radians(24))
	for o in musket_pyramid():
		move(o, at=(-1.35, 1.82, 0))
		parts.append(o)
	for o in powder_shed():
		move(o, at=(1.55, 1.0, 0))
		parts.append(o)
	for o in shot_shield():
		move(o, at=(0.72, 2.22, 0))
		parts.append(o)
	return fit_plot(join(parts, "barracks_musket"))


def woodpile_big():
	"""Та же поленница между кольями, только выше и длиннее."""
	R = random.Random(19)
	parts = []
	for y, h in ((-0.42, 1.02), (0.42, 0.78)):
		for x in (-0.58, 0.58):
			parts.append(log((x, y, 0), (x, y, h), 0.038, col=DK, seg=5))
	for lvl, n in enumerate((4, 3, 2, 1)):
		for i in range(n):
			x = (i - (n - 1) / 2.0) * 0.22
			z = 0.08 + lvl * 0.155
			tone = R.choice((P.bark, mix(P.bark, P.wood, 0.45), mix(P.bark, P.wood_dark, 0.35)))
			parts.append(log((x, -0.5, z), (x, 0.5, z), 0.072, col=tone, seg=6, end=C.cut))
	return parts


def ashlar_stack():
	"""Штабель тёсаных блоков: ровные грани, не булыжник из тачки."""
	R = random.Random(45)
	specs = ((-0.22, 0.0, 0.0, 0.42, 0.32, 0.2), (0.2, 0.0, 0.0, 0.4, 0.3, 0.2), (-0.02, 0.0, 0.2, 0.48, 0.28, 0.16))
	parts = []
	for i, (x, y, z, sx, sy, sz) in enumerate(specs):
		tone = mix(P.stone_light, R.choice((P.stone, C.fresh, P.white)), R.uniform(0.08, 0.5))
		parts.append(block((sx, sy, sz), at=(x, y, z), col=tone, seed=50 + i, bevel=0.025, jit=0.006, vary=0.03))
	return parts


def workbench():
	"""Верстак с пилой на столешнице: пила лежит по диагонали, чтобы читалась сверху."""
	parts = []
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(slab((0.06, 0.06, 0.62), at=(sx * 0.42, sy * 0.18, 0), col=DK, base=True))
		parts.append(slab((0.06, 0.4, 0.05), at=(sx * 0.42, 0, 0.3), col=DK))
	parts.append(slab((0.9, 0.05, 0.05), at=(0, 0, 0.3), col=DK))
	parts.append(plank((1.08, 0.5, 0.055), at=(0, 0, 0.62), col=mix(P.wood_light, P.wood, 0.3), base=True, bevel=0.01))
	parts.append(slab((0.68, 0.028, 0.01), at=(0.04, 0.02, 0.69), rot=(0, 0, 34), col=mix(P.steel, P.white, 0.3), mat=METAL()))
	parts.append(slab((0.1, 0.04, 0.032), at=(0.34, 0.2, 0.7), rot=(0, 0, 34), col=P.wood_light))
	parts.append(plank((0.24, 0.07, 0.02), at=(-0.28, -0.05, 0.675), col=C.cut, rot=(0, 0, -10), base=True, bevel=0.005))
	return parts


def hut_lean_to(face_x, y0, y1, daub, turf):
	"""Навес под карнизом хижины: верх дёрна подоткнут под свес шатра, наружу крыша опускается."""
	x_in = face_x - 0.28
	x_out = face_x - 1.05
	z_in, z_out = 1.18, 0.62
	post = mix(P.bark, P.wood_dark, 0.35)
	belt = mix(P.wood, P.bark, 0.45)
	stone = mix(P.stone, P.dirt, 0.4)
	parts = []
	parts.append(slab((face_x - 0.06 - x_out, 0.1, 0.14), at=((face_x - 0.06 + x_out) / 2, y0 + 0.05, 0), col=stone, base=True))
	parts.append(slab((0.1, y1 - y0 - 0.08, 0.14), at=(x_out + 0.04, (y0 + y1) / 2, 0), col=stone, base=True))
	for y in (y0 + 0.08, y1 - 0.08):
		parts.append(slab((0.09, 0.09, 1.08), at=(face_x - 0.05, y, 0), col=post, base=True))
		parts.append(slab((0.09, 0.09, z_out), at=(x_out + 0.02, y, 0), col=post, base=True))
	back = slab((face_x - 0.1 - x_out, 0.07, 0.42), at=((face_x - 0.1 + x_out) / 2, y0 + 0.08, 0.14), col=daub, base=True)
	paint_grad(back, mix(daub, P.dirt, 0.35), mix(daub, P.thatch, 0.1))
	parts.append(back)
	outer = slab((0.07, y1 - y0 - 0.2, 0.4), at=(x_out + 0.02, (y0 + y1) / 2 + 0.04, 0.14), col=daub, base=True)
	paint_grad(outer, mix(daub, P.dirt, 0.35), mix(daub, P.thatch, 0.1))
	parts.append(outer)
	parts.append(slab((face_x - x_out - 0.3, 0.04, 0.06), at=((face_x + x_out) / 2, y0 + 0.1, 0.42), col=belt))
	parts.append(slab((0.04, y1 - y0 - 0.3, 0.06), at=(x_out + 0.06, (y0 + y1) / 2, 0.4), col=belt))
	parts.append(beam((face_x - 0.05, y0 + 0.08, 1.05), (face_x - 0.05, y1 - 0.08, 1.05), 0.08, 0.07, col=post))
	parts.append(beam((x_out + 0.02, y0 + 0.08, z_out - 0.02), (x_out + 0.02, y1 - 0.08, z_out - 0.02), 0.07, 0.06, col=post))
	parts.append(beam((face_x - 0.05, y0 + 0.08, 1.05), (x_in, y0 + 0.08, z_in - 0.02), 0.07, 0.06, col=post))
	parts.append(beam((face_x - 0.05, y1 - 0.08, 1.05), (x_in, y1 - 0.08, z_in - 0.02), 0.07, 0.06, col=post))
	parts.append(shingles((x_out, y0, z_out), (x_out, y1, z_out), (x_in, y0, z_in), (x_in, y1, z_in), rows=3, cols=4, col=turf, thick=0.1, seed=49, vary=0.12, ragged=0.16))
	return parts


@model("hut_big", 6000)
def hut_big():
	"""Та же хижина: те же мазанка, дёрн и цвет, без флага. Сбоку навес, во дворе больше утвари."""
	w, d = 2.5, 2.2
	hx, hy = w / 2, d / 2
	foot, wall_h = 0.24, 1.1
	z0, z1 = foot, foot + wall_h
	daub = mix(C.plaster, P.dirt, 0.48)
	turf = mix(P.moss, P.thatch, 0.33)
	parts = stone_ring(-hx - 0.05, hx + 0.05, -hy - 0.05, hy + 0.05, foot, mix(P.stone, P.dirt, 0.4), seed=41, depth=0.24)
	body = slab((w, d, wall_h), at=(0, 0, z0), col=daub, base=True)
	paint_grad(body, mix(daub, P.dirt, 0.4), mix(daub, P.thatch, 0.12))
	parts.append(body)
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(slab((0.11, 0.11, wall_h), at=(sx * (hx - 0.06), sy * (hy - 0.06), z0), col=mix(P.bark, P.wood_dark, 0.35), base=True))
	for sy in (-1, 1):
		parts.append(slab((w - 0.1, 0.045, 0.07), at=(0, sy * (hy + 0.01), z0 + 0.28), col=mix(P.wood, P.bark, 0.45)))
		parts.append(slab((w - 0.1, 0.045, 0.07), at=(0, sy * (hy + 0.01), z1 - 0.1), col=mix(P.wood, P.bark, 0.35)))
	parts += hip_roof(w + 0.75, d + 0.65, z1 - 0.02, 0.9, col=turf, rows=3, cols=4, thick=0.13, seed=48, ridge=0.45, vary=0.12, ragged=0.2)
	off = (-0.35, -1.0, 0)
	for o in parts:
		move(o, at=off)
	fy = off[1] + hy
	parts += place(door(0.72, 1.02, col=mix(P.wood, P.wood_dark, 0.25), seed=9, ajar=14), (off[0] - 0.18, fy + 0.02, z0 - 0.04), "+y")
	parts.append(block((0.9, 0.36, 0.08), at=(off[0] - 0.18, fy + 0.28, 0), col=mix(P.stone, P.dirt, 0.3), seed=9, bevel=0.03))
	parts += place(window(0.36, 0.34), (off[0] + 0.62, fy + 0.02, z0 + 0.62), "+y")
	parts += hut_lean_to(off[0] - hx, off[1] - 0.78, off[1] + 0.7, daub, turf)
	for o in woodpile_big():
		move(o, at=(2.12, -0.42, 0))
		parts.append(o)
	for o in chop_block():
		move(o, at=(1.4, 1.3, 0))
		parts.append(o)
	pick = join(pick_tool(), "pick")
	move(pick, at=(0.85, 2.05, 0), rot=(0, 0, 75))
	parts.append(pick)
	cart = join(barrow(), "barrow")
	move(cart, at=(-0.4, 1.7, 0), rot=(0, 0, -18))
	parts.append(cart)
	cart2 = join(barrow(), "barrow2")
	move(cart2, at=(-1.65, 1.02, 0), rot=(0, 0, 48))
	parts.append(cart2)
	for o in ashlar_stack():
		move(o, at=(2.22, 0.72, 0))
		parts.append(o)
	for o in workbench():
		move(o, at=(1.95, 2.05, 0), rot=(0, 0, -8))
		parts.append(o)
	return fit_plot(join(parts, "hut_big"))


# ---------- башня магов ----------

def mage_slit():
	"""Узкая бойница лицом к +Y. Светится холодно: не очаг и не зелёный огонь шамана."""
	g = glow("mage_win", P.crystal, 2.2)
	return [
		slab((0.18, 0.05, 0.64), at=(0, -0.01, 0), col=mix(P.roof_blue, P.black, 0.45)),
		slab((0.09, 0.025, 0.46), at=(0, 0.02, 0), col=P.crystal, mat=g),
		slab((0.07, 0.09, 0.74), at=(-0.13, 0.02, 0), col=DK),
		slab((0.07, 0.09, 0.74), at=(0.13, 0.02, 0), col=DK),
		slab((0.34, 0.07, 0.045), at=(0, 0.04, 0.34), col=P.gold, mat=METAL()),
		slab((0.38, 0.1, 0.06), at=(0, 0.04, -0.35), col=P.stone_dark),
	]


def mage_pane():
	"""Стекло фонаря лицом к +Y. Лист уже проёма: каркас остаётся деревянным."""
	# Слабее кристалла на шпиле: иначе стекло фонаря забивает его и в кадре выгорает в белый.
	g = glow("mage_pane", P.crystal, 1.15)
	return [
		slab((0.48, 0.025, 0.56), at=(0, 0, 0), col=P.crystal, mat=g),
		slab((0.03, 0.04, 0.56), at=(0, 0.012, 0), col=DK),
	]


def mage_sconce():
	"""Кронштейн с маленьким кристаллом, лицом к +Y."""
	g = glow("mage", P.crystal, 1.45)
	return [
		slab((0.07, 0.14, 0.035), at=(0, 0.05, 0), col=P.iron, mat=METAL()),
		lathe([(0.0, 0.0), (0.05, 0.03), (0.038, 0.09), (0.0, 0.15)], at=(0, 0.13, 0.03), col=P.crystal, seg=5, mat=g, smooth=0),
	]


def mage_lectern():
	"""Аналой: синяя книга и один кристалл. Сверху не щит и не поленница."""
	g = glow("mage", P.crystal, 1.45)
	top = slab((0.46, 0.3, 0.035), col=mix(P.wood, P.wood_light, 0.25))
	move(top, rot=(-18, 0, 0), at=(0, 0.02, 0.76))
	book = slab((0.28, 0.18, 0.016), col=P.cloth_blue)
	move(book, rot=(-18, 0, 0), at=(0, 0.03, 0.785))
	spine = slab((0.018, 0.16, 0.01), col=P.gold, mat=METAL())
	move(spine, rot=(-18, 0, 0), at=(0, 0.034, 0.798))
	gem = lathe([(0.0, 0.0), (0.04, 0.025), (0.032, 0.08), (0.0, 0.12)], col=P.crystal, seg=5, mat=g, smooth=0)
	move(gem, at=(0.12, -0.04, 0.74))
	return [
		slab((0.09, 0.09, 0.72), at=(0, 0, 0), col=DK, base=True),
		slab((0.32, 0.07, 0.05), at=(0, 0, 0.46), col=DK),
		top, book, spine, gem,
	]


@model("mage_tower", 6000)
def mage_tower():
	"""Каменный дом с деревянным каркасом, выше хижины. В плане квадрат: синий шатёр без конька,
	на нём узкий фонарь и холодный кристалл. Сверху это не длинная крыша казармы."""
	R = random.Random(61)
	hx = hy = 1.2
	w = d = hx * 2
	foot, wall_h = 0.5, 3.05
	z0, z1 = foot, foot + wall_h
	stone = mix(P.stone, P.stone_dark, 0.12)
	frame = mix(P.wood_dark, P.stone_shadow, 0.28)
	# Наша синь, не грифель казармы мечников и не дёрн хижины.
	blue = mix(P.cloth_blue, P.roof_blue, 0.32)
	# Шатёр садится на обрез стены. Иначе крыша висит над коробкой.
	s, t, rise = 1.56, 0.8, 0.98
	f = (s - hx) / (s - t)
	ze = (z1 - 0.04) - f * rise
	zt = ze + rise
	parts = stone_ring(-hx - 0.18, hx + 0.18, -hy - 0.18, hy + 0.18, foot, mix(P.stone_dark, P.stone_shadow, 0.22), seed=61, depth=0.32)
	body = slab((w, d, wall_h), at=(0, 0, z0), col=stone, base=True)
	paint_grad(body, mix(stone, P.dirt, 0.28), mix(stone, P.stone_light, 0.18))
	parts.append(body)
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(shade(slab((0.16, 0.16, wall_h), at=(sx * (hx - 0.08), sy * (hy - 0.08), z0), col=frame, base=True), 0.06, R))
	for sy in (-1, 1):
		y = sy * (hy + 0.025)
		parts.append(slab((w - 0.36, 0.055, 0.11), at=(0, y, z0 + 0.18), col=frame))
		parts.append(slab((w - 0.36, 0.055, 0.11), at=(0, y, z1 - 0.16), col=frame))
	for sx in (-1, 1):
		x = sx * (hx + 0.025)
		parts.append(slab((0.055, d - 0.36, 0.11), at=(x, 0, z0 + 0.18), col=frame))
		parts.append(slab((0.055, d - 0.36, 0.11), at=(x, 0, z1 - 0.16), col=frame))
	# Пояс между стойками, не сквозь них: золото наших на камне.
	bz = z0 + 1.92
	for sy in (-1, 1):
		parts.append(slab((w - 0.42, 0.05, 0.05), at=(0, sy * (hy + 0.03), bz), col=P.gold, mat=METAL()))
	for sx in (-1, 1):
		parts.append(slab((0.05, d - 0.42, 0.05), at=(sx * (hx + 0.03), 0, bz), col=P.gold, mat=METAL()))
	for sx in (-1, 1):
		parts.append(beam((sx * (hx - 0.14), hy + 0.04, z1 - 0.22), (sx * 0.62, hy + 0.04, z0 + 1.2), 0.08, 0.04, col=frame, up=(0, 1, 0)))
	parts.append(slab((0.22, 0.02, 0.22), at=(0, hy + 0.055, bz), col=P.cloth_blue))
	parts.append(slab((0.1, 0.028, 0.1), at=(0, hy + 0.075, bz), rot=(0, 0, 45), col=P.gold, mat=METAL()))
	# Усечённый шатёр: сверху квадрат со световым фонарём, а не конёк вдоль стены.
	for e0, e1, r0, r1, k in (
		((-s, s, ze), (s, s, ze), (-t, t, zt), (t, t, zt), 1),
		((s, -s, ze), (-s, -s, ze), (t, -t, zt), (-t, -t, zt), 2),
		((s, s, ze), (s, -s, ze), (t, t, zt), (t, -t, zt), 3),
		((-s, -s, ze), (-s, s, ze), (-t, -t, zt), (-t, t, zt), 4),
	):
		parts.append(shingles(e0, e1, r0, r1, rows=3, cols=4, col=blue, thick=0.05, seed=70 + k, vary=0.06, ragged=0.04))
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(beam((sx * s, sy * s, ze + 0.02), (sx * t, sy * t, zt + 0.03), 0.07, 0.08, col=DK))
	for y in (s, -s):
		parts.append(beam((-s, y, ze), (s, y, ze), 0.065, 0.08, col=DK))
	for x in (s, -s):
		parts.append(beam((x, -s, ze), (x, s, ze), 0.065, 0.08, col=DK))
	pz = zt + 0.02
	parts.append(slab((t * 2 + 0.14, t * 2 + 0.14, 0.08), at=(0, 0, pz - 0.04), col=mix(P.wood, P.wood_dark, 0.4)))
	# Фонарь уже ствола. Кристалл торчит над стойками — иначе шатёр спрячет его сверху.
	half, ph = 0.46, 1.12
	gem = glow("mage", P.crystal, 1.45)
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(slab((0.09, 0.09, ph), at=(sx * half, sy * half, pz - 0.02), col=DK, base=True))
			parts.append(slab((0.14, 0.14, 0.03), at=(sx * half, sy * half, pz + ph - 0.02), col=P.gold, mat=METAL()))
	for zf in (0.28, 0.92):
		z = pz + ph * zf
		parts.append(beam((-half, -half, z), (half, -half, z), 0.05, 0.045, col=frame))
		parts.append(beam((half, -half, z), (half, half, z), 0.05, 0.045, col=frame))
		parts.append(beam((half, half, z), (-half, half, z), 0.05, 0.045, col=frame))
		parts.append(beam((-half, half, z), (-half, -half, z), 0.05, 0.045, col=frame))
	pane_z = pz + ph * 0.55
	parts += place(mage_pane(), (0, half, pane_z), "+y")
	parts += place(mage_pane(), (0, -half, pane_z), "-y")
	parts += place(mage_pane(), (half, 0, pane_z), "+x")
	parts += place(mage_pane(), (-half, 0, pane_z), "-x")
	parts.append(lathe([(0.24, 0.0), (0.28, 0.05), (0.18, 0.1), (0.14, 0.14)], at=(0, 0, pz), col=P.gold, seg=6, mat=METAL(), smooth=16))
	parts.append(lathe([(0.0, 0.0), (0.12, 0.14), (0.26, 0.4), (0.2, 0.88), (0.07, 1.28), (0.0, 1.58)], at=(0, 0, pz + 0.06), col=P.crystal, seg=6, mat=gem, smooth=0))
	parts.append(ring(0.34, 0.028, at=(0, 0, pz + 0.78), h=0.045, col=P.gold, seg=8, mat=METAL()))
	parts += place(door(0.86, 1.66, col=mix(P.wood, P.wood_light, 0.12), seed=8), (0, hy + 0.02, z0 - 0.05), "+y")
	for i, (dy, h) in enumerate(((0.2, 0.16), (0.42, 0.32), (0.62, 0.46))):
		parts.append(block((1.0, 0.24, h), at=(0, hy + dy, 0), col=mix(P.stone, P.stone_light, 0.12), seed=90 + i, bevel=0.03, jit=0.008, vary=0.04))
	py = hy + 0.78
	for sx in (-1, 1):
		parts.append(slab((0.09, 0.09, 1.88), at=(sx * 0.58, py, 0), col=DK, base=True))
		parts.append(block((0.18, 0.16, 0.08), at=(sx * 0.58, py, 0), col=P.stone_dark, seed=84 + sx, bevel=0.025, jit=0.006))
		parts.append(beam((sx * 0.5, hy - 0.02, 2.2), (sx * 0.58, py, 1.9), 0.065, 0.06, col=frame))
	parts.append(beam((-0.58, py, 1.86), (0.58, py, 1.86), 0.07, 0.07, col=DK))
	for i in range(4):
		u = i / 3.0
		parts.append(slab((1.12, 0.13, 0.028), at=(0, lerp(hy + 0.04, py, u), lerp(2.18, 1.9, u)), col=mix(P.wood, P.wood_dark, 0.2 if i % 2 == 0 else 0.45)))
	# Полотнище впереди перекладины и между столбами: иначе ткань проходит сквозь козырёк.
	banner = slab((0.7, 0.4, 0.016), col=P.cloth_blue)
	move(banner, rot=(-56, 0, 0), at=(0, py + 0.36, 1.36))
	parts.append(banner)
	stripe = slab((0.7, 0.055, 0.01), col=P.gold, mat=METAL())
	move(stripe, rot=(-56, 0, 0), at=(0, py + 0.36, 1.38))
	parts.append(stripe)
	parts += place(mage_slit(), (0, hy + 0.03, z1 - 0.58), "+y")
	parts += place(mage_slit(), (hx + 0.03, 0.15, z0 + 1.05), "+x")
	parts += place(mage_slit(), (-hx - 0.03, -0.1, z0 + 1.05), "-x")
	parts += place(mage_slit(), (-0.15, -hy - 0.03, z0 + 1.05), "-y")
	for sx in (-1, 1):
		parts += place(mage_sconce(), (sx * 0.72, hy + 0.04, z0 + 0.95), "+y")
	parts.append(move(join(mage_lectern(), "lectern"), at=(1.42, hy + 0.42, 0), rot=(0, 0, 14)))
	off = (0.0, -0.75, 0.0)
	for o in parts:
		move(o, at=off)
	return fit_plot(join(parts, "mage_tower"))


# ---------- руины ----------

CHAR = mix(P.wood_dark, C.soot, 0.58)
TIMBER = mix(P.wood, C.soot, 0.2)
PLASTER = mix(C.plaster, P.dirt, 0.12)
STONE = mix(P.stone, C.soot, 0.1)


def char_beam(p0, p1, w, h, col=CHAR):
    return shade(beam(p0, p1, w, h, col=col), 0.07, random.Random(int(p0[0] * 10 + p1[1] * 7) & 0xFFFF))


def plaster_wall(size, at, rng):
    """Обломок стены: низ грязный, верх обгоревший — так читается сломанный фахверк, а не голая плита."""
    ob = slab(size, at=at, col=PLASTER, base=True)
    paint_grad(ob, mix(PLASTER, P.dirt, 0.35), mix(PLASTER, C.soot, 0.55))
    return shade(ob, 0.05, rng)


def footing_run(parts, axis, fixed, a, b, outward, hole=None, seed=0):
    """Ряд цоколя. hole=(от, до) — вместо камня в этом промежутке вываленный обломок снаружи."""
    rng = random.Random(seed)
    t = a
    i = 0
    while t < b - 0.15:
        ln = min(rng.uniform(0.62, 0.95), b - t)
        if b - (t + ln) < 0.32:
            ln = b - t
        c = t + ln / 2
        t += ln
        i += 1
        hh = rng.uniform(0.26, 0.38)
        if axis == "x":
            size, pos = (ln - 0.02, 0.36, hh), (c, fixed, 0.0)
        else:
            size, pos = (0.36, ln - 0.02, hh), (fixed, c, 0.0)
        col = mix(STONE, rng.choice((P.stone_light, P.stone_dark)), rng.uniform(0.0, 0.35))
        if hole is not None and hole[0] < c < hole[1]:
            ob = block(size, col=col, seed=seed + i, bevel=0.04, jit=0.015, vary=0.05)
            move(ob, rot=(rng.uniform(18, 40) * outward[0], rng.uniform(18, 40) * outward[1], rng.uniform(-25, 25)))
            move(ob, at=(pos[0] + outward[0] * 0.5, pos[1] + outward[1] * 0.5, 0.0))
            parts.append(on_ground(ob))
            continue
        parts.append(block(size, at=pos, rot=(0, 0, rng.uniform(-3, 3)), col=col, seed=seed + i, bevel=0.04, jit=0.012, vary=0.05))


@model("ruins_yard", 6000)
def ruins_yard():
    """Руины дома на участок 6×6: цоколь, угол фахверка, упавшие балки, груда камня.
    Цвета общие, без крыши и вывески конкретной постройки."""
    rng = random.Random(17)
    parts = []
    # прямоугольник бывшего дома, дверь посреди фасада (+Y)
    footing_run(parts, "x", 1.78, -2.2, 2.2, (0, 1), hole=(-0.15, 0.85), seed=11)
    footing_run(parts, "x", -1.72, -2.15, 2.1, (0, -1), hole=(-1.5, -0.7), seed=12)
    footing_run(parts, "y", -2.08, -1.45, 1.5, (-1, 0), seed=13)
    footing_run(parts, "y", 2.08, -1.45, 1.5, (1, 0), hole=(0.2, 1.0), seed=14)

    # левый передний угол ещё стоит
    parts.append(plaster_wall((1.25, 0.18, 1.7), (-1.52, 1.46, 0), rng))
    parts.append(plaster_wall((0.62, 0.18, 0.95), (-0.55, 1.46, 0), rng))
    parts.append(plaster_wall((0.18, 1.1, 1.55), (-2.02, 0.9, 0), rng))
    parts.append(plaster_wall((0.18, 0.62, 0.7), (-2.02, 0.02, 0), rng))
    for at, h in (((-2.08, 1.56), 1.92), ((-0.98, 1.58), 1.55), ((-0.22, 1.58), 0.82), ((-2.1, 0.42), 1.42), ((-2.1, -0.22), 0.62)):
        parts.append(shade(slab((0.14, 0.14, h), at=(at[0], at[1], 0), col=CHAR, base=True), 0.08, rng))
    # Обвязка и раскос утоплены в стену: иначе сверху виден зазор и балка кажется висящей.
    parts.append(char_beam((-2.12, 1.50, 1.62), (-0.95, 1.50, 1.36), 0.18, 0.12))
    parts.append(char_beam((-1.95, 1.50, 0.4), (-1.12, 1.50, 1.25), 0.14, 0.08, TIMBER))
    parts.append(slab((0.48, 0.04, 0.52), at=(-1.55, 1.56, 0.98), col=mix(P.black, P.stone_shadow, 0.35)))
    parts.append(slab((1.05, 0.05, 0.08), at=(-1.5, 1.56, 0.82), col=CHAR))

    # балка с угла легла во двор, вторая — конёк поперёк
    parts.append(on_ground(char_beam((-1.45, 1.48, 1.45), (0.65, 0.05, 0.1), 0.22, 0.16)))
    parts.append(on_ground(char_beam((-1.55, -0.25, 0.12), (1.65, 0.4, 0.18), 0.16, 0.13, TIMBER)))
    # правая часть фасада упала внутрь
    chunk = slab((1.5, 0.16, 1.2), col=PLASTER, base=True)
    paint_grad(chunk, mix(PLASTER, P.dirt, 0.25), mix(PLASTER, C.soot, 0.6))
    move(chunk, rot=(74, 5, -8))
    move(chunk, at=(1.2, 1.2, 0))
    parts.append(on_ground(chunk))
    # притолока выпала перед дверью
    parts.append(on_ground(char_beam((-0.05, 1.95, 0.1), (0.9, 2.3, 0.14), 0.12, 0.1)))

    # груда камня и обломок трубы — отдельно от балок, чтобы не читалось кашей
    pile = [
        ((0.9, 0.7, 0.34), (1.05, -0.85, 0.0), (0, 0, 6), 21),
        ((0.62, 0.5, 0.3), (1.35, -0.55, 0.0), (0, 0, -12), 22),
        ((0.55, 0.42, 0.28), (0.7, -0.55, 0.0), (0, 0, 20), 23),
        ((0.48, 0.4, 0.26), (1.15, -0.75, 0.32), (0, 0, 8), 24),
        ((0.36, 0.32, 0.22), (0.95, -0.62, 0.58), (8, -6, 14), 25),
    ]
    for size, at, rot, seed in pile:
        ob = block(size, at=at, rot=rot, col=mix(P.stone, P.stone_light, (seed % 3) * 0.12), seed=seed, bevel=0.04, jit=0.012, vary=0.05)
        lo, _, _ = measure(ob)
        if lo.z < 0.0:
            move(ob, at=(0, 0, -lo.z))
        parts.append(ob)
    parts.append(block((0.55, 0.55, 0.5), at=(1.65, -1.28, 0), col=mix(P.stone, C.soot, 0.28), seed=31, bevel=0.04, jit=0.01))
    parts.append(block((0.4, 0.34, 0.2), at=(1.74, -1.2, 0.48), rot=(0, 0, 16), col=mix(P.stone_dark, C.soot, 0.35), seed=32, bevel=0.03))

    for sz, at, rot in (
        ((1.25, 0.22, 0.06), (-0.4, 0.45, 0), (2, 0, 16)),
        ((0.95, 0.18, 0.05), (0.2, 0.85, 0), (-3, 0, -10)),
        ((0.8, 0.16, 0.05), (-0.85, -0.4, 0), (0, 0, 30)),
        ((1.05, 0.2, 0.05), (0.35, -0.15, 0), (4, 0, -22)),
    ):
        parts.append(on_ground(shade(plank(sz, col=CHAR if rot[2] > 0 else TIMBER, bevel=0.01, base=True), 0.06, rng)))
        move(parts[-1], at=at, rot=rot)
        on_ground(parts[-1])
    for r, at, seed in ((0.26, (2.45, 0.35, 0), 41), (0.2, (-2.55, 0.7, 0), 42), (0.16, (2.2, 1.7, 0), 43)):
        parts.append(boulder(r, at=at, seed=seed, sub=1, cuts=3, scale=(1.15, 0.9, 0.65), col=P.stone, light=P.stone_light, dark=mix(P.stone_dark, C.soot, 0.35)))
    return fit_plot(join(parts, "ruins_yard"), 2.9)


@model("ruins_small", 3000)
def ruins_small():
    """Упавшая дозорная вышка: четыре пяты, обломанная стойка, настил пластом и ноги наружу.
    Приподнятый край без опоры висел бы в воздухе, шалаш из жердей читался бы костром."""
    rng = random.Random(23)
    parts = []
    for i, (x, y) in enumerate(((-0.85, -0.85), (0.85, -0.85), (-0.85, 0.85), (0.85, 0.85))):
        parts.append(block((0.42, 0.42, 0.16), at=(x, y, 0), col=STONE, seed=i + 1, bevel=0.03, jit=0.008, vary=0.04))
    parts.append(shade(slab((0.16, 0.16, 1.05), at=(-0.85, -0.85, 0.12), col=CHAR, base=True), 0.08, rng))
    for i in range(5):
        y = -0.55 + i * 0.27
        board = plank((1.45, 0.22, 0.06), at=(0.0, y, 0), rot=(0, 0, 1.5), col=TIMBER if i % 2 == 0 else CHAR, bevel=0.008, base=True)
        parts.append(on_ground(shade(board, 0.06, rng)))
    parts.append(on_ground(char_beam((-0.55, -0.62, 0.08), (0.55, -0.62, 0.08), 0.1, 0.08)))
    parts.append(on_ground(char_beam((-0.55, 0.55, 0.08), (0.55, 0.55, 0.08), 0.1, 0.08)))
    parts.append(on_ground(char_beam((0.75, -0.75, 0.18), (1.45, -0.15, 0.08), 0.12, 0.11)))
    parts.append(on_ground(char_beam((-0.7, 0.75, 0.16), (-1.4, 0.25, 0.08), 0.12, 0.11)))
    parts.append(on_ground(char_beam((0.7, 0.75, 0.16), (0.25, 1.45, 0.08), 0.11, 0.1, TIMBER)))
    rail = plank((0.16, 0.7, 0.08), col=CHAR, bevel=0.01, base=True)
    move(rail, rot=(0, 72, 24))
    move(rail, at=(-0.55, -0.55, 0))
    parts.append(on_ground(shade(rail, 0.06, rng)))
    parts.append(boulder(0.16, at=(1.15, 1.1, 0), seed=7, sub=1, cuts=2, col=P.stone, dark=mix(P.stone_dark, C.soot, 0.35)))
    parts.append(boulder(0.12, at=(-1.2, -1.25, 0), seed=8, sub=1, cuts=2, col=P.stone, dark=P.stone_dark))
    return fit_plot(join(parts, "ruins_small"), 1.55)


@model("quarry", 1800)
def quarry():
    """Вырубленный уступ со ступенями к забою, леса, журавль, тачка, штабель и кирки.
    Камень того же свежего скола, что у залежи stone_node, чтобы читался ресурс."""
    cut = mix(P.stone_light, C.fresh, 0.45)
    fresh = C.fresh
    pale = mix(C.fresh, P.stone_light, 0.4)
    timber = mix(P.wood, P.wood_dark, 0.25)
    parts = []
    # забой: три ряда тёсаного камня, лицо к +Y
    courses = ((-1.7, 0.0, 0.52, cut), (-1.55, 0.52, 0.5, pale), (-1.4, 1.02, 0.48, fresh))
    for row, (y, z, h, tone) in enumerate(courses):
        x = -1.55
        i = 0
        while x < 1.5:
            w = 0.78 if (i + row) % 2 == 0 else 0.92
            parts.append(block((w - 0.05, 0.62, h), at=(x + w * 0.5, y, z), col=mix(tone, fresh, 0.08 * (i % 3)), seed=11 + row * 7 + i, bevel=0.02, jit=0.008, vary=0.04))
            x += w
            i += 1
    # ступени спускаются к зрителю
    for i, (y, h) in enumerate(((-0.85, 0.42), (-0.22, 0.28), (0.42, 0.16))):
        parts.append(slab((3.15, 0.62, h), at=(0.05, y, 0.0), col=mix(pale, fresh, 0.12 * i), base=True))
    # леса слева от ступеней
    for x, y in ((-2.25, -0.95), (-2.25, 0.15), (-1.35, -0.95), (-1.35, 0.15)):
        parts.append(beam((x, y, 0.0), (x, y, 2.05), 0.08, 0.08, col=timber))
    parts.append(beam((-2.25, -0.95, 1.35), (-2.25, 0.15, 1.35), 0.07, 0.07, col=timber))
    parts.append(beam((-1.35, -0.95, 1.35), (-1.35, 0.15, 1.35), 0.07, 0.07, col=timber))
    parts.append(beam((-2.25, -0.95, 1.35), (-1.35, -0.95, 1.35), 0.07, 0.07, col=timber))
    parts.append(beam((-2.25, 0.15, 1.35), (-1.35, 0.15, 1.35), 0.07, 0.07, col=timber))
    for y in (-0.7, -0.25, 0.05):
        parts.append(slab((0.82, 0.16, 0.04), at=(-1.8, y, 1.38), col=mix(P.wood_light, timber, 0.35)))
    for i in range(4):
        parts.append(slab((0.08, 0.32, 0.04), at=(-2.25, -0.4, 0.32 + i * 0.38), col=timber))
    # журавль: мачта, укосина над забоем, верёвка с крюком
    parts.append(beam((1.85, 0.15, 0.0), (1.85, 0.15, 2.55), 0.12, 0.12, col=mix(P.wood_dark, P.bark, 0.3)))
    parts.append(beam((1.85, 0.15, 2.4), (0.15, -1.05, 2.15), 0.08, 0.1, col=timber))
    parts.append(beam((1.85, 0.15, 0.45), (1.2, -0.55, 1.7), 0.07, 0.07, col=timber))
    parts.append(rope([(0.15, -1.05, 2.1), (0.15, -1.05, 0.55)], r=0.015, seg=4, col=P.rope))
    parts.append(slab((0.1, 0.1, 0.06), at=(0.15, -1.05, 0.5), col=P.iron, mat=METAL()))
    for o in ashlar_stack():
        move(o, at=(-0.15, 1.7, 0))
        parts.append(o)
    cart = join(barrow(), "barrow")
    move(cart, at=(1.35, 1.45, 0), rot=(0, 0, 24))
    parts.append(cart)
    for i, at in enumerate(((0.2, 2.15, 0), (-1.25, 1.15, 0))):
        tool = join(pick_tool(), "pick%d" % i)
        move(tool, at=at, rot=(0, 0, -18 if i == 0 else 32))
        parts.append(tool)
    for i, at in enumerate(((0.85, -0.15, 0.0), (-0.35, 0.55, 0.0))):
        parts.append(block((0.34, 0.26, 0.16), at=at, rot=(0, 0, 16 * i), col=mix(fresh, pale, 0.3), seed=80 + i, bevel=0.02, jit=0.008))
    return fit_plot(join(parts, "quarry"), 2.9)


# ---------- базы врагов: казарма, мастерская, частокол ----------

def camp_log_walls(w, d, h, col, seed, r=0.11):
	"""Грубый сруб на участок 2×2: венцы с торцами наружу и тёмное ядро в щелях."""
	R = random.Random(seed)
	parts = [slab((w - 0.2, d - 0.2, h), at=(0, 0, 0), col=mix(P.black, col, 0.22), base=True)]
	n = max(4, int(round(h / 0.28)))
	lh = h / n
	for i in range(n):
		z = lh * (i + 0.5)
		tone = mix(col, R.choice((P.wood_dark, P.bark, P.thatch, P.wood_light)), R.uniform(0.0, 0.28))
		if i % 2 == 0:
			for sy in (-1, 1):
				parts.append(log((-w / 2 - 0.14, sy * d / 2, z), (w / 2 + 0.14, sy * d / 2, z), r * R.uniform(0.9, 1.1), col=tone, seg=6, end=C.cut))
		else:
			for sx in (-1, 1):
				parts.append(log((sx * w / 2, -d / 2 - 0.14, z), (sx * w / 2, d / 2 + 0.14, z), r * R.uniform(0.9, 1.1), col=tone, seg=6, end=C.cut))
	return parts


def camp_hide_roof(w, d, z, rise, seed=0):
	"""Шкуры на жердях: рваный двускат, конёк вдоль X — сверху сплошной прямоугольник."""
	R = random.Random(seed)
	parts = []
	hx, hy = w / 2, d / 2
	# коньковая жердь и стропила
	parts.append(log((-hx - 0.1, 0, z + rise), (hx + 0.1, 0, z + rise), 0.06, col=P.wood_dark, seg=5))
	for sy in (-1, 1):
		for x in (-hx + 0.15, 0.0, hx - 0.15):
			parts.append(log((x, sy * hy, z + 0.05), (x * 0.15, 0, z + rise - 0.02), 0.045, col=mix(P.wood, P.bark, 0.4), seg=5))
	# полотнища шкур по скатам
	rows, cols = 4, 5
	for sy in (-1, 1):
		for j in range(rows):
			for i in range(cols):
				u0, u1 = i / cols, (i + 1) / cols
				v0, v1 = j / rows, (j + 1) / rows
				x0, x1 = -hx + u0 * w, -hx + u1 * w
				y0 = sy * (hy - v0 * hy)
				y1 = sy * (hy - v1 * hy)
				z0 = z + v0 * rise + R.uniform(-0.03, 0.04)
				z1 = z + v1 * rise + R.uniform(-0.03, 0.04)
				tone = mix(C.hide, R.choice((C.hide_dark, P.leather, P.leather_dark, P.thatch)), R.uniform(0.05, 0.45))
				pad = raw([(x0, y0, z0), (x1, y0, z0), (x1, y1, z1), (x0, y1, z1)], [(0, 1, 2, 3)], col=tone, smooth=20, recalc=True)
				parts.append(pad)
	return parts


def camp_bone_totem(at, h=2.4, seed=0):
	"""Шест с костями и черепом: злой знак лагеря, не двор замка."""
	R = random.Random(seed)
	x, y, z0 = at
	parts = [log((x, y, z0), (x + R.uniform(-0.04, 0.04), y + R.uniform(-0.04, 0.04), z0 + h), 0.05, col=mix(P.wood_dark, P.bark, 0.35), seg=5)]
	for k, zh in enumerate((0.55, 1.1, 1.65)):
		a = R.uniform(0, math.tau)
		parts.append(log((x + math.cos(a) * 0.08, y + math.sin(a) * 0.08, z0 + zh),
			(x + math.cos(a + 0.9) * 0.35, y + math.sin(a + 0.9) * 0.2, z0 + zh + 0.15), 0.035, col=P.bone, seg=5, end=C.cut))
	parts.append(sphere(0.12, at=(x, y, z0 + h + 0.08), col=P.bone, scale=(0.95, 1.05, 0.9), seg=7))
	for sx in (-1, 1):
		parts.append(slab((0.08, 0.04, 0.08), at=(x + sx * 0.07, y + 0.1, z0 + h + 0.1), col=P.black))
	return parts


def camp_stake(x, y, h, lean=(0, 0), col=None, seg=5):
	"""Заострённый кол: низ толще, верх в остриё."""
	col = col or mix(P.wood, P.wood_dark, 0.4)
	lx, ly = lean
	return tube([(x, y, -0.06), (x + lx * 0.4, y + ly * 0.4, h * 0.72), (x + lx, y + ly, h)],
		[0.09, 0.07, 0.0], col=col, seg=seg, smooth=40)


@model("camp_barracks", 6000)
def camp_barracks():
	"""Казарма лагеря на 2×2: сруб из брёвен, шкуры, костяные тотемы. Грубее дворцовой казармы."""
	R = random.Random(401)
	w, d, wall_h = 3.2, 2.85, 1.85
	timber = mix(P.wood, P.bark, 0.42)
	parts = camp_log_walls(w, d, wall_h, timber, 402, r=0.12)
	parts += camp_hide_roof(w + 0.35, d + 0.45, wall_h - 0.05, 1.25, seed=403)
	# сдвиг назад: двор перед входом +Y
	off = (0.0, -0.55, 0.0)
	for o in parts:
		move(o, at=off)
	fy = off[1] + d / 2
	# тёмный проём и дощатая дверь
	parts.append(slab((1.05, 0.08, 1.55), at=(0.1, fy + 0.01, 0.05), col=mix(P.black, P.wood_dark, 0.35), base=True))
	for i in range(3):
		parts.append(plank((0.28, 0.05, 1.45), at=(-0.28 + i * 0.3, fy + 0.05, 0.08), col=mix(P.wood_dark, P.bark, 0.2 + 0.1 * i), base=True, bevel=0.015))
	parts.append(log((-0.55, fy + 0.06, 1.55), (0.75, fy + 0.06, 1.55), 0.05, col=P.wood_dark, seg=5))
	# частокольные колья по углам фасада
	for sx in (-1, 1):
		parts.append(camp_stake(sx * (w / 2 - 0.05) + off[0], fy + 0.18, R.uniform(2.35, 2.55),
			lean=(sx * R.uniform(0.02, 0.06), R.uniform(0.02, 0.05)), col=mix(P.wood_dark, P.bark, 0.3)))
	# тотемы и череп над входом
	parts += camp_bone_totem((-1.55, fy + 0.35, 0), h=2.55, seed=11)
	parts += camp_bone_totem((1.6, -1.7, 0), h=2.2, seed=12)
	parts.append(sphere(0.14, at=(0.1, fy + 0.12, 1.78), col=P.bone, scale=(1.0, 1.1, 0.95), seg=7))
	# шкура-знамя
	parts.append(log((1.35, off[1] + 0.2, wall_h + 0.9), (1.4, off[1] + 0.15, 3.15), 0.04, col=P.wood_dark, seg=5))
	for j in range(3):
		for i in range(2):
			tone = mix(P.roof_red, P.black, 0.2 + 0.15 * j)
			parts.append(raw([
				(1.2 + i * 0.28, off[1] + 0.18, 3.05 - j * 0.28),
				(1.48 + i * 0.28, off[1] + 0.18, 3.05 - j * 0.28),
				(1.45 + i * 0.28, off[1] + 0.2, 2.78 - j * 0.28 - R.uniform(0, 0.08)),
				(1.15 + i * 0.28, off[1] + 0.2, 2.78 - j * 0.28 - R.uniform(0, 0.08)),
			], [(0, 1, 2, 3)], col=tone, smooth=10))
	# штабель копий у стены
	for k in range(4):
		parts.append(log((-1.4 + k * 0.08, fy + 0.45, 0.05), (-1.35 + k * 0.08, fy + 0.55, 1.6 + 0.1 * (k % 2)), 0.03, col=mix(P.wood, P.wood_light, 0.2), seg=4))
	return fit_plot(on_ground(join(parts, "camp_barracks")), half=2.0)


@model("camp_workshop", 6000)
def camp_workshop():
	"""Открытая мастерская лагеря: навес-Г и кузня на воздухе. Сверху — не сплошной прямоугольник."""
	R = random.Random(411)
	parts = []
	# Г-образный навес: длинное крыло вдоль X, короткое вдоль −Y; двор открыт на +Y/+X
	posts = [(-1.55, -1.55), (1.55, -1.55), (-1.55, 0.85), (0.45, -1.55), (0.45, 0.85), (-1.55, -0.35)]
	for i, (px, py) in enumerate(posts):
		h = 2.85 if py < -0.5 else 2.55
		parts.append(plank((0.14, 0.14, h), at=(px, py, 0), col=mix(P.wood_dark, P.bark, 0.25), base=True, bevel=0.02))
		parts.append(block((0.28, 0.28, 0.12), at=(px, py, 0), col=mix(P.stone, P.dirt, 0.3), seed=20 + i, bevel=0.03))
	# балки каркаса
	zh = 2.75
	for a, b in (((-1.55, -1.55), (1.55, -1.55)), ((-1.55, -1.55), (-1.55, 0.85)), ((0.45, -1.55), (0.45, 0.85)), ((-1.55, 0.85), (0.45, 0.85)), ((-1.55, -0.35), (0.45, -0.35))):
		za = zh if a[1] < -0.8 else zh - 0.25
		zb = zh if b[1] < -0.8 else zh - 0.25
		parts.append(beam((a[0], a[1], za), (b[0], b[1], zb), 0.1, 0.12, col=DK))
	# крыша из шкур: два ската Г-образно, конёк ~3 м
	def hide_panel(p00, p10, p01, p11, seed):
		Rr = random.Random(seed)
		tone = mix(C.hide, Rr.choice((C.hide_dark, P.leather, P.thatch, P.wood_dark)), Rr.uniform(0.1, 0.4))
		return raw([p00, p10, p11, p01], [(0, 1, 2, 3)], col=tone, smooth=15)

	# заднее крыло (вдоль X, скат к −Y)
	for i in range(4):
		for j in range(3):
			u0, u1 = i / 4, (i + 1) / 4
			v0, v1 = j / 3, (j + 1) / 3
			x0, x1 = lerp(-1.7, 1.7, u0), lerp(-1.7, 1.7, u1)
			y0, y1 = lerp(-1.7, -0.05, v0), lerp(-1.7, -0.05, v1)
			z0 = lerp(2.95, 2.45, v0) + R.uniform(-0.02, 0.03)
			z1 = lerp(2.95, 2.45, v1) + R.uniform(-0.02, 0.03)
			parts.append(hide_panel((x0, y0, z0), (x1, y0, z0), (x0, y1, z1), (x1, y1, z1), 50 + i * 5 + j))
	# боковое крыло (вдоль Y у −X) — длиннее, чтобы сверху читалось Г
	for i in range(2):
		for j in range(4):
			u0, u1 = i / 2, (i + 1) / 2
			v0, v1 = j / 4, (j + 1) / 4
			x0, x1 = lerp(-1.7, 0.0, u0), lerp(-1.7, 0.0, u1)
			y0, y1 = lerp(-0.05, 1.0, v0), lerp(-0.05, 1.0, v1)
			z0 = lerp(2.85, 2.4, u0) + R.uniform(-0.02, 0.03)
			z1 = lerp(2.85, 2.4, u1) + R.uniform(-0.02, 0.03)
			parts.append(hide_panel((x0, y0, z0), (x1, y0, z1), (x0, y1, z0), (x1, y1, z1), 80 + i * 5 + j))
	# горн-очаг в открытом дворе (+Y/+X)
	cx, cy = 1.15, 1.15
	for k in range(7):
		a = math.tau * k / 7 + 0.2
		parts.append(block((0.28, 0.22, 0.35 + 0.08 * (k % 2)), at=(cx + math.cos(a) * 0.55, cy + math.sin(a) * 0.45, 0),
			col=mix(P.stone, P.stone_dark, 0.2 * (k % 3)), seed=60 + k, bevel=0.03, rot=(0, 0, R.uniform(-20, 20))))
	g = glow("camp_forge", C.ember, 2.5)
	parts.append(lathe([(0.28, 0.0), (0.18, 0.08), (0.0, 0.12)], at=(cx, cy, 0.38), col=C.ember, seg=7, mat=g, smooth=0, cap=False))
	parts.append(flames((cx, cy, 0.42), r=0.14, h=0.32, n=3, seed=7, name="camp_forge_fire", strength=5.0))
	# наковальня и колода
	parts.append(anvil((0.2, 1.45, 0), yaw=-25))
	parts.append(plank((0.9, 0.45, 0.12), at=(-0.85, 1.35, 0.55), col=mix(P.wood, P.wood_dark, 0.3), bevel=0.02))
	for sx in (-1, 1):
		parts.append(plank((0.1, 0.1, 0.55), at=(-0.85 + sx * 0.32, 1.35 + sx * 0.08, 0), col=DK, base=True, bevel=0.015))
	# инструменты и заготовки
	parts.append(beam((-0.65, 1.5, 0.7), (-0.15, 1.65, 0.72), 0.03, 0.03, col=P.wood_light))
	parts.append(slab((0.12, 0.08, 0.08), at=(-0.65, 1.5, 0.72), col=mix(P.iron, P.steel, 0.3), mat=METAL()))
	for k in range(3):
		parts.append(slab((0.05, 0.7, 0.05), at=(1.55 + 0.06 * k, 0.25 + 0.1 * k, 0.03), rot=(0, 0, 70 + 8 * k), col=mix(P.iron, P.black, 0.2), mat=METAL()))
	parts.append(barrel(0.22, 0.55, at=(-1.15, 1.05, 0), seed=9))
	# кол с костью у края навеса
	parts += camp_bone_totem((-1.75, 1.15, 0), h=2.55, seed=19)
	return fit_plot(on_ground(join(parts, "camp_workshop")), half=2.0)


@model("camp_palisade", 3500)
def camp_palisade():
	"""Сегмент частокола на две клетки (~4 м по X, высота ~2.6). Плотный ряд заострённых брёвен —
	читает и по оси, и под 45°, в отличие от тонкого двора fence."""
	R = random.Random(421)
	parts = []
	# плотный строй кольев вдоль X; второй ряд даёт толщину под 45°
	n = 16
	xs = [lerp(-1.95, 1.95, i / (n - 1)) for i in range(n)]
	for i, x in enumerate(xs):
		h = 2.3 + R.uniform(0.0, 0.4)
		lean = (R.uniform(-0.04, 0.04), R.uniform(-0.03, 0.08))
		y = 0.1 if i % 2 else -0.06
		tone = mix(P.wood, R.choice((P.wood_dark, P.bark, P.thatch)), R.uniform(0.15, 0.45))
		p = camp_stake(x, y, h, lean=lean, col=tone, seg=6)
		paint_grad(p, mix(tone, P.black, 0.35), mix(tone, P.wood_light, 0.25))
		parts.append(p)
		# задний ряд почти у каждого кола — сплошная лента, не «расчёска» под углом
		if i % 2 == 0:
			p2 = camp_stake(x + R.uniform(-0.04, 0.04), y - 0.28, h * R.uniform(0.82, 0.96),
				lean=(R.uniform(-0.03, 0.03), R.uniform(-0.07, -0.01)), col=mix(tone, P.black, 0.18), seg=5)
			parts.append(p2)
	# поперечины-лаги
	for z, yoff in ((0.7, 0.02), (1.45, -0.02), (2.0, 0.01)):
		parts.append(log((-2.0, yoff, z + R.uniform(-0.04, 0.04)), (2.0, yoff, z + R.uniform(-0.04, 0.04)),
			0.055, col=mix(P.wood_dark, P.bark, 0.25), seg=6, r2=0.045, end=C.cut))
	# верёвочные обвязки
	for x in (-1.2, 0.0, 1.2):
		for z in (0.7, 1.45):
			parts.append(coil((x, -0.05, z - 0.05), (x, 0.08, z + 0.05), 0.1, turns=2, col=P.rope, seg=5, thick=0.02))
	# черепа на крайних кольях
	parts.append(sphere(0.11, at=(-1.85, 0.05, 2.55), col=P.bone, scale=(1.0, 1.1, 0.9), seg=6))
	parts.append(sphere(0.1, at=(1.9, -0.02, 2.48), col=mix(P.bone, P.thatch, 0.2), scale=(0.95, 1.05, 0.9), seg=6))
	return on_ground(join(parts, "camp_palisade"))


@model("camp_hauler", 4500)
def camp_hauler():
	"""Барак носильщиков: низкий навес, мешки и тачка. Ниже казармы и без костяных тотемов."""
	w, d, wall_h = 2.7, 2.35, 1.15
	timber = mix(P.wood, P.thatch, 0.25)
	parts = camp_log_walls(w, d, wall_h, timber, 432, r=0.1)
	parts += camp_hide_roof(w + 0.2, d + 0.3, wall_h - 0.02, 0.72, seed=433)
	off = (0.0, -0.35, 0.0)
	for o in parts:
		move(o, at=off)
	fy = off[1] + d / 2
	# широкий низкий проём, не дверь казармы
	parts.append(slab((1.35, 0.06, 0.95), at=(0.0, fy + 0.02, 0.02), col=mix(P.black, P.wood_dark, 0.4), base=True))
	for i, (x, y) in enumerate(((-0.85, fy + 0.45), (-0.45, fy + 0.62), (0.55, fy + 0.5), (0.95, fy + 0.7))):
		parts.append(sphere(0.22, at=(x, y, 0.16), col=mix(C.hide, P.thatch, 0.12 * i), scale=(1.05, 0.85, 0.75), seg=6))
	parts.append(plank((0.7, 0.42, 0.06), at=(1.15, fy + 0.15, 0.42), rot=(18, 0, 0), col=mix(P.wood, P.wood_light, 0.2), bevel=0.01))
	for sx in (-1, 1):
		parts.append(plank((0.06, 0.06, 0.42), at=(1.15 + sx * 0.28, fy + 0.05, 0.0), col=P.wood_dark, base=True, bevel=0.01))
	parts.append(sphere(0.12, at=(1.15, fy + 0.48, 0.12), col=P.wood_dark, scale=(0.35, 1.0, 1.0), seg=6))
	parts.append(barrel(0.2, 0.48, at=(-1.05, off[1] - 0.2, 0), seed=3))
	parts.append(barrel(0.16, 0.4, at=(-0.7, off[1] + 0.15, 0), seed=4))
	parts.append(log((-1.35, fy + 0.1, 0.0), (-1.35, fy + 0.1, 1.7), 0.05, col=P.wood_dark, seg=5))
	parts.append(coil((-1.35, fy + 0.05, 1.15), (-1.35, fy + 0.2, 1.15), 0.16, turns=2, col=P.rope, seg=5, thick=0.02))
	return fit_plot(on_ground(join(parts, "camp_hauler")), half=2.0)


@model("camp_watch", 5000)
def camp_watch():
	"""Дозор лагеря: открытый бревенчатый помост. Не каменная вышка замка."""
	R = random.Random(441)
	parts = []
	posts = ((-0.72, -0.72), (0.72, -0.72), (-0.72, 0.72), (0.72, 0.72))
	for i, (x, y) in enumerate(posts):
		h = 4.55 + R.uniform(-0.04, 0.06)
		parts.append(log((x, y, -0.05), (x + R.uniform(-0.03, 0.03), y, h), 0.09, col=mix(P.wood_dark, P.bark, 0.3), seg=6, end=C.cut))
		parts.append(block((0.32, 0.32, 0.14), at=(x, y, 0), col=mix(P.stone, P.dirt, 0.35), seed=30 + i, bevel=0.02))
	z = 3.45
	parts.append(plank((1.7, 1.7, 0.08), at=(0, 0, z), col=mix(P.wood, P.wood_dark, 0.2), bevel=0.01))
	for x in (-0.7, 0.0, 0.7):
		parts.append(beam((-0.85, x, z - 0.08), (0.85, x, z - 0.08), 0.08, 0.1, col=P.wood_dark))
	for x0, y0, x1, y1 in ((-0.78, -0.78, 0.78, -0.78), (-0.78, 0.78, 0.78, 0.78), (-0.78, -0.78, -0.78, 0.55)):
		parts.append(log((x0, y0, z + 0.85), (x1, y1, z + 0.85), 0.04, col=P.wood, seg=5))
	for i in range(8):
		t = i / 7.0
		parts.append(beam((-0.22, 0.85 + t * 0.7, 0.15 + t * (z - 0.1)), (0.22, 0.85 + t * 0.7, 0.15 + t * (z - 0.1)), 0.08, 0.04, col=mix(P.wood, P.wood_light, 0.15)))
	parts.append(log((-0.28, 0.9, 0.0), (-0.28, 1.45, z), 0.045, col=P.wood_dark, seg=5))
	parts.append(log((0.28, 0.9, 0.0), (0.28, 1.45, z), 0.045, col=P.wood_dark, seg=5))
	rise = 1.2
	for sy in (-1, 1):
		parts.append(raw([
			(-0.95, sy * 0.95, z + 0.12),
			(0.95, sy * 0.95, z + 0.12),
			(0.12 * sy, 0.0, z + 0.12 + rise),
			(-0.12 * sy, 0.0, z + 0.12 + rise),
		], [(0, 1, 2, 3)], col=mix(C.hide, P.leather_dark, 0.25), smooth=12))
	parts.append(log((-1.0, 0, z + 0.15 + rise), (1.0, 0, z + 0.15 + rise), 0.05, col=P.wood_dark, seg=5))
	parts.append(log((0.55, -0.2, z + 0.1), (0.55, -0.2, z + 1.45), 0.035, col=P.wood_dark, seg=5))
	parts.append(sphere(0.1, at=(0.55, -0.05, z + 1.35), col=P.bone, scale=(0.7, 1.3, 0.7), seg=6))
	return fit_plot(on_ground(join(parts, "camp_watch")), half=2.0)


@model("camp_builder", 5000)
def camp_builder():
	"""Дом строителя: тесная изба и открытые леса со штабелем досок. Не казарма и не барак."""
	R = random.Random(451)
	w, d, wall_h = 2.15, 1.85, 1.55
	timber = mix(P.wood, P.wood_light, 0.18)
	parts = camp_log_walls(w, d, wall_h, timber, 452, r=0.09)
	hx = w / 2 + 0.15
	hy = d / 2 + 0.15
	rise = 0.85
	for sy in (-1, 1):
		for i in range(4):
			u0, u1 = i / 4.0, (i + 1) / 4.0
			x0 = -hx + u0 * (w + 0.3)
			x1 = -hx + u1 * (w + 0.3)
			tone = mix(P.wood, P.wood_dark, 0.15 + 0.1 * (i % 2))
			parts.append(raw([
				(x0, sy * hy, wall_h),
				(x1, sy * hy, wall_h),
				(x1 * 0.12, 0.0, wall_h + rise),
				(x0 * 0.12, 0.0, wall_h + rise),
			], [(0, 1, 2, 3)], col=tone, smooth=8))
	off = (0.15, -0.2, 0.0)
	for o in parts:
		move(o, at=off)
	for x in (-0.85, 0.3):
		parts.append(log((x, 1.15, 0.0), (x, 1.15, 2.35), 0.06, col=P.wood_dark, seg=5, end=C.cut))
		parts.append(log((x, 1.6, 0.0), (x, 1.6, 2.15), 0.05, col=mix(P.wood, P.bark, 0.3), seg=5))
	parts.append(plank((1.45, 0.5, 0.06), at=(-0.28, 1.38, 1.35), col=mix(P.wood, P.wood_light, 0.25), bevel=0.01))
	parts.append(beam((-0.85, 1.15, 2.2), (0.3, 1.6, 2.05), 0.06, 0.06, col=P.wood))
	for i in range(4):
		parts.append(plank((1.15, 0.18, 0.05), at=(-1.15, -0.55 + i * 0.08, 0.04 + i * 0.05), rot=(0, 0, R.uniform(-4, 4)), col=mix(P.wood_light, P.wood, 0.2 * (i % 2)), bevel=0.008))
	parts.append(beam((-0.15, 0.85, 0.15), (0.4, 1.05, 0.55), 0.05, 0.05, col=P.wood_dark))
	parts.append(beam((0.4, 0.85, 0.15), (-0.15, 1.05, 0.55), 0.05, 0.05, col=P.wood_dark))
	parts.append(plank((0.7, 0.1, 0.04), at=(0.12, 0.95, 0.55), col=P.wood_light, bevel=0.008))
	return fit_plot(on_ground(join(parts, "camp_builder")), half=2.0)


SHEETS = [
    ("bld_forge", ["forge"], dict(yaw=28)),
    ("bld_workshop", ["workshop"], dict(yaw=28)),
    ("bld_infirmary", ["infirmary"], dict(yaw=28)),
    ("bld_storehouse", ["storehouse"], dict(yaw=28)),
    ("bld_site", ["build_site"], dict(yaw=28)),
    ("bld_sword", ["barracks_sword"], dict(yaw=28, pitches=(26, 64))),
    ("bld_bow", ["barracks_bow"], dict(yaw=28, pitches=(26, 64))),
    ("bld_musket", ["barracks_musket"], dict(yaw=28, pitches=(26, 64))),
    ("bld_hut", ["hut"], dict(yaw=28, pitches=(26, 64))),
    ("bld_quarry", ["quarry"], dict(yaw=28, pitches=(26, 55))),
    ("bld_hut_big", ["hut_big"], dict(yaw=28, pitches=(26, 64))),
    ("bld_mage", ["mage_tower"], dict(yaw=28, pitches=(26, 64))),
    ("bld_mill", ["mill"], dict(yaw=32, pitches=(22, 52))),
    ("bld_ruins", ["ruins_yard", "ruins_small"], dict(yaw=28, pitches=(26, 56), gap=1.6)),
    ("bld_camp", ["camp_barracks", "camp_workshop", "camp_palisade", "camp_hauler", "camp_watch", "camp_builder"], dict(yaw=28, pitches=(26, 55), gap=1.2)),
    ("bld_camp_45", ["camp_palisade"], dict(yaw=45, pitches=(30, 55), gap=0.8)),
]

run(SHEETS)
