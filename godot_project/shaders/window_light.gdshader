shader_type fog;
uniform vec3 to_sun;
uniform float sunlight;

// Trace each fog sample to the actual plane of the casement in the Blender room.
void fog() {
	vec3 p = WORLD_POSITION;
	float dist = (p.z + 2.61) / max(-to_sun.z, 0.01);
	vec2 hit = p.xy + to_sun.xy * dist;
	float edge = min(min(hit.x-1.84, 5.66-hit.x), min(hit.y-0.1, 3.52-hit.y));
	float mask = smoothstep(0.0, 0.12, edge);
	mask *= smoothstep(0.04, 0.18, abs(hit.y-2.38));
	mask *= smoothstep(0.05, 0.19, abs(hit.x-3.70));
	mask *= smoothstep(0.02, 0.13, abs(abs(hit.x-3.7)-1.11));
	float streak = 0.19 + 0.81 * pow(0.5 + 0.5*cos(hit.x*8.0 - hit.y*5.3), 3.);
	float beam = mask * streak * sunlight * (1.0-smoothstep(1.,7.3,dist));
	DENSITY = beam * 0.055;
	ALBEDO = vec3(1.,0.94,0.78);
	EMISSION = vec3(1.,0.84,0.52) * beam * 6.8;
}
