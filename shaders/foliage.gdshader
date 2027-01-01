shader_type spatial;
// Кора, яблоки и крона живут на одной непрозрачной поверхности.
uniform sampler2D leaves : repeat_enable, filter_linear_mipmap;
instance uniform float cut_height = 0.0;
instance uniform vec2 cut_root = vec2(0.0);
instance uniform vec2 tuft = vec2(1.0);
#ifdef CLEARING
uniform vec4 clearing;
instance uniform bool needles = false;
#endif
varying vec3 branch;
varying vec3 local_normal;

void vertex() {
	// Жёлтые шапки старого дуба краснее зелёного. От бересты и древесины
	// их отличает одновременно малая доля синего и высокая доля зелёного.
	COLOR.a = step(0.02, COLOR.g - max(0.72 * COLOR.r, 1.5 * COLOR.b));
	vec3 p = VERTEX + vec3(0.0, cut_height, 0.0);
	branch = p / 3.6;
	local_normal = NORMAL;
#ifdef CLEARING
	if (needles) {
		COLOR.a = 0.0;
	}
#endif
	if (COLOR.a > 0.0) {
		// От места ствола зависит весь облик дерева, в том числе при падении.
		vec2 root = cut_height > 0.0 ? cut_root : MODEL_MATRIX[3].xz;
		vec3 phase = root.x * vec3(1.37, -0.61, 0.43) + root.y * vec3(0.72, 1.13, -1.58);
		float spread = sin(phase.x - phase.z);
		float warmth = sin(phase.y + phase.z);

		// Искривляем целые группы веток. По обе стороны шва координаты
		// совпадают, даже если нормали или оттенки у вершин разные.
		vec3 q = p / tuft.x;
		vec3 bend = sin(phase + q.yzx * vec3(1.65, 1.10, 1.35) + q.zxy * vec3(0.95, 1.70, -1.60));
		vec3 offset = bend * vec3(0.23, 0.31, 0.24);
		offset.xz += q.xz * vec2(0.085, -0.075) * spread;
		offset.y += 0.15 * bend.x * bend.z;
		VERTEX += offset * tuft.y;

		// На выступах светлее, в развилках зелень темнее и холоднее.
		float lift = 0.6 * bend.y + 0.4 * bend.x * bend.z;
		float tone = 0.65 * warmth + 0.35 * lift;
		COLOR.r = min(COLOR.r, 0.68 * COLOR.g) * (0.70 + 0.20 * tone);
		COLOR.b = max(COLOR.b, COLOR.g * (0.20 - 0.08 * tone));
		COLOR.rgb *= 0.88 + 0.19 * lift + 0.07 * warmth;
	}
}

void fragment() {
#ifdef CLEARING
	// Вырезаем только нависшую часть между камерой и бойцами. Внизу
	// сохраняются стволы и молодая поросль. Край привязан к ветвям.
	vec3 center = (VIEW_MATRIX * vec4(clearing.xyz, 1.0)).xyz;
	vec3 axis = normalize(center);
	vec3 diff = VERTEX - center;
	float along = dot(diff, axis);
	if (along < -0.35) {
		float span = length(diff - axis * along);
		vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		if (world.y > clearing.y + 0.85 && span < clearing.w + 0.8) {
			float cut = span + 0.32 * sin(world.x * 2.4 + world.z) + 0.27 * sin(world.y * 4.3);
			float noise = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(0.06711, 0.005838))));
			if (cut < clearing.w - 1.1 * noise) { discard; }
		}
	}
#endif
	// У дерева нет развёртки. Три проекции в осях модели сохраняют размер
	// листа на боках и на макушке, вдалеке рисунок усредняется по mip-уровням.
	vec3 w = local_normal * local_normal;
	w *= w;
	w *= w;
	w /= max(dot(w, vec3(1.0)), 0.0001);
	float fold = texture(leaves, branch.zy).r * w.x
			+ texture(leaves, branch.xz).r * w.y
			+ texture(leaves, branch.xy).r * w.z - 0.5;

	// Крупные скосы ловят солнце. На нижних ветках сохраняется холодная тень.
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	face *= sign(dot(face, NORMAL));
	NORMAL = normalize(mix(NORMAL, face, COLOR.a * 0.50));
	float sky = smoothstep(-0.45, 0.94, local_normal.y);
	vec3 leaf = COLOR.rgb;
	leaf *= mix(vec3(0.44, 0.63, 0.85), vec3(1.02, 1.05, 0.90), sky);
	leaf.r += leaf.g * (0.025 * sky + 0.06 * fold);
	leaf *= 1.0 + fold * 0.74;
	ALBEDO = mix(COLOR.rgb, leaf, COLOR.a);
	ROUGHNESS = 0.84;
	SPECULAR = mix(0.35, 0.16, COLOR.a);
}
