shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never;

// Фейковый конус света под фонарём: аддитивный, ярче к лампе.
// Ни одного настоящего OmniLight в городе — только эти конусы
// и «пятна» в ground/platform шейдерах.

uniform vec3 cone_col : source_color = vec3(1.0, 0.74, 0.42);
uniform float cone_alpha : hint_range(0.0, 1.0) = 0.14;

varying float vh;

void vertex() {
	vh = clamp(VERTEX.y + 0.5, 0.0, 1.0);
}

void fragment() {
	ALPHA = cone_alpha * pow(vh, 1.7);
	ALBEDO = cone_col;
}
