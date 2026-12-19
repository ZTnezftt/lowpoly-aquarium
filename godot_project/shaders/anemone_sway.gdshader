shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

// Organic coral & anemone shader matching the aquarium's stylized water/caustics pipeline.
// UV2.x: tip/polyp glow mask (> 0.5 triggers subtle emissive glow)
// UV2.y: sway mobility weight (0.0 anchored at base, 1.0 free-flowing tip)

uniform float sway_amp = 0.024;
uniform float sway_speed = 1.65;
uniform float glow_strength = 0.45;
uniform vec3 glow_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float water_level = 1.32;
uniform bool detailed = true;

uniform vec3 caustic_color : source_color = vec3(0.55, 0.94, 0.98);
uniform vec3 water_tint : source_color = vec3(0.08, 0.38, 0.52);
uniform float caustic_strength = 0.40;
uniform float roughness_val = 0.54;
uniform float specular_val = 0.34;
uniform float subsurface_rim = 0.20;
uniform vec3 flow_dir = vec3(0.982, -0.059, 0.177);

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_local_pos;
varying float v_tip_glow;
varying float v_sway_w;

float caustic_web(vec2 uv, float t) {
	vec2 p = uv * 3.1;
	vec2 q = vec2(
		sin(p.x * 1.7 + t * 0.95) + cos(p.y * 2.1 - t * 0.78),
		cos(p.x * 2.0 - t * 0.84) + sin(p.y * 1.8 + t * 1.02)
	);
	float ridge = abs(sin(p.x + q.y * 0.65) + cos(p.y + q.x * 0.65));
	return pow(clamp(1.0 - ridge * 0.56, 0.0, 1.0), 4.4);
}

float organic_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 u = fract(p);
	u = u * u * (3.0 - 2.0 * u);
	vec4 h = dot(i, vec3(1.0, 57.0, 113.0)) + vec4(0.0, 57.0, 113.0, 170.0);
	vec4 f = mix(fract(sin(h) * 43758.54), fract(sin(h + 1.0) * 43758.54), u.x);
	return mix(mix(f.x, f.y, u.y), mix(f.z, f.w, u.y), u.z);
}

void vertex() {
	v_local_pos = VERTEX;
	v_tip_glow = UV2.x;
	v_sway_w = clamp(UV2.y, 0.0, 1.0);

	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	if (sway_amp > 0.0005 && v_sway_w > 0.001) {
		float w2 = v_sway_w * v_sway_w;
		float sub_factor = mix(0.22, 1.0, smoothstep(water_level + 0.03, water_level - 0.04, wp.y));
		float t = TIME * sway_speed;

		// Per-tentacle / per-branch phase variation using world XZ and local height.
		float phase = wp.x * 9.5 + wp.z * 8.3 + VERTEX.y * 14.0;
		float wave_a = sin(t + phase) * 0.65 + sin(t * 1.73 - phase * 0.72) * 0.35;
		float wave_b = cos(t * 0.87 + phase * 1.15) * 0.60 + sin(t * 2.15 + wp.z * 11.0) * 0.40;

		vec3 fd = normalize(flow_dir);
		vec3 side = normalize(vec3(-fd.z, 0.0, fd.x));

		// Convert world-space current sway into local space so rotated corals sway with the tank flow.
		vec3 world_offset = fd * ((0.38 + wave_a * 0.85) * sway_amp * w2 * sub_factor)
			+ side * (wave_b * 0.62 * sway_amp * w2 * sub_factor)
			+ vec3(0.0, sin(t * 1.35 + phase) * 0.24 * sway_amp * w2 * sub_factor, 0.0);

		mat3 inv_basis = transpose(mat3(MODEL_MATRIX));
		VERTEX += inv_basis * world_offset;
	}

	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(fn, VIEW) < 0.0) {
		fn = -fn;
	}
	vec3 sn = normalize(NORMAL);
	if (!FRONT_FACING) {
		sn = -sn;
	}
	// Crisp stylized facets when detailed == false; smooth organic shading when detailed == true.
	NORMAL = detailed ? normalize(mix(sn, fn, 0.08)) : fn;

	vec3 base_col = COLOR.rgb;
	if (detailed) {
		float micro = organic_noise(v_local_pos * 34.0);
		base_col *= (0.93 + 0.14 * micro);
	}

	float underwater = smoothstep(water_level + 0.02, water_level - 0.04, v_world_pos.y);
	float depth_ratio = clamp((water_level - v_world_pos.y) / max(water_level, 0.01), 0.0, 1.0);

	// Subtle underwater Beer-Lambert depth absorption & tint (matches underwater_caustics.gdshader).
	vec3 absorbed = base_col * mix(vec3(1.0), vec3(0.80, 0.92, 0.97), underwater * depth_ratio * 0.42);
	vec3 col = mix(absorbed, mix(absorbed, water_tint * 1.15, 0.16), underwater * depth_ratio * 0.48);

	// Dancing liquid caustics projected onto upward-facing underwater coral surfaces.
	float up_mask = clamp(v_world_normal.y * 0.90 + 0.12, 0.0, 1.0);
	vec2 c_uv = v_world_pos.xz + vec2(v_world_pos.y * 0.24, -v_world_pos.y * 0.18);
	float c1 = caustic_web(c_uv, TIME * 0.86);
	float c2 = caustic_web(c_uv * 1.42 + vec2(3.7, -2.1), -TIME * 0.66);
	float caust = pow(clamp((c1 + c2 * 0.62) * 0.88, 0.0, 1.5), 1.15) * underwater * up_mask * caustic_strength;
	float lamp_pool = exp(-dot(v_world_pos.xz * vec2(0.55, 0.88), v_world_pos.xz * vec2(0.55, 0.88)));
	caust *= (0.30 + 0.95 * lamp_pool);

	col *= mix(1.0, 0.84 + 0.34 * clamp(caust * 2.2, 0.0, 1.0), underwater * up_mask);

	// Subtle translucent fleshy rim illumination.
	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - ndotv, 2.6) * subsurface_rim;

	// Emissive tip glow where UV2.x > 0.5 with a soft breathing pulse.
	float tip_mask = smoothstep(0.5, 0.92, v_tip_glow);
	float pulse = 0.88 + 0.12 * sin(TIME * 2.1 + v_world_pos.x * 5.2 + v_world_pos.z * 4.4);
	vec3 tip_emit = base_col * glow_tint * glow_strength * tip_mask * pulse;
	vec3 caustic_emit = min(caustic_color * caust * (0.20 + base_col * 0.24), vec3(0.28));

	ALBEDO = col;
	// Wet sheen when exposed above water_level (lower roughness, higher specular & clearcoat).
	float dry_air = 1.0 - underwater;
	ROUGHNESS = mix(roughness_val, max(roughness_val * 0.36, 0.14), dry_air);
	SPECULAR = mix(specular_val, 0.68, dry_air);
	CLEARCOAT = dry_air * 0.55;
	CLEARCOAT_ROUGHNESS = 0.16;
	EMISSION = tip_emit + base_col * (rim * (0.45 + 0.55 * tip_mask)) + caustic_emit;
}
