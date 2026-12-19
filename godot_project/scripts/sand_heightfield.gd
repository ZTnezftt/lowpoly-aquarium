extends RefCounted

var sand_w := 3.20
var sand_d := 1.70
var nx := 84
var nz := 46
var sand_heights: PackedFloat32Array = PackedFloat32Array()

func reset(flat_empty: bool) -> void:
	sand_heights.resize((nx + 1) * (nz + 1))
	for iz in range(nz + 1):
		var vt := float(iz) / float(nz)
		for ix in range(nx + 1):
			var ut := float(ix) / float(nx)
			var h := 0.10
			if not flat_empty:
				var x := (ut - 0.5) * sand_w
				var z := (vt - 0.5) * sand_d
				var y_bl := -z
				h = 0.075
				h += 0.16 * exp(-((x + 0.95) * (x + 0.95) / 0.65 + (y_bl - 0.35) * (y_bl - 0.35) / 0.35))
				h += 0.13 * exp(-((x - 1.00) * (x - 1.00) / 0.55 + (y_bl - 0.25) * (y_bl - 0.25) / 0.35))
				h += 0.028 * sin(x * 3.1 + 0.5) * cos(y_bl * 3.5 - 0.4)
			sand_heights[iz * (nx + 1) + ix] = clampf(h, 0.04, 0.65)


# Separable cubic interpolation preserves the slope across control cells.
# Clamp each span to its endpoints so steep edits cannot overshoot.
func _sample_line(src: PackedFloat32Array, start: int, step: int, count: int, t: float) -> float:
	var k := mini(int(t), count - 1)
	var i := start + k * step
	var a := src[i]
	var b := src[i + step]
	var pre := src[i - step] if k > 0 else 2.0 * a - b
	var post := src[i + step * 2] if k + 1 < count else 2.0 * b - a
	return clampf(cubic_interpolate(a, b, pre, post, t - k), minf(a, b), maxf(a, b))

# Unmodified support height, independent of other stones and display resolution.
func base_height_at(x: float, z: float) -> float:
	var u := clampf((x / sand_w + 0.5) * nx, 0.0, nx)
	var v := clampf((z / sand_d + 0.5) * nz, 0.0, nz)
	var ix := mini(int(u), nx-1)
	var iz := mini(int(v), nz-1)
	var i := iz*(nx+1)+ix
	var j := i+nx+1
	return lerpf(lerpf(sand_heights[i],sand_heights[i+1],u-ix),
		lerpf(sand_heights[j],sand_heights[j+1],u-ix),v-iz)

func sampled(w: int, d: int) -> PackedFloat32Array:
	if w == nx and d == nz:
		return sand_heights
	var rows := PackedFloat32Array()
	rows.resize((w + 1) * (nz + 1))
	for z in range(nz + 1):
		for x in range(w + 1):
			rows[z * (w + 1) + x] = _sample_line(sand_heights, z * (nx + 1), 1, nx, float(x * nx) / w)
	var result := PackedFloat32Array()
	result.resize((w + 1) * (d + 1))
	for z in range(d + 1):
		for x in range(w + 1):
			result[z * (w + 1) + x] = _sample_line(rows, x, w + 1, nz, float(z * nz) / d)
	return result

func remesh(w: int, d: int, passes: int) -> void:
	if w < 1 or d < 1:
		return
	# Filter before decimation to suppress aliasing.
	if w < nx or d < nz:
		_apply_taubin_smooth(2)
	sand_heights = sampled(w, d)
	nx = w
	nz = d
	_apply_taubin_smooth(passes)

func _apply_taubin_smooth(passes: int) -> void:
	# Paired diffusion steps damp high frequencies without amplifying broad slopes.
	var stride := nx + 1
	var tmp := PackedFloat32Array()
	tmp.resize(sand_heights.size())
	var coeffs := [0.50, -0.48]
	for _p in range(passes):
		for c in coeffs:
			var lam: float = float(c)
			for iz in range(nz + 1):
				for ix in range(nx + 1):
					var idx := iz * stride + ix
					var sum := 0.0; var cnt := 0.0
					if ix > 0:  sum += sand_heights[idx - 1]; cnt += 1.0
					if ix < nx: sum += sand_heights[idx + 1]; cnt += 1.0
					if iz > 0:  sum += sand_heights[idx - stride]; cnt += 1.0
					if iz < nz: sum += sand_heights[idx + stride]; cnt += 1.0
					var avg := sum / maxf(cnt, 1.0)
					tmp[idx] = clampf(sand_heights[idx] + lam * (avg - sand_heights[idx]), 0.03, 0.72)
			var previous := sand_heights
			sand_heights = tmp
			tmp = previous

func sculpt(hit: Vector3, dt: float, brush_radius: float, sand_mode: int) -> void:
	# Smooth Gaussian brush falloff (eliminates sharp pointy spikes while brushing!)
	var stride := nx + 1
	var source := sand_heights.duplicate() if sand_mode == 2 else PackedFloat32Array()
	var r_sq := brush_radius * brush_radius
	for iz in range(nz + 1):
		var z := (float(iz) / float(nz) - 0.5) * sand_d
		if absf(z - hit.z) > brush_radius: continue
		for ix in range(nx + 1):
			var x := (float(ix) / float(nx) - 0.5) * sand_w
			var dx := x - hit.x
			var dz := z - hit.z
			var d_sq := dx * dx + dz * dz
			if d_sq < r_sq:
				var u := d_sq / r_sq
				var w := exp(-2.4 * u) * (1.0 - u) * (1.0 - u)
				var idx := iz * stride + ix
				if sand_mode == 0:
					sand_heights[idx] = clampf(sand_heights[idx] + w * 0.52 * dt, 0.03, 0.72)
				elif sand_mode == 1:
					sand_heights[idx] = clampf(sand_heights[idx] - w * 0.52 * dt, 0.03, 0.72)
				else:
					var avg := 0.0; var cnt := 0.0
					for oz in range(-1, 2):
						for ox in range(-1, 2):
							var cx := ix + ox; var cz := iz + oz
							if cx >= 0 and cx <= nx and cz >= 0 and cz <= nz:
								avg += source[cz * stride + cx]; cnt += 1.0
					sand_heights[idx] = lerpf(sand_heights[idx], avg / maxf(cnt, 1.0), minf(w * 6.5 * dt, 1.0))
