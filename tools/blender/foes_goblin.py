"""Гоблин: мелкий, ушастый, с факелом и тесаком."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403


def goblin():
    reset()
    skin, dark, pale = "#82ad3a", "#587f2a", "#a0c056"
    b = Foe("goblin", hip=0.50, knee=0.28, ankle=0.07, leg_w=0.10, leg_r=(0.07, 0.055, 0.042),
            waist=0.56, chest=0.76, shoulder=0.90, neck=0.97, torso_r=(0.13, 0.16, 0.135), torso_flat=0.82,
            shoulder_w=0.19, arm=(0.27, 0.27), arm_r=(0.05, 0.042, 0.036), arm_out=10.0, hand_r=0.075,
            head_r=0.21, head_z=1.15, head_scale=(1.12, 1.0, 0.9), foot=(0.14, 0.31, 0.085), lean=20.0, neck_r=0.055,
            skin=skin, torso=skin, legs=skin, boots=skin, hands=skin)
    s, J = b.s, b.J
    hr = s["head_r"]
    w = s["waist"]

    # --- тело ---
    b.pelvis(col=HIDE, h=0.12)
    b.torso(col=skin)
    b.add(sphere(1.0, at=b.tp(0, 0.045, w + 0.07), col=pale, scale=(0.125, 0.1, 0.11), seg=14), "chest")
    b.neck()
    head = b.skull()
    paint_faces(head, lambda c, n: OCHRE if abs(c.x) < 0.05 and c.z > J["head"].z + 0.02 and c.y < J["head"].y + 0.16 else None)
    b.limbs(arm=skin, thigh=skin)
    b.hands(col=skin, fingers=3, nail=P.bone)
    b.feet(col=skin, toes=3, nail=P.bone)
    b.mark()

    # --- лицо ---
    for sx in (-1.0, 1.0):
        # уши
        ear = lathe([(0.085, 0.0), (0.07, 0.12), (0.0, 0.40)], col=skin, seg=10, scale=(1.0, 0.28, 1.0), smooth=180)
        move(ear, at=b.hd(sx * hr * 0.92, -0.03, 0.01), rot=(0, sx * 66, -sx * 24))
        b.add(ear, "head")
        inner = lathe([(0.055, 0.0), (0.045, 0.1), (0.0, 0.30)], col=dark, seg=8, scale=(1.0, 0.2, 1.0), smooth=180)
        move(inner, at=b.hd(sx * hr * 0.98, -0.012, 0.012), rot=(0, sx * 66, -sx * 24))
        b.add(inner, "head")
        # глаза
        eye = b.hd(sx * 0.092, hr * 0.84, 0.035)
        b.add(sphere(0.052, at=eye, col="#ffd84a", seg=10, mat=glow("goblin_eye", "#ffd84a", 2.2)), "head")
        b.add(sphere(0.022, at=eye + Vector((-sx * 0.008, 0.04, 0.0)), col=P.black, seg=8), "head")
        b.add(tube([b.hd(sx * 0.175, hr * 0.78, 0.1), b.hd(sx * 0.1, hr * 0.9, 0.092), b.hd(sx * 0.025, hr * 0.94, 0.06)], [0.02, 0.027, 0.03], col=dark, seg=6), "head")
        # зубы
        b.add(spike(b.hd(sx * 0.055, hr * 0.9, -0.115), b.hd(sx * 0.06, hr * 0.93, -0.06), 0.018, col=P.bone, seg=6), "head")
    b.add(tube([b.hd(0, hr * 0.86, 0.0), b.hd(0, hr * 0.9 + 0.07, -0.02), b.hd(0, hr * 0.9 + 0.17, -0.075)], [0.05, 0.045, 0.022], col=mix(skin, "#6b7a28", 0.5), seg=8), "head")
    b.add(sphere(1.0, at=b.hd(0, hr * 0.86, -0.115), col="#2c2a1c", scale=(0.11, 0.035, 0.022), seg=10), "head")
    b.add(sphere(1.0, at=b.hd(0, hr * 0.7, -0.15), col=skin, scale=(0.1, 0.08, 0.05), seg=10), "head")
    b.add(sphere(0.022, at=b.hd(hr * 1.32, -0.11, 0.1), col=P.brass, seg=8, mat=METAL()), "head")

    # --- одежда ---
    wr, cr, sr = s["torso_r"]
    vest = lathe([(wr * 1.14, 0.05), (cr * 1.1, s["chest"] - w), (sr * 1.12, s["shoulder"] - w - 0.03), (sr * 0.86, s["shoulder"] - w + 0.05)],
                 col=HIDE, seg=20, scale=(1.0, s["torso_flat"], 1.0), smooth=180, cap=False)
    cut(vest, lambda c, n: c.y > 0 and abs(c.x) < 0.075)
    ragged(vest, 0.05, seed=2)
    paint_faces(vest, lambda c, n: mix(HIDE, "#000000", 0.25) if c.z < 0.09 else None)
    move(vest, at=J["waist"], rot=(-s["lean"], 0, 0))
    b.add(vest, "chest")
    b.add(lathe([(wr * 1.1, w - 0.05), (wr * 1.17, w - 0.03), (wr * 1.17, w + 0.0), (wr * 1.1, w + 0.02)], col=P.rope, seg=16, scale=(1.0, s["torso_flat"], 1.0)), "hips")
    yb = wr * s["torso_flat"]
    b.loincloth(RAG, 0.24, half=50, flare=1.35, seed=2)
    # череп-трофей на поясе
    b.add(sphere(0.05, at=(-wr * 1.05, yb * 0.55, w - 0.07), col=P.bone, scale=(0.9, 1.0, 1.0), seg=8), "hips")
    b.add(sphere(0.014, at=(-wr * 1.05 - 0.02, yb * 0.55 + 0.045, w - 0.065), col=P.black, seg=6), "hips")
    # ожерелье из клыков
    for i in range(5):
        a = math.radians(-50 + i * 25)
        p0 = b.tp(math.sin(a) * sr * 0.95, math.cos(a) * sr * s["torso_flat"] * 1.0, s["shoulder"] - 0.045)
        p1 = b.tp(math.sin(a) * sr * 1.0, math.cos(a) * sr * s["torso_flat"] * 1.12, s["shoulder"] - 0.115)
        b.add(spike(p0, p1, 0.016, col=P.bone, seg=6), "chest")
    # обмотки
    for side in ("l", "r"):
        el, wrs = J["elbow_" + side], J["wrist_" + side]
        b.add(band(el.lerp(wrs, 0.5), el.lerp(wrs, 0.95), s["arm_r"][2] * 1.3, s["arm_r"][2] * 1.25, col=HIDE, seg=8), "fore_" + side)
        kn, an = J["knee_" + side], J["ankle_" + side]
        b.add(band(kn.lerp(an, 0.55), kn.lerp(an, 0.9), s["leg_r"][2] * 1.3, s["leg_r"][2] * 1.2, col=RAG, seg=8), "shin_" + side)
    # наплечник с шипом
    pos = J["shoulder_l"] + Vector((-0.02, 0, 0.03))
    b.add(sphere(1.0, at=pos, col=mix(HIDE, "#000000", 0.2), scale=(0.085, 0.085, 0.06), seg=10), "arm_l")
    b.add(spike(pos + Vector((-0.02, 0, 0.03)), pos + Vector((-0.09, 0, 0.16)), 0.028, col=P.bone, seg=6), "arm_l")

    # --- оружие ---
    cleaver = join([
        cyl(0.02, 0.2, col=P.leather_dark, seg=8, rot=(90, 0, 0), at=(0, 0.01, 0)),
        blade([(0.09, 0.035), (0.42, 0.05), (0.45, 0.0), (0.43, -0.1), (0.3, -0.13), (0.12, -0.1), (0.09, -0.03)], 0.022, col=RUST, mat=METAL()),
        blade([(0.12, -0.1), (0.3, -0.13), (0.43, -0.1), (0.42, -0.075), (0.3, -0.1), (0.13, -0.075)], 0.026, col="#b9b3a6", mat=METAL(), bevel=0.003),
        sphere(0.028, at=(0, -0.1, 0), col=RUST_DARK, seg=8, mat=METAL()),
    ], "cleaver")
    b.equip(cleaver, "r")
    torch = join([
        cyl(0.02, 0.5, col=P.wood_dark, seg=8, rot=(90, 0, 0), at=(0, 0.15, 0)),
        cyl(0.04, 0.1, col="#2a2420", seg=10, rot=(90, 0, 0), at=(0, 0.41, 0), bevel=0.01),
        move(flame(0.09, "goblin_fire"), at=(0, 0.44, 0)),
    ], "torch")
    b.equip(torch, "l")

    b.build()

    # --- анимации ---
    base = dict(hip=(0, 0.0, -0.085), spine=(-5, 0, 0), head=(9, 0, 0),
                foot_l=(-0.07, 0.05, 0, 0, 24), foot_r=(0.07, -0.04, 0, 0, -24),
                hand_r=(0.16, 0.2, -0.3), aim_r=(0.55, 0.45, 0.7), up_r=(-1.0, 0.3, 0.3),
                hand_l=(-0.13, 0.22, -0.16), aim_l=(-0.3, 0.2, 1.0))

    def idle(f):
        t = f / 40.0
        q = dict(base)
        bounce = math.sin(TAU * t * 2)
        q["hip"] = (0.012 * math.sin(TAU * t), 0, -0.085 - 0.012 * bounce)
        q["spine"] = (-5 - 2.5 * bounce, 0, 5 * math.sin(TAU * t))
        # дёрганая голова: быстро вертит по сторонам
        tw = smooth((t - 0.1) / 0.12) - smooth((t - 0.45) / 0.1) * 2 + smooth((t - 0.8) / 0.12)
        q["head"] = (9 + 3 * math.sin(TAU * t * 2 + 1), 5 * math.sin(TAU * t * 2), 22 * tw)
        q["hand_l"] = (-0.13 + 0.02 * math.sin(TAU * t), 0.22, -0.16 + 0.025 * bounce)
        q["aim_l"] = (-0.3 + 0.15 * math.sin(TAU * t), 0.2 + 0.1 * math.cos(TAU * t), 1.0)
        q["hand_r"] = (0.16, 0.2, -0.3 - 0.02 * bounce)
        return q
    b.act("idle", 40, idle)

    def warms(q, ph):
        c = math.cos(TAU * ph)
        q["hand_l"] = (-0.15, 0.26 + 0.03 * c, -0.08 + 0.03 * math.cos(2 * TAU * ph))
        q["aim_l"] = (-0.25, 0.35 - 0.12 * c, 1.0)
        q["hand_r"] = (0.1, 0.16 - 0.14 * c, -0.3)
        q["aim_r"] = (0.4, 0.6, 0.5 + 0.25 * c)
    b.act("walk", 24, b.walk_fn(base, n=24, cycles=2, step=0.4, lift=0.12, duty=0.5, drop=0.05, bob=0.035, bob_ph=0.06, sway=0.025,
                                yaw=10, roll=5, lean=14, twist=10, toe=35, heel=18, arms=warms, nod=5))

    HIT = 6
    k = Keys(base, [
        (0, {}),
        (3, dict(hip=(0.02, -0.05, -0.12), spine=(-2, 0, -30), head=(6, 0, 24), hand_r=(0.12, -0.06, -0.3), aim_r=(0.2, 1.0, 0.25),
                 hand_l=(-0.2, 0.3, -0.05)), "out"),
        (HIT, dict(hip=(0, 0.2, -0.13), spine=(-20, 0, 28), head=(16, 0, -20), foot_l=(-0.07, 0.34, 0, 0, 10), foot_r=(0.07, -0.1, 0, -14, -24),
                   hand_r=(-0.08, 0.6, -0.12), aim_r=(0.0, 1.0, 0.05), up_r=(0.3, 0, 1), hand_l=(-0.26, 0.05, 0.0), aim_l=(-0.5, -0.2, 1.0)), "in"),
        (9, dict(hip=(0, 0.18, -0.12), hand_r=(-0.06, 0.55, -0.14))),
        (14, R()),
    ])
    b.act("attack", 14, k)

    b.act("death", 26, b.death_keys(base, n=26, t_fall=13, head=(-4, 0, 25), lay_l=((-0.9, -0.4, 0.12), (0, 0, 1)), lay_r=((0.9, 0.3, 0.0), (0.3, -0.9, 0.1)),
                                    arms=(((-30, -75, 0), (25, 0, 0), (0, 0, 40)), ((-28, 64, 0), (18, 0, 0), (0, 0, 0)))), ground=True)

    finish(b, 1.2, base)
    views(b, HIT, walk_f=(0, 3))
    b.export(b.info["scale"])
    report(b, "attack hit f%d" % HIT)
