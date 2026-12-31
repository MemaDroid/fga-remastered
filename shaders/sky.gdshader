shader_type sky;

// Небо: градиент, зарево у горизонта, звёзды, луна и солнце.
// Все параметры — uniform: их плавно переключает scripts/daycycle.gd
// (День / Закат / Ночь, клавиша T).

uniform vec3 zenith : source_color = vec3(0.010, 0.016, 0.045);
uniform vec3 horizon : source_color = vec3(0.075, 0.065, 0.11);
uniform vec3 below : source_color = vec3(0.03, 0.032, 0.05);
uniform vec3 glow_col : source_color = vec3(0.45, 0.16, 0.06);
uniform vec3 glow_dir = vec3(0.8716, 0.0, -0.4902);
uniform vec3 moon_dir = vec3(-0.42, 0.74, -0.53);
uniform vec3 moon_col : source_color = vec3(0.75, 0.82, 1.0);
uniform vec3 sun_dir = vec3(-0.32, 0.85, -0.42);
uniform vec3 sun_col : source_color = vec3(0.0);
uniform float stars = 1.0;
uniform float moon = 1.0;
uniform float sun_glow = 0.0;

float h21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 col = mix(horizon, zenith, smoothstep(-0.02, 0.5, h));
	col = mix(below, col, smoothstep(-0.12, 0.01, h));

	// зарево у горизонта, ярче в одну сторону
	vec2 flat_d = d.xz;
	float fl = length(flat_d);
	flat_d = fl > 0.0001 ? flat_d / fl : vec2(0.0, 1.0);
	vec2 gd = normalize(glow_dir.xz);
	float az = max(dot(flat_d, gd), 0.0);
	col += glow_col * pow(az, 5.0) * smoothstep(0.22, -0.06, h);

	// звёзды
	if (h > 0.03 && stars > 0.001) {
		vec2 sp = vec2(atan(d.x, d.z), acos(clamp(d.y, -1.0, 1.0))) * vec2(36.0, 26.0);
		vec2 cell = floor(sp);
		float st = h21(cell);
		if (st > 0.9935) {
			vec2 f = fract(sp) - 0.5 - (vec2(h21(cell + vec2(7.1, 3.0)), h21(cell + vec2(3.7, 9.0))) - 0.5) * 0.55;
			float b = smoothstep(0.32, 0.02, length(f));
			col += vec3(0.7, 0.78, 0.95) * b * smoothstep(0.03, 0.3, h) * (0.4 + 0.6 * h21(cell + vec2(1.9, 1.0))) * stars;
		}
	}

	// луна: ореол и диск
	float md = dot(d, moon_dir);
	col += moon_col * pow(max(md, 0.0), 900.0) * 0.35 * moon;
	col += moon_col * 1.8 * smoothstep(0.99965, 0.99985, md) * moon;

	// солнце: диск и лёгкий ореол (день/закат)
	float sd = dot(d, sun_dir);
	col += sun_col * pow(max(sd, 0.0), 2600.0) * sun_glow;
	col += sun_col * pow(max(sd, 0.0), 48.0) * 0.10 * sun_glow;

	COLOR = col;
}
