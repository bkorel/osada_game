shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
// Полоска здоровья над фигурой: всегда повёрнута к камере.
instance uniform float frac = 1.0;
instance uniform vec3 tint : source_color = vec3(0.85, 0.16, 0.12);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 e = abs(UV - 0.5);
	float border = step(0.46, e.x) + step(0.34, e.y);
	vec3 c = UV.x < 0.04 + frac * 0.92 ? tint : vec3(0.1, 0.09, 0.09);
	ALBEDO = border > 0.0 ? vec3(0.02) : c;
}
