"""Звери и осадные машины: wolf, spider, wyvern, bat, trebuchet, ram, siege_tower.

Blender -b --factory-startup -P tools/blender/build_beasts.py [-- [preview] [имя ...]]
Без имён собирает все семь; "preview" дополнительно снимает картинки в .preview/.
"""

import importlib
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

MODELS = {
    "wolf": "beast_wolf",
    "spider": "beast_spider",
    "wyvern": "beast_wyvern",
    "dragon": "beast_dragon",
    "bat": "beast_bat",
    "vurdalak_wolf": "beast_vurdalak_wolf",
    "ice_dragon": "beast_ice_dragon",
    "trebuchet": "siege_trebuchet",
    "ram": "siege_ram",
    "siege_tower": "siege_tower",
    "bird": "beast_bird",
    "bird_gull": "beast_bird_gull",
    "bird_sparrow": "beast_bird_sparrow",
    "hare": "beast_hare",
}

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SHOW = "preview" in args
names = [a for a in args if a in MODELS] or list(MODELS)

for name in names:
    importlib.import_module(MODELS[name]).build(SHOW)
