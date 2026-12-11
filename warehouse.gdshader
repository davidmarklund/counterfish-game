shader_type spatial;

// Aim-banan som gammal lagerlokal i hamnen: tegel med betongsockel och
// vitkalk, betonggolv med gula linjer, trägolv på avsatserna, fraktlådor
// och containrar. Allt ritas med enkla mönster i platta färger, i samma
// stil som figurerna, utan texturer.
//
// Väggar, golv och avsatsernas ovansida räknas i världskoordinater, så att
// mönstret löper vidare mellan block. Lådorna behöver sina egna mått (ram
// längs kanterna, plankor, ränder): _bake_static() lägger sidans koordinater
// i meter i UV och sidans storlek i UV2. Variant (t.ex. mörk låda) ligger i
// UV2.x som hundratal. Så kan alla lådor ritas i ett enda anrop.
uniform int kind = 0;          // 0 vägg, 1 golv, 2 trägolv, 3 trälåda, 4 container
uniform float center_z = 0.0;  // banans mitt: lag 1 (+z) och lag 2 (-z)

varying vec3 wpos;
varying vec3 wnrm;
varying vec2 face_uv;
varying vec2 face_size;
varying float variant;

float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1.0, 0.0)), f.x), mix(h2(i + vec2(0.0, 1.0)), h2(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) { return vn(p) * 0.6 + vn(p * 2.7) * 0.3 + vn(p * 7.1) * 0.1; }

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	face_uv = UV;
	variant = floor(UV2.x / 100.0);
	face_size = vec2(UV2.x - variant * 100.0, UV2.y);
}

vec3 brick(vec2 p) {
	float bh = 0.16, bw = 0.42, mo = 0.02;
	float row = floor(p.y / bh);
	float off = mod(row, 2.0) * 0.5 * bw;
	float col = floor((p.x + off) / bw);
	vec2 f = vec2(mod(p.x + off, bw), mod(p.y, bh));
	if (f.x < mo || f.y < mo) return vec3(0.66, 0.62, 0.55);
	vec3 c = vec3(0.5, 0.22, 0.16) * (0.86 + 0.26 * h2(vec2(col, row)));
	if (f.y > bh - 0.025) c *= 0.84;
	return c;
}

vec3 boards(vec2 p, float bw) {
	float b = floor(p.y / bw);
	float o = h2(vec2(b, 7.0)) * 2.0;
	float seg = floor((p.x + o) / 1.6);
	vec2 f = vec2(mod(p.x + o, 1.6), mod(p.y, bw));
	vec3 c = vec3(0.47, 0.33, 0.21) * (0.82 + 0.3 * h2(vec2(b, seg))) * (0.93 + 0.1 * vn(vec2(p.x * 1.5, p.y * 30.0)));
	if (f.y > bw - 0.02) c *= 0.85;
	if (f.y < 0.012 || f.x < 0.01) c = vec3(0.2, 0.14, 0.1);
	return c;
}

void fragment() {
	vec3 col;
	float rough = 0.85;
	float metal = 0.0;
	bool top = abs(wnrm.y) > 0.5;

	if (kind == 0) {
		// tegel med betongsockel, fläckar av gammal vitkalk
		vec2 p = vec2(wpos.x + wpos.z, wpos.y);
		if (top) {
			col = vec3(0.5, 0.5, 0.49) * (0.92 + 0.12 * fbm(wpos.xz * 2.0));   // betongkrön
		} else if (p.y < 0.55) {
			col = p.y > 0.5 ? vec3(0.38, 0.38, 0.37) : vec3(0.5, 0.5, 0.49) * (0.92 + 0.12 * fbm(p * 2.0));
		} else {
			col = brick(p);
			float w = fbm(p * 0.65 + 11.0);
			if (w > 0.7) col = (w < 0.72 ?vec3(0.7, 0.68, 0.63) : vec3(0.86, 0.84, 0.78)) * (0.95 + 0.05 * vn(p * 9.0));
		}
	} else if (kind == 1) {
		// betongplattor med oljefläckar och gula linjer framför lådraderna
		vec2 p = wpos.xz;
		vec2 f = fract(p);
		if (f.x < 0.014 || f.y < 0.014) {
			col = vec3(0.33, 0.33, 0.32);
		} else {
			col = vec3(0.52, 0.51, 0.49) * (0.94 + 0.1 * h2(floor(p))) * (0.95 + 0.08 * vn(p * 6.0));
			float oil = fbm(p * 1.1 + 3.0);
			if (oil > 0.76) col *= 0.74; else if (oil > 0.72) col *= 0.86;
		}
		float dz = abs(abs(wpos.z - center_z) - 4.3);
		if (top && dz < 0.065 && vn(vec2(p.x * 5.0, p.y * 20.0)) > 0.25) col = vec3(0.85, 0.66, 0.16);
		rough = 0.9;
	} else if (kind == 2) {
		// trägolv: brädor ovanpå, liggande plank och en mörk kantbalk på sidorna
		if (top) {
			col = boards(wpos.xz, 0.2);
		} else {
			col = boards(vec2(wpos.x + wpos.z, face_uv.y), 0.14);
			if (face_uv.y > face_size.y - 0.06) col = vec3(0.3, 0.21, 0.14);
		}
		rough = 0.8;
	} else if (kind == 3) {
		// trälåda: ram längs kanterna, plankor, snedsträva (ljus) eller järnband (mörk)
		bool dark = variant > 0.5;
		vec3 wood = dark ? vec3(0.42, 0.36, 0.3) : vec3(0.74, 0.58, 0.36);
		vec3 frame = dark ? vec3(0.3, 0.26, 0.22) : vec3(0.55, 0.4, 0.23);
		vec2 u = face_uv;
		vec2 sz = face_size;
		vec2 e = min(u, sz - u);
		float nb = max(round(sz.y / 0.22), 2.0);
		float yb = u.y / sz.y * nb;
		if (e.x < 0.09 || e.y < 0.09) {
			col = frame;
		} else if (!dark && !top && abs(u.x / sz.x - u.y / sz.y) * min(sz.x, sz.y) < 0.055) {
			col = frame * 0.97;
		} else {
			col = wood * (0.86 + 0.22 * h2(vec2(floor(yb), 3.0))) * (0.94 + 0.08 * vn(vec2(u.x * 1.5, u.y * 30.0)));
			if (fract(yb) < 0.06) col = wood * 0.45;
		}
		if (dark && !top && (abs(u.y / sz.y - 0.3) < 0.03 || abs(u.y / sz.y - 0.7) < 0.03)) {
			col = abs(fract(u.x * 4.0) - 0.5) > 0.06 ? vec3(0.25, 0.26, 0.28) : vec3(0.5);
		}
		rough = 0.8;
	} else {
		// container: röd på lag 1:s sida, blå på lag 2:s, variant 1 grön
		vec3 base = wpos.z > center_z ? vec3(0.55, 0.17, 0.12) : vec3(0.17, 0.3, 0.5);
		if (variant > 0.5) base = vec3(0.2, 0.4, 0.29);
		vec2 u = face_uv;
		vec2 sz = face_size;
		if (top) {
			col = base * 0.8;
		} else {
			float y = u.y / sz.y;
			col = base * (0.82 + 0.22 * cos(6.2832 * u.x / 0.25));
			if (y < 0.05 || y > 0.95 || min(u.x, sz.x - u.x) < 0.06) col = base * 0.55;
			float rust = fbm(vec2(u.x * 2.5, u.y * 1.2)) * smoothstep(0.45, 0.05, y) + vn(u * vec2(9.0, 2.0)) * 0.15;
			if (rust > 0.62) col = mix(col, vec3(0.42, 0.22, 0.12), 0.75);
		}
		rough = 0.6;
		metal = 0.25;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
}
