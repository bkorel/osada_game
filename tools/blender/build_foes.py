"""Враги-гуманоиды: орда (гоблин, орк, тролль, огр, шаман) и осаждающие люди (рыцарь, арбалетчик, огненный лучник, сапёр, факелоносец).

Blender -b --factory-startup -P tools/blender/build_foes.py [-- preview] [имена...]

Каждый персонаж — в своём модуле foes_<имя>.py, общая часть — foes_rig.py
(класс Foe поверх Biped: кости кистей и стоп, позы через обратную кинематику, покадровое запекание).
Без имён собираются все; с именами — только названные. С "preview" в .preview/ пишутся картинки:
<имя>_idle, _back, _top и контактные листы _anim, _seq (и _extra у тролля, арбалетчика, сапёра, огненного лучника).
В конце по каждой модели печатается строка REPORT: рост, треугольники, длины анимаций, кадры удара.
"""

import importlib
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foes_rig import ONLY  # noqa: E402

NAMES = ["goblin", "orc", "troll", "ogre", "shaman", "knight", "crossbowman", "fire_archer", "sapper", "torchbearer", "cyclops", "dark_mage",
	"skeleton", "skeleton_archer", "zombie", "vampire", "vurdalak", "lich", "necromancer", "vampire_bat", "hauler",
	"banner_orc", "shieldbearer"]

for name in NAMES:
    if ONLY and name not in ONLY:
        continue
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "foes_%s.py" % name)
    if not os.path.exists(path):
        print("SKIP", name)
        continue
    getattr(importlib.import_module("foes_" + name), name)()
