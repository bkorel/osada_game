"""Орк: широкий, клыкастый, в шипастых наплечниках, с круглым щитом и секирой."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403


def round_shield(r=0.36):
    """Круглый дощатый щит: лицо в +Y, верх +Z."""
    parts = []
    n = 5
    wd = 2.0 * r / n
    for i in range(n):
        x = -r + wd * (i + 0.5)
        half = math.sqrt(max(r * r - (abs(x) - wd * 0.3) ** 2, 0.01)) * 0.97
        parts.append(box((wd * 0.96, 0.045, half * 2.0), at=(x, 0, 0), col=P.wood if i % 2 else mix(P.wood, P.wood_light, 0.55), bevel=0.012, seg=1))
    rim = lathe([(r * 0.9, -0.03), (r * 1.04, -0.03), (r * 1.06, 0.0), (r * 1.04, 0.035), (r * 0.9, 0.035)], col=RUST_DARK, seg=20, mat=METAL(), cap=False, smooth=60)
    parts.append(move(rim, rot=(-90, 0, 0)))
    boss = lathe([(r * 0.3, 0.0), (r * 0.27, 0.05), (r * 0.14, 0.09), (0.0, 0.1)], col=RUST, seg=12, mat=METAL(), smooth=180)
    parts.append(move(boss, at=(0, 0.02, 0), rot=(-90, 0, 0)))
    parts.append(spike((0, 0.1, 0), (0, 0.24, 0), 0.04, col=RUST_DARK, seg=8, mat=METAL()))
    # охра: три «когтя»
    for i, dx in enumerate((-0.17, 0.0, 0.17)):
        tri = flap([(-0.04, 0.3), (0.04, 0.3), (0.0, 0.12)] if i != 1 else [(-0.045, -0.12), (0.045, -0.12), (0.0, -0.31)], 0.012, OCHRE, at=(dx, 0.03, -0.02 if i != 1 else 0.0))
        parts.append(tri)
    for a in range(0, 360, 60):
        parts.append(spike((math.cos(math.radians(a)) * r * 0.97, 0.02, math.sin(math.radians(a)) * r * 0.97), (math.cos(math.radians(a)) * r * 0.97, 0.07, math.sin(math.radians(a)) * r * 0.97), 0.028, col=RUST, seg=5, mat=METAL()))
    return join(parts, "shield")


def war_axe():
    """Секира: хват в нуле, древко вдоль +Y, лезвие к -Z."""
    head = [(0.66, -0.02), (0.6, -0.14), (0.5, -0.3), (0.62, -0.36), (0.78, -0.38), (0.94, -0.33), (0.86, -0.15), (0.82, -0.02)]
    edge = [(0.5, -0.3), (0.62, -0.36), (0.78, -0.38), (0.94, -0.33), (0.915, -0.29), (0.78, -0.335), (0.63, -0.32), (0.53, -0.265)]
    return join([
        cyl(0.03, 1.2, col=P.wood_dark, seg=8, rot=(90, 0, 0), at=(0, 0.36, 0)),
        cyl(0.036, 0.26, col=HIDE, seg=8, rot=(90, 0, 0), at=(0, 0.0, 0)),
        sphere(0.045, at=(0, -0.25, 0), col=RUST_DARK, seg=8, mat=METAL()),
        blade(head, 0.04, col=RUST, mat=METAL(), bevel=0.008),
        blade(edge, 0.046, col="#b7b0a2", mat=METAL(), bevel=0.003),
        box((0.075, 0.2, 0.09), at=(0, 0.74, 0), col=RUST_DARK, bevel=0.012, mat=METAL()),
        spike((0, 0.74, 0.04), (0, 0.74, 0.2), 0.04, col=RUST_DARK, seg=6, mat=METAL()),
        spike((0, 0.96, 0), (0, 1.08, 0), 0.03, col=RUST_DARK, seg=6, mat=METAL()),
    ], "axe")


def orc():
    reset()
    skin, dark, pale = "#5c8c38", "#3f6626", "#79a548"
    pants = "#4a372a"
    b = Foe("orc", hip=0.86, knee=0.47, ankle=0.09, leg_w=0.155, leg_r=(0.145, 0.11, 0.085),
            waist=0.98, chest=1.28, shoulder=1.47, neck=1.54, torso_r=(0.225, 0.315, 0.3), torso_flat=0.78,
            shoulder_w=0.38, arm=(0.34, 0.31), arm_r=(0.125, 0.1, 0.085), arm_out=14.0, hand_r=0.11,
            head_r=0.18, head_z=1.675, head_scale=(1.0, 1.05, 1.0), foot=(0.18, 0.38, 0.125), lean=8.0, head_fwd=0.05, neck_r=0.11,
            skin=skin, torso=skin, legs=pants, boots=HIDE, hands=skin)
    s, J = b.s, b.J
    hr, w = s["head_r"], s["waist"]
    wr, cr, sr = s["torso_r"]
    fl = s["torso_flat"]

    # --- тело ---
    b.pelvis(col=pants)
    b.torso(col=skin)
    for sx in (-1.0, 1.0):
        b.add(sphere(1.0, at=b.tp(sx * 0.13, cr * fl * 0.74, s["chest"] + 0.09), col=skin, scale=(0.17, 0.07, 0.1), seg=12), "chest")
        b.add(sphere(1.0, at=J["shoulder_l" if sx < 0 else "shoulder_r"] + Vector((0, 0, 0.01)), col=skin, scale=(0.15, 0.14, 0.14), seg=12), "arm_l" if sx < 0 else "arm_r")
    b.add(sphere(1.0, at=b.tp(0, -cr * fl * 0.55, s["shoulder"] - 0.03), col=skin, scale=(0.3, 0.14, 0.14), seg=12), "chest")
    b.neck()
    b.skull()
    b.limbs(arm=skin, thigh=pants)
    b.hands(col=skin, fingers=4)
    b.feet(col=HIDE)
    b.mark()

    # --- голова ---
    b.add(sphere(1.0, at=b.hd(0, 0.035, -0.085), col=skin, scale=(0.175, 0.17, 0.11), seg=14), "head")
    b.add(sphere(1.0, at=b.hd(0, 0.125, -0.095), col=pale, scale=(0.125, 0.075, 0.05), seg=12), "head")
    b.add(sphere(1.0, at=b.hd(0, 0.15, -0.062), col="#2a2018", scale=(0.1, 0.045, 0.014), seg=10), "head")
    b.add(sphere(1.0, at=b.hd(0, hr * 1.0, -0.005), col=dark, scale=(0.05, 0.04, 0.035), seg=10), "head")
    b.add(tube([b.hd(-0.135, hr * 0.8, 0.07), b.hd(-0.06, hr * 0.93, 0.06), b.hd(0.0, hr * 0.95, 0.045), b.hd(0.06, hr * 0.93, 0.06), b.hd(0.135, hr * 0.8, 0.07)], [0.03, 0.04, 0.036, 0.04, 0.03], col=dark, seg=6), "head")
    for sx in (-1.0, 1.0):
        b.add(chain([b.hd(sx * 0.085, 0.165, -0.085), b.hd(sx * 0.1, 0.2, -0.03), b.hd(sx * 0.095, 0.2, 0.04)], [0.03, 0.022, 0.004], col=P.bone, seg=8), "head")
        b.add(sphere(0.024, at=b.hd(sx * 0.07, hr * 0.94, 0.028), col="#ffb020", seg=8, mat=glow("orc_eye", "#ffa520", 2.5)), "head")
        ear = lathe([(0.05, 0.0), (0.04, 0.06), (0.0, 0.18)], col=skin, seg=8, scale=(1.0, 0.3, 1.0), smooth=180)
        b.add(move(ear, at=b.hd(sx * hr * 0.9, -0.02, 0.01), rot=(0, sx * 58, -sx * 25)), "head")
        b.add(tube([b.hd(sx * 0.118, hr * 0.74, 0.0), b.hd(sx * 0.15, hr * 0.62, -0.06), b.hd(sx * 0.15, hr * 0.56, -0.12)], [0.018, 0.02, 0.012], col=OCHRE, seg=5), "head")
    # чёрный хвост волос с костяным кольцом
    b.add(sphere(0.085, at=b.hd(0, -0.05, hr * 0.92), col="#201c1c", scale=(1.0, 1.1, 0.8), seg=10), "head")
    b.add(cyl(0.05, 0.045, at=b.hd(0, -0.08, hr * 1.08), col=P.bone, seg=10, rot=(-25, 0, 0), bevel=0.01), "head")
    b.add(chain([b.hd(0, -0.09, hr * 1.1), b.hd(0, -0.17, hr * 1.34), b.hd(0, -0.31, hr * 1.22), b.hd(0, -0.38, hr * 0.7)], [0.05, 0.065, 0.05, 0.015], col="#201c1c", seg=8), "head")

    # --- доспех и одежда ---
    kilt = lathe([(wr * 1.5, -0.42), (wr * 1.3, -0.2), (wr * 1.1, 0.0)], col=HIDE, seg=20, scale=(1.0, fl * 1.06, 1.0), smooth=180, cap=False)
    ragged(kilt, 0.09, seed=5)
    paint_faces(kilt, lambda c, n: mix(HIDE, "#000000", 0.22) if c.z < -0.2 else None)
    b.add(move(kilt, at=(0, 0, w - 0.02)), "hips")
    b.add(lathe([(wr * 1.08, w - 0.07), (wr * 1.15, w - 0.05), (wr * 1.15, w + 0.05), (wr * 1.08, w + 0.07)], col=P.leather_dark, seg=20, scale=(1.0, fl, 1.0)), "hips")
    b.add(box((0.15, 0.05, 0.14), at=(0, wr * fl * 1.15, w), col=RUST, bevel=0.02, mat=METAL()), "hips")
    b.add(sphere(0.045, at=(0, wr * fl * 1.15 + 0.03, w), col=P.bone, seg=8), "hips")
    b.add(flap([(-0.1, 0.0), (0.1, 0.0), (0.09, -0.36), (0.0, -0.46), (-0.09, -0.36)], 0.03, OCHRE, at=(0, wr * fl * 1.3 + 0.03, w - 0.07), rot=(-6, 0, 0)), "hips")
    # ремни крест-накрест с железным кольцом
    for sx in (-1.0, 1.0):
        pts = [b.surf(sx * (62 - 31 * i), s["shoulder"] + 0.02 - (s["shoulder"] - w - 0.02) * i / 4.0, 1.04) for i in range(5)]
        b.add(chain(pts, [0.036] * 5, col=P.leather_dark, seg=6), "chest")
        pts = [b.surf(180 - sx * (62 - 31 * i), s["shoulder"] + 0.02 - (s["shoulder"] - w - 0.02) * i / 4.0, 1.04) for i in range(5)]
        b.add(chain(pts, [0.034] * 5, col=P.leather_dark, seg=6), "chest")
    ring = b.surf(0, (s["shoulder"] + w) * 0.5 + 0.01, 1.07)
    b.add(move(lathe([(0.04, -0.015), (0.075, -0.015), (0.075, 0.015), (0.04, 0.015)], col=RUST, seg=10, mat=METAL(), cap=False), at=ring, rot=(-90 - s["lean"], 0, 0)), "chest")
    b.add(sphere(0.045, at=ring, col=P.bone, seg=8), "chest")
    # шипастые наплечники
    for side, sx in (("l", -1.0), ("r", 1.0)):
        pos = J["shoulder_" + side] + Vector((sx * 0.03, 0, 0.07))
        shell = lathe([(0.185, -0.04), (0.18, 0.02), (0.135, 0.085), (0.065, 0.12), (0.0, 0.13)], col=RUST, seg=12, mat=METAL(), smooth=180, scale=(1.0, 0.92, 1.0))
        b.add(move(shell, at=pos, rot=(0, sx * 24, 0)), "chest")
        b.add(move(lathe([(0.18, -0.065), (0.195, -0.05), (0.195, -0.03), (0.18, -0.02)], col=RUST_DARK, seg=12, mat=METAL(), scale=(1.0, 0.92, 1.0), cap=False), at=pos, rot=(0, sx * 24, 0)), "chest")
        for ang, ln in ((0, 0.2), (72, 0.15), (-72, 0.15)):
            d = rotm((0, sx * 24, 0)) @ rotm((ang * 0.55, sx * 20, 0)) @ Vector((0, 0, 1))
            b.add(spike(pos + d * 0.1, pos + d * (0.12 + ln), 0.042, col=P.bone, seg=6), "chest")
        # наручи и раскраска
        el, wrs = J["elbow_" + side], J["wrist_" + side]
        b.add(band(el.lerp(wrs, 0.3), el.lerp(wrs, 0.92), s["arm_r"][1] * 1.16, s["arm_r"][2] * 1.2, col=RUST_DARK if side == "r" else HIDE, seg=10, mat=METAL() if side == "r" else None), "fore_" + side)
        sh = J["shoulder_" + side]
        b.add(band(sh.lerp(el, 0.5), sh.lerp(el, 0.62), s["arm_r"][0] * 0.99, s["arm_r"][0] * 0.96, col=OCHRE, seg=10), "arm_" + side)
        b.add(band(sh.lerp(el, 0.76), sh.lerp(el, 0.84), s["arm_r"][0] * 0.93, s["arm_r"][0] * 0.9, col=OCHRE, seg=10), "arm_" + side)
        # сапоги с мехом
        kn, an = J["knee_" + side], J["ankle_" + side]
        b.add(band(an, an.lerp(kn, 0.6), s["leg_r"][2] * 1.3, s["leg_r"][1] * 1.16, col=HIDE, seg=10), "shin_" + side)
        b.add(cyl(s["leg_r"][1] * 1.42, 0.075, at=an.lerp(kn, 0.62), col=RAG, seg=10, bevel=0.02), "shin_" + side)
        b.add(sphere(1.0, at=kn + Vector((0, 0.06, 0.0)), col=RUST_DARK, scale=(0.1, 0.07, 0.11), seg=8, mat=METAL()), "shin_" + side)

    # --- щит и секира ---
    b.strap(round_shield(0.37), "l", along=0.6, off=0.115)
    b.equip(war_axe(), "r")
    b.build()

    # --- анимации ---
    base = dict(hip=(0, 0.0, -0.05), spine=(-3, 0, 0), head=(4, 0, 0),
                foot_l=(-0.09, 0.08, 0, 0, 16), foot_r=(0.1, -0.06, 0, 0, -18),
                hand_r=(0.16, 0.12, -0.52), aim_r=(0.3, 0.3, 0.9),
                hand_l=(0.2, 0.36, -0.34), twist_l=(-0.35, 1.0, 0.1), pole_l=(-1.0, -0.4, -0.6))

    def idle(f):
        t = f / 50.0
        br = math.sin(TAU * t)
        q = dict(base)
        q["hip"] = (0.01 * math.sin(TAU * t), 0, -0.05 - 0.012 * br)
        q["spine"] = (-3 - 2.0 * br, 0, 3 * math.sin(TAU * t))
        q["chest"] = (1.5 * br, 0, 0)
        q["head"] = (4 + 2 * br, 0, 10 * math.sin(TAU * t + 0.6))
        q["hand_r"] = (0.16, 0.12, -0.52 + 0.015 * br)
        q["aim_r"] = (0.3 + 0.06 * math.sin(TAU * t), 0.3, 0.9)
        q["hand_l"] = (0.2, 0.36, -0.34 + 0.012 * br)
        return q
    b.act("idle", 50, idle)

    def warms(q, ph):
        c = math.cos(TAU * ph)
        q["hand_r"] = (0.18, 0.1 - 0.12 * c, -0.5)
        q["aim_r"] = (0.3, 0.3 + 0.1 * c, 0.9)
        q["hand_l"] = (0.18, 0.36 + 0.05 * c, -0.34)
    b.act("walk", 24, b.walk_fn(base, n=24, step=0.74, lift=0.14, duty=0.6, drop=0.05, bob=0.035, sway=0.04,
                                yaw=8, roll=4, lean=7, twist=6, toe=28, heel=14, arms=warms, nod=3))

    HIT = 10
    k = Keys(base, [
        (0, {}),
        (6, dict(hip=(0.03, -0.05, -0.07), spine=(5, 0, -34), head=(0, 0, 26), hand_r=(0.22, -0.08, 0.2), aim_r=(0.25, -0.75, 0.6),
                 hand_l=(0.2, 0.42, -0.3)), "out"),
        (HIT, dict(hip=(-0.02, 0.16, -0.14), spine=(-20, 0, 30), head=(10, 0, -22), foot_l=(-0.1, 0.36, 0, 0, 10), foot_r=(0.1, -0.12, 0, -12, -18),
                   hand_r=(-0.28, 0.62, -0.3), aim_r=(-0.35, 0.85, -0.4), hand_l=(-0.08, 0.2, -0.4), twist_l=(-1.0, 0.3, 0.1)), "in"),
        (13, dict(hip=(-0.02, 0.15, -0.15), spine=(-22, 0, 36), hand_r=(-0.42, 0.42, -0.5), aim_r=(-0.8, 0.5, -0.5))),
        (20, R()),
    ])
    b.act("attack", 20, k)

    b.act("death", 32, b.death_keys(base, n=32, t_fall=16, head=(-6, 0, -20), spin=-6, lay_r=((0.95, 0.3, 0.0), (0.3, -0.95, 0.15)),
                                    arms=(((-30, -72, 0), (20, 0, 0), (0, 0, 30)), ((-18, 56, 0), (42, 0, 0), (0, 0, 0)))), ground=True)

    finish(b, 2.0, base)
    views(b, HIT)
    b.export(b.info["scale"])
    report(b, "attack hit f%d" % HIT)
