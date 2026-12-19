extends Resource

@export var rock_seed := 101
@export var rock_scale := 0.55
@export var rock_height_mul := 1.0
@export var rock_yaw := 0.0
@export var rock_depth := 1.0
@export var rock_sink := .30
@export var rock_bank := .75
@export var rock_form := 2
@export var rock_variation := .38
const ROCK_NAMES := ["薄片石","右景副石","主峰石","左景伴石","右景伴石"]
const ROCK_IDS := ["Rock_Center_Slate","Rock_Fukuishi_Right","Rock_Oyaishi_Main","Rock_Soeishi_Left","Rock_Soeishi_Right"]
static var source_rocks := {}
@export var plant_index := 0
@export var plant_scale := .85
@export var plant_yaw := 0.
@export var wood_offsets := {}
@export var wood_moss_enabled := true
@export var wood_seed := 202
@export var wood_height := 0.88
@export var wood_spread := 0.56
@export var wood_branches := 4
@export var wood_yaw := 0.0
@export var wood_points := PackedVector3Array([Vector3(0,.045,0),Vector3(.24,.13,.04),Vector3(.52,.33,0),Vector3(.86,.36,-.09),Vector3(1.09,.49,-.12)])
@export var wood_marks := PackedInt32Array([1,2])
@export var wood_radius := .075
@export var wood_patch := .105
@export var wood_forks := {1:Vector3(-.26,.25,.09), 3:Vector3(.09,.23,.13)}
# (control point, 0 main / 1 fork) -> radius, height, inclination, azimuth.
@export var wood_caps := {}

func fork_path(i: int) -> PackedVector3Array:
	var p := wood_points[i]
	var end: Vector3 = p+wood_forks[i]
	return PackedVector3Array([p,p.lerp(end,.49)+Vector3.UP*.032,end])

func parameters(tool: int) -> Dictionary:
	var values := {}
	for prop in get_property_list():
		if prop.usage & PROPERTY_USAGE_STORAGE and String(prop.name).begins_with(["","rock_","wood_","plant_"][tool]):
			values[String(prop.name)]=get(prop.name)
	return values.duplicate(true)

func generate(tool: int) -> ArrayMesh:
	if tool == 2:
		var radii := PackedFloat32Array()
		var pads := []
		for i in range(wood_points.size()):
			radii.append(wood_radius*lerpf(1.,.135,float(i)/(wood_points.size()-1)))
			if wood_moss_enabled and wood_marks.has(i):
				pads.append([wood_points[i],wood_patch,i])
		var data := {"limbs":[[wood_points,radii]],"seed":wood_seed,"pads":pads,"drawn":true,"manual":true}
		data.caps=[]
		for key in wood_caps:
			var anchor := fork_path(key.x)[2] if key.y else wood_points[key.x]
			data.caps.append([anchor,wood_caps[key]])
		for i in wood_forks:
			var w := radii[i]*.66
			data.limbs.append([fork_path(i),PackedFloat32Array([w,w*.56,w*.13])])
		var mesh := preload("res://scripts/moss_tree.gd").new().build(data,true)
		return mesh
	return _build_rock_mesh(rock_seed) if rock_form<0 else _slate()

# Deform the same closed, bevelled stone meshes used in the display tank.
# Preserve every shared vertex across colour seams and keep the foot level.
func _slate() -> ArrayMesh:
	if source_rocks.is_empty():
		var pack := preload("res://assets/models/aquascape_rocks.glb").instantiate()
		for id in ROCK_IDS:
			source_rocks[id]=(pack.find_child(id,true,false) as MeshInstance3D).mesh
		pack.free()
	var source: Mesh=source_rocks[ROCK_IDS[rock_form]]
	var arrays := source.surface_get_arrays(0)
	var points: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray=arrays[Mesh.ARRAY_COLOR]
	var order := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX]!=null: order=arrays[Mesh.ARRAY_INDEX]
	if order.is_empty(): order=PackedInt32Array(range(points.size()))
	var rng := RandomNumberGenerator.new()
	rng.seed=rock_seed
	var shear := rng.randf_range(-.46,.46)*rock_variation
	var tilt := rng.randf_range(-.52,.52)*rock_variation
	var phase := rng.randf()*TAU
	var skew := rng.randf_range(-.36,.36)*rock_variation
	var bounds := source.get_aabb().size
	for i in range(points.size()):
		var p := points[i]
		var u := p/bounds
		var wave := sin(5.*u.x+phase+2.*u.z)*.13+cos(6.*u.z-phase+2.*u.y)*.085
		points[i]=Vector3(p.x+shear*p.y,p.y*rock_height_mul*(1.+tilt*u.x+wave*rock_variation),p.z*rock_depth+skew*p.y)*(rock_scale/.55)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	for i in range(0,order.size(),3):
		var a := points[order[i]]
		var normal := (points[order[i+2]]-a).cross(points[order[i+1]]-a).normalized()
		for j in range(i,i+3):
			v.append(points[order[j]])
			n.append(normal)
			c.append(colors[order[j]])
	var output := []
	output.resize(Mesh.ARRAY_MAX)
	output[Mesh.ARRAY_VERTEX]=v
	output[Mesh.ARRAY_NORMAL]=n
	output[Mesh.ARRAY_COLOR]=c
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,output)
	return mesh

func yaw(tool: int) -> float:
	if tool==3: return plant_yaw
	return rock_yaw if tool == 1 else wood_yaw

func seed_for(tool: int) -> int:
	if tool==3: return plant_index+1
	return rock_seed if tool == 1 else wood_seed

static func _push_tri_outward(verts: PackedVector3Array, norms: PackedVector3Array, cols: PackedColorArray, a: Vector3, b: Vector3, c: Vector3, col: Color, center: Vector3) -> void:
	var n := (c - a).cross(b - a)
	var mid := (a + b + c) / 3.0
	if n.dot(mid - center) < 0.0:
		var tmp := b; b = c; c = tmp
		n = -n
	n = n.normalized() if n.length_squared() > 1e-10 else Vector3.UP
	verts.append(a); verts.append(b); verts.append(c)
	norms.append(n); norms.append(n); norms.append(n)
	cols.append(col); cols.append(col); cols.append(col)

# --------------------- SOLID OUTWARD-WOUND PROCEDURAL ROCK -------------------
func _build_rock_mesh(seed_val: int) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = seed_val
	var verts := PackedVector3Array(); var norms := PackedVector3Array(); var cols := PackedColorArray()
	var lat := 7; var lon := 12
	var p1 := r.randf_range(0.0, TAU); var p2 := r.randf_range(0.0, TAU)
	var sx := r.randf_range(0.85, 1.25) * rock_scale
	var sz := r.randf_range(0.75, 1.15) * rock_scale * rock_depth
	var sy := r.randf_range(0.60, 1.15) * rock_scale * rock_height_mul
	var center := Vector3(0.0, sy * 0.42, 0.0)

	var ring_pts := func(theta: float) -> Array[Vector3]:
		var arr: Array[Vector3] = []
		var st_t := sin(theta); var ct_t := cos(theta)
		for j in range(lon):
			var phi := (float(j) / float(lon)) * TAU
			var dir := Vector3(st_t * cos(phi), ct_t, st_t * sin(phi))
			var f := 0.86 + 0.14 * sin(phi * 2.0 + p1) * st_t + 0.10 * cos(phi * 3.0 - p2) * st_t
			f += 0.07 * sin(theta * 3.0 + phi + p1)
			var y := (dir.y * 0.55 + 0.48) * sy * f
			arr.append(Vector3(dir.x * sx * f, maxf(0.0, y), dir.z * sz * f))
		return arr

	var top_p := Vector3(0.0, sy * 1.03, 0.0)
	var bot_p := Vector3(0.0, 0.0, 0.0)
	var rings: Array = []
	for i in range(1, lat):
		var t := (float(i) / float(lat)) * PI
		rings.append(ring_pts.call(t))

	# Closed top cap (strictly outward!)
	var r_top: Array[Vector3] = rings[0]
	for j in range(lon):
		var nj := (j + 1) % lon
		_push_tri_outward(verts, norms, cols, top_p, r_top[j], r_top[nj], Color(0.34, 0.54, 0.32), center)

	# Closed mid rings (strictly outward!)
	for i in range(rings.size() - 1):
		var r0: Array[Vector3] = rings[i]
		var r1: Array[Vector3] = rings[i + 1]
		for j in range(lon):
			var nj := (j + 1) % lon
			var a := r0[j]; var b := r0[nj]; var c := r1[nj]; var d := r1[j]
			var n_est := (c - a).cross(b - a)
			if n_est.dot(((a + b + c) / 3.0) - center) < 0.0: n_est = -n_est
			n_est = n_est.normalized()
			var col: Color
			if n_est.y > 0.72 and a.y > sy * 0.62: col = Color(0.33, 0.55, 0.32)
			elif n_est.y > 0.42: col = Color(0.60, 0.66, 0.70)
			elif n_est.x > 0.1: col = Color(0.42, 0.48, 0.53)
			else: col = Color(0.25, 0.29, 0.35)
			_push_tri_outward(verts, norms, cols, a, b, c, col, center)
			_push_tri_outward(verts, norms, cols, a, c, d, col, center)

	# Solid bottom closing cap (zero hollow bottom!)
	var r_bot: Array[Vector3] = rings[-1]
	for j in range(lon):
		var nj := (j + 1) % lon
		_push_tri_outward(verts, norms, cols, bot_p, r_bot[nj], r_bot[j], Color(0.22, 0.26, 0.31), center)

	var am := ArrayMesh.new()
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_NORMAL] = norms; arr[Mesh.ARRAY_COLOR] = cols
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am

# Seeds are only sampled on an explicit new layout. Rendering never resamples the path.
func seed_points() -> void:
	var r := RandomNumberGenerator.new()
	r.seed=wood_seed
	var count := maxi(5,wood_branches+2)
	var phase := r.randf()*TAU
	wood_points.clear()
	wood_forks.clear()
	wood_offsets.clear()
	wood_caps.clear()
	wood_marks.clear()
	wood_moss_enabled=true
	for i in range(count):
		var t := float(i)/(count-1)
		var rise := t+.09*sin(phase+t*TAU)*sin(t*PI)
		var x := wood_spread*(1.24*t+.11*sin(t*PI*2)*sin(phase))
		var z := wood_spread*.24*sin(t*4.+phase)*t
		wood_points.append(Vector3(x,.045+rise*wood_height*.63,z))
		if i>0 and i<=wood_branches:
			var dir := -1. if i%2 else 1.
			var sweep := wood_spread*r.randf_range(.28,.64)*dir
			wood_forks[i]=Vector3(sweep,wood_height*r.randf_range(.13,.4),wood_spread*r.randf_range(-.38,.38))
	wood_marks.append(1)
	wood_marks.append(count-2)

# Version 1 preset files stored only a seed and tip offsets. Recover their
# trunk and endpoints once, retaining the original file until explicitly saved.
func import_legacy_preset() -> void:
	var seed_val := wood_seed
	var skeleton := {"seed":seed_val, "limbs":[], "pads":[], "offsets":wood_offsets}
	# Generates an organic UPWARD-GROWING bonsai driftwood tree with secondary branches & moss pads!
	var r := RandomNumberGenerator.new()
	r.seed = seed_val
	# Keep the seeded branch layout from the original seven-sided moss pads.
	var add_branch := func(pts: Array[Vector3], radii: Array[float], _sides: int) -> void:
		skeleton.limbs.append([PackedVector3Array(pts),PackedFloat32Array(radii)])
	var add_moss := func(center: Vector3, rad: float, _height: float) -> void:
		if wood_moss_enabled: skeleton.pads.append([center,rad])
		for i in range(21): r.randf()

	# Curved upward-sweeping main trunk anchored cleanly at (0, 0, 0)!
	var lean_a := r.randf_range(0.0, TAU)
	var lean_v := Vector3(cos(lean_a), 0.0, sin(lean_a)) * (wood_spread * 0.52)
	var p0 := Vector3.ZERO
	var p1 := Vector3(0.0, wood_height * 0.34, 0.0) + lean_v * 0.38
	var p2 := Vector3(0.0, wood_height * 0.70, 0.0) + lean_v * 0.78
	var p3 := Vector3(0.0, wood_height, 0.0) + lean_v
	var trunk_pts: Array[Vector3] = [p0, p1, p2, p3]
	var trunk_r: Array[float] = [0.095, 0.068, 0.044, 0.022]
	add_branch.call(trunk_pts, trunk_r, 7)
	add_moss.call(p3 + Vector3(0, 0.02, 0), 0.18, 0.075)

	# Upward-reaching secondary bonsai branches fanned gracefully around the trunk!
	for bi in range(wood_branches):
		var ba := lean_a + (float(bi) / float(maxi(1, wood_branches))) * TAU + r.randf_range(-0.35, 0.35)
		var b_start := p1.lerp(p2, float(bi % 2) * 0.65 + 0.18)
		var b_len := wood_spread * r.randf_range(0.55, 0.95)
		var b_rise := wood_height * r.randf_range(0.28, 0.56)
		var out_d := Vector3(cos(ba), 0.0, sin(ba))
		var bp1 := b_start + out_d * (b_len * 0.48) + Vector3(0, b_rise * 0.62, 0)
		var bp2 := b_start + out_d * b_len + Vector3(0, b_rise, 0)
		var bpts: Array[Vector3] = [b_start, bp1, bp2]
		var br: Array[float] = [0.046, 0.030, 0.016]
		add_branch.call(bpts, br, 6)
		add_moss.call(bp2 + Vector3(0, 0.02, 0), r.randf_range(0.13, 0.20), r.randf_range(0.055, 0.080))

	var plan := preload("res://scripts/moss_tree.gd").new().skeleton(skeleton)
	wood_points=plan.limbs[0][0].duplicate()
	wood_forks.clear()
	wood_caps.clear()
	wood_marks=PackedInt32Array([3])
	wood_radius=.11
	wood_patch=.15
	# Multiple old branches could start at the same height. Assign each a
	# distinct nearby control point so it remains independently editable.
	var branch_index := 2
	for i in range(1,plan.tips.size()):
		var start: Vector3=plan.limbs[branch_index][0][0]
		branch_index+=2 if i%2==0 else 1
		var nearest := 1
		var best := INF
		for k in range(1,wood_points.size()-1):
			if wood_forks.has(k): continue
			var dist := start.distance_to(wood_points[k])
			if dist<best:
				nearest=k
				best=dist
		if best==INF:
			nearest=1
			for k in range(1,wood_points.size()):
				if wood_points[k].distance_to(wood_points[k-1])>wood_points[nearest].distance_to(wood_points[nearest-1]): nearest=k
			wood_points.insert(nearest,wood_points[nearest].lerp(wood_points[nearest-1],.5))
			var shifted := {}
			for k in wood_forks: shifted[k+int(k>=nearest)]=wood_forks[k]
			wood_forks=shifted
			if nearest<=wood_marks[0]: wood_marks[0]+=1
		wood_forks[nearest]=plan.tips[i]-wood_points[nearest]
	wood_offsets.clear()
