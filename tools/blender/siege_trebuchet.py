"""Требушет с противовесом: trebuchet.glb. Исходная поза — взведён, праща с камнем лежит в жёлобе."""

import math

from beastkit import *  # noqa: F401,F403

AXLE_Z = 4.6
COCK = 38.0       # длинное плечо в исходной позе опущено назад на столько градусов ниже горизонта
LONG, SHORT = 4.4, 1.5
WHEEL_R = 0.5
WX, WY = 1.25, 1.75
# Факел того же профиля, что у гоблина (foes_rig.flame). Низ древка — в TORCH_AT.
FIRE_R = 0.12
SHAFT_H = 0.62
SHAFT_COL = "#e86820"
TORCH_AT = (0.80, 1.80, 0.89)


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


def arm_pt(y, z=0.0, x=0.0):
    """Точка в системе рычага (длинное плечо вдоль -Y от оси) -> в модели."""
    a = math.radians(COCK)
    return Vector((x, y * math.cos(a) - z * math.sin(a), AXLE_Z + y * math.sin(a) + z * math.cos(a)))


def build(show):
    reset()
    R = Rig("trebuchet")
    tip = arm_pt(-LONG - 0.16, 0.05)
    hinge = arm_pt(SHORT - 0.08)
    pouch = Vector((0, -1.5, 1.03))

    R.bone("root", (0, 0, 0), (0, 0, 0.3))
    R.bone("frame", (0, 0, 0.75), (0, 0.5, 0.75), "root")
    for name, sx, sy in (("wheel_fr", 1, 1), ("wheel_fl", -1, 1), ("wheel_br", 1, -1), ("wheel_bl", -1, -1)):
        R.bone(name, (sx * WX, sy * WY, WHEEL_R), (sx * WX, sy * WY, WHEEL_R + 0.3), "frame")
    R.bone("truss_r", (0.8, 0, 0.89), (0.8, 0, 2.0), "frame")
    R.bone("truss_l", (-0.8, 0, 0.89), (-0.8, 0, 2.0), "frame")
    R.bone("arm", (0, 0, AXLE_Z), arm_pt(-1.0), "frame")
    R.bone("cw", hinge, hinge - Vector((0, 0, 0.8)), "arm")
    R.bone("sling", tip, pouch, "arm")
    R.bone("stone", pouch, pouch + Vector((0, 0, 0.3)), "sling")
    R.bone("flag", (0.8, 0, 5.8), (0.8, -0.8, 5.8), "truss_r")

    # ----- рама на колёсах -----
    frame = []
    for sx in (1.0, -1.0):
        a, b = (sx * 0.8, -2.75, 0.75), (sx * 0.8, 2.35, 0.75)
        frame.append(beam(a, b, 0.26, 0.28, seg=2))
        for t in (0.03, 0.2, 0.54, 0.86, 0.97):
            frame.append(band(a, b, t, 0.26, 0.28))
    for y, half in ((-2.55, 1.02), (2.15, 1.02), (-1.5, 1.02), (1.5, 1.02), (0.0, 1.5)):
        frame.append(beam((-half, y, 0.74), (half, y, 0.74), 0.24, 0.24, col=TIMBER_DARK))
    for sy in (1.0, -1.0):
        frame.append(cyl(0.065, 2.86, at=(0, sy * WY, WHEEL_R), col=IRON, seg=10, rot=(0, 90, 0), mat=METAL()))
        for sx in (1.0, -1.0):
            frame.append(box((0.2, 0.3, 0.2), at=(sx * 0.8, sy * WY, 0.56), col=TIMBER_DARK, bevel=0.02, seg=1))
    # жёлоб для пращи
    frame.append(beam((0, -2.7, 0.9), (0, 0.7, 0.9), 0.56, 0.06, col=PLANK, bevel=0.015))
    for sx in (1.0, -1.0):
        frame.append(beam((sx * 0.3, -2.7, 0.95), (sx * 0.3, 0.7, 0.95), 0.06, 0.1, col=TIMBER, bevel=0.015))
    # ворот сзади
    for sx in (1.0, -1.0):
        frame.append(beam((sx * 0.72, -2.52, 0.86), (sx * 0.72, -2.52, 1.3), 0.14, 0.2, col=TIMBER_DARK))
        for k in range(4):
            ang = math.radians(45 + 90 * k)
            c = Vector((sx * 0.9, -2.52, 1.14))
            frame.append(limb(c, c + Vector((0, math.cos(ang), math.sin(ang))) * 0.34, 0.025, 0.02, col=PLANK, seg=6))
    frame.append(cyl(0.12, 1.9, at=(0, -2.52, 1.14), col=TIMBER, seg=12, rot=(0, 90, 0), bevel=0.02))
    frame.append(cyl(0.15, 0.6, at=(0, -2.52, 1.14), col=P.rope, seg=12, rot=(0, 90, 0), bevel=0.02))
    # щиты армии на передней поперечине
    for sx in (1.0, -1.0):
        frame.append(shield(0.36, at=(sx * 0.42, 2.28, 0.86), rot=(-90, 0, 0)))
    # Факелы на передних концах боковых брусьев. Кость frame: рычаг и стойки качаются отдельно.
    for sx in (1.0, -1.0):
        frame.extend(torch_up((sx * TORCH_AT[0], TORCH_AT[1], TORCH_AT[2]), "treb"))
    R.add(frame, "frame")

    for name, sx, sy in (("wheel_fr", 1, 1), ("wheel_fl", -1, 1), ("wheel_br", 1, -1), ("wheel_bl", -1, -1)):
        R.add(wheel(WHEEL_R, 0.17, at=(sx * WX, sy * WY, WHEEL_R)), name)

    # ----- стойки (правая, левая — зеркало) -----
    def truss():
        x = 0.8
        parts = []
        post = ((x, 0, 0.89), (x, 0, 4.98))
        parts.append(beam(*post, 0.24, 0.3, seg=2))
        for t in (0.04, 0.36, 0.84):
            parts.append(band(*post, t, 0.24, 0.3))
        for sy in (1.0, -1.0):
            leg = ((x, sy * 1.6, 0.89), (x, sy * 0.1, 4.55))
            parts.append(beam(*leg, 0.2, 0.24, up=(0, sy, 0)))
            parts.append(band(*leg, 0.04, 0.2, 0.24, up=(0, sy, 0)))
            parts.append(band(*leg, 0.93, 0.2, 0.24, up=(0, sy, 0)))
        parts.append(beam((x + 0.03, -1.12, 2.3), (x + 0.03, 1.12, 2.3), 0.16, 0.2, col=TIMBER_DARK))
        parts.append(beam((x + 0.03, -0.55, 3.5), (x + 0.03, 0.55, 3.5), 0.14, 0.18, col=TIMBER_DARK))
        # подшипник оси
        parts.append(box((0.34, 0.46, 0.34), at=(x, 0, AXLE_Z), col=IRON, bevel=0.03, seg=1, mat=METAL()))
        parts.append(cyl(0.12, 0.1, at=(x + 0.2, 0, AXLE_Z), col=IRON, seg=10, rot=(0, 90, 0), mat=METAL(), bevel=0.02))
        # боковой подкос
        brace = ((1.42, 0, 0.9), (x + 0.1, 0, 3.1))
        parts.append(beam(*brace, 0.16, 0.18, col=TIMBER_DARK, up=(0, 1, 0)))
        parts.append(shield(0.3, at=(x + 0.15, 0, 2.3), rot=(0, 90, 0)))
        return join(parts, "truss")

    right = truss()
    left = mirror(right)
    R.add(right, "truss_r")
    R.add(left, "truss_l")
    # вымпел на правой стойке
    R.add(cyl(0.03, 1.25, at=(0.8, 0, 5.55), col=TIMBER_DARK, seg=6), "truss_r")
    R.add(sphere(0.055, at=(0.8, 0, 6.2), col=ARMY_YELLOW, seg=8, mat=METAL()), "truss_r")
    R.add(pennant((0.8, -0.03, 5.6), 1.1, 0.5), "flag")

    # ----- рычаг -----
    def taper(y):
        return 1.0 - 0.45 * (max(-y, 0.0) / LONG)

    parts = []
    main = box((0.27, LONG + SHORT, 0.34), at=(0, (SHORT - LONG) * 0.5, 0), col=TIMBER, bevel=0.035, seg=2)
    for v in main.data.vertices:
        f = taper(v.co.y)
        v.co.x *= f
        v.co.z *= f
    parts.append(main)
    for y, wd in ((-0.42, 0.12), (0.42, 0.12), (SHORT - 0.1, 0.16), (-1.5, 0.08), (-2.5, 0.08), (-LONG + 0.1, 0.14)):
        f = taper(y)
        parts.append(box((0.27 * f + 0.04, wd, 0.34 * f + 0.04), at=(0, y, 0), col=IRON, bevel=0.012, seg=1, mat=METAL()))
    for k, col in enumerate((ARMY_YELLOW, ARMY_BLACK, ARMY_YELLOW, ARMY_BLACK)):
        y = -3.0 - 0.26 * k
        f = taper(y)
        parts.append(box((0.27 * f + 0.02, 0.26, 0.34 * f + 0.02), at=(0, y - 0.13, 0), col=col, bevel=0.006, seg=1))
    parts.append(spike((0, -LONG + 0.05, 0), (0, -LONG - 0.22, 0.07), 0.04, col=IRON, seg=6, mat=METAL()))
    parts.append(cyl(0.085, 2.06, col=IRON, seg=12, rot=(0, 90, 0), mat=METAL()))
    arm = join(parts, "arm")
    move(arm, at=(0, 0, AXLE_Z), rot=(COCK, 0, 0))
    R.add(arm, "arm")

    # ----- противовес -----
    c = Vector((hinge.x, hinge.y, hinge.z - 1.05))
    cw = [
        cyl(0.05, 1.0, at=hinge, col=IRON, seg=8, rot=(0, 90, 0), mat=METAL()),
        box((1.1, 1.0, 0.95), at=c, col=PLANK, bevel=0.03, seg=2),
        box((1.15, 1.05, 0.08), at=c + Vector((0, 0, 0.26)), col=IRON, bevel=0.012, seg=1, mat=METAL()),
        box((1.15, 1.05, 0.08), at=c + Vector((0, 0, -0.3)), col=IRON, bevel=0.012, seg=1, mat=METAL()),
        box((1.0, 0.9, 0.1), at=c + Vector((0, 0, 0.45)), col=TIMBER_DARK, bevel=0.01, seg=1),
        shield(0.34, at=c + Vector((0, 0.51, -0.02)), rot=(-90, 0, 0)),
        shield(0.34, at=c + Vector((0, -0.51, -0.02)), rot=(90, 0, 0)),
    ]
    for sx in (1.0, -1.0):
        cw.append(beam(hinge + Vector((sx * 0.44, 0, 0.04)), c + Vector((sx * 0.44, 0, 0.3)), 0.05, 0.12, col=IRON, mat=METAL(), bevel=0.01, up=(0, 1, 0)))
        for sy in (1.0, -1.0):
            cw.append(box((0.09, 0.09, 0.99), at=c + Vector((sx * 0.53, sy * 0.48, 0)), col=IRON, bevel=0.012, seg=1, mat=METAL()))
    for k, (dx, dy, r) in enumerate(((-0.27, -0.2, 0.3), (0.26, -0.22, 0.27), (0.0, 0.2, 0.32), (-0.3, 0.26, 0.22), (0.31, 0.25, 0.24))):
        cw.append(rock(r, at=c + Vector((dx, dy, 0.42)), col=mix(P.stone, P.stone_dark, 0.5 * (k % 2)), seed=k + 3, sub=1, scale=(1, 1, 0.8)))
    R.add(cw, "cw")

    # ----- праща и камень -----
    sling = []
    for sx in (1.0, -1.0):
        sling.append(limb(tip, pouch + Vector((sx * 0.2, 0.05, 0.0)), 0.02, col=P.rope, seg=6))
    sling.append(sphere(1.0, at=pouch, col=P.leather, scale=(0.3, 0.34, 0.09), seg=10))
    R.add(sling, "sling")
    R.add(rock(0.27, at=pouch + Vector((0, 0, 0.02)), col=P.stone_light, seed=11, sub=2, scale=(1, 1, 0.9)), "stone")

    R.build()
    anims(R)
    size(R)
    check(R, "attack", (0, 8, 12, 14, 20))
    check(R, "death", (20, 45))
    if show:
        shots(R, [
            ("front", dict(yaw=35, pitch=16)),
            ("side", dict(yaw=90, pitch=6)),
            ("back", dict(yaw=215, pitch=24)),
            ("walk", dict(yaw=60, pitch=14, action="walk", frame=9)),
            ("attack_mid", dict(yaw=75, pitch=10, action="attack", frame=9)),
            ("attack_release", dict(yaw=75, pitch=10, action="attack", frame=12)),
            ("attack_after", dict(yaw=75, pitch=10, action="attack", frame=16)),
            ("death", dict(yaw=35, pitch=30, action="death", frame=45)),
            ("top", dict(yaw=20, pitch=55, zoom=0.5)),
        ])
    return export("trebuchet", R.ob)


def anims(R):
    X = lambda v: (v, 0.0, 0.0)  # noqa: E731
    wheels = ("wheel_fr", "wheel_fl", "wheel_br", "wheel_bl")

    def flutter(n, amp=10.0, mult=2):
        return sample(n, lambda t: (0, 3 * wave(t, mult=mult, phase=0.2), amp * wave(t, mult=mult)), step=2)

    # ----- idle: взведён, противовес и вымпел покачиваются -----
    still = [(0, 1.0), (1, 1.0)]
    act = R.action("idle", 60, {
        "arm": sample(60, lambda t: X(0.5 * wave(t)), step=5),
        "cw": sample(60, lambda t: X(2.5 * wave(t, phase=-0.2)), step=5),
        "flag": flutter(60, 12.0, 3),
    })
    scale_keys(R, act, "stone", still + [(60, 1.0)])

    # ----- walk: колёса катятся (четверть оборота за цикл = 0.79 м), рама покачивается -----
    n = 24
    keys = {
        "frame": sample(n, lambda t: (0.9 * wave(t), 0.7 * wave(t, mult=2, phase=0.1), 0)),
        "frame.loc": sample(n, lambda t: (0, 0, 0.012 * abs(wave(t, phase=0.1)))),
        "arm": sample(n, lambda t: X(0.9 * wave(t, phase=-0.15))),
        "cw": sample(n, lambda t: (4.0 * wave(t, phase=-0.3), 2.0 * wave(t, mult=2), 0)),
        "truss_r": sample(n, lambda t: (0, 0.5 * wave(t, mult=2), 0)),
        "truss_l": sample(n, lambda t: (0, 0.5 * wave(t, mult=2), 0)),
        "flag": flutter(n, 16.0, 2),
    }
    for w in wheels:
        keys[w] = sample(n, lambda t: X(-90.0 * t))
    act = R.action("walk", n, keys)
    scale_keys(R, act, "stone", still + [(n, 1.0)])

    # ----- attack: бросок на 12-м кадре, потом рычаг возвращается и взводится -----
    n = 40
    arm_rot = curve([(0, 0), (3, 4), (14, -162), (17, -142), (20, -151), (23, -147), (38, 0), (40, 0)], loop=False)
    sling_w = curve([(0, -24), (4, -27), (7, -62), (12, -287), (15, -380), (19, -452), (22, -436), (25, -456), (28, -446), (31, -450), (34, -450), (38, -384), (40, -384)], loop=False)
    sway = curve([(0, 0), (8, 15), (12, 5), (15, -20), (19, 13), (23, -8), (27, 4), (31, 0), (40, 0)], loop=False)
    frames = range(n + 1)
    act = R.action("attack", n, {
        "arm": [(f, X(arm_rot(f))) for f in frames],
        "cw": [(f, X(-arm_rot(f) + sway(f))) for f in frames],
        "sling": [(f, X(sling_w(f) + 24.0 - arm_rot(f))) for f in frames],
        "frame": [(0, X(0)), (10, X(-1.2)), (14, X(2.6)), (17, X(-1.6)), (20, X(0.9)), (24, X(0)), (40, X(0))],
        "frame.loc": [(0, (0, 0, 0)), (14, (0, -0.07, 0.03)), (18, (0, 0.02, 0)), (24, (0, 0, 0)), (40, (0, 0, 0))],
        "truss_r": [(0, X(0)), (14, (0, 1.5, 0)), (18, (0, -0.8, 0)), (24, X(0)), (40, X(0))],
        "truss_l": [(0, X(0)), (14, (0, -1.5, 0)), (18, (0, 0.8, 0)), (24, X(0)), (40, X(0))],
        "flag": flutter(n, 14.0, 3),
    })
    scale_keys(R, act, "stone", [(0, 1.0), (12, 1.0), (13, 0.001), (36, 0.001), (39, 1.0), (40, 1.0)])

    # ----- death: стойки расходятся, рычаг и противовес падают, колесо отлетает -----
    z_arm = -2.93
    act = R.action("death", 45, {
        "frame": [(0, X(0)), (4, (-1.5, 2, 0)), (8, (1, -2, 0)), (20, (-1, 4, 0)), (24, (-1, 3, 0)), (45, (-1, 3, 0))],
        "frame.loc": [(0, (0, 0, 0)), (20, (0, 0, -0.03)), (45, (0, 0, -0.03))],
        "truss_r": [(0, X(0)), (6, (0, 3, 0)), (20, (6, 62, 0)), (23, (6, 58, 0)), (26, (6, 62, 0)), (45, (6, 62, 0))],
        "truss_l": [(0, X(0)), (6, (0, -3, 0)), (22, (-8, -24, 0)), (26, (-8, -21, 0)), (30, (-8, -23, 0)), (45, (-8, -23, 0))],
        "flag": [(0, (0, 0, 0)), (10, (0, 0, 30)), (20, (0, 40, -20)), (45, (0, 60, -10))],
        "arm": [(0, X(0)), (6, X(3)), (16, (-30, 6, 4)), (22, (-36, 9, 6)), (25, (-34, 9, 6)), (28, (-36, 9, 6)), (45, (-36, 9, 6))],
        "arm.loc": [(0, (0, 0, 0)), (6, (0, 0, -0.1)), (16, (-0.1, 0.3, z_arm * 0.75)), (22, (-0.15, 0.4, z_arm)), (25, (-0.15, 0.4, z_arm + 0.08)), (28, (-0.15, 0.4, z_arm)), (45, (-0.15, 0.4, z_arm))],
        "cw": [(0, X(0)), (10, X(-20)), (22, (20, -14, 0)), (26, (26, -18, 0)), (45, (26, -18, 0))],
        "sling": [(0, X(0)), (16, X(20)), (24, X(28)), (45, X(28))],
        "wheel_fr": [(0, X(0)), (8, (0, 6, 0)), (20, (0, 87, 20)), (23, (0, 80, 20)), (26, (0, 87, 20)), (45, (0, 87, 20))],
        "wheel_fr.loc": [(0, (0, 0, 0)), (8, (0.05, 0, 0)), (20, (0.6, 0.35, -0.2)), (45, (0.6, 0.35, -0.2))],
        "wheel_bl": [(0, X(0)), (20, (0, -14, 0)), (45, (0, -14, 0))],
        "wheel_fl": [(0, X(0)), (20, (0, -10, 0)), (45, (0, -10, 0))],
    })
    scale_keys(R, act, "stone", still + [(45, 1.0)])
