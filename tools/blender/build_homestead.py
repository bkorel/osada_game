"""Хутора дальнего пояса: изба, сарай, амбар и дворовая утварь (забор с кувшинами,
мешки, куча мусора). Домики — укрытия-залежи: игра разбирает их на дерево и камень,
поэтому опора в центре на земле и размеры скромные. Вход смотрит в +Y (в Godot −Z).
Blender -b --factory-startup -P tools/blender/build_homestead.py [-- preview only=a,b]"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from envkit import *  # noqa: E402,F401,F403

Z = Vector((0, 0, 1))


def log_walls(w, d, h, col, seed):
    """Сруб: венцы брёвен по периметру с выступающими торцами. Внутри тёмное ядро,
    чтобы щели между венцами читались тенью, а не дырами насквозь."""
    R = random.Random(seed)
    parts = [slab((w - 0.16, d - 0.16, h), at=(0, 0, 0), col=mix(P.black, col, 0.25), base=True)]
    n = max(3, int(round(h / 0.24)))
    lh = h / n
    for i in range(n):
        z = lh * (i + 0.5)
        tone = mix(col, R.choice((P.wood_dark, P.wood_light, P.thatch)), R.uniform(0.0, 0.22))
        if i % 2 == 0:
            for sy in (-1, 1):
                parts.append(log((-w / 2 - 0.12, sy * d / 2, z), (w / 2 + 0.12, sy * d / 2, z), lh * 0.46, col=tone, seg=7))
        else:
            for sx in (-1, 1):
                parts.append(log((sx * w / 2, -d / 2 - 0.12, z), (sx * w / 2, d / 2 + 0.12, z), lh * 0.46, col=tone, seg=7))
    return parts


def front_door(w, h, at, col, seed, frame=None):
    """Простая дверь лицом к +Y, низ в нуле: тёмный проём, полотно из досок, притолока."""
    R = random.Random(seed)
    frame = frame or mix(P.wood, P.wood_dark, 0.5)
    parts = [slab((w + 0.04, 0.06, h), at=(at[0], at[1], at[2]), col=mix(P.black, P.wood_dark, 0.3), base=True)]
    n = max(2, int(round(w / 0.22)))
    bw = w / n
    for i in range(n):
        parts.append(shade(slab((bw - 0.015, 0.05, h - 0.05), at=(at[0] - w / 2 + bw * (i + 0.5), at[1] + 0.03, at[2] + 0.02), col=col, base=True), 0.08, R))
    parts.append(slab((w + 0.24, 0.09, 0.1), at=(at[0], at[1] + 0.04, at[2] + h + 0.05), col=frame))
    return parts


def front_window(w, h, at, frame=None):
    """Окно лицом к +Y, центр в at: тёмное стекло и простой наличник с подоконником."""
    frame = frame or mix(P.wood, P.wood_dark, 0.5)
    parts = [slab((w, 0.05, h), at=at, col=mix(P.roof_blue, P.black, 0.55))]
    for sx in (-1, 1):
        parts.append(slab((0.07, 0.08, h + 0.12), at=(at[0] + sx * (w / 2 + 0.035), at[1] + 0.02, at[2]), col=frame))
    parts.append(slab((w + 0.2, 0.1, 0.07), at=(at[0], at[1] + 0.03, at[2] + h / 2 + 0.035), col=frame))
    parts.append(slab((w + 0.24, 0.12, 0.06), at=(at[0], at[1] + 0.04, at[2] - h / 2 - 0.03), col=mix(frame, P.wood_light, 0.3)))
    return parts


@model("izba", 4000)
def izba():
    w, d, wall_h, rise = 4.0, 3.2, 2.1, 1.45
    timber = mix(P.wood, P.bark, 0.35)
    parts = log_walls(w, d, wall_h, timber, 72)
    parts += front_door(0.85, 1.6, (-0.7, d / 2 + 0.02, 0), mix(P.wood, P.wood_dark, 0.25), 73)
    parts += front_window(0.55, 0.6, (0.9, d / 2 + 0.04, 1.25))
    parts += gable_roof(w + 0.5, d + 0.7, wall_h + 0.03, rise, col=P.thatch, rows=5, cols=7, seed=74, ragged=0.12, vary=0.2)
    # труба у задней стены: изба жилая, без неё силуэт амбара
    parts.append(slab((0.45, 0.45, 1.3), at=(w / 2 - 0.7, -0.4, wall_h + rise - 0.85), col=P.stone, base=True))
    return join(parts, "izba")


@model("shed", 2500)
def shed():
    w, d, wall_h, rise = 2.8, 2.2, 1.7, 0.9
    timber = mix(P.wood_dark, P.bark, 0.3)
    parts = log_walls(w, d, wall_h, timber, 81)
    parts += front_door(0.8, 1.45, (0.3, d / 2 + 0.02, 0), mix(P.wood, P.wood_dark, 0.4), 82)
    parts += gable_roof(w + 0.4, d + 0.55, wall_h + 0.03, rise, col=mix(P.wood_dark, P.thatch, 0.35), rows=4, cols=6, seed=83, ragged=0.14, vary=0.22)
    return join(parts, "shed")


@model("barn", 4500)
def barn():
    w, d, wall_h, rise = 4.6, 3.8, 2.5, 1.7
    timber = mix(P.wood, P.wood_dark, 0.3)
    parts = log_walls(w, d, wall_h, timber, 91)
    # двойная ширина ворот: амбар под сено и телегу
    parts += front_door(1.7, 2.0, (0.0, d / 2 + 0.02, 0), mix(P.wood_dark, P.bark, 0.3), 92)
    parts += gable_roof(w + 0.5, d + 0.7, wall_h + 0.03, rise, col=mix(P.wood, P.thatch, 0.5), rows=5, cols=8, seed=93, ragged=0.1, vary=0.18)
    return join(parts, "barn")


@model("fence_jug", 800)
def fence_jug():
    """Прут забора с кувшинами на жерди: утварь двора, преградой не является."""
    R = random.Random(41)
    col = mix(P.wood, P.wood_dark, 0.4)
    parts = []
    for x in (-1.0, 1.0):
        parts.append(plank((0.12, 0.12, 1.15), at=(x, 0, 0), col=col, base=True, bevel=0.02, rot=(R.uniform(-3, 3), R.uniform(-3, 3), 0)))
    parts.append(plank((2.3, 0.06, 0.12), at=(0, 0.02, 0.45), col=mix(col, P.wood_light, 0.2), bevel=0.015, rot=(0, 0, R.uniform(-2, 2))))
    parts.append(plank((2.3, 0.08, 0.1), at=(0, 0.02, 0.88), col=col, bevel=0.015, rot=(0, 0, R.uniform(-2, 2))))
    for x, s in ((-0.55, 1.0), (0.35, 0.85)):
        jug = lathe([(0.0, 0.0), (0.16, 0.02), (0.2, 0.14), (0.13, 0.3), (0.1, 0.34), (0.13, 0.42)],
                    col=mix(P.thatch, P.roof_red, 0.35), seg=9, smooth=60)
        move(jug, at=(x, 0.02, 0.94), scale=(s, s, s))
        parts.append(jug)
    return join(parts, "fence_jug")


@model("sack_pile", 600)
def sack_pile():
    parts = [sack(0.3, 0.62, at=(0, 0, 0), seed=1),
             sack(0.27, 0.55, at=(0.48, 0.18, 0), rot=(0, 0, 8), seed=2),
             sack(0.25, 0.5, at=(-0.12, 0.44, 0), rot=(6, 0, -12), seed=3)]
    return join(parts, "sack_pile")


@model("trash_heap", 800)
def trash_heap():
    """Куча мусора: земляной бугор с щепками и косточкой. Мух над ней добавляет игра."""
    R = random.Random(55)
    body = blob(0.85, at=(0, 0, 0.05), col=mix(P.dirt, P.bark, 0.45), seed=5, scale=(1.15, 1.0, 0.42), sub=2, rough=0.4)
    shade(body, 0.12, R)
    parts = [body]
    for i in range(5):
        a = R.uniform(0, math.tau)
        dist = R.uniform(0.2, 0.7)
        parts.append(plank((R.uniform(0.15, 0.35), 0.05, 0.04), at=(math.cos(a) * dist, math.sin(a) * dist, 0.3),
                           col=mix(P.wood_dark, P.black, 0.3), rot=(R.uniform(-15, 15), R.uniform(-15, 15), R.uniform(0, 180)), bevel=0.01))
    parts.append(sphere(0.07, at=(0.3, -0.2, 0.38), col=P.bone, seg=6))
    return join(parts, "trash_heap")


SHEETS = [
    ("homestead", ["izba", "shed", "barn"], dict(gap=1.0)),
    ("homestead_props", ["fence_jug", "sack_pile", "trash_heap"], dict(gap=0.5)),
]

run(SHEETS)
