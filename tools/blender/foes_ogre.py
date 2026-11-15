"""Огр: громадный, пузатый, с крошечной головой, в обрывках лат, с бревном-тараном в обеих руках."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403


def ogre_log():
    """Бревно: хват в нуле, ствол вдоль +Y. Комель обтёсан под руки, дальше кора, железные обручи и шипы."""
    parts = [
        tube([(0, -0.36, 0), (0, -0.3, 0), (0, 0.62, 0), (0, 0.86, 0)], [0.07, 0.1, 0.088, 0.15], col=P.wood_light, seg=10, smooth=60),
        tube([(0, 0.8, 0), (0, 1.02, 0.01), (0, 1.5, -0.01), (0, 2.12, 0.0)], [0.16, 0.225, 0.235, 0.26], col=P.bark, seg=12, caps=False, smooth=60),
        cyl(0.255, 0.04, at=(0, 2.12, 0), col=P.wood_light, seg=12, rot=(-90, 0, 0)),
        cyl(0.15, 0.05, at=(0, 2.125, 0), col=P.wood, seg=10, rot=(-90, 0, 0)),
        cyl(0.06, 0.06, at=(0, 2.13, 0), col=P.wood_dark, seg=8, rot=(-90, 0, 0)),
    ]
    for y, r in ((1.2, 0.243), (1.9, 0.268)):
        ring = lathe([(r - 0.02, -0.06), (r + 0.012, -0.06), (r + 0.012, 0.06), (r - 0.02, 0.06)], col=RUST, seg=12, mat=METAL(), cap=False, smooth=40)
        parts.append(move(ring, at=(0, y, 0), rot=(-90, 0, 0)))
    for i in range(6):
        a = math.radians(i * 60 + 15)
        d = Vector((math.cos(a), 0, math.sin(a)))
        parts.append(spike(Vector((0, 1.9, 0)) + d * 0.26, Vector((0, 1.93, 0)) + d * 0.46, 0.05, col=RUST_DARK, seg=6, mat=METAL()))
    for y, a, ln in ((1.45, 40, 0.2), (1.62, 200, 0.16), (1.02, 130, 0.13)):
        d = Vector((math.cos(math.radians(a)), 0.35, math.sin(math.radians(a)))).normalized()
        p0 = Vector((0, y, 0)) + d * 0.18
        parts.append(tube([p0, p0 + d * ln], [0.075, 0.06], col=P.bark, seg=7, smooth=60))
        parts.append(sphere(0.05, at=p0 + d * (ln + 0.02), col=P.wood_light, seg=6))
    return join(parts, "log")


def ogre():
    reset()
    skin, dark, pale = "#a39a5a", "#7d7442", "#c2b87c"
    b = Foe("ogre", hip=0.8, knee=0.44, ankle=0.11, leg_w=0.27, leg_r=(0.23, 0.17, 0.135),
            waist=0.95, chest=1.45, shoulder=1.84, neck=1.92, torso_r=(0.5, 0.52, 0.4), torso_flat=0.9,
            shoulder_w=0.53, arm=(0.56, 0.52), arm_r=(0.18, 0.145, 0.125), arm_out=17.0, hand_r=0.175,
            head_r=0.17, head_z=2.07, head_scale=(1.0, 1.05, 1.05), foot=(0.32, 0.52, 0.17), lean=5.0, head_fwd=0.03, neck_r=0.14,
            skin=skin, torso=skin, legs=skin, boots=skin, hands=skin)
    s, J = b.s, b.J
    hr, w = s["head_r"], s["waist"]
    fl = s["torso_flat"]

    # --- тело ---
    b.pelvis(col=HIDE, h=0.27)
    b.torso(col=skin, seg=24, prof=[(0.40, -0.2), (0.5, -0.06), (0.56, 0.14), (0.54, 0.36), (0.47, 0.6), (0.41, 0.8), (0.3, 0.93), (0.17, 0.96), (0.0, 0.98)])
    b.add(sphere(1.0, at=b.tp(0, 0.17, w + 0.12), col=pale, scale=(0.46, 0.41, 0.4), seg=18), "chest")
    b.add(sphere(0.035, at=b.tp(0, 0.575, w + 0.04), col=dark, seg=6), "chest")
    for side, sx in (("l", -1.0), ("r", 1.0)):
        b.add(sphere(1.0, at=b.tp(sx * 0.21, 0.33, w + 0.57), col=skin, scale=(0.22, 0.15, 0.15), seg=12), "chest")
        b.add(sphere(0.235, at=J["shoulder_" + side], col=skin, scale=(1.0, 0.95, 0.95), seg=12), "arm_" + side)
    b.add(sphere(1.0, at=b.tp(0, -0.2, s["shoulder"] - 0.08), col=skin, scale=(0.5, 0.26, 0.24), seg=12), "chest")
    b.neck()
    b.skull()
    b.limbs(arm=skin, thigh=skin)
    b.hands(col=skin, fingers=4, nail=dark)
    b.feet(col=skin, toes=3, nail=P.bone)
    b.mark()

    # --- маленькая голова ---
    b.add(sphere(1.0, at=b.hd(0, 0.03, -0.1), col=skin, scale=(0.19, 0.185, 0.12), seg=12), "head")
    b.add(sphere(1.0, at=b.hd(0, 0.13, -0.115), col=pale, scale=(0.135, 0.085, 0.055), seg=10), "head")
    b.add(sphere(1.0, at=b.hd(0, 0.165, -0.08), col="#30241c", scale=(0.1, 0.04, 0.014), seg=8), "head")
    b.add(sphere(1.0, at=b.hd(0, hr * 1.02, -0.005), col=dark, scale=(0.055, 0.045, 0.045), seg=8), "head")
    for sx in (-1.0, 1.0):
        b.add(spike(b.hd(sx * 0.085, 0.175, -0.1), b.hd(sx * 0.1, 0.195, -0.005), 0.03, col=P.bone, seg=6), "head")
        eye = b.hd(sx * 0.07, hr * 0.92, 0.035)
        b.add(sphere(0.034, at=eye, col=P.white, seg=8), "head")
        b.add(sphere(0.016, at=eye + Vector((-sx * 0.012, 0.027, -0.004)), col=P.black, seg=6), "head")
        b.add(sphere(1.0, at=b.hd(sx * hr * 0.98, -0.01, -0.02), col=skin, scale=(0.035, 0.05, 0.065), seg=8), "head")
    b.add(tube([b.hd(-0.13, hr * 0.78, 0.085), b.hd(-0.06, hr * 0.94, 0.075), b.hd(0.0, hr * 0.97, 0.065), b.hd(0.06, hr * 0.94, 0.075), b.hd(0.13, hr * 0.78, 0.085)],
               [0.028, 0.036, 0.034, 0.036, 0.028], col=dark, seg=6), "head")
    # железный колпак
    cap = lathe([(hr * 1.08, 0.085), (hr * 1.03, 0.13), (hr * 0.78, 0.19), (hr * 0.35, 0.23), (0.0, 0.24)], col=RUST, seg=14, mat=METAL(), smooth=180, scale=(1.0, 1.05, 1.0))
    b.add(move(cap, at=J["head"]), "head")
    b.add(move(lathe([(hr * 1.06, 0.065), (hr * 1.12, 0.08), (hr * 1.12, 0.1), (hr * 1.06, 0.115)], col=RUST_DARK, seg=14, mat=METAL(), cap=False, scale=(1.0, 1.05, 1.0)), at=J["head"]), "head")
    b.add(spike(b.hd(0, 0, 0.215), b.hd(0.02, -0.02, 0.38), 0.045, col=RUST_DARK, seg=6, mat=METAL()), "head")
    b.add(box((0.045, 0.03, 0.12), at=b.hd(0, hr * 1.08, 0.075), col=RUST_DARK, bevel=0.008, seg=1, mat=METAL()), "head")

    # --- обрывки лат ---
    # пластина на брюхе на двух верёвках
    plate = lathe([(0.33, 0.0), (0.31, 0.05), (0.2, 0.085), (0.0, 0.1)], col=RUST, seg=14, mat=METAL(), smooth=60)
    b.add(b.tm(plate, 0, 0.5, w + 0.17, rot=(-90, 0, 0)), "chest")
    for i in range(8):
        a = math.radians(i * 45 + 22)
        b.add(b.tm(sphere(0.028, col=RUST_DARK, seg=6, mat=METAL()), math.cos(a) * 0.27, 0.565, w + 0.17 + math.sin(a) * 0.27), "chest")
    b.add(b.tm(flap([(-0.05, 0.19), (0.05, 0.19), (0.05, 0.05), (0.17, 0.05), (0.17, -0.05), (0.05, -0.05), (0.05, -0.19), (-0.05, -0.19), (-0.05, -0.05), (-0.17, -0.05), (-0.17, 0.05), (-0.05, 0.05)], 0.015, OCHRE), 0, 0.6, w + 0.17, rot=(0, 0, 45)), "chest")
    for dz in (0.3, 0.02):
        ring = lathe([(0.56, -0.025), (0.59, 0.0), (0.56, 0.025)], col=P.rope, seg=20, scale=(1.0, fl, 1.0), cap=False)
        b.add(b.tm(ring, 0, 0, w + dz), "chest")
    # наплечник слева, ремень через грудь
    pos = J["shoulder_l"] + Vector((-0.02, 0, 0.12))
    b.add(move(lathe([(0.3, -0.06), (0.29, 0.02), (0.21, 0.11), (0.1, 0.16), (0.0, 0.17)], col=RUST, seg=14, mat=METAL(), smooth=180, scale=(1.0, 0.95, 1.0)), at=pos, rot=(0, -22, 0)), "chest")
    b.add(move(lathe([(0.29, -0.09), (0.315, -0.07), (0.315, -0.045), (0.29, -0.03)], col=RUST_DARK, seg=14, mat=METAL(), cap=False, scale=(1.0, 0.95, 1.0)), at=pos, rot=(0, -22, 0)), "chest")
    for ang, ln in ((0, 0.24), (80, 0.18), (-80, 0.18)):
        d = rotm((0, -22, 0)) @ rotm((ang * 0.5, -18, 0)) @ Vector((0, 0, 1))
        b.add(spike(pos + d * 0.13, pos + d * (0.16 + ln), 0.055, col=RUST_DARK, seg=6, mat=METAL()), "chest")
    b.add(tube([b.surf(-62 + 30 * i, s["shoulder"] - 0.02 - 0.16 * i, 1.03) for i in range(5)], 0.045, col=P.leather_dark, seg=6), "chest")
    def back_y(x, z):
        """Поверхность спины (туловище + горб) в координатах прямой фигуры."""
        ty = b.surf(180, z).y * 0 - math.sqrt(max(1.0 - (x / 0.56) ** 2, 0.05)) * abs((b.surf(180, z) - b.tp(0, 0, z)).length)
        d = 1.0 - (x / 0.5) ** 2 - ((z - (s["shoulder"] - 0.08)) / 0.24) ** 2
        hy = -0.2 - 0.26 * math.sqrt(d) if d > 0 else 0.0
        return min(ty, hy) - 0.025
    pts = []
    for i in range(7):
        x, z = -0.4 + 0.14 * i, s["shoulder"] + 0.02 - 0.115 * i
        pts.append(b.tp(x, back_y(x, z), z))
    b.add(tube(pts, 0.045, col=P.leather_dark, seg=6), "chest")
    # наручи, обмотки, наколенник
    for side, sx in (("l", -1.0), ("r", 1.0)):
        sh, el, wrs = J["shoulder_" + side], J["elbow_" + side], J["wrist_" + side]
        if side == "r":
            b.add(band(el.lerp(wrs, 0.3), el.lerp(wrs, 0.9), 0.165, 0.15, col=RUST, seg=10, mat=METAL()), "fore_r")
            b.add(band(sh.lerp(el, 0.45), sh.lerp(el, 0.58), 0.183, 0.178, col=OCHRE, seg=10), "arm_r")
            b.add(band(sh.lerp(el, 0.7), sh.lerp(el, 0.8), 0.172, 0.168, col=OCHRE, seg=10), "arm_r")
        else:
            b.add(band(el.lerp(wrs, 0.4), el.lerp(wrs, 0.9), 0.155, 0.145, col=HIDE, seg=10), "fore_l")
        kn, an = J["knee_" + side], J["ankle_" + side]
        b.add(band(kn.lerp(an, 0.35), kn.lerp(an, 0.9), 0.175, 0.16, col=RAG, seg=10), "shin_" + side)
        b.add(band(J["hip_" + side].lerp(kn, 0.2), J["hip_" + side].lerp(kn, 0.72), 0.245, 0.2, col=HIDE, seg=10), "thigh_" + side)
    b.add(sphere(1.0, at=J["knee_l"] + Vector((0, 0.1, 0.0)), col=RUST, scale=(0.15, 0.09, 0.16), seg=8, mat=METAL()), "shin_l")
    # пояс с черепами и повязка
    b.add(lathe([(0.5, w - 0.19), (0.545, w - 0.15), (0.545, w - 0.07), (0.5, w - 0.03)], col=P.leather_dark, seg=20, scale=(1.0, fl, 1.0), cap=False), "hips")
    b.loincloth(RAG, 0.5, half=50, flare=1.1, seed=7, z=w - 0.14, r=0.5)
    for ang in (62, -70, -100):
        a = math.radians(ang)
        p = Vector((math.sin(a) * 0.56, math.cos(a) * 0.56 * fl, w - 0.24))
        b.add(sphere(0.085, at=p, col=P.bone, scale=(0.9, 0.9, 1.05), seg=8), "hips")
        out = Vector((math.sin(a), math.cos(a), 0))
        side_v = Vector((math.cos(a), -math.sin(a), 0))
        for e in (-1, 1):
            b.add(sphere(0.02, at=p + out * 0.075 + side_v * 0.03 * e + Vector((0, 0, 0.015)), col=P.black, seg=5), "hips")

    # --- бревно ---
    b.equip(ogre_log(), "r")
    b.grip("log2", "r", (0, 0.42, 0))
    b.build()

    # --- анимации ---
    base = dict(hip=(0, -0.04, -0.05), spine=(2, 0, 0), head=(2, 0, 0),
                foot_l=(-0.12, 0.08, 0, 0, 18), foot_r=(0.12, -0.06, 0, 0, -18),
                hand_r=(-0.34, 0.6, -0.8), aim_r=(-0.5, 0.2, 0.84), up_r=(0.3, -1.0, 0.3), pole_r=(1, -0.2, -0.5),
                hand_l="log2", pole_l=(-1, -0.2, -0.5))

    def idle(f):
        t = f / 80.0
        br = math.sin(TAU * t)
        sw = math.sin(TAU * t + 0.8)
        q = dict(base)
        q["hip"] = (0.03 * sw, -0.04, -0.05 - 0.02 * br)
        q["spine"] = (2 - 2.5 * br, 1.5 * sw, 3 * sw)
        q["chest"] = (2.5 * br, 0, 0)
        q["head"] = (2 + 3 * br, 4 * math.sin(TAU * t * 2), -12 * sw)
        q["hand_r"] = (-0.34, 0.6, -0.8 + 0.025 * br)
        q["aim_r"] = (-0.5 + 0.07 * sw, 0.2, 0.84)
        return q
    b.act("idle", 80, idle)

    def warms(q, ph):
        c = math.cos(TAU * ph)
        c2 = math.cos(2 * TAU * ph)
        q["hand_r"] = (-0.34, 0.6, -0.8 - 0.04 * c2)
        q["aim_r"] = (-0.5 + 0.1 * c, 0.2 + 0.06 * c2, 0.84)
    b.act("walk", 36, b.walk_fn(base, n=36, step=0.66, lift=0.15, duty=0.64, drop=0.04, bob=0.05, sway=0.1,
                                yaw=7, roll=6, lean=2, twist=4, toe=18, heel=8, arms=warms, nod=4), )

    HIT = 17
    hitbody = dict(base, hip=(0, 0.14, -0.2), spine=(-26, 0, 0), chest=(-8, 0, 0), foot_l=(-0.12, 0.36, 0, 0, 18))
    h_hand = b.to_chest(hitbody, pt=(0.06, 1.0, 0.78), side="r")
    h_aim = b.to_chest(hitbody, v=(0.0, 0.97, -0.235))
    h_aim2 = b.to_chest(hitbody, v=(0.0, 0.98, -0.16))
    h_up = b.to_chest(hitbody, v=(0.0, 0.3, 1.0))
    k = Keys(base, [
        (0, {}),
        (6, dict(hip=(0, -0.08, -0.12), spine=(-6, 0, 0), hand_r=(-0.4, 0.6, -0.6), aim_r=(-0.3, 0.1, 0.95))),
        (12, dict(hip=(0, -0.16, 0.0), spine=(20, 0, 0), chest=(6, 0, 0), head=(-10, 0, 0),
                  hand_r=(-0.5, 0.3, 0.42), aim_r=(0.0, -0.62, 0.78), up_r=(0, -0.8, -0.6)), "out"),
        (HIT, dict(hip=(0, 0.14, -0.2), spine=(-26, 0, 0), chest=(-8, 0, 0), head=(20, 0, 0), foot_l=(-0.12, 0.36, 0, 0, 18),
                   hand_r=h_hand, aim_r=h_aim, up_r=h_up), "in"),
        (19, dict(aim_r=h_aim2)),
        (22, dict(aim_r=h_aim)),
        (34, R()),
    ])
    b.act("attack", 34, k)

    b.act("death", 40, b.death_keys(base, n=40, t_fall=20, head=(-4, 0, 16), spin=5, lay_r=((0.9, 0.45, 0.04), (0, 0, 1)),
                                    arms=(((-30, -62, 0), (30, 0, 0), (0, 0, 60)), ((-20, 62, 0), (30, 0, 0), (0, 0, 0)))), ground=True)

    finish(b, 3.8, base)
    views(b, HIT, walk_f=(0, 9))
    b.export(b.info["scale"])
    tip = b.point(b.pose(k(HIT)), "hand_r", J["hand_r"] + b.grip_R["r"] @ Vector((0, 2.0, 0))) * b.info["scale"]
    report(b, "attack hit f%d, log end lands at (%.2f, %.2f, %.2f) m" % (HIT, tip.x, tip.y, tip.z))
