"""Воробей: bird_sparrow.glb. Мельче вороны, крылья отдельно."""

from kit import *  # noqa: F401,F403

BODY = "#8a6a48"
WING = "#6a5040"
BEAK = "#3a3028"
SHOULDER = (0.036, 0.015, 0.015)


def _wing(sx, name):
	s = 0.72
	pts = [
		(sx * 0.03 * s, 0.07 * s),
		(sx * 0.18 * s, 0.11 * s),
		(sx * 0.34 * s, 0.08 * s),
		(sx * 0.42 * s, 0.01 * s),
		(sx * 0.30 * s, -0.05 * s),
		(sx * 0.12 * s, -0.07 * s),
		(sx * 0.03 * s, -0.05 * s),
	]
	ob = prism(pts, 0.012, at=(0, 0, 0.01), col=WING, bevel=0.004, name=name)
	pivot(ob, (sx * SHOULDER[0], SHOULDER[1], SHOULDER[2]))
	return ob


def build(show):
	reset()
	s = 0.72
	parts = [
		sphere(0.09 * s, at=(0, -0.01, 0.0), scale=(0.78, 1.25, 0.85), col=BODY),
		sphere(0.05 * s, at=(0, 0.1, 0.03), col=BODY),
		cone(0.014 * s, 0.05 * s, at=(0, 0.13, 0.025), rot=(-90, 0, 0), col=BEAK),
		box((0.07 * s, 0.12 * s, 0.012 * s), at=(0, -0.14, 0.025), rot=(-12, 0, 0), col=mix(BODY, P.black, 0.15), bevel=0.003),
		sphere(0.04 * s, at=(0, -0.02, -0.01), scale=(0.9, 1.0, 0.7), col=mix(P.bone, P.thatch, 0.4)),
	]
	for sx in (1.0, -1.0):
		parts.append(sphere(0.009, at=(sx * 0.028, 0.115, 0.045), col=P.black, seg=8))
	body = join(parts, "body")
	wing_r = _wing(1.0, "wing_r")
	wing_l = _wing(-1.0, "wing_l")
	if show:
		preview("bird_sparrow", [body, wing_r, wing_l], yaw=35, pitch=18, zoom=0.55)
	return export("bird_sparrow", [body, wing_r, wing_l])
