"""Арбалетчик осаждающих: шлем-капеллина, стёганка в чёрно-жёлтых цветах, большой двуручный арбалет, колчан."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403

BOLT_Y = (0.2, 0.7)  # болт лежит на ложе от и до (в осях арбалета)


def big_crossbow():
    """Тяжёлый арбалет: хват (правая рука у спуска) в нуле, вперёд +Y, верх +Z. Тетива взведена."""
    M = METAL()
    arc = [(-0.46, 0.36, 0.045), (-0.36, 0.5, 0.045), (-0.2, 0.585, 0.045), (0.0, 0.61, 0.045), (0.2, 0.585, 0.045), (0.36, 0.5, 0.045), (0.46, 0.36, 0.045)]
    return join([
        box((0.055, 0.86, 0.07), at=(0, 0.2, 0.01), col=P.wood, bevel=0.014, seg=1),
        box((0.075, 0.24, 0.1), at=(0, -0.3, -0.005), col=P.wood_dark, bevel=0.02, seg=1),
        box((0.06, 0.05, 0.05), at=(0, 0.6, 0.02), col=P.brass, bevel=0.01, seg=1, mat=M),
        tube(arc, [0.012, 0.02, 0.026, 0.03, 0.026, 0.02, 0.012], col=DSTEEL_HI, seg=6, mat=M, flat=0.6, smooth=60),
        tube([arc[0], (0, 0.19, 0.05), arc[-1]], 0.007, col=P.rope, seg=4, caps=False, smooth=60),
        box((0.03, 0.05, 0.03), at=(0, 0.19, 0.055), col=P.brass, bevel=0.006, seg=1, mat=M),
        box((0.018, 0.2, 0.02), at=(0, 0.1, -0.05), col=DSTEEL, bevel=0.005, seg=1, rot=(-12, 0, 0), mat=M),
        move(lathe([(0.05, -0.012), (0.075, -0.012), (0.075, 0.012), (0.05, 0.012)], col=DSTEEL, seg=10, mat=M, cap=False, smooth=40), at=(0, 0.7, 0.01), rot=(0, 90, 0)),
        box((0.058, 0.3, 0.012), at=(0, 0.3, 0.05), col=YELLOW, bevel=0.004, seg=1),
    ], "crossbow")


def bolt(length=0.5):
    """Болт вдоль +Y от нуля, жёлтое оперение сзади."""
    parts = [
        cyl(0.014, length, col=P.wood_dark, seg=5, rot=(-90, 0, 0), at=(0, length * 0.5, 0)),
        spike((0, length - 0.02, 0), (0, length + 0.09, 0), 0.028, col=P.steel, seg=5, mat=METAL()),
    ]
    for ang in (0, 120, 240):
        fin = blade([(0.0, 0.0), (0.1, 0.0), (0.08, 0.03), (0.02, 0.034)], 0.006, col=P.white, bevel=0.0)
        parts.append(move(fin, rot=(0, ang, 0)))
    return join(parts, "bolt")


def crossbowman():
    reset()
    skin = "#dba17a"
    b = Foe("crossbowman", shoulder_w=0.25, torso_r=(0.185, 0.225, 0.2), torso_flat=0.78, arm_r=(0.085, 0.066, 0.055),
            leg_r=(0.105, 0.08, 0.062), hand_r=0.075, head_r=0.18, head_z=1.74, foot=(0.125, 0.29, 0.1),
            skin=skin, torso=YELLOW, legs=BLACK, boots=P.leather, hands=P.leather)
    s, J = b.s, b.J
    hr, w = s["head_r"], s["waist"]
    wr, cr, sr = s["torso_r"]
    fl = s["torso_flat"]
    M = METAL()

    def livery(ob, flip=False):
        """Половина жёлтая, половина чёрная, со стёжкой (вертикальные полосы чуть темнее)."""
        def fn(c, n):
            col = YELLOW if (c.x > 0) != flip else BLACK
            seg = int(math.floor(math.degrees(math.atan2(c.x, c.y)) / 18.0))
            return mix(col, "#000000" if col == YELLOW else "#ffffff", 0.13) if seg % 2 else col
        return paint_faces(ob, fn)

    # --- тело ---
    b.pelvis(col=BLACK)
    # стёганка: «подушки» в три яруса
    pr = [(wr * 0.95, -0.06), (wr * 1.06, -0.02), (wr * 1.0, 0.04), (cr * 0.98, 0.1), (cr * 1.06, 0.2), (cr * 0.99, 0.29), (sr * 1.08, 0.36), (sr * 1.02, 0.43),
          (sr * 0.8, 0.49), (0.09, s["neck"] - w - 0.01), (0.0, s["neck"] - w)]
    livery(b.torso(col=YELLOW, prof=pr, seg=20))
    skirt = lathe([(wr * 1.42, -0.4), (wr * 1.46, -0.33), (wr * 1.3, -0.25), (wr * 1.34, -0.17), (wr * 1.16, -0.08), (wr * 1.1, 0.0)], col=YELLOW, seg=20, scale=(1.0, fl * 1.04, 1.0), smooth=180, cap=False)
    livery(skirt)
    b.add(move(skirt, at=(0, 0, w - 0.02)), "hips")
    b.neck()
    b.skull()
    b.limbs(arm=YELLOW, thigh=BLACK)
    for side, sx in (("l", -1.0), ("r", 1.0)):
        col = BLACK if sx > 0 else YELLOW
        sh, el, wrs = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
        b.add(limb(sh, sh.lerp(el, 0.7), s["arm_r"][0] * 1.32, s["arm_r"][0] * 1.12, col=col, seg=10), "arm_" + side)
        b.add(limb(el, el.lerp(wrs, 0.62), s["arm_r"][1] * 1.2, s["arm_r"][1] * 1.02, col=col, seg=10), "fore_" + side)
        b.add(band(el.lerp(wrs, 0.6), wrs, s["arm_r"][2] * 1.35, s["arm_r"][2] * 1.5, col=P.leather, seg=8), "fore_" + side)
        kn, an = J["knee_" + side], J["ankle_" + side]
        b.add(limb(an, an.lerp(kn, 0.5), s["leg_r"][2] * 1.25, s["leg_r"][1] * 1.12, col=P.leather, seg=10), "shin_" + side)
        b.add(band(an.lerp(kn, 0.46), an.lerp(kn, 0.56), s["leg_r"][1] * 1.3, s["leg_r"][1] * 1.3, col=P.leather_dark, seg=10), "shin_" + side)
    b.hands(col=P.leather, fingers=4)
    b.feet(col=P.leather)

    # --- голова: чёрный подшлемник, лицо, капеллина ---
    coif = sphere(hr * 1.07, at=b.hd(0, -0.03, 0.0), col=BLACK, scale=(1.0, 1.0, 1.05), seg=14)
    b.add(coif, "head")
    b.add(lathe([(sr * 1.02, -0.05), (sr * 0.8, 0.03), (0.105, 0.09), (0.1, 0.13)], at=J["shoulders"], col=BLACK, seg=16, scale=(1.0, 0.88, 1.0), smooth=180, cap=False), "chest")
    for sx in (-1.0, 1.0):
        eye = b.hd(sx * 0.066, hr * 0.9, 0.005)
        b.add(sphere(0.024, at=eye, col=P.black, seg=8), "head")
        b.add(box((0.065, 0.03, 0.02), at=eye + Vector((0, 0.012, 0.035)), col="#4a3324", bevel=0.007, seg=1, rot=(0, sx * 14, 0)), "head")
    b.add(sphere(0.03, at=b.hd(0, hr * 0.99, -0.045), col=mix(skin, "#804030", 0.25), seg=8, scale=(0.9, 1.1, 1.0)), "head")
    b.add(tube([b.hd(-0.075, hr * 0.86, -0.1), b.hd(-0.03, hr * 0.96, -0.082), b.hd(0.03, hr * 0.96, -0.082), b.hd(0.075, hr * 0.86, -0.1)], [0.012, 0.02, 0.02, 0.012], col="#4a3324", seg=5), "head")
    hat = lathe([(hr * 1.72, 0.05), (hr * 1.76, 0.065), (hr * 1.08, 0.115), (hr * 1.02, 0.2), (hr * 0.78, 0.275), (hr * 0.32, 0.32), (0.0, 0.33)], col=DSTEEL, seg=18, mat=M, smooth=50)
    b.add(move(hat, at=b.hd(0, 0, -0.03), rot=(-4, 0, 0)), "head")
    b.add(move(lathe([(hr * 1.07, 0.11), (hr * 1.1, 0.125), (hr * 1.07, 0.14)], col=P.brass, seg=18, mat=M, cap=False), at=b.hd(0, 0, -0.03), rot=(-4, 0, 0)), "head")
    b.mark()

    # --- жёлтая пелерина с зубцами ---
    cape = lathe([(sr * 1.72, -0.15), (sr * 1.5, -0.07), (sr * 1.02, 0.03), (0.115, 0.1)], col=YELLOW, seg=16, scale=(1.0, 0.9, 1.0), smooth=180, cap=False)
    ragged(cape, 0.07, seed=3)
    paint_faces(cape, lambda c, n: BLACK if c.z < -0.085 else None)
    b.add(move(cape, at=J["shoulders"]), "chest")
    # пояс, сумка, колчан
    b.add(lathe([(wr * 1.12, w - 0.04), (wr * 1.18, w - 0.025), (wr * 1.18, w + 0.025), (wr * 1.12, w + 0.04)], col=P.leather_dark, seg=20, scale=(1.0, fl * 1.03, 1.0), cap=False), "hips")
    b.add(box((0.075, 0.03, 0.065), at=(0, wr * fl * 1.2, w), col=P.brass, bevel=0.012, seg=1, mat=M), "hips")
    b.add(box((0.12, 0.07, 0.13), at=(-wr * 1.12, 0.07, w - 0.11), col=P.leather, bevel=0.025, seg=1), "hips")
    quiver = [cyl(0.075, 0.46, col=P.leather_dark, seg=10, r2=0.09, bevel=0.01), cyl(0.093, 0.04, at=(0, 0, 0.21), col=P.brass, seg=10, mat=M)]
    for i, (x, y) in enumerate(((0.03, 0.02), (-0.035, 0.0), (0.0, -0.04), (0.02, -0.01))):
        quiver.append(move(bolt(0.3), at=(x, y, 0.36 + 0.02 * i), rot=(-90, 0, 0)))
    q_ob = join(quiver, "quiver")
    move(q_ob, at=(wr * 1.08, -0.16, w - 0.2), rot=(-24, 14, 0))
    b.add(q_ob, "hips")

    # --- арбалет и болт (болт — отдельная кость, после выстрела исчезает) ---
    b.equip(big_crossbow(), "r")
    b.grip("xbow2", "r", (0, 0.42, -0.045))
    bp = J["hand_r"] + b.grip_R["r"] @ Vector((0, BOLT_Y[0], 0.068))
    b.prop("bolt", bp, parent="hand_r")
    bo = bolt(BOLT_Y[1] - BOLT_Y[0])
    bo.data.transform(Matrix.Translation(bp) @ b.grip_R["r"].to_4x4())
    b.add(bo, "bolt")
    b.build()

    # --- анимации ---
    UP = (0, 0.15, 1.0)
    base = dict(hip=(0, 0.0, -0.02), spine=(0, 0, -8), head=(2, 0, 8),
                foot_l=(-0.04, 0.09, 0, 0, 12), foot_r=(0.05, -0.07, 0, 0, -20),
                hand_r=(-0.06, 0.26, -0.44), aim_r=(-0.3, 0.92, -0.22), up_r=UP, pole_r=(0.8, -0.6, -0.3),
                hand_l="xbow2", pole_l=(-0.8, -0.3, -0.7))

    def idle(f):
        t = f / 60.0
        br = math.sin(TAU * t)
        q = dict(base)
        q["hip"] = (0.008 * math.sin(TAU * t + 1), 0, -0.02 - 0.008 * br)
        q["spine"] = (-1.5 * br, 0, -8)
        q["chest"] = (1.2 * br, 0, 0)
        q["head"] = (2, 0, 8 + 14 * math.sin(TAU * t + 0.4))
        q["hand_r"] = (-0.06, 0.26, -0.44 + 0.01 * br)
        q["aim_r"] = (-0.3 + 0.04 * math.sin(TAU * t + 0.4), 0.92, -0.22)
        return q
    b.act("idle", 60, idle)

    def warms(q, ph):
        c = math.cos(TAU * ph)
        c2 = math.cos(2 * TAU * ph)
        q["hand_r"] = (-0.04, 0.27, -0.42 + 0.015 * c2)
        q["aim_r"] = (-0.38 + 0.05 * c, 0.9, -0.05 + 0.04 * c2)
    b.act("walk", 24, b.walk_fn(base, n=24, step=0.6, lift=0.11, duty=0.6, drop=0.035, bob=0.022, sway=0.022,
                                yaw=6, roll=3, lean=5, twist=5, toe=28, heel=14, arms=warms, nod=2))

    SHOT = 10
    aimq = dict(hip=(0.0, -0.02, -0.07), spine=(-2, 0, -26), chest=(0, 0, -8), head=(4, -9, 30),
                foot_l=(-0.05, 0.26, 0, 0, 6), foot_r=(0.08, -0.14, 0, 0, -42))
    ab = dict(base, **aimq)
    a_hand = b.to_chest(ab, pt=(0.17, 0.3, 1.45), side="r")
    a_aim = b.to_chest(ab, v=(0.0, 1.0, 0.0))
    a_up = b.to_chest(ab, v=(0.0, 0.0, 1.0))
    k_hand = b.to_chest(ab, pt=(0.17, 0.24, 1.475), side="r")
    k_aim = b.to_chest(ab, v=(0.0, 1.0, 0.16))
    k = Keys(base, [
        (0, {}),
        (6, dict(aimq, hand_r=a_hand, aim_r=a_aim, up_r=a_up), "io"),
        (SHOT, {}),
        (SHOT + 2, dict(hip=(0.0, -0.05, -0.065), spine=(1.5, 0, -26), hand_r=k_hand, aim_r=k_aim), "out"),
        (16, dict(hip=(0.0, -0.02, -0.07), spine=(-2, 0, -26), hand_r=a_hand, aim_r=a_aim)),
        (20, {}),
        (30, R()),
    ])
    b.act("attack", 30, k, scales={"bolt": [(0, 1.0), (SHOT, 0.0), (28, 1.0)]})
    tip = b.point(b.pose(k(SHOT)), "bolt", bp + b.grip_R["r"] @ Vector((0, BOLT_Y[1] - BOLT_Y[0], 0)))

    b.act("death", 30, b.death_keys(base, n=30, t_fall=15, head=(-4, 0, -18), spin=-6, lay_r=((0.8, 0.6, 0.03), (0, 0, 1)),
                                    arms=(((-28, -64, 0), (25, 0, 0), (0, 0, 30)), ((-22, 60, 0), (30, 0, 0), (0, 0, 0)))), ground=True)

    finish(b, 1.8, base)
    sc = b.info["scale"]
    views(b, SHOT, extra=[("attack", 6, 20, 15, 0.9), ("attack", 12, 80, 12, 0.9), ("attack", 6, 10, 55, 0.6)])
    b.export(sc)
    report(b, "attack: bolt leaves f%d from (%.2f, %.2f, %.2f) m heading +Y; bolt hidden f%d-f27" % (SHOT, tip.x * sc, tip.y * sc, tip.z * sc, SHOT))
