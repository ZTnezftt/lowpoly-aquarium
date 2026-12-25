extends Node3D
class_name WallAlgae

# =============================================================================
# Glass Wall Algae System (Simple Random Patchy Growth + Snail/Pleco Grazing)
# - 4 inner-wall density masks (48x24 R8 ImageTextures) aligned with GlassTrip
# - Random patchy blobs grow slowly underwater; snails & plecos query patches
#   and carve real visible clean trails as they graze across the glass.
# =============================================================================

const SHADER = preload("res://shaders/glass_algae.gdshader")
const Habitat = preload("res://scripts/ai/habitat.gd")

const GRID_W := 48
const GRID_H := 24
const INSET := 0.004
const GROWTH_INTERVAL := 75.0
const MAX_TOTAL_ALGAE := 75.0
const MIN_TARGET_MASS := 1.0
const DEPLETED_MASS := 0.20

const WALL_NORMALS: Array[Vector3] = [
	Vector3.FORWARD,  # -Z (back wall)
	Vector3.LEFT,     # -X (left wall)
	Vector3.RIGHT,    # +X (right wall)
	Vector3.BACK,     # +Z (front wall — restrained alpha so viewing stays clear)
]

var _world
var _rng := RandomNumberGenerator.new()
var _walls: Dictionary = {}  # Vector3 -> {mesh, mat, img, tex, data, dirty, width, height, max_alpha}
var _growth_t := 0.0
var _upload_t := 0.0
var _hx := 1.6
var _hz := 0.85
var _tank_h := 1.45
var _water_y := 1.32
var _tidal := false


func setup(host_world) -> void:
	_world = host_world
	_rng.seed = 9027
	_build_walls()
	sync_bounds()
	seed_initial_patches()


func _build_walls() -> void:
	for outward in WALL_NORMALS:
		var mi := MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var quad := QuadMesh.new()
		quad.size = Vector2(1.0, 1.0)
		mi.mesh = quad
		var img := Image.create(GRID_W, GRID_H, false, Image.FORMAT_R8)
		img.fill(Color(0.0, 0.0, 0.0, 1.0))
		var tex := ImageTexture.create_from_image(img)
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.render_priority = 1
		var is_front := outward == Vector3.BACK
		var max_a := 0.30 if is_front else 0.62
		mat.set_shader_parameter("algae_mask", tex)
		mat.set_shader_parameter("max_alpha", max_a)
		mat.set_shader_parameter("water_level", _water_y)
		mi.material_override = mat
		add_child(mi)

		var data := PackedFloat32Array()
		data.resize(GRID_W * GRID_H)
		data.fill(0.0)
		_walls[outward] = {
			"mesh": mi,
			"quad": quad,
			"mat": mat,
			"img": img,
			"tex": tex,
			"data": data,
			"dirty": false,
			"width": 1.0,
			"height": 1.0,
			"max_alpha": max_a,
		}


func sync_bounds() -> void:
	if _world == null:
		return
	_hx = _world.habitat.half_x
	_hz = _world.habitat.half_z
	_water_y = _world.habitat.water_y
	_tidal = _world.habitat.tidal
	_tank_h = _world.designer.tank_h if _world.designer else 1.45
	var wall_h := maxf(0.4, _tank_h)

	for outward: Vector3 in WALL_NORMALS:
		var w: Dictionary = _walls[outward]
		var mi: MeshInstance3D = w["mesh"]
		var quad: QuadMesh = w["quad"]
		var mat: ShaderMaterial = w["mat"]
		var span: float = (_hz * 2.0) if absf(outward.x) > 0.5 else (_hx * 2.0)
		quad.size = Vector2(span - 0.02, wall_h)
		w["width"] = span
		w["height"] = wall_h
		mi.visible = not (_tidal and outward == Vector3.RIGHT)
		if outward == Vector3.FORWARD:
			mi.position = Vector3(0.0, wall_h * 0.5, -_hz + INSET)
			mi.rotation = Vector3.ZERO
		elif outward == Vector3.BACK:
			mi.position = Vector3(0.0, wall_h * 0.5, _hz - INSET)
			mi.rotation = Vector3(0.0, PI, 0.0)
		elif outward == Vector3.LEFT:
			mi.position = Vector3(-_hx + INSET, wall_h * 0.5, 0.0)
			mi.rotation = Vector3(0.0, PI * 0.5, 0.0)
		else:
			mi.position = Vector3(_hx - INSET, wall_h * 0.5, 0.0)
			mi.rotation = Vector3(0.0, -PI * 0.5, 0.0)
		mat.set_shader_parameter("water_level", _water_y)


func clear_all() -> void:
	for outward: Vector3 in WALL_NORMALS:
		var w: Dictionary = _walls[outward]
		var data: PackedFloat32Array = w["data"]
		data.fill(0.0)
		w["dirty"] = true
	_flush_textures()


func seed_initial_patches() -> void:
	clear_all()
	# Seed 4 subtle initial patches on back/left/right walls (keep front glass clean at start).
	var plan := [
		Vector3.FORWARD, Vector3.FORWARD,
		Vector3.LEFT, Vector3.RIGHT,
	]
	for outward: Vector3 in plan:
		if _tidal and outward == Vector3.RIGHT:
			continue
		spawn_random_patch(outward, _rng.randf_range(0.48, 0.78))
	_flush_textures()


func spawn_random_patch(outward: Vector3, strength: float = 0.72) -> bool:
	if not _walls.has(outward) or (_tidal and outward == Vector3.RIGHT):
		return false
	var w: Dictionary = _walls[outward]
	var span: float = float(w["width"])
	var wall_h: float = float(w["height"])
	var u_min := 0.10
	var u_max := 0.90
	if _tidal and absf(outward.z) > 0.5:
		# Keep algae patches in the deep side of tidal tank
		var drop_u := clampf((Habitat.DROP_X - 0.18 + _hx) / maxf(0.1, _hx * 2.0), 0.12, 0.85)
		if outward == Vector3.FORWARD:
			u_max = minf(u_max, drop_u)
		else:
			u_min = maxf(u_min, 1.0 - drop_u)
	var u_c := _rng.randf_range(u_min, u_max)
	var world_p0 := _uv_to_world(outward, u_c, 0.5)
	var floor_y: float = _world.habitat.sand_y(world_p0.x, world_p0.z) if _world else 0.15
	var y_lo := floor_y + 0.10
	var y_hi := minf(_water_y - 0.10, wall_h - 0.10)
	if y_hi <= y_lo + 0.08:
		return false
	var y_c := _rng.randf_range(y_lo, y_hi)
	var v_c := clampf(1.0 - y_c / maxf(0.1, wall_h), 0.08, 0.92)

	# Main blob + 2..3 smaller satellite blobs for natural patchy shape
	var r_main := _rng.randf_range(0.10, 0.18)
	_stamp_blob(outward, u_c, v_c, r_main / maxf(0.5, span), r_main / maxf(0.5, wall_h), strength)
	var subs := _rng.randi_range(2, 3)
	for _i in range(subs):
		var ang := _rng.randf_range(0.0, TAU)
		var dist := _rng.randf_range(0.04, 0.12)
		var su := clampf(u_c + cos(ang) * dist / maxf(0.5, span), 0.05, 0.95)
		var sv := clampf(v_c + sin(ang) * dist / maxf(0.5, wall_h), 0.06, 0.94)
		var sr := _rng.randf_range(0.05, 0.11)
		_stamp_blob(outward, su, sv, sr / maxf(0.5, span), sr / maxf(0.5, wall_h), strength * _rng.randf_range(0.65, 0.95))
	return true


func _stamp_blob(outward: Vector3, u_c: float, v_c: float, ru: float, rv: float, strength: float) -> void:
	var w: Dictionary = _walls[outward]
	var data: PackedFloat32Array = w["data"]
	var wall_h: float = float(w["height"])
	var x0 := maxi(0, floori((u_c - ru) * GRID_W))
	var x1 := mini(GRID_W - 1, ceili((u_c + ru) * GRID_W))
	var y0 := maxi(0, floori((v_c - rv) * GRID_H))
	var y1 := mini(GRID_H - 1, ceili((v_c + rv) * GRID_H))
	for gy in range(y0, y1 + 1):
		var v := (float(gy) + 0.5) / float(GRID_H)
		var wy := (1.0 - v) * wall_h
		if wy > _water_y - 0.04:
			continue
		for gx in range(x0, x1 + 1):
			var u := (float(gx) + 0.5) / float(GRID_W)
			var wp := _uv_to_world(outward, u, v)
			var sy: float = _world.habitat.sand_y(wp.x, wp.z) if _world else 0.12
			if wy < sy + 0.03:
				continue
			var du := (u - u_c) / maxf(0.001, ru)
			var dv := (v - v_c) / maxf(0.001, rv)
			var d2 := du * du + dv * dv
			if d2 >= 1.0:
				continue
			var falloff := pow(1.0 - d2, 1.6)
			var idx := gy * GRID_W + gx
			data[idx] = clampf(maxf(data[idx], strength * falloff), 0.0, 1.0)
	w["dirty"] = true


func step(dt: float, edit_mode: bool = false) -> void:
	visible = not edit_mode
	if edit_mode or _world == null:
		return
	var wy: float = _world.habitat.water_y
	if absf(wy - _water_y) > 0.005:
		_water_y = wy
		for outward: Vector3 in WALL_NORMALS:
			(_walls[outward]["mat"] as ShaderMaterial).set_shader_parameter("water_level", _water_y)

	_growth_t += dt
	if _growth_t >= GROWTH_INTERVAL:
		_growth_t = 0.0
		if total_algae() < MAX_TOTAL_ALGAE:
			var choices: Array[Vector3] = [Vector3.FORWARD, Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT, Vector3.BACK]
			var pick: Vector3 = choices[_rng.randi() % choices.size()]
			if not (_tidal and pick == Vector3.RIGHT):
				spawn_random_patch(pick, _rng.randf_range(0.40, 0.68))

	_upload_t += dt
	if _upload_t >= 0.15:
		_upload_t = 0.0
		_flush_textures()


func _flush_textures() -> void:
	for outward: Vector3 in WALL_NORMALS:
		var w: Dictionary = _walls[outward]
		if not bool(w["dirty"]):
			continue
		var data: PackedFloat32Array = w["data"]
		var img: Image = w["img"]
		var bytes := PackedByteArray()
		bytes.resize(GRID_W * GRID_H)
		for i in range(GRID_W * GRID_H):
			bytes[i] = clampi(roundi(data[i] * 255.0), 0, 255)
		img.set_data(GRID_W, GRID_H, false, Image.FORMAT_R8, bytes)
		(w["tex"] as ImageTexture).update(img)
		w["dirty"] = false


func graze_at(outward: Vector3, world_pos: Vector3, radius: float = 0.065) -> float:
	if not _walls.has(outward):
		return 0.0
	var w: Dictionary = _walls[outward]
	var data: PackedFloat32Array = w["data"]
	var uv := _world_to_uv(outward, world_pos)
	var ru := radius / maxf(0.4, float(w["width"]))
	var rv := radius / maxf(0.4, float(w["height"]))
	var x0 := maxi(0, floori((uv.x - ru) * GRID_W))
	var x1 := mini(GRID_W - 1, ceili((uv.x + ru) * GRID_W))
	var y0 := maxi(0, floori((uv.y - rv) * GRID_H))
	var y1 := mini(GRID_H - 1, ceili((uv.y + rv) * GRID_H))
	var eaten := 0.0
	for gy in range(y0, y1 + 1):
		var v := (float(gy) + 0.5) / float(GRID_H)
		for gx in range(x0, x1 + 1):
			var u := (float(gx) + 0.5) / float(GRID_W)
			var du := (u - uv.x) / maxf(0.001, ru)
			var dv := (v - uv.y) / maxf(0.001, rv)
			var d2 := du * du + dv * dv
			if d2 >= 1.0:
				continue
			var idx := gy * GRID_W + gx
			var cur := data[idx]
			if cur > 0.01:
				var clear_strength := clampf((1.0 - d2) * 1.35, 0.0, 1.0)
				var removed := cur * clear_strength
				data[idx] = maxf(0.0, cur - removed)
				eaten += removed
				w["dirty"] = true
	# If remaining local algae mass is below DEPLETED_MASS, snap-clear faint remnants so the patch is truly finished.
	if eaten > 0.0 and sample_mass(outward, world_pos, maxf(radius, 0.11)) < DEPLETED_MASS:
		var cr_u := maxf(radius, 0.11) / maxf(0.4, float(w["width"]))
		var cr_v := maxf(radius, 0.11) / maxf(0.4, float(w["height"]))
		var cx0 := maxi(0, floori((uv.x - cr_u) * GRID_W))
		var cx1 := mini(GRID_W - 1, ceili((uv.x + cr_u) * GRID_W))
		var cy0 := maxi(0, floori((uv.y - cr_v) * GRID_H))
		var cy1 := mini(GRID_H - 1, ceili((uv.y + cr_v) * GRID_H))
		for gy in range(cy0, cy1 + 1):
			var v := (float(gy) + 0.5) / float(GRID_H)
			for gx in range(cx0, cx1 + 1):
				var u := (float(gx) + 0.5) / float(GRID_W)
				var du := (u - uv.x) / maxf(0.001, cr_u)
				var dv := (v - uv.y) / maxf(0.001, cr_v)
				if du * du + dv * dv <= 1.0:
					var idx := gy * GRID_W + gx
					if data[idx] > 0.0:
						eaten += data[idx]
						data[idx] = 0.0
						w["dirty"] = true
	return eaten


func sample_mass(outward: Vector3, world_pos: Vector3, radius: float = 0.10) -> float:
	if not _walls.has(outward):
		return 0.0
	var w: Dictionary = _walls[outward]
	var data: PackedFloat32Array = w["data"]
	var uv := _world_to_uv(outward, world_pos)
	var ru := radius / maxf(0.4, float(w["width"]))
	var rv := radius / maxf(0.4, float(w["height"]))
	var x0 := maxi(0, floori((uv.x - ru) * GRID_W))
	var x1 := mini(GRID_W - 1, ceili((uv.x + ru) * GRID_W))
	var y0 := maxi(0, floori((uv.y - rv) * GRID_H))
	var y1 := mini(GRID_H - 1, ceili((uv.y + rv) * GRID_H))
	var mass := 0.0
	for gy in range(y0, y1 + 1):
		var v := (float(gy) + 0.5) / float(GRID_H)
		for gx in range(x0, x1 + 1):
			var u := (float(gx) + 0.5) / float(GRID_W)
			var du := (u - uv.x) / maxf(0.001, ru)
			var dv := (v - uv.y) / maxf(0.001, rv)
			if du * du + dv * dv <= 1.0:
				mass += data[gy * GRID_W + gx]
	return mass


func find_best_patch(origin: Vector3, tidal: bool, water: float, drop_x: float, claimed_targets: Array = []) -> Dictionary:
	var best_score := -1.0
	var best := {}
	for outward: Vector3 in WALL_NORMALS:
		if tidal and outward == Vector3.RIGHT:
			continue
		var w: Dictionary = _walls[outward]
		var data: PackedFloat32Array = w["data"]
		var wall_h: float = float(w["height"])
		# Stride by 2 cells for fast scan; score by local area mass so half-eaten
		# patches naturally recenter on the thickest remaining half.
		for gy in range(1, GRID_H - 1, 2):
			var v := (float(gy) + 0.5) / float(GRID_H)
			var wy := (1.0 - v) * wall_h
			if wy > water - 0.08:
				continue
			for gx in range(1, GRID_W - 1, 2):
				var density := data[gy * GRID_W + gx]
				if density < 0.18:
					continue
				var u := (float(gx) + 0.5) / float(GRID_W)
				var wp := _uv_to_world(outward, u, v)
				if tidal and wp.x > drop_x - 0.22:
					continue
				var sy: float = _world.habitat.sand_y(wp.x, wp.z) if _world else 0.12
				if wy < sy + 0.08:
					continue
				var mass := sample_mass(outward, wp, 0.10)
				if mass < MIN_TARGET_MASS:
					continue
				var dist := Vector2(origin.x - wp.x, origin.z - wp.z).length()
				var score := mass / (dist + 0.45)
				for cl in claimed_targets:
					if cl is Dictionary and cl.get("outward") == outward:
						if (cl.get("pos", Vector3.ZERO) as Vector3).distance_to(wp) < 0.28:
							score *= 0.25
							break
				if score > best_score:
					best_score = score
					best = {"outward": outward, "pos": wp, "density": density, "mass": mass}
	return best


func total_algae() -> float:
	var sum := 0.0
	for outward: Vector3 in WALL_NORMALS:
		var data: PackedFloat32Array = _walls[outward]["data"]
		for v in data:
			sum += v
	return sum


func _uv_to_world(outward: Vector3, u: float, v: float) -> Vector3:
	var wy := (1.0 - v) * _tank_h
	if outward == Vector3.FORWARD:
		return Vector3(lerpf(-_hx, _hx, u), wy, -_hz + INSET)
	if outward == Vector3.BACK:
		return Vector3(lerpf(_hx, -_hx, u), wy, _hz - INSET)
	if outward == Vector3.LEFT:
		return Vector3(-_hx + INSET, wy, lerpf(_hz, -_hz, u))
	return Vector3(_hx - INSET, wy, lerpf(-_hz, _hz, u))


func _world_to_uv(outward: Vector3, wp: Vector3) -> Vector2:
	var v := clampf(1.0 - wp.y / maxf(0.1, _tank_h), 0.0, 1.0)
	var u := 0.5
	if outward == Vector3.FORWARD:
		u = clampf((wp.x + _hx) / maxf(0.1, _hx * 2.0), 0.0, 1.0)
	elif outward == Vector3.BACK:
		u = clampf((_hx - wp.x) / maxf(0.1, _hx * 2.0), 0.0, 1.0)
	elif outward == Vector3.LEFT:
		u = clampf((_hz - wp.z) / maxf(0.1, _hz * 2.0), 0.0, 1.0)
	else:
		u = clampf((wp.z + _hz) / maxf(0.1, _hz * 2.0), 0.0, 1.0)
	return Vector2(u, v)
