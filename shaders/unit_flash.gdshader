shader_type spatial;
stencil_mode read, compare_equal, 1;
render_mode blend_add, unshaded, depth_draw_never, shadows_disabled, fog_disabled;
// Трафарет общий для всех фигур. Глубина не даёт подсветить врага поверх спины героя.
// Нулевой слот занимает xray, четвёртый — блик оружия стрелка.
instance uniform float flash : instance_index(1) = 0.0;
instance uniform float moon_rim : instance_index(2) = 0.0;
instance uniform float infantry_side : instance_index(3) = 0.0;
uniform float night = 0.0;
uniform sampler2D fog_tex : hint_default_white, filter_linear, repeat_disable;
uniform float half_size = 1.0;

void fragment() {
	float moon = moon_rim * night;
	if (moon + flash <= 0.0) {
		discard;
	}
	// Накладка идёт после тумана. Даже если ноги в обзоре, копьё может быть за его краем.
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float seen = texture(fog_tex, world.xz / (2.0 * half_size) + 0.5).g;
	if (seen <= 0.05) {
		discard;
	}

	// Холодный свет на верхних плоскостях. Только обращённые к луне скосы
	// ловят боковой блик, на теневой стороне нет светящейся обводки.
	vec3 key = mat3(VIEW_MATRIX) * normalize(vec3(-0.74, 0.83, 0.16));
	float top = max(dot(NORMAL, key), 0.0);
	float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float gloss = smoothstep(0.78, 1.0, dot(NORMAL, normalize(key + VIEW)));
	vec3 cool = vec3(0.40, 0.61, 0.90) * (0.035 * top + 0.085 * top * edge + 0.064 * gloss * gloss);
	cool += COLOR.rgb * (0.045 + 0.14 * top);
	// Мягкий свет неба поднимает тёмные плечи над травой. Цвет стороны
	// заметнее на скосах щита и шлема, середина сохраняет цвет снаряжения.
	if (infantry_side != 0.0) {
		float up = dot(NORMAL, VIEW_MATRIX[1].xyz);
		float sky = smoothstep(-0.5, 0.85, up);
		float rim = smoothstep(0.20, 0.86, edge);
		vec3 accent = infantry_side > 0.0 ? vec3(0.23, 0.68, 1.0) : vec3(1.0, 0.35, 0.14);
		cool += (vec3(0.012, 0.014, 0.017) + 0.07 * COLOR.rgb) * (0.35 + sky);
		cool += accent * (0.022 * sky + 0.105 * rim * (0.48 + 0.52 * sky));
	}

	// Добавляем отражение к уже освещённой броне. Цвет вершин сохраняет
	// различие стали, латунной отделки и ткани даже на пике вспышки.
	float facet = max(dot(NORMAL, vec3(-0.45, 0.62, 0.64)), 0.0);
	vec3 warm = vec3(1.0, 0.73, 0.46) * (0.075 + COLOR.rgb * 0.92);
	warm *= 0.20 + 0.85 * facet + 0.56 * edge * edge;
	ALBEDO = (moon * cool + flash * warm) * smoothstep(0.05, 0.95, seen);
	ALPHA = 1.0;
}
