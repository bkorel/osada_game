shader_type spatial;
stencil_mode read, compare_not_equal, 1;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Задние грани ограничивают проекцию в кадре. Как у тумана войны, точку поверхности
// берём из глубины. Кромка следует рельефу и настилу, трафарет оставляет фигуры чистыми.
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D fog_tex : filter_nearest, repeat_disable;
uniform float half_size;
uniform float radius;
uniform float age;
uniform float fade;

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
	vec3 offset = world - MODEL_MATRIX[3].xyz;
	float r = length(offset.xz) / radius;
	vec2 fog = texture(fog_tex, 0.5 + world.xz / (2.0 * half_size)).rg;
	if (r > 1.0 || abs(offset.y) > 10.0 || fog.r < 0.5) {
		discard;
	}

	// Два потока пара. Ближний слой смещается с ракурсом и подсвечивает завитки.
	vec2 p = offset.xz / radius;
	vec2 wind = vec2(0.041, 0.025) * age;
	vec2 drift = (CAMERA_POSITION_WORLD.xz - world.xz) / max(CAMERA_POSITION_WORLD.y - world.y, 1.0);
	float low = texture(noise_tex, p * 0.52 + wind).r;
	float high = texture(noise_tex, (p + drift * 0.14) * 0.94 - wind + low * 0.18).r;
	float fog_bank = smoothstep(0.26, 0.73, low * 0.58 + high * 0.42);
	float curl = 1.0 - smoothstep(0.0, 0.12, abs(high + low * 0.34 - 0.68));
	float roll = 1.0 - smoothstep(0.61, 1.0, r + 0.16 * (low - 0.5));
	vec3 mist = mix(vec3(0.13, 0.012, 0.37), vec3(0.53, 0.085, 1.1), fog_bank);
	mist += vec3(0.23, 0.13, 0.36) * curl * fog_bank;
	float body = (0.25 + 0.32 * fog_bank + 0.08 * curl) * roll;
	body *= 0.55 + 0.45 * smoothstep(0.0, 0.32, age - r * 0.12);

	// Внешняя граница не пульсирует и не сжимается, пока идёт урон.
	float rim = smoothstep(0.965, 0.993, r);
	float halo = smoothstep(0.81, 1.0, r);
	vec3 edge = mix(vec3(0.38, 0.028, 0.92), vec3(1.2, 0.48, 1.85), rim);
	vec3 col = mix(mist, edge, halo);
	float opacity = body * fade + halo * (0.34 + 0.52 * rim) * (0.58 + 0.42 * fade);
	ALBEDO = mix(vec3(dot(col, vec3(0.3, 0.59, 0.11))), col, fog.g);
	ALPHA = opacity * mix(0.26, 1.0, fog.g);
}
