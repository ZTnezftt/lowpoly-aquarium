shader_type spatial;
render_mode specular_disabled;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float d = length(p);
	vec2 grid = p * 10.0;
	vec2 deriv = max(fwidth(grid), vec2(0.0001));
	vec2 line = abs(fract(grid - 0.5) - 0.5) / deriv;
	float wire = (1.0 - smoothstep(0.15, 1.1, min(line.x,line.y))) * (1.0-smoothstep(0.08,0.5,max(deriv.x,deriv.y)));
	float fade = exp(-d*d*0.65);
	float circle = 1.0-smoothstep(0.0, 1.5*fwidth(d), abs(d-0.50));
	vec3 surface = mix(vec3(0.008,0.018,0.027),vec3(0.047,0.096,0.117),fade);
	ALBEDO = surface + vec3(0.045,0.10,0.12)*wire*fade + vec3(0.065,0.20,0.19)*circle;
	ROUGHNESS = 1.0;
}
