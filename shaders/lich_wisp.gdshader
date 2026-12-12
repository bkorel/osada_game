shader_type spatial;
stencil_mode read, compare_not_equal, 1;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D fog_tex : filter_nearest, repeat_disable;
uniform float half_size;
uniform float age;
uniform bool landed = false;
instance uniform float strength = 1.0;
varying vec2 world_xz;

void vertex() {
	// Череп смотрит на игрока и при повороте камеры.
	mat4 facing = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * facing;
	world_xz = (facing * vec4(VERTEX, 1.0)).xz;
}

// Контур из округлой макушки, скул и трёх зубцов. Координата y растёт вниз.
float skull(vec2 p, float aa) {
	p.x = abs(p.x);
	float crown = length((p + vec2(0.0, 0.13)) * vec2(1.0, 1.08)) - 0.57;
	float cheek = length(p - vec2(0.29, 0.14)) - 0.19;
	float jaw = max(p.x - 0.29, p.y - 0.56);
	jaw = max(jaw, 0.16 - p.y);
	float face = min(crown, min(cheek, jaw));
	float eyes = length((p - vec2(0.235, 0.0)) * vec2(1.0, 1.12)) - 0.164;
	float nose = max(p.x - (p.y - 0.11) * 0.52, p.y - 0.31);
	float teeth = max(abs(p.x - 0.10) - 0.027, 0.40 - p.y);
	float d = max(face, -min(eyes, min(nose, teeth)));
	return 1.0 - smoothstep(-aa, aa, d);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float aa = max(fwidth(p.x), 0.012);
	vec2 fog = texture(fog_tex, 0.5 + world_xz / (2.0 * half_size)).rg;
	float smoke = texture(noise_tex, p * 0.39 + vec2(0.0, age * 0.22)).r;
	float d = length(p);
	float halo = 1.0 - smoothstep(0.14, 1.0, d + (smoke - 0.5) * 0.25);
	vec3 col;
	float opacity;
	if (landed) {
		float bone = skull(p * 1.24, aa);
		col = mix(vec3(0.16, 0.014, 0.39), vec3(1.1, 0.75, 1.55), bone);
		opacity = strength * (0.46 * halo + 0.54 * bone);
	} else {
		float core = 1.0 - smoothstep(0.09, 0.46, d + (smoke - 0.5) * 0.36);
		col = mix(vec3(0.54, 0.045, 1.55), vec3(1.85, 1.13, 2.4), core);
		opacity = max(core, halo * (0.57 + 0.43 * smoke));
	}
	ALBEDO = mix(vec3(dot(col, vec3(0.3, 0.59, 0.11))), col, fog.g);
	ALPHA = opacity * fog.r * mix(0.26, 1.0, fog.g);
}
