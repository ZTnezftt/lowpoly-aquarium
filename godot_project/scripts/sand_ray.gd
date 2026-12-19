extends MeshInstance3D

# A single deformable mesh, local +Z toward the snout. UV2.x selects tissue.
var ray_material := ShaderMaterial.new()
var vertices := PackedVector3Array()
var indices := PackedInt32Array()
var tags := PackedVector2Array()
var _detailed := true
var _meshes: Dictionary[bool, ArrayMesh] = {}

func _patch(kind: int, rows: int, cols: int, point: Callable) -> void:
	var start := vertices.size()
	for i in range(rows+1):
		for j in range(cols+1):
			var u := float(i)/rows
			var v := float(j)/cols
			vertices.append(point.call(u,v))
			tags.append(Vector2(kind,u))
			if i*j > 0:
				var k := start+i*(cols+1)+j
				indices.append_array(PackedInt32Array([k-cols-2,k-cols-1,k,k-cols-2,k,k-1]))

func _ellipsoid(kind: int, center: Vector3, radii: Vector3) -> void:
	_patch(kind,10 if _detailed else 4,20 if _detailed else 8,func(u: float,v: float):
		var a := PI*(u-0.5)
		return center + radii*Vector3(cos(a)*cos(TAU*v),sin(a),cos(a)*sin(TAU*v))
	)

func _ready() -> void:
	ray_material.shader = preload("res://shaders/sand_ray.gdshader")
	material_override = ray_material
	extra_cull_margin = 0.5
	set_detailed(_detailed)

func set_detailed(value: bool) -> void:
	_detailed = value
	if ray_material.shader == null:
		return
	if not _meshes.has(value):
		_meshes[value] = _build_mesh()
	mesh = _meshes[value]
	# Keep the live material so the bed, digging pose and swim phase survive.
	ray_material.set_shader_parameter("detailed", value)

func _build_mesh() -> ArrayMesh:
	for side in [-1.0,1.0]:
		_patch(0,30 if _detailed else 6,88 if _detailed else 20,func(r: float, v: float):
			var a := v*TAU
			var z := r*cos(a)*0.176
			var x := r*sin(a)*0.214*(1.0-0.20*absf(cos(a)))
			var dome := 0.008 + 0.058*exp(-x*x*122.0 - (z-0.042)*(z-0.042)*34.0)
			var y := (dome if side>0 else -0.007)*sqrt(maxf(0.0,1.0-r*r))
			return Vector3(x,y,z)
		)
	_patch(1,55 if _detailed else 16,12 if _detailed else 5,func(u: float,v: float):
		var r := 0.002+0.022*pow(1.0-u,2.8)
		return Vector3(r*cos(TAU*v),0.011+r*sin(TAU*v),-0.115-0.45*u)
	)
	for sign_x in [-1,1]:
		var p := Vector3(0.038*sign_x,0.052,0.081)
		_ellipsoid(2,p,Vector3(0.021,0.023,0.032))
		_ellipsoid(3,p+Vector3(0.005*sign_x,0.012,0.009),Vector3(0.015,0.013,0.016))
		_ellipsoid(4,p+Vector3(0.007*sign_x,0.018,0.014),Vector3(0.012,0.009,0.012))
		_ellipsoid(5,p+Vector3(0.003*sign_x,0.026,0.018),Vector3(0.003,0.003,0.003))
		_ellipsoid(4,Vector3(0.042*sign_x,0.055,0.043),Vector3(0.008,0.004,0.013))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV2] = tags
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	vertices.clear()
	indices.clear()
	tags.clear()
	return result
