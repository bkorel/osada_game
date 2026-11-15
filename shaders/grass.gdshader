shader_type spatial;
render_mode cull_disabled;
// Трава: цвет из вершин и из экземпляра, верхушки качает ветер.
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float sway = 0.16;
varying vec3 tint;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = clamp(VERTEX.y * 2.2, 0.0, 1.0);
	float n = texture(noise_tex, world.xz * 0.03 + vec2(TIME * 0.06, TIME * 0.035)).r - 0.5;
	VERTEX.x += n * sway * h * 2.0;
	VERTEX.z += n * sway * h * 1.2;
	tint = COLOR.rgb * INSTANCE_CUSTOM.rgb;
}

void fragment() {
	ALBEDO = tint;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
}
