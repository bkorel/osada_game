shader_type spatial;
render_mode cull_disabled;
// Река: непрозрачная, чтобы на неё ложился туман войны.
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 deep : source_color = vec3(0.10, 0.27, 0.36);
uniform vec3 shallow : source_color = vec3(0.24, 0.50, 0.55);
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 flow = vec2(TIME * 0.035, 0.0);
	float a = texture(noise_tex, wpos.xz * 0.06 + flow).r;
	float b = texture(noise_tex, wpos.xz * 0.17 - flow * 1.7 + vec2(0.4, 0.2)).r;
	float w = a * 0.6 + b * 0.4;
	vec3 c = mix(deep, shallow, smoothstep(0.35, 0.75, w));
	float foam = smoothstep(0.71, 0.76, w);
	ALBEDO = mix(c, vec3(0.85, 0.93, 0.95), foam * 0.55);
	ROUGHNESS = 0.12;
	METALLIC = 0.25;
	SPECULAR = 0.7;
	NORMAL_MAP = vec3(0.5 + (a - 0.5) * 0.5, 0.5 + (b - 0.5) * 0.5, 1.0);
	NORMAL_MAP_DEPTH = 0.6;
}
