extends Node3D

# =============================================================================
# Biome Pack 4: Tidal Fiddler & Vampire Crabs · 潮汐招潮蟹与吸血鬼蟹群落
# - 2x 招潮蟹 (fiddler_crab): 暖陶土色宽梯形背甲、高耸立式眼柄、一大一小不对称巨螯与周期性挥螯示威
# - 2x 吸血鬼蟹 (vampire_crab): 深紫靛蓝背甲、荧光亮黄双眼、对称紫琥珀双螯
# - 真实横行蟹步 (sideways scuttle) + 8 足交替步态 + 两栖潮汐露滩活跃展示
# =============================================================================

enum CrabState { SCUTTLE, WAVE_DISPLAY, FORAGE_PAUSE }

const TIDAL_ROCK_ZONES: Array[Vector3] = [
	Vector3(0.10, 0.24, -0.44),
	Vector3(0.08, 0.22,  0.32),
	Vector3(1.06, 0.24, -0.26),
	Vector3(1.18, 0.22,  0.34),
]

var _detailed: bool = true
var _edit_mode: bool = false
var _last_is_tidal: bool = false
var _initialized_layout: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _shader_caustics: Shader = null
var _caustic_mats: Array[ShaderMaterial] = []
var _crabs: Array[Dictionary] = []


func setup(world: Node3D, shader_caustics: Shader, detailed: bool = true) -> void:
	_shader_caustics = shader_caustics
	_detailed = detailed
	_rng.seed = 202644
	_clear_colony()
	_build_colony()
	_place_initial_positions(world)


func set_detailed(value: bool) -> void:
	if _detailed == value and not _crabs.is_empty():
		return
	_detailed = value
	for crab: Dictionary in _crabs:
		_rebuild_crab_meshes(crab)


func set_edit_mode(on: bool) -> void:
	_edit_mode = on
	visible = not on
	var wl: float = -10.0 if on else 1.32
	for mat: ShaderMaterial in _caustic_mats:
		if is_instance_valid(mat):
			mat.set_shader_parameter("water_level", wl)


func step(world: Node3D, dt: float) -> void:
	if _edit_mode or not visible or _crabs.is_empty():
		return
	var safe_dt: float = clampf(dt, 0.0, 0.08)
	var is_tidal: bool = _is_tidal_active(world)
	var water_y: float = _get_water_y(world, is_tidal)
	var tide_level: float = _get_tide_level(world, is_tidal)
	var drop_x: float = _get_drop_x(world, is_tidal)
	var half_x: float = _get_tank_half_x(world)
	var half_z: float = _get_tank_half_z(world)

	if not _initialized_layout or _last_is_tidal != is_tidal:
		_place_initial_positions(world)

	for mat: ShaderMaterial in _caustic_mats:
		if is_instance_valid(mat):
			mat.set_shader_parameter("water_level", water_y)

	var is_low_tide: bool = is_tidal and (tide_level < 0.48 or water_y < 1.02)

	for i: int in range(_crabs.size()):
		var crab: Dictionary = _crabs[i]
		_step_single_crab(
			crab, i, world, safe_dt,
			is_tidal, is_low_tide, water_y, drop_x, half_x, half_z
		)


# -----------------------------------------------------------------------------
# 群落构建与初始布局
# -----------------------------------------------------------------------------

func _clear_colony() -> void:
	for crab: Dictionary in _crabs:
		var root: Node3D = crab.get("root") as Node3D
		if is_instance_valid(root):
			root.queue_free()
	_crabs.clear()
	_caustic_mats.clear()
	_initialized_layout = false


func _build_colony() -> void:
	var specs: Array[Dictionary] = [
		{
			"species": "fiddler_crab",
			"width": 0.134,
			"major_side": 1.0,
			"tidal_zone": "shallow",
			"base_speed": 0.24,
			"wave_bias": 0.72,
			"phase": 0.4,
		},
		{
			"species": "fiddler_crab",
			"width": 0.118,
			"major_side": -1.0,
			"tidal_zone": "shallow",
			"base_speed": 0.22,
			"wave_bias": 0.68,
			"phase": 2.6,
		},
		{
			"species": "vampire_crab",
			"width": 0.122,
			"major_side": 1.0,
			"tidal_zone": "shallow",
			"base_speed": 0.20,
			"wave_bias": 0.36,
			"phase": 1.3,
		},
		{
			"species": "vampire_crab",
			"width": 0.112,
			"major_side": -1.0,
			"tidal_zone": "deep",
			"base_speed": 0.19,
			"wave_bias": 0.32,
			"phase": 4.1,
		},
	]

	for idx: int in range(specs.size()):
		var spec: Dictionary = specs[idx]
		var crab: Dictionary = _create_crab_rig(spec, idx)
		_crabs.append(crab)


func _create_crab_rig(spec: Dictionary, idx: int) -> Dictionary:
	var species: String = String(spec["species"])
	var width: float = float(spec["width"])
	var major_side: float = float(spec["major_side"])
	var scale_factor: float = width / 0.125

	var root: Node3D = Node3D.new()
	root.name = "%s_%d" % [species, idx]
	add_child(root)

	var body_pivot: Node3D = Node3D.new()
	body_pivot.name = "BodyPivot"
	body_pivot.position = Vector3(0.0, 0.036 * scale_factor, 0.0)
	root.add_child(body_pivot)

	var shell_mat: Material = _make_shell_material(0.42 if species == "fiddler_crab" else 0.34, 0.60)

	# 主背甲
	var carapace_mi: MeshInstance3D = MeshInstance3D.new()
	carapace_mi.name = "Carapace"
	carapace_mi.material_override = shell_mat
	body_pivot.add_child(carapace_mi)

	# 眼柄与双眼
	var eye_left_pivot: Node3D = Node3D.new()
	var eye_right_pivot: Node3D = Node3D.new()
	var eye_z: float = 0.034 * scale_factor if species == "fiddler_crab" else 0.038 * scale_factor
	var eye_x: float = 0.022 * scale_factor if species == "fiddler_crab" else 0.027 * scale_factor
	var eye_y: float = 0.014 * scale_factor
	eye_left_pivot.position = Vector3(-eye_x, eye_y, eye_z)
	eye_right_pivot.position = Vector3(eye_x, eye_y, eye_z)
	body_pivot.add_child(eye_left_pivot)
	body_pivot.add_child(eye_right_pivot)

	var eye_stalk_l: MeshInstance3D = MeshInstance3D.new()
	var eye_stalk_r: MeshInstance3D = MeshInstance3D.new()
	eye_stalk_l.material_override = shell_mat
	eye_stalk_r.material_override = shell_mat
	eye_left_pivot.add_child(eye_stalk_l)
	eye_right_pivot.add_child(eye_stalk_r)

	var eye_mat: StandardMaterial3D = _make_eye_material(species)
	var eye_ball_l: MeshInstance3D = MeshInstance3D.new()
	var eye_ball_r: MeshInstance3D = MeshInstance3D.new()
	eye_ball_l.material_override = eye_mat
	eye_ball_r.material_override = eye_mat
	eye_left_pivot.add_child(eye_ball_l)
	eye_right_pivot.add_child(eye_ball_r)

	# 双螯 (招潮蟹一大一小，吸血鬼蟹对称紫琥珀双螯)
	var major_pivot: Node3D = Node3D.new()
	major_pivot.name = "MajorClawPivot"
	major_pivot.position = Vector3(major_side * 0.044 * scale_factor, -0.004 * scale_factor, 0.030 * scale_factor)
	body_pivot.add_child(major_pivot)

	var major_arm_mi: MeshInstance3D = MeshInstance3D.new()
	major_arm_mi.material_override = shell_mat
	major_pivot.add_child(major_arm_mi)

	var major_dactyl_pivot: Node3D = Node3D.new()
	major_dactyl_pivot.name = "MajorDactylPivot"
	if species == "fiddler_crab":
		major_dactyl_pivot.position = Vector3(major_side * 0.022 * scale_factor, 0.015 * scale_factor, 0.056 * scale_factor)
	else:
		major_dactyl_pivot.position = Vector3(major_side * 0.012 * scale_factor, 0.006 * scale_factor, 0.042 * scale_factor)
	major_pivot.add_child(major_dactyl_pivot)

	var major_dactyl_mi: MeshInstance3D = MeshInstance3D.new()
	major_dactyl_mi.material_override = shell_mat
	major_dactyl_pivot.add_child(major_dactyl_mi)

	var minor_side: float = -major_side
	var minor_pivot: Node3D = Node3D.new()
	minor_pivot.name = "MinorClawPivot"
	minor_pivot.position = Vector3(minor_side * 0.044 * scale_factor, -0.005 * scale_factor, 0.030 * scale_factor)
	body_pivot.add_child(minor_pivot)

	var minor_arm_mi: MeshInstance3D = MeshInstance3D.new()
	minor_arm_mi.material_override = shell_mat
	minor_pivot.add_child(minor_arm_mi)

	var minor_dactyl_pivot: Node3D = Node3D.new()
	minor_dactyl_pivot.name = "MinorDactylPivot"
	minor_dactyl_pivot.position = Vector3(minor_side * 0.012 * scale_factor, 0.005 * scale_factor, 0.040 * scale_factor)
	minor_pivot.add_child(minor_dactyl_pivot)

	var minor_dactyl_mi: MeshInstance3D = MeshInstance3D.new()
	minor_dactyl_mi.material_override = shell_mat
	minor_dactyl_pivot.add_child(minor_dactyl_mi)

	# 8 条关节步足（左 4 右 4）
	var legs: Array[Dictionary] = []
	var leg_z_offsets: Array[float] = [0.016, 0.002, -0.013, -0.027]
	var leg_yaws: Array[float] = [0.34, 0.10, -0.14, -0.40]
	var leg_lengths: Array[float] = [0.96, 1.06, 1.02, 0.88]

	for side_val: float in [-1.0, 1.0]:
		for li: int in range(4):
			var leg_pivot: Node3D = Node3D.new()
			var attach_x: float = side_val * (0.047 - float(li) * 0.0032) * scale_factor
			var attach_z: float = leg_z_offsets[li] * scale_factor
			leg_pivot.position = Vector3(attach_x, -0.008 * scale_factor, attach_z)
			var rest_yaw: float = side_val * leg_yaws[li]
			leg_pivot.rotation.y = rest_yaw
			body_pivot.add_child(leg_pivot)

			var leg_mi: MeshInstance3D = MeshInstance3D.new()
			leg_mi.material_override = shell_mat
			leg_pivot.add_child(leg_mi)

			legs.append({
				"pivot": leg_pivot,
				"mi": leg_mi,
				"side": side_val,
				"index": li,
				"rest_yaw": rest_yaw,
				"len_scale": leg_lengths[li],
			})

	var crab: Dictionary = {
		"species": species,
		"width": width,
		"scale": scale_factor,
		"major_side": major_side,
		"tidal_zone": String(spec["tidal_zone"]),
		"base_speed": float(spec["base_speed"]),
		"wave_bias": float(spec["wave_bias"]),
		"root": root,
		"body_pivot": body_pivot,
		"carapace_mi": carapace_mi,
		"eye_stalk_l": eye_stalk_l,
		"eye_stalk_r": eye_stalk_r,
		"eye_ball_l": eye_ball_l,
		"eye_ball_r": eye_ball_r,
		"eye_left_pivot": eye_left_pivot,
		"eye_right_pivot": eye_right_pivot,
		"major_pivot": major_pivot,
		"major_arm_mi": major_arm_mi,
		"major_dactyl_pivot": major_dactyl_pivot,
		"major_dactyl_mi": major_dactyl_mi,
		"minor_pivot": minor_pivot,
		"minor_arm_mi": minor_arm_mi,
		"minor_dactyl_pivot": minor_dactyl_pivot,
		"minor_dactyl_mi": minor_dactyl_mi,
		"legs": legs,
		"pos": Vector3.ZERO,
		"vel_xz": Vector2.ZERO,
		"target_xz": Vector2.ZERO,
		"yaw": 0.0,
		"state": CrabState.SCUTTLE,
		"state_t": 0.0,
		"leg_phase": float(spec["phase"]),
		"anim_phase": float(spec["phase"]),
		"side_sign": 1.0,
	}

	_rebuild_crab_meshes(crab)
	return crab


func _rebuild_crab_meshes(crab: Dictionary) -> void:
	var species: String = String(crab["species"])
	var sc: float = float(crab["scale"])
	var major_side: float = float(crab["major_side"])
	var minor_side: float = -major_side
	var is_fiddler: bool = species == "fiddler_crab"

	var carapace_mi: MeshInstance3D = crab["carapace_mi"] as MeshInstance3D
	carapace_mi.mesh = _build_carapace_mesh(species, sc)

	var stalk_h: float = (0.030 if is_fiddler else 0.011) * sc
	var stalk_r: float = (0.0032 if is_fiddler else 0.0044) * sc
	var stalk_col: Color = Color(0.76, 0.44, 0.24) if is_fiddler else Color(0.28, 0.14, 0.44)
	var stalk_mesh: ArrayMesh = _build_tapered_limb_mesh(
		Vector3.ZERO,
		Vector3(0.0, stalk_h, 0.003 * sc),
		stalk_r,
		stalk_r * 0.85,
		stalk_col,
		stalk_col.lightened(0.14)
	)
	(crab["eye_stalk_l"] as MeshInstance3D).mesh = stalk_mesh
	(crab["eye_stalk_r"] as MeshInstance3D).mesh = stalk_mesh

	var eye_r: float = (0.0058 if is_fiddler else 0.0068) * sc
	var eye_mesh: ArrayMesh = _build_ellipsoid_mesh(
		Vector3(0.0, stalk_h + eye_r * 0.45, 0.003 * sc),
		Vector3(eye_r, eye_r * 1.12, eye_r),
		Color.WHITE,
		6 if _detailed else 4,
		10 if _detailed else 6
	)
	(crab["eye_ball_l"] as MeshInstance3D).mesh = eye_mesh
	(crab["eye_ball_r"] as MeshInstance3D).mesh = eye_mesh

	# 大螯 / 主螯
	if is_fiddler:
		(crab["major_arm_mi"] as MeshInstance3D).mesh = _build_fiddler_giant_claw_mesh(major_side, sc)
		(crab["major_dactyl_mi"] as MeshInstance3D).mesh = _build_fiddler_dactyl_mesh(major_side, sc)
		(crab["minor_arm_mi"] as MeshInstance3D).mesh = _build_small_claw_mesh(minor_side, sc, Color(0.84, 0.50, 0.26), Color(0.95, 0.72, 0.44))
		(crab["minor_dactyl_mi"] as MeshInstance3D).mesh = _build_small_dactyl_mesh(minor_side, sc, Color(0.95, 0.72, 0.44))
	else:
		var vamp_arm: Color = Color(0.46, 0.18, 0.62)
		var vamp_tip: Color = Color(0.95, 0.64, 0.22)
		(crab["major_arm_mi"] as MeshInstance3D).mesh = _build_vampire_claw_mesh(major_side, sc, vamp_arm, vamp_tip)
		(crab["major_dactyl_mi"] as MeshInstance3D).mesh = _build_vampire_dactyl_mesh(major_side, sc, vamp_tip)
		(crab["minor_arm_mi"] as MeshInstance3D).mesh = _build_vampire_claw_mesh(minor_side, sc, vamp_arm, vamp_tip)
		(crab["minor_dactyl_mi"] as MeshInstance3D).mesh = _build_vampire_dactyl_mesh(minor_side, sc, vamp_tip)

	# 8 条步足
	var legs: Array = crab["legs"] as Array
	var leg_base_col: Color = Color(0.68, 0.34, 0.18) if is_fiddler else Color(0.24, 0.12, 0.38)
	var leg_tip_col: Color = Color(0.86, 0.58, 0.34) if is_fiddler else Color(0.76, 0.42, 0.28)
	for leg_item: Variant in legs:
		var leg: Dictionary = leg_item as Dictionary
		var side_val: float = float(leg["side"])
		var len_sc: float = float(leg["len_scale"])
		var leg_mi: MeshInstance3D = leg["mi"] as MeshInstance3D
		leg_mi.mesh = _build_leg_mesh(side_val, sc * len_sc, leg_base_col, leg_tip_col)


# -----------------------------------------------------------------------------
# 材质构造
# -----------------------------------------------------------------------------

func _make_shell_material(roughness: float, facet_blend: float) -> Material:
	if _shader_caustics != null:
		var sm: ShaderMaterial = ShaderMaterial.new()
		sm.shader = _shader_caustics
		sm.set_shader_parameter("roughness_val", roughness)
		sm.set_shader_parameter("albedo_scale", 1.0)
		sm.set_shader_parameter("facet_blend", facet_blend)
		sm.set_shader_parameter("caustic_strength", 0.42)
		sm.set_shader_parameter("water_level", 1.32)
		_caustic_mats.append(sm)
		return sm
	var std: StandardMaterial3D = StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.roughness = roughness
	return std


func _make_eye_material(species: String) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	if species == "vampire_crab":
		mat.albedo_color = Color(1.0, 0.92, 0.22)
		mat.roughness = 0.18
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.88, 0.14)
		mat.emission_energy_multiplier = 2.35
	else:
		mat.albedo_color = Color(0.06, 0.06, 0.08)
		mat.roughness = 0.10
		mat.metallic = 0.15
	return mat


# -----------------------------------------------------------------------------
# 程序化低多边形风格化网格生成
# -----------------------------------------------------------------------------

func _build_carapace_mesh(species: String, sc: float) -> ArrayMesh:
	var is_fiddler: bool = species == "fiddler_crab"
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var rings: int = 8 if _detailed else 5
	var segs: int = 16 if _detailed else 10
	var half_w: float = (0.064 if is_fiddler else 0.058) * sc
	var half_l: float = (0.044 if is_fiddler else 0.047) * sc
	var top_h: float = (0.025 if is_fiddler else 0.024) * sc
	var bot_h: float = 0.012 * sc

	for side_sign: float in [1.0, -1.0]:
		for r_idx: int in range(rings):
			var r0: float = float(r_idx) / float(rings)
			var r1: float = float(r_idx + 1) / float(rings)
			for s_idx: int in range(segs):
				var a0: float = TAU * float(s_idx) / float(segs)
				var a1: float = TAU * float(s_idx + 1) / float(segs)
				var p00: Vector3 = _carapace_point(r0, a0, side_sign, is_fiddler, half_w, half_l, top_h, bot_h)
				var p10: Vector3 = _carapace_point(r1, a0, side_sign, is_fiddler, half_w, half_l, top_h, bot_h)
				var p11: Vector3 = _carapace_point(r1, a1, side_sign, is_fiddler, half_w, half_l, top_h, bot_h)
				var p01: Vector3 = _carapace_point(r0, a1, side_sign, is_fiddler, half_w, half_l, top_h, bot_h)

				var c00: Color = _carapace_color(p00, side_sign, is_fiddler, half_w, half_l)
				var c10: Color = _carapace_color(p10, side_sign, is_fiddler, half_w, half_l)
				var c11: Color = _carapace_color(p11, side_sign, is_fiddler, half_w, half_l)
				var c01: Color = _carapace_color(p01, side_sign, is_fiddler, half_w, half_l)

				if side_sign > 0.0:
					_emit_tri(st, p00, p10, p11, c00, c10, c11)
					_emit_tri(st, p00, p11, p01, c00, c11, c01)
				else:
					_emit_tri(st, p00, p11, p10, c00, c11, c10)
					_emit_tri(st, p00, p01, p11, c00, c01, c11)

	st.generate_normals()
	return st.commit()


func _carapace_point(
	r: float,
	angle: float,
	side_sign: float,
	is_fiddler: bool,
	half_w: float,
	half_l: float,
	top_h: float,
	bot_h: float
) -> Vector3:
	var sz: float = cos(angle)
	var sx: float = sin(angle)
	# 梯形轮廓：前宽 (+Z) 后窄 (-Z)
	var front_taper: float = (1.0 + 0.24 * sz) if is_fiddler else (1.0 + 0.14 * sz)
	var corner_sq: float = 1.0 + (0.09 if is_fiddler else 0.12) * pow(sin(2.0 * angle), 2.0)
	var x: float = r * sx * half_w * front_taper * corner_sq
	var z: float = r * sz * half_l * (0.94 if sz > 0.0 else 1.04)
	var dome: float = sqrt(maxf(0.0, 1.0 - r * r * 0.92))
	var ridge: float = 0.0028 * exp(-absf(x) * 35.0) * (1.0 - r * 0.6)
	var y: float = (top_h * dome + ridge) if side_sign > 0.0 else (-bot_h * dome)
	return Vector3(x, y, z)


func _carapace_color(p: Vector3, side_sign: float, is_fiddler: bool, half_w: float, half_l: float) -> Color:
	var nx: float = clampf(absf(p.x) / maxf(half_w, 0.001), 0.0, 1.0)
	var nz: float = clampf(p.z / maxf(half_l, 0.001), -1.0, 1.0)
	if is_fiddler:
		if side_sign < 0.0:
			return Color(0.88, 0.76, 0.58)
		var center_col: Color = Color(0.86, 0.45, 0.22)
		var rim_col: Color = Color(0.62, 0.27, 0.13)
		var front_warm: Color = Color(0.94, 0.58, 0.28)
		var base: Color = center_col.lerp(rim_col, clampf(nx * 0.85, 0.0, 1.0))
		if nz > 0.25:
			base = base.lerp(front_warm, (nz - 0.25) * 0.65)
		return base
	else:
		if side_sign < 0.0:
			return Color(0.24, 0.15, 0.34)
		var deep_violet: Color = Color(0.22, 0.11, 0.40)
		var bright_saddle: Color = Color(0.56, 0.34, 0.78)
		var front_indigo: Color = Color(0.32, 0.15, 0.52)
		var saddle_mask: float = clampf(1.0 - (nx * 1.45) - absf(nz - 0.10) * 0.9, 0.0, 1.0)
		var col: Color = deep_violet.lerp(front_indigo, clampf((nz + 0.5) * 0.6, 0.0, 1.0))
		return col.lerp(bright_saddle, saddle_mask * 0.78)


func _build_fiddler_giant_claw_mesh(side: float, sc: float) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var arm_col: Color = Color(0.86, 0.36, 0.14)
	var palm_col: Color = Color(0.99, 0.34, 0.11)
	var highlight_col: Color = Color(1.0, 0.58, 0.18)
	var finger_col: Color = Color(1.0, 0.78, 0.54)

	# 粗壮臂节
	_append_tapered_limb(
		st,
		Vector3(0.0, 0.0, 0.0),
		Vector3(side * 0.026 * sc, 0.004 * sc, 0.026 * sc),
		0.011 * sc,
		0.015 * sc,
		arm_col,
		palm_col
	)
	# 标志性巨大宽厚橘红色螯掌 (propodus)
	_append_ellipsoid(
		st,
		Vector3(side * 0.024 * sc, 0.008 * sc, 0.056 * sc),
		Vector3(0.022 * sc, 0.027 * sc, 0.044 * sc),
		palm_col,
		highlight_col,
		7 if _detailed else 4,
		12 if _detailed else 7
	)
	# 下固定螯指（朝内弯折）
	_append_tapered_limb(
		st,
		Vector3(side * 0.022 * sc, -0.006 * sc, 0.088 * sc),
		Vector3(side * 0.004 * sc, -0.004 * sc, 0.128 * sc),
		0.011 * sc,
		0.003 * sc,
		highlight_col,
		finger_col
	)

	st.generate_normals()
	return st.commit()


func _build_fiddler_dactyl_mesh(side: float, sc: float) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 上活动螯指（与掌部铰接，挥螯时会优雅张合）
	_append_tapered_limb(
		st,
		Vector3.ZERO,
		Vector3(-side * 0.010 * sc, 0.012 * sc, 0.036 * sc),
		0.010 * sc,
		0.0065 * sc,
		Color(1.0, 0.44, 0.14),
		Color(1.0, 0.68, 0.28)
	)
	_append_tapered_limb(
		st,
		Vector3(-side * 0.010 * sc, 0.012 * sc, 0.036 * sc),
		Vector3(-side * 0.020 * sc, -0.003 * sc, 0.068 * sc),
		0.0065 * sc,
		0.0024 * sc,
		Color(1.0, 0.68, 0.28),
		Color(1.0, 0.84, 0.60)
	)
	st.generate_normals()
	return st.commit()


func _build_small_claw_mesh(side: float, sc: float, base_col: Color, tip_col: Color) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_tapered_limb(
		st,
		Vector3.ZERO,
		Vector3(side * 0.015 * sc, -0.002 * sc, 0.024 * sc),
		0.006 * sc,
		0.0075 * sc,
		base_col,
		base_col.lightened(0.08)
	)
	_append_ellipsoid(
		st,
		Vector3(side * 0.014 * sc, -0.003 * sc, 0.036 * sc),
		Vector3(0.008 * sc, 0.009 * sc, 0.015 * sc),
		base_col,
		tip_col,
		5 if _detailed else 3,
		8 if _detailed else 6
	)
	_append_tapered_limb(
		st,
		Vector3(side * 0.012 * sc, -0.006 * sc, 0.044 * sc),
		Vector3(side * 0.004 * sc, -0.008 * sc, 0.060 * sc),
		0.0045 * sc,
		0.0018 * sc,
		tip_col,
		tip_col.lightened(0.12)
	)
	st.generate_normals()
	return st.commit()


func _build_small_dactyl_mesh(side: float, sc: float, tip_col: Color) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_tapered_limb(
		st,
		Vector3.ZERO,
		Vector3(-side * 0.008 * sc, -0.004 * sc, 0.020 * sc),
		0.004 * sc,
		0.0016 * sc,
		tip_col,
		tip_col.lightened(0.15)
	)
	st.generate_normals()
	return st.commit()


func _build_vampire_claw_mesh(side: float, sc: float, arm_col: Color, tip_col: Color) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var palm_col: Color = Color(0.64, 0.24, 0.72)
	_append_tapered_limb(
		st,
		Vector3.ZERO,
		Vector3(side * 0.018 * sc, 0.0, 0.024 * sc),
		0.008 * sc,
		0.010 * sc,
		arm_col,
		palm_col
	)
	_append_ellipsoid(
		st,
		Vector3(side * 0.016 * sc, 0.001 * sc, 0.040 * sc),
		Vector3(0.012 * sc, 0.013 * sc, 0.021 * sc),
		palm_col,
		tip_col,
		6 if _detailed else 4,
		10 if _detailed else 6
	)
	_append_tapered_limb(
		st,
		Vector3(side * 0.014 * sc, -0.005 * sc, 0.052 * sc),
		Vector3(side * 0.004 * sc, -0.004 * sc, 0.072 * sc),
		0.006 * sc,
		0.002 * sc,
		palm_col.lerp(tip_col, 0.65),
		tip_col
	)
	st.generate_normals()
	return st.commit()


func _build_vampire_dactyl_mesh(side: float, sc: float, tip_col: Color) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_tapered_limb(
		st,
		Vector3.ZERO,
		Vector3(-side * 0.009 * sc, 0.003 * sc, 0.028 * sc),
		0.0055 * sc,
		0.0018 * sc,
		Color(0.74, 0.34, 0.74),
		tip_col
	)
	st.generate_normals()
	return st.commit()


func _build_leg_mesh(side: float, sc: float, base_col: Color, tip_col: Color) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var knee: Vector3 = Vector3(side * 0.036 * sc, 0.011 * sc, 0.0)
	var foot: Vector3 = Vector3(side * 0.058 * sc, -0.029 * sc, 0.0)
	var mid_col: Color = base_col.lerp(tip_col, 0.45)
	_append_tapered_limb(st, Vector3.ZERO, knee, 0.0052 * sc, 0.0044 * sc, base_col, mid_col)
	_append_tapered_limb(st, knee, foot, 0.0042 * sc, 0.0015 * sc, mid_col, tip_col)
	st.generate_normals()
	return st.commit()


func _build_tapered_limb_mesh(
	a: Vector3,
	b: Vector3,
	r0: float,
	r1: float,
	c0: Color,
	c1: Color
) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_tapered_limb(st, a, b, r0, r1, c0, c1)
	st.generate_normals()
	return st.commit()


func _build_ellipsoid_mesh(
	center: Vector3,
	radii: Vector3,
	col: Color,
	rings: int,
	segs: int
) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_ellipsoid(st, center, radii, col, col, rings, segs)
	st.generate_normals()
	return st.commit()


func _append_tapered_limb(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	r0: float,
	r1: float,
	c0: Color,
	c1: Color
) -> void:
	var axis: Vector3 = b - a
	if axis.length_squared() < 0.000001:
		return
	var dir: Vector3 = axis.normalized()
	var ref_up: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var u: Vector3 = dir.cross(ref_up).normalized()
	var v: Vector3 = dir.cross(u).normalized()
	var sides: int = 7 if _detailed else 5

	for i: int in range(sides):
		var ang0: float = TAU * float(i) / float(sides)
		var ang1: float = TAU * float(i + 1) / float(sides)
		var n0: Vector3 = u * cos(ang0) + v * sin(ang0)
		var n1: Vector3 = u * cos(ang1) + v * sin(ang1)
		var p00: Vector3 = a + n0 * r0
		var p01: Vector3 = a + n1 * r0
		var p10: Vector3 = b + n0 * r1
		var p11: Vector3 = b + n1 * r1
		_emit_tri(st, p00, p10, p11, c0, c1, c1)
		_emit_tri(st, p00, p11, p01, c0, c1, c0)
		# 封口
		_emit_tri(st, b, p11, p10, c1, c1, c1)


func _append_ellipsoid(
	st: SurfaceTool,
	center: Vector3,
	radii: Vector3,
	bottom_col: Color,
	top_col: Color,
	rings: int,
	segs: int
) -> void:
	for ri: int in range(rings):
		var v0: float = float(ri) / float(rings)
		var v1: float = float(ri + 1) / float(rings)
		var phi0: float = PI * (v0 - 0.5)
		var phi1: float = PI * (v1 - 0.5)
		var c0: Color = bottom_col.lerp(top_col, v0)
		var c1: Color = bottom_col.lerp(top_col, v1)
		for si: int in range(segs):
			var th0: float = TAU * float(si) / float(segs)
			var th1: float = TAU * float(si + 1) / float(segs)
			var p00: Vector3 = center + radii * Vector3(cos(phi0) * cos(th0), sin(phi0), cos(phi0) * sin(th0))
			var p01: Vector3 = center + radii * Vector3(cos(phi0) * cos(th1), sin(phi0), cos(phi0) * sin(th1))
			var p10: Vector3 = center + radii * Vector3(cos(phi1) * cos(th0), sin(phi1), cos(phi1) * sin(th0))
			var p11: Vector3 = center + radii * Vector3(cos(phi1) * cos(th1), sin(phi1), cos(phi1) * sin(th1))
			_emit_tri(st, p00, p10, p11, c0, c1, c1)
			_emit_tri(st, p00, p11, p01, c0, c1, c0)


func _emit_tri(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	ca: Color,
	cb: Color,
	cc: Color
) -> void:
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_color(cc)
	st.add_vertex(c)


# -----------------------------------------------------------------------------
# 初始布位与 AI 行为步进
# -----------------------------------------------------------------------------

func _place_initial_positions(world: Node3D) -> void:
	var is_tidal: bool = _is_tidal_active(world)
	var half_x: float = _get_tank_half_x(world)
	var half_z: float = _get_tank_half_z(world)
	var drop_x: float = _get_drop_x(world, is_tidal)
	_last_is_tidal = is_tidal
	_initialized_layout = true

	var tidal_starts: Array[Vector2] = [
		Vector2(0.56,  0.14),   # 招潮蟹 1：右侧浅滩显著位置
		Vector2(0.92, -0.18),   # 招潮蟹 2：右侧高滩位置
		Vector2(0.32, -0.10),   # 吸血鬼蟹 1：浅滩近礁位
		Vector2(-0.74, 0.16),   # 吸血鬼蟹 2：左侧深水砂底
	]
	var rect_starts: Array[Vector2] = [
		Vector2( 0.58,  0.22),
		Vector2( 0.16, -0.18),
		Vector2(-0.42,  0.26),
		Vector2(-0.88, -0.14),
	]

	for i: int in range(_crabs.size()):
		var crab: Dictionary = _crabs[i]
		var start_xz: Vector2 = tidal_starts[i] if is_tidal else rect_starts[i]
		start_xz = _clamp_to_zone(start_xz, crab, is_tidal, drop_x, half_x, half_z)
		var sy: float = _sample_sand_y(world, is_tidal, start_xz.x, start_xz.y)
		crab["pos"] = Vector3(start_xz.x, sy, start_xz.y)
		crab["vel_xz"] = Vector2.ZERO
		crab["yaw"] = _rng.randf_range(-0.45, 0.45)
		crab["state"] = CrabState.WAVE_DISPLAY if (i == 0 and is_tidal) else CrabState.SCUTTLE
		crab["state_t"] = _rng.randf_range(1.4, 2.8)
		crab["target_xz"] = _pick_target_xz(crab, is_tidal, false, drop_x, half_x, half_z)
		_apply_crab_transform(crab, world, is_tidal, 0.0)


func _step_single_crab(
	crab: Dictionary,
	idx: int,
	world: Node3D,
	dt: float,
	is_tidal: bool,
	is_low_tide: bool,
	water_y: float,
	drop_x: float,
	half_x: float,
	half_z: float
) -> void:
	var species: String = String(crab["species"])
	var is_fiddler: bool = species == "fiddler_crab"
	var pos: Vector3 = crab["pos"] as Vector3
	var pos_xz: Vector2 = Vector2(pos.x, pos.z)
	var state: int = int(crab["state"])
	var state_t: float = float(crab["state_t"]) - dt
	crab["anim_phase"] = float(crab["anim_phase"]) + dt

	# 退潮露滩时：招潮蟹格外兴奋，主动冲向右侧露水湿滩 (x ∈ [0.15, 1.35]) 挥螯示威
	var on_exposed_beach: bool = is_tidal and (pos.y >= water_y - 0.03)
	if is_fiddler and is_low_tide and pos_xz.x < 0.36 and state != CrabState.SCUTTLE:
		state = CrabState.SCUTTLE
		state_t = _rng.randf_range(2.2, 3.8)
		crab["target_xz"] = _pick_target_xz(crab, is_tidal, true, drop_x, half_x, half_z)

	var move_speed: float = 0.0
	var vel_xz: Vector2 = crab["vel_xz"] as Vector2
	var yaw: float = float(crab["yaw"])

	if state == CrabState.SCUTTLE:
		var target_xz: Vector2 = crab["target_xz"] as Vector2
		var to_target: Vector2 = target_xz - pos_xz
		var dist: float = to_target.length()

		if dist < 0.06 or state_t <= 0.0:
			# 到达目标后决定进入挥螯示威或短暂停顿觅食
			var wave_chance: float = float(crab["wave_bias"])
			if is_fiddler and (is_low_tide or on_exposed_beach):
				wave_chance = 0.86
			if _rng.randf() < wave_chance:
				state = CrabState.WAVE_DISPLAY
				state_t = _rng.randf_range(2.4, 4.2) if is_fiddler else _rng.randf_range(1.6, 2.8)
			else:
				state = CrabState.FORAGE_PAUSE
				state_t = _rng.randf_range(1.1, 2.3)
			vel_xz = vel_xz.lerp(Vector2.ZERO, minf(1.0, dt * 8.0))
		else:
			var dir: Vector2 = to_target / dist
			var avoid: Vector2 = _compute_avoidance(idx, pos_xz, is_tidal, world)
			var steer_dir: Vector2 = dir + avoid
			if steer_dir.length_squared() > 0.0001:
				steer_dir = steer_dir.normalized()

			# 经典蟹类短促节奏速度
			var burst: float = 0.78 + 0.28 * absf(sin(float(crab["anim_phase"]) * 3.2))
			var desired_spd: float = float(crab["base_speed"]) * burst
			if is_fiddler and is_low_tide:
				desired_spd *= 1.15
			vel_xz = vel_xz.lerp(steer_dir * desired_spd, minf(1.0, dt * 6.5))
			pos_xz += vel_xz * dt
			pos_xz = _clamp_to_zone(pos_xz, crab, is_tidal, drop_x, half_x, half_z)
			move_speed = vel_xz.length()

			# 核心特征：真实横行朝向 —— 身体正前方 (+Z) 垂直于移动方向！
			if move_speed > 0.015:
				var move_n: Vector2 = vel_xz / move_speed
				var perp_a: Vector2 = Vector2(-move_n.y, move_n.x)
				var perp_b: Vector2 = -perp_a
				var cur_fwd: Vector2 = Vector2(sin(yaw), cos(yaw))
				# 轻微偏好面向前玻璃 (+Z) 方便观赏
				var score_a: float = perp_a.dot(cur_fwd) + perp_a.y * 0.28
				var score_b: float = perp_b.dot(cur_fwd) + perp_b.y * 0.28
				var face_dir: Vector2 = perp_a if score_a >= score_b else perp_b
				crab["side_sign"] = 1.0 if score_a >= score_b else -1.0
				var target_yaw: float = atan2(face_dir.x, face_dir.y)
				yaw = lerp_angle(yaw, target_yaw, minf(1.0, dt * 5.8))
	else:
		vel_xz = vel_xz.lerp(Vector2.ZERO, minf(1.0, dt * 9.0))
		move_speed = vel_xz.length()
		if state == CrabState.WAVE_DISPLAY:
			# 挥螯示威时优雅转向偏前方展示大螯
			var display_yaw: float = clampf(sin(float(crab["anim_phase"]) * 0.35 + float(idx)) * 0.45, -0.55, 0.55)
			yaw = lerp_angle(yaw, display_yaw, minf(1.0, dt * 3.2))
		if state_t <= 0.0:
			state = CrabState.SCUTTLE
			state_t = _rng.randf_range(2.0, 4.4)
			crab["target_xz"] = _pick_target_xz(crab, is_tidal, is_low_tide, drop_x, half_x, half_z)

	var new_y: float = _sample_sand_y(world, is_tidal, pos_xz.x, pos_xz.y)
	crab["pos"] = Vector3(pos_xz.x, new_y, pos_xz.y)
	crab["vel_xz"] = vel_xz
	crab["yaw"] = yaw
	crab["state"] = state
	crab["state_t"] = state_t

	if move_speed > 0.01:
		crab["leg_phase"] = float(crab["leg_phase"]) + move_speed * dt * 28.0

	_apply_crab_transform(crab, world, is_tidal, move_speed)
	_animate_crab_parts(crab, move_speed)


func _pick_target_xz(
	crab: Dictionary,
	is_tidal: bool,
	is_low_tide: bool,
	drop_x: float,
	half_x: float,
	half_z: float
) -> Vector2:
	var species: String = String(crab["species"])
	var zone: String = String(crab["tidal_zone"])
	var z_lim: float = half_z - 0.19
	var x_min: float = -half_x + 0.20
	var x_max: float = half_x - 0.20

	if is_tidal:
		if zone == "deep":
			x_min = -half_x + 0.22
			x_max = drop_x - 0.22
		else:
			if species == "fiddler_crab" and is_low_tide:
				# 退潮露滩：招潮蟹积极活跃于右侧露水湿滩 [0.15, 1.35]
				x_min = 0.24
				x_max = minf(1.35, half_x - 0.18)
			else:
				x_min = maxf(0.15, drop_x + 0.22)
				x_max = minf(1.36, half_x - 0.18)

	for _attempt: int in range(8):
		var tx: float = _rng.randf_range(x_min, x_max)
		var tz: float = _rng.randf_range(-z_lim, z_lim)
		var cand: Vector2 = Vector2(tx, tz)
		if not _is_inside_tidal_rock(cand, is_tidal):
			return cand
	return Vector2((x_min + x_max) * 0.5, 0.0)


func _clamp_to_zone(
	p: Vector2,
	crab: Dictionary,
	is_tidal: bool,
	drop_x: float,
	half_x: float,
	half_z: float
) -> Vector2:
	var z_lim: float = half_z - 0.16
	var x_min: float = -half_x + 0.16
	var x_max: float = half_x - 0.16
	if is_tidal:
		if String(crab["tidal_zone"]) == "deep":
			x_max = drop_x - 0.18
		else:
			x_min = maxf(0.15, drop_x + 0.18)
	return Vector2(clampf(p.x, x_min, x_max), clampf(p.y, -z_lim, z_lim))


func _compute_avoidance(self_idx: int, pos_xz: Vector2, is_tidal: bool, world: Node3D) -> Vector2:
	var push: Vector2 = Vector2.ZERO
	# 同类分离
	for j: int in range(_crabs.size()):
		if j == self_idx:
			continue
		var other_pos: Vector3 = _crabs[j]["pos"] as Vector3
		var diff: Vector2 = pos_xz - Vector2(other_pos.x, other_pos.z)
		var d: float = diff.length()
		if d > 0.001 and d < 0.24:
			push += (diff / d) * ((0.24 - d) / 0.24) * 1.8

	# 避开潮汐缸浅滩青龙石
	if is_tidal:
		for rz: Vector3 in TIDAL_ROCK_ZONES:
			var diff: Vector2 = pos_xz - Vector2(rz.x, rz.z)
			var d: float = diff.length()
			if d > 0.001 and d < rz.y:
				push += (diff / d) * ((rz.y - d) / rz.y) * 2.4

	# 避开世界通用造景障碍物
	var obs_var: Variant = world.get("obstacles")
	if obs_var is Array:
		var obstacles: Array = obs_var as Array
		for o_item: Variant in obstacles:
			if o_item is Dictionary:
				var od: Dictionary = o_item as Dictionary
				var op_var: Variant = od.get("pos", Vector3.ZERO)
				if op_var is Vector3:
					var op: Vector3 = op_var as Vector3
					var rad: float = float(od.get("r", 0.20)) + 0.10
					var diff: Vector2 = pos_xz - Vector2(op.x, op.z)
					var d: float = diff.length()
					if d > 0.001 and d < rad:
						push += (diff / d) * ((rad - d) / rad) * 2.0

	return push


func _is_inside_tidal_rock(p: Vector2, is_tidal: bool) -> bool:
	if not is_tidal:
		return false
	for rz: Vector3 in TIDAL_ROCK_ZONES:
		if p.distance_to(Vector2(rz.x, rz.z)) < rz.y:
			return true
	return false


func _apply_crab_transform(crab: Dictionary, world: Node3D, is_tidal: bool, move_speed: float) -> void:
	var root: Node3D = crab["root"] as Node3D
	var pos: Vector3 = crab["pos"] as Vector3
	var yaw: float = float(crab["yaw"])

	# 贴合底砂坡度法线
	var eps: float = 0.045
	var hx_p: float = _sample_sand_y(world, is_tidal, pos.x + eps, pos.z)
	var hx_n: float = _sample_sand_y(world, is_tidal, pos.x - eps, pos.z)
	var hz_p: float = _sample_sand_y(world, is_tidal, pos.x, pos.z + eps)
	var hz_n: float = _sample_sand_y(world, is_tidal, pos.x, pos.z - eps)
	var up_n: Vector3 = Vector3(hx_n - hx_p, 2.0 * eps, hz_n - hz_p).normalized()
	# 防止在跌落沿口附近过度倾斜
	up_n = Vector3.UP.lerp(up_n, 0.72).normalized()

	var fwd_flat: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
	var right_v: Vector3 = up_n.cross(fwd_flat).normalized()
	var fwd_v: Vector3 = right_v.cross(up_n).normalized()

	root.position = pos
	root.basis = Basis(right_v, up_n, fwd_v)

	# 身体律动起伏
	var body_pivot: Node3D = crab["body_pivot"] as Node3D
	var sc: float = float(crab["scale"])
	var state: int = int(crab["state"])
	var anim_t: float = float(crab["anim_phase"])
	var leg_ph: float = float(crab["leg_phase"])
	var bob: float = sin(leg_ph * 2.0) * 0.0028 * sc * clampf(move_speed * 5.0, 0.0, 1.0)
	if state == CrabState.WAVE_DISPLAY:
		bob += (0.0045 + 0.0032 * sin(anim_t * 6.8)) * sc
	body_pivot.position.y = 0.036 * sc + bob
	body_pivot.rotation.z = sin(leg_ph) * 0.045 * clampf(move_speed * 5.0, 0.0, 1.0)


func _animate_crab_parts(crab: Dictionary, move_speed: float) -> void:
	var species: String = String(crab["species"])
	var is_fiddler: bool = species == "fiddler_crab"
	var state: int = int(crab["state"])
	var anim_t: float = float(crab["anim_phase"])
	var leg_ph: float = float(crab["leg_phase"])
	var major_side: float = float(crab["major_side"])
	var walk_amp: float = clampf(move_speed / 0.22, 0.0, 1.15)

	# 1. 8 条步足交替横行步态
	var legs: Array = crab["legs"] as Array
	for leg_item: Variant in legs:
		var leg: Dictionary = leg_item as Dictionary
		var lp: Node3D = leg["pivot"] as Node3D
		var side_val: float = float(leg["side"])
		var li: int = int(leg["index"])
		var rest_yaw: float = float(leg["rest_yaw"])
		var phase_offset: float = float(li) * 1.55 + (PI if side_val > 0.0 else 0.0)
		var swing: float = sin(leg_ph + phase_offset) * walk_amp
		var lift: float = maxf(0.0, cos(leg_ph + phase_offset)) * walk_amp
		lp.rotation.y = rest_yaw + swing * 0.22 * side_val
		lp.rotation.z = side_val * lift * 0.28

	# 2. 双螯与挥螯示威 / 觅食动画
	var major_pivot: Node3D = crab["major_pivot"] as Node3D
	var major_dactyl: Node3D = crab["major_dactyl_pivot"] as Node3D
	var minor_pivot: Node3D = crab["minor_pivot"] as Node3D
	var minor_dactyl: Node3D = crab["minor_dactyl_pivot"] as Node3D

	if is_fiddler:
		if state == CrabState.WAVE_DISPLAY:
			# 招牌动作：周期性高举大螯上下挥舞并张合螯指！
			var wave: float = 0.5 - 0.5 * cos(anim_t * 5.8)
			var wave_smooth: float = smoothstep(0.0, 1.0, wave)
			major_pivot.rotation.x = lerpf(0.05, -0.96, wave_smooth)
			major_pivot.rotation.y = major_side * lerpf(-0.18, 0.34, wave_smooth)
			major_pivot.rotation.z = major_side * lerpf(0.08, -0.32, wave_smooth)
			major_dactyl.rotation.x = lerpf(-0.04, -0.44, wave_smooth)
			# 小螯轻摆平衡
			minor_pivot.rotation.x = 0.14 + sin(anim_t * 3.2) * 0.10
			minor_pivot.rotation.y = -major_side * 0.12
			minor_dactyl.rotation.x = -0.08
		elif state == CrabState.FORAGE_PAUSE:
			# 静息时大螯微收，小螯频繁低头啄砂滤食
			var dab: float = maxf(0.0, sin(anim_t * 6.5))
			major_pivot.rotation.x = -0.06 + sin(anim_t * 1.8) * 0.05
			major_pivot.rotation.y = -major_side * 0.16
			major_pivot.rotation.z = major_side * 0.05
			major_dactyl.rotation.x = -0.04
			minor_pivot.rotation.x = 0.18 + dab * 0.52
			minor_pivot.rotation.y = -major_side * (0.14 + dab * 0.24)
			minor_dactyl.rotation.x = -dab * 0.32
		else:
			# 横行奔跑时大螯略抬护身
			major_pivot.rotation.x = -0.18 + sin(leg_ph * 0.5) * 0.07
			major_pivot.rotation.y = -major_side * 0.12
			major_pivot.rotation.z = major_side * 0.04
			major_dactyl.rotation.x = -0.06
			minor_pivot.rotation.x = 0.06 + sin(leg_ph) * 0.08
			minor_pivot.rotation.y = -major_side * 0.08
			minor_dactyl.rotation.x = -0.05
	else:
		# 吸血鬼蟹：对称紫琥珀双螯
		if state == CrabState.WAVE_DISPLAY:
			var raise: float = 0.5 - 0.5 * cos(anim_t * 4.8)
			major_pivot.rotation.x = lerpf(-0.08, -0.76, raise)
			minor_pivot.rotation.x = lerpf(-0.08, -0.76, raise)
			major_pivot.rotation.y = major_side * lerpf(0.0, 0.26, raise)
			minor_pivot.rotation.y = -major_side * lerpf(0.0, 0.26, raise)
			major_pivot.rotation.z = 0.0
			minor_pivot.rotation.z = 0.0
			var pinch: float = -0.06 - raise * 0.36
			major_dactyl.rotation.x = pinch
			minor_dactyl.rotation.x = pinch
		elif state == CrabState.FORAGE_PAUSE:
			var dab_l: float = maxf(0.0, sin(anim_t * 5.8))
			var dab_r: float = maxf(0.0, sin(anim_t * 5.8 + 1.8))
			major_pivot.rotation.x = 0.16 + dab_l * 0.44
			minor_pivot.rotation.x = 0.16 + dab_r * 0.44
			major_pivot.rotation.y = -major_side * 0.14
			minor_pivot.rotation.y = major_side * 0.14
			major_dactyl.rotation.x = -dab_l * 0.28
			minor_dactyl.rotation.x = -dab_r * 0.28
		else:
			major_pivot.rotation.x = -0.10 + sin(leg_ph * 0.5) * 0.06
			minor_pivot.rotation.x = -0.10 - sin(leg_ph * 0.5) * 0.06
			major_pivot.rotation.y = 0.0
			minor_pivot.rotation.y = 0.0
			major_dactyl.rotation.x = -0.06
			minor_dactyl.rotation.x = -0.06

	# 3. 眼柄细微警觉摆动
	var eye_l: Node3D = crab["eye_left_pivot"] as Node3D
	var eye_r: Node3D = crab["eye_right_pivot"] as Node3D
	var eye_sway: float = sin(anim_t * 2.1) * 0.06
	eye_l.rotation.z = eye_sway
	eye_r.rotation.z = -eye_sway


# -----------------------------------------------------------------------------
# 世界环境查询辅助（兼容方形缸与 7 字形跌落潮汐缸）
# -----------------------------------------------------------------------------

func _is_tidal_active(world: Node3D) -> bool:
	var tt_var: Variant = world.get("tidal_tank")
	if tt_var is Node3D:
		var tt: Node3D = tt_var as Node3D
		return bool(tt.get("active"))
	return false


func _get_water_y(world: Node3D, is_tidal: bool) -> float:
	if is_tidal:
		var tt: Node3D = world.get("tidal_tank") as Node3D
		if tt != null:
			return float(tt.get("water_y"))
	var wl_var: Variant = world.get("water_level")
	return float(wl_var) if wl_var != null else 1.32


func _get_tide_level(world: Node3D, is_tidal: bool) -> float:
	if is_tidal:
		var tt: Node3D = world.get("tidal_tank") as Node3D
		if tt != null:
			return float(tt.get("tide"))
	return 1.0


func _get_drop_x(world: Node3D, is_tidal: bool) -> float:
	if is_tidal:
		var tt: Node3D = world.get("tidal_tank") as Node3D
		if tt != null:
			return float(tt.get("DROP_X"))
	return -0.06


func _get_tank_half_x(world: Node3D) -> float:
	var hx_var: Variant = world.get("tank_half_x")
	return float(hx_var) if hx_var != null else 1.60


func _get_tank_half_z(world: Node3D) -> float:
	var hz_var: Variant = world.get("tank_half_z")
	return float(hz_var) if hz_var != null else 0.85


func _sample_sand_y(world: Node3D, is_tidal: bool, x: float, z: float) -> float:
	if is_tidal:
		var tt: Node3D = world.get("tidal_tank") as Node3D
		if tt != null and tt.has_method("sand_height_at"):
			return float(tt.call("sand_height_at", x, z))
	var designer: Variant = world.get("designer")
	if designer != null and designer is Object and (designer as Object).has_method("get_sand_height_at"):
		return float((designer as Object).call("get_sand_height_at", x, z))
	return 0.12
