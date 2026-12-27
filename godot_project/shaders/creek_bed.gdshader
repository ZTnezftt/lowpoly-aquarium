shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform float facet_blend = 0.0;
uniform float caustic_strength = 0.42;
uniform vec3 caustic_color : source_color = vec3(0.76, 0.96, 0.92);
uniform vec3 water_tint : source_color = vec3(0.10, 0.42, 0.48);

varying vec3 v_world_pos;

float creek_water_y(float z) {
	float t1 = 1.0 - smoothstep(1.4, 3.6, z);
	float t2 = 1.0 - smoothstep(-9.6, -7.4, z);
	return 0.42 + t1 * 0.18 + t2 * 0.20;
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float caustic_web(vec2 uv, float t) {
	vec2 p = uv * 2.85;
	vec2 q = vec2(
		sin(p.x * 1.65 + t * 0.85) + cos(p.y * 2.05 - t * 0.72),
		cos(p.x * 1.95 - t * 0.78) + sin(p.y * 1.75 + t * 0.95)
	);
	float ridge = abs(sin(p.x + q.y * 0.68) + cos(p.y + q.x * 0.68));
	return pow(clamp(1.0 - ridge * 0.54, 0.0, 1.0), 4.6);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(fn, VIEW) < 0.0) {
		fn = -fn;
	}
	vec3 sn = normalize(NORMAL);
	NORMAL = normalize(mix(sn, fn, facet_blend));

	vec3 base_col = COLOR.rgb;
	float wy = creek_water_y(v_world_pos.z);
	float depth = wy - v_world_pos.y;

	// Fine procedural gravel/sand grain + mossy patch variation
	float n_macro = value_noise(v_world_pos.xz * 0.65);
	float n_med = value_noise(v_world_pos.xz * 3.8 + vec2(4.2, -1.7));
	float n_fine = value_noise(v_world_pos.xz * 14.5 + vec2(-3.1, 7.4));
	float grain = (n_med - 0.5) * 0.14 + (n_fine - 0.5) * 0.10;

	if (depth > 0.0) {
		float wet = smoothstep(0.0, 0.06, depth);
		// Fine river sand/gravel speckles underwater
		base_col *= 0.90 + grain * 1.25 + (n_macro - 0.5) * 0.12;
		// Underwater sunlight caustics scrolling gently downstream along +Z
		vec2 cuv = vec2(v_world_pos.x, v_world_pos.z - TIME * 0.30);
		float c1 = caustic_web(cuv, TIME * 0.95);
		float c2 = caustic_web(cuv * 1.52 + vec2(2.3, -1.7), -TIME * 0.78);
		float c = clamp(c1 * 0.68 + c2 * 0.58, 0.0, 1.0);
		float depth_fade = exp(-depth * 0.85) * wet;
		base_col = mix(base_col, base_col * mix(vec3(1.0), water_tint * 1.65, 0.42), clamp(depth * 0.72, 0.0, 0.46));
		base_col += caustic_color * c * caustic_strength * depth_fade;
		ROUGHNESS = mix(0.62, 0.36, wet);
	} else {
		float elev = -depth; // height above water surface
		// Damp darkened shoreline pebble/earth band (0.0 .. 0.18 m above water)
		float damp = 1.0 - smoothstep(0.0, 0.18, elev);
		base_col *= mix(1.0, 0.76, damp);
		// Soft dappled sunlight & mossy variation across grassy valley banks
		float dapple = smoothstep(0.32, 0.78, value_noise(v_world_pos.xz * 0.42 + vec2(1.5, 2.8)));
		base_col *= mix(0.84, 1.08, dapple * (1.0 - damp * 0.7));
		base_col *= 0.95 + (n_med - 0.5) * 0.12 + (n_fine - 0.5) * 0.06;
		ROUGHNESS = mix(0.92, 0.52, damp);
	}

	ALBEDO = clamp(base_col, vec3(0.0), vec3(1.0));
	SPECULAR = 0.26;
}
