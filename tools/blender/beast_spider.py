"""Гигантский паук: spider.glb. Вызывается из build_beasts.py."""

import math

from beastkit import *  # noqa: F401,F403

SHELL = "#2a2334"
SHELL_HI = "#43365a"
ABDOMEN = "#33283f"
BELLY = "#6b5f7a"
LEG = "#2c2537"
JOINT = "#7460a0"
MARK = "#f04a1c"
MARK_HI = "#ffb02e"
EYE = "#ff1414"
FANG = "#74ff14"

# правая сторона: точка крепления, угол в плане (от +X к +Y), вылет до стопы
LEGS = [
    ((0.2, 0.5, 0.7), 58.0, 1.45),
    ((0.29, 0.37, 0.7), 22.0, 1.32),
    ((0.3, 0.21, 0.7), -14.0, 1.3),
    ((0.25, 0.07, 0.7), -52.0, 1.5),
]


def leg_axes(i, sx):
    """Направление лапы наружу и ось подъёма (поворот вокруг неё на +угол поднимает стопу)."""
    phi = math.radians(LEGS[i][1])
    d = Vector((sx * math.cos(phi), math.sin(phi), 0.0))
    return d, d.cross(Vector((0, 0, 1)))


def build(show):
    reset()
    R = Rig("spider")
    eye_mat = glow("spider_eye", EYE, 8.0)
    fang_mat = glow("spider_fang", FANG, 3.0)

    R.bone("root", (0, 0, 0), (0, 0, 0.25))
    R.bone("body", (0, -0.05, 0.72), (0, 0.5, 0.72), "root")
    R.bone("abdomen", (0, -0.02, 0.76), (0, -0.9, 0.95), "body")
    R.bone("fangs", (0, 0.6, 0.68), (0, 0.72, 0.42), "body")

    # ----- головогрудь -----
    thorax = sphere(1.0, at=(0, 0.28, 0.72), scale=(0.34, 0.41, 0.2), seg=18, col=SHELL)
    countershade(thorax, SHELL_HI, SHELL, BELLY, hi=0.9)
    head = sphere(1.0, at=(0, 0.52, 0.75), scale=(0.23, 0.2, 0.165), seg=14, col=SHELL)
    countershade(head, SHELL_HI, SHELL, BELLY, hi=0.9)
    R.add([thorax, head], "body")
    # бороздки на панцире
    for sx in (1.0, -1.0):
        for k in range(3):
            a = math.radians(35 + k * 38)
            R.add(limb((sx * 0.06, 0.26, 0.915), (sx * (0.06 + 0.2 * math.sin(a)), 0.26 + 0.24 * math.cos(a), 0.86), 0.022, 0.012, col=SHELL_HI, seg=6), "body")
    # глаза
    eyes = [(0.075, 0.675, 0.83, 0.058), (0.17, 0.6, 0.845, 0.042), (0.055, 0.585, 0.9, 0.032), (0.135, 0.5, 0.895, 0.028)]
    for sx in (1.0, -1.0):
        for x, y, z, r in eyes:
            R.add(sphere(r, at=(sx * x, y, z), col=EYE, seg=8, mat=eye_mat), "body")
        # педипальпы
        R.add(tube([(sx * 0.15, 0.6, 0.69), (sx * 0.21, 0.82, 0.66), (sx * 0.17, 0.93, 0.5)], [0.05, 0.042, 0.03], seg=8, n=5, col=LEG), "body")
        R.add(sphere(0.045, at=(sx * 0.208, 0.82, 0.665), col=JOINT, seg=8), "body")
        # хелицеры с клыками
        R.add(tube([(sx * 0.085, 0.62, 0.69), (sx * 0.09, 0.73, 0.6), (sx * 0.085, 0.75, 0.48)], [0.075, 0.08, 0.055], seg=10, n=5, col=SHELL_HI), "fangs")
        R.add(tube([(sx * 0.085, 0.75, 0.47), (sx * 0.07, 0.775, 0.38), (sx * 0.03, 0.76, 0.3)], [0.034, 0.024, 0.004], seg=6, n=5, col=P.bone, cap1=False), "fangs")
        R.add(sphere(0.02, at=(sx * 0.032, 0.76, 0.305), col=FANG, seg=6, mat=fang_mat), "fangs")

    # ----- брюшко -----
    rad = (0.46, 0.53, 0.41)
    xf = dict(at=(0, -0.47, 0.9), rot=(-13, 0, 0))
    belly = sphere(1.0, scale=rad, seg=20, col=ABDOMEN)
    countershade(belly, ABDOMEN, ABDOMEN, BELLY, lo=-0.6)
    move(belly, **xf)
    R.add(belly, "abdomen")
    R.add(limb((0, -0.02, 0.74), (0, -0.14, 0.8), 0.13, 0.16, col=SHELL, seg=10), "body")
    hour = patch([(-0.21, 0.3), (0.21, 0.3), (0.05, 0.0), (0.21, -0.3), (-0.21, -0.3), (-0.05, 0.0)], rad, MARK, rings=3, sub=4)
    core = patch([(-0.09, 0.24), (0.09, 0.24), (0.0, 0.03)], rad, MARK_HI, centre=(0, 0.17), lift=0.02, rings=2, sub=2)
    core2 = patch([(-0.09, -0.24), (0.0, -0.03), (0.09, -0.24)], rad, MARK_HI, centre=(0, -0.17), lift=0.02, rings=2, sub=2)
    marks = [hour, core, core2]
    for sx in (1.0, -1.0):
        dot = [(sx * 0.33 + 0.06 * math.cos(a * math.tau / 8), -0.02 + 0.09 * math.sin(a * math.tau / 8)) for a in range(8)]
        marks.append(patch(dot, rad, MARK, centre=(sx * 0.33, -0.02), rings=1, sub=1))
        dot = [(sx * 0.27 + 0.045 * math.cos(a * math.tau / 8), -0.3 + 0.06 * math.sin(a * math.tau / 8)) for a in range(8)]
        marks.append(patch(dot, rad, MARK, centre=(sx * 0.27, -0.3), rings=1, sub=1))
    for m in marks:
        move(m, **xf)
    R.add(marks, "abdomen")
    # паутинные бородавки и щетина сзади
    R.add(spike((0, -0.93, 0.92), (0, -1.08, 0.9), 0.07, col=SHELL, seg=8), "abdomen")
    for k in range(7):
        a = math.radians(-75 + k * 25)
        base = Vector((0.4 * math.sin(a), -0.72, 1.0 + 0.3 * math.cos(a)))
        R.add(spike(base, base + Vector((0.5 * math.sin(a), -0.75, 0.5 * math.cos(a))).normalized() * 0.17, 0.03, col=SHELL, seg=5), "abdomen")

    # ----- лапы -----
    for i, (at, phi, reach) in enumerate(LEGS):
        for sx, s in ((1.0, "r"), (-1.0, "l")):
            d, _ = leg_axes(i, sx)
            A = Vector((sx * at[0], at[1], at[2]))
            K1 = A + d * (reach * 0.37) + Vector((0, 0, 0.52))
            K2 = A + d * (reach * 0.72) + Vector((0, 0, 0.2))
            F = Vector((A.x + d.x * reach, A.y + d.y * reach, 0.012))
            name = "leg%d%s" % (i + 1, s)
            R.bone(name + "_a", A, K1, "body")
            R.bone(name + "_b", K1, K2, name + "_a")
            R.bone(name + "_c", K2, F, name + "_b")
            hip = sphere(0.1, at=A - d * 0.02, col=SHELL_HI, seg=8)
            femur = tube([A, K1], [0.085, 0.064], seg=8, col=LEG, cap0=False)
            R.add([hip, femur], name + "_a")
            knee = sphere(0.082, at=K1, col=JOINT, seg=8)
            barb = spike(K1 + Vector((0, 0, 0.04)), K1 + Vector((0, 0, 0.2)) + d * 0.05, 0.03, col=LEG, seg=5)
            tibia = tube([K1, K2], [0.058, 0.048], seg=8, col=LEG, cap0=False)
            R.add([knee, barb, tibia], name + "_b")
            ankle = sphere(0.062, at=K2, col=JOINT, seg=8)
            tarsus = tube([K2, K2.lerp(F, 0.5) + d * 0.07, F], [0.044, 0.034, 0.008], seg=8, n=5, col=LEG, cap0=False, cap1=False)
            tint(tarsus, lambda co, n: mix(P.black, LEG, smoothstep(0.0, 0.5, co.z)))
            R.add([ankle, tarsus], name + "_c")

    R.build()
    anims(R)
    size(R)
    check(R, "walk", range(0, 20, 4))
    check(R, "attack", (8, 14))
    check(R, "death", (36,))
    if show:
        shots(R, [
            ("front", dict(yaw=30, pitch=18)),
            ("side", dict(yaw=90, pitch=8)),
            ("back", dict(yaw=205, pitch=28)),
            ("walk", dict(yaw=40, pitch=30, action="walk", frame=5)),
            ("attack_up", dict(yaw=60, pitch=14, action="attack", frame=9)),
            ("attack_hit", dict(yaw=60, pitch=14, action="attack", frame=14)),
            ("death", dict(yaw=35, pitch=32, action="death", frame=36)),
            ("top", dict(yaw=20, pitch=55, zoom=0.5)),
        ])
    return export("spider", R.ob)


def anims(R):
    names = [(i, sx, "leg%d%s" % (i + 1, s)) for i in range(4) for sx, s in ((1.0, "r"), (-1.0, "l"))]

    def pose(i, sx, yaw=0.0, lift=0.0, comp=0.0):
        """Бедро: подъём, мах вперёд (yaw), поправка наклона корпуса."""
        _, axis = leg_axes(i, sx)
        return E(RX(comp), RZ(sx * yaw), RA(axis, lift))

    def bend(i, sx, lift):
        _, axis = leg_axes(i, sx)
        return E(RA(axis, lift))

    # ----- idle -----
    keys = {
        "body.loc": sample(50, lambda t: (0, 0, 0.025 * wave(t)), step=5),
        "body": sample(50, lambda t: (1.5 * wave(t, phase=0.1), 0, 0), step=5),
        "abdomen": sample(50, lambda t: (3.0 * wave(t, phase=-0.15), 0, 2.0 * wave(t, mult=2)), step=5),
        "fangs": sample(50, lambda t: (6 + 7 * wave(t, mult=3), 0, 0), step=2),
    }
    for i, sx, name in names:
        ph = 0.0 if sx > 0 else 0.5
        if i == 0:
            keys[name + "_a"] = sample(50, lambda t, i=i, sx=sx, ph=ph: pose(i, sx, 4 * wave(t, phase=ph), 5 + 7 * max(0.0, wave(t, phase=ph))), step=5)
            keys[name + "_c"] = sample(50, lambda t, i=i, sx=sx, ph=ph: bend(i, sx, 8 * max(0.0, wave(t, phase=ph))), step=5)
        else:
            keys[name + "_a"] = sample(50, lambda t, i=i, sx=sx: pose(i, sx, 0, -1.6 * wave(t)), step=5)
    R.action("idle", 50, keys)

    # ----- ходьба: две четвёрки лап попеременно -----
    n = 20
    keys = {
        "body.loc": sample(n, lambda t: (0, 0, 0.02 * wave(t, mult=2, phase=0.1))),
        "body": sample(n, lambda t: (1.2 * wave(t, mult=2), 1.6 * wave(t), 2.2 * wave(t, phase=0.25))),
        "abdomen": sample(n, lambda t: (4.0 * wave(t, mult=2, phase=0.3), 0, -4.0 * wave(t, phase=0.25))),
        "fangs": sample(n, lambda t: (8 + 6 * wave(t, mult=2), 0, 0)),
    }
    swing = (13.0, 15.0, 15.0, 12.0)
    for i, sx, name in names:
        group_a = (i % 2 == 0) == (sx < 0)  # Л1, П2, Л3, П4
        ph = (0.0 if group_a else 0.5) + 0.03 * i

        def fem(t, i=i, sx=sx):
            up = max(0.0, math.cos(math.tau * t))
            return pose(i, sx, swing[i] * math.sin(math.tau * t), 15.0 * up ** 0.8)

        def tib(t, i=i, sx=sx):
            return bend(i, sx, 9.0 * max(0.0, math.cos(math.tau * t)))

        def tar(t, i=i, sx=sx):
            return bend(i, sx, 10.0 * max(0.0, math.cos(math.tau * (t + 0.08))))

        keys[name + "_a"] = sample(n, fem, phase=-ph)
        keys[name + "_b"] = sample(n, tib, phase=-ph)
        keys[name + "_c"] = sample(n, tar, phase=-ph)
    R.action("walk", n, keys)

    # ----- атака: встаёт на дыбы и бьёт передними лапами и клыками, удар на 14-м кадре -----
    up = 27.0
    keys = {
        "body": [(0, (0, 0, 0)), (8, (up, 0, 0)), (11, (up + 3, 0, 0)), (14, (-6, 0, 0)), (17, (-4, 0, 0)), (24, (0, 0, 0))],
        "body.loc": [(0, (0, 0, 0)), (8, (0, -0.14, 0.02)), (11, (0, -0.18, 0.03)), (14, (0, 0.32, -0.14)), (17, (0, 0.24, -0.09)), (24, (0, 0, 0))],
        "abdomen": [(0, (0, 0, 0)), (8, (-20, 0, 0)), (14, (10, 0, 0)), (24, (0, 0, 0))],
        "fangs": [(0, (6, 0, 0)), (8, (48, 0, 0)), (11, (52, 0, 0)), (14, (-22, 0, 0)), (17, (-10, 0, 0)), (24, (6, 0, 0))],
    }
    for i, sx, name in names:
        j = 1.0 if sx > 0 else 0.92  # лёгкая несимметричность
        if i == 0:
            a = [(0, pose(i, sx, 0, 5)), (8, pose(i, sx, 18, 50 * j)), (11, pose(i, sx, 22, 56 * j)), (14, pose(i, sx, 30, 2, 6)), (17, pose(i, sx, 24, 4, 4)), (24, pose(i, sx, 0, 5))]
            b = [(0, bend(i, sx, 0)), (8, bend(i, sx, 26)), (11, bend(i, sx, 30)), (14, bend(i, sx, 8)), (24, bend(i, sx, 0))]
            c = [(0, bend(i, sx, 0)), (8, bend(i, sx, 34)), (11, bend(i, sx, 40)), (14, bend(i, sx, 20)), (24, bend(i, sx, 0))]
        elif i == 1:
            a = [(0, pose(i, sx, 0, 0)), (8, pose(i, sx, 10, 30 * j)), (11, pose(i, sx, 12, 34 * j)), (14, pose(i, sx, 16, 3, 6)), (17, pose(i, sx, 10, 3, 4)), (24, pose(i, sx, 0, 0))]
            b = [(0, bend(i, sx, 0)), (8, bend(i, sx, 18)), (14, bend(i, sx, 4)), (24, bend(i, sx, 0))]
            c = [(0, bend(i, sx, 0)), (8, bend(i, sx, 22)), (14, bend(i, sx, 8)), (24, bend(i, sx, 0))]
        else:
            # задние лапы упираются: гасим наклон корпуса и чуть подсаживаемся
            k = 0.9 if i == 2 else 0.6
            a = [(0, pose(i, sx, 0, 0)), (8, pose(i, sx, -6, -3 * k, -up)), (11, pose(i, sx, -7, -3 * k, -up - 3)), (14, pose(i, sx, 12, 3, 6)), (17, pose(i, sx, 8, 2, 4)), (24, pose(i, sx, 0, 0))]
            b = [(0, bend(i, sx, 0)), (8, bend(i, sx, -6)), (14, bend(i, sx, 6)), (24, bend(i, sx, 0))]
            c = None
        keys[name + "_a"] = a
        keys[name + "_b"] = b
        if c:
            keys[name + "_c"] = c
    R.action("attack", 24, keys)

    # ----- смерть: подпрыгивает, переворачивается на спину, лапы скрючиваются -----
    def flip(roll, tilt):
        return E(RX(tilt), RY(roll))

    rest_z, rest_tilt = 1.09, -20.0
    keys = {
        "root": [(0, flip(0, 0)), (5, flip(-8, 6)), (10, flip(70, 0)), (14, flip(140, -8)), (18, flip(180, rest_tilt)), (21, flip(176, rest_tilt + 4)), (24, flip(180, rest_tilt)), (36, flip(180, rest_tilt))],
        "root.loc": [(0, (0, 0, 0)), (5, (0, 0, 0.12)), (10, (0.2, 0, 1.0)), (14, (0.1, 0, 1.5)), (18, (0, 0, rest_z)), (21, (0, 0, rest_z + 0.05)), (24, (0, 0, rest_z)), (36, (0, 0, rest_z))],
        "abdomen": [(0, (0, 0, 0)), (5, (-10, 0, 0)), (18, (8, 0, 0)), (24, (4, 0, 0)), (36, (4, 0, 0))],
        "fangs": [(0, (6, 0, 0)), (5, (50, 0, 0)), (18, (30, 0, 0)), (30, (-10, 0, 0)), (36, (-10, 0, 0))],
    }
    for i, sx, name in names:
        v = 1.0 + 0.1 * math.sin(i * 2.3 + sx)  # лапы скрючены чуть по-разному
        late = 2 if (i + (sx > 0)) % 2 else 0
        yaw = (-22.0, -8.0, 8.0, 24.0)[i]  # лапы сходятся к середине брюха
        keys[name + "_a"] = [(0, pose(i, sx, 0, 0)), (5, pose(i, sx, 0, 14)), (12, pose(i, sx, 0, -30)), (20 + late, pose(i, sx, yaw, -86 * v)), (26 + late, pose(i, sx, yaw, -72 * v)), (32, pose(i, sx, yaw, -80 * v)), (36, pose(i, sx, yaw, -80 * v))]
        keys[name + "_b"] = [(0, bend(i, sx, 0)), (5, bend(i, sx, 10)), (20 + late, bend(i, sx, 4)), (26 + late, bend(i, sx, 16)), (32, bend(i, sx, 10 * v)), (36, bend(i, sx, 10 * v))]
        keys[name + "_c"] = [(0, bend(i, sx, 0)), (5, bend(i, sx, 10)), (20 + late, bend(i, sx, -72 * v)), (26 + late, bend(i, sx, -50)), (32, bend(i, sx, -66 * v)), (36, bend(i, sx, -66 * v))]
    R.action("death", 36, keys)
