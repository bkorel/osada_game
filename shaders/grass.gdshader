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
	// У цветов и грибов тот же материал. Лепестки и шляпки оставляем как есть.
	if (COLOR.g > max(COLOR.r, COLOR.b)) {
		// Как у земли в terrain.gdshader. Весь пучок берёт цвет у корня, до ветра.
		float big = texture(noise_tex, MODEL_MATRIX[3].xz * 0.021).r;
		float clearing = smoothstep(0.28, 0.72, big);
		vec3 turf = mix(vec3(0.096, 0.190, 0.069), vec3(0.190, 0.263, 0.096), clearing);
		vec3 tip = mix(vec3(0.166, 0.320, 0.104), vec3(0.275, 0.377, 0.129), clearing);
		// В сухих куртинах TerrainView сильнее разводит красный и синий каналы.
		float dry = clearing * smoothstep(0.28, 0.86, INSTANCE_CUSTOM.r - INSTANCE_CUSTOM.b);
		tip = mix(tip, vec3(0.445, 0.355, 0.137), dry);
		tint = mix(tint, mix(turf, tip, h), 0.85);
	}
}

void fragment() {
	ALBEDO = tint;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
}
