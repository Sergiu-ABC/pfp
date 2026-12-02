shader_type spatial;
// Unități (pasul G3): iluminare în trepte moi și rim light în culoarea echipei, peste textura și culoarea
// materialului original (tint-ul din models.json e deja înmulțit în `albedo`). Varianta ieftină (Low) se obține
// cu `#define CHEAP` în față (vezi toon.gd): două trepte, fără rim și fără textură de umbră separată.
render_mode diffuse_burley, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo : source_color = vec4(1.0);
uniform bool use_vcol = false;
uniform vec4 team : source_color = vec4(0.4, 0.7, 1.0, 1.0);
uniform float rim_power = 3.0;
uniform float rim_strength = 0.8;
uniform float soft = 0.12;      // lățimea marginii dintre trepte
uniform float shade = 0.58;      // cât se întunecă treapta de umbră

void fragment() {
	vec4 c = texture(albedo_tex, UV) * albedo;
	if (use_vcol) {
		c.rgb *= COLOR.rgb;
	}
	ALBEDO = c.rgb;
	ROUGHNESS = 0.9;
#ifndef CHEAP
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	EMISSION = team.rgb * fres * rim_strength;
#endif
}

void light() {
	float nl = dot(NORMAL, LIGHT) * ATTENUATION;   // umbra proiectată coboară și ea treptele
#ifdef CHEAP
	float k = mix(shade, 1.0, step(0.12, nl));
#else
	// Trei trepte (umbră, mijloc, lumină) cu margini moi.
	float a = smoothstep(0.02 - soft, 0.02 + soft, nl);
	float b = smoothstep(0.5 - soft, 0.5 + soft, nl);
	float k = mix(mix(shade, 0.78, a), 1.0, b);
#endif
	DIFFUSE_LIGHT += LIGHT_COLOR * k / PI;
}
