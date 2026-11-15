"""Тролль: серо-синий, сутулый, руки до земли, каменные наросты и мох на спине. Швыряет валуны."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403


def troll():
    reset()
    skin, dark, pale = "#778c92", "#56686e", "#a4b4b2"
    nose = "#8a8496"
    b = Foe("troll", hip=0.72, knee=0.40, ankle=0.10, leg_w=0.21, leg_r=(0.18, 0.14, 0.115),
            waist=0.84, chest=1.28, shoulder=1.62, neck=1.69, torso_r=(0.31, 0.41, 0.37), torso_flat=0.84,
            shoulder_w=0.5, arm=(0.62, 0.6), arm_r=(0.135, 0.115, 0.14), arm_out=7.0, hand_r=0.175,
            head_r=0.19, head_z=1.87, head_scale=(1.0, 1.05, 0.95), foot=(0.3, 0.5, 0.16), lean=32.0, head_fwd=0.05, neck_r=0.13,
            skin=skin, torso=skin, legs=skin, boots=skin, hands=skin)
    s, J = b.s, b.J
    hr, w = s["head_r"], s["waist"]
    wr, cr, sr = s["torso_r"]
    fl = s["torso_flat"]

    # --- тело ---
    b.pelvis(col=HIDE, h=0.2)
    b.torso(col=skin, prof=[(wr * 0.9, -0.1), (wr, 0.0), (cr, s["chest"] - w), (sr, s["shoulder"] - w - 0.05), (sr * 0.74, s["shoulder"] - w + 0.07),
                            (0.15, s["neck"] - w), (0.0, s["neck"] - w + 0.02)])
    b.add(sphere(1.0, at=b.tp(0, 0.13, w + 0.2), col=pale, scale=(0.27, 0.23, 0.27), seg=14), "chest")
    b.add(sphere(1.0, at=b.tp(0, -0.17, s["shoulder"] - 0.06), col=dark, scale=(0.43, 0.3, 0.27), seg=14), "chest")
    b.neck()
    head = b.skull()
    paint_faces(head, lambda c, n: OCHRE if abs(c.x) < 0.045 and c.z > J["head"].z + 0.03 else None)
    b.limbs(arm=skin, thigh=skin)
    for side in ("l", "r"):
        b.add(sphere(0.2, at=J["shoulder_" + side], col=skin, scale=(1.0, 0.95, 0.95), seg=12), "arm_" + side)
        b.add(sphere(0.12, at=J["elbow_" + side] + Vector((0, -0.05, 0)), col=dark, seg=8), "arm_" + side)
        b.add(sphere(0.13, at=J["knee_" + side] + Vector((0, 0.07, 0)), col=dark, scale=(1, 0.8, 1), seg=8), "shin_" + side)
    b.hands(col=skin, fingers=3, nail=dark)
    b.feet(col=skin, toes=3, nail=P.bone)
    b.mark()

    # --- голова ---
    b.add(sphere(1.0, at=b.hd(0, 0.05, -0.1), col=skin, scale=(0.19, 0.19, 0.11), seg=12), "head")
    b.add(sphere(1.0, at=b.hd(0, 0.15, -0.13), col=pale, scale=(0.14, 0.09, 0.055), seg=10), "head")
    b.add(sphere(1.0, at=b.hd(0, 0.19, -0.1), col="#25222a", scale=(0.11, 0.04, 0.013), seg=8), "head")
    b.add(sphere(1.0, at=b.hd(0, hr + 0.045, -0.035), col=nose, scale=(0.075, 0.09, 0.105), seg=12), "head")
    b.add(tube([b.hd(-0.15, hr * 0.74, 0.065), b.hd(-0.07, hr * 0.94, 0.07), b.hd(0, hr * 0.98, 0.055), b.hd(0.07, hr * 0.94, 0.07), b.hd(0.15, hr * 0.74, 0.065)],
               [0.03, 0.042, 0.04, 0.042, 0.03], col=dark, seg=6), "head")
    for sx in (-1.0, 1.0):
        b.add(sphere(0.034, at=b.hd(sx * 0.088, hr * 0.9, 0.028), col="#ffd23a", seg=8, mat=glow("troll_eye", "#ffd23a", 2.5)), "head")
        b.add(spike(b.hd(sx * 0.075, 0.2, -0.115), b.hd(sx * 0.085, 0.215, -0.035), 0.025, col=P.bone, seg=6), "head")
        ear = lathe([(0.075, 0.0), (0.07, 0.1), (0.0, 0.34)], col=skin, seg=8, scale=(1.0, 0.3, 1.0), smooth=180)
        b.add(move(ear, at=b.hd(sx * hr * 0.88, -0.02, 0.02), rot=(0, sx * 98, -sx * 18)), "head")
    b.add(sphere(1.0, at=b.hd(0, -0.04, hr * 0.86), col=P.moss, scale=(0.1, 0.12, 0.05), seg=8), "head")

    # --- камни и мох ---
    stones = [(0.0, -0.4, 1.62, 0.17), (-0.27, -0.33, 1.55, 0.13), (0.29, -0.32, 1.52, 0.14), (0.12, -0.4, 1.36, 0.13),
              (-0.16, -0.39, 1.32, 0.12), (0.0, -0.36, 1.13, 0.11), (-0.44, -0.12, 1.66, 0.13), (0.45, -0.1, 1.66, 0.12)]
    for i, (x, y, z, r) in enumerate(stones):
        rk = rock(r, col=mix(P.stone, P.stone_dark, (i % 3) * 0.4), seed=i + 3, scale=(1, 1, 0.9), flat_bottom=False, sub=1, rough=0.3)
        b.add(move(rk, at=b.tp(x, y, z)), "chest")
        if i % 2 == 0 or i > 5:
            b.add(sphere(1.0, at=b.tp(x, y - r * 0.25, z + r * 0.55), col=P.moss if i % 4 else P.leaf_dark, scale=(r * 0.85, r * 0.8, r * 0.4), seg=8), "chest")
    # --- набедренная повязка ---
    yb = wr * fl
    b.add(lathe([(wr * 1.07, w - 0.07), (wr * 1.13, w - 0.04), (wr * 1.13, w + 0.02), (wr * 1.07, w + 0.05)], col=P.rope, seg=16, scale=(1.0, fl, 1.0), cap=False), "hips")
    b.loincloth(HIDE, 0.42, half=50, flare=1.2, seed=4, z=w - 0.04)
    b.add(sphere(0.085, at=(wr * 0.75, yb * 0.85, w - 0.12), col=P.bone, scale=(0.9, 1.0, 1.05), seg=8), "hips")
    b.add(sphere(0.022, at=(wr * 0.75 - 0.03, yb * 0.85 + 0.075, w - 0.105), col=P.black, seg=6), "hips")
    b.add(sphere(0.022, at=(wr * 0.75 + 0.035, yb * 0.85 + 0.07, w - 0.105), col=P.black, seg=6), "hips")
    for side in ("l", "r"):
        el, wrs = J["elbow_" + side], J["wrist_" + side]
        b.add(band(el.lerp(wrs, 0.45), el.lerp(wrs, 0.6), 0.137, 0.14, col=OCHRE, seg=10), "fore_" + side)
        b.add(band(el.lerp(wrs, 0.72), el.lerp(wrs, 0.82), 0.143, 0.146, col=OCHRE, seg=10), "fore_" + side)

    # --- валун для броска: в покое спрятан под землёй, появляется только в throw ---
    RR = 0.3
    rc = Vector((0, 0.9, -0.7))
    b.prop("rock", rc, parent="root")
    b.add(move(rock(RR, col=P.stone, seed=11, scale=(1, 1, 0.9), flat_bottom=False, sub=2, rough=0.22), at=rc), "rock")
    b.grips["rock_l"] = ("rock", rc + Vector((-RR * 0.95, 0.0, -0.06)))
    b.grips["rock_r"] = ("rock", rc + Vector((RR * 0.95, 0.0, -0.06)))
    b.build()
    hide = {"rock": [(0, 0.0)]}

    # --- анимации ---
    base = dict(hip=(0, -0.14, -0.05), spine=(-2, 0, 0), head=(22, 0, 0),
                foot_l=(-0.1, 0.06, 0, 0, 16), foot_r=(0.1, -0.04, 0, 0, -16),
                hand_r=(0.06, 0.1, -1.22), hand_l=(-0.06, 0.16, -1.2))

    def idle(f):
        t = f / 70.0
        br = math.sin(TAU * t)
        sw = math.sin(TAU * t + 1.0)
        q = dict(base)
        q["hip"] = (0.03 * sw, -0.14, -0.05 - 0.02 * br)
        q["spine"] = (-2 - 3 * br, 2 * sw, 4 * sw)
        q["chest"] = (2 * br, 0, 0)
        q["head"] = (22 + 3 * br, 0, 16 * math.sin(TAU * t * 2) * smooth(math.sin(TAU * t) * 2))
        q["hand_r"] = (0.06, 0.1 + 0.05 * sw, -1.22)
        q["hand_l"] = (-0.06, 0.16 - 0.05 * sw, -1.2)
        return q
    b.act("idle", 70, idle, scales=hide)

    def warms(q, ph):
        c = math.cos(TAU * ph)
        q["hand_r"] = (0.08, 0.1 - 0.4 * c, -1.2 + 0.07 * abs(c))
        q["hand_l"] = (-0.08, 0.1 + 0.4 * c, -1.2 + 0.07 * abs(c))
    b.act("walk", 30, b.walk_fn(base, n=30, step=0.8, lift=0.16, duty=0.62, drop=0.05, bob=0.045, sway=0.07,
                                yaw=9, roll=5, lean=4, twist=5, toe=22, heel=10, arms=warms, nod=4), scales=hide)

    HIT = 13
    k = Keys(base, [
        (0, {}),
        (9, dict(hip=(0, -0.2, 0.0), spine=(34, 0, 0), chest=(8, 0, 0), head=(0, 0, 0),
                 hand_r=(-0.25, 0.25, 0.75), hand_l=(0.25, 0.25, 0.75), pole_r=(1, -0.3, 0.2), pole_l=(-1, -0.3, 0.2)), "out"),
        (HIT, dict(hip=(0, 0.1, -0.2), spine=(-24, 0, 0), chest=(-8, 0, 0), head=(30, 0, 0), foot_l=(-0.1, 0.3, 0, 0, 16),
                   hand_r=(-0.22, 0.75, -0.95), hand_l=(0.22, 0.75, -0.95)), "in"),
        (16, dict(hip=(0, 0.1, -0.17), spine=(-21, 0, 0))),
        (26, R()),
    ])
    b.act("attack", 26, k, scales=hide)

    # бросок: вырывает валун из земли, поднимает над головой, швыряет
    p0 = b.pose(base)
    D0 = b.fk(p0)
    hl, hr_ = D0["hand_l"] @ J["hand_l"], D0["hand_r"] @ J["hand_r"]
    mid = (hl + hr_) * 0.5
    off_l = tuple(hl - (mid + Vector((-RR * 0.95, 0, -0.06))))
    off_r = tuple(hr_ - (mid + Vector((RR * 0.95, 0, -0.06))))
    REL = 19
    zero = (0, 0, 0)
    tb = dict(base, hand_l="rock_l", hand_r="rock_r", off_l=off_l, off_r=off_r, rock_w=(tuple(mid), zero))
    kt = Keys(tb, [
        (0, {}),
        (6, dict(hip=(0, -0.06, -0.2), spine=(-20, 0, 0), head=(34, 0, 0), off_l=zero, off_r=zero, rock_w=((0, 0.95, 0.2), (0, 0, 0)))),
        (8, dict(rock_w=((0, 0.95, 0.3), (-10, 0, 0)))),
        (15, dict(hip=(0, -0.26, 0.0), spine=(36, 0, 0), chest=(10, 0, 0), head=(-6, 0, 0), rock_w=((0, -0.1, 2.5), (-60, 0, 0))), "io"),
        (REL, dict(hip=(0, 0.06, -0.12), spine=(-8, 0, 0), chest=(-4, 0, 0), head=(20, 0, 0), foot_l=(-0.1, 0.34, 0, 0, 16),
                   rock_w=((0, 1.15, 2.25), (-150, 0, 0))), "in"),
        (23, dict(hip=(0, 0.1, -0.16), spine=(-20, 0, 0), rock_w=((0, 1.4, 1.2), (-200, 0, 0)), off_l=(0.1, 0, 0), off_r=(-0.1, 0, 0)), "out"),
        (38, R(hand_l="rock_l", hand_r="rock_r", off_l=off_l, off_r=off_r, rock_w=(tuple(mid), zero))),
    ])
    b.act("throw", 38, kt, scales={"rock": [(0, 0.0), (4, 1.0), (REL, 0.0)]})
    rel = b.point(b.pose(kt(REL)), "rock", rc)

    b.act("death", 36, b.death_keys(base, fwd=True, n=36, t_fall=18, head=(10, 0, 30)), ground=True, scales=hide)

    finish(b, 3.0, base)
    sc = b.info["scale"]
    views(b, HIT, extra=[("throw", 6, 60, 15, 0.9), ("throw", 11, 60, 15, 0.9), ("throw", 15, 60, 15, 0.9), ("throw", REL - 1, 60, 15, 0.9), ("throw", 23, 60, 15, 0.9), ("walk", 15, 70, 15, 1.0)])
    b.export(sc)
    report(b, "attack hit f%d; throw: rock in hands f4-f%d, release f%d at (%.2f, %.2f, %.2f) m" % (HIT, REL, REL, rel.x * sc, rel.y * sc, rel.z * sc))
