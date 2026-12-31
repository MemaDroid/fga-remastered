shader_type spatial;
render_mode unshaded;

// Неон: цвет на инстансе (instance color), свечение ловит bloom.
// blink=1 — красный маячок, пульсирует.

uniform float strength : hint_range(0.0, 10.0) = 3.2;
uniform float blink = 0.0;

varying vec3 icol;

void vertex() {
	icol = COLOR.rgb;
}

void fragment() {
	vec3 c = icol;
	float pulse = 1.0;
	if (blink > 0.5) {
		pulse = 0.12 + 0.88 * (0.5 + 0.5 * sin(TIME * 2.6));
	}
	ALBEDO = c;
	EMISSION = c * strength * pulse;
}
