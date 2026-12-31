shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never;

// Кольцо-маркер на земле под маяком задания.

uniform vec4 col : source_color = vec4(1.0, 0.82, 0.12, 0.9);

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float band = smoothstep(0.55, 0.62, d) * (1.0 - smoothstep(0.80, 0.92, d));
	float pulse = 0.6 + 0.4 * sin(TIME * 2.4);
	ALPHA = band * pulse;
	ALBEDO = col.rgb;
}
