"""Заяц из живого мира: hare.glb. Декорация, не боец, поэтому без скелета:
сидячая фигура одним объектом, прыжки игра делает перемещением и наклоном узла.

Длина около 0.35 м, рост с ушами около 0.35 м. Опора на земле в центре.
"""

from kit import *  # noqa: F401,F403

FUR = "#8a7a63"
FUR_DARK = "#6e604e"
BELLY = "#cfc2a8"
NOSE = "#c98a7a"


def build(show):
    reset()
    parts = [
        sphere(0.095, at=(0, -0.02, 0.105), scale=(0.85, 1.2, 0.95), col=FUR),
        sphere(0.058, at=(0, 0.095, 0.175), col=FUR),
        sphere(0.012, at=(0, 0.148, 0.165), col=NOSE, seg=8),
        sphere(0.032, at=(0, -0.13, 0.10), col=BELLY, seg=10),   # хвост
    ]
    for sx in (1.0, -1.0):
        parts.append(sphere(0.011, at=(sx * 0.034, 0.125, 0.19), col=P.black, seg=8))
        # уши: вверх, чуть наружу и назад
        parts.append(lathe(
            [(0.02, 0.0), (0.028, 0.05), (0.018, 0.12), (0.0, 0.16)],
            at=(sx * 0.028, 0.075, 0.205), rot=(12, sx * 18, 0), col=FUR, seg=8))
        # задняя лапа лежит вдоль тела, передняя — подпёртая
        parts.append(sphere(0.055, at=(sx * 0.065, -0.06, 0.055), scale=(0.55, 1.5, 0.75), col=FUR_DARK))
        parts.append(sphere(0.025, at=(sx * 0.03, 0.06, 0.03), scale=(0.8, 1.3, 0.9), col=FUR_DARK, seg=8))
    hare = join(parts, "hare")
    if show:
        preview("hare", [hare], yaw=35, pitch=14, zoom=0.5)
        preview("hare_side", [hare], yaw=88, pitch=8, zoom=0.55)
    return export("hare", [hare])
