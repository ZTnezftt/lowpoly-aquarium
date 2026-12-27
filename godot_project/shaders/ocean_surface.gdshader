shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform vec3 shallow_tint : source_color = vec3(0.18, 0.76, 0.84);
uniform vec3 zenith_glow : source_color = vec3(0.76, 0.97, 1.0);

varying vec3 v_world_pos;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = sin(wp.x * 0.45 + TIME * 1.15) * 0.16 + cos(wp.z * 0.38 - TIME * 0.95) * 0.14;
	VERTEX.y += w;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_world_pos.xz * 0.28;
	float r1 = sin(p.x * 2.4 + TIME * 1.1) * cos(p.y * 2.1 - TIME * 0.85);
	float r2 = sin(p.x * 5.2 - TIME * 1.6 + r1 * 1.4) * 0.5 + 0.5;
	float snell = smoothstep(0.0, 0.65, abs(dot(NORMAL, VIEW)));
	float shimmer = smoothstep(0.45, 0.92, r2) * 0.55;
	vec3 col = mix(shallow_tint, zenith_glow, clamp(snell * 0.55 + shimmer * 0.55, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(0.42 + shimmer * 0.32, 0.32, 0.78);
}
