"""Герои: синий страж и красная следопытка. Blender -b --factory-startup -P tools/blender/build_heroes.py [-- preview]"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from biped import *  # noqa: E402,F401,F403

SHOW = "preview" in sys.argv


def hero_blue():
    reset()
    team, dark = P.cloth_blue, "#1f3f86"
    b = Biped("hero_blue", torso="#8d949c", legs="#3b3f4a", boots=P.leather, hands=P.leather_dark)
    b.body().face(brow="#5a3a22")
    b.beard("#6b4326")
    b.boots().gloves().skirt(team, length=0.4, flare=1.36, trim=P.gold).belt()
    # накидка поверх кольчуги
    s = b.s
    tab = lathe(
        [(s["torso_r"][0] * 1.07, 0.0), (s["torso_r"][1] * 1.05, s["chest"] - s["waist"]), (s["torso_r"][2] * 1.04, s["shoulder"] - s["waist"] - 0.04), (s["torso_r"][2] * 0.86, s["shoulder"] - s["waist"] + 0.035)],
        col=team, seg=20, scale=(0.8, s["torso_flat"] * 1.06, 1.0), smooth=180)
    move(tab, at=b.J["waist"])
    b.add(tab, "chest")
    b.emblem(P.gold, "cross").pauldrons(P.steel, 1.05).helmet(P.steel, plume=team)
    b.cape(dark, trim=P.gold).shield("back", col=team).sword("r").crossbow("l")
    b.build().anims("slash", extra=("shoot", "work"))
    if SHOW:
        preview("hero_blue_rest", yaw=30, pitch=18)
        preview("hero_blue_back", yaw=205, pitch=22)
        preview("hero_blue_walk", yaw=60, pitch=18, rig=b.rig, action="walk", frame=0)
        preview("hero_blue_attack", yaw=30, pitch=35, rig=b.rig, action="attack", frame=8)
        preview("hero_blue_top", yaw=10, pitch=55, rig=b.rig, action="idle", frame=10, zoom=0.5)
    b.export()


def hero_red():
    reset()
    team, dark = P.cloth_red, "#7c1f1a"
    # Живая красная — adapt_hero_red.py (hero_red.glb). Это старая сборная, в тот файл не пишем.
    b = Biped("hero_red_proc", torso="#5d4a36", legs="#40342b", boots=P.leather_dark, hands=P.leather,
              shoulder_w=0.24, torso_r=(0.16, 0.2, 0.18), skin="#e8b592")
    b.body().face(brow="#7a3b1c")
    b.hair("#b0502a", long=True)
    b.boots().gloves().skirt(team, length=0.34, flare=1.3, trim=P.gold).belt(buckle=P.brass)
    s = b.s
    vest = lathe(
        [(s["torso_r"][0] * 1.07, 0.0), (s["torso_r"][1] * 1.06, s["chest"] - s["waist"]), (s["torso_r"][2] * 1.05, s["shoulder"] - s["waist"] - 0.04), (s["torso_r"][2] * 0.86, s["shoulder"] - s["waist"] + 0.035)],
        col=team, seg=20, scale=(0.8, s["torso_flat"] * 1.06, 1.0), smooth=180)
    move(vest, at=b.J["waist"])
    b.add(vest, "chest")
    b.emblem(P.gold, "diamond").pauldrons(P.leather_dark, 0.9, mat=MAT()).hood(dark)
    b.cape(dark, length=0.8, trim=P.brass).shield("back", col=team, rim=P.brass).sword("r", length=0.74, guard=P.brass).crossbow("l")
    b.build().anims("slash", extra=("shoot", "work"))
    if SHOW:
        preview("hero_red_rest", yaw=30, pitch=18)
    b.export()


hero_blue()
hero_red()
