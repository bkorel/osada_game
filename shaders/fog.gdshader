shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
// Туман войны: полноэкранная пластина. По глубине восстанавливает точку мира
// и смотрит в карту тумана: R — разведано, G — видно сейчас.
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D fog_tex : filter_linear, repeat_disable;
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float half_size = 96.0;
uniform vec3 mist : source_color = vec3(0.13, 0.15, 0.19);
uniform float night = 0.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec3 col = texture(screen_tex, SCREEN_UV).rgb;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	view.xyz /= view.w;
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz, 1.0)).xyz;
	vec2 uv = (world.xz + half_size) / (2.0 * half_size);
	// За краем поля земля видна так же, как ближайшая клетка у края, и с расстоянием уходит в дымку.
	vec2 f = texture(fog_tex, clamp(uv, 0.0, 1.0)).rg;
	float outside = max(max(abs(world.x), abs(world.z)) - half_size, 0.0);
	float far = 1.0 - smoothstep(14.0, 95.0, outside);
	float seen = smoothstep(0.05, 0.95, f.g);
	float known = smoothstep(0.05, 0.95, f.r) * far;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	// Почти серое: граница обзора читается цветом, а не только темнотой.
	// Десятая доля цвета и разница яркости оставляют траву, дорогу и фигуры различимыми.
	vec3 dim = mix(vec3(lum), col, 0.1) * mix(0.86, 0.7, night);
	col = mix(dim, col, seen);
	float n = texture(noise_tex, world.xz * 0.012 + vec2(TIME * 0.008, TIME * 0.005)).r;
	float n2 = texture(noise_tex, world.xz * 0.05 - vec2(TIME * 0.01, 0.0)).r;
	vec3 cloud = mist * (0.75 + 0.7 * n + 0.25 * n2);
	// глубина под обрывом тонет в дымке
	vec3 haze = mix(vec3(0.6, 0.67, 0.74), mist * 1.3, night);
	col = mix(col, haze, smoothstep(-5.0, -17.0, world.y) * 0.45 * step(0.5, outside));
	col = mix(cloud, col, known);
	if (depth < 0.000001) {
		col = mix(cloud, texture(screen_tex, SCREEN_UV).rgb, 0.0);
	}
	ALBEDO = col;
}
