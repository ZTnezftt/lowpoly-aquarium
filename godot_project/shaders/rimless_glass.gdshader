shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform vec3 glass_tint : source_color = vec3(0.76, 0.94, 0.94);
uniform vec3 cut_edge_color : source_color = vec3(0.24, 0.72, 0.68);
uniform float base_alpha = 0.025;
uniform float fresnel_power = 4.4;
// Set to 1.0 on physical cut-glass thickness edges (26mm rim & corner joints), 0.0 on broad clear panes!
uniform float is_cut_edge = 0.0;
uniform bool faceted = false;

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, fresnel_power);

	if (faceted) {
		float edge = step(0.5,is_cut_edge);
		ALBEDO = mix(glass_tint,cut_edge_color,edge);
		ROUGHNESS = 0.38;
		SPECULAR = 0.16;
		EMISSION = cut_edge_color * edge * 0.28;
		ALPHA = mix(base_alpha + .13 * step(.46,fresnel),.61,edge);
	} else if (is_cut_edge > 0.5) {
		// Real physical Starphire cut-glass edge: translucent jade-aqua internal reflection!
		vec3 edge_c = mix(cut_edge_color * 0.75, cut_edge_color * 1.45, fresnel * 0.75 + 0.25);
		ALBEDO = edge_c;
		ROUGHNESS = 0.02;
		SPECULAR = 1.0;
		METALLIC = 0.08;
		EMISSION = cut_edge_color * (0.34 + fresnel * 0.42);
		ALPHA = clamp(0.52 + fresnel * 0.36, 0.44, 0.90);
	} else {
		// Ultra-clear optical glass pane with realistic studio Fresnel glare & subtle diagonal sheen
		float sheen = pow(clamp(sin((UV.x * 1.15 + UV.y * 0.55) * 3.14159), 0.0, 1.0), 8.0) * 0.035;
		float corner_bevel = smoothstep(0.492, 0.4995, max(abs(UV.x - 0.5), abs(UV.y - 0.5)));
		ALBEDO = mix(glass_tint, cut_edge_color, corner_bevel * 0.65);
		ROUGHNESS = 0.02;
		SPECULAR = 0.98;
		METALLIC = 0.04;
		EMISSION = cut_edge_color * (corner_bevel * 0.14 + fresnel * 0.04);
		ALPHA = clamp(base_alpha + fresnel * 0.24 + corner_bevel * 0.22 + sheen, 0.015, 0.48);
	}
}
