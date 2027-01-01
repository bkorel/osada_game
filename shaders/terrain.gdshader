shader_type spatial;
// Земля: цвет приходит из вершин, шум добавляет пятна и мелкую фактуру.
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec2 field_offset;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Редкий мелкий щебень в укатанной земле. На отъезде камеры убираем раньше,
// чем светлые грани станут меньше пикселя.
float gravel(vec2 p, float grain) {
	vec2 grid = p * 2.8;
	vec3 h = fract(vec3(floor(grid).xyx) * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	h = fract((h.xxy + h.yzz) * h.zyx);
	vec2 q = fract(grid) - 0.25 - 0.5 * h.xy;
	float r = length(q * vec2(0.82, 1.3));
	float size = 0.06 + h.z * 0.12;
	float shade = smoothstep(-0.04, 0.04, q.x - q.y) - 0.4;
	return (1.0 - smoothstep(size * 0.55, size + 0.025, r)) * shade
		* smoothstep(0.6, 0.82, h.z + grain * 0.4);
}

void fragment() {
	float big = texture(noise_tex, wpos.xz * 0.021).r;
	float mid = texture(noise_tex, wpos.xz * 0.11 + vec2(0.37, 0.11)).r;
	float fine = texture(noise_tex, wpos.xz * 0.63).r;
	vec3 c = COLOR.rgb;
	// На игровой сетке UV.x — метры от оси дороги, UV.y — сохранность следа.
	// У задника и заставки этих координат нет.
	if (UV.y > 0.0 && COLOR.a > 0.0) {
		float tuft = texture(noise_tex, wpos.xz * 0.047 + field_offset).r;
		float patch = smoothstep(0.35, 0.65, tuft * 0.64 + mid * 0.36);
		float grass = smoothstep(2.6, 4.6, UV.x) * smoothstep(28.0, 31.5, max(abs(wpos.x), abs(wpos.z)));
		// Крупные пятна общие с корнями в grass.gdshader, мелкие зависят от зерна карты.
		float clearing = smoothstep(0.28, 0.72, big);
		vec3 turf = mix(vec3(0.089, 0.175, 0.061), vec3(0.165, 0.238, 0.080), clearing);
		turf *= mix(0.90, 1.08, patch);
		// Узкие тропы уже вписаны в цвет вершин. Не закрашиваем их зеленью.
		float meadow = smoothstep(0.0, 0.08, c.g - c.r);
		c = mix(c, turf, 0.76 * meadow * grass * UV.y);
		if (UV.x < 5.0) {
			float d = UV.x + (tuft - 0.5) * 1.6 + (mid - 0.5) * 1.8 + (fine - 0.5) * 0.95;
			float verge = smoothstep(2.0, 3.85, d);
			vec3 ridge_turf = mix(vec3(0.105, 0.226, 0.044), vec3(0.259, 0.315, 0.062), patch);
			vec3 earth = mix(vec3(0.265, 0.143, 0.060), vec3(0.413, 0.262, 0.119), mid);
			// На бугорке между колёсами местами пробивается низкая зелень.
			float ridge = 1.0 - smoothstep(0.22, 0.88, UV.x + (fine - 0.5) * 0.5);
			earth = mix(earth, ridge_turf, ridge * smoothstep(0.35, 0.72, tuft) * 0.65);
			float wheel = UV.x - 1.06 + (tuft - 0.5) * 0.47 + (mid - 0.5) * 0.23 + (fine - 0.5) * 0.13;
			float groove = 1.0 - smoothstep(0.055, 0.31, abs(wheel));
			float lip = 1.0 - smoothstep(0.04, 0.18, abs(wheel - 0.32));
			earth *= 1.0 + (lip * 0.24 - groove * 0.56) * smoothstep(0.14, 0.63, mid);
			earth *= 1.0 + (fine - 0.5) * 0.48 + gravel(wpos.xz + field_offset, mid) * 0.85
				* (1.0 - smoothstep(38.0, 59.0, length(VERTEX)));
			c = mix(c, mix(earth, turf, verge), UV.y * COLOR.a * (1.0 - smoothstep(3.2, 4.85, UV.x)));
		}
	}
	c *= mix(0.8, 1.16, big) * mix(0.9, 1.1, mid) * mix(0.94, 1.06, fine);
	// брусчатка во дворе (канал A вершины = 0 там, где мощение)
	float paved = 1.0 - COLOR.a;
	vec2 cell = wpos.xz * 0.9 + vec2(floor(wpos.z * 0.9) * 0.5, 0.0);
	vec2 g = abs(fract(cell) - 0.5);
	float joint = smoothstep(0.38, 0.47, max(g.x, g.y));
	c = mix(c, c * 0.62, joint * paved);
	// У самой воды мокрый нанос темнее сухого, граница распадается на косы.
	float wet = 0.0;
	if (abs(wpos.z + 62.0) < 20.0 && wpos.y < 2.0) {
		float center = -62.0 + 6.0 * sin(wpos.x * 0.045) + 3.0 * sin(wpos.x * 0.11 + 1.3);
		float drift = 1.7 * (mid - 0.5) + 0.48 * (fine - 0.5);
		float bar = 1.0 - smoothstep(6.0, 8.7, abs(wpos.z - center) + drift);
		wet = bar * (1.0 - smoothstep(-0.74, -0.13, wpos.y + 0.24 * drift));
		vec3 sand = mix(vec3(0.31, 0.21, 0.117), vec3(0.61, 0.46, 0.235), mid);
		sand *= 0.74 + fine * 0.42 + gravel(wpos.xz + field_offset, mid) * 0.64;
		c = mix(c, sand, bar * 0.75);
		c *= 1.0 - 0.46 * wet;
	}
	ALBEDO = c;
	ROUGHNESS = 0.95 - 0.45 * wet;
	SPECULAR = 0.12;
}
