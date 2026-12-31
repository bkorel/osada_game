shader_type spatial;
stencil_mode read, compare_not_equal, 1;
render_mode unshaded, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Силуэт, где номер трафарета не наш. Все фигуры пишут один и тот же номер 1,
// поэтому своя спина и другая фигура силуэт не зажигают, а стена и дерево — зажигают.
instance uniform vec4 xray : source_color = vec4(1.0, 0.25, 0.2, 0.26);
instance uniform float infantry_side : instance_index(3) = 0.0;
instance uniform bool is_hero : instance_index(5) = false;
uniform sampler2D fog_tex : hint_default_white, filter_linear, repeat_disable;
uniform float half_size = 1.0;

void fragment() {
	if (xray.a <= 0.0) {
		discard;
	}
	// Силуэт идёт поверх тумана. Проверяем и выступившие за край обзора части.
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float seen = texture(fog_tex, world.xz / (2.0 * half_size) + 0.5).g;
	float opacity = xray.a * smoothstep(0.05, 0.95, seen);
	if (infantry_side > 0.0) {
		// За стеной доспех, руки и оружие накладываются друг на друга.
		// Оставляем сквозной центр и более плотный край каждой формы.
		float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		opacity *= mix(0.10, 0.84, smoothstep(0.28, 0.81, edge));
	}
	ALBEDO = xray.rgb;
	if (is_hero) {
		// Мягкий свет от верхнего края экрана разделяет щит, плащ и оружие.
		// Широкий блик сохраняет форму и у мелких граней на дальней камере.
		vec3 n = normalize(NORMAL);
		float face = clamp(dot(n, VIEW), 0.0, 1.0);
		float edge = 1.0 - smoothstep(0.06, 0.54, face);
		float key = 0.5 + 0.5 * dot(n, normalize(vec3(-0.52, 0.79, 0.32)));
		vec3 middle = xray.rgb * (0.21 + 0.89 * smoothstep(0.22, 0.98, key));
		vec3 glint = mix(xray.rgb, vec3(1.0), 0.15);
		ALBEDO = mix(middle, glint, edge * 0.39);
		opacity *= mix(1.04, 1.22, edge);
	}
	ALPHA = opacity;
}
