"""Ворона из живого мира: bird.glb. Декорация, не боец, поэтому без скелета:
тело одним объектом, крылья wing_l/wing_r отдельными — игровой код ставит их
в плечи и машет сам, поворачивая узлы вокруг оси полёта.

Длина с хвостом около 0.4 м, размах около 0.8 м. Опора под телом в центре:
в игре ворона всегда в воздухе, стоять ей не приходится.
"""

from kit import *  # noqa: F401,F403

BODY = "#2b2b31"
WING = "#383842"
TAIL = "#24242a"
BEAK = "#4c4c55"

# плечо: здесь корень крыла, вокруг этой точки игра его качает
SHOULDER = (0.05, 0.02, 0.02)


def _wing(sx, name):
    """Крыло от тела (x≈0.03) к кончику (x≈0.42), узкое у корня, с загнутым концом."""
    pts = [
        (sx * 0.03, 0.07),
        (sx * 0.18, 0.11),
        (sx * 0.34, 0.08),
        (sx * 0.42, 0.01),
        (sx * 0.30, -0.05),
        (sx * 0.12, -0.07),
        (sx * 0.03, -0.05),
    ]
    ob = prism(pts, 0.014, at=(0, 0, 0.013), col=WING, bevel=0.005, name=name)
    pivot(ob, (sx * SHOULDER[0], SHOULDER[1], SHOULDER[2]))
    return ob


def build(show):
    reset()
    parts = [
        sphere(0.09, at=(0, -0.01, 0.0), scale=(0.78, 1.35, 0.85), col=BODY),
        sphere(0.052, at=(0, 0.115, 0.035), col=BODY),
        cone(0.016, 0.07, at=(0, 0.15, 0.03), rot=(-90, 0, 0), col=BEAK),
        box((0.085, 0.17, 0.014), at=(0, -0.19, 0.035), rot=(-12, 0, 0), col=TAIL, bevel=0.004),
    ]
    for sx in (1.0, -1.0):
        parts.append(sphere(0.011, at=(sx * 0.033, 0.135, 0.055), col=P.black, seg=8))
    body = join(parts, "body")
    wing_r = _wing(1.0, "wing_r")
    wing_l = _wing(-1.0, "wing_l")
    if show:
        preview("bird", [body, wing_r, wing_l], yaw=35, pitch=18, zoom=0.5)
        preview("bird_top", [body, wing_r, wing_l], yaw=15, pitch=75, zoom=0.55)
    return export("bird", [body, wing_r, wing_l])
