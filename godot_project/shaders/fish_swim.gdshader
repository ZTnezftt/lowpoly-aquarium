shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

uniform bool detailed = false;
uniform bool patterned = false;
uniform sampler2D skin : source_color, filter_linear_mipmap_anisotropic;
uniform bool fin = false;
uniform bool eye = false;
uniform float swim_freq = 6.2;
uniform float swim_amp = 0.085;
uniform float phase_offset = 0.0;
uniform float emissive_boost = 0.0;
uniform float roughness_val = 0.40;
uniform vec3 caustic_color : source_color = vec3(0.52, 0.96, 1.0);
uniform float caustic_strength = 0.35;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float caustic_quick(vec2 uv, float t) {
	vec2 p = uv * 3.4;
	float a = sin(p.x * 2.1 + t * 1.15 + cos(p.y * 1.9 - t * 0.85));
	float b = cos(p.y * 2.4 - t * 1.05 + sin(p.x * 2.2 + t * 0.92));
	return pow(clamp(1.0 - abs(a + b) * 0.52, 0.0, 1.0), 3.0);
}

void vertex() {
	// Fish nose is at -Z (Godot FORWARD), tail is at +Z (Godot BACK)!
	// Keep nose steady while flexing body & whipping tail gracefully!
	float tail_w = smoothstep(-0.22, 0.48, VERTEX.z);
	float wave = sin(TIME * swim_freq + phase_offset - VERTEX.z * 7.2);
	float sway = wave * swim_amp * (0.08 + tail_w * tail_w * 1.35);
	if (detailed) {
		float slope = swim_amp * (2.7 * tail_w * wave * 6.0 * clamp((VERTEX.z + 0.22)/0.70,0.,1.) * clamp((0.48 - VERTEX.z)/0.70,0.,1.) / 0.70
			- 7.2 * cos(TIME * swim_freq + phase_offset - VERTEX.z * 7.2) * (0.08 + tail_w*tail_w*1.35));
		NORMAL = normalize(vec3(NORMAL.xy, NORMAL.z - slope * NORMAL.x));
		if (fin) sway += 0.014 * UV.x * UV.x * sin(phase_offset + TIME*swim_freq*1.4 + UV.y*13.0 - UV.x*5.);
	}
	VERTEX.x += sway;
	// Subtle vertical flutter on wide flowing fins
	VERTEX.y += cos(TIME * swim_freq * 0.5 + phase_offset) * swim_amp * 0.12 * tail_w;

	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Retain faceted shading on classic models and interpolated normals on new ones.
	vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(fn, VIEW) < 0.0) {
		fn = -fn;
	}
	NORMAL = detailed && dot(NORMAL,NORMAL)>0.0001 ? normalize(NORMAL) : fn;

	vec3 base_col = patterned ? texture(skin, UV).rgb : COLOR.rgb;
	if (!detailed && patterned) {
		vec3 pigment = sqrt(max(base_col,vec3(0.0)));
		pigment = floor(pigment*7.0+.5)/7.0;
		base_col = pigment*pigment;
	}
	float up_mask = clamp(v_world_normal.y * 0.8 + 0.25, 0.0, 1.0);
	float caust = caustic_quick(v_world_pos.xz, TIME * 0.9) * up_mask * caustic_strength;

	// Subtle iridescent rim glow so fish silhouettes pop vibrantly against water!
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 3.0) * 0.18;

	if (detailed && !eye) {
		if (fin) {
			float ribs = abs(sin(UV.y * 62.832));
			float ray = (1.0 - smoothstep(0.04, 0.24, ribs)) * (1.0 - smoothstep(0.004,0.024,fwidth(UV.y)));
			base_col = mix(base_col, vec3(1.0,0.84,0.69), 0.18*ray + 0.13*pow(clamp(UV.x,0.0,1.0),6.));
		} else {
			vec2 st = UV * vec2(27.0,34.0);
			st.x += 0.5 * mod(floor(st.y),2.0);
			float scale = length(fract(st)-vec2(0.23,0.5));
			float detail = (1.0-smoothstep(0.19,0.58,fwidth(st.x))) * smoothstep(0.36,0.45,UV.x);
			base_col *= 1.0+detail*(0.13*exp(-abs(scale-0.50)*27.)-0.04);
			base_col += vec3(0.04,0.13,0.17)*rim;
		}
	}
	if (eye) { caust *= 0.04; rim = 0.0; }
	ALBEDO = base_col;
	ROUGHNESS = detailed ? (eye ? 0.32 : (fin ? 0.61 : 0.50)) : (eye ? roughness_val : .68);
	SPECULAR = detailed ? (fin ? 0.22 : 0.38) : (eye ? .54 : .14);
	EMISSION = base_col * (emissive_boost + rim * 0.65) + caustic_color * caust * 0.42;
}
