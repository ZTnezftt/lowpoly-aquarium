shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform sampler2D algae_mask : filter_linear, repeat_disable;
uniform float max_alpha = 0.48;
uniform float water_level = 1.32;
uniform vec3 color_light : source_color = vec3(0.36, 0.56, 0.22);
uniform vec3 color_deep : source_color = vec3(0.16, 0.34, 0.14);

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (v_world_pos.y > water_level - 0.015) {
		discard;
	}
	float raw = texture(algae_mask, UV).r;
	if (raw < 0.03) {
		discard;
	}
	vec2 np = v_world_pos.xy * 7.5 + v_world_pos.zy * 7.5;
	float n1 = vnoise(np);
	float n2 = vnoise(np * 2.4 + vec2(3.7, 1.9));
	float organic = n1 * 0.65 + n2 * 0.35;
	float shaped = smoothstep(0.08, 0.85, raw * (0.68 + 0.58 * organic));
	if (shaped < 0.02) {
		discard;
	}
	ALBEDO = mix(color_light, color_deep, clamp(raw * 0.85 + n2 * 0.35, 0.0, 1.0));
	ROUGHNESS = 0.88;
	SPECULAR = 0.12;
	ALPHA = shaped * max_alpha;
}
