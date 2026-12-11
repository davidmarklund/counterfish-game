shader_type spatial;
// Kroppen på andra spelare. Modellens färg-kanaler (COLOR) säger vilket
// plagg varje punkt hör till: r = byxor, g = tröja, b = handskar och kängor,
// a = luva. Det som blir över är hud och tar färgen från texturen.
// UV2.x är västens yta på bålen och UV2.y remmar över bröstet (1) eller
// ärmarna (-1).
//
// Tyget blåses upp en bit längs ytan, så att byxorna blir pösiga och västen
// tjock, i stället för att se ut som målad hud.

uniform sampler2D tex_body : source_color, filter_linear_mipmap;
uniform sampler2D tex_normal : hint_normal, filter_linear_mipmap;
uniform vec3 c_pants : source_color = vec3(0.3);
uniform vec3 c_shirt : source_color = vec3(0.4);
uniform vec3 c_gear : source_color = vec3(0.1);
uniform vec3 c_head : source_color = vec3(0.05);
uniform vec3 c_vest : source_color = vec3(0.15);
uniform vec3 c_straps : source_color = vec3(0.2);
uniform float vest = 0.0;            // 1 = väst på bålen
uniform float straps = 1.0;          // 1 = remmar över bröstet
uniform float puff_pants = 0.018;
uniform float camo = 0.0;            // 1 = kamouflagemönster på byxorna
uniform float bare_head = 0.0;       // 1 = ingen luva, huvudet är hud
uniform float bare_arms = 0.0;       // 1 = inga ärmar, armarna är hud
uniform float puff_vest = 0.03;
uniform vec3 flash : source_color = vec3(0.0);
// 1 = ögonen: bara texturen, inga plagg. Samma shader som kroppen så att
// webbläsaren inte behöver bygga en till (det tar flera sekunder i Chrome).
uniform float eyes = 0.0;

varying vec4 zone;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// skogskamouflage: fläckar i grönt, brunt och svart över en ljusare grund
// (linjära färger, som shadern räknar i)
vec3 camo_color(vec2 uv) {
	vec2 p = uv * 22.0;
	float a = noise(p) * 0.65 + noise(p * 2.3 + 7.0) * 0.35;
	float b = noise(p * 1.3 + 31.0) * 0.65 + noise(p * 2.9 + 3.0) * 0.35;
	vec3 c = vec3(0.107, 0.113, 0.047);
	c = mix(c, vec3(0.03, 0.047, 0.013), step(0.52, a));
	c = mix(c, vec3(0.078, 0.04, 0.013), step(0.6, b));
	c = mix(c, vec3(0.006, 0.006, 0.004), step(0.7, a) * step(0.45, b));
	return c;
}
varying vec3 extra;                  // väst, remmar, bara armar

void vertex() {
	zone = COLOR * (1.0 - eyes);
	extra = vec3(UV2.x * vest, max(UV2.y, 0.0) * straps, max(-UV2.y, 0.0) * bare_arms) * (1.0 - eyes);
	float puff = zone.r * puff_pants + zone.g * 0.008 * (1.0 - extra.z) + zone.b * 0.008
		+ max(extra.x * puff_vest, extra.y * 0.012);
	VERTEX += NORMAL * puff;
}

void fragment() {
	vec3 skin = texture(tex_body, UV).rgb;
	float head = zone.a * (1.0 - bare_head);
	float shirt = zone.g * (1.0 - extra.z);
	float s = clamp(1.0 - zone.r - shirt - zone.b - head, 0.0, 1.0);
	vec3 pants = mix(c_pants, camo_color(UV), camo);
	vec3 cloth = pants * zone.r + c_shirt * shirt + c_gear * zone.b + c_head * head;
	vec3 c = skin * s + cloth;
	c = mix(c, c_vest, extra.x);
	c = mix(c, c_straps, extra.y);
	ALBEDO = c;
	NORMAL_MAP = texture(tex_normal, UV).rgb;
	NORMAL_MAP_DEPTH = s * (1.0 - eyes);
	ROUGHNESS = mix(mix(0.9, 0.6, s), 0.35, eyes);
	EMISSION = flash;
}
