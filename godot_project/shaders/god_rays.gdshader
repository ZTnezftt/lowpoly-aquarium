shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec3 ray_color : source_color = vec3(0.45, 0.92, 1.0);
uniform float ray_intensity = 0.16;

void fragment() {
	// Soft vertical beam falloff from water surface (UV.y=0) down to sand (UV.y=1)
	float v_fade = smoothstep(0.0, 0.14, UV.y) * smoothstep(1.0, 0.18, UV.y);
	// Soft horizontal shaft edges
	float h_fade = smoothstep(0.0, 0.32, UV.x) * smoothstep(1.0, 0.68, UV.x);
	// Animated caustic shimmer ribbons descending gently through the shaft!
	float s1 = 0.55 + 0.45 * sin(UV.x * 16.0 + TIME * 0.85 + UV.y * 3.0);
	float s2 = 0.60 + 0.40 * sin(UV.x * 27.0 - TIME * 0.62 - UV.y * 2.2);
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float angle_fade = smoothstep(0.05, 0.45, ndv);

	float alpha = v_fade * h_fade * s1 * s2 * angle_fade * ray_intensity;
	ALBEDO = ray_color;
	ALPHA = clamp(alpha, 0.0, 0.45);
}
