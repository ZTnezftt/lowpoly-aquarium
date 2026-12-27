// Codes are set by MarineFishPack. Motion is evaluated in rest space for
// every surface, so both LODs, eyes and fin roots stay in the same pose.
uniform int marine_motion = 0;
uniform int marine_pattern = 0;
instance uniform float pose_time = -1.0;
varying vec3 rest_pos;

vec3 marine_pose(vec3 p, float beat, float amp) {
	float tail = smoothstep(-0.21, 0.48, p.z);
	if (marine_motion == 2) { // manta, travelling wave from shoulder to wingtip
		float span = smoothstep(0.11, 0.94, abs(p.x));
		p.y += 0.23 * span * sin(beat - span * 1.45 - p.z * 2.8);
		p.x *= 1.0 - 0.045 * span * abs(sin(beat));
		p.x += 0.058 * tail * tail * sin(beat - 5.0 * p.z);
	} else if (marine_motion == 3) { // sea turtle, fixed shell
		float stroke = smoothstep(0.20, 0.57, abs(p.x));
		p.y += 0.17 * stroke * sin(beat - stroke * 0.68);
		p.z += 0.065 * stroke * cos(beat);
		p.y += smoothstep(0.32, 0.50, p.z) * 0.018 * sin(beat);
	} else if (marine_motion == 4) { // cephalopod, ear fins and contracting skirt
		float skirt = smoothstep(0.02, 0.27, -p.y);
		float flap = smoothstep(0.15, 0.43, abs(p.x)) * smoothstep(0.0, 0.10, p.y);
		p.xz *= 1.0 + skirt * 0.16 * sin(beat - skirt);
		p.y += 0.08 * flap * sin(beat - abs(p.x) * 3.0) + 0.028 * skirt * sin(beat + p.x * 7.0);
	} else if (marine_motion == 5) { // upright, flutter only the dorsal fan/fronds
		p.x += 0.012 * sin(beat + p.y * 5.0);
		p.x += smoothstep(0.07, 0.19, p.z) * 0.017 * sin(beat * 3.8 + p.y * 16.0);
	} else if (marine_motion == 6) { // nautilus, rigid shell
		p.y += smoothstep(0.16, 0.38, -p.z) * 0.03 * sin(beat + p.x * 25.0);
	} else if (marine_motion == 7) { // eel/ribbon
		p.x += amp * (0.13 + 0.94 * smoothstep(-0.44, 0.5, p.z)) * sin(beat - 10.5 * p.z);
	} else if (marine_motion == 8) { // ocean sunfish
		p.x += 0.085 * smoothstep(0.23, 0.58, abs(p.y)) * sin(beat - p.z * 4.0);
	} else {
		p.x += amp * (0.06 + 1.24 * tail * tail) * sin(beat - p.z * 7.2);
		p.y += 0.10 * amp * tail * cos(beat * 0.5);
		p.y += 0.012 * smoothstep(0.105, 0.22, abs(p.x)) * sin(beat * 1.4 + 7.0 * p.z);
	}
	return p;
}

// Filter the boundaries of markings in object space, independent of mesh density.
float ink(float d, float radius) {
	float aa = max(fwidth(d) * 0.6, 0.00065);
	return 1.0 - smoothstep(radius - aa, radius + aa, d);
}

float spots(vec2 uv, float radius) {
	uv.x += mod(floor(uv.y), 2.0) * 0.5;
	float d = length(fract(uv) - 0.5);
	return ink(d, radius) * (1.0 - smoothstep(0.35, 1.1, length(fwidth(uv))));
}

vec3 marine_skin(vec3 col, vec3 p, vec2 uv, bool blade) {
	float z = p.z;
	float y = p.y;
	vec3 dark = vec3(0.005, 0.009, 0.022);
	vec3 pearl = vec3(0.88, 0.90, 0.79);
	if (blade) {
		if (marine_pattern == 7) {
			vec2 q = vec2(abs(p.x),z)*vec2(26.0,26.0);
			q += sin(q.yx*1.64)*0.13;
			col = mix(col,vec3(0.014,0.066,0.04),spots(q,0.39)*0.75);
		}
		if (marine_pattern == 21) {
			float w = abs(uv.y-0.5);
			float vein = ink(w,0.034)+0.36*ink(abs(sin(uv.x*24.0-w*5.0)),0.16);
			col = mix(col,vec3(0.95,0.78,0.18),vein*0.6);
		}
		if (marine_pattern == 10 && y > 0.13 && z < 0.34) {
			col = mix(col, vec3(0.005,0.035,0.16), spots(p.zy*vec2(16.0,18.0), 0.19));
		}
		if (marine_pattern == 4) {
			col *= 1.0 - 0.65 * spots(uv * vec2(6.0, 9.0), 0.17);
		}
		return col;
	}
	if (marine_pattern == 1) { // swept gold pinstripes, blue-edged mask
		float curve = y + 0.048 * sin(z * 5.6 + 0.5) - 0.29 * z * abs(z);
		float band = ink(abs(sin(curve * 51.0)), 0.45);
		col = mix(vec3(0.009,0.055,0.47),vec3(0.98,0.65,0.035),band);
		float mask = z + 0.31 + y * 0.24;
		col = mix(col, vec3(0.025,0.52,0.9), ink(mask,0.065));
		col = mix(col, dark, ink(abs(mask),0.048));
		col = mix(col, vec3(0.58,0.83,0.95), ink(mask,-0.068));
	} else if (marine_pattern == 2) {
		float s = z + y * 0.30 + 0.30 * y*y;
		col = mix(pearl,vec3(0.96,0.57,0.02),smoothstep(0.01,0.045,s));
		col = mix(col,dark,max(ink(abs(s+0.243),0.053),ink(abs(s+0.04),0.076)));
		col = mix(col,dark,ink(-s,-0.225));
		col = mix(col,vec3(0.98,0.52,0.01),ink(z,-0.405));
	} else if (marine_pattern == 3) {
		float s = z + 0.24 * y*y - 0.08 * y;
		float d = min(min(abs(s+0.27)*1.7,abs(s+0.106)),min(abs(s-0.056),abs(s-0.213)));
		col = mix(pearl, vec3(0.27,0.065,0.006), ink(d,0.043));
		col = mix(col, vec3(0.94,0.32,0.026), ink(d,0.036));
		float ocellus = length(p.zy - vec2(0.116,0.092));
		col = mix(col, pearl, ink(ocellus,0.054));
		col = mix(col, dark, ink(ocellus,0.041));
	} else if (marine_pattern == 4) {
		float s = sin(48.0*z + 14.0*y + sin(20.0*y + z*19.0)*0.89);
		vec3 red = mix(vec3(0.12,0.006,0.012),vec3(0.55,0.071,0.016),0.63+0.32*sin(y*22.0-z*31.0));
		col = mix(red,vec3(0.91,0.71,0.48),max(ink(abs(s+0.77),0.24),ink(abs(s-0.44),0.14)));
		col = mix(col,dark,ink(abs(y+0.05+0.15*(z+0.47)),0.005)*ink(z,-0.378));
	} else if (marine_pattern == 5 || marine_pattern == 6) {
		vec2 plane = vec2(z, abs(uv.y - 0.5) * 1.25);
		float dots = spots(plane * (marine_pattern == 5 ? 9.5 : 13.0), 0.195);
		col = mix(col, marine_pattern == 5 ? dark : pearl, dots * smoothstep(-0.144,-0.072,y) * smoothstep(-0.36,-0.29,z));
	} else if (marine_pattern == 7) {
		if (uv.y > 1.5 && uv.x <= 0.55) {
			float h = (z-0.042)/0.358;
			float x = abs(p.x)/(0.257*(1.0-0.23*h));
			float r = length(vec2(x,h));
			float a = atan(x,h+0.00001);
			// Nearest of two interleaved lattices gives shared hexagonal
			// edges, including the shoulder where the shell widens.
			vec2 q = vec2(x*1.25,h*2.55);
			vec2 c0 = (fract(q+0.5)-0.5)*vec2(1.732,1.0);
			vec2 c1 = (fract(q)-0.5)*vec2(1.732,1.0);
			vec2 c = abs(dot(c0,c0)<dot(c1,c1) ? c0 : c1);
			float d = max(c.y,c.x*0.866+0.5*c.y);
			float streak = sin(33.0*d+sin(15.0*c.y)+sin(27.0*c.x));
			vec3 scute = mix(vec3(0.038,0.061,0.012),vec3(0.53,0.24,0.048),0.43+0.29*sin(7.0*d)+0.072*streak);
			scute = mix(scute,vec3(0.018,0.039,0.013),smoothstep(0.431,0.5,d));
			scute = mix(scute,vec3(0.87,0.59,0.16),0.63*ink(abs(d-0.436),0.012));
			vec3 rim = mix(vec3(0.13,0.079,0.018),vec3(0.72,0.42,0.12),0.45+0.41*cos(24.0*a));
			col = mix(scute,rim,smoothstep(0.84,0.874,r));
			col = mix(col,vec3(0.88,0.62,0.23),ink(abs(r-0.861),0.014));
		} else if (uv.y < 1.5) {
			vec2 q = vec2(z,abs(p.x)+0.48*y)*28.0;
			float markings = spots(q+0.16*sin(q.yx*1.73),0.395);
			col = mix(col,vec3(0.73,0.61,0.28),0.68*(1.0-markings)*smoothstep(-0.015,0.02,y));
			float beak = ink(z+0.24*y,-0.518);
			col = mix(col,vec3(0.84,0.64,0.31),beak);
			col = mix(col,dark,ink(abs(y-0.002-0.27*(z+0.538)),0.0034)*ink(z,-0.499));
		}
	} else if (marine_pattern == 8) {
		vec2 q = p.zy*vec2(18.0,21.0);
		col = mix(col, vec3(0.01,0.21,0.59),spots(q+0.21*sin(2.4*q.yx),0.105+0.04*cos(q.y+q.x)));
		col *= 1.0-0.93*ink(abs(y+0.023+0.12*(z+0.46)),0.004)*ink(z,-0.32);
	} else if (marine_pattern == 9) {
		float line = y + 0.078 - 0.096 * z - 0.49 * z*z;
		float dot_d = length(vec2(fract((z+0.292)*16.0)-0.5,line*16.0));
		col += vec3(0.11,1.55,1.9)*ink(dot_d,0.18)*smoothstep(-0.31,-0.25,z);
	} else if (marine_pattern == 11 && z > -0.125) {
		vec2 shell = p.zy - vec2(0.076,0.033);
		float r = length(shell);
		float a = atan(shell.y,shell.x + 0.00001);
		float band = sin(15.0*a - 18.0*r + sin(6.0*a));
		col = mix(col,vec3(0.44,0.066,0.015), smoothstep(0.08,0.25,r)*ink(-band,-0.28)*smoothstep(-0.125,-0.07,z));
	} else if (marine_pattern == 12) {
		float m = sin(z*35.0 + sin(y*46.0)) + cos(y*32.0+sin(z*72.0));
		col *= 1.0 - smoothstep(0.2,1.36,m)*0.49;
	} else if (marine_pattern == 13 && z < -0.20) {
		float lines = sin(85.0*(y+0.22*sin(6.0*z)));
		col = mix(col,vec3(0.036,0.86,0.71),ink(lines,-0.61)*0.71);
	} else if (marine_pattern == 14 || marine_pattern == 15) {
		float gill = z - 0.25*y + y*y*2.8;
		float slits = ink(abs(sin((gill+0.27)*155.0)),0.32) * ink(abs(gill+0.23),0.048);
		col *= 1.0 - 0.75 * slits * ink(abs(y-0.006),0.04);
		if (marine_pattern == 14) {
			col = mix(col,vec3(0.07,0.85,1.0),ink(abs(sin(z*31.0-y*7.0)),0.27)*smoothstep(0.0,0.05,y));
		}
	} else if ((marine_pattern == 20 || marine_pattern == 21) && uv.y > 1.5) {
		float a = abs(fract(uv.y+0.5)-0.5);
		float t = uv.x + 0.061*cos(a*38.0);
		float bands = ink(abs(cos(t*6.283)),0.37);
		float ridges = ink(abs(sin(a*18.85)),0.19);
		vec3 pigment = marine_pattern == 21 ? vec3(0.013,0.103,0.067) : vec3(0.5,0.081,0.01);
		float plates = smoothstep(4.5,6.0,t);
		col = mix(col,pigment,bands*plates*0.74);
		col = mix(col,vec3(1,0.78,0.23),ridges*plates*0.57);
		float flecks = spots(vec2(uv.x*2.0+0.5,a*15.0),0.184);
		col = mix(col,pearl,flecks*smoothstep(2.0,4.0,t));
	} else if (marine_pattern == 19 && uv.y > 1.5) {
		vec2 q = vec2(z, y+0.04*sin(z*14.0))*vec2(22.0,26.0);
		float mottles = spots(q + 0.21*sin(q.yx*2.0),0.19);
		col = mix(col,vec3(0.09,0.38,0.44),0.66*mottles*smoothstep(0.18,0.53,uv.x));
	} else if ((marine_pattern == 17 || marine_pattern == 18) && uv.y > 1.5) {
		// Pearly flecks on the mantle only. Keep the eye sockets clean.
		float angle = abs(fract(uv.y+0.5)-0.5);
		vec2 q = vec2(angle*27.0,uv.x*9.5+0.36*sin(angle*36.0));
		float freckles = spots(q,0.16+0.05*cos(uv.x*39.0));
		float fade = smoothstep(0.16,0.41,uv.x)*(1.0-smoothstep(0.52,0.73,uv.x));
		col = mix(col, marine_pattern == 17 ? vec3(1.,0.75,0.42) : vec3(1.0,0.17,0.055),freckles*fade);
		if (marine_pattern == 18) {
			col += vec3(0.04,0.64,0.83)*spots(vec2(angle*21.0,uv.x*15.0),0.17)
				* smoothstep(0.18,0.25,angle)*ink(abs(uv.x-0.57),0.11);
		}
	} else if (marine_pattern == 16) {
		float h = abs(uv.y-0.5);
		float spots_mask = spots(vec2(z*16.0, h*8.0+0.28*sin(z*30.0)),0.164);
		col *= 1.0 - 0.53*spots_mask*smoothstep(-0.445,-0.35,z);
		col += vec3(0.16,0.16,0.23)*ink(abs(h-0.22),0.018);
		col *= 1.0 - 0.78*ink(abs(y-0.045),0.003)*ink(z,-0.5);
	} else if (marine_pattern == 22) {
		vec2 q = vec2(z,y)*vec2(19.0,27.0);
		float m = sin(q.x*1.7+sin(q.y*3.0)) + cos(q.y*1.32+sin(q.x*2.1));
		col *= 1.0-0.46*smoothstep(-0.07,1.0,m)*smoothstep(-0.5,-0.32,z);
		col += vec3(0.19,0.17,0.038)*spots(q+0.18*sin(q.yx*3.0),0.116);
		col *= 1.0-0.95*ink(length((p.zy-vec2(-0.288,0.046))*vec2(1.8,1.0)),0.014);
	} else if (marine_pattern == 25 && uv.y > 1.5) {
		float span = abs(p.x);
		if (uv.y < 2.5) {
			float mask = abs(z+0.267-0.96*span*span);
			float shoulder = ink(mask,0.128-0.27*span)*smoothstep(0.026,0.124,span);
			float blaze = ink(span,0.16-0.71*abs(z+0.11))*smoothstep(0.045,0.12,span);
			col = mix(col,vec3(0.69,0.87,0.92),max(blaze,shoulder)*0.92);
			col = mix(col,vec3(0.19,0.41,0.61),ink(mask,0.014)*smoothstep(0.45,0.64,span));
		} else {
			float gill = z-0.71*span*span;
			float slits = ink(abs(sin((gill+0.247)*84.0)),0.27)*ink(abs(gill+0.173),0.087);
			col = mix(col,dark,slits*smoothstep(0.03,0.061,span)*ink(span,0.169));
			col *= 1.0-0.73*spots(p.xz*17.0,0.21)*ink(length(vec2(p.x*0.66,z-0.065)),0.108);
		}
	} else if (marine_pattern == 24) {
		vec2 q = vec2(z,y)*vec2(13.0,14.0);
		float size = 0.117+0.046*sin(q.x*3.1+q.y*2.6);
		float flecks = spots(q+0.138*sin(q.yx*3.0),size);
		col = mix(col,pearl,flecks*smoothstep(-0.31,-0.08,z)*0.56);
		float gill = abs(z+0.14+1.39*y*y);
		col = mix(col,dark,ink(gill,0.007)*ink(abs(y-0.012),0.047));
		col = mix(col,dark,ink(abs(y+0.029),0.006)*ink(z,-0.384));
		col *= 1.0-0.35*smoothstep(0.274,0.315,z);
	} else if (marine_pattern == 23) {
		float band = sin((z+0.052)*32.0+0.37*cos(uv.y*6.283));
		float mask = smoothstep(-0.386,-0.333,z);
		col = mix(col,vec3(0.009,0.026,0.089),ink(band,0.21)*mask);
		col = mix(col,vec3(0.11,0.81,0.93),ink(abs(band+0.72),0.21)*mask);
		col = mix(col,vec3(1.0,0.59,0.083),ink(-band,-0.7));
		col = mix(col,dark,ink(z,-0.525));
	}
	if (marine_motion == 1 && z < -0.32 && marine_pattern != 4 && marine_pattern != 8 && marine_pattern != 10 && marine_pattern != 15 && marine_pattern != 19) {
		float lip = y + 0.009 - 0.025 * smoothstep(0.0,0.11,abs(p.x));
		float mouth = ink(abs(lip),0.004) * (1.0 - smoothstep(0.028,0.105,uv.x));
		col = mix(col, dark, mouth*0.78);
	}
	return col;
}
