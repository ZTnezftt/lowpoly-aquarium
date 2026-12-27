shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.14, 0.56, 0.58);
uniform vec3 deep_color : source_color = vec3(0.05, 0.26, 0.34);
uniform vec3 foam_color : source_color = vec3(0.92, 0.98, 1.0);
uniform vec3 sky_refl_color : source_color = vec3(0.68, 0.86, 0.96);
uniform float flow_speed = 1.35;
uniform vec4 net_ripples[12]; // (world_x, world_z, radius, amplitude)

varying vec3 v_world_pos;
varying float v_riffle;

float wave_height(vec2 xz, float t) {
	// Scroll downstream along +Z
	vec2 p = vec2(xz.x, xz.y - t * 0.78);
	float h = 0.0;
	h += sin(p.x * 2.8 + p.y * 3.5) * 0.42;
	h += cos(p.x * 4.5 - p.y * 2.7 + t * 0.48) * 0.28;
	h += sin(p.x * 8.1 + p.y * 6.4 - t * 0.85) * 0.16;
	h += cos(p.x * 12.2 - p.y * 10.4 + t * 1.15) * 0.08;
	return h;
}

float riffle_band(float z) {
	float r1 = exp(-pow((z - 2.5) / 1.05, 2.0));
	float r2 = exp(-pow((z + 8.5) / 1.15, 2.0));
	float r3 = 1.0 - smoothstep(-21.2, -17.6, z);
	return clamp(r1 + r2 + r3 * 0.95, 0.0, 1.0);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * flow_speed;
	float r = riffle_band(wp.z);
	float wh = wave_height(wp.xz, t);
	float disp = wh * (0.008 + 0.016 * r);
	for (int i = 0; i < 12; i++) {
		vec4 rp = net_ripples[i];
		if (rp.w > 0.001) {
			float d = length(wp.xz - rp.xy);
			float env = exp(-pow((d - rp.z) * 5.8, 2.0)) * rp.w;
			disp += sin((d - rp.z) * 26.0) * env * 0.018;
		}
	}
	VERTEX.y += disp;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_riffle = r;
}

void fragment() {
	float t = TIME * flow_speed;
	float eps = 0.03;
	vec2 xz = v_world_pos.xz;
	float h0 = wave_height(xz, t);
	float hx = wave_height(xz + vec2(eps, 0.0), t);
	float hz = wave_height(xz + vec2(0.0, eps), t);

	vec2 r_grad = vec2(0.0);
	float r_foam = 0.0;
	for (int i = 0; i < 12; i++) {
		vec4 rp = net_ripples[i];
		if (rp.w > 0.001) {
			vec2 dv = xz - rp.xy;
			float d = length(dv);
			if (d > 0.002) {
				float env = exp(-pow((d - rp.z) * 5.6, 2.0)) * rp.w;
				r_grad += (dv / d) * cos((d - rp.z) * 26.0) * env * 0.52;
				r_foam += exp(-pow((d - rp.z) * 8.0, 2.0)) * rp.w * 0.38;
			}
		}
	}

	float amp = 0.014 + 0.025 * v_riffle;
	vec3 n_world = normalize(vec3((h0 - hx) / eps * amp - r_grad.x, 1.0, (h0 - hz) / eps * amp - r_grad.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.03 + 0.97 * pow(1.0 - ndv, 3.8);

	// Crisp animated downstream foam streaks at riffles and cascade plunge
	vec2 fp = vec2(xz.x * 2.5, xz.y * 1.38 - t * 1.95);
	float streak = sin(fp.x * 3.1 + sin(fp.y * 1.75)) * 0.5 + 0.5;
	float break_n = cos(fp.x * 7.6 - fp.y * 3.4) * 0.5 + 0.5;
	float riffle_foam = v_riffle * smoothstep(0.46, 0.88, streak * 0.65 + break_n * 0.55) * 0.78;
	float foam = clamp(riffle_foam + r_foam, 0.0, 0.92);

	// Subtle sunlit glints along wave crests
	vec3 refl_view = reflect(-VIEW, NORMAL);
	vec3 sun_view = normalize((VIEW_MATRIX * vec4(0.42, 0.82, -0.38, 0.0)).xyz);
	float sparkle = pow(clamp(dot(refl_view, sun_view), 0.0, 1.0), 120.0) * 0.30;

	vec3 base_water = mix(shallow_color, deep_color, clamp(0.28 + (1.0 - v_riffle) * 0.34, 0.0, 0.70));
	vec3 col = mix(base_water, sky_refl_color, fresnel * 0.44);
	col = mix(col, foam_color, foam * 0.84);
	col += vec3(1.0, 0.96, 0.88) * sparkle;

	// Crystal-clear from above so cobbles, caustics, and realistic small fish read sharply
	ALBEDO = clamp(col, vec3(0.0), vec3(0.92));
	ROUGHNESS = mix(0.05, 0.38, foam);
	SPECULAR = 0.56;
	ALPHA = clamp(0.11 + fresnel * 0.38 + foam * 0.52, 0.11, 0.82);
}
