"""Виверна: wyvern.glb. Тело смоделировано в полёте: опорная точка под брюхом, лапы поджаты."""

import math

from beastkit import *  # noqa: F401,F403

HIDE = "#544c6e"
HIDE_DARK = "#2e2940"
BELLY = "#aab45e"
WING = "#8c4f7c"
WING_EDGE = "#3b2140"
WING_UNDER = "#b07a9c"
HORN = "#e3dcc4"
EYE = "#ff6a14"
VENOM = "#8dff2a"

# правое крыло
S = (0.32, 0.5, 0.98)
EL = (1.15, 0.28, 1.12)
W = (1.95, 0.95, 1.18)
F1 = (3.0, 0.3, 1.08)
F2 = (2.72, -0.52, 1.0)
F3 = (2.08, -0.98, 0.95)
TE = (1.28, -0.98, 0.9)
HP = (0.3, -0.72, 0.78)


def build(show):
    reset()
    R = Rig("wyvern")
    eye_mat = glow("wyvern_eye", EYE, 5.0)
    venom_mat = glow("wyvern_venom", VENOM, 4.0)

    def mx(p, sx):
        return Vector((p[0] * sx, p[1], p[2]))

    # ----- кости -----
    R.bone("root", (0, 0, 0), (0, 0, 0.25))
    R.bone("body", (0, 0.0, 0.68), (0, 0.6, 0.7), "root")
    R.bone("neck1", (0, 0.9, 0.8), (0, 1.22, 1.02), "body")
    R.bone("neck2", (0, 1.22, 1.02), (0, 1.57, 1.25), "neck1")
    R.bone("head", (0, 1.57, 1.25), (0, 2.05, 1.2), "neck2")
    R.bone("jaw", (0, 1.67, 1.2), (0, 2.01, 1.1), "head")
    R.bone("tail1", (0, -0.95, 0.66), (0, -1.4, 0.63), "body")
    R.bone("tail2", (0, -1.4, 0.63), (0, -1.72, 0.61), "tail1")
    R.bone("tail3", (0, -1.72, 0.61), (0, -2.05, 0.64), "tail2")
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        R.bone("wing_a" + s, mx(S, sx), mx(EL, sx), "body")
        R.bone("wing_b" + s, mx(EL, sx), mx(W, sx), "wing_a" + s)
        R.bone("wing_c" + s, mx(W, sx), mx(F1, sx), "wing_b" + s)
        R.bone("leg_" + s, (sx * 0.26, -0.45, 0.55), (sx * 0.36, -0.15, 0.3), "body")
        R.bone("shin_" + s, (sx * 0.36, -0.15, 0.3), (sx * 0.36, -0.5, 0.14), "leg_" + s)

    # ----- туловище, шея, хвост: одна гладкая труба -----
    spine = [(0, 1.85, 1.24), (0, 1.6, 1.26), (0, 1.38, 1.17), (0, 1.17, 1.0), (0, 0.95, 0.8), (0, 0.6, 0.72), (0, 0.15, 0.68), (0, -0.35, 0.66),
             (0, -0.8, 0.66), (0, -1.1, 0.65), (0, -1.4, 0.63), (0, -1.72, 0.61), (0, -2.02, 0.64)]
    radii = [0.11, 0.14, 0.14, 0.165, 0.25, 0.37, 0.42, 0.36, 0.25, 0.18, 0.135, 0.09, 0.05]
    trunk = tube(spine, radii, seg=16, n=36, aspect=0.95)
    countershade(trunk, HIDE_DARK, HIDE, BELLY, lo=-0.55, hi=0.7)

    def trunk_w(co):
        y = co.y
        if y > 1.3:
            k = smoothstep(1.45, 1.66, y)
            return {"head": k, "neck2": 1.0 - k}
        if y > 0.8:
            k = smoothstep(1.08, 1.28, y)
            b = 1.0 - smoothstep(0.82, 1.0, y)
            return {"neck2": k, "neck1": (1.0 - k) * (1.0 - b), "body": (1.0 - k) * b}
        if y > -1.2:
            k = smoothstep(-0.85, -1.1, y)
            return {"tail1": k, "body": 1.0 - k}
        k2 = smoothstep(-1.3, -1.5, y)
        k3 = smoothstep(-1.62, -1.82, y)
        return {"tail1": 1.0 - k2, "tail2": k2 * (1.0 - k3), "tail3": k3}

    skin(R, trunk, trunk_w)
    # плечевой горб
    hump = sphere(1.0, at=(0, 0.45, 0.9), scale=(0.36, 0.42, 0.26), seg=14, col=HIDE_DARK)
    countershade(hump, HIDE_DARK, HIDE, HIDE)
    R.add(hump, "body")

    # гребень по хребту
    crest = [(1.45, 1.35, 0.13, "neck2"), (1.3, 1.25, 0.15, "neck2"), (1.15, 1.13, 0.16, "neck1"), (1.0, 1.0, 0.17, "neck1"),
             (0.72, 1.12, 0.2, "body"), (0.42, 1.15, 0.22, "body"), (0.1, 1.09, 0.22, "body"), (-0.22, 1.03, 0.2, "body"), (-0.54, 0.96, 0.18, "body"),
             (-0.85, 0.88, 0.16, "body"), (-1.12, 0.81, 0.14, "tail1"), (-1.35, 0.76, 0.13, "tail1"), (-1.58, 0.72, 0.11, "tail2"), (-1.8, 0.69, 0.1, "tail3")]
    for y, z, h, bone in crest:
        R.add(spike((0, y, z - 0.05), (0, y - h * 0.75, z + h), h * 0.32, col=HIDE_DARK, seg=6, flat=0.5), bone)
    # жало на хвосте — видно сверху
    barb = lathe([(0.03, 0.0), (0.17, 0.1), (0.1, 0.24), (0.0, 0.48)], col=HORN, seg=8, smooth=180, scale=(1.0, 0.4, 1.0))
    aim(barb, (0, -1.97, 0.64), (0, -2.5, 0.7))
    R.add(barb, "tail3")
    for sx in (1.0, -1.0):
        R.add(spike((sx * 0.04, -1.96, 0.64), (sx * 0.25, -1.86, 0.66), 0.035, col=HORN, seg=5), "tail3")

    # ----- голова (строится на 0.15 м впереди, потом сдвигается назад) -----
    head_from = len(R._parts)
    skull = sphere(1.0, at=(0, 1.84, 1.28), scale=(0.175, 0.23, 0.15), seg=16, col=HIDE)
    countershade(skull, HIDE_DARK, HIDE, BELLY, lo=-0.7, hi=0.7)
    snout = tube([(0, 1.92, 1.265), (0, 2.12, 1.235), (0, 2.27, 1.21)], [0.125, 0.105, 0.075], seg=12, n=5, aspect=1.12)
    countershade(snout, HIDE_DARK, HIDE, BELLY, lo=-0.7, hi=0.7)
    R.add([skull, snout], "head")
    R.add(sphere(1.0, at=(0, 2.06, 1.185), col="#5a1f33", seg=8, scale=(0.085, 0.2, 0.03)), "head")
    for sx in (1.0, -1.0):
        R.add(sphere(0.045, at=(sx * 0.125, 1.93, 1.335), col=EYE, seg=8, mat=eye_mat, scale=(0.7, 1.1, 0.8)), "head")
        R.add(limb((sx * 0.04, 2.02, 1.35), (sx * 0.17, 1.84, 1.41), 0.03, 0.045, col=HIDE_DARK, seg=8), "head")
        R.add(sphere(0.028, at=(sx * 0.045, 2.3, 1.255), col=HIDE_DARK, seg=6), "head")
        # рога
        R.add(tube([(sx * 0.09, 1.76, 1.37), (sx * 0.17, 1.52, 1.52), (sx * 0.2, 1.24, 1.56)], [0.058, 0.042, 0.006], seg=8, n=6, col=HORN, cap1=False), "head")
        R.add(spike((sx * 0.15, 1.78, 1.24), (sx * 0.3, 1.6, 1.22), 0.04, col=HORN, seg=6), "head")
        R.add(spike((sx * 0.14, 1.84, 1.19), (sx * 0.25, 1.72, 1.12), 0.03, col=HORN, seg=6), "head")
        # зубы
        R.add(spike((sx * 0.055, 2.25, 1.17), (sx * 0.055, 2.265, 1.07), 0.022, col=P.white, seg=6), "head")
        for k in range(4):
            R.add(spike((sx * (0.085 + 0.006 * k), 2.17 - k * 0.07, 1.17), (sx * (0.09 + 0.006 * k), 2.17 - k * 0.07, 1.115), 0.016, col=P.white, seg=5), "head")
    jaw = tube([(0, 1.84, 1.17), (0, 2.05, 1.115), (0, 2.2, 1.085)], [0.075, 0.062, 0.045], seg=10, n=4, aspect=1.35, col=BELLY)
    R.add(jaw, "jaw")
    R.add(sphere(1.0, at=(0, 2.0, 1.155), col=VENOM, seg=8, scale=(0.05, 0.13, 0.022), mat=venom_mat), "jaw")
    for sx in (1.0, -1.0):
        R.add(spike((sx * 0.05, 2.17, 1.105), (sx * 0.055, 2.18, 1.19), 0.018, col=P.white, seg=6), "jaw")
        for k in range(3):
            R.add(spike((sx * 0.075, 2.1 - k * 0.075, 1.125 + k * 0.012), (sx * 0.08, 2.1 - k * 0.075, 1.17 + k * 0.012), 0.014, col=P.white, seg=5), "jaw")

    for part in R._parts[head_from:]:
        move(part, at=(0, -0.15, 0))

    # ----- лапы -----
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        x = sx * 0.36
        hip = sphere(1.0, at=(sx * 0.28, -0.42, 0.55), scale=(0.17, 0.26, 0.24), seg=12, col=HIDE)
        countershade(hip, HIDE_DARK, HIDE, HIDE)
        thigh = tube([(sx * 0.28, -0.42, 0.52), (x, -0.15, 0.3)], [0.16, 0.095], seg=10, col=HIDE, up=(0, 1, 0), aspect=0.8, cap1=False)
        R.add([hip, thigh], "leg_" + s)
        knee = sphere(0.105, at=(x, -0.15, 0.3), seg=10, col=HIDE)
        shin = tube([(x, -0.15, 0.3), (x, -0.5, 0.15)], [0.09, 0.06], seg=10, col=HIDE, cap0=False)
        R.add([knee, shin], "shin_" + s)
        for dx in (-0.09, 0.0, 0.09):
            toe = tube([(x, -0.5, 0.15), (x + dx, -0.36, 0.1), (x + dx * 1.3, -0.26, 0.075)], [0.05, 0.04, 0.03], seg=6, n=4, col=HIDE_DARK)
            claw = spike((x + dx * 1.3, -0.27, 0.075), (x + dx * 1.4, -0.14, 0.005), 0.03, col=HORN, seg=5)
            R.add([toe, claw], "shin_" + s)
        R.add(spike((x, -0.5, 0.14), (x, -0.66, 0.04), 0.035, col=HORN, seg=5), "shin_" + s)

    # ----- крылья -----
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        a, b, c = "wing_a" + s, "wing_b" + s, "wing_c" + s
        ribs = [
            (mx(S, sx), mx(HP, sx), {"body": 1.0}, {"body": 1.0}),
            (mx(EL, sx), mx(TE, sx), {a: 0.5, b: 0.5}, {a: 1.0}),
            (mx(W, sx), mx(F3, sx), {b: 0.5, c: 0.5}, {b: 0.5, c: 0.5}),
            (mx(W, sx), mx(F2, sx), {c: 1.0}, {c: 1.0}),
            (mx(W, sx), mx(F1, sx), {c: 1.0}, {c: 1.0}),
        ]
        membrane(R, ribs, [(0, 1, a), (1, 2, b), (2, 3, c), (3, 4, c)], WING, WING_EDGE, WING_UNDER, lead_col=HIDE, nsub=5, nv=5)
        # кости крыла
        R.add(sphere(0.16, at=mx(S, sx) - Vector((sx * 0.06, 0, 0.03)), col=HIDE, seg=10), "body")
        R.add(tube([mx(S, sx), mx(EL, sx)], [0.11, 0.075], seg=8, col=HIDE), a)
        R.add(tube([mx(EL, sx), mx(W, sx)], [0.075, 0.055], seg=8, col=HIDE), b)
        R.add(sphere(0.085, at=mx(EL, sx), col=HIDE_DARK, seg=8), b)
        R.add(sphere(0.07, at=mx(W, sx), col=HIDE_DARK, seg=8), c)
        R.add(spike(mx(W, sx), mx(W, sx) + Vector((sx * 0.1, 0.26, 0.04)), 0.04, col=HORN, seg=6), c)
        up = Vector((0, 0, 0.012))
        R.add(tube([mx(W, sx) + up, mx(F1, sx) + up], [0.05, 0.012], seg=6, col=HIDE), c)
        R.add(tube([mx(W, sx) + up, mx(F2, sx) + up], [0.04, 0.01], seg=6, col=HIDE), c)
        f3 = tube([mx(W, sx) + up, mx(F3, sx) + up], [0.04, 0.01], seg=6, col=HIDE)
        skin(R, f3, lambda co, b=b, c=c: {b: 0.5, c: 0.5})
        e0, e1 = mx(EL, sx), mx(TE, sx)
        spar = tube([e0 + up, e0.lerp(e1, 0.5) + up, e1 + up], [0.04, 0.025, 0.008], seg=6, col=HIDE)

        def spar_w(co, e0=e0, e1=e1, a=a, b=b):
            v = min(max((co - e0).dot(e1 - e0) / (e1 - e0).length_squared, 0.0), 1.0)
            return {a: 0.5 + 0.5 * v, b: 0.5 - 0.5 * v}

        skin(R, spar, spar_w)

    R.build()
    anims(R)
    size(R)
    check(R, "idle", (0, 15))
    check(R, "walk", (0, 5, 10, 15))
    check(R, "attack", (8, 12))
    check(R, "death", (40,))
    if show:
        shots(R, [
            ("front", dict(yaw=30, pitch=20, action="walk", frame=5)),
            ("side", dict(yaw=90, pitch=6, action="walk", frame=5)),
            ("back", dict(yaw=205, pitch=30, action="walk", frame=5)),
            ("walk_down", dict(yaw=40, pitch=24, action="walk", frame=11)),
            ("walk_up", dict(yaw=40, pitch=24, action="walk", frame=19)),
            ("idle", dict(yaw=60, pitch=12, action="idle", frame=6)),
            ("attack_back", dict(yaw=70, pitch=10, action="attack", frame=8)),
            ("attack_hit", dict(yaw=70, pitch=10, action="attack", frame=12)),
            ("death", dict(yaw=35, pitch=35, action="death", frame=40)),
            ("top", dict(yaw=20, pitch=55, zoom=0.5, action="walk", frame=5)),
        ])
    return export("wyvern", R.ob)


def anims(R):
    X = lambda v: (v, 0.0, 0.0)  # noqa: E731

    def wing(sx, flap, sweep=0.0, twist=0.0):
        """flap > 0 — крыло вверх; sweep > 0 — концом назад; twist > 0 — передней кромкой вниз."""
        return E(RZ(-sx * sweep), RY(-sx * flap), RX(-twist))

    def flap_keys(keys, n, amp, mean, fold, twist=0.0, cycles=1):
        """Взмах: предплечье и кисть запаздывают, на подъёме крыло подгибается."""
        for sx, s in ((1.0, "r"), (-1.0, "l")):
            def fa(t, sx=sx):
                t *= cycles
                return wing(sx, mean + amp * wave(t), 4.0 * wave(t, phase=0.25), twist * wave(t, phase=0.25))

            def fb(t, sx=sx):
                t *= cycles
                rising = max(0.0, wave(t, phase=0.12))  # идёт вверх
                return wing(sx, -6.0 + amp * 0.62 * wave(t, phase=-0.14) - fold * rising, fold * 0.6 * rising)

            def fc(t, sx=sx):
                t *= cycles
                rising = max(0.0, wave(t, phase=0.04))
                return wing(sx, -4.0 + amp * 0.7 * wave(t, phase=-0.26) - fold * rising, fold * 0.9 * rising)

            keys["wing_a" + s] = sample(n, fa)
            keys["wing_b" + s] = sample(n, fb)
            keys["wing_c" + s] = sample(n, fc)
        return keys

    # ----- idle: зависание -----
    n = 30
    keys = {
        "body": sample(n, lambda t: X(17 + 2.5 * wave(t, phase=0.3))),
        "body.loc": sample(n, lambda t: (0, 0, 0.14 * wave(t, phase=-0.52))),
        "neck1": sample(n, lambda t: X(-9 + 2 * wave(t, phase=0.4))),
        "neck2": sample(n, lambda t: (-7 + 2 * wave(t, phase=0.3), 0, 5 * wave(t, phase=0.1))),
        "head": sample(n, lambda t: (-6 + 2 * wave(t, phase=0.2), 0, 6 * wave(t))),
        "jaw": sample(n, lambda t: X(-6 - 4 * wave(t, phase=0.3))),
        "tail1": sample(n, lambda t: (14 + 5 * wave(t, phase=-0.1), 0, 6 * wave(t, phase=0.0))),
        "tail2": sample(n, lambda t: (12 + 6 * wave(t, phase=-0.25), 0, 9 * wave(t, phase=-0.15))),
        "tail3": sample(n, lambda t: (10 + 7 * wave(t, phase=-0.4), 0, 12 * wave(t, phase=-0.3))),
    }
    for s in ("r", "l"):
        keys["leg_" + s] = sample(n, lambda t: X(-30 + 4 * wave(t, phase=-0.3)))
        keys["shin_" + s] = sample(n, lambda t: X(24 + 5 * wave(t, phase=-0.45)))
    R.action("idle", n, flap_keys(keys, n, 36.0, 6.0, 22.0, twist=10.0))

    # ----- полёт вперёд -----
    n = 20
    keys = {
        "body": sample(n, lambda t: X(2.0 * wave(t, phase=0.3))),
        "body.loc": sample(n, lambda t: (0, 0, 0.11 * wave(t, phase=-0.52))),
        "neck1": sample(n, lambda t: X(-3 + 2.5 * wave(t, phase=0.45))),
        "neck2": sample(n, lambda t: X(-2 + 2.5 * wave(t, phase=0.35))),
        "head": sample(n, lambda t: X(2 * wave(t, phase=0.25))),
        "jaw": sample(n, lambda t: X(-4)),
        "tail1": sample(n, lambda t: X(4 * wave(t, phase=-0.05))),
        "tail2": sample(n, lambda t: X(6 * wave(t, phase=-0.22))),
        "tail3": sample(n, lambda t: X(8 * wave(t, phase=-0.4))),
    }
    for s in ("r", "l"):
        keys["leg_" + s] = sample(n, lambda t: X(8 + 3 * wave(t, phase=-0.3)))
        keys["shin_" + s] = sample(n, lambda t: X(-6 + 4 * wave(t, phase=-0.45)))
    R.action("walk", n, flap_keys(keys, n, 30.0, 8.0, 18.0, twist=6.0))

    # ----- атака: шея назад, бросок вперёд с раскрытой пастью, плевок на 12-м кадре -----
    n = 24
    keys = {
        "body": [(0, X(2)), (8, X(10)), (12, X(-7)), (15, X(-5)), (24, X(2))],
        "body.loc": [(0, (0, 0, 0)), (8, (0, -0.2, 0.1)), (12, (0, 0.3, -0.04)), (15, (0, 0.24, -0.02)), (24, (0, 0, 0))],
        "neck1": [(0, X(-3)), (8, X(30)), (12, X(-26)), (15, X(-20)), (24, X(-3))],
        "neck2": [(0, X(-2)), (8, X(26)), (12, X(-16)), (15, X(-12)), (24, X(-2))],
        "head": [(0, X(0)), (8, X(-46)), (12, X(26)), (15, X(20)), (24, X(0))],
        "jaw": [(0, X(-4)), (8, X(-10)), (11, X(-48)), (15, X(-44)), (19, X(-8)), (24, X(-4))],
        "tail1": [(0, X(0)), (8, X(12)), (12, X(-14)), (24, X(0))],
        "tail2": [(0, X(0)), (8, X(14)), (13, X(-16)), (24, X(0))],
        "tail3": [(0, X(0)), (8, X(16)), (14, X(-18)), (24, X(0))],
        "leg_r": [(0, X(8)), (8, X(-14)), (12, X(22)), (24, X(8))],
        "leg_l": [(0, X(8)), (8, X(-10)), (12, X(18)), (24, X(8))],
        "shin_r": [(0, X(-6)), (8, X(14)), (12, X(-16)), (24, X(-6))],
        "shin_l": [(0, X(-6)), (8, X(12)), (12, X(-12)), (24, X(-6))],
    }
    R.action("attack", n, flap_keys(keys, n, 30.0, 8.0, 18.0, twist=6.0))

    # ----- смерть: крылья складываются, тело переворачивается на спину -----
    def roll(r, p):
        return E(RX(p), RY(r))

    z0 = 1.24
    keys = {
        "root": [(0, roll(0, 0)), (6, roll(-12, 14)), (14, roll(80, 8)), (22, roll(172, -2)), (26, roll(184, 0)), (30, roll(180, -1)), (40, roll(180, -1))],
        "root.loc": [(0, (0, 0, 0)), (6, (0, -0.1, 0.25)), (14, (0.2, 0, 0.9)), (22, (0, 0, z0)), (26, (0, 0, z0 + 0.06)), (30, (0, 0, z0)), (40, (0, 0, z0))],
        "body": [(0, X(2)), (6, X(12)), (22, X(0)), (40, X(0))],
        "neck1": [(0, X(-3)), (6, X(28)), (22, (-24, 0, 18)), (30, (-28, 0, 22)), (40, (-28, 0, 22))],
        "neck2": [(0, X(-2)), (6, X(24)), (22, (-22, 0, 22)), (30, (-26, 0, 28)), (40, (-26, 0, 28))],
        "head": [(0, X(0)), (6, X(-30)), (22, (-6, 0, 20)), (30, (-10, 20, 26)), (40, (-10, 20, 26))],
        "jaw": [(0, X(-4)), (6, X(-46)), (22, X(-30)), (40, X(-26))],
        "tail1": [(0, X(0)), (6, X(18)), (22, (-10, 0, -14)), (30, (-14, 0, -18)), (40, (-14, 0, -18))],
        "tail2": [(0, X(0)), (6, X(16)), (22, (-8, 0, -20)), (30, (-10, 0, -26)), (40, (-10, 0, -26))],
        "tail3": [(0, X(0)), (6, X(14)), (22, (-4, 0, -24)), (30, (4, 0, -32)), (40, (4, 0, -32))],
        "leg_r": [(0, X(8)), (6, X(-30)), (22, X(30)), (40, X(26))],
        "leg_l": [(0, X(8)), (6, X(-20)), (22, X(14)), (40, X(12))],
        "shin_r": [(0, X(-6)), (6, X(30)), (22, X(-34)), (40, X(-30))],
        "shin_l": [(0, X(-6)), (6, X(20)), (22, X(-18)), (40, X(-16))],
    }
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        j = 1.0 if sx > 0 else 0.8
        keys["wing_a" + s] = [(0, wing(sx, 8)), (6, wing(sx, 48)), (14, wing(sx, 30, 30 * j)), (22, wing(sx, -4, 34 * j)), (26, wing(sx, 2, 36 * j)), (30, wing(sx, -4, 36 * j)), (40, wing(sx, -4, 36 * j))]
        keys["wing_b" + s] = [(0, wing(sx, -6)), (6, wing(sx, 10)), (14, wing(sx, -30, 40 * j)), (22, wing(sx, -8, 52 * j)), (26, wing(sx, 0, 54 * j)), (30, wing(sx, -8, 56 * j)), (40, wing(sx, -8, 56 * j))]
        keys["wing_c" + s] = [(0, wing(sx, -4)), (6, wing(sx, 16)), (14, wing(sx, -36, 50 * j)), (22, wing(sx, -10, 70 * j)), (26, wing(sx, 0, 72 * j)), (30, wing(sx, -10, 74 * j)), (40, wing(sx, -10, 74 * j))]
    R.action("death", 40, keys)
