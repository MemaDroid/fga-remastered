shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never;

// Пятно света от фар на асфальте: аддитивный «блик» вместо OmniLight.

uniform vec3 pool_col : source_color = vec3(1.0, 0.88, 0.62);
uniform float pool_alpha : hint_range(0.0, 1.0) = 0.30;

void fragment() {
	vec2 d = UV - vec2(0.5, 0.4);
	float a = smoothstep(0.5, 0.08, length(d));
	ALPHA = a * pool_alpha;
	ALBEDO = pool_col;
}
