shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D fog_tex : filter_nearest, repeat_disable;
uniform float half_size;
varying vec2 fog_uv;

void vertex() {
	// Разворачиваем к камере только ширину пера, оставляя длину вдоль древка.
	vec3 eye = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	vec2 side = vec2(dot(eye, MODEL_MATRIX[1].xyz), -dot(eye, MODEL_MATRIX[0].xyz));
	VERTEX.xy = VERTEX.x * side / max(length(side), 0.001);
	fog_uv = 0.5 + (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz / (2.0 * half_size);
}

void fragment() {
	// Хвост может ещё быть в тумане, когда сама стрела уже в обзоре.
	float seen = step(0.99, texture(fog_tex, fog_uv).g);
	float t = UV.y;
	float across = abs(UV.x * 2.0 - 1.0) / mix(1.0, 0.12, t);
	float core = 1.0 - smoothstep(0.0, 0.38, across);
	float edge = 1.0 - smoothstep(0.0, 1.0, across);
	float fade = smoothstep(0.0, 0.09, t) * (1.0 - smoothstep(0.05, 1.0, t));
	ALBEDO = vec3(0.80, 0.89, 1.0);
	ALPHA = seen * fade * (0.49 * core + 0.14 * edge);
}
