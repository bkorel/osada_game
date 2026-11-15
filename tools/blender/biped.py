"""Двуногие фигуры: герои и враги-гуманоиды собираются одним классом Biped.

Тело задаётся пропорциями (словарь spec), снаряжение добавляется методами
(helmet, cape, sword ...), анимации — методом anims(). Кости у всех одинаковые:
root, hips, spine, chest, head, arm_l/r, fore_l/r, thigh_l/r, shin_l/r.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *  # noqa: E402,F401,F403
from mathutils import Vector  # noqa: E402

DEFAULT = dict(
    hip=0.92, knee=0.50, ankle=0.09,
    leg_w=0.115,
    leg_r=(0.115, 0.085, 0.066),
    waist=1.02, chest=1.30, shoulder=1.46, neck=1.56,
    torso_r=(0.175, 0.225, 0.2),
    torso_flat=0.74,
    shoulder_w=0.265,
    arm=(0.30, 0.27),
    arm_r=(0.082, 0.066, 0.056),
    arm_out=11.0,
    hand_r=0.075,
    head_r=0.19, head_z=1.75, head_scale=(0.96, 1.0, 1.04),
    foot=(0.125, 0.29, 0.1),
    lean=0.0,
    skin=P.skin, torso=P.cloth_blue, legs=P.leather_dark, boots=P.leather, hands=P.leather,
    eyes=P.black,
    stride=32.0,
)


class Biped:
    def __init__(self, name, **spec):
        self.name = name
        self.s = dict(DEFAULT)
        self.s.update(spec)
        self.rig = Rig(name)
        self.J = {}
        self._joints()
        self._bones()

    # ----- каркас -----

    def _joints(self):
        s, J = self.s, self.J
        lean = math.radians(s["lean"])

        def bent(z):
            # сутулость: всё, что выше талии, уходит вперёд
            dz = max(z - s["waist"], 0.0)
            return Vector((0.0, math.sin(lean) * dz, s["waist"] + math.cos(lean) * dz if z > s["waist"] else z))

        J["hips"] = Vector((0, 0, s["hip"]))
        J["waist"] = Vector((0, 0, s["waist"]))
        J["chest"] = bent(s["chest"])
        J["shoulders"] = bent(s["shoulder"])
        J["neck"] = bent(s["neck"])
        J["head"] = bent(s["head_z"])
        out = math.radians(s["arm_out"])
        for side, sx in (("l", -1.0), ("r", 1.0)):
            J["hip_" + side] = Vector((sx * s["leg_w"], 0, s["hip"]))
            J["knee_" + side] = Vector((sx * s["leg_w"] * 1.05, 0.015, s["knee"]))
            J["ankle_" + side] = Vector((sx * s["leg_w"] * 1.08, 0, s["ankle"]))
            sh = J["shoulders"] + Vector((sx * s["shoulder_w"], 0, 0))
            d1 = Vector((sx * math.sin(out), 0.0, -math.cos(out)))
            d2 = Vector((sx * math.sin(out) * 0.6, 0.2, -math.cos(out))).normalized()
            J["shoulder_" + side] = sh
            J["elbow_" + side] = sh + d1 * s["arm"][0]
            J["wrist_" + side] = J["elbow_" + side] + d2 * s["arm"][1]
            J["hand_" + side] = J["wrist_" + side] + d2 * (s["hand_r"] * 0.75)
            J["fore_dir_" + side] = d2

    def _bones(self):
        R, J, s = self.rig, self.J, self.s
        R.bone("root", (0, 0, 0), (0, 0, 0.25))
        R.bone("hips", J["hips"], J["waist"], "root")
        R.bone("spine", J["waist"], J["chest"], "hips")
        R.bone("chest", J["chest"], J["neck"], "spine")
        R.bone("head", J["neck"], J["head"] + Vector((0, 0, s["head_r"])), "chest")
        for side in ("l", "r"):
            R.bone("arm_" + side, J["shoulder_" + side], J["elbow_" + side], "chest")
            R.bone("fore_" + side, J["elbow_" + side], J["wrist_" + side], "arm_" + side)
            R.bone("thigh_" + side, J["hip_" + side], J["knee_" + side], "hips")
            R.bone("shin_" + side, J["knee_" + side], J["ankle_" + side], "thigh_" + side)

    def add(self, ob, bone):
        return self.rig.add(ob, bone)

    # ----- тело -----

    def body(self, bare_arms=False, bare_legs=False, neck=True):
        s, J = self.s, self.J
        wr, cr, sr = s["torso_r"]
        lean = s["lean"]
        self.add(sphere(1.0, at=J["hips"] + Vector((0, 0, 0.02)), col=s["legs"], scale=(s["leg_w"] + 0.1, wr * s["torso_flat"] * 0.98, 0.15)), "hips")
        base = s["waist"] - 0.06
        prof = [
            (wr * 0.92, base - s["waist"]),
            (wr, 0.0),
            (cr, s["chest"] - s["waist"]),
            (sr, s["shoulder"] - s["waist"] - 0.03),
            (sr * 0.8, s["shoulder"] - s["waist"] + 0.045),
            (0.085, s["neck"] - s["waist"] - 0.01),
            (0.0, s["neck"] - s["waist"]),
        ]
        torso = lathe(prof, col=s["torso"], seg=20, scale=(1.0, s["torso_flat"], 1.0), smooth=180)
        move(torso, at=J["waist"], rot=(-lean, 0, 0))
        self.add(torso, "chest")
        if neck:
            self.add(limb(J["neck"] - Vector((0, 0, 0.05)), J["head"] - Vector((0, 0, s["head_r"] * 0.6)), 0.075, col=s["skin"]), "head")
        self.add(sphere(s["head_r"], at=J["head"], col=s["skin"], scale=s["head_scale"], seg=20), "head")
        for side, sx in (("l", -1.0), ("r", 1.0)):
            arm_col = s["skin"] if bare_arms else s["torso"]
            self.add(limb(J["shoulder_" + side], J["elbow_" + side], s["arm_r"][0], s["arm_r"][1], col=arm_col), "arm_" + side)
            self.add(limb(J["elbow_" + side], J["wrist_" + side], s["arm_r"][1] * 1.05, s["arm_r"][2], col=arm_col), "fore_" + side)
            self.add(sphere(s["hand_r"], at=J["hand_" + side], col=s["hands"], scale=(0.9, 1.0, 1.1), seg=12), "fore_" + side)
            leg_col = s["skin"] if bare_legs else s["legs"]
            self.add(limb(J["hip_" + side], J["knee_" + side], s["leg_r"][0], s["leg_r"][1], col=leg_col), "thigh_" + side)
            self.add(limb(J["knee_" + side], J["ankle_" + side], s["leg_r"][1] * 1.04, s["leg_r"][2], col=leg_col), "shin_" + side)
            fw, fl, fh = s["foot"]
            ank = J["ankle_" + side]
            self.add(sphere(1.0, at=(ank.x, ank.y + fl * 0.22, fh * 0.5), col=s["boots"], scale=(fw * 0.5, fl * 0.5, fh * 0.56), seg=14), "shin_" + side)
        return self

    def face(self, eye_r=0.026, eye_gap=0.07, eye_z=0.0, nose=0.03, brow=None, glow_eyes=None):
        s, J = self.s, self.J
        hr = s["head_r"]
        h = J["head"]
        eye_mat = glow(self.name + "_eye", glow_eyes, 3.0) if glow_eyes else None
        for sx in (-1.0, 1.0):
            pos = h + Vector((sx * eye_gap, hr * s["head_scale"][1] * 0.9, eye_z))
            self.add(sphere(eye_r, at=pos, col=s["eyes"], seg=10, mat=eye_mat), "head")
            if brow:
                self.add(box((eye_r * 2.6, 0.03, 0.022), at=pos + Vector((0, 0.012, eye_r * 1.25)), col=brow, bevel=0.008, rot=(0, sx * 14, 0)), "head")
        if nose > 0:
            self.add(sphere(nose, at=h + Vector((0, hr * s["head_scale"][1] * 0.98, -0.045)), col=mix(s["skin"], "#804030", 0.25), seg=10, scale=(0.9, 1.1, 1.0)), "head")
        return self

    # ----- снаряжение -----

    def boots(self, col=None, cuff=True):
        s, J = self.s, self.J
        col = col or s["boots"]
        for side in ("l", "r"):
            knee, ank = J["knee_" + side], J["ankle_" + side]
            top = ank.lerp(knee, 0.55)
            self.add(limb(ank, top, s["leg_r"][2] * 1.25, s["leg_r"][1] * 1.12, col=col), "shin_" + side)
            if cuff:
                self.add(cyl(s["leg_r"][1] * 1.32, 0.05, at=top, col=mix(col, "#000000", 0.25), seg=14, bevel=0.012), "shin_" + side)
        return self

    def gloves(self, col=None):
        s, J = self.s, self.J
        col = col or s["hands"]
        for side in ("l", "r"):
            el, wr = J["elbow_" + side], J["wrist_" + side]
            self.add(limb(wr.lerp(el, 0.45), wr, s["arm_r"][1] * 1.2, s["arm_r"][2] * 1.3, col=col), "fore_" + side)
        return self

    def belt(self, col=P.leather_dark, buckle=P.gold):
        s, J = self.s, self.J
        wr = s["torso_r"][0]
        z = s["waist"]
        ring = lathe([(wr * 1.04, z - 0.045), (wr * 1.1, z - 0.03), (wr * 1.1, z + 0.03), (wr * 1.04, z + 0.045)], col=col, seg=20, scale=(1.0, s["torso_flat"], 1.0))
        self.add(ring, "hips")
        if buckle:
            self.add(box((0.075, 0.03, 0.065), at=(0, wr * s["torso_flat"] * 1.1, z), col=buckle, bevel=0.012, mat=METAL()), "hips")
        return self

    def skirt(self, col, length=0.36, flare=1.3, trim=None):
        """Подол накидки/кольчуги от пояса вниз."""
        s = self.s
        wr = s["torso_r"][0]
        z = s["waist"] - 0.02
        prof = [(wr * flare, z - length), (wr * (1.0 + (flare - 1.0) * 0.5), z - length * 0.5), (wr * 1.06, z)]
        self.add(lathe(prof, col=col, seg=20, scale=(1.0, s["torso_flat"] * 1.05, 1.0), smooth=180), "hips")
        if trim:
            self.add(lathe([(wr * flare * 1.02, z - length - 0.01), (wr * flare * 1.02, z - length + 0.035)], col=trim, seg=20, scale=(1.0, s["torso_flat"] * 1.05, 1.0)), "hips")
        return self

    def pauldrons(self, col=P.steel, size=1.0, mat=None, spike=None):
        s, J = self.s, self.J
        for side, sx in (("l", -1.0), ("r", 1.0)):
            pos = J["shoulder_" + side] + Vector((sx * 0.025, 0, 0.035))
            self.add(sphere(1.0, at=pos, col=col, scale=(0.135 * size, 0.13 * size, 0.1 * size), seg=14, mat=mat or METAL()), "arm_" + side)
            if spike:
                self.add(cone(0.035 * size, 0.14 * size, at=pos + Vector((sx * 0.04, 0, 0.07 * size)), col=spike, seg=8, rot=(0, sx * 25, 0), mat=METAL()), "arm_" + side)
        return self

    def helmet(self, col=P.steel, plume=None, nasal=True, cheeks=True, horns=None):
        s, J = self.s, self.J
        hr, h = s["head_r"], J["head"]
        prof = [(hr * 1.09, 0.03), (hr * 1.12, 0.06), (hr * 0.98, 0.15), (hr * 0.6, 0.22), (hr * 0.2, 0.245), (0.0, 0.25)]
        prof = [(r, z * hr / 0.19) for r, z in prof]
        self.add(lathe(prof, at=h, col=col, seg=20, mat=METAL(), smooth=180, scale=s["head_scale"]), "head")
        self.add(lathe([(hr * 1.15, 0.015), (hr * 1.17, 0.035), (hr * 1.15, 0.055)], at=h, col=mix(col, "#000000", 0.3), seg=20, mat=METAL(), scale=s["head_scale"]), "head")
        if nasal:
            self.add(box((0.035, 0.025, 0.13), at=h + Vector((0, hr * 1.06, -0.015)), col=col, bevel=0.008, mat=METAL()), "head")
        if cheeks:
            for sx in (-1.0, 1.0):
                self.add(box((0.03, 0.13, 0.15), at=h + Vector((sx * hr * 0.98, 0.02, -0.04)), col=col, bevel=0.012, mat=METAL()), "head")
        if plume:
            for i in range(6):
                t = i / 5.0
                ang = math.radians(-35 + t * 150)
                pos = h + Vector((0, -math.cos(ang) * hr * 1.02, math.sin(ang) * hr * 1.02 + 0.08))
                self.add(sphere(0.06 + 0.025 * math.sin(t * math.pi), at=pos, col=plume, scale=(0.55, 1.0, 1.25), seg=10), "head")
        if horns:
            for sx in (-1.0, 1.0):
                base = h + Vector((sx * hr * 0.95, 0, 0.1))
                self.add(limb(base, base + Vector((sx * 0.12, 0.02, 0.1)), 0.04, 0.028, col=horns, seg=8), "head")
                self.add(limb(base + Vector((sx * 0.12, 0.02, 0.1)), base + Vector((sx * 0.13, 0.05, 0.24)), 0.028, 0.006, col=horns, seg=8), "head")
        return self

    def hood(self, col, depth=1.0):
        s, J = self.s, self.J
        hr, h = s["head_r"], J["head"]
        shell = sphere(hr * 1.16, at=h + Vector((0, -0.025, 0.02)), col=col, scale=(1.0, 1.05, 1.08), seg=18)
        self.add(shell, "head")
        self.add(cone(hr * 0.5, 0.22 * depth, at=h + Vector((0, -hr * 0.75, hr * 0.75)), col=col, seg=10, rot=(-115, 0, 0)), "head")
        self.add(lathe([(s["torso_r"][2] * 1.25, -0.06), (s["torso_r"][2] * 0.9, 0.05), (0.1, 0.11)], at=J["shoulders"], col=col, seg=18, scale=(1.0, 0.85, 1.0), smooth=180), "chest")
        return self

    def hair(self, col, long=False):
        s, J = self.s, self.J
        hr, h = s["head_r"], J["head"]
        self.add(sphere(hr * 1.07, at=h + Vector((0, -0.03, 0.035)), col=col, scale=(1.0, 1.0, 0.95), seg=16), "head")
        if long:
            self.add(limb(h + Vector((0, -hr * 0.8, 0.0)), h + Vector((0, -hr * 1.1, -0.32)), 0.1, 0.045, col=col, seg=10), "head")
        return self

    def beard(self, col, size=1.0):
        s, J = self.s, self.J
        hr, h = s["head_r"], J["head"]
        self.add(sphere(hr * 0.72 * size, at=h + Vector((0, hr * 0.5, -hr * 0.62)), col=col, scale=(1.05, 0.8, 1.0), seg=12), "head")
        return self

    def cape(self, col, length=0.92, width=0.56, trim=None):
        s, J = self.s, self.J
        back = -s["torso_r"][1] * s["torso_flat"] - 0.035
        top = J["shoulders"] + Vector((0, back, 0.03))
        sheet = box((width, 0.035, length), at=top + Vector((0, -length * 0.085, -length * 0.5)), col=col, bevel=0.015, rot=(10, 0, 0))
        bm_width = width
        for v in sheet.data.vertices:
            t = (top.z - v.co.z) / length
            v.co.x *= 0.78 + 0.34 * t
            v.co.y -= abs(v.co.x) / bm_width * 0.12
        self.add(sheet, "chest")
        if trim:
            low = top + Vector((0, -length * 0.17, -length))
            self.add(box((width * 1.1, 0.04, 0.05), at=low, col=trim, bevel=0.012, rot=(10, 0, 0)), "chest")
        for sx in (-1.0, 1.0):
            self.add(sphere(0.045, at=J["shoulders"] + Vector((sx * s["shoulder_w"] * 0.62, s["torso_r"][2] * s["torso_flat"] * 0.75, 0.0)), col=P.gold, seg=10, mat=METAL()), "chest")
        return self

    def emblem(self, col=P.gold, shape="diamond"):
        s, J = self.s, self.J
        y = s["torso_r"][1] * s["torso_flat"] + 0.004
        z = (s["chest"] + s["shoulder"]) * 0.5 - 0.03
        if shape == "diamond":
            pts = [(0, 0.085), (0.06, 0), (0, -0.085), (-0.06, 0)]
        else:
            pts = [(-0.025, 0.1), (0.025, 0.1), (0.025, 0.025), (0.08, 0.025), (0.08, -0.025), (0.025, -0.025), (0.025, -0.12), (-0.025, -0.12), (-0.025, -0.025), (-0.08, -0.025), (-0.08, 0.025), (-0.025, 0.025)]
        ob = prism(pts, 0.02, col=col, mat=METAL())
        move(ob, at=(0, y + 0.01, z), rot=(90 - s["lean"], 0, 180))
        self.add(ob, "chest")
        return self

    def grip(self, side="r"):
        """Точка хвата и направление «вперёд из кулака» для оружия."""
        return self.J["hand_" + side].copy()

    def sword(self, side="r", length=0.82, blade=P.steel, guard=P.gold, tilt=28.0, width=0.06):
        g = self.grip(side)
        parts = [
            cyl(0.024, 0.2, col=P.leather_dark, seg=10, rot=(90, 0, 0), at=(0, 0.0, 0)),
            sphere(0.036, at=(0, -0.115, 0), col=guard, seg=10, mat=METAL()),
            box((0.24, 0.04, 0.045), at=(0, 0.115, 0), col=guard, bevel=0.012, mat=METAL()),
            prism([(-width / 2, 0), (width / 2, 0), (width / 2, length - 0.12), (0, length), (-width / 2, length - 0.12)], 0.018, at=(0, 0.13, -0.009), col=blade, mat=METAL(), bevel=0.006),
        ]
        ob = join(parts, "sword")
        move(ob, at=g, rot=(tilt, 0, 0))
        self.add(ob, "fore_" + side)
        return self

    def axe(self, side="r", length=0.7, head=P.steel, tilt=30.0, size=1.0):
        g = self.grip(side)
        parts = [
            cyl(0.026, length, col=P.wood_dark, seg=10, rot=(90, 0, 0), at=(0, length * 0.5 - 0.14, 0)),
            prism([(0.0, -0.09), (0.2, -0.16), (0.24, 0.0), (0.2, 0.16), (0.0, 0.09)], 0.03, at=(0.0, length - 0.24, -0.015), col=head, mat=METAL(), bevel=0.008),
            box((0.07, 0.14, 0.05), at=(0, length - 0.24, 0), col=P.iron, bevel=0.01, mat=METAL()),
        ]
        ob = join(parts, "axe")
        move(ob, scale=size)
        move(ob, at=g, rot=(tilt, 0, 90))
        self.add(ob, "fore_" + side)
        return self

    def club(self, side="r", length=0.85, col=P.wood_dark, spikes=True, size=1.0, tilt=30.0):
        g = self.grip(side)
        parts = [limb((0, -0.12, 0), (0, length, 0), 0.035, 0.1, col=col, seg=10)]
        if spikes:
            for i in range(6):
                a = i * 60.0
                parts.append(cone(0.022, 0.07, at=(math.cos(math.radians(a)) * 0.085, length - 0.1 - (i % 2) * 0.14, math.sin(math.radians(a)) * 0.085), col=P.steel, seg=6, rot=(0, 90 - a, 0), mat=METAL()))
        ob = join(parts, "club")
        move(ob, scale=size)
        move(ob, at=g, rot=(tilt, 0, 0))
        self.add(ob, "fore_" + side)
        return self

    def spear(self, side="r", length=1.9, tilt=12.0):
        g = self.grip(side)
        parts = [
            cyl(0.02, length, col=P.wood, seg=8, rot=(90, 0, 0), at=(0, length * 0.5 - 0.6, 0)),
            cone(0.045, 0.24, at=(0, length - 0.6, 0), col=P.steel, seg=8, rot=(-90, 0, 0), mat=METAL()),
        ]
        ob = join(parts, "spear")
        move(ob, at=g, rot=(tilt, 0, 0))
        self.add(ob, "fore_" + side)
        return self

    def torch(self, side="l", tilt=55.0):
        g = self.grip(side)
        parts = [
            cyl(0.022, 0.5, col=P.wood_dark, seg=8, rot=(90, 0, 0), at=(0, 0.13, 0)),
            sphere(0.06, at=(0, 0.4, 0), col=P.black, seg=8),
            sphere(0.085, at=(0, 0.46, 0), col=P.fire, seg=10, scale=(0.8, 1.5, 0.8), mat=glow("fire", P.fire, 6.0)),
        ]
        ob = join(parts, "torch")
        move(ob, at=g, rot=(tilt, 0, 0))
        self.add(ob, "fore_" + side)
        return self

    def crossbow(self, side="l", col=P.wood, tilt=8.0, size=1.0):
        g = self.grip(side)
        parts = [
            box((0.05, 0.5, 0.055), at=(0, 0.12, 0.02), col=col, bevel=0.012),
            box((0.52, 0.04, 0.03), at=(0, 0.33, 0.03), col=P.iron, bevel=0.01, mat=METAL()),
            box((0.012, 0.012, 0.012), at=(0, 0.1, 0.05), col=P.rope, bevel=0),
        ]
        for sx in (-1.0, 1.0):
            parts.append(limb((sx * 0.26, 0.33, 0.03), (0, 0.1, 0.05), 0.006, col=P.rope, seg=5))
            parts.append(box((0.06, 0.035, 0.035), at=(sx * 0.25, 0.3, 0.03), col=P.iron, bevel=0.008, rot=(0, 0, sx * 25), mat=METAL()))
        parts.append(cyl(0.01, 0.34, col=P.steel, seg=6, rot=(90, 0, 0), at=(0, 0.26, 0.055), mat=METAL()))
        ob = join(parts, "crossbow")
        move(ob, scale=size)
        move(ob, at=g, rot=(tilt, 0, 0))
        self.add(ob, "fore_" + side)
        return self

    def shield(self, where="arm", col=P.cloth_blue, rim=P.steel, boss=P.gold, r=0.3, kite=False):
        """Щит: where='arm' — на левой руке, 'back' — за спиной."""
        s, J = self.s, self.J
        if kite:
            pts = [(-r * 0.8, r * 0.7), (r * 0.8, r * 0.7), (r * 0.8, -r * 0.1), (0, -r * 1.35), (-r * 0.8, -r * 0.1)]
            face = prism(pts, 0.045, col=col, bevel=0.012)
            edge = prism([(x * 1.08, y * 1.06) for x, y in pts], 0.03, at=(0, 0, 0.005), col=rim, mat=METAL(), bevel=0.008)
            parts = [face, edge]
        else:
            parts = [
                lathe([(r, 0.0), (r, 0.03), (r * 0.6, 0.055), (0.0, 0.06)], col=col, seg=20),
                lathe([(r * 1.05, -0.005), (r * 1.05, 0.035), (r * 0.94, 0.045), (r * 0.94, -0.005)], col=rim, seg=20, mat=METAL()),
            ]
        parts.append(sphere(r * 0.24, at=(0, 0, 0.06), col=boss, seg=12, scale=(1, 1, 0.6), mat=METAL()))
        ob = join(parts, "shield")
        if where == "back":
            back = -s["torso_r"][1] * s["torso_flat"] - 0.1
            move(ob, at=(0, back, (s["chest"] + s["shoulder"]) * 0.5 - 0.05), rot=(90, 0, 0))
            self.add(ob, "chest")
        else:
            el, wr = J["elbow_l"], J["wrist_l"]
            mid = el.lerp(wr, 0.55)
            move(ob, at=(mid.x - 0.1, mid.y + 0.03, mid.z), rot=(0, -90, 0))
            self.add(ob, "fore_l")
        return self

    # ----- анимации -----

    def anims(self, attack="slash", extra=()):
        """Стандартный набор: idle, walk, attack, death (+ shoot, work, throw по запросу в extra)."""
        R = self.rig
        st = self.s["stride"]

        def leg(phase):
            thigh = [st, 5.0, -st, 10.0]
            shin = [-6.0, -10.0, -24.0, -64.0]
            k = phase // 6
            return (
                [(f, (thigh[(i + k) % 4], 0, 0)) for i, f in enumerate((0, 6, 12, 18))] + [(24, (thigh[k % 4], 0, 0))],
                [(f, (shin[(i + k) % 4], 0, 0)) for i, f in enumerate((0, 6, 12, 18))] + [(24, (shin[k % 4], 0, 0))],
            )

        tr, sr = leg(0)
        tl, sl = leg(12)
        sw = st * 0.7
        R.action("walk", 24, {
            "thigh_r": tr, "shin_r": sr, "thigh_l": tl, "shin_l": sl,
            "arm_r": [(0, (-sw, 0, 0)), (12, (sw, 0, 0)), (24, (-sw, 0, 0))],
            "fore_r": [(0, (30, 0, 0)), (12, (48, 0, 0)), (24, (30, 0, 0))],
            "arm_l": [(0, (sw, 0, 0)), (12, (-sw, 0, 0)), (24, (sw, 0, 0))],
            "fore_l": [(0, (48, 0, 0)), (12, (30, 0, 0)), (24, (48, 0, 0))],
            "hips.loc": [(0, (0, 0, -0.04)), (6, (0, 0, 0.012)), (12, (0, 0, -0.04)), (18, (0, 0, 0.012)), (24, (0, 0, -0.04))],
            "hips": [(0, (0, 0, -6)), (12, (0, 0, 6)), (24, (0, 0, -6))],
            "spine": [(0, (-8, 0, 9)), (12, (-8, 0, -9)), (24, (-8, 0, 9))],
            "head": [(0, (5, 0, -4)), (12, (5, 0, 4)), (24, (5, 0, -4))],
        })
        R.action("idle", 60, {
            "spine": [(0, (-2, 0, 0)), (30, (-4.5, 0, 0)), (60, (-2, 0, 0))],
            "chest": [(0, (0, 0, 0)), (30, (1.5, 0, 0)), (60, (0, 0, 0))],
            "head": [(0, (0, 0, 4)), (30, (2, 0, -4)), (60, (0, 0, 4))],
            "arm_r": [(0, (4, -5, 0)), (30, (7, -7, 0)), (60, (4, -5, 0))],
            "fore_r": [(0, (38, 0, 0)), (30, (43, 0, 0)), (60, (38, 0, 0))],
            "arm_l": [(0, (4, 5, 0)), (30, (7, 7, 0)), (60, (4, 5, 0))],
            "fore_l": [(0, (30, 0, 0)), (30, (34, 0, 0)), (60, (30, 0, 0))],
            "thigh_r": [(0, (-4, 0, -6)), (60, (-4, 0, -6))],
            "thigh_l": [(0, (6, 0, 6)), (60, (6, 0, 6))],
            "shin_l": [(0, (-10, 0, 0)), (60, (-10, 0, 0))],
            "hips.loc": [(0, (0, 0, -0.012)), (30, (0, 0, -0.024)), (60, (0, 0, -0.012))],
        })
        if attack == "slash":
            R.action("attack", 18, {
                "spine": [(0, (-2, 0, 0)), (4, (2, 0, -38)), (8, (-12, 0, 34)), (12, (-8, 0, 40)), (18, (-2, 0, 0))],
                "arm_r": [(0, (4, -5, 0)), (4, (-25, -80, 0)), (8, (70, -45, 0)), (12, (55, 15, 0)), (18, (4, -5, 0))],
                "fore_r": [(0, (38, 0, 0)), (4, (55, 0, 0)), (8, (8, 0, 0)), (12, (25, 0, 0)), (18, (38, 0, 0))],
                "arm_l": [(0, (4, 5, 0)), (4, (25, 12, 0)), (8, (-25, 18, 0)), (18, (4, 5, 0))],
                "fore_l": [(0, (30, 0, 0)), (8, (55, 0, 0)), (18, (30, 0, 0))],
                "thigh_r": [(0, (-4, 0, -6)), (8, (-22, 0, -6)), (18, (-4, 0, -6))],
                "thigh_l": [(0, (6, 0, 6)), (8, (30, 0, 6)), (18, (6, 0, 6))],
                "shin_l": [(0, (-10, 0, 0)), (8, (-32, 0, 0)), (18, (-10, 0, 0))],
                "hips.loc": [(0, (0, 0, -0.012)), (8, (0, 0.1, -0.07)), (18, (0, 0, -0.012))],
                "head": [(0, (0, 0, 0)), (4, (0, 0, 20)), (8, (4, 0, -18)), (18, (0, 0, 0))],
            })
        elif attack == "smash":
            R.action("attack", 22, {
                "spine": [(0, (-2, 0, 0)), (7, (16, 0, -8)), (11, (-32, 0, 6)), (15, (-26, 0, 4)), (22, (-2, 0, 0))],
                "arm_r": [(0, (4, -5, 0)), (7, (165, -12, 0)), (11, (48, -4, 0)), (15, (40, 0, 0)), (22, (4, -5, 0))],
                "fore_r": [(0, (38, 0, 0)), (7, (35, 0, 0)), (11, (6, 0, 0)), (22, (38, 0, 0))],
                "arm_l": [(0, (4, 5, 0)), (7, (150, 12, 0)), (11, (44, 4, 0)), (15, (38, 0, 0)), (22, (4, 5, 0))],
                "fore_l": [(0, (30, 0, 0)), (7, (35, 0, 0)), (11, (8, 0, 0)), (22, (30, 0, 0))],
                "thigh_l": [(0, (6, 0, 6)), (11, (34, 0, 6)), (22, (6, 0, 6))],
                "shin_l": [(0, (-10, 0, 0)), (11, (-36, 0, 0)), (22, (-10, 0, 0))],
                "thigh_r": [(0, (-4, 0, -6)), (11, (-18, 0, -6)), (22, (-4, 0, -6))],
                "hips.loc": [(0, (0, 0, -0.012)), (7, (0, -0.04, 0.0)), (11, (0, 0.12, -0.1)), (22, (0, 0, -0.012))],
                "head": [(0, (0, 0, 0)), (7, (-14, 0, 0)), (11, (12, 0, 0)), (22, (0, 0, 0))],
            })
        elif attack == "stab":
            R.action("attack", 16, {
                "spine": [(0, (-2, 0, 0)), (5, (4, 0, -26)), (8, (-16, 0, 22)), (16, (-2, 0, 0))],
                "arm_r": [(0, (4, -5, 0)), (5, (-30, -18, 0)), (8, (82, -4, 0)), (11, (70, 0, 0)), (16, (4, -5, 0))],
                "fore_r": [(0, (38, 0, 0)), (5, (95, 0, 0)), (8, (4, 0, 0)), (16, (38, 0, 0))],
                "thigh_l": [(0, (6, 0, 6)), (8, (38, 0, 6)), (16, (6, 0, 6))],
                "shin_l": [(0, (-10, 0, 0)), (8, (-38, 0, 0)), (16, (-10, 0, 0))],
                "thigh_r": [(0, (-4, 0, -6)), (8, (-24, 0, -6)), (16, (-4, 0, -6))],
                "hips.loc": [(0, (0, 0, -0.012)), (8, (0, 0.14, -0.08)), (16, (0, 0, -0.012))],
            })
        if "shoot" in extra:
            R.action("shoot", 16, {
                "spine": [(0, (-2, 0, 0)), (4, (-4, 0, -24)), (7, (2, 0, -24)), (16, (-2, 0, 0))],
                "arm_l": [(0, (4, 5, 0)), (4, (84, -22, 0)), (6, (92, -22, 0)), (10, (84, -22, 0)), (16, (4, 5, 0))],
                "fore_l": [(0, (30, 0, 0)), (4, (2, 0, 0)), (6, (14, 0, 0)), (10, (2, 0, 0)), (16, (30, 0, 0))],
                "arm_r": [(0, (4, -5, 0)), (4, (-12, -10, 0)), (16, (4, -5, 0))],
                "fore_r": [(0, (38, 0, 0)), (4, (60, 0, 0)), (16, (38, 0, 0))],
                "head": [(0, (0, 0, 0)), (4, (0, 0, 18)), (10, (0, 0, 18)), (16, (0, 0, 0))],
                "hips.loc": [(0, (0, 0, -0.012)), (6, (0, -0.03, -0.03)), (16, (0, 0, -0.012))],
            })
        if "work" in extra:
            R.action("work", 22, {
                "spine": [(0, (6, 0, -10)), (9, (14, 0, -16)), (13, (-30, 0, 8)), (22, (6, 0, -10))],
                "arm_r": [(0, (60, -10, 0)), (9, (158, -16, 0)), (13, (42, 0, 0)), (22, (60, -10, 0))],
                "fore_r": [(0, (40, 0, 0)), (9, (48, 0, 0)), (13, (6, 0, 0)), (22, (40, 0, 0))],
                "arm_l": [(0, (40, 10, 0)), (9, (70, 20, 0)), (13, (30, 6, 0)), (22, (40, 10, 0))],
                "fore_l": [(0, (50, 0, 0)), (13, (30, 0, 0)), (22, (50, 0, 0))],
                "thigh_l": [(0, (26, 0, 6)), (22, (26, 0, 6))],
                "shin_l": [(0, (-30, 0, 0)), (13, (-40, 0, 0)), (22, (-30, 0, 0))],
                "thigh_r": [(0, (-16, 0, -6)), (22, (-16, 0, -6))],
                "hips.loc": [(0, (0, 0.04, -0.06)), (13, (0, 0.08, -0.1)), (22, (0, 0.04, -0.06))],
            })
        if "throw" in extra:
            R.action("throw", 26, {
                "spine": [(0, (-2, 0, 0)), (10, (22, 0, -20)), (14, (-30, 0, 16)), (26, (-2, 0, 0))],
                "arm_r": [(0, (4, -5, 0)), (10, (190, -20, 0)), (14, (70, 0, 0)), (18, (30, 0, 0)), (26, (4, -5, 0))],
                "fore_r": [(0, (38, 0, 0)), (10, (70, 0, 0)), (14, (4, 0, 0)), (26, (38, 0, 0))],
                "arm_l": [(0, (4, 5, 0)), (10, (175, 20, 0)), (14, (60, 0, 0)), (26, (4, 5, 0))],
                "fore_l": [(0, (30, 0, 0)), (10, (70, 0, 0)), (14, (6, 0, 0)), (26, (30, 0, 0))],
                "thigh_l": [(0, (6, 0, 6)), (14, (36, 0, 6)), (26, (6, 0, 6))],
                "shin_l": [(0, (-10, 0, 0)), (14, (-36, 0, 0)), (26, (-10, 0, 0))],
                "hips.loc": [(0, (0, 0, -0.012)), (10, (0, -0.06, -0.02)), (14, (0, 0.12, -0.09)), (26, (0, 0, -0.012))],
            })
        R.action("death", 30, {
            "root": [(0, (0, 0, 0)), (6, (-12, 0, 0)), (16, (84, 0, 8)), (20, (90, 0, 8)), (30, (90, 0, 8))],
            "root.loc": [(0, (0, 0, 0)), (16, (0, -0.1, 0.16)), (20, (0, -0.1, 0.13)), (30, (0, -0.1, 0.13))],
            "spine": [(0, (-2, 0, 0)), (6, (-22, 0, 0)), (16, (10, 0, 0)), (30, (4, 0, 0))],
            "head": [(0, (0, 0, 0)), (6, (-18, 0, 0)), (16, (20, 0, 18)), (30, (14, 0, 22))],
            "arm_r": [(0, (4, -5, 0)), (8, (70, -50, 0)), (18, (-20, -72, 0)), (30, (-14, -70, 0))],
            "arm_l": [(0, (4, 5, 0)), (8, (60, 50, 0)), (18, (-24, 60, 0)), (30, (-18, 58, 0))],
            "fore_r": [(0, (38, 0, 0)), (18, (20, 0, 0)), (30, (16, 0, 0))],
            "fore_l": [(0, (30, 0, 0)), (18, (26, 0, 0)), (30, (22, 0, 0))],
            "thigh_r": [(0, (-4, 0, -6)), (8, (30, 0, -6)), (18, (4, 0, -14)), (30, (4, 0, -14))],
            "thigh_l": [(0, (6, 0, 6)), (8, (10, 0, 6)), (18, (22, 0, 12)), (30, (20, 0, 12))],
            "shin_l": [(0, (-10, 0, 0)), (18, (-44, 0, 0)), (30, (-40, 0, 0))],
            "shin_r": [(0, (0, 0, 0)), (8, (-40, 0, 0)), (18, (-8, 0, 0)), (30, (-8, 0, 0))],
        })
        return self

    def build(self):
        self.rig.build()
        return self

    def export(self, scale=1.0):
        self.rig.ob.scale = (scale, scale, scale)
        return export(self.name, self.rig.ob)
