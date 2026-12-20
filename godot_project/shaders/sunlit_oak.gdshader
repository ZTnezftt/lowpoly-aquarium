shader_type spatial;

uniform vec2 tank_half = vec2(1.60, 0.85);
uniform sampler2D oak_grain : source_color, filter_linear_mipmap_anisotropic;
uniform vec3 to_sun;
uniform float sunlight;
uniform vec4 fish_ripples[8]; // xz, radius, decayed amplitude
varying vec3 p;

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = texture(oak_grain, UV).rgb;
	ROUGHNESS = 0.57;
	if (p.y > -0.037 && sunlight > 0.0) {
		// Project the moving surface onto the dry oak along a refracted sun ray.
		vec3 ray = -refract(-normalize(to_sun), vec3(0.,1.,0.), 0.75);
		vec2 uv = p.xz + ray.xz * (1.32 - p.y) / ray.y;
		vec2 mask = 1.0 - smoothstep(tank_half - vec2(.20,.18), tank_half + vec2(.01,0.), abs(uv));
		if (mask.x * mask.y > 0.0) {
			float wave = 0.0;
			for (int i=0; i<8; i++) {
				vec4 r = fish_ripples[i];
				if (r.w > 0.0) {
					float d = length(uv-r.xy) - r.z;
					wave += sin(d * 28.) * exp(-d*d*42.25) * r.w;
				}
			}
			vec2 q = uv * 15.0 + wave * 1.8;
			float ridge = abs(sin(q.x + sin(q.y * 0.81 + TIME)) + cos(q.y + sin(q.x * 0.67 - TIME * 0.82)));
			float web = pow(max(1.0 - ridge * 1.4, 0.0), 3.);
			EMISSION = vec3(0.58, 0.93, 0.96) * sunlight * mask.x * mask.y * (0.024 + 0.27 * web);
		}
	}
}
