extends RefCounted

# Each stone contributes a reversible deformation, separate from the brush heights.
const Heightfield = preload("res://scripts/sand_heightfield.gd")
const SAMPLES := 96
const BASE := 0.023
var node: MeshInstance3D
var depth := 0.30
var bank := 0.75
var progress := 1.0
var y_offset := 0.0
var radii := PackedFloat32Array()
var height: float
var radius := 0.0
var center: Vector2
var seat_y := 0.0
var ground_y := 0.0

func _init(mesh: ArrayMesh, yaw: float, scale_vec: Vector3 = Vector3.ONE) -> void:
	rebuild_profile(mesh, yaw, scale_vec)

func rebuild_profile(mesh: ArrayMesh, yaw: float, scale_vec: Vector3 = Vector3.ONE) -> void:
	radii.clear()
	radius = 0.0
	height = mesh.get_aabb().size.y * absf(scale_vec.y)
	# Slice the actual rotated & scaled triangles through the lower third of the stone.
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cut := height * 0.34
	var segments := PackedVector2Array()
	var rotation := Basis(Vector3.UP, yaw)
	for i in range(0, vertices.size(), 3):
		for j in range(3):
			var a := vertices[i+j] * scale_vec
			var b := vertices[i+(j+1)%3] * scale_vec
			if (a.y < cut) != (b.y < cut):
				var point := rotation * a.lerp(b, (cut-a.y)/(b.y-a.y))
				segments.append(Vector2(point.x, point.z))
	for k in range(SAMPLES):
		var ray := Vector2.from_angle(TAU*k/SAMPLES) * 5.0
		var reach := 0.0
		for j in range(0, segments.size(), 2):
			var hit = Geometry2D.segment_intersects_segment(Vector2.ZERO, ray, segments[j], segments[j+1])
			if hit != null:
				reach = maxf(reach, hit.length())
		radii.append(reach)
		radius = maxf(radius, reach)
	# Round sharp corners slightly so grains settle around the facets.
	var raw := radii.duplicate()
	for k in range(SAMPLES):
		radii[k] = (raw[k-1] + raw[k]*2.0 + raw[(k+1)%SAMPLES])*0.25

func seat(field: Heightfield, point: Vector2) -> float:
	center = point
	ground_y = field.base_height_at(point.x, point.y)
	var levels := PackedFloat32Array()
	for i in range(0, SAMPLES, 8):
		var sample := point + Vector2.from_angle(TAU*i/SAMPLES) * radii[i]*0.72
		if absf(sample.x) <= field.sand_w*0.5 and absf(sample.y) <= field.sand_d*0.5:
			levels.append(field.base_height_at(sample.x, sample.y))
	# Favor the downhill side, ignoring isolated pits.
	levels.sort()
	var support := ground_y
	if not levels.is_empty():
		support = minf(ground_y, lerpf(ground_y, levels[levels.size() >> 2], 0.84 * smoothstep(0.0,0.18,depth)))
	seat_y = maxf(BASE, support - height*depth)
	return seat_y

func apply(field: Heightfield, base: PackedFloat32Array, out: PackedFloat32Array, ceiling: PackedFloat32Array, shade: PackedFloat32Array, w: int, d: int) -> void:
	var pos := node.position
	if absf(pos.x) > field.sand_w*0.5 or absf(pos.z) > field.sand_d*0.5:
		node.position.y = 0.0
		return
	seat(field, Vector2(pos.x,pos.z))
	node.position.y = lerpf(ground_y, seat_y, progress) + y_offset
	if progress <= 0.0 or y_offset > height * 0.45:
		return
	var dx: float = field.sand_w / w
	var dz: float = field.sand_d / d
	var cx := w*0.5 + pos.x/dx
	var cz := d*0.5 + pos.z/dz
	var reach := radius*1.6
	var ridge := minf(height*0.18, radius*0.17) * bank
	var contact := seat_y + minf(height*0.58, height*depth + ridge)
	for z in range(maxi(0,floori(cz-reach/dz)), mini(d,ceili(cz+reach/dz))+1):
		for x in range(maxi(0,floori(cx-reach/dx)), mini(w,ceili(cx+reach/dx))+1):
			var delta := Vector2((x-cx)*dx,(z-cz)*dz)
			var angle := delta.angle()
			var f := fposmod(angle/TAU,1.0)*SAMPLES
			var k := int(f)%SAMPLES
			var r := lerpf(radii[k],radii[(k+1)%SAMPLES],f-floorf(f))
			var distance := delta.length()/maxf(0.001,r)
			if distance >= 1.60:
				continue
			var i := z*(w+1)+x
			var variation := 1.0 + 0.08*sin(angle*3.0+pos.x*7.0) + 0.04*cos(angle*5.0)
			var influence := 1.0-smoothstep(0.78,1.50*variation,distance)
			# Ease down high spots beneath the stone, blend back into the hillside outside it.
			var cap := maxf(contact, seat_y + 0.36*height)
			var press := (1.0-smoothstep(0.68,1.55,distance))*progress
			if base[i] > cap:
				ceiling[i] = minf(ceiling[i],lerpf(base[i],cap,press))
			var target := minf(contact,base[i]+ridge*variation)
			target = maxf(target,seat_y+minf(height*depth,0.055))
			var lift := maxf(0.0,target-base[i])*influence*progress*minf(1.0, bank*3.0)
			# Overlapping banks take the highest contribution, never sum on remesh.
			out[i] = maxf(out[i],base[i]+lift)
			shade[i] = maxf(shade[i],influence*bank*progress)
