shader_type spatial;
// Apă stilizată pentru arenă (pasul G3): culoare pe adâncime, valuri din două hărți de normale care se rostogolesc,
// fresnel către culoarea cerului și spumă la mal (din adâncimea ecranului). Varianta ieftină (#define CHEAP, Low):
// o singură hartă de normale, fără citirea adâncimii și fără spumă.
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 deep : source_color = vec4(0.1, 0.36, 0.44, 1.0);
uniform vec4 shallow : source_color = vec4(0.25, 0.62, 0.66, 1.0);
uniform vec4 foam_col : source_color = vec4(0.9, 0.96, 1.0, 1.0);
uniform sampler2D wave : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float tile = 0.12;
uniform float speed = 0.03;
uniform float strength = 0.55;
#ifndef CHEAP
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float foam_width = 0.35;
#endif

void fragment() {
	vec2 uv = (NODE_POSITION_WORLD.xz + (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz) * tile;
	vec3 n1 = texture(wave, uv + vec2(TIME * speed, TIME * speed * 0.6)).xyz;
	vec3 nm = n1;
#ifndef CHEAP
	vec3 n2 = texture(wave, uv * 1.7 - vec2(TIME * speed * 0.8, -TIME * speed * 0.5)).xyz;
	nm = normalize(n1 * 2.0 - 1.0 + (n2 * 2.0 - 1.0)) * 0.5 + 0.5;
#endif
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = strength;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 col = mix(deep.rgb, shallow.rgb, 0.25);
#ifndef CHEAP
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
	vec4 wv = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float scene_z = -wv.z / wv.w;
	float diff = max(scene_z + VERTEX.z, 0.0);   // distanța în apă până la ce e dedesubt
	col = mix(shallow.rgb, deep.rgb, clamp(diff * 0.7, 0.0, 1.0));
	float foam = 1.0 - smoothstep(0.0, foam_width, diff);
	float ripple = smoothstep(0.35, 0.65, n1.r);
	col = mix(col, foam_col.rgb, foam * (0.55 + 0.35 * ripple));
#endif
	ALBEDO = col;
	ROUGHNESS = 0.1;
	METALLIC = 0.1;
	SPECULAR = 0.6 + fres * 0.4;
}
