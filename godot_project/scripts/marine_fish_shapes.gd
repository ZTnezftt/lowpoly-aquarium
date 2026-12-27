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
		var eval_fn: Callable = func(u: float, v: float) -> Array:
			var z: float = lerpf(z_front, z_back, u)
			var prof: Vector4 = profile_fn.call(u) as Vector4
			var hw: float = maxf(0.0018, prof.x)
			var hu: float = maxf(0.0018, prof.y)
			var hd: float = maxf(0.0018, prof.z)
			var yc: float = prof.w
			var theta: float = v * TAU
			var st: float = sin(theta)
			var ct: float = cos(theta)
			# Superellipse cross-section for beveled boxfish (boxiness < 1.0)
			if boxiness < 0.999:
				st = signf(st) * pow(absf(st), boxiness)
				ct = signf(ct) * pow(absf(ct), boxiness)
			var sx: float = st * hw
			var sy: float = (hu if ct >= 0.0 else hd) * ct + yc
			var col: Color = color_fn.call(u, v, Vector3(sx, sy, z), ct) as Color
			# Subtle gill-cover crease shadow around u = 0.24
			var gill := exp(-pow((u - 0.24) / 0.022, 2.0)) * clampf(absf(st) - 0.2, 0.0, 1.0)
			col = col.darkened(gill * 0.14)
			return [Vector3(sx, sy, z), col, Vector2(u, v)]
		add_grid(rows, cols, eval_fn, false)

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
			if embed < 0.999:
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
			var lat: float = PI * (0.5 - u)
			var lon: float = v * TAU
			var dir := Vector3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))
			var local_p := Vector3(dir.x * radii.x, dir.y * radii.y, dir.z * radii.z)
			var pos: Vector3 = center + (b * local_p)
			var col: Color = color_fn.call(dir) as Color
			return [pos, col, Vector2(dir.z, dir.y)]
		add_grid(rows, cols, eval_fn, false)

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
		add_grid(segs_len, segs_rad, eval_fn, false)
		var stride := segs_rad + 1
		if cap_start:
			var cs := verts.size()
			verts.append(centers[0])
			colors.append(color_fn.call(0.0, 0.0) as Color)
			uvs.append(Vector2.ZERO)
			for j: int in range(segs_rad):
				indices.append(cs); indices.append(start_idx + j + 1); indices.append(start_idx + j)
		if cap_end:
			var ce := verts.size()
			var last_row := start_idx + segs_len * stride
			verts.append(centers[segs_len])
			colors.append(color_fn.call(1.0, 0.0) as Color)
			uvs.append(Vector2(1.0, 0.0))
			for j: int in range(segs_rad):
				indices.append(ce); indices.append(last_row + j); indices.append(last_row + j + 1)

	func add_eye_pair(pos: Vector3, radius: float, iris_col: Color, detailed: bool) -> void:
		var rows := 10 if detailed else 6
		var cols := 12 if detailed else 7
		for sx: float in [-1.0, 1.0]:
			var ep := Vector3(pos.x * sx, pos.y, pos.z)
			add_ellipsoid(ep, Vector3(radius * 0.90, radius, radius), rows, cols, func(_d: Vector3) -> Color: return iris_col)

	func commit_to(mesh: ArrayMesh, mat: Material) -> void:
		if verts.is_empty() or indices.is_empty():
			return
		var normals := PackedVector3Array()
		normals.resize(verts.size())
		for i: int in range(normals.size()):
			normals[i] = Vector3.ZERO
		for i: int in range(0, indices.size(), 3):
			var ia: int = indices[i]
			var ib: int = indices[i + 1]
			var ic: int = indices[i + 2]
			var fn: Vector3 = (verts[ic] - verts[ia]).cross(verts[ib] - verts[ia])
			normals[ia] += fn; normals[ib] += fn; normals[ic] += fn
		for i: int in range(normals.size()):
			var n: Vector3 = normals[i]
			normals[i] = n.normalized() if n.length_squared() > 1e-10 else Vector3.UP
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
	var t := clampf((x - edge0) / maxf(0.0001, edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func build_species(id: String, body_buf: SurfBuf, fin_buf: SurfBuf, eye_buf: SurfBuf, detailed: bool) -> void:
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
				var arc := sin(v * PI * 0.85 + 0.22)
				return Vector3((x + span * arc) * sx, y - 0.04 * v + 0.018 * sin(v * PI), z + chord * (0.42 + v * 1.18)),
			func(u: float, _v: float) -> Color: return col_a.lerp(col_b, u), 0.0, 0.88, 0.008)


static func _pelvics(f: SurfBuf, x: float, y: float, z: float, drop: float, sweep_z: float, col_a: Color, col_b: Color, det: bool) -> void:
	for sx: float in [-1.0, 1.0]:
		f.add_curved_fin(5 if det else 3, 3 if det else 2,
			func(v: float) -> Vector3: return Vector3(x * sx, y, z + v * 0.045),
			func(v: float) -> Vector3: return Vector3((x + 0.025 + 0.02 * v) * sx, y - drop * (1.0 - v * 0.35), z + sweep_z + v * 0.055),
			func(u: float, _v: float) -> Color: return col_a.lerp(col_b, u), 0.0, 0.88, 0.006)


static func _caudal(f: SurfBuf, z_root: float, z_tip: float, h_root: float, h_tip: float, fork_depth: float, col_a: Color, col_b: Color, det: bool) -> void:
	f.add_curved_fin(14 if det else 6, 6 if det else 3,
		func(v: float) -> Vector3: return Vector3(0.0, (v * 2.0 - 1.0) * h_root, z_root),
		func(v: float) -> Vector3:
			var t := v * 2.0 - 1.0
			var edge := absf(t)
			var fork := (1.0 - pow(edge, 1.6)) * fork_depth
			var round_tip := 0.022 * pow(edge, 6.0) * signf(fork_depth if absf(fork_depth) > 0.001 else 1.0)
			return Vector3(0.0, t * h_tip, z_tip - fork - round_tip),
		func(u: float, v: float) -> Color:
			return col_a.lerp(col_b, clampf(u * 0.78 + absf(v * 2.0 - 1.0) * 0.25, 0.0, 1.0)), 0.003, 1.0, 0.008)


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
		func(u: float, _v: float, p: Vector3, _ct: float) -> Color:
			if u < 0.14: return rim.lerp(mask, _ss(0.08, 0.14, u))
			if u < 0.24 and p.y > -0.10: return mask.lerp(rim, _ss(0.21, 0.24, u))
			var band := sin((p.y * 26.0 + u * 6.0) * PI)
			return royal.lerp(gold, _ss(-0.18, 0.22, band)))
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
			var body_u := _ss(0.14, 1.0, u)
			var s := sin(pow(clampf(body_u, 0.0, 1.0), 0.80) * PI)
			return Vector4(0.062 * s + 0.018 * snout, 0.34 * s + 0.024 * snout, 0.31 * s + 0.018 * snout, -0.02 * snout),
		func(u: float, _v: float, p: Vector3, _ct: float) -> Color:
			if u < 0.10: return gold.lerp(blk, _ss(0.07, 0.10, u))
			if u < 0.23: return blk.lerp(white, _ss(0.20, 0.23, u))
			if u < 0.45: return white.lerp(blk, _ss(0.42, 0.45, u))
			if u < 0.68: return blk.lerp(gold, _ss(0.65, 0.68, u))
			if u < 0.83: return (gold if p.y > -0.10 else white).lerp(blk, _ss(0.80, 0.83, u))
			return blk)
	# Ultra-long gracefully curving dorsal pennant
	f.add_curved_fin(16 if det else 7, 6 if det else 3,
		func(v: float) -> Vector3: return Vector3(0.0, 0.28 * sin(lerpf(0.24, 0.90, v) * PI), lerpf(-0.22, 0.28, v)),
		func(v: float) -> Vector3:
			var pen := pow(maxf(0.0, 1.0 - v * 2.15), 1.35) * 0.48
			var zz := lerpf(-0.08, 0.36, v) + pen * 1.05
			return Vector3(0.0, 0.33 + pen * 0.92, zz),
		func(u: float, v: float) -> Color: return white if v < 0.48 else gold.lerp(blk, u * 0.65), 0.002, 0.82, 0.016)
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
	var edge_d := Color("6e3410")
	var blk := Color("10151c")
	b.add_fish_body(34 if det else 14, 20 if det else 10, -0.48, 0.33,
		func(u: float) -> Vector4:
			# Single seamless loft with graceful concave forehead tapering to forceps beak
			var beak := 1.0 - _ss(0.0, 0.24, u)
			var bu := _ss(0.12, 1.0, u)
			var s := sin(pow(clampf(bu, 0.0, 1.0), 0.80) * PI)
			var hw := maxf(0.011, 0.066 * s + 0.012 * beak)
			var hh := maxf(0.015, 0.30 * s + 0.014 * beak)
			return Vector4(hw, hh, hh * 0.96, -0.015 * beak),
		func(u: float, _v: float, p: Vector3, _ct: float) -> Color:
			# Crisp black eye-spot ringed in white on rear dorsal!
			var spot_d := Vector2((u - 0.77) * 2.4, (p.y - 0.145) * 1.4).length()
			if spot_d < 0.095:
				return blk.lerp(white, _ss(0.065, 0.095, spot_d))
			var band := 0.0
			for bc: float in [0.26, 0.46, 0.65, 0.85]:
				var bd := absf(u - bc)
				if bd < 0.055:
					var m := 1.0 - _ss(0.036, 0.052, bd)
					var rim := exp(-pow((bd - 0.038) / 0.008, 2.0))
					var c_band := copper.lerp(edge_d, rim * 0.55)
					return white.lerp(c_band, m)
			return white.lerp(copper, band))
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
	b.add_fish_body(28 if det else 12, 18 if det else 10, -0.44, 0.34,
		func(u: float) -> Vector4:
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.72) * PI)
			return Vector4(0.118 * s, 0.165 * s, 0.155 * s, 0.0),
		func(u: float, _v: float, _p: Vector3, _ct: float) -> Color:
			var st := _ss(-0.2, 0.2, sin(u * 42.0))
			return maroon.lerp(cream, st))
	# Sculpted scalloped basal dorsal webbing + 11 backward-curving venomous spines
	f.add_curved_fin(22 if det else 10, 4,
		func(v: float) -> Vector3: return Vector3(0.0, 0.125 * sin(lerpf(0.22, 0.88, v) * PI), lerpf(-0.25, 0.24, v)),
		func(v: float) -> Vector3:
			var scallop := 0.045 * absf(sin(v * PI * 10.0))
			return Vector3(0.0, 0.20 + scallop, lerpf(-0.20, 0.30, v)),
		func(u: float, v: float) -> Color: return maroon.lerp(cream, _ss(0.4, 0.6, sin(v * 34.0)) * (1.0 - u * 0.3)))
	var spines := 11 if det else 7
	for i: int in range(spines):
		var tf := float(i) / float(maxi(1, spines - 1))
		var zr := lerpf(-0.26, 0.19, tf)
		var sp_h := lerpf(0.44, 0.22, absf(tf - 0.32))
		f.add_smooth_tube(6, 5,
			func(u: float) -> Vector3: return Vector3(0.0, 0.11 + sp_h * u, zr + 0.13 * u * u),
			func(u: float) -> float: return lerpf(0.015, 0.004, u),
			func(u: float, _v: float) -> Color: return maroon.lerp(cream, _ss(-0.2, 0.2, sin(u * 18.0))))
	# Sweeping feathered pectoral wings
	for sx: float in [-1.0, 1.0]:
		for k: int in range(6 if det else 3):
			var kt := float(k) / float(5 if det else 2)
			var ang := lerpf(-0.42, 0.72, kt)
			f.add_curved_fin(3, 4,
				func(v: float) -> Vector3: return Vector3(0.08 * sx, -0.02, -0.18 + kt * 0.12 + (v - 0.5) * 0.036),
				func(v: float) -> Vector3: return Vector3((0.46 + 0.06 * sin(kt * PI)) * sx, -0.06 + sin(ang) * 0.19, -0.02 + kt * 0.26 + (v - 0.5) * 0.026),
				func(u: float, _v: float) -> Color: return maroon.lerp(cream, _ss(-0.2, 0.2, sin(u * 16.0))), 0.0, 0.92, 0.01)
	_caudal(f, 0.31, 0.52, 0.065, 0.17, -0.04, cream, maroon, det)
	f.add_curved_fin(8 if det else 4, 4,
		func(v: float) -> Vector3: return Vector3(0.0, -0.11, lerpf(0.06, 0.28, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.24, lerpf(0.12, 0.38, v)),
		func(u: float, _v: float) -> Color: return cream.lerp(maroon, u * 0.55))
	e.add_eye_pair(Vector3(0.072, 0.055, -0.27), 0.029, Color("f0c65d"), det)


static func _build_boxfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, is_puffer: bool) -> void:
	var base_c := Color("2b2424") if is_puffer else Color("f5c822")
	var spot_c := Color("f5f3ec") if is_puffer else Color("1c1f24")
	var belly_c := Color("dfd5be") if is_puffer else Color("fff09e")
	b.add_fish_body(28 if det else 12, 22 if det else 12, -0.40, 0.28,
		func(u: float) -> Vector4:
			var s := pow(sin(clampf(u, 0.0, 1.0) * PI), 0.42)
			var ped := _ss(0.80, 1.0, u)
			if is_puffer:
				return Vector4(0.22 * s + 0.03 * ped, 0.21 * s + 0.03 * ped, 0.20 * s + 0.03 * ped, 0.0)
			return Vector4(0.175 * s + 0.025 * ped, 0.175 * s + 0.025 * ped, 0.175 * s + 0.025 * ped, 0.0),
		func(u: float, v: float, p: Vector3, ct: float) -> Color:
			if ct < -0.55:
				return belly_c.lerp(base_c, _ss(-0.55, -0.25, ct))
			var dots := sin(u * 28.0) * cos(v * 24.0)
			var dm := _ss(0.48, 0.68, dots)
			return base_c.lerp(spot_c, dm),
		1.0 if is_puffer else 0.56)
	_pectorals(f, 0.17, -0.02, -0.10, 0.13, 0.09, base_c.lightened(0.2), Color("f8f2d8"), det)
	f.add_curved_fin(7 if det else 3, 4,
		func(v: float) -> Vector3: return Vector3(0.0, 0.15, lerpf(0.05, 0.20, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.27 * sin(v * PI * 0.8 + 0.2) + 0.04, lerpf(0.10, 0.27, v)),
		func(u: float, _v: float) -> Color: return base_c.lerp(spot_c, u * 0.35))
	f.add_curved_fin(6 if det else 3, 3,
		func(v: float) -> Vector3: return Vector3(0.0, -0.15, lerpf(0.08, 0.21, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.24, lerpf(0.14, 0.27, v)),
		func(u: float, _v: float) -> Color: return belly_c.lerp(base_c, u * 0.5))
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
	f.add_curved_fin(8 if det else 4, 5 if det else 2,
		func(v: float) -> Vector3: return Vector3(0.0, 0.09, lerpf(-0.22, -0.03, v)),
		func(v: float) -> Vector3:
			var tall := pow(1.0 - v, 1.25) * 0.34
			return Vector3(0.0, 0.15 + tall, lerpf(-0.08, 0.24, v) + tall * 0.42),
		func(u: float, _v: float) -> Color: return ivory.lerp(flame, u))
	f.add_curved_fin(10 if det else 4, 4,
		func(v: float) -> Vector3: return Vector3(0.0, 0.08, lerpf(0.0, 0.30, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.175, lerpf(0.04, 0.36, v)),
		func(u: float, _v: float) -> Color: return flame.lerp(Color("ffbe33"), u))
	f.add_curved_fin(10 if det else 4, 4,
		func(v: float) -> Vector3: return Vector3(0.0, -0.08, lerpf(0.04, 0.30, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.165, lerpf(0.08, 0.36, v)),
		func(u: float, _v: float) -> Color: return flame.lerp(Color("ffbe33"), u))
	_caudal(f, 0.33, 0.54, 0.052, 0.135, -0.03, flame, Color("ffd244"), det)
	_pectorals(f, 0.055, -0.02, -0.18, 0.11, 0.06, ivory, Color("f8d6c0"), det)
	e.add_eye_pair(Vector3(0.042, 0.032, -0.32), 0.024, Color("d4c4f4"), det)


static func _build_anthias(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var mag := Color("d63aa4")
	var amber := Color("f89c32")
	b.add_fish_body(28 if det else 12, 18 if det else 10, -0.46, 0.30,
		func(u: float) -> Vector4:
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.72) * PI)
			return Vector4(0.076 * s, 0.165 * s, 0.152 * s, 0.0),
		func(_u: float, _v: float, p: Vector3, _ct: float) -> Color:
			return amber.lerp(mag, _ss(-0.08, 0.14, p.y)))
	f.add_curved_fin(12 if det else 5, 4,
		func(v: float) -> Vector3: return Vector3(0.0, 0.145 * sin(lerpf(0.20, 0.90, v) * PI), lerpf(-0.22, 0.26, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.24, lerpf(-0.14, 0.34, v)),
		func(u: float, _v: float) -> Color: return mag.lerp(Color("ff7ad8"), u))
	f.add_curved_fin(8 if det else 4, 3,
		func(v: float) -> Vector3: return Vector3(0.0, -0.13 * sin(lerpf(0.32, 0.90, v) * PI), lerpf(-0.04, 0.26, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.22, lerpf(0.02, 0.34, v)),
		func(u: float, _v: float) -> Color: return amber.lerp(mag, u))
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
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.72) * PI)
			return Vector4(0.076 * s, 0.172 * s, 0.160 * s, 0.0),
		func(_u: float, _v: float, p: Vector3, _ct: float) -> Color:
			return belly.lerp(cyan.lerp(sea_green, 0.32), _ss(-0.10, 0.12, p.y)))
	f.add_curved_fin(10 if det else 5, 4,
		func(v: float) -> Vector3: return Vector3(0.0, 0.155 * sin(lerpf(0.2, 0.9, v) * PI), lerpf(-0.20, 0.24, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.235, lerpf(-0.14, 0.32, v)),
		func(u: float, _v: float) -> Color: return cyan.lerp(belly, u * 0.45))
	f.add_curved_fin(8 if det else 4, 3,
		func(v: float) -> Vector3: return Vector3(0.0, -0.14 * sin(lerpf(0.32, 0.9, v) * PI), lerpf(-0.04, 0.24, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.22, lerpf(0.02, 0.30, v)),
		func(u: float, _v: float) -> Color: return cyan.lerp(belly, u * 0.55))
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
	f.add_curved_fin(14 if det else 6, 5,
		func(v: float) -> Vector3: return Vector3(0.0, 0.24 * sin(lerpf(0.22, 0.92, v) * PI), lerpf(-0.22, 0.28, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.34 * sin(v * PI) + 0.05, lerpf(-0.18, 0.39, v)),
		func(u: float, _v: float) -> Color: return tang.lerp(gold, u * 0.35))
	f.add_curved_fin(10 if det else 4, 4,
		func(v: float) -> Vector3: return Vector3(0.0, -0.22 * sin(lerpf(0.32, 0.92, v) * PI), lerpf(-0.10, 0.28, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.32 * sin(v * PI) - 0.03, lerpf(-0.08, 0.37, v)),
		func(u: float, _v: float) -> Color: return tang.lerp(gold, u * 0.35))
	_caudal(f, 0.29, 0.51, 0.085, 0.215, 0.06, tang, gold, det)
	_pectorals(f, 0.072, -0.05, -0.18, 0.13, 0.09, tang, gold, det)
	_pelvics(f, 0.025, -0.21, -0.12, 0.11, 0.08, tang, gold, det)
	e.add_eye_pair(Vector3(0.056, 0.068, -0.30), 0.028, Color("ffd28c"), det)


static func _build_seahorse(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, leafy: bool) -> void:
	var c_main := Color("c99224") if not leafy else Color("b47c28")
	var c_dark := Color("7a5010") if not leafy else Color("4a6e22")
	var spine_fn: Callable = func(u: float) -> Vector3:
		if u < 0.20:
			var st := u / 0.20
			return Vector3(0.0, lerpf(0.31, 0.32, st), lerpf(-0.27, -0.04, st))
		elif u < 0.62:
			var bt := (u - 0.20) / 0.42
			return Vector3(0.0, lerpf(0.32, -0.10, bt), lerpf(-0.04, 0.02, bt) - sin(bt * PI) * 0.055)
		else:
			var tt := (u - 0.62) / 0.38
			var a := tt * PI * 1.65
			var r := lerpf(0.11, 0.040, tt)
			return Vector3(0.0, -0.19 - sin(a) * r, -0.03 + cos(a) * r)
	var rad_fn: Callable = func(u: float) -> float:
		var rib := 1.0 + 0.08 * sin(u * 68.0) if (u > 0.22 and u < 0.85) else 1.0
		if u < 0.05: return lerpf(0.028, 0.019, u / 0.05) # flared trumpet tip!
		if u < 0.20: return lerpf(0.019, 0.048, (u - 0.05) / 0.15)
		if u < 0.60: return (0.052 + sin(((u - 0.20) / 0.40) * PI) * 0.072) * rib
		return lerpf(0.052, 0.011, (u - 0.60) / 0.40) * rib
	b.add_smooth_tube(38 if det else 18, 12 if det else 7, spine_fn, rad_fn,
		func(u: float, _v: float) -> Color: return c_main.lerp(c_dark, 0.42 + 0.42 * sin(u * 40.0)), Vector2(0.88, 1.0), true, true)
	# Flared coronet crown flush on top of skull
	b.add_smooth_tube(5, 8,
		func(u: float) -> Vector3: return Vector3(0.0, lerpf(0.32, 0.40, u), lerpf(-0.04, -0.01, u)),
		func(u: float) -> float: return lerpf(0.040, 0.052, u),
		func(u: float, _v: float) -> Color: return c_dark.lerp(c_main, u * 0.4), Vector2.ONE, false, true)
	# Fluttering fan dorsal fin
	f.add_curved_fin(8 if det else 4, 4,
		func(v: float) -> Vector3: return Vector3(0.0, lerpf(0.03, 0.17, v), 0.04),
		func(v: float) -> Vector3: return Vector3(0.0, lerpf(0.00, 0.20, v), 0.17 + 0.03 * sin(v * PI)),
		func(u: float, _v: float) -> Color: return Color("f2cf78").lerp(c_main, u * 0.5), 0.0, 0.90, 0.012)
	if leafy:
		var leaf_pts := [
			[Vector3(0.0, 0.34, -0.03), Vector3(0.0, 0.56, 0.10)],
			[Vector3(0.04, 0.22, 0.02), Vector3(0.25, 0.30, 0.16)],
			[Vector3(-0.04, 0.22, 0.02), Vector3(-0.25, 0.30, 0.16)],
			[Vector3(0.04, 0.05, 0.06), Vector3(0.22, -0.05, 0.25)],
			[Vector3(-0.04, 0.05, 0.06), Vector3(-0.22, -0.05, 0.25)],
			[Vector3(0.03, -0.06, -0.05), Vector3(0.16, -0.20, -0.18)],
			[Vector3(-0.03, -0.06, -0.05), Vector3(-0.16, -0.20, -0.18)],
			[Vector3(0.0, -0.18, 0.05), Vector3(0.0, -0.32, 0.24)],
		]
		for lp: Array in leaf_pts:
			var p0: Vector3 = lp[0]
			var p1: Vector3 = lp[1]
			var mid_d := (p1 - p0).normalized()
			var side_ax := mid_d.cross(Vector3.UP)
			if side_ax.length_squared() < 0.01:
				side_ax = Vector3.RIGHT
			side_ax = side_ax.normalized()
			f.add_curved_fin(8, 3,
				func(v: float) -> Vector3: return p0.lerp(p1, v),
				func(v: float) -> Vector3:
					var w := sin(v * PI) * 0.072 * (1.0 + 0.30 * sin(v * PI * 3.0))
					return p0.lerp(p1, v) + side_ax * w,
				func(u: float, v: float) -> Color: return c_main.lerp(Color("4c842e"), clampf(v * 0.65 + u * 0.45, 0.0, 1.0)), 0.004, 1.0, 0.018)
	e.add_eye_pair(Vector3(0.048, 0.318, -0.095), 0.022, Color("f5e08e"), det)


static func _build_rockfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var olive := Color("55663c")
	var bronze := Color("8c6838")
	var belly := Color("cfc4a2")
	b.add_fish_body(28 if det else 12, 18 if det else 10, -0.46, 0.33,
		func(u: float) -> Vector4:
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.72) * PI)
			return Vector4(0.118 * s, 0.195 * s, 0.175 * s, 0.0),
		func(u: float, v: float, p: Vector3, _ct: float) -> Color:
			var mot := _ss(0.25, 0.75, sin(u * 20.0 + sin(v * 9.0) * 1.4) * 0.5 + 0.5)
			return belly.lerp(olive.lerp(bronze, mot), _ss(-0.08, 0.14, p.y)))
	f.add_curved_fin(16 if det else 7, 5,
		func(v: float) -> Vector3: return Vector3(0.0, 0.175 * sin(lerpf(0.22, 0.90, v) * PI), lerpf(-0.22, 0.25, v)),
		func(v: float) -> Vector3:
			var serrate := 0.032 * absf(sin(v * PI * 7.0)) if v < 0.6 else 0.04
			return Vector3(0.0, 0.26 + serrate, lerpf(-0.18, 0.31, v)),
		func(u: float, _v: float) -> Color: return olive.lerp(Color("c9b168"), u * 0.55))
	f.add_curved_fin(8 if det else 4, 3,
		func(v: float) -> Vector3: return Vector3(0.0, -0.13, lerpf(0.06, 0.25, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.24, lerpf(0.12, 0.32, v)),
		func(u: float, _v: float) -> Color: return bronze.lerp(belly, u * 0.4))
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
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.72) * PI)
			return Vector4(0.118 * s, 0.21 * s, 0.19 * s, 0.0),
		func(u: float, v: float, p: Vector3, _ct: float) -> Color:
			if u < 0.12: return Color("68e8de").lerp(turq, _ss(0.08, 0.12, u))
			if u < 0.28 and p.y < 0.0: return rose.lerp(turq, _ss(0.22, 0.28, u))
			var sc := 0.5 + 0.5 * sin(u * 32.0 + v * 12.0)
			return turq.lerp(royal, _ss(-0.08, 0.18, p.y)).lerp(rose, sc * 0.22))
	f.add_curved_fin(14 if det else 6, 4,
		func(v: float) -> Vector3: return Vector3(0.0, 0.19 * sin(lerpf(0.24, 0.90, v) * PI), lerpf(-0.22, 0.27, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.27, lerpf(-0.18, 0.34, v)),
		func(u: float, _v: float) -> Color: return royal.lerp(rose, u * 0.72))
	f.add_curved_fin(10 if det else 4, 3,
		func(v: float) -> Vector3: return Vector3(0.0, -0.16 * sin(lerpf(0.32, 0.90, v) * PI), lerpf(0.0, 0.27, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.25, lerpf(0.04, 0.34, v)),
		func(u: float, _v: float) -> Color: return turq.lerp(rose, u * 0.65))
	_caudal(f, 0.30, 0.53, 0.08, 0.22, 0.12, turq, rose, det)
	_pectorals(f, 0.092, -0.05, -0.18, 0.15, 0.08, turq, Color("72e8de"), det)
	e.add_eye_pair(Vector3(0.068, 0.065, -0.29), 0.028, Color("ffbe78"), det)


static func _build_serpent(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, kind: String) -> void:
	var is_oar := (kind == "oar")
	var is_moray := (kind == "moray")
	var c_body := Color("62982a") if is_moray else (Color("c8d8e6") if is_oar else Color("247498"))
	var c_fin := Color("88c234") if is_moray else (Color("e8342e") if is_oar else Color("68c6e0"))
	var hw := 0.064 if is_moray else (0.026 if is_oar else 0.022)
	var hh := 0.084 if is_moray else (0.095 if is_oar else 0.024)
	var path_fn: Callable = func(u: float) -> Vector3:
		var sway := sin(u * TAU * 1.15) * (0.045 if is_moray else (0.032 if is_oar else 0.012))
		return Vector3(sway, 0.0, lerpf(-0.49, 0.50, u))
	var rad_fn: Callable = func(u: float) -> float:
		var taper := 1.0 - pow(u, 2.2) * 0.86
		var head := 1.0 if u > 0.12 else lerpf(0.68 if is_moray else (0.78 if is_oar else 0.55), 1.0, u / 0.12)
		return maxf(0.008, hw * taper * head)
	b.add_smooth_tube(36 if det else 18, 12 if det else 8, path_fn, rad_fn,
		func(u: float, _v: float) -> Color:
			if kind == "pipe":
				return c_body.lerp(Color("f2de6d"), _ss(-0.2, 0.2, sin(u * 46.0)))
			if is_oar:
				return c_body.lerp(Color("526d85"), 0.35 * maxf(0.0, sin(u * 32.0)))
			return c_body.lerp(Color("3b641c"), 0.38 * (0.5 + 0.5 * sin(u * 16.0))),
		Vector2(1.0, hh / hw), true, true)
	# Continuous undulating dorsal ribbon (4 arching scarlet crown plumes on Oarfish!)
	f.add_curved_fin(24 if det else 12, 4,
		func(v: float) -> Vector3:
			var p := path_fn.call(lerpf(0.10, 0.98, v)) as Vector3
			return Vector3(p.x, hh * 0.82 * (1.0 - pow(v, 2.0) * 0.82), p.z),
		func(v: float) -> Vector3:
			var p := path_fn.call(lerpf(0.10, 0.98, v)) as Vector3
			return Vector3(p.x, hh * 1.48 * (1.0 - pow(v, 2.2) * 0.78), p.z + 0.02),
		func(u: float, _v: float) -> Color: return c_fin.lerp(c_fin.lightened(0.28), u * 0.45), 0.0, 1.0, 0.0)
	if is_oar:
		for k: int in range(4):
			var kt := float(k) / 3.0
			f.add_smooth_tube(8, 5,
				func(u: float) -> Vector3: return Vector3(0.0, 0.08 + u * (0.28 - kt * 0.04), -0.40 + kt * 0.05 + u * u * 0.20),
				func(u: float) -> float: return lerpf(0.012, 0.004, u),
				func(_u: float, _v: float) -> Color: return Color("ee3228"))
	if is_moray:
		e.add_eye_pair(Vector3(0.036, 0.028, -0.37), 0.020, Color("f5e058"), det)
	elif is_oar:
		e.add_eye_pair(Vector3(0.022, 0.022, -0.40), 0.024, Color("ffdfcc"), det)
	else:
		e.add_eye_pair(Vector3(0.018, 0.012, -0.36), 0.013, Color("e6f8ff"), det)


# =============================================================================
# Zone 2: Pelagic Blue (蔚蓝远洋, 8)
# =============================================================================
static func _build_manta_ray(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var top_c := Color("1a2d40")
	var chev_c := Color("88b4cc")
	var belly_c := Color("e6eef2")
	# Unified seamless diamond hydrofoil wingspan (x in [-0.74, +0.74])
	b.add_fish_body(28 if det else 14, 24 if det else 12, -0.38, 0.26,
		func(u: float) -> Vector4:
			var w_env := pow(sin(clampf(u, 0.0, 1.0) * PI), 0.68)
			var thick := sin(u * PI)
			return Vector4(0.14 + 0.58 * w_env, 0.072 * thick, 0.058 * thick, 0.0),
		func(u: float, _v: float, p: Vector3, ct: float) -> Color:
			if ct < -0.05: return belly_c
			if u > 0.14 and u < 0.34 and absf(p.x) > 0.06 and absf(p.x) < 0.28:
				return top_c.lerp(chev_c, 0.45)
			return top_c)
	for sx: float in [-1.0, 1.0]:
		# Swept curved wingtip foils
		f.add_curved_fin(10 if det else 5, 4,
			func(v: float) -> Vector3: return Vector3(0.56 * sx, 0.0, lerpf(-0.14, 0.10, v)),
			func(v: float) -> Vector3: return Vector3(0.84 * sx, 0.025 * (1.0 - v), lerpf(-0.02, 0.28, v)),
			func(_u: float, _v: float) -> Color: return top_c.lerp(chev_c, 0.25), 0.0, 0.94, 0.015)
		# Curved cephalic feeding horns flanking mouth (-Z)
		f.add_smooth_tube(8, 6,
			func(u: float) -> Vector3: return Vector3((0.12 - u * 0.03) * sx, -0.01 * u, lerpf(-0.32, -0.54, u)),
			func(u: float) -> float: return lerpf(0.032, 0.014, u),
			func(_u: float, _v: float) -> Color: return top_c)
	# Small dorsal fin & slender whip tail
	f.add_curved_fin(4, 3,
		func(v: float) -> Vector3: return Vector3(0.0, 0.03, lerpf(0.14, 0.22, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.09, lerpf(0.18, 0.24, v)),
		func(_u: float, _v: float) -> Color: return top_c)
	b.add_smooth_tube(14 if det else 6, 6,
		func(u: float) -> Vector3: return Vector3(0.0, 0.0, lerpf(0.20, 0.68, u)),
		func(u: float) -> float: return lerpf(0.030, 0.004, u),
		func(_u: float, _v: float) -> Color: return top_c)
	e.add_eye_pair(Vector3(0.16, 0.015, -0.33), 0.017, Color("c4e4f2"), det)


static func _build_sea_turtle(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var shell_d := Color("345638")
	var shell_l := Color("6e8c44")
	var plastron := Color("d4c492")
	var skin := Color("567a4c")
	# Heart-shaped domed carapace with hexagonal scute shading
	b.add_ellipsoid(Vector3(0.0, 0.02, 0.04), Vector3(0.25, 0.135, 0.34), 18 if det else 10, 18 if det else 10,
		func(d: Vector3) -> Color:
			if d.y < -0.14: return plastron
			var scute := _ss(-0.2, 0.2, sin(d.x * 18.0) * cos(d.z * 16.0))
			var rim := _ss(0.84, 0.96, Vector2(d.x, d.z).length())
			return shell_d.lerp(shell_l, scute * 0.72).lerp(plastron, rim * 0.32))
	# Sculpted neck + rounded beaked head
	b.add_smooth_tube(6, 8,
		func(u: float) -> Vector3: return Vector3(0.0, lerpf(0.0, -0.01, u), lerpf(-0.24, -0.36, u)),
		func(u: float) -> float: return lerpf(0.072, 0.062, u),
		func(_u: float, _v: float) -> Color: return skin)
	b.add_ellipsoid(Vector3(0.0, -0.01, -0.40), Vector3(0.078, 0.066, 0.105), 10, 10, func(_d: Vector3) -> Color: return skin)
	# Swept curved hydrofoil foreflippers & rear paddles
	for sx: float in [-1.0, 1.0]:
		f.add_curved_fin(10 if det else 5, 5,
			func(v: float) -> Vector3: return Vector3(0.18 * sx, -0.01, lerpf(-0.18, -0.02, v)),
			func(v: float) -> Vector3:
				var arc := sin(v * PI * 0.85 + 0.15)
				return Vector3((0.56 * arc) * sx, -0.05 + 0.02 * v, lerpf(-0.04, 0.22, v)),
			func(u: float, _v: float) -> Color: return skin.darkened(u * 0.18), 0.012, 0.92, 0.025)
		b.add_ellipsoid(Vector3(0.15 * sx, -0.03, 0.36), Vector3(0.072, 0.018, 0.135), 7, 7,
			func(_d: Vector3) -> Color: return skin.darkened(0.18), Vector3(0.0, 0.45 * sx, 0.0))
	e.add_eye_pair(Vector3(0.062, 0.012, -0.44), 0.019, Color("202620"), det)


static func _build_shark(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, kind: String) -> void:
	var is_ghost := (kind == "ghost")
	var is_blacktip := (kind == "blacktip")
	var back_c := Color("627d92") if not is_ghost else Color("7ba6bd")
	var belly_c := Color("e6edf2") if not is_ghost else Color("cbe4f0")
	var tip_c := Color("10151b") if is_blacktip else (Color("48e6f5") if is_ghost else back_c.darkened(0.22))
	b.add_fish_body(32 if det else 14, 20 if det else 10, -0.49, 0.40,
		func(u: float) -> Vector4:
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.62) * PI)
			return Vector4(0.118 * s, 0.112 * s, 0.095 * s, 0.0),
		func(u: float, _v: float, p: Vector3, _ct: float) -> Color:
			if is_ghost and p.y > 0.035 and sin(u * 26.0) > 0.38:
				return Color("4ee6f5")
			return belly_c.lerp(back_c, _ss(-0.04, 0.09, p.y)))
	if kind == "hammerhead":
		# Wide sculpted swept-back T-head cephalofoil
		b.add_ellipsoid(Vector3(0.0, 0.0, -0.42), Vector3(0.30, 0.034, 0.072), 12, 16, func(_d: Vector3) -> Color: return back_c)
		e.add_eye_pair(Vector3(0.285, 0.0, -0.42), 0.024, Color("d8eef5"), det)
	else:
		e.add_eye_pair(Vector3(0.068, 0.018, -0.35), 0.020 if not is_ghost else 0.030, Color("d2ebf5") if not is_ghost else Color("a8f4ff"), det)
	# Swept iconic sickle 1st dorsal + tiny 2nd dorsal + anal + pectorals
	f.add_curved_fin(10 if det else 5, 5,
		func(v: float) -> Vector3: return Vector3(0.0, 0.095, lerpf(-0.14, 0.08, v)),
		func(v: float) -> Vector3: return Vector3(0.0, lerpf(0.34, 0.12, v), lerpf(0.04, 0.18, v)),
		func(u: float, _v: float) -> Color: return back_c.lerp(tip_c, _ss(0.55, 0.90, u)))
	f.add_curved_fin(4, 3,
		func(v: float) -> Vector3: return Vector3(0.0, 0.045, lerpf(0.22, 0.30, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.11, lerpf(0.27, 0.33, v)),
		func(u: float, _v: float) -> Color: return back_c.lerp(tip_c, _ss(0.5, 0.9, u)))
	for sx: float in [-1.0, 1.0]:
		f.add_curved_fin(8 if det else 4, 4,
			func(v: float) -> Vector3: return Vector3(0.075 * sx, -0.04, lerpf(-0.22, -0.04, v)),
			func(v: float) -> Vector3: return Vector3(0.32 * sx, -0.10, lerpf(0.03, 0.14, v)),
			func(u: float, _v: float) -> Color: return back_c.lerp(tip_c, _ss(0.58, 0.94, u)), 0.0, 0.90, 0.015)
	# True crescent heterocercal shark tail
	f.add_curved_fin(14 if det else 6, 5,
		func(v: float) -> Vector3: return Vector3(0.0, lerpf(-0.035, 0.035, v), 0.36),
		func(v: float) -> Vector3:
			var t := v * 2.0 - 1.0
			return Vector3(0.0, lerpf(-0.15, 0.28, v), 0.60 - (1.0 - absf(t)) * 0.14),
		func(u: float, _v: float) -> Color: return back_c.lerp(tip_c, _ss(0.55, 0.94, u)), 0.002, 1.0, 0.012)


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
		func(u: float, v: float) -> Color:
			return Color("102246") if (sin(u * 26.0) * sin(v * 34.0) > 0.52) else sail_c)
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
				var mt := u / 0.20
				return Vector4(0.080 * pow(mt, 0.45), 0.162 * pow(mt, 0.32), 0.135 * pow(mt, 0.42), 0.01 * (1.0 - mt))
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.65) * PI)
			return Vector4((0.088 if is_mahi else 0.148) * s, 0.168 * s, 0.155 * s, 0.0),
		func(u: float, _v: float, p: Vector3, _ct: float) -> Color:
			var base := mid_c.lerp(top_c, _ss(-0.08, 0.14, p.y))
			if is_mahi and sin(u * 30.0) * sin(p.y * 42.0) > 0.58:
				return Color("24d4ff")
			return base)
	f.add_curved_fin(16 if det else 7, 4,
		func(v: float) -> Vector3: return Vector3(0.0, 0.145 * sin(lerpf(0.20, 0.88, v) * PI), lerpf(-0.26 if is_mahi else -0.05, 0.27, v)),
		func(v: float) -> Vector3: return Vector3(0.0, (0.26 if is_mahi else 0.25) - 0.05 * v, lerpf(-0.22 if is_mahi else 0.0, 0.31, v)),
		func(_u: float, _v: float) -> Color: return fin_c)
	if not is_mahi:
		# Iconic golden tuna finlets along caudal peduncle!
		for k: int in range(5):
			var kz := lerpf(0.16, 0.31, float(k) / 4.0)
			for sy: float in [-1.0, 1.0]:
				f.add_curved_fin(2, 2,
					func(v: float) -> Vector3: return Vector3(0.0, 0.068 * sy, kz + v * 0.022),
					func(v: float) -> Vector3: return Vector3(0.0, 0.108 * sy, kz + 0.015 + v * 0.016),
					func(_u: float, _v: float) -> Color: return fin_c)
	_caudal(f, 0.34, 0.57, 0.045, 0.25, 0.18, fin_c, top_c, det)
	_pectorals(f, 0.098, -0.04, -0.20, 0.16, 0.06, top_c, mid_c, det)
	e.add_eye_pair(Vector3(0.062 if is_mahi else 0.088, 0.048, -0.32), 0.026, Color("ffe8a0"), det)


static func _build_sunfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var slate := Color("738ea2")
	var pale := Color("d6e2ea")
	b.add_fish_body(24 if det else 12, 20 if det else 12, -0.34, 0.28,
		func(u: float) -> Vector4:
			var s := sin(clampf(u, 0.0, 1.0) * PI)
			return Vector4(0.098 * s, 0.31 * pow(s, 0.65), 0.30 * pow(s, 0.65), 0.0),
		func(_u: float, _v: float, p: Vector3, _ct: float) -> Color:
			return pale.lerp(slate, _ss(-0.12, 0.24, p.y)))
	f.add_curved_fin(8 if det else 4, 5,
		func(v: float) -> Vector3: return Vector3(0.0, 0.23, lerpf(0.04, 0.23, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.58 * sin(v * PI * 0.72 + 0.22), lerpf(0.14, 0.24, v)),
		func(_u: float, _v: float) -> Color: return slate.darkened(0.14))
	f.add_curved_fin(8 if det else 4, 5,
		func(v: float) -> Vector3: return Vector3(0.0, -0.22, lerpf(0.04, 0.23, v)),
		func(v: float) -> Vector3: return Vector3(0.0, -0.56 * sin(v * PI * 0.72 + 0.22), lerpf(0.14, 0.24, v)),
		func(_u: float, _v: float) -> Color: return slate.darkened(0.14))
	f.add_curved_fin(12 if det else 5, 3,
		func(v: float) -> Vector3: return Vector3(0.0, lerpf(-0.22, 0.22, v), 0.23),
		func(v: float) -> Vector3: return Vector3(0.0, lerpf(-0.22, 0.22, v), 0.35 + 0.03 * sin(v * PI * 5.0)),
		func(_u: float, _v: float) -> Color: return slate.lerp(pale, 0.35))
	_pectorals(f, 0.075, -0.02, -0.08, 0.12, 0.08, slate, pale, det)
	e.add_eye_pair(Vector3(0.072, 0.08, -0.22), 0.026, Color("dceef5"), det)


# =============================================================================
# Zone 3: Abyssal Deep (幽蓝深海, 8)
# =============================================================================
static func _build_anglerfish(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var dark := Color("332342")
	var belly := Color("4c3258")
	var lure_c := Color("62f8ff")
	b.add_ellipsoid(Vector3(0.0, 0.0, 0.02), Vector3(0.20, 0.19, 0.26), 18 if det else 10, 18 if det else 10,
		func(d: Vector3) -> Color: return belly.lerp(dark, clampf(d.y * 0.6 + 0.4, 0.0, 1.0)))
	# Lower protruding gaping jaw
	b.add_ellipsoid(Vector3(0.0, -0.075, -0.17), Vector3(0.14, 0.065, 0.11), 10, 10, func(_d: Vector3) -> Color: return belly)
	b.add_smooth_tube(12, 6,
		func(u: float) -> Vector3: return Vector3(0.0, 0.15 + sin(u * PI * 0.85) * 0.22, lerpf(-0.10, -0.45, u)),
		func(u: float) -> float: return lerpf(0.015, 0.005, u),
		func(_u: float, _v: float) -> Color: return dark)
	e.add_ellipsoid(Vector3(0.0, 0.25, -0.47), Vector3(0.048, 0.048, 0.048), 10, 10, func(_d: Vector3) -> Color: return lure_c)
	for i: int in range(6):
		var tx := lerpf(-0.10, 0.10, float(i) / 5.0)
		e.add_smooth_tube(4, 5,
			func(u: float) -> Vector3: return Vector3(tx, -0.055 + u * 0.065, -0.24 - u * 0.02),
			func(u: float) -> float: return lerpf(0.012, 0.002, u),
			func(_u: float, _v: float) -> Color: return Color("f4f2ea"))
	_caudal(f, 0.24, 0.50, 0.07, 0.185, -0.03, dark, Color("72548a"), det)
	_pectorals(f, 0.17, -0.02, -0.04, 0.13, 0.08, dark, Color("6c4e82"), det)
	e.add_eye_pair(Vector3(0.115, 0.085, -0.18), 0.028, Color("d4f8ff"), det)


static func _build_cephalopod(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, kind: String) -> void:
	var is_dumbo := (kind == "dumbo")
	var mantle_c := Color("f0a096") if is_dumbo else Color("861632")
	var web_c := Color("f6bfb0") if is_dumbo else Color("540c22")
	b.add_ellipsoid(Vector3(0.0, 0.11, 0.0), Vector3(0.185, 0.21, 0.185), 18 if det else 10, 18 if det else 10,
		func(d: Vector3) -> Color: return mantle_c.lerp(web_c, clampf(-d.y * 0.65, 0.0, 1.0)))
	# Broad rounded ear-like flapping fins
	for sx: float in [-1.0, 1.0]:
		f.add_curved_fin(10 if det else 5, 5,
			func(v: float) -> Vector3: return Vector3(0.14 * sx, lerpf(0.09, 0.22, v), 0.0),
			func(v: float) -> Vector3:
				var arc := sin(v * PI)
				return Vector3((0.28 + 0.15 * arc) * sx, lerpf(0.07, 0.28, v), 0.02 * arc),
			func(u: float, _v: float) -> Color: return mantle_c.lerp(web_c, u * 0.45), 0.008, 0.96, 0.015)
	# Webbed umbrella skirt uniting all 8 curved arms!
	var arms := 8
	b.add_grid(10 if det else 5, 24 if det else 12,
		func(u: float, v: float) -> Array:
			var ang := v * TAU
			var scallop := 1.0 - 0.12 * absf(sin(ang * 4.0))
			var r := lerpf(0.10, (0.29 if not is_dumbo else 0.23) * scallop, pow(u, 0.85))
			var y := lerpf(0.02, -0.22 * scallop, u)
			var col := web_c.lerp(Color("4cf2ff"), (1.0 - _ss(0.65, 1.0, u)) * 0.0)
			return [Vector3(cos(ang) * r, y, sin(ang) * r), col, Vector2(u, v)])
	for i: int in range(arms):
		var ang := TAU * float(i) / float(arms)
		b.add_smooth_tube(10 if det else 5, 6,
			func(u: float) -> Vector3:
				var r := lerpf(0.09, 0.30 if not is_dumbo else 0.24, pow(u, 0.85))
				return Vector3(cos(ang) * r, lerpf(0.0, -0.27, u), sin(ang) * r),
			func(u: float) -> float: return lerpf(0.044, 0.011, u),
			func(u: float, _v: float) -> Color:
				if not is_dumbo and u > 0.62: return Color("5be8ff")
				return web_c)
	e.add_eye_pair(Vector3(0.115, 0.09, -0.14), 0.032 if is_dumbo else 0.040, Color("202026") if is_dumbo else Color("4cf0ff"), det)


static func _build_nautilus(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool) -> void:
	var cream := Color("f2e6cf")
	var rust := Color("a84828")
	# Smooth 42-ring compressed logarithmic spiral chambered shell
	b.add_smooth_tube(42 if det else 20, 14 if det else 8,
		func(u: float) -> Vector3:
			var a := lerpf(-0.4, PI * 2.25, u)
			var r := lerpf(0.020, 0.205, pow(u, 1.45))
			return Vector3(0.0, sin(a) * r + 0.03, cos(a) * r + 0.05),
		func(u: float) -> float: return lerpf(0.028, 0.148, pow(u, 1.32)),
		func(u: float, _v: float) -> Color: return cream.lerp(rust, _ss(-0.15, 0.25, sin(u * 38.0))),
		Vector2(0.84, 1.0), true, false)
	# Soft leathery protective hood
	b.add_ellipsoid(Vector3(0.0, 0.10, -0.10), Vector3(0.115, 0.055, 0.12), 8, 8, func(_d: Vector3) -> Color: return rust.lerp(cream, 0.35))
	# 14 gracefully curving cream tentacles peeking naturally from aperture
	for i: int in range(14 if det else 8):
		var a := lerpf(-0.95, 0.95, float(i) / float((14 if det else 8) - 1))
		var row_y := -0.02 + 0.045 * sin(float(i) * 1.4)
		f.add_smooth_tube(6, 4,
			func(u: float) -> Vector3: return Vector3(sin(a) * 0.12 * u, row_y - u * u * 0.06, lerpf(-0.04, -0.35, u)),
			func(u: float) -> float: return lerpf(0.014, 0.004, u),
			func(_u: float, _v: float) -> Color: return cream.lerp(rust, 0.25))
	e.add_eye_pair(Vector3(0.115, 0.02, -0.14), 0.034, Color("f0e4cc"), det)


static func _build_deep_minnow(b: SurfBuf, f: SurfBuf, e: SurfBuf, det: bool, kind: String) -> void:
	var is_lantern := (kind == "lantern")
	var base_c := Color("162854") if is_lantern else Color("141a2c")
	var glow_c := Color("58f2ff") if is_lantern else Color("44ffdc")
	b.add_fish_body(28 if det else 12, 18 if det else 10, -0.44, 0.30,
		func(u: float) -> Vector4:
			var s := sin(pow(clampf(u, 0.0, 1.0), 0.72) * PI)
			return Vector4(0.090 * s, 0.148 * s, 0.138 * s, 0.0),
		func(u: float, _v: float, p: Vector3, _ct: float) -> Color:
			if is_lantern and p.y < -0.018:
				var dot := _ss(0.42, 0.68, sin(u * 46.0))
				return base_c.lerp(glow_c, dot)
			return base_c)
	if not is_lantern:
		for sx: float in [-1.0, 1.0]:
			e.add_ellipsoid(Vector3(0.068 * sx, -0.01, -0.26), Vector3(0.024, 0.022, 0.058), 8, 8, func(_d: Vector3) -> Color: return glow_c)
	f.add_curved_fin(8 if det else 4, 3,
		func(v: float) -> Vector3: return Vector3(0.0, 0.12 * sin(lerpf(0.25, 0.85, v) * PI), lerpf(-0.08, 0.18, v)),
		func(v: float) -> Vector3: return Vector3(0.0, 0.21, lerpf(-0.02, 0.24, v)),
		func(u: float, _v: float) -> Color: return base_c.lerp(glow_c, u * 0.45))
	_caudal(f, 0.28, 0.50, 0.052, 0.175, 0.12, base_c.lightened(0.2), glow_c, det)
	_pectorals(f, 0.068, -0.04, -0.16, 0.11, 0.06, base_c, glow_c, det)
	e.add_eye_pair(Vector3(0.056, 0.048, -0.28), 0.036, Color("b8f6ff"), det)
