extends RefCounted

const Heightfield = preload("res://scripts/sand_heightfield.gd")
const Contact = preload("res://scripts/stone_contact.gd")
var contacts: Array[Contact] = []
var substrate_type := 0  # 0=细沙, 1=水草泥 (ADA), 2=矮珍珠草坪 (Carpet over ADA)
var mesh := ArrayMesh.new()
var _size := Vector2i.ZERO
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()

func _quad(a: int, b: int, c: int, d: int) -> void:
	_indices.append(a)
	_indices.append(b)
	_indices.append(c)
	_indices.append(a)
	_indices.append(c)
	_indices.append(d)

func _allocate(w: int, d: int) -> void:
	_size = Vector2i(w, d)
	var stride := w + 1
	var top := stride * (d + 1)
	var count := top + 4 * (w + d + 2) + 4
	_vertices.resize(count)
	_normals.resize(count)
	_colors.resize(count)
	_indices.clear()
	for z in range(d):
		for x in range(w):
			var i := z * stride + x
			_quad(i, i + 1, i + stride + 1, i + stride)
	# Duplicate only the perimeter so the four vertical walls retain sharp edges.
	var offset := top
	for length in [w, d, w, d]:
		for j in range(length):
			var i := offset + j * 2
			_quad(i, i + 2, i + 3, i + 1)
		offset += 2 * (length + 1)
	# Separate underside vertices preserve the hard crease at the foot of the sand.
	_quad(offset, offset + 1, offset + 2, offset + 3)
	for i in range(offset, count):
		_normals[i] = Vector3.DOWN
	for i in range(top, count):
		_colors[i] = Color(0.28, 0.22, 0.16)

func _wall(offset: int, start: int, step: int, length: int, normal: Vector3) -> int:
	var c_bot := Color(0.23, 0.16, 0.095)
	var c_top := Color(0.66, 0.54, 0.37)
	if substrate_type == 1:
		c_bot = Color(0.085, 0.065, 0.050)
		c_top = Color(0.185, 0.145, 0.110)
	elif substrate_type == 2:
		c_bot = Color(0.085, 0.065, 0.050)
		c_top = Color(0.205, 0.175, 0.115)
	for k in range(length + 1):
		var point := _vertices[start + k * step]
		_vertices[offset] = Vector3(point.x, 0, point.z)
		_vertices[offset + 1] = point
		_colors[offset] = c_bot
		_colors[offset + 1] = c_top
		_normals[offset] = normal
		_normals[offset + 1] = normal
		offset += 2
	return offset

func rebuild(field: Heightfield, detail: int = 2) -> void:
	var w := field.nx * detail
	var d := field.nz * detail
	if _size != Vector2i(w, d):
		_allocate(w, d)
	var raw := field.sampled(w, d)
	var heights := raw
	var shade := PackedFloat32Array()
	if not contacts.is_empty():
		heights = raw.duplicate()
		shade.resize(raw.size())
		var ceiling := PackedFloat32Array()
		ceiling.resize(raw.size())
		ceiling.fill(INF)
		for contact in contacts:
			contact.apply(field, raw, heights, ceiling, shade, w, d)
		for i in range(heights.size()):
			heights[i] = minf(heights[i],ceiling[i])
	var stride := w + 1
	var dx := field.sand_w / w
	var dz := field.sand_d / d
	for z in range(d + 1):
		var up := mini(z, 1) * stride
		var down := mini(d - z, 1) * stride
		var inv_z := float(stride) / ((up + down) * dz)
		for x in range(w + 1):
			var i := z * stride + x
			var left := mini(x, 1)
			var right := mini(w - x, 1)
			var sx := (heights[i + right] - heights[i - left]) / ((left + right) * dx)
			var sz := (heights[i + down] - heights[i - up]) * inv_z
			var h := heights[i]
			_vertices[i] = Vector3(x * dx - field.sand_w * 0.5, h, z * dz - field.sand_d * 0.5)
			_normals[i] = Vector3(-sx, 1.0, -sz).normalized()
			var h_t := clampf((h - 0.06) * 2.8, 0.0, 1.0)
			if substrate_type == 1:
				# ADA Amazonia dark earthy aquasoil
				_colors[i] = Color(0.145, 0.112, 0.085).lerp(Color(0.235, 0.188, 0.145), h_t)
				if not shade.is_empty() and shade[i] > 0.0:
					_colors[i] = _colors[i].lerp(Color(0.065, 0.048, 0.036), shade[i] * 0.65)
			elif substrate_type == 2:
				# Dwarf baby tears (矮珍珠) lush velvety carpet rooted in ADA aquasoil
				_colors[i] = Color(0.18, 0.39, 0.11).lerp(Color(0.35, 0.61, 0.16), h_t)
				if not shade.is_empty() and shade[i] > 0.0:
					_colors[i] = _colors[i].lerp(Color(0.11, 0.18, 0.07), shade[i] * 0.62)
			else:
				_colors[i] = Color(0.76, 0.66, 0.49).lerp(Color(0.90, 0.84, 0.68), h_t)
				if not shade.is_empty() and shade[i] > 0.0:
					_colors[i] = _colors[i].lerp(Color(0.32, 0.22, 0.13), shade[i]*0.62)
	var top := heights.size()
	var offset := _wall(top, 0, 1, w, Vector3.FORWARD)
	offset = _wall(offset, w, stride, d, Vector3.RIGHT)
	offset = _wall(offset, top - 1, -1, w, Vector3.BACK)
	offset = _wall(offset, d * stride, -stride, d, Vector3.LEFT)
	var x_half := field.sand_w * 0.5
	var z_half := field.sand_d * 0.5
	_vertices[offset] = Vector3(-x_half, 0, -z_half)
	_vertices[offset + 1] = Vector3(-x_half, 0, z_half)
	_vertices[offset + 2] = Vector3(x_half, 0, z_half)
	_vertices[offset + 3] = Vector3(x_half, 0, -z_half)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

# Intersect the same diagonal and triangles used for rendering and snapping.
func height_at(x: float, z: float) -> float:
	var corner := _vertices[0]
	var u := clampf((0.5 - x / (2.0 * corner.x)) * _size.x, 0.0, _size.x)
	var v := clampf((0.5 - z / (2.0 * corner.z)) * _size.y, 0.0, _size.y)
	var ix := mini(int(u), _size.x - 1)
	var iz := mini(int(v), _size.y - 1)
	var stride := _size.x + 1
	var i := iz * stride + ix
	u -= ix
	v -= iz
	var a := _vertices[i].y
	var c := _vertices[i + stride + 1].y
	if u >= v:
		return a * (1.0 - u) + _vertices[i + 1].y * (u - v) + c * v
	return a * (1.0 - v) + _vertices[i + stride].y * (v - u) + c * u
