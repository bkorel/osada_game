"""Факелоносец осаждающих: стёганка в чёрно-жёлтых цветах, шапель, длинный факел над головой, короткий топор."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403

TARGET_H = 1.7
# Сколько древка видно ниже кулака, м. Остальное — до пламени: вместе длиннее факела гоблина.
HANG_M = 0.32


def hatchet():
    """Короткий топор: хват в нуле, древко +Y, лезвие к -Z."""
    M = METAL()
    return join([
        cyl(0.016, 0.34, col=P.wood_dark, seg=6, rot=(90, 0, 0), at=(0, 0.02, 0)),
        cyl(0.022, 0.09, col=P.leather_dark, seg=6, rot=(90, 0, 0), at=(0, 0.0, 0)),
        sphere(0.024, at=(0, -0.15, 0), col=P.leather_dark, seg=6),
        blade([(0.06, 0.02), (0.11, -0.02), (0.24, -0.05), (0.32, -0.16), (0.22, -0.2), (0.08, -0.12), (0.05, -0.03)],
              0.02, col=DSTEEL_HI, mat=M, bevel=0.004),
        blade([(0.11, -0.05), (0.22, -0.09), (0.3, -0.16), (0.21, -0.17), (0.11, -0.1)],
              0.024, col="#c5bfb4", mat=M, bevel=0.002),
    ], "axe")


def long_torch(flame_y, hang):
    """Факел как у гоблина, но древко длиннее. Хват в нуле, древко +Y, пламя с flame_y."""
    top = flame_y - 0.012
    length = top + hang
    mid = (top - hang) * 0.5
    return join([
        cyl(0.024, length, col=P.wood_dark, seg=8, rot=(90, 0, 0), at=(0, mid, 0)),
        cyl(0.034, 0.08, col=P.rope, seg=6, rot=(90, 0, 0), at=(0, 0.0, 0)),
        cyl(0.05, 0.12, col="#241c16", seg=8, rot=(90, 0, 0), at=(0, top - 0.045, 0), bevel=0.012),
        move(flame(0.10, "torchbearer_fire"), at=(0, flame_y, 0)),
    ], "torch")


def flame_y_for(b, pose_q):
    """Пламя вдоль древка так, чтобы после масштаба оно село на 0.45 м над костью кисти — туда игра ставит огонь."""
    h = b.height(b.pose(pose_q))
    sc = TARGET_H / max(h, 1e-4)
    R = b.fk(b.pose(pose_q))["hand_l"].to_3x3()
    axis = R @ (b.grip_R["l"] @ Vector((0.0, 1.0, 0.0)))
    base_off = R @ (b.J["hand_l"] - b.J["wrist_l"])
    target = Vector((0.0, 0.0, 0.45 / sc))
    along = (target - base_off).dot(axis)
    L = along / max(axis.length_squared, 1e-8)
    if L < 0.2 or L > 1.3:
        print("FLAME solve L %.3f out of range, fallback" % L)
        L = 0.55
    return L, sc


def torchbearer():
    reset()
    skin = "#dba17a"
    b = Foe("torchbearer", shoulder_w=0.24, torso_r=(0.17, 0.205, 0.185), torso_flat=0.78,
            arm_r=(0.078, 0.06, 0.05), leg_r=(0.10, 0.078, 0.06), hand_r=0.072,
            head_r=0.175, head_z=1.70, foot=(0.12, 0.28, 0.095),
            skin=skin, torso=YELLOW, legs=BLACK, boots=P.leather, hands=P.leather)
    s, J = b.s, b.J
    hr, w = s["head_r"], s["waist"]
    wr, cr, sr = s["torso_r"]
    fl = s["torso_flat"]
    M = METAL()

    def livery(ob):
        """Чёрно-жёлтая стёганка: половины ливреи и тёмные швы через полосу."""
        def fn(c, n):
            col = YELLOW if c.x > 0 else BLACK
            seg = int(math.floor(math.degrees(math.atan2(c.x, c.y)) / 16.0))
            return mix(col, "#000000" if col == YELLOW else "#ffffff", 0.14) if seg % 2 else col
        return paint_faces(ob, fn)

    # --- тело: стёганка, без лат ---
    b.pelvis(col=BLACK)
    pr = [(wr * 1.0, -0.02), (wr * 1.14, 0.04), (wr * 1.02, 0.09), (cr * 1.1, 0.16), (cr * 1.0, 0.22),
          (cr * 1.12, 0.30), (sr * 1.02, 0.36), (sr * 1.14, 0.44), (sr * 0.84, 0.52),
          (0.09, s["neck"] - w - 0.02), (0.0, s["neck"] - w)]
    livery(b.torso(col=YELLOW, prof=pr, seg=18))
    skirt = lathe([(wr * 1.28, -0.22), (wr * 1.34, -0.14), (wr * 1.16, -0.04), (wr * 1.08, 0.02)],
                  col=YELLOW, seg=16, scale=(1.0, fl * 1.04, 1.0), smooth=180, cap=False)
    ragged(skirt, 0.045, seed=5)
    livery(skirt)
    b.add(move(skirt, at=(0, 0, w - 0.02)), "hips")
    b.neck()
    b.skull()
    b.limbs(arm=YELLOW, thigh=BLACK)
    for side, sx in (("l", -1.0), ("r", 1.0)):
        col = BLACK if sx > 0 else YELLOW
        sh, el, wrs = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
        b.add(limb(sh, sh.lerp(el, 0.72), s["arm_r"][0] * 1.28, s["arm_r"][0] * 1.08, col=col, seg=8), "arm_" + side)
        b.add(limb(el, el.lerp(wrs, 0.7), s["arm_r"][1] * 1.18, s["arm_r"][1] * 1.0, col=col, seg=8), "fore_" + side)
        b.add(band(el.lerp(wrs, 0.55), wrs, s["arm_r"][2] * 1.4, s["arm_r"][2] * 1.55, col=P.leather, seg=8), "fore_" + side)
        kn, an = J["knee_" + side], J["ankle_" + side]
        b.add(limb(an, an.lerp(kn, 0.55), s["leg_r"][2] * 1.3, s["leg_r"][1] * 1.12, col=P.leather, seg=8), "shin_" + side)
    b.hands(col=P.leather, fingers=4)
    b.feet(col=P.leather)

    # --- лицо, кожаный подшлемник, низкая шапель с широкими полями ---
    # Черты снаружи черепа: у первой сборки глаза остались внутри и лицо было пустым.
    coif = sphere(hr * 1.06, at=b.hd(0, -0.02, -0.01), col=P.leather_dark, scale=(1.02, 0.98, 1.06), seg=14)
    cut(coif, lambda c, n: c.y > J["head"].y + hr * 0.05 and c.z < J["head"].z + hr * 0.55)
    b.add(coif, "head")
    for sx in (-1.0, 1.0):
        eye = b.hd(sx * 0.058, hr * 0.98, 0.01)
        b.add(sphere(0.026, at=eye, col=P.black, seg=8), "head")
        b.add(box((0.06, 0.02, 0.016), at=eye + Vector((0, 0.012, 0.038)), col="#4a3324", bevel=0.005, seg=1), "head")
    b.add(sphere(0.032, at=b.hd(0, hr * 1.08, -0.02), col=mix(skin, "#804030", 0.3), seg=8, scale=(0.8, 1.15, 0.85)), "head")
    b.add(sphere(0.05, at=b.hd(0, hr * 0.85, -0.1), col="#5c4030", scale=(1.3, 0.85, 0.9), seg=8), "head")
    b.add(sphere(0.038, at=b.hd(0, hr * 0.62, -0.12), col="#4a3428", scale=(0.95, 0.7, 1.1), seg=8), "head")
    hat = lathe([(hr * 1.85, 0.0), (hr * 1.95, 0.028), (hr * 1.7, 0.055), (hr * 0.95, 0.09),
                 (hr * 0.82, 0.16), (hr * 0.45, 0.23), (0.0, 0.25)],
                col=DSTEEL, seg=16, mat=M, smooth=50)
    b.add(move(hat, at=b.hd(0, 0.0, 0.06)), "head")
    b.mark()

    # пояс
    b.add(lathe([(wr * 1.12, w - 0.035), (wr * 1.18, w - 0.02), (wr * 1.18, w + 0.02), (wr * 1.12, w + 0.035)],
                col=P.leather_dark, seg=16, scale=(1.0, fl * 1.04, 1.0), cap=False), "hips")
    b.add(box((0.07, 0.028, 0.055), at=(0, wr * fl * 1.15, w), col=P.brass, bevel=0.01, seg=1, mat=M), "hips")
    b.add(box((0.09, 0.05, 0.1), at=(wr * 1.05, 0.04, w - 0.08), col=P.leather, bevel=0.02, seg=1), "hips")

    # --- факел над головой, топор в правой. Пламя садится в точку света игры. ---
    base = dict(hip=(0, 0.0, -0.02), spine=(0, 0, 0), head=(2, 0, 0),
                foot_l=(-0.04, 0.08, 0, 0, 10), foot_r=(0.05, -0.06, 0, 0, -12),
                hand_r=(0.2, 0.28, -0.34), aim_r=(0.12, 0.88, 0.4), up_r=(-0.2, 0.15, 0.7), pole_r=(0.85, -0.35, -0.4),
                hand_l=(-0.14, 0.10, 0.50), aim_l=(0.0, 0.0, 1.0), up_l=(0.0, 1.0, 0.0), pole_l=(-1.0, -0.25, -0.1))
    L, _sc = flame_y_for(b, base)
    hang = HANG_M / max(_sc, 1e-4)
    b.equip(long_torch(L, hang), "l")
    b.equip(hatchet(), "r")
    flame_rest = J["hand_l"] + b.grip_R["l"] @ Vector((0.0, L, 0.0))
    b.build()

    def idle(f):
        t = f / 60.0
        br = math.sin(TAU * t)
        q = dict(base)
        q["hip"] = (0.006 * math.sin(TAU * t), 0, -0.02 - 0.008 * br)
        q["spine"] = (-1.4 * br, 0, 0)
        q["head"] = (2, 0, 10 * math.sin(TAU * t + 0.4))
        q["hand_l"] = (-0.14, 0.10, 0.50 + 0.012 * br)
        q["aim_l"] = (0.03 * math.sin(TAU * t), 0.02 * br, 1.0)
        q["hand_r"] = (0.2, 0.28, -0.34 + 0.01 * br)
        return q
    b.act("idle", 60, idle)

    def warms(q, ph):
        c = math.cos(TAU * ph)
        q["hand_l"] = (-0.14, 0.10 + 0.02 * c, 0.50)
        q["aim_l"] = (0.05 * c, 0.03, 1.0)
        q["hand_r"] = (0.2, 0.26 - 0.05 * c, -0.32)
        q["aim_r"] = (0.12, 0.84, 0.38 + 0.08 * c)
    b.act("walk", 24, b.walk_fn(base, n=24, step=0.6, lift=0.11, duty=0.6, drop=0.035, bob=0.022, sway=0.022,
                                yaw=6, roll=3, lean=4, twist=4, toe=26, heel=14, arms=warms, nod=2))

    def world_up(overrides):
        """Факел остаётся вертикальным, даже когда корпус замахивается."""
        q = dict(base)
        q.update(overrides)
        q["aim_l"] = b.to_chest(q, v=(0.0, 0.0, 1.0))
        q["up_l"] = b.to_chest(q, v=(0.0, 1.0, 0.0))
        return q

    HIT = 8
    wind = world_up(dict(hip=(0.02, -0.04, -0.04), spine=(4, 0, -26), head=(0, 0, 16),
                         hand_r=(0.22, -0.04, -0.05), aim_r=(0.35, -0.25, 0.9)))
    strike = world_up(dict(hip=(-0.01, 0.14, -0.08), spine=(-6, 0, 28), head=(6, 0, -14),
                           foot_l=(-0.04, 0.30, 0, 0, 8), foot_r=(0.06, -0.1, 0, -8, -14),
                           hand_r=(-0.18, 0.52, -0.16), aim_r=(-0.2, 0.92, 0.2)))
    follow = world_up(dict(hip=(-0.01, 0.1, -0.06), spine=(-4, 0, 18),
                           hand_r=(-0.06, 0.4, -0.28), aim_r=(0.05, 0.8, -0.15)))
    k = Keys(base, [
        (0, {}),
        (4, wind, "out"),
        (HIT, strike, "in"),
        (13, follow),
        (24, R()),
    ])
    b.act("attack", 24, k)

    b.act("death", 28, b.death_keys(base, n=28, t_fall=14, head=(-6, 6, -12), spin=8,
                                    lay_l=((0.85, 0.25, 0.2), (0.0, 0.15, 1.0)),
                                    lay_r=((0.7, 0.4, 0.15), (0.0, 0.0, 1.0)),
                                    arms=(((-24, -66, 0), (26, 0, 0), (0, 0, 12)),
                                          ((-20, 58, 0), (20, 0, 0), (0, 0, 0)))), ground=True)

    finish(b, TARGET_H, base)
    sc = b.info["scale"]
    posed = b.fk(b.pose(base))["hand_l"]
    delta = (posed @ flame_rest - posed @ J["wrist_l"]) * sc
    views(b, HIT, extra=[("attack", 4, 40, 16, 0.9), ("attack", HIT, 35, 14, 0.85), ("idle", 0, -20, 12, 0.8)])
    b.export(sc)
    report(b, "attack hit f%d; flame godot (%.2f, %.2f, %.2f) m, stick %.2f m" % (
        HIT, delta.x, delta.z, -delta.y, (L + hang) * sc))
