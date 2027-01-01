shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
// Полоска здоровья над фигурой: всегда повёрнута к камере.
instance uniform float frac = 1.0;
instance uniform vec3 tint : source_color = vec3(0.85, 0.16, 0.12);
instance uniform vec4 crest = vec4(0.0);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	// Над целым бойцом оставляем только знак над шлемом. У раненого
	// здоровье занимает нижние 17 см, ранг смещается над полоской.
	float high = (1.0 - UV.y) * 0.52;
	if (crest.w > 0.0 && (frac < 0.0 || high > 0.17)) {
		float x = (UV.x - 0.5) * 1.5;
		float half_count = 0.5 * mod(crest.w - 1.0, 3.0);
		float slot = clamp(round(x / 0.28 + half_count), 0.0, 2.0 * half_count);
		float center = frac < 0.0 ? 0.18 : 0.345;
		vec2 d = abs(vec2(x - 0.28 * (slot - half_count), high - center));
		// Пять цветов и три числа ромбов. С 16-го ранга ромбы становятся звёздами.
		float dist = d.x + d.y;
		if (crest.w > 15.0) {
			dist = max(d.x, d.y) + 2.0 * min(d.x, d.y);
		}
		if (dist > 0.164) {
			discard;
		}
		ALBEDO = dist > 0.118 ? vec3(0.015) : mix(crest.rgb, vec3(1.0), 0.42 * (1.0 - smoothstep(0.0, 0.09, dist)));
	} else {
		vec2 uv = vec2(UV.x, crest.w > 0.0 ? high / 0.17 : UV.y);
		vec2 e = abs(uv - 0.5);
		float border = step(0.46, e.x) + step(0.34, e.y);
		vec3 c = uv.x < 0.04 + frac * 0.92 ? tint : vec3(0.1, 0.09, 0.09);
		ALBEDO = border > 0.0 ? vec3(0.02) : c;
	}
}
