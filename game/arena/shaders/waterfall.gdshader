shader_type spatial;
// Cascadă (pasul A1): apă care curge în jos pe o coloană deschisă, fără lumină proprie. `foam` (Medium/High) adaugă
// marginea spumoasă de sus și dârele albe; la Low (`foam` = 0) rămâne doar textura care curge.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 water : source_color = vec4(0.62, 0.82, 1.0, 0.72);
uniform vec4 foam_col : source_color = vec4(1.0);
uniform sampler2D flow_tex : repeat_enable, filter_linear_mipmap;
uniform float speed = 0.9;
uniform float foam = 0.0;
uniform vec2 tiling = vec2(3.0, 4.0);

void fragment() {
	vec2 uv = UV * tiling;
	float a = texture(flow_tex, uv - vec2(0.0, TIME * speed)).r;
	float b = texture(flow_tex, uv * vec2(1.7, 0.6) + vec2(0.31, -TIME * speed * 1.6)).r;
	float n = a * 0.6 + b * 0.4;
	vec3 col = water.rgb * (0.82 + 0.3 * n);
	float streak = smoothstep(0.62, 0.8, b) * (0.5 + 0.5 * foam);   // dârele curg și la Low
	float lip = (1.0 - smoothstep(0.0, 0.05, UV.y)) * foam;   // marginea de sus, unde apa trece peste gură
	float base = smoothstep(0.93, 1.0, UV.y) * foam;           // spuma de jos, în nori
	float f = clamp(streak * 0.6 + lip + base, 0.0, 1.0);
	ALBEDO = mix(col, foam_col.rgb, f);
	float facing = abs(dot(NORMAL, VIEW));                      // marginile coloanei se subțiază, ca o perdea de apă
	ALPHA = clamp(water.a * (0.75 + 0.35 * n) * smoothstep(0.05, 0.6, facing) + f * 0.3, 0.0, 1.0);
}
