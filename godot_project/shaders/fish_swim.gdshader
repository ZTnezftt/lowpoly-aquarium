shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

// Procedural freshwater surfaces. Imported meshes keep their own textures.
uniform int freshwater = 0;
uniform bool detailed = false;
uniform bool patterned = false;
uniform sampler2D skin : source_color, filter_linear_mipmap_anisotropic;
uniform bool fin = false;
uniform bool eye = false;
instance uniform float swim_freq = 6.2;
instance uniform float swim_amp = 0.085;
instance uniform float phase_offset = 0.0;
uniform float emissive_boost = 0.0;
uniform float roughness_val = 0.40;
uniform vec3 caustic_color : source_color = vec3(0.52, 0.96, 1.0);
uniform float caustic_strength = 0.35;

#include "marine_fish.gdshaderinc"

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float caustic_quick(vec2 uv, float t) {
	vec2 p = uv * 3.4;
	float a = sin(p.x * 2.1 + t * 1.15 + cos(p.y * 1.9 - t * 0.85));
	float b = cos(p.y * 2.4 - t * 1.05 + sin(p.x * 2.2 + t * 0.92));
	return pow(clamp(1.0 - abs(a + b) * 0.52, 0.0, 1.0), 3.0);
}

void classic_swim(inout vec3 pos, inout vec3 norm, vec2 uv) {
	// Fish nose is at -Z (Godot FORWARD), tail is at +Z (Godot BACK)!
	// Keep nose steady while flexing body & whipping tail gracefully!
	float tail_w = smoothstep(-0.22, 0.48, pos.z);
	float wave = sin(TIME * swim_freq + phase_offset - pos.z * 7.2);
	float sway = wave * swim_amp * (0.08 + tail_w * tail_w * 1.35);
	if (detailed) {
		float slope = swim_amp * (2.7 * tail_w * wave * 6.0 * clamp((pos.z + 0.22)/0.70,0.,1.) * clamp((0.48 - pos.z)/0.70,0.,1.) / 0.70
			- 7.2 * cos(TIME * swim_freq + phase_offset - pos.z * 7.2) * (0.08 + tail_w*tail_w*1.35));
		norm = normalize(vec3(norm.xy, norm.z - slope * norm.x));
		if (fin) sway += 0.014 * uv.x * uv.x * sin(phase_offset + TIME*swim_freq*1.4 + uv.y*13.0 - uv.x*5.);
	}
	pos.x += sway;
	// Subtle vertical flutter on wide flowing fins
	pos.y += cos(TIME * swim_freq * 0.5 + phase_offset) * swim_amp * 0.12 * tail_w;
}

void vertex() {
	rest_pos = VERTEX;
	if (marine_motion != 0) {
		float beat = (pose_time < 0.0 ? TIME : pose_time) * swim_freq + phase_offset;
		VERTEX = marine_pose(rest_pos, beat, swim_amp);
		if (detailed) {
			// Tangents follow the same deformation as the surface.
			vec3 t = normalize(cross(NORMAL, abs(NORMAL.y) < 0.9 ? vec3(0.,1.,0.) : vec3(1.,0.,0.)));
			vec3 b = cross(NORMAL,t);
			t = marine_pose(rest_pos + t * 0.001, beat, swim_amp) - VERTEX;
			b = marine_pose(rest_pos + b * 0.001, beat, swim_amp) - VERTEX;
			NORMAL = normalize(cross(t,b));
		}
	} else {
		classic_swim(VERTEX, NORMAL, UV);
	}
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
	if (marine_motion != 0) {
		if (dot(NORMAL, VIEW) < 0.0) NORMAL = -NORMAL;
		if (!eye && COLOR.a > 0.99) base_col = marine_skin(base_col, rest_pos, UV, fin);
	}
	if (freshwater != 0 || marine_motion != 0) {
		if (eye) {
			float r = length(UV);
			float aa = clamp(fwidth(r), 0.015, 0.16);
			base_col = mix(vec3(0.006,0.012,0.026), base_col, smoothstep(0.65-aa,0.65+aa,r));
			base_col *= 1.0 - 0.83*smoothstep(0.82,0.98,r);
			base_col += vec3(0.92)*(1.0-smoothstep(0.10,0.16+aa,length(UV-vec2(-0.25,0.31))));
		} else if (!fin && freshwater == 1) {
			float h = UV.y * 2.0 - 1.0;
			float phase = 18.0*h + 0.15*sin(UV.x*10.0);
			float stripes = smoothstep(-0.23,0.23,cos(phase));
			stripes = mix(stripes,0.5,smoothstep(1.0,3.6,fwidth(phase)));
			float mask = smoothstep(0.18,0.28,UV.x)*(1.0-smoothstep(0.69,0.84,abs(h)));
			base_col = mix(base_col,vec3(0.018,0.058,0.18),mask*stripes);
		} else if (!fin && freshwater == 4) {
			vec2 cell = UV * vec2(31.0,22.0);
			cell.y += 0.38*sin(9.0*UV.x + 2.0*UV.y);
			cell.x += 0.5*mod(floor(cell.y),2.0);
			float fade = 1.0-smoothstep(0.22,0.77,fwidth(UV.y)*20.0);
			vec2 jitter = fract(floor(cell)*mat2(vec2(0.31,0.73),vec2(0.67,0.43)))-0.5;
			float pearls = 1.0-smoothstep(0.08,0.24+jitter.x*0.12,length(fract(cell)-0.5+jitter*0.32));
			float band = abs(UV.y-0.50-0.062*(1.0-UV.x/0.79));
			base_col = mix(base_col,vec3(0.012,0.023,0.046),1.0-smoothstep(0.013,0.032,band));
			base_col = mix(base_col,vec3(0.82,0.97,1.0),pearls*fade*smoothstep(0.12,0.23,UV.x)*smoothstep(0.013,0.035,band)*0.83);
		}
	}
	if (!detailed && patterned) {
		vec3 pigment = sqrt(max(base_col,vec3(0.0)));
		pigment = floor(pigment*7.0+.5)/7.0;
		base_col = pigment*pigment;
	}
	float up_mask = clamp(v_world_normal.y * 0.8 + 0.25, 0.0, 1.0);
	float light_time = pose_time < 0.0 ? TIME : pose_time;
	float caust = caustic_quick(v_world_pos.xz, light_time * 0.9) * up_mask * caustic_strength;

	// Subtle iridescent rim glow so fish silhouettes pop vibrantly against water!
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 3.0) * 0.18;

	if (detailed && !eye) {
		if (fin && marine_motion != 3 && marine_motion != 4 && marine_pattern != 21) {
			float ribs = abs(sin(UV.y * 62.832));
			float ray = (1.0 - smoothstep(0.04, 0.24, ribs)) * (1.0 - smoothstep(0.004,0.024,fwidth(UV.y)));
			base_col = mix(base_col, vec3(1.0,0.84,0.69), 0.18*ray + 0.13*pow(clamp(UV.x,0.0,1.0),6.));
		} else if (marine_motion <= 1 && marine_pattern != 5 && marine_pattern != 6) {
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
	if (marine_motion != 0) {
		// Vertex alpha marks luminous tissue only. No transparency pass.
		EMISSION += base_col * (1.0 - COLOR.a) * 1.65;
	}
}
