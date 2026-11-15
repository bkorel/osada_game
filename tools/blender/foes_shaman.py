"""Шаман Орды: сутулый тощий орк в рваной мантии до земли, череп зверя с рогами, посох с зелёным огнём.

Навершие в стойке садится в точку света из Defs: кость hand_r, смещение (0, 1.05, -0.2)
в осях фигуры (вверх +Y, вперёд −Z). Свет не крутится вместе с костью, только с разворотом
фигуры, поэтому в покое посох почти вертикален, а покачивание маленькое.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403

GLOW = (0.28, 0.95, 0.38)   # тот же sRGB, что Color посоха в Defs
ROBE = "#2a221c"
ROBE_DARK = "#120f0c"
WOOD = "#3a2818"


def _along(ob, direction, at):
    """Повернуть деталь, построенную вдоль +Z, в направлении direction и сдвинуть в at."""
    quat = Vector((0, 0, 1)).rotation_difference(Vector(direction).normalized())
    ob.data.transform(Matrix.Translation(Vector(at)) @ quat.to_matrix().to_4x4())
    return ob


def shaman_staff(L, butt, corr):
    """Посох: хват в нуле, древко вдоль +Y, навершие у (0, L, 0) плюс поправка corr.

    Поправка — доли миллиметров-сантиметров, которыми дотягиваем кристалл ровно до света:
    обратная кинематика кисти не гарантирует, что +Y хвата ляжет на вектор без остатка.
    """
    tip = Vector((corr[0], L + corr[1], corr[2]))
    d = tip.normalized()
    tail = -Vector((0.0, 1.0, 0.0)) * butt
    x = d.cross(Vector((0.0, 0.0, 1.0)))
    if x.length < 1e-4:
        x = Vector((1.0, 0.0, 0.0))
    x.normalize()
    z = x.cross(d)
    gem = glow("shaman_staff", GLOW, 6.0)
    core = glow("shaman_core", (0.86, 1.0, 0.9), 10.0)
    wisp = glow("shaman_wisp", GLOW, 3.2)
    parts = [
        tube([tail, Vector((0.0, -butt * 0.45, 0.0)), Vector((0.0, 0.0, 0.0)),
              Vector((0.0, L * 0.48, 0.0)), tip - d * 0.08],
             [0.034, 0.040, 0.032, 0.026, 0.018], col=WOOD, seg=8, smooth=50),
        cyl(0.046, 0.18, at=(0.0, 0.02, 0.0), col=HIDE, seg=8, rot=(90, 0, 0)),
        cyl(0.040, 0.045, at=(0.0, 0.16, 0.0), col=P.bone, seg=8, rot=(90, 0, 0)),
        cyl(0.034, 0.035, at=(0.0, L * 0.62, 0.0), col=P.bone, seg=8, rot=(90, 0, 0)),
        sphere(0.040, at=tuple(tail), col=P.bone, seg=8, scale=(1.0, 0.8, 1.0)),
    ]
    # наросты и связки костей — посох не гладкая палка
    for y, ang, ln in ((-butt * 0.42, 40, 0.07), (L * 0.28, 160, 0.055), (L * 0.48, -30, 0.06)):
        p = Vector((0.0, y, 0.0))
        side = Vector((math.cos(math.radians(ang)), 0.15, math.sin(math.radians(ang)))).normalized()
        parts.append(tube([p, p + side * ln], [0.012, 0.006], col=P.bone, seg=5))
        parts.append(sphere(0.014, at=p + side * (ln + 0.01), col=mix(P.bone, "#000000", 0.25), seg=5))
    # череп-оправа под кристаллом
    cup = tip - d * 0.095
    parts.append(sphere(0.058, at=tuple(cup), col=P.bone, seg=10, scale=(0.85, 1.15, 0.72)))
    parts.append(sphere(0.016, at=tuple(cup + d * 0.04 + x * 0.022), col="#14110e", seg=6))
    parts.append(sphere(0.016, at=tuple(cup + d * 0.04 - x * 0.022), col="#14110e", seg=6))
    for sx in (-1.0, 1.0):
        parts.append(spike(cup + x * 0.03 * sx + z * 0.02, cup + x * 0.07 * sx + z * 0.055 + d * 0.02, 0.012, col=P.bone, seg=5))
        parts.append(spike(cup + x * 0.04 * sx - d * 0.01, tip + x * 0.05 * sx - d * 0.01, 0.010, col=mix(P.bone, "#000000", 0.15), seg=5))
    gem_ob = lathe([(0.0, -0.055), (0.028, -0.03), (0.052, 0.0), (0.046, 0.045), (0.022, 0.09), (0.0, 0.125)],
                   col="#8dff96", seg=7, mat=gem, smooth=30)
    parts.append(_along(gem_ob, d, tip + d * 0.01))
    parts.append(sphere(0.032, at=tuple(tip), col="#eaffea", seg=8, mat=core))
    for i in range(5):
        a = TAU * i / 5.0 + 0.4
        wd = (x * math.cos(a) + z * math.sin(a))
        flame = lathe([(0.0, 0.0), (0.022, 0.02), (0.016, 0.055), (0.0, 0.09)], col="#b6ffb0", seg=5, mat=wisp, smooth=180)
        parts.append(_along(flame, (wd * 0.65 + d * 0.75).normalized(), tip + wd * 0.045 + d * 0.02))
    return join(parts, "staff")


def bone_charm():
    """Связка костей в левой руке: хват в нуле, висит вдоль +Y."""
    return join([
        cyl(0.008, 0.10, at=(0.0, 0.06, 0.0), col=P.rope, seg=6, rot=(90, 0, 0)),
        sphere(0.046, at=(0.0, 0.16, 0.0), col=P.bone, seg=8, scale=(0.82, 1.2, 0.75)),
        sphere(0.012, at=(0.016, 0.195, 0.012), col="#14110e", seg=5),
        sphere(0.012, at=(-0.016, 0.195, 0.012), col="#14110e", seg=5),
        spike((0.0, 0.15, 0.02), (0.045, 0.21, 0.05), 0.011, col=P.bone, seg=5),
        spike((0.0, 0.15, 0.02), (-0.045, 0.21, 0.05), 0.011, col=P.bone, seg=5),
        cyl(0.011, 0.13, at=(0.02, 0.12, -0.015), col=mix(P.bone, "#000000", 0.12), seg=5, rot=(78, 24, 60)),
        cyl(0.009, 0.11, at=(-0.015, 0.10, 0.02), col=P.bone, seg=5, rot=(70, -40, 20)),
        sphere(0.018, at=(0.0, 0.24, 0.0), col=mix(P.bone, "#000000", 0.2), seg=5),
    ], "charm")


def shaman():
    reset()
    skin, dark, pale = "#5c8c38", "#3f6626", "#79a548"
    b = Foe("shaman", hip=0.90, knee=0.49, ankle=0.07, leg_w=0.10, leg_r=(0.078, 0.060, 0.046),
            waist=1.00, chest=1.24, shoulder=1.42, neck=1.50, torso_r=(0.135, 0.162, 0.148), torso_flat=0.72,
            shoulder_w=0.22, arm=(0.30, 0.28), arm_r=(0.048, 0.040, 0.034), arm_out=18.0, hand_r=0.058,
            head_r=0.162, head_z=1.66, head_scale=(0.90, 1.14, 0.94), foot=(0.105, 0.27, 0.075),
            lean=22.0, head_fwd=0.08, neck_r=0.058,
            skin=skin, torso=skin, legs=skin, boots=HIDE, hands=skin)
    s, J = b.s, b.J
    hr, w = s["head_r"], s["waist"]
    fl = s["torso_flat"]

    # --- тело: тощее, рост считается до убора и посоха ---
    b.pelvis(col=HIDE, h=0.11)
    b.torso(col=skin, prof=[(0.125, -0.04), (0.135, 0.0), (0.155, s["chest"] - w), (0.150, s["shoulder"] - w - 0.04),
                            (0.118, s["shoulder"] - w + 0.03), (0.07, s["neck"] - w - 0.02), (0.0, s["neck"] - w)])
    for side in ("l", "r"):
        b.add(sphere(0.055, at=J["shoulder_" + side], col=skin, seg=8), "arm_" + side)
    b.add(sphere(1.0, at=b.tp(0.0, -0.09, s["shoulder"] - 0.04), col=dark, scale=(0.16, 0.07, 0.08), seg=8), "chest")
    b.neck(col=skin)
    b.skull(col=skin)
    b.limbs(arm=skin, fore=skin, thigh=skin, shin=skin)
    b.hands(col=skin, fingers=4, nail=mix(P.bone, dark, 0.35))
    b.feet(col=HIDE)
    b.mark()

    # --- лицо орка под маской: уши, клыки, челюсть ---
    b.add(sphere(1.0, at=b.hd(0.0, 0.04, -0.075), col=skin, scale=(0.145, 0.15, 0.09), seg=10), "head")
    b.add(sphere(1.0, at=b.hd(0.0, 0.11, -0.09), col=pale, scale=(0.10, 0.07, 0.045), seg=8), "head")
    for sx in (-1.0, 1.0):
        ear = lathe([(0.045, 0.0), (0.034, 0.05), (0.0, 0.15)], col=skin, seg=6, scale=(1.0, 0.28, 1.0), smooth=180)
        b.add(move(ear, at=b.hd(sx * hr * 1.05, -0.02, 0.02), rot=(0, sx * 62, -sx * 18)), "head")
        b.add(chain([b.hd(sx * 0.055, 0.145, -0.085), b.hd(sx * 0.07, 0.175, -0.02), b.hd(sx * 0.055, 0.16, 0.04)],
                    [0.022, 0.016, 0.004], col=P.bone, seg=6), "head")

    # --- маска: череп зверя. Рога — главный силуэт сверху, поэтому шире плеч и загнуты вверх ---
    mask = b.hd(0.0, 0.085, 0.005)
    b.add(sphere(0.145, at=mask, col=P.bone, seg=12, scale=(0.92, 1.28, 0.82)), "head")
    snout = [b.hd(0.0, 0.15, -0.015), b.hd(0.0, 0.21, -0.035), b.hd(0.0, 0.27, -0.05)]
    b.add(tube(snout, [0.055, 0.042, 0.022], col=P.bone, seg=8), "head")
    b.add(sphere(0.011, at=b.hd(0.012, 0.25, -0.04), col="#1a1612", seg=5), "head")
    b.add(sphere(0.011, at=b.hd(-0.012, 0.25, -0.04), col="#1a1612", seg=5), "head")
    for i in range(4):
        t = (i - 1.5) * 0.016
        b.add(spike(b.hd(t, 0.25, -0.055), b.hd(t * 1.1, 0.27, -0.03), 0.007, col=P.bone, seg=4), "head")
    eye_mat = glow("shaman_eye", (0.20, 0.82, 0.30), 2.2)
    for sx in (-1.0, 1.0):
        socket = b.hd(sx * 0.055, 0.175, 0.02)
        b.add(sphere(0.028, at=socket, col="#14110e", seg=8), "head")
        b.add(sphere(0.016, at=socket + Vector((0.0, 0.012, 0.0)), col="#9dff72", seg=6, mat=eye_mat), "head")
        # рог: вбок и вверх, чуть назад — сверху читается шире плеч, посох впереди не задевает
        b.add(chain([
            b.hd(sx * 0.09, 0.04, 0.08),
            b.hd(sx * 0.22, -0.02, 0.16),
            b.hd(sx * 0.36, -0.04, 0.28),
            b.hd(sx * 0.30, 0.02, 0.40),
        ], [0.038, 0.030, 0.020, 0.006], col=mix(P.bone, "#000000", 0.08), seg=6), "head")
    b.add(spike(b.hd(0.0, -0.02, 0.12), b.hd(0.0, -0.04, 0.28), 0.022, col=P.bone, seg=5), "head")

    # --- мантия: низ до земли с разрезом спереди (ноги шагают в разрез), верх — открытая шкура ---
    hem = 0.50
    length = w - 0.12
    skirt = lathe([(hem, -length), (0.38, -length * 0.55), (0.28, -length * 0.22), (0.22, 0.0)],
                  col=ROBE, seg=20, smooth=180, cap=False)
    ragged(skirt, length * 0.14, seed=4)
    cut(skirt, lambda c, n: c.y > 0.0 and abs(math.atan2(c.x, max(c.y, 1e-4))) < math.radians(36))
    paint_faces(skirt, lambda c, n: ROBE_DARK if c.z < -length * 0.62 else None)
    b.add(move(skirt, at=(0.0, 0.0, w - 0.02)), "hips")
    belt = lathe([(0.20, -0.02), (0.218, 0.0), (0.20, 0.02)], col=P.leather_dark, seg=14, scale=(1.0, 0.9, 1.0), cap=False)
    b.add(move(belt, at=(0.0, 0.02, w + 0.01)), "hips")
    b.add(sphere(0.038, at=(0.0, 0.20, w - 0.01), col=P.bone, seg=8, scale=(0.85, 1.05, 0.8)), "hips")
    vest_h = s["shoulder"] - w
    # верх закрывает спину и заходит на подол, иначе на пояснице остаётся голая кожа
    vest = lathe([(0.24, -0.18), (0.22, 0.0), (0.20, vest_h * 0.5), (0.17, vest_h * 0.88), (0.09, vest_h + 0.02)],
                 col=ROBE, seg=16, scale=(1.05, 0.92, 1.0), smooth=180, cap=False)
    cut(vest, lambda c, n: c.y > 0.02 and abs(math.atan2(c.x, max(c.y, 1e-4))) < math.radians(48))
    ragged(vest, 0.045, seed=6)
    b.add(move(vest, at=J["waist"], rot=(-s["lean"], 0, 0)), "chest")
    cape = lathe([(0.32, -0.62), (0.26, -0.28), (0.18, 0.0), (0.08, 0.05)], col=ROBE_DARK, seg=14, scale=(1.15, 0.55, 1.0), smooth=180, cap=False)
    cut(cape, lambda c, n: c.y > -0.02)
    ragged(cape, 0.08, seed=9)
    b.add(move(cape, at=J["shoulders"] + Vector((0.0, -0.06, -0.02)), rot=(-s["lean"] + 6, 0, 0)), "chest")

    # перья и плоские кости на плечах — уже рогов, чтобы сверху побеждал череп
    for side, sx in (("l", -1.0), ("r", 1.0)):
        pos = J["shoulder_" + side] + Vector((sx * 0.015, -0.045, 0.035))
        rib = lathe([(0.085, 0.0), (0.05, 0.02), (0.0, 0.035)], col=mix(P.bone, "#000000", 0.18), seg=8, smooth=60, scale=(1.2, 0.45, 1.0))
        b.add(move(rib, at=pos, rot=(68, sx * 18, sx * 12)), "chest")
        cols = (ROBE_DARK, "#3a2a24", P.bone, OCHRE, "#241814", "#4a3030")
        for i in range(6):
            ang = -48 + i * 16
            d = rotm((ang * 0.22, sx * 18, 0)) @ Vector((sx * 0.35, -0.45, 0.8)).normalized()
            b.add(spike(pos + d * 0.015, pos + d * (0.14 + (i % 3) * 0.028), 0.009 + (i % 2) * 0.003, col=cols[i], seg=4), "chest")
        el, wrs = J["elbow_" + side], J["wrist_" + side]
        b.add(band(el.lerp(wrs, 0.15), el.lerp(wrs, 0.85), s["arm_r"][1] * 1.35, s["arm_r"][2] * 1.45, col=HIDE, seg=8), "fore_" + side)
        if side == "r":
            sh = J["shoulder_r"]
            b.add(band(sh.lerp(el, 0.35), sh.lerp(el, 0.48), s["arm_r"][0] * 1.15, s["arm_r"][0] * 1.1, col=OCHRE, seg=8), "arm_r")
            b.add(band(sh.lerp(el, 0.62), sh.lerp(el, 0.74), s["arm_r"][0] * 1.05, s["arm_r"][0] * 1.0, col=OCHRE, seg=8), "arm_r")
        kn, an = J["knee_" + side], J["ankle_" + side]
        b.add(band(an, an.lerp(kn, 0.55), s["leg_r"][2] * 1.45, s["leg_r"][1] * 1.25, col=HIDE, seg=8), "shin_" + side)
    # ожерелье из зубов в разрезе мантии
    for i in range(5):
        a = math.radians(-36 + i * 18)
        p0 = b.surf(math.degrees(a) * 0.55, s["chest"] + 0.02, 1.06)
        p1 = p0 + Vector((math.sin(a) * 0.02, math.cos(a) * 0.05, -0.055))
        b.add(spike(p0, p1, 0.010, col=P.bone, seg=4), "chest")

    # --- стойка, затем длина посоха под свет ---
    # Кисть отведена вправо: древко почти отвесно и стоит справа от ноги, не перед лицом.
    # Наклон задаёт только смещение света (вперёд на 0.2 м при подъёме 1.05 м).
    base = dict(hip=(0.0, 0.0, -0.05), spine=(-16.0, 4.0, -3.0), chest=(-4.0, 0.0, 0.0), head=(6.0, 0.0, -4.0),
                foot_l=(-0.04, 0.05, 0, 0, 6), foot_r=(0.055, -0.02, 0, 0, -6),
                pole_l=(-0.85, -0.3, -0.4))
    # локоть вниз и чуть назад — рука опирается на посох, а не задирается к рогам
    base["pole_r"] = b.to_chest(base, v=(0.35, -0.45, -1.0))
    base["hand_r"] = b.to_chest(base, pt=(0.58, 0.06, 1.00), side="r")
    base["hand_l"] = b.to_chest(base, pt=(-0.32, 0.18, 0.96), side="l")
    base["aim_l"] = b.to_chest(base, v=(-0.15, 0.15, -0.95))
    base["up_l"] = b.to_chest(base, v=(-1.0, 0.1, 0.15))

    aim_w = Vector((0.02, 0.06, 1.0)).normalized()
    # +Z хвата смотрит влево: костяшки правой руки наружу, ладонь к посоху
    up_w = Vector((-0.85, 0.45, 0.08)).normalized()
    sc = 1.9 / b.height(b.pose(base))
    L, corr = 1.0, Vector((0.0, 0.0, 0.0))
    palm = Vector((0.0, 0.0, 1.0))
    for _ in range(3):
        delta = Vector((0.0, 0.2 / sc, 1.05 / sc))
        for _i in range(8):
            base["aim_r"] = b.to_chest(base, v=tuple(aim_w))
            base["up_r"] = b.to_chest(base, v=tuple(up_w))
            D = b.fk(b.pose(base))
            palm = D["hand_r"] @ J["hand_r"]
            wrist = D["hand_r"] @ J["wrist_r"]
            vec = wrist + delta - palm
            L = max(vec.length, 0.25)
            aim_w = vec.normalized()
        base["aim_r"] = b.to_chest(base, v=tuple(aim_w))
        base["up_r"] = b.to_chest(base, v=tuple(up_w))
        D = b.fk(b.pose(base))
        palm = D["hand_r"] @ J["hand_r"]
        wrist = D["hand_r"] @ J["wrist_r"]
        L = max((wrist + delta - palm).length, 0.25)
        got = D["hand_r"] @ (J["hand_r"] + b.grip_R["r"] @ Vector((0.0, L, 0.0)))
        err = (wrist + delta) - got
        corr = (D["hand_r"].to_3x3() @ b.grip_R["r"]).inverted() @ err
        sc = 1.9 / b.height(b.pose(base))
    # оковка чуть выше земли, чтобы в стойке зажим «не уходить под пол» не дёргал кисть
    clear_z = 0.03 / sc + 0.04
    butt = (palm.z - clear_z) / max(aim_w.z, 0.35)
    butt = min(max(butt, 0.35), 1.55)

    b.equip(shaman_staff(L, butt, corr), "r")
    b.equip(bone_charm(), "l")
    b.build()

    # --- анимации. Направление посоха держим в мире: тогда навершие не сходит со света при дыхании ---
    hx, hy, hz = base["hand_r"]
    lx, ly, lz = base["hand_l"]

    def world_aim(q, wobble):
        d = (aim_w + Vector(wobble)).normalized()
        q["aim_r"] = b.to_chest(q, v=tuple(d))
        q["up_r"] = b.to_chest(q, v=tuple(up_w))

    def idle(f):
        t = f / 48.0
        br = math.sin(TAU * t)
        q = dict(base)
        q["hip"] = (0.01 * math.sin(TAU * t), 0.0, -0.05 - 0.01 * br)
        q["spine"] = (-16.0 - 1.6 * br, 4.0, -3.0 + 2.2 * math.sin(TAU * t))
        q["chest"] = (-4.0 + 1.2 * br, 0.0, 0.0)
        q["head"] = (6.0 + 1.4 * br, 0.0, -4.0 + 4.0 * math.sin(TAU * t + 0.6))
        world_aim(q, (0.03 * math.sin(TAU * t + 0.4), 0.025 * br, 0.0))
        q["hand_r"] = (hx, hy + 0.008 * br, hz + 0.01 * br)
        q["hand_l"] = (lx + 0.01 * math.sin(TAU * t), ly, lz + 0.014 * br)
        return q
    b.act("idle", 48, idle)

    def warms(q, ph):
        c = math.cos(TAU * ph)
        world_aim(q, (0.04 * c, 0.03 * math.sin(TAU * ph), 0.0))
        q["hand_r"] = (hx + 0.015 * c, hy - 0.03 * c, hz + 0.012 * abs(c))
        q["hand_l"] = (lx - 0.04 * c, ly + 0.04 * c, lz + 0.02 * c)
        q["aim_l"] = b.to_chest(q, v=(-0.15 - 0.1 * c, 0.3, -0.9))

    # speed 3.4 и pace 1.7: клип играет вдвое быстрее 30 кадр/с, шаг подобран без скольжения стопы
    N, DUTY = 24, 0.62
    step = 3.4 * (N / 30.0) / 2.0 * DUTY / sc
    b.act("walk", N, b.walk_fn(base, n=N, step=step, lift=0.08, duty=DUTY, drop=0.03, bob=0.02, sway=0.025,
                               yaw=5, roll=2.5, lean=3, twist=4, toe=18, heel=8, arms=warms, nod=3))

    def palm_off(overrides, side, world_off):
        q = dict(base)
        q.update(overrides)
        D = b.fk(b.pose(q))
        shoulder = D["chest"] @ J["shoulder_" + side]
        return b.to_chest(q, pt=tuple(shoulder + Vector(world_off)), side=side)

    # Замах сбоку от головы: рука остаётся справа, посох поднимается и опускается, не через рога.
    raise_body = dict(hip=(0.01, -0.04, -0.03), spine=(-8.0, 2.0, -6.0), chest=(4.0, 0.0, 0.0), head=(2.0, 0.0, 4.0))
    hit_body = dict(hip=(0.0, 0.08, -0.07), spine=(-18.0, 2.0, 6.0), chest=(-2.0, 0.0, 0.0), head=(10.0, 0.0, -6.0),
                    foot_l=(-0.04, 0.16, 0, 0, 4), foot_r=(0.05, -0.04, 0, -4, -6))
    aim_up = b.to_chest(dict(base, **raise_body), v=(0.22, 0.06, 1.0))
    # опускание чуть вперёд, но ось посоха остаётся справа от черепа
    aim_hit = b.to_chest(dict(base, **hit_body), v=(0.34, 0.14, 0.92))
    up_raise = b.to_chest(dict(base, **raise_body), v=tuple(up_w))
    up_hit = b.to_chest(dict(base, **hit_body), v=tuple(up_w))
    hand_up = palm_off(raise_body, "r", (0.40, 0.02, 0.40))
    hand_hit = palm_off(hit_body, "r", (0.48, 0.10, 0.04))
    left_up = palm_off(raise_body, "l", (-0.08, 0.12, 0.28))

    HIT = 10
    k = Keys(base, [
        (0, {}),
        (7, dict(raise_body, hand_r=hand_up, aim_r=aim_up, up_r=up_raise, hand_l=left_up,
                 aim_l=b.to_chest(dict(base, **raise_body), v=(-0.2, 0.15, 0.55))), "out"),
        (HIT, dict(hit_body, hand_r=hand_hit, aim_r=aim_hit, up_r=up_hit,
                   hand_l=(lx - 0.06, ly + 0.06, lz + 0.04)), "in"),
        (14, dict(hip=(-0.01, 0.08, -0.06), spine=(-16.0, 0.0, 6.0), head=(12.0, 0.0, -4.0),
                  hand_r=hand_hit, aim_r=aim_hit, up_r=up_hit)),
        (20, R()),
    ])
    b.act("attack", 20, k)

    b.act("death", 34, b.death_keys(
        base, n=34, t_fall=17, head=(-8, 4, 18), spin=11,
        lay_r=((0.92, 0.28, 0.06), (0.05, 0.12, 1.0)),
        lay_l=((-0.7, 0.25, -0.1), (0.0, 0.2, 1.0)),
        arms=((((-48, -68, 8), (22, 0, 0), (0, 0, 0)), ((-36, 58, -8), (20, 0, 0), (0, 0, 0)))),
        legs=((((6, 0, -10), (-8, 0, 0), (-16, 0, -6)), ((20, 0, 12), (-36, 0, 0), (-14, 0, 8)))),
    ), ground=True)

    finish(b, 1.9, base)
    views(b, HIT, walk_f=(0, 8))
    b.export(b.info["scale"])
    report(b, "attack hit f%d" % HIT)

    # где кристалл в стойке относительно кости hand_r, уже в метрах и осях фигуры
    sc = b.info["scale"]
    D = b.fk(b.pose(base))
    wrist = D["hand_r"] @ J["wrist_r"]
    tip = Vector((corr.x, L + corr.y, corr.z))
    got = D["hand_r"] @ (J["hand_r"] + b.grip_R["r"] @ tip)
    off = (got - wrist) * sc
    head = D["head"] @ J["head"]
    foot = D["foot_r"] @ J["ankle_r"]
    print("STAFF crystal vs hand_r, figure m (x right, y up, z = -forward): (%.3f, %.3f, %.3f) | L %.2f butt %.2f corr %.3f" % (
        off.x, off.z, -off.y, L, butt, corr.length))
    print("PLACE figure m palm (%.2f, %.2f, %.2f) crystal (%.2f, %.2f, %.2f) head (%.2f, %.2f, %.2f) ankle_r (%.2f, %.2f, %.2f)" % (
        palm.x * sc, palm.z * sc, -palm.y * sc, got.x * sc, got.z * sc, -got.y * sc,
        head.x * sc, head.z * sc, -head.y * sc, foot.x * sc, foot.z * sc, -foot.y * sc))
    hit_q = dict(base, **hit_body, hand_r=hand_hit, aim_r=aim_hit, up_r=up_hit)
    Dh = b.fk(b.pose(hit_q))
    ph, hh = Dh["hand_r"] @ J["hand_r"], Dh["head"] @ J["head"]
    print("HIT figure m palm (%.2f, %.2f, %.2f) head (%.2f, %.2f, %.2f)" % (
        ph.x * sc, ph.z * sc, -ph.y * sc, hh.x * sc, hh.z * sc, -hh.y * sc))
