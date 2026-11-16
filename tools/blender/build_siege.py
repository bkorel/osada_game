"""Осадные орудия из нескольких узлов: баллиста и катапульта.
Blender -b --factory-startup -P tools/blender/build_siege.py [-- preview only=a,b]

Узлы:
  ballista -> base (меш), turret (меш, ось вращения (0,0,0.9)) -> bolt (меш)
  catapult -> base (меш), arm (меш, ось на шарнире, вдоль X) -> stone (меш)
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from envkit import *  # noqa: E402,F401,F403
import siege_zeppelin  # noqa: E402,F401  цеппелин регистрируется в REG; only=zeppelin не пересобирает остальные

Z = Vector((0, 0, 1))
DK = mix(P.wood, P.wood_dark, 0.5)
LT = mix(P.wood, P.wood_light, 0.6)
IRON = mix(P.iron, P.black, 0.1)

TURRET_PIVOT = (0.0, 0.0, 0.9)
TILT = 6.0  # возвышение ложа баллисты, градусы
ARM_PIVOT = (0.0, 0.8, 0.74)
ARM_COCKED = 8.0    # рычаг взведён: смотрит назад (-Y) и на 8° выше горизонта
ARM_RELEASE = 80.0  # рычаг у подушки: 80° над горизонтом
# поворот узла arm вокруг X от взведённого положения до удара о подушку:
ARM_FIRE_DEG = -(ARM_RELEASE - ARM_COCKED)


def iron_band(size, at, rot=(0, 0, 0)):
    return slab(size, at=at, rot=rot, col=IRON, mat=METAL())


def crank(x, y, z, r=0.2, sx=1):
    """Ворот-крестовина на конце вала (вал вдоль X)."""
    parts = []
    for k in range(4):
        a = math.tau * k / 4 + 0.5
        parts.append(beam((x, y, z), (x, y + math.cos(a) * r, z + math.sin(a) * r), 0.035, 0.035, col=LT, up=(1, 0, 0)))
    parts.append(cyl(0.055, 0.07, at=(x, y, z), rot=(0, 90, 0), col=IRON, seg=6, mat=METAL()))
    return parts


def shot(length, r):
    """Болт вдоль +Y с центром в нуле (тот же вид, что у снаряда bolt)."""
    y0, y1 = -length / 2, length / 2
    hl = length * 0.2
    parts = [tube([(0, y0 + length * 0.015, 0), (0, y1 - hl * 0.85, 0)], r, col=P.wood_light, seg=6, smooth=60)]
    head = lathe([(r * 1.15, 0.0), (r * 2.3, hl * 0.2), (r * 1.25, hl * 0.6), (0.0, hl)], col=mix(P.steel, P.iron, 0.35), seg=4, mat=METAL(), smooth=0)
    orient(head, (0, 0, 1), (0, 1, 0), at=(0, y1 - hl, 0))
    parts.append(head)
    band = cyl(r * 1.4, length * 0.045, col=P.iron, seg=6, mat=METAL())
    orient(band, (0, 0, 1), (0, 1, 0), at=(0, y1 - hl - length * 0.02, 0))
    parts.append(band)
    acc = Acc()
    fw = r * 3.0
    ya, yb = y0 + length * 0.04, y0 + length * 0.27
    for k in range(3):
        a = math.radians(90 + 120 * k)
        d = Vector((math.cos(a), 0, math.sin(a)))
        ym = (ya + yb) / 2
        acc.add([d * r * 0.7 + Vector((0, ya, 0)), d * r * 0.7 + Vector((0, ym, 0)), d * (r + fw) + Vector((0, ym - length * 0.03, 0)), d * (r + fw) + Vector((0, ya - length * 0.02, 0))], [(0, 1, 2, 3)], P.cloth_red)
        acc.add([d * r * 0.7 + Vector((0, ym, 0)), d * r * 0.7 + Vector((0, yb, 0)), d * (r + fw * 0.25) + Vector((0, yb - length * 0.02, 0)), d * (r + fw) + Vector((0, ym - length * 0.03, 0))], [(0, 1, 2, 3)], P.cloth_white)
    parts.append(acc.build("vanes", smooth=0))
    return join(parts, "shot")


def tilt_about(ob, deg, point):
    m = Matrix.Translation(point) @ Matrix.Rotation(math.radians(deg), 4, "X") @ Matrix.Translation(-Vector(point))
    ob.data.transform(m)
    return ob


# ---------- баллиста ----------

@model("ballista", 5000)
def ballista():
    R = random.Random(201)
    root = empty("ballista")

    # --- основание: тренога с поворотным кругом ---
    b = []
    feet = []
    for k in range(3):
        a = math.radians(-90 + 120 * k)
        d = Vector((math.cos(a), math.sin(a), 0))
        foot = d * 0.98
        feet.append(foot)
        b.append(beam(foot + Z * 0.14, d * 0.12 + Z * 0.7, 0.17, 0.2, col=R.choice((P.wood, DK)), bevel=0.025))
        b.append(block((0.34, 0.34, 0.12), at=(foot.x, foot.y, 0), rot=(0, 0, math.degrees(a)), col=DK, seed=k, bevel=0.03, jit=0.0))
        b.append(iron_band((0.2, 0.2, 0.05), (foot.x * 0.93, foot.y * 0.93, 0.15), rot=(0, 0, math.degrees(a))))
        # подкос от ноги к кругу
        b.append(beam(d * 0.62 + Z * 0.36, d * 0.34 + Z * 0.8, 0.08, 0.08, col=LT))
    for k in range(3):
        p, q = feet[k], feet[(k + 1) % 3]
        b.append(beam(vmix(p, q, 0.08) + Z * 0.2, vmix(q, p, 0.08) + Z * 0.2, 0.08, 0.1, col=mix(P.wood, P.wood_light, 0.3)))
    post = cyl(0.17, 0.62, at=(0, 0, 0.2), col=DK, seg=10, base=True)
    paint_grad(post, mix(DK, P.black, 0.3), DK)
    b.append(post)
    b.append(ring(0.165, 0.02, at=(0, 0, 0.42), h=0.06, col=IRON, seg=10, mat=METAL()))
    table = cyl(0.46, 0.12, at=(0, 0, 0.78), col=P.wood, seg=14, base=True, bevel=0.015)
    shade_faces(table, 0.05, 3)
    b.append(table)
    b.append(ring(0.455, 0.022, at=(0, 0, 0.84), h=0.06, col=IRON, seg=14, mat=METAL()))
    # ящик с запасными болтами между передними ногами
    b.append(crate(0.34, at=(0.0, 0.72, 0.0), rot=(0, 0, 8), seed=4, h=0.36))
    for k, (dx, dy, tx, ty) in enumerate(((-0.07, -0.04, -6, 5), (0.06, 0.0, 4, -7), (0.0, 0.07, -3, -4))):
        s = shot(0.8, 0.026)
        move(s, rot=(90, 0, 0))            # остриём вверх
        move(s, rot=(tx, ty, 0))
        move(s, at=(dx, 0.72 + dy, 0.46))
        b.append(s)
    base = named(join(b, "base"), "base")

    # --- поворотная часть ---
    t = []
    sz = 1.3  # высота оси ложа
    stock = plank((0.2, 2.2, 0.16), at=(0, -0.1, sz), col=P.wood, bevel=0.025)
    paint_grad(stock, DK, mix(P.wood, P.wood_light, 0.25), axis=1)
    t.append(stock)
    t.append(slab((0.075, 1.95, 0.02), at=(0, 0.0, sz + 0.085), col=LT))
    for y in (-0.82, -0.2, 0.45):
        t.append(iron_band((0.225, 0.06, 0.185), (0, y, sz)))
    t.append(iron_band((0.215, 0.06, 0.15), (0, 0.985, sz - 0.02)))
    # рама с торсионами
    fy = 0.78
    for z in (sz - 0.33, sz + 0.33):
        t.append(plank((1.1, 0.18, 0.1), at=(0, fy, z), col=DK, bevel=0.02))
        for sx in (-1, 1):
            t.append(iron_band((0.12, 0.2, 0.115), (sx * 0.52, fy, z)))
    for x in (-0.5, -0.17, 0.17, 0.5):
        t.append(plank((0.09, 0.16, 0.6), at=(x, fy, sz), col=P.wood, bevel=0.015))
    for sx in (-1, 1):
        x = sx * 0.335
        t.append(coil((x, fy, sz - 0.28), (x, fy, sz + 0.28), 0.062, turns=7, col=P.rope, seg=8, thick=0.022))
        for z in (sz - 0.395, sz + 0.395):
            t.append(cyl(0.1, 0.035, at=(x, fy, z), col=mix(P.iron, P.steel, 0.3), seg=8, mat=METAL()))
        t.append(beam((x - 0.13, fy, sz + 0.43), (x + 0.13, fy, sz + 0.43), 0.035, 0.035, col=IRON, mat=METAL()))
        # плечо лука
        tip = Vector((sx * 1.2, 0.36, sz))
        arm = tube([(x, fy, sz), (sx * 0.8, 0.63, sz), tip], [0.066, 0.052, 0.036], col=LT, seg=7, smooth=70)
        paint_grad(arm, P.wood, LT, axis=0) if sx > 0 else paint_grad(arm, LT, P.wood, axis=0)
        t.append(arm)
        t.append(coil(tip + Vector((-sx * 0.16, 0.1, 0)), tip + Vector((-sx * 0.05, 0.03, 0)), 0.04, turns=3, col=IRON, seg=6, thick=0.012))
        t.append(sphere(0.045, at=tip, col=IRON, seg=6, mat=METAL()))
        # тетива
        t.append(rope([tip + Vector((0, 0, 0.0)), (sx * 0.03, -0.62, sz + 0.115)], r=0.014, seg=4, col=mix(P.rope, P.white, 0.2)))
    # зацеп и спуск
    t.append(iron_band((0.11, 0.15, 0.07), (0, -0.66, sz + 0.115)))
    t.append(iron_band((0.03, 0.05, 0.12), (0, -0.74, sz + 0.16), rot=(-25, 0, 0)))
    t.append(beam((0.0, -0.78, sz + 0.02), (0.0, -0.95, sz - 0.2), 0.03, 0.03, col=IRON, mat=METAL()))
    # ворот сзади
    wy, wz = -1.05, sz - 0.15
    for sx in (-1, 1):
        t.append(plank((0.05, 0.2, 0.3), at=(sx * 0.125, wy, wz + 0.03), col=DK, bevel=0.012))
        t += crank(sx * 0.34, wy, wz, r=0.2)
    t.append(log((-0.34, wy, wz), (0.34, wy, wz), 0.05, col=DK, seg=6))
    t.append(coil((-0.09, wy, wz), (0.09, wy, wz), 0.05, turns=4, col=P.rope, seg=6, thick=0.02))
    t.append(rope([(0, wy + 0.05, wz + 0.06), (0, -0.74, sz + 0.1)], r=0.012, seg=4))
    upper = join(t, "upper")
    tilt_about(upper, TILT, (0, 0, sz - 0.08))
    # вилка на поворотном круге (не наклоняется)
    y = []
    y.append(cyl(0.3, 0.1, at=(0, 0, 0.9), col=DK, seg=12, base=True, bevel=0.012))
    for sx in (-1, 1):
        y.append(plank((0.07, 0.36, 0.42), at=(sx * 0.145, 0, 0.98), col=P.wood, base=True, bevel=0.02))
        y.append(cyl(0.05, 0.03, at=(sx * 0.19, 0, sz - 0.08), rot=(0, 90, 0), col=mix(P.iron, P.steel, 0.4), seg=6, mat=METAL()))
    turret = named(join([upper] + y, "turret"), "turret")

    bolt = shot(1.45, 0.032)
    move(bolt, at=(0, 0.08, sz + 0.118))
    tilt_about(bolt, TILT, (0, 0, sz - 0.08))
    lo, hi, _ = measure(bolt)
    named(bolt, "bolt")

    pivot(turret, TURRET_PIVOT)
    pivot(bolt, (lo + hi) / 2)
    parent(base, root)
    parent(turret, root)
    parent(bolt, turret)
    return root


# ---------- катапульта ----------

def arm_dir(elev):
    a = math.radians(elev)
    return Vector((0, -math.cos(a), math.sin(a)))


@model("catapult", 5000)
def catapult():
    R = random.Random(202)
    root = empty("catapult")
    px, py, pz = ARM_PIVOT

    # --- рама на колёсах ---
    b = []
    fz = 0.56
    for sx in (-1, 1):
        side = plank((0.22, 3.0, 0.26), at=(sx * 0.8, 0, fz), col=P.wood, bevel=0.03)
        shade(side, 0.05, R)
        b.append(side)
        for y in (-1.38, -0.3, 1.38):
            b.append(iron_band((0.245, 0.07, 0.285), (sx * 0.8, y, fz)))
    for y, col in ((-1.36, DK), (1.36, DK), (0.1, P.wood)):
        b.append(plank((1.5, 0.2, 0.2), at=(0, y, fz - 0.01), col=col, bevel=0.025))
    # оси и колёса
    for y in (-1.0, 1.0):
        b.append(log((-1.14, y, 0.42), (1.14, y, 0.42), 0.055, col=DK, seg=6))
        for sx in (-1, 1):
            b.append(wheel(0.42, 0.13, at=(sx * 1.04, y, 0.42), col=P.wood, spokes=8, seg=14, phase=R.uniform(0, 1)))
    # торсион: пучок канатов поперёк рамы
    b.append(coil((-0.69, py, pz), (-0.1, py, pz), 0.085, turns=7, col=P.rope, seg=8, thick=0.03))
    b.append(coil((0.1, py, pz), (0.69, py, pz), 0.085, turns=7, col=P.rope, seg=8, thick=0.03))
    for sx in (-1, 1):
        b.append(plank((0.24, 0.5, 0.34), at=(sx * 0.8, py, fz + 0.2), col=DK, bevel=0.03))
        b.append(cyl(0.17, 0.05, at=(sx * 0.945, py, pz), rot=(0, 90, 0), col=mix(P.iron, P.steel, 0.25), seg=10, mat=METAL()))
        b.append(beam((sx * 0.98, py - 0.22, pz - 0.12), (sx * 0.98, py + 0.24, pz + 0.16), 0.04, 0.04, col=IRON, mat=METAL()))
    # стойки с подушкой
    top = pz + 1.62
    cy = py - 0.02
    for sx in (-1, 1):
        x = sx * 0.62
        b.append(plank((0.17, 0.2, top - fz + 0.05), at=(x, cy, fz + 0.1), col=P.wood, base=True, bevel=0.025))
        b.append(beam((x, cy + 0.08, top - 0.3), (sx * 0.8, 1.3, fz + 0.12), 0.12, 0.13, col=LT, bevel=0.0))
        b.append(beam((x, cy - 0.08, top - 0.75), (sx * 0.8, cy - 0.75, fz + 0.12), 0.1, 0.11, col=mix(P.wood, P.wood_light, 0.3)))
        b.append(iron_band((0.19, 0.22, 0.07), (x, cy, top - 0.28)))
        b.append(iron_band((0.19, 0.22, 0.07), (x, cy, fz + 0.3)))
    bar_z = pz + 1.45 * math.sin(math.radians(ARM_RELEASE)) + 0.04
    bar_y = py - 1.45 * math.cos(math.radians(ARM_RELEASE)) + 0.235
    b.append(plank((1.6, 0.18, 0.2), at=(0, bar_y, bar_z), col=DK, bevel=0.03))
    pad_col = mix(P.leather, P.thatch, 0.35)
    pad = lathe([(0.12, -0.42), (0.19, -0.36), (0.2, -0.12), (0.185, 0.0), (0.2, 0.12), (0.19, 0.36), (0.12, 0.42)], col=pad_col, seg=10, smooth=60)
    paint_faces(pad, lambda c, n: mix(pad_col, P.leather_dark, 0.3) if abs(abs(c.z) - 0.24) > 0.14 and abs(c.z) > 0.1 else None)
    move(pad, rot=(0, 90, 0))
    move(pad, at=(0, bar_y, bar_z))
    b.append(pad)
    for x in (-0.3, 0.0, 0.3):
        b.append(ring(0.197, 0.014, at=(x, bar_y, bar_z), rot=(0, 90, 0), h=0.035, col=P.rope, seg=10))
    # ворот сзади и канат
    wy, wz = -1.18, fz + 0.3
    for sx in (-1, 1):
        b.append(plank((0.1, 0.22, 0.3), at=(sx * 0.8, wy, fz + 0.26), col=DK, bevel=0.02))
        b += crank(sx * 0.95, wy, wz, r=0.26)
    b.append(log((-0.95, wy, wz), (0.95, wy, wz), 0.06, col=DK, seg=7))
    b.append(coil((-0.28, wy, wz), (0.28, wy, wz), 0.06, turns=7, col=P.rope, seg=7, thick=0.024))
    b.append(rope([(0.05, wy + 0.02, wz + 0.07), (0.1, wy + 0.3, wz + 0.02), (0.02, wy + 0.6, fz + 0.16), (-0.06, wy + 0.9, fz + 0.14)], r=0.02, seg=5))
    base = named(join(b, "base"), "base")

    # --- метательный рычаг (взведён) ---
    a = []
    d = arm_dir(ARM_COCKED)
    n = Vector((0, d.z, -d.y))           # «верх» рычага (в сторону, куда смотрит ковш)
    P0 = Vector(ARM_PIVOT)
    s0, s1 = -0.26, 2.2

    def sect(s, w, h):
        c = P0 + d * s
        return [c + Vector((-w / 2, 0, 0)) - n * h / 2, c + Vector((w / 2, 0, 0)) - n * h / 2, c + Vector((w / 2, 0, 0)) + n * h / 2, c + Vector((-w / 2, 0, 0)) + n * h / 2]

    beam_ob = hexa(sect(s0, 0.17, 0.2), sect(s1, 0.1, 0.11), col=P.wood, bevel=0.022)
    paint_verts(beam_ob, lambda co: mix(DK, LT, max(0.0, min(1.0, (co - P0).dot(d) / s1))))
    a.append(beam_ob)

    def wrap(s, w, h, ln, mat=None, col=IRON):
        c = P0 + d * s
        ob = slab((w, ln, h), col=col, mat=mat)
        orient(ob, (0, 1, 0), d, at=c)
        return ob

    def size_at(s):
        t = (s - s0) / (s1 - s0)
        return lerp(0.17, 0.1, t), lerp(0.2, 0.11, t)

    for s in (-0.2, 0.55, 1.25, 1.95):
        w, h = size_at(s)
        a.append(wrap(s, w + 0.03, h + 0.03, 0.06, METAL()))
    # обмотка канатом у шарнира и у ковша
    for s_a, s_b, turns in ((0.14, 0.4, 4), (1.5, 1.72, 4)):
        w, h = size_at((s_a + s_b) / 2)
        a.append(coil(P0 + d * s_a, P0 + d * s_b, max(w, h) * 0.56, turns=turns, col=P.rope, seg=8, thick=0.02))
    hub = cyl(0.13, 0.26, col=DK, seg=10, rot=(0, 90, 0), at=tuple(P0))
    a.append(hub)
    a.append(cyl(0.05, 0.3, col=mix(P.iron, P.steel, 0.3), seg=6, rot=(0, 90, 0), at=tuple(P0), mat=METAL()))
    # ковш
    bc = P0 + d * (s1 + 0.22)
    bowl = lathe([(0.0, -0.15), (0.17, -0.12), (0.28, -0.02), (0.31, 0.07), (0.27, 0.07), (0.23, 0.0), (0.13, -0.07), (0.0, -0.09)], col=DK, seg=10, smooth=50)
    paint_faces(bowl, lambda c, nn: mix(P.leather_dark, P.black, 0.3) if (nn.z > 0.2 and math.hypot(c.x, c.y) < 0.27) else None)
    orient(bowl, (0, 0, 1), n, at=bc)
    a.append(bowl)
    rim = ring(0.285, 0.035, at=(0, 0, 0.055), h=0.045, col=IRON, seg=10, mat=METAL())
    orient(rim, (0, 0, 1), n, at=bc)
    a.append(rim)
    for sx in (-1, 1):
        a.append(beam(P0 + d * (s1 - 0.12) + Vector((sx * 0.05, 0, 0)), bc + Vector((sx * 0.2, 0, 0)) - n * 0.08 - d * 0.08, 0.035, 0.035, col=IRON, mat=METAL()))
    # крюк для спускового каната
    a.append(ring(0.045, 0.014, at=tuple(P0 + d * 1.86 - n * 0.1), rot=(0, 90, 0), h=0.02, col=IRON, seg=6, mat=METAL()))
    arm = named(join(a, "arm"), "arm")

    stone = boulder(0.23, seed=77, scale=(1, 1, 0.95), flat_bottom=False, boxy=0.18, cuts=10, rough=0.14, lo=0.68, sub=3)
    lo, hi, _ = measure(stone)
    move(stone, at=-(lo + hi) / 2)
    sc = bc + n * 0.12
    move(stone, at=sc)
    named(stone, "stone")

    pivot(arm, ARM_PIVOT)
    pivot(stone, sc)
    parent(base, root)
    parent(arm, root)
    parent(stone, arm)
    return root


def info():
    for name, fn in REG:
        reset()
        root = fn()
        bpy.context.view_layer.update()
        print("NODES", name)
        for o in [root] + list(root.children_recursive):
            w = o.matrix_world.translation
            print("   %-10s parent=%-10s type=%-5s world=(%.3f, %.3f, %.3f) local=(%.3f, %.3f, %.3f) tris=%s" % (
                o.name, o.parent.name if o.parent else "-", o.type, w.x, w.y, w.z, o.location.x, o.location.y, o.location.z, tris(o) if o.type == "MESH" else "-"))
    print("CATAPULT arm: rotate about X by %.1f deg (cocked -> release)" % ARM_FIRE_DEG)


def fired_preview():
    """Проверка осей: катапульта после выстрела, баллиста с повёрнутой башней и без болта."""
    reset()
    c = catapult()
    arm = next(o for o in c.children if o.name == "arm")
    arm.rotation_euler = (math.radians(ARM_FIRE_DEG), 0, 0)
    bl = ballista()
    bl.location.x = 3.4
    tur = next(o for o in bl.children if o.name == "turret")
    tur.rotation_euler = (0, 0, math.radians(40))
    bpy.context.view_layer.update()
    preview("siege_fired_p24", yaw=62, pitch=20, zoom=0.9, size=(1280, 720))


SHEETS = [
    ("siege_ballista", ["ballista"], dict(zoom=1.0, yaw=35)),
    ("siege_catapult", ["catapult"], dict(zoom=1.0, yaw=55)),
]

run(SHEETS)
if SHOW:
    fired_preview()
    reset()
    ballista()
    preview("siege_ballista_back", yaw=215, pitch=30, zoom=1.0, size=(1280, 720))
    reset()
    catapult()
    preview("siege_catapult_back", yaw=200, pitch=28, zoom=1.0, size=(1280, 720))
info()
