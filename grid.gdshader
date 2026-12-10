shader_type spatial;

// Rutmönster i världskoordinater, så att alla block får samma skala
// utan texturer. Lite brus ger ytan liv i ljuset.
uniform vec3 base_color : source_color = vec3(0.55, 0.55, 0.55);
uniform vec3 line_color : source_color = vec3(0.3, 0.3, 0.3);
uniform float cell = 1.0;
uniform float roughness_v = 0.85;
uniform float metallic_v = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 n = abs(wnrm);
	vec2 uv = wpos.xz;
	if (n.x > n.y && n.x > n.z) {
		uv = wpos.zy;
	} else if (n.z > n.y) {
		uv = wpos.xy;
	}
	vec2 c = uv / cell;
	vec2 fw = max(fwidth(c), vec2(0.00001));
	vec2 d = abs(fract(c - 0.5) - 0.5) / fw;
	float l = 1.0 - clamp(min(d.x, d.y) - 0.3, 0.0, 1.0);
	// tona bort linjerna på långt håll så att de inte flimrar
	l *= clamp(0.25 / max(fw.x, fw.y), 0.0, 1.0);
	float tile = hash(floor(c));
	float grain = vnoise(uv * 5.0) * 0.6 + vnoise(uv * 21.0) * 0.4;
	vec3 col = base_color * (0.92 + 0.10 * tile) * (0.86 + 0.26 * grain);
	ALBEDO = mix(col, line_color, l * 0.75);
	ROUGHNESS = clamp(roughness_v - 0.18 * grain, 0.05, 1.0);
	METALLIC = metallic_v;
}
