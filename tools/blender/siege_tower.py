"""Осадная башня: siege_tower.glb. Открытый сруб на четырёх колёсах, мостик в походе поднят."""

from beastkit import *  # noqa: F401,F403

HIDE = "#8f6c47"
HIDE_DARK = "#6a4a30"
WHEEL_R = 0.46
WX, WY = 1.40, 1.28          # центры колёс: по габариту выходит около 3.0 × 3.5 м
POST_X, POST_Y = 0.96, 1.02
BASE_Z = 0.70                # кость frame
DECK_Z = 6.18
# Факел того же профиля, что у тарана. Низ древка — в TORCH_AT, кость frame.
FIRE_R = 0.12
SHAFT_H = 0.62
SHAFT_COL = "#e86820"
TORCH_AT = (1.02, 1.30, 4.72)


def flame_up(name):
    """Тот же профиль, что у тарана: тело вращения вдоль +Z, основание в нуле."""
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
    R = Rig("siege_tower")
    hinge = (0.0, POST_Y + 0.04, DECK_Z + 0.06)

    R.bone("root", (0, 0, 0), (0, 0, 0.3))
    R.bone("frame", (0, 0, BASE_Z), (0, 0.5, BASE_Z), "root")
    for name, sx, sy in (("wheel_fr", 1, 1), ("wheel_fl", -1, 1), ("wheel_br", 1, -1), ("wheel_bl", -1, -1)):
        R.bone(name, (sx * WX, sy * WY, WHEEL_R), (sx * WX, sy * WY, WHEEL_R + 0.3), "frame")
    # Мостик крутится вокруг переднего края площадки: в покое закинут на крышу.
    R.bone("ramp", hinge, (hinge[0], hinge[1], hinge[2] + 0.55), "frame")
    R.bone("flag", (0.72, -POST_Y + 0.08, DECK_Z + 0.55), (0.72, -POST_Y - 0.55, DECK_Z + 1.15), "frame")

    frame = []
    # рама телеги
    for sx in (1.0, -1.0):
        a, b = (sx * 1.08, -1.42, BASE_Z), (sx * 1.08, 1.42, BASE_Z)
        frame.append(beam(a, b, 0.22, 0.20, seg=2))
        for t in (0.06, 0.5, 0.94):
            frame.append(band(a, b, t, 0.22, 0.20))
    for y, half in ((-1.28, 1.16), (1.28, 1.16), (-0.15, 0.95), (0.55, 0.95)):
        frame.append(beam((-half, y, BASE_Z - 0.02), (half, y, BASE_Z - 0.02), 0.18, 0.16, col=TIMBER_DARK))
    for sy in (1.0, -1.0):
        frame.append(cyl(0.055, 2.55, at=(0, sy * WY, WHEEL_R), col=IRON, seg=8, rot=(0, 90, 0), mat=METAL()))
    # четыре угловые стойки и обоймы
    for sx in (1.0, -1.0):
        for sy in (1.0, -1.0):
            foot = (sx * POST_X, sy * POST_Y, BASE_Z + 0.02)
            head = (sx * POST_X, sy * POST_Y, DECK_Z)
            frame.append(beam(foot, head, 0.20, 0.22, seg=2))
            for t in (0.08, 0.38, 0.70, 0.93):
                frame.append(band(foot, head, t, 0.20, 0.22))
    # пояса: башня читается этажами, а не сплошным ящиком
    for z, col in ((1.85, TIMBER), (3.35, TIMBER_DARK), (4.85, TIMBER)):
        for sy in (1.0, -1.0):
            frame.append(beam((-POST_X, sy * POST_Y, z), (POST_X, sy * POST_Y, z), 0.12, 0.14, col=col))
        for sx in (1.0, -1.0):
            frame.append(beam((sx * POST_X, -POST_Y, z), (sx * POST_X, POST_Y, z), 0.12, 0.14, col=TIMBER_DARK))
    # раскосы по бокам — сквозь них виден пустой сруб
    for sx in (1.0, -1.0):
        for z0, z1, y0, y1 in ((1.95, 3.25, -0.85, 0.85), (3.45, 4.75, 0.85, -0.85)):
            frame.append(beam((sx * (POST_X - 0.02), y0, z0), (sx * (POST_X - 0.02), y1, z1), 0.08, 0.10, col=TIMBER_DARK, up=(sx, 0, 0)))
    # передняя стенка: доски и шкуры
    for k, z in enumerate((1.55, 2.45, 3.35, 4.25, 5.15)):
        frame.append(box((1.78, 0.06, 0.78), at=(0, POST_Y + 0.08, z), col=PLANK if k % 2 == 0 else TIMBER, bevel=0.012, seg=1))
    for z, w, lean in ((2.15, 1.35, 0.0), (3.55, 1.15, 2.0), (4.85, 1.25, -1.5)):
        frame.append(box((w, 0.045, 0.95), at=(0.05 * lean, POST_Y + 0.12, z), col=HIDE, bevel=0.012, seg=1, rot=(0, 0, lean)))
        frame.append(box((w + 0.06, 0.03, 0.08), at=(0, POST_Y + 0.14, z - 0.42), col=HIDE_DARK, bevel=0.008, seg=1))
    frame.append(shield(0.34, at=(0, POST_Y + 0.16, 3.15), rot=(-90, 0, 0)))
    # лестницы по бокам
    for sx in (1.0, -1.0):
        x = sx * (POST_X + 0.16)
        frame.append(beam((x, -0.72, 1.15), (x, -0.72, 5.85), 0.06, 0.07, col=TIMBER_DARK))
        frame.append(beam((x, 0.72, 1.15), (x, 0.72, 5.85), 0.06, 0.07, col=TIMBER_DARK))
        z = 1.35
        while z < 5.7:
            frame.append(beam((x, -0.72, z), (x, 0.72, z), 0.05, 0.045, col=PLANK))
            z += 0.42
    # площадка из досок с просветами — сверху это пол, а не крышка
    for k, y in enumerate((-0.78, -0.46, -0.14, 0.18, 0.50, 0.82)):
        frame.append(box((1.82, 0.26, 0.07), at=(0, y, DECK_Z), col=PLANK if k % 2 == 0 else TIMBER, bevel=0.008, seg=1))
    # зубцы: спереди проём под мостик
    for sx in (1.0, -1.0):
        frame.append(beam((sx * POST_X, POST_Y, DECK_Z), (sx * POST_X, POST_Y, DECK_Z + 0.72), 0.16, 0.18, col=TIMBER_DARK))
        frame.append(beam((sx * POST_X, -POST_Y, DECK_Z), (sx * POST_X, -POST_Y, DECK_Z + 0.78), 0.16, 0.18))
        frame.append(beam((sx * 0.55, -POST_Y, DECK_Z + 0.42), (sx * POST_X, -POST_Y, DECK_Z + 0.42), 0.10, 0.12, col=TIMBER))
        frame.append(beam((sx * POST_X, -0.35, DECK_Z + 0.38), (sx * POST_X, -POST_Y, DECK_Z + 0.38), 0.10, 0.12, col=TIMBER_DARK))
    frame.append(beam((-0.42, POST_Y, DECK_Z + 0.36), (0.42, POST_Y, DECK_Z + 0.36), 0.10, 0.10, col=TIMBER_DARK))
    # факелы на передних углах, к раме: мостик ходит отдельно
    for sx in (1.0, -1.0):
        foot = (sx * TORCH_AT[0], TORCH_AT[1], TORCH_AT[2])
        frame.append(beam((sx * POST_X, POST_Y, TORCH_AT[2]), foot, 0.07, 0.07, col=TIMBER_DARK))
        frame.extend(torch_up(foot, "tower" if sx > 0 else "tower_l"))
    R.add(frame, "frame")

    for name, sx, sy in (("wheel_fr", 1, 1), ("wheel_fl", -1, 1), ("wheel_br", 1, -1), ("wheel_bl", -1, -1)):
        R.add(wheel(WHEEL_R, 0.18, at=(sx * WX, sy * WY, WHEEL_R)), name)

    # мостик закинут назад и вверх: с земли виден торец, сверху — отдельная доска, не пол
    ramp = []
    rise = 0.78
    span = 2.15
    for k, x in enumerate((-0.42, -0.14, 0.14, 0.42)):
        ramp.append(beam((x, hinge[1], hinge[2]), (x, hinge[1] - span, hinge[2] + rise), 0.22, 0.06, col=PLANK if k % 2 == 0 else TIMBER, up=(0, 0, 1)))
    ramp.append(beam((-0.52, hinge[1], hinge[2] + 0.08), (-0.52, hinge[1] - span, hinge[2] + rise + 0.12), 0.07, 0.12, col=TIMBER_DARK, up=(1, 0, 0)))
    ramp.append(beam((0.52, hinge[1], hinge[2] + 0.08), (0.52, hinge[1] - span, hinge[2] + rise + 0.12), 0.07, 0.12, col=TIMBER_DARK, up=(1, 0, 0)))
    for t in (0.08, 0.55, 0.92):
        y = hinge[1] + (hinge[1] - span - hinge[1]) * t
        z = hinge[2] + rise * t
        ramp.append(beam((-0.52, y, z + 0.06), (0.52, y, z + 0.06), 0.06, 0.08, col=IRON, mat=METAL(), up=(0, 1, 0)))
    ramp.append(box((0.16, 0.10, 0.10), at=(-0.46, hinge[1], hinge[2]), col=IRON, bevel=0.01, seg=1, mat=METAL()))
    ramp.append(box((0.16, 0.10, 0.10), at=(0.46, hinge[1], hinge[2]), col=IRON, bevel=0.01, seg=1, mat=METAL()))
    R.add(ramp, "ramp")

    R.add(cyl(0.028, 1.15, at=(0.72, -POST_Y + 0.05, DECK_Z + 0.85), col=TIMBER_DARK, seg=6), "frame")
    R.add(sphere(0.05, at=(0.72, -POST_Y + 0.05, DECK_Z + 1.48), col=ARMY_YELLOW, seg=8, mat=METAL()), "frame")
    R.add(pennant((0.72, -POST_Y + 0.02, DECK_Z + 1.05), 0.95, 0.46), "flag")
    R.add(shield(0.28, at=(POST_X + 0.12, 0.1, 3.4), rot=(0, 90, 0)), "frame")

    R.build()
    anims(R)
    size(R)
    check(R, "attack", (0, 12, 24))
    check(R, "death", (16, 36))
    if show:
        shots(R, [
            ("front", dict(yaw=32, pitch=14)),
            ("side", dict(yaw=86, pitch=8)),
            ("back", dict(yaw=210, pitch=18)),
            ("walk", dict(yaw=58, pitch=16, action="walk", frame=10)),
            ("attack_mid", dict(yaw=70, pitch=12, action="attack", frame=12)),
            ("attack_down", dict(yaw=70, pitch=12, action="attack", frame=24)),
            ("death", dict(yaw=40, pitch=22, action="death", frame=36)),
            ("top", dict(yaw=24, pitch=58, zoom=0.72)),
        ])
    return export("siege_tower", R.ob)


def anims(R):
    X = lambda v: (v, 0.0, 0.0)  # noqa: E731
    wheels = ("wheel_fr", "wheel_fl", "wheel_br", "wheel_bl")

    def flutter(n, amp=12.0, mult=2):
        return sample(n, lambda t: (0, 4 * wave(t, mult=mult, phase=0.2), amp * wave(t, mult=mult)), step=2)

    R.action("idle", 60, {
        "frame": sample(60, lambda t: (0.35 * wave(t), 0.25 * wave(t, phase=0.3), 0), step=4),
        "ramp": sample(60, lambda t: (0.6 * wave(t, phase=0.1), 0, 0), step=4),
        "flag": flutter(60, 14.0, 3),
    })

    # Четверть оборота за цикл, как у тарана: колёса катятся, сруб чуть покачивается.
    n = 24
    keys = {
        "frame": sample(n, lambda t: (0.9 * wave(t), 0.7 * wave(t, mult=2, phase=0.15), 0.4 * wave(t, phase=0.4))),
        "frame.loc": sample(n, lambda t: (0, 0, 0.015 * abs(wave(t, phase=0.1)))),
        "ramp": sample(n, lambda t: (1.1 * wave(t, phase=0.2), 0, 0.4 * wave(t, mult=2))),
        "flag": flutter(n, 16.0, 2),
    }
    for w in wheels:
        keys[w] = sample(n, lambda t: X(-90.0 * t))
    R.action("walk", n, keys)

    # Мостик переваливает через передний край и ложится вперёд-вниз. Угол подобран под закинутую позу.
    n = 30
    drop = curve([(0, 0), (6, -18), (14, -110), (22, -214), (25, -204), (30, -210)], loop=False)
    R.action("attack", n, {
        "ramp": [(f, (drop(f), 0, 0)) for f in range(n + 1)],
        "frame": [(0, (0, 0, 0)), (10, (-0.8, 0, 0)), (20, (1.4, 0, 0)), (23, (-0.6, 0, 0)), (30, (0, 0, 0))],
        "frame.loc": [(0, (0, 0, 0)), (20, (0, 0.04, 0)), (23, (0, -0.02, 0)), (30, (0, 0, 0))],
        "flag": flutter(n, 18.0, 3),
    })

    # Кость рамы на высоте 0.7 м: без подъёма высокий сруб при наклоне протыкает землю.
    # Подъём подобран так, чтобы правые колёса легли на землю, а не ушли под неё.
    tilt = 76.0
    lift = 1.00
    R.action("death", 40, {
        "frame": [(0, (0, 0, 0)), (6, (2, -4, 0)), (12, (-2, 10, 0)), (28, (6, tilt, 0)), (32, (5, tilt - 3, 0)), (36, (6, tilt, 0)), (40, (6, tilt, 0))],
        "frame.loc": [(0, (0, 0, 0)), (28, (0.25, 0.05, lift)), (32, (0.25, 0.05, lift - 0.04)), (40, (0.25, 0.05, lift))],
        "ramp": [(0, (0, 0, 0)), (10, (-10, 0, 0)), (28, (-24, 10, 4)), (40, (-24, 10, 4))],
        "flag": [(0, (0, 0, 0)), (12, (0, 0, 30)), (28, (20, 40, -25)), (40, (30, 55, -15))],
        "wheel_fr": [(0, X(0)), (28, (40, 0, 0)), (40, (40, 0, 0))],
        "wheel_br": [(0, X(0)), (28, (-30, 0, 0)), (40, (-30, 0, 0))],
    })
