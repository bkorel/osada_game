"""Рыцарь осаждающих: полный доспех из тёмной стали, закрытый шлем с жёлтым плюмажем,
чёрно-жёлтая накидка, треугольный щит, длинный меч."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403


def kite_shield(W=0.29, H=0.96):
    """Треугольный выгнутый щит, четверти чёрные и жёлтые. Лицо в +Y, верх +Z."""
    def hw(v):
        if v < 0.55:
            return W * (0.06 + 0.94 * (v / 0.55) ** 0.75)
        return W * (1.0 - 0.08 * ((v - 0.55) / 0.45) ** 2)

    def depth(x):
        return 0.05 - x * x * 0.8

    def fn(u, v):
        x = (2.0 * u - 1.0) * hw(v)
        return (x, depth(x), (v - 0.58) * H)

    # У grid обход по X, затем Z даёт нормаль в −Y. Разворачиваем
    # только расписную сторону, к руке обращена кожаная подкладка.
    face = grid(8, 10, lambda u, v: fn(1.0 - u, v), col=YELLOW)
    back = grid(8, 10, fn, col=P.leather_dark)
    move(back, at=(0, -0.012, 0))
    paint_faces(face, lambda c, n: BLACK if (c.x > 0) != (c.z > 0.02) else None)
    edge = [fn(1.0, v / 10.0) for v in range(11)] + [fn(u / 4.0, 1.0) for u in range(3, 0, -1)] + [fn(0.0, v / 10.0) for v in range(10, -1, -1)]
    edge.append(edge[0])
    rim = tube(edge, 0.02, col=DSTEEL_HI, seg=5, mat=METAL(), caps=False, smooth=60)
    boss = sphere(0.055, at=(0, 0.06, 0.02), col=DSTEEL_HI, seg=8, scale=(1, 0.6, 1), mat=METAL())
    # На замахе и при падении край щита должен проходить мимо лат.
    # Две петли с обратной стороны охватывают предплечье.
    straps = []
    for x in (-0.07, 0.11):
        y = depth(x) - 0.008
        straps.append(tube([(x, y, -0.09), (x, -0.15, -0.09), (x, -0.23, -0.045),
                            (x, -0.23, 0.045), (x, -0.15, 0.09), (x, y, 0.09)],
                           0.019, col=P.leather, seg=6, caps=False))
    return join([face, back, rim, boss] + straps, "shield")


def longsword(length=1.0):
    return join([
        cyl(0.02, 0.24, col=P.leather_dark, seg=8, rot=(90, 0, 0), at=(0, 0.01, 0)),
        sphere(0.038, at=(0, -0.13, 0), col=P.brass, seg=8, mat=METAL()),
        box((0.04, 0.04, 0.3), at=(0, 0.14, 0), col=P.brass, bevel=0.012, seg=1, mat=METAL()),
        blade([(0.15, -0.04), (length - 0.02, -0.028), (length + 0.1, 0.0), (length - 0.02, 0.028), (0.15, 0.04)], 0.016, col=P.steel, mat=METAL()),
        blade([(0.16, -0.008), (length - 0.2, -0.006), (length - 0.2, 0.006), (0.16, 0.008)], 0.02, col="#8d949c", mat=METAL(), bevel=0.002),
    ], "sword")


def knight():
    reset()
    mail = "#3b3e46"
    b = Foe("knight", shoulder_w=0.285, torso_r=(0.185, 0.245, 0.22), torso_flat=0.76, arm_r=(0.092, 0.076, 0.064),
            leg_r=(0.125, 0.094, 0.074), hand_r=0.082, head_r=0.175, head_z=1.755, foot=(0.13, 0.3, 0.1), neck_r=0.08,
            skin=mail, torso=DSTEEL, legs=DSTEEL, boots=DSTEEL, hands=DSTEEL)
    s, J = b.s, b.J
    hr, w = s["head_r"], s["waist"]
    wr, cr, sr = s["torso_r"]
    fl = s["torso_flat"]
    M = METAL()

    # --- тело в латах ---
    b.pelvis(col=mail)
    b.torso(col=DSTEEL, mat=M)
    b.neck(col=mail)
    b.limbs(arm=DSTEEL, thigh=DSTEEL, mat=M)
    b.hands(col=DSTEEL, fingers=4, mat=M)
    b.feet(col=DSTEEL, mat=M)
    # закрытый шлем
    helm = lathe([(hr * 0.86, -hr * 1.12), (hr * 1.04, -hr * 0.95), (hr * 1.1, -hr * 0.2), (hr * 1.1, hr * 0.35), (hr * 0.96, hr * 0.85), (hr * 0.6, hr * 1.2), (hr * 0.2, hr * 1.36), (0.0, hr * 1.4)],
                 col=DSTEEL, seg=18, mat=M, smooth=180, scale=(0.96, 1.04, 1.0))
    b.add(move(helm, at=J["head"]), "head")
    b.mark()

    def arc(z, a0, a1, n, r, out=1.0, col=P.black, mat=None, k=1.1):
        pts = [b.hd(math.sin(math.radians(a0 + (a1 - a0) * i / n)) * hr * k * 0.96 * out, math.cos(math.radians(a0 + (a1 - a0) * i / n)) * hr * k * 1.04 * out, z) for i in range(n + 1)]
        return tube(pts, r, col=col, seg=5, mat=mat, smooth=60)
    b.add(arc(0.035, -62, 62, 8, 0.017, 1.0), "head")                                   # смотровая щель
    b.add(arc(hr * 0.42, -180, 180, 16, 0.016, 1.0, col=P.brass, mat=M), "head")        # латунный обод
    b.add(tube([b.hd(0, hr * 0.92, -hr * 1.0), b.hd(0, hr * 1.16, -hr * 0.3), b.hd(0, hr * 1.17, hr * 0.38), b.hd(0, hr * 0.96, hr * 0.95), b.hd(0, hr * 0.45, hr * 1.32)],
               0.018, col=P.brass, seg=5, mat=M, smooth=60), "head")                      # ребро-крест
    for sx in (-1.0, 1.0):
        for i in range(3):
            b.add(sphere(0.012, at=b.hd(sx * (0.05 + 0.035 * i), hr * (1.13 - 0.035 * i), -0.06), col=P.black, seg=5), "head")
    # жёлтый плюмаж
    top = hr * 1.36
    b.add(tube([b.hd(0, 0.0, top - 0.02), b.hd(0, -0.03, top + 0.13), b.hd(0, -0.14, top + 0.22), b.hd(0, -0.3, top + 0.16), b.hd(0, -0.42, top - 0.02), b.hd(0, -0.47, top - 0.2)],
               [0.03, 0.07, 0.1, 0.105, 0.08, 0.02], col=YELLOW, seg=8, flat=0.55, smooth=180), "head")
    b.add(sphere(0.035, at=b.hd(0, 0, top), col=P.brass, seg=8, mat=M), "head")

    # --- накидка (ливрея): правая половина жёлтая, левая чёрная ---
    def half(c, n):
        return YELLOW if c.x > 0 else BLACK
    tab = lathe([(wr * 1.1, -0.02), (cr * 1.06, s["chest"] - w), (sr * 1.06, s["shoulder"] - w - 0.04), (sr * 0.88, s["shoulder"] - w + 0.04)],
                col=YELLOW, seg=20, scale=(1.0, fl * 1.07, 1.0), smooth=180, cap=False)
    cut(tab, lambda c, n: abs(math.atan2(c.x, abs(c.y) / (fl * 1.07))) > math.radians(55))
    paint_faces(tab, half)
    b.add(move(tab, at=J["waist"]), "chest")
    skirt = lathe([(wr * 1.5, -0.42), (wr * 1.3, -0.2), (wr * 1.12, 0.0)], col=YELLOW, seg=20, scale=(1.0, fl * 1.07, 1.0), smooth=180, cap=False)
    ragged(skirt, 0.07, seed=4)
    cut(skirt, lambda c, n: abs(math.atan2(c.x, abs(c.y) / (fl * 1.07))) > math.radians(55))
    paint_faces(skirt, half)
    b.add(move(skirt, at=(0, 0, w - 0.02)), "hips")
    fauld = lathe([(wr * 1.36, -0.3), (wr * 1.22, -0.14), (wr * 1.06, 0.0)], col=DSTEEL, seg=16, scale=(1.0, fl, 1.0), smooth=60, mat=M, cap=False)
    b.add(move(fauld, at=(0, 0, w - 0.02)), "hips")
    b.add(lathe([(wr * 1.1, w - 0.045), (wr * 1.17, w - 0.03), (wr * 1.17, w + 0.03), (wr * 1.1, w + 0.045)], col=P.leather_dark, seg=20, scale=(1.0, fl * 1.07, 1.0), cap=False), "hips")
    b.add(box((0.085, 0.03, 0.075), at=(0, wr * fl * 1.24, w), col=P.brass, bevel=0.012, seg=1, mat=M), "hips")
    # ножны
    b.add(tube([(-wr * 1.12, 0.06, w - 0.05), (-wr * 1.3, -0.2, w - 0.42), (-wr * 1.36, -0.34, w - 0.62)], [0.035, 0.03, 0.018], col=P.black, seg=6, flat=0.5), "hips")
    b.add(sphere(0.026, at=(-wr * 1.365, -0.35, w - 0.635), col=P.brass, seg=6, mat=M), "hips")
    # горжет
    b.add(lathe([(sr * 0.95, -0.03), (sr * 0.72, 0.03), (0.11, 0.085), (0.1, 0.12)], at=J["shoulders"], col=DSTEEL_HI, seg=16, scale=(1.0, 0.85, 1.0), mat=M, smooth=60, cap=False), "chest")

    # --- латы на конечностях ---
    for side, sx in (("l", -1.0), ("r", 1.0)):
        sh, el, wrs = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
        pos = sh + Vector((sx * 0.03, 0, 0.04))
        # Сверху и со спины щит виден ребром. На наплечниках те же цвета отряда.
        cap = lathe([(0.15, -0.045), (0.148, 0.01), (0.11, 0.07), (0.05, 0.1), (0.0, 0.105)],
                    col=YELLOW, seg=12, smooth=180, scale=(1.0, 0.95, 1.0))
        paint_faces(cap, lambda c, n: BLACK if c.z < 0.01 else None)
        b.add(move(cap, at=pos, rot=(0, sx * 22, 0)), "chest")
        b.add(move(lathe([(0.146, -0.07), (0.158, -0.055), (0.158, -0.04), (0.146, -0.03)], col=P.brass, seg=12, mat=M, cap=False, scale=(1.0, 0.95, 1.0)), at=pos, rot=(0, sx * 22, 0)), "chest")
        b.add(band(sh.lerp(el, 0.18), sh.lerp(el, 0.5), s["arm_r"][0] * 1.22, s["arm_r"][0] * 1.12, col=DSTEEL_HI, seg=10, mat=M), "arm_" + side)
        b.add(sphere(s["arm_r"][1] * 1.4, at=el + Vector((0, -0.015, 0)), col=DSTEEL_HI, seg=8, mat=M), "arm_" + side)
        b.add(band(el.lerp(wrs, 0.5), el.lerp(wrs, 1.0), s["arm_r"][1] * 1.2, s["arm_r"][2] * 1.5, col=DSTEEL_HI, seg=10, mat=M), "fore_" + side)
        hp, kn, an = J["hip_" + side], J["knee_" + side], J["ankle_" + side]
        b.add(sphere(1.0, at=kn + Vector((0, 0.035, 0)), col=DSTEEL_HI, scale=(s["leg_r"][1] * 1.3, s["leg_r"][1] * 1.3, s["leg_r"][1] * 1.45), seg=8, mat=M), "shin_" + side)
        b.add(band(kn.lerp(an, 0.25), kn.lerp(an, 0.85), s["leg_r"][1] * 1.16, s["leg_r"][2] * 1.3, col=DSTEEL_HI, seg=10, mat=M), "shin_" + side)
        b.add(spike(Vector((an.x, an.y + s["foot"][1] * 0.5, 0.045)), Vector((an.x, an.y + s["foot"][1] * 0.92, 0.02)), 0.05, col=DSTEEL, seg=6, mat=M), "foot_" + side)

    # --- щит и меч ---
    b.strap(kite_shield(), "l", along=0.5, off=0.15)
    b.equip(longsword(), "r")
    b.build()

    # --- анимации ---
    base = dict(hip=(0, 0.0, -0.02), spine=(0, 0, 0), head=(0, 0, 0),
                foot_l=(-0.04, 0.07, 0, 0, 10), foot_r=(0.05, -0.05, 0, 0, -14),
                hand_r=(0.17, 0.2, -0.52), aim_r=(0.32, 0.7, 0.64),
                hand_l=(0.2, 0.28, -0.33), twist_l=(-0.3, 1.0, 0.0), pole_l=(-1.0, -0.4, -0.5))

    def idle(f):
        t = f / 60.0
        br = math.sin(TAU * t)
        q = dict(base)
        q["hip"] = (0, 0, -0.02 - 0.006 * br)
        q["spine"] = (-1.2 * br, 0, 0)
        q["chest"] = (1.0 * br, 0, 0)
        q["head"] = (0, 0, 9 * math.sin(TAU * t + 0.5))
        q["hand_r"] = (0.17, 0.2, -0.52 + 0.008 * br)
        q["aim_r"] = (0.32, 0.7 + 0.03 * br, 0.64)
        return q
    b.act("idle", 60, idle)

    def warms(q, ph):
        c = math.cos(TAU * ph)
        q["hand_r"] = (0.18, 0.18 - 0.07 * c, -0.52)
        q["hand_l"] = (0.2, 0.28 + 0.03 * c, -0.33)
    b.act("walk", 24, b.walk_fn(base, n=24, step=0.6, lift=0.1, duty=0.62, drop=0.03, bob=0.018, sway=0.02,
                                yaw=5, roll=2, lean=3, twist=4, toe=24, heel=14, arms=warms, nod=1))

    HIT = 9
    k = Keys(base, [
        (0, {}),
        (5, dict(hip=(0.02, -0.03, -0.04), spine=(4, 0, -30), head=(0, 0, 24), hand_r=(0.2, -0.02, 0.24), aim_r=(0.25, -0.6, 0.76),
                 hand_l=(0.24, 0.34, -0.26)), "out"),
        (HIT, dict(hip=(-0.01, 0.14, -0.1), spine=(-14, 0, 30), head=(6, 0, -22), foot_l=(-0.04, 0.34, 0, 0, 8), foot_r=(0.05, -0.1, 0, -12, -14),
                   hand_r=(-0.22, 0.56, -0.22), aim_r=(-0.45, 0.88, -0.12), hand_l=(-0.02, 0.2, -0.36), twist_l=(-1.0, 0.4, 0.0)), "in"),
        (12, dict(hip=(-0.01, 0.13, -0.1), spine=(-15, 0, 35), hand_r=(-0.36, 0.4, -0.38), aim_r=(-0.85, 0.5, -0.2))),
        (20, R()),
    ])
    b.act("attack", 20, k)

    # Рыцарь заваливается на правое бедро, отводит щит и поворачивает голову.
    # Иначе ребро щита, ножны и плюмаж подпирают лежащего выше плеч и пяток.
    start = b.fk_of(base)
    start.update(root=(0, 0, 0), pelvis=(0, 0, 0), chest=(0, 0, 0))
    jerk = dict(root=(-8, 0, 0), spine=(-16, 0, 0), head=(-16, 0, 0),
                arm_r=((50, -50, 0), (40, 0, 0), (0, 0, 0)), arm_l=((50, 50, 0), (40, 0, 0), (0, 0, 0)))
    rest = dict(root=(90, 0, 8), hip=(0, 0, 0), pelvis=(0, 0, -28), spine=(5, 0, 14), chest=(0, 0, 21), head=(-26, 0, 59),
                leg_l=((14, 12, 10), (-72, 0, 0), (-20, 0, 12)), leg_r=((2, -8, -10), (-6, 0, 0), (-25, 0, -10)),
                arm_l=((-20, 59, -17), (23, 0, -57), (0, 0, 0)), arm_r=((-31, -70, 0), (11, 0, 0), (0, 0, 0)))
    # Лезвие ложится плашмя при новом развороте плеч.
    fore = b.fk(b.pose(rest))["fore_r"].to_3x3()
    grip = basis((0.9, 0.4, 0), (0.4, -0.9, 0.12)) @ b.grip_R["r"].transposed()
    rest["arm_r"] = (*rest["arm_r"][:2], eul(fore.inverted() @ grip))
    b.act("death", 30, Keys(start, [
        (0, {}), (4, jerk, "out"), (15, dict(rest, root=(92, 0, 8)), "in"), (18, rest, "out"), (30, rest),
    ]), ground=True)

    finish(b, 1.9, base)
    views(b, HIT)
    b.export(b.info["scale"])
    report(b, "attack hit f%d" % HIT)
