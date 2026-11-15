"""Крытый таран: ram.glb. Бревно с железной бараньей головой висит на цепях под двускатной крышей."""

import math

from beastkit import *  # noqa: F401,F403

HIDE = "#8f6c47"
HIDE_DARK = "#6a4a30"
HEAD_IRON = "#3b3d46"
BRASS = "#c9982e"
WHEEL_R = 0.42
WX, WY = 1.0, 1.25
RIDGE_Z, EAVE_X, EAVE_Z = 2.6, 1.14, 1.58
LOG_Z = 1.12
CHAIN_TOP = 2.42
# Факел того же профиля, что у гоблина (foes_rig.flame). Низ древка — в TORCH_AT.
FIRE_R = 0.12
SHAFT_H = 0.62
SHAFT_COL = "#e86820"
TORCH_AT = (0.78, 2.36, 1.78)


def flame_up(name):
    """Тот же профиль, что foes_rig.flame. Там язык после поворота идёт вдоль +Y;
    здесь поворот не нужен: тело вращения уже стоит вдоль +Z, основание в нуле."""
    r = FIRE_R
    outer = lathe([(0.0, -r * 0.3), (r * 0.8, r * 0.35), (r, r * 1.0), (r * 0.62, r * 2.0), (r * 0.2, r * 2.9), (0.0, r * 3.4)],
                  col=P.fire, seg=10, mat=glow(name, "#ff6a14", 2.0), smooth=180)
    inner = lathe([(0.0, 0.0), (r * 0.5, r * 0.5), (r * 0.55, r * 1.1), (r * 0.25, r * 2.0), (0.0, r * 2.5)],
                  col="#ffd35a", seg=8, mat=glow(name + "_core", "#ffd35a", 3.0), smooth=180)
    move(inner, at=(0, r * 0.5, r * 0.25))
    return join([outer, inner], "flame")


def torch_up(at, name):
    """Древко и пламя светятся, обугленная обойма — нет. Низ древка в at."""
    x, y, z = at
    h = SHAFT_H
    return [
        cyl(0.032, h, at=(x, y, z + h * 0.5), col=SHAFT_COL, seg=8, mat=glow(name + "_shaft", SHAFT_COL, 1.8)),
        cyl(0.055, 0.12, at=(x, y, z + h - 0.03), col="#2a2420", seg=8, bevel=0.008),
        move(flame_up(name), at=(x, y, z + h - 0.02)),
    ]


def build(show):
    reset()
    R = Rig("ram")
    slope = math.sqrt(EAVE_X ** 2 + (RIDGE_Z - EAVE_Z) ** 2)
    phi = math.degrees(math.atan2(RIDGE_Z - EAVE_Z, EAVE_X))

    def on_slope(sx, s, y, lift=0.0):
        d = Vector((sx * EAVE_X, 0, EAVE_Z - RIDGE_Z)).normalized()
        nrm = Vector((sx * (RIDGE_Z - EAVE_Z), 0, EAVE_X)).normalized()
        return Vector((0, y, RIDGE_Z)) + d * s + nrm * lift

    R.bone("root", (0, 0, 0), (0, 0, 0.3))
    R.bone("frame", (0, 0, 0.62), (0, 0.5, 0.62), "root")
    for name, sx, sy in (("wheel_fr", 1, 1), ("wheel_fl", -1, 1), ("wheel_br", 1, -1), ("wheel_bl", -1, -1)):
        R.bone(name, (sx * WX, sy * WY, WHEEL_R), (sx * WX, sy * WY, WHEEL_R + 0.3), "frame")
    R.bone("log", (0, 0, LOG_Z), (0, 1.0, LOG_Z), "frame")
    R.bone("roof_r", (EAVE_X, 0, EAVE_Z), (0.4, 0, 2.25), "frame")
    R.bone("roof_l", (-EAVE_X, 0, EAVE_Z), (-0.4, 0, 2.25), "frame")
    R.bone("flag", (0, -2.02, 3.1), (0, -2.7, 3.1), "frame")

    # ----- рама -----
    frame = []
    for sx in (1.0, -1.0):
        a, b = (sx * 0.75, -1.98, 0.62), (sx * 0.75, 1.98, 0.62)
        frame.append(beam(a, b, 0.22, 0.24, seg=2))
        for t in (0.04, 0.5, 0.96):
            frame.append(band(a, b, t, 0.22, 0.24))
        # стойки и верхняя обвязка
        for y in (-1.82, 0.0, 1.82):
            frame.append(beam((sx * 0.78, y, 0.74), (sx * 0.78, y, 1.72), 0.16, 0.18, col=TIMBER_DARK))
        frame.append(beam((sx * 0.8, -2.02, 1.74), (sx * 0.8, 2.02, 1.74), 0.18, 0.16))
        # раскосы
        for y0, y1 in ((-1.74, -0.08), (1.74, 0.08)):
            frame.append(beam((sx * 0.8, y0, 0.8), (sx * 0.8, y1, 1.66), 0.1, 0.13, col=TIMBER_DARK, up=(sx, 0, 0)))
        # шкуры по бокам
        for y in (-0.91, 0.91):
            frame.append(box((0.05, 1.5, 0.66), at=(sx * 0.9, y, 1.36), col=HIDE, bevel=0.015, seg=1))
            frame.append(box((0.06, 1.54, 0.07), at=(sx * 0.9, y, 1.03), col=HIDE_DARK, bevel=0.012, seg=1))
    for y in (-1.82, -0.62, 0.62, 1.82):
        frame.append(beam((-0.92, y, 0.61), (0.92, y, 0.61), 0.2, 0.2, col=TIMBER_DARK))
    for sy in (1.0, -1.0):
        frame.append(cyl(0.06, 2.3, at=(0, sy * WY, WHEEL_R), col=IRON, seg=8, rot=(0, 90, 0), mat=METAL()))
        # поперечные затяжки и фронтоны
        y = sy * 1.96
        frame.append(beam((-0.94, y, 1.74), (0.94, y, 1.74), 0.16, 0.18, col=TIMBER))
        gable = prism([(-0.98, 0.0), (0.98, 0.0), (0.0, 0.8)], 0.07, col=PLANK, bevel=0.015, seg=1)
        gable.data.transform(Matrix.Translation((0, y + 0.035, 1.76)) @ Matrix.Rotation(math.radians(90), 4, "X"))
        frame.append(gable)
        frame.append(shield(0.3, at=(0, y + sy * 0.045, 2.05), rot=(-90 * sy, 0, 0)))
    # коньковый брус — на нём висят цепи
    frame.append(beam((0, -2.0, CHAIN_TOP + 0.06), (0, 2.0, CHAIN_TOP + 0.06), 0.16, 0.18, col=TIMBER_DARK))
    # Факелы на передней поперечине, перед скатом: крыша кончается около y=2.15.
    # К раме, не к бревну — кость frame.
    for sx in (1.0, -1.0):
        foot = (sx * TORCH_AT[0], TORCH_AT[1], TORCH_AT[2])
        frame.append(beam((sx * 0.78, 2.04, TORCH_AT[2]), foot, 0.07, 0.07, col=TIMBER_DARK))
        frame.extend(torch_up(foot, "ram"))
    R.add(frame, "frame")

    for name, sx, sy in (("wheel_fr", 1, 1), ("wheel_fl", -1, 1), ("wheel_br", 1, -1), ("wheel_bl", -1, -1)):
        R.add(wheel(WHEEL_R, 0.18, at=(sx * WX, sy * WY, WHEEL_R)), name)

    # ----- крыша: два ската -----
    cols = (TIMBER, TIMBER_DARK, mix(TIMBER, PLANK, 0.45), TIMBER_DARK, TIMBER)
    count = 5
    wd = slope / count
    for sx, s in ((1.0, "r"), (-1.0, "l")):
        rot = (0, sx * phi, 0)
        parts = []
        for k in range(count):
            ln = 4.3 + 0.07 * math.sin(k * 2.1 + sx)
            parts.append(box((wd - 0.012, ln, 0.06), at=on_slope(sx, (k + 0.5) * wd, 0.03 * math.cos(k * 1.7 + sx)), col=cols[(k + (sx < 0)) % 5], bevel=0.012, seg=1, rot=rot))
        for y in (-1.6, 0.0, 1.6):
            parts.append(beam(on_slope(sx, 0.06, y, -0.1), on_slope(sx, slope - 0.04, y, -0.1), 0.12, 0.12, col=TIMBER_DARK, up=(0, 1, 0)))
        for y in (-1.92, 1.92):
            parts.append(box((slope + 0.02, 0.09, 0.025), at=on_slope(sx, slope * 0.5, y, 0.04), col=IRON, bevel=0.008, seg=1, rot=rot, mat=METAL()))
        # шкуры-заплаты
        for y, s0, w, ln, tw in ((-1.0, 0.52, 0.8, 1.2, 4.0), (1.2, 0.95, 0.9, 1.0, -5.0), (0.15, 1.2, 0.56, 0.9, 3.0)):
            hide = box((w, ln, 0.03), col=HIDE if tw > 0 else mix(HIDE, HIDE_DARK, 0.5), bevel=0.012, seg=1, rot=(0, 0, tw * sx))
            move(hide, at=on_slope(sx, s0, y, 0.046), rot=rot)
            parts.append(hide)
        # щит армии на скате — виден сверху
        parts.append(shield(0.4, at=on_slope(sx, 0.62, 0.12 * sx, 0.06), rot=rot))
        # половина конька
        parts.append(box((0.16, 4.36, 0.07), at=on_slope(sx, 0.05, 0, 0.055), col=IRON, bevel=0.012, seg=1, rot=rot, mat=METAL()))
        R.add(parts, "roof_" + s)

    # вымпел сзади
    R.add(cyl(0.028, 0.95, at=(0, -2.02, 3.0), col=TIMBER_DARK, seg=6), "frame")
    R.add(sphere(0.045, at=(0, -2.02, 3.5), col=ARMY_YELLOW, seg=6, mat=METAL()), "frame")
    R.add(pennant((0, -2.05, 2.98), 0.8, 0.4), "flag")

    # ----- бревно с бараньей головой -----
    log = [
        cyl(0.25, 4.0, at=(0, 0.1, LOG_Z), col=PLANK, seg=14, rot=(90, 0, 0), bevel=0.03),
        cyl(0.27, 0.16, at=(0, -1.84, LOG_Z), col=IRON, seg=14, rot=(90, 0, 0), mat=METAL(), bevel=0.02),
        cyl(0.3, 0.3, at=(0, 2.08, LOG_Z), col=IRON, seg=14, rot=(90, 0, 0), mat=METAL(), bevel=0.03),
    ]
    for y in (-1.0, 0.2, 1.3):
        log.append(cyl(0.27, 0.12, at=(0, y, LOG_Z), col=IRON, seg=14, rot=(90, 0, 0), mat=METAL(), bevel=0.015))
    # голова
    log.append(sphere(1.0, at=(0, 2.42, LOG_Z + 0.05), scale=(0.31, 0.38, 0.31), seg=14, col=HEAD_IRON, mat=METAL()))
    log.append(limb((0, 2.55, LOG_Z + 0.0), (0, 2.9, LOG_Z - 0.1), 0.23, 0.16, col=HEAD_IRON, seg=12, mat=METAL()))
    log.append(sphere(1.0, at=(0, 3.02, LOG_Z - 0.1), scale=(0.13, 0.06, 0.1), seg=8, col=IRON, mat=METAL()))
    for sx in (1.0, -1.0):
        pts, rad = [], []
        for k in range(10):
            t = k / 9.0
            ang = math.radians(115.0 + 400.0 * t)
            rho = 0.3 * (1.0 - 0.62 * t)
            pts.append((sx * (0.2 + 0.26 * t), 2.36 + rho * math.cos(ang), LOG_Z + 0.2 + rho * math.sin(ang)))
            rad.append(0.105 * (1.0 - 0.75 * t))
        log.append(tube(pts, rad, seg=8, n=18, col=BRASS, mat=METAL(), up=(1, 0, 0)))
        log.append(limb((sx * 0.07, 2.74, LOG_Z + 0.17), (sx * 0.24, 2.6, LOG_Z + 0.24), 0.035, 0.05, col=IRON, seg=6, mat=METAL()))
        log.append(sphere(0.045, at=(sx * 0.19, 2.72, LOG_Z + 0.11), col=ARMY_YELLOW, seg=6))
    R.add(log, "log")

    # цепи: верх держится за коньковый брус, низ — за бревно
    def chain_w(co):
        k = min(max((CHAIN_TOP - co.z) / (CHAIN_TOP - LOG_Z - 0.26), 0.0), 1.0)
        return {"log": k, "frame": 1.0 - k}

    for y in (-1.0, 1.3):
        links = []
        top, low = CHAIN_TOP, LOG_Z + 0.24
        n = 9
        for k in range(n):
            z = top + (low - top) * (k + 0.5) / n
            sc = (0.028, 0.06, 0.085) if k % 2 else (0.06, 0.028, 0.085)
            links.append(sphere(1.0, at=(0, y, z), scale=sc, seg=6, col=IRON, mat=METAL()))
        skin(R, join(links, "chain"), chain_w)

    R.build()
    anims(R)
    size(R)
    check(R, "attack", (0, 12, 17))
    check(R, "death", (18, 40))
    if show:
        shots(R, [
            ("front", dict(yaw=35, pitch=16)),
            ("side", dict(yaw=90, pitch=4)),
            ("back", dict(yaw=215, pitch=24)),
            ("walk", dict(yaw=60, pitch=14, action="walk", frame=9)),
            ("attack_back", dict(yaw=75, pitch=8, action="attack", frame=12)),
            ("attack_hit", dict(yaw=75, pitch=8, action="attack", frame=17)),
            ("death", dict(yaw=35, pitch=30, action="death", frame=40)),
            ("top", dict(yaw=20, pitch=55, zoom=0.5)),
        ])
    return export("ram", R.ob)


def anims(R):
    X = lambda v: (v, 0.0, 0.0)  # noqa: E731
    wheels = ("wheel_fr", "wheel_fl", "wheel_br", "wheel_bl")

    def swing(y):
        """Бревно на цепях идёт по дуге: чем дальше от середины, тем выше."""
        ln = CHAIN_TOP - LOG_Z - 0.24
        return (0.0, y, ln - math.sqrt(max(ln * ln - y * y, 0.0)))

    def flutter(n, amp=12.0, mult=2):
        return sample(n, lambda t: (0, 3 * wave(t, mult=mult, phase=0.2), amp * wave(t, mult=mult)), step=2)

    R.action("idle", 60, {
        "log.loc": sample(60, lambda t: swing(0.04 * wave(t)), step=3),
        "flag": flutter(60, 12.0, 3),
    })

    # ----- walk: четверть оборота колёс за цикл = 0.66 м -----
    n = 24
    keys = {
        "frame": sample(n, lambda t: (0.8 * wave(t), 0.9 * wave(t, mult=2, phase=0.1), 0)),
        "frame.loc": sample(n, lambda t: (0, 0, 0.012 * abs(wave(t, phase=0.1)))),
        "log.loc": sample(n, lambda t: swing(0.07 * wave(t, phase=-0.2))),
        "roof_r": sample(n, lambda t: (0, 0.6 * wave(t, mult=2, phase=0.3), 0)),
        "roof_l": sample(n, lambda t: (0, -0.6 * wave(t, mult=2, phase=0.3), 0)),
        "flag": flutter(n, 16.0, 2),
    }
    for w in wheels:
        keys[w] = sample(n, lambda t: X(-90.0 * t))
    R.action("walk", n, keys)

    # ----- attack: отвод назад, удар на 17-м кадре -----
    n = 30
    y_log = curve([(0, 0.0), (12, -0.72), (13.5, -0.72), (17, 0.76), (19.5, 0.52), (24, -0.1), (27, 0.03), (30, 0.0)], loop=False)
    R.action("attack", n, {
        "log.loc": [(f, swing(y_log(f))) for f in range(n + 1)],
        "frame": [(0, X(0)), (12, X(-1.0)), (17, X(0.6)), (18, X(2.2)), (21, X(-1.2)), (25, X(0.4)), (30, X(0))],
        "frame.loc": [(0, (0, 0, 0)), (12, (0, 0.03, 0)), (17, (0, 0.0, 0)), (18, (0, -0.07, 0.02)), (22, (0, 0.02, 0)), (30, (0, 0, 0))],
        "roof_r": [(0, X(0)), (17, X(0)), (18, (0, 2.5, 0)), (21, (0, -1.2, 0)), (25, X(0)), (30, X(0))],
        "roof_l": [(0, X(0)), (17, X(0)), (18, (0, -2.5, 0)), (21, (0, 1.2, 0)), (25, X(0)), (30, X(0))],
        "flag": flutter(n, 14.0, 3),
    })

    # ----- death: крыша проваливается, правые колёса отлетают, рама садится набок -----
    tilt, drop = 12.0, -0.2
    R.action("death", 40, {
        "frame": [(0, X(0)), (3, (0, -2, 0)), (6, (0, 2, 0)), (18, (2, tilt, 0)), (21, (2, tilt - 2, 0)), (24, (2, tilt, 0)), (40, (2, tilt, 0))],
        "frame.loc": [(0, (0, 0, 0)), (18, (0, 0, drop)), (21, (0, 0, drop + 0.04)), (24, (0, 0, drop)), (40, (0, 0, drop))],
        "roof_r": [(0, X(0)), (6, (0, 4, 0)), (20, (0, -58, 0)), (24, (0, -52, 0)), (28, (0, -56, 0)), (40, (0, -56, 0))],
        "roof_r.loc": [(0, (0, 0, 0)), (20, (-0.1, 0, -0.12)), (40, (-0.1, 0, -0.12))],
        "roof_l": [(0, X(0)), (8, (0, -4, 0)), (24, (3, 40, 0)), (28, (3, 35, 0)), (32, (3, 38, 0)), (40, (3, 38, 0))],
        "roof_l.loc": [(0, (0, 0, 0)), (24, (0.12, 0.1, -0.1)), (40, (0.12, 0.1, -0.1))],
        "log": [(0, X(0)), (10, X(-3)), (20, (-11, 0, 3)), (23, (-9, 0, 3)), (26, (-11, 0, 3)), (40, (-11, 0, 3))],
        "log.loc": [(0, (0, 0, 0)), (20, (0, 0.1, -0.16)), (40, (0, 0.1, -0.16))],
        "flag": [(0, (0, 0, 0)), (10, (0, 0, 25)), (22, (0, 30, -20)), (40, (0, 50, -10))],
        "wheel_fr": [(0, X(0)), (6, (0, 5, 0)), (18, (0, 90 - tilt, 25)), (21, (0, 82 - tilt, 25)), (24, (0, 90 - tilt, 25)), (40, (0, 90 - tilt, 25))],
        "wheel_fr.loc": [(0, (0, 0, 0)), (18, (0.55, 0.3, 0.42)), (40, (0.55, 0.3, 0.42))],
        "wheel_br": [(0, X(0)), (8, (0, 5, 0)), (20, (0, 90 - tilt, -15)), (23, (0, 83 - tilt, -15)), (26, (0, 90 - tilt, -15)), (40, (0, 90 - tilt, -15))],
        "wheel_br.loc": [(0, (0, 0, 0)), (20, (0.4, -0.35, 0.36)), (40, (0.4, -0.35, 0.36))],
    })
