"""Лютоволк: wolf.glb. Вызывается из build_beasts.py."""

import math

from beastkit import *  # noqa: F401,F403

FUR = "#625c74"
DARK = "#2c2836"
LIGHT = "#a69fb6"
MANE = "#3a3348"
MANE_TIP = "#57496e"
GUM = "#6e2233"


def build(show):
    reset()
    R = Rig("wolf")
    # Насыщенный красный, не розовый: ореол даёт сила выше порога свечения (1.3).
    eye_mat = glow("wolf_eye", "#ff1414", 8.0)

    # ----- кости -----
    R.bone("root", (0, 0, 0), (0, 0, 0.25))
    R.bone("body", (0, -0.46, 0.74), (0, -0.1, 0.76), "root")
    R.bone("chest", (0, -0.1, 0.76), (0, 0.38, 0.8), "body")
    R.bone("neck", (0, 0.42, 0.84), (0, 0.66, 0.98), "chest")
    R.bone("head", (0, 0.66, 0.98), (0, 1.0, 0.95), "neck")
    R.bone("jaw", (0, 0.78, 0.905), (0, 1.04, 0.82), "head")
    R.bone("tail1", (0, -0.66, 0.8), (0, -0.95, 0.7), "body")
    R.bone("tail2", (0, -0.95, 0.7), (0, -1.28, 0.46), "tail1")
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        R.bone("leg_f" + s, (sx * 0.2, 0.32, 0.68), (sx * 0.2, 0.22, 0.44), "chest")
        R.bone("shin_f" + s, (sx * 0.2, 0.22, 0.44), (sx * 0.2, 0.27, 0.06), "leg_f" + s)
        R.bone("leg_b" + s, (sx * 0.17, -0.44, 0.7), (sx * 0.2, -0.27, 0.47), "body")
        R.bone("shin_b" + s, (sx * 0.2, -0.27, 0.47), (sx * 0.2, -0.56, 0.08), "leg_b" + s)

    # ----- туловище -----
    torso = tube(
        [(0, 0.62, 0.82), (0, 0.44, 0.76), (0, 0.2, 0.72), (0, -0.04, 0.77), (0, -0.26, 0.79), (0, -0.48, 0.74), (0, -0.7, 0.75)],
        [0.17, 0.3, 0.345, 0.265, 0.23, 0.265, 0.15], seg=16, n=16, aspect=[0.8, 0.84, 0.86, 0.8, 0.8, 0.86, 0.8])
    countershade(torso, DARK, FUR, LIGHT)
    skin(R, torso, lambda co: {"chest": smoothstep(-0.3, 0.0, co.y), "body": 1.0 - smoothstep(-0.3, 0.0, co.y)})

    # шея и голова
    neck = tube([(0, 0.46, 0.82), (0, 0.6, 0.93), (0, 0.74, 1.0)], [0.22, 0.18, 0.14], seg=12, n=6, aspect=0.9)
    countershade(neck, DARK, FUR, LIGHT)
    R.add(neck, "neck")
    skull = sphere(1.0, at=(0, 0.77, 1.0), scale=(0.16, 0.185, 0.145), seg=16, col=FUR)
    countershade(skull, DARK, FUR, LIGHT, hi=0.6)
    snout = tube([(0, 0.84, 0.985), (0, 1.0, 0.955), (0, 1.11, 0.935)], [0.1, 0.08, 0.06], seg=12, n=5, aspect=0.92)
    countershade(snout, FUR, FUR, LIGHT, lo=-0.2)
    R.add([skull, snout], "head")
    R.add(sphere(0.04, at=(0, 1.155, 0.95), col=P.black, seg=8, scale=(1.1, 0.9, 0.85)), "head")
    R.add(sphere(1.0, at=(0, 0.93, 0.9), col=GUM, seg=8, scale=(0.06, 0.16, 0.035)), "head")
    for sx in (1.0, -1.0):
        R.add(sphere(0.042, at=(sx * 0.09, 0.9, 1.045), col="#ff1414", seg=8, mat=eye_mat, scale=(0.8, 1.0, 0.85)), "head")
        # насупленные брови
        R.add(limb((sx * 0.025, 0.955, 1.055), (sx * 0.15, 0.86, 1.1), 0.03, 0.034, col=DARK, seg=8), "head")
        # уши
        ear = lathe([(0.065, 0.0), (0.05, 0.08), (0.0, 0.2)], col=DARK, seg=8, smooth=180, scale=(1.0, 0.45, 1.0))
        aim(ear, (sx * 0.095, 0.7, 1.09), (sx * 0.15, 0.64, 1.3))
        R.add(ear, "head")
        inner = lathe([(0.04, 0.0), (0.03, 0.07), (0.0, 0.15)], col="#7d5a70", seg=6, smooth=180, scale=(1.0, 0.3, 1.0))
        aim(inner, (sx * 0.1, 0.72, 1.1), (sx * 0.152, 0.665, 1.28))
        R.add(inner, "head")
        # щёки
        for k, (dy, dz, ln) in enumerate(((-0.02, 0.0, 0.17), (0.02, -0.06, 0.15), (-0.06, 0.07, 0.15))):
            R.add(tuft((sx * 0.12, 0.74 + dy, 0.96 + dz), (sx * 1.0, -0.9, -0.35 + dz * 6), ln, 0.05, MANE if k else MANE_TIP), "head")
        # верхние клыки и зубы
        R.add(spike((sx * 0.048, 1.085, 0.9), (sx * 0.05, 1.095, 0.81), 0.02, col=P.white, seg=6), "head")
        for k in range(3):
            R.add(spike((sx * (0.062 + k * 0.004), 1.03 - k * 0.055, 0.895), (sx * (0.064 + k * 0.004), 1.03 - k * 0.055, 0.855), 0.014, col=P.white, seg=5), "head")

    # нижняя челюсть
    jaw = tube([(0, 0.8, 0.885), (0, 0.96, 0.84), (0, 1.06, 0.815)], [0.066, 0.052, 0.04], seg=10, n=4, aspect=1.15, col=LIGHT)
    R.add(jaw, "jaw")
    R.add(sphere(1.0, at=(0, 0.97, 0.868), col="#a8404e", seg=8, scale=(0.036, 0.1, 0.018)), "jaw")
    for sx in (1.0, -1.0):
        R.add(spike((sx * 0.036, 1.04, 0.835), (sx * 0.04, 1.045, 0.905), 0.016, col=P.white, seg=6), "jaw")
        for k in range(2):
            R.add(spike((sx * 0.05, 0.98 - k * 0.06, 0.855 + k * 0.01), (sx * 0.052, 0.98 - k * 0.06, 0.89 + k * 0.01), 0.012, col=P.white, seg=5), "jaw")

    # ----- грива -----
    def ring(y, zc, rx, rz, count, spread, length, r, bone, back=1.0, cols=(MANE, MANE_TIP)):
        for i in range(count):
            a = math.radians(-spread + 2.0 * spread * i / (count - 1)) if count > 1 else 0.0
            radial = Vector((math.sin(a), 0.0, math.cos(a)))
            base = Vector((rx * math.sin(a) * 0.9, y, zc + rz * math.cos(a) * 0.9))
            d = radial * 0.75 + Vector((0, -back, 0.1))
            R.add(tuft(base, d, length * (1.0 + 0.18 * math.cos(i * 2.4)), r, cols[i % 2]), bone)

    ring(0.66, 0.97, 0.15, 0.16, 7, 115, 0.2, 0.062, "neck")
    ring(0.54, 0.9, 0.19, 0.2, 9, 125, 0.25, 0.075, "neck")
    ring(0.42, 0.8, 0.25, 0.27, 9, 105, 0.27, 0.08, "chest")
    ring(0.26, 0.73, 0.28, 0.33, 7, 70, 0.25, 0.08, "chest")
    ring(0.08, 0.74, 0.25, 0.31, 5, 38, 0.2, 0.07, "chest", back=1.4)
    for k, y in enumerate((-0.1, -0.26, -0.42, -0.57)):
        R.add(tuft((0, y, 0.98 - 0.012 * k), (0, -1.0, 0.42), 0.15, 0.055, MANE), "body" if y < -0.2 else "chest")
    # манишка на груди
    for sx, dz in ((0.0, 0.0), (0.09, 0.05), (-0.09, 0.05)):
        R.add(tuft((sx, 0.6, 0.66 + dz), (sx * 2.0, 0.55, -1.0), 0.2, 0.075, LIGHT), "chest")

    # ----- хвост -----
    tail = tube([(0, -0.64, 0.8), (0, -0.82, 0.78), (0, -1.02, 0.69), (0, -1.2, 0.56), (0, -1.3, 0.46)], [0.075, 0.13, 0.15, 0.115, 0.03], seg=12, n=10, col=FUR)
    countershade(tail, DARK, MANE, FUR)

    def tail_w(co):
        k = smoothstep(-0.86, -1.04, co.y)
        return {"tail2": k, "tail1": 1.0 - k}

    skin(R, tail, tail_w)
    for k, (dx, y, z, ln) in enumerate(((0.0, -1.14, 0.63, 0.2), (0.07, -1.1, 0.6, 0.17), (-0.07, -1.1, 0.6, 0.17), (0.0, -1.1, 0.55, 0.17))):
        R.add(tuft((dx, y, z), (dx * 2.0, -1.0, -0.72), ln, 0.075, DARK if k == 0 else MANE), "tail2")

    # ----- лапы -----
    def claws(x, y, bone):
        for dx in (-0.045, 0.0, 0.045):
            R.add(spike((x + dx, y + 0.07, 0.035), (x + dx * 1.3, y + 0.15, 0.012), 0.017, col=P.black, seg=5), bone)

    for sx, s in ((1.0, "r"), (-1.0, "l")):
        x = sx * 0.2
        # передняя
        blade = sphere(1.0, at=(sx * 0.2, 0.31, 0.7), scale=(0.12, 0.2, 0.25), seg=14, col=FUR)
        countershade(blade, DARK, FUR, FUR)
        upper = tube([(x, 0.32, 0.64), (x, 0.22, 0.44)], [0.115, 0.07], seg=12, col=FUR, up=(0, 1, 0), aspect=0.85, cap1=False)
        R.add([blade, upper], "leg_f" + s)
        elbow = sphere(0.088, at=(x, 0.215, 0.44), seg=12, col=FUR)
        lower = tube([(x, 0.22, 0.44), (x, 0.255, 0.26), (x, 0.265, 0.1)], [0.07, 0.062, 0.056], seg=12, n=4, col=FUR, up=(0, 1, 0), cap0=False)
        tint(lower, lambda co, n: mix(FUR, DARK, 1.0 - smoothstep(0.08, 0.36, co.z)))
        paw = sphere(1.0, at=(x, 0.31, 0.06), scale=(0.085, 0.125, 0.06), seg=12, col=DARK)
        R.add([elbow, lower, paw], "shin_f" + s)
        claws(x, 0.32, "shin_f" + s)
        # задняя
        haunch = sphere(1.0, at=(sx * 0.165, -0.44, 0.69), scale=(0.14, 0.24, 0.275), seg=14, col=FUR)
        countershade(haunch, DARK, FUR, FUR)
        thigh = tube([(sx * 0.18, -0.43, 0.64), (x, -0.27, 0.47)], [0.15, 0.08], seg=12, col=FUR, up=(0, 1, 0), aspect=0.78, cap1=False)
        R.add([haunch, thigh], "leg_b" + s)
        knee = sphere(0.094, at=(x, -0.275, 0.47), seg=12, col=FUR)
        shank = tube([(x, -0.27, 0.47), (x, -0.6, 0.34)], [0.08, 0.058], seg=12, col=FUR, up=(0, 0, 1), aspect=0.85, cap0=False, cap1=False)
        hock = sphere(0.066, at=(x, -0.6, 0.34), seg=10, col=FUR)
        meta = tube([(x, -0.6, 0.34), (x, -0.565, 0.1)], [0.056, 0.052], seg=12, col=FUR, up=(0, 1, 0), cap0=False)
        tint(meta, lambda co, n: mix(FUR, DARK, 1.0 - smoothstep(0.08, 0.32, co.z)))
        paw = sphere(1.0, at=(x, -0.52, 0.06), scale=(0.085, 0.125, 0.06), seg=12, col=DARK)
        R.add([knee, shank, hock, meta, paw], "shin_b" + s)
        claws(x, -0.51, "shin_b" + s)

    R.build()
    anims(R)
    size(R)
    check(R, "walk", range(0, 18, 2))
    check(R, "attack", (5, 10, 12))
    check(R, "death", (30,))
    if show:
        shots(R, [
            ("front", dict(yaw=35, pitch=16)),
            ("side", dict(yaw=90, pitch=6)),
            ("back", dict(yaw=215, pitch=22)),
            ("walk_a", dict(yaw=80, pitch=10, action="walk", frame=4)),
            ("walk_b", dict(yaw=80, pitch=10, action="walk", frame=12)),
            ("attack_open", dict(yaw=60, pitch=12, action="attack", frame=10)),
            ("attack_hit", dict(yaw=60, pitch=12, action="attack", frame=12)),
            ("death", dict(yaw=35, pitch=35, action="death", frame=30)),
            ("top", dict(yaw=20, pitch=55, zoom=0.5)),
        ])
    return export("wolf", R.ob)


def anims(R):
    X = lambda v: (v, 0.0, 0.0)  # noqa: E731

    # ----- idle -----
    R.action("idle", 60, {
        "body.loc": sample(60, lambda t: (0, 0, -0.012 + 0.01 * wave(t)), step=5),
        "chest": sample(60, lambda t: X(1.5 * wave(t)), step=5),
        "neck": sample(60, lambda t: (-4 + 2.0 * wave(t, phase=0.1), 0, 7 * wave(t, phase=0.2)), step=5),
        "head": sample(60, lambda t: (-3 + 2 * wave(t, mult=2), 0, 6 * wave(t, phase=0.3)), step=5),
        "jaw": sample(60, lambda t: X(-5 - 4 * wave(t, mult=2, phase=0.1)), step=3),
        "tail1": sample(60, lambda t: (0, 0, 12 * wave(t)), step=5),
        "tail2": sample(60, lambda t: (0, 0, 16 * wave(t, phase=-0.18)), step=5),
    })

    # ----- бег -----
    n = 18
    f_up = curve([(0.0, 36), (0.36, -38), (0.74, 30)])
    f_lo = curve([(0.0, -4), (0.36, -14), (0.56, -84), (0.86, -22)])
    b_up = curve([(0.0, 32), (0.36, -42), (0.74, 26)])
    b_lo = curve([(0.0, -2), (0.36, 14), (0.56, -58), (0.86, -12)])
    pitch = lambda t: 5.5 * math.cos(math.tau * (t - 0.16))  # noqa: E731
    flex = lambda t: 7.0 * math.cos(math.tau * (t - 0.42))  # noqa: E731
    keys = {
        "body.loc": sample(n, lambda t: (0, 0, 0.015 + 0.03 * wave(t, mult=2, phase=-0.45) + 0.8 * max(0.0, -math.sin(math.radians(pitch(t)))) + 0.45 * max(0.0, -math.sin(math.radians(flex(t)))))),
        "body": sample(n, lambda t: X(pitch(t))),
        "chest": sample(n, lambda t: X(flex(t))),
        "neck": sample(n, lambda t: X(-8 - 4.0 * math.cos(math.tau * (t - 0.3)))),
        "head": sample(n, lambda t: X(-4 - 4.0 * math.cos(math.tau * (t - 0.36)))),
        "jaw": sample(n, lambda t: X(-9 - 3 * wave(t))),
        "tail1": sample(n, lambda t: X(-24 + 9 * wave(t, phase=-0.2))),
        "tail2": sample(n, lambda t: X(-16 + 12 * wave(t, phase=-0.42))),
    }
    for leg, up, lo, ph in (("bl", b_up, b_lo, 0.0), ("br", b_up, b_lo, 0.09), ("fl", f_up, f_lo, 0.47), ("fr", f_up, f_lo, 0.56)):
        keys["leg_" + leg] = sample(n, lambda t, up=up: X(up(t)), phase=-ph)
        keys["shin_" + leg] = sample(n, lambda t, lo=lo: X(lo(t)), phase=-ph)
    R.action("walk", n, keys)

    # ----- бросок и укус: удар на 12-м кадре -----
    R.action("attack", 20, {
        "body.loc": [(0, (0, 0, 0)), (5, (0, -0.14, -0.17)), (10, (0, 0.42, 0.1)), (12, (0, 0.5, 0.04)), (15, (0, 0.3, 0.0)), (20, (0, 0, 0))],
        "body": [(0, X(0)), (5, X(13)), (10, X(13)), (12, X(6)), (20, X(0))],
        "chest": [(0, X(0)), (5, X(-3)), (10, X(8)), (12, X(-4)), (20, X(0))],
        "neck": [(0, X(-4)), (5, X(10)), (10, X(-6)), (12, X(-22)), (15, X(-12)), (20, X(-4))],
        "head": [(0, X(-3)), (5, X(6)), (10, X(14)), (12, X(-6)), (20, X(-3))],
        "jaw": [(0, X(-5)), (5, X(-6)), (9, X(-46)), (11, X(-46)), (12, X(6)), (14, X(4)), (20, X(-5))],
        "tail1": [(0, X(0)), (5, X(10)), (10, X(-30)), (20, X(0))],
        "tail2": [(0, X(0)), (10, X(-20)), (20, X(0))],
        "leg_fr": [(0, X(0)), (5, X(34)), (10, X(62)), (12, X(48)), (15, X(20)), (20, X(0))],
        "leg_fl": [(0, X(0)), (5, X(38)), (10, X(52)), (12, X(40)), (15, X(16)), (20, X(0))],
        "shin_fr": [(0, X(0)), (5, X(-60)), (10, X(-28)), (12, X(-18)), (20, X(0))],
        "shin_fl": [(0, X(0)), (5, X(-64)), (10, X(-40)), (12, X(-24)), (20, X(0))],
        "leg_br": [(0, X(0)), (5, X(34)), (10, X(-44)), (12, X(-34)), (15, X(-6)), (20, X(0))],
        "leg_bl": [(0, X(0)), (5, X(36)), (10, X(-38)), (12, X(-30)), (15, X(-4)), (20, X(0))],
        "shin_br": [(0, X(0)), (5, X(-44)), (10, X(22)), (12, X(18)), (20, X(0))],
        "shin_bl": [(0, X(0)), (5, X(-46)), (10, X(18)), (12, X(14)), (20, X(0))],
    })

    # ----- смерть: валится на правый бок -----
    R.action("death", 30, {
        "root": [(0, (0, 0, 0)), (5, (-6, -10, 0)), (14, (0, 90, 0)), (17, (0, 84, 0)), (20, (0, 90, 0)), (30, (0, 90, 0))],
        "root.loc": [(0, (0, 0, 0)), (5, (0.04, 0, 0.05)), (14, (-0.62, 0, 0.35)), (17, (-0.62, 0, 0.38)), (20, (-0.62, 0, 0.35)), (30, (-0.62, 0, 0.35))],
        "chest": [(0, X(0)), (5, X(8)), (14, (-4, 0, -6)), (30, (-4, 0, -6))],
        "neck": [(0, X(-4)), (5, X(16)), (14, (6, 0, -4)), (20, (2, 0, -9)), (30, (2, 0, -9))],
        "head": [(0, X(-3)), (5, X(14)), (14, (4, 0, -3)), (20, (0, 0, -7)), (30, (0, 0, -7))],
        "jaw": [(0, X(-5)), (5, X(-40)), (14, X(-30)), (20, X(-22)), (30, X(-22))],
        "tail1": [(0, X(0)), (5, X(-20)), (14, (0, 0, 8)), (20, (6, 0, -8)), (30, (6, 0, -8))],
        "tail2": [(0, X(0)), (14, (0, 0, 10)), (20, (0, 0, -12)), (30, (0, 0, -12))],
        "leg_fr": [(0, X(0)), (5, X(30)), (14, (26, -2, 0)), (30, (22, -3, 0))],
        "shin_fr": [(0, X(0)), (5, X(-30)), (14, X(-40)), (30, X(-36))],
        "leg_fl": [(0, X(0)), (5, X(40)), (14, (4, 14, 0)), (20, (2, -10, 0)), (30, (2, -10, 0))],
        "shin_fl": [(0, X(0)), (5, X(-20)), (14, X(-22)), (30, X(-26))],
        "leg_br": [(0, X(0)), (5, X(-20)), (14, (-22, -8, 0)), (30, (-18, -10, 0))],
        "shin_br": [(0, X(0)), (5, X(-10)), (14, X(-6)), (30, X(-8))],
        "leg_bl": [(0, X(0)), (5, X(-10)), (14, (-2, 14, 0)), (20, (-4, -10, 0)), (30, (-4, -10, 0))],
        "shin_bl": [(0, X(0)), (5, X(-30)), (14, X(-22)), (30, X(-24))],
    })
