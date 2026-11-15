"""Набор замка. Blender -b --factory-startup -P tools/blender/build_castle.py [-- preview] [-- only=wall_t1,tower]

Стены сложены из отдельных каменных блоков. В файле стены два набора узлов:
«whole» — стена одним куском (для целой стены) и «chunks/cNN» — те же блоки по
отдельности, каждый с опорой в своём центре (игра роняет их при повреждении).
Сегмент стены: длина 4 м вдоль X, толщина по Y, наружная сторона смотрит в +Y.
"""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *  # noqa: E402,F401,F403
from mathutils import Vector  # noqa: E402

SHOW = "preview" in sys.argv
ONLY = None
for arg in sys.argv:
    if arg.startswith("only="):
        ONLY = set(arg[5:].split(","))

GREY = ["#a39d92", "#979186", "#8d887e", "#a8a297", "#847f76", "#9c968a"]
PALE = ["#c6bfae", "#b9b2a2", "#cdc6b6", "#aea797", "#c0b8a6"]
ROW = 0.74
SLATE = "#46566e"
SLATE_DARK = "#35435a"


def tone(pal, rng, dark=0.0):
    col = rng.choice(pal)
    k = rng.uniform(-0.09, 0.07) - dark
    return mix(col, "#000000", -k) if k < 0 else mix(col, "#ffffff", k)


def block(size, at, col, bevel=0.045, moss=0.0, rot=(0, 0, 0)):
    ob = box(size, at=at, col=col, bevel=bevel, seg=1, smooth=30, rot=rot)
    top = mix(col, "#ffffff", 0.1)
    if moss > 0:
        paint_grad(ob, mix(col, P.moss, moss), col)
    else:
        paint_faces(ob, lambda c, n: top if n.z > 0.7 else None)
    return ob


def wedge(r_in, r_out, a0, a1, z0, z1, col, bevel=0.045, arc=3, moss=0.0):
    pts = [(r_out * math.cos(a0 + (a1 - a0) * i / arc), r_out * math.sin(a0 + (a1 - a0) * i / arc)) for i in range(arc + 1)]
    pts += [(r_in * math.cos(a1 - (a1 - a0) * i / arc), r_in * math.sin(a1 - (a1 - a0) * i / arc)) for i in range(arc + 1)]
    ob = prism(pts, z1 - z0, at=(0, 0, z0), col=col, bevel=bevel, seg=1, smooth=30)
    if moss > 0:
        paint_grad(ob, mix(col, P.moss, moss), col)
    else:
        top = mix(col, "#ffffff", 0.1)
        paint_faces(ob, lambda c, n: top if n.z > 0.7 else None)
    return ob


def center_of(ob):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for v in ob.data.vertices:
        lo = Vector((min(lo.x, v.co.x), min(lo.y, v.co.y), min(lo.z, v.co.z)))
        hi = Vector((max(hi.x, v.co.x), max(hi.y, v.co.y), max(hi.z, v.co.z)))
    return (lo + hi) * 0.5


def pack(name, chunks, core=None, extra_whole=None):
    """Собрать модель из блоков: узел whole + узлы chunks/cNN."""
    root = empty(name)
    whole_parts = [copy(c) for c in chunks]
    if core:
        whole_parts += core
    if extra_whole:
        whole_parts += extra_whole
    whole = join(whole_parts, "whole")
    parent(whole, root)
    holder = empty("chunks")
    parent(holder, root)
    ordered = sorted(chunks, key=lambda c: -center_of(c).z)
    for i, c in enumerate(ordered):
        named(c, "c%02d" % i)
        pivot(c, center_of(c))
        parent(c, holder)
    return root, whole


def courses(rows, pal, rng, thick, length=4.0, z0=0.0, plinth=True):
    """Ряды кладки для сегмента стены."""
    out = []
    z = z0
    for r in range(rows):
        if r % 2 == 0:
            cuts = [0.0, length / 3, 2 * length / 3, length]
        else:
            cuts = [0.0, length / 6, length / 2, 5 * length / 6, length]
        first = plinth and r == 0
        for a, b in zip(cuts, cuts[1:]):
            th = thick + (0.36 if first else 0.0) + rng.uniform(-0.035, 0.035)
            col = tone(pal, rng, dark=0.05 if r < 2 else 0.0)
            out.append(block((b - a - 0.02, th, ROW - 0.02), ((a + b) / 2 - length / 2, 0, z + ROW / 2), col, moss=0.5 if first else (0.2 if r == 1 else 0.0)))
        z += ROW
    return out, z


def parapet(z, pal, rng, thick, cap=None, length=4.0, merlon_h=0.9):
    """Зубцы на наружной кромке и низкий бортик на внутренней."""
    out = []
    y = thick / 2 - 0.27
    for cx in (-length / 4, length / 4):
        out.append(block((length / 2 - 0.02, 0.56, 0.46), (cx, y, z + 0.23), tone(pal, rng)))
        out.append(block((1.12, 0.6, merlon_h), (cx, y, z + 0.46 + merlon_h / 2), tone(pal, rng), bevel=0.06))
        if cap:
            out.append(block((1.22, 0.7, 0.14), (cx, y, z + 0.46 + merlon_h + 0.07), cap, bevel=0.03))
        out.append(block((length / 2 - 0.02, 0.3, 0.3), (cx, -thick / 2 + 0.15, z + 0.15), tone(pal, rng, 0.04)))
    return out


def hoarding(z, rng, thick, length=4.0):
    """Деревянная боевая галерея второго яруса с крышей."""
    out = []
    front = thick / 2 + 0.75
    for cx in (-1.5, -0.5, 0.5, 1.5):
        out.append(block((0.2, thick + 1.5, 0.2), (cx, 0.35, z + 0.1), mix(P.wood_dark, "#000000", rng.uniform(0, 0.2)), bevel=0.02))
    for i in range(5):
        cx = -length / 2 + 0.4 + i * 0.8
        col = mix(P.wood, P.wood_dark, rng.uniform(0.0, 0.7))
        out.append(block((0.78, 0.09, 1.25), (cx, front, z + 0.2 + 0.62), col, bevel=0.02))
    out.append(block((length - 0.02, 0.14, 0.14), (0, front, z + 1.5), P.wood_dark, bevel=0.02))
    out.append(block((length - 0.02, 0.14, 0.14), (0, -thick / 2 + 0.1, z + 1.5), P.wood_dark, bevel=0.02))
    for cx in (-length / 2 + 0.12, length / 2 - 0.12):
        out.append(block((0.16, 0.16, 1.4), (cx, -thick / 2 + 0.1, z + 0.8), P.wood_dark, bevel=0.02))
    # двускатная крыша
    ridge_y = (front - thick / 2 + 0.1) / 2
    half = (front + thick / 2) / 2 + 0.35
    for side in (-1.0, 1.0):
        for i in range(4):
            cx = -length / 2 + 0.5 + i * 1.0
            col = mix(SLATE, SLATE_DARK, rng.uniform(0.0, 1.0))
            out.append(block((0.98, half * 1.12, 0.09), (cx, ridge_y + side * half * 0.5, z + 1.86), col, bevel=0.02, rot=(-side * 27, 0, 0)))
    out.append(block((length - 0.02, 0.16, 0.14), (0, ridge_y, z + 2.14), SLATE_DARK, bevel=0.03))
    return out


def wall(name, rows, pal, seed, thick=1.6, tier2=False, cap=None):
    reset()
    rng = random.Random(seed)
    chunks, top = courses(rows, pal, rng, thick)
    chunks += parapet(top, pal, rng, thick, cap=cap, merlon_h=0.9 if not tier2 else 0.55)
    if tier2:
        chunks += hoarding(top, rng, thick)
    core = [box((3.96, thick - 0.14, top - 0.06), at=(0, 0, top / 2), col="#3a3835", bevel=0.0)]
    root, whole = pack(name, chunks, core)
    if SHOW:
        preview(name, [whole], yaw=28, pitch=30)
    export(name, root)
    return top


def rubble(name, pal, seed):
    reset()
    rng = random.Random(seed)
    parts = []
    for i in range(13):
        sx = rng.uniform(0.6, 1.25)
        size = (sx, rng.uniform(0.5, 0.9), rng.uniform(0.35, 0.65))
        at = (rng.uniform(-1.7, 1.7), rng.uniform(-0.9, 0.9), rng.uniform(0.12, 0.5) if i < 9 else rng.uniform(0.5, 0.85))
        parts.append(block(size, at, tone(pal, rng, 0.08), rot=(rng.uniform(-28, 28), rng.uniform(-28, 28), rng.uniform(0, 180)), moss=0.0))
    for i in range(7):
        parts.append(rock(rng.uniform(0.18, 0.34), at=(rng.uniform(-1.9, 1.9), rng.uniform(-1.1, 1.1), 0.0), col=tone(pal, rng, 0.1), seed=seed + i, sub=1))
    parts.append(lathe([(1.9, 0.0), (1.5, 0.16), (0.0, 0.3)], col=mix(P.dirt, "#6a665f", 0.5), seg=14, scale=(1.05, 0.62, 1.0), smooth=180))
    ob = join(parts, name)
    if SHOW:
        preview(name, [ob], yaw=28, pitch=35)
    export(name, ob)


def ring(r, z0, z1, n, pal, rng, th=0.75, offset=0.0, dark=0.0, moss=0.0, gap=0.012, arc=3):
    out = []
    step = math.tau / n
    for i in range(n):
        a0 = offset + i * step + gap
        a1 = offset + (i + 1) * step - gap
        out.append(wedge(r - th, r + rng.uniform(-0.025, 0.025), a0, a1, z0, z1 - 0.02, tone(pal, rng, dark), moss=moss, arc=arc))
    return out


def round_tower(name, r, rows, pal, seed, n=12, roof=None, slits=True, door=True, merlons=8):
    reset()
    rng = random.Random(seed)
    parts = []
    z = 0.0
    for row in range(rows):
        flare = 0.34 if row == 0 else (0.16 if row == 1 else 0.0)
        parts += ring(r + flare, z, z + ROW, n, pal, rng, offset=(math.pi / n if row % 2 else 0.0), dark=0.05 if row < 2 else 0.0, moss=0.5 if row == 0 else (0.2 if row == 1 else 0.0))
        z += ROW
    parts += ring(r + 0.22, z, z + 0.36, n, pal, rng, th=0.9, offset=math.pi / n, dark=0.07)
    z += 0.36
    floor_z = z
    parts.append(cyl(r + 0.1, 0.16, at=(0, 0, z - 0.08), col=mix(rng.choice(pal), "#000000", 0.22), seg=n * 2))
    parts.append(cyl(r - 0.6, z - 0.3, at=(0, 0, 0), col="#3a3835", seg=n * 2, base=True))
    if roof is None:
        parts += ring(r + 0.24, z, z + 0.5, n, pal, rng, th=0.55, offset=0.0)
        step = math.tau / merlons
        for i in range(merlons):
            a = i * step
            parts.append(wedge(r + 0.24 - 0.58, r + 0.26, a - step * 0.27, a + step * 0.27, z + 0.5, z + 1.4, tone(pal, rng), bevel=0.06))
    else:
        parts += ring(r + 0.26, z, z + 0.42, n, pal, rng, th=0.6, offset=0.0, dark=0.03)
        eave = r + 0.62
        h = r * 2.3
        cone_ob = lathe([(eave, z + 0.36), (eave * 0.97, z + 0.5), (eave * 0.5, z + 0.5 + h * 0.52), (0.07, z + 0.5 + h), (0.0, z + 0.52 + h)], col=roof, seg=n * 2, smooth=60)
        paint_grad(cone_ob, mix(roof, "#000000", 0.25), mix(roof, "#ffffff", 0.12))
        parts.append(cone_ob)
        parts.append(sphere(0.13, at=(0, 0, z + 0.6 + h), col=P.gold, mat=METAL(), seg=10))
        parts.append(cone(0.05, 0.5, at=(0, 0, z + 0.66 + h), col=P.gold, mat=METAL(), seg=8))
    if slits:
        for level in (0.36, 0.68):
            for k in range(4):
                a = math.pi / 4 + k * math.pi / 2 + (0.3 if level > 0.5 else 0.0)
                zz = floor_z * level
                parts.append(box((0.16, 0.5, 1.0), at=((r + 0.02) * math.cos(a), (r + 0.02) * math.sin(a), zz), col="#1e1c1c", bevel=0.0, rot=(0, 0, math.degrees(a) + 90)))
                parts.append(box((0.6, 0.5, 0.18), at=((r + 0.03) * math.cos(a), (r + 0.03) * math.sin(a), zz + 0.6), col=mix(rng.choice(pal), "#ffffff", 0.12), bevel=0.03, rot=(0, 0, math.degrees(a) + 90)))
    if door:
        parts.append(box((1.1, 0.3, 1.9), at=(0, -r - 0.02, 0.95), col=P.wood_dark, bevel=0.04))
        parts.append(box((1.36, 0.3, 0.24), at=(0, -r - 0.06, 2.0), col=mix(rng.choice(pal), "#ffffff", 0.12), bevel=0.04))
        for zz in (0.5, 1.4):
            parts.append(box((1.14, 0.34, 0.1), at=(0, -r - 0.03, zz), col=P.iron, bevel=0.01, mat=METAL()))
    ob = join(parts, name)
    print("TOWER %s platform z=%.2f" % (name, floor_z))
    if SHOW:
        preview(name, [ob], yaw=30, pitch=28)
    export(name, ob)
    return floor_z


def shell(x0, x1, y0, y1, z0, rows, pal, rng, th=0.62, quoin=None, moss_base=True, faces="nsew"):
    """Стены прямоугольной башни из блоков: только наружный слой."""
    out = []
    quoin = quoin or pal
    z = z0
    for row in range(rows):
        flare = 0.16 if (row == 0 and moss_base) else 0.0
        moss = 0.5 if (row == 0 and moss_base) else 0.0
        odd = row % 2
        for face in faces:
            if face in "ns":
                a, b = x0, x1
            else:
                a, b = y0 + th, y1 - th
            span = b - a
            count = max(int(round(span / 1.15)), 2)
            cuts = [a + span * i / count for i in range(count + 1)]
            if odd:
                cuts = [a] + [a + span * (i + 0.5) / count for i in range(count)] + [b]
            for i, (c0, c1) in enumerate(zip(cuts, cuts[1:])):
                corner = face in "ns" and (i == 0 or i == len(cuts) - 2)
                col = tone(quoin if corner else pal, rng, 0.05 if row < 2 else 0.0)
                mid = (c0 + c1) / 2
                ln = c1 - c0 - 0.02
                depth = th + flare + rng.uniform(-0.03, 0.03)
                if face == "n":
                    out.append(block((ln, depth, ROW - 0.02), (mid, y1 - th / 2 + flare / 2, z + ROW / 2), col, moss=moss))
                elif face == "s":
                    out.append(block((ln, depth, ROW - 0.02), (mid, y0 + th / 2 - flare / 2, z + ROW / 2), col, moss=moss))
                elif face == "e":
                    out.append(block((depth, ln, ROW - 0.02), (x1 - th / 2 + flare / 2, mid, z + ROW / 2), col, moss=moss))
                else:
                    out.append(block((depth, ln, ROW - 0.02), (x0 + th / 2 - flare / 2, mid, z + ROW / 2), col, moss=moss))
        z += ROW
    return out, z


def battlement(x0, x1, y0, y1, z, pal, rng, cap=None, over=0.2):
    """Выступающий пояс и зубцы по периметру плоской крыши."""
    out = []
    X0, X1, Y0, Y1 = x0 - over, x1 + over, y0 - over, y1 + over
    out.append(block((X1 - X0, Y1 - Y0, 0.3), ((X0 + X1) / 2, (Y0 + Y1) / 2, z + 0.15), mix(rng.choice(pal), "#000000", 0.16), bevel=0.05))
    z += 0.3
    for face in "nsew":
        horiz = face in "ns"
        a, b = (X0, X1) if horiz else (Y0, Y1)
        span = b - a
        n = max(int(round(span / 1.25)), 2)
        if n % 2 == 0:
            n += 1
        w = span / n
        for i in range(n):
            mid = a + w * (i + 0.5)
            tall = i % 2 == 0
            h = 1.25 if tall else 0.42
            col = tone(pal, rng)
            if horiz:
                yy = Y1 - 0.26 if face == "n" else Y0 + 0.26
                out.append(block((w - 0.02, 0.52, h), (mid, yy, z + h / 2), col, bevel=0.055))
                if cap and tall:
                    out.append(block((w + 0.08, 0.62, 0.13), (mid, yy, z + h + 0.06), cap, bevel=0.03))
            else:
                if i == 0 or i == n - 1:
                    continue
                xx = X1 - 0.26 if face == "e" else X0 + 0.26
                out.append(block((0.52, w - 0.02, h), (xx, mid, z + h / 2), col, bevel=0.055))
                if cap and tall:
                    out.append(block((0.62, w + 0.08, 0.13), (xx, mid, z + h + 0.06), cap, bevel=0.03))
    return out, z


def heraldic(col, at, size=1.0, rot=(90, 0, 180)):
    r = 0.5 * size
    pts = [(-r * 0.8, r * 0.75), (r * 0.8, r * 0.75), (r * 0.8, -r * 0.1), (0, -r * 1.3), (-r * 0.8, -r * 0.1)]
    parts = [
        prism([(x * 1.12, y * 1.1) for x, y in pts], 0.06, col=P.gold, mat=METAL(), bevel=0.012),
        prism(pts, 0.1, col=col, bevel=0.012),
        sphere(r * 0.24, at=(0, 0.02, 0.1), col=P.gold, mat=METAL(), seg=10, scale=(1, 1, 0.5)),
    ]
    ob = join(parts, "shield")
    move(ob, at=at, rot=rot)
    return ob


def arch_blocks(half, spring, y, depth, pal, rng, n=9):
    """Клинчатые камни полукруглой арки в плоскости XZ."""
    out = []
    for i in range(n):
        a0 = math.pi * i / n
        a1 = math.pi * (i + 1) / n
        key = i == n // 2
        col = mix(P.gold, "#8a7a4a", 0.6) if key else tone(pal, rng, -0.04)
        r0, r1 = half, half + (0.75 if key else 0.6)
        pts = [(r1 * math.cos(a0), r1 * math.sin(a0)), (r1 * math.cos(a1), r1 * math.sin(a1)), (r0 * math.cos(a1), r0 * math.sin(a1)), (r0 * math.cos(a0), r0 * math.sin(a0))]
        ob = prism(pts, depth, col=col, bevel=0.04, seg=1, smooth=30)
        move(ob, at=(0, y + depth / 2, spring), rot=(90, 0, 0))
        out.append(ob)
    return out


def facade(x0, x1, z0, rows, y, depth, pal, rng, hole=None):
    """Плоская стена из блоков в плоскости XZ; hole(cx, cz) -> True пропускает блок."""
    out = []
    z = z0
    for row in range(rows):
        span = x1 - x0
        count = max(int(round(span / 1.1)), 2)
        cuts = [x0 + span * i / count for i in range(count + 1)]
        if row % 2:
            cuts = [x0] + [x0 + span * (i + 0.5) / count for i in range(count)] + [x1]
        for c0, c1 in zip(cuts, cuts[1:]):
            mid = (c0 + c1) / 2
            if hole and (hole(mid, z + ROW / 2) or hole(c0 + 0.1, z + ROW / 2) and hole(c1 - 0.1, z + ROW / 2)):
                continue
            out.append(block((c1 - c0 - 0.02, depth + rng.uniform(-0.03, 0.03), ROW - 0.02), (mid, y, z + ROW / 2), tone(pal, rng)))
        z += ROW
    return out, z


def gatehouse(name="gatehouse"):
    """Надвратная башня: 12 м по X, проём 4 м, две башни по бокам. Проход вдоль Y."""
    reset()
    rng = random.Random(77)
    parts = []
    tower_rows = 13
    for sx in (-1.0, 1.0):
        x0, x1 = (2.0, 6.0) if sx > 0 else (-6.0, -2.0)
        sh, top = shell(x0, x1, -2.5, 2.5, 0.0, tower_rows, GREY, rng, quoin=PALE)
        parts += sh
        parts.append(box((3.0, 4.0, top - 0.1), at=((x0 + x1) / 2, 0, (top - 0.1) / 2), col="#3a3835", bevel=0.0))
        bt, bz = battlement(x0, x1, -2.5, 2.5, top, GREY, rng, cap=SLATE)
        parts += bt
        parts.append(box((3.6, 4.6, 0.12), at=((x0 + x1) / 2, 0, bz - 0.02), col="#77736b", bevel=0.0))
        for zz in (3.0, 6.2):
            parts.append(box((0.2, 0.3, 1.1), at=((x0 + x1) / 2, 2.52, zz), col="#1e1c1c", bevel=0.0))
            parts.append(box((0.7, 0.34, 0.2), at=((x0 + x1) / 2, 2.55, zz + 0.66), col=mix(PALE[0], "#ffffff", 0.1), bevel=0.03))
        parts.append(heraldic(P.cloth_blue if sx < 0 else P.cloth_red, ((x0 + x1) / 2, 2.62, 4.75), 1.5))
    platform = tower_rows * ROW + 0.3
    half, spring = 2.0, 2.7

    def hole(cx, cz):
        if abs(cx) >= half:
            return False
        if cz < spring:
            return True
        return (cx * cx + (cz - spring) ** 2) < (half + 0.25) ** 2

    mid_rows = 10
    for y in (1.75, -1.75):
        fc, top = facade(-2.0, 2.0, 0.0, mid_rows, y, 0.6, GREY, rng, hole)
        parts += fc
        parts += arch_blocks(half, spring, y, 0.74, PALE, rng)
    top = mid_rows * ROW
    parts.append(box((4.0, 2.9, top - (spring + half) - 0.1), at=(0, 0, (top + spring + half) / 2), col="#35332f", bevel=0.0))
    bt, bz = battlement(-2.0, 2.0, -1.95, 1.95, top, GREY, rng, cap=SLATE, over=0.12)
    parts += bt
    parts.append(box((4.2, 4.0, 0.12), at=(0, 0, bz - 0.02), col="#77736b", bevel=0.0))
    # машикули над воротами
    for i in range(7):
        cx = -1.8 + i * 0.6
        parts.append(block((0.3, 0.5, 0.42), (cx, 2.2, top - 0.25), tone(PALE, rng), bevel=0.05))
    parts.append(block((4.3, 0.42, 0.3), (0, 2.3, top + 0.1), tone(GREY, rng, 0.1), bevel=0.05))
    # поднятая решётка
    for i in range(7):
        parts.append(box((0.09, 0.09, 1.5), at=(-1.5 + i * 0.5, 1.2, spring + 1.3), col=P.iron, bevel=0.01, mat=METAL()))
    for zz in (spring + 0.7, spring + 1.3):
        parts.append(box((3.4, 0.09, 0.09), at=(0, 1.2, zz), col=P.iron, bevel=0.01, mat=METAL()))
    for i in range(7):
        parts.append(cone(0.07, 0.22, at=(-1.5 + i * 0.5, 1.2, spring + 0.55), col=P.iron, seg=6, rot=(180, 0, 0), mat=METAL(), base=True))
    # полотнища между башнями
    for sx, col in ((-1.0, P.cloth_blue), (1.0, P.cloth_red)):
        cloth = box((0.9, 0.05, 2.3), at=(sx * 1.25, 2.12, spring + half + 1.75), col=col, bevel=0.015)
        paint_grad(cloth, mix(col, "#000000", 0.3), col)
        parts.append(cloth)
        parts.append(box((1.0, 0.07, 0.12), at=(sx * 1.25, 2.13, spring + half + 2.9), col=P.gold, bevel=0.02, mat=METAL()))
        parts.append(prism([(-0.45, 0), (0.45, 0), (0, -0.4)], 0.05, col=col, bevel=0.0))
        move(parts[-1], at=(sx * 1.25, 2.145, spring + half + 0.6), rot=(90, 0, 0))
    ob = join(parts, name)
    print("GATEHOUSE tower platform z=%.2f, mid top z=%.2f" % (platform, top + 0.3))
    if SHOW:
        preview(name, [ob], yaw=22, pitch=24)
        preview(name + "_top", [ob], yaw=10, pitch=55)
    export(name, ob)


def doors(name, half, height, plank_w=0.5, thick=0.24, arched=False):
    """Две створки. Узлы door_l и door_r с опорой на петлях; внутри — доски и оковки отдельными кусками."""
    reset()
    rng = random.Random(len(name) * 7)
    root = empty(name)
    for sx, tag in ((-1.0, "l"), (1.0, "r")):
        hinge = empty("door_" + tag, at=(sx * half, 0, 0))
        parent(hinge, root)
        n = max(int(round(half / plank_w)), 2)
        w = half / n
        idx = 0
        for i in range(n):
            cx = sx * (half - w * (i + 0.5))
            h = height
            if arched:
                d = abs(cx) / half
                h = height - half + math.sqrt(max(half * half * (1.0 - d * d), 0.02))
            col = mix(P.wood, P.wood_dark, rng.uniform(0.15, 0.8))
            pl = block((w - 0.02, thick, h), (cx, 0, h / 2 + 0.03), col, bevel=0.025)
            paint_grad(pl, mix(col, "#000000", 0.3), col)
            named(pl, "%s_p%d" % (tag, idx))
            idx += 1
            pivot(pl, center_of(pl))
            parent(pl, hinge)
        for k, zz in enumerate((height * 0.16, height * 0.47, height * 0.76)):
            band = box((half - 0.04, thick + 0.08, 0.2), at=(sx * half * 0.5, 0, zz), col=P.iron, bevel=0.02, mat=METAL())
            studs = [sphere(0.06, at=(sx * (0.22 + j * (half - 0.4) / max(n - 1, 1)), thick / 2 + 0.05, zz), col=P.steel, mat=METAL(), seg=8) for j in range(n)]
            band = join([band] + studs, "%s_b%d" % (tag, k))
            pivot(band, center_of(band))
            parent(band, hinge)
        ring_ob = lathe([(0.2, -0.03), (0.24, 0.0), (0.2, 0.03), (0.16, 0.0), (0.2, -0.03)], col=P.gold, mat=METAL(), seg=14, cap=False)
        move(ring_ob, at=(sx * 0.4, thick / 2 + 0.1, height * 0.42), rot=(90, 0, 0))
        named(ring_ob, "%s_ring" % tag)
        pivot(ring_ob, center_of(ring_ob))
        parent(ring_ob, hinge)
    if SHOW:
        preview(name, yaw=20, pitch=15)
    export(name, root)


def citadel_gate(name="cgate"):
    """Портал цитадели на место одного сегмента стены (4 м): проём 2.4 м."""
    reset()
    rng = random.Random(31)
    parts = []
    half, spring = 1.2, 2.3
    rows = 6

    def hole(cx, cz):
        if abs(cx) >= half:
            return False
        if cz < spring:
            return True
        return (cx * cx + (cz - spring) ** 2) < (half + 0.2) ** 2

    for y in (0.62, -0.62):
        fc, top = facade(-2.0, 2.0, 0.0, rows, y, 0.6, PALE, rng, hole)
        parts += fc
        parts += arch_blocks(half, spring, y, 0.74, GREY, rng, n=7)
    top = rows * ROW
    parts.append(box((3.9, 0.7, top - spring - half - 0.2), at=(0, 0, (top + spring + half + 0.2) / 2), col="#3a3835", bevel=0.0))
    for sx in (-1.0, 1.0):
        parts.append(box((0.75, 0.7, spring + 0.6), at=(sx * 1.6, 0, (spring + 0.6) / 2), col="#3a3835", bevel=0.0))
    bt, bz = battlement(-2.0, 2.0, -0.9, 0.9, top, PALE, rng, cap=SLATE, over=0.06)
    parts += bt
    parts.append(heraldic(P.gold, (0, 0.97, spring + half + 0.72), 0.9))
    for sx in (-1.0, 1.0):
        parts.append(lathe([(0.3, 0.0), (0.24, 0.3), (0.2, 2.4), (0.3, 2.6), (0.3, 2.75)], at=(sx * 1.72, 1.05, 0), col=tone(PALE, rng, -0.05), seg=12))
        parts.append(sphere(0.2, at=(sx * 1.72, 1.05, 2.95), col=P.crystal, seg=10, mat=glow("crystal", P.crystal, 4.0)))
    ob = join(parts, name)
    if SHOW:
        preview(name, [ob], yaw=22, pitch=22)
    export(name, ob)


def keep(name="keep"):
    """Донжон: 8 x 7 м, фасад смотрит в +Y."""
    reset()
    rng = random.Random(404)
    parts = []
    x0, x1, y0, y1 = -4.0, 4.0, -3.5, 3.5
    rows = 17
    sh, top = shell(x0, x1, y0, y1, 0.0, rows, PALE, rng, quoin=GREY)
    parts += sh
    parts.append(box((7.0, 6.0, top - 0.1), at=(0, 0, (top - 0.1) / 2), col="#3a3835", bevel=0.0))
    bt, bz = battlement(x0, x1, y0, y1, top, PALE, rng, cap=SLATE)
    parts += bt
    # шатровая крыша с флагом
    roof = lathe([(4.3, bz - 0.1), (4.2, bz + 0.3), (2.0, bz + 3.4), (0.12, bz + 5.6), (0.0, bz + 5.65)], col=SLATE, seg=4, rot=(0, 0, 45), scale=(0.98, 0.86, 1.0), smooth=20)
    paint_grad(roof, SLATE_DARK, mix(SLATE, "#ffffff", 0.15))
    parts.append(roof)
    parts.append(cyl(0.06, 2.6, at=(0, 0, bz + 5.6), col=P.wood_dark, seg=8, base=True))
    flag = box((1.7, 0.04, 0.95), at=(0.9, 0, bz + 7.5), col=P.gold, bevel=0.01)
    paint_grad(flag, P.cloth_blue, P.gold, axis=0)
    parts.append(flag)
    parts.append(sphere(0.14, at=(0, 0, bz + 8.25), col=P.gold, mat=METAL(), seg=10))
    # угловые башенки
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            cx, cy = sx * 4.0, sy * 3.5
            zb = top - 3.2
            parts.append(lathe([(0.0, zb - 1.2), (0.95, zb), (0.95, zb + 4.0), (1.1, zb + 4.15), (1.1, zb + 4.4)], at=(cx, cy, 0), col=tone(PALE, rng, -0.04), seg=14, smooth=40))
            cap_ob = lathe([(1.3, zb + 4.35), (0.62, zb + 5.7), (0.05, zb + 7.1), (0.0, zb + 7.12)], at=(cx, cy, 0), col=SLATE, seg=14, smooth=60)
            paint_grad(cap_ob, SLATE_DARK, mix(SLATE, "#ffffff", 0.15))
            parts.append(cap_ob)
            parts.append(sphere(0.1, at=(cx, cy, zb + 7.2), col=P.gold, mat=METAL(), seg=8))
            if sy > 0:
                parts.append(box((0.22, 0.3, 0.7), at=(cx, cy + 0.9, zb + 2.6), col=P.fire, bevel=0.0, mat=glow("window", "#ffc56a", 2.6)))
    # окна и портал на фасаде
    win = glow("window", "#ffc56a", 2.6)
    for zz in (5.2, 8.4):
        for cx in (-2.2, 0.0, 2.2):
            parts.append(box((0.62, 0.3, 1.3), at=(cx, y1 + 0.02, zz), col=P.fire, bevel=0.0, mat=win))
            parts.append(box((0.9, 0.36, 0.2), at=(cx, y1 + 0.06, zz + 0.78), col=mix(PALE[0], "#ffffff", 0.14), bevel=0.04))
            parts.append(box((0.9, 0.4, 0.16), at=(cx, y1 + 0.08, zz - 0.72), col=mix(GREY[0], "#000000", 0.1), bevel=0.04))
            parts.append(box((0.07, 0.34, 1.3), at=(cx, y1 + 0.04, zz), col=P.iron, bevel=0.0))
    parts.append(box((2.2, 0.36, 3.1), at=(0, y1 + 0.02, 1.55), col=P.wood_dark, bevel=0.04))
    for zz in (0.7, 1.6, 2.5):
        parts.append(box((2.24, 0.42, 0.14), at=(0, y1 + 0.03, zz), col=P.iron, bevel=0.01, mat=METAL()))
    parts += arch_blocks(1.15, 2.2, y1 - 0.1, 0.5, GREY, rng, n=7)
    for sx in (-1.0, 1.0):
        parts.append(block((0.55, 0.6, 2.2), (sx * 1.42, y1 + 0.12, 1.1), tone(GREY, rng), bevel=0.05))
    for i in range(3):
        h = 0.2 * (3 - i)
        parts.append(block((3.2 + i * 0.5, 0.55, h), (0, y1 + 0.5 + i * 0.5, h / 2), tone(PALE, rng, 0.05), bevel=0.04))
    parts.append(heraldic(P.cloth_blue, (-1.1, y1 + 0.34, 11.1), 1.9))
    parts.append(heraldic(P.cloth_red, (1.1, y1 + 0.34, 11.1), 1.9))
    # контрфорсы
    for cx in (-4.0, 4.0):
        for cy in (-1.4, 1.4):
            parts.append(block((0.9, 0.9, 6.5), (cx + (0.3 if cx > 0 else -0.3), cy, 3.25), tone(GREY, rng, 0.03), bevel=0.07))
            parts.append(block((0.6, 0.8, 1.1), (cx + (0.16 if cx > 0 else -0.16), cy, 7.0), tone(GREY, rng), bevel=0.07))
    ob = join(parts, name)
    if SHOW:
        preview(name, [ob], yaw=24, pitch=22)
        preview(name + "_top", [ob], yaw=8, pitch=55)
    export(name, ob)


def sanctuary(name="sanctuary"):
    """Святилище: ступенчатый помост, шесть колонн, кольцо-антаблемент, постамент под камень души."""
    reset()
    rng = random.Random(9)
    parts = []
    rune = glow("crystal", P.crystal, 4.0)
    parts.append(lathe([(3.3, 0.0), (3.3, 0.22), (3.2, 0.26), (2.75, 0.26), (2.75, 0.5), (2.66, 0.54), (0.0, 0.54)], col="#cfc8b8", seg=36, smooth=30))
    parts.append(lathe([(1.95, 0.545), (1.95, 0.56), (1.75, 0.56), (1.75, 0.545), (1.95, 0.545)], col="#8fa9b8", seg=36, cap=False))
    for i in range(12):
        a = i * math.tau / 12
        parts.append(box((0.5, 0.09, 0.03), at=(2.25 * math.cos(a), 2.25 * math.sin(a), 0.555), col=P.crystal, bevel=0.0, rot=(0, 0, math.degrees(a)), mat=rune))
    for i in range(6):
        a = math.pi / 6 + i * math.tau / 6
        cx, cy = 2.3 * math.cos(a), 2.3 * math.sin(a)
        col = tone(PALE, rng, -0.06)
        parts.append(lathe([(0.36, 0.5), (0.36, 0.72), (0.26, 0.82), (0.22, 2.1), (0.2, 3.5), (0.3, 3.64), (0.36, 3.7), (0.36, 3.86)], at=(cx, cy, 0), col=col, seg=12, smooth=40))
        parts.append(box((0.07, 0.07, 1.1), at=(cx * 0.93, cy * 0.93, 2.2), col=P.crystal, bevel=0.0, rot=(0, 0, math.degrees(a)), mat=rune))
    n = 18
    for i in range(n):
        a0 = i * math.tau / n + 0.012
        a1 = (i + 1) * math.tau / n - 0.012
        parts.append(wedge(2.0, 2.62, a0, a1, 3.86, 4.3, tone(PALE, rng, -0.03), arc=2))
    parts.append(lathe([(2.7, 4.3), (2.74, 4.36), (2.7, 4.46), (1.94, 4.46), (1.9, 4.36), (1.94, 4.3), (2.7, 4.3)], col=SLATE, seg=36, smooth=40, cap=False))
    for i in range(6):
        a = i * math.tau / 6
        parts.append(sphere(0.16, at=(2.32 * math.cos(a), 2.32 * math.sin(a), 4.62), col=P.gold, mat=METAL(), seg=10))
    parts.append(lathe([(0.95, 0.54), (0.95, 0.7), (0.7, 0.8), (0.55, 1.25), (0.72, 1.4), (0.78, 1.5), (0.0, 1.5)], col="#b9b2a2", seg=8, smooth=30))
    parts.append(lathe([(0.62, 1.5), (0.62, 1.53), (0.42, 1.53), (0.42, 1.5), (0.62, 1.5)], col=P.crystal, seg=8, mat=rune, cap=False))
    ob = join(parts, name)
    if SHOW:
        preview(name, [ob], yaw=24, pitch=26)
    export(name, ob)


def soul_stone(name="soul_stone"):
    """Камень души: большой кристалл и осколки вокруг. Каждый — отдельный узел (разлетаются при гибели)."""
    reset()
    mat = glow("soul", "#7fe9ff", 5.0)
    root = empty(name)
    core = lathe([(0.0, 0.0), (0.42, 0.55), (0.56, 1.25), (0.34, 2.0), (0.0, 2.5)], col=P.crystal, seg=6, smooth=0, mat=mat)
    named(core, "core")
    pivot(core, (0, 0, 1.25))
    parent(core, root)
    rng = random.Random(5)
    for i in range(6):
        a = i * math.tau / 6 + 0.4
        r = 0.95 + rng.uniform(-0.1, 0.15)
        h = rng.uniform(0.45, 0.8)
        zz = 0.9 + rng.uniform(-0.5, 0.7)
        sh = lathe([(0.0, 0.0), (0.12, h * 0.35), (0.09, h * 0.75), (0.0, h)], col=P.crystal, seg=5, smooth=0, mat=mat, rot=(rng.uniform(-18, 18), rng.uniform(-18, 18), rng.uniform(0, 90)))
        move(sh, at=(r * math.cos(a), r * math.sin(a), zz))
        named(sh, "shard%d" % i)
        pivot(sh, center_of(sh))
        parent(sh, root)
    if SHOW:
        preview(name, yaw=24, pitch=20)
    export(name, root)


def wanted(name):
    return ONLY is None or name in ONLY


if wanted("wall_t1"):
    print("WALL t1 top", wall("wall_t1", 6, GREY, 11))
if wanted("wall_t2"):
    print("WALL t2 top", wall("wall_t2", 9, GREY, 12, tier2=True))
if wanted("cwall"):
    print("WALL citadel top", wall("cwall", 5, PALE, 13, thick=1.4, cap=SLATE))
if wanted("wall_rubble"):
    rubble("wall_rubble", GREY, 21)
if wanted("tower"):
    round_tower("tower", 2.85, 11, GREY, 3)
if wanted("turret"):
    round_tower("turret", 1.45, 8, PALE, 4, n=9, roof=SLATE, door=False)
if wanted("gatehouse"):
    gatehouse()
if wanted("gate"):
    doors("gate", 2.0, 4.7, arched=True)
if wanted("cgate"):
    citadel_gate()
if wanted("cdoor"):
    doors("cdoor", 1.2, 3.5, plank_w=0.4, thick=0.18, arched=True)
if wanted("keep"):
    keep()
if wanted("sanctuary"):
    sanctuary()
if wanted("soul_stone"):
    soul_stone()
