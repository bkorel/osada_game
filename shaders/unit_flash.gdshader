shader_type spatial;
stencil_mode read, compare_equal, 1;
render_mode unshaded, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Вспышка удара там, где трафарет уже отмечен фигурой (номер 1). Сквозь стену номера нет.
instance uniform float flash = 0.0;

void fragment() {
	if (flash <= 0.0) {
		discard;
	}
	ALBEDO = vec3(1.0, 0.93, 0.85);
	ALPHA = flash;
}
