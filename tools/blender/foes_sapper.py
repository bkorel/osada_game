"""Сапёр осаждающих: капюшон, кожаный фартук, в охапке пороховой бочонок с тлеющим фитилём. Бегает."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import *  # noqa: E402,F401,F403

KR, KH = 0.2, 0.46   # радиус и высота бочонка


def keg():
    """Бочонок: центр в нуле, ось +Z. Клёпки, обручи, жёлтая полоса, фитиль с искрой."""
    M = METAL()
    body = lathe([(KR * 0.8, -KH / 2), (KR * 0.95, -KH * 0.3), (KR, 0.0), (KR * 0.95, KH * 0.3), (KR * 0.8, KH / 2)], col=P.wood, seg=14, smooth=60)

    def staves(c, n):
        if abs(n.z) > 0.9:
            return P.wood_dark
        if abs(c.z) < KH * 0.12:
            return YELLOW
        return P.wood if int(math.floor(math.degrees(math.atan2(c.x, c.y)) / 25.72)) % 2 else mix(P.wood, P.wood_light, 0.6)
    paint_faces(body, staves)
    parts = [body]
    for z, r in ((-KH * 0.36, KR * 0.925), (KH * 0.36, KR * 0.925), (-KH * 0.16, KR * 0.99), (KH * 0.16, KR * 0.99)):
        parts.append(lathe([(r + 0.006, z - 0.02), (r + 0.016, z), (r + 0.006, z + 0.02)], col=BLACK, seg=14, mat=M, cap=False, smooth=40))
    parts.append(cyl(0.03, 0.03, at=(0.05, 0, KH / 2), col=P.brass, seg=8, mat=M))
    parts.append(tube([(0.05, 0, KH / 2), (0.055, 0.0, KH / 2 + 0.08), (0.09, 0.02, KH / 2 + 0.15), (0.15, 0.03, KH / 2 + 0.16), (0.19, 0.03, KH / 2 + 0.12)], 0.013, col=P.rope, seg=5, smooth=60))
    tip = Vector((0.2, 0.03, KH / 2 + 0.11))
    parts.append(sphere(0.04, at=tip, col="#ffe27a", seg=8, mat=glow("fuse", "#ffd35a", 4.0)))
    for d in ((1, 0, 0.3), (0.2, 0.9, 0.5), (0.3, -0.8, 0.6), (0.5, 0.1, 1.0), (0.9, 0.3, -0.6)):
        d = Vector(d).normalized()
        parts.append(spike(tip + d * 0.02, tip + d * 0.1, 0.014, col="#ff7a1c", seg=4, mat=glow("fuse_spark", "#ff7a1c", 3.0)))
    return join(parts, "keg")


def sapper():
    reset()
    skin = "#d9a27c"
    tunic = "#34333b"
    b = Foe("sapper", hip=0.9, shoulder_w=0.255, torso_r=(0.18, 0.225, 0.2), torso_flat=0.78, arm_r=(0.085, 0.07, 0.06),
            leg_r=(0.112, 0.085, 0.066), hand_r=0.085, head_r=0.185, head_z=1.74, foot=(0.135, 0.3, 0.105), lean=6.0, head_fwd=0.01,
            skin=skin, torso=tunic, legs="#4a3d33", boots=P.leather_dark, hands=P.leather)
    s, J = b.s, b.J
    hr, w = s["head_r"], s["waist"]
    wr, cr, sr = s["torso_r"]
    fl = s["torso_flat"]
    M = METAL()

    # --- тело ---
    b.pelvis(col=tunic)
    b.torso(col=tunic)
    b.neck()
    b.skull()
    b.limbs(arm=tunic, thigh="#4a3d33")
    b.hands(col=P.leather, fingers=4)
    b.feet(col=P.leather_dark)
    skirt = lathe([(wr * 1.34, -0.3), (wr * 1.2, -0.14), (wr * 1.08, 0.0)], col=tunic, seg=18, scale=(1.0, fl * 1.03, 1.0), smooth=180, cap=False)
    ragged(skirt, 0.04, seed=6)
    b.add(move(skirt, at=(0, 0, w - 0.02)), "hips")

    # --- капюшон жёлтый с хвостом, чёрная пелерина ---
    hc = b.hd(0, -0.035, 0.03)
    hs = Vector((1.0, 1.06, 1.08))
    fdir = Vector((0, 1.0, -0.12)).normalized()
    open_a = math.radians(47)
    hood = sphere(hr * 1.2, at=hc, col=YELLOW, scale=tuple(hs), seg=18)
    cut(hood, lambda c, n: Vector(((c.x - hc.x) / hs.x, (c.y - hc.y) / hs.y, (c.z - hc.z) / hs.z)).normalized().dot(fdir) > math.cos(open_a))
    b.add(hood, "head")
    b.mark()
    uu = fdir.cross(Vector((1, 0, 0))).normalized()
    ring = []
    for i in range(13):
        t = TAU * i / 12.0
        d = fdir * math.cos(open_a) + (Vector((1, 0, 0)) * math.cos(t) + uu * math.sin(t)) * math.sin(open_a)
        ring.append(hc + Vector((d.x * hs.x, d.y * hs.y, d.z * hs.z)) * hr * 1.2)
    b.add(tube(ring, 0.028, col=mix(YELLOW, "#7a4a00", 0.35), seg=6, caps=False, smooth=180), "head")
    b.add(tube([b.hd(0, -hr * 0.2, hr * 1.0), b.hd(0, -hr * 0.75, hr * 1.42), b.hd(0, -hr * 1.5, hr * 1.2), b.hd(0.02, -hr * 1.85, hr * 0.4), b.hd(0.04, -hr * 1.95, -hr * 0.5)], [0.15, 0.11, 0.075, 0.05, 0.015], col=YELLOW, seg=8, smooth=180), "head")
    b.add(sphere(hr * 1.02, at=b.hd(0, 0.01, -0.01), col="#1c1a1e", scale=(0.98, 0.9, 1.0), seg=12), "head")   # тень под капюшоном
    face = sphere(hr * 0.86, at=b.hd(0, 0.065, -0.02), col=skin, scale=(0.92, 0.9, 1.0), seg=14)
    paint_faces(face, lambda c, n: BLACK if c.z < J["head"].z - 0.05 else None)                              # платок на лице
    b.add(face, "head")
    for sx in (-1.0, 1.0):
        eye = b.hd(sx * 0.062, 0.065 + hr * 0.75, 0.02)
        b.add(sphere(0.026, at=eye, col=P.white, seg=8), "head")
        b.add(sphere(0.014, at=eye + Vector((0, 0.02, 0)), col=P.black, seg=6), "head")
        b.add(box((0.07, 0.03, 0.02), at=eye + Vector((0, 0.008, 0.04)), col="#3a2a20", bevel=0.007, seg=1, rot=(0, sx * 16, 0)), "head")
    b.add(sphere(0.03, at=b.hd(0, 0.065 + hr * 0.8, -0.055), col=BLACK, seg=8, scale=(0.9, 1.1, 1.0)), "head")
    cape = lathe([(sr * 1.6, -0.16), (sr * 1.42, -0.08), (sr * 1.0, 0.03), (0.13, 0.1), (0.12, 0.14)], col=YELLOW, seg=16, scale=(1.0, 0.9, 1.0), smooth=180, cap=False)
    ragged(cape, 0.06, seed=8)
    paint_faces(cape, lambda c, n: BLACK if c.z < -0.09 else None)
    b.add(move(cape, at=J["shoulders"], rot=(-s["lean"], 0, 0)), "chest")

    # --- кожаный фартук, пояс с инструментом ---
    ap = lathe([(wr * 1.1, -0.02), (cr * 1.07, s["chest"] - w), (sr * 1.05, s["shoulder"] - w - 0.1)], col=P.leather, seg=20, scale=(1.0, fl * 1.08, 1.0), smooth=180, cap=False)
    cut(ap, lambda c, n: c.y < 0 or abs(math.atan2(c.x, c.y / (fl * 1.08))) > math.radians(50))
    b.add(move(ap, at=J["waist"], rot=(-s["lean"], 0, 0)), "chest")
    ap2 = lathe([(wr * 1.44, -0.52), (wr * 1.3, -0.25), (wr * 1.13, 0.0)], col=P.leather, seg=20, scale=(1.0, fl * 1.08, 1.0), smooth=180, cap=False)
    cut(ap2, lambda c, n: c.y < 0 or abs(math.atan2(c.x, c.y / (fl * 1.08))) > math.radians(50))
    paint_faces(ap2, lambda c, n: mix(P.leather, "#000000", 0.2) if c.z < -0.25 else None)
    b.add(move(ap2, at=(0, 0, w - 0.02)), "hips")
    b.add(lathe([(wr * 1.13, w - 0.045), (wr * 1.2, w - 0.03), (wr * 1.2, w + 0.03), (wr * 1.13, w + 0.045)], col=P.leather_dark, seg=20, scale=(1.0, fl * 1.08, 1.0), cap=False), "hips")
    b.add(box((0.08, 0.03, 0.07), at=(0, wr * fl * 1.3, w), col=P.brass, bevel=0.012, seg=1, mat=M), "hips")
    # молоток и моток фитиля на поясе
    b.add(cyl(0.016, 0.3, at=(-wr * 1.22, -0.02, w - 0.14), col=P.wood, seg=6, rot=(12, 0, 0)), "hips")
    b.add(box((0.06, 0.13, 0.06), at=(-wr * 1.22, 0.012, w + 0.0), col=DSTEEL, bevel=0.012, seg=1, rot=(12, 0, 0), mat=M), "hips")
    b.add(move(lathe([(0.035, -0.03), (0.075, -0.03), (0.075, 0.03), (0.035, 0.03)], col=P.rope, seg=10, cap=False, smooth=40), at=(wr * 1.2, 0.0, w - 0.1), rot=(0, 90, 0)), "hips")
    for side in ("l", "r"):
        el, wrs = J["elbow_" + side], J["wrist_" + side]
        b.add(band(el.lerp(wrs, 0.45), wrs, s["arm_r"][1] * 1.25, s["arm_r"][2] * 1.5, col=P.leather, seg=8), "fore_" + side)
        kn, an = J["knee_" + side], J["ankle_" + side]
        b.add(limb(an, an.lerp(kn, 0.52), s["leg_r"][2] * 1.25, s["leg_r"][1] * 1.12, col=P.leather_dark, seg=10), "shin_" + side)
        b.add(band(an.lerp(kn, 0.48), an.lerp(kn, 0.58), s["leg_r"][1] * 1.3, s["leg_r"][1] * 1.3, col=YELLOW, seg=10), "shin_" + side)

    # лопата за спиной
    back = -cr * fl - 0.06
    sh_p = [b.tp(0.26, back, s["shoulder"] + 0.16), b.tp(-0.2, back, w + 0.02)]
    b.add(tube(sh_p, 0.02, col=P.wood, seg=6, smooth=60), "chest")
    spade = prism([(-0.085, 0.0), (0.085, 0.0), (0.085, -0.16), (0.0, -0.26), (-0.085, -0.16)], 0.016, at=(0, 0, -0.008), col=DSTEEL_HI, mat=M, bevel=0.005, seg=1)
    spade.data.transform(Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
    ang = math.degrees(math.atan2(sh_p[0].x - sh_p[1].x, sh_p[0].z - sh_p[1].z))
    b.add(move(spade, at=sh_p[1], rot=(0, ang, 0)), "chest")
    b.add(tube([b.surf(-50, s["shoulder"] - 0.02, 1.05), b.surf(-20, s["chest"] + 0.05, 1.12), b.surf(15, s["chest"] - 0.12, 1.12), b.surf(45, w + 0.06, 1.1)], 0.022, col=P.leather_dark, seg=5), "chest")

    # --- бочонок на отдельной кости ---
    kc = Vector((0.03, 0.4, 1.17))
    b.prop("keg", kc, parent="chest")
    b.add(move(keg(), at=kc), "keg")
    gl, gr = Vector((-KR * 0.97, 0.03, -0.1)), Vector((KR * 0.97, 0.03, -0.1))
    b.grips["keg_l"] = ("keg", kc + gl)
    b.grips["keg_r"] = ("keg", kc + gr)
    b.build()

    # --- анимации ---
    carry = (tuple(kc), (-14, 0, 10))
    zero = (0, 0, 0)
    base = dict(hip=(0, 0.0, -0.03), spine=(3, 0, 0), head=(0, 0, 0),
                foot_l=(-0.04, 0.07, 0, 0, 12), foot_r=(0.05, -0.05, 0, 0, -16),
                keg=carry, hand_l="keg_l", hand_r="keg_r", off_l=zero, off_r=zero,
                pole_l=(-1.0, -0.5, -0.4), pole_r=(1.0, -0.5, -0.4))

    def idle(f):
        t = f / 50.0
        br = math.sin(TAU * t)
        q = dict(base)
        q["hip"] = (0.02 * math.sin(TAU * t + 1.2), 0, -0.03 - 0.01 * br)
        q["spine"] = (3 - 1.5 * br, 0, 4 * math.sin(TAU * t + 1.2))
        # нервно озирается
        look = smooth((t - 0.05) / 0.1) - 2 * smooth((t - 0.4) / 0.12) + smooth((t - 0.75) / 0.1)
        q["head"] = (2, 0, 30 * look)
        q["keg"] = ((kc.x, kc.y, kc.z + 0.012 * br), (-14 + 2 * br, 0, 10))
        return q
    b.act("idle", 50, idle)

    def warms(q, ph):
        c2 = math.cos(2 * TAU * (ph - 0.1))
        c = math.cos(TAU * ph)
        q["keg"] = ((kc.x + 0.015 * c, kc.y, kc.z - 0.03 * c2), (-18 + 4 * c2, 0, 10 + 5 * c))
    b.act("walk", 24, b.walk_fn(base, n=24, cycles=2, step=0.56, lift=0.2, duty=0.4, drop=0.07, bob=0.04, bob_ph=0.2, sway=0.015,
                                yaw=9, roll=3, lean=14, twist=7, toe=40, heel=8, arms=warms, nod=3))

    # атака: вскидывает бочонок и с размаху ставит перед собой, потом пригибается, зажав уши
    HIT = 12
    down = ((0.0, 0.7, KH / 2 + 0.005), (0, 0, 25))
    kp = Vector(down[0])
    Rk = rotm(down[1])
    crouch = dict(hip=(0, 0.06, -0.38), spine=(-34, 0, 0), chest=(-10, 0, 0), head=(26, 0, 0), foot_l=(-0.06, 0.3, 0, 0, 10), foot_r=(0.07, -0.16, 0, -30, -16))
    duck = dict(hip=(0, -0.12, -0.42), spine=(-30, 0, 0), chest=(-12, 0, 0), head=(-2, 0, 0), foot_l=(-0.06, 0.2, 0, 0, 10), foot_r=(0.07, -0.2, 0, -32, -16))

    def ear(side, sx):
        """Смещение от точки хвата на стоящем бочонке до уха — в осях бочонка."""
        p = b.pose(dict(base, **duck))
        want = b.fk(p)["head"] @ b.hd(sx * hr * 1.25, 0.02, 0.0)
        return tuple(Rk.inverted() @ (want - (kp + Rk @ (gl if side == "l" else gr))))
    k = Keys(dict(base, keg_w=down, keg_k=0.0), [
        (0, {}),
        (6, dict(hip=(0, -0.05, 0.0), spine=(10, 0, 0), head=(-8, 0, 0), keg=((0.0, 0.34, 1.62), (-30, 0, 10))), "out"),
        (HIT, dict(crouch, keg_k=1.0), "in"),
        (15, dict(hip=(0, 0.06, -0.36))),
        (18, {}),
        (24, dict(duck, off_l=ear("l", -1.0), off_r=ear("r", 1.0))),
        (34, {}),
    ])
    b.act("attack", 34, k)

    dk = b.death_keys(base, n=30, t_fall=15, head=(-4, 0, 16),
                      arms=(((-26, -66, 0), (25, 0, 0), (0, 0, 0)), ((-22, 60, 0), (30, 0, 0), (0, 0, 0))))
    for i, (f, d, e) in enumerate(dk.frames):
        d["keg_w"] = ((0.55, 0.75, KR + 0.0), (90, 0, 62))
        d["keg_k"] = (0.0, 0.25, 1.0, 1.0, 1.0)[i]
    b.act("death", 30, dk, ground=True)

    finish(b, 1.7, base)
    sc = b.info["scale"]
    views(b, HIT, walk_f=(0, 3), extra=[("attack", 6, 60, 15, 0.9), ("attack", 24, 60, 15, 0.9), ("attack", 34, 20, 20, 0.9)])
    b.export(sc)
    report(b, "attack: keg hits the ground f%d at (%.2f, %.2f) m, stays there to the end; sapper ducks f24-f34" % (HIT, kp.x * sc, kp.y * sc))
