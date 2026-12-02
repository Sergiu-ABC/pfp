shader_type spatial;
// Vegetație cu legănare ușoară (Medium/High). Păstrează textura și culoarea materialului Quaternius (A1), cu frunzele
// decupate după alfa. Merge și pe MultiMesh: faza vine din poziția instanței.
render_mode cull_disabled;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo : source_color = vec4(1.0);
uniform float amp = 0.035;
uniform float speed = 1.3;
uniform float scissor = 0.5;

void vertex() {
	vec3 wp = MODEL_MATRIX[3].xyz;
	float k = max(VERTEX.y, 0.0);
	float ph = TIME * speed + wp.x * 0.7 + wp.z * 0.5;
	VERTEX.x += sin(ph + VERTEX.y) * amp * k * 0.5;
	VERTEX.z += cos(ph * 0.8 + VERTEX.y) * amp * k * 0.35;
}

void fragment() {
	vec4 c = texture(albedo_tex, UV) * albedo;
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = scissor;
	ROUGHNESS = 0.9;
}
