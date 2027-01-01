shader_type spatial;

// Земля-плоскость на весь мир: асфальт дорог, осевые и боковые линии,
// зебры у перекрёстков, грунт вне города. Разметка и пятна света от
// фонарей рисуются по мировым координатам — один draw call, ноль текстур.
// Формула фонарей зеркалит _lamps() в scripts/city.gd.

uniform vec3 asphalt_col : source_color = vec3(0.065, 0.070, 0.09);
uniform vec3 paint_col : source_color = vec3(0.55, 0.55, 0.5);
uniform vec3 dirt_col : source_color = vec3(0.045, 0.050, 0.040);
uniform vec3 lamp_col : source_color = vec3(1.0, 0.72, 0.38);
// яркость «пятен» фонарей: день 0, ночь 1 (daycycle.gd)
uniform float lamp_boost = 1.0;

varying vec3 wpos;

float h21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float pool(vec2 p, vec2 c) {
	if (abs(c.x) > 330.0 || abs(c.y) > 330.0) return 0.0;
	return smoothstep(7.5, 1.5, distance(p, c));
}

// Сумма «пятен» от четырёх ближайших фонарей (по два у каждой дороги).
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
}

void fragment() {
	vec2 xz = wpos.xz;
	float halfw = 6.0;
	vec2 kk = floor(xz / 46.0 + 0.5);
	vec2 dd = abs(xz - kk * 46.0);
	bool rx = dd.x < halfw;   // дорога, идущая вдоль Z
	bool rz = dd.y < halfw;   // дорога, идущая вдоль X

	float noise = h21(floor(xz * 0.7)) - 0.5;
	vec3 col = dirt_col * (1.0 + noise * 0.25);
	float rough = 0.95;

	if (rx || rz) {
		col = asphalt_col * (1.0 + noise * 0.12);
		rough = 0.75;
	}

	if (rx && !rz) {
		float dash = step(0.5, fract(xz.y / 7.0));
		float center = (1.0 - smoothstep(0.10, 0.16, dd.x)) * dash * step(9.0, dd.y);
		float edge = smoothstep(4.7, 4.85, dd.x) * (1.0 - smoothstep(5.35, 5.5, dd.x)) * step(9.0, dd.y);
		float cwzone = step(6.0, dd.y) * (1.0 - smoothstep(8.2, 8.6, dd.y));
		float zebra = step(0.45, fract(xz.x / 1.35)) * cwzone;
		col = mix(col, paint_col * 0.9, center * 0.85);
		col = mix(col, paint_col * 0.8, edge * 0.6);
		col = mix(col, paint_col, zebra * 0.65);
		// накат колёс: две тёмные полосы в каждой полосе (вне перекрёстков)
		float lx = abs(mod(xz.x, 6.0) - 3.0);
		float track = smoothstep(0.6, 0.78, lx) * (1.0 - smoothstep(1.0, 1.2, lx));
		col = mix(col, col * 0.74, track * step(9.0, dd.y) * 0.85);
	} else if (rz && !rx) {
		float dash = step(0.5, fract(xz.x / 7.0));
		float center = (1.0 - smoothstep(0.10, 0.16, dd.y)) * dash * step(9.0, dd.x);
		float edge = smoothstep(4.7, 4.85, dd.y) * (1.0 - smoothstep(5.35, 5.5, dd.y)) * step(9.0, dd.x);
		float cwzone = step(6.0, dd.x) * (1.0 - smoothstep(8.2, 8.6, dd.x));
		float zebra = step(0.45, fract(xz.y / 1.35)) * cwzone;
		col = mix(col, paint_col * 0.9, center * 0.85);
		col = mix(col, paint_col * 0.8, edge * 0.6);
		col = mix(col, paint_col, zebra * 0.65);
		// накат колёс — поперёк
		float ly = abs(mod(xz.y, 6.0) - 3.0);
		float track = smoothstep(0.6, 0.78, ly) * (1.0 - smoothstep(1.0, 1.2, ly));
		col = mix(col, col * 0.74, track * step(9.0, dd.x) * 0.85);
	}

	// крупнопятнистый износ покрытия
	col *= 0.94 + 0.12 * h21(floor(xz / 13.0));

	float glow = lamp_glow(xz);
	col += lamp_col * glow * 0.24 * lamp_boost;

	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.15;
}
