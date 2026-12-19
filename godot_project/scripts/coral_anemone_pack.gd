extends RefCounted

# Biome Pack 1: Rich Corals & Anemones
# Procedural dual-detail (detailed / low-poly faceted) aquarium corals and anemones.
# All species sit cleanly with their base at y = 0 and are scaled ~0.18-0.32m for the tank.

const ANEMONE_SHADER: Shader = preload("res://shaders/anemone_sway.gdshader")

const ENTRIES: Array = [
	{
		"id": "bubble_anemone",
		"name": "奶嘴海葵 Bubble-Tip",
		"sway_amp": 0.022,
		"sway_speed": 1.55,
		"glow_strength": 0.54,
		"roughness": 0.44,
		"subsurface_rim": 0.26,
	},
	{
		"id": "torch_coral",
		"name": "火炬珊瑚 Torch",
		"sway_amp": 0.034,
		"sway_speed": 1.85,
		"glow_strength": 0.68,
		"roughness": 0.48,
		"subsurface_rim": 0.24,
	},
	{
		"id": "brain_coral",
		"name": "脑珊瑚 Brain",
		"sway_amp": 0.002,
		"sway_speed": 0.80,
		"glow_strength": 0.24,
		"roughness": 0.64,
		"subsurface_rim": 0.12,
	},
	{
		"id": "mushroom_coral",
		"name": "菇珊瑚群 Mushroom",
		"sway_amp": 0.012,
		"sway_speed": 1.25,
		"glow_strength": 0.44,
		"roughness": 0.46,
		"subsurface_rim": 0.22,
	},
	{
		"id": "staghorn_fine",
		"name": "精致鹿角珊瑚 Staghorn",
		"sway_amp": 0.003,
		"sway_speed": 0.90,
		"glow_strength": 0.30,
		"roughness": 0.62,
		"subsurface_rim": 0.14,
	},
]

static var _mesh_cache: Dictionary = {}


class _MeshBuilder:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()

	func add_vertex(pos: Vector3, col: Color, tip_glow: float, sway_w: float) -> int:
		var idx: int = verts.size()
		verts.append(pos)
		colors.append(col)
		uv2s.append(Vector2(tip_glow, sway_w))
		return idx

	func add_tri(a: int, b: int, c: int) -> void:
		indices.append(a)
		indices.append(b)
		indices.append(c)

	func add_quad(a: int, b: int, c: int, d: int) -> void:
		indices.append(a)
		indices.append(b)
		indices.append(c)
		indices.append(a)
		indices.append(c)
		indices.append(d)

	# Sweeps a closed ring tube along a sampled spine with per-ring radius, color, tip_glow, and sway_w.
	func add_tube(
		pts: Array[Vector3],
		radii: Array[float],
		cols: Array[Color],
		glows: Array[float],
		sways: Array[float],
		sides: int,
		cap_start: bool = false,
		cap_end: bool = true
	) -> void:
		var ring_count: int = pts.size()
		if ring_count < 2:
			return
		var ring_starts: Array[int] = []
		var prev_normal := Vector3.ZERO
		for i in range(ring_count):
			var tangent: Vector3
			if i == 0:
				tangent = (pts[1] - pts[0]).normalized()
			elif i == ring_count - 1:
				tangent = (pts[i] - pts[i - 1]).normalized()
			else:
				tangent = (pts[i + 1] - pts[i - 1]).normalized()
			if tangent.length_squared() < 1e-6:
				tangent = Vector3.UP

			var n_vec: Vector3
			if i == 0:
				var ref_up: Vector3 = Vector3.UP if absf(tangent.y) < 0.92 else Vector3.RIGHT
				n_vec = tangent.cross(ref_up).normalized()
			else:
				# Parallel transport frame to prevent twisting along curves.
				n_vec = prev_normal - tangent * prev_normal.dot(tangent)
				if n_vec.length_squared() < 1e-6:
					var ref_up2: Vector3 = Vector3.UP if absf(tangent.y) < 0.92 else Vector3.RIGHT
					n_vec = tangent.cross(ref_up2).normalized()
				else:
					n_vec = n_vec.normalized()
			prev_normal = n_vec
			var b_vec: Vector3 = tangent.cross(n_vec).normalized()

			var r: float = radii[i]
			var c: Color = cols[i]
			var g: float = glows[i]
			var s: float = sways[i]
			var start_idx: int = verts.size()
			ring_starts.append(start_idx)
			for j in range(sides):
				var ang: float = TAU * float(j) / float(sides)
				var offset: Vector3 = (n_vec * cos(ang) + b_vec * sin(ang)) * r
				add_vertex(pts[i] + offset, c, g, s)

		for i in range(ring_count - 1):
			var r0: int = ring_starts[i]
			var r1: int = ring_starts[i + 1]
			for j in range(sides):
				var jn: int = (j + 1) % sides
				add_quad(r0 + j, r0 + jn, r1 + jn, r1 + j)

		if cap_start:
			var center_s: int = add_vertex(pts[0], cols[0], glows[0], sways[0])
			var r_first: int = ring_starts[0]
			for j in range(sides):
				var jn: int = (j + 1) % sides
				add_tri(center_s, r_first + jn, r_first + j)

		if cap_end:
			var last: int = ring_count - 1
			var end_tan: Vector3 = (pts[last] - pts[last - 1]).normalized()
			var tip_pos: Vector3 = pts[last] + end_tan * (radii[last] * 0.72)
			var center_e: int = add_vertex(tip_pos, cols[last], glows[last], sways[last])
			var r_last: int = ring_starts[last]
			for j in range(sides):
				var jn: int = (j + 1) % sides
				add_tri(center_e, r_last + j, r_last + jn)

	func build_mesh() -> ArrayMesh:
		var v_count: int = verts.size()
		var normals := PackedVector3Array()
		normals.resize(v_count)
		for i in range(v_count):
			normals[i] = Vector3.ZERO

		var tri_count: int = indices.size() / 3
		for t in range(tri_count):
			var ia: int = indices[t * 3]
			var ib: int = indices[t * 3 + 1]
			var ic: int = indices[t * 3 + 2]
			var va: Vector3 = verts[ia]
			var vb: Vector3 = verts[ib]
			var vc: Vector3 = verts[ic]
			var fn: Vector3 = (vb - va).cross(vc - va)
			normals[ia] += fn
			normals[ib] += fn
			normals[ic] += fn

		for i in range(v_count):
			var n: Vector3 = normals[i]
			normals[i] = n.normalized() if n.length_squared() > 1e-10 else Vector3.UP

		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_INDEX] = indices

		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh


static func _find_entry(kind_id: String) -> Dictionary:
	for raw_entry in ENTRIES:
		var entry: Dictionary = raw_entry
		if str(entry.get("id", "")) == kind_id:
			return entry
	return ENTRIES[0]


static func _get_or_build_mesh(kind_id: String, detailed: bool) -> ArrayMesh:
	var cache_key: String = "%s_%s" % [kind_id, "hi" if detailed else "lo"]
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key] as ArrayMesh

	var mesh: ArrayMesh
	match kind_id:
		"bubble_anemone":
			mesh = _build_bubble_anemone(detailed)
		"torch_coral":
			mesh = _build_torch_coral(detailed)
		"brain_coral":
			mesh = _build_brain_coral(detailed)
		"mushroom_coral":
			mesh = _build_mushroom_coral(detailed)
		"staghorn_fine":
			mesh = _build_staghorn_fine(detailed)
		_:
			mesh = _build_bubble_anemone(detailed)

	_mesh_cache[cache_key] = mesh
	return mesh


static func build(kind_id: String, detailed: bool = true) -> Node3D:
	var entry: Dictionary = _find_entry(kind_id)
	var resolved_id: String = str(entry.get("id", "bubble_anemone"))

	var root := Node3D.new()
	root.name = "Coral_" + resolved_id
	root.set_meta("coral_kind", resolved_id)
	root.set_meta("detailed", detailed)
	root.set_meta("water_level", 1.32)

	var mat := ShaderMaterial.new()
	mat.shader = ANEMONE_SHADER
	mat.set_shader_parameter("sway_amp", float(entry.get("sway_amp", 0.02)))
	mat.set_shader_parameter("sway_speed", float(entry.get("sway_speed", 1.5)))
	mat.set_shader_parameter("glow_strength", float(entry.get("glow_strength", 0.45)))
	mat.set_shader_parameter("roughness_val", float(entry.get("roughness", 0.54)))
	mat.set_shader_parameter("subsurface_rim", float(entry.get("subsurface_rim", 0.20)))
	mat.set_shader_parameter("detailed", detailed)
	mat.set_shader_parameter("water_level", 1.32)

	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = _get_or_build_mesh(resolved_id, detailed)
	mi.material_override = mat
	mi.extra_cull_margin = 0.25
	root.add_child(mi)

	return root


static func set_detailed(node: Node3D, detailed: bool) -> void:
	if node == null:
		return
	node.set_meta("detailed", detailed)
	var kind_id: String = str(node.get_meta("coral_kind", ""))
	var target_mesh: ArrayMesh = _get_or_build_mesh(kind_id, detailed) if not kind_id.is_empty() else null

	for child in node.get_children():
		if child is MeshInstance3D:
			var mi: MeshInstance3D = child as MeshInstance3D
			if target_mesh != null:
				mi.mesh = target_mesh
			if mi.material_override is ShaderMaterial:
				var smat: ShaderMaterial = mi.material_override as ShaderMaterial
				smat.set_shader_parameter("detailed", detailed)
		elif child is Node3D:
			set_detailed(child as Node3D, detailed)


static func set_water_level(node: Node3D, wl: float) -> void:
	if node == null:
		return
	node.set_meta("water_level", wl)
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi: MeshInstance3D = child as MeshInstance3D
			if mi.material_override is ShaderMaterial:
				var smat: ShaderMaterial = mi.material_override as ShaderMaterial
				smat.set_shader_parameter("water_level", wl)
		elif child is Node3D:
			set_water_level(child as Node3D, wl)


# ---------------------------------------------------------------------------
# 1. Bubble-Tip Anemone (奶嘴海葵)
# Fleshy pedal disc + radiating tentacles each swelling into a bulbous glowing bubble-tip.
# ---------------------------------------------------------------------------
static func _build_bubble_anemone(detailed: bool) -> ArrayMesh:
	var mb := _MeshBuilder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1011

	# Fleshy pedal column & flared oral disc (base cleanly at y = 0).
	var disc_sides: int = 24 if detailed else 10
	var disc_rings: int = 8 if detailed else 4
	var foot_col := Color(0.56, 0.16, 0.24)
	var rim_col := Color(0.86, 0.34, 0.44)
	var oral_col := Color(0.46, 0.24, 0.34)

	var ring_starts: Array[int] = []
	for i in range(disc_rings + 1):
		var t: float = float(i) / float(disc_rings)
		var y: float
		var r: float
		var col: Color
		var sway_w: float
		if t <= 0.65:
			var u: float = t / 0.65
			y = u * 0.052
			r = lerpf(0.056, 0.068, smoothstep(0.0, 1.0, u)) - 0.007 * sin(u * PI)
			col = foot_col.lerp(rim_col, u)
			sway_w = u * 0.06
		else:
			var u2: float = (t - 0.65) / 0.35
			y = lerpf(0.052, 0.036, u2)
			r = lerpf(0.068, 0.012, u2)
			col = rim_col.lerp(oral_col, u2)
			sway_w = lerpf(0.06, 0.02, u2)

		var start_i: int = mb.verts.size()
		ring_starts.append(start_i)
		for j in range(disc_sides):
			var ang: float = TAU * float(j) / float(disc_sides)
			var rib: float = 1.0 + 0.055 * sin(ang * 8.0) * (1.0 - t * 0.5)
			var px: float = cos(ang) * r * rib
			var pz: float = sin(ang) * r * rib
			mb.add_vertex(Vector3(px, y, pz), col, 0.0, sway_w)

	for i in range(disc_rings):
		var r0: int = ring_starts[i]
		var r1: int = ring_starts[i + 1]
		for j in range(disc_sides):
			var jn: int = (j + 1) % disc_sides
			mb.add_quad(r0 + j, r0 + jn, r1 + jn, r1 + j)

	# Cap oral center.
	var oral_center: int = mb.add_vertex(Vector3(0.0, 0.034, 0.0), oral_col, 0.0, 0.02)
	var top_ring: int = ring_starts[disc_rings]
	for j in range(disc_sides):
		var jn: int = (j + 1) % disc_sides
		mb.add_tri(oral_center, top_ring + j, top_ring + jn)

	# Radiating tentacles in 3 concentric tiers with bulbous bubble-tips!
	var tier_counts: Array[int] = [7, 13, 18]
	if not detailed:
		tier_counts = [5, 8, 11]
	var tier_radii: Array[float] = [0.020, 0.042, 0.060]
	var tier_y: Array[float] = [0.041, 0.048, 0.049]
	var tier_len: Array[float] = [0.095, 0.118, 0.112]
	var tier_tilt: Array[float] = [0.22, 0.56, 0.96]

	var segs: int = 11 if detailed else 6
	var tent_sides: int = 8 if detailed else 5
	var base_rose := Color(0.76, 0.24, 0.36)
	var mid_rose := Color(0.95, 0.44, 0.52)
	var bubble_green := Color(0.42, 0.96, 0.50)
	var bubble_warm := Color(0.98, 0.72, 0.46)

	for tier in range(3):
		var count: int = tier_counts[tier]
		var base_r: float = tier_radii[tier]
		var base_y: float = tier_y[tier]
		var t_len: float = tier_len[tier]
		var tilt: float = tier_tilt[tier]

		for k in range(count):
			var ang: float = TAU * (float(k) + rng.randf_range(-0.18, 0.18)) / float(count) + float(tier) * 0.41
			var dir_xz := Vector3(cos(ang), 0.0, sin(ang))
			var side_xz := Vector3(-sin(ang), 0.0, cos(ang))
			var cur_len: float = t_len * rng.randf_range(0.86, 1.15)
			var cur_tilt: float = tilt + rng.randf_range(-0.12, 0.14)
			var curl: float = rng.randf_range(-0.014, 0.014)
			var tip_col: Color = bubble_green.lerp(bubble_warm, rng.randf_range(0.0, 0.28))

			var p0: Vector3 = dir_xz * base_r + Vector3(0.0, base_y, 0.0)
			var pts: Array[Vector3] = []
			var radii: Array[float] = []
			var cols: Array[Color] = []
			var glows: Array[float] = []
			var sways: Array[float] = []

			for s in range(segs + 1):
				var u: float = float(s) / float(segs)
				var arch_out: float = sin(cur_tilt) * cur_len * (u * 0.72 + u * u * 0.28)
				var arch_up: float = cos(cur_tilt) * cur_len * u + sin(u * PI) * 0.016
				var pt: Vector3 = p0 + dir_xz * arch_out + Vector3(0.0, arch_up, 0.0) + side_xz * (curl * sin(u * PI))

				# Bulbous bubble profile near u = 0.78, pinching to a nipple tip at u = 1.0!
				var bubble_bump: float = exp(-pow((u - 0.78) / 0.14, 2.0))
				var rad: float = (0.0085 * (1.0 - 0.50 * u) + 0.0115 * bubble_bump) * (1.0 - 0.62 * pow(u, 6.0))
				var col: Color
				if u < 0.55:
					col = base_rose.lerp(mid_rose, u / 0.55)
				else:
					col = mid_rose.lerp(tip_col, smoothstep(0.55, 0.88, u))

				var glow: float = smoothstep(0.56, 0.86, u)
				var sway_w: float = 0.08 + 0.92 * pow(u, 1.15)

				pts.append(pt)
				radii.append(maxf(rad, 0.0018))
				cols.append(col)
				glows.append(glow)
				sways.append(sway_w)

			mb.add_tube(pts, radii, cols, glows, sways, tent_sides, false, true)

	return mb.build_mesh()


# ---------------------------------------------------------------------------
# 2. Torch Coral (火炬珊瑚)
# Calcified branching stalk + long flowing tentacles with bright neon-cyan/gold tips.
# ---------------------------------------------------------------------------
static func _build_torch_coral(detailed: bool) -> ArrayMesh:
	var mb := _MeshBuilder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2022

	var stalk_sides: int = 10 if detailed else 6
	var tent_sides: int = 6 if detailed else 4
	var tent_segs: int = 10 if detailed else 5

	var stone_base := Color(0.58, 0.55, 0.50)
	var stone_top := Color(0.72, 0.67, 0.62)

	# Central holdfast trunk rising straight from y = 0.
	var trunk_pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.024, 0.0),
		Vector3(0.0, 0.048, 0.0),
	]
	var trunk_r: Array[float] = [0.036, 0.025, 0.023]
	var trunk_c: Array[Color] = [stone_base, stone_base.lerp(stone_top, 0.5), stone_top]
	var trunk_g: Array[float] = [0.0, 0.0, 0.0]
	var trunk_s: Array[float] = [0.0, 0.0, 0.0]
	mb.add_tube(trunk_pts, trunk_r, trunk_c, trunk_g, trunk_s, stalk_sides, true, false)

	# 4 calcified branching corallite heads.
	var head_dirs: Array[Vector3] = [
		Vector3(0.0, 1.0, 0.0),
		Vector3(0.52, 0.84, 0.24).normalized(),
		Vector3(-0.48, 0.82, 0.34).normalized(),
		Vector3(0.04, 0.85, -0.54).normalized(),
	]
	var head_lens: Array[float] = [0.070, 0.068, 0.064, 0.066]
	var head_gold_mix: Array[float] = [0.15, 0.88, 0.20, 0.82]

	var tent_dark := Color(0.14, 0.28, 0.32)
	var tent_mid := Color(0.12, 0.60, 0.64)
	var tip_cyan := Color(0.30, 0.98, 0.96)
	var tip_gold := Color(1.0, 0.86, 0.26)

	for h in range(head_dirs.size()):
		var dir: Vector3 = head_dirs[h]
		var hlen: float = head_lens[h]
		var p_start := Vector3(0.0, 0.042, 0.0)
		var p_mid: Vector3 = p_start + dir * (hlen * 0.52) + Vector3(0.0, 0.006, 0.0)
		var p_end: Vector3 = p_start + dir * hlen

		var b_pts: Array[Vector3] = [p_start, p_mid, p_end]
		var b_r: Array[float] = [0.017, 0.019, 0.025]
		var b_c: Array[Color] = [stone_base, stone_top, Color(0.56, 0.46, 0.48)]
		var b_g: Array[float] = [0.0, 0.0, 0.0]
		var b_s: Array[float] = [0.0, 0.0, 0.0]
		mb.add_tube(b_pts, b_r, b_c, b_g, b_s, stalk_sides, false, true)

		# Orthonormal frame at corallite cup.
		var ref_v: Vector3 = Vector3.RIGHT if absf(dir.x) < 0.8 else Vector3.FORWARD
		var u_ax: Vector3 = dir.cross(ref_v).normalized()
		var v_ax: Vector3 = dir.cross(u_ax).normalized()

		var tent_count: int = 16 if detailed else 9
		var gold_w: float = head_gold_mix[h]

		for k in range(tent_count):
			var ring_frac: float = 0.32 if (k % 3 == 0) else 0.84
			var ang: float = TAU * float(k) / float(tent_count) + rng.randf_range(-0.18, 0.18)
			var radial: Vector3 = u_ax * cos(ang) + v_ax * sin(ang)
			var t_origin: Vector3 = p_end + radial * (0.019 * ring_frac) - dir * 0.004

			var spread: float = lerpf(0.28, 0.88, ring_frac) + rng.randf_range(-0.10, 0.12)
			var t_dir: Vector3 = (dir * cos(spread) + radial * sin(spread)).normalized()
			var t_len: float = rng.randf_range(0.082, 0.118)
			var droop := Vector3(rng.randf_range(-0.018, 0.018), -0.022 * ring_frac, rng.randf_range(-0.018, 0.018))
			var tip_col: Color = tip_cyan.lerp(tip_gold, clampf(gold_w + rng.randf_range(-0.15, 0.15), 0.0, 1.0))

			var pts: Array[Vector3] = []
			var radii: Array[float] = []
			var cols: Array[Color] = []
			var glows: Array[float] = []
			var sways: Array[float] = []

			for s in range(tent_segs + 1):
				var u: float = float(s) / float(tent_segs)
				var pt: Vector3 = t_origin + t_dir * (t_len * u) + droop * (u * u)
				# Long slender tentacle with a tiny rounded glowing bead at the tip.
				var bead: float = exp(-pow((u - 0.94) / 0.08, 2.0))
				var rad: float = (0.0046 * (1.0 - 0.42 * u) + 0.0032 * bead)
				var col: Color
				if u < 0.72:
					col = tent_dark.lerp(tent_mid, u / 0.72)
				else:
					col = tent_mid.lerp(tip_col, smoothstep(0.72, 0.94, u))
				var glow: float = smoothstep(0.74, 0.92, u)
				var sway_w: float = 0.05 + 0.95 * pow(u, 1.1)

				pts.append(pt)
				radii.append(maxf(rad, 0.0014))
				cols.append(col)
				glows.append(glow)
				sways.append(sway_w)

			mb.add_tube(pts, radii, cols, glows, sways, tent_sides, false, true)

	return mb.build_mesh()


# ---------------------------------------------------------------------------
# 3. Brain Coral (脑珊瑚)
# Domed grooved labyrinthine ridges with contrasting valley/ridge vertex colors.
# ---------------------------------------------------------------------------
static func _add_brain_lobe(
	mb: _MeshBuilder,
	center_xz: Vector2,
	rx: float,
	ry: float,
	rz: float,
	lat_steps: int,
	lon_steps: int,
	phase: float
) -> void:
	var valley_col := Color(0.10, 0.58, 0.52)
	var ridge_col := Color(0.92, 0.62, 0.28)
	var crest_col := Color(0.98, 0.80, 0.52)
	var base_col := Color(0.32, 0.36, 0.32)

	var ring_starts: Array[int] = []
	for i in range(lat_steps + 1):
		var v: float = float(i) / float(lat_steps)
		# Polar angle from base (PI * 0.52 slight tuck) up to apex (0.0).
		var phi: float = lerpf(PI * 0.50, 0.02, v)
		var sin_p: float = sin(phi)
		var cos_p: float = cos(phi)

		var start_i: int = mb.verts.size()
		ring_starts.append(start_i)

		for j in range(lon_steps):
			var theta: float = TAU * float(j) / float(lon_steps)
			var nx: float = sin_p * cos(theta)
			var ny: float = cos_p
			var nz: float = sin_p * sin(theta)

			# Domain-warped labyrinthine meandering ridges!
			var wx: float = nx * 3.8 + phase
			var wz: float = nz * 3.8 - phase * 0.7
			var wy: float = ny * 3.4
			var warp_x: float = wx + 0.68 * sin(wz * 2.3 + wy * 1.9) + 0.32 * cos(wx * 3.7 - wz * 2.1)
			var warp_z: float = wz + 0.68 * cos(wx * 2.4 - wy * 1.7) + 0.32 * sin(wz * 3.5 + wx * 2.2)
			var groove_wave: float = sin(warp_x * 4.4 + cos(warp_z * 3.9) * 1.35)
			var ridge_01: float = 0.5 + 0.5 * groove_wave

			# Fade grooves smoothly near the grounded base edge so y = 0 sits cleanly.
			var groove_mask: float = smoothstep(0.05, 0.24, v)
			var disp: float = (ridge_01 - 0.5) * 0.015 * groove_mask

			var px: float = center_xz.x + nx * (rx + disp)
			var py: float = maxf(0.0, ny * (ry + disp))
			var pz: float = center_xz.y + nz * (rz + disp)
			if i == 0:
				py = 0.0

			var col: Color
			if ridge_01 < 0.45:
				col = valley_col.lerp(ridge_col, smoothstep(0.18, 0.45, ridge_01))
			else:
				col = ridge_col.lerp(crest_col, smoothstep(0.45, 0.92, ridge_01))
			col = base_col.lerp(col, groove_mask)

			# Subtle fluorescent glow in the jade-teal valleys.
			var tip_glow: float = (1.0 - smoothstep(0.15, 0.55, ridge_01)) * 0.74 * groove_mask
			mb.add_vertex(Vector3(px, py, pz), col, tip_glow, 0.0)

	for i in range(lat_steps):
		var r0: int = ring_starts[i]
		var r1: int = ring_starts[i + 1]
		for j in range(lon_steps):
			var jn: int = (j + 1) % lon_steps
			mb.add_quad(r0 + j, r0 + jn, r1 + jn, r1 + j)

	# Cap apex.
	var apex_idx: int = mb.add_vertex(Vector3(center_xz.x, ry, center_xz.y), crest_col, 0.2, 0.0)
	var top_r: int = ring_starts[lat_steps]
	for j in range(lon_steps):
		var jn: int = (j + 1) % lon_steps
		mb.add_tri(apex_idx, top_r + j, top_r + jn)


static func _build_brain_coral(detailed: bool) -> ArrayMesh:
	var mb := _MeshBuilder.new()
	var lat_main: int = 24 if detailed else 10
	var lon_main: int = 40 if detailed else 16
	var lat_sub: int = 16 if detailed else 8
	var lon_sub: int = 28 if detailed else 12

	# Primary boulder dome + nestled secondary lobe for an organic reef silhouette.
	_add_brain_lobe(mb, Vector2(-0.018, 0.0), 0.106, 0.132, 0.098, lat_main, lon_main, 0.35)
	_add_brain_lobe(mb, Vector2(0.068, 0.030), 0.066, 0.084, 0.064, lat_sub, lon_sub, 2.15)
	return mb.build_mesh()


# ---------------------------------------------------------------------------
# 4. Mushroom Coral Cluster (菇珊瑚群)
# Overlapping ruffled wavy discs in vibrant magenta / violet / teal.
# ---------------------------------------------------------------------------
static func _add_mushroom_disc(
	mb: _MeshBuilder,
	stem_base: Vector3,
	disc_center: Vector3,
	disc_normal: Vector3,
	radius: float,
	inner_col: Color,
	outer_col: Color,
	rim_col: Color,
	lobes: int,
	phase: float,
	detailed: bool
) -> void:
	var n_up: Vector3 = disc_normal.normalized()
	var ref_v: Vector3 = Vector3.RIGHT if absf(n_up.x) < 0.85 else Vector3.FORWARD
	var u_ax: Vector3 = n_up.cross(ref_v).normalized()
	var v_ax: Vector3 = n_up.cross(u_ax).normalized()

	# Short fleshy stalk connecting the reef base to the underside of the disc.
	var stalk_sides: int = 8 if detailed else 5
	var stalk_pts: Array[Vector3] = [
		stem_base,
		stem_base.lerp(disc_center, 0.55),
		disc_center - n_up * 0.004,
	]
	var stalk_r: Array[float] = [radius * 0.26, radius * 0.20, radius * 0.24]
	var stalk_col: Color = inner_col.darkened(0.35)
	var stalk_c: Array[Color] = [stalk_col, stalk_col, inner_col]
	var stalk_g: Array[float] = [0.0, 0.0, 0.0]
	var stalk_s: Array[float] = [0.0, 0.06, 0.12]
	mb.add_tube(stalk_pts, stalk_r, stalk_c, stalk_g, stalk_s, stalk_sides, false, false)

	# Ruffled wavy cap disc (top + thin underside rim thickness via radial rings).
	var rings: int = 8 if detailed else 4
	var segs: int = 28 if detailed else 12
	var center_idx: int = mb.add_vertex(disc_center + n_up * 0.006, rim_col.lerp(inner_col, 0.35), 0.72, 0.10)

	var ring_starts: Array[int] = []
	for i in range(1, rings + 1):
		var t: float = float(i) / float(rings)
		var start_i: int = mb.verts.size()
		ring_starts.append(start_i)
		for j in range(segs):
			var ang: float = TAU * float(j) / float(segs)
			var ruffle: float = sin(ang * float(lobes) + phase) * 0.012 * (t * t)
			var sec_wave: float = cos(ang * float(lobes * 2 - 1) - phase * 1.4) * 0.0045 * (t * t * t)
			var rad_mod: float = radius * t * (1.0 + 0.10 * sin(ang * float(lobes) + phase) * t)
			var dome_y: float = -0.010 * (t * t) + 0.005 * sin(t * PI) + ruffle + sec_wave

			var radial_dir: Vector3 = u_ax * cos(ang) + v_ax * sin(ang)
			var pos: Vector3 = disc_center + radial_dir * rad_mod + n_up * dome_y
			if pos.y < 0.003:
				pos.y = 0.003

			var col: Color
			if t < 0.65:
				col = inner_col.lerp(outer_col, t / 0.65)
			else:
				col = outer_col.lerp(rim_col, (t - 0.65) / 0.35)
			# Subtle radial stripe accent.
			var stripe: float = 0.5 + 0.5 * sin(ang * float(lobes * 3))
			col = col.lerp(rim_col, stripe * 0.14 * t)

			var glow: float = smoothstep(0.60, 0.96, t) * 0.88
			var sway_w: float = 0.10 + 0.42 * (t * t)
			mb.add_vertex(pos, col, glow, sway_w)

	# Connect center fan to first ring.
	var first_ring: int = ring_starts[0]
	for j in range(segs):
		var jn: int = (j + 1) % segs
		mb.add_tri(center_idx, first_ring + j, first_ring + jn)

	# Connect concentric rings.
	for i in range(rings - 1):
		var r0: int = ring_starts[i]
		var r1: int = ring_starts[i + 1]
		for j in range(segs):
			var jn: int = (j + 1) % segs
			mb.add_quad(r0 + j, r0 + jn, r1 + jn, r1 + j)


static func _build_mushroom_coral(detailed: bool) -> ArrayMesh:
	var mb := _MeshBuilder.new()

	# Small grounded reef-rock mound at y = 0 supporting the mushroom colony.
	var rock_lat: int = 8 if detailed else 4
	var rock_lon: int = 16 if detailed else 8
	var rock_col_low := Color(0.28, 0.27, 0.30)
	var rock_col_hi := Color(0.40, 0.35, 0.44)
	var r_starts: Array[int] = []
	for i in range(rock_lat + 1):
		var v: float = float(i) / float(rock_lat)
		var phi: float = lerpf(PI * 0.5, 0.05, v)
		var st: int = mb.verts.size()
		r_starts.append(st)
		for j in range(rock_lon):
			var th: float = TAU * float(j) / float(rock_lon)
			var bump: float = 1.0 + 0.12 * sin(th * 3.0 + 0.4) * cos(th * 2.0)
			var px: float = sin(phi) * cos(th) * 0.072 * bump
			var py: float = 0.0 if i == 0 else cos(phi) * 0.046 * bump
			var pz: float = sin(phi) * sin(th) * 0.066 * bump
			mb.add_vertex(Vector3(px, py, pz), rock_col_low.lerp(rock_col_hi, v), 0.0, 0.0)
	for i in range(rock_lat):
		var r0: int = r_starts[i]
		var r1: int = r_starts[i + 1]
		for j in range(rock_lon):
			var jn: int = (j + 1) % rock_lon
			mb.add_quad(r0 + j, r0 + jn, r1 + jn, r1 + j)

	# 7 overlapping ruffled mushroom discs in magenta / violet / teal.
	var specs: Array = [
		{
			"base": Vector3(0.0, 0.036, 0.0),
			"pos": Vector3(0.0, 0.098, 0.0),
			"norm": Vector3(0.05, 1.0, -0.04),
			"rad": 0.064,
			"c0": Color(0.46, 0.10, 0.52),
			"c1": Color(0.84, 0.20, 0.62),
			"c2": Color(1.0, 0.48, 0.84),
			"lobes": 7,
			"phase": 0.2,
		},
		{
			"base": Vector3(0.042, 0.026, 0.022),
			"pos": Vector3(0.066, 0.074, 0.036),
			"norm": Vector3(0.42, 0.88, 0.22),
			"rad": 0.056,
			"c0": Color(0.24, 0.14, 0.62),
			"c1": Color(0.44, 0.26, 0.84),
			"c2": Color(0.22, 0.90, 0.86),
			"lobes": 6,
			"phase": 1.1,
		},
		{
			"base": Vector3(-0.044, 0.024, 0.026),
			"pos": Vector3(-0.068, 0.068, 0.042),
			"norm": Vector3(-0.44, 0.86, 0.26),
			"rad": 0.054,
			"c0": Color(0.08, 0.44, 0.50),
			"c1": Color(0.16, 0.72, 0.70),
			"c2": Color(0.90, 0.42, 0.92),
			"lobes": 6,
			"phase": 2.3,
		},
		{
			"base": Vector3(0.010, 0.024, -0.042),
			"pos": Vector3(0.016, 0.076, -0.068),
			"norm": Vector3(0.10, 0.86, -0.48),
			"rad": 0.052,
			"c0": Color(0.54, 0.12, 0.44),
			"c1": Color(0.90, 0.26, 0.56),
			"c2": Color(0.98, 0.62, 0.78),
			"lobes": 5,
			"phase": 3.4,
		},
		{
			"base": Vector3(-0.038, 0.018, -0.030),
			"pos": Vector3(-0.062, 0.048, -0.050),
			"norm": Vector3(-0.50, 0.78, -0.36),
			"rad": 0.044,
			"c0": Color(0.28, 0.14, 0.66),
			"c1": Color(0.62, 0.24, 0.86),
			"c2": Color(0.30, 0.92, 0.90),
			"lobes": 5,
			"phase": 4.2,
		},
		{
			"base": Vector3(0.044, 0.014, -0.024),
			"pos": Vector3(0.072, 0.042, -0.040),
			"norm": Vector3(0.56, 0.76, -0.30),
			"rad": 0.042,
			"c0": Color(0.10, 0.46, 0.54),
			"c1": Color(0.20, 0.76, 0.78),
			"c2": Color(0.94, 0.50, 0.86),
			"lobes": 5,
			"phase": 5.1,
		},
		{
			"base": Vector3(0.006, 0.014, 0.046),
			"pos": Vector3(0.012, 0.040, 0.076),
			"norm": Vector3(0.08, 0.76, 0.62),
			"rad": 0.040,
			"c0": Color(0.50, 0.12, 0.56),
			"c1": Color(0.86, 0.28, 0.74),
			"c2": Color(0.36, 0.94, 0.88),
			"lobes": 5,
			"phase": 0.8,
		},
	]

	for raw_spec in specs:
		var sp: Dictionary = raw_spec
		_add_mushroom_disc(
			mb,
			sp["base"] as Vector3,
			sp["pos"] as Vector3,
			sp["norm"] as Vector3,
			float(sp["rad"]),
			sp["c0"] as Color,
			sp["c1"] as Color,
			sp["c2"] as Color,
			int(sp["lobes"]),
			float(sp["phase"]),
			detailed
		)

	return mb.build_mesh()


# ---------------------------------------------------------------------------
# 5. Fine Staghorn Coral (精致鹿角珊瑚)
# Multi-tiered organic forked Acropora branches with subtle polyp-tip color gradation.
# ---------------------------------------------------------------------------
static func _add_staghorn_branch(
	mb: _MeshBuilder,
	rng: RandomNumberGenerator,
	start_pos: Vector3,
	dir: Vector3,
	length: float,
	r_start: float,
	r_end: float,
	depth: int,
	max_depth: int,
	detailed: bool
) -> void:
	var segs: int = (6 if depth < max_depth else 5) if detailed else 3
	var sides: int = (7 if depth == 0 else 6) if detailed else 4

	var col_base := Color(0.58, 0.34, 0.34)
	var col_mid := Color(0.88, 0.38, 0.42)
	var col_tip := Color(0.98, 0.90, 0.80)
	var col_tip_cool := Color(0.76, 0.94, 0.98)

	var is_terminal: bool = depth >= max_depth
	var tip_accent: Color = col_tip.lerp(col_tip_cool, rng.randf_range(0.0, 0.45))

	var bend := Vector3(rng.randf_range(-0.18, 0.18), 0.22, rng.randf_range(-0.18, 0.18))
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var cols: Array[Color] = []
	var glows: Array[float] = []
	var sways: Array[float] = []

	var cur_p: Vector3 = start_pos
	var cur_d: Vector3 = dir.normalized()
	var step_len: float = length / float(segs)

	for s in range(segs + 1):
		var u: float = float(s) / float(segs)
		if s > 0:
			cur_d = (cur_d + bend * (0.28 / float(segs))).normalized()
			cur_p = cur_p + cur_d * step_len

		# Subtle bumpy corallite nodules along the branches in detailed mode.
		var nodule: float = (1.0 + 0.10 * sin(u * PI * 4.0 + float(depth))) if detailed else 1.0
		var rad: float = lerpf(r_start, r_end, u) * nodule

		var tier_t: float = (float(depth) + u) / float(max_depth + 1)
		var col: Color
		if tier_t < 0.62:
			col = col_base.lerp(col_mid, tier_t / 0.62)
		else:
			col = col_mid.lerp(tip_accent, smoothstep(0.62, 1.0, tier_t))

		var glow: float = smoothstep(0.55, 0.96, u) * 0.85 if is_terminal else 0.0
		var sway_w: float = clampf(cur_p.y * 0.22, 0.0, 0.08)

		pts.append(cur_p)
		radii.append(maxf(rad, 0.0022))
		cols.append(col)
		glows.append(glow)
		sways.append(sway_w)

	mb.add_tube(pts, radii, cols, glows, sways, sides, false, true)

	if is_terminal:
		return

	# Fork into 2-3 organic sub-branches near the upper part of this segment.
	var fork_count: int = (3 if (depth == 0 and detailed) else 2)
	var ref_v: Vector3 = Vector3.RIGHT if absf(cur_d.x) < 0.85 else Vector3.FORWARD
	var u_ax: Vector3 = cur_d.cross(ref_v).normalized()
	var v_ax: Vector3 = cur_d.cross(u_ax).normalized()
	var base_ang: float = rng.randf_range(0.0, TAU)

	for f in range(fork_count):
		var ang: float = base_ang + TAU * float(f) / float(fork_count) + rng.randf_range(-0.35, 0.35)
		var spread: float = rng.randf_range(0.42, 0.68)
		var radial: Vector3 = u_ax * cos(ang) + v_ax * sin(ang)
		var child_dir: Vector3 = (cur_d * cos(spread) + radial * sin(spread) + Vector3(0.0, 0.26, 0.0)).normalized()

		var attach_idx: int = segs if f < 2 else maxi(1, segs - 1)
		var attach_pos: Vector3 = pts[attach_idx] - cur_d * (r_end * 0.35)
		var child_len: float = length * rng.randf_range(0.66, 0.82)
		var child_r0: float = r_end * rng.randf_range(0.82, 0.96)
		var child_r1: float = child_r0 * rng.randf_range(0.52, 0.68)

		_add_staghorn_branch(
			mb,
			rng,
			attach_pos,
			child_dir,
			child_len,
			child_r0,
			child_r1,
			depth + 1,
			max_depth,
			detailed
		)


static func _build_staghorn_fine(detailed: bool) -> ArrayMesh:
	var mb := _MeshBuilder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5055

	# Encrusting calcareous base plate flush at y = 0.
	var base_sides: int = 16 if detailed else 8
	var base_col := Color(0.52, 0.34, 0.34)
	var base_hi := Color(0.64, 0.38, 0.38)
	var r0: int = mb.verts.size()
	for j in range(base_sides):
		var ang: float = TAU * float(j) / float(base_sides)
		var rad: float = 0.056 * (1.0 + 0.14 * sin(ang * 3.0 + 0.5))
		mb.add_vertex(Vector3(cos(ang) * rad, 0.0, sin(ang) * rad), base_col, 0.0, 0.0)
	var r1: int = mb.verts.size()
	for j in range(base_sides):
		var ang: float = TAU * float(j) / float(base_sides)
		var rad: float = 0.036 * (1.0 + 0.10 * cos(ang * 3.0))
		mb.add_vertex(Vector3(cos(ang) * rad, 0.022, sin(ang) * rad), base_hi, 0.0, 0.0)
	var c_top: int = mb.add_vertex(Vector3(0.0, 0.028, 0.0), base_hi, 0.0, 0.0)
	for j in range(base_sides):
		var jn: int = (j + 1) % base_sides
		mb.add_quad(r0 + j, r0 + jn, r1 + jn, r1 + j)
		mb.add_tri(c_top, r1 + j, r1 + jn)

	# 4 primary trunks fanning out into multi-tiered fine forks.
	var trunk_dirs: Array[Vector3] = [
		Vector3(0.18, 0.96, 0.12).normalized(),
		Vector3(-0.46, 0.82, 0.34).normalized(),
		Vector3(0.48, 0.80, -0.34).normalized(),
		Vector3(-0.18, 0.84, -0.50).normalized(),
	]
	var max_depth: int = 2 if detailed else 1

	for i in range(trunk_dirs.size()):
		var d: Vector3 = trunk_dirs[i]
		var start_p := Vector3(d.x * 0.018, 0.016, d.z * 0.018)
		var t_len: float = rng.randf_range(0.088, 0.108)
		_add_staghorn_branch(mb, rng, start_p, d, t_len, 0.014, 0.0095, 0, max_depth, detailed)

	return mb.build_mesh()
