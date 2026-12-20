extends RefCounted

# =============================================================================
# Biome Pack 2: Freshwater Ornamental Fish (淡水观赏鱼包)
#
# Coordinate convention (matches shaders/fish_swim.gdshader & scripts/fish_ai.gd):
#   - Local -Z : nose / snout (Godot FORWARD, aligned by node.look_at(pos + fwd, up))
#   - Local +Z : tail / caudal fin (Godot BACK, animated by fish_swim.gdshader)
#   - Local +Y : dorsal / top
#   - Local +X : right flank (symmetric across x = 0)
#   - Normalized length: ~1.0 unit (nose ~ -0.48, tail tip ~ +0.52), scaled by body_len.
#
# Surfaces per ArrayMesh:
#   0: Body ("DetailBody" / "Body")  - smooth lofted body (+ barbels on corydoras)
#   1: Fins ("DetailFin"  / "Fin")   - dorsal, caudal, anal, pectoral, pelvic (+ feelers)
#   2: Eyes ("DetailEye"  / "Eye")   - 3D glossy eyes with iris & pupil
# =============================================================================

const FISH_SHADER: Shader = preload("res://shaders/fish_swim.gdshader")

const ENTRIES: Array[Dictionary] = [
	{
		"id": "danio",
		"name": "斑马鱼",
		"body_len": 0.13,
		"speed": 0.38,
		"swim_freq": 9.4,
		"swim_amp": 0.090,
		"base_emit": 0.07,
		"traits": ["schooling", "surface_cruise", "tidal_explorer"],
	},
	{
		"id": "rummynose",
		"name": "红鼻剪刀",
		"body_len": 0.125,
		"speed": 0.36,
		"swim_freq": 9.0,
		"swim_amp": 0.088,
		"base_emit": 0.09,
		"traits": ["schooling", "current_surf", "tidal_explorer"],
	},
	{
		"id": "corydoras",
		"name": "熊猫鼠鱼",
		"body_len": 0.15,
		"speed": 0.22,
		"swim_freq": 7.4,
		"swim_amp": 0.068,
		"base_emit": 0.05,
		"traits": ["bottom_forage", "schooling"],
	},
	{
		"id": "gourami",
		"name": "珍珠马甲",
		"body_len": 0.19,
		"speed": 0.20,
		"swim_freq": 5.6,
		"swim_amp": 0.072,
		"base_emit": 0.10,
		"traits": ["hover_inspect", "surface_cruise"],
	},
	{
		"id": "german_ram",
		"name": "荷兰凤凰",
		"body_len": 0.13,
		"speed": 0.24,
		"swim_freq": 6.6,
		"swim_amp": 0.072,
		"base_emit": 0.11,
		"traits": ["hover_inspect", "bottom_forage", "tidal_explorer"],
	},
	{
		"id": "threadfin_rainbow",
		"name": "霓虹燕子",
		"body_len": 0.12,
		"speed": 0.34,
		"swim_freq": 8.6,
		"swim_amp": 0.084,
		"base_emit": 0.10,
		"traits": ["schooling", "current_surf", "tidal_explorer"],
	},
]

static var _mesh_cache: Dictionary = {}


static func get_entry(id: String) -> Dictionary:
	for entry: Dictionary in ENTRIES:
		if String(entry["id"]) == id:
			return entry
	return {}


static func build(id: String, detailed: bool = true) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "FreshwaterFish_%s" % id
	root.set_meta("fish_pack_id", id)
	root.set_meta("fish_pack_detailed", detailed)

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "FishMesh"
	mi.mesh = _get_mesh(id, detailed)
	mi.extra_cull_margin = 0.25
	root.add_child(mi)
	return root


static func set_detailed(node: Node3D, detailed: bool) -> void:
	if node == null or not node.has_meta("fish_pack_id"):
		return
	var id: String = String(node.get_meta("fish_pack_id"))
	var mi: MeshInstance3D = node.get_node_or_null("FishMesh") as MeshInstance3D
	if mi == null:
		for ch: Node in node.get_children():
			if ch is MeshInstance3D:
				mi = ch as MeshInstance3D
				break
	if mi == null:
		return
	mi.mesh = _get_mesh(id, detailed)
	node.set_meta("fish_pack_detailed", detailed)
	var sc: int = mi.mesh.get_surface_count()
	for s: int in range(sc):
		var ov: Material = mi.get_surface_override_material(s)
		if ov is ShaderMaterial:
			(ov as ShaderMaterial).set_shader_parameter("detailed", detailed)


static func _get_mesh(id: String, detailed: bool) -> ArrayMesh:
	var key: String = "%s_%d" % [id, 1 if detailed else 0]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh
	var built: ArrayMesh = _build_species_mesh(id, detailed)
	_mesh_cache[key] = built
	return built


# =============================================================================
# Internal Surface Builder
# =============================================================================

class _SurfBuf:
	var verts: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var uvs: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()

	func add_grid(rows: int, cols: int, eval_fn: Callable, flip_winding: bool = false) -> void:
		var start: int = verts.size()
		for i: int in range(rows + 1):
			var u: float = float(i) / float(rows)
			for j: int in range(cols + 1):
				var v: float = float(j) / float(cols)
				var sample: Array = eval_fn.call(u, v)
				verts.append(sample[0] as Vector3)
				colors.append(sample[1] as Color)
				uvs.append(sample[2] as Vector2)
		var stride: int = cols + 1
		for i: int in range(rows):
			for j: int in range(cols):
				var a: int = start + i * stride + j
				var b: int = a + 1
				var c: int = a + stride
				var d: int = c + 1
				if flip_winding:
					indices.append(a)
					indices.append(c)
					indices.append(d)
					indices.append(a)
					indices.append(d)
					indices.append(b)
				else:
					indices.append(a)
					indices.append(b)
					indices.append(d)
					indices.append(a)
					indices.append(d)
					indices.append(c)

	func add_fin_ribbon(
		span_segs: int,
		chord_segs: int,
		root_fn: Callable,
		tip_fn: Callable,
		color_fn: Callable,
		thickness: float = 0.004
	) -> void:
		# Builds a thin double-sided or gently cambered fin blade.
		# UV.x = 0 at root -> 1 at tip (drives fish_swim.gdshader tip flutter).
		# UV.y = 0 -> 1 along fin span (drives fish_swim.gdshader fin rays).
		var eval_fin: Callable = func(u: float, v: float) -> Array:
			var p0: Vector3 = root_fn.call(v) as Vector3
			var p1: Vector3 = tip_fn.call(v) as Vector3
			# Embed the base and round the free edge, keeping the tail fork open.
			var tail := p0.z > 0.27 and is_zero_approx(p0.x)
			var edge := absf(2.0 * v - 1.0)
			if tail:
				p1.z -= 0.038 * pow(edge, 8.0)
				p1.y *= 1.0 - 0.045 * pow(edge, 6.0)
			else:
				p0.y *= 0.76
				p0.x *= 0.82
				p1 = p1.lerp(p0, 0.24 * pow(edge, 4.0) + 0.16 * v * v)
			var p: Vector3 = p0.lerp(p1, u)
			p.z += 0.012 * sin(PI * v) * u * u
			if thickness > 0.0:
				p.x += sin(u * PI) * thickness * 0.15
			var col: Color = color_fn.call(u, v) as Color
			return [p, col.darkened(0.30 - 0.18 * u), Vector2(u, v)]
		add_grid(chord_segs, maxi(4, span_segs), eval_fin, false)

	func add_sculpted_fin(
		span_segs: int,
		chord_segs: int,
		root_fn: Callable,
		tip_fn: Callable,
		color_fn: Callable,
		camber: float = 0.004
	) -> void:
		# Exact-silhouette fin builder for tall crowns, flags, and flowing streamers.
		# Preserves UV.x (0 root -> 1 tip) & UV.y (0 -> 1 span) for fish_swim.gdshader.
		var eval_sculpt: Callable = func(u: float, v: float) -> Array:
			var p0: Vector3 = root_fn.call(v) as Vector3
			var p1: Vector3 = tip_fn.call(v) as Vector3
			var is_tail: bool = p0.z > 0.27 and is_zero_approx(p0.x)
			if not is_tail:
				p0 = Vector3(p0.x * 0.84, p0.y * 0.84, p0.z)
			var p: Vector3 = p0.lerp(p1, u)
			p.z += 0.010 * sin(PI * v) * u * u
			if camber != 0.0:
				p.x += sin(u * PI) * camber * 0.18
			var col: Color = color_fn.call(u, v) as Color
			return [p, col.darkened(0.22 - 0.16 * u), Vector2(u, v)]
		add_grid(maxi(2, chord_segs), maxi(3, span_segs), eval_sculpt, false)

	func add_tube(
		segs_len: int,
		segs_rad: int,
		path_fn: Callable,
		radius_fn: Callable,
		color_fn: Callable
	) -> void:
		var centers: Array[Vector3] = []
		var tangents: Array[Vector3] = []
		for i: int in range(segs_len + 1):
			var u: float = float(i) / float(segs_len)
			centers.append(path_fn.call(u) as Vector3)
		for i: int in range(segs_len + 1):
			var prev_i: int = maxi(0, i - 1)
			var next_i: int = mini(segs_len, i + 1)
			var t: Vector3 = (centers[next_i] - centers[prev_i]).normalized()
			if t.is_zero_approx():
				t = Vector3(0.0, 0.0, 1.0)
			tangents.append(t)

		var eval_tube: Callable = func(u: float, v: float) -> Array:
			var idx: int = clampi(int(round(u * float(segs_len))), 0, segs_len)
			var center: Vector3 = centers[idx]
			var t: Vector3 = tangents[idx]
			var ref_up: Vector3 = Vector3.UP if absf(t.y) < 0.92 else Vector3.RIGHT
			var right: Vector3 = ref_up.cross(t).normalized()
			var up: Vector3 = t.cross(right).normalized()
			var ang: float = v * TAU
			var rad: float = float(radius_fn.call(u))
			var pos: Vector3 = center + (right * cos(ang) + up * sin(ang)) * rad
			var col: Color = color_fn.call(u, v) as Color
			return [pos, col, Vector2(u, v)]
		add_grid(segs_len, segs_rad, eval_tube, false)

	func add_ellipsoid(
		center: Vector3,
		radii: Vector3,
		rows: int,
		cols: int,
		color_fn: Callable
	) -> void:
		var eval_sph: Callable = func(u: float, v: float) -> Array:
			var lat: float = PI * (0.5 - u)
			var lon: float = v * TAU
			var dir: Vector3 = Vector3(
				cos(lat) * sin(lon),
				sin(lat),
				cos(lat) * cos(lon)
			)
			var pos: Vector3 = center + Vector3(dir.x * radii.x, dir.y * radii.y, dir.z * radii.z)
			var col: Color = color_fn.call(dir) as Color
			return [pos, col, Vector2(dir.z, dir.y)]
		add_grid(rows, cols, eval_sph, false)

	func commit_to(mesh: ArrayMesh, mat: Material) -> void:
		if verts.is_empty() or indices.is_empty():
			return
		var normals: PackedVector3Array = PackedVector3Array()
		normals.resize(verts.size())
		for i: int in range(verts.size()):
			normals[i] = Vector3.ZERO
		for i: int in range(0, indices.size(), 3):
			var ia: int = indices[i]
			var ib: int = indices[i + 1]
			var ic: int = indices[i + 2]
			var va: Vector3 = verts[ia]
			var vb: Vector3 = verts[ib]
			var vc: Vector3 = verts[ic]
			var fn: Vector3 = (vc - va).cross(vb - va)
			normals[ia] += fn
			normals[ib] += fn
			normals[ic] += fn
		for i: int in range(normals.size()):
			var n: Vector3 = normals[i]
			normals[i] = n.normalized() if n.length_squared() > 1e-10 else Vector3.UP

		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		var surf_idx: int = mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(surf_idx, mat)


static func _make_surface_material(
	kind: String,
	detailed: bool,
	entry: Dictionary
) -> ShaderMaterial:
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = FISH_SHADER
	var prefix: String = "Detail" if detailed else ""
	sm.resource_name = "%s%s" % [prefix, kind]
	sm.set_shader_parameter("detailed", detailed)
	sm.set_shader_parameter("patterned", false)
	var markings := {
		"danio": 1,
		"rummynose": 2,
		"corydoras": 3,
		"gourami": 4,
		"german_ram": 5,
		"threadfin_rainbow": 6,
	}
	sm.set_shader_parameter("freshwater", markings.get(entry.get("id"), 0))
	sm.set_shader_parameter("fin", kind == "Fin")
	sm.set_shader_parameter("eye", kind == "Eye")
	sm.set_shader_parameter("swim_freq", float(entry.get("swim_freq", 7.2)))
	sm.set_shader_parameter("swim_amp", float(entry.get("swim_amp", 0.08)))
	var base_emit: float = float(entry.get("base_emit", 0.07))
	if kind == "Eye":
		sm.set_shader_parameter("emissive_boost", 0.0)
		sm.set_shader_parameter("roughness_val", 0.08)
	elif kind == "Fin":
		sm.set_shader_parameter("emissive_boost", base_emit + 0.10)
		sm.set_shader_parameter("roughness_val", 0.34)
	else:
		sm.set_shader_parameter("emissive_boost", base_emit)
		sm.set_shader_parameter("roughness_val", 0.42)
	return sm


static func _add_eye_pair(
	eye_buf: _SurfBuf,
	pos: Vector3,
	radii: Vector3,
	iris_col: Color,
	pupil_col: Color,
	detailed: bool
) -> void:
	var rows: int = 8 if detailed else 4
	var cols: int = 16 if detailed else 8
	for sx: float in [-1.0, 1.0]:
		var side_sign: float = sx
		var c: Vector3 = Vector3(pos.x * side_sign, pos.y, pos.z)
		eye_buf.add_ellipsoid(c, radii, rows, cols, func(dir: Vector3) -> Color:
			return iris_col if dir.x * side_sign > 0.0 else pupil_col
		)


static func _build_species_mesh(id: String, detailed: bool) -> ArrayMesh:
	var body_buf: _SurfBuf = _SurfBuf.new()
	var fin_buf: _SurfBuf = _SurfBuf.new()
	var eye_buf: _SurfBuf = _SurfBuf.new()

	match id:
		"danio":
			_build_danio(body_buf, fin_buf, eye_buf, detailed)
		"rummynose":
			_build_rummynose(body_buf, fin_buf, eye_buf, detailed)
		"corydoras":
			_build_corydoras(body_buf, fin_buf, eye_buf, detailed)
		"gourami":
			_build_gourami(body_buf, fin_buf, eye_buf, detailed)
		"german_ram":
			_build_german_ram(body_buf, fin_buf, eye_buf, detailed)
		"threadfin_rainbow":
			_build_threadfin_rainbow(body_buf, fin_buf, eye_buf, detailed)
		_:
			_build_danio(body_buf, fin_buf, eye_buf, detailed)

	var entry: Dictionary = get_entry(id)
	var mesh: ArrayMesh = ArrayMesh.new()
	body_buf.commit_to(mesh, _make_surface_material("Body", detailed, entry))
	fin_buf.commit_to(mesh, _make_surface_material("Fin", detailed, entry))
	eye_buf.commit_to(mesh, _make_surface_material("Eye", detailed, entry))
	return mesh


# =============================================================================
# 1. Zebra Danio (斑马鱼)
#    Sleek fusiform body, navy-blue & silver-gold horizontal stripes, forked tail
# =============================================================================

static func _build_danio(
	body_buf: _SurfBuf,
	fin_buf: _SurfBuf,
	eye_buf: _SurfBuf,
	detailed: bool
) -> void:
	var u_segs: int = 28 if detailed else 10
	var v_segs: int = 20 if detailed else 8

	var col_silver: Color = Color(0.88, 0.90, 0.84)
	var col_back: Color = Color(0.42, 0.46, 0.35)
	var col_belly: Color = Color(0.94, 0.94, 0.91)
	var col_head: Color = Color(0.68, 0.72, 0.64)

	# Sleek fusiform body: nose at z = -0.48, peduncle at z = +0.30
	body_buf.add_grid(u_segs, v_segs, func(u: float, v: float) -> Array:
		var z: float = lerpf(-0.48, 0.30, u)
		var env: float = sin(pow(clampf(u, 0.0, 1.0), 0.78) * PI)
		var peduncle: float = smoothstep(0.68, 1.0, u)
		var half_w: float = (0.084 * env + 0.015 * peduncle) * (1.0 - 0.12 * peduncle)
		var half_up: float = 0.114 * env + 0.032 * peduncle
		var half_dn: float = 0.106 * env + 0.028 * peduncle
		if u < 0.02:
			half_w *= u / 0.02
			half_up *= u / 0.02
			half_dn *= u / 0.02
		var cy: float = 0.012 * (1.0 - u) - 0.008 * sin(u * PI)
		var theta: float = v * TAU
		var ct: float = cos(theta)
		var st: float = sin(theta)
		var x: float = half_w * st
		var y: float = cy + (half_up if ct >= 0.0 else half_dn) * ct

		var col := col_belly.lerp(col_head, smoothstep(-0.25, 0.75, ct))
		col = col.lerp(col_silver, smoothstep(0.13, 0.28, u))
		col = col.lerp(col_back, smoothstep(0.58, 0.98, ct))
		return [Vector3(x, y, z), col, Vector2(u, 0.5 + 0.5 * ct)]
	)

	var f_span: int = 16 if detailed else 8
	var f_chord: int = 6 if detailed else 3

	# Forked caudal fin (z = +0.29 -> +0.52) with horizontal navy/silver stripe echo
	fin_buf.add_fin_ribbon(
		f_span, f_chord,
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			return Vector3(0.0, s * 0.036, 0.29),
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			var fork: float = 1.0 - 0.58 * exp(-s * s * 6.5)
			var z_tip: float = 0.29 + 0.23 * fork
			var y_tip: float = s * 0.145
			return Vector3(0.0, y_tip, z_tip),
		func(u: float, v: float) -> Color:
			var s: float = (v - 0.5) * 2.0
			var st: float = smoothstep(-0.2, 0.2, sin(s * 14.0))
			var base: Color = Color(0.18, 0.28, 0.52).lerp(Color(0.86, 0.89, 0.85), st)
			return base.lerp(Color(0.82, 0.88, 0.92), u * 0.45)
	)

	# Dorsal fin (slightly aft of center)
	fin_buf.add_fin_ribbon(
		8 if detailed else 4, 4 if detailed else 2,
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.02, 0.16, v)
			var y: float = lerpf(0.102, 0.068, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			var z: float = lerpf(0.05, 0.22, v)
			var arch: float = sin(v * PI)
			var y: float = lerpf(0.185, 0.125, v) + 0.025 * arch
			return Vector3(0.0, y, z),
		func(u: float, _v: float) -> Color:
			return Color(0.55, 0.62, 0.68).lerp(Color(0.88, 0.91, 0.88), u)
	)

	# Anal fin with subtle zebra striping
	fin_buf.add_fin_ribbon(
		8 if detailed else 4, 4 if detailed else 2,
		func(v: float) -> Vector3:
			var z: float = lerpf(0.03, 0.22, v)
			var y: float = lerpf(-0.092, -0.048, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			var z: float = lerpf(0.09, 0.25, v)
			var y: float = lerpf(-0.165, -0.095, v)
			return Vector3(0.0, y, z),
		func(u: float, _v: float) -> Color:
			var st: float = smoothstep(-0.2, 0.2, sin(u * 14.0))
			return Color(0.12, 0.23, 0.45).lerp(Color(0.88, 0.90, 0.86), st)
	)

	# Paired pectoral & pelvic fins
	for sx: float in [-1.0, 1.0]:
		var side: float = sx
		fin_buf.add_fin_ribbon(
			5 if detailed else 2, 3 if detailed else 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.068, lerpf(-0.025, -0.058, v), lerpf(-0.23, -0.19, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.165, lerpf(-0.045, -0.105, v), lerpf(-0.12, -0.06, v)),
			func(u: float, _v: float) -> Color:
				return Color(0.80, 0.85, 0.88).lerp(Color(0.92, 0.95, 0.96), u)
		)
		fin_buf.add_fin_ribbon(
			4 if detailed else 2, 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.028, -0.095, lerpf(-0.07, -0.01, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.065, -0.145, lerpf(0.00, 0.06, v)),
			func(u: float, _v: float) -> Color:
				return Color(0.82, 0.86, 0.88).lerp(Color(0.93, 0.95, 0.96), u)
		)

	_add_eye_pair(
		eye_buf,
		Vector3(0.055, 0.024, -0.355),
		Vector3(0.020, 0.026, 0.026),
		Color(0.90, 0.88, 0.68),
		Color(0.04, 0.05, 0.08),
		detailed
	)


# =============================================================================
# 2. Rummy-Nose Tetra (红鼻剪刀)
#    Glowing crimson nose/head, silvery body, black-and-white checkered tail
# =============================================================================

static func _build_rummynose(
	body_buf: _SurfBuf,
	fin_buf: _SurfBuf,
	eye_buf: _SurfBuf,
	detailed: bool
) -> void:
	var u_segs: int = 28 if detailed else 10
	var v_segs: int = 20 if detailed else 8

	var col_crimson: Color = Color(0.95, 0.10, 0.13)
	var col_crimson_deep: Color = Color(0.76, 0.06, 0.10)
	var col_silver: Color = Color(0.85, 0.90, 0.93)
	var col_back: Color = Color(0.66, 0.73, 0.68)
	var col_belly: Color = Color(0.93, 0.95, 0.96)
	var col_tail_bar: Color = Color(0.07, 0.08, 0.10)

	# Diamond-fusiform tetra body: nose at z = -0.48, peduncle at z = +0.29
	body_buf.add_grid(u_segs, v_segs, func(u: float, v: float) -> Array:
		var z: float = lerpf(-0.48, 0.29, u)
		var env: float = sin(pow(clampf(u, 0.0, 1.0), 0.72) * PI)
		var peduncle: float = smoothstep(0.68, 1.0, u)
		var half_w: float = (0.080 * env + 0.014 * peduncle) * (1.0 - 0.10 * peduncle)
		var half_up: float = 0.136 * env + 0.032 * peduncle
		var half_dn: float = 0.124 * env + 0.028 * peduncle
		if u < 0.02:
			half_w *= u / 0.02
			half_up *= u / 0.02
			half_dn *= u / 0.02
		var theta: float = v * TAU
		var ct: float = cos(theta)
		var st: float = sin(theta)
		var x: float = half_w * st
		var y: float = (half_up if ct >= 0.0 else half_dn) * ct

		var col: Color
		if u < 0.23:
			# Bright crimson-red nose & head
			var head_fade: float = smoothstep(0.16, 0.23, u)
			var red_tone: Color = col_crimson.lerp(col_crimson_deep, smoothstep(0.25, 0.95, ct))
			var body_tone: Color = col_belly.lerp(col_silver, smoothstep(-0.6, 0.3, ct))
			col = red_tone.lerp(body_tone, head_fade)
		else:
			if ct > 0.55:
				col = col_silver.lerp(col_back, smoothstep(0.55, 0.92, ct))
			elif ct < -0.55:
				col = col_silver.lerp(col_belly, smoothstep(-0.55, -0.92, ct))
			else:
				col = col_silver
			# Subtle iridescent lateral sheen + dark horizontal bar entering caudal peduncle
			if u > 0.78 and absf(ct) < 0.26:
				var bar_t: float = smoothstep(0.78, 0.88, u) * (1.0 - smoothstep(0.12, 0.26, absf(ct)))
				col = col.lerp(col_tail_bar, bar_t * 0.92)
		return [Vector3(x, y, z), col, Vector2(0.48 + z, 0.5 + y * 2.0)]
	)

	var f_span: int = 24 if detailed else 10
	var f_chord: int = 12 if detailed else 5

	# Iconic black-and-white checkered "scissor" forked caudal fin!
	fin_buf.add_fin_ribbon(
		f_span, f_chord,
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			return Vector3(0.0, s * 0.036, 0.28),
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			var fork: float = 1.0 - 0.66 * exp(-s * s * 7.2)
			var z_tip: float = 0.28 + 0.25 * fork
			var y_tip: float = s * 0.165
			return Vector3(0.0, y_tip, z_tip),
		func(u: float, v: float) -> Color:
			var s: float = (v - 0.5) * 2.0
			var abs_s: float = absf(s)
			var col_w: Color = Color(0.95, 0.97, 0.98)
			var col_k: Color = Color(0.05, 0.06, 0.08)
			# Center black stripe + upper & lower lobe black bars (checkered scissor look)
			var is_center_bar: bool = abs_s < 0.16
			var is_lobe_bar: bool = (abs_s > 0.44 and abs_s < 0.68) and (u > 0.18 and u < 0.86)
			var is_tip_check: bool = (abs_s > 0.78 and u > 0.45 and u < 0.75)
			if is_center_bar or is_lobe_bar or is_tip_check:
				return col_k
			return col_w
	)

	# Tall clear-silver tetra dorsal fin
	fin_buf.add_fin_ribbon(
		8 if detailed else 4, 4 if detailed else 2,
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.08, 0.08, v)
			var y: float = lerpf(0.132, 0.090, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.01, 0.14, v)
			var y: float = lerpf(0.245, 0.145, v)
			return Vector3(0.0, y, z),
		func(u: float, _v: float) -> Color:
			return Color(0.84, 0.89, 0.92).lerp(Color(0.96, 0.98, 0.99), u)
	)

	# Delicate anal fin
	fin_buf.add_fin_ribbon(
		8 if detailed else 4, 4 if detailed else 2,
		func(v: float) -> Vector3:
			var z: float = lerpf(0.04, 0.22, v)
			var y: float = lerpf(-0.104, -0.045, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			var z: float = lerpf(0.08, 0.24, v)
			var y: float = lerpf(-0.180, -0.088, v)
			return Vector3(0.0, y, z),
		func(u: float, _v: float) -> Color:
			return Color(0.84, 0.89, 0.92).lerp(Color(0.96, 0.98, 0.99), u)
	)

	# Paired pectoral & pelvic fins
	for sx: float in [-1.0, 1.0]:
		var side: float = sx
		fin_buf.add_fin_ribbon(
			5 if detailed else 2, 3 if detailed else 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.064, lerpf(-0.032, -0.068, v), lerpf(-0.22, -0.17, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.155, lerpf(-0.055, -0.115, v), lerpf(-0.11, -0.05, v)),
			func(u: float, _v: float) -> Color:
				return Color(0.86, 0.91, 0.94).lerp(Color(0.95, 0.97, 0.99), u)
		)
		fin_buf.add_fin_ribbon(
			4 if detailed else 2, 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.026, -0.112, lerpf(-0.06, 0.00, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.062, -0.162, lerpf(0.01, 0.07, v)),
			func(u: float, _v: float) -> Color:
				return Color(0.86, 0.91, 0.94).lerp(Color(0.95, 0.97, 0.99), u)
		)

	# Crimson-rimmed eyes
	_add_eye_pair(
		eye_buf,
		Vector3(0.057, 0.026, -0.355),
		Vector3(0.021, 0.028, 0.028),
		Color(0.92, 0.22, 0.20),
		Color(0.04, 0.05, 0.07),
		detailed
	)


# =============================================================================
# 3. Panda Corydoras (熊猫鼠鱼)
#    Flat belly, arched catfish back, cream body, panda black eye-band /
#    dorsal fin / peduncle spot, and 4 cute sensory barbels
# =============================================================================

static func _build_corydoras(
	body_buf: _SurfBuf,
	fin_buf: _SurfBuf,
	eye_buf: _SurfBuf,
	detailed: bool
) -> void:
	var u_segs: int = 28 if detailed else 10
	var v_segs: int = 22 if detailed else 8

	var col_cream: Color = Color(0.95, 0.88, 0.78)
	var col_belly: Color = Color(0.98, 0.94, 0.88)
	var col_cheek: Color = Color(0.94, 0.80, 0.70)
	var col_black: Color = Color(0.06, 0.06, 0.08)

	# Rounded bottom-dwelling catfish body: blunt downward snout at z = -0.46, peduncle at z = +0.30
	body_buf.add_grid(u_segs, v_segs, func(u: float, v: float) -> Array:
		var z: float = lerpf(-0.46, 0.30, u)
		# High arched back peaking forward-of-center (u ~ 0.34), tapering smoothly to tail
		var arch: float = sin(pow(clampf(u, 0.0, 1.0), 0.62) * PI)
		var peduncle: float = smoothstep(0.68, 1.0, u)
		var half_w: float = 0.142 * sin(pow(clampf(u, 0.0, 1.0), 0.68) * PI) + 0.020 * peduncle
		var half_up: float = 0.215 * arch + 0.036 * peduncle
		var half_dn: float = 0.085 * sin(pow(clampf(u, 0.0, 1.0), 0.70) * PI) + 0.026 * peduncle
		if u < 0.025:
			var tip: float = u / 0.025
			half_w *= tip
			half_up *= tip
			half_dn *= tip
		# Flat ventral resting plane + slight downward snout tilt
		var cy: float = -0.025 * (1.0 - u) - 0.028 * pow(maxf(0.0, 1.0 - u * 3.5), 2.0)

		var theta: float = v * TAU
		var ct: float = cos(theta)
		var st: float = sin(theta)
		var x: float = half_w * st
		var y: float
		if ct >= 0.0:
			y = cy + half_up * ct
		else:
			# Flatten the belly so it looks like a true bottom-dwelling corydoras
			var flat_ct: float = -pow(-ct, 0.58)
			y = cy + half_dn * flat_ct

		var col: Color = col_cream
		if ct < -0.55:
			col = col_cream.lerp(col_belly, smoothstep(-0.55, -0.90, ct))
		elif u > 0.14 and u < 0.36 and ct < 0.15 and ct > -0.55:
			col = col_cream.lerp(col_cheek, 0.45)

		# Panda marking 1: bold vertical black eye-mask band across the head
		var eye_band: float = 1.0 - smoothstep(0.055, 0.088, absf(u - 0.18))
		if eye_band > 0.01 and ct > -0.45:
			var band_v: float = eye_band * smoothstep(-0.45, -0.15, ct)
			col = col.lerp(col_black, band_v)

		# Panda marking 2: black dorsal saddle base
		var dorsal_base: float = (1.0 - smoothstep(0.06, 0.10, absf(u - 0.40))) * smoothstep(0.76, 0.90, ct)
		if dorsal_base > 0.01:
			col = col.lerp(col_black, dorsal_base)

		# Panda marking 3: iconic black tail-peduncle spot
		var tail_spot: float = 1.0 - smoothstep(0.07, 0.11, absf(u - 0.87))
		if tail_spot > 0.01 and ct > -0.55:
			var spot_v: float = tail_spot * smoothstep(-0.55, -0.20, ct)
			col = col.lerp(col_black, spot_v)

		return [Vector3(x, y, z), col, Vector2(0.48 + z, 0.5 + y * 2.0)]
	)

	# 4 cute sensory barbels on the snout underside!
	var b_len_segs: int = 8 if detailed else 3
	var b_rad_segs: int = 6 if detailed else 4
	for sx: float in [-1.0, 1.0]:
		var side: float = sx
		# Outer longer barbel
		body_buf.add_tube(
			b_len_segs, b_rad_segs,
			func(u: float) -> Vector3:
				return Vector3(
					side * (0.032 + 0.055 * u),
					-0.068 - 0.036 * u - 0.012 * sin(u * PI),
					-0.425 - 0.075 * u
				),
			func(u: float) -> float:
				return lerpf(0.011, 0.0025, u),
			func(u: float, _v: float) -> Color:
				return col_cheek.lerp(col_cream, u)
		)
		# Inner shorter barbel
		body_buf.add_tube(
			b_len_segs, b_rad_segs,
			func(u: float) -> Vector3:
				return Vector3(
					side * (0.015 + 0.025 * u),
					-0.074 - 0.040 * u,
					-0.435 - 0.055 * u
				),
			func(u: float) -> float:
				return lerpf(0.009, 0.002, u),
			func(u: float, _v: float) -> Color:
				return col_cheek.lerp(col_cream, u)
		)

	# Iconic solid jet-black tall triangular dorsal fin!
	fin_buf.add_fin_ribbon(
		10 if detailed else 4, 5 if detailed else 2,
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.20, -0.02, v)
			var y: float = lerpf(0.182, 0.140, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.14, 0.06, v)
			var y: float = lerpf(0.360, 0.195, v)
			return Vector3(0.0, y, z),
		func(_u: float, _v: float) -> Color:
			return col_black
	)

	# Cute tiny adipose fin behind dorsal
	fin_buf.add_fin_ribbon(
		4 if detailed else 2, 2,
		func(v: float) -> Vector3:
			return Vector3(0.0, lerpf(0.088, 0.058, v), lerpf(0.11, 0.21, v)),
		func(v: float) -> Vector3:
			return Vector3(0.0, lerpf(0.132, 0.088, v), lerpf(0.16, 0.24, v)),
		func(_u: float, _v: float) -> Color:
			return col_cream.darkened(0.12)
	)

	# Broad translucent cream forked caudal fin
	fin_buf.add_fin_ribbon(
		16 if detailed else 8, 6 if detailed else 3,
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			return Vector3(0.0, s * 0.042, 0.29),
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			var fork: float = 1.0 - 0.48 * exp(-s * s * 6.0)
			return Vector3(0.0, s * 0.165, 0.29 + 0.22 * fork),
		func(u: float, _v: float) -> Color:
			return Color(0.90, 0.85, 0.76).lerp(Color(0.96, 0.94, 0.89), u)
	)

	# Rounded anal fin
	fin_buf.add_fin_ribbon(
		6 if detailed else 3, 3 if detailed else 2,
		func(v: float) -> Vector3:
			return Vector3(0.0, lerpf(-0.072, -0.044, v), lerpf(0.09, 0.22, v)),
		func(v: float) -> Vector3:
			return Vector3(0.0, lerpf(-0.145, -0.092, v), lerpf(0.14, 0.25, v)),
		func(u: float, _v: float) -> Color:
			return Color(0.90, 0.85, 0.78).lerp(Color(0.96, 0.94, 0.90), u)
	)

	# Wide low-set paddle-like pectoral fins & rounded pelvic fins (for resting on sand)
	for sx: float in [-1.0, 1.0]:
		var side: float = sx
		fin_buf.add_fin_ribbon(
			6 if detailed else 3, 4 if detailed else 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.115, lerpf(-0.058, -0.082, v), lerpf(-0.23, -0.15, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.255, lerpf(-0.088, -0.105, v), lerpf(-0.14, -0.02, v)),
			func(u: float, _v: float) -> Color:
				return Color(0.91, 0.86, 0.78).lerp(Color(0.97, 0.94, 0.89), u)
		)
		fin_buf.add_fin_ribbon(
			4 if detailed else 2, 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.055, -0.092, lerpf(-0.06, 0.02, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.115, -0.128, lerpf(0.01, 0.08, v)),
			func(u: float, _v: float) -> Color:
				return Color(0.92, 0.87, 0.80).lerp(Color(0.97, 0.95, 0.91), u)
		)

	# Eyes set high in the black panda eye-band
	_add_eye_pair(
		eye_buf,
		Vector3(0.112, 0.064, -0.315),
		Vector3(0.024, 0.030, 0.030),
		Color(0.76, 0.62, 0.34),
		Color(0.03, 0.03, 0.05),
		detailed
	)


# =============================================================================
# 4. Pearl / Striped Gourami (珍珠马甲)
#    Tall oval compressed body, pearl spots and a dark lateral stripe,
#    flowing curtain anal fin, and two delicate trailing thread-like feelers
# =============================================================================

static func _build_gourami(
	body_buf: _SurfBuf,
	fin_buf: _SurfBuf,
	eye_buf: _SurfBuf,
	detailed: bool
) -> void:
	var u_segs: int = 30 if detailed else 12
	var v_segs: int = 24 if detailed else 10

	var col_blue: Color = Color(0.09, 0.40, 0.51)
	var col_orange: Color = Color(0.96, 0.42, 0.14)
	var col_pearl: Color = Color(0.76, 0.92, 0.96)
	var col_throat: Color = Color(0.94, 0.24, 0.055)
	var col_back: Color = Color(0.055, 0.16, 0.19)

	# Tall laterally-compressed oval body: nose at z = -0.48, peduncle at z = +0.31
	body_buf.add_grid(u_segs, v_segs, func(u: float, v: float) -> Array:
		var z: float = lerpf(-0.48, 0.31, u)
		var env: float = sin(pow(clampf(u, 0.0, 1.0), 0.78) * PI)
		var peduncle: float = smoothstep(0.72, 1.0, u)
		var half_w: float = 0.088 * env + 0.015 * peduncle
		var half_up: float = 0.232 * pow(maxf(env, 0.0), 0.85) + 0.048 * peduncle
		var half_dn: float = 0.242 * pow(maxf(env, 0.0), 0.85) + 0.048 * peduncle
		if u < 0.02:
			var tip: float = u / 0.02
			half_w *= tip
			half_up *= tip
			half_dn *= tip
		var cy: float = 0.010 * (1.0 - u)
		var theta: float = v * TAU
		var ct: float = cos(theta)
		var st: float = sin(theta)
		var x: float = half_w * st
		var y: float = cy + (half_up if ct >= 0.0 else half_dn) * ct

		# Copper throat fading into a teal mantle.
		var col := col_blue.lerp(col_back, smoothstep(0.1, 0.97, ct))
		col = col.lerp(col_throat, (1.0 - smoothstep(0.25, 0.83, u)) * (1.0 - smoothstep(-0.65, 0.05, ct)))
		return [Vector3(x, y, z), col, Vector2(0.48 + z, 0.5 + y * 1.4)]
	)

	var f_span: int = 18 if detailed else 10
	var f_chord: int = 6 if detailed else 3

	# Flowing swept-back dorsal fin (iridescent blue with tangerine-orange margin)
	fin_buf.add_fin_ribbon(
		f_span, f_chord,
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.08, 0.25, v)
			var y: float = lerpf(0.222, 0.080, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			var z: float = lerpf(0.04, 0.40, v)
			var plume: float = sin(pow(v, 0.8) * PI)
			var y: float = lerpf(0.320, 0.215, v) + 0.055 * plume
			return Vector3(0.0, y, z),
		func(u: float, v: float) -> Color:
			var base: Color = col_blue.lerp(col_orange, smoothstep(0.55, 0.95, u))
			if sin(v * 22.0 + u * 8.0) > 0.65:
				base = base.lerp(col_pearl, 0.45)
			return base
	)

	# Grand curtain-like anal fin sweeping along the entire lower keel
	fin_buf.add_fin_ribbon(
		f_span, f_chord,
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.14, 0.28, v)
			var y: float = lerpf(-0.212, -0.065, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.06, 0.39, v)
			var y: float = lerpf(-0.305, -0.230, v) - 0.030 * sin(v * PI)
			return Vector3(0.0, y, z),
		func(u: float, v: float) -> Color:
			var base: Color = col_blue.lerp(col_orange, smoothstep(0.45, 0.92, u))
			if sin(v * 28.0 - u * 6.0) > 0.60:
				base = base.lerp(col_pearl, 0.40)
			return base
	)

	# Softly notched / rounded iridescent caudal fin
	fin_buf.add_fin_ribbon(
		f_span, f_chord,
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			return Vector3(0.0, s * 0.055, 0.30),
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			var notch: float = 1.0 - 0.06 * exp(-s * s * 6.0)
			return Vector3(0.0, s * 0.175, 0.30 + 0.22 * notch - 0.043 * s * s),
		func(u: float, v: float) -> Color:
			var base: Color = col_blue.lerp(col_orange, 0.35 + 0.45 * u)
			if sin(v * 24.0) * sin(u * 16.0) > 0.45:
				base = base.lerp(col_pearl, 0.48)
			return base
	)

	# Two delicate trailing thread-like pelvic feelers! (on fin_buf so they wave gracefully)
	var feeler_segs: int = 16 if detailed else 6
	var feeler_rad_segs: int = 6 if detailed else 4
	for sx: float in [-1.0, 1.0]:
		var side: float = sx
		fin_buf.add_tube(
			feeler_segs, feeler_rad_segs,
			func(u: float) -> Vector3:
				var z: float = lerpf(-0.20, 0.38, u)
				var y: float = -0.195 - 0.155 * sin(u * PI * 0.72) - 0.035 * u
				var x: float = side * (0.022 + 0.048 * sin(u * PI * 0.85))
				return Vector3(x, y, z),
			func(u: float) -> float:
				return lerpf(0.0085, 0.0020, u),
			func(u: float, _v: float) -> Color:
				return col_orange.lerp(col_pearl, u * 0.55)
		)
		# Translucent rounded pectoral fins
		fin_buf.add_fin_ribbon(
			6 if detailed else 3, 3 if detailed else 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.068, lerpf(-0.045, -0.105, v), lerpf(-0.22, -0.16, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.175, lerpf(-0.065, -0.155, v), lerpf(-0.09, -0.02, v)),
			func(u: float, _v: float) -> Color:
				return Color(0.76, 0.88, 0.94).lerp(Color(0.92, 0.96, 0.98), u)
		)

	# Bright amber-orange eyes
	_add_eye_pair(
		eye_buf,
		Vector3(0.061, 0.045, -0.340),
		Vector3(0.020, 0.030, 0.030),
		Color(0.96, 0.62, 0.18),
		Color(0.04, 0.04, 0.06),
		detailed
	)


# =============================================================================
# 5. German Blue Ram (荷兰凤凰 · Mikrogeophagus ramirezi)
#    High-backed oval dwarf cichlid, warm golden-yellow head & chest flush,
#    vertical black eye-bar, dark mid-lateral blotch, electric sky-blue spangles,
#    black-spined crimson-tipped dorsal crown, sky-blue pelvic streamers, ruby eye
# =============================================================================

static func _build_german_ram(
	body_buf: _SurfBuf,
	fin_buf: _SurfBuf,
	eye_buf: _SurfBuf,
	detailed: bool
) -> void:
	var u_segs: int = 36 if detailed else 12
	var v_segs: int = 26 if detailed else 10

	var col_gold_head: Color = Color(0.99, 0.80, 0.18)
	var col_chest_rose: Color = Color(0.98, 0.50, 0.24)
	var col_nape_olive: Color = Color(0.76, 0.68, 0.24)
	var col_flank_pearl: Color = Color(0.78, 0.84, 0.72)
	var col_rear_lavender: Color = Color(0.62, 0.76, 0.84)
	var col_belly_cream: Color = Color(0.96, 0.90, 0.72)
	var col_black: Color = Color(0.035, 0.035, 0.05)
	var col_spangle: Color = Color(0.12, 0.88, 1.00)
	var col_crimson: Color = Color(0.96, 0.13, 0.20)

	# Dwarf cichlid high-backed laterally-compressed body: snout -0.48 -> peduncle +0.30
	body_buf.add_grid(u_segs, v_segs, func(u: float, v: float) -> Array:
		var z: float = lerpf(-0.48, 0.30, u)
		var env: float = sin(pow(clampf(u, 0.0, 1.0), 0.70) * PI)
		var forehead_arch: float = 0.030 * exp(-pow((u - 0.26) / 0.16, 2.0))
		var peduncle: float = smoothstep(0.70, 1.0, u)

		var half_w: float = (0.096 * env + 0.017 * peduncle) * (1.0 - 0.10 * peduncle)
		var half_up: float = 0.202 * pow(maxf(env, 0.0), 0.84) + forehead_arch + 0.044 * peduncle
		var half_dn: float = 0.176 * pow(maxf(env, 0.0), 0.82) + 0.042 * peduncle
		if u < 0.024:
			var tip: float = u / 0.024
			half_w *= tip
			half_up *= tip
			half_dn *= tip

		# Gentle mouth/snout poise + subtle cichlid lip crease
		var cy: float = -0.012 * (1.0 - u) + 0.010 * sin(u * PI)
		var theta: float = v * TAU
		var ct: float = cos(theta)
		var st: float = sin(theta)
		var lip_indent: float = 1.0 - 0.08 * exp(-pow((u - 0.045) / 0.022, 2.0)) * smoothstep(-0.35, 0.05, -absf(ct + 0.12))
		var x: float = half_w * st * lip_indent
		var y: float = cy + (half_up if ct >= 0.0 else half_dn) * ct

		# 1. Warm golden head & forehead blending to pearlescent champagne-lavender trunk
		var head_mask: float = 1.0 - smoothstep(0.20, 0.50, u)
		var col: Color = col_flank_pearl.lerp(col_rear_lavender, smoothstep(0.45, 0.92, u))
		col = col.lerp(col_gold_head, head_mask * smoothstep(-0.55, 0.65, ct))

		# Warm peachy-orange/rose chest & belly blush + dorsal olive-gold sheen
		var chest_mask: float = (1.0 - smoothstep(0.18, 0.62, u)) * (1.0 - smoothstep(-0.85, -0.05, ct))
		col = col.lerp(col_chest_rose, chest_mask * 0.78)
		if ct < -0.55:
			col = col.lerp(col_belly_cream, smoothstep(-0.55, -0.95, ct) * smoothstep(0.35, 0.75, u))
		if ct > 0.45:
			col = col.lerp(col_nape_olive, smoothstep(0.45, 0.96, ct) * 0.72)

		# Faint posterior vertical cichlid bars
		var bar_wave: float = maxf(0.0, sin((u - 0.52) * 34.0)) * smoothstep(0.50, 0.64, u) * (1.0 - smoothstep(-0.55, -0.82, ct))
		col = col.darkened(bar_wave * 0.14)

		# 2. Iconic vertical black eye-bar sweeping from nape through eye to cheek
		var bar_center_u: float = 0.168 - 0.026 * ct
		var eye_bar: float = 1.0 - smoothstep(0.026, 0.050, absf(u - bar_center_u))
		eye_bar *= smoothstep(-0.78, -0.42, ct) * (1.0 - 0.25 * smoothstep(0.88, 0.99, ct))
		if eye_bar > 0.01:
			col = col.lerp(col_black, eye_bar * 0.94)

		# 3. Characteristic mid-lateral deep black oval spot + anterior dorsal base blotch
		var dx_spot: float = (u - 0.47) / 0.072
		var dy_spot: float = (ct - 0.10) / 0.34
		var mid_spot: float = 1.0 - smoothstep(0.62, 1.05, sqrt(dx_spot * dx_spot + dy_spot * dy_spot))
		var shoulder_spot: float = (1.0 - smoothstep(0.04, 0.08, absf(u - 0.29))) * smoothstep(0.68, 0.92, ct)
		var dark_mask: float = maxf(mid_spot, shoulder_spot * 0.85)
		if dark_mask > 0.01:
			col = col.lerp(col_black, dark_mask * 0.95)

		# 4. Electric sky-blue iridescent scale spangles across gill cover, flank & spot rim!
		var lat_band: float = 1.0 - smoothstep(0.55, 0.88, absf(ct - 0.04))
		var su: float = u * (46.0 if detailed else 24.0)
		var sv: float = (ct + 1.0) * (20.0 if detailed else 11.0) + 0.5 * fmod(floor(su), 2.0)
		var cell_u: float = floor(su)
		var cell_v: float = floor(sv)
		var hash_val: float = fposmod(sin(cell_u * 127.1 + cell_v * 311.7) * 43758.5453, 1.0)
		var dist_cell: float = Vector2(fposmod(su, 1.0) - 0.5, fposmod(sv, 1.0) - 0.5).length()
		var dot_mask: float = (1.0 - smoothstep(0.14, 0.32, dist_cell)) if hash_val > 0.52 else 0.0
		# Extra bright cheek & operculum blue streak + spangles ringing the black blotch
		var gill_streak: float = (1.0 - smoothstep(0.035, 0.075, absf(u - 0.23))) * (1.0 - smoothstep(0.18, 0.44, absf(ct + 0.24)))
		var spangle_zone: float = smoothstep(0.18, 0.26, u) * lat_band
		var spot_rim_boost: float = 1.0 + 0.65 * mid_spot
		var blue_amt: float = clampf(dot_mask * spangle_zone * 0.88 * spot_rim_boost + gill_streak * 0.72, 0.0, 0.95)
		# Keep core of eye-bar crisp black
		blue_amt *= (1.0 - eye_bar * 0.92)
		if blue_amt > 0.01:
			col = col.lerp(col_spangle, blue_amt)

		return [Vector3(x, y, z), col, Vector2(clampf(u, 0.0, 1.0), 0.5 + 0.5 * ct)]
	)

	# 1. Magnificent Crown Dorsal Fin: tall black anterior crest with scarlet tip + flowing rear streamer
	var d_span: int = 24 if detailed else 10
	var d_chord: int = 8 if detailed else 4
	fin_buf.add_sculpted_fin(
		d_span, d_chord,
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.26, 0.24, v)
			var arch: float = sin(pow(clampf(v * 0.82 + 0.12, 0.0, 1.0), 0.82) * PI)
			var y: float = 0.075 + 0.132 * arch
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			# Anterior 3-spine high crown (v < 0.22), notched saddle, then high trailing cichlid plume!
			var crown: float = 0.105 * exp(-pow((v - 0.08) / 0.085, 2.0))
			var rear_plume: float = 0.078 * pow(smoothstep(0.45, 0.96, v), 1.4)
			var saw: float = 0.016 * absf(sin(v * PI * 9.0)) * (1.0 - smoothstep(0.22, 0.55, v)) if detailed else 0.0
			var z: float = lerpf(-0.24, 0.38, pow(v, 0.92))
			var y: float = lerpf(0.285, 0.215, v) + crown + rear_plume * 0.35 + saw
			return Vector3(0.0, y, z),
		func(u: float, v: float) -> Color:
			# First 3 dorsal spines are jet-black with glowing crimson-red tips!
			var ant_mask: float = 1.0 - smoothstep(0.14, 0.25, v)
			var base_gold: Color = Color(0.96, 0.78, 0.24).lerp(Color(0.88, 0.62, 0.32), v)
			var rim_red: float = smoothstep(0.70, 0.96, u)
			var col: Color = base_gold.lerp(col_crimson, rim_red * 0.92)
			# Iridescent sky-blue dots on posterior dorsal web
			var sp: float = sin(v * 38.0) * sin(u * 18.0)
			if v > 0.26 and u < 0.76 and sp > 0.42:
				col = col.lerp(col_spangle, 0.72)
			# Overlay anterior black crest spines, preserving fiery scarlet tip
			var black_spine: float = ant_mask * (1.0 - smoothstep(0.74, 0.94, u))
			col = col.lerp(col_black, black_spine * 0.96)
			if ant_mask > 0.3 and u > 0.76:
				col = col.lerp(col_crimson, smoothstep(0.74, 0.92, u))
			return col
	)

	# 2. Rounded Fan Caudal Fin with crimson border, golden rays & electric blue spangles
	var c_span: int = 20 if detailed else 9
	var c_chord: int = 8 if detailed else 4
	fin_buf.add_sculpted_fin(
		c_span, c_chord,
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			return Vector3(0.0, s * 0.044, 0.29),
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			var fan_round: float = 1.0 - 0.16 * s * s
			return Vector3(0.0, s * 0.178, 0.29 + 0.23 * fan_round),
		func(u: float, v: float) -> Color:
			var s: float = absf((v - 0.5) * 2.0)
			var col: Color = Color(0.96, 0.80, 0.30).lerp(Color(0.94, 0.46, 0.28), u * 0.65)
			var border: float = maxf(smoothstep(0.68, 0.96, s), smoothstep(0.78, 0.98, u) * 0.75)
			col = col.lerp(col_crimson, border * 0.88)
			if sin(v * 30.0) * sin(u * 20.0) > 0.38 and u < 0.82:
				col = col.lerp(col_spangle, 0.76)
			return col
	)

	# 3. Pointed Swept Anal Fin with crimson margin & sky-blue spangles
	fin_buf.add_sculpted_fin(
		14 if detailed else 6, 6 if detailed else 3,
		func(v: float) -> Vector3:
			return Vector3(0.0, lerpf(-0.148, -0.052, v), lerpf(0.01, 0.24, v)),
		func(v: float) -> Vector3:
			var point_sweep: float = pow(v, 0.86)
			var y: float = lerpf(-0.235, -0.215, v) - 0.032 * sin(v * PI)
			return Vector3(0.0, y, lerpf(0.08, 0.37, point_sweep)),
		func(u: float, v: float) -> Color:
			var col: Color = Color(0.95, 0.68, 0.26).lerp(col_crimson, smoothstep(0.68, 0.95, u) * 0.90)
			if sin(v * 26.0) * sin(u * 16.0) > 0.36 and u < 0.78:
				col = col.lerp(col_spangle, 0.75)
			return col
	)

	# 4. Paired Elongated Electric Sky-Blue Pelvic Fins (black leading spine + trailing blue streamer!) & Pectorals
	for sx: float in [-1.0, 1.0]:
		var side: float = sx
		fin_buf.add_sculpted_fin(
			8 if detailed else 4, 6 if detailed else 3,
			func(v: float) -> Vector3:
				return Vector3(side * lerpf(0.022, 0.036, v), -0.158, lerpf(-0.20, -0.13, v)),
			func(v: float) -> Vector3:
				# Outer/leading edge extends into a dramatic long pointed ventral streamer!
				var streamer: float = 1.0 - smoothstep(0.0, 0.55, v)
				var z_tip: float = lerpf(0.18, 0.02, v) + 0.05 * streamer
				var y_tip: float = lerpf(-0.325, -0.235, v)
				return Vector3(side * lerpf(0.068, 0.082, v), y_tip, z_tip),
			func(u: float, v: float) -> Color:
				var lead_black: float = (1.0 - smoothstep(0.06, 0.22, v)) * (1.0 - smoothstep(0.72, 0.95, u))
				var blue_core: Color = col_spangle.lerp(Color(0.98, 0.76, 0.26), smoothstep(0.45, 0.95, v))
				blue_core = blue_core.lerp(col_crimson, smoothstep(0.82, 0.98, u) * 0.55)
				return blue_core.lerp(col_black, lead_black * 0.92),
			0.005 * side
		)
		# Translucent golden-amber pectoral fin
		fin_buf.add_sculpted_fin(
			7 if detailed else 3, 4 if detailed else 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.076, lerpf(-0.028, -0.092, v), lerpf(-0.22, -0.16, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.195, lerpf(-0.038, -0.135, v), lerpf(-0.07, 0.00, v)),
			func(u: float, _v: float) -> Color:
				return Color(0.96, 0.84, 0.48).lerp(Color(0.96, 0.94, 0.88), u * 0.75),
			0.004 * side
		)

	# 5. Vivid Ruby-Crimson 3D Glossy Eyes (positioned right on the vertical black eye-bar)
	_add_eye_pair(
		eye_buf,
		Vector3(0.066, 0.034, -0.352),
		Vector3(0.022, 0.032, 0.032),
		Color(0.98, 0.11, 0.16),
		Color(0.03, 0.03, 0.05),
		detailed
	)


# =============================================================================
# 6. Threadfin Rainbowfish (霓虹燕子 / 羽翼彩虹鱼 · Iriatherina werneri)
#    Slender silver-cyan iridescent spindle body (lilac-gold back, silver belly,
#    peach-gold peduncle), soaring erect flag 1st dorsal fin, flowing swallowtail
#    ribbon 2nd dorsal & anal fins with velvet purple-black filaments & neon
#    pink-orange margins, and large brilliant sapphire-blue eyes!
# =============================================================================

static func _build_threadfin_rainbow(
	body_buf: _SurfBuf,
	fin_buf: _SurfBuf,
	eye_buf: _SurfBuf,
	detailed: bool
) -> void:
	var u_segs: int = 34 if detailed else 12
	var v_segs: int = 22 if detailed else 10

	var col_back_lilac: Color = Color(0.78, 0.66, 0.88)
	var col_nape_gold: Color = Color(0.94, 0.84, 0.62)
	var col_flank_aqua: Color = Color(0.68, 0.91, 0.95)
	var col_belly_silver: Color = Color(0.94, 0.97, 0.99)
	var col_peach_tail: Color = Color(0.97, 0.74, 0.50)
	var col_neon_margin: Color = Color(1.00, 0.42, 0.32)
	var col_neon_pink: Color = Color(0.98, 0.32, 0.56)
	var col_plum_black: Color = Color(0.09, 0.04, 0.14)
	var col_champagne: Color = Color(0.93, 0.87, 0.72)

	# Slender streamlined rainbowfish spindle body: pointed snout -0.48 -> slender peduncle +0.32
	body_buf.add_grid(u_segs, v_segs, func(u: float, v: float) -> Array:
		var z: float = lerpf(-0.48, 0.32, u)
		var env: float = sin(pow(clampf(u, 0.0, 1.0), 0.74) * PI)
		var chest_swell: float = 0.014 * exp(-pow((u - 0.34) / 0.18, 2.0))
		var peduncle: float = smoothstep(0.66, 1.0, u)

		var half_w: float = (0.064 * env + 0.011 * peduncle) * (1.0 - 0.16 * peduncle)
		var half_up: float = 0.096 * env + 0.025 * peduncle
		var half_dn: float = 0.104 * env + chest_swell + 0.024 * peduncle
		if u < 0.022:
			var tip: float = u / 0.022
			half_w *= tip
			half_up *= tip
			half_dn *= tip

		# Slightly upturned mouth & sleek horizontal dorsal line
		var cy: float = 0.014 * pow(maxf(0.0, 1.0 - u * 2.4), 1.6) - 0.004 * sin(u * PI)
		var theta: float = v * TAU
		var ct: float = cos(theta)
		var st: float = sin(theta)
		var x: float = half_w * st
		var y: float = cy + (half_up if ct >= 0.0 else half_dn) * ct

		# Pearlescent silver-cyan mid-body, lilac-pink-gold back, gleaming silver belly
		var col: Color = col_flank_aqua
		if ct > 0.15:
			var dorsal_tone: Color = col_back_lilac.lerp(col_nape_gold, 0.42 + 0.30 * sin(u * 6.0))
			col = col.lerp(dorsal_tone, smoothstep(0.15, 0.92, ct))
		elif ct < -0.15:
			col = col.lerp(col_belly_silver, smoothstep(-0.15, -0.88, ct))

		# Subtle lateral iridescent pink-gold & cyan sheen line + delicate chevron shimmer
		var lat_sheen: float = 1.0 - smoothstep(0.0, 0.28, absf(ct - 0.05))
		col = col.lerp(Color(0.84, 0.95, 0.92), lat_sheen * 0.35)
		if detailed and u > 0.20 and u < 0.88:
			var chev: float = sin(u * 78.0 - absf(ct) * 7.5)
			col = col.lightened(maxf(0.0, chev) * 0.035 * (1.0 - absf(ct) * 0.6))

		# Warm peach-gold flush on the slender caudal peduncle
		var ped_flush: float = smoothstep(0.62, 0.94, u) * (1.0 - 0.35 * smoothstep(0.65, 0.98, absf(ct)))
		col = col.lerp(col_peach_tail, ped_flush * 0.72)

		return [Vector3(x, y, z), col, Vector2(clampf(u, 0.0, 1.0), 0.5 + 0.5 * ct)]
	)

	# 1. Iconic High-Flying Flag First Dorsal Fin (erect fan-sail!)
	fin_buf.add_sculpted_fin(
		14 if detailed else 6, 8 if detailed else 4,
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.12, 0.01, v)
			var y: float = lerpf(0.090, 0.088, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			# Soaring tall erect flag fanning gracefully upward and slightly aft
			var fan_arch: float = sin(pow(clampf(v * 0.82 + 0.10, 0.0, 1.0), 0.75) * PI)
			var z: float = lerpf(-0.08, 0.13, pow(v, 0.88))
			var y: float = lerpf(0.310, 0.235, v) + 0.048 * fan_arch
			return Vector3(0.0, y, z),
		func(u: float, v: float) -> Color:
			var col: Color = col_champagne.lerp(Color(0.84, 0.92, 0.94), 0.35)
			# Neon pink-orange leading & upper flag margin + deep plum tip accent
			var lead_neon: float = (1.0 - smoothstep(0.0, 0.26, v)) * smoothstep(0.20, 0.65, u)
			var top_neon: float = smoothstep(0.66, 0.92, u)
			col = col.lerp(col_neon_margin, clampf(lead_neon + top_neon * 0.88, 0.0, 1.0))
			var tip_dark: float = smoothstep(0.86, 0.99, u) * (1.0 - smoothstep(0.25, 0.75, v))
			return col.lerp(col_plum_black, tip_dark * 0.85)
	)

	# 2. Flowing Swallowtail Ribbon Second Dorsal Fin (long streaming feather filaments!)
	fin_buf.add_sculpted_fin(
		18 if detailed else 8, 10 if detailed else 4,
		func(v: float) -> Vector3:
			var z: float = lerpf(0.04, 0.19, v)
			var y: float = lerpf(0.086, 0.056, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			# Anterior rays sweep dramatically back into ultra-long swallowtail ribbons!
			var ribbon_len: float = 1.0 - 0.42 * pow(v, 1.35)
			var scallop: float = (0.018 * sin(v * PI * 5.0)) if detailed else 0.0
			var z: float = lerpf(0.49, 0.37, pow(v, 0.85))
			var y: float = 0.08 + (0.225 + scallop) * ribbon_len
			return Vector3(0.0, y, z),
		func(u: float, v: float) -> Color:
			var col: Color = col_champagne.lerp(col_back_lilac, 0.38)
			# Neon pink-orange leading edge & upper border
			var edge_glow: float = maxf((1.0 - smoothstep(0.0, 0.24, v)) * smoothstep(0.15, 0.70, u), smoothstep(0.48, 0.74, u) * 0.78)
			col = col.lerp(col_neon_pink.lerp(col_neon_margin, 0.55), edge_glow)
			# Dramatic deep velvet purple-black elongated filament tips!
			var dark_streamer: float = smoothstep(0.64, 0.90, u)
			return col.lerp(col_plum_black, dark_streamer * 0.94)
	)

	# 3. Matching Flowing Swallowtail Ribbon Anal Fin
	fin_buf.add_sculpted_fin(
		18 if detailed else 8, 10 if detailed else 4,
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.01, 0.19, v)
			var y: float = lerpf(-0.094, -0.052, v)
			return Vector3(0.0, y, z),
		func(v: float) -> Vector3:
			var ribbon_len: float = 1.0 - 0.40 * pow(v, 1.30)
			var scallop: float = (0.018 * sin(v * PI * 5.0)) if detailed else 0.0
			var z: float = lerpf(0.49, 0.37, pow(v, 0.85))
			var y: float = -0.08 - (0.235 + scallop) * ribbon_len
			return Vector3(0.0, y, z),
		func(u: float, v: float) -> Color:
			var col: Color = col_champagne.lerp(col_flank_aqua, 0.32)
			var edge_glow: float = maxf((1.0 - smoothstep(0.0, 0.24, v)) * smoothstep(0.15, 0.70, u), smoothstep(0.46, 0.72, u) * 0.78)
			col = col.lerp(col_neon_margin, edge_glow)
			var dark_streamer: float = smoothstep(0.62, 0.89, u)
			return col.lerp(col_plum_black, dark_streamer * 0.94)
	)

	# Delicate 3D trailing threadfin rays extending from 2nd dorsal & anal ribbons!
	var ray_segs: int = 12 if detailed else 4
	var ray_rad: int = 5 if detailed else 3
	for ri: int in range(3 if detailed else 2):
		var frac: float = float(ri) / 2.0
		# Upper threadfin filament
		fin_buf.add_tube(
			ray_segs, ray_rad,
			func(u: float) -> Vector3:
				var z0: float = lerpf(0.07, 0.14, frac)
				var z1: float = lerpf(0.54, 0.45, frac)
				var y0: float = lerpf(0.082, 0.068, frac)
				var y1: float = lerpf(0.285, 0.195, frac)
				var arch_y: float = lerpf(y0, y1, pow(u, 0.72)) - 0.025 * u * u
				return Vector3(0.0, arch_y, lerpf(z0, z1, u)),
			func(u: float) -> float:
				return lerpf(0.0042, 0.0010, u),
			func(u: float, _v: float) -> Color:
				var c: Color = col_neon_margin.lerp(col_neon_pink, frac * 0.5)
				return c.lerp(col_plum_black, smoothstep(0.38, 0.78, u))
		)
		# Lower threadfin filament
		fin_buf.add_tube(
			ray_segs, ray_rad,
			func(u: float) -> Vector3:
				var z0: float = lerpf(0.03, 0.12, frac)
				var z1: float = lerpf(0.54, 0.45, frac)
				var y0: float = lerpf(-0.088, -0.068, frac)
				var y1: float = lerpf(-0.295, -0.200, frac)
				var arch_y: float = lerpf(y0, y1, pow(u, 0.72)) + 0.025 * u * u
				return Vector3(0.0, arch_y, lerpf(z0, z1, u)),
			func(u: float) -> float:
				return lerpf(0.0042, 0.0010, u),
			func(u: float, _v: float) -> Color:
				return col_neon_margin.lerp(col_plum_black, smoothstep(0.38, 0.78, u))
		)

	# 4. Deeply Forked Lyretail Caudal Fin with neon pink-coral lobe rims
	fin_buf.add_sculpted_fin(
		22 if detailed else 10, 8 if detailed else 4,
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			return Vector3(0.0, s * 0.026, 0.31),
		func(v: float) -> Vector3:
			var s: float = (v - 0.5) * 2.0
			var fork: float = 1.0 - 0.68 * exp(-s * s * 8.2)
			return Vector3(0.0, s * 0.168, 0.31 + 0.23 * fork),
		func(u: float, v: float) -> Color:
			var s: float = absf((v - 0.5) * 2.0)
			var col: Color = Color(0.88, 0.93, 0.95).lerp(col_peach_tail, 0.35 * (1.0 - u))
			var lobe_edge: float = smoothstep(0.62, 0.94, s) * smoothstep(0.20, 0.85, u)
			col = col.lerp(col_neon_margin.lerp(col_neon_pink, 0.45), lobe_edge * 0.90)
			return col.lerp(col_plum_black, smoothstep(0.86, 0.99, s) * smoothstep(0.75, 0.98, u) * 0.55)
	)

	# 5. Delicate Paired Pectoral & Pointed Pelvic Fins
	for sx: float in [-1.0, 1.0]:
		var side: float = sx
		fin_buf.add_sculpted_fin(
			6 if detailed else 3, 3 if detailed else 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.052, lerpf(0.002, -0.040, v), lerpf(-0.24, -0.19, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.148, lerpf(0.020, -0.065, v), lerpf(-0.11, -0.05, v)),
			func(u: float, v: float) -> Color:
				var lead: float = (1.0 - smoothstep(0.0, 0.30, v)) * u
				return Color(0.86, 0.94, 0.97).lerp(col_neon_margin, lead * 0.55),
			0.003 * side
		)
		fin_buf.add_sculpted_fin(
			5 if detailed else 2, 3 if detailed else 2,
			func(v: float) -> Vector3:
				return Vector3(side * 0.020, -0.092, lerpf(-0.15, -0.09, v)),
			func(v: float) -> Vector3:
				return Vector3(side * 0.052, lerpf(-0.205, -0.150, v), lerpf(-0.02, 0.03, v)),
			func(u: float, _v: float) -> Color:
				return col_champagne.lerp(col_neon_margin, smoothstep(0.55, 0.95, u) * 0.75),
			0.003 * side
		)

	# 6. Large Brilliant Sapphire-Blue 3D Glossy Eyes!
	_add_eye_pair(
		eye_buf,
		Vector3(0.046, 0.020, -0.372),
		Vector3(0.019, 0.029, 0.029),
		Color(0.10, 0.70, 1.00),
		Color(0.02, 0.04, 0.09),
		detailed
	)
