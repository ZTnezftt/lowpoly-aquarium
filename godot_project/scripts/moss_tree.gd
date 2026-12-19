extends RefCounted

var rng := RandomNumberGenerator.new()
var points := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uv := PackedVector2Array()
var faces := PackedInt32Array()
const UP := Vector3.UP

func vertex(p: Vector3, n: Vector3, color: Color, tex: Vector2) -> void:
	points.append(p)
	normals.append(n)
	colors.append(color)
	uv.append(tex)

func quad(a: int,b: int,c: int,d: int) -> void:
	faces.append_array(PackedInt32Array([a,c,b,a,d,c]))

func axis(a: float) -> Vector3:
	return Vector3(cos(a),0,sin(a))

# A transported cross section avoids abrupt twists at vertical bends.
func limb(path: PackedVector3Array, widths: PackedFloat32Array, sides: int, steps: int, phase: float) -> void:
	var start := points.size()
	var across := Vector3.RIGHT
	var length := 0.
	var last := path[0]
	# Transport the same frame through every bend even when skipping rings.
	for i in range((path.size()-1)*6+1):
		var k := mini(i/6,path.size()-2)
		var t := float(i-k*6)/6
		var a := path[k]
		var b := path[k+1]
		var prev := path[maxi(0,k-1)]
		var after := path[mini(k+2,path.size()-1)]
		var p := a.cubic_interpolate(b,prev,after,t)
		var tangent := (a.cubic_interpolate(b,prev,after,t+.005)-a.cubic_interpolate(b,prev,after,t-.005)).normalized()
		if tangent.is_zero_approx(): tangent = UP
		if absf(across.dot(tangent))>.98: across = Vector3.FORWARD if absf(tangent.z)<.9 else UP
		across = across.slide(tangent).normalized()
		var other := tangent.cross(across)
		var width := lerpf(widths[k],widths[k+1],t)
		length += p.distance_to(last)
		last = p
		if steps==3 and i%2: continue
		for j in range(sides+1):
			var u := float(j)/sides
			var angle := u*TAU
			var radial := across*cos(angle)+other*sin(angle)
			var twist := 5.*angle+phase+length*6.+.6*sin(13.*length)
			var flute := sin(twist)+.38*sin(2.*twist+1.)+.27*sin(angle*9.-length*7.)
			var color := Color(.066,.024,.011).lerp(Color(.285,.135,.055),clampf(.47+.27*flute+.15*radial.y,0.,1.))
			var n := (radial-.29*cos(twist)*tangent.cross(radial)).normalized()
			if steps>3:
				# Broad, water-worn planes. Keep the shared silhouette intact.
				var wash := .5+.23*radial.y+.12*cos(angle*2.+phase+length*3.)
				color = Color(.092,.045,.025).lerp(Color(.265,.149,.079),wash)
				n = radial
			vertex(p+radial*width*(1.+.115*flute),n,color,Vector2(u,length))
			if i and j:
				var q := points.size()-1
				quad(q-sides-2,q-sides-1,q,q-1)
	for j in range(1,sides-1):
		var end := points.size()-sides-1
		faces.append_array(PackedInt32Array([start,start+j,start+j+1,end,end+j+1,end+j]))

# Cover a short section of the upper bark, leaving the underside and tips bare.
func mat_patch(path: PackedVector3Array, widths: PackedFloat32Array, at: int, reach: float, low: bool) -> void:
	var rows := 11 if low else 22
	var cols := 8 if low else 16
	var start := points.size()
	var begin := maxi(0,at-1)
	var end := mini(path.size()-1,at+1)
	var left := minf(reach,path[at].distance_to(path[begin])*.75)
	var right := minf(reach,path[at].distance_to(path[end])*.75)
	var side := Vector3.FORWARD
	var phase := rng.randf()*TAU
	for i in range(rows+1):
		var sample_row := 22.*i/rows
		var dist := lerpf(-left,right,float(i)/rows)
		var k := clampi(at-1 if dist<0 else at,0,path.size()-2)
		var a := path[k]
		var b := path[k+1]
		var t := clampf((1. if dist<0 else 0.)+dist/maxf(.001,a.distance_to(b)),0.,1.)
		var before := path[maxi(0,k-1)]
		var after := path[mini(path.size()-1,k+2)]
		var center := a.cubic_interpolate(b,before,after,t)
		var tangent := (a.cubic_interpolate(b,before,after,t+.005)-a.cubic_interpolate(b,before,after,t-.005)).normalized()
		if i==0:
			side = tangent.cross(UP).normalized()
			if side.is_zero_approx(): side = Vector3.FORWARD
		side = side.slide(tangent).normalized()
		var up := side.cross(tangent)
		var radius := lerpf(widths[k],widths[k+1],t)
		var taper := pow(maxf(.0,sin(PI*i/rows)),.46)
		for j in range(cols+1):
			var f := 2.*j/cols-1.
			var angle := f*(.5+1.36*taper)+.23*sin(sample_row*.37+phase)
			var n := up*cos(angle)+side*sin(angle)
			var lump := .68+.22*cos(angle*5.+phase+sample_row*.4)+.12*sin(sample_row*1.3-angle*2.)
			var strength := taper*(1.-f*f)
			var p := center+n*(radius*(.73+.42*strength)+reach*.46*strength*lump)
			vertex(p,n,Color(.009,.051,.012).lerp(Color(.097,.32,.033),strength*lump),Vector2.ZERO)
			if i and j:
				var q := points.size()-1
				quad(q-cols-2,q-1,q,q-cols-1)
	if low: return
	for i in range(320):
		var q := start+rng.randi_range(0,rows-1)*(cols+1)+rng.randi_range(0,cols-1)
		var u := rng.randf()
		var v := rng.randf()
		var base := points[q].lerp(points[q+1],u).lerp(points[q+cols+1].lerp(points[q+cols+2],u),v)
		var n := normals[q]
		var span := axis(rng.randf()*TAU)*.0036
		var tip := base+(n*.78+UP*.22)*rng.randf_range(.003,.011)+span*.8
		var idx := points.size()
		vertex(base-span,n,colors[q],Vector2.ZERO)
		vertex(base+span,n,colors[q],Vector2.ZERO)
		vertex(tip,n,colors[q].lerp(Color(.21,.43,.065),rng.randf_range(.22,.62)),Vector2.ZERO)
		faces.append_array(PackedInt32Array([idx,idx+1,idx+2]))

func canopy(anchor: Vector3, shape: Vector4, low: bool) -> void:
	var frame := Basis(UP,deg_to_rad(shape.w))*Basis(Vector3.FORWARD,deg_to_rad(shape.z))
	var rows := 7 if low else 10
	var cols := 18 if low else 26
	var start := points.size()
	var phase := rng.randf()*TAU
	for i in range(rows+1):
		var t := float(i)/rows
		var a := PI*t
		for j in range(cols+1):
			var b := TAU*j/cols
			var wave := .066*sin(5*b+phase)+.042*sin(8*b+2*a)+.036*cos(3*b-a)
			var radius := sin(a)*(1.+wave)*shape.x
			var y := (.13+cos(a)*(.87 if t<.5 else .23)+wave*sin(a))*shape.y
			var pos := Vector3(radius*cos(b),y,radius*.86*sin(b))
			var n := (axis(b)*sin(a)*.52+UP*cos(a)).normalized()
			var c := Color(.012,.065,.018).lerp(Color(.17,.44,.052),clampf(1.-1.32*t+wave,0.,1.))
			vertex(anchor+frame*pos,frame*n,c,Vector2.ZERO)
			if i and j:
				var q := points.size()-1
				quad(q-cols-2,q-cols-1,q,q-1)
	if low: return
	for i in range(400):
		var q := start+rng.randi_range(1,6)*(cols+1)+rng.randi_range(0,cols-1)
		var u := rng.randf()
		var p := points[q].lerp(points[q+1],u).lerp(points[q+cols+1].lerp(points[q+cols+2],u),rng.randf())
		var n := normals[q]
		var side := axis(rng.randf()*TAU)*shape.x*.017
		var k := points.size()
		vertex(p-side,n,colors[q],Vector2.ZERO)
		vertex(p+side,n,colors[q],Vector2.ZERO)
		vertex(p+side+n*shape.x*rng.randf_range(.014,.047),n,colors[q].lerp(Color(.26,.48,.075),rng.randf()*.35),Vector2.ZERO)
		faces.append_array(PackedInt32Array([k,k+1,k+2]))

# Resolve all bends, forks and attachment sites once, before choosing tessellation.
func skeleton(data: Dictionary) -> Dictionary:
	var limbs := []
	var tips := PackedVector3Array()
	rng.seed = data.seed
	var trunk: PackedVector3Array = data.limbs[0][0]
	var drawn: bool = data.get("drawn",false)
	var patches := []
	var slant := Vector3(trunk[-1].x,0,trunk[-1].z).normalized()
	var preset := data.has("tank")
	var spine := PackedVector3Array()
	for i in range(data.limbs.size()):
		var path: PackedVector3Array = data.limbs[i][0].duplicate()
		if not drawn and not preset:
			for j in range(path.size()):
				var p := path[j]
				p += slant*p.y*.52
				p.y *= .56
				path[j] = p
		if i>0 and not drawn:
			# Join the curved trunk at the original branch height.
			for k in range(1,spine.size()):
				if spine[k].y >= path[0].y:
					var t := inverse_lerp(spine[k-1].y,spine[k].y,path[0].y)
					path[0] = spine[k-1].lerp(spine[k],t)
					break
		var widths: PackedFloat32Array = data.limbs[i][1]
		var curve := PackedVector3Array()
		var radii := PackedFloat32Array()
		var sway := axis(rng.randf()*TAU)
		for j in range(path.size()-1):
			var a := path[j]
			var b := path[j+1]
			curve.append(a)
			radii.append(widths[j]*(1.23 if i==0 and j==0 else .92))
			var offset := sway*(.17 if j%2==0 else -.17)*a.distance_to(b)
			if i>0: offset -= UP*.024
			curve.append((a+b)*.5+offset*(.15 if drawn else 1.))
			radii.append(lerpf(widths[j],widths[j+1],.58))
		curve.append(path[-1])
		if data.has("offsets"):
			var offset: Vector3=data.offsets.get(i,Vector3.ZERO)
			for j in range(1,curve.size()):
				curve[j]+=offset*smoothstep(.35,1.,float(j)/(curve.size()-1))
			tips.append(curve[-1])
		radii.append(widths[-1]*.59)
		if i==0: spine = curve
		if data.has("manual"):
			curve = path
			radii = widths
		limbs.append([curve,radii,16 if i==0 else 12,rng.randf()*TAU])
		if data.has("manual"):
			if i==0:
				for pad in data.pads: patches.append([curve,radii,pad[2],pad[1]])
		elif i==0 or i==1 or (preset and i==3):
			patches.append([curve,radii,mini(3,curve.size()-2),.17 if i==0 else .105])
		if not drawn and i%2==0:
			var end := curve[-1]
			var dir := (end-curve[-2]).normalized()
			limbs.append([PackedVector3Array([end-dir*.03,end+dir*.04,end+dir*.075+UP*.015]),PackedFloat32Array([radii[-1],radii[-1]*.68,.003]),8,rng.randf()*TAU])
	return {"limbs":limbs,"patches":[] if data.pads.is_empty() else patches,"caps":data.get("caps",[]),"seed":data.seed,"tips":tips}

func build(data: Dictionary, low := false) -> ArrayMesh:
	var plan := data if data.has("patches") else skeleton(data)
	for branch in plan.limbs:
		limb(branch[0],branch[1],branch[2]/2 if low else branch[2],3 if low else 6,branch[3])
	# Fine moss fibres must never change the next pad or crown's outline.
	for i in range(plan.patches.size()):
		rng.seed=plan.seed+101+i
		var patch: Array=plan.patches[i]
		mat_patch(patch[0],patch[1],patch[2],patch[3],low)
	for i in range(plan.caps.size()):
		rng.seed=plan.seed+701+i
		canopy(plan.caps[i][0],plan.caps[i][1],low)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.set_meta("bonsai",plan)
	return mesh

func tank_tree() -> ArrayMesh:
	var a := Vector3(-1.08,.1,-.26)
	var b := Vector3(-.76,.44,-.16)
	var c := Vector3(-.28,.72,-.04)
	var d := Vector3(.30,.84,.06)
	var limbs := [
		[[a,b,c,d],[.115,.078,.054,.028]],
		[[b,Vector3(-.50,.74,.20),Vector3(-.20,.93,.34)],[.058,.036,.019]],
		[[c,Vector3(-.12,.94,-.34),Vector3(.16,1.04,-.44)],[.048,.030,.018]],
		[[a.lerp(b,.36),Vector3(-1.26,.48,.08),Vector3(-1.34,.62,.22)],[.064,.040,.022]],
		[[c.lerp(d,.36),Vector3(.08,.92,.18),Vector3(.24,.98,.26)],[.030,.020,.012]],
		[[b.lerp(c,.42),Vector3(-.42,.72,-.34),Vector3(-.26,.79,-.48)],[.032,.021,.013]]]
	var pads := []
	for i in range(limbs.size()):
		limbs[i][0] = PackedVector3Array(limbs[i][0])
		limbs[i][1] = PackedFloat32Array(limbs[i][1])
		pads.append([limbs[i][0][-1]+UP*.012,[.215,.23,.215,.18,.15,.169][i]])
	return build({"limbs":limbs,"pads":pads,"seed":412,"tank":true},true)
