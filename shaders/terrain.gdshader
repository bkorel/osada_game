shader_type spatial;
// Земля: цвет приходит из вершин, шум добавляет пятна и мелкую фактуру.
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float big = texture(noise_tex, wpos.xz * 0.021).r;
	float mid = texture(noise_tex, wpos.xz * 0.11 + vec2(0.37, 0.11)).r;
	float fine = texture(noise_tex, wpos.xz * 0.63).r;
	vec3 c = COLOR.rgb;
	c *= mix(0.8, 1.16, big) * mix(0.9, 1.1, mid) * mix(0.94, 1.06, fine);
	// брусчатка во дворе (канал A вершины = 0 там, где мощение)
	float paved = 1.0 - COLOR.a;
	vec2 cell = wpos.xz * 0.9 + vec2(floor(wpos.z * 0.9) * 0.5, 0.0);
	vec2 g = abs(fract(cell) - 0.5);
	float joint = smoothstep(0.38, 0.47, max(g.x, g.y));
	c = mix(c, c * 0.62, joint * paved);
	ALBEDO = c;
	ROUGHNESS = 0.95;
	SPECULAR = 0.12;
}
