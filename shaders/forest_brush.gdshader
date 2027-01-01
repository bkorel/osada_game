shader_type spatial;
render_mode world_vertex_coords, cull_disabled;

uniform float height = 1.84;
varying vec3 tint;

void vertex() {
	vec2 bend = INSTANCE_CUSTOM.rg;
	float angle = length(bend);
	if (angle > 0.001) {
		// Ствол изгибается дугой от неподвижного корня. Сечение поворачивается
		// вместе со стволом: ветка и лист не растягиваются при сильном нажиме.
		vec3 root = MODEL_MATRIX[3].xyz;
		vec3 offset = VERTEX - root;
		vec3 side = vec3(bend.x, 0.0, bend.y) / angle;
		float radius = height * length(MODEL_MATRIX[1].xyz) / min(angle, 1.25);
		float arc = max(0.0, offset.y) / max(0.001, radius);
		float c = cos(arc);
		float s = sin(arc);
		float reach = radius - dot(side, offset);
		VERTEX += side * (reach * (1.0 - c));
		VERTEX.y = root.y + reach * s + min(0.0, offset.y);
		float along = dot(side, NORMAL);
		NORMAL += side * ((c - 1.0) * along + s * NORMAL.y);
		NORMAL.y = NORMAL.y * c - along * s;
	}
	tint = COLOR.rgb;
	if (tint.g > tint.r) {
		float warmth = smoothstep(0.56, 1.0, INSTANCE_CUSTOM.b);
		tint *= mix(vec3(0.8, 1.0, 1.04), vec3(1.65, 0.74, 0.52), warmth) * INSTANCE_CUSTOM.a;
	}
}

void fragment() {
	ALBEDO = tint;
	ROUGHNESS = 0.87;
	SPECULAR = 0.16;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
