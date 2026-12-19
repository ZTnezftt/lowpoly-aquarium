shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
uniform vec3 sky_color : source_color;
uniform vec3 to_sun;
uniform float sunlight;
varying vec3 pos;

float hash(float n) { return fract(sin(n*17.83)*6214.12); }
float noise(float n) {
	float i = floor(n);
	return mix(hash(i), hash(i+1.), smoothstep(0.,1.,fract(n)));
}
void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 dir = normalize(pos - CAMERA_POSITION_WORLD);
	float angle = max(0.0, dot(dir, normalize(to_sun)));
	vec3 sky = mix(sky_color * 1.28 + vec3(0.28,0.24,0.18)*sunlight, sky_color, smoothstep(-0.03,0.28,dir.y));
	float x = atan(dir.x, -dir.z);
	for(int i=0; i<3; i++){
		float j=float(i);
		float u=x*8.0+17.2*j;
		float ridge=0.007-0.046*j+0.042*noise(u)+0.018*noise(u*3.)+0.007*noise(u*14.)+0.004*noise(u*87.);
		vec3 forest = mix(vec3(0.46,0.64,0.71),vec3(0.145,0.31,0.18),j*0.5);
		forest *= 0.95+0.16*smoothstep(-0.18,0.0,ridge-dir.y-0.15);
		sky=mix(sky,forest*(sunlight+0.03)*mix(vec3(1.),sky_color,0.24),1.-smoothstep(ridge-0.002,ridge+0.002,dir.y));
	}
	ALBEDO = sky + vec3(1.,0.85,0.58)*sunlight*(pow(angle,38.)*0.48 + pow(angle,180.)*4.);
}
