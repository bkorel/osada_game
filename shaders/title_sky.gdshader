shader_type sky;

uniform sampler2D mist : repeat_enable, filter_linear_mipmap;
uniform float elapsed;
uniform float night;
uniform float twilight;
uniform bool dawn;
uniform vec3 moon_dir;
uniform vec3 sun_dir;

// Стереографическая проекция не рвёт звёздное поле на стыке долгот.
float stars(vec3 ray) {
	vec2 p = ray.xz * (54.0 / (1.0 + ray.y));
	vec3 seed = fract(floor(p).xyx * vec3(0.1031, 0.1030, 0.0973));
	seed += dot(seed, seed.yzx + 33.33);
	vec3 rnd = fract((seed.xxy + seed.yzz) * seed.zyx);
	vec2 offset = fract(p) - (0.18 + 0.64 * rnd.xy);
	float size = 0.048 + 0.075 * pow(rnd.z, 7.0);
	float point = 1.0 - smoothstep(0.0, size, length(offset));
	float pulse = 0.85 + 0.15 * sin(elapsed * (1.2 + rnd.x) + 32.0 * rnd.y);
	return point * pulse * smoothstep(0.31, 0.97, rnd.z);
}

float crater(vec2 p, vec2 center, float radius) {
	float d = length(p - center) / radius;
	return smoothstep(0.68, 0.95, d) - smoothstep(0.94, 1.18, d)
		- 0.75 * (1.0 - smoothstep(0.55, 0.94, d));
}

vec3 moon_face(vec3 ray) {
	// Местные оси диска поворачиваются вместе с луной. Моря не плывут за облаками.
	vec3 right = normalize(cross(moon_dir, vec3(0.0, 1.0, 0.0)));
	vec2 p = vec2(dot(ray, right), dot(ray, cross(right, moon_dir))) / 0.039;
	float z = sqrt(max(0.0, 1.0 - dot(p, p)));
	vec2 uv = p * (0.48 - 0.16 * z) + vec2(0.52, 0.17);
	float seas = smoothstep(0.43, 0.64, texture(mist, uv).r);
	float grain = texture(mist, p * 1.7).r;
	float relief = crater(p, vec2(-0.41, 0.26), 0.18)
		+ crater(p, vec2(-0.22, 0.47), 0.09)
		+ crater(p, vec2(0.48, -0.31), 0.13)
		+ crater(p, vec2(-0.14, -0.64), 0.08);
	float shading = 0.69 + 0.36 * z + 0.18 * p.y - 0.14 * p.x;
	return mix(vec3(1.34, 1.56, 1.68), vec3(0.48, 0.68, 0.87), seas)
		* shading * (0.90 + 0.20 * grain + 0.18 * relief);
}

vec3 clouds(vec3 ray, vec3 sky_color, float moon_dist, float sunlight) {
	// Два слоя над миром. На горизонте облака сжимаются в тонкие полосы.
	vec2 p = ray.xz * (0.49 / (ray.y + 0.11));
	vec2 wind = elapsed * vec2(0.0045, -0.0016);
	float body = texture(mist, p + wind).r;
	float wisps = texture(mist, 2.45 * p + 1.33 * wind + vec2(0.13, 0.39)).r;
	float density = 0.69 * body + 0.31 * wisps;
	float cover = smoothstep(0.48, 0.65, density) * smoothstep(0.025, 0.13, ray.y);
	float edge = 1.0 - smoothstep(0.51, 0.66, density);
	float top = clamp(0.28 + 2.8 * (body - texture(mist, p + wind + vec2(0.03, 0.04)).r), 0.0, 1.0);
	vec3 shade = mix(vec3(0.51, 0.65, 0.81), vec3(0.017, 0.030, 0.084), night);
	shade = mix(shade, vec3(0.31, 0.17, 0.31), twilight);
	vec3 rim = mix(vec3(1.2, 1.21, 1.17), vec3(0.10, 0.17, 0.31), night);
	vec3 gold = dawn ? vec3(1.62, 0.94, 0.59) : vec3(1.47, 0.48, 0.22);
	rim = mix(rim, gold * (0.72 + sunlight), twilight);
	rim += vec3(0.33, 0.51, 0.66) * exp(-moon_dist * 8.0) * night;
	vec3 cloud = mix(shade, rim, 0.64 * top + 0.36 * edge);
	// Лёгкая вуаль перед диском, даже если через него проходит плотное облако.
	cover *= 0.89 - 0.75 * night * (1.0 - smoothstep(0.04, 0.14, moon_dist));
	return mix(sky_color, cloud, cover);
}

void sky() {
	vec3 ray = EYEDIR;
	float h = max(0.0, ray.y);
	vec3 horizon = mix(vec3(0.69, 0.84, 0.97), vec3(0.068, 0.11, 0.22), night);
	vec3 blue = mix(vec3(0.085, 0.32, 0.71), vec3(0.005, 0.012, 0.057), night);
	vec3 sunset = dawn ? vec3(1.49, 0.72, 0.44) : vec3(1.43, 0.38, 0.13);
	horizon = mix(horizon, sunset, twilight);
	blue = mix(blue, vec3(0.14, 0.105, 0.32), twilight);
	vec3 col = mix(horizon, blue, 1.0 - exp(-8.5 * h));
	col *= 1.0 - 0.50 * smoothstep(0.19, 0.78, h);
	col = mix(col, vec3(0.055, 0.07, 0.065) * (1.0 - 0.8 * night), smoothstep(0.0, 0.25, -ray.y));

	// Для отражений достаточно градиента. Мелкие детали — только в видимом небе.
	if (!AT_CUBEMAP_PASS && ray.y > 0.0) {
		float sun_dist = distance(ray, sun_dir);
		float sunlight = exp(-4.6 * sun_dist);
		col += twilight * vec3(1.0, 0.49, 0.16) * (sunlight + 0.68 * exp(-20.0 * sun_dist));
		col += twilight * vec3(2.6, 1.86, 0.84) * (1.0 - smoothstep(0.029, 0.032, sun_dist));
		float d = distance(ray, moon_dir);
		float visible = smoothstep(0.52, 0.98, night);
		if (visible > 0.0) {
			col += vec3(0.83, 0.90, 1.0) * stars(ray) * visible * smoothstep(0.06, 0.20, h);
			col += vec3(0.28, 0.53, 0.94) * visible * (0.35 * exp(-11.0 * d) + exp(-43.0 * d));
			if (d < 0.042) {
				col = mix(col, moon_face(ray), visible * (1.0 - smoothstep(0.038, 0.040, d)));
			}
		}
		col = clouds(ray, col, d, sunlight);
	}
	COLOR = col;
}
