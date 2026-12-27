extends RefCounted
class_name MarineFishShapes

# =============================================================================
# Studio-Grade Sculpted 3D Geometry Builders for 32 Marine Species
# Coordinate convention (matches fish_swim.gdshader & FreshwaterFishPack):
#   - Local -Z : nose / snout (Godot FORWARD)
#   - Local +Z : tail / caudal fin (Godot BACK)
#   - Local +Y : dorsal / top
#   - Local +X : right flank (symmetric across x = 0)
#   - Normalized length: ~1.0 unit (nose ~ -0.48, tail ~ +0.52)
# Surfaces: 0 = Body, 1 = Fins, 2 = Eyes
# =============================================================================


class SurfBuf:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var seams: Array[Vector2i] = []
	# The body owns the analytic cross sections. Fins and eyes sample the same
	# profile in either LOD, independent of the number of tessellation rings.
	var torso: SurfBuf
	var profile: Callable
	var z_range: Vector2
	var exponent: float

	func section_at(z: float) -> Vector4:
		return profile.call(clampf(inverse_lerp(z_range.x, z_range.y, z), 0.0, 1.0))

	func flank_x(z: float, y: float) -> float:
		var q := section_at(z)
		var h := q.y if y >= q.w else q.z
		var t := clampf(absf(y - q.w) / maxf(0.001, h), 0.0, 1.0)
		return q.x * pow(maxf(0.0, 1.0 - pow(t, 2.0 / exponent)), exponent * 0.5)

	func embed_root(p: Vector3) -> Vector3:
		var q := section_at(p.z)
		p.y = q.w + clampf(p.y - q.w, -q.z * 0.72, q.y * 0.72)
		var width := flank_x(p.z, p.y) * 0.86
		p.x = clampf(p.x, -width, width)
		return p

	func close_rings(start: int, rows: int, cols: int) -> void:
		for i in range(rows + 1):
			var first := start + i * (cols + 1)
			verts[first + cols] = verts[first]
			colors[first + cols] = colors[first]
			seams.append(Vector2i(first, first + cols))

	func cap_ring(first: int, cols: int, center: Vector3, reverse: bool) -> void:
		var idx := verts.size()
		verts.append(center)
		colors.append(colors[first])
		uvs.append(uvs[first])
		for j in range(cols):
			indices.append(idx)
			indices.append(first + j + int(reverse))
			indices.append(first + j + int(not reverse))

	func add_grid(rows: int, cols: int, eval_fn: Callable, flip_winding: bool = false) -> void:
		var start: int = verts.size()
		for i: int in range(rows + 1):
			var u: float = float(i) / float(rows)
			for j: int in range(cols + 1):
				var v: float = float(j) / float(cols)
				var s: Array = eval_fn.call(u, v)
				verts.append(s[0] as Vector3)
				colors.append(s[1] as Color)
				uvs.append(s[2] as Vector2)
		var stride: int = cols + 1
		for i: int in range(rows):
			for j: int in range(cols):
				var a: int = start + i * stride + j
				var b: int = a + 1
				var c: int = a + stride
				var d: int = c + 1
				if flip_winding:
					indices.append(a); indices.append(c); indices.append(d)
					indices.append(a); indices.append(d); indices.append(b)
				else:
					indices.append(a); indices.append(b); indices.append(d)
					indices.append(a); indices.append(d); indices.append(c)

	# Asymmetric lofted fish torso: profile_fn(u) -> Vector4(half_w, half_up, half_dn, y_center)
	func add_fish_body(
		rows: int, cols: int,
		z_front: float, z_back: float,
		profile_fn: Callable,
		color_fn: Callable,
		boxiness: float = 1.0
	) -> void:
		z_range = Vector2(z_front, z_back)
		exponent = boxiness
		profile = func(u: float) -> Vector4:
			var q: Vector4 = profile_fn.call(u)
			# Preserve a narrow caudal peduncle instead of pinching to a point.
			q.x = maxf(q.x, 0.014)
			q.y = maxf(q.y, 0.024 if u > 0.8 else 0.012)
			q.z = maxf(q.z, 0.024 if u > 0.8 else 0.012)
			return q
		var start := verts.size()
		var eval_fn: Callable = func(u: float, v: float) -> Array:
			var z: float = lerpf(z_front, z_back, u)
			var prof: Vector4 = section_at(z)
			var theta: float = v * TAU
			var st: float = sin(theta)
			var ct: float = cos(theta)
			# Superellipse cross-section for beveled boxfish (boxiness < 1.0)
			if boxiness < 0.999:
				st = signf(st) * pow(absf(st), boxiness)
				ct = signf(ct) * pow(absf(ct), boxiness)
			var sx: float = st * prof.x
			var sy: float = (prof.y if ct >= 0.0 else prof.z) * ct + prof.w
			var col: Color = color_fn.call(u, v, Vector3(sx, sy, z), ct) as Color
			# Subtle gill-cover crease shadow around u = 0.24
			var gill := exp(-pow((u - 0.24) / 0.022, 2.0)) * clampf(absf(st) - 0.2, 0.0, 1.0)
			col = col.darkened(gill * 0.14)
			return [Vector3(sx, sy, z), col, Vector2(u, v)]
		add_grid(rows, cols, eval_fn)
		close_rings(start, rows, cols)
		cap_ring(start, cols, Vector3(0, section_at(z_front).w, z_front), true)
		cap_ring(start + rows * (cols + 1), cols, Vector3(0, section_at(z_back).w, z_back), false)

	# Curved sculpted fin blade with embedded base & gentle camber; UV.x=0 root->1 tip, UV.y=0->1 span
	func add_curved_fin(
		span_segs: int, chord_segs: int,
		root_fn: Callable, tip_fn: Callable,
		color_fn: Callable,
		camber: float = 0.004,
		embed: float = 0.84,
		curve_z: float = 0.012
	) -> void:
		var eval_fn: Callable = func(u: float, v: float) -> Array:
			var p0: Vector3 = root_fn.call(v) as Vector3
			var p1: Vector3 = tip_fn.call(v) as Vector3
			if torso != null and torso.profile.is_valid():
				p0 = torso.embed_root(p0)
			elif embed < 0.999:
				p0 = Vector3(p0.x * embed, p0.y * embed, p0.z)
			var p: Vector3 = p0.lerp(p1, u)
			p.z += curve_z * sin(v * PI) * u * u
			if camber != 0.0:
				p.x += sin(u * PI) * camber
			var col: Color = color_fn.call(u, v) as Color
			# Darken root subtly for crisp fin-to-body grounding
			col = col.darkened((1.0 - u) * 0.14)
			return [p, col, Vector2(u, v)]
		add_grid(maxi(2, chord_segs), maxi(3, span_segs), eval_fn, false)

	func add_ellipsoid(center: Vector3, radii: Vector3, rows: int, cols: int, color_fn: Callable, rot: Vector3 = Vector3.ZERO) -> void:
		var b := Basis.from_euler(rot) if rot != Vector3.ZERO else Basis.IDENTITY
		var eval_fn: Callable = func(u: float, v: float) -> Array:
			var lat: float = PI * (0.5 - (1.0 + u * (rows - 2)) / rows)
			var lon: float = v * TAU
			var dir := Vector3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))
			var local_p := Vector3(dir.x * radii.x, dir.y * radii.y, dir.z * radii.z)
			var pos: Vector3 = center + (b * local_p)
			var col: Color = color_fn.call(dir) as Color
			return [pos, col, Vector2(dir.z, dir.y)]
		var start := verts.size()
		# One vertex per pole, including the projected iris UV.
		add_grid(rows - 2, cols, eval_fn)
		close_rings(start, rows - 2, cols)
		for end in 2:
			var dir := Vector3.DOWN if end else Vector3.UP
			cap_ring(start + end * (rows - 2) * (cols + 1), cols, center + b * dir * radii.y, end == 0)
			colors[-1] = color_fn.call(dir)
			uvs[-1] = Vector2(0.0, dir.y)

	# Parallel-transport tube: ZERO twisting or pinching on curved seahorses, shells & tentacles!
	func add_smooth_tube(
		segs_len: int, segs_rad: int,
		path_fn: Callable, radius_fn: Callable,
		color_fn: Callable,
		scale_xy: Vector2 = Vector2.ONE,
		cap_start: bool = false, cap_end: bool = true
	) -> void:
		var centers: Array[Vector3] = []
		var tangents: Array[Vector3] = []
		for i: int in range(segs_len + 1):
			centers.append(path_fn.call(float(i) / float(segs_len)) as Vector3)
		for i: int in range(segs_len + 1):
			var p0: Vector3 = centers[maxi(0, i - 1)]
			var p1: Vector3 = centers[mini(segs_len, i + 1)]
			var t: Vector3 = (p1 - p0).normalized()
			if t.is_zero_approx():
				t = Vector3(0.0, 0.0, 1.0)
			tangents.append(t)
		var prev_n := Vector3.ZERO
		var normals_f: Array[Vector3] = []
		var binormals_f: Array[Vector3] = []
		for i: int in range(segs_len + 1):
			var t: Vector3 = tangents[i]
			var n: Vector3
			if i == 0:
				var ref_up := Vector3.UP if absf(t.y) < 0.90 else Vector3.RIGHT
				n = ref_up.cross(t).normalized()
			else:
				n = prev_n - t * prev_n.dot(t)
				if n.length_squared() < 1e-6:
					var ref_up2 := Vector3.UP if absf(t.y) < 0.90 else Vector3.RIGHT
					n = ref_up2.cross(t).normalized()
				else:
					n = n.normalized()
			prev_n = n
			normals_f.append(n)
			binormals_f.append(t.cross(n).normalized())
		var start_idx := verts.size()
		var eval_fn: Callable = func(u: float, v: float) -> Array:
			var idx: int = clampi(int(round(u * float(segs_len))), 0, segs_len)
			var c: Vector3 = centers[idx]
			var n: Vector3 = normals_f[idx]
			var bn: Vector3 = binormals_f[idx]
			var a: float = v * TAU
			var r: float = float(radius_fn.call(u))
			var pos: Vector3 = c + (n * (cos(a) * r * scale_xy.x) + bn * (sin(a) * r * scale_xy.y))
			var col: Color = color_fn.call(u, v) as Color
			return [pos, col, Vector2(u, v)]
		add_grid(segs_len, segs_rad, eval_fn, true)
		close_rings(start_idx, segs_len, segs_rad)
		if cap_start:
			cap_ring(start_idx, segs_rad, centers[0], false)
		if cap_end:
			cap_ring(start_idx + segs_len * (segs_rad + 1), segs_rad, centers[-1], true)

	func add_eye_pair(pos: Vector3, radius: float, iris_col: Color, detailed: bool, yaw := 0.0) -> void:
		var rows := 10 if detailed else 6
		var cols := 16 if detailed else 8
		if torso != null and torso.profile.is_valid():
			var q := torso.section_at(pos.z)
			pos.y = minf(pos.y, q.w + q.y * 0.65)
			pos.x = torso.flank_x(pos.z, pos.y) - radius * 0.12
		for sx: float in [-1.0, 1.0]:
			var ep := Vector3(pos.x * sx, pos.y, pos.z)
			add_ellipsoid(ep, Vector3(radius * 0.90, radius, radius), rows, cols, func(_d: Vector3) -> Color: return iris_col, Vector3(0,yaw*sx,0))

	func commit_to(mesh: ArrayMesh, mat: Material) -> void:
		if verts.is_empty() or indices.is_empty():
			return
		var normals := PackedVector3Array()
		normals.resize(verts.size())
		# A tapered blade may converge at a single tip. Drop collapsed faces
		# before uploading and before computing area-weighted vertex normals.
		var keep := 0
		for i: int in range(0, indices.size(), 3):
			var ia: int = indices[i]
			var ib: int = indices[i + 1]
			var ic: int = indices[i + 2]
			var fn: Vector3 = (verts[ic] - verts[ia]).cross(verts[ib] - verts[ia])
			if fn.length_squared() <= 1e-20:
				continue
			indices[keep] = ia
			indices[keep+1] = ib
			indices[keep+2] = ic
			keep += 3
			normals[ia] += fn
			normals[ib] += fn
			normals[ic] += fn
		indices.resize(keep)
		for pair in seams:
			normals[pair.x] += normals[pair.y]
			normals[pair.y] = normals[pair.x]
		for i: int in range(normals.size()):
			var n: Vector3 = normals[i]
			normals[i] = n.normalized() if n.length_squared() > 1e-20 else Vector3.UP
		var linear_cols := PackedColorArray()
		linear_cols.resize(colors.size())
		for i: int in range(colors.size()):
			linear_cols[i] = colors[i].srgb_to_linear()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = linear_cols
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		var idx: int = mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(idx, mat)


# =============================================================================
# Smoothstep Helper & Dispatch for All 32 Marine Species
# =============================================================================
static func _ss(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func build_species(id: String, body_buf: SurfBuf, fin_buf: SurfBuf, eye_buf: SurfBuf, detailed: bool) -> void:
	fin_buf.torso = body_buf
	eye_buf.torso = body_buf
	match id:
		"emperor_angelfish": _build_emperor_angelfish(body_buf, fin_buf, eye_buf, detailed)
		"moorish_idol": _build_moorish_idol(body_buf, fin_buf, eye_buf, detailed)
		"copperband_butterfly": _build_copperband(body_buf, fin_buf, eye_buf, detailed)
		"lionfish": _build_lionfish(body_buf, fin_buf, eye_buf, detailed)
		"boxfish": _build_boxfish(body_buf, fin_buf, eye_buf, detailed, false)
		"firefish_goby": _build_firefish(body_buf, fin_buf, eye_buf, detailed)
		"purple_anthias": _build_anthias(body_buf, fin_buf, eye_buf, detailed)
		"blue_green_chromis": _build_chromis(body_buf, fin_buf, eye_buf, detailed)
		"garibaldi": _build_garibaldi(body_buf, fin_buf, eye_buf, detailed)
		"seahorse": _build_seahorse(body_buf, fin_buf, eye_buf, detailed, false)
		"leafy_seadragon": _build_seahorse(body_buf, fin_buf, eye_buf, detailed, true)
		"kelp_rockfish": _build_rockfish(body_buf, fin_buf, eye_buf, detailed)
		"blue_parrotfish": _build_parrotfish(body_buf, fin_buf, eye_buf, detailed)
		"spotted_box_puffer": _build_boxfish(body_buf, fin_buf, eye_buf, detailed, true)
		"green_moray": _build_serpent(body_buf, fin_buf, eye_buf, detailed, "moray")
		"pipefish": _build_serpent(body_buf, fin_buf, eye_buf, detailed, "pipe")
		"manta_ray": _build_manta_ray(body_buf, fin_buf, eye_buf, detailed)
		"green_sea_turtle": _build_sea_turtle(body_buf, fin_buf, eye_buf, detailed)
		"blacktip_shark": _build_shark(body_buf, fin_buf, eye_buf, detailed, "blacktip")
		"hammerhead_shark": _build_shark(body_buf, fin_buf, eye_buf, detailed, "hammerhead")
		"sailfish": _build_sailfish(body_buf, fin_buf, eye_buf, detailed)
		"bluefin_tuna": _build_pelagic_torpedo(body_buf, fin_buf, eye_buf, detailed, "tuna")
		"mahi_mahi": _build_pelagic_torpedo(body_buf, fin_buf, eye_buf, detailed, "mahi")
		"ocean_sunfish": _build_sunfish(body_buf, fin_buf, eye_buf, detailed)
		"anglerfish": _build_anglerfish(body_buf, fin_buf, eye_buf, detailed)
		"oarfish": _build_serpent(body_buf, fin_buf, eye_buf, detailed, "oar")
		"vampire_squid": _build_cephalopod(body_buf, fin_buf, eye_buf, detailed, "vampire")
		"dumbo_octopus": _build_cephalopod(body_buf, fin_buf, eye_buf, detailed, "dumbo")
		"nautilus": _build_nautilus(body_buf, fin_buf, eye_buf, detailed)
		"lanternfish": _build_deep_minnow(body_buf, fin_buf, eye_buf, detailed, "lantern")
		"flashlight_fish": _build_deep_minnow(body_buf, fin_buf, eye_buf, detailed, "flashlight")
		"ghost_catshark": _build_shark(body_buf, fin_buf, eye_buf, detailed, "ghost")
		_: _build_chromis(body_buf, fin_buf, eye_buf, detailed)


# =============================================================================
# Shared Anatomical Fin Helpers
# =============================================================================
static func _pectorals(f: SurfBuf, x: float, y: float, z: float, span: float, chord: float, col_a: Color, col_b: Color, det: bool) -> void:
	for sx: float in [-1.0, 1.0]:
		f.add_curved_fin(7 if det else 4, 4 if det else 2,
			func(v: float) -> Vector3: return Vector3(x * sx, y - 0.025 * v, z + chord * 0.42 * v),
			func(v: float) -> Vector3:
				var arc := sin(v * PI)
				return Vector3((x + span * (0.45 + 0.48 * arc)) * sx, y - v * minf(chord*1.1,0.093) + 0.012 * arc, z + chord * (1.32 + 0.58 * arc - 0.46 * v)),
			func(u: float, v: float) -> Color: return col_a.darkened(0.22).lerp(col_b, u * (1.0 - 0.32 * v)), 0.0, 0.88, 0.008)


static func _pelvics(f: SurfBuf, x: float, y: float, z: float, drop: float, sweep_z: float, col_a: Color, col_b: Color, det: bool) -> void:
	for sx: float in [-1.0, 1.0]:
		f.add_curved_fin(5 if det else 3, 3 if det else 2,
			func(v: float) -> Vector3: return Vector3(x * sx, y, z + v * 0.045),
			func(v: float) -> Vector3: return Vector3((x + 0.025 + 0.02 * v) * sx, y - drop * (1.0 - v * 0.73), z + sweep_z * (1.0 + 0.24*sin(PI*v)) + v * 0.012),
			func(u: float, _v: float) -> Color: return col_a.lerp(col_b, u), 0.0, 0.88, 0.006)


# A fork has a convex leading edge and a separate concave trailing edge.
# Interpolating all rays from a single point collapses long lobes to wires.
static func _caudal(f: SurfBuf, z_root: float, z_tip: float, h_root: float, h_tip: float, fork_depth: float, col_a: Color, col_b: Color, det: bool) -> void:
	if fork_depth >= 0.10:
		f.add_grid(6 if det else 3, 24 if det else 12, func(u: float, v: float) -> Array:
			var t := 2.0 * v - 1.0
			var edge := absf(t)
			var front := lerpf(z_root, z_tip, pow(edge, 1.96))
			var back := z_tip - minf(fork_depth, (z_tip - z_root) * 0.65) * (1.0 - pow(edge, 1.72))
			var col := col_a.lerp(col_b, 0.25 * edge + 0.75 * u)
			return [Vector3(0, t * h_tip, lerpf(front, back, u)), col, Vector2(u, v)])
		return
	f.add_curved_fin(16 if det else 8, 6 if det else 3,
		func(v: float) -> Vector3: return Vector3(0.0, (v * 2.0 - 1.0) * h_root, z_root),
		func(v: float) -> Vector3:
			var t := v * 2.0 - 1.0
			var edge := absf(t)
			var fork := (1.0 - pow(edge, 1.75)) * maxf(fork_depth, 0.0)
			return Vector3(0.0, t * h_tip, z_tip - fork - 0.052 * pow(edge, 5.0)),
		func(u: float, v: float) -> Color:
			return col_a.lerp(col_b, clampf(u * 0.78 + absf(v * 2.0 - 1.0) * 0.25, 0.0, 1.0)), 0.003, 1.0, 0.008)


# Tapered dorsal and anal fins follow the contour rather than a horizontal strip.
static func _median(f: SurfBuf, start: float, end: float, height: float, sweep: float, base: Color, tip: Color, det: bool, spines := 0) -> void:
	var side := signf(height)
	var root := func(v: float) -> Vector3:
		var z := lerpf(start, end, v)
		var q := f.torso.section_at(z)
		return Vector3(0, q.w + (q.y if side > 0 else -q.z), z)
	f.add_curved_fin(maxi(16 if det else 8, 2 * spines), 5 if det else 3, root,
		func(v: float) -> Vector3:
			var p: Vector3 = root.call(v)
			var arc := pow(maxf(0.0, sin(v * PI)), 0.68)
			var rim := 1.0 - absf(sin(v * PI * spines)) * 0.17
			p.y += height * (0.3 + 0.7 * arc) * rim
			p.z += sweep * (0.38 + 0.62 * v + 0.28 * arc)
			return p,
		func(u: float, _v: float) -> Color: return base.lerp(tip, u * u), 0.002)


# =============================================================================
# Zone 0: Coral Reef (珊瑚浅礁, 8)
# =============================================================================
static func _build_emperor_angelfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var royal := Color("123ba6")
	var gold := Color("f7cf38")
	var mask := Color("0a1530")
	var rim := Color("3cd6f5")
	b.add_fish_body(32 if det else 14, 22 if det else 10, -0.46, 0.31,
		func(u: float) -> Vector4:
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.76) * PI)
			var ped := _ss(0.75, 1.0, u)
			return Vector4(0.088 * s + 0.012 * ped, 0.31 * s + 0.032 * ped, 0.29 * s + 0.030 * ped, 0.0),
		func(_u: float, _v: float, _p: Vector3, _ct: float) -> Color: return royal)

	f.add_curved_fin(16 if det else 6, 6 if det else 3,
		func(v: float) -> Vector3: return Vector3(0.0, 0.28 * sin(lerpf(0.20, 0.94, v) * PI), lerpf(-0.28, 0.29, v)),
		func(v: float) -> Vector3: return Vector3(0.0, lerpf(0.22, 0.38, sin(v * PI)) + 0.08 * v * v, lerpf(-0.22, 0.45, v)),
		func(u: float, _v: float) -> Color: return royal.lerp(gold, _ss(0.15, 0.90, u)))
	f.add_curved_fin(12 if det else 5, 5 if det else 2,
		func(v: float) -> Vector3: return Vector3(0.0, -0.26 * sin(lerpf(0.30, 0.94, v) * PI), lerpf(-0.15, 0.29, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -lerpf(0.22, 0.35, sin(v * PI)) - 0.05 * v, lerpf(-0.08, 0.43, v)),
		func(u: float, _v: float) -> Color: return royal.lerp(rim, u))
	_caudal(f, 0.28, 0.49, 0.085, 0.20, -0.05, gold, Color("ffa822"), det)
	_pectorals(f, 0.068, -0.06, -0.18, 0.14, 0.09, rim, gold, det)
	_pelvics(f, 0.025, -0.22, -0.16, 0.12, 0.09, mask, gold, det)
	e.add_eye_pair(Vector3(0.052, 0.055, -0.31), 0.028, Color("d8eef8"), det)


static func _build_moorish_idol(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var white := Color("f5f3ec")
	var blk := Color("12161c")
	var gold := Color("f2b222")
	b.add_fish_body(32 if det else 14, 20 if det else 10, -0.47, 0.34,
		func(u: float) -> Vector4:
			var snout := (1.0 - _ss(0.0, 0.20, u))
			var body_u := _ss(0.095, 1.0, u)
			var s := sin(pow(clampf(body_u, 0.0, 1.0), 0.80) * PI)
			return Vector4(0.074 * s + 0.018 * snout, 0.33 * s + 0.024 * snout, 0.30 * s + 0.018 * snout, -0.02 * snout),
		func(_u: float, _v: float, _p: Vector3, _ct: float) -> Color: return white)

	# A tapering pennant curls past the tail independently of the short dorsal.
	_median(f,-0.095,0.275,0.102,0.104,gold,blk,det)
	f.add_grid(24 if det else 12,6 if det else 3,func(u: float,v: float) -> Array:
		var w := 0.076*pow(1-u,2.45)+0.003
		var p := Vector3(0.039*u*sin(u*TAU),0.071+0.463*sin(u*PI*0.76),-0.17+0.729*pow(u,1.58))
		p.y += 0.053*u*sin(u*TAU)
		p += Vector3(0,-u,1-u)*w*(2*v-1)
		return [p,white.lerp(gold,0.46*(1-u)*v),Vector2(u,v)])
	f.add_curved_fin(10 if det else 5, 5 if det else 2,
		func(v: float) -> Vector3: return Vector3(0.0, -0.25 * sin(lerpf(0.32, 0.92, v) * PI), lerpf(-0.14, 0.28, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -lerpf(0.26, 0.40, sin(v * PI)), lerpf(-0.06, 0.39, v)),
		func(_u: float, v: float) -> Color: return white.lerp(blk, _ss(0.35, 0.55, v)))
	_caudal(f, 0.31, 0.50, 0.075, 0.23, 0.06, blk, Color("2a323c"), det)
	_pectorals(f, 0.048, -0.06, -0.18, 0.13, 0.08, gold, white, det)
	_pelvics(f, 0.020, -0.24, -0.14, 0.15, 0.08, blk, white, det)
	e.add_eye_pair(Vector3(0.042, 0.082, -0.27), 0.025, Color("f0e8d0"), det)


static func _build_copperband(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var white := Color("f7f6f0")
	var copper := Color("e27020")
	b.add_fish_body(34 if det else 14, 20 if det else 10, -0.48, 0.33,
		func(u: float) -> Vector4:
			# Single seamless loft with graceful concave forehead tapering to forceps beak
			var beak := 1.0 - _ss(0.0, 0.24, u)
			var bu := _ss(0.12, 1.0, u)
			var s := sin(pow(clampf(bu, 0.0, 1.0), 0.80) * PI)
			var hw := maxf(0.011, 0.066 * s + 0.012 * beak)
			var hh := maxf(0.015, 0.30 * s + 0.014 * beak)
			return Vector4(hw, hh, hh * 0.96, -0.015 * beak),
		func(_u: float, _v: float, _p: Vector3, _ct: float) -> Color: return white)

	f.add_curved_fin(14 if det else 6, 5 if det else 2,
		func(v: float) -> Vector3: return Vector3(0.0, 0.26 * sin(v * PI), lerpf(-0.20, 0.29, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.34 * sin(v * PI) + 0.06, lerpf(-0.15, 0.38, v)),
		func(u: float, v: float) -> Color: return white.lerp(copper, u * 0.72 + (0.18 if v > 0.65 else 0.0)))
	f.add_curved_fin(12 if det else 5, 4 if det else 2,
		func(v: float) -> Vector3: return Vector3(0.0, -0.25 * sin(v * PI), lerpf(-0.10, 0.29, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.32 * sin(v * PI) - 0.05, lerpf(-0.08, 0.36, v)),
		func(u: float, _v: float) -> Color: return white.lerp(copper, u * 0.72))
	_caudal(f, 0.30, 0.46, 0.075, 0.16, -0.03, white, Color("f0c690"), det)
	_pectorals(f, 0.052, -0.06, -0.14, 0.12, 0.07, white, copper, det)
	_pelvics(f, 0.020, -0.21, -0.11, 0.10, 0.06, white, copper, det)
	e.add_eye_pair(Vector3(0.044, 0.055, -0.27), 0.025, Color("f2d06b"), det)


static func _build_lionfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var cream := Color("f2e4d0")
	var maroon := Color("94241c")
	b.add_fish_body(32 if det else 16,20 if det else 10,-0.47,0.34,
		func(u: float) -> Vector4:
			var s := pow(maxf(0,sin(pow(u,0.72)*PI)),0.86)
			var chin := _ss(0.17,0,u)
			return Vector4(0.135*s+0.023*chin,0.18*s,0.158*s+0.026*chin,-0.047*chin+0.017*s),
		func(_u: float,_v: float,_p: Vector3,h: float) -> Color: return maroon.lerp(cream,0.47*_ss(-0.1,-1,h)))
	# A graduated crown. Webbing grows from each ray and ends well
	# below its free tip. The first rays point forward, the last sweep back.
	var ray := func(u: float,v: float) -> Vector3:
		var z := -0.285+0.486*v
		var h := b.section_at(z).y
		var l := 0.12+0.178*sin(PI*pow(v,0.62))
		var sweep := (v-0.28)*0.36
		return Vector3(0.019*sin(v*TAU*3)*u,h*0.78+u*l,z+sweep*u+0.071*u*u)
	var stripe := func(u: float,v: float) -> Color:
		var s := sin(19*u+v*3.7)
		return maroon.lerp(cream,_ss(-0.04,0.22,s)*0.89).lerp(cream,_ss(0.85,1,u))
	f.add_grid(6 if det else 3,40 if det else 20,func(u: float,v: float) -> Array:
		var t := u*(0.71-0.21*absf(sin(10*PI*v)))
		return [ray.call(t,v),stripe.call(t,v),Vector2(u,v)])
	for i in 11:
		var k := i/10.0
		f.add_smooth_tube(9 if det else 5,5 if det else 4,
			func(u: float) -> Vector3: return ray.call(u,k),
			func(u: float) -> float: return lerpf(0.009,0.001,u),
			func(u: float,_v: float) -> Color: return stripe.call(u,k))
	# Eyebrow cirri and paired chin tassels.
	for sx: float in [-1.0,1.0]:
		for brow in [true,false]:
			var base := Vector3(0.063*sx,0.069,-0.32) if brow else Vector3(0.03*sx,-0.053,-0.405)
			f.add_grid(12 if det else 6,4,func(u: float,v: float) -> Array:
				var w := (v-0.5)*0.042*sin(PI*u)*(1.0+0.45*cos(u*TAU*3.0))
				var p := base+Vector3(sx*0.041*u,(0.148 if brow else -0.107)*u,w-0.035*sin(u*PI)+0.045*u*u)
				return [p,stripe.call(u,0.48),Vector2(u,v)])
	# Fanned pectorals with long, individually striped free rays.
	for sx: float in [-1.0, 1.0]:
		var root := func(v: float) -> Vector3: return Vector3(0.087*sx, 0.01-0.085*v, -0.21+0.09*v)
		var tip := func(v: float) -> Vector3:
			var arc := sin(v*PI)
			var tips := 0.07*absf(sin(v*PI*9))
			return Vector3(sx*(0.35+0.13*arc-tips),0.167-0.463*v,0.224-0.298*v+0.164*arc-tips)
		f.add_curved_fin(36 if det else 18, 6 if det else 3, root, tip,
			func(u: float, v: float) -> Color: return cream.lerp(maroon, 0.35 + 0.25*cos(u*18.0 + 3.0*v)), 0.0, 1.0, 0.0)
		for i in 10:
			var k := float(i) / 9.0
			var p0: Vector3 = root.call(k)
			var p1: Vector3 = tip.call(k)
			f.add_smooth_tube(10 if det else 6, 5 if det else 3,
				func(u: float) -> Vector3: return p0.lerp(p1,u*(1.13+0.07*sin(PI*k)))+Vector3(0,0.018*sin(PI*u),0),
				func(u: float) -> float: return lerpf(0.009, 0.002, u),
				func(u: float, _v: float) -> Color: return maroon.lerp(cream, _ss(-0.1,0.1,cos(22.0*u))))
	_caudal(f, 0.31, 0.52, 0.065, 0.17, -0.04, cream, maroon, det)
	_median(f, 0.04, 0.24, -0.12, 0.10, maroon, cream, det, 4)
	e.add_eye_pair(Vector3(0.072, 0.067, -0.321), 0.033, Color("f0c65d"), det)


static func _build_boxfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, is_puffer: bool) -> void:
	var base_c := Color("2b2424") if is_puffer else Color("f5c822")
	var spot_c := Color("b6cee0") if is_puffer else Color("926428")
	var belly_c := Color("dfd5be") if is_puffer else Color("fff09e")
	b.add_fish_body(28 if det else 12, 22 if det else 12, -0.40, 0.28,
		func(u: float) -> Vector4:
			var s := pow(maxf(0.0, sin(u * PI)), 0.46 if is_puffer else 0.25) * (1.0 - 0.42 * _ss(0.68,1.0,u))
			var ped := _ss(0.80, 1.0, u)
			if is_puffer:
				return Vector4(0.22 * s + 0.03 * ped, 0.21 * s + 0.03 * ped, 0.20 * s + 0.03 * ped, 0.0)
			return Vector4(0.175 * s + 0.025 * ped, 0.175 * s + 0.025 * ped, 0.175 * s + 0.025 * ped, 0.0),
		func(_u: float, _v: float, _p: Vector3, ct: float) -> Color:
			return belly_c.lerp(base_c, _ss(-0.9, -0.4, ct)),
		1.0 if is_puffer else 0.56)
	_pectorals(f, 0.17, -0.02, -0.10, 0.13, 0.09, base_c.lightened(0.2), Color("f8f2d8"), det)
	_median(f, 0.035, 0.18, 0.115, 0.08, base_c, spot_c, det)
	_median(f, 0.045, 0.19, -0.088, 0.08, base_c, belly_c, det)
	_caudal(f, 0.26, 0.49, 0.058, 0.15, -0.04, base_c, spot_c, det)
	e.add_eye_pair(Vector3(0.115, 0.075, -0.28), 0.036, Color("f0e0a0") if not is_puffer else Color("b8e6f0"), det)


static func _build_firefish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var ivory := Color("f8f5ec")
	var flame := Color("f04e22")
	var violet := Color("9a4bd8")
	b.add_fish_body(28 if det else 12, 18 if det else 10, -0.46, 0.36,
		func(u: float) -> Vector4:
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.68) * PI)
			return Vector4(0.068 * s, 0.112 * s, 0.104 * s, 0.0),
		func(u: float, _v: float, p: Vector3, _ct: float) -> Color:
			if u < 0.20 and p.y > 0.015: return violet.lerp(ivory, _ss(0.10, 0.20, u))
			return ivory.lerp(flame, _ss(0.40, 0.78, u)))
	f.add_curved_fin(8, 8 if det else 4,
		func(v: float) -> Vector3: return Vector3(0, 0.075, lerpf(-0.255, -0.145, v)),
		func(v: float) -> Vector3: return Vector3(0, 0.48 - 0.32 * pow(v, 2.2), -0.118 + v * 0.052),
		func(u: float, _v: float) -> Color: return ivory.lerp(flame, u*u))
	_median(f, -0.105, 0.265, 0.087, 0.068, flame, Color("ffbe33"), det)
	_median(f, 0.01, 0.265, -0.088, 0.069, flame, Color("d62228"), det)
	_caudal(f, 0.33, 0.54, 0.052, 0.135, -0.03, flame, Color("ffd244"), det)
	_pectorals(f, 0.055, -0.02, -0.18, 0.11, 0.06, ivory, Color("f8d6c0"), det)
	e.add_eye_pair(Vector3(0.042, 0.032, -0.32), 0.024, Color("d4c4f4"), det)


static func _build_anthias(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var mag := Color("d63aa4")
	var amber := Color("f89c32")
	b.add_fish_body(28 if det else 12, 18 if det else 10, -0.46, 0.30,
		func(u: float) -> Vector4:
			var s := pow(maxf(0.0, sin(pow(u, 0.72) * PI)), 0.81)
			return Vector4(0.076 * s, 0.165 * s, 0.152 * s, 0.0),
		func(_u: float, _v: float, p: Vector3, _ct: float) -> Color:
			return amber.lerp(mag, _ss(-0.08, 0.14, p.y)))
	_median(f, -0.24, 0.22, 0.092, 0.10, mag, Color("ff94c2"), det, 8)
	_median(f, -0.04, 0.21, -0.086, 0.10, amber, mag, det)
	_caudal(f, 0.27, 0.56, 0.058, 0.25, 0.23, mag, amber, det)
	_pectorals(f, 0.06, -0.04, -0.18, 0.12, 0.07, amber, Color("ffb8e2"), det)
	_pelvics(f, 0.022, -0.12, -0.12, 0.09, 0.08, amber, mag, det)
	e.add_eye_pair(Vector3(0.046, 0.036, -0.31), 0.026, Color("ffe2a8"), det)


static func _build_chromis(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var cyan := Color("20d4cf")
	var sea_green := Color("2cb290")
	var belly := Color("d6fbfa")
	b.add_fish_body(28 if det else 12, 18 if det else 10, -0.46, 0.29,
		func(u: float) -> Vector4:
			var s := pow(maxf(0.0, sin(pow(u, 0.72) * PI)), 0.81)
			return Vector4(0.076 * s, 0.172 * s, 0.160 * s, 0.0),
		func(_u: float, _v: float, p: Vector3, _ct: float) -> Color:
			return belly.lerp(cyan.lerp(sea_green, 0.32), _ss(-0.10, 0.12, p.y)))
	_median(f, -0.18, 0.22, 0.06, 0.07, sea_green, cyan, det)
	_median(f, -0.025, 0.21, -0.063, 0.07, cyan, belly, det)
	_caudal(f, 0.26, 0.52, 0.058, 0.21, 0.15, cyan, belly, det)
	_pectorals(f, 0.058, -0.04, -0.18, 0.11, 0.07, cyan, belly, det)
	e.add_eye_pair(Vector3(0.046, 0.036, -0.31), 0.025, Color("b8f4ff"), det)


# =============================================================================
# Zone 1: Kelp Forest (海藻奇境, 8)
# =============================================================================
static func _build_garibaldi(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var tang := Color("f05e12")
	var gold := Color("ff9e32")
	b.add_fish_body(30 if det else 13, 20 if det else 10, -0.46, 0.32,
		func(u: float) -> Vector4:
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.78) * PI)
			return Vector4(0.098 * s, 0.275 * s, 0.255 * s, 0.0),
		func(_u: float, _v: float, p: Vector3, _ct: float) -> Color:
			return tang.lerp(gold, _ss(0.10, -0.22, p.y) * 0.55))
	_median(f, -0.26, 0.23, 0.072, 0.10, tang, gold, det, 10)
	_median(f, -0.08, 0.23, -0.078, 0.10, tang, gold, det)
	_caudal(f, 0.29, 0.51, 0.085, 0.215, 0.06, tang, gold, det)
	_pectorals(f, 0.072, -0.05, -0.18, 0.13, 0.09, tang, gold, det)
	_pelvics(f, 0.025, -0.21, -0.12, 0.11, 0.08, tang, gold, det)
	e.add_eye_pair(Vector3(0.056, 0.068, -0.30), 0.028, Color("ffd28c"), det)


# Control points store (z, y, radius). Interpolate radius together with the
# centreline so the neck and the curled tail have no hard step between rings.
static func _spine(points: Array[Vector3], u: float) -> Vector3:
	var t := u * (points.size() - 1)
	var i := mini(int(t), points.size() - 2)
	return points[i].cubic_interpolate(points[i + 1], points[maxi(0,i-1)], points[mini(i+2,points.size()-1)], t-i)


# Fronds have a narrow petiole, a folded blade and uneven, recurved lobes.
static func _frond(b: SurfBuf, f: SurfBuf, base: Vector3, reach: Vector3, width: float, bend: float, det: bool) -> Vector3:
	var cross_axis := Vector3(0,-reach.z,reach.y).normalized()
	var rib := func(u: float) -> Vector3:
		var bow := bend*(sin(PI*u)+0.32*sin(TAU*u))
		return base+u*reach+cross_axis*bow+Vector3.RIGHT*0.019*sin(PI*u)
	b.add_smooth_tube(8 if det else 4,5 if det else 3,
		func(u: float) -> Vector3: return rib.call(u*0.60),
		func(u: float) -> float: return lerpf(0.0036,0.0008,u),
		func(u: float,_v: float) -> Color: return Color("608127").lerp(Color("f9d667"),u))
	f.add_grid(20 if det else 10,6 if det else 4,func(u: float,v: float) -> Array:
		var side := 2*v-1
		var wave := sin(PI*u)
		var lobes := 0.73 + 0.23*sin(17.0*u+side) + 0.08*sin(u*29-side)
		var w := width*(0.07*(1-u)+wave*lobes*_ss(0.14,0.5,u))
		var p: Vector3 = rib.call(u)+cross_axis*(side*w)
		p.x += w*(0.63*absf(side)+side*0.65*cos(5*u))
		var col := Color("216454").lerp(Color("bace43"),_ss(0.17,0.93,u))
		col = col.lerp(Color("fff1a1"),0.65*pow(absf(side),5)+0.21*u)
		return [p,col,Vector2(u,v)])
	return rib.call(0.30)


static func _build_seahorse(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, leafy: bool) -> void:
	# Stations store z, y and radius. Start at the flared mouth so the
	# long snout, brow, neck and tail are one closed mesh.
	var points: Array[Vector3] = [
		Vector3(-0.288,0.213,0.024),Vector3(-0.253,0.218,0.016),Vector3(-0.191,0.234,0.019),
		Vector3(-0.147,0.256,0.037),Vector3(-0.107,0.281,0.065),Vector3(-0.052,0.311,0.063),
		Vector3(0.013,0.29,0.047),Vector3(0.031,0.225,0.041),Vector3(0.005,0.154,0.054),
		Vector3(-0.026,0.083,0.083),Vector3(-0.035,-0.003,0.089),Vector3(-0.005,-0.087,0.071),
		Vector3(0.056,-0.154,0.049),Vector3(0.101,-0.221,0.035),Vector3(0.097,-0.304,0.029),
		Vector3(0.049,-0.37,0.024),Vector3(-0.035,-0.392,0.019),Vector3(-0.1,-0.348,0.016),
		Vector3(-0.108,-0.287,0.013),Vector3(-0.07,-0.244,0.011),Vector3(-0.015,-0.246,0.009),
		Vector3(0.005,-0.281,0.007),Vector3(-0.013,-0.31,0.004),Vector3(-0.04,-0.309,0.001)]
	if leafy:
		points = [
			Vector3(-0.525,0.124,0.019),Vector3(-0.478,0.135,0.011),Vector3(-0.409,0.154,0.012),
			Vector3(-0.364,0.163,0.025),Vector3(-0.327,0.179,0.047),Vector3(-0.277,0.204,0.047),
			Vector3(-0.225,0.192,0.03),Vector3(-0.201,0.135,0.023),Vector3(-0.199,0.067,0.026),
			Vector3(-0.172,0.008,0.038),Vector3(-0.106,-0.018,0.059),Vector3(-0.017,0.002,0.079),
			Vector3(0.062,0.048,0.061),Vector3(0.128,0.064,0.038),Vector3(0.19,0.031,0.028),
			Vector3(0.221,-0.034,0.023),Vector3(0.258,-0.108,0.022),Vector3(0.326,-0.147,0.018),
			Vector3(0.421,-0.156,0.013),Vector3(0.51,-0.128,0.008),Vector3(0.556,-0.088,0.002)]
	var amber := Color("dfa229") if leafy else Color("f7921f")
	var shade := Color("285845") if leafy else Color("a23518")
	var light := Color("ffec98")
	var n := points.size()-1
	var sample := func(t: float) -> Vector3: return _spine(points,clampf(t/n,0,1))
	var point := func(t: float,a: float) -> Vector3:
		var q: Vector3 = sample.call(t)
		var dir: Vector3 = sample.call(t+0.02)-sample.call(t-0.02)
		var normal := Vector3(0,dir.x,-dir.y).normalized()
		var r := q.z*(1+_ss(4.5,7,t)*(0.051*cos(a*6)+0.045*cos(TAU*t*2)))
		return Vector3(0,q.y,q.x)+r*(normal*cos(a)+Vector3.RIGHT*0.78*sin(a))
	var rows := n*(8 if det else 4)
	var cols := 16 if det else 8
	b.add_grid(rows,cols,func(u: float,v: float) -> Array:
		var t := u*n
		var a := TAU*v
		var col := amber.lerp(shade,_ss(-0.12,1.0,cos(a))*0.87)
		col = col.lerp(light,_ss(-0.22,-0.96,cos(a))*0.92)
		col = col.lerp(shade,0.87*_ss(0.82,0,t))
		return [point.call(t,a),col,Vector2(t,2.0+v)])
	b.close_rings(0,rows,cols)
	b.cap_ring(0,cols,Vector3(0,points[0].y,points[0].x),true)
	b.colors[-1] = Color("30182a")
	b.cap_ring(rows*(cols+1),cols,Vector3(0,points[-1].y,points[-1].x),false)
	var eye: Vector3 = point.call(3.85,1.3)
	e.add_eye_pair(eye,0.017 if leafy else 0.021,Color("ffd765"),det,0.17)
	# Raised bony coronet and a graduated row of dorsal spines.
	for i in range(18 if not leafy else 11):
		var t := 4.28+i*0.33 if i<5 else 6.0+(i-5)*0.62
		var root: Vector3 = point.call(t,0)
		var q: Vector3 = sample.call(t)
		var axis := (root-Vector3(0,q.y,q.x)).normalized()
		var length := (0.019+0.052*sin(i*PI/5.0)) if i<5 else (0.027-0.00125*(i-5))
		b.add_smooth_tube(5 if det else 3,6 if det else 4,
			func(u: float) -> Vector3:
				return root+axis*(length*u-0.012)+Vector3(0,0.009*u,0.034*u*u),
			func(u: float) -> float: return (0.018 if i<5 else 0.012)*(1.04-u),
			func(u: float,_v: float) -> Color: return shade.lerp(light,u))
	var fan_t := 13.5 if leafy else 8.7
	f.add_grid(5,16 if det else 8,func(u: float,v: float) -> Array:
		var t := fan_t+(v-0.5)*1.78
		var q: Vector3 = sample.call(t)
		var p: Vector3 = point.call(t,0)
		var d := (p-Vector3(0,q.y,q.x)).normalized()
		var h := (0.032+0.059*sin(PI*v))*(1-0.1*absf(sin(PI*v*8)))
		p += d*(h*u-0.013)+Vector3(0,-0.017,0.03)*u
		return [p,amber.lerp(light,u),Vector2(u,v)])
	for sx: float in [-1.0,1.0]:
		var root: Vector3 = point.call(5.2,sx*1.65)
		f.add_grid(4,8,func(u: float,v: float) -> Array:
			var p := root+Vector3(sx*(0.046*u-0.009),-0.067*u*v,u*(0.045+0.023*sin(PI*v)))
			return [p,shade.lerp(light,u),Vector2(u,v)])
	if leafy:
		# Staggered, branching tufts with open gaps around the snout and neck.
		var tufts := [
			[4.8,0.08,0.155,-0.034,0.037,-0.021],[5.2,-0.04,0.203,0.116,0.055,0.038],
			[6.5,0.022,0.055,0.146,0.039,-0.018],[8.0,0.05,-0.088,-0.157,0.043,0.038],
			[9.7,-0.08,-0.159,-0.061,0.048,-0.029],[10.3,0.04,0.162,0.011,0.052,0.027],
			[11.0,0.083,-0.21,0.114,0.058,0.041],[11.9,-0.085,0.176,0.088,0.048,-0.033],
			[12.7,0.03,-0.157,0.026,0.036,0.012],[13.5,0.064,0.127,0.163,0.051,0.013],
			[15.0,-0.064,-0.178,-0.054,0.045,0.031],[15.8,0.083,0.157,0.148,0.05,-0.035],
			[17.0,-0.04,-0.102,0.125,0.039,0.042],[18.1,0.042,0.162,0.08,0.039,0.032],
			[19.1,0.026,-0.053,0.116,0.031,-0.012]]
		for tuft: Array in tufts:
			var q: Vector3 = sample.call(tuft[0])
			var reach := Vector3(tuft[1],tuft[2],tuft[3])
			var start := Vector3(0,q.y,q.x)+reach.normalized()*q.z*0.53
			var branch := _frond(b,f,start,reach,tuft[4],tuft[5],det)
			if tuft[4]>0.047:
				_frond(b,f,branch,reach.rotated(Vector3.RIGHT,0.74)*0.57,tuft[4]*0.54,-tuft[5]*0.41,det)


static func _build_rockfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var olive := Color("55663c")
	var bronze := Color("8c6838")
	var belly := Color("cfc4a2")
	b.add_fish_body(28 if det else 12, 18 if det else 10, -0.46, 0.33,
		func(u: float) -> Vector4:
			var s := pow(maxf(0.0, sin(pow(u, 0.72) * PI)), 0.81)
			return Vector4(0.118 * s, 0.195 * s, 0.175 * s, 0.0),
		func(u: float, v: float, p: Vector3, _ct: float) -> Color:
			var mot := _ss(0.25, 0.75, sin(u * 20.0 + sin(v * 9.0) * 1.4) * 0.5 + 0.5)
			return belly.lerp(olive.lerp(bronze, mot), _ss(-0.08, 0.14, p.y)))
	_median(f, -0.24, 0.23, 0.11, 0.066, olive, Color("cca75c"), det, 9)
	_median(f, 0.0, 0.24, -0.084, 0.07, bronze, belly, det)
	_caudal(f, 0.30, 0.50, 0.075, 0.175, 0.02, bronze, olive, det)
	_pectorals(f, 0.098, -0.04, -0.18, 0.15, 0.09, bronze, belly, det)
	_pelvics(f, 0.040, -0.14, -0.12, 0.10, 0.08, olive, belly, det)
	e.add_eye_pair(Vector3(0.068, 0.055, -0.30), 0.030, Color("f0c869"), det)


static func _build_parrotfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var turq := Color("18a4a6")
	var royal := Color("1d5cb8")
	var rose := Color("e66a98")
	b.add_fish_body(30 if det else 13, 20 if det else 10, -0.45, 0.33,
		func(u: float) -> Vector4:
			var s := pow(maxf(0.0, sin(pow(u, 0.72) * PI)), 0.81)
			return Vector4(0.118 * s, 0.21 * s, 0.19 * s, 0.0),
		func(u: float, v: float, p: Vector3, _ct: float) -> Color:
			if u < 0.12: return Color("68e8de").lerp(turq, _ss(0.08, 0.12, u))
			if u < 0.28 and p.y < 0.0: return rose.lerp(turq, _ss(0.22, 0.28, u))
			var sc := 0.5 + 0.5 * sin(u * 32.0 + v * 12.0)
			return turq.lerp(royal, _ss(-0.08, 0.18, p.y)).lerp(rose, sc * 0.22))
	_median(f, -0.24, 0.25, 0.078, 0.088, royal, rose, det)
	_median(f, 0.016, 0.24, -0.076, 0.09, turq, rose, det)
	_caudal(f, 0.30, 0.53, 0.08, 0.22, 0.12, turq, rose, det)
	_pectorals(f, 0.092, -0.05, -0.18, 0.15, 0.08, turq, Color("72e8de"), det)
	e.add_eye_pair(Vector3(0.068, 0.065, -0.29), 0.028, Color("ffbe78"), det)


# Long bodies use stations of (height radius, centre height, z). The
# ribbon fin samples the same dorsal edge even where the spine bends.
static func _ribbon_body(b: SurfBuf, stations: Array[Vector3], width: float, back: Color, flank: Color, belly: Color, det: bool) -> void:
	var rows := (stations.size()-1)*(5 if det else 2)
	var cols := 16 if det else 8
	var start := b.verts.size()
	b.add_grid(rows,cols,func(u: float,v: float) -> Array:
		var q := _spine(stations,u)
		var h := cos(v*TAU)
		var p := Vector3(sin(v*TAU)*q.x*width,q.y+h*q.x,q.z)
		var col := flank.lerp(back,_ss(-0.08,0.89,h)).lerp(belly,_ss(-0.2,-0.84,h))
		return [p,col,Vector2(u,v)])
	b.close_rings(start,rows,cols)
	b.cap_ring(start,cols,Vector3(0,stations[0].y,stations[0].z),true)
	b.cap_ring(start+rows*(cols+1),cols,Vector3(0,stations[-1].y,stations[-1].z),false)


static func _build_serpent(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, kind: String) -> void:
	var stations: Array[Vector3]
	var back: Color
	var fin: Color
	var start: float
	var finish := 1.0
	var height: float
	if kind == "pipe":
		stations = [
			Vector3(0.013,0.049,-0.534),Vector3(0.009,0.056,-0.49),Vector3(0.012,0.066,-0.438),
			Vector3(0.031,0.068,-0.4),Vector3(0.035,0.064,-0.357),Vector3(0.022,0.053,-0.302),
			Vector3(0.029,0.026,-0.225),Vector3(0.036,0.023,-0.12),Vector3(0.035,0.035,0.018),
			Vector3(0.029,0.018,0.13),Vector3(0.021,-0.037,0.242),Vector3(0.016,-0.074,0.36),
			Vector3(0.011,-0.061,0.464)]
		back = Color("104271")
		fin = Color("ffbe46")
		_ribbon_body(b,stations,0.68,back,Color("1788ad"),Color("ffe998"),det)
		e.add_eye_pair(Vector3(0.019,0.078,-0.391),0.014,Color("ffcc4a"),det)
		start = 0.50
		finish = 0.67
		height = 0.032
		f.add_grid(6 if det else 3,12 if det else 6,func(u: float,v: float) -> Array:
			var a := 1.27*(v-0.5)+0.17
			var p := Vector3(0,-0.061+sin(a)*(0.013+0.072*u),0.455+0.089*u*cos(a))
			var col := back.lerp(Color("32d7ee"),_ss(0.12,0.62,u)).lerp(fin,_ss(0.71,0.98,u))
			return [p,col,Vector2(u,v)])
		_pectorals(f,0.013,0.052,-0.351,0.026,0.043,back,fin,det)
	elif kind == "moray":
		stations = [
			Vector3(0.009,0.089,-0.529),Vector3(0.023,0.092,-0.508),Vector3(0.036,0.091,-0.47),
			Vector3(0.052,0.084,-0.422),Vector3(0.076,0.062,-0.351),Vector3(0.087,0.042,-0.272),
			Vector3(0.081,-0.012,-0.16),Vector3(0.075,-0.054,-0.03),Vector3(0.069,-0.042,0.096),
			Vector3(0.06,0.013,0.221),Vector3(0.043,0.027,0.336),Vector3(0.024,-0.008,0.46),
			Vector3(0.003,-0.071,0.567)]
		back = Color("134740")
		fin = Color("dfdc4a")
		_ribbon_body(b,stations,0.84,back,Color("6a9b37"),Color("d4db88"),det)
		var jaw: Array[Vector3] = [
			Vector3(0.006,0.006,-0.519),Vector3(0.017,0.006,-0.487),
			Vector3(0.023,0.013,-0.408),Vector3(0.034,0.02,-0.347),Vector3(0.041,0.023,-0.293)]
		_ribbon_body(b,jaw,1.4,Color("271f26"),Color("88ae45"),Color("d4db88"),det)
		e.add_eye_pair(Vector3(0.037,0.102,-0.43),0.017,Color("ffdf6f"),det,0.26)
		for sx: float in [-1.0,1.0]:
			b.add_smooth_tube(4,6,
				func(u: float) -> Vector3: return Vector3(sx*(0.014+0.006*u),0.104+0.019*u,-0.501-0.012*u),
				func(u: float) -> float: return 0.006-0.002*u,
				func(u: float,_v: float) -> Color: return fin.lerp(back,u*u))
			if det:
				for i in 6:
					var root := Vector3(sx*(0.01+i*0.004),0.079-i*0.005,-0.505+i*0.016)
					b.add_smooth_tube(3,4,
						func(u: float) -> Vector3: return root+Vector3(0,-0.027*u,0.006*u*u),
						func(u: float) -> float: return 0.004*(1.02-u),
						func(_u: float,_v: float) -> Color: return Color("fff2ce"))
		start = 0.34
		height = 0.052
	else:
		stations = [
			Vector3(0.013,0.046,-0.556),Vector3(0.021,0.046,-0.526),Vector3(0.046,0.055,-0.499),
			Vector3(0.066,0.065,-0.451),Vector3(0.065,0.068,-0.381),Vector3(0.063,0.079,-0.286),
			Vector3(0.059,0.065,-0.166),Vector3(0.051,0.021,-0.034),Vector3(0.042,-0.048,0.104),
			Vector3(0.037,-0.071,0.224),Vector3(0.029,-0.051,0.34),Vector3(0.018,0.008,0.469),
			Vector3(0.003,0.032,0.569)]
		back = Color("a61634")
		fin = Color("ff6843")
		_ribbon_body(b,stations,0.42,Color("536994"),Color("b0dce7"),Color("f6e4d9"),det)
		start = 0.24
		height = 0.047
		e.add_eye_pair(Vector3(0.023,0.076,-0.465),0.02,Color("f4c08e"),det)
		# Red streamers and thin, paddle-tipped pelvic filaments.
		for i in 6:
			var k := i/5.0
			f.add_grid(18 if det else 9,4,func(u: float,v: float) -> Array:
				var length := 0.355-0.15*k
				var w := sin(PI*u)*(0.008+0.008*sin(TAU*u+1))+0.003*(1-u)
				var p := Vector3(0.033*u*sin(i*2.1),0.111+sin(u*PI*0.87)*length*0.43+u*(0.068-0.05*k),-0.46+0.078*k+u*u*length)
				p.y += u*u*0.024*sin(9.0*u+i*0.88)
				p += Vector3(0,u,-1+u)*w*(2*v-1)
				return [p,back.lerp(fin,0.24+0.65*v),Vector2(u,v)])
		for sx: float in [-1.0,1.0]:
			f.add_smooth_tube(18 if det else 9,5,
				func(u: float) -> Vector3:
					return Vector3(sx*0.07*u,-0.131*u+0.021-0.041*sin(PI*u*1.4),-0.426+0.285*pow(u,1.75)),
				func(u: float) -> float: return 0.003+0.006*pow(u,7),
				func(u: float,_v: float) -> Color: return back.lerp(fin,u))
	f.add_grid(5 if det else 3,40 if det else 20,func(u: float,v: float) -> Array:
		var q := _spine(stations,lerpf(start,finish,v))
		var h := height*pow(maxf(0,sin(PI*v)),0.5)*(1.34-0.61*v)
		var p := Vector3(0,q.y+q.x*0.8+(0.2*q.x+h)*u,q.z+0.56*h*u)
		p.x += 0.27*h*sin(v*TAU*3.0)*u
		return [p,back.lerp(fin,u*u),Vector2(u,v)])


# =============================================================================
# Zone 2: Pelagic Blue (蔚蓝远洋, 8)
# =============================================================================
static func _build_manta_ray(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var top := Color("18364e")
	var belly := Color("e8f3ed")
	var blue := Color("507593")
	var rows := 56 if det else 28
	var cols := 28 if det else 14
	# A rounded central disc blends into the narrow tips of both wings.
	b.add_grid(rows,cols,func(u: float,v: float) -> Array:
		var t := absf(u*2-1)
		var front := -0.366+0.556*pow(t,1.82)-0.022*sin(PI*t)
		var rear := 0.35-0.16*t-0.153*sin(PI*t)+0.015*cos(PI*t*6)*(1-t)
		var dz := cos(v*TAU)
		var dy := sin(v*TAU)
		var y := dy*(0.096*pow(1-t,2.1)+0.023*(1-t))+0.125*t*t-0.044*sin(PI*t)
		var z := lerpf(front,rear,0.5+0.5*dz)
		var col := top.lerp(blue,0.23+0.41*t)
		return [Vector3((u*2-1)*0.84,y,z),col.lerp(belly,_ss(-0.02,-0.24,dy)),Vector2(u,v+2)])
	b.close_rings(0,rows,cols)
	b.add_ellipsoid(Vector3(0,-0.011,-0.363),Vector3(0.119,0.026,0.018),6,16,
		func(_d: Vector3) -> Color: return Color("121727"))
	for sx: float in [-1.0,1.0]:
		b.add_ellipsoid(Vector3(0.167*sx,0.006,-0.292),Vector3(0.062,0.061,0.089),10,12,
			func(d: Vector3) -> Color: return top.lerp(belly,_ss(-0.04,-0.56,d.y)))
		# Cephalic fins roll inward, leaving a pale feeding channel.
		f.add_grid(14 if det else 7,10 if det else 5,func(u: float,v: float) -> Array:
			var a := lerpf(-1.21,1.02+2.14*u,v)
			var r := 0.07-0.039*u
			var x := 0.118+0.051*sin(u*PI)-0.037*u+r*cos(a)
			var y := -0.014+0.011*sin(PI*u)+r*sin(a)-0.052*u*u
			var z := -0.267-0.265*u+0.054*u*u*pow(2*v-1,2)
			var col := top.lerp(belly,_ss(0.52,0.97,v))
			return [Vector3(sx*x,y,z),col,Vector2(u,v)],sx<0)
		f.add_grid(6,6,func(u: float,v: float) -> Array:
			var w := sqrt(maxf(0,1-u*u))
			var p := Vector3(sx*(0.084+0.045*u+(v-0.5)*0.111*w),-0.009,0.163+0.207*u)
			return [p,top.lerp(blue,v),Vector2(u,v)])
	f.add_curved_fin(8,4,
		func(v: float) -> Vector3: return Vector3(0,0,lerpf(0.126,0.29,v)),
		func(v: float) -> Vector3: return Vector3(0,0.032+0.11*sin(v*PI),lerpf(0.19,0.336,v)),
		func(_u: float,_v: float) -> Color: return blue)
	b.add_smooth_tube(24 if det else 12,6,
		func(u: float) -> Vector3: return Vector3(0.056*sin(PI*u)*u,-0.06*u*u,lerpf(0.21,0.91,u)),
		func(u: float) -> float: return 0.004+0.021*pow(1-u,3),
		func(u: float,_v: float) -> Color: return top.lerp(blue,u))
	e.add_eye_pair(Vector3(0.213,0.032,-0.322),0.022,Color("87c4db"),det,0.58)


static func _build_sea_turtle(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var edge := Color("deb063")
	var shell := Color("653c20")
	var belly := Color("ffe6a1")
	var skin := Color("3b8267")
	var dark := Color("154741")
	# Broad shoulders, low marginal scutes and a taper behind the hips.
	var profile: Array[Vector3] = [
		Vector3(0.004,0.16,0),Vector3(0.38,0.147,0),Vector3(0.72,0.10,0),
		Vector3(0.89,0.042,0),Vector3(1,0.016,0),Vector3(0.97,-0.014,0),
		Vector3(0.81,-0.06,0),Vector3(0.53,-0.088,0),Vector3(0.004,-0.098,0)]
	var rows := 24 if det else 16
	var cols := 48 if det else 24
	b.add_grid(rows,cols,func(u: float,v: float) -> Array:
		var q := _spine(profile,u)
		var a := TAU*v
		var rim := _ss(0.84,1,q.x)
		var r := q.x*(1+0.012*cos(24*a)*rim)
		var z := r*cos(a)
		var x := r*sin(a)*(1-0.23*z)
		var p := Vector3(x*0.257,q.y+0.006*cos(24*a)*rim,0.042+0.358*z)
		var col := shell.lerp(edge,0.84*rim).lerp(belly,_ss(0.51,0.68,u))
		return [p,col,Vector2(u,v+2)])
	b.close_rings(0,rows,cols)
	b.cap_ring(0,cols,Vector3(0,0.16,0.042),true)
	b.cap_ring(rows*(cols+1),cols,Vector3(0,-0.098,0.042),false)
	var head: Array[Vector3] = [
		Vector3(0.008,0.005,-0.555),Vector3(0.037,0.018,-0.534),Vector3(0.068,0.024,-0.487),
		Vector3(0.074,0.021,-0.432),Vector3(0.058,0.007,-0.382),Vector3(0.053,-0.011,-0.33),
		Vector3(0.081,-0.024,-0.213)]
	_ribbon_body(b,head,1.12,dark,skin,belly,det)
	e.add_eye_pair(Vector3(0.069,0.04,-0.484),0.022,Color("d0a24d"),det,0.44)
	for sx: float in [-1.0,1.0]:
		b.add_ellipsoid(Vector3(sx*0.021,0.053,-0.525),Vector3(0.007,0.006,0.005),5,6,
			func(_d: Vector3) -> Color: return dark)
		# Closed, twisted cross sections give the leading edge substance from below.
		for fore in [true,false]:
			var start := f.verts.size()
			var segments := 18 if det else 9
			var sides := 12 if det else 6
			f.add_grid(segments,sides,func(u: float,v: float) -> Array:
				var arc := sin(PI*u)
				var chord := cos(TAU*v)
				var thick := sin(TAU*v)
				var w := (0.079+0.024*arc-0.045*u)*sqrt(maxf(0,1-u*u))
				var p := Vector3(0.10+0.434*u+0.054*arc,-0.022-0.066*u+0.052*arc,-0.177+0.26*u*u-0.081*arc)
				p += w*Vector3(-0.57*chord*u,0.39*thick+(0.12-0.41*u)*chord,chord)
				if not fore:
					w = (0.046+0.057*arc)*sqrt(maxf(0,1-u*u))
					p = Vector3(0.083+0.124*u,-0.026-0.061*u,0.196+0.244*u)
					p += w*Vector3(chord,0.29*thick+0.15*chord,-0.35*chord)
				p.x *= sx
				var col := skin.lerp(dark,0.76*u).lerp(belly,_ss(0,-0.67,thick))
				col = col.lerp(edge,_ss(0.82,1,absf(chord))*0.95)
				return [p,col,Vector2(u,v)],(sx>0)==fore)
			f.close_rings(start,segments,sides)


static func _build_shark(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, kind: String) -> void:
	var is_ghost := (kind == "ghost")
	var is_blacktip := (kind == "blacktip")
	var hammer := kind == "hammerhead"
	var back_c := Color("3f6174") if not is_ghost else Color("5598b4")
	var belly_c := Color("e2eeee") if not is_ghost else Color("bde7f0")
	var tip_c := Color("10151b") if is_blacktip else (Color("48e6f5") if is_ghost else Color("436080"))
	var start_z := -0.452 if hammer else -0.498
	b.add_fish_body(34 if det else 16,20 if det else 10,start_z,0.372,
		func(u: float) -> Vector4:
			var s := sin(pow(u,0.64)*PI)
			var head := _ss(0.23,0,u)
			var y := 0.012*head + 0.018*_ss(0.82,1,u)
			return Vector4(0.105*s+head*(0.053 if hammer else 0.017),0.096*s,0.091*s,y),
		func(u: float,_v: float,p: Vector3,_ct: float) -> Color:
			var line := p.y + 0.022 - 0.01*sin(u*TAU+0.4)
			var col := belly_c.lerp(back_c,_ss(-0.018,0.027,line))
			return col.lerp(Color("213c58"),0.48*_ss(0.01,0.103,p.y)))
	if hammer:
		# The centre of the cephalofoil sweeps into the torso. A narrow
		# waist expands again at the eyes instead of ending in flat caps.
		var start := b.verts.size()
		var rows := 40 if det else 20
		var cols := 16 if det else 8
		b.add_grid(rows,cols,func(u: float,v: float) -> Array:
			var t := absf(u*2-1)
			var h := sin(v*TAU)
			var front := -0.498+0.085*t*t+0.018*exp(-t*t*135)+0.005*cos(t*PI*4)
			var rear := -0.33-0.055*sin(PI*t)+0.018*t
			var round_tip := sqrt(maxf(0,1-_ss(0.89,1,t)))
			var z := (front+rear)*0.5 + 0.5*(rear-front)*cos(v*TAU)*round_tip
			var y := 0.009+round_tip*h*(0.027+0.018*_ss(0.47,0,t)+0.006*t*t)
			var col := belly_c.lerp(back_c,_ss(-0.8,0.4,h))
			return [Vector3((2*u-1)*0.291,y,z),col,Vector2(u,v)])
		b.close_rings(start,rows,cols)
		e.torso = null
		e.add_eye_pair(Vector3(0.279,0.01,-0.389),0.018,Color("ffdd93"),det,0.43)
	else:
		e.add_eye_pair(Vector3(0,0.017,-0.397),0.015 if not is_ghost else 0.024,Color("d6ebde"),det,0.16)
	var leading := 0.025 if is_ghost else -0.152
	f.add_grid(12 if det else 6,6 if det else 3,func(u: float,v: float) -> Array:
		var chord := 0.192*pow(1.0-u,1.48)+0.004
		var y := 0.046+(0.098 if is_ghost else (0.215 if hammer else 0.165))*u
		var z := leading+0.162*u-0.024*sin(PI*u)+chord*v
		return [Vector3(0,y,z),back_c.lerp(tip_c,_ss(0.68,0.87,u)),Vector2(u,v)])
	for sx: float in [-1.0,1.0]:
		f.add_grid(10 if det else 5,6 if det else 3,func(u: float,v: float) -> Array:
			var z := -0.226+0.267*u-0.038*sin(PI*u)+v*(0.16*pow(1-u,1.74)+0.004)
			var p := Vector3((0.05+0.21*u)*sx,-0.028-0.073*u+0.024*sin(PI*v)*sin(PI*u),z)
			return [p,back_c.lerp(tip_c,_ss(0.68,0.87,u)),Vector2(u,v)],sx<0)
		# A second pair of small paired fins behind the pectorals.
		f.add_grid(4,3,func(u: float,v: float) -> Array:
			var p := Vector3(sx*(0.019+0.06*u),-0.028-0.059*u,0.061+0.107*u+v*(0.081-0.054*u))
			return [p,back_c.lerp(belly_c,v*0.49),Vector2(u,v)])
	# The upper caudal lobe extends past the lower lobe, with a small
	# notch near the tip. All blades start inside the tail stock.
	for sy: float in [-1.0,1.0]:
		f.add_grid(6,4,func(u: float,v: float) -> Array:
			var p := Vector3(0,sy*(0.023+0.062*u),0.183+0.067*u+v*(0.08-0.063*u))
			return [p,back_c.lerp(tip_c,u),Vector2(u,v)])
		f.add_grid(16 if det else 8,6 if det else 3,func(u: float,v: float) -> Array:
			var length := (0.234 if sy>0 else 0.126)*(0.66 if is_ghost else 1.0)
			var front := 0.312+(0.228 if sy>0 else 0.144)*u
			var chord := (0.112-0.058*sin(PI*u))*pow(1-u,0.49)
			if sy>0: chord += 0.029*exp(-pow((u-0.79)*12,2))
			var p := Vector3(0,0.011+sy*(u*length-0.005),front+chord*v)
			return [p,back_c.lerp(tip_c,_ss(0.52,0.77,u)),Vector2(u,v)],sy<0)


static func _build_sailfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var indigo := Color("123b88")
	var silver := Color("dbe8f2")
	var sail_c := Color("1c6cd8")
	b.add_smooth_tube(10, 6,
		func(u: float) -> Vector3: return Vector3(0.0, 0.01, lerpf(-0.62, -0.34, u)),
		func(u: float) -> float: return lerpf(0.005, 0.030, u),
		func(_u: float, _v: float) -> Color: return indigo.darkened(0.2))
	b.add_fish_body(30 if det else 14, 18 if det else 10, -0.36, 0.38,
		func(u: float) -> Vector4:
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.64) * PI)
			return Vector4(0.072 * s, 0.118 * s, 0.106 * s, 0.0),
		func(_u: float, _v: float, p: Vector3, _ct: float) -> Color:
			return silver.lerp(indigo, _ss(-0.04, 0.10, p.y)))
	f.add_curved_fin(20 if det else 9, 6 if det else 3,
		func(v: float) -> Vector3: return Vector3(0.0, 0.105 * sin(lerpf(0.18, 0.9, v) * PI), lerpf(-0.26, 0.24, v)),
		func(v: float) -> Vector3:
			var sc := 0.025 * absf(sin(v * PI * 9.0))
			return Vector3(0.0, 0.14 + 0.34 * sin(v * PI * 0.92 + 0.15) + sc, lerpf(-0.22, 0.33, v)),
		func(u: float, _v: float) -> Color: return indigo.lerp(sail_c, u))
	_caudal(f, 0.36, 0.59, 0.04, 0.27, 0.19, indigo, silver, det)
	_pectorals(f, 0.06, -0.04, -0.22, 0.16, 0.06, indigo, silver, det)
	_pelvics(f, 0.015, -0.10, -0.22, 0.19, 0.18, indigo, sail_c, det)
	e.add_eye_pair(Vector3(0.045, 0.032, -0.29), 0.022, Color("d8f0ff"), det)


static func _build_pelagic_torpedo(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, kind: String) -> void:
	var is_mahi := (kind == "mahi")
	var top_c := Color("12a674") if is_mahi else Color("143674")
	var mid_c := Color("f2ce34") if is_mahi else Color("aec2d8")
	var fin_c := Color("186ce0") if is_mahi else Color("f2ca38")
	b.add_fish_body(32 if det else 14, 20 if det else 10, -0.46, 0.36,
		func(u: float) -> Vector4:
			if is_mahi and u < 0.20:
				var h := _ss(0,0.17,u)
				return Vector4(0.079*pow(u/0.20,0.5),0.021+0.164*pow(h,0.32),0.092*sqrt(u/0.2),-0.022)
			var s := sin(pow(u,0.65)*PI)
			if is_mahi:
				var h := _ss(0.19,0.55,u)
				return Vector4(0.088*s,(0.207-0.059*h)*s,0.104*s,-0.022*(1-h))
			return Vector4(0.118*s,0.14*s,0.128*s,0.0),
		func(_u: float, _v: float, p: Vector3, _ct: float) -> Color:
			return mid_c.lerp(top_c, _ss(-0.024, 0.14, p.y)))
	if is_mahi:
		f.add_grid(6 if det else 3,28 if det else 14,func(u: float,v: float) -> Array:
			var z := lerpf(-0.394,0.312,v)
			var q := b.section_at(z)
			var h := q.w+q.y*0.82+u*(0.18*q.y+0.107*(1.0-v))
			return [Vector3(0,h,z+0.057*u),top_c.lerp(fin_c,u),Vector2(u,v)])
		_median(f, 0.01, 0.25, -0.04, 0.09, mid_c, top_c, det)
	else:
		for i in 3:
			var z := -0.23 if i==0 else 0.007
			var sy := -1.0 if i==2 else 1.0
			f.add_grid(8 if det else 4,4,func(u: float,v: float) -> Array:
				var height := 0.072+(0.162 if i==0 else 0.122)*u
				var sweep := (0.185 if i==0 else 0.112)*(u+pow(1-u,1.8)*v)
				var col := top_c.lerp(mid_c if i==0 else fin_c,u)
				return [Vector3(0,sy*height,z+sweep),col,Vector2(u,v)])
		for k in 6:
			var kz := lerpf(0.125, 0.30, float(k) / 5.0)
			for sy: float in [-1.0, 1.0]:
				var q := b.section_at(kz)
				var y := q.y if sy > 0 else -q.z
				f.add_curved_fin(3, 2,
					func(v: float) -> Vector3: return Vector3(0.0, y, kz + v * 0.02),
					func(v: float) -> Vector3: return Vector3(0.0, y + sy * (0.027 - v*0.01), kz + 0.029 - v*0.004),
					func(_u: float, _v: float) -> Color: return fin_c, 0.0, 1.0, 0.0)
	_caudal(f, 0.34, 0.57, 0.045, 0.25, 0.18, fin_c, top_c, det)
	for sx: float in [-1.0,1.0]:
		f.add_grid(8 if det else 4,4,func(u: float,v: float) -> Array:
			var z := -0.232+u*0.215+v*0.084*(1-u)
			var p := Vector3(sx*(0.055+0.145*u),0.008-0.091*u-0.06*v*(1-u),z)
			return [p,top_c.lerp(fin_c,pow(v,4)*0.69),Vector2(u,v)])
	e.add_eye_pair(Vector3(0.062 if is_mahi else 0.088, 0.048, -0.32), 0.026, Color("ffe8a0"), det)


static func _build_sunfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var slate := Color("385772")
	var blue := Color("829eb2")
	var pale := Color("e4e3cc")
	# A steep forehead, full cheek, and deep, abruptly truncated tail stock.
	var stations: Array[Vector3] = [
		Vector3(0.024,-0.028,-0.439),Vector3(0.044,-0.024,-0.403),Vector3(0.111,0.002,-0.375),
		Vector3(0.185,0.019,-0.337),Vector3(0.251,0.012,-0.255),Vector3(0.298,0.006,-0.111),
		Vector3(0.306,0.013,0.057),Vector3(0.281,0.016,0.189),Vector3(0.219,0.009,0.29),
		Vector3(0.189,0.008,0.324)]
	_ribbon_body(b,stations,0.36,slate,blue,pale,det)
	e.add_eye_pair(Vector3(0.078,0.069,-0.283),0.029,Color("c0d7e0"),det,0.24)
	for sy: float in [-1.0,1.0]:
		f.add_grid(14 if det else 7,8 if det else 4,func(u: float,v: float) -> Array:
			var chord := (0.215-0.11*u)*sqrt(maxf(0,1-u*u))
			var z := 0.022+0.197*pow(u,1.28)+(v-0.21)*chord
			var y := sy*(0.199+u*(0.411 if sy>0 else 0.372)+0.021*sin(PI*v)*u)
			var col := blue.lerp(slate,_ss(0.08,0.67,u))
			return [Vector3(0.021*sin(PI*u),y,z),col.lerp(pale,0.6*pow(v,7)),Vector2(u,v)])
		f.add_grid(6 if det else 3,10 if det else 5,func(u: float,v: float) -> Array:
			var a := (v-0.5)*1.62
			var p := Vector3(sy*(0.081+0.102*u),0.006+0.112*u*sin(a),-0.109+0.126*u*cos(a))
			return [p,slate.lerp(blue,u*u),Vector2(u,v)])
	f.add_grid(6 if det else 3,32 if det else 16,func(u: float,v: float) -> Array:
		var t := 2*v-1
		var z := 0.265+u*(0.193-0.113*t*t+0.014*cos(8*PI*t))
		var col := slate.lerp(blue,_ss(0.31,0.74,u)).lerp(pale,_ss(0.73,1,u))
		return [Vector3(0,0.012+0.205*t,z),col,Vector2(u,v)])


# =============================================================================
# Zone 3: Abyssal Deep (幽蓝深海, 8)
# =============================================================================
# A single irregular rim defines the mouth, cheek, gums and tooth roots.
static func _jaw(a: float) -> Vector3:
	var h := cos(a)
	return Vector3(0.167*sin(a),-0.046+h*(0.145 if h>0 else 0.096),
		-0.132-0.226*pow(absf(h),1.3)+0.054*h)


static func _build_anglerfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var plum := Color("391d43")
	var deep := Color("171530")
	var teal := Color("44748e")
	var orchid := Color("aa5970")
	var gum := Color("853952")
	var ring := 40 if det else 20
	var rows := 24 if det else 12
	b.add_grid(rows,ring,func(u: float,v: float) -> Array:
		var a := TAU*v
		var h := cos(a)
		var x := sin(a)
		var lip := _jaw(a)
		var points: Array[Vector3] = [
			lip,lip+Vector3(0.026*x,0.056*h,0.043),
			Vector3(x*0.215,0.217*h-0.016,-0.043+0.031*h),
			Vector3(x*0.205,0.208*h-0.018,0.074),
			Vector3(x*0.141,0.142*h-0.022,0.207),
			Vector3(x*0.048,0.054*h+0.001,0.331),
			Vector3(x*0.024,0.039*h+0.012,0.382)]
		var col := deep.lerp(plum,0.27+0.65*pow(h,2))
		col = col.lerp(teal,_ss(0.27,1,h)*0.69).lerp(orchid,_ss(-0.32,-1,h)*0.84)
		return [_spine(points,u),gum.lerp(col,_ss(0,0.13,u)),Vector2(u,2+v)])
	b.close_rings(0,rows,ring)
	b.cap_ring(rows*(ring+1),ring,Vector3(0,0.012,0.382),false)
	b.add_grid(6,ring,func(u: float,v: float) -> Array:
		var p := _jaw(v*TAU).lerp(Vector3(0,-0.048,0.047),u)
		var c := Color("5f1b35").lerp(Color("0e0715"),_ss(0.0,0.56,u))
		return [p,c,Vector2(u,v)],true)
	b.add_smooth_tube(ring,8 if det else 5,
		func(u: float) -> Vector3: return _jaw(TAU*u),
		func(u: float) -> float: return 0.018-0.005*cos(u*TAU),
		func(_u: float,v: float) -> Color: return gum.lerp(orchid,0.46+0.41*sin(TAU*v)))
	for side: float in [-1.0,1.0]:
		for i in range(-5,6):
			var a := i*0.235 + (0.0 if side>0 else PI+0.095)
			var root := _jaw(a)
			var length := (0.104-0.009*absf(i))*(1.0 if i%2==0 else 0.6)
			b.add_smooth_tube(5 if det else 3,6 if det else 4,
				func(u: float) -> Vector3:
					return root+Vector3(-0.024*u*u*sin(a),-side*u*length,0.052*u*u-0.029*u),
				func(u: float) -> float: return 0.011*pow(1.0-u,1.35)+0.0006,
				func(u: float,_v: float) -> Color: return Color("d19a85").lerp(Color("fff6d7"),_ss(0,0.42,u)))
		# Raised orbital ridges join the brow to the cheek.
		b.add_smooth_tube(10 if det else 6,8 if det else 5,
			func(u: float) -> Vector3: return Vector3(side*(0.105+0.057*sin(PI*u)),0.085+0.067*sin(PI*u)+0.014*u,-0.227+0.2*u),
			func(u: float) -> float: return 0.038+0.025*sin(PI*u),
			func(u: float,v: float) -> Color: return plum.lerp(teal,0.42+0.37*sin(TAU*v)+0.18*u))
		f.add_grid(8 if det else 4,12 if det else 6,func(u: float,v: float) -> Array:
			var a := v*1.88-0.73
			var l := u*(0.146+0.022*sin(PI*v)+0.012*cos(TAU*v*6))
			var p := Vector3(side*(0.18+0.123*u),-0.045-sin(a)*l,0.013+l*cos(a))
			return [p,plum.lerp(teal,u).lerp(orchid,_ss(0.74,1,u)),Vector2(u,v)])
		for i in 3:
			var size := 0.013-0.002*i
			b.add_ellipsoid(Vector3(side*(0.207-i*0.012),0.049+0.019*i,-0.024+i*0.052),
				Vector3.ONE*size,6,8,func(_d: Vector3) -> Color: return Color(Color("63d9cd"),0.54))
	e.add_eye_pair(Vector3(0.181,0.106,-0.145),0.044,Color("ffbc54"),det,0.67)
	var stalk: Array[Vector3] = [
		Vector3(0,0.157,-0.1),Vector3(0,0.308,-0.153),Vector3(0,0.396,-0.295),
		Vector3(0,0.366,-0.445),Vector3(0,0.236,-0.486)]
	b.add_smooth_tube(24 if det else 12,8 if det else 5,
		func(u: float) -> Vector3: return _spine(stalk,u),
		func(u: float) -> float: return 0.006+0.019*pow(1-u,4)+0.011*pow(u,9),
		func(u: float,_v: float) -> Color: return plum.lerp(teal,u).lerp(Color("62ddcf"),_ss(0.74,1,u)))
	b.add_ellipsoid(stalk[-1],Vector3(0.044,0.054,0.044),12 if det else 7,12 if det else 8,
		func(d: Vector3) -> Color: return Color(Color("51ebed").lerp(Color("fffbb4"),_ss(0.42,-1,d.y)),0.26))
	f.add_grid(6 if det else 3,20 if det else 10,func(u: float,v: float) -> Array:
		var a := (v-0.5)*1.85
		var length := (0.21+0.014*cos(v*TAU*5))*u
		var p := Vector3(0,0.012+sin(a)*(0.039+length),0.338+length*cos(a))
		return [p,plum.lerp(teal,u*u).lerp(orchid,_ss(0.78,1,u)),Vector2(u,v)])
	for side: float in [-1.0,1.0]:
		f.add_grid(5,12,func(u: float,v: float) -> Array:
			var h := 0.136-0.116*v+u*(0.04+0.062*sin(PI*v)+0.012*cos(v*TAU*6))
			return [Vector3(0,side*h,0.148+0.19*v+0.052*u),plum.lerp(teal,u*u),Vector2(u,v)])


# The mantle flows into the web. Each arm follows a fold of the same
# surface until the scalloped hem, then curves freely in three dimensions.
static func _build_cephalopod(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, kind: String) -> void:
	var dumbo := kind == "dumbo"
	var crown := Color("ff945b") if dumbo else Color("491432")
	var cheek := Color("f87669") if dumbo else Color("c82c3b")
	var pearl := Color("ffdeb1") if dumbo else Color("ff7247")
	var web := Color("ba465a") if dumbo else Color("1b102c")
	var iris := Color("b46046") if dumbo else Color("27cfdf")
	# Radius, elevation, backward lean.
	var profile: Array[Vector3] = [
		Vector3(0.003,0.297,0.060), Vector3(0.083,0.275,0.05), Vector3(0.144,0.208,0.027),
		Vector3(0.179,0.108,0), Vector3(0.185,0.05,-0.004), Vector3(0.161,-0.009,0),
		Vector3(0.159,-0.045,0)]
	if not dumbo:
		profile = [
			Vector3(0.003,0.39,0.086), Vector3(0.074,0.347,0.065), Vector3(0.129,0.228,0.034),
			Vector3(0.15,0.13,0.01), Vector3(0.164,0.063,-0.003), Vector3(0.153,0.002,0),
			Vector3(0.148,-0.045,0)]
	var rows := 18 if det else 9
	var cols := 48 if det else 24
	var start := b.verts.size()
	b.add_grid(rows,cols,func(u: float,v: float) -> Array:
		var q := _spine(profile,u)
		var a := TAU*v
		var r := q.x * (1.0 + 0.04*cos(8*a)*_ss(0.78,1,u))
		var p := Vector3(r*sin(a),q.y,q.z-r*cos(a))
		var col := crown.lerp(cheek,_ss(0.18,0.66,u))
		col = col.lerp(pearl,0.68*_ss(0.65,1,u))
		return [p,col,Vector2(u,2.0+v)])
	b.close_rings(start,rows,cols)
	b.cap_ring(start,cols,Vector3(0,profile[0].y,profile[0].z),true)
	var arm := func(u: float,a: float) -> Vector3:
		var curl := _ss(0.62,1,u)
		var lift := cos(3*a+0.5)
		var r := profile[-1].x * (1.0+0.04*cos(8*a))
		r += (0.11 if dumbo else 0.142) * (0.2*u + 0.8*_ss(0.08,0.83,u))
		r += (0.022+lift*0.056)*curl + 0.014*sin(u*PI)*cos(8*a)
		var y := -0.045 - (0.192 if dumbo else 0.314)*u
		y += curl*(0.064 - 0.06*lift) + 0.02*u*sin(a*3.0)
		a += 0.13*sin(PI*u) + curl*(0.39*sin(2*a+0.8) + 0.16)
		return Vector3(sin(a)*r,y,-cos(a)*r)
	var hem := 0.54 if dumbo else 0.81
	var seam := b.verts.size()
	rows = 12 if det else 6
	b.add_grid(rows,cols,func(u: float,v: float) -> Array:
		var a := v*TAU
		var flute := absf(sin(4.0*a))
		var p: Vector3 = arm.call(u*(hem-0.17*flute),a)
		var col := cheek.lerp(web,0.05+0.82*flute)
		col = cheek.lerp(pearl,0.68).lerp(col,_ss(0,0.4,u))
		col = col.lerp(cheek,0.87*_ss(0.8,0.98,u))
		return [p,col,Vector2(u,v)])
	b.close_rings(seam,rows,cols)
	for j in range(cols+1):
		b.seams.append(Vector2i(seam-cols-1+j,seam+j))
	# Seal the underside with a recessed oral disc. Avoid sharing normals
	# across the fold between the inside and outside of the web.
	var disc := b.verts.size()
	b.add_grid(5 if det else 3,cols,func(u: float,v: float) -> Array:
		var a := v*TAU
		var p: Vector3 = arm.call(0.0,a)
		p *= 1-u
		p.y = -0.045-0.045*u+0.029*_ss(0.64,1,u)
		var col := cheek.lerp(web,0.36+0.31*u+0.21*sin(a*8))
		return [p,col.lerp(Color("38152c"),_ss(0.78,0.96,u)),Vector2(u,v)])
	b.close_rings(disc,5 if det else 3,cols)
	for i in 8:
		var a := TAU*i/8.0
		b.add_smooth_tube(18 if det else 10,8 if det else 5,
			func(u: float) -> Vector3:
				var p: Vector3 = arm.call(1.13*u-0.13,a)
				# Surface gradually along the pleat instead of ending at the face.
				return p-Vector3(sin(a),0,-cos(a))*0.066*_ss(0.29,0.0,u),
			func(u: float) -> float:
				return 0.003 + (0.029 if dumbo else 0.024)*pow(1.0-u,0.78) + 0.004*sin(u*PI),
			func(u: float,v: float) -> Color:
				var col := cheek.lerp(pearl,0.36 + 0.27*sin(v*TAU) + 0.28*u)
				if not dumbo:
					col = cheek.lerp(web,0.24+0.2*cos(v*TAU))
					col = col.lerp(Color(Color("49eeff"),0.34),_ss(0.82,0.945,u))
				return cheek.lerp(pearl,0.68).lerp(col,_ss(0.13,0.41,u)))
		if det:
			for k in 4:
				var t := 0.49+0.105*k
				var pos: Vector3 = arm.call(t,a)
				var size := 0.011-0.0017*k
				pos += Vector3(-sin(a),-1,cos(a))*size*1.28
				b.add_ellipsoid(pos,Vector3.ONE*size,4,6,func(d: Vector3) -> Color:
					return pearl.lerp(web,0.54*_ss(0.6,1,-d.y)))
	# The ears open like cupped petals. Vampire squid fins sit farther
	# back, higher on the mantle, with a narrow swept leading edge.
	for sx: float in [-1.0,1.0]:
		f.add_grid(16 if det else 8,8 if det else 4,func(u: float,v: float) -> Array:
			var w := (2*v-1)*sqrt(maxf(0,1-pow(u,4)))
			var bowl := sin(PI*u)
			var p := Vector3(0.105+0.285*u,0.145+0.071*u+0.065*bowl,0.03+0.094*u)
			p += Vector3(-0.045*w,w*(0.053+0.067*bowl)-0.028*w*w,0.082*w-0.062*bowl*sin(PI*v))
			if not dumbo:
				p = Vector3(0.08+0.171*u,0.203+0.11*u+0.036*bowl,0.054+0.17*u)
				p += Vector3(-0.046*w,w*(0.044+0.045*bowl),0.04*w-0.031*sin(PI*v))
			p.x *= sx
			var edge := _ss(0.69,1,absf(w)+u*u*0.7)
			var col := web.lerp(cheek,0.2+0.76*u)
			return [p,col.lerp(pearl,edge*0.82),Vector2(u,v)],sx<0)
	var eye := Vector3(0.112,0.051,-0.149) if dumbo else Vector3(0.115,0.069,-0.123)
	var radius := 0.041 if dumbo else 0.055
	for sx: float in [-1.0,1.0]:
		var socket := Vector3(eye.x*sx,eye.y,eye.z)*0.79
		b.add_ellipsoid(socket,Vector3.ONE*radius*1.15,8 if det else 5,12 if det else 8,
			func(d: Vector3) -> Color: return web.lerp(cheek,0.72+0.26*d.y))
	e.add_eye_pair(eye*0.93,radius,iris,det,1.01 if dumbo else 0.86)


static func _build_nautilus(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var cream := Color("f2e6cf")
	var rust := Color("a84828")
	# A rounded shell with a recessed umbilicus and raised spiral lip.
	var shell := Vector3(0,0.033,0.076)
	b.add_ellipsoid(shell,Vector3(0.15,0.246,0.248),24 if det else 12,32 if det else 16,
		func(d: Vector3) -> Color: return cream.lerp(Color("c6ac87"),0.54*absf(d.x)))
	for sx: float in [-1.0,1.0]:
		b.add_smooth_tube(60 if det else 30,6 if det else 4,
			func(u: float) -> Vector3:
				var a := 2.3 + TAU*1.62*u
				var r := 0.012 + 0.212*pow(u,1.62)
				var x := 0.15 * sqrt(maxf(0.0,1.0-pow(r/0.248,2.0)))
				return shell + Vector3(x*sx,sin(a)*r,cos(a)*r),
			func(u: float) -> float: return 0.005+0.007*u,
			func(_u: float, v: float) -> Color: return rust.lerp(cream,0.52 + 0.42*cos(v*TAU)))
	b.add_ellipsoid(Vector3(0,-0.043,-0.14),Vector3(0.117,0.084,0.112),10,14,
		func(d: Vector3) -> Color: return cream.lerp(rust,0.38-0.24*d.y))
	b.add_ellipsoid(Vector3(0,0.016,-0.165),Vector3(0.112,0.055,0.13),8,12,
		func(d: Vector3) -> Color: return rust.lerp(cream,0.45+0.24*d.y))
	for i in 14:
		var a := TAU * i / 14.0
		f.add_smooth_tube(10 if det else 5, 6 if det else 4,
			func(u: float) -> Vector3:
				var r := 0.042 + u*u*0.092
				return Vector3(cos(a)*r, -0.054 + sin(a)*r*0.61 - 0.047*u*u, -0.19 - u*(0.175+0.029*cos(5*a))),
			func(u: float) -> float: return lerpf(0.014, 0.003, u),
			func(u: float, _v: float) -> Color: return cream.lerp(rust, 0.12 + 0.43*pow(u,5.0)))
	e.add_eye_pair(Vector3(0.106,-0.045,-0.175),0.033,Color("f0e4cc"),det,0.34)


static func _build_deep_minnow(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, kind: String) -> void:
	var lantern := kind == "lantern"
	var base := Color("172856") if lantern else Color("16132c")
	var glow := Color("58e2ff") if lantern else Color("46eed2")
	var flank := Color("5770a4") if lantern else Color("25566b")
	b.add_fish_body(32 if det else 16,18 if det else 10,-0.458,0.32,
		func(u: float) -> Vector4:
			var s := pow(maxf(0,sin(pow(u,0.63)*PI)),0.82)
			if lantern:
				return Vector4(0.078*s,0.095*s,0.117*s,-0.013*s)
			return Vector4(0.128*s,0.192*s,0.136*s,-0.024*_ss(0.18,0,u)),
		func(_u: float,_v: float,_p: Vector3,ct: float) -> Color:
			return base.lerp(flank,_ss(0.33,-0.79,ct)))
	if lantern:
		_median(f,-0.088,0.065,0.076,0.076,base,flank,det,5)
		_median(f,0.031,0.228,-0.04,0.061,base,flank,det)
		_median(f,0.198,0.239,0.029,0.024,flank,glow,det)
		_pelvics(f,0.034,-0.089,-0.056,0.061,0.072,base,flank,det)
	else:
		# The soft dorsal is separated from the sail of the first dorsal.
		_median(f,-0.228,-0.053,0.116,0.064,base,flank,det,6)
		_median(f,-0.008,0.203,0.057,0.06,base,glow.darkened(0.32),det)
		_median(f,0.014,0.215,-0.067,0.064,base,flank,det)
		for sx: float in [-1.0,1.0]:
			# Curve each luminous suborbital organ around the cheek.
			b.add_smooth_tube(12 if det else 6,8 if det else 5,
				func(u: float) -> Vector3:
					var z := -0.383+0.126*u
					var y := -0.014-0.022*sin(PI*u)
					return Vector3(sx*(b.flank_x(z,y)-0.004),y,z),
				func(u: float) -> float: return 0.002+0.017*sin(u*PI),
				func(_u: float,_v: float) -> Color: return Color(glow,0.13))
	_caudal(f,0.3,0.54,0.048,0.144 if lantern else 0.171,0.066 if lantern else 0.11,base,flank,det)
	_pectorals(f,0.068,-0.026,-0.16,0.102,0.089,base,flank,det)
	e.add_eye_pair(Vector3(0,0.026 if lantern else 0.047,-0.327),0.042 if lantern else 0.058,Color("83cbec"),det,0.21)
