shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D fog_tex : hint_default_white, filter_linear, repeat_disable;
uniform float half_size = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float seen = texture(fog_tex, world.xz / (2.0 * half_size) + 0.5).g;
	float halo = 0.17 * (1.0 - smoothstep(0.0, 0.62, abs(r - 0.44)));
	float rim = 1.0 - smoothstep(0.01, 0.07, abs(r - 0.74));
	float arc = smoothstep(-0.6, 0.6, cos(3.0 * atan(p.y, p.x) + 1.8 * TIME));
	ALBEDO = COLOR.rgb;
	ALPHA = (halo + 0.49 * rim * arc) * smoothstep(0.05, 0.95, seen);
}
