"""Специализация замка. Начало координат совпадает с домом из build_buildings.py.
Сборка: tools/blender.sh build_castle_decor.py [only=castle_veterans]
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from envkit import *  # noqa: E402,F401,F403


@model("castle_fortifications", 3000)
def fortifications():
    """Парные башенки по бокам крана. Тёмная площадка подчёркивает зубцы сверху."""
    parts = []
    for x in (-1.84, 1.84):
        for i, tone in enumerate((P.stone_dark, P.stone, P.stone_light, C.pale_dark, P.stone_light)):
            parts.append(block((1.26, 1.32, 0.49), (x, 0.45, 2.43 + i * 0.48), tone, seed=i))
        parts.append(box((1.55, 1.61, 0.24), (x, 0.45, 4.88), P.stone_dark, bevel=0.05, seg=1))
        parts.append(box((1.68, 1.74, 0.2), (x, 0.45, 5.06), C.pale, bevel=0.04, seg=1))
        parts.append(slab((1.4, 1.46, 0.03), (x, 0.45, 5.16), C.rock_dark))
        for dx in (-0.57, 0.57):
            for dy in (-0.6, 0.6):
                parts.append(block((0.52, 0.52, 0.54), (x + dx, 0.45 + dy, 5.15), C.pale, seed=5))
        parts.append(box((0.17, 0.09, 0.68), (x, 1.12, 4.23), P.black, seg=1))
        parts.append(box((0.46, 0.09, 0.14), (x, 1.12, 4.31), P.black, seg=1))
    return join(parts, "battlements")


@model("castle_artillery", 3500)
def artillery():
    """Два красных помоста с пирамидами ядер и золотыми колёсами на фронтонах."""
    parts = []
    for x in (-1.55, 1.55):
        parts.append(box((1.52, 2.33, 1.51), (x, 0.18, 3.75), P.wood_dark, seg=1))
        parts.append(box((1.66, 0.16, 1.28), (x, 1.42, 3.9), P.cloth_red, seg=1))
        parts.append(move(wheel(0.55, 0.15, col=P.gold, iron=False), (x, 1.57, 3.92), rot=(0, 0, 90)))
        parts.append(box((1.91, 2.62, 0.18), (x, 0.22, 4.58), P.brass, seg=1))
        parts.append(box((1.84, 2.55, 0.2), (x, 0.22, 4.74), P.cloth_red, seg=1))
        for dx in (-0.41, 0.41):
            for dy in (-0.41, 0.41):
                parts.append(sphere(0.41, (x + dx, 0.22 + dy, 5.2), P.iron, seg=12, mat=METAL()))
        parts.append(sphere(0.43, (x, 0.22, 5.8), P.iron, seg=12, mat=METAL()))
    return join(parts, "shot_stacks")


def posts(y, height):
    """Свободные края плаца общие для всех трёх казарм. Оставляем середину для мишеней."""
    parts = []
    for x in (-1.84, 1.84):
        parts.append(box((0.14, 0.14, height), (x, y, 0), P.wood_dark, base=True, seg=1))
        parts.append(box((0.24, 0.24, 0.32), (x, y, 0.16), P.stone, seg=1))
        parts.append(cyl(0.13, 0.18, (x, y, height - 0.12), P.brass, seg=8))
        parts.append(sphere(0.13, (x, y, height + 0.03), P.gold, seg=8))
    parts.append(box((3.96, 0.14, 0.14), (0, y, height - 0.3), P.wood, seg=1))
    return parts


@model("castle_recruits", 2000)
def recruits():
    """Полосатый навес над местом сбора новобранцев."""
    parts = posts(2.12, 2.62)
    # У лучников свес фронтона выступает дальше всего вперёд.
    parts.append(beam((-1.94, 0.76, 2.7), (1.94, 0.76, 2.7), 0.12, col=P.wood_dark))
    for x in (-1.84, 1.84):
        parts.append(beam((x, 0.76, 2.7), (x, 2.12, 2.32), 0.13, col=P.wood_dark))
        parts.append(beam((x, 0.76, 0), (x, 0.76, 2.7), 0.13, col=P.wood_dark))
    for i in range(-3, 4):
        x = i * 0.56
        tone = P.cloth_blue if i % 2 else P.cloth_white
        parts.append(slab((0.56, 1.6, 0.08), (x, 1.48, 2.57), tone, rot=(-15.5, 0, 0)))
        edge = [(-0.28, 0), (0.28, 0), (0.28, -0.23), (0, -0.42), (-0.28, -0.23)]
        parts.append(prism(edge, 0.05, (x, 2.26, 2.4), tone, rot=(90, 0, 0)))
    parts.append(slab((3.94, 0.08, 0.07), (0, 2.27, 2.38), P.gold))
    return join(parts, "muster_awning")


@model("castle_veterans", 2000)
def veterans():
    """Почётный знак над входом. Наклон кверху сохраняет шевроны с игровой камеры."""
    parts = posts(1.69, 3.55)
    shield = [(-1.04, 0.86), (0, 1.1), (1.04, 0.86), (0.91, -0.29),
              (0.54, -0.83), (0, -1.19), (-0.54, -0.83), (-0.91, -0.29)]
    chevron = [(-0.61, 0), (0, 0.37), (0.61, 0), (0.61, -0.29), (0, 0.05), (-0.61, -0.29)]
    crest = [prism(shield, 0.16, col=P.gold, bevel=0.04, seg=1),
             prism([(x * 0.87, y * 0.87) for x, y in shield], 0.07, (0, 0, 0.15), P.roof_blue)]
    for y in (0.32, -0.24):
        crest.append(prism(chevron, 0.07, (0, y, 0.21), "#ffca48", bevel=0.02, seg=1))
    for sign in (-1, 1):
        for i in range(3):
            length = 1.83 - i * 0.19
            y = 0.49 - i * 0.34
            wing = [(0.65, y), (length, y + 0.32), (length - 0.18, y - 0.03), (0.65, y - 0.32)]
            crest.append(prism([(sign * x, z) for x, z in wing], 0.1, col=P.gold, bevel=0.035, seg=1))
    badge = move(join(crest, "chevrons"), rot=(0, 0, 180))
    parts.append(move(badge, (0, 1.74, 3.34), rot=(-48, 0, 0)))
    return join(parts, "honour_guard")


run()
