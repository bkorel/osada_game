shader_type spatial;
stencil_mode write, compare_always, 1;

// Общий трафарет UnitView. Слот отдельно от вспышки удара и силуэта.
instance uniform float shot_glint : instance_index(4) = 0.0;
uniform bool metal;
uniform bool undead;

void vertex() {
	if (undead) {
		// На тёмном капюшоне холодная зелень Некрополиса. Кость и колчан сохраняют свой цвет.
		float hood = smoothstep(1.18, 1.60, VERTEX.y) * (1.0 - smoothstep(0.025, 0.065, COLOR.r));
		COLOR.rgb += vec3(0.045, 0.46, 0.30) * hood;
		COLOR.a = hood * 0.56;
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	METALLIC = metal ? 0.62 : 0.0;
	ROUGHNESS = metal ? 0.36 : 0.84;
	SPECULAR = metal ? 0.6 : 0.35;
	// В сером тумане и на павшем остаётся только краска. Альфу в выход
	// не пишем, чтобы глубина и туман действовали как на остальных бойцов.
	if (shot_glint >= 0.0) {
		float weapon = smoothstep(0.85, 1.0, COLOR.a);
		EMISSION = COLOR.rgb * min(COLOR.a, 0.65) * 0.72;
		vec3 glint = undead ? vec3(0.18, 0.92, 0.58) * COLOR.a : vec3(2.8, 1.55, 0.44) * weapon;
		EMISSION += glint * shot_glint;
	}
}
