shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never;

// Столб-маяк задания: аддитивный, без источников света — свечение
// ловит bloom. Ярче у земли, гаснет кверху, слегка пульсирует.
// Меш: цилиндр высотой 56, центр в середине столба (VERTEX.y в [-28, 28]).

uniform vec4 col : source_color = vec4(1.0, 0.82, 0.12, 0.42);

varying float vh;

void vertex() {
	vh = VERTEX.y;
}

void fragment() {
	float fade = smoothstep(26.0, -12.0, vh);
	float pulse = 0.82 + 0.18 * sin(TIME * 2.4);
	ALPHA = col.a * fade * pulse;
	ALBEDO = col.rgb;
}
