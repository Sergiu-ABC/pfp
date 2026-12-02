shader_type spatial;
// Contur (pasul G3): coajă inversată, ca next_pass pe materialul unității, doar la hover și la selecție.
// Lățimea e în pixeli de ecran (extrudare în spațiul de decupaj), deci arată la fel pentru modele de orice scară.
// Varianta ieftină (#define CHEAP, Low): extrudare în spațiul de vedere, fără normalizarea în ecran.
render_mode unshaded, cull_front, depth_draw_opaque;

uniform vec4 color : source_color = vec4(1.0, 0.85, 0.4, 1.0);
uniform float width = 2.5;   // pixeli

void vertex() {
#ifdef CHEAP
	vec3 vp = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vp += n * width * 0.0008 * max(-vp.z, 0.1);
	POSITION = PROJECTION_MATRIX * vec4(vp, 1.0);
#else
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 n = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);
	vec2 dir = (PROJECTION_MATRIX * vec4(n, 0.0)).xy;
	dir = length(dir) > 0.0001 ? normalize(dir) : vec2(0.0);
	clip.xy += dir * (width * 2.0 / VIEWPORT_SIZE) * clip.w;
	POSITION = clip;
#endif
}

void fragment() {
	ALBEDO = color.rgb;
}
