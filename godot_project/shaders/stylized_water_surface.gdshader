shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

uniform vec2 tank_half = vec2(1.60, 0.85);
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec3 shallow_color : source_color = vec3(0.14, 0.72, 0.82);
uniform vec3 deep_color : source_color = vec3(0.03, 0.16, 0.28);
uniform vec3 specular_tint : source_color = vec3(0.95, 0.99, 1.0);
uniform float wave_height = 0.024;
uniform float wave_speed = 1.25;
uniform float refraction_strength = 0.022;
uniform float dispersion_strength = 0.0028;
uniform float surface_alpha = 0.06;
uniform vec2 flow_origin = vec2(-1.20, -0.16);
uniform vec2 flow_dir = vec2(0.984, 0.178);
uniform float flow_strength = 1.0;

// Dynamic live surface ripples triggered by fish swimming near surface & food pellets!
uniform vec4 fish_ripples[8]; // xz, radius, decayed amplitude

varying vec3 v_local_pos;
varying vec3 v_world_pos;

// Smooth multi-octave fluid wave heightfield + Lily-Pipe V-wake + live fish ripples (NO white painted border!)
float fluid_height(vec2 xz, float t) {
	float h = 0.0;
	h += sin(xz.x * 3.1 - t * 1.48 + xz.y * 1.25) * 0.42;
	h += cos(xz.x * 2.2 - xz.y * 3.5 + t * 1.32) * 0.34;
	h += sin(xz.x * 5.7 - xz.y * 4.9 - t * 1.92) * 0.16;
	h += cos(xz.x * 9.5 + xz.y * 8.1 + t * 2.48) * 0.07;
	h += sin(xz.x * 14.2 - xz.y * 12.6 + t * 3.35) * 0.03;

	// Directional V-wake & gentle plume from the flared Lily-Pipe outflow nozzle
	vec2 rel = xz - flow_origin;
	vec2 fd = normalize(flow_dir);
	vec2 fp = vec2(-fd.y, fd.x);
	float along = dot(rel, fd);
	float across = dot(rel, fp);
	if (along > -0.15) {
		float cone = 0.10 + max(along, 0.0) * 0.36;
		float plume_env = smoothstep(-0.12, 0.10, along) * exp(-max(along, 0.0) * 0.72) * exp(-pow(across / cone, 2.0));
		float jet_wave = sin(along * 15.0 - t * 5.8 + abs(across) * 9.0) * 0.75 + sin(along * 26.0 - t * 7.6) * 0.25;
		h += plume_env * jet_wave * 0.95 * flow_strength;
		float wake_d = abs(abs(across) - (0.06 + max(along, 0.0) * 0.28));
		float wake_env = smoothstep(-0.04, 0.14, along) * exp(-max(along, 0.0) * 0.85) * exp(-wake_d * wake_d * 52.0);
		h += wake_env * sin(along * 22.0 - t * 6.4) * 0.42 * flow_strength;
	}

	// Subtle ripples above airstones
	float d_air = length(xz - vec2(-0.98, -0.34));
	h += sin(d_air * 21.0 - t * 4.8) * exp(-d_air * 2.6) * 0.38;
	float d_air2 = length(xz - vec2(0.95, -0.22));
	h += sin(d_air2 * 18.0 - t * 4.2) * exp(-d_air2 * 3.0) * 0.22;

	// Live expanding concentric capillary rings from near-surface fish & food pellets
	for (int i = 0; i < 8; i++) {
		vec4 r = fish_ripples[i];
		if (r.w > 0.0) {
			float d = length(xz - r.xy);
			float wave_front = r.z;
			float env = exp(-pow((d - wave_front) * 6.5, 2.0)) * r.w;
			h += sin((d - wave_front) * 28.0) * env;
		}
	}

	// Gentle physical meniscus curvature (ONLY geometry lift, NO glowing white paint!)
	float dist_x = max(0.0, tank_half.x - abs(xz.x));
	float dist_z = max(0.0, tank_half.y - abs(xz.y));
	float wall_d = min(dist_x, dist_z);
	float meniscus_lift = exp(-wall_d * 48.0) * 0.012;

	// Softly calm wave amplitude right at the glass walls so contact looks seamless & watertight
	float wall_damp = smoothstep(0.0, 0.06, wall_d);
	return h * wave_height * (0.42 + 0.58 * wall_damp) + meniscus_lift;
}

void vertex() {
	vec3 p = VERTEX;
	float t = TIME * wave_speed;
	p.y += fluid_height(p.xz, t);
	VERTEX = p;
	v_local_pos = p;
	v_world_pos = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
}

void fragment() {
	float t = TIME * wave_speed;
	float eps = 0.020;
	vec2 xz = v_local_pos.xz;
	float h_c = fluid_height(xz, t);
	float h_x = fluid_height(xz + vec2(eps, 0.0), t);
	float h_z = fluid_height(xz + vec2(0.0, eps), t);

	// Soft micro-capillary ripples (smooth glass-water, zero harsh faceted glare)
	float mx = cos(xz.x * 16.0 + xz.y * 12.0 + t * 3.1) * 0.018 + sin(xz.x * 27.0 - xz.y * 21.0 - t * 3.8) * 0.008;
	float mz = sin(xz.x * 14.0 - xz.y * 17.0 - t * 2.8) * 0.018 + cos(xz.x * 23.0 + xz.y * 29.0 + t * 3.5) * 0.008;

	// Dampen normal perturbation smoothly within 2cm of glass walls so NO bright seam line appears!
	float dist_x = max(0.0, tank_half.x - abs(xz.x));
	float dist_z = max(0.0, tank_half.y - abs(xz.y));
	float wall_d = min(dist_x, dist_z);
	float edge_fade = smoothstep(0.0, 0.035, wall_d);

	vec3 n_world = normalize(vec3(((h_c - h_x) / eps + mx) * (0.25 + 0.75 * edge_fade), 1.0, ((h_c - h_z) / eps + mz) * (0.25 + 0.75 * edge_fade)));
	vec3 n_view = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	bool is_top = FRONT_FACING;
	if (!is_top) {
		n_view = -n_view;
	}
	NORMAL = n_view;

	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Physical Schlick Fresnel (F0 = 0.020 for pure water)
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 4.8);

	// Screen-space chromatic dispersion refraction (clamped softly near glass corners)
	vec2 refr_dir = n_world.xz * (0.35 + 0.65 * edge_fade);
	float refr_mag = refraction_strength * (0.40 + 0.60 * (1.0 - ndv));
	vec2 uv_r = clamp(SCREEN_UV + refr_dir * (refr_mag + dispersion_strength), vec2(0.002), vec2(0.998));
	vec2 uv_g = clamp(SCREEN_UV + refr_dir * refr_mag, vec2(0.002), vec2(0.998));
	vec2 uv_b = clamp(SCREEN_UV + refr_dir * (refr_mag - dispersion_strength), vec2(0.002), vec2(0.998));
	vec3 refracted = vec3(
		texture(screen_tex, uv_r).r,
		texture(screen_tex, uv_g).g,
		texture(screen_tex, uv_b).b
	);

	// Subtle physically-clamped reflection of the overhead LED bar (NO blinding bloom blowout!)
	vec3 refl_view = reflect(-VIEW, NORMAL);
	vec3 refl_world = normalize((INV_VIEW_MATRIX * vec4(refl_view, 0.0)).xyz);
	float led_refl = 0.0;
	if (is_top && refl_world.y > 0.08) {
		float hit_t = (1.78 - v_world_pos.y) / refl_world.y;
		vec3 hit_p = v_world_pos + refl_world * hit_t;
		float bx = smoothstep(1.42, 1.18, abs(hit_p.x)*1.60/tank_half.x);
		float bz = exp(-pow(hit_p.z * 0.85 / (0.11*tank_half.y), 2.0));
		led_refl = bx * bz * smoothstep(0.08, 0.28, refl_world.y);
	}
	vec3 room_refl = mix(vec3(0.028, 0.046, 0.068), shallow_color * 0.45, clamp(refl_world.y * 0.55 + 0.12, 0.0, 1.0));
	room_refl += specular_tint * (led_refl * 0.48);

	// Subtle aeration shimmer ONLY right at the Lily-Pipe jet entry (soft & wispy, zero white patch!)
	vec2 rel_f = xz - flow_origin;
	vec2 fd_n = normalize(flow_dir);
	vec2 fp_n = vec2(-fd_n.y, fd_n.x);
	float f_along = dot(rel_f, fd_n);
	float f_across = dot(rel_f, fp_n);
	float jet_shimmer = smoothstep(-0.02, 0.08, f_along) * exp(-max(f_along, 0.0) * 2.8) * exp(-pow(f_across / (0.06 + max(f_along, 0.0) * 0.20), 2.0));
	jet_shimmer *= (0.4 + 0.6 * sin(f_along * 34.0 - t * 9.8 + f_across * 18.0)) * flow_strength * edge_fade;

	// Restrained sparkle glints strictly below HDR bloom threshold so top-down view stays razor clean!
	float sparkle = pow(clamp(dot(refl_view, normalize((VIEW_MATRIX * vec4(0.10, 1.0, 0.08, 0.0)).xyz)), 0.0, 1.0), 80.0) * 0.28 * edge_fade;
	float crest = smoothstep(0.008, 0.024, h_c) * edge_fade;

	vec3 surf_col;
	if (is_top) {
		// Crystal-clear top-down view! Zero milky border, natural glass-like Fresnel mirroring at grazing angles
		vec3 clear_refr = refracted * mix(vec3(1.0), mix(vec3(1.0), shallow_color * 1.18, 0.35), surface_alpha);
		surf_col = mix(clear_refr, room_refl, clamp(fresnel * 0.68, 0.0, 0.78));
		surf_col += specular_tint * (sparkle + crest * 0.035 + jet_shimmer * 0.12);
	} else {
		// Underside Snell's window + subtle silvery liquid mirror (darkened softly near glass seam)
		float tir = smoothstep(0.72, 0.48, ndv);
		vec3 under_mirror = mix(deep_color * 0.95, shallow_color * 0.68, clamp(0.32 + crest * 0.55, 0.0, 1.0));
		surf_col = mix(refracted * 1.02, mix(refracted * 0.38, under_mirror, 0.58), tir * 0.80 * (0.55 + 0.45 * edge_fade));
		surf_col += specular_tint * (tir * crest * 0.14 + sparkle * 0.7 + jet_shimmer * 0.10);
	}

	ALBEDO = clamp(surf_col, vec3(0.0), vec3(0.96));
	ROUGHNESS = mix(0.035, 0.14, jet_shimmer);
	SPECULAR = 0.62;
	METALLIC = 0.0;
	// ZERO emissive glow border so ACES bloom NEVER creates a glowing white frame along the glass!
	EMISSION = vec3(0.0);
	ALPHA = 1.0;
}
