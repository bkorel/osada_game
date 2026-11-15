shader_type spatial;
stencil_mode read, compare_not_equal, 1;
render_mode unshaded, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Силуэт, где номер трафарета не наш. Все фигуры пишут один и тот же номер 1,
// поэтому своя спина и другая фигура силуэт не зажигают, а стена и дерево — зажигают.
instance uniform vec4 xray : source_color = vec4(1.0, 0.25, 0.2, 0.26);

void fragment() {
	if (xray.a <= 0.0) {
		discard;
	}
	ALBEDO = xray.rgb;
	ALPHA = xray.a;
}
