shader_type spatial;
// Hexagoane și plăcuțe de bancă (pasul G3): linii fine pe margine, evidențierea zonei valide la tragere,
// jumătatea adversarului colorată discret și un puls la plasare. Cilindrul are 6 segmente, cu un vârf pe +Z.
// Varianta ieftină (#define CHEAP, Low): linie fără antialias prin fwidth, fără pulsul în inel.
// A1: dala e piatră (pată în două scări și firicele mai închise, și la Low), cu linii mai fine.
render_mode diffuse_burley, specular_disabled;

uniform vec4 base : source_color = vec4(0.17, 0.25, 0.35, 1.0);
uniform vec4 glow_col : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float glow = 0.0;          // intensitatea emisiei (vechiul emission_energy)
uniform float glow_mix = 0.0;      // cât din culoare intră în fața hexagonului
uniform float valid = 0.0;         // 1 = țintă validă la tragere: liniile se aprind
uniform float enemy = 0.0;         // 1 = jumătatea adversarului
uniform float circle = 0.0;        // 1 = plăcuță rotundă (banca)
uniform float radius = 1.0;
uniform float pulse_t0 = -100.0;   // momentul plasării (TIME); inelul pornește de aici
uniform vec4 line_col : source_color = vec4(0.62, 0.74, 0.92, 1.0);
uniform float side_dark = 0.0;     // G9: 1 = dală cu pereți (teșitura luminoasă, pereții mai închiși)

varying vec3 lp;
varying vec3 wp;

void vertex() {
	lp = VERTEX;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Zgomot de valoare pentru pata pietrei (G9), fără textură.
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Distanța normalizată la margine: 0 pe margine, 1 în centru.
float edge_dist(vec2 p) {
	if (circle > 0.5) {
		return 1.0 - length(p) / radius;
	}
	float ap = radius * 0.8660254;
	float m = 0.0;
	for (int i = 0; i < 3; i++) {
		float a = radians(30.0 + 60.0 * float(i));
		vec2 n = vec2(sin(a), cos(a));
		m = max(m, abs(dot(p, n)));
	}
	return 1.0 - m / ap;
}

void fragment() {
	vec3 col = mix(base.rgb, glow_col.rgb, glow_mix);
	// Jumătatea adversarului: nuanță caldă, discretă.
	col = mix(col, col * vec3(1.18, 0.92, 0.9), enemy * 0.6);
	float d = edge_dist(lp.xz);
#ifdef CHEAP
	float line = 1.0 - smoothstep(0.0, 0.045, d);
	float ring = 0.0;
#else
	float w = fwidth(d) * 1.2;
	float line = 1.0 - smoothstep(0.026 - w, 0.026 + w + 0.014, d);
	// Puls la plasare: un inel care coboară spre margine în 0,45 s.
	float t = (TIME - pulse_t0) / 0.45;
	float ring = 0.0;
	if (t >= 0.0 && t <= 1.0) {
		float r = 1.0 - t;
		ring = (1.0 - smoothstep(0.0, 0.18, abs(d - r * 0.9))) * (1.0 - t);
	}
#endif
	float lit = 0.18 + 0.7 * valid;   // zona validă își aprinde liniile
	vec3 lc = mix(line_col.rgb, glow_col.rgb, valid);
	col = mix(col, lc, line * lit);
	// Dala (G9): pereții mai închiși sub teșitură; pe fața de sus, o pată de piatră ușoară.
	float wall = step(lp.y, -0.1) * side_dark;
	col *= mix(1.0, 0.58, wall);
	float n = vnoise(wp.xz * 2.3) * 0.6 + vnoise(wp.xz * 7.0) * 0.4;
#ifdef CHEAP
	col *= mix(1.0, 0.88 + 0.24 * n, side_dark);
#else
	float vein = 1.0 - smoothstep(0.0, 0.05, abs(vnoise(wp.xz * 1.3 + 5.0) - 0.5));   // firicele pietrei
	col *= mix(1.0, (0.87 + 0.26 * n) * (1.0 - 0.1 * vein), side_dark);
#endif
	ALBEDO = col;
	ROUGHNESS = 0.85;
	EMISSION = glow_col.rgb * glow + lc * line * valid * 0.5 + vec3(1.0, 0.95, 0.75) * ring * 0.8;
}
