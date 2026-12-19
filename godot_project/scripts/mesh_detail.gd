extends RefCounted

# Keep the base triangle soup for placement and contact queries. Split edges in
# tangent space, sharing curvature across duplicated vertices at colour seams.
static func refine(source: Mesh, kind: String) -> ArrayMesh:
	if kind == "wood" and source.has_meta("bonsai"):
		return preload("res://scripts/moss_tree.gd").new().build(source.get_meta("bonsai"))
	var fine := _split(source,kind)
	if kind in ["fish","wood","plant"]:
		fine = _split(fine,kind)
	return fine

static func _split(source: Mesh, kind: String) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in range(source.get_surface_count()):
		var data := source.surface_get_arrays(s)
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = data[Mesh.ARRAY_COLOR]
		var ids := PackedInt32Array()
		if data[Mesh.ARRAY_INDEX] != null:
			ids = data[Mesh.ARRAY_INDEX]
		if ids.is_empty():
			ids = PackedInt32Array(range(points.size()))
		var sums := {}
		var tones := {}
		var counts := {}
		for i in range(0,ids.size(),3):
			var a := points[ids[i]]
			var normal := (points[ids[i+2]]-a).cross(points[ids[i+1]]-a).normalized()
			for j in range(i,i+3):
				var p := points[ids[j]]
				sums[p] = sums.get(p,Vector3.ZERO)+normal
				tones[p] = tones.get(p,Color(0,0,0,0))+colors[ids[j]]
				counts[p] = counts.get(p,0)+1
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var c := PackedColorArray()
		var uv := PackedVector2Array()
		var curvature := .72 if kind == "fish" else .46
		# Keep every stone edge on the original plane, including the seating surface.
		if kind in ["hardware","stone"]: curvature = 0.
		var softness := .09 if kind == "fish" else .86
		if kind == "stone": softness = .18
		if kind == "hardware": softness = .0
		for i in range(0,ids.size(),3):
			var start := v.size()
			var face := (points[ids[i+2]]-points[ids[i]]).cross(points[ids[i+1]]-points[ids[i]]).normalized()
			if face.is_zero_approx(): continue
			for j in range(3):
				var k := ids[i+j]
				var p := points[k]
				var sn: Vector3 = sums[p].normalized()
				if sn.is_zero_approx(): sn = face
				v.append(p)
				n.append(sn)
				c.append(colors[k].lerp(tones[p]/float(counts[p]),softness))
			for j in range(3):
				var a := start+j
				var b := start+(j+1)%3
				var edge := v[b]-v[a]
				var offset := (n[b]*edge.dot(n[b])-n[a]*edge.dot(n[a]))*.125*curvature
				var p := (v[a]+v[b])*.5 + offset
				v.append(p)
				n.append((n[a]+n[b]).normalized())
				c.append(c[a].lerp(c[b],.5))
			for j in range(start,start+6):
				n[j] = n[j].lerp(face,.43 if kind == "hardware" else .06).normalized()
		var index := PackedInt32Array()
		for base in range(0,v.size(),6):
			for j in [0,3,5, 3,1,4, 5,4,2, 3,4,5]:
				index.append(base+j)
		for p in v:
			uv.append(Vector2(.48+p.z,.5+p.y*2.) if kind=="fish" else Vector2(p.x+p.z,p.y)*3.)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_COLOR] = c
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = index
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		out.surface_set_material(s,source.surface_get_material(s))
	return out
