shader_type spatial;
stencil_mode read, compare_equal, 1;
render_mode unshaded, depth_draw_never, shadows_disabled, fog_disabled;
// Трафарет общий для всех фигур. Глубина не даёт подсветить врага поверх спины героя.
instance uniform float flash = 0.0;
instance uniform float moon_rim = 0.0;
uniform float night = 0.0;

void fragment() {
	if (flash > 0.0) {
		ALBEDO = vec3(1.0, 0.93, 0.85);
		ALPHA = flash;
	} else {
		float strength = moon_rim * night;
		if (strength <= 0.0) {
			discard;
		}
		// Мягкий блик сверху слева и более узкий по краю силуэта.
		float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float top = max(dot(NORMAL, vec3(-0.45, 0.85, 0.27)), 0.0);
		ALBEDO = vec3(0.24, 0.46, 0.8);
		ALPHA = strength * (0.012 + 0.065 * top + 0.14 * edge * edge);
	}
}
