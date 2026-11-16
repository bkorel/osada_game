"""Дракон: dragon.glb. Четыре лапы и два крыла, в полёте лапы поджаты.

Ноль — под брюхом, на «земле»: игру поднимает модель так же, как виверну.
Размах около 9 м, длина с хвостом около 8 м. Огонь в сетку не входит.
Выдох — кадры attack 16..34, укус сидя — land.
"""

import math

from beastkit import *  # noqa: F401,F403

SCALE = "#8f2430"
SCALE_DARK = "#4c1218"
BELLY = "#f3d2b4"
WING = "#3c1016"
WING_EDGE = "#20080c"
WING_UNDER = "#641e2a"
HORN = "#eadcc4"
EYE = "#ff7a22"
THROAT = "#ff5410"

# правое крыло, кончик на x = 4.5 — размах 9 м
S = (0.62, 0.4, 1.48)
EL = (1.9, 0.62, 1.66)
W = (3.3, 0.28, 1.5)
F1 = (4.5, 0.78, 1.36)
F2 = (4.15, -0.2, 1.26)
F3 = (3.4, -1.05, 1.16)
TE = (1.75, -0.95, 1.18)
HP = (0.45, -0.75, 1.08)

# лапы в полётной поджатой позе: колени торчат вбок, стопы над землёй
LEGS = {
    "f": dict(hip=(0.48, 0.5, 1.05), knee=(0.78, 1.0, 0.58), ankle=(0.62, 0.5, 0.38), toe=(0.66, 0.82, 0.3)),
    "h": dict(hip=(0.52, -1.25, 1.0), knee=(0.86, -0.72, 0.5), ankle=(0.66, -1.35, 0.34), toe=(0.7, -1.08, 0.26)),
}


def mx(p, sx):
    return Vector((p[0] * sx, p[1], p[2]))


def wing(sx, flap, sweep=0.0, twist=0.0):
    """flap > 0 — крыло вверх; sweep > 0 — концом назад."""
    return E(RZ(-sx * sweep), RY(-sx * flap), RX(-twist))


def build(show):
    reset()
    R = Rig("dragon")
    eye_mat = glow("dragon_eye", EYE, 4.0)
    throat_mat = glow("dragon_throat", THROAT, 3.2)

    R.bone("root", (0, 0, 0), (0, 0, 0.3))
    R.bone("body", (0, -0.2, 1.12), (0, 0.7, 1.2), "root")
    R.bone("neck1", (0, 0.95, 1.28), (0, 1.45, 1.42), "body")
    R.bone("neck2", (0, 1.45, 1.42), (0, 1.95, 1.55), "neck1")
    R.bone("neck3", (0, 1.95, 1.55), (0, 2.4, 1.62), "neck2")
    R.bone("head", (0, 2.4, 1.62), (0, 2.95, 1.58), "neck3")
    R.bone("jaw", (0, 2.45, 1.5), (0, 2.9, 1.42), "head")
    R.bone("tail1", (0, -1.7, 1.05), (0, -2.5, 1.0), "body")
    R.bone("tail2", (0, -2.5, 1.0), (0, -3.4, 0.98), "tail1")
    R.bone("tail3", (0, -3.4, 0.98), (0, -4.4, 1.02), "tail2")
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        R.bone("wing_a" + s, mx(S, sx), mx(EL, sx), "body")
        R.bone("wing_b" + s, mx(EL, sx), mx(W, sx), "wing_a" + s)
        R.bone("wing_c" + s, mx(W, sx), mx(F1, sx), "wing_b" + s)
        for part, spec in LEGS.items():
            hip, knee, ankle, toe = (mx(spec[k], sx) for k in ("hip", "knee", "ankle", "toe"))
            tag = part + s
            R.bone("leg_" + tag, hip, knee, "body")
            R.bone("shin_" + tag, knee, ankle, "leg_" + tag)
            R.bone("foot_" + tag, ankle, toe, "shin_" + tag)

    spine = [
        (0, 2.7, 1.6), (0, 2.35, 1.62), (0, 2.0, 1.55), (0, 1.6, 1.42), (0, 1.2, 1.3),
        (0, 0.75, 1.18), (0, 0.15, 1.1), (0, -0.5, 1.08), (0, -1.15, 1.08),
        (0, -1.7, 1.05), (0, -2.35, 1.02), (0, -3.05, 0.99), (0, -3.7, 1.0), (0, -4.35, 1.04),
    ]
    radii = [0.16, 0.22, 0.2, 0.24, 0.32, 0.46, 0.55, 0.52, 0.4, 0.28, 0.2, 0.14, 0.09, 0.045]
    trunk = tube(spine, radii, seg=10, n=28, aspect=0.92)
    countershade(trunk, SCALE_DARK, SCALE, BELLY, lo=-0.45, hi=0.55)

    def trunk_w(co):
        y = co.y
        if y > 2.15:
            k = smoothstep(2.25, 2.5, y)
            return {"head": k, "neck3": 1.0 - k}
        if y > 1.7:
            k = smoothstep(1.85, 2.1, y)
            return {"neck3": k, "neck2": 1.0 - k}
        if y > 1.15:
            k = smoothstep(1.3, 1.6, y)
            return {"neck2": k, "neck1": 1.0 - k}
        if y > 0.55:
            k = smoothstep(0.7, 1.05, y)
            return {"neck1": k, "body": 1.0 - k}
        if y > -1.9:
            k = smoothstep(-1.55, -1.9, y)
            return {"tail1": k, "body": 1.0 - k}
        if y > -2.9:
            k = smoothstep(-2.4, -2.85, y)
            return {"tail2": k, "tail1": 1.0 - k}
        k = smoothstep(-3.3, -3.7, y)
        return {"tail3": k, "tail2": 1.0 - k}

    skin(R, trunk, trunk_w)

    # гребень — сверху дракон не путается с виверной
    for y, z, h, bone in (
        (1.9, 1.66, 0.18, "neck2"), (1.2, 1.5, 0.24, "neck1"),
        (0.55, 1.58, 0.32, "body"), (-0.15, 1.52, 0.28, "body"),
        (-0.9, 1.38, 0.22, "body"), (-1.7, 1.24, 0.18, "tail1"),
        (-2.7, 1.12, 0.14, "tail2"), (-3.6, 1.08, 0.11, "tail3"),
    ):
        R.add(spike((0, y, z - 0.04), (0, y - h * 0.55, z + h), h * 0.26, col=SCALE_DARK, seg=4, flat=0.45), bone)

    barb = lathe([(0.04, 0.0), (0.16, 0.12), (0.08, 0.32), (0.0, 0.62)], col=HORN, seg=6, smooth=180)
    aim(barb, (0, -4.3, 1.04), (0, -5.05, 1.12))
    R.add(barb, "tail3")

    # голова
    skull = sphere(1.0, at=(0, 2.55, 1.64), scale=(0.26, 0.32, 0.22), seg=10, col=SCALE)
    countershade(skull, SCALE_DARK, SCALE, BELLY, lo=-0.55, hi=0.6)
    snout = tube([(0, 2.7, 1.58), (0, 2.95, 1.52), (0, 3.15, 1.48)], [0.16, 0.12, 0.07], seg=8, n=4, aspect=1.15)
    countershade(snout, SCALE_DARK, SCALE, BELLY, lo=-0.55, hi=0.6)
    R.add([skull, snout], "head")
    for sx in (1.0, -1.0):
        R.add(sphere(0.055, at=(sx * 0.16, 2.62, 1.74), col=EYE, seg=6, mat=eye_mat, scale=(0.85, 1.15, 0.8)), "head")
        R.add(tube([(sx * 0.1, 2.45, 1.78), (sx * 0.22, 2.15, 1.98), (sx * 0.28, 1.85, 2.02)], [0.07, 0.05, 0.012], seg=6, n=4, col=HORN), "head")
        R.add(spike((sx * 0.12, 2.85, 1.5), (sx * 0.2, 2.95, 1.38), 0.035, col=HORN, seg=4), "head")
        for k in range(2):
            R.add(spike((sx * 0.05, 3.02 - k * 0.14, 1.46), (sx * 0.06, 3.04 - k * 0.14, 1.36), 0.02, col=P.white, seg=4), "head")
    # глотка светится, пока пасть закрыта её почти не видно
    R.add(sphere(1.0, at=(0, 2.7, 1.5), col=THROAT, seg=6, scale=(0.08, 0.16, 0.05), mat=throat_mat), "head")
    jaw = tube([(0, 2.55, 1.46), (0, 2.85, 1.4), (0, 3.08, 1.38)], [0.1, 0.08, 0.045], seg=8, n=4, aspect=1.3, col=BELLY)
    R.add(jaw, "jaw")
    R.add(sphere(1.0, at=(0, 2.75, 1.44), col=THROAT, seg=6, scale=(0.06, 0.14, 0.03), mat=throat_mat), "jaw")
    for sx in (1.0, -1.0):
        for k in range(2):
            R.add(spike((sx * 0.045, 2.92 - k * 0.14, 1.4), (sx * 0.05, 2.92 - k * 0.14, 1.5), 0.016, col=P.white, seg=4), "jaw")

    # четыре лапы
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        for part, spec in LEGS.items():
            hip, knee, ankle, toe = (mx(spec[k], sx) for k in ("hip", "knee", "ankle", "toe"))
            tag = part + s
            thigh = tube([hip, knee], [0.16, 0.11], seg=6, col=SCALE, aspect=0.85)
            countershade(thigh, SCALE_DARK, SCALE, SCALE)
            R.add(thigh, "leg_" + tag)
            R.add(sphere(0.12, at=hip, col=SCALE_DARK, seg=6), "leg_" + tag)
            shin = tube([knee, ankle], [0.11, 0.07], seg=6, col=SCALE)
            countershade(shin, SCALE_DARK, SCALE, SCALE)
            R.add([sphere(0.1, at=knee, col=SCALE_DARK, seg=6), shin], "shin_" + tag)
            R.add(sphere(0.08, at=ankle, col=SCALE, seg=6), "foot_" + tag)
            for dx in (-0.1, 0.0, 0.1):
                tip = toe + Vector((sx * dx, 0.12 if part == "f" else -0.1, -0.06))
                claw = spike(ankle.lerp(toe, 0.35), tip, 0.035, col=HORN, seg=4)
                R.add(claw, "foot_" + tag)

    # крылья
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        a, b, c = "wing_a" + s, "wing_b" + s, "wing_c" + s
        ribs = [
            (mx(S, sx), mx(HP, sx), {"body": 1.0}, {"body": 1.0}),
            (mx(EL, sx), mx(TE, sx), {a: 0.5, b: 0.5}, {a: 1.0}),
            (mx(W, sx), mx(F3, sx), {b: 0.45, c: 0.55}, {b: 0.35, c: 0.65}),
            (mx(W, sx), mx(F2, sx), {c: 1.0}, {c: 1.0}),
            (mx(W, sx), mx(F1, sx), {c: 1.0}, {c: 1.0}),
        ]
        membrane(R, ribs, [(0, 1, a), (1, 2, b), (2, 3, c), (3, 4, c)], WING, WING_EDGE, WING_UNDER, lead_col=SCALE_DARK, nsub=4, nv=3)
        R.add(sphere(0.2, at=mx(S, sx), col=SCALE_DARK, seg=6), "body")
        R.add(tube([mx(S, sx), mx(EL, sx)], [0.12, 0.08], seg=5, col=SCALE), a)
        R.add(tube([mx(EL, sx), mx(W, sx)], [0.08, 0.055], seg=5, col=SCALE), b)
        R.add(sphere(0.09, at=mx(EL, sx), col=SCALE_DARK, seg=6), b)
        R.add(sphere(0.08, at=mx(W, sx), col=SCALE_DARK, seg=6), c)
        R.add(spike(mx(W, sx), mx(W, sx) + Vector((sx * 0.16, 0.22, 0.08)), 0.045, col=HORN, seg=4), c)
        up = Vector((0, 0, 0.02))
        R.add(tube([mx(W, sx) + up, mx(F1, sx) + up], [0.045, 0.012], seg=5, col=SCALE_DARK), c)
        R.add(tube([mx(W, sx) + up, mx(F2, sx) + up], [0.035, 0.01], seg=5, col=SCALE_DARK), c)

    R.build()
    anims(R)
    size(R)
    check(R, "idle", (0, 9, 18))
    check(R, "walk", (0, 12, 24))
    check(R, "attack", (10, 16, 26, 34))
    check(R, "land", (0, 14, 30))
    check(R, "death", (24, 50))
    _parts(R, "land", 0, ("foot_", "body"))
    _parts(R, "land", 14, ("foot_", "body"))
    _parts(R, "attack", 16, ("head", "jaw"))
    _parts(R, "attack", 26, ("head", "jaw", "tail3"))
    _parts(R, "attack", 34, ("head", "jaw"))
    _parts(R, "death", 50, ("wing_", "body"))
    if show:
        shots(R, [
            ("front", dict(yaw=32, pitch=18, action="idle", frame=4)),
            ("side", dict(yaw=90, pitch=8, action="idle", frame=4)),
            ("top", dict(yaw=18, pitch=58, zoom=0.55, action="idle", frame=4)),
            ("attack", dict(yaw=55, pitch=18, action="attack", frame=26)),
            ("attack_open", dict(yaw=70, pitch=12, action="attack", frame=16)),
            ("land", dict(yaw=40, pitch=16, action="land", frame=0)),
            ("land_bite", dict(yaw=55, pitch=14, action="land", frame=14)),
            ("death", dict(yaw=35, pitch=28, action="death", frame=50)),
        ])
    print("DRAGON breath f16-f34 (jaw open), land bite f14, release-style frames are breath not a projectile")
    return export("dragon", R.ob)


def _parts(rig, action, frame, prefixes):
    cos = posed(rig, action, frame)
    names = [g.name for g in rig.mesh.vertex_groups]
    low = {}
    for v, c in zip(rig.mesh.data.vertices, cos):
        g = names[max(v.groups, key=lambda x: x.weight).group]
        if g.startswith(prefixes):
            low[g] = min(low.get(g, 1e9), c.z)
    print("PART %s f%02d  %s" % (action, frame, " ".join("%s %.2f" % kv for kv in sorted(low.items()))))


def flap_keys(keys, n, amp, mean, fold, twist=0.0):
    """Взмах без глубокого опускания: размах 9 м, плечо на 1.5 м, кончик не должен уходить под ноль."""
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        def fa(t, sx=sx):
            return wing(sx, mean + amp * wave(t), 4.0 * wave(t, phase=0.25), twist * wave(t, phase=0.25))

        def fb(t, sx=sx):
            rising = max(0.0, wave(t, phase=0.12))
            return wing(sx, -2.0 + amp * 0.42 * wave(t, phase=-0.14) - fold * rising, fold * 0.4 * rising)

        def fc(t, sx=sx):
            rising = max(0.0, wave(t, phase=0.04))
            return wing(sx, -2.0 + amp * 0.48 * wave(t, phase=-0.26) - fold * rising, fold * 0.55 * rising)

        keys["wing_a" + s] = sample(n, fa)
        keys["wing_b" + s] = sample(n, fb)
        keys["wing_c" + s] = sample(n, fc)
    return keys


def _legs(n, thigh, shin, foot, bob=0.0):
    keys = {}
    for s in ("fr", "fl", "hr", "hl"):
        phase = -0.2 if s[0] == "h" else 0.1
        keys["leg_" + s] = sample(n, lambda t, phase=phase: (thigh + bob * wave(t, phase=phase), 0.0, 0.0))
        keys["shin_" + s] = sample(n, lambda t, phase=phase: (shin + bob * 0.6 * wave(t, phase=phase + 0.1), 0.0, 0.0))
        keys["foot_" + s] = sample(n, lambda t, phase=phase: (foot, 0.0, 0.0))
    return keys


def anims(R):
    X = lambda v: (v, 0.0, 0.0)  # noqa: E731

    # зависание: один взмах, лапы поджаты, хвост в воздухе
    n = 36
    keys = {
        "body": sample(n, lambda t: X(8 + 2 * wave(t, phase=0.3))),
        "body.loc": sample(n, lambda t: (0, 0, 0.08 * wave(t, phase=-0.5))),
        "neck1": sample(n, lambda t: X(-6 + 3 * wave(t, phase=0.4))),
        "neck2": sample(n, lambda t: (-4 + 2 * wave(t, phase=0.3), 0, 4 * wave(t, phase=0.15))),
        "neck3": sample(n, lambda t: X(-3 + 2 * wave(t, phase=0.25))),
        "head": sample(n, lambda t: (-4 + 2 * wave(t, phase=0.2), 0, 6 * wave(t))),
        "jaw": sample(n, lambda t: X(-8 - 3 * wave(t, phase=0.2))),
        "tail1": sample(n, lambda t: (-8 + 4 * wave(t, phase=-0.1), 0, 10 * wave(t))),
        "tail2": sample(n, lambda t: (-4 + 5 * wave(t, phase=-0.25), 0, 14 * wave(t, phase=-0.15))),
        "tail3": sample(n, lambda t: (2 + 5 * wave(t, phase=-0.4), 0, 16 * wave(t, phase=-0.3))),
    }
    keys.update(_legs(n, 18, -24, 8, bob=3))
    R.action("idle", n, flap_keys(keys, n, 22.0, 16.0, 12.0, twist=6.0))

    # полёт вперёд: взмах реже и шире, лапы всё ещё поджаты
    n = 48
    keys = {
        "body": sample(n, lambda t: X(3 + 2 * wave(t, phase=0.3))),
        "body.loc": sample(n, lambda t: (0, 0, 0.1 * wave(t, phase=-0.5))),
        "neck1": sample(n, lambda t: X(-2 + 3 * wave(t, phase=0.45))),
        "neck2": sample(n, lambda t: X(-2 + 2 * wave(t, phase=0.35))),
        "neck3": sample(n, lambda t: X(2 * wave(t, phase=0.3))),
        "head": sample(n, lambda t: X(2 * wave(t, phase=0.2))),
        "jaw": sample(n, lambda t: X(-6)),
        "tail1": sample(n, lambda t: (-4 + 5 * wave(t, phase=-0.05), 0.0, 0.0)),
        "tail2": sample(n, lambda t: (-2 + 6 * wave(t, phase=-0.22), 0.0, 0.0)),
        "tail3": sample(n, lambda t: (2 + 7 * wave(t, phase=-0.4), 0.0, 0.0)),
    }
    keys.update(_legs(n, 12, -16, 6, bob=2))
    R.action("walk", n, flap_keys(keys, n, 30.0, 12.0, 8.0, twist=5.0))

    # выдох: шея вниз-вперёд, пасть открыта на кадрах 16..34
    n = 42
    keys = {
        "body": [(0, X(4)), (10, X(16)), (16, X(-2)), (26, X(-4)), (34, X(0)), (42, X(4))],
        "body.loc": [(0, (0, 0, 0)), (10, (0, -0.12, 0.1)), (16, (0, 0.18, 0.1)), (26, (0, 0.24, 0.2)), (34, (0, 0.14, 0.08)), (42, (0, 0, 0))],
        "neck1": [(0, X(-2)), (10, X(26)), (16, X(-18)), (26, X(-20)), (34, X(-14)), (42, X(-2))],
        "neck2": [(0, X(-2)), (10, X(20)), (16, X(-14)), (26, X(-16)), (34, X(-10)), (42, X(-2))],
        "neck3": [(0, X(0)), (10, X(14)), (16, X(-10)), (26, X(-12)), (34, X(-8)), (42, X(0))],
        "head": [(0, X(0)), (10, X(-20)), (16, X(12)), (26, X(14)), (34, X(8)), (42, X(0))],
        "jaw": [(0, X(-6)), (10, X(-8)), (16, X(-50)), (26, X(-58)), (34, X(-44)), (40, X(-10)), (42, X(-6))],
        "tail1": [(0, X(-4)), (10, X(-6)), (26, X(-8)), (42, X(-4))],
        "tail2": [(0, X(-2)), (10, X(-2)), (28, X(-6)), (42, X(-2))],
        "tail3": [(0, X(2)), (10, X(0)), (30, X(-4)), (42, X(2))],
    }
    keys.update({
        "leg_fr": [(0, X(12)), (10, X(4)), (26, X(20)), (42, X(12))],
        "leg_fl": [(0, X(12)), (10, X(6)), (26, X(18)), (42, X(12))],
        "leg_hr": [(0, X(12)), (10, X(10)), (26, X(16)), (42, X(12))],
        "leg_hl": [(0, X(12)), (10, X(8)), (26, X(14)), (42, X(12))],
        "shin_fr": [(0, X(-16)), (26, X(-8)), (42, X(-16))],
        "shin_fl": [(0, X(-16)), (26, X(-10)), (42, X(-16))],
        "shin_hr": [(0, X(-16)), (42, X(-16))],
        "shin_hl": [(0, X(-16)), (42, X(-16))],
        "foot_fr": [(0, X(6)), (42, X(6))],
        "foot_fl": [(0, X(6)), (42, X(6))],
        "foot_hr": [(0, X(6)), (42, X(6))],
        "foot_hl": [(0, X(6)), (42, X(6))],
    })
    R.action("attack", n, flap_keys(keys, n, 18.0, 14.0, 10.0, twist=4.0))

    # сидит: крылья сложены вдоль тела, лапы к земле, укус на 14-м кадре.
    # +X поднимает кость, смотрящую вперёд, и опускает смотрящую назад.
    n = 30
    sit = (0, 0.04, 0.22)
    keys = {
        "root.loc": [(0, sit), (30, sit)],
        "body": [(0, X(6)), (12, X(10)), (16, X(4)), (30, X(6))],
        "neck1": [(0, X(-10)), (11, X(-4)), (15, X(-24)), (20, X(-12)), (30, X(-10))],
        "neck2": [(0, X(-8)), (11, X(-2)), (15, X(-18)), (20, X(-10)), (30, X(-8))],
        "neck3": [(0, X(-4)), (15, X(-12)), (30, X(-4))],
        "head": [(0, X(6)), (11, X(-4)), (15, X(16)), (22, X(8)), (30, X(6))],
        "jaw": [(0, X(-10)), (11, X(-14)), (14, X(-62)), (18, X(-48)), (24, X(-12)), (30, X(-10))],
        "tail1": [(0, (-6, 0, 14)), (30, (-6, 0, 14))],
        "tail2": [(0, (-4, 0, 18)), (30, (-4, 0, 18))],
        "tail3": [(0, (2, 0, 12)), (30, (2, 0, 12))],
        "leg_fr": [(0, (-52, 0, 16)), (14, (-30, 0, 10)), (30, (-52, 0, 16))],
        "leg_fl": [(0, (-52, 0, -16)), (14, (-32, 0, -10)), (30, (-52, 0, -16))],
        "leg_hr": [(0, (-8, 0, 16)), (30, (-8, 0, 16))],
        "leg_hl": [(0, (-8, 0, -16)), (30, (-8, 0, -16))],
        "shin_fr": [(0, (68, 0, 0)), (14, (42, 0, 0)), (30, (68, 0, 0))],
        "shin_fl": [(0, (68, 0, 0)), (14, (44, 0, 0)), (30, (68, 0, 0))],
        "shin_hr": [(0, (36, 0, 0)), (30, (36, 0, 0))],
        "shin_hl": [(0, (36, 0, 0)), (30, (36, 0, 0))],
        "foot_fr": [(0, (-40, 0, 0)), (30, (-40, 0, 0))],
        "foot_fl": [(0, (-40, 0, 0)), (30, (-40, 0, 0))],
        "foot_hr": [(0, (-28, 0, 0)), (30, (-28, 0, 0))],
        "foot_hl": [(0, (-28, 0, 0)), (30, (-28, 0, 0))],
    }
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        keys["wing_a" + s] = [(0, wing(sx, 4, 84)), (14, wing(sx, 16, 58)), (30, wing(sx, 4, 84))]
        keys["wing_b" + s] = [(0, wing(sx, 2, 10)), (14, wing(sx, 8, 16)), (30, wing(sx, 2, 10))]
        keys["wing_c" + s] = [(0, wing(sx, 0, 6)), (14, wing(sx, 4, 10)), (30, wing(sx, 0, 6))]
    R.action("land", n, keys)

    # смерть: крылья складываются, туша заваливается на бок
    def roll(r, p):
        return E(RX(p), RY(r))

    # крылья сначала складываются вдоль тела, потом туша валится на бок — иначе крыло упирается в землю четырёхметровым колом
    keys = {
        "root": [(0, roll(0, 0)), (10, roll(0, 8)), (22, roll(48, 6)), (34, roll(78, 2)), (42, roll(84, 0)), (50, roll(84, 0))],
        "root.loc": [(0, (0, 0, 0)), (10, (0.05, 0.0, 0.15)), (22, (0.25, 0.04, 0.55)), (34, (0.4, 0.06, 0.78)), (42, (0.42, 0.06, 0.86)), (50, (0.42, 0.06, 0.84))],
        "body": [(0, X(4)), (10, X(10)), (34, X(2)), (50, X(2))],
        "neck1": [(0, X(-2)), (10, X(18)), (28, (-24, 0, 14)), (42, (-30, 0, 18)), (50, (-30, 0, 18))],
        "neck2": [(0, X(-2)), (10, X(14)), (28, (-18, 0, 16)), (42, (-22, 0, 20)), (50, (-22, 0, 20))],
        "neck3": [(0, X(0)), (10, X(8)), (34, (-12, 0, 12)), (50, (-12, 0, 12))],
        "head": [(0, X(0)), (10, X(-18)), (34, (6, 10, 14)), (50, (6, 10, 14))],
        "jaw": [(0, X(-6)), (10, X(-36)), (34, X(-22)), (50, X(-18))],
        "tail1": [(0, X(-4)), (12, X(8)), (34, (-6, 0, -16)), (50, (-6, 0, -16))],
        "tail2": [(0, X(-2)), (14, X(8)), (36, (-4, 0, -22)), (50, (-4, 0, -22))],
        "tail3": [(0, X(2)), (16, X(6)), (38, (2, 0, -26)), (50, (2, 0, -26))],
        "leg_fr": [(0, X(12)), (16, X(-8)), (34, (8, 0, 20)), (50, (6, 0, 18))],
        "leg_fl": [(0, X(12)), (16, X(-6)), (34, (-8, 0, -16)), (50, (-6, 0, -14))],
        "leg_hr": [(0, X(12)), (34, (4, 0, 18)), (50, (2, 0, 16))],
        "leg_hl": [(0, X(12)), (34, (-10, 0, -14)), (50, (-8, 0, -12))],
        "shin_fr": [(0, X(-16)), (34, X(10)), (50, X(8))],
        "shin_fl": [(0, X(-16)), (34, X(-4)), (50, X(-4))],
        "shin_hr": [(0, X(-16)), (34, X(12)), (50, X(10))],
        "shin_hl": [(0, X(-16)), (34, X(-6)), (50, X(-4))],
        "foot_fr": [(0, X(6)), (50, X(-8))],
        "foot_fl": [(0, X(6)), (50, X(4))],
        "foot_hr": [(0, X(6)), (50, X(-10))],
        "foot_hl": [(0, X(6)), (50, X(2))],
    }
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        keys["wing_a" + s] = [(0, wing(sx, 10, 8)), (8, wing(sx, 22, 40)), (18, wing(sx, 8, 78)), (34, wing(sx, 4, 86)), (50, wing(sx, 4, 86))]
        keys["wing_b" + s] = [(0, wing(sx, -2, 0)), (8, wing(sx, 4, 8)), (18, wing(sx, 2, 12)), (34, wing(sx, 2, 14)), (50, wing(sx, 2, 14))]
        keys["wing_c" + s] = [(0, wing(sx, -2, 0)), (8, wing(sx, 2, 6)), (18, wing(sx, 0, 8)), (34, wing(sx, 0, 8)), (50, wing(sx, 0, 8))]
    R.action("death", 50, keys)
