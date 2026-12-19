shader_type spatial;
render_mode cull_disabled;
uniform float bed[81];
uniform vec2 limits;
uniform float clock;
uniform float effort;
uniform float buried;
uniform float lift;
uniform float beat;
uniform bool underwater;
uniform bool detailed = true;
varying vec3 local;
varying flat vec2 facet;
varying float tissue;
varying vec3 world_p;

float sand(vec2 p) {
	vec2 q = clamp((p+vec2(0.30,0.60))/vec2(0.075,0.1),vec2(0.),vec2(7.999));
	ivec2 ij = ivec2(q);
	int k = ij.y*9 + ij.x;
	vec2 f = fract(q);
	return mix(mix(bed[k],bed[k+1],f.x),mix(bed[k+9],bed[k+10],f.x),f.y);
}
void vertex() {
	local = VERTEX;
	facet = VERTEX.xz;
	tissue = UV2.x;
	float tail = smoothstep(0.125,0.565,-VERTEX.z);
	if (tissue > 0.5 && tissue < 1.5) {
		VERTEX.x += tail*(0.052+0.061*effort)*sin(3.6*clock - 5.5*tail);
		VERTEX.y += tail*(0.012+0.025*effort)*(1.0+sin(4.*clock-7.*tail));
	}
	float wing = smoothstep(0.052,0.213,abs(VERTEX.x))*(1.0-tail);
	float phase = beat - VERTEX.z*22.0 + VERTEX.x*3.0;
	VERTEX.y += wing*(0.004 + 0.052*effort)*sin(phase)*(1.0-buried*0.88);
	VERTEX.y += 0.0025*sin(clock*3.7)*exp(-dot(VERTEX.xz,VERTEX.xz)*70.);
	// Deflect the flexible distal tail before it crosses the glass.
	vec2 wp = (MODEL_MATRIX*vec4(VERTEX,1.)).xz;
	vec2 correction = clamp(wp,-limits,limits)-wp;
	if (length(correction)>0. && tail>0.) {
		vec3 local_delta = transpose(mat3(MODEL_MATRIX))*vec3(correction.x,0.,correction.y);
		VERTEX.xz += local_delta.xz + vec2(-local_delta.z,local_delta.x)*0.72;
		vec2 adjusted = (MODEL_MATRIX*vec4(VERTEX,1.)).xz;
		correction = clamp(adjusted,-limits,limits)-adjusted;
		VERTEX.xz += (transpose(mat3(MODEL_MATRIX))*vec3(correction.x,0.,correction.y)).xz;
	}
	VERTEX.y = max(.023, VERTEX.y+sand(VERTEX.xz)+lift);
	world_p = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);
}
void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
	NORMAL = dot(n,VIEW)<0. ? -n : n;
	vec2 p = local.xz;
	float edge = length(p/vec2(.211,.176));
	vec3 base = vec3(.128,.065,.029);
	if (tissue<0.5) {
		vec2 cell = p*(detailed ? 24. : 13.);
		cell.x += mod(floor(cell.y),2.)*0.5;
		if (detailed) {
			vec2 id = floor(cell);
			float r = hash(id);
			float d = length(fract(cell)-0.5+vec2(r-.5,hash(id+2.)-.5)*0.33);
			base = mix(vec3(.072,.030,.019),vec3(.235,.105,.048),smoothstep(.48,1.,edge));
			float spots = 1.-smoothstep(.105+.065*r,.142+.065*r,d);
			base = mix(base,vec3(.95,.71,.35),spots);
			base += vec3(.12,.066,.03)*(1.-smoothstep(.012,.039,abs(d-.225)));
		} else {
			// A constant pigment per face, with sparse diamond-shaped markings.
			float band = floor(length(facet/vec2(.211,.176))*3.)/3.;
			base = mix(vec3(.085,.037,.02),vec3(.26,.124,.06),band);
			base *= .84 + .32*hash(floor(facet*500.));
			vec2 mark = abs(fract(cell)-.5);
			base = mix(base,vec3(.94,.69,.34),1.-smoothstep(.158,.184,mark.x+mark.y));
		}
	} else if (tissue<1.5) {
		float stripe = detailed ? smoothstep(.68,.89,sin(p.y*163.)) : step(.46,sin(p.y*82.));
		base = mix(vec3(.073,.031,.016),vec3(.77,.53,.26),stripe);
	}
	float grain = hash(floor(p*840.));
	float patch = 0.13*sin(p.x*103.+sin(p.y*111.))+0.08*cos(p.y*79.)+0.10*(grain-.5);
	float coat = smoothstep(.45,1.,buried) * smoothstep(.17,.56,edge+patch);
	if (tissue>1.5) coat=0.;
	base=mix(base,vec3(.65,.53,.35)*(.72+.32*grain),coat);
	if (tissue>2.5) base=vec3(.74,.39,.082);
	if (tissue>3.5) base=vec3(.006,.009,.012);
	if (tissue>4.5) base=vec3(1.);
	float web = sin(world_p.x*21.+sin(clock+world_p.z*12.))+cos(world_p.z*19.-clock);
	ALBEDO = base * (underwater ? vec3(.78,.95,1.) : vec3(1.));
	EMISSION = base*(0.076+(underwater ? 0.26*exp(-abs(web)*6.) : 0.)) + (tissue>4.5 ? vec3(.43) : vec3(0.));
	ROUGHNESS = tissue>2.5 ? .38 : .77;
	SPECULAR = .29;
}
