shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Накладка на фигуру: силуэт, когда фигуру заслоняет стена, и белая вспышка при ударе.
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
instance uniform float flash = 0.0;
instance uniform vec4 xray : source_color = vec4(0.3, 0.6, 1.0, 0.6);

void fragment() {
	float scene = texture(depth_tex, SCREEN_UV).r;
	vec4 p = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene, 1.0);
	float scene_dist = -p.z / p.w;
	float own_dist = -VERTEX.z;
	if (xray.a > 0.0 && own_dist - scene_dist > 1.3) {
		ALBEDO = xray.rgb;
		ALPHA = xray.a;
	} else if (flash > 0.0) {
		ALBEDO = vec3(1.0, 0.93, 0.85);
		ALPHA = flash;
	} else {
		discard;
	}
}
