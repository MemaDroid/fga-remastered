shader_type spatial;

// Фасад здания: окна генерируются в шейдере по мировым координатам —
// ноль геометрии и текстур. На инстансе: COLOR.rgb — тон фасада,
// COLOR.a — высота крыши (для «короны»-акцента), INSTANCE_CUSTOM —
// (сид, витрина, плотность светящихся окон, оттенок акцента или -1).

uniform vec3 glass_dark : source_color = vec3(0.015, 0.02, 0.032);
uniform vec3 warm : source_color = vec3(1.0, 0.72, 0.42);
uniform vec3 cool : source_color = vec3(0.75, 0.85, 1.0);
// множитель свечения окон/витрин: день ~0, ночь 1 (daycycle.gd)
uniform float window_glow = 1.0;

varying vec3 wpos;
varying vec3 wnorm;
varying vec4 icol4;
varying vec4 icust;

float h21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	icol4 = COLOR;
	icust = INSTANCE_CUSTOM;
}

void fragment() {
	vec3 tint = icol4.rgb;
	float btop = icol4.a * 250.0;
	float seed = icust.x;
	float commercial = icust.y;
	float litd = icust.z;
	float accent = icust.w;

	// крыша
	if (abs(wnorm.y) > 0.5) {
		float g = 0.85 + 0.3 * h21(floor(wpos.xz * 1.3));
		ALBEDO = tint * 0.62 * g + vec3(0.015);
		ROUGHNESS = 0.95;
	} else {
		float u = (abs(wnorm.x) > 0.5) ? wpos.z : wpos.x;
		float fy = wpos.y - 0.18;

		float fid = floor(fy / 3.0);
		float inf = fy - fid * 3.0;

		vec3 col = tint;
		// межэтажный пояс
		float slab = 1.0 - smoothstep(0.10, 0.26, inf);
		col = mix(col, col * 0.62, slab * 0.7);
		// цоколь чуть темнее
		col *= mix(0.72, 1.0, smoothstep(0.0, 2.2, fy));
		// лёгкая вариация тона по этажам — фасад не «плоский»
		col *= 0.96 + 0.08 * h21(vec2(fid + seed * 13.7, seed * 3.0));

		vec3 emit = vec3(0.0);

		float uo = floor(seed * 8.0) * 1.37;
		float cid = floor((u + uo) / 2.4);
		float wu = fract((u + uo) / 2.4);
		bool winx = wu > 0.22 && wu < 0.78;
		bool winy = inf > 0.85 && inf < 2.5;

		if (commercial > 0.5 && fid < 0.5) {
			// витрина первого этажа
			if (inf > 0.45 && inf < 2.65 && wu > 0.06 && wu < 0.94) {
				col = vec3(0.02, 0.022, 0.03);
				emit += mix(warm, cool, h21(vec2(seed, 3.0))) * 1.9;
			} else {
				col = tint * 1.35;
			}
		} else if (winx && winy) {
			// окно: светится или тёмное стекло
			float r = h21(vec2(cid, fid) + vec2(seed * 61.7, seed * 12.9));
			if (r < litd) {
				vec3 wc = mix(warm, cool, h21(vec2(cid * 3.1, fid + seed)));
				emit += wc * (0.75 + 1.1 * h21(vec2(cid + fid * 7.0, seed)));
				col = vec3(0.03);
			} else {
				col = glass_dark * (1.0 + 0.5 * h21(vec2(cid, fid)));
			}
		}

		// потёки-грязь под окнами (не на витринах)
		if (winx && inf > 2.52 && inf < 2.88 && (commercial < 0.5 || fid > 0.5)) {
			float grime = smoothstep(2.52, 2.62, inf) * (1.0 - smoothstep(2.78, 2.88, inf));
			float wcenter = smoothstep(0.3, 0.38, wu) * (1.0 - smoothstep(0.62, 0.7, wu));
			col = mix(col, col * 0.8, grime * wcenter * 0.55);
		}

		// цветная «корона» у крыши
		if (accent >= 0.0) {
			float band = smoothstep(btop - 3.6, btop - 2.6, wpos.y);
			vec3 acc = hsv2rgb(vec3(accent, 0.62, 0.85));
			col = mix(col, acc * 0.9, band * 0.85);
			emit += acc * band * 0.22;
		}

		ALBEDO = col;
		EMISSION = emit * mix(0.04, 1.0, window_glow);
		ROUGHNESS = 0.92;
	}
}
