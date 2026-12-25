shader_type canvas_item;
render_mode unshaded;

void fragment() {
	// Цвет остаётся у кромки, центр и надписи над полем не тонируем.
	vec2 edge = min(UV, vec2(1.0) - UV);
	float d = min(edge.x / 0.09, edge.y / 0.14);
	COLOR.a *= 1.0 - smoothstep(0.0, 1.0, d);
}
