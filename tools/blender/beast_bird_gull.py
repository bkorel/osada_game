"""Чайка: bird_gull.glb. Как ворона — тело и крылья wing_l/wing_r отдельно."""

from kit import *  # noqa: F401,F403

BODY = "#e8e4dc"
WING = "#c8d0dc"
BEAK = "#e0a040"
SHOULDER = (0.055, 0.02, 0.02)


def _wing(sx, name):
	pts = [
		(sx * 0.03, 0.08),
		(sx * 0.2, 0.13),
		(sx * 0.4, 0.09),
		(sx * 0.5, 0.01),
		(sx * 0.34, -0.06),
		(sx * 0.14, -0.08),
		(sx * 0.03, -0.05),
	]
	ob = prism(pts, 0.014, at=(0, 0, 0.013), col=WING, bevel=0.005, name=name)
	pivot(ob, (sx * SHOULDER[0], SHOULDER[1], SHOULDER[2]))
	return ob


def build(show):
	reset()
	parts = [
		sphere(0.095, at=(0, -0.01, 0.0), scale=(0.78, 1.4, 0.85), col=BODY),
		sphere(0.055, at=(0, 0.125, 0.038), col=BODY),
		cone(0.017, 0.08, at=(0, 0.165, 0.032), rot=(-90, 0, 0), col=BEAK),
		box((0.09, 0.2, 0.014), at=(0, -0.21, 0.035), rot=(-10, 0, 0), col=mix(BODY, P.stone, 0.2), bevel=0.004),
	]
	for sx in (1.0, -1.0):
		parts.append(sphere(0.011, at=(sx * 0.035, 0.145, 0.058), col=P.black, seg=8))
	body = join(parts, "body")
	wing_r = _wing(1.0, "wing_r")
	wing_l = _wing(-1.0, "wing_l")
	if show:
		preview("bird_gull", [body, wing_r, wing_l], yaw=35, pitch=18, zoom=0.5)
	return export("bird_gull", [body, wing_r, wing_l])
