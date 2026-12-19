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
			var p: Vector3 = p0.lerp(p1, u)
			if thickness > 0.0:
				p.x += sin(u * PI) * thickness * 0.15
			var col: Color = color_fn.call(u, v) as Color
			return [p, col, Vector2(u, v)]
		add_grid(chord_segs, span_segs, eval_fin, false)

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
			return [pos, col, Vector2(v, u)]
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
	var cols: int = 12 if detailed else 6
	for sx: float in [-1.0, 1.0]:
		var side_sign: float = sx
		var c: Vector3 = Vector3(pos.x * side_sign, pos.y, pos.z)
		eye_buf.add_ellipsoid(c, radii, rows, cols, func(dir: Vector3) -> Color:
			var outward: float = dir.x * side_sign
			if outward > 0.68:
				# Specular glint dot near upper-front of pupil
				if dir.y > 0.34 and dir.z < -0.10 and outward > 0.78:
					return Color(0.96, 0.98, 1.0)
				return pupil_col
			if outward > 0.28:
				return iris_col
			return iris_col.darkened(0.35)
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

	var col_navy: Color = Color(0.08, 0.16, 0.38)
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

		# Horizontal navy & warm silver stripes along the flanks
		var col: Color
		if u < 0.22:
			var top_mix: float = smoothstep(-0.15, 0.65, ct)
			col = col_belly.lerp(col_head, top_mix)
			if ct > 0.55:
				col = col.lerp(col_back, smoothstep(0.55, 0.90, ct))
		elif ct > 0.74:
			col = col_back
		elif ct < -0.72:
			col = col_belly
		else:
			var band_wave: float = sin(ct * 18.5)
			var stripe_t: float = smoothstep(-0.22, 0.22, band_wave)
			col = col_navy.lerp(col_silver, stripe_t)
			# Blend softly at gill plate
			if u < 0.28:
				var g: float = (u - 0.22) / 0.06
				col = col_head.lerp(col, g)
		return [Vector3(x, y, z), col, Vector2(0.48 + z, 0.5 + y * 2.0)]
	)

	var f_span: int = 12 if detailed else 5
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
			return Color(0.22, 0.30, 0.52).lerp(Color(0.88, 0.90, 0.86), st)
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
		Vector3(0.046, 0.024, -0.355),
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

	var f_span: int = 16 if detailed else 6
	var f_chord: int = 8 if detailed else 3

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
			var y: float = lerpf(0.132, 0.105, v)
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
		Vector3(0.045, 0.026, -0.355),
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
			var y: float = lerpf(0.182, 0.148, v)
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
		12 if detailed else 5, 6 if detailed else 3,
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
		Vector3(0.074, 0.064, -0.315),
		Vector3(0.024, 0.030, 0.030),
		Color(0.76, 0.62, 0.34),
		Color(0.03, 0.03, 0.05),
		detailed
	)


# =============================================================================
# 4. Pearl / Striped Gourami (珍珠马甲)
#    Tall oval compressed body, iridescent blue-orange diagonal stripes,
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

	var col_blue: Color = Color(0.12, 0.68, 0.90)
	var col_orange: Color = Color(0.96, 0.42, 0.14)
	var col_pearl: Color = Color(0.76, 0.92, 0.96)
	var col_throat: Color = Color(0.14, 0.56, 0.82)
	var col_back: Color = Color(0.20, 0.50, 0.68)

	# Tall laterally-compressed oval body: nose at z = -0.48, peduncle at z = +0.31
	body_buf.add_grid(u_segs, v_segs, func(u: float, v: float) -> Array:
		var z: float = lerpf(-0.48, 0.31, u)
		var env: float = sin(pow(clampf(u, 0.0, 1.0), 0.78) * PI)
		var peduncle: float = smoothstep(0.72, 1.0, u)
		var half_w: float = 0.088 * env + 0.015 * peduncle
		var half_up: float = 0.232 * pow(env, 0.85) + 0.048 * peduncle
		var half_dn: float = 0.242 * pow(env, 0.85) + 0.048 * peduncle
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

		# Iridescent turquoise-blue & coral-orange diagonal stripes + pearl flecks
		var col: Color
		if u < 0.16 and ct < 0.0:
			col = col_throat
		else:
			var diag_phase: float = u * 26.0 - ct * 4.2
			var stripe_t: float = smoothstep(-0.28, 0.28, sin(diag_phase))
			col = col_orange.lerp(col_blue, stripe_t)
			# Subtle iridescent pearl mosaic glint along mid-flank
			var pearl_dot: float = sin(u * 64.0) * sin(ct * 24.0)
			if pearl_dot > 0.65 and u > 0.22:
				col = col.lerp(col_pearl, (pearl_dot - 0.65) * 1.15)
			if ct > 0.78:
				col = col.lerp(col_back, smoothstep(0.78, 0.96, ct))
		return [Vector3(x, y, z), col, Vector2(0.48 + z, 0.5 + y * 1.4)]
	)

	var f_span: int = 14 if detailed else 6
	var f_chord: int = 6 if detailed else 3

	# Flowing swept-back dorsal fin (iridescent blue with tangerine-orange margin)
	fin_buf.add_fin_ribbon(
		f_span, f_chord,
		func(v: float) -> Vector3:
			var z: float = lerpf(-0.08, 0.25, v)
			var y: float = lerpf(0.222, 0.095, v)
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
			var y: float = lerpf(-0.212, -0.088, v)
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
			var notch: float = 1.0 - 0.16 * exp(-s * s * 6.0)
			return Vector3(0.0, s * 0.175, 0.30 + 0.22 * notch),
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
		Vector3(0.048, 0.045, -0.340),
		Vector3(0.020, 0.030, 0.030),
		Color(0.96, 0.62, 0.18),
		Color(0.04, 0.04, 0.06),
		detailed
	)
