shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, unshaded;

uniform vec3 core_color : source_color = vec3(0.05, 0.34, 0.46);
uniform vec3 rim_color : source_color = vec3(0.24, 1.0, 0.90);
uniform vec3 staged_rim_color : source_color = vec3(1.0, 0.86, 0.32);
uniform vec3 staged_core_color : source_color = vec3(0.08, 0.42, 0.48);
uniform bool staged = false;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float ndv = abs(dot(n, v));
	float rim = pow(clamp(1.0 - ndv, 0.0, 1.0), 2.1);

	float wave = sin(v_world_pos.y * 42.0 - TIME * 2.4);
	float band = smoothstep(0.65, 0.98, wave);
	float pulse = 0.92 + 0.08 * sin(TIME * 3.8);

	vec3 c_core = staged ? staged_core_color : core_color;
	vec3 c_rim = staged ? staged_rim_color : rim_color;

	vec3 col = mix(c_core, c_rim * 1.35 * pulse, rim);
	col += c_rim * band * (staged ? 0.24 : 0.16);

	ALBEDO = col;
	ALPHA = clamp(mix(0.64, 0.96, rim) + band * 0.08, 0.58, 0.96);
}
