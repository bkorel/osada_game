"""Нетопырь: bat.glb. Мелкий летун, смоделирован в полёте: опора под брюхом, лапы подобраны.

Размах около 1.6 м, тело около 0.5 м. Ухо около половины тела и разведено в стороны.
Крылья в покое чуть приподняты: нижняя точка взмаха остаётся над землёй.
"""

from beastkit import *  # noqa: F401,F403

FUR = "#4a4560"
DARK = "#262232"
BELLY = "#7d758e"
EAR = "#2e2940"
EAR_IN = "#b86a5c"
WING = "#c09068"
WING_EDGE = "#744838"
WING_UNDER = "#e4bc96"
CLAW = "#e4dcc4"
EYE = "#ff1414"
GUM = "#6e2434"

# правое крыло: передняя кромка чуть выше задней, кончик около x = 0.8
S = (0.10, 0.04, 0.50)
EL = (0.28, 0.00, 0.56)
W = (0.48, 0.10, 0.60)
F1 = (0.80, 0.20, 0.64)
F2 = (0.74, 0.02, 0.58)
F3 = (0.60, -0.10, 0.52)
F4 = (0.44, -0.20, 0.44)
ANK = (0.07, -0.14, 0.38)
HP = (0.045, -0.12, 0.43)
HIP = (0.05, -0.07, 0.44)
FOOT = (0.07, -0.19, 0.26)


def wing(sx, flap, sweep=0.0, twist=0.0):
    """flap > 0 — крыло вверх; sweep > 0 — концом назад; twist > 0 — передней кромкой вниз."""
    return E(RZ(-sx * sweep), RY(-sx * flap), RX(-twist))


def build(show):
    reset()
    R = Rig("bat")
    eye_mat = glow("bat_eye", EYE, 8.0)

    def mx(p, sx):
        return Vector((p[0] * sx, p[1], p[2]))

    # ----- кости -----
    R.bone("root", (0, 0, 0), (0, 0, 0.2))
    R.bone("body", (0, -0.06, 0.46), (0, 0.08, 0.50), "root")
    R.bone("neck", (0, 0.08, 0.52), (0, 0.16, 0.55), "body")
    R.bone("head", (0, 0.16, 0.55), (0, 0.30, 0.52), "neck")
    R.bone("jaw", (0, 0.20, 0.485), (0, 0.30, 0.465), "head")
    R.bone("tail", (0, -0.12, 0.44), (0, -0.24, 0.40), "body")
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        R.bone("wing_a" + s, mx(S, sx), mx(EL, sx), "body")
        R.bone("wing_b" + s, mx(EL, sx), mx(W, sx), "wing_a" + s)
        R.bone("wing_c" + s, mx(W, sx), mx(F1, sx), "wing_b" + s)
        R.bone("leg_" + s, mx(HIP, sx), mx(ANK, sx), "body")
        R.bone("foot_" + s, mx(ANK, sx), mx(FOOT, sx), "leg_" + s)

    # ----- туловище -----
    torso = tube(
        [(0, 0.08, 0.51), (0, -0.01, 0.48), (0, -0.09, 0.455), (0, -0.16, 0.44)],
        [0.072, 0.095, 0.082, 0.04], seg=14, n=8, aspect=1.05)
    countershade(torso, DARK, FUR, BELLY)
    R.add(torso, "body")
    neck = tube([(0, 0.06, 0.52), (0, 0.12, 0.545), (0, 0.17, 0.55)], [0.055, 0.044, 0.038], seg=12, n=4, aspect=0.95)
    countershade(neck, DARK, FUR, BELLY)
    R.add(neck, "neck")
    for x, y, z, ln, d, col in (
        (0.00, 0.00, 0.56, 0.032, (0.0, -0.25, 1.0), DARK),
        (0.00, -0.07, 0.535, 0.03, (0.0, -0.35, 1.0), DARK),
        (0.00, -0.13, 0.50, 0.028, (0.0, -0.55, 1.0), DARK),
        (0.055, -0.02, 0.52, 0.026, (0.8, -0.2, 0.7), FUR),
        (-0.055, -0.02, 0.52, 0.026, (-0.8, -0.2, 0.7), FUR),
        (0.05, -0.10, 0.49, 0.024, (0.7, -0.45, 0.65), FUR),
        (-0.05, -0.10, 0.49, 0.024, (-0.7, -0.45, 0.65), FUR),
        (0.00, 0.02, 0.42, 0.028, (0.0, 0.35, -0.9), BELLY),
    ):
        R.add(tuft((x, y, z), d, ln, 0.015, col, seg=5), "body")

    # ----- голова -----
    skull = sphere(1.0, at=(0, 0.19, 0.555), scale=(0.062, 0.078, 0.052), seg=14, col=FUR)
    countershade(skull, DARK, FUR, BELLY, hi=0.55)
    snout = tube([(0, 0.23, 0.535), (0, 0.30, 0.505)], [0.038, 0.02], seg=10, n=3, aspect=1.05)
    countershade(snout, DARK, FUR, BELLY, lo=-0.2)
    R.add([skull, snout], "head")
    R.add(sphere(0.011, at=(0, 0.312, 0.505), col=P.black, seg=8, scale=(1.15, 0.75, 0.8)), "head")
    R.add(sphere(1.0, at=(0, 0.25, 0.50), col=GUM, seg=8, scale=(0.028, 0.055, 0.014)), "head")
    for sx in (1.0, -1.0):
        R.add(sphere(0.016, at=(sx * 0.042, 0.21, 0.592), col=EYE, seg=8, mat=eye_mat, scale=(0.85, 1.05, 0.9)), "head")
        R.add(limb((sx * 0.012, 0.205, 0.608), (sx * 0.062, 0.175, 0.625), 0.01, 0.014, col=DARK, seg=6), "head")
        R.add(tuft((sx * 0.04, 0.16, 0.54), (sx * 0.6, -0.7, -0.35), 0.045, 0.014, FUR, seg=5), "head")
        R.add(spike((sx * 0.012, 0.285, 0.495), (sx * 0.014, 0.30, 0.458), 0.007, col=P.white, seg=5), "head")
        # ухо ~0.26 м, около половины тела; разведено вбок, чтобы сверху между ушами была голова
        base = Vector((sx * 0.055, 0.15, 0.58))
        tip = base + Vector((sx * 0.17, -0.03, 0.18))
        ear = lathe([(0.012, 0.0), (0.042, 0.04), (0.05, 0.09), (0.028, 0.18), (0.0, 0.26)], col=EAR, seg=10, smooth=180, scale=(1.0, 0.34, 1.0))
        aim(ear, base, tip, roll=sx * 58.0)
        R.add(ear, "head")
        inner = lathe([(0.008, 0.012), (0.026, 0.05), (0.03, 0.1), (0.012, 0.15), (0.0, 0.19)], col=EAR_IN, seg=8, smooth=180, scale=(1.0, 0.26, 1.0))
        aim(inner, base + Vector((sx * -0.008, 0.01, 0.008)), base + (tip - base) * 0.8 + Vector((sx * -0.012, 0.016, 0.0)), roll=sx * 58.0)
        R.add(inner, "head")

    jaw = tube([(0, 0.21, 0.488), (0, 0.27, 0.47), (0, 0.305, 0.46)], [0.026, 0.02, 0.012], seg=8, n=3, aspect=1.25, col=BELLY)
    R.add(jaw, "jaw")
    for sx in (1.0, -1.0):
        R.add(spike((sx * 0.01, 0.275, 0.468), (sx * 0.012, 0.29, 0.50), 0.006, col=P.white, seg=5), "jaw")

    tail = tube([(0, -0.12, 0.44), (0, -0.20, 0.415), (0, -0.25, 0.40)], [0.028, 0.016, 0.008], seg=8, n=4, col=FUR)
    countershade(tail, DARK, FUR, BELLY)
    R.add(tail, "tail")
    R.add(tuft((0, -0.22, 0.41), (0, -0.8, 0.35), 0.045, 0.012, DARK, seg=5), "tail")

    # ----- лапы -----
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        hip = sphere(0.034, at=mx(HIP, sx), seg=8, col=FUR)
        thigh = tube([mx(HIP, sx), mx(ANK, sx)], [0.028, 0.02], seg=8, col=FUR, cap0=False)
        countershade(thigh, DARK, FUR, FUR)
        R.add([hip, thigh], "leg_" + s)
        knee = sphere(0.02, at=mx(ANK, sx), seg=8, col=DARK)
        shin = tube([mx(ANK, sx), mx(FOOT, sx)], [0.018, 0.014], seg=8, col=FUR, cap0=False)
        R.add([knee, shin], "foot_" + s)
        R.add(sphere(0.016, at=mx(FOOT, sx), seg=8, col=DARK, scale=(1.15, 1.35, 0.75)), "foot_" + s)
        for dx, dy in ((0.01, -0.008), (0.0, -0.012), (-0.01, -0.008)):
            a0 = mx(FOOT, sx)
            R.add(spike(a0, a0 + Vector((sx * dx, dy - 0.012, -0.018)), 0.005, col=CLAW, seg=5), "foot_" + s)

    # ----- крылья -----
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        a, b, c = "wing_a" + s, "wing_b" + s, "wing_c" + s
        leg = "leg_" + s
        ribs = [
            (mx(S, sx), mx(HP, sx), {"body": 1.0}, {"body": 1.0}),
            (mx(EL, sx), mx(ANK, sx), {a: 0.55, b: 0.45}, {leg: 1.0}),
            (mx(W, sx), mx(F4, sx), {b: 0.4, c: 0.6}, {c: 1.0}),
            (mx(W, sx), mx(F3, sx), {c: 1.0}, {c: 1.0}),
            (mx(W, sx), mx(F2, sx), {c: 1.0}, {c: 1.0}),
            (mx(W, sx), mx(F1, sx), {c: 1.0}, {c: 1.0}),
        ]
        membrane(R, ribs, [(0, 1, a), (1, 2, b), (2, 3, c), (3, 4, c), (4, 5, c)], WING, WING_EDGE, WING_UNDER, lead_col=DARK, nsub=5, nv=4, scallop=0.16, billow=0.016, thick=0.006)
        shoulder = sphere(0.042, at=mx(S, sx) - Vector((sx * 0.02, 0.0, 0.0)), col=FUR, seg=10)
        countershade(shoulder, DARK, FUR, FUR)
        R.add(shoulder, "body")
        upper = tube([mx(S, sx), mx(EL, sx)], [0.03, 0.022], seg=8, col=FUR)
        countershade(upper, DARK, FUR, BELLY)
        R.add(upper, a)
        fore = tube([mx(EL, sx), mx(W, sx)], [0.02, 0.014], seg=8, col=FUR)
        countershade(fore, DARK, FUR, BELLY)
        R.add(fore, b)
        R.add(sphere(0.024, at=mx(EL, sx), col=DARK, seg=8), b)
        R.add(sphere(0.02, at=mx(W, sx), col=DARK, seg=8), c)
        R.add(spike(mx(W, sx), mx(W, sx) + Vector((sx * 0.015, 0.045, 0.03)), 0.009, col=CLAW, seg=5), c)
        up = Vector((0, 0, 0.007))
        for tip, r0 in ((F1, 0.012), (F2, 0.01), (F3, 0.009), (F4, 0.008)):
            finger = tube([mx(W, sx) + up, mx(tip, sx) + up], [r0, 0.003], seg=6, col=DARK)
            R.add(finger, c)

    R.build()
    anims(R)
    size(R)
    check(R, "idle", (0, 8, 15, 22, 30))
    check(R, "walk", (0, 4, 8, 12, 16))
    check(R, "attack", (0, 3, 6, 10, 14))
    check(R, "death", (0, 8, 16, 24, 30))
    if show:
        shots(R, [
            ("front", dict(yaw=28, pitch=18, action="idle", frame=0)),
            ("side", dict(yaw=90, pitch=8, action="idle", frame=0)),
            ("top", dict(yaw=18, pitch=70, zoom=0.62, action="idle", frame=0)),
            ("idle_up", dict(yaw=42, pitch=26, action="idle", frame=8)),
            ("idle_down", dict(yaw=42, pitch=26, action="idle", frame=22)),
            ("walk_side", dict(yaw=88, pitch=10, action="walk", frame=0)),
            ("walk_up", dict(yaw=40, pitch=28, action="walk", frame=4)),
            ("walk_down", dict(yaw=40, pitch=28, action="walk", frame=12)),
            ("attack_wind", dict(yaw=62, pitch=14, action="attack", frame=3)),
            ("attack_hit", dict(yaw=62, pitch=14, action="attack", frame=6)),
            ("death_mid", dict(yaw=48, pitch=22, action="death", frame=16)),
            ("death", dict(yaw=40, pitch=28, action="death", frame=30)),
        ])
    return export("bat", R.ob)


def flap_keys(keys, n, amp, mean, fold, twist=0.0):
    """Взмах: кисть запаздывает, на подъёме крыло подгибается. Кадры 0 и n совпадают."""
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        def fa(t, sx=sx):
            return wing(sx, mean + amp * wave(t), 5.0 * wave(t, phase=0.25), twist * wave(t, phase=0.25))

        def fb(t, sx=sx):
            rising = max(0.0, wave(t, phase=0.12))
            return wing(sx, -4.0 + amp * 0.75 * wave(t, phase=-0.1) - fold * 0.4 * rising, fold * 0.22 * rising)

        def fc(t, sx=sx):
            rising = max(0.0, wave(t, phase=0.05))
            return wing(sx, -3.0 + amp * 0.82 * wave(t, phase=-0.16) - fold * 0.35 * rising, fold * 0.28 * rising)

        keys["wing_a" + s] = sample(n, fa)
        keys["wing_b" + s] = sample(n, fb)
        keys["wing_c" + s] = sample(n, fc)
    return keys


def _body_keys(n, pitch, bob):
    keys = {
        "body": sample(n, lambda t: (pitch + 3.0 * wave(t, phase=0.32), 0.0, 0.0)),
        "body.loc": sample(n, lambda t: (0, 0, bob * wave(t, phase=-0.52))),
        "neck": sample(n, lambda t: (-4 + 2.0 * wave(t, phase=0.4), 0, 4 * wave(t, phase=0.15))),
        "head": sample(n, lambda t: (-3 + 2.0 * wave(t, phase=0.22), 0, 6 * wave(t, phase=0.05))),
        "jaw": sample(n, lambda t: (-7 - 1.5 * wave(t, phase=0.3), 0, 0)),
        "tail": sample(n, lambda t: (5 * wave(t, phase=-0.18), 0, 9 * wave(t, phase=-0.12))),
    }
    for s in ("r", "l"):
        keys["leg_" + s] = sample(n, lambda t: (5 * wave(t, phase=-0.28), 0, 0))
        keys["foot_" + s] = sample(n, lambda t: (-10 + 5 * wave(t, phase=-0.42), 0, 0))
    return keys


def anims(R):
    X = lambda v: (v, 0.0, 0.0)  # noqa: E731

    # зависание: один взмах в секунду, тело почти горизонтально
    n = 30
    R.action("idle", n, flap_keys(_body_keys(n, 6.0, 0.04), n, 32.0, 2.0, 12.0, twist=6.0))

    # полёт: взмах чаще и корпус наклонён вперёд. 16 кадров — 0.53 с против 1.0 с у idle
    n = 16
    keys = _body_keys(n, -18.0, 0.028)
    keys["neck"] = sample(n, lambda t: (10 + 2.0 * wave(t, phase=0.35), 0, 3 * wave(t, phase=0.1)))
    keys["head"] = sample(n, lambda t: (8 + 1.5 * wave(t, phase=0.2), 0, 4 * wave(t)))
    R.action("walk", n, flap_keys(keys, n, 28.0, -4.0, 10.0, twist=5.0))

    # бросок и укус. 14 кадров = 0.47 с, удар около 6-го — доля 0.45, как hit в Defs
    n = 14
    keys = {
        "body": [(0, X(6)), (3, X(16)), (6, X(-20)), (10, X(-6)), (14, X(6))],
        "body.loc": [(0, (0, 0, 0)), (3, (0, -0.04, 0.03)), (6, (0, 0.24, -0.03)), (10, (0, 0.08, 0.0)), (14, (0, 0, 0))],
        "neck": [(0, X(-4)), (3, X(18)), (6, X(-22)), (10, X(-8)), (14, X(-4))],
        "head": [(0, X(-3)), (3, X(-8)), (6, X(14)), (10, X(4)), (14, X(-3))],
        "jaw": [(0, X(-7)), (3, X(-42)), (6, X(-4)), (9, X(-10)), (14, X(-7))],
        "tail": [(0, X(0)), (3, X(10)), (6, X(-16)), (14, X(0))],
        "leg_r": [(0, X(0)), (3, X(10)), (6, X(-14)), (14, X(0))],
        "leg_l": [(0, X(0)), (3, X(8)), (6, X(-12)), (14, X(0))],
        "foot_r": [(0, X(-10)), (3, X(4)), (6, X(-18)), (14, X(-10))],
        "foot_l": [(0, X(-10)), (3, X(2)), (6, X(-16)), (14, X(-10))],
    }
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        keys["wing_a" + s] = [(0, wing(sx, 2, 4, 4)), (3, wing(sx, 28, 6, 4)), (6, wing(sx, -16, 2, 0)), (10, wing(sx, -4, 2, 2)), (14, wing(sx, 2, 4, 4))]
        keys["wing_b" + s] = [(0, wing(sx, -4)), (3, wing(sx, 10, 4)), (6, wing(sx, -12, 2)), (10, wing(sx, -6)), (14, wing(sx, -4))]
        keys["wing_c" + s] = [(0, wing(sx, -3)), (3, wing(sx, 12, 2)), (6, wing(sx, -14, 0)), (10, wing(sx, -5)), (14, wing(sx, -3))]
    R.action("attack", n, keys)

    # Крылья только обвисают: большой замах выворачивает перепонку.
    # Падение — крен на правый бок; подъём корня подгоняется по нижней точке.
    keys = {
        "root": [(0, (0, 0, 0)), (8, (6, -6, 0)), (16, (2, 18, 0)), (24, (0, 40, 0)), (30, (0, 52, 0))],
        "root.loc": [(0, (0, 0, 0)), (8, (0, 0, 0.02)), (16, (0.02, 0.0, -0.02)), (24, (0.04, 0, -0.06)), (30, (0.05, 0, -0.08))],
        "body": [(0, X(6)), (7, X(8)), (16, X(2)), (30, X(0))],
        "neck": [(0, X(-4)), (7, X(10)), (16, X(-6)), (30, X(4))],
        "head": [(0, X(-3)), (7, X(-12)), (16, X(6)), (30, X(10))],
        "jaw": [(0, X(-7)), (7, X(-32)), (16, X(-26)), (30, X(-22))],
        "tail": [(0, X(0)), (7, X(8)), (16, X(-4)), (30, X(4))],
        "leg_r": [(0, X(0)), (7, X(6)), (16, X(-8)), (30, X(-4))],
        "leg_l": [(0, X(0)), (7, X(4)), (16, X(2)), (30, X(4))],
        "foot_r": [(0, X(-6)), (7, X(2)), (16, X(-10)), (30, X(-8))],
        "foot_l": [(0, X(-6)), (7, X(0)), (16, X(-4)), (30, X(-6))],
    }
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        keys["wing_a" + s] = [(0, wing(sx, 2, 4)), (8, wing(sx, 12, 16)), (16, wing(sx, -8, 40)), (24, wing(sx, -14, 56)), (30, wing(sx, -16, 62))]
        keys["wing_b" + s] = [(0, wing(sx, -4)), (8, wing(sx, 2, 10)), (16, wing(sx, -18, 28)), (24, wing(sx, -24, 42)), (30, wing(sx, -26, 48))]
        keys["wing_c" + s] = [(0, wing(sx, -3)), (8, wing(sx, 4, 4)), (16, wing(sx, -10, 12)), (24, wing(sx, -12, 18)), (30, wing(sx, -14, 22))]
    R.action("death", 30, keys)
