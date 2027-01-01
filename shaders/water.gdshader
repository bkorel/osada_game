shader_type spatial;
render_mode cull_disabled;
// Вся поверхность непрозрачна, включая рыбу и её след: туман читает глубину.
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 deep : source_color = vec3(0.10, 0.27, 0.36);
uniform vec3 shallow : source_color = vec3(0.24, 0.50, 0.55);
uniform float clock = 0.0;
uniform bool river = false;
uniform sampler2D bed : repeat_disable, filter_linear;
uniform float river_z = -62.0;
uniform float detail = 1.0;
uniform bool shoal = false;
uniform float moon = 0.0;
varying vec3 wpos;
varying vec3 fish;
varying float immersion;

void vertex() {
	vec3 world;
	fish = INSTANCE_CUSTOM.xyz;
	immersion = 0.0;
	if (shoal && UV2.x < 0.5) {
		// Волна от головы к хвосту с растущей амплитудой. Лопасти поворачиваются вместе со стеблем.
		float phase = clock * (9.4 + 1.9 * fish.y) + fish.x;
		float tail = smoothstep(-0.48, 0.85, VERTEX.z);
		float beat = phase - VERTEX.z * 4.8;
		VERTEX.z += VERTEX.x * (tail * 0.64 * cos(beat));
		VERTEX.x += (0.015 + 0.17 * tail * tail) * sin(beat);
		VERTEX.y -= fish.z;
		world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		immersion = MODEL_MATRIX[3].y - world.y;
		// Преломляем луч под водой. Его выход на поверхность виден поверх
		// непрозрачной глади. Порядок по глубине внутри тела сохраняется.
		vec3 ray = normalize(CAMERA_POSITION_WORLD - world);
		vec3 in_water = -refract(-ray, vec3(0.0, 1.0, 0.0), 0.75);
		world += in_water * (immersion / in_water.y);
		world += ray * (0.049 - immersion * 0.04);
	} else {
		world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		if (shoal) {
			world.y += 0.005;
		}
	}
	wpos = world;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

// Вытянутые вдоль русла блики с изломанными, сужающимися концами.
float streak(float x, float width) {
	float aa = max(0.004, fwidth(x) * 0.65);
	return 1.0 - smoothstep(width, width + aa, abs(x));
}

void fragment() {
	if (!river) {
		// Стоячая вода во рву не повторяет течение и берега реки.
		vec2 flow = vec2(clock * 0.035, 0.0);
		float a = texture(noise_tex, wpos.xz * 0.06 + flow).r;
		float b = texture(noise_tex, wpos.xz * 0.17 - flow * 1.7 + vec2(0.4, 0.2)).r;
		float w = a * 0.6 + b * 0.4;
		vec3 c = mix(deep, shallow, smoothstep(0.35, 0.75, w));
		ALBEDO = mix(c, vec3(0.85, 0.93, 0.95), smoothstep(0.71, 0.81, w) * 0.27);
		ROUGHNESS = 0.12;
		METALLIC = 0.25;
		SPECULAR = 0.7;
		NORMAL_MAP = vec3(0.5 + (a - 0.5) * 0.5, 0.5 + (b - 0.5) * 0.5, 1.0);
		NORMAL_MAP_DEPTH = 0.6;
	} else {
		vec2 profile = texture(bed, vec2(0.5) + vec2(wpos.x, wpos.z - river_z) / vec2(textureSize(bed, 0))).rg;
		float depth = smoothstep(0.0, 1.0, profile.y);
		// Поперечная координата следует за всеми излучинами. Колесо крутится в сторону −X.
		vec2 stream = vec2(wpos.x + clock * 1.24, profile.x);
		float broad = texture(noise_tex, stream * vec2(0.025, 0.059)).r;
		float bend = sin(stream.x * 0.53 + profile.x * 1.9 + clock * 0.62) * 0.083;
		stream.y += 0.92 * (broad - 0.5) + bend;
		float ripple = texture(noise_tex, stream * vec2(0.031, 0.143) + vec2(clock * 0.013, 0.0)).r;
		float chop = texture(noise_tex, stream * vec2(0.059, 0.32) - vec2(0.009, 0.014) * clock + 0.35).r;
		float fleck = chop;
		if (detail > 0.5) {
			fleck = texture(noise_tex, stream * vec2(0.15, 0.60) + vec2(clock * 0.09, 0.0)).r;
		}
		float mid = 1.0 - smoothstep(0.6, 5.9, abs(profile.x) + 1.6 * (broad - 0.5));
		float sand = texture(noise_tex, wpos.xz * 0.087 + 0.06 * (vec2(ripple, chop) - 0.5)).r;
		vec3 bank = mix(vec3(0.054, 0.262, 0.191), vec3(0.213, 0.434, 0.244), sand);
		vec3 channel = mix(vec3(0.013, 0.193, 0.195), vec3(0.006, 0.074, 0.133), mid);
		vec3 color = mix(bank, channel, depth);
		color *= 0.73 + (broad - 0.35) * 0.84 + 0.28 * ripple;
		color += vec3(0.012, 0.131, 0.115) * smoothstep(0.54, 0.86, ripple + (broad - 0.5) * 0.53);
		float ribbon = streak(ripple - 0.68, 0.01) * smoothstep(0.49, 0.78, 0.64 * chop + 0.36 * fleck);
		float sparkle = smoothstep(0.70, 0.79, 0.54 * chop + 0.46 * fleck + (ripple - 0.5) * 0.27);
		float lip = 0.078 + 0.061 * (ripple - 0.5) + 0.04 * (chop - 0.5);
		float edge = streak(profile.y - lip, 0.009) * smoothstep(0.36, 0.73, 0.51 * ripple + 0.49 * chop);
		// Короткая расходящаяся волна у головы, две расходящиеся дорожки и тень на дне.
		float wake = 0.0;
		if (shoal && UV2.x > 0.5) {
			float dist = length(UV);
			vec2 ellipse = (UV + vec2(0.24, 0.105)) * vec2(3.12, 1.21);
			color *= 1.0 - (1.0 - smoothstep(0.24, 1.2, length(ellipse))) * 0.54;
			float arc = abs(UV.x) - 0.36 - 0.26 * UV.y + 0.035 * sin(UV.y * 6.0 - 7.0 * clock + fish.x);
			float fade = smoothstep(-0.69, -0.17, UV.y) * (1.0 - smoothstep(0.12, 1.78, UV.y));
			wake = streak(arc, 0.009) * fade * (0.10 + 0.39 * chop);
			wake += streak(dist - 0.8, 0.012) * (1.0 - smoothstep(-0.77, -0.48, UV.y)) * 0.26;
			float pulse = fract(clock * 1.11 + fish.x);
			float ring = length(UV - vec2(0.0, 0.69 + pulse * 0.78));
			wake += streak(ring - 0.19 - pulse * 0.35, 0.01) * sin(3.14159 * pulse) * 0.14;
			wake *= 1.0 - smoothstep(0.22, 0.54, fish.z);
		}
		vec3 normal = normalize(mat3(VIEW_MATRIX) * vec3(0.14 * (chop - 0.5), 1.0, 0.32 * (ripple + chop - 1.0)));
		if (shoal && UV2.x < 0.5) {
			vec3 scales = COLOR.rgb * mix(vec3(0.43, 0.77, 0.74), vec3(1.0, 0.46, 0.061), fish.y);
			float flash = (0.67 + 0.64 * fleck) * (0.86 + 0.14 * sin(clock * 6.8 + fish.x));
			color = mix(scales * flash, color, clamp(0.09 + immersion * 0.92, 0.18, 0.67));
			// Холодный блик на чешуе при низкой луне слабеет с глубиной.
			color += moon * COLOR.rgb * vec3(0.21, 0.28, 0.32) * flash * (1.0 - immersion);
			normal = normalize(mix(normal, FRONT_FACING ? NORMAL : -NORMAL, 0.61));
		}
		// Блик от ряби не должен перекрывать силуэт плывущей рыбы.
		float sheen = edge * 0.50 + ribbon * 0.24 + sparkle * 0.39 + wake;
		if (shoal && UV2.x < 0.5) {
			sheen *= 0.19;
		}
		ALBEDO = mix(color, vec3(0.66, 0.91, 0.96), clamp(sheen, 0.0, 1.0));
		ROUGHNESS = 0.28 - 0.09 * sparkle;
		METALLIC = 0.04;
		SPECULAR = 0.43;
		NORMAL = normal;
		NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	}
}
