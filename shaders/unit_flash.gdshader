shader_type spatial;
stencil_mode read, compare_equal, 1;
render_mode blend_add, unshaded, depth_draw_never, shadows_disabled, fog_disabled;
// Трафарет общий для всех фигур. Глубина не даёт подсветить врага поверх спины героя.
// Нулевой слот занимает xray, четвёртый — блик оружия стрелка.
instance uniform float flash : instance_index(1) = 0.0;
instance uniform float moon_rim : instance_index(2) = 0.0;
instance uniform float infantry_side : instance_index(3) = 0.0;
instance uniform bool is_hero : instance_index(5) = false;
instance uniform bool in_reach : instance_index(6) = false;
// Общий контур, размеченное оружие или целая отдельная деталь.
instance uniform vec4 rank_light : instance_index(7) = vec4(0.0);
uniform float night = 0.0;
uniform sampler2D fog_tex : hint_default_white, filter_linear, repeat_disable;
uniform float half_size = 1.0;

void fragment() {
	float moon = moon_rim * night;
	if (!in_reach && moon + flash + rank_light.w <= 0.0) {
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
	vec3 reflected = vec3(0.40, 0.61, 0.90) * (0.035 * top + 0.085 * top * edge + 0.064 * gloss * gloss);
	reflected += COLOR.rgb * (0.045 + 0.14 * top);
	if (is_hero || infantry_side != 0.0) {
		// Мягкий отсвет справа со стороны камеры проявляет корпус в тени зубцов.
		// Под шлемом и щитом сохраняем тень при любом повороте камеры.
		float sky = smoothstep(-0.60, 0.50, dot(NORMAL, VIEW_MATRIX[1].xyz));
		float bounce = max(dot(NORMAL, vec3(0.64, -0.48, 0.60)), 0.0) * sky;
		reflected += (vec3(0.016, 0.022, 0.032) + 0.12 * COLOR.rgb) * (0.60 * sky + bounce);

		// Цвет ловят скосы с освещённой стороны. У самого контура блик сходит на нет.
		float bevel = smoothstep(0.08, 0.56, edge) * (1.0 - smoothstep(0.72, 0.98, edge));
		bevel *= max(top, bounce);
		if (is_hero) {
			// Светлая отделка ловит золото сильнее тёмной ткани и кожи.
			float trim = smoothstep(0.04, 0.32, dot(COLOR.rgb, vec3(0.21, 0.72, 0.07)));
			vec3 gold = vec3(1.0, 0.72, 0.38) * (0.12 + 0.18 * trim);
			reflected += gold * (0.90 * bounce + 0.80 * bevel);
		} else {
			vec3 accent = infantry_side > 0.0 ? vec3(0.23, 0.68, 1.0) : vec3(1.0, 0.35, 0.14);
			reflected += accent * (0.03 * bounce + 0.19 * bevel);
		}
	}

	// Добавляем отражение к уже освещённой броне. Цвет вершин сохраняет
	// различие стали, латунной отделки и ткани даже на пике вспышки.
	float facet = max(dot(NORMAL, vec3(-0.45, 0.62, 0.64)), 0.0);
	vec3 warm = vec3(1.0, 0.73, 0.46) * (0.075 + COLOR.rgb * 0.92);
	warm *= 0.20 + 0.85 * facet + 0.56 * edge * edge;
	// Янтарный край только на видимой части врага в дуге меча.
	vec3 marked = in_reach ? vec3(1.0, 0.51, 0.08) * (0.08 + 0.88 * smoothstep(0.28, 0.90, edge)) : vec3(0.0);
	if (rank_light.w > 0.0 && !in_reach) {
		float weapon = rank_light.w > 2.5 ? 1.0 : (rank_light.w > 1.5 ? smoothstep(0.86, 0.98, COLOR.a) : 0.0);
		float rim = smoothstep(0.32, 0.95, edge);
		float strength = 0.008 + 0.22 * rim + (0.35 + 0.16 * rim) * weapon;
		marked = rank_light.rgb * strength;
	}
	ALBEDO = (moon * reflected + flash * warm + marked) * smoothstep(0.05, 0.95, seen);
	ALPHA = 1.0;
}
