shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

uniform vec3 caustic_color : source_color = vec3(0.55, 0.94, 0.98);
uniform vec3 water_tint : source_color = vec3(0.08, 0.38, 0.52);
uniform float caustic_strength = 0.44;
uniform float water_level = 1.32;
// Center XZ, excavation amplitude and raised rim. Only the live bed sets this.
uniform vec4 hollow = vec4(0.);
uniform float sway_amount = 0.0;
uniform float roughness_val = 0.84;
uniform float albedo_scale = 0.82;
uniform bool botanical = false;
uniform int surface_kind = 0;
varying vec3 shape_pos;
uniform bool broad_leaf = false;
uniform float facet_blend = 1.0;
uniform vec3 flow_origin = vec3(-1.20, 1.21, -0.16);
uniform vec3 flow_dir = vec3(0.982, -0.059, 0.177);
uniform float flow_strength = 1.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float caustic_web(vec2 uv, float t) {
	vec2 p = uv * 3.1;
	vec2 q = vec2(
		sin(p.x * 1.7 + t * 0.95) + cos(p.y * 2.1 - t * 0.78),
		cos(p.x * 2.0 - t * 0.84) + sin(p.y * 1.8 + t * 1.02)
	);
	float ridge = abs(sin(p.x + q.y * 0.65) + cos(p.y + q.x * 0.65));
	return pow(clamp(1.0 - ridge * 0.56, 0.0, 1.0), 4.4);
}

float scoop(vec2 p) {
	float r = length((p-hollow.xy)/vec2(.218,.18));
	return -hollow.z*(1.-smoothstep(.26,1.,r)) + hollow.w*exp(-21.*(r-1.)*(r-1.));
}

void vertex() {
	shape_pos = VERTEX;
	if (hollow.z > 0. && VERTEX.y > .001 && distance(VERTEX.xz,hollow.xy)<.39) {
		vec2 p = VERTEX.xz;
		float h = scoop(p);
		VERTEX.y = max(.025,VERTEX.y+h);
		if (NORMAL.y>.01) {
			vec2 e = vec2(.004,0.);
			vec2 slope = vec2(scoop(p+e)-scoop(p-e),scoop(p+e.yx)-scoop(p-e.yx))/.008;
			NORMAL=normalize(NORMAL-vec3(slope.x,0.,slope.y)*NORMAL.y);
		}
	}
	if (sway_amount > 0.001) {
		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float h_mask = clamp((wp.y - 0.14) * 1.35, 0.0, 1.0);
		float h_sq = h_mask * h_mask;

		// Downstream directional push & rhythmic traveling flutter from the Lily-Pipe filter outflow!
		vec3 fd = normalize(flow_dir);
		vec3 rel = wp - flow_origin;
		float along = dot(rel, fd);
		float jet_prox = clamp(exp(-max(along, 0.0) * 0.52) * exp(-length(rel - fd * along) * 0.95), 0.15, 1.0);
		float flow_wave = sin(TIME * 2.15 - along * 3.8 + wp.z * 2.6) * 0.65 + sin(TIME * 3.4 - along * 5.2) * 0.35;
		float steady_lean = 0.72 * flow_strength * (0.45 + 0.55 * jet_prox);
		float sway_mag = sway_amount * h_sq * (steady_lean + flow_wave * (0.55 + 0.55 * jet_prox));
		VERTEX.x += fd.x * sway_mag;
		VERTEX.z += fd.z * sway_mag + cos(TIME * 1.35 + wp.x * 3.1) * sway_amount * 0.36 * h_sq;
	}
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float mineral_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 u = fract(p);
	u = u*u*(3.0-2.0*u);
	vec4 h = dot(i,vec3(1.,57.,113.))+vec4(0.,57.,113.,170.);
	vec4 f = mix(fract(sin(h)*43758.54),fract(sin(h+1.)*43758.54),u.x);
	return mix(mix(f.x,f.y,u.y),mix(f.z,f.w,u.y),u.z);
}

void fragment() {
	vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(fn, VIEW) < 0.0) {
		fn = -fn;
	}
	vec3 sn = normalize(NORMAL);
	NORMAL = normalize(mix(sn, fn, facet_blend));

	vec3 base_col = COLOR.rgb * albedo_scale;
	if (surface_kind != 0) {
		vec3 p = shape_pos;
		float warp = mineral_noise(p*12.)+.38*mineral_noise(p*42.);
		float grain = mineral_noise(p*260.);
		if (surface_kind == 1) {
			float bands = 97.0*(p.y+0.31*p.x)+warp*6.0+sin(p.z*13.);
			float fade = 1.0-smoothstep(0.5,3.0,fwidth(bands));
			float ridge = pow(max(0.0,cos(bands)),8.0);
			float moss = smoothstep(.012,.14,base_col.g-base_col.r+.18*(warp-.78)+.07*(grain-.5));
			vec3 original = base_col;
			vec3 slate = vec3(.23,.29,.34)*(.58+.62*warp);
			base_col = mix(slate, vec3(.175,.28,.107),moss*.82);
			base_col += vec3(.055,.05,.045)*ridge*fade*(1.-moss)*smoothstep(.4,.9,warp);
			base_col *= 1.+.33*(grain-.5)*(1.-smoothstep(.5,2.,length(fwidth(p*260.))));
			base_col = mix(original,base_col,.18);
		} else if (surface_kind == 3) {
			// ADA Aquasoil: smooth stylized earthy mottling without harsh pebbly grain.
			float soil_macro = mineral_noise(v_world_pos * 4.2);
			float soil_mid = mineral_noise(v_world_pos * 13.5 + vec3(2.3, 0.0, 4.1));
			float tone = 0.86 + 0.22 * (soil_macro * 0.65 + soil_mid * 0.35);
			vec3 warm_earth = vec3(0.22, 0.17, 0.125) * albedo_scale;
			base_col = mix(base_col * tone, warm_earth * tone, 0.18 * smoothstep(0.35, 0.85, soil_mid));
		} else if (surface_kind == 4) {
			// Dwarf Baby Tears (矮珍珠) velvety low-hugging carpet lawn over ADA aquasoil.
			if (v_world_normal.y > 0.45) {
				float patch_n = mineral_noise(v_world_pos * 5.2);
				float tuft_n = mineral_noise(v_world_pos * 24.0 + vec3(1.7, 0.0, 3.1));
				float leaf_n = mineral_noise(v_world_pos * 54.0 + vec3(5.2, 0.0, 2.4));
				vec3 deep_moss = vec3(0.13, 0.32, 0.09) * albedo_scale;
				vec3 fresh_tip = vec3(0.42, 0.68, 0.18) * albedo_scale;
				float crown = clamp(patch_n * 0.45 + tuft_n * 0.35 + leaf_n * 0.20, 0.0, 1.0);
				vec3 lawn = mix(deep_moss, fresh_tip, smoothstep(0.18, 0.88, crown));
				// Keep subtle stone-contact shadows & height gradient from vertex colors.
				float v_luma = clamp(dot(base_col, vec3(0.3, 0.6, 0.1)) * 2.3, 0.38, 1.25);
				lawn *= v_luma;
				// Slight dark aquasoil peek-through on very steep sculpted slopes.
				float steep = 1.0 - smoothstep(0.55, 0.82, v_world_normal.y);
				vec3 soil_peek = vec3(0.14, 0.11, 0.08) * albedo_scale;
				base_col = mix(lawn, soil_peek, steep * 0.65);
			} else {
				// Glass cut-wall shows dark ADA soil with a thin green turf lip along the top.
				float soil_m = mineral_noise(v_world_pos * 8.0);
				base_col *= 0.88 + 0.20 * soil_m;
			}
		} else if (base_col.g>base_col.r) {
			base_col *= .91+.18*warp;
			NORMAL = normalize(mix(sn,fn,.22));
		} else {
			base_col *= .94+.12*mineral_noise(p*6.);
			NORMAL = normalize(mix(sn,fn,.32));
		}
	}
	if (hollow.z>0.) {
		float cavity = max(0.,-scoop(v_world_pos.xz));
		base_col *= 1.-clamp(7.0*cavity,0.,.38);
	}
	if (botanical) {
		float b = abs(UV.y * 2.0 - 1.0);
		float vein = 1.0 - smoothstep(0.012,0.043+fwidth(b),b);
		if (broad_leaf) {
			float veins = abs(sin((UV.x - b*0.23)*27.0));
			vein += 0.43 * (1.0-smoothstep(0.01,0.13,veins)) * (1.0-b);
		}
		base_col *= 1.0 + 0.35 * vein * (1.0-smoothstep(0.04,0.19,fwidth(b)));
	}
	float underwater = smoothstep(water_level + 0.02, water_level - 0.04, v_world_pos.y);
	float depth_ratio = clamp((water_level - v_world_pos.y) / max(water_level, 0.01), 0.0, 1.0);

	// Realistic Beer-Lambert freshwater depth absorption (preserves warm golden sand dunes!)
	vec3 absorbed = base_col * mix(vec3(1.0), vec3(0.76, 0.90, 0.96), underwater * depth_ratio * 0.45);
	vec3 col = mix(absorbed, mix(absorbed, water_tint * 1.15, 0.18), underwater * depth_ratio * 0.55);

	// Crisp dancing liquid caustics projected onto upward-facing underwater facets (sharper quartz-sand contrast!)
	float up_mask = clamp(v_world_normal.y * 0.92 + 0.10, 0.0, 1.0);
	vec2 c_uv = v_world_pos.xz + vec2(v_world_pos.y * 0.24, -v_world_pos.y * 0.18);
	float c1 = caustic_web(c_uv, TIME * 0.86);
	float c2 = caustic_web(c_uv * 1.42 + vec2(3.7, -2.1), -TIME * 0.66);
	float caust = pow(clamp((c1 + c2 * 0.62) * 0.88, 0.0, 1.5), 1.15) * underwater * up_mask * caustic_strength;

	// Natural overhead LED cone falloff so center sparkles and tank corners have cozy depth!
	float lamp_pool = exp(-dot(v_world_pos.xz * vec2(0.55, 0.88), v_world_pos.xz * vec2(0.55, 0.88)));
	caust *= (0.28 + 0.98 * lamp_pool);

	// Enhance dark-vs-light caustic contrast on sand dunes without ever blowing out to white!
	col *= mix(1.0, 0.78 + 0.42 * clamp(caust * 2.5, 0.0, 1.0), underwater * up_mask);

	ALBEDO = col;
	ROUGHNESS = roughness_val;
	SPECULAR = 0.24;
	EMISSION = (botanical ? base_col * 0.20 : vec3(0.0)) + min(caustic_color * caust * (0.24 + base_col * 0.28), vec3(0.32));
}
