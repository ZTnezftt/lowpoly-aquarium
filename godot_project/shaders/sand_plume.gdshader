shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform float elapsed;
uniform float duration;
uniform vec3 flow;
uniform vec2 side_height;
varying float opacity;
varying float dust;
varying float color_id;

void vertex() {
	vec4 r = INSTANCE_CUSTOM;
	float side = r.w < 0.5 ? -1.0 : 1.0;
	dust = step(.79,r.y);
	color_id = r.z;
	float start = floor(r.x * duration * 3.5)/3.5 + fract(r.x*47.)*.11;
	float lifetime = mix(.36+.50*r.y,1.35+r.z*.6,dust);
	float u = clamp((elapsed-start)/lifetime,0.,1.);
	vec3 p = vec3(side*(.115+.065*r.z), side<0. ? side_height.x : side_height.y,(fract(r.w*2.)-.5)*.205);
	p.x += side*u*(.055+.135*fract(r.z*71.));
	p.y += mix(4.*u*(1.-u)*(.03+.128*r.y),.15*sin(u*2.37),dust);
	p.z += (r.z-.5)*u*.20;
	p += flow*u*lifetime;
	float size = mix(.0025+.004*r.y,.046+.10*u,dust);
	vec4 center = VIEW_MATRIX*MODEL_MATRIX*vec4(p,1.);
	center.xy += VERTEX.xy*size;
	POSITION = PROJECTION_MATRIX*center;
	opacity = smoothstep(0.,.08,u)*(1.-smoothstep(.55,1.,u))*mix(1.,.105,dust);
}
void fragment(){
	float radius = length(UV-.5)*2.;
	ALBEDO = mix(vec3(.42,.28,.12),vec3(1.,.89,.64),color_id);
	ALPHA = opacity*(1.-smoothstep(.04+.57*(1.-dust),1.,radius));
}
