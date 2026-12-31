"""Реквизит: мосты, вышка, шахта, руины, лагерь, мелочь, снаряды.
Blender -b --factory-startup -P tools/blender/build_props.py [-- preview only=a,b]"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from envkit import *  # noqa: E402,F401,F403

Z = Vector((0, 0, 1))
WOODS = [P.wood, mix(P.wood, P.wood_light, 0.45), mix(P.wood, P.wood_dark, 0.3), mix(P.wood, P.stone, 0.3), mix(P.wood_light, P.thatch, 0.25)]


def splinter(p, d, length, w, col):
    """Плоская острая щепа от точки p в направлении d."""
    p, d = Vector(p), Vector(d).normalized()
    return tube([p, p + d * length * 0.55, p + d * length], [w, w * 0.6, 0.0], col=col, seg=4, flat=0.35, smooth=0)


# ---------- мосты ----------

def bridge(broken=False):
    R = random.Random(7)
    parts = []
    gap = 3.0
    n = 30
    pitch = 12.0 / n
    for i in range(n):
        y = -6 + pitch * (i + 0.5)
        length = 4.4 - R.uniform(0.0, 0.14)
        xoff = R.uniform(-1, 1) * (4.4 - length) / 2
        col = R.choice(WOODS)
        rz = R.uniform(-0.45, 0.45)
        if broken and abs(y) < gap:
            continue
        if broken and abs(y) < gap + pitch:
            # крайняя доска у пролома: обломок с щепой, чуть провис
            side = 1 if y > 0 else -1
            ln = R.uniform(1.7, 2.5)
            sx = -1 if side > 0 else 1
            cx = sx * (2.2 - ln / 2)
            ob = plank((ln, pitch - 0.045, 0.1), at=(cx, y, 0.55), col=col, rot=(-side * 4, sx * 3, rz), bevel=0.018)
            parts.append(shade(ob, 0.06, R))
            parts.append(splinter((cx - sx * ln / 2, y, 0.52), (-sx, -side * 0.1, -0.25), 0.5, 0.15, mix(col, C.cut, 0.5)))
            parts.append(splinter((cx - sx * ln / 2, y + 0.08, 0.5), (-sx, 0.1, 0.05), 0.3, 0.1, mix(col, C.cut, 0.6)))
            continue
        ob = plank((length, pitch - 0.045, 0.1), at=(xoff, y, 0.55), col=col, rot=(0, 0, rz), bevel=0.018)
        parts.append(shade(ob, 0.06, R))
    dark = mix(P.wood_dark, P.wood, 0.35)
    # продольные балки
    for x in (-1.55, 0.0, 1.55):
        if not broken:
            parts.append(beam((x, -5.98, 0.37), (x, 5.98, 0.37), 0.22, 0.26, col=dark, bevel=0.02))
        else:
            for side in (-1, 1):
                e = gap + R.uniform(-0.55, 0.25)
                parts.append(beam((x, side * 5.98, 0.37), (x, side * e, 0.37), 0.22, 0.26, col=dark, bevel=0.02))
                parts.append(splinter((x, side * e, 0.4), (R.uniform(-0.15, 0.15), -side, -0.3), 0.6, 0.12, mix(dark, C.cut, 0.55)))
                parts.append(splinter((x + 0.05, side * e, 0.3), (0.1, -side, 0.12), 0.35, 0.08, mix(dark, C.cut, 0.65)))
    # опоры
    wet = mix(P.wood_dark, C.moss_dark, 0.45)
    for y in (-5.0, -2.5, 0.0, 2.5, 5.0):
        ruined = broken and abs(y) < gap
        if not ruined:
            for sx in (-1, 1):
                p = log((sx * 1.72, y, -2.5), (sx * 1.7, y, 0.02), 0.2, col=dark, seg=8, r2=0.17)
                paint_grad(p, wet, mix(dark, P.wood, 0.4))
                parts.append(p)
            parts.append(beam((-2.12, y, 0.12), (2.12, y, 0.12), 0.26, 0.24, col=mix(dark, P.wood, 0.3), bevel=0.02))
            parts.append(beam((-1.7, y - 0.14, -0.25), (1.7, y - 0.14, -2.2), 0.09, 0.15, col=P.wood))
            parts.append(beam((1.7, y + 0.14, -0.25), (-1.7, y + 0.14, -2.2), 0.09, 0.15, col=mix(P.wood, P.wood_dark, 0.3)))
        else:
            toward = -1 if y > 0 else (1 if y < 0 else 0)
            for sx in (-1, 1):
                top_z = R.uniform(-0.5, 0.25) if y != 0 else R.uniform(-1.9, -1.2)
                lean_y = toward * R.uniform(0.35, 0.9) + (R.uniform(-0.3, 0.3) if y == 0 else 0)
                lean_x = R.uniform(-0.3, 0.3) - sx * 0.25
                top = Vector((sx * 1.7 + lean_x, y + lean_y, top_z))
                p = log((sx * 1.72, y, -2.5), top, 0.2, col=dark, seg=8, r2=0.17)
                paint_grad(p, wet, mix(dark, P.wood, 0.4))
                parts.append(p)
                d = (top - Vector((sx * 1.72, y, -2.5))).normalized()
                parts.append(splinter(top - d * 0.05, d + Vector((0.2, 0.1, 0)), 0.45, 0.15, mix(dark, C.cut, 0.6)))
                parts.append(splinter(top - d * 0.05, d + Vector((-0.3, -0.15, 0)), 0.28, 0.12, mix(dark, C.cut, 0.5)))
            if y != 0:
                # оборванная укосина и повисшая перекладина
                parts.append(beam((-1.7, y + toward * 0.3, -0.7), (0.9, y + toward * 0.9, -2.3), 0.09, 0.15, col=P.wood))
                parts.append(beam((1.75, y + toward * 0.75, -0.1), (-0.6, y + toward * 1.3, -1.5), 0.24, 0.22, col=mix(dark, P.wood, 0.3), bevel=0.02))
                parts.append(shade(plank((1.9, 0.35, 0.1), at=(-0.7, y + toward * 1.0, -1.25), col=WOODS[1], rot=(toward * 55, 20, 30), bevel=0.018), 0.06, R))
    # перила
    ys = [-5.75, -3.85, -1.95, 0.0, 1.95, 3.85, 5.75]
    for sx in (-1, 1):
        x = sx * 2.02
        tops = {}
        for y in ys:
            if broken and abs(y) < gap:
                continue
            hgt = 1.05 + R.uniform(-0.04, 0.06)
            ob = plank((0.15, 0.15, hgt), at=(x, y, 0.56), col=R.choice(WOODS[:3]), rot=(R.uniform(-2, 2), R.uniform(-2, 2), R.uniform(-8, 8)), bevel=0.025, base=True)
            parts.append(ob)
            tops[y] = 0.56 + hgt
        for ya, yb in zip(ys, ys[1:]):
            ina, inb = ya in tops, yb in tops
            for zr, w, h in ((0.94, 0.1, 0.12), (0.5, 0.08, 0.1)):
                col = R.choice(WOODS[:4])
                if ina and inb:
                    parts.append(beam((x, ya - 0.1, tops[ya] - 1.05 + zr + R.uniform(-0.02, 0.02) + 0.56 - 0.56), (x, yb + 0.1, tops[yb] - 1.05 + zr + R.uniform(-0.02, 0.02)), w, h, col=col))
                elif ina or inb:
                    y0, sgn = (ya, 1) if ina else (yb, -1)
                    ln = R.uniform(0.5, 1.0)
                    z0 = tops[y0] - 1.05 + zr
                    end = (x + R.uniform(-0.1, 0.1), y0 + sgn * ln, z0 - R.uniform(0.05, 0.3))
                    parts.append(beam((x, y0 - sgn * 0.1, z0), end, w, h, col=col))
                    parts.append(splinter(end, (0, sgn, -0.2), 0.3, w * 0.7, mix(col, C.cut, 0.6)))
    return join(parts, "bridge")


@model("bridge", 6000)
def bridge_whole():
    return bridge(False)


@model("bridge_broken", 6000)
def bridge_broken():
    return bridge(True)


# ---------- снаряды ----------

def missile(length, r, shaft=P.wood_light, vane=P.cloth_white, vane_tip=P.cloth_red, head_k=0.2, head_w=2.3, vane_w=3.2):
    y0, y1 = -length / 2, length / 2
    hl = length * head_k
    parts = [tube([(0, y0 + length * 0.015, 0), (0, y1 - hl * 0.85, 0)], r, col=shaft, seg=6, smooth=60)]
    paint_grad(parts[0], mix(shaft, P.wood, 0.5), shaft, axis=1)
    head = lathe([(r * 1.15, 0.0), (r * head_w, hl * 0.2), (r * head_w * 0.55, hl * 0.6), (0.0, hl)], col=mix(P.steel, P.iron, 0.35), seg=4, mat=METAL(), smooth=0)
    orient(head, (0, 0, 1), (0, 1, 0), at=(0, y1 - hl, 0))
    parts.append(head)
    band = cyl(r * 1.4, length * 0.045, col=P.iron, seg=6, mat=METAL())
    orient(band, (0, 0, 1), (0, 1, 0), at=(0, y1 - hl - length * 0.02, 0))
    parts.append(band)
    nock = cyl(r * 1.25, length * 0.03, col=P.wood_dark, seg=6)
    orient(nock, (0, 0, 1), (0, 1, 0), at=(0, y0 + length * 0.015, 0))
    parts.append(nock)
    acc = Acc()
    fw = r * vane_w
    ya, yb = y0 + length * 0.04, y0 + length * 0.27
    for k in range(3):
        a = math.radians(90 + 120 * k)
        d = Vector((math.cos(a), 0, math.sin(a)))
        ym = (ya + yb) / 2
        acc.add([d * r * 0.7 + Vector((0, ya, 0)), d * r * 0.7 + Vector((0, ym, 0)), d * (r + fw) + Vector((0, ym - length * 0.03, 0)), d * (r + fw) + Vector((0, ya - length * 0.02, 0))], [(0, 1, 2, 3)], vane_tip)
        acc.add([d * r * 0.7 + Vector((0, ym, 0)), d * r * 0.7 + Vector((0, yb, 0)), d * (r + fw * 0.25) + Vector((0, yb - length * 0.02, 0)), d * (r + fw) + Vector((0, ym - length * 0.03, 0))], [(0, 1, 2, 3)], vane)
    parts.append(acc.build("vanes", smooth=0))
    return join(parts, "missile")


@model("bolt", 800)
def bolt():
    return missile(1.5, 0.036)


@model("arrow", 800)
def arrow():
    return missile(0.8, 0.014, vane=P.cloth_white, vane_tip=mix(P.leaf_dark, P.pine, 0.5), head_k=0.14, head_w=2.6, vane_w=4.0)


@model("boulder", 800)
def boulder_shot():
    ob = boulder(0.4, seed=77, scale=(1, 1, 1), flat_bottom=False, boxy=0.18, cuts=12, rough=0.14, lo=0.68)
    lo, hi, _ = measure(ob)
    move(ob, at=-(lo + hi) / 2)
    k = 0.84 / max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z)
    return move(ob, scale=(k, k, k))


@model("keg", 800)
def keg():
    b = barrel(0.21, 0.6, col=mix(P.wood, P.wood_dark, 0.25), seg=10, seed=3, hoops=(0.14, 0.38, 0.62, 0.86))
    # вторая крышка снизу
    lid = cyl(0.21 * 0.805, 0.03, at=(0, 0, 0.045), col=mix(P.wood, P.wood_light, 0.4), seg=10)
    ob = join([b, lid], "keg")
    move(ob, at=(0, 0, -0.3))
    move(ob, rot=(-90, 0, 0))
    fuse = rope([(0, 0.02, 0.2), (0.02, -0.02, 0.29), (0.0, -0.1, 0.36), (-0.02, -0.16, 0.34)], r=0.014, col=P.rope, seg=4)
    bung = cyl(0.04, 0.03, at=(0, 0.02, 0.205), col=P.wood_dark, seg=6)
    acc = Acc()
    c = Vector((-0.02, -0.17, 0.34))
    v = [c + Vector(d) * 0.04 for d in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1.5, 0), (0, 0, 1.4), (0, 0, -1))]
    acc.add(v, [(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)], P.fire)
    spark = acc.build("spark", mat=glow("fire", P.fire, 6.0), recalc=True)
    skull = slab((0.012, 0.13, 0.13), at=(0.0, 0.0, 0.0), col=P.black)
    # метка-клеймо на боку
    mark = [slab((0.02, 0.16, 0.035), at=(0.205, 0.0, 0.0), rot=(45, 0, 0), col=P.cloth_red), slab((0.02, 0.16, 0.035), at=(0.205, 0.0, 0.0), rot=(-45, 0, 0), col=P.cloth_red),
            slab((0.02, 0.16, 0.035), at=(-0.205, 0.0, 0.0), rot=(45, 0, 0), col=P.cloth_red), slab((0.02, 0.16, 0.035), at=(-0.205, 0.0, 0.0), rot=(-45, 0, 0), col=P.cloth_red)]
    bpy.data.objects.remove(skull, do_unlink=True)
    return join([ob, fuse, bung, spark] + mark, "keg")


# ---------- вышка ----------

@model("watchtower", 6000)
def watchtower():
    R = random.Random(41)
    parts = []
    dk = mix(P.wood, P.wood_dark, 0.45)
    B, T, H = 1.38, 1.08, 5.2

    def off(z):
        return lerp(B, T, z / H)

    for sx in (-1, 1):
        for sy in (-1, 1):
            leg = log((sx * B, sy * B, 0), (sx * T, sy * T, H + 0.05), 0.15, col=dk, seg=7, r2=0.12)
            paint_grad(leg, mix(dk, P.black, 0.3), mix(dk, P.wood_light, 0.25))
            parts.append(leg)

    def side(k, x, d, z):
        # точка на стороне k (0:+Y, 1:+X, 2:-Y, 3:-X): x вдоль стороны, d — вынос от центра
        if k == 0:
            return (x, d, z)
        if k == 1:
            return (d, -x, z)
        if k == 2:
            return (-x, -d, z)
        return (-d, x, z)

    for z0, z1 in ((0.4, 2.5), (2.8, 4.9)):
        a0, a1 = off(z0), off(z1)
        for k in range(4):
            c1, c2 = R.choice(WOODS[:3]), R.choice(WOODS[:3])
            parts.append(beam(side(k, -a0, a0 + 0.05, z0), side(k, a1, a1 + 0.05, z1), 0.07, 0.12, col=c1, up=side(k, 0, 1, 0)))
            parts.append(beam(side(k, a0, a0 - 0.05, z0), side(k, -a1, a1 - 0.05, z1), 0.07, 0.12, col=c2, up=side(k, 0, 1, 0)))
            zz = z1 + 0.15
            parts.append(beam(side(k, -off(zz) - 0.12, off(zz), zz), side(k, off(zz) + 0.12, off(zz), zz), 0.1, 0.12, col=dk))
    # площадка
    pz = H + 0.05
    for y in (-1.0, 0.0, 1.0):
        parts.append(beam((-1.45, y, pz), (1.45, y, pz), 0.14, 0.14, col=dk))
    for i in range(8):
        x = -1.45 + 2.9 * (i + 0.5) / 8
        ob = plank((2.9 / 8 - 0.03, 2.9 - R.uniform(0, 0.08), 0.08), at=(x, 0, pz + 0.11), col=R.choice(WOODS), bevel=0.015)
        parts.append(shade(ob, 0.06, R))
    deck = pz + 0.15
    roof_z = 6.75
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(plank((0.13, 0.13, roof_z - deck), at=(sx * 1.3, sy * 1.3, deck), col=dk, base=True, bevel=0.02))
    # ограждение из досок
    for k in range(4):
        for i in range(5):
            x = -1.12 + 2.24 * i / 4
            if k == 0 and i in (1, 2, 3):
                continue
            hgt = R.uniform(0.82, 0.98)
            p = side(k, x, 1.36, deck + hgt / 2)
            sz = (0.46, 0.05, hgt) if k % 2 == 0 else (0.05, 0.46, hgt)
            parts.append(shade(slab(sz, at=p, col=R.choice(WOODS)), 0.06, R))
        if k == 0:
            parts.append(beam(side(k, -1.36, 1.4, deck + 0.98), side(k, -0.62, 1.4, deck + 0.98), 0.1, 0.08, col=dk))
            parts.append(beam(side(k, 0.62, 1.4, deck + 0.98), side(k, 1.36, 1.4, deck + 0.98), 0.1, 0.08, col=dk))
        else:
            parts.append(beam(side(k, -1.36, 1.4, deck + 0.98), side(k, 1.36, 1.4, deck + 0.98), 0.1, 0.08, col=dk))
        parts.append(beam(side(k, -1.38, 1.3, roof_z - 0.06), side(k, 1.38, 1.3, roof_z - 0.06), 0.12, 0.12, col=dk))
    # Над нижним навесом открытый настил, иначе расчёт стоит на острие крыши.
    # Верх досок совпадает с высотой расчёта. Вымпел уходит к краю помоста.
    parts += hip_roof(3.5, 3.5, roof_z - 0.02, 0.72, col=mix(P.wood_dark, P.roof_red, 0.35), rows=4, cols=6, thick=0.07, seed=5, vary=0.16)
    perch = 7.8
    for x in (-0.96, 0.96):
        for y in (-0.96, 0.96):
            parts.append(slab((0.16, 0.16, perch + 0.34 - roof_z), at=(x, y, (perch + 0.34 + roof_z) / 2), col=dk))
            parts.append(slab((0.21, 0.21, 0.07), at=(x, y, perch + 0.34), col=P.gold))
        parts.append(slab((0.18, 2.38, 0.19), at=(x, 0, perch - 0.19), col=dk))
    for i in range(8):
        parts.append(slab((2.36, 0.275, 0.1), at=(0, (i - 3.5) * 0.29, perch - 0.05), col=R.choice(WOODS)))
    for k in range(4):
        parts.append(slab((1.96, 0.1, 0.09) if k % 2 == 0 else (0.1, 1.96, 0.09), at=side(k, 0, 0.96, perch + 0.22), col=dk))
    px, py = 0.96, 0.96
    parts.append(log((px, py, perch), (px, py, perch + 0.94), 0.04, col=P.wood_dark, seg=5))
    parts.append(sphere(0.065, at=(px, py, perch + 0.95), col=P.gold, seg=6, mat=METAL()))
    flag = raw([(0.03, 0, 0.88), (0.03, 0, 0.47), (0.4, 0.05, 0.81), (0.4, 0.05, 0.55), (0.78, -0.03, 0.7)], [(0, 1, 3, 2), (2, 3, 4)],
               face_cols=[P.gold, mix(P.gold, P.roof_red, 0.5)], smooth=0, recalc=False)
    parts.append(move(flag, at=(px, py, perch)))
    # лестница
    top = deck + 0.55
    for sx in (-1, 1):
        parts.append(beam((sx * 0.26, 1.86, 0), (sx * 0.26, 1.5, top), 0.06, 0.09, col=P.wood))
    n = 12
    for i in range(n):
        t = (i + 0.6) / n
        parts.append(slab((0.52, 0.045, 0.045), at=(0, lerp(1.86, 1.5, t * (deck / top)), deck * t), col=R.choice(WOODS)))
    return join(parts, "watchtower")


# ---------- шахта ----------

def ore_cart(at=(0, 0, 0)):
    x, y, z = at
    parts = []
    body = hexa([(-0.3, -0.42, 0.2), (0.3, -0.42, 0.2), (0.3, 0.42, 0.2), (-0.3, 0.42, 0.2)],
                [(-0.4, -0.52, 0.68), (0.4, -0.52, 0.68), (0.4, 0.52, 0.68), (-0.4, 0.52, 0.68)], col=mix(P.wood, P.wood_dark, 0.3), bevel=0.02)
    shade_faces(body, 0.08, 4)
    parts.append(body)
    for yy in (-0.5, 0.5):
        parts.append(slab((0.86, 0.04, 0.07), at=(0, yy, 0.66), col=P.iron, mat=METAL()))
    for xx in (-0.4, 0.4):
        parts.append(slab((0.04, 1.06, 0.07), at=(xx, 0, 0.66), col=P.iron, mat=METAL()))
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(cyl(0.13, 0.06, at=(sx * 0.3, sy * 0.28, 0.13), rot=(0, 90, 0), col=P.iron, seg=8, mat=METAL()))
    parts.append(slab((0.5, 0.7, 0.06), at=(0, 0, 0.19), col=P.iron, mat=METAL()))
    ore = [boulder(0.2, at=(-0.08, -0.15, 0.6), seed=3, sub=2, cuts=5, col=C.rock_dark, light=mix(C.rock_dark, P.stone, 0.5), dark=P.black, flat_bottom=False),
           boulder(0.17, at=(0.1, 0.18, 0.62), seed=4, sub=2, cuts=5, col=C.rust, light=C.rust_light, dark=mix(C.rust, P.black, 0.4), flat_bottom=False),
           boulder(0.13, at=(0.14, -0.2, 0.68), seed=5, sub=1, cuts=2, col=C.rock_dark, light=P.stone, dark=P.black, flat_bottom=False)]
    ob = join(parts + ore, "cart")
    return move(ob, at=at)


@model("mine_entrance", 6000)
def mine_entrance():
    R = random.Random(51)
    parts = []
    kw = dict(col=P.stone, mossy=0.0)
    mound = [
        boulder(1.0, at=(0, -0.55, 0), seed=141, scale=(2.35, 1.45, 2.25), cuts=14, boxy=0.5, rough=0.13, zbias=(-0.1, 0.8)),
        boulder(1.0, at=(-1.75, -0.2, 0), seed=142, scale=(0.9, 1.1, 1.35), cuts=9, boxy=0.4),
        boulder(1.0, at=(1.8, -0.1, 0), seed=143, scale=(0.85, 1.15, 1.6), cuts=9, boxy=0.4),
        boulder(0.5, at=(-1.9, 1.05, 0), seed=144, sub=2, cuts=5),
        boulder(0.42, at=(1.95, 1.2, 0), seed=145, sub=2, cuts=5),
        boulder(0.3, at=(1.45, 1.55, 0), seed=146, sub=2, cuts=3),
    ]
    for m in mound:
        moss(m, seed=5, amount=0.55, zmin=0.5)
    parts += mound
    # тёмный зев
    hole = slab((1.72, 1.5, 2.12), at=(0, 0.42, 0), col=P.black, base=True)
    paint_faces(hole, lambda c, n: mix(P.black, P.wood_dark, 0.25) if n.y > 0.5 else None)
    parts.append(hole)
    # крепь
    dk = mix(P.wood, P.wood_dark, 0.35)
    for sx in (-1, 1):
        parts.append(plank((0.26, 0.26, 2.2), at=(sx * 0.98, 1.2, 0), col=dk, base=True, bevel=0.03, rot=(0, sx * -3, 0)))
        parts.append(plank((0.22, 0.22, 2.12), at=(sx * 0.95, 0.55, 0), col=mix(dk, P.black, 0.25), base=True, bevel=0.03))
        parts.append(beam((sx * 0.86, 1.22, 1.55), (sx * 0.4, 1.22, 2.1), 0.16, 0.14, col=P.wood, up=(0, 1, 0)))
        for z in (0.55, 1.1, 1.65):
            parts.append(shade(slab((0.05, 0.9, 0.42), at=(sx * 0.88, 0.78, z), col=mix(dk, P.black, 0.15)), 0.1, R))
    parts.append(plank((2.6, 0.3, 0.3), at=(0, 1.2, 2.32), col=P.wood, bevel=0.035, rot=(0, 2, 0)))
    parts.append(plank((2.3, 0.26, 0.26), at=(0, 0.55, 2.24), col=dk, bevel=0.03))
    for i in range(5):
        x = -0.92 + 1.84 * i / 4
        parts.append(shade(slab((0.4, 1.0, 0.07), at=(x, 0.86, 2.5), col=R.choice(WOODS), rot=(R.uniform(-3, 3), 0, R.uniform(-3, 3))), 0.06, R))
    # рельсы и шпалы
    for sx in (-1, 1):
        parts.append(slab((0.05, 1.75, 0.07), at=(sx * 0.3, 1.1, 0.09), col=mix(P.iron, P.steel, 0.3), mat=METAL()))
    for i in range(5):
        parts.append(shade(slab((0.95, 0.14, 0.07), at=(R.uniform(-0.03, 0.03), 0.4 + i * 0.38, 0.03), col=P.wood_dark, rot=(0, 0, R.uniform(-4, 4))), 0.1, R))
    parts.append(ore_cart((0, 1.35, 0.0)))
    # фонарь на кронштейне
    parts.append(beam((1.0, 1.25, 2.05), (1.0, 1.62, 2.12), 0.05, 0.05, col=P.iron, mat=METAL()))
    parts.append(lantern((1.0, 1.6, 2.08), s=0.2))
    # кирка у входа
    parts.append(beam((-1.3, 1.45, 0.0), (-1.18, 1.25, 0.95), 0.045, 0.045, col=P.wood_light))
    parts.append(tube([(-1.42, 1.22, 0.86), (-1.18, 1.25, 0.96), (-0.94, 1.3, 0.86)], [0.0, 0.04, 0.0], col=P.iron, seg=4, mat=METAL()))
    ob = join(parts, "mine_entrance")
    return ob


# ---------- руины ----------

def pale_block(size, at, rot=(0, 0, 0), seed=0, base=True):
    return block(size, at=at, rot=rot, col=mix(C.pale, P.stone_light, (seed % 4) * 0.15), seed=seed, bevel=0.05, jit=0.03, vary=0.06, base=base)


def ruin_finish(parts, name, amount=0.5):
    ob = join(parts, name)
    moss(ob, nz=0.5, seed=7, amount=amount, freq=1.4)
    # потёки и грязь у земли
    attr = ob.data.color_attributes.get("Col")
    me = ob.data
    for loop in me.loops:
        z = me.vertices[loop.vertex_index].co.z
        if z < 0.35:
            k = 0.72 + 0.28 * (z / 0.35)
            c = attr.data[loop.index].color
            attr.data[loop.index].color = (c[0] * k, c[1] * k, c[2] * k * 0.96, 1.0)
    return ob


@model("ruin_arch", 6000)
def ruin_arch():
    R = random.Random(61)
    parts = []
    px, pw, pd, ch = 1.3, 0.92, 0.85, 0.6
    for sx in (-1, 1):
        for i in range(5):
            parts.append(pale_block((pw * R.uniform(0.94, 1.04), pd * R.uniform(0.94, 1.04), ch), (sx * px + R.uniform(-0.03, 0.03), R.uniform(-0.03, 0.03), i * ch), rot=(0, 0, R.uniform(-4, 4)), seed=i + (10 if sx > 0 else 0)))
        parts.append(pale_block((pw + 0.2, pd + 0.16, 0.2), (sx * px, 0, 5 * ch), seed=30 + sx))
        parts.append(pale_block((pw + 0.25, pd + 0.2, 0.22), (sx * px, 0, -0.02), seed=40 + sx))
    zc = 5 * ch + 0.2
    n = 9
    r0, r1 = 0.86, 1.66
    for i in range(n):
        a0 = math.pi * i / n + 0.012
        a1 = math.pi * (i + 1) / n - 0.012
        ro = r1 + (0.14 if i == n // 2 else R.uniform(-0.03, 0.05))
        d = 0.4 + (0.04 if i == n // 2 else 0.0)

        def pt(r, a, y):
            return (math.cos(a) * r, y, zc + math.sin(a) * r)

        parts.append(hexa([pt(r0, a0, -d), pt(r0, a1, -d), pt(r0, a1, d), pt(r0, a0, d)], [pt(ro, a0, -d), pt(ro, a1, -d), pt(ro, a1, d), pt(ro, a0, d)],
                          col=mix(C.pale, P.stone_light, (i % 3) * 0.18), bevel=0.045, jit=0.025, seed=i, vary=0.05))
    # остаток стены над аркой слева и выпавшие камни
    parts.append(pale_block((0.95, 0.8, 0.55), (-1.45, 0, zc), rot=(0, 0, 3), seed=51))
    parts.append(pale_block((0.8, 0.78, 0.5), (-1.55, 0.02, zc + 0.55), rot=(0, 0, -5), seed=52))
    parts.append(pale_block((0.6, 0.75, 0.45), (-1.62, 0, zc + 1.05), rot=(0, 4, 6), seed=53))
    parts.append(pale_block((0.7, 0.78, 0.5), (1.5, 0, zc), rot=(0, 0, -4), seed=54))
    parts.append(pale_block((0.7, 0.6, 0.45), (2.25, 0.5, 0.0), rot=(0, 0, 30), seed=55))
    parts.append(pale_block((0.6, 0.5, 0.4), (2.1, -0.55, 0.02), rot=(12, 8, 65), seed=56))
    parts.append(pale_block((0.5, 0.45, 0.35), (-2.2, 0.6, 0.0), rot=(0, 0, -20), seed=57))
    parts.append(boulder(0.2, at=(0.6, 0.7, 0), seed=58, sub=1, cuts=2, col=C.pale, light=P.white, dark=C.pale_dark))
    return ruin_finish(parts, "ruin_arch", 0.34)


@model("ruin_pillar", 6000)
def ruin_pillar():
    R = random.Random(62)
    parts = [pale_block((1.05, 1.05, 0.3), (0, 0, 0), seed=1), pale_block((0.9, 0.9, 0.16), (0, 0, 0.3), seed=2)]
    base = lathe([(0.47, 0.46), (0.5, 0.52), (0.46, 0.6), (0.39, 0.64), (0.38, 0.7)], col=C.pale, seg=12, smooth=30)
    parts.append(base)
    z = 0.7
    for i in range(3):
        h = 0.72
        d = lathe([(0.37 - i * 0.012, 0.0), (0.365 - i * 0.012, h)], at=(R.uniform(-0.02, 0.02), R.uniform(-0.02, 0.02), z), rot=(0, 0, R.uniform(0, 30)),
                  col=mix(C.pale, P.stone_light, i * 0.2), seg=12, smooth=20)
        shade_faces(d, 0.05, i)
        if i == 2:
            chop(d, 3, 9, lo=0.35, hi=0.6, zbias=(0.6, 1.0))
        parts.append(d)
        z += h
        if i < 2:
            parts.append(lathe([(0.385, 0.0), (0.4, 0.03), (0.385, 0.06)], at=(0, 0, z - 0.03), col=C.pale_dark, seg=12, smooth=30, cap=False))
    # упавшие обломки
    f = lathe([(0.36, 0.0), (0.36, 0.62)], col=mix(C.pale, P.stone_light, 0.25), seg=12, smooth=20)
    chop(f, 2, 4, lo=0.4, hi=0.7, zbias=(0.5, 1.0))
    move(f, rot=(90, 0, 35))
    move(f, at=(1.05, 0.45, 0.3))
    parts.append(f)
    cap = join([pale_block((0.8, 0.8, 0.2), (0, 0, 0.22), seed=5), lathe([(0.36, 0.0), (0.42, 0.1), (0.5, 0.24)], col=C.pale, seg=12, smooth=30)], "cap")
    move(cap, rot=(155, 12, 20))
    move(cap, at=(-0.95, 0.75, 0.52))
    parts.append(cap)
    parts.append(boulder(0.2, at=(0.5, -0.8, 0), seed=58, sub=1, cuts=2, col=C.pale, light=P.white, dark=C.pale_dark))
    parts.append(boulder(0.15, at=(-0.7, -0.5, 0), seed=59, sub=1, cuts=2, col=C.pale, light=P.white, dark=C.pale_dark))
    return ruin_finish(parts, "ruin_pillar", 0.34)


@model("ruin_wall", 6000)
def ruin_wall():
    R = random.Random(63)
    parts = []
    ch, th = 0.5, 0.7
    xmax = [2.5, 2.2, 1.25, 0.3, -0.85]
    xmin = [-2.5, -2.45, -2.5, -2.4, -2.5]
    for c in range(5):
        x = xmin[c] - (0.35 if c % 2 else 0.0)
        k = 0
        while x < xmax[c] - 0.25:
            ln = min(R.uniform(0.62, 1.05), xmax[c] - x)
            x0 = max(x, xmin[c])
            ln2 = x + ln - x0
            if ln2 > 0.25:
                parts.append(pale_block((ln2 - 0.02, th * R.uniform(0.93, 1.05), ch - 0.015), (x0 + ln2 / 2, R.uniform(-0.03, 0.03), c * ch), rot=(0, 0, R.uniform(-2, 2)), seed=c * 20 + k))
            x += ln
            k += 1
    # цоколь и обвал
    parts.append(pale_block((1.2, 0.95, 0.3), (-2.0, 0.0, 0.0), seed=90))
    for (sz, at, rot, sd) in (((0.7, 0.55, 0.45), (1.6, 0.85, 0), (0, 0, 25), 91), ((0.6, 0.5, 0.4), (2.2, -0.75, 0), (8, 0, -30), 92), ((0.55, 0.5, 0.4), (0.7, -0.9, 0), (0, 10, 60), 93),
                              ((0.5, 0.45, 0.36), (1.75, 0.8, 0.44), (5, 5, 70), 94), ((0.45, 0.4, 0.3), (-0.2, 0.9, 0), (0, 0, 15), 95)):
        parts.append(pale_block(sz, at, rot, sd))
    for i in range(4):
        parts.append(boulder(R.uniform(0.12, 0.2), at=(R.uniform(0.2, 2.6), R.choice((-1, 1)) * R.uniform(0.6, 1.1), 0), seed=96 + i, sub=1, cuts=2, col=C.pale, light=P.white, dark=C.pale_dark))
    return ruin_finish(parts, "ruin_wall", 0.34)


@model("ruin_altar", 6000)
def ruin_altar():
    R = random.Random(64)
    parts = []
    seg = 16
    steps = [(1.5, 0.0, 0.26), (1.12, 0.26, 0.26), (0.78, 0.52, 0.24)]
    for i, (r, z, h) in enumerate(steps):
        st = lathe([(r - 0.03, 0.0), (r, 0.04), (r, h - 0.04), (r - 0.04, h)], at=(0, 0, z), col=mix(C.pale, P.stone_light, i * 0.15), seg=seg, smooth=25, rot=(0, 0, i * 11))
        shade_faces(st, 0.06, i)
        if i == 0:
            chop(st, 2, 3, lo=0.8, hi=0.9, zbias=(0.0, 0.3))
        parts.append(st)
    ped = lathe([(0.42, 0.0), (0.4, 0.06), (0.36, 0.12), (0.36, 0.62), (0.46, 0.72), (0.48, 0.84), (0.44, 0.86)], at=(0, 0, 0.76), col=C.pale, seg=8, smooth=25, rot=(0, 0, 22.5))
    shade_faces(ped, 0.05, 9)
    parts.append(ped)
    body = join(parts, "altar")
    moss(body, nz=0.5, seed=7, amount=0.26, freq=1.9)
    g = glow("rune", P.crystal, 4.0)
    glows = []
    # кольцо рун на средней ступени и на нижней
    for k in range(8):
        a = math.tau * k / 8 + 0.2
        glows.append(rune(k, (math.cos(a) * 0.95, math.sin(a) * 0.95, 0.52), size=0.2, right=(-math.sin(a), math.cos(a), 0), mat=g))
    for k in range(6):
        a = math.tau * k / 6 + 0.5
        if k == 4:
            continue
        glows.append(rune(k + 3, (math.cos(a) * 1.31, math.sin(a) * 1.31, 0.26), size=0.22, right=(-math.sin(a), math.cos(a), 0), mat=g))
    # руны на гранях постамента
    for k in range(4):
        a = math.tau * k / 4 + math.pi / 2
        n = Vector((math.cos(a), math.sin(a), 0))
        glows.append(rune(k + 1, n * 0.335 + Vector((0, 0, 1.13)), size=0.3, up=n, right=(-math.sin(a), math.cos(a), 0), mat=g))
    # светящаяся чаша наверху
    glows.append(lathe([(0.3, 0.0), (0.33, 0.012), (0.36, 0.0)], at=(0, 0, 1.625), col=P.crystal, seg=8, mat=g, smooth=0, cap=False, rot=(0, 0, 22.5)))
    glows.append(lathe([(0.0, 0.0), (0.1, 0.0), (0.06, 0.1), (0.0, 0.2)], at=(0, 0, 1.62), col=P.crystal, seg=4, mat=g, smooth=0))
    # обломки
    rub = [pale_block((0.4, 0.3, 0.25), (1.55, -0.75, 0), (0, 0, 40), 71), boulder(0.16, at=(1.3, -1.15, 0), seed=72, sub=1, cuts=2, col=C.pale, light=P.white, dark=C.pale_dark),
           boulder(0.12, at=(-1.5, 0.6, 0), seed=73, sub=1, cuts=2, col=C.pale, light=P.white, dark=C.pale_dark)]
    return join([body] + glows + rub, "ruin_altar")


# ---------- вражеский лагерь ----------

def skull(at=(0, 0, 0), s=0.15, horns=True):
    x, y, z = at
    parts = [sphere(s, at=(x, y, z), col=P.bone, scale=(0.92, 1.05, 0.95), seg=8),
             slab((s * 1.0, s * 0.7, s * 0.6), at=(x, y + s * 0.5, z - s * 0.75), col=mix(P.bone, P.thatch, 0.25))]
    for sx in (-1, 1):
        parts.append(slab((s * 0.42, s * 0.2, s * 0.42), at=(x + sx * s * 0.4, y + s * 0.92, z - s * 0.02), col=P.black, rot=(0, 0, sx * -12)))
        if horns:
            p = Vector((x + sx * s * 0.75, y, z + s * 0.35))
            parts.append(tube([p, p + Vector((sx * s * 1.3, 0, s * 0.5)), p + Vector((sx * s * 1.9, s * 0.2, s * 1.7))], [s * 0.3, s * 0.22, 0.0], col=mix(P.bone, P.thatch, 0.3), seg=5))
    parts.append(slab((s * 0.16, s * 0.2, s * 0.26), at=(x, y + s * 0.98, z - s * 0.38), col=P.black))
    return join(parts, "skull")


def tattered(w, h, at, col, mark=None, seed=0, cols=4, rows=5, wave=0.05):
    """Рваное полотнище в плоскости XZ, свисает вниз от точки at (середина верхнего края)."""
    R = random.Random(seed)
    verts, faces, fcols = [], [], []
    for j in range(rows + 1):
        for i in range(cols + 1):
            u, v = i / cols, j / rows
            zz = -h * v
            if j == rows:
                zz = -h * (1.0 - R.uniform(0.0, 0.3)) if i % 2 else -h * R.uniform(0.95, 1.1)
            verts.append((at[0] + (u - 0.5) * w * (1 - 0.12 * v), at[1] + math.sin(u * 5 + v * 4 + seed) * wave * v, at[2] + zz))
    for j in range(rows):
        for i in range(cols):
            a = j * (cols + 1) + i
            faces.append((a, a + 1, a + cols + 2, a + cols + 1))
            fcols.append(mix(col, P.black, 0.12 * ((i + j) % 2) + 0.25 * j / rows))
    ob = raw(verts, faces, col=col, smooth=60, face_cols=fcols, recalc=False, name="cloth")
    parts = [ob]
    if mark:
        for k in (-1, 0, 1):
            parts.append(beam((at[0] + k * w * 0.2 - w * 0.06, at[1], at[2] - h * 0.22), (at[0] + k * w * 0.2 + w * 0.06, at[1], at[2] - h * 0.62), w * 0.07, 0.03, col=mark, up=(0, 1, 0)))
    return join(parts, "tattered")


@model("tent", 6000)
def tent():
    R = random.Random(71)
    seg = 12
    prof = [(1.75, 0.0), (1.56, 0.5), (1.05, 1.45), (0.42, 2.45), (0.22, 2.78)]
    body = lathe(prof, col=C.hide, seg=seg, smooth=38, cap=False, rot=(0, 0, 15))
    tones = [C.hide, C.hide_dark, mix(C.hide, P.leather, 0.45), mix(C.hide, "#6a5440", 0.5), C.hide, mix(C.hide_dark, P.leather_dark, 0.5)]
    R.shuffle(tones)

    def panel(c, n):
        k = int(((math.atan2(c.y, c.x) - math.radians(15)) % math.tau) / math.tau * seg) % seg
        col = tones[(k * 5) % len(tones)]
        if c.z < 0.3:
            col = mix(col, P.roof_red, 0.4)
        elif c.z > 2.5:
            col = mix(col, P.black, 0.4)
        return col

    paint_faces(body, panel)
    jitter(body, 0.05, seed=3, freq=1.3)
    for v in body.data.vertices:
        if v.co.z < 0.15:
            v.co.z = 0.0
    parts = [body]
    # заплаты
    for a, z, s in ((0.3, 1.0, 0.3), (2.6, 0.75, 0.36), (4.0, 1.35, 0.26), (5.4, 0.9, 0.3)):
        rr = lerp(1.56, 1.05, (z - 0.5) / 0.95) * math.cos(math.radians(15)) + 0.035
        n = Vector((math.cos(a), math.sin(a), 0.5)).normalized()
        patch = slab((s, s * 0.8, 0.03), col=mix(P.leather, P.thatch, 0.35), rot=(0, 0, R.uniform(0, 40)))
        orient(patch, (0, 0, 1), n, at=(math.cos(a) * rr, math.sin(a) * rr, z))
        parts.append(patch)
    # жерди из макушки
    for k in range(5):
        a = math.tau * k / 5 + 0.4
        parts.append(log((math.cos(a) * 0.3, math.sin(a) * 0.3, 2.3), (-math.cos(a) * 0.3, -math.sin(a) * 0.3, 3.3 + 0.1 * (k % 2)), 0.035, col=P.wood_dark, seg=5))
    parts.append(coil((0, 0, 2.72), (0, 0, 2.9), 0.2, turns=2, col=P.rope, seg=8, thick=0.04))
    # вход
    ap0 = 1.75 * math.cos(math.radians(15)) + 0.04
    ap1 = 1.06 * math.cos(math.radians(15)) + 0.06
    parts.append(raw([(-0.5, ap0, 0.0), (0.5, ap0, 0.0), (0.15, ap1, 1.5), (-0.15, ap1, 1.5)], [(0, 1, 2, 3)], col=P.black, smooth=0, recalc=False))
    for sx in (-1, 1):
        flap = tube([(sx * 0.56, ap0 + 0.06, 0.0), (sx * 0.42, (ap0 + ap1) / 2 + 0.08, 0.75), (sx * 0.17, ap1 + 0.06, 1.56)], [0.1, 0.085, 0.06], col=mix(C.hide, P.leather, 0.6), seg=6)
        parts.append(flap)
        # бивни у входа
        parts.append(tube([(sx * 1.0, ap0 + 0.22, 0.0), (sx * 1.08, ap0 + 0.3, 0.6), (sx * 0.9, ap0 + 0.22, 1.15), (sx * 0.62, ap0 + 0.1, 1.5)], [0.1, 0.085, 0.055, 0.0], col=P.bone, seg=6))
    parts.append(log((-0.34, ap1 + 0.09, 1.6), (0.34, ap1 + 0.09, 1.6), 0.04, col=P.bone, seg=5))
    parts.append(skull((0, ap1 + 0.06, 1.86), 0.17))
    # рваное знамя на шесте
    parts.append(log((0.05, -0.1, 2.6), (0.12, -0.25, 4.25), 0.04, col=P.wood_dark, seg=5))
    parts.append(log((-0.33, -0.2, 4.08), (0.55, -0.26, 4.08), 0.028, col=P.wood_dark, seg=5))
    parts.append(tattered(0.72, 1.05, (0.11, -0.2, 4.06), mix(P.roof_red, P.black, 0.25), mark=P.bone, seed=2))
    parts.append(skull((0.12, -0.25, 4.32), 0.09, horns=False))
    return join(parts, "tent")


@model("campfire", 800)
def campfire():
    R = random.Random(81)
    parts = []
    for k in range(8):
        a = math.tau * k / 8 + R.uniform(-0.1, 0.1)
        parts.append(boulder(R.uniform(0.12, 0.17), at=(math.cos(a) * 0.52, math.sin(a) * 0.52, 0), seed=k + 3, sub=1 if k % 2 else 2, cuts=3, scale=(1, 1, 0.8), dark=C.soot, rot=(0, 0, R.uniform(0, 90))))
    ash = lathe([(0.42, 0.0), (0.3, 0.04), (0.0, 0.06)], col=C.soot, seg=8, smooth=40, cap=False)
    parts.append(ash)
    for k in range(5):
        a = math.tau * k / 5 + 0.3
        lg = log((math.cos(a) * 0.4, math.sin(a) * 0.4, 0.05), (-math.cos(a) * 0.08, -math.sin(a) * 0.08, 0.42), 0.065, col=P.wood_dark, seg=6, r2=0.05, end=C.cut)
        paint_verts(lg, lambda co: mix(P.bark, C.soot, clamp01(1.0 - math.hypot(co.x, co.y) / 0.36)))
        parts.append(lg)
    parts.append(lathe([(0.26, 0.04), (0.2, 0.1), (0.0, 0.14)], col=C.ember, seg=7, mat=glow("ember", C.ember, 3.0), smooth=0, cap=False))
    parts.append(flames((0, 0, 0.1), r=0.24, h=0.62, n=4, seed=2))
    return join(parts, "campfire")


def clamp01(x):
    return max(0.0, min(1.0, x))


@model("brazier", 800)
def brazier():
    R = random.Random(82)
    parts = []
    for k in range(3):
        a = math.tau * k / 3 + 0.5
        parts.append(tube([(math.cos(a) * 0.36, math.sin(a) * 0.36, 0.0), (math.cos(a) * 0.2, math.sin(a) * 0.2, 0.5), (math.cos(a) * 0.14, math.sin(a) * 0.14, 0.86)], [0.035, 0.028, 0.03], col=P.iron, seg=5, mat=METAL()))
        b = math.tau * (k + 1) / 3 + 0.5
        parts.append(beam((math.cos(a) * 0.245, math.sin(a) * 0.245, 0.34), (math.cos(b) * 0.245, math.sin(b) * 0.245, 0.34), 0.025, 0.035, col=P.iron, mat=METAL()))
    bowl = lathe([(0.0, 0.8), (0.14, 0.82), (0.3, 0.92), (0.4, 1.08), (0.43, 1.14), (0.39, 1.14), (0.3, 1.02), (0.0, 0.98)], col=mix(P.iron, P.black, 0.2), seg=10, mat=METAL(), smooth=40)
    parts.append(bowl)
    parts.append(ring(0.41, 0.035, at=(0, 0, 1.13), h=0.06, col=mix(P.iron, P.steel, 0.3), seg=10, mat=METAL()))
    parts.append(lathe([(0.36, 1.07), (0.22, 1.16), (0.0, 1.2)], col=C.ember, seg=8, mat=glow("ember", C.ember, 3.0), smooth=0, cap=False))
    for k in range(4):
        a = math.tau * k / 4 + 0.7
        parts.append(boulder(0.07, at=(math.cos(a) * 0.24, math.sin(a) * 0.24, 1.1), seed=k, sub=1, cuts=0, col=C.soot, light=P.stone_shadow, dark=P.black, flat_bottom=False))
    parts.append(flames((0, 0, 1.14), r=0.16, h=0.3, n=3, seed=4))
    return join(parts, "brazier")


# ---------- знамёна ----------

def banner(team, dark, device):
    R = random.Random(91)
    parts = [log((0, 0, 0), (0, 0, 5.0), 0.065, col=P.wood_dark, seg=7, r2=0.05)]
    paint_grad(parts[0], mix(P.wood_dark, P.black, 0.3), P.wood)
    parts.append(block((0.5, 0.5, 0.2), at=(0, 0, 0), col=P.stone, seed=2, bevel=0.05))
    parts.append(ring(0.07, 0.02, at=(0, 0, 0.3), h=0.08, col=P.iron, seg=7, mat=METAL()))
    parts.append(lathe([(0.05, 0.0), (0.09, 0.06), (0.06, 0.14), (0.03, 0.18), (0.055, 0.26), (0.0, 0.42)], at=(0, 0, 4.98), col=P.gold, seg=6, mat=METAL(), smooth=30))
    zt = 4.62
    parts.append(log((-0.62, 0.07, zt), (0.62, 0.07, zt), 0.035, col=P.wood_dark, seg=6))
    for sx in (-1, 1):
        parts.append(sphere(0.055, at=(sx * 0.64, 0.07, zt), col=P.gold, seg=6, mat=METAL()))
    parts.append(coil((0, 0.0, zt - 0.06), (0, 0.0, zt + 0.06), 0.06, turns=3, col=P.rope, seg=6, thick=0.02))
    # полотнище с золотой каймой и ласточкиным хвостом
    w, h, trim, rows = 1.0, 3.1, 0.07, 8
    xs = [-w / 2, -w / 2 + trim, 0.0, w / 2 - trim, w / 2]
    verts, faces, fcols = [], [], []
    for j in range(rows + 1):
        v = j / rows
        for i, x in enumerate(xs):
            z = zt - 0.03 - h * v
            if j == rows:
                z = zt - 0.03 - h * (1.0 if i in (0, 1, 3, 4) else 0.8)
                if i in (1, 3):
                    z += 0.1
            y = 0.075 + math.sin(v * 5.0 + x * 1.5) * 0.045 * v + 0.05 * v * v
            verts.append((x * (1 - 0.04 * v), y, z))
    for j in range(rows):
        for i in range(4):
            a = j * 5 + i
            faces.append((a, a + 1, a + 6, a + 5))
            c = P.gold if i in (0, 3) else mix(team, dark, 0.25 * ((j % 2)) + 0.35 * j / rows)
            if j == 0:
                c = mix(P.gold, P.brass, 0.3) if i in (0, 3) else mix(P.gold, P.brass, 0.3)
            fcols.append(c)
    cloth = raw(verts, faces, col=team, smooth=70, face_cols=fcols, recalc=False, name="cloth")
    parts.append(cloth)
    # кайма вдоль хвостов
    cz = zt - 1.25
    yy = 0.075 + 0.03
    if device == "cross":
        parts.append(slab((0.16, 0.035, 0.62), at=(0, yy, cz), col=P.gold, mat=METAL()))
        parts.append(slab((0.5, 0.035, 0.16), at=(0, yy, cz + 0.08), col=P.gold, mat=METAL()))
    else:
        parts.append(slab((0.4, 0.035, 0.4), at=(0, yy, cz), col=P.gold, rot=(0, 45, 0), mat=METAL()))
        parts.append(slab((0.2, 0.045, 0.2), at=(0, yy, cz), col=dark, rot=(0, 45, 0)))
    return join(parts, "banner")


@model("banner_blue", 800)
def banner_blue():
    return banner(P.cloth_blue, "#1f3f86", "cross")


@model("banner_red", 800)
def banner_red():
    return banner(P.cloth_red, "#7c1f1a", "diamond")


# ---------- хозяйственная мелочь ----------

@model("barrel", 800)
def barrel_model():
    return barrel(0.36, 0.95, seed=2, hoops=(0.16, 0.5, 0.84))


@model("crate", 800)
def crate_model():
    return crate(0.8, seed=3)


@model("cart", 800)
def cart():
    R = random.Random(101)
    parts = []
    bz = 0.62
    for i in range(5):
        x = -0.4 + 0.2 * i
        parts.append(shade(slab((0.19, 1.3, 0.05), at=(x, 0, bz), col=R.choice(WOODS)), 0.06, R))
    dk = mix(P.wood, P.wood_dark, 0.4)
    for sx in (-1, 1):
        parts.append(shade(slab((0.05, 1.34, 0.26), at=(sx * 0.5, 0, bz + 0.15), col=P.wood, rot=(0, sx * 8, 0)), 0.05, R))
        parts.append(beam((sx * 0.45, -0.7, bz - 0.05), (sx * 0.4, 1.55, bz + 0.12), 0.06, 0.07, col=dk))
        parts.append(wheel(0.42, 0.09, at=(sx * 0.66, -0.05, 0.42), col=P.wood, spokes=4, seg=10, iron=False, phase=0.3 + sx))
    parts.append(slab((1.0, 0.05, 0.24), at=(0, -0.66, bz + 0.14), col=mix(P.wood, P.wood_light, 0.3)))
    parts.append(slab((1.0, 0.05, 0.2), at=(0, 0.66, bz + 0.12), col=mix(P.wood, P.wood_dark, 0.2)))
    parts.append(log((-0.7, -0.05, 0.42), (0.7, -0.05, 0.42), 0.04, col=P.wood_dark, seg=5))
    parts.append(slab((0.9, 0.1, 0.18), at=(0, -0.05, 0.52), col=dk))
    parts.append(log((-0.42, 1.5, bz + 0.12), (0.42, 1.5, bz + 0.12), 0.03, col=P.wood_light, seg=5))
    parts.append(beam((0, 0.6, bz - 0.03), (0, 0.72, 0.0), 0.07, 0.06, col=dk))
    parts.append(sack(0.24, 0.5, at=(-0.14, -0.2, bz + 0.02), seed=3, rot=(0, 0, 20), seg=7))
    parts.append(sack(0.2, 0.42, at=(0.2, 0.25, bz + 0.02), seed=5, col=mix(P.thatch, P.cloth_white, 0.4), rot=(12, 0, 60), seg=6))
    return join(parts, "cart")


@model("haystack", 800)
def haystack():
    R = random.Random(102)
    shade_hay = mix(P.thatch, P.wood_dark, 0.58)
    dry = mix(P.gold, P.white, 0.48)
    body = lathe([(0.94, 0), (0.96, 0.3), (0.72, 0.89), (0.36, 1.43), (0, 1.73)], seg=10)
    paint_grad(body, shade_hay, P.thatch)
    parts = [body, log((-0.06, 0, 1.42), (-0.17, 0.04, 2.04), 0.048, col=P.wood_dark, seg=5, end=C.cut)]

    # Под свесами видна тёмная сердцевина. У пучка выпуклый хребет и два
    # неровных конца, чтобы кромки читались и с высокого ракурса.
    acc = Acc()
    faces = [(0, 1, 2), (0, 2, 3),
             (1, 4, 5), (1, 5, 2), (2, 5, 6), (2, 6, 7), (2, 7, 3), (3, 7, 8),
             (0, 4, 1), (0, 5, 4), (0, 6, 5), (0, 7, 6), (0, 8, 7), (0, 3, 8)]

    def tier(n, phase, r_top, z_top, r_edge, z_edge, light):
        for k in range(n):
            a = math.tau * k / n + phase + R.uniform(-0.045, 0.045)
            out = Vector((math.cos(a), math.sin(a), 0))
            side = Z.cross(out) * (math.pi * r_edge / n * R.uniform(1.06, 1.36))
            root = out * r_top + Z * (z_top + R.uniform(-0.04, 0.04))
            root.x -= 0.12 * (z_top / 1.8) ** 2
            edge = out * (r_edge + R.uniform(-0.07, 0.075)) + Z * (z_edge + R.uniform(-0.08, 0.08))
            mid = vmix(root, edge, 0.54) + out * 0.13 + side * R.uniform(-0.33, 0.33)
            ridge = mid + out * 0.07
            left = edge - side * 0.55 - Z * R.uniform(0.02, 0.15)
            right = edge + side * 0.51 - Z * R.uniform(0.02, 0.15)
            rim = edge - out * 0.09 + Z * 0.11
            col = mix(P.thatch, dry, R.uniform(0, 0.56) + light)
            dark = mix(col, P.wood, R.uniform(0.22, 0.48))
            acc.add([root, mid - side * 0.83, ridge, mid + side * 0.83,
                     rim - side, left, edge + Z * 0.06, right, rim + side],
                    faces, [col, dark, dark, col, col, dark, dark, col] + [shade_hay] * 6)
            tip = R.choice([left, right]) + out * 0.08
            tip.z = max(0.02, tip.z - 0.09)
            acc.stick(ridge - out * 0.02, tip, 0.044, col=dry, tip=True)
            if z_edge < 0.3:
                acc.stick(edge - out * 0.17, out * R.uniform(1.23, 1.36) + side * 0.7 + Z * 0.02,
                          0.05, col=col, tip=True)

    tier(14, 0.0, 0.68, 0.87, 1.12, 0.24, 0)
    tier(11, 0.2, 0.34, 1.40, 0.94, 0.73, 0.14)
    tier(8, 0.5, 0.08, 1.81, 0.65, 1.19, 0.32)
    parts.append(acc.build("straw", smooth=52))

    # Вилы на ближнем склоне, зубья разведены в плоскости кадра.
    foot = Vector((0.22, -1.27, 0.02))
    top = Vector((0.86, -0.61, 1.44))
    d = (top - foot).normalized()
    s = Vector((0.93, 0.0, -0.36))
    parts.append(log(foot, top, 0.049, col=P.wood_dark, seg=5, end=C.cut))
    parts.append(log(top - d * 0.19, top, 0.064, col=P.iron, seg=4, mat=METAL()))
    parts.append(beam(top - s * 0.25, top + s * 0.25, 0.065, col=P.iron, mat=METAL()))
    for k in (-1, 0, 1):
        base = top + s * 0.215 * k
        parts.append(tube([base, base + d * 0.29, base + d * 0.48 + s * 0.04 * k],
                          [0.041, 0.032, 0], col=P.iron, mat=METAL(), seg=4))
    return join(parts, "haystack")


@model("well", 800)
def well():
    R = random.Random(103)
    parts = []
    n = 6
    for k in range(n):
        a = math.tau * k / n
        parts.append(block((0.82, 0.3, 0.66 + R.uniform(-0.04, 0.05)), at=(math.cos(a) * 0.72, math.sin(a) * 0.72, 0), rot=(0, 0, math.degrees(a) + 90), col=mix(P.stone, P.stone_light, R.uniform(0, 0.7)), seed=k, bevel=0.05, jit=0.02))
    parts.append(raw([(math.cos(math.tau * k / 8) * 0.62, math.sin(math.tau * k / 8) * 0.62, 0.3) for k in range(8)], [tuple(range(8))], col=mix(P.roof_blue, P.black, 0.45), smooth=0))
    dk = mix(P.wood, P.wood_dark, 0.4)
    for sx in (-1, 1):
        parts.append(slab((0.13, 0.13, 2.0), at=(sx * 0.82, 0, 0.1), col=dk, base=True))
    parts.append(log((-0.9, 0, 1.45), (0.9, 0, 1.45), 0.07, col=P.wood, seg=6, end=C.cut))
    parts.append(coil((-0.22, 0, 1.45), (0.22, 0, 1.45), 0.07, turns=4, col=P.rope, seg=6, thick=0.025))
    parts.append(slab((0.035, 0.035, 0.3), at=(0.97, 0, 1.33), col=P.iron, mat=METAL()))
    parts.append(slab((0.16, 0.035, 0.035), at=(1.04, 0, 1.2), col=P.iron, mat=METAL()))
    parts.append(rope([(0.05, 0.02, 1.4), (0.05, 0.02, 0.98)], r=0.016, seg=4))
    bucket = lathe([(0.1, 0.0), (0.13, 0.22)], at=(0.05, 0.02, 0.74), col=P.wood_light, seg=7, smooth=30)
    parts.append(bucket)
    parts.append(ring(0.118, 0.012, at=(0.05, 0.02, 0.86), h=0.03, col=P.iron, seg=7, mat=METAL()))
    parts += gable_roof(2.3, 1.7, 2.02, 0.55, col=mix(P.roof_red, P.wood_dark, 0.25), rows=2, cols=4, thick=0.07, seed=4, barge=None)
    parts.append(beam((-0.9, 0, 2.06), (0.9, 0, 2.06), 0.1, 0.1, col=dk))
    return join(parts, "well")


@model("signpost", 800)
def signpost():
    R = random.Random(104)
    parts = [plank((0.14, 0.14, 2.3), at=(0, 0, 0), col=mix(P.wood, P.wood_dark, 0.4), base=True, bevel=0.025, rot=(3, -4, 10))]
    paint_grad(parts[0], mix(P.wood_dark, P.black, 0.3), P.wood)

    def board(z, yaw, ln, col, flip):
        pts = [(-0.1, -0.13), (ln - 0.2, -0.13), (ln, 0.0), (ln - 0.2, 0.13), (-0.1, 0.13), (-0.02, 0.0)]
        ob = prism(pts, 0.05, col=col, bevel=0.012, seg=1)
        marks = [slab((ln * 0.45, 0.025, 0.012), at=(ln * 0.35, 0.045, 0.053), col=P.wood_dark), slab((ln * 0.3, 0.025, 0.012), at=(ln * 0.3, -0.04, 0.053), col=P.wood_dark),
                 cyl(0.018, 0.02, at=(0.02, 0.0, 0.055), col=P.iron, seg=5, mat=METAL())]
        ob = join([ob] + marks, "board")
        move(ob, rot=(90, 0, 0))
        move(ob, at=(0, -0.07 if not flip else -0.07, 0))
        move(ob, rot=(R.uniform(-4, 4), R.uniform(-6, 6), yaw))
        move(ob, at=(0.02, 0.0, z))
        return ob

    parts.append(board(1.95, 12, 0.95, mix(P.wood_light, P.thatch, 0.3), False))
    parts.append(board(1.58, 168, 0.85, P.wood_light, True))
    parts.append(board(1.22, 80, 0.7, mix(P.wood, P.wood_light, 0.4), False))
    parts.append(boulder(0.16, at=(0.16, 0.1, 0), seed=5, sub=1, cuts=2))
    parts.append(boulder(0.13, at=(-0.15, 0.08, 0), seed=6, sub=1, cuts=2))
    parts.append(boulder(0.12, at=(0.0, -0.17, 0), seed=7, sub=1, cuts=2))
    return join(parts, "signpost")


@model("fence", 800)
def fence():
    R = random.Random(105)
    parts = []
    xs = [-1.9, 0.0, 1.9]
    dk = mix(P.wood, P.wood_dark, 0.35)
    hs = []
    for x in xs:
        h = R.uniform(1.15, 1.35)
        hs.append(h)
        lean = (R.uniform(-0.05, 0.05), R.uniform(-0.06, 0.06))
        p = tube([(x, 0, -0.05), (x + lean[0] * 0.5, lean[1] * 0.5, h * 0.85), (x + lean[0], lean[1], h)], [0.09, 0.075, 0.0], col=dk, seg=6, smooth=50)
        paint_grad(p, mix(dk, P.black, 0.3), mix(dk, P.wood_light, 0.3))
        parts.append(p)
    for xa, xb in zip(xs, xs[1:]):
        for z, r in ((0.95, 0.055), (0.5, 0.06)):
            za, zb = z + R.uniform(-0.06, 0.06), z + R.uniform(-0.06, 0.06)
            off = R.choice((-1, 1)) * 0.085
            rail = log((xa - 0.16, off, za), (xb + 0.16, off, zb), r, col=R.choice(WOODS), seg=6, r2=r * 0.85, end=C.cut)
            parts.append(rail)
        # косая жердь
        s = R.choice((-1, 1))
        parts.append(log((xa + 0.2, -0.1, 0.1 if s > 0 else 1.05), (xb - 0.2, -0.1, 1.05 if s > 0 else 0.1), 0.04, col=mix(P.wood, P.wood_light, 0.3), seg=5, end=C.cut))
    for x in xs:
        for z in (0.95, 0.5):
            parts.append(coil((x, -0.0, z - 0.06), (x, 0.0, z + 0.06), 0.085, turns=2, col=P.rope, seg=6, thick=0.022))
    return join(parts, "fence")


@model("loot_bag", 800)
def loot_bag():
    R = random.Random(106)
    col = mix(P.leather, P.thatch, 0.3)
    r, h = 0.27, 0.52
    body = lathe([(r * 0.6, 0.0), (r * 0.98, h * 0.12), (r, h * 0.42), (r * 0.74, h * 0.72), (r * 0.36, h * 0.86), (r * 0.5, h * 0.97), (r * 0.52, h)], col=col, seg=10, smooth=70, cap=False)
    jitter(body, 0.02, seed=4, freq=3.0)
    paint_grad(body, mix(col, P.black, 0.35), mix(col, P.white, 0.1))
    bottom = cyl(r * 0.6, 0.01, at=(0, 0, 0.005), col=mix(col, P.black, 0.4), seg=10)
    parts = [body, bottom]
    parts.append(ring(r * 0.33, 0.025, at=(0, 0, h * 0.86), h=0.05, col=P.rope, seg=8))
    parts.append(rope([(r * 0.36, 0, h * 0.86), (r * 0.6, 0.05, h * 0.7), (r * 0.66, 0.08, h * 0.5)], r=0.014, seg=4))
    # золото в горловине и рядом
    parts.append(lathe([(r * 0.47, h * 0.9), (r * 0.3, h * 0.99), (0.0, h * 1.02)], col=P.gold, seg=8, mat=METAL(), smooth=30, cap=False))
    for (x, y, z, rot) in ((0.1, 0.02, h * 1.0, (20, 10, 0)), (-0.06, 0.08, h * 1.01, (-15, 20, 0)), (0.0, -0.09, h * 0.99, (10, -25, 0)),
                           (0.36, 0.12, 0.012, (0, 0, 0)), (0.3, -0.2, 0.012, (0, 0, 0)), (0.42, -0.04, 0.03, (25, 0, 30)), (-0.33, 0.22, 0.012, (0, 0, 0))):
        parts.append(cyl(0.05, 0.016, at=(x, y, z), rot=rot, col=mix(P.gold, "#ffd860", 0.3), seg=7, mat=METAL()))
    patch = slab((0.12, 0.02, 0.1), at=(0.0, r * 0.97, h * 0.4), col=mix(col, P.leather_dark, 0.5), rot=(-8, 0, 12))
    parts.append(patch)
    return join(parts, "loot_bag")


SHEETS = [
    ("prop_bridge", ["bridge"], dict(yaw=40)),
    ("prop_bridge_broken", ["bridge_broken"], dict(yaw=40)),
    ("prop_shots", ["bolt", "arrow", "boulder", "keg"], dict(gap=0.3, yaw=60)),
    ("prop_tower", ["watchtower", "mine_entrance"], dict(gap=1.5)),
    ("prop_ruins", ["ruin_arch", "ruin_pillar", "ruin_wall", "ruin_altar"], dict(gap=1.0)),
    ("prop_camp", ["tent", "campfire", "brazier", "banner_blue", "banner_red"], dict(gap=0.8)),
    ("prop_small", ["barrel", "crate", "cart", "haystack", "well"], dict(gap=0.5)),
    ("prop_small2", ["signpost", "fence", "loot_bag"], dict(gap=0.5)),
    ("prop_altar", ["ruin_altar", "campfire", "loot_bag"], dict(gap=0.4, zoom=1.0)),
]

run(SHEETS)
