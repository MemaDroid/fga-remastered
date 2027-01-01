shader_type spatial;

// Тротуарная платформа квартала (поднимается над дорогой на 0.18 м):
// плитка с расшивкой, бордюрная лента по краю, сам бордюр на вертикальном
// срезе. park=1 — газон вместо плитки. Пятна света от фонарей — как в ground.

uniform float park = 0.0;
uniform vec3 pavement_col : source_color = vec3(0.13, 0.135, 0.15);
uniform vec3 curb_col : source_color = vec3(0.185, 0.19, 0.21);
uniform vec3 grass_col : source_color = vec3(0.05, 0.085, 0.042);
uniform vec3 lamp_col : source_color = vec3(1.0, 0.72, 0.38);
// яркость «пятен» фонарей: день 0, ночь 1 (daycycle.gd)
uniform float lamp_boost = 1.0;

varying vec3 wpos;
varying vec3 wnorm;

float h21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float pool(vec2 p, vec2 c) {
	if (abs(c.x) > 330.0 || abs(c.y) > 330.0) return 0.0;
	return smoothstep(7.5, 1.5, distance(p, c));
}

float lamp_glow(vec2 xz) {
	float kx = floor(xz.x / 46.0 + 0.5);
	float ky = floor(xz.y / 46.0 + 0.5);
	float zl = floor((xz.y - 23.0) / 46.0 + 0.5) * 46.0 + 23.0;
	float xl = floor((xz.x - 23.0) / 46.0 + 0.5) * 46.0 + 23.0;
	float g = 0.0;
	g += pool(xz, vec2(kx * 46.0 + 7.2, zl));
	g += pool(xz, vec2(kx * 46.0 - 7.2, zl));
	g += pool(xz, vec2(xl, ky * 46.0 + 7.2));
	g += pool(xz, vec2(xl, ky * 46.0 - 7.2));
	return min(g, 1.0);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 xz = wpos.xz;
	vec3 col;

	if (abs(wnorm.y) > 0.5) {
		if (park > 0.5) {
			float n = h21(floor(xz * 0.9));
			col = grass_col * (0.7 + 0.6 * n);
		} else {
			vec2 tf = fract(xz / 2.0);
			float joint = min(min(tf.x, 1.0 - tf.x), min(tf.y, 1.0 - tf.y));
			float jline = 1.0 - smoothstep(0.0, 0.035, joint);
			float tv = 0.88 + 0.24 * h21(floor(xz / 2.0));
			col = pavement_col * tv;
			col = mix(col, col * 0.5, jline);
			// пятна-выцветы на части плиток — тротуар «в возрасте»
			float blob = smoothstep(0.33, 0.05, length(tf - vec2(0.5)));
			float rnd = h21(floor(xz / 2.0) + 17.0);
			col = mix(col, col * 0.8, blob * step(0.84, rnd) * 0.55);
		}
		// бордюрная лента по краю платформы
		vec2 bc = (floor(xz / 46.0) + 0.5) * 46.0;
		vec2 toe = vec2(17.0) - abs(xz - bc);
		float curb = 1.0 - smoothstep(0.45, 0.9, min(toe.x, toe.y));
		col = mix(col, curb_col, curb * (1.0 - park));
		float lip = 1.0 - smoothstep(0.0, 0.10, min(toe.x, toe.y));
		col = mix(col, curb_col * 1.4, lip * 0.5);
	} else {
		// вертикальный срез — сам бордюр
		float streak = 0.85 + 0.3 * h21(floor(vec2(wpos.y * 4.0, xz.x + xz.y)));
		col = curb_col * streak;
	}

	float glow = lamp_glow(xz);
	col += lamp_col * glow * 0.30 * lamp_boost;

	ALBEDO = col;
	ROUGHNESS = 0.95;
}
