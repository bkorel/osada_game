"""Лес для build_nature.py. Все части объёмные, в игре одно дерево — один меш."""

import math
import random

from envkit import C, P, Vector, blob, join, mix, model, move, paint_grad, raw, rgb, tube

Z = Vector((0, 0, 1))
SHEETS = [
    ("nat_orchard", ["tree_apple", "tree_willow", "tree_pine_bent"], dict(yaw=12, gap=1.6)),
    ("nat_spires", ["tree_fir_a", "tree_fir_b", "tree_spruce_a", "tree_spruce_b"], dict(yaw=10, gap=1.2)),
    ("nat_ancient", ["tree_pine_high", "tree_oak_old", "tree_oak_grand"], dict(yaw=8, gap=1.6)),
    ("nat_copse", ["tree_thin_a", "tree_thin_b"], dict(yaw=20)),
]


def radial(a):
    return Vector((math.cos(a), math.sin(a), 0))


class Tree:
    def __init__(self, seed, bark, shade, sun):
        self.rng = random.Random(seed)
        self.bark, self.shade, self.sun = bark, shade, sun
        self.parts = []

    def trunk(self, radius, profile, ribs=7):
        # Продольные борозды продолжаются до земли. Между корнями кора уходит в тень.
        verts, faces, colors = [], [], []
        count = 2 * ribs
        roots = [self.rng.uniform(1.6, 2.45) for _ in range(ribs)]
        for i, (x, y, z, width) in enumerate(profile):
            for k in range(count):
                t = max(0, 1 - z / (radius * 2.6)) ** 2
                ridge = (roots[k // 2] - 1) * t + 0.09 if k % 2 else -0.07
                d = radial(math.tau * k / count + 0.13 * math.sin(i * 0.95))
                verts.append(Vector((x, y, z)) + d * radius * width * (1 + ridge))
                c = mix(P.black, self.bark, 0.54 + 0.46 * min(1, z / (radius * 3)))
                colors.append(mix(c, P.wood_light, 0.23) if k % 2 else mix(c, P.black, 0.22))
                if i:
                    a, b = i * count + k, i * count + (k + 1) % count
                    faces.append((a - count, b - count, b, a))
        # Треугольники от оси закрывают вогнутое сечение у земли.
        for start, center in [(0, profile[0]), (len(verts) - count, profile[-1])]:
            verts.append(center[:3])
            colors.append(self.bark)
            for k in range(count):
                faces.append((len(verts) - 1, start + k, start + (k + 1) % count))
        self.colored(verts, faces, colors, 76)

    def colored(self, verts, faces, colors, smooth):
        ob = raw(verts, faces, smooth=smooth)
        attr = ob.data.color_attributes["Col"]
        palette = [(*rgb(c), 1.0) for c in colors]
        for loop in ob.data.loops:
            attr.data[loop.index].color = palette[loop.vertex_index]
        self.parts.append(ob)

    def arm(self, points, r, seg=6):
        radii = [r * (1 - 0.82 * i / (len(points) - 1)) for i in range(len(points))]
        ob = tube(points, radii, seg=seg, smooth=85)
        paint_grad(ob, mix(self.bark, P.black, 0.3), mix(self.bark, P.wood_light, 0.22))
        self.parts.append(ob)

    def tuft(self, c, r, height, tone, aspect=1, angle=0, sub=2):
        ob = blob(r, c, seed=self.rng.randrange(10000), rough=0.32, sub=sub,
                  scale=(aspect, 1, height), rot=(0, self.rng.uniform(-12, 12), math.degrees(angle)), smooth=92)
        top = mix(self.shade, self.sun, tone)
        paint_grad(ob, mix(self.shade, top, 0.13), top)
        self.parts.append(ob)
        return ob

    def finish(self, name, height):
        ob = join(self.parts, name)
        scale = height / max(v.co.z for v in ob.data.vertices)
        return move(ob, scale=scale)


@model("tree_apple", 4000)
def apple():
    tree = Tree(304, "#74442e", "#21512a", "#a9cf46")
    tree.trunk(0.39, [(0, 0, 0, 1), (0, 0, 0.36, 1), (-0.12, 0, 1.3, 0.88),
                      (0.25, 0.14, 2.3, 0.95), (0.1, 0, 3.45, 0.69), (-0.35, 0, 5.5, 0.32)])
    tree.tuft(Z * 5.1, 1.85, 0.92, 0.67)
    for i in range(10):
        a = i * 2.4
        d, side = radial(a), radial(a + math.pi / 2)
        low = i < 5
        c = d * (1.85 if low else 1.22) + Z * ((4.3 if low else 5.95) + 0.32 * math.sin(a * 2))
        p = Vector((0.25, 0.14, 2.3)) if low else Z * 3.45
        elbow = p.lerp(c, 0.54) + side * 0.32 - Z * 0.38
        tree.arm([p, elbow, c - d * 0.12 - Z * 0.53, c], 0.23 if low else 0.17)
        tree.arm([elbow, elbow - side * 0.54 + Z * 0.52, c - side * 0.74], 0.11, 5)
        crown = tree.tuft(c, 1.32, 0.92, tree.rng.uniform(0.65, 0.91))
        tree.tuft(c + side * 0.78 + Z * 0.47, 0.86, 0.93, tree.rng.uniform(0.82, 1))
        # Привязываем яблоки к поверхности даже там, где шум втянул листву внутрь.
        for j, tilt in enumerate((-0.66, 0.03, 0.73)):
            axis = radial(a + tilt) + Z * ((0.46 if low else 0.87) if j == 1 else -0.33)
            v = max(crown.data.vertices, key=lambda v: v.co.dot(axis))
            pos = v.co + axis.normalized() * 0.041
            fruit = blob(0.171, pos, sub=1, rough=0.05, scale=(1, 1, 1.06), smooth=120)
            paint_grad(fruit, "#a51622", "#ff5425" if i % 3 else "#ff8c26")
            tree.parts.append(fruit)
            leaf = pos + Z * 0.139
            tip = leaf + side * (0.19 if j else -0.19) + Z * 0.082
            blade = tube([leaf, leaf.lerp(tip, 0.48), tip], [0, 0.075, 0], seg=4, flat=0.57, smooth=100)
            paint_grad(blade, P.leaf_dark, P.leaf_light)
            tree.parts.append(blade)
    tree.tuft(Vector((-0.28, 0.18, 6.72)), 1.27, 0.82, 1)
    return tree.finish("apple", 8)


@model("tree_willow", 4000)
def willow():
    tree = Tree(236, "#625039", "#204f3c", "#a3c858")
    tree.trunk(0.54, [(0, 0, 0, 1), (0, 0, 0.47, 1), (0.28, 0, 1.6, 0.86),
                      (-0.24, 0.25, 3.3, 0.82), (-0.48, 0.24, 4.5, 0.97), (0, 0, 6.9, 0.25)])
    tree.tuft(Z * 7.35, 2.08, 0.89, 0.83)
    for i in range(9):
        a = math.tau * i / 9
        d, side = radial(a), radial(a + math.pi / 2)
        c = d * tree.rng.uniform(1.65, 2.48) + Z * tree.rng.uniform(6.3, 7.85)
        base = Vector((-0.48, 0.24, 4.5))
        tree.arm([base, base + d * 0.91 + Z * 0.42, c - d * 0.86 + Z * 0.2, c], 0.29)
        tree.tuft(c, 1.44, 0.9, tree.rng.uniform(0.68, 0.98), angle=a)
        for j in range(6):
            # Каскад дуг с разной длиной, просветами и тонкими концами.
            spread = (j - 2.5) * 0.43
            p = c + side * spread
            h = tree.rng.uniform(2.4, 5.8) * (1 - 0.12 * abs(spread))
            r = tree.rng.uniform(0.16, 0.49)
            drift = side * tree.rng.uniform(-0.49, 0.49)
            pts = [p, p + d * 0.88 + Z * 0.51, p + d * 1.39 - Z * 0.42,
                   p + d * 1.59 + drift * 0.5 - Z * h * 0.4,
                   p + d * 1.58 + drift - Z * h * 0.71, p + d * (1.51 + drift.x) + drift - Z * h]
            ob = tube(pts, [r * 0.6, r, r, r * 0.71, r * 0.32, 0], seg=5, smooth=108)
            paint_grad(ob, mix("#469353", "#ccd855", tree.rng.random() * 0.77),
                       mix(tree.shade, tree.sun, tree.rng.uniform(0.33, 0.91)))
            tree.parts.append(ob)
    return tree.finish("willow", 9.5)


def umbrella(seed, profile, arms, bent):
    tree = Tree(seed, "#905134", "#163f39" if bent else C.pine_dark, "#79a74c" if bent else "#76b677")
    tree.trunk(0.39 if bent else 0.48, profile)
    for i, (level, a, reach, rise) in enumerate(arms):
        base = Vector(profile[level][:3])
        d, side = radial(a), radial(a + math.pi / 2)
        knee = base + d * reach * 0.45 + side * 0.28 + Z * rise * 0.23
        c = base + d * reach + Z * rise
        tree.arm([base, knee, c - d * 0.53 - Z * 0.68, c], 0.18 if bent else 0.23)
        r = tree.rng.uniform(0.92, 1.24) * (1 if bent else 1.32)
        tone = 0.67 + 0.26 * i / len(arms)
        tree.tuft(c, r, 0.47, tone, 1.23, a)
        for sign in (-1, 1):
            end = c + side * r * 0.84 * sign - d * 0.33 + Z * tree.rng.uniform(-0.45, 0.45)
            tree.arm([knee, end - d * 0.31 - Z * 0.48, end], 0.11, 5)
            tree.tuft(end, r * 0.71, 0.51, tone + sign * 0.06, 1.24, a + sign * 0.61)
        tree.tuft(c + Z * r * 0.32 - d * r * 0.24, r * 0.68, 0.56, tone + 0.08)
    for i in range(3):
        base = Vector(profile[i + 2][:3])
        d = radial(2.4 * i + 0.65)
        tree.arm([base, base + d * 0.6 + Z * 0.21, base + d * 0.81 + Z * 0.54], 0.105, 5)
    return tree.finish("pine", 9 if bent else 13.5)


@model("tree_pine_bent", 4000)
def bent_pine():
    return umbrella(40, [(0, 0, 0, 1), (0, 0, 0.34, 1), (0.36, 0, 1.62, 0.91),
                         (1.32, 0.18, 3.13, 0.82), (1.45, 0.38, 4.12, 0.78),
                         (0.76, 0.38, 5.32, 0.65), (0.81, 0.12, 6.35, 0.53),
                         (1.44, 0, 7.3, 0.41), (2.25, 0, 8.22, 0.18)],
                    [(3, -0.5, 1.75, 0.93), (4, 1.67, 1.52, 1.05), (5, 3.19, 1.94, 0.85),
                     (5, 5.14, 1.64, 1.28), (6, 0.41, 2.08, 0.74), (7, 2.36, 1.13, 0.74),
                     (7, -0.22, 1.21, 1.01)], True)


@model("tree_pine_high", 4000)
def high_pine():
    return umbrella(62, [(0, 0, 0, 1), (0, 0, 0.47, 1), (-0.08, 0, 2.6, 0.88),
                         (0.05, 0.12, 4.23, 0.79), (0.08, 0.1, 6.15, 0.73),
                         (-0.15, 0, 7.45, 0.66), (-0.04, 0, 9.18, 0.58),
                         (0.21, -0.13, 10.1, 0.47), (0.09, 0.13, 11.6, 0.27)],
                    [(4, 3.52, 1.9, 1.48), (5, 0.2, 2.84, 1.57), (5, 2.19, 2.27, 2.29),
                     (6, 4.95, 2.36, 1.32), (6, 3.01, 2.68, 1.83), (6, 1.21, 2.21, 2.13),
                     (7, -0.29, 1.77, 1.56), (7, 2.59, 0.66, 2.17)], False)


def frond(tree, base, a, length, drop, tone, spruce):
    # Поперечные сечения лапы с высоким гребнем и двумя рядами боковых побегов.
    d, side = radial(a), radial(a + math.pi / 2)
    width = length * (0.27 if spruce else 0.32)
    depth = 0.23 + length * (0.23 if spruce else 0.13)
    color = mix(tree.shade, tree.sun, tone)
    drift = tree.rng.uniform(-0.16, 0.16) * length
    verts, faces, colors = [base + Z * depth * 0.42], [], [tree.shade]
    for i, (t, span) in enumerate(((0.2, 0.67), (0.47, 1), (0.78, 0.68))):
        center = base + d * length * t + side * drift * t - Z * drop * t
        for offset, up in ((0, 1), (1, 0), (0, -0.47), (-1, 0)):
            verts.append(center + side * offset * span * width + Z * up * depth * (1 - 0.64 * t))
            colors.append(mix(tree.shade, color, 0.18 + t * 0.38 + up * 0.4))
        for k in range(4):
            u, v = 1 + 4 * i + k, 1 + 4 * i + (k + 1) % 4
            faces.append((0, u, v) if not i else (u - 4, u, v, v - 4))
    verts.append(base + d * length + side * drift + Z * (0.16 - drop))
    colors.append(color)
    for k in range(4):
        faces.append((9 + k, 13, 9 + (k + 1) % 4))
    tree.colored(verts, faces, colors, 99)
    for sign in (-1, 1):
        for t in ((0.34, 0.62) if length > 0.88 else (0.51,)):
            p = base + d * length * t + side * (drift * t + sign * width * 0.53) - Z * drop * t
            end = p + (d + side * sign * 0.76) * width + Z * (-depth * 0.76 if spruce else 0.12)
            mid = p.lerp(end, 0.5) - Z * 0.07
            ob = tube([p, mid, end], [width * 0.42, width * 0.34, 0], seg=4, smooth=112)
            paint_grad(ob, mix(tree.shade, color, 0.37), color)
            tree.parts.append(ob)


def evergreen(seed, height, radius, bare, tiers, lean, shade, sun, spruce):
    tree = Tree(seed, P.bark, shade, sun)
    def axis(z):
        return Z * z + Vector(lean) * (z / height) ** 2

    tree.trunk(radius * 0.114, [(*axis(z), 1 - 0.92 * z / height)
                               for z in (0, 0.28, 1, height * 0.36, height * 0.73, height * 0.96)], ribs=6)
    for i in range(tiers):
        t = i / (tiers - 1)
        z = bare + (height - 1.25 - bare) * t
        span = radius * (1 - 0.78 * t ** (1.21 if spruce else 0.89))
        n = 6 if i < tiers - 2 else 5
        for k in range(n):
            a = math.tau * k / n + i * 2.53 + tree.rng.uniform(-0.12, 0.12)
            length = span * tree.rng.uniform(0.87, 1.13)
            drop = length * (tree.rng.uniform(0.38, 0.55) if spruce else tree.rng.uniform(0.06, 0.21))
            frond(tree, axis(z + tree.rng.uniform(-0.12, 0.12)), a, length, drop,
                  tree.rng.uniform(0.59, 0.78) + 0.22 * t, spruce)
        # На верхних ярусах побеги ещё тянутся вверх, они смыкаются вокруг проводника.
        if t > 0.36:
            step = (height - 1.25 - bare) / (tiers - 1)
            w = span * (0.49 if spruce else 0.53)
            top = min(height, z + step * 1.28) if i < tiers - 1 else height
            core = tube([axis(z - 0.22), axis(z + 0.04), axis(z + 0.48), axis(top)],
                        [w * 0.41, w, w * 0.61, 0], seg=7, smooth=91)
            paint_grad(core, shade, mix(shade, sun, 0.6 + 0.4 * t))
            tree.parts.append(core)
    return tree.finish("spruce" if spruce else "fir", height)


@model("tree_fir_a", 4000)
def fir_a():
    return evergreen(9, 9.4, 2.32, 1.35, 8, (0.23, 0.11, 0), "#143c34", "#64a878", False)


@model("tree_fir_b", 4000)
def fir_b():
    return evergreen(81, 7.5, 2.56, 1.1, 7, (-0.52, 0.22, 0), "#203c42", "#85b8a5", False)


@model("tree_spruce_a", 4000)
def spruce_a():
    return evergreen(32, 10.8, 2.53, 2.36, 8, (-0.28, -0.13, 0), "#163439", "#47885c", True)


@model("tree_spruce_b", 4000)
def spruce_b():
    return evergreen(67, 8.4, 1.74, 2.74, 7, (0.47, -0.35, 0), "#173c3f", "#77aaaa", True)


def ancient_oak(seed, profile, arms, grand):
    tree = Tree(seed, "#69462d" if grand else "#644632", C.oak_dark,
                "#8ebf40" if grand else "#c1b339")
    tree.trunk(0.82 if grand else 0.72, profile, ribs=10)
    tree.tuft(Vector(profile[-1][:3]), 2.24, 0.96, 0.74)
    for level, a, reach, rise in arms:
        d, side = radial(a), radial(a + math.pi / 2)
        p = Vector(profile[level][:3])
        c = p + d * reach + Z * rise
        elbow = p + d * reach * 0.42 + side * 0.48 + Z * rise * 0.4
        knuckle = p.lerp(c, 0.78) - Z * 0.68
        tree.arm([p, elbow, knuckle, c + side * 0.24 - Z * 0.92, c], 0.4, 8)
        fork = c - side * 1.23 - d * 0.23 + Z * tree.rng.uniform(-0.75, 0.65)
        tree.arm([elbow, knuckle - side * 0.86, fork], 0.19)
        r = tree.rng.uniform(1.48, 1.89)
        tone = tree.rng.uniform(0.58, 0.83)
        tree.tuft(c, r, 1.07 if grand else 0.81, tone, angle=a)
        tree.tuft(fork, r * 0.73, 0.87, tone - 0.05)
        tree.tuft(c + Z * r * 0.65 + side * r * 0.35, r * 0.71, 0.86, tone + 0.17)
        tree.tuft(c + d * r * 0.86 - Z * 0.24, r * 0.52, 0.93, tone, sub=1)
    return tree.finish("oak", 11.6 if grand else 8.7)


@model("tree_oak_old", 4000)
def oak_old():
    return ancient_oak(117, [(0, 0, 0, 1), (0, 0, 0.48, 1), (-0.22, 0, 1.38, 0.96),
                             (-0.56, 0.1, 2.24, 0.87), (-0.51, 0.25, 3.32, 1.04),
                             (0.36, 0, 4.38, 0.7), (0.74, 0, 5.86, 0.49)],
                       [(3, 3.2, 3.57, 2.29), (3, 0.36, 4.36, 2.45), (4, 1.86, 2.9, 2.41),
                        (4, 4.74, 2.84, 1.99), (5, 2.65, 2.69, 2.14), (5, 5.66, 2.53, 1.87),
                        (5, 1.12, 1.46, 2.71), (5, 4.12, 1.52, 3.02)], False)


@model("tree_oak_grand", 4000)
def oak_grand():
    return ancient_oak(129, [(0, 0, 0, 1), (0, 0, 0.67, 1), (0.13, 0, 1.89, 0.96),
                             (0.25, 0.07, 3.3, 0.85), (0.05, 0, 4.61, 0.94),
                             (-0.29, -0.08, 6.28, 0.72), (-0.42, 0, 7.72, 0.46)],
                       [(3, -0.33, 3.61, 3.13), (3, 2.13, 3.35, 2.76), (4, 3.74, 3.71, 2.69),
                        (4, 0.93, 3.17, 2.73), (4, 4.88, 2.67, 3.66), (5, 2.77, 2.41, 2.89),
                        (5, 0.22, 2.5, 2.86), (5, 1.68, 0.73, 3.74), (5, 4.43, 0.8, 3.18)], True)


@model("tree_thin_a", 1800)
def thin_a():
    tree = Tree(160, "#b1966f", "#416b31", "#c5d84c")
    tree.trunk(0.088, [(0, 0, 0, 1), (0, 0, 0.12, 1), (0.03, 0, 1.2, 0.86),
                       (0.18, 0, 2.21, 0.61), (0.17, 0.1, 3.27, 0.32)], ribs=4)
    for i in range(7):
        a = i * 2.4
        p = Vector((0.07 + 0.014 * i, 0, 1.4 + i * 0.24))
        c = p + radial(a) * (0.47 - i * 0.039) + Z * 0.47
        tree.arm([p, p.lerp(c, 0.6) - Z * 0.14, c], 0.037, 4)
        tree.tuft(c, 0.41, 1.49, 0.63 + i * 0.055, 0.84, a)
        tree.tuft(c + radial(a) * 0.27 - Z * 0.13, 0.23, 1.23, 0.76, sub=1)
    tree.tuft(Vector((0.18, 0.09, 3.54)), 0.42, 1.58, 1)
    return tree.finish("thin", 3.9)


@model("tree_thin_b", 1800)
def thin_b():
    tree = Tree(167, "#795037", "#225539", "#86be58")
    fork = Vector((-0.15, 0, 0.93))
    tree.trunk(0.107, [(0, 0, 0, 1), (0, 0, 0.15, 1), (*fork, 0.81),
                       (-0.09, 0, 1.7, 0.64), (0.46, 0.04, 2.81, 0.36)], ribs=5)
    for a, reach, z in ((3.28, 0.74, 2.09), (0.93, 0.73, 2.23), (4.99, 0.6, 1.86), (2, 0.46, 2.54), (0, 0.64, 2.85)):
        c = radial(a) * reach + Z * z
        tree.arm([fork, fork.lerp(c, 0.51) + radial(a) * 0.21, c], 0.054, 5)
        tree.tuft(c, 0.61, 0.96, 0.72 + (z - 2) * 0.28)
        tree.tuft(c + radial(a + 1.43) * 0.45 + Z * 0.11, 0.38, 0.93, 0.88)
    return tree.finish("thin", 3.35)
