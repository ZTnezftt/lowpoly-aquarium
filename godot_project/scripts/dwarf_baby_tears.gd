extends RefCounted
class_name DwarfBabyTears

# =============================================================================
# Procedural Foreground Carpet Plant: 矮珍珠草坪 (Hemianthus / Monte Carlo)
# - Supports seamless smooth-min (smin) auto-merging of adjacent patches
# - Strictly clips & conforms to tank inner glass bounds + sculpted sand bed
# - Dual-LOD: crisp low-poly leaf clusters vs dense fine baby-tears rosettes
# =============================================================================

const BASE_RADIUS := 0.175
const WALL_MARGIN := 0.014

static var _preview_cache: Dictionary = {}


static func build(detailed: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "DwarfBabyTears"
	root.set_meta("plant_kind", "dwarf_baby_tears")
	var mi := MeshInstance3D.new()
	mi.name = "CarpetMesh"
	mi.mesh = _get_preview_mesh(detailed)
	root.add_child(mi)
	return root


static func build_merged(
	patches: Array,
	sand_fn: Callable,
	hx: float,
	hz: float,
	detailed: bool = true,
	tidal_drop_x: float = INF
) -> ArrayMesh:
	if patches.is_empty():
		return ArrayMesh.new()
	var max_x := minf(hx - WALL_MARGIN, tidal_drop_x - 0.04) if tidal_drop_x < INF else (hx - WALL_MARGIN)
	var min_x := -hx + WALL_MARGIN
	var min_z := -hz + WALL_MARGIN
	var max_z := hz - WALL_MARGIN

	# Compute tight world XZ bounding box clipped to tank interior
	var bx0 := INF
	var bx1 := -INF
	var bz0 := INF
	var bz1 := -INF
	for p in patches:
		var c: Vector2 = p["pos"]
		var r: float = float(p["radius"]) * 1.18
		bx0 = minf(bx0, c.x - r)
		bx1 = maxf(bx1, c.x + r)
		bz0 = minf(bz0, c.y - r)
		bz1 = maxf(bz1, c.y + r)
	bx0 = clampf(bx0, min_x, max_x)
	bx1 = clampf(bx1, min_x, max_x)
	bz0 = clampf(bz0, min_z, max_z)
	bz1 = clampf(bz1, min_z, max_z)
	if bx1 - bx0 < 0.02 or bz1 - bz0 < 0.02:
		return ArrayMesh.new()

	var step: float = 0.026 if detailed else 0.040
	var gx_n := clampi(ceili((bx1 - bx0) / step), 4, 88)
	var gz_n := clampi(ceili((bz1 - bz0) / step), 4, 60)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c_deep := Color(0.12, 0.34, 0.09)
	var c_mid := Color(0.24, 0.56, 0.13)
	var c_tip := Color(0.45, 0.78, 0.18)

	var stride := gx_n + 1
	var grid_v: Array[Vector3] = []
	var grid_c: Array[Color] = []
	var grid_d: PackedFloat32Array = PackedFloat32Array()
	grid_v.resize(stride * (gz_n + 1))
	grid_c.resize(stride * (gz_n + 1))
	grid_d.resize(stride * (gz_n + 1))

	for iz in range(gz_n + 1):
		var z := lerpf(bz0, bz1, float(iz) / float(gz_n))
		for ix in range(gx_n + 1):
			var x := lerpf(bx0, bx1, float(ix) / float(gx_n))
			var d := _merged_field(x, z, patches)
			# Softly taper down right at the glass walls so it presses neatly against the glass
			var wall_d := minf(minf(x - min_x, max_x - x), minf(z - min_z, max_z - z))
			var wall_env := smoothstep(0.0, 0.032, wall_d)
			var h_off := -0.012
			if d < 1.0:
				var dome := pow(1.0 - d * d, 0.85) * (0.35 + 0.65 * wall_env)
				var undul := 0.005 * sin(x * 26.0 + 0.7) * cos(z * 24.0 - 0.4)
				h_off = -0.010 + (0.035 + undul) * dome
			var sy: float = float(sand_fn.call(x, z)) if sand_fn.is_valid() else 0.0
			var idx := iz * stride + ix
			grid_d[idx] = d
			grid_v[idx] = Vector3(x, sy + h_off, z)
			var t := clampf((h_off + 0.008) / 0.036, 0.0, 1.0)
			grid_c[idx] = c_deep.lerp(c_mid, t)

	for iz in range(gz_n):
		for ix in range(gx_n):
			var a := iz * stride + ix
			var b := a + 1
			var c := a + stride + 1
			var d_i := a + stride
			if grid_d[a] >= 1.0 and grid_d[b] >= 1.0 and grid_d[c] >= 1.0 and grid_d[d_i] >= 1.0:
				continue
			st.set_color(grid_c[a]); st.add_vertex(grid_v[a])
			st.set_color(grid_c[b]); st.add_vertex(grid_v[b])
			st.set_color(grid_c[c]); st.add_vertex(grid_v[c])
			st.set_color(grid_c[a]); st.add_vertex(grid_v[a])
			st.set_color(grid_c[c]); st.add_vertex(grid_v[c])
			st.set_color(grid_c[d_i]); st.add_vertex(grid_v[d_i])

	# Dense miniature baby-tears leaf rosettes clipped strictly inside tank bounds
	var rng := RandomNumberGenerator.new()
	rng.seed = 4108 + patches.size() * 97
	var area := (bx1 - bx0) * (bz1 - bz0)
	var target_rosettes := clampi(int(area * (1450.0 if detailed else 620.0)), 45, 780 if detailed else 320)
	var placed := 0
	var attempts := 0
	while placed < target_rosettes and attempts < target_rosettes * 4:
		attempts += 1
		var lx := rng.randf_range(bx0 + 0.008, bx1 - 0.008)
		var lz := rng.randf_range(bz0 + 0.008, bz1 - 0.008)
		var d := _merged_field(lx, lz, patches)
		if d >= 0.92:
			continue
		var wall_d := minf(minf(lx - min_x, max_x - lx), minf(lz - min_z, max_z - lz))
		if wall_d < 0.012:
			continue
		placed += 1
		var sy: float = float(sand_fn.call(lx, lz)) if sand_fn.is_valid() else 0.0
		var dome := pow(1.0 - d * d, 0.85) * (0.40 + 0.60 * smoothstep(0.0, 0.032, wall_d))
		var base_h := sy - 0.006 + 0.033 * dome
		var leaf_pairs := 3 if detailed else 2
		var base_ang := rng.randf_range(0.0, TAU)
		var leaf_r := rng.randf_range(0.009, 0.016) if detailed else rng.randf_range(0.013, 0.021)
		leaf_r = minf(leaf_r, wall_d * 0.55)
		var stem_h := rng.randf_range(0.005, 0.016)
		var shade := clampf(dome + rng.randf_range(-0.15, 0.22), 0.0, 1.0)
		var col_base := c_deep.lerp(c_mid, shade)
		var col_leaf := c_mid.lerp(c_tip, clampf(shade + 0.22, 0.0, 1.0))

		for p_idx in range(leaf_pairs):
			var ang := base_ang + float(p_idx) * (TAU / float(leaf_pairs)) + rng.randf_range(-0.25, 0.25)
			var dir := Vector3(cos(ang), 0.0, sin(ang))
			var side := Vector3(-dir.z, 0.0, dir.x)
			var root_p := Vector3(lx, base_h + stem_h * (0.4 + 0.3 * float(p_idx)), lz)
			var lift := rng.randf_range(0.003, 0.009)
			var tip_p := root_p + dir * (leaf_r * 1.55) + Vector3(0.0, lift, 0.0)
			var mid_l := root_p + dir * (leaf_r * 0.82) + side * (leaf_r * 0.60) + Vector3(0.0, lift * 0.72, 0.0)
			var mid_r := root_p + dir * (leaf_r * 0.82) - side * (leaf_r * 0.60) + Vector3(0.0, lift * 0.72, 0.0)
			st.set_color(col_base); st.add_vertex(root_p)
			st.set_color(col_leaf); st.add_vertex(mid_l)
			st.set_color(col_leaf); st.add_vertex(tip_p)
			st.set_color(col_base); st.add_vertex(root_p)
			st.set_color(col_leaf); st.add_vertex(tip_p)
			st.set_color(col_leaf); st.add_vertex(mid_r)

	st.generate_normals()
	return st.commit()


static func _smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / maxf(0.001, k), 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)


static func sample_offset(x: float, z: float, patches: Array) -> float:
	if patches.is_empty():
		return 0.0
	var d := _merged_field(x, z, patches)
	if d >= 1.0:
		return 0.0
	var dome := pow(1.0 - d * d, 0.85)
	return maxf(0.0, -0.004 + 0.038 * dome)


static func _merged_field(x: float, z: float, patches: Array) -> float:
	var d := 10.0
	for p in patches:
		var c: Vector2 = p["pos"]
		var r: float = maxf(0.05, float(p["radius"]))
		var rx := r
		var rz := r * 0.86
		var dx := x - c.x
		var dz := z - c.y
		var ang: float = float(p.get("yaw", 0.0))
		var ca := cos(-ang)
		var sa := sin(-ang)
		var lx := dx * ca - dz * sa
		var lz := dx * sa + dz * ca
		# Subtle 3-lobe organic outline so even a single patch feels natural
		var lobe := 1.0 + 0.11 * sin(atan2(lz, lx) * 3.0 + float(p.get("seed", 0)))
		var pd := Vector2(lx / (rx * lobe), lz / (rz * lobe)).length()
		d = _smin(d, pd, 0.24)
	return d


static func set_detailed(root: Node3D, detailed: bool, designer = null) -> void:
	if root == null:
		return
	var mi := root.get_node_or_null("CarpetMesh") as MeshInstance3D
	if mi == null:
		return
	if root.has_meta("carpet_patches") and designer != null:
		var patches: Array = root.get_meta("carpet_patches")
		var tidal_drop := 0.0 if designer.tank_mode == 2 else INF
		mi.mesh = build_merged(
			patches,
			Callable(designer, "get_sand_height_at"),
			designer.sand.sand_w * 0.5,
			designer.sand.sand_d * 0.5,
			detailed,
			tidal_drop
		)
	else:
		mi.mesh = _get_preview_mesh(detailed)


static func _get_preview_mesh(detailed: bool) -> ArrayMesh:
	var key := "fine" if detailed else "low"
	if _preview_cache.has(key):
		return _preview_cache[key] as ArrayMesh
	var single := [{"pos": Vector2.ZERO, "radius": BASE_RADIUS, "yaw": 0.0, "seed": 1}]
	var mesh := build_merged(single, Callable(), 2.0, 2.0, detailed)
	_preview_cache[key] = mesh
	return mesh
