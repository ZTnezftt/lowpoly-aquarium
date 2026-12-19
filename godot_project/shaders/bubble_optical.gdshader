shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform vec3 bubble_tint : source_color = vec3(0.84, 0.97, 1.0);
uniform float rim_power = 3.2;
uniform float rim_alpha = 0.62;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float ndv = clamp(dot(n, v), 0.0, 1.0);
	// True optical hollow air bubble inside water: clear center, crisp refracting rim ring!
	float rim = pow(1.0 - ndv, rim_power);
	// Tiny crisp pinpoint overhead LED reflection glint (upper-front hemisphere)
	vec3 l_dir = normalize((VIEW_MATRIX * vec4(0.18, 0.95, 0.25, 0.0)).xyz);
	vec3 h_vec = normalize(l_dir + v);
	float glint = pow(clamp(dot(n, h_vec), 0.0, 1.0), 48.0);
	// Whisper-subtle thin-film iridescence along outer edge
	vec3 irid = vec3(0.88 + 0.12 * sin(rim * 8.0), 0.95, 0.98 + 0.02 * cos(rim * 8.0));

	ALBEDO = mix(bubble_tint, irid, rim) + vec3(glint * 0.75);
	ROUGHNESS = 0.04;
	SPECULAR = 0.92;
	EMISSION = bubble_tint * (rim * 0.12) + vec3(glint * 0.28);
	// Uses per-instance COLOR.a for smooth birth/dissolve fading!
	ALPHA = clamp((0.03 + rim * rim_alpha + glint * 0.65) * COLOR.a, 0.0, 0.85);
}
