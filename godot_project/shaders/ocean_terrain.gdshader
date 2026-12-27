shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform float facet_blend = 0.0;
uniform float caustic_strength = 0.44;
uniform vec3 caustic_color : source_color = vec3(0.56, 0.96, 0.98);
uniform vec3 vent_center_a = vec3(-4.2, -13.1, -29.0);
uniform vec3 vent_center_b = vec3(4.8, -13.0, -31.5);

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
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
	vec2 p = uv * 1.45;
	vec2 q = vec2(
		sin(p.x * 1.6 + t * 0.72) + cos(p.y * 1.9 - t * 0.64),
		cos(p.x * 1.8 - t * 0.68) + sin(p.y * 1.6 + t * 0.80)
	);
	float ridge = abs(sin(p.x + q.y * 0.65) + cos(p.y + q.x * 0.65));
	return pow(clamp(1.0 - ridge * 0.56, 0.0, 1.0), 4.0);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(fn, VIEW) < 0.0) {
		fn = -fn;
	}
	NORMAL = normalize(mix(normalize(NORMAL), fn, facet_blend));

	vec3 base_col = COLOR.rgb;
	float depth = max(0.0, -v_world_pos.y);

	// Sand ripples + subtle rock grain
	float ripple = sin(v_world_pos.x * 1.8 + v_world_pos.z * 0.9 + sin(v_world_pos.z * 0.6) * 1.2) * 0.05;
	float grain = (value_noise(v_world_pos.xz * 2.4) - 0.5) * 0.14;
	base_col *= 0.94 + ripple + grain;

	// Sunlit underwater caustics fading smoothly with depth (vanish below ~10 m)
	float c_fade = 1.0 - smoothstep(2.8, 10.5, depth);
	vec2 cuv = v_world_pos.xz * 0.55 + vec2(TIME * 0.06, -TIME * 0.08);
	float c1 = caustic_web(cuv, TIME * 0.75);
	float c2 = caustic_web(cuv * 1.42 + vec2(2.1, -1.4), -TIME * 0.62);
	float c = clamp(c1 * 0.65 + c2 * 0.55, 0.0, 1.0);
	base_col += caustic_color * c * caustic_strength * c_fade;

	// Subtle warm hydrothermal vent glow on volcanic abyss floor
	float d_va = length(v_world_pos - vent_center_a);
	float d_vb = length(v_world_pos - vent_center_b);
	float glow_a = exp(-d_va * 0.52);
	float glow_b = exp(-d_vb * 0.52);
	float vent_pulse = 0.85 + 0.15 * sin(TIME * 3.4 + v_world_pos.x);
	vec3 vent_glow = vec3(1.0, 0.42, 0.14) * clamp(glow_a + glow_b, 0.0, 1.0) * vent_pulse * 0.75;

	ALBEDO = clamp(base_col, vec3(0.0), vec3(1.0));
	EMISSION = vent_glow + caustic_color * c * caustic_strength * 0.22 * c_fade;
	ROUGHNESS = mix(0.76, 0.92, clamp(depth / 12.0, 0.0, 1.0));
	SPECULAR = 0.22;
}
