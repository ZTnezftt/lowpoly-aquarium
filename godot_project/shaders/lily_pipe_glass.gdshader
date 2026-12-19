shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

// Kept in the OPAQUE pass (no ALPHA < 1.0) so Godot Forward+ ALWAYS includes the
// borosilicate Lily-Pipe inside hint_screen_texture for water refraction from ALL angles!
uniform vec3 core_glass : source_color = vec3(0.46, 0.72, 0.80);
uniform vec3 rim_glass : source_color = vec3(0.88, 0.98, 1.0);
uniform float flow_speed = 3.2;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	if (!FRONT_FACING) {
		n = -n;
	}
	vec3 v = normalize(VIEW);
	float ndv = clamp(dot(n, v), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 2.4);

	// Subtle flowing water pulse inside the curved borosilicate lily pipe
	float pulse = 0.5 + 0.5 * sin(v_world_pos.x * 18.0 - v_world_pos.y * 8.0 - TIME * flow_speed);

	// Crisp frosted-borosilicate glass aesthetic with strong specular & aqua Fresnel edge
	vec3 col = mix(core_glass * (0.88 + 0.14 * pulse), rim_glass, clamp(fres * 0.85 + 0.08, 0.0, 1.0));
	// Gently darken inside mouth cavity when looking directly into the flared trumpet bell
	if (!FRONT_FACING) {
		col *= 0.68;
	}

	ALBEDO = col;
	ROUGHNESS = 0.06;
	SPECULAR = 0.96;
	METALLIC = 0.08;
	EMISSION = rim_glass * (fres * 0.16 + pulse * 0.05);
}
