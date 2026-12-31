shader_type spatial;
// Кора, яблоки и крона живут на одной непрозрачной поверхности.
uniform sampler2D leaves : repeat_enable, filter_linear_mipmap;
instance uniform float cut_height = 0.0;
varying vec3 branch;
varying vec3 local_normal;

void vertex() {
	// Жёлтые шапки старого дуба краснее зелёного. От бересты и древесины
	// их отличает одновременно малая доля синего и высокая доля зелёного.
	COLOR.a = smoothstep(0.012, 0.040, COLOR.g - max(0.72 * COLOR.r, 1.5 * COLOR.b));
	branch = (VERTEX + vec3(0.0, cut_height, 0.0)) / 3.6;
	local_normal = NORMAL;
}

void fragment() {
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
	NORMAL = normalize(mix(NORMAL, face, COLOR.a * 0.36));
	float sky = smoothstep(-0.45, 0.94, local_normal.y);
	vec3 leaf = COLOR.rgb;
	leaf.r = min(leaf.r, leaf.g * 0.83);
	leaf *= mix(vec3(0.44, 0.63, 0.85), vec3(1.02, 1.05, 0.90), sky);
	leaf.r += leaf.g * (0.085 * sky + 0.09 * fold);
	leaf *= 1.0 + fold * 0.86;
	ALBEDO = mix(COLOR.rgb, leaf, COLOR.a);
	ROUGHNESS = 0.84;
	SPECULAR = mix(0.35, 0.16, COLOR.a);
}
