shader_type spatial;
render_mode cull_disabled;
uniform float cutoff = -0.021;
uniform float drop = 0.0;
uniform vec2 lean = vec2(0.03,0.0);
uniform bool fine = true;
varying vec3 skin;
varying float height;

void vertex(){
	skin = VERTEX;
	height = VERTEX.y - drop;
	float t = max(height,0.0)/0.31;
	// Straight at the entrance, curved neck with a nearly horizontal muzzle.
	float bend = (1.0-smoothstep(0.11,0.24,drop));
	float curve = max(0.0,skin.y-0.254);
	float a = min(curve,0.066)*17.0*bend;
	float c = cos(a), s = sin(a);
	mat2 turn = mat2(vec2(c,-s),vec2(s,c));
	VERTEX.xy = turn * vec2(skin.x,0.0);
	VERTEX.y += height;
	VERTEX.xy += vec2(1.0-c,s-a)/max(0.001,17.0*bend) + vec2(s,c-1.0)*max(0.0,curve-0.066);
	NORMAL.xy = turn * NORMAL.xy;
	VERTEX.xz += lean*t*t;
	NORMAL.y -= dot(NORMAL.xz,lean)*2.0*t/0.31;
	NORMAL = normalize(NORMAL);
}

void fragment(){
	if(height < cutoff) discard;
	vec3 ink = vec3(0.012,0.018,0.026);
	vec3 base = COLOR.rgb;
	if(skin.y < 0.297){
		float u = atan(skin.z,skin.x)/6.2831853;
		vec2 cell = vec2(u*10.0,skin.y*112.0);
		cell.x += floor(cell.y)*0.5;
		float seed = fract(sin(dot(floor(cell),vec2(17.7,39.3)))*437.2);
		float d = length(fract(cell)-0.5);
		float dots = (1.0-smoothstep(0.10,0.23,d))*step(0.24,seed);
		float patch = length(vec2(skin.x, min(abs(skin.y-0.153),abs(skin.y-0.264))*0.81));
		float marks = 1.0-smoothstep(0.009,0.011,patch);
		base = mix(base,ink,max(marks,dots*(fine?0.93:0.57)));
	}
	if(!fine) NORMAL = normalize(cross(dFdy(VERTEX),dFdx(VERTEX)));
	ALBEDO = base * mix(0.36,1.0,smoothstep(0.0,0.053,height));
	ROUGHNESS = 0.43;
}
