extends Node3D

const Habitat = preload("res://scripts/ai/habitat.gd")
const GroundMotion = preload("res://scripts/ai/ground_motion.gd")
const Species = preload("res://scripts/ai/species.gd")
const ForageBrain = preload("res://scripts/ai/forage_brain.gd")
const ShelfArc = preload("res://scripts/ai/shelf_traversal.gd")

const CritterSurface = preload("res://scripts/critter_surface.gd")

# =============================================================================
# Biome Pack 4: Tidal Fiddler, Vampire & Pom-Pom Crabs · 招潮蟹 / 吸血鬼蟹 / 拳击蟹群落
# - 2x 招潮蟹 (fiddler_crab): 雕塑感梯形分区背甲、立式双节眼柄+高光复眼、带内齿弯曲不对称巨螯
# - 2x 吸血鬼蟹 (vampire_crab): 深紫靛蓝天鹅绒背甲、暖金琥珀背鞍、带瞳孔亮黄高光眼、对称紫琥珀双螯
# - 2x 拳击蟹 (pom_pom_crab): 瓷白珊瑚红几何镶边背甲、双螯夹持粉白微缩海葵并交替挥舞示威
# - 索引共享平滑法线 + 低模/精细双档 LOD + 四节解剖步足 + 两栖潮汐露滩活跃展示
# =============================================================================

enum CrabState { SCUTTLE, WAVE_DISPLAY, FORAGE_PAUSE, FORAGE_MOVE, CLIMB_SHELF, TIDE_RETREAT, EAT_PAUSE }

var _detailed: bool = true
var _edit_mode: bool = false
var _last_is_tidal: bool = false
var _initialized_layout: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _shader_caustics: Shader = null
var _caustic_mats: Array[ShaderMaterial] = []
var _crabs: Array[Dictionary] = []
var _material_water_y: float = NAN


# -----------------------------------------------------------------------------
# 索引平滑网格缓冲（杜绝 V = 3T 伪平滑棱块）
# -----------------------------------------------------------------------------

class _SurfBuf:
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	func add_vert(p: Vector3, c: Color) -> int:
		var idx: int = verts.size()
		verts.append(p)
		cols.append(c)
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

	func commit_to_mesh(am: ArrayMesh, mat: Material = null) -> void:
		if verts.is_empty() or indices.is_empty():
			return
		var vc: int = verts.size()
		var norms: PackedVector3Array = PackedVector3Array()
		norms.resize(vc)
		for i: int in range(vc):
			norms[i] = Vector3.ZERO

		var ic: int = indices.size()
		for i: int in range(0, ic, 3):
			var i0: int = indices[i]
			var i1: int = indices[i + 1]
			var i2: int = indices[i + 2]
			var v0: Vector3 = verts[i0]
			var v1: Vector3 = verts[i1]
			var v2: Vector3 = verts[i2]
			# Godot front-face winding is clockwise; (v2 - v0) x (v1 - v0) gives outward normal
			var fn: Vector3 = (v2 - v0).cross(v1 - v0)
			norms[i0] += fn
			norms[i1] += fn
			norms[i2] += fn

		for i: int in range(vc):
			var n: Vector3 = norms[i]
			norms[i] = n.normalized() if n.length_squared() > 1e-12 else Vector3.UP

		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_INDEX] = indices
		var surf_idx: int = am.get_surface_count()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mat != null:
			am.surface_set_material(surf_idx, mat)


# -----------------------------------------------------------------------------
# 公共生命周期与展台 / 投放接口
# -----------------------------------------------------------------------------

func setup(world: Node3D, shader_caustics: Shader, detailed: bool = true, spawn_default: bool = true) -> void:
	_material_water_y = NAN
	_shader_caustics = shader_caustics
	_detailed = detailed
	_rng.seed = 202644
	_clear_colony()
	if spawn_default:
		spawn_defaults(world)
	else:
		_initialized_layout = true
		_last_is_tidal = world.habitat.tidal


func spawn_defaults(world: Node3D) -> void:
	_build_colony()
	_place_initial_positions(world)


func clear_all() -> void:
	_clear_colony()
	_initialized_layout = true


func set_detailed(value: bool) -> void:
	if _detailed == value and not _crabs.is_empty():
		return
	_detailed = value
	_update_caustic_detail_params()
	for crab: Dictionary in _crabs:
		_rebuild_crab_meshes(crab, _detailed, false)


func set_edit_mode(on: bool) -> void:
	_edit_mode = on
	visible = not on
	var wl: float = -10.0 if on else 1.32
	_sync_material_water_level(wl)


func count_species(species_id: String) -> int:
	var n: int = 0
	for crab: Dictionary in _crabs:
		if String(crab.get("species", "")) == species_id:
			n += 1
	return n


func remove_species(species_id: String, count: int) -> int:
	if count <= 0:
		return 0
	var removed: int = 0
	for i: int in range(_crabs.size() - 1, -1, -1):
		if String(_crabs[i].get("species", "")) == species_id:
			var root: Node3D = _crabs[i].get("root") as Node3D
			if is_instance_valid(root):
				for mi in root.find_children("*", "MeshInstance3D", true, false):
					if mi is MeshInstance3D:
						if mi.material_override is ShaderMaterial:
							_caustic_mats.erase(mi.material_override)
						for s in mi.get_surface_override_material_count():
							var sm: Material = mi.get_surface_override_material(s)
							if sm is ShaderMaterial:
								_caustic_mats.erase(sm)
				root.queue_free()
			_crabs.remove_at(i)
			removed += 1
			if removed >= count:
				break
	return removed


func add_crab(species_id: String, world: Node3D, pos: Variant = null) -> bool:
	if species_id not in ["fiddler_crab", "vampire_crab", "pom_pom_crab"]:
		return false
	var is_tidal: bool = world.habitat.tidal
	var half_x: float = world.habitat.half_x
	var half_z: float = world.habitat.half_z
	var drop_x: float = Habitat.DROP_X
	var idx: int = _crabs.size()
	var spec: Dictionary = _default_spec_for_species(species_id, idx)
	var crab: Dictionary = _create_crab_rig(spec, idx, true, _detailed, false)
	var start_xz: Vector2
	if pos is Vector3:
		var pv: Vector3 = pos as Vector3
		start_xz = Vector2(pv.x, pv.z)
	elif pos is Vector2:
		start_xz = pos as Vector2
	else:
		start_xz = _pick_target_xz(world, crab, is_tidal, false, drop_x, half_x, half_z)
	start_xz = _clamp_to_zone(start_xz, crab, is_tidal, drop_x, half_x, half_z)
	var sy: float = world.habitat.sand_y(start_xz.x, start_xz.y)
	crab["pos"] = Vector3(start_xz.x, sy, start_xz.y)
	crab["vel_xz"] = Vector2.ZERO
	crab["yaw"] = _rng.randf_range(-0.6, 0.6)
	crab["state"] = CrabState.WAVE_DISPLAY if species_id != "vampire_crab" else CrabState.SCUTTLE
	crab["state_t"] = _rng.randf_range(1.6, 3.0)
	crab["target_xz"] = _pick_target_xz(world, crab, is_tidal, false, drop_x, half_x, half_z)
	_crabs.append(crab)
	_initialized_layout = true
	_last_is_tidal = is_tidal
	_apply_crab_transform(crab, world, 0.0)
	_animate_crab_parts(crab, 0.0)
	return true


func build_preview(species_id: String, detailed: bool = true) -> Node3D:
	if species_id not in ["fiddler_crab", "vampire_crab", "pom_pom_crab"]:
		species_id = "fiddler_crab"
	var spec: Dictionary = _default_spec_for_species(species_id, 0)
	spec["major_side"] = 1.0
	var crab: Dictionary = _create_crab_rig(spec, 0, false, detailed, true)
	var root: Node3D = crab["root"] as Node3D
	# Heroic showroom pose: slightly raised claws to show anatomy clearly
	animate_preview(root, species_id, 0.65)
	return root


func animate_preview(root: Node3D, species_id: String, t: float) -> void:
	if root == null:
		return
	var body_pivot: Node3D = root.get_node_or_null("BodyPivot") as Node3D
	if body_pivot == null:
		return
	var major_pivot: Node3D = body_pivot.get_node_or_null("MajorClawPivot") as Node3D
	var minor_pivot: Node3D = body_pivot.get_node_or_null("MinorClawPivot") as Node3D
	var major_dactyl: Node3D = major_pivot.get_node_or_null("MajorDactylPivot") as Node3D if major_pivot != null else null
	var minor_dactyl: Node3D = minor_pivot.get_node_or_null("MinorDactylPivot") as Node3D if minor_pivot != null else null
	var eye_l: Node3D = body_pivot.get_node_or_null("EyeLeftPivot") as Node3D
	var eye_r: Node3D = body_pivot.get_node_or_null("EyeRightPivot") as Node3D

	# A resting stance keeps all eight feet planted while inspecting the claws.
	var glance := sin(t * 0.92) * 0.032
	eye_l.rotation.z = glance
	eye_r.rotation.z = -glance
	major_pivot.rotation = Vector3(-0.18 if species_id == "fiddler_crab" else -0.12, 0.04, 0)
	minor_pivot.rotation = Vector3(-0.12, -0.04, 0)
	var pinch := 0.024 * sin(t * 1.25)
	if major_dactyl:
		major_dactyl.rotation.x = -0.075 + pinch
	if minor_dactyl:
		minor_dactyl.rotation.x = -0.075 - pinch


func _sync_material_water_level(wl: float) -> void:
	if wl == _material_water_y:
		return
	_material_water_y = wl
	for mat: ShaderMaterial in _caustic_mats:
		if is_instance_valid(mat):
			mat.set_shader_parameter("water_level", wl)


func _update_caustic_detail_params() -> void:
	var fb: float = 0.10 if _detailed else 0.62
	for mat: ShaderMaterial in _caustic_mats:
		if is_instance_valid(mat):
			mat.set_shader_parameter("facet_blend", fb)


func step(world: Node3D, dt: float) -> void:
	if _edit_mode or not visible or _crabs.is_empty():
		return
	var safe_dt: float = clampf(dt, 0.0, 0.08)
	var is_tidal: bool = world.habitat.tidal
	var water_y: float = world.habitat.water_y
	var tide_level: float = world.habitat.tide
	var drop_x: float = Habitat.DROP_X
	var half_x: float = world.habitat.half_x
	var half_z: float = world.habitat.half_z

	if not _initialized_layout or _last_is_tidal != is_tidal:
		_place_initial_positions(world)

	_sync_material_water_level(water_y)

	var is_low_tide: bool = is_tidal and (tide_level < 0.48 or water_y < 1.02)

	for i: int in range(_crabs.size()):
		var crab: Dictionary = _crabs[i]
		_step_single_crab(
			crab, i, world, safe_dt,
			is_tidal, is_low_tide, water_y, drop_x, half_x, half_z
		)


func clear_foraging() -> void:
	for crab: Dictionary in _crabs:
		ForageBrain.reset_for_tank_switch(crab["forage"])
		var arc: ShelfArc = crab["shelf_arc"]
		arc.active = false
		crab["climb_aligning"] = false
		crab["climb_seg"] = {}
		crab["use_climb_basis"] = false
		crab["retreat_fallback"] = PackedVector2Array()
		if int(crab["state"]) in [CrabState.FORAGE_MOVE, CrabState.CLIMB_SHELF, CrabState.TIDE_RETREAT, CrabState.EAT_PAUSE]:
			crab["state"] = CrabState.SCUTTLE
			crab["vel_xz"] = Vector2.ZERO


# -----------------------------------------------------------------------------
# 群落构建与骨架装配
# -----------------------------------------------------------------------------

func _clear_colony() -> void:
	for crab: Dictionary in _crabs:
		var root: Node3D = crab.get("root") as Node3D
		if is_instance_valid(root):
			root.queue_free()
	_crabs.clear()
	_caustic_mats.clear()
	_initialized_layout = false


func _default_spec_for_species(species: String, idx: int) -> Dictionary:
	if species == "fiddler_crab":
		return {
			"species": "fiddler_crab",
			"width": 0.132 if (idx % 2 == 0) else 0.118,
			"major_side": 1.0 if (idx % 2 == 0) else -1.0,
			"tidal_zone": "shallow",
			"base_speed": 0.23,
			"wave_bias": 0.72,
			"phase": float(idx) * 1.7 + 0.4,
		}
	if species == "pom_pom_crab":
		return {
			"species": "pom_pom_crab",
			"width": 0.108 if (idx % 2 == 0) else 0.098,
			"major_side": 1.0,
			"tidal_zone": "deep" if (idx % 2 == 1) else "shallow",
			"base_speed": 0.18,
			"wave_bias": 0.78,
			"phase": float(idx) * 2.1 + 0.9,
		}
	return {
		"species": "vampire_crab",
		"width": 0.122 if (idx % 2 == 0) else 0.112,
		"major_side": 1.0 if (idx % 2 == 0) else -1.0,
		"tidal_zone": "shallow" if (idx % 2 == 0) else "deep",
		"base_speed": 0.20,
		"wave_bias": 0.36,
		"phase": float(idx) * 1.9 + 1.3,
	}


func _build_colony() -> void:
	var specs: Array[Dictionary] = [
		_default_spec_for_species("fiddler_crab", 0),
		_default_spec_for_species("fiddler_crab", 1),
		_default_spec_for_species("vampire_crab", 2),
		_default_spec_for_species("vampire_crab", 3),
		_default_spec_for_species("pom_pom_crab", 4),
		_default_spec_for_species("pom_pom_crab", 5),
	]
	specs[2]["tidal_zone"] = "shallow"
	specs[3]["tidal_zone"] = "deep"
	specs[4]["tidal_zone"] = "deep"
	specs[5]["tidal_zone"] = "shallow"

	for idx: int in range(specs.size()):
		var crab: Dictionary = _create_crab_rig(specs[idx], idx, true, _detailed, false)
		_crabs.append(crab)


func _create_crab_rig(
	spec: Dictionary,
	idx: int,
	attach_to_colony: bool,
	detailed: bool,
	is_preview: bool
) -> Dictionary:
	var species: String = String(spec["species"])
	var width: float = float(spec["width"])
	var major_side: float = float(spec["major_side"])
	var sc: float = width / 0.125

	var root: Node3D = Node3D.new()
	root.name = "%s_%d" % [species, idx]
	if attach_to_colony:
		add_child(root)

	var body_pivot: Node3D = Node3D.new()
	body_pivot.name = "BodyPivot"
	body_pivot.position = Vector3(0.0, 0.036 * sc, 0.0)
	root.add_child(body_pivot)

	var shell_rough: float = 0.34 if species == "fiddler_crab" else (0.28 if species == "vampire_crab" else 0.30)
	var shell_mat: Material = _make_shell_material(shell_rough, detailed, is_preview)
	var eye_mat: StandardMaterial3D = _make_eye_material(species)
	var anemone_mat: StandardMaterial3D = _make_anemone_material()

	# 主背甲 + 腹甲 + 口器
	var carapace_mi: MeshInstance3D = MeshInstance3D.new()
	carapace_mi.name = "Carapace"
	body_pivot.add_child(carapace_mi)

	# 眼柄与高光立体双眼
	var eye_left_pivot: Node3D = Node3D.new()
	eye_left_pivot.name = "EyeLeftPivot"
	var eye_right_pivot: Node3D = Node3D.new()
	eye_right_pivot.name = "EyeRightPivot"
	var eye_z: float = (0.032 if species == "fiddler_crab" else (0.035 if species == "vampire_crab" else 0.033)) * sc
	var eye_x: float = (0.021 if species == "fiddler_crab" else (0.027 if species == "vampire_crab" else 0.022)) * sc
	var eye_y: float = (0.009 if species == "fiddler_crab" else 0.008) * sc
	eye_left_pivot.position = Vector3(-eye_x, eye_y, eye_z)
	eye_right_pivot.position = Vector3(eye_x, eye_y, eye_z)
	body_pivot.add_child(eye_left_pivot)
	body_pivot.add_child(eye_right_pivot)

	var eye_stalk_l: MeshInstance3D = MeshInstance3D.new()
	var eye_stalk_r: MeshInstance3D = MeshInstance3D.new()
	eye_left_pivot.add_child(eye_stalk_l)
	eye_right_pivot.add_child(eye_stalk_r)

	var eye_ball_l: MeshInstance3D = MeshInstance3D.new()
	var eye_ball_r: MeshInstance3D = MeshInstance3D.new()
	eye_left_pivot.add_child(eye_ball_l)
	eye_right_pivot.add_child(eye_ball_r)

	# 双螯
	var major_pivot: Node3D = Node3D.new()
	major_pivot.name = "MajorClawPivot"
	major_pivot.position = Vector3(major_side * 0.044 * sc, -0.004 * sc, 0.030 * sc)
	body_pivot.add_child(major_pivot)

	var major_arm_mi: MeshInstance3D = MeshInstance3D.new()
	major_pivot.add_child(major_arm_mi)

	var major_dactyl_pivot: Node3D = Node3D.new()
	major_dactyl_pivot.name = "MajorDactylPivot"
	if species == "fiddler_crab":
		major_dactyl_pivot.position = Vector3(major_side * 0.023 * sc, 0.014 * sc, 0.062 * sc)
	elif species == "pom_pom_crab":
		major_dactyl_pivot.position = Vector3(major_side * 0.014 * sc, 0.003 * sc, 0.042 * sc)
	else:
		major_dactyl_pivot.position = Vector3(major_side * 0.014 * sc, 0.006 * sc, 0.044 * sc)
	major_pivot.add_child(major_dactyl_pivot)

	var major_dactyl_mi: MeshInstance3D = MeshInstance3D.new()
	major_dactyl_pivot.add_child(major_dactyl_mi)

	var minor_side: float = -major_side
	var minor_pivot: Node3D = Node3D.new()
	minor_pivot.name = "MinorClawPivot"
	minor_pivot.position = Vector3(minor_side * 0.044 * sc, -0.005 * sc, 0.030 * sc)
	body_pivot.add_child(minor_pivot)

	var minor_arm_mi: MeshInstance3D = MeshInstance3D.new()
	minor_pivot.add_child(minor_arm_mi)

	var minor_dactyl_pivot: Node3D = Node3D.new()
	minor_dactyl_pivot.name = "MinorDactylPivot"
	if species == "pom_pom_crab":
		minor_dactyl_pivot.position = Vector3(minor_side * 0.014 * sc, 0.003 * sc, 0.042 * sc)
	else:
		minor_dactyl_pivot.position = Vector3(minor_side * 0.013 * sc, 0.005 * sc, 0.042 * sc)
	minor_pivot.add_child(minor_dactyl_pivot)

	var minor_dactyl_mi: MeshInstance3D = MeshInstance3D.new()
	minor_dactyl_pivot.add_child(minor_dactyl_mi)

	# 拳击蟹双螯夹持的粉白微缩海葵
	var pom_l_mi: MeshInstance3D = null
	var pom_r_mi: MeshInstance3D = null
	if species == "pom_pom_crab":
		pom_r_mi = MeshInstance3D.new()
		pom_r_mi.name = "PomAnemoneRight"
		pom_r_mi.position = Vector3(major_side * 0.010 * sc, 0.002 * sc, 0.056 * sc)
		major_pivot.add_child(pom_r_mi)

		pom_l_mi = MeshInstance3D.new()
		pom_l_mi.name = "PomAnemoneLeft"
		pom_l_mi.position = Vector3(minor_side * 0.010 * sc, 0.002 * sc, 0.056 * sc)
		minor_pivot.add_child(pom_l_mi)

	# 8 条四节解剖步足（左 4 右 4）
	var legs: Array[Dictionary] = []
	var leg_z_offsets: Array[float] = [0.017, 0.003, -0.012, -0.026]
	var leg_yaws: Array[float] = [0.19, -0.06, -0.36, -0.74]
	var leg_lengths: Array[float] = [0.96, 1.08, 1.03, 0.88]

	for side_val: float in [-1.0, 1.0]:
		for li: int in range(4):
			var leg_pivot: Node3D = Node3D.new()
			leg_pivot.name = "Leg_%s_%d" % ["R" if side_val > 0.0 else "L", li]
			var attach_x: float = side_val * (0.043 - float(li) * 0.0032) * sc
			var attach_z: float = leg_z_offsets[li] * sc
			leg_pivot.position = Vector3(attach_x, -0.005 * sc, attach_z)
			var rest_yaw: float = -side_val * leg_yaws[li]
			leg_pivot.rotation.y = rest_yaw
			leg_pivot.set_meta("side", side_val)
			leg_pivot.set_meta("leg_idx", li)
			leg_pivot.set_meta("rest_yaw", rest_yaw)
			body_pivot.add_child(leg_pivot)

			var leg_mi: MeshInstance3D = MeshInstance3D.new()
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
		"scale": sc,
		"major_side": major_side,
		"home_zone": String(spec["tidal_zone"]),
		"tidal_zone": String(spec["tidal_zone"]),
		"base_speed": float(spec["base_speed"]),
		"wave_bias": float(spec["wave_bias"]),
		"root": root,
		"body_pivot": body_pivot,
		"shell_mat": shell_mat,
		"eye_mat": eye_mat,
		"anemone_mat": anemone_mat,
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
		"pom_l_mi": pom_l_mi,
		"pom_r_mi": pom_r_mi,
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
		"forage": ForageBrain.make_state(idx),
		"shelf_arc": ShelfArc.new(),
		"climb_aligning": false,
		"climb_seg": {},
		"climb_side": 1.0,
		"climb_basis": Basis.IDENTITY,
		"use_climb_basis": false,
		"eat_focus_pos": Vector3.ZERO,
		"retreat_retry": 0.0,
		"retreat_rev": -1,
		"retreat_fallback": PackedVector2Array(),
	}

	_rebuild_crab_meshes(crab, detailed, is_preview)
	return crab


func _rebuild_crab_meshes(crab: Dictionary, detailed: bool, _is_preview: bool) -> void:
	var species: String = String(crab["species"])
	var sc: float = float(crab["scale"])
	var major_side: float = float(crab["major_side"])
	var minor_side: float = -major_side
	var shell_mat: Material = crab["shell_mat"] as Material
	var eye_mat: Material = crab["eye_mat"] as Material
	var anemone_mat: Material = crab["anemone_mat"] as Material

	# 更新材质低模/精细参数
	if shell_mat is ShaderMaterial:
		(shell_mat as ShaderMaterial).set_shader_parameter("facet_blend", 0.10 if detailed else 0.62)

	# 1. 雕塑背甲 + 腹甲 + 颚足口器
	(crab["carapace_mi"] as MeshInstance3D).mesh = _build_carapace_mesh(species, sc, detailed, shell_mat)

	# 2. 双节眼柄与多层高光眼球（含虹膜、瞳孔、角膜反光珠）
	var stalk_h: float = (0.032 if species == "fiddler_crab" else (0.017 if species == "vampire_crab" else 0.016)) * sc
	var stalk_r: float = (0.0030 if species == "fiddler_crab" else 0.0040) * sc
	var stalk_col: Color = Color(0.84, 0.56, 0.34) if species == "fiddler_crab" else (Color(0.28, 0.14, 0.44) if species == "vampire_crab" else Color(0.92, 0.85, 0.75))
	var stalk_mesh: ArrayMesh = _build_eye_stalk_mesh(stalk_h, stalk_r, stalk_col, detailed, shell_mat)
	(crab["eye_stalk_l"] as MeshInstance3D).mesh = stalk_mesh
	(crab["eye_stalk_r"] as MeshInstance3D).mesh = stalk_mesh

	var eye_r: float = (0.0056 if species == "fiddler_crab" else (0.0068 if species == "vampire_crab" else 0.0058)) * sc
	var eye_mesh: ArrayMesh = _build_glossy_eye_mesh(
		Vector3(0.0, stalk_h + eye_r * 0.36, 0.003 * sc),
		eye_r,
		species,
		detailed,
		eye_mat
	)
	(crab["eye_ball_l"] as MeshInstance3D).mesh = eye_mesh
	(crab["eye_ball_r"] as MeshInstance3D).mesh = eye_mesh

	# 3. 双螯 + 拳击海葵
	if species == "fiddler_crab":
		(crab["major_arm_mi"] as MeshInstance3D).mesh = _build_fiddler_giant_claw_mesh(major_side, sc, detailed, shell_mat)
		(crab["major_dactyl_mi"] as MeshInstance3D).mesh = _build_fiddler_dactyl_mesh(major_side, sc, detailed, shell_mat)
		(crab["minor_arm_mi"] as MeshInstance3D).mesh = _build_small_claw_mesh(minor_side, sc, Color(0.84, 0.48, 0.24), Color(0.96, 0.78, 0.56), detailed, shell_mat)
		(crab["minor_dactyl_mi"] as MeshInstance3D).mesh = _build_small_dactyl_mesh(minor_side, sc, Color(0.96, 0.78, 0.56), detailed, shell_mat)
	elif species == "pom_pom_crab":
		var pom_arm: Color = Color(0.95, 0.89, 0.80)
		var pom_band: Color = Color(0.88, 0.36, 0.24)
		(crab["major_arm_mi"] as MeshInstance3D).mesh = _build_small_claw_mesh(major_side, sc * 0.96, pom_arm, pom_band, detailed, shell_mat)
		(crab["major_dactyl_mi"] as MeshInstance3D).mesh = _build_small_dactyl_mesh(major_side, sc * 0.96, pom_arm, detailed, shell_mat)
		(crab["minor_arm_mi"] as MeshInstance3D).mesh = _build_small_claw_mesh(minor_side, sc * 0.96, pom_arm, pom_band, detailed, shell_mat)
		(crab["minor_dactyl_mi"] as MeshInstance3D).mesh = _build_small_dactyl_mesh(minor_side, sc * 0.96, pom_arm, detailed, shell_mat)
		var pom_mesh: ArrayMesh = _build_pom_anemone_mesh(sc, detailed, anemone_mat)
		var pom_r: MeshInstance3D = crab.get("pom_r_mi") as MeshInstance3D
		var pom_l: MeshInstance3D = crab.get("pom_l_mi") as MeshInstance3D
		if pom_r != null:
			pom_r.mesh = pom_mesh
		if pom_l != null:
			pom_l.mesh = pom_mesh
	else:
		var vamp_arm: Color = Color(0.42, 0.16, 0.58)
		var vamp_tip: Color = Color(0.96, 0.66, 0.24)
		(crab["major_arm_mi"] as MeshInstance3D).mesh = _build_vampire_claw_mesh(major_side, sc, vamp_arm, vamp_tip, detailed, shell_mat)
		(crab["major_dactyl_mi"] as MeshInstance3D).mesh = _build_vampire_dactyl_mesh(major_side, sc, vamp_tip, detailed, shell_mat)
		(crab["minor_arm_mi"] as MeshInstance3D).mesh = _build_vampire_claw_mesh(minor_side, sc, vamp_arm, vamp_tip, detailed, shell_mat)
		(crab["minor_dactyl_mi"] as MeshInstance3D).mesh = _build_vampire_dactyl_mesh(minor_side, sc, vamp_tip, detailed, shell_mat)

	# 4. 8 条四节平滑解剖步足
	var legs: Array = crab["legs"] as Array
	for leg_item: Variant in legs:
		var leg: Dictionary = leg_item as Dictionary
		var side_val: float = float(leg["side"])
		var len_sc: float = float(leg["len_scale"])
		var leg_mi: MeshInstance3D = leg["mi"] as MeshInstance3D
		leg_mi.mesh = _build_articulated_leg_mesh(species, side_val, sc, detailed, shell_mat)
		leg_mi.scale.x = len_sc


# -----------------------------------------------------------------------------
# 材质构造（图鉴展台采用湿润微清漆直显材质，杜绝水深雾吞色与巨型焦散斑）
# -----------------------------------------------------------------------------

func _make_shell_material(roughness: float, detailed: bool, is_preview: bool) -> Material:
	if is_preview or _shader_caustics == null:
		var std: StandardMaterial3D = StandardMaterial3D.new()
		std.vertex_color_use_as_albedo = true
		std.roughness = roughness if detailed else minf(0.68, roughness + 0.24)
		std.metallic = 0.04
		std.clearcoat_enabled = detailed
		std.clearcoat = 0.42 if detailed else 0.0
		std.clearcoat_roughness = 0.20
		return std
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = _shader_caustics
	sm.set_shader_parameter("roughness_val", roughness)
	sm.set_shader_parameter("albedo_scale", 1.0)
	sm.set_shader_parameter("facet_blend", 0.10 if detailed else 0.62)
	sm.set_shader_parameter("caustic_strength", 0.26)
	sm.set_shader_parameter("water_level", 1.32)
	_caustic_mats.append(sm)
	return sm


func _make_eye_material(species: String) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.05
	mat.metallic = 0.06
	mat.clearcoat_enabled = true
	mat.clearcoat = 1.0
	mat.clearcoat_roughness = 0.04
	if species == "vampire_crab":
		mat.emission_enabled = true
		mat.emission = Color(0.85, 0.72, 0.14)
		mat.emission_energy_multiplier = 0.32
	return mat


func _make_anemone_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.30
	mat.metallic = 0.0
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.35
	mat.clearcoat_roughness = 0.25
	mat.emission_enabled = true
	mat.emission = Color(0.98, 0.76, 0.80)
	mat.emission_energy_multiplier = 0.22
	return mat


# -----------------------------------------------------------------------------
# 高精度解剖几何构造器（全索引平滑法线）
# -----------------------------------------------------------------------------

func _build_carapace_mesh(species: String, sc: float, detailed: bool, mat: Material) -> ArrayMesh:
	# 单一连续闭环流形背腹甲（背顶 -> 雕塑背甲 -> 圆厚侧缘棱 -> 侧壁 -> 腹甲 -> 腹心），100% 密闭绝无中空穿帮！
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var is_fiddler: bool = species == "fiddler_crab"
	var is_pom: bool = species == "pom_pom_crab"

	var lat_steps: int = 26 if detailed else 10
	var segs: int = 44 if detailed else 16
	var half_w: float = (0.066 if is_fiddler else (0.055 if is_pom else 0.060)) * sc
	var half_l: float = (0.044 if is_fiddler else (0.046 if is_pom else 0.049)) * sc
	var top_h: float = (0.025 if is_fiddler else (0.022 if is_pom else 0.025)) * sc
	var bot_h: float = 0.015 * sc

	var top_pt: Vector3 = _carapace_manifold_point(0.0, 0.0, species, half_w, half_l, top_h, bot_h, sc)
	var top_col: Color = _carapace_color(top_pt, 1.0, species, half_w, half_l)
	var top_idx: int = buf.add_vert(top_pt, top_col)

	var bot_pt: Vector3 = _carapace_manifold_point(1.0, 0.0, species, half_w, half_l, top_h, bot_h, sc)
	var bot_col: Color = _carapace_color(bot_pt, -1.0, species, half_w, half_l)
	var bot_idx: int = buf.add_vert(bot_pt, bot_col)

	var rings: Array[PackedInt32Array] = []
	for li: int in range(1, lat_steps):
		var v: float = float(li) / float(lat_steps) # 0=背顶, 0.5=侧缘, 1=腹心
		var side_sign: float = 1.0 if v < 0.54 else -1.0
		var row: PackedInt32Array = PackedInt32Array()
		row.resize(segs)
		for si: int in range(segs):
			var ang: float = TAU * float(si) / float(segs)
			var pt: Vector3 = _carapace_manifold_point(v, ang, species, half_w, half_l, top_h, bot_h, sc)
			var col: Color = _carapace_color(pt, side_sign, species, half_w, half_l)
			# 侧壁下方微阴影，增强壳体厚重立体感
			if v >= 0.48 and v <= 0.68:
				var wall_ao: float = sin((v - 0.48) / 0.20 * PI)
				col = col.darkened(wall_ao * 0.16)
			row[si] = buf.add_vert(pt, col)
		rings.append(row)

	# 顶部扇面（外法线朝 +Y）
	var first_r: PackedInt32Array = rings[0]
	for si: int in range(segs):
		var sn: int = (si + 1) % segs
		buf.add_tri(top_idx, first_r[sn], first_r[si])

	# 连续纬带（从背顶一路包覆侧缘至腹底，零缝隙）
	for li: int in range(rings.size() - 1):
		var r0: PackedInt32Array = rings[li]
		var r1: PackedInt32Array = rings[li + 1]
		for si: int in range(segs):
			var sn: int = (si + 1) % segs
			buf.add_quad(r0[si], r0[sn], r1[sn], r1[si])

	# 底部扇面（外法线朝 -Y）
	var last_r: PackedInt32Array = rings[rings.size() - 1]
	for si: int in range(segs):
		var sn: int = (si + 1) % segs
		buf.add_tri(bot_idx, last_r[si], last_r[sn])

	# 前缘口器（第三颚足双板）与眼窝眉嵴
	var mouth_col: Color = Color(0.82, 0.64, 0.44) if is_fiddler else (Color(0.88, 0.80, 0.70) if is_pom else Color(0.32, 0.18, 0.44))
	for mx_s: float in [-1.0, 1.0]:
		_append_ellipsoid_indexed(
			buf,
			Vector3(mx_s * 0.010 * sc, -0.005 * sc, half_l * 0.88),
			Vector3(0.0095 * sc, 0.0065 * sc, 0.007 * sc),
			mouth_col.darkened(0.14),
			mouth_col,
			5 if detailed else 3,
			10 if detailed else 6
		)

	buf.commit_to_mesh(am, mat)
	return am


func _carapace_manifold_point(
	v: float,
	angle: float,
	species: String,
	half_w: float,
	half_l: float,
	top_h: float,
	bot_h: float,
	sc: float
) -> Vector3:
	var sz: float = cos(angle)
	var sx: float = sin(angle)
	var is_fiddler: bool = species == "fiddler_crab"
	var is_pom: bool = species == "pom_pom_crab"

	# 纬角映射：v ∈ [0, 0.5] 为背甲拱顶，[0.5, 0.65] 为饱满收束侧壁，[0.65, 1.0] 为微扁腹甲
	var phi: float = v * PI
	var r: float = sin(phi)
	# 在侧缘附近微微鼓出，使背甲具有真实甲壳厚度
	var rim_fullness: float = 1.0 + 0.06 * exp(-pow((v - 0.50) * 9.0, 2.0))
	var r_eff: float = minf(1.04, r * rim_fullness)

	var front_taper: float = (1.0 + 0.24 * sz) if is_fiddler else ((1.0 + 0.10 * sz) if is_pom else (1.0 + 0.15 * sz))
	var corner_sq: float = 1.0 + (0.09 if is_fiddler else (0.07 if is_pom else 0.12)) * pow(sin(2.0 * angle), 2.0)

	var rim_sculpt: float = 1.0
	if r > 0.65 and v < 0.62:
		var rim_w: float = smoothstep(0.65, 1.0, r) * (1.0 - smoothstep(0.52, 0.62, v))
		var orbit_indent: float = exp(-pow((absf(sx) - 0.36) * 6.5, 2.0)) * maxf(0.0, sz - 0.65) * 0.14
		var tooth_zone: float = maxf(0.0, 1.0 - absf(sz - 0.35) * 2.2) * maxf(0.0, absf(sx) - 0.55)
		var teeth: float = maxf(0.0, sin(angle * 16.0)) * tooth_zone * (0.052 if is_pom else 0.036)
		rim_sculpt = 1.0 + rim_w * (teeth - orbit_indent)

	# 腹侧微微内收形成真实蟹体侧面斜坡 (sub-hepatic slope)
	var under_tuck: float = 1.0 - 0.12 * smoothstep(0.52, 0.85, v)
	var x: float = r_eff * sx * half_w * front_taper * corner_sq * rim_sculpt * under_tuck
	var z: float = r_eff * sz * half_l * (0.94 if sz > 0.0 else 1.04) * under_tuck

	var cy: float = cos(phi)
	var y: float
	if cy >= 0.0:
		var dome: float = pow(cy, 0.78)
		var nx: float = x / maxf(half_w, 0.001)
		var nz: float = z / maxf(half_l, 0.001)
		var gastric: float = exp(-((nx * nx) * 5.0 + pow(nz - 0.14, 2.0) * 5.2)) * 0.0044 * sc
		var branchial: float = exp(-(pow(absf(nx) - 0.46, 2.0) * 7.2 + pow(nz + 0.06, 2.0) * 4.6)) * 0.0038 * sc
		var cardiac: float = exp(-((nx * nx) * 7.8 + pow(nz + 0.40, 2.0) * 6.8)) * 0.0024 * sc
		var h_groove: float = -exp(-pow(nz + 0.08, 2.0) * 30.0) * exp(-nx * nx * 4.2) * 0.0020 * sc
		y = top_h * dome + (gastric + branchial + cardiac + h_groove) * dome
	else:
		y = -bot_h * pow(-cy, 0.72)
	return Vector3(x, y, z)


func _carapace_color(p: Vector3, side_sign: float, species: String, half_w: float, half_l: float) -> Color:
	var nx: float = clampf(absf(p.x) / maxf(half_w, 0.001), 0.0, 1.0)
	var nz: float = clampf(p.z / maxf(half_l, 0.001), -1.0, 1.0)

	if species == "fiddler_crab":
		if side_sign < 0.0:
			return Color(0.92, 0.80, 0.64).lerp(Color(0.76, 0.58, 0.42), nx * 0.5)
		var warm_coral: Color = Color(0.90, 0.44, 0.20)
		var deep_ochre: Color = Color(0.56, 0.22, 0.11)
		var front_peach: Color = Color(0.96, 0.64, 0.36)
		var mottle: float = 0.5 + 0.5 * sin(nx * 11.0 + nz * 7.0) * cos(nx * 6.0 - nz * 10.0)
		var col: Color = warm_coral.lerp(deep_ochre, clampf(nx * 0.72 + (1.0 - mottle) * 0.24, 0.0, 1.0))
		if nz > 0.28:
			col = col.lerp(front_peach, smoothstep(0.28, 0.92, nz) * 0.65)
		return col

	if species == "pom_pom_crab":
		if side_sign < 0.0:
			return Color(0.94, 0.88, 0.80)
		# 经典拳击蟹 (Lybia tessellata) 瓷白底 + 珊瑚橘红马赛克色块 + 深棕镶边
		var ivory: Color = Color(0.97, 0.93, 0.86)
		var coral_tile: Color = Color(0.92, 0.44, 0.28)
		var rose_tile: Color = Color(0.84, 0.28, 0.24)
		var dark_border: Color = Color(0.24, 0.13, 0.12)
		# 眼间深色横带
		if nz > 0.68 and nx < 0.58:
			return dark_border.lerp(rose_tile, 0.25)
		# 多边形几何色块函数
		var cell_v: float = sin(nx * 9.5) * cos(nz * 8.2) + 0.45 * cos((nx + nz) * 10.0)
		if absf(cell_v - 0.12) < 0.11:
			return dark_border
		if cell_v > 0.12:
			return coral_tile.lerp(rose_tile, clampf(nx * 0.8, 0.0, 1.0))
		return ivory.lerp(Color(0.96, 0.82, 0.72), smoothstep(0.5, 1.0, nx) * 0.55)

	# 吸血鬼蟹 (Geosesarma dennerle)：天鹅绒深靛紫 + 标志性暖金/奶油紫背鞍
	if side_sign < 0.0:
		return Color(0.24, 0.14, 0.36)
	var deep_indigo: Color = Color(0.18, 0.09, 0.36)
	var royal_violet: Color = Color(0.36, 0.16, 0.58)
	var golden_saddle: Color = Color(0.92, 0.78, 0.48)
	var lilac_halo: Color = Color(0.64, 0.40, 0.82)
	var saddle_dist: float = sqrt(pow(nx * 1.42, 2.0) + pow((nz - 0.04) * 1.25, 2.0))
	var col_v: Color = deep_indigo.lerp(royal_violet, clampf((nz + 0.65) * 0.62, 0.0, 1.0))
	var halo_w: float = smoothstep(0.95, 0.42, saddle_dist)
	var core_w: float = smoothstep(0.56, 0.18, saddle_dist)
	col_v = col_v.lerp(lilac_halo, halo_w * 0.68)
	col_v = col_v.lerp(golden_saddle, core_w * 0.86)
	return col_v


func _build_eye_stalk_mesh(stalk_h: float, stalk_r: float, col: Color, detailed: bool, mat: Material) -> ArrayMesh:
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var pts: Array[Vector3] = [
		Vector3(0.0, -stalk_r * 0.6, 0.0),
		Vector3(0.0, stalk_h * 0.32, stalk_r * 0.25),
		Vector3(0.0, stalk_h * 0.72, stalk_r * 0.55),
		Vector3(0.0, stalk_h, stalk_r * 0.82),
	]
	var rads: Array[float] = [stalk_r * 1.18, stalk_r * 0.82, stalk_r * 0.94, stalk_r * 1.06]
	var cols: Array[Color] = [col.darkened(0.12), col, col.lightened(0.08), col.lightened(0.16)]
	_append_chain_tube(buf, pts, rads, cols, 10 if detailed else 6, true, true)
	buf.commit_to_mesh(am, mat)
	return am


func _build_glossy_eye_mesh(center: Vector3, r: float, species: String, detailed: bool, mat: Material) -> ArrayMesh:
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var rings: int = 10 if detailed else 5
	var segs: int = 16 if detailed else 8

	var iris_col: Color
	var pupil_col: Color
	if species == "vampire_crab":
		iris_col = Color(1.0, 0.88, 0.16)
		pupil_col = Color(0.06, 0.04, 0.08)
	elif species == "pom_pom_crab":
		iris_col = Color(0.16, 0.12, 0.14)
		pupil_col = Color(0.02, 0.02, 0.04)
	else:
		iris_col = Color(0.18, 0.14, 0.10)
		pupil_col = Color(0.02, 0.02, 0.04)

	var grid: Array[PackedInt32Array] = []
	for ri: int in range(rings + 1):
		var v: float = float(ri) / float(rings)
		var phi: float = PI * (v - 0.5)
		var row: PackedInt32Array = PackedInt32Array()
		row.resize(segs)
		for si: int in range(segs):
			if si > 0 and (ri == 0 or ri == rings):
				break
			var th: float = TAU * float(si) / float(segs)
			var dir: Vector3 = Vector3(cos(phi) * sin(th), sin(phi), cos(phi) * cos(th))
			var p: Vector3 = center + Vector3(dir.x * r, dir.y * r * 1.10, dir.z * r)
			# 正前方 (+Z) 绘制立体瞳孔 + 右上角纯白角膜反光点
			var fwd_dot: float = dir.dot(Vector3(0.0, 0.05, 1.0).normalized())
			var spec_dot: float = dir.dot(Vector3(0.32, 0.48, 0.82).normalized())
			var c: Color = iris_col.darkened(clampf((0.4 - fwd_dot) * 0.35, 0.0, 0.32))
			if fwd_dot > 0.78:
				c = c.lerp(pupil_col, smoothstep(0.78, 0.90, fwd_dot))
			if spec_dot > 0.93:
				c = c.lerp(Color(0.98, 1.0, 1.0), smoothstep(0.93, 0.98, spec_dot))
			row[si] = buf.add_vert(p, c)
		grid.append(row)

	CritterSurface.close_latitudes(buf, grid)

	buf.commit_to_mesh(am, mat)
	return am


func _build_fiddler_giant_claw_mesh(side: float, sc: float, detailed: bool, mat: Material) -> ArrayMesh:
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var sides: int = 12 if detailed else 6

	var merus_col: Color = Color(0.82, 0.36, 0.16)
	var palm_deep: Color = Color(0.96, 0.32, 0.12)
	var palm_bright: Color = Color(1.0, 0.56, 0.24)
	var ivory_tip: Color = Color(0.99, 0.88, 0.74)

	# 1. 粗壮弯曲长节 + 腕节 (Merus + Carpus)
	var arm_pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(side * 0.015 * sc, 0.002 * sc, 0.013 * sc),
		Vector3(side * 0.025 * sc, 0.005 * sc, 0.028 * sc),
		Vector3(side * 0.026 * sc, 0.007 * sc, 0.044 * sc),
	]
	var arm_rads: Array[float] = [0.009 * sc, 0.012 * sc, 0.014 * sc, 0.017 * sc]
	var arm_cols: Array[Color] = [merus_col, merus_col.lerp(palm_deep, 0.45), palm_deep, palm_deep.lerp(palm_bright, 0.35)]
	_append_chain_tube(buf, arm_pts, arm_rads, arm_cols, sides, true, true)

	# 2. 饱满雕塑感巨螯掌 (Propodus)
	_append_ellipsoid_indexed(
		buf,
		Vector3(side * 0.024 * sc, 0.007 * sc, 0.060 * sc),
		Vector3(0.021 * sc, 0.026 * sc, 0.041 * sc),
		palm_deep,
		palm_bright,
		11 if detailed else 5,
		20 if detailed else 9
	)

	# 3. 优雅向内弯曲的下固定螯指 (Pollex)
	var pollex_pts: Array[Vector3] = [
		Vector3(side * 0.022 * sc, -0.007 * sc, 0.082 * sc),
		Vector3(side * 0.019 * sc, -0.009 * sc, 0.102 * sc),
		Vector3(side * 0.011 * sc, -0.007 * sc, 0.120 * sc),
		Vector3(side * 0.001 * sc, -0.002 * sc, 0.132 * sc),
	]
	var pollex_rads: Array[float] = [0.0105 * sc, 0.0080 * sc, 0.0052 * sc, 0.0020 * sc]
	var pollex_cols: Array[Color] = [palm_bright, palm_bright.lerp(ivory_tip, 0.45), ivory_tip.darkened(0.05), ivory_tip]
	_append_chain_tube(buf, pollex_pts, pollex_rads, pollex_cols, sides, true, true)

	# 4. 咬合内缘瓷白齿突 (Tubercles)
	if detailed:
		for ti: int in range(4):
			var along := 0.8 + ti * 0.58
			var k := int(along)
			var tp := pollex_pts[k].lerp(pollex_pts[k + 1], along - k)
			tp.y += lerpf(pollex_rads[k], pollex_rads[k + 1], along - k) * 0.90
			_append_ellipsoid_indexed(buf, tp, Vector3(0.0024, 0.0028, 0.0024) * sc, ivory_tip.darkened(0.06), ivory_tip, 4, 7)

	buf.commit_to_mesh(am, mat)
	return am


func _build_fiddler_dactyl_mesh(side: float, sc: float, detailed: bool, mat: Material) -> ArrayMesh:
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var sides: int = 10 if detailed else 6

	var base_c: Color = Color(1.0, 0.42, 0.16)
	var mid_c: Color = Color(1.0, 0.68, 0.42)
	var tip_c: Color = Color(0.99, 0.90, 0.78)

	# 弧形拱起再向下内弯的活动上螯指
	var pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(-side * 0.004 * sc, 0.011 * sc, 0.022 * sc),
		Vector3(-side * 0.011 * sc, 0.012 * sc, 0.044 * sc),
		Vector3(-side * 0.019 * sc, 0.003 * sc, 0.062 * sc),
		Vector3(-side * 0.023 * sc, -0.008 * sc, 0.072 * sc),
	]
	var rads: Array[float] = [0.0095 * sc, 0.0082 * sc, 0.0066 * sc, 0.0044 * sc, 0.0018 * sc]
	var cols: Array[Color] = [base_c, base_c.lerp(mid_c, 0.45), mid_c, mid_c.lerp(tip_c, 0.6), tip_c]
	_append_chain_tube(buf, pts, rads, cols, sides, true, true)

	if detailed:
		for ti: int in range(3):
			var tp: Vector3 = pts[ti + 1] + Vector3(0.0, -0.005 * sc, 0.0)
			_append_ellipsoid_indexed(buf, tp, Vector3(0.0020, 0.0024, 0.0022) * sc, tip_c.darkened(0.06), tip_c, 4, 7)

	buf.commit_to_mesh(am, mat)
	return am


func _build_small_claw_mesh(side: float, sc: float, base_col: Color, tip_col: Color, detailed: bool, mat: Material) -> ArrayMesh:
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var sides: int = 10 if detailed else 5

	var arm_pts: Array[Vector3] = [
		Vector3.ZERO,
		Vector3(side * 0.010 * sc, -0.001 * sc, 0.013 * sc),
		Vector3(side * 0.015 * sc, -0.002 * sc, 0.028 * sc),
	]
	_append_chain_tube(buf, arm_pts, [0.0055 * sc, 0.0068 * sc, 0.0074 * sc], [base_col, tip_col.lerp(base_col, 0.4), base_col.lightened(0.06)], sides, true, true)

	_append_ellipsoid_indexed(
		buf,
		Vector3(side * 0.014 * sc, -0.002 * sc, 0.037 * sc),
		Vector3(0.0078 * sc, 0.0088 * sc, 0.0145 * sc),
		base_col,
		tip_col,
		7 if detailed else 4,
		12 if detailed else 6
	)

	var finger_pts: Array[Vector3] = [
		Vector3(side * 0.013 * sc, -0.005 * sc, 0.044 * sc),
		Vector3(side * 0.009 * sc, -0.006 * sc, 0.053 * sc),
		Vector3(side * 0.003 * sc, -0.005 * sc, 0.061 * sc),
	]
	_append_chain_tube(buf, finger_pts, [0.0044 * sc, 0.0032 * sc, 0.0015 * sc], [tip_col, tip_col.lightened(0.06), tip_col.lightened(0.14)], sides, true, true)
	buf.commit_to_mesh(am, mat)
	return am


func _build_small_dactyl_mesh(side: float, sc: float, tip_col: Color, detailed: bool, mat: Material) -> ArrayMesh:
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var pts: Array[Vector3] = [
		Vector3.ZERO,
		Vector3(-side * 0.004 * sc, 0.001 * sc, 0.011 * sc),
		Vector3(-side * 0.009 * sc, -0.004 * sc, 0.021 * sc),
	]
	_append_chain_tube(buf, pts, [0.0038 * sc, 0.0028 * sc, 0.0014 * sc], [tip_col, tip_col.lightened(0.08), tip_col.lightened(0.16)], 8 if detailed else 5, true, true)
	buf.commit_to_mesh(am, mat)
	return am


func _build_vampire_claw_mesh(side: float, sc: float, arm_col: Color, tip_col: Color, detailed: bool, mat: Material) -> ArrayMesh:
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var sides: int = 10 if detailed else 6
	var palm_col: Color = Color(0.62, 0.24, 0.72)

	var arm_pts: Array[Vector3] = [
		Vector3.ZERO,
		Vector3(side * 0.012 * sc, 0.001 * sc, 0.014 * sc),
		Vector3(side * 0.018 * sc, 0.001 * sc, 0.028 * sc),
	]
	_append_chain_tube(buf, arm_pts, [0.0076 * sc, 0.0094 * sc, 0.0108 * sc], [arm_col, arm_col.lerp(palm_col, 0.55), palm_col], sides, true, true)

	_append_ellipsoid_indexed(
		buf,
		Vector3(side * 0.016 * sc, 0.001 * sc, 0.042 * sc),
		Vector3(0.0125 * sc, 0.0138 * sc, 0.022 * sc),
		palm_col,
		tip_col,
		9 if detailed else 4,
		16 if detailed else 8
	)

	var finger_pts: Array[Vector3] = [
		Vector3(side * 0.015 * sc, -0.005 * sc, 0.054 * sc),
		Vector3(side * 0.011 * sc, -0.006 * sc, 0.065 * sc),
		Vector3(side * 0.003 * sc, -0.003 * sc, 0.075 * sc),
	]
	_append_chain_tube(buf, finger_pts, [0.0060 * sc, 0.0040 * sc, 0.0018 * sc], [palm_col.lerp(tip_col, 0.5), tip_col, tip_col.lightened(0.14)], sides, true, true)
	buf.commit_to_mesh(am, mat)
	return am


func _build_vampire_dactyl_mesh(side: float, sc: float, tip_col: Color, detailed: bool, mat: Material) -> ArrayMesh:
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var pts: Array[Vector3] = [
		Vector3.ZERO,
		Vector3(-side * 0.003 * sc, 0.005 * sc, 0.014 * sc),
		Vector3(-side * 0.009 * sc, 0.001 * sc, 0.029 * sc),
	]
	_append_chain_tube(buf, pts, [0.0056 * sc, 0.0038 * sc, 0.0016 * sc], [Color(0.72, 0.34, 0.74), tip_col, tip_col.lightened(0.16)], 8 if detailed else 5, true, true)
	buf.commit_to_mesh(am, mat)
	return am


func _build_pom_anemone_mesh(sc: float, detailed: bool, mat: Material) -> ArrayMesh:
	# 拳击蟹双螯夹持的粉白微缩海葵（肉质柱体 + 辐射柔嫩触手冠）
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var base_c: Color = Color(0.96, 0.84, 0.86)
	var disc_c: Color = Color(0.99, 0.94, 0.92)
	var tip_c: Color = Color(0.98, 0.48, 0.62)

	# 肉质柱体
	_append_ellipsoid_indexed(
		buf,
		Vector3(0.0, 0.0, 0.004 * sc),
		Vector3(0.011 * sc, 0.011 * sc, 0.010 * sc),
		base_c,
		disc_c,
		7 if detailed else 4,
		12 if detailed else 7
	)

	# 外圈与内圈辐射触手
	var outer_count: int = 14 if detailed else 8
	var inner_count: int = 7 if detailed else 4
	var t_sides: int = 6 if detailed else 4

	for ring_i: int in range(2):
		var cnt: int = outer_count if ring_i == 0 else inner_count
		var rad_off: float = (0.0075 if ring_i == 0 else 0.0035) * sc
		var spread: float = (0.0165 if ring_i == 0 else 0.0095) * sc
		var fwd_len: float = (0.016 if ring_i == 0 else 0.019) * sc
		var phase_off: float = 0.0 if ring_i == 0 else PI / float(outer_count)
		for ti: int in range(cnt):
			var ang: float = TAU * float(ti) / float(cnt) + phase_off
			var r_dir: Vector3 = Vector3(cos(ang), sin(ang), 0.0)
			var p0: Vector3 = r_dir * rad_off + Vector3(0.0, 0.0, 0.008 * sc)
			var p1: Vector3 = r_dir * (rad_off + spread * 0.58) + Vector3(0.0, 0.0, 0.008 * sc + fwd_len * 0.62)
			var p2: Vector3 = r_dir * (rad_off + spread) + Vector3(0.0, 0.0, 0.008 * sc + fwd_len)
			_append_chain_tube(
				buf,
				[p0, p1, p2],
				[0.0026 * sc, 0.0019 * sc, 0.0009 * sc],
				[disc_c, disc_c.lerp(tip_c, 0.55), tip_c],
				t_sides,
				true,
				true
			)

	buf.commit_to_mesh(am, mat)
	return am


func _build_articulated_leg_mesh(species: String, side: float, sc: float, detailed: bool, mat: Material) -> ArrayMesh:
	# 连续四节解剖步足：Coxa -> 扁宽长节 (Merus) -> 腕节膝弯 (Carpus) -> 前节 (Propodus) -> 尖弯指节 (Dactylus)
	var am: ArrayMesh = ArrayMesh.new()
	var buf: _SurfBuf = _SurfBuf.new()
	var sides: int = 10 if detailed else 5

	var c_coxa: Color
	var c_merus: Color
	var c_carpus: Color
	var c_prop: Color
	var c_tip: Color
	if species == "fiddler_crab":
		c_coxa = Color(0.64, 0.30, 0.16)
		c_merus = Color(0.78, 0.42, 0.22)
		c_carpus = Color(0.66, 0.34, 0.18)
		c_prop = Color(0.84, 0.54, 0.30)
		c_tip = Color(0.92, 0.74, 0.52)
	elif species == "pom_pom_crab":
		# 拳击蟹招牌红白相间斑马纹步足！
		c_coxa = Color(0.95, 0.90, 0.82)
		c_merus = Color(0.86, 0.30, 0.22)
		c_carpus = Color(0.96, 0.92, 0.85)
		c_prop = Color(0.28, 0.14, 0.14)
		c_tip = Color(0.96, 0.88, 0.78)
	else:
		c_coxa = Color(0.20, 0.10, 0.34)
		c_merus = Color(0.32, 0.14, 0.48)
		c_carpus = Color(0.46, 0.20, 0.54)
		c_prop = Color(0.66, 0.34, 0.36)
		c_tip = Color(0.84, 0.54, 0.30)

	# 平滑高分段四节解剖步足（含饱满长节、圆润膝节与尖锐弯钩指节）
	var pts: Array[Vector3] = [
		Vector3(-side * 0.006 * sc, 0.0, 0.0),
		Vector3(side * 0.008 * sc, 0.005 * sc, 0.0),
		Vector3(side * 0.020 * sc, 0.011 * sc, 0.0),
		Vector3(side * 0.032 * sc, 0.013 * sc, 0.0),
		Vector3(side * 0.040 * sc, 0.009 * sc, 0.0),
		Vector3(side * 0.046 * sc, -0.001 * sc, 0.0),
		Vector3(side * 0.052 * sc, -0.014 * sc, 0.0),
		Vector3(side * 0.056 * sc, -0.024 * sc, 0.0),
		Vector3(side * 0.058 * sc, -0.031 * sc, 0.0),
	]
	var rads: Array[float] = [
		0.0054 * sc,
		0.0062 * sc,
		0.0068 * sc,
		0.0054 * sc,
		0.0046 * sc,
		0.0046 * sc,
		0.0034 * sc,
		0.0020 * sc,
		0.0009 * sc,
	]
	var cols: Array[Color] = [
		c_coxa, c_merus, c_merus, c_carpus, c_carpus,
		c_prop, c_prop.lerp(c_tip, 0.35), c_prop.lerp(c_tip, 0.72), c_tip
	]
	_append_chain_tube(buf, pts, rads, cols, sides, true, true)
	# 精细档在膝弯处增加圆润关节囊 (Carpus condyle)，消除生硬折角
	if detailed:
		_append_ellipsoid_indexed(buf, Vector3(side * 0.036 * sc, 0.0115 * sc, 0.0), Vector3(0.0052, 0.0050, 0.0046) * sc, c_carpus.darkened(0.08), c_carpus.lightened(0.08), 5, 10)
	buf.commit_to_mesh(am, mat)
	return am


# -----------------------------------------------------------------------------
# 通用索引几何基元辅助
# -----------------------------------------------------------------------------

func _append_chain_tube(
	buf: _SurfBuf,
	pts: Array[Vector3],
	rads: Array[float],
	cols: Array[Color],
	sides: int,
	cap_start: bool,
	cap_end: bool
) -> void:
	var n_pts: int = pts.size()
	if n_pts < 2:
		return

	var rings: Array[PackedInt32Array] = []
	var prev_u: Vector3 = Vector3.ZERO

	for pi: int in range(n_pts):
		var tangent: Vector3
		if pi == 0:
			tangent = (pts[1] - pts[0])
		elif pi == n_pts - 1:
			tangent = (pts[n_pts - 1] - pts[n_pts - 2])
		else:
			tangent = (pts[pi + 1] - pts[pi - 1])
		if tangent.length_squared() < 1e-10:
			tangent = Vector3.UP
		else:
			tangent = tangent.normalized()

		var u: Vector3
		if prev_u.length_squared() < 0.5:
			var ref: Vector3 = Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.90 else Vector3.RIGHT
			u = tangent.cross(ref).normalized()
		else:
			u = (prev_u - tangent * prev_u.dot(tangent))
			if u.length_squared() < 1e-6:
				var ref2: Vector3 = Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.90 else Vector3.RIGHT
				u = tangent.cross(ref2).normalized()
			else:
				u = u.normalized()
		var v: Vector3 = tangent.cross(u).normalized()
		prev_u = u

		var r: float = rads[pi]
		var c: Color = cols[pi]
		var row: PackedInt32Array = PackedInt32Array()
		row.resize(sides)
		for si: int in range(sides):
			var ang: float = TAU * float(si) / float(sides)
			var offset: Vector3 = (u * cos(ang) + v * sin(ang)) * r
			row[si] = buf.add_vert(pts[pi] + offset, c)
		rings.append(row)

	for pi: int in range(n_pts - 1):
		var r0: PackedInt32Array = rings[pi]
		var r1: PackedInt32Array = rings[pi + 1]
		for si: int in range(sides):
			var sn: int = (si + 1) % sides
			buf.add_quad(r0[si], r1[si], r1[sn], r0[sn])

	if cap_start:
		var c0_idx: int = buf.add_vert(pts[0], cols[0])
		var first_r: PackedInt32Array = rings[0]
		for si: int in range(sides):
			var sn: int = (si + 1) % sides
			buf.add_tri(c0_idx, first_r[si], first_r[sn])

	if cap_end:
		var cn_idx: int = buf.add_vert(pts[n_pts - 1], cols[n_pts - 1])
		var last_r: PackedInt32Array = rings[n_pts - 1]
		for si: int in range(sides):
			var sn: int = (si + 1) % sides
			buf.add_tri(cn_idx, last_r[sn], last_r[si])


func _append_ellipsoid_indexed(
	buf: _SurfBuf,
	center: Vector3,
	radii: Vector3,
	bottom_col: Color,
	top_col: Color,
	rings: int,
	segs: int
) -> void:
	var grid: Array[PackedInt32Array] = []
	for ri: int in range(rings + 1):
		var v: float = float(ri) / float(rings)
		var phi: float = PI * (v - 0.5)
		var c: Color = bottom_col.lerp(top_col, v)
		var row: PackedInt32Array = PackedInt32Array()
		row.resize(segs)
		for si: int in range(segs):
			if si > 0 and (ri == 0 or ri == rings):
				break
			var th: float = TAU * float(si) / float(segs)
			var p: Vector3 = center + radii * Vector3(cos(phi) * sin(th), sin(phi), cos(phi) * cos(th))
			row[si] = buf.add_vert(p, c)
		grid.append(row)

	CritterSurface.close_latitudes(buf, grid)


# -----------------------------------------------------------------------------
# 初始布位与 AI 行为步进
# -----------------------------------------------------------------------------

func _place_initial_positions(world: Node3D) -> void:
	var is_tidal: bool = world.habitat.tidal
	var half_x: float = world.habitat.half_x
	var half_z: float = world.habitat.half_z
	var drop_x: float = Habitat.DROP_X
	_last_is_tidal = is_tidal
	_initialized_layout = true

	var tidal_starts: Array[Vector2] = [
		Vector2(0.56,  0.14),   # 招潮蟹 1：右侧浅滩显著位置
		Vector2(0.92, -0.18),   # 招潮蟹 2：右侧高滩位置
		Vector2(0.32, -0.10),   # 吸血鬼蟹 1：浅滩近礁位
		Vector2(-0.74, 0.16),   # 吸血鬼蟹 2：左侧深水砂底
		Vector2(-0.42, 0.28),   # 拳击蟹 1：深水礁石前景
		Vector2(0.74,  0.26),   # 拳击蟹 2：浅滩前景
	]
	var rect_starts: Array[Vector2] = [
		Vector2( 0.58,  0.22),
		Vector2( 0.16, -0.18),
		Vector2(-0.42,  0.26),
		Vector2(-0.88, -0.14),
		Vector2(-0.12,  0.34),
		Vector2( 0.84,  0.04),
	]

	for i: int in range(_crabs.size()):
		var crab: Dictionary = _crabs[i]
		crab["tidal_zone"] = String(crab.get("home_zone", crab["tidal_zone"]))
		ForageBrain.reset_for_tank_switch(crab["forage"])
		(crab["shelf_arc"] as ShelfArc).active = false
		crab["climb_aligning"] = false
		crab["climb_seg"] = {}
		crab["use_climb_basis"] = false
		crab["retreat_fallback"] = PackedVector2Array()
		var starts: Array[Vector2] = tidal_starts if is_tidal else rect_starts
		var start_xz: Vector2 = starts[i % starts.size()]
		start_xz = _clamp_to_zone(start_xz, crab, is_tidal, drop_x, half_x, half_z)
		var sy: float = world.habitat.sand_y(start_xz.x, start_xz.y)
		crab["pos"] = Vector3(start_xz.x, sy, start_xz.y)
		crab["vel_xz"] = Vector2.ZERO
		crab["yaw"] = _rng.randf_range(-0.45, 0.45)
		crab["state"] = CrabState.WAVE_DISPLAY if ((i == 0 and is_tidal) or String(crab["species"]) == "pom_pom_crab") else CrabState.SCUTTLE
		crab["state_t"] = _rng.randf_range(1.4, 2.8)
		crab.turn_rate = 0.0
		crab.display_yaw = crab.yaw
		crab.display_cd = 12.0 if crab.state == CrabState.WAVE_DISPLAY else 0.0
		crab["target_xz"] = _pick_target_xz(world, crab, is_tidal, false, drop_x, half_x, half_z)
		_apply_crab_transform(crab, world, 0.0)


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
	crab["anim_phase"] = float(crab["anim_phase"]) + dt * float(crab.get("tempo",1.0))
	crab["display_cd"] = maxf(0.0,float(crab.get("display_cd",0.0))-dt)

	var on_exposed_beach: bool = is_tidal and (pos.y >= water_y - 0.03)
	var move_speed: float = 0.0
	var vel_xz: Vector2 = crab["vel_xz"] as Vector2
	var yaw: float = float(crab["yaw"])
	var goal_yaw := yaw

	var cap: Dictionary = Species.get_critter_profile(species)
	var forage: Dictionary = crab["forage"]
	ForageBrain.tick(forage,dt)
	var arc: ShelfArc = crab["shelf_arc"]

	# Tier 1: Tide safety check (non-amphibious crabs retreat continuously to deep water).
	var on_wall: bool = (state == CrabState.CLIMB_SHELF and arc.active)
	var desc_to_deep: bool = (on_wall and arc.direction < 0)
	var safety: Dictionary = ForageBrain.check_safety(world.habitat, pos, cap, on_wall, desc_to_deep)
	var in_danger: bool = bool(safety.get("danger", false))
	if in_danger:
		if int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.FORAGE:
			ForageBrain.clear_goal(forage, String(safety.get("reason", "retreat")))
		if state == CrabState.CLIMB_SHELF:
			if arc.active and arc.direction > 0:
				arc.reverse_to_deep()
				forage["goal_kind"] = ForageBrain.GoalKind.RETREAT
				forage["reason"] = String(safety.get("reason", "retreat"))
				forage["retreat_count"] = int(forage.get("retreat_count", 0)) + 1
			elif bool(crab["climb_aligning"]):
				if pos.x < drop_x:
					crab["climb_aligning"] = false
					crab["climb_seg"] = {}
					state = CrabState.SCUTTLE
					state_t = 1.5
		elif state != CrabState.TIDE_RETREAT:
			state = CrabState.TIDE_RETREAT
			forage["goal_kind"] = ForageBrain.GoalKind.RETREAT
			forage["reason"] = String(safety.get("reason", "retreat"))
			forage["retreat_count"] = int(forage.get("retreat_count", 0)) + 1
			var rplan: Dictionary = world.nav_cache.plan_retreat(world, pos, cap)
			if bool(rplan.get("ok", false)):
				ForageBrain.install_route(forage, rplan)
				crab["retreat_fallback"] = PackedVector2Array()
			else:
				ForageBrain.install_route(forage, {})
				crab["retreat_fallback"] = rplan.get("fallback_path", PackedVector2Array())
			crab["retreat_retry"] = 0.65
			crab["retreat_rev"] = world.habitat.hardscape_revision

	# Tier 2 & 3: Autonomous benthic foraging (fast-path skipped when tank has no benthic food).
	var is_retreating: bool = (state == CrabState.TIDE_RETREAT or int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.RETREAT)
	var has_food_work: bool = (world.food_registry != null and not world.food_registry.is_empty()) or int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.FORAGE or state in [CrabState.FORAGE_MOVE, CrabState.CLIMB_SHELF, CrabState.EAT_PAUSE]
	if not in_danger and not is_retreating and has_food_work:
		var busy_climb: bool = (state == CrabState.CLIMB_SHELF)
		var decision: Dictionary = ForageBrain.evaluate_forage(world, forage, pos, cap, busy_climb)
		var act: String = String(decision.get("action", "IDLE"))
		if act == "ABORT_SETTLE":
			if busy_climb:
				if arc.active:
					if arc.progress_fraction() < 0.5:
						arc.reverse_to_deep()
					else:
						arc.direction = 1
				else:
					crab["climb_aligning"] = false
					crab["climb_seg"] = {}
					state = CrabState.FORAGE_PAUSE
					state_t = 0.8
		elif act == "ATE":
			state = CrabState.EAT_PAUSE
			state_t = 0.85
			crab["eat_focus_pos"] = decision.get("food_pos", pos)
		elif act == "EAT_WAIT":
			state = CrabState.EAT_PAUSE
			crab["eat_focus_pos"] = decision.get("food_pos", pos)
		elif act == "FOLLOW_ROUTE":
			if state != CrabState.CLIMB_SHELF:
				state = CrabState.FORAGE_MOVE
		elif act == "IDLE":
			if state in [CrabState.FORAGE_MOVE, CrabState.EAT_PAUSE]:
				state = CrabState.FORAGE_PAUSE
				state_t = 1.0

	var new_y: float = world.habitat.sand_y(pos_xz.x, pos_xz.y)
	crab["use_climb_basis"] = false

	if state == CrabState.CLIMB_SHELF:
		if bool(crab["climb_aligning"]):
			var cseg: Dictionary = crab["climb_seg"]
			var going_up: bool = (String(cseg.get("kind", "CLIMB_UP")) == "CLIMB_UP")
			var gz: float = float(cseg.get("z", pos.z))
			var deep_x: float = float(cseg.get("deep_x", drop_x - 0.16))
			var shallow_x: float = float(cseg.get("shallow_x", drop_x + 0.14))
			var entry_xz := Vector2(deep_x if going_up else shallow_x, gz)
			var to_entry := entry_xz - pos_xz
			var dist_e := to_entry.length()
			var cside: float = float(crab["climb_side"])
			goal_yaw = 0.0 if cside > 0.0 else PI
			if dist_e > 0.0005:
				var step_d := minf(dist_e, 0.14 * dt)
				pos_xz += (to_entry / dist_e) * step_d
				move_speed = step_d / maxf(dt, 0.0001)
			else:
				pos_xz = entry_xz
				move_speed = 0.0
			vel_xz = Vector2.ZERO
			new_y = world.habitat.deep_sand_y(pos_xz.x, pos_xz.y) if going_up else world.habitat.shallow_sand_y(pos_xz.x, pos_xz.y)
			if pos_xz.distance_to(entry_xz) <= 0.001 and absf(angle_difference(yaw, goal_yaw)) < 0.025:
				crab["climb_aligning"] = false
				arc.begin(
					world.habitat, gz, going_up,
					0.062 * float(crab["scale"]),
					absf(drop_x - deep_x),
					absf(shallow_x - drop_x),
					0.0, cside
				)
		elif arc.active:
			var climb_spd: float = float(cap.get("climb_speed", 0.13))
			var res: Dictionary = arc.step_sidestepper(world.habitat, climb_spd, dt)
			var rpos: Vector3 = res["pos"]
			pos_xz = Vector2(rpos.x, rpos.z)
			new_y = rpos.y
			move_speed = float(res["speed"])
			vel_xz = Vector2.ZERO
			goal_yaw = float(res["yaw"])
			crab["climb_basis"] = res["basis"]
			crab["use_climb_basis"] = true
			if bool(res["finished"]):
				crab["use_climb_basis"] = false
				forage["crossed_shelf"] = true
				crab["tidal_zone"] = "shallow" if bool(res["arrived_shallow"]) else "deep"
				if int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.RETREAT:
					ForageBrain.clear_goal(forage, "retreat_done")
					state = CrabState.SCUTTLE
					state_t = 2.0
					crab["target_xz"] = _pick_target_xz(world, crab, is_tidal, is_low_tide, drop_x, half_x, half_z)
				elif int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.FORAGE and ForageBrain.advance_segment(forage):
					state = CrabState.FORAGE_MOVE
				else:
					state = CrabState.FORAGE_PAUSE
					state_t = 1.0
					crab["target_xz"] = _pick_target_xz(world, crab, is_tidal, is_low_tide, drop_x, half_x, half_z)
		else:
			state = CrabState.FORAGE_PAUSE
			state_t = 0.8

	elif state == CrabState.FORAGE_MOVE or state == CrabState.TIDE_RETREAT:
		var retreating := (state == CrabState.TIDE_RETREAT)
		if retreating and (not is_tidal or pos.x < drop_x - 0.16):
			crab["tidal_zone"] = "deep"
			ForageBrain.clear_goal(forage, "retreat_done")
			state = CrabState.SCUTTLE
			state_t = 2.0
			crab["target_xz"] = _pick_target_xz(world, crab, is_tidal, is_low_tide, drop_x, half_x, half_z)
		else:
			var seg := ForageBrain.current_segment(forage)
			if retreating and seg.is_empty():
				crab["retreat_retry"] = float(crab.get("retreat_retry", 0.0)) - dt
				if int(crab.get("retreat_rev", -1)) != world.habitat.hardscape_revision or float(crab["retreat_retry"]) <= 0.0:
					crab["retreat_rev"] = world.habitat.hardscape_revision
					crab["retreat_retry"] = 0.65
					var rplan: Dictionary = world.nav_cache.plan_retreat(world, pos, cap)
					if bool(rplan.get("ok", false)):
						ForageBrain.install_route(forage, rplan)
						crab["retreat_fallback"] = PackedVector2Array()
						seg = ForageBrain.current_segment(forage)
					else:
						crab["retreat_fallback"] = rplan.get("fallback_path", PackedVector2Array())
			var seg_kind := String(seg.get("kind", ""))
			if seg_kind == "CLIMB_UP" or seg_kind == "CLIMB_DOWN":
				crab["climb_aligning"] = true
				crab["climb_seg"] = seg
				crab["climb_side"] = 1.0 if cos(yaw) >= 0.0 else -1.0
				state = CrabState.CLIMB_SHELF
			else:
				var pts: PackedVector2Array = seg.get("points", PackedVector2Array()) if seg_kind == "FLOOR" else (crab["retreat_fallback"] as PackedVector2Array)
				var wp_idx: int = int(forage.get("wp_idx", 0)) if seg_kind == "FLOOR" else 0
				while wp_idx < pts.size() - 1 and pos_xz.distance_to(pts[wp_idx]) < 0.065:
					wp_idx += 1
					if seg_kind == "FLOOR":
						forage["wp_idx"] = wp_idx
					else:
						pts.remove_at(0)
						crab["retreat_fallback"] = pts
						wp_idx = 0
				if pts.is_empty() or (wp_idx >= pts.size() - 1 and pos_xz.distance_to(pts[pts.size() - 1]) < 0.05):
					if seg_kind == "FLOOR" and ForageBrain.advance_segment(forage):
						var next_seg := ForageBrain.current_segment(forage)
						var nk := String(next_seg.get("kind", ""))
						if nk == "CLIMB_UP" or nk == "CLIMB_DOWN":
							crab["climb_aligning"] = true
							crab["climb_seg"] = next_seg
							crab["climb_side"] = 1.0 if cos(yaw) >= 0.0 else -1.0
							state = CrabState.CLIMB_SHELF
					else:
						vel_xz = vel_xz.lerp(Vector2.ZERO, minf(1.0, dt * 10.0))
				else:
					var wp: Vector2 = pts[wp_idx]
					var to_wp := wp - pos_xz
					var d := to_wp.length()
					if d > 0.005:
						var dir := to_wp / d
						var avoid := _compute_avoidance(idx, pos_xz, world) * 0.55
						var steer_dir := dir + avoid
						if steer_dir.length_squared() > 0.0001:
							steer_dir = steer_dir.normalized()
						var desired_spd := float(cap.get("retreat_speed", 0.22)) if retreating else float(crab["base_speed"])
						vel_xz = vel_xz.lerp(steer_dir * desired_spd, minf(1.0, dt * 8.0))
						var next: Vector3 = world.hardscape.slide(dt, crab.pos, Vector3(vel_xz.x, 0.0, vel_xz.y) * dt, 0.085, true)
						pos_xz = Vector2(next.x, next.z)
						var active_zone := String(seg.get("zone", world.habitat.zone_of_x(pos.x)))
						pos_xz = _clamp_to_physical_zone(pos_xz, active_zone, is_tidal, drop_x, half_x, half_z)
						var travel := pos_xz - Vector2(pos.x, pos.z)
						move_speed = minf(vel_xz.length(), travel.length() / maxf(dt, 0.00001))
						if move_speed > 0.025:
							var side := Vector2(-vel_xz.y, vel_xz.x).normalized()
							var facing := Vector2(sin(yaw), cos(yaw))
							if side.dot(facing) * float(crab.side_sign) < -0.18:
								crab.side_sign = -float(crab.side_sign)
							side *= float(crab.side_sign)
							goal_yaw = atan2(side.x, side.y)
		new_y = world.habitat.sand_y(pos_xz.x, pos_xz.y)

	elif state == CrabState.EAT_PAUSE:
		vel_xz = vel_xz.lerp(Vector2.ZERO, minf(1.0, dt * 10.0))
		var fpos: Vector3 = crab.get("eat_focus_pos", pos)
		var to_f := Vector2(fpos.x - pos_xz.x, fpos.z - pos_xz.y)
		if to_f.length() > 0.01:
			goal_yaw = atan2(to_f.x, to_f.y)
		if int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.NONE and state_t <= 0.0:
			state = CrabState.FORAGE_PAUSE
			state_t = 1.0
		new_y = world.habitat.sand_y(pos_xz.x, pos_xz.y)

	elif state == CrabState.SCUTTLE:
		var target_xz: Vector2 = crab["target_xz"] as Vector2
		var to_target: Vector2 = target_xz - pos_xz
		var dist: float = to_target.length()

		if dist < 0.06 or state_t <= 0.0:
			var wave_chance: float = float(crab["wave_bias"])
			if is_fiddler and (is_low_tide or on_exposed_beach):
				wave_chance = 0.86
			if not is_tidal:
				crab["tempo"] = _rng.randf_range(0.72,1.13)
			if crab.display_cd > 0: wave_chance = 0.0
			if _rng.randf() < wave_chance:
				crab["display_cd"] = _rng.randf_range(9,21)
				crab["display_yaw"] = yaw + _rng.randf_range(-0.48,0.48)
				state = CrabState.WAVE_DISPLAY
				state_t = _rng.randf_range(2.4, 4.2) if (is_fiddler or species == "pom_pom_crab") else _rng.randf_range(1.6, 2.8)
			else:
				state = CrabState.FORAGE_PAUSE
				state_t = _rng.randf_range(1.1, 2.3)
			vel_xz = vel_xz.lerp(Vector2.ZERO, minf(1.0, dt * 8.0))
		else:
			var dir: Vector2 = to_target / dist
			var avoid: Vector2 = _compute_avoidance(idx, pos_xz, world)
			var steer_dir: Vector2 = dir + avoid
			if steer_dir.length_squared() > 0.0001:
				steer_dir = steer_dir.normalized()

			var burst: float = 0.78 + 0.28 * absf(sin(float(crab["anim_phase"]) * 3.2))
			var desired_spd: float = float(crab["base_speed"]) * burst
			if not is_tidal: desired_spd *= lerpf(0.45,1.0,smoothstep(0.06,0.17,dist))
			if is_fiddler and is_low_tide:
				desired_spd *= 1.15
			vel_xz = vel_xz.lerp(steer_dir * desired_spd, minf(1.0, dt * 6.5))
			var next: Vector3 = world.hardscape.slide(dt,crab.pos,Vector3(vel_xz.x,0,vel_xz.y)*dt,0.085,true)
			pos_xz = Vector2(next.x,next.z)
			pos_xz = _clamp_to_zone(pos_xz, crab, is_tidal, drop_x, half_x, half_z)
			var travel := pos_xz - Vector2(pos.x,pos.z)
			move_speed = minf(vel_xz.length(),travel.length()/maxf(dt,0.00001))
			if move_speed > 0.025:
				# A crab can reverse its sidestep without turning its body around.
				var side := Vector2(-vel_xz.y,vel_xz.x).normalized()
				var facing := Vector2(sin(yaw),cos(yaw))
				if side.dot(facing)*crab.side_sign < -0.18:
					crab.side_sign = -crab.side_sign
				side *= crab.side_sign
				goal_yaw = atan2(side.x,side.y)
	else:
		vel_xz = vel_xz.lerp(Vector2.ZERO, minf(1.0, dt * 9.0))
		if state == CrabState.WAVE_DISPLAY:
			if not crab.has("display_yaw"): crab.display_yaw = yaw
			goal_yaw = crab.display_yaw + sin(crab.anim_phase*0.35+idx)*0.06
		if state_t <= 0.0:
			state = CrabState.SCUTTLE
			state_t = _rng.randf_range(2.0, 4.4)
			crab["target_xz"] = _pick_target_xz(world, crab, is_tidal, is_low_tide, drop_x, half_x, half_z)
			if pos_xz.distance_to(crab.target_xz) < 0.09:
				state = CrabState.FORAGE_PAUSE
				state_t = _rng.randf_range(0.8,1.6)

	yaw = GroundMotion.turn(crab,goal_yaw,1.65,dt)
	var blend := 1.0-exp(-9.0*dt)
	crab.walk_speed = lerpf(crab.get("walk_speed",0.0),move_speed,blend)
	crab.display_weight = lerpf(crab.get("display_weight",0.0),1.0 if state == CrabState.WAVE_DISPLAY else 0.0,blend)
	move_speed = crab.walk_speed
	if not bool(crab.get("use_climb_basis", false)):
		new_y = world.habitat.sand_y(pos_xz.x, pos_xz.y)
	crab["pos"] = Vector3(pos_xz.x, new_y, pos_xz.y)
	crab["vel_xz"] = vel_xz
	crab["yaw"] = yaw
	crab["state"] = state
	crab["state_t"] = state_t

	if move_speed > 0.01:
		crab["leg_phase"] = float(crab["leg_phase"]) + move_speed * dt * 28.0

	_apply_crab_transform(crab, world, move_speed)
	_animate_crab_parts(crab, move_speed, dt)


func _pick_target_xz(
	world: Node3D,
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
				x_min = 0.36
				x_max = minf(1.35, half_x - 0.18)
			else:
				x_min = maxf(0.15, drop_x + 0.22)
				x_max = minf(1.36, half_x - 0.18)

	for _attempt: int in range(8):
		var tx: float = _rng.randf_range(x_min, x_max)
		var tz: float = _rng.randf_range(-z_lim, z_lim)
		var cand: Vector2 = Vector2(tx, tz)
		if not is_tidal:
			var start: Vector3 = crab.pos
			var origin := Vector2(start.x,start.z)
			var reach := float(crab.base_speed) * _rng.randf_range(1.1,3.1)
			cand = origin + (cand-origin).limit_length(reach)
			if cand.distance_to(origin) < 0.09: continue
		if world.habitat.bottom_clear(cand, 0.10):
			return cand
	# A rock placed on top of the crab can cover every short stride.
	# Try successively wider rings before waiting for a clear path.
	var center := Vector2(crab.pos.x,crab.pos.z)
	for reach in [0.22,0.42,0.65]:
		for i in 12:
			var point := _clamp_to_zone(center+Vector2.from_angle(i*TAU/12.0)*float(reach),crab,is_tidal,drop_x,half_x,half_z)
			if center.distance_to(point)>0.12 and world.habitat.bottom_clear(point,0.10): return point
	return _clamp_to_zone(center,crab,is_tidal,drop_x,half_x,half_z)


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


func _clamp_to_physical_zone(
	p: Vector2,
	zone: String,
	is_tidal: bool,
	drop_x: float,
	half_x: float,
	half_z: float
) -> Vector2:
	var z_lim: float = half_z - 0.14
	var x_min: float = -half_x + 0.14
	var x_max: float = half_x - 0.14
	if is_tidal:
		if zone == "deep":
			x_max = drop_x - 0.12
		elif zone == "shallow":
			x_min = drop_x + 0.06
	return Vector2(clampf(p.x, x_min, x_max), clampf(p.y, -z_lim, z_lim))


func _compute_avoidance(self_idx: int, pos_xz: Vector2, world: Node3D) -> Vector2:
	var push: Vector2 = Vector2.ZERO
	for j: int in range(_crabs.size()):
		if j == self_idx:
			continue
		var other_pos: Vector3 = _crabs[j]["pos"] as Vector3
		var diff: Vector2 = pos_xz - Vector2(other_pos.x, other_pos.z)
		var d: float = diff.length()
		if d > 0.001 and d < 0.24:
			push += (diff / d) * ((0.24 - d) / 0.24) * 1.8

	var pos: Vector3 = _crabs[self_idx].pos
	push += world.hardscape.ground_push(pos,0.155)*2.5
	return push


func _apply_crab_transform(crab: Dictionary, world: Node3D, move_speed: float) -> void:
	var root: Node3D = crab["root"] as Node3D
	var pos: Vector3 = crab["pos"] as Vector3
	var yaw: float = float(crab["yaw"])

	root.position = pos
	if bool(crab.get("use_climb_basis", false)):
		root.basis = crab["climb_basis"] as Basis
	else:
		var up_n: Vector3 = world.habitat.sand_normal(pos.x,pos.z,0.045)
		up_n = Vector3.UP.lerp(up_n, 0.72).normalized()

		var fwd_flat: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
		var right_v: Vector3 = up_n.cross(fwd_flat).normalized()
		var fwd_v: Vector3 = right_v.cross(up_n).normalized()
		root.basis = Basis(right_v, up_n, fwd_v)

	var body_pivot: Node3D = crab["body_pivot"] as Node3D
	var sc: float = float(crab["scale"])
	var anim_t: float = float(crab["anim_phase"])
	var leg_ph: float = float(crab["leg_phase"])
	var bob: float = sin(leg_ph * 2.0) * 0.0028 * sc * clampf(move_speed * 5.0, 0.0, 1.0)
	bob += (0.0045 + 0.0032 * sin(anim_t * 6.8)) * sc * float(crab.get("display_weight",0.0))
	body_pivot.position.y = 0.036 * sc + bob
	body_pivot.rotation.z = sin(leg_ph) * 0.045 * clampf(move_speed * 5.0, 0.0, 1.0)


func _animate_crab_parts(crab: Dictionary, move_speed: float, dt := 0.0) -> void:
	var species: String = String(crab["species"])
	var state: int = int(crab["state"])
	var anim_t: float = float(crab["anim_phase"])
	var leg_ph: float = float(crab["leg_phase"])
	var major_side: float = float(crab["major_side"])
	var walk_amp: float = clampf(move_speed / 0.22, 0.0, 1.15)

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

	var major_pivot: Node3D = crab["major_pivot"] as Node3D
	var major_dactyl: Node3D = crab["major_dactyl_pivot"] as Node3D
	var minor_pivot: Node3D = crab["minor_pivot"] as Node3D
	var minor_dactyl: Node3D = crab["minor_dactyl_pivot"] as Node3D
	var old_major := major_pivot.quaternion
	var old_minor := minor_pivot.quaternion
	var old_tip := major_dactyl.rotation.x
	var old_small_tip := minor_dactyl.rotation.x


	if species == "fiddler_crab":
		if state == CrabState.WAVE_DISPLAY:
			var wave: float = 0.5 - 0.5 * cos(anim_t * 5.8)
			var wave_smooth: float = smoothstep(0.0, 1.0, wave)
			major_pivot.rotation.x = lerpf(0.05, -0.96, wave_smooth)
			major_pivot.rotation.y = major_side * lerpf(-0.18, 0.34, wave_smooth)
			major_pivot.rotation.z = major_side * lerpf(0.08, -0.32, wave_smooth)
			major_dactyl.rotation.x = lerpf(-0.04, -0.44, wave_smooth)
			minor_pivot.rotation.x = 0.14 + sin(anim_t * 3.2) * 0.10
			minor_pivot.rotation.y = -major_side * 0.12
			minor_dactyl.rotation.x = -0.08
		elif state == CrabState.FORAGE_PAUSE or state == CrabState.EAT_PAUSE:
			var dab: float = maxf(0.0, sin(anim_t * 6.5))
			major_pivot.rotation.x = -0.06 + sin(anim_t * 1.8) * 0.05
			major_pivot.rotation.y = -major_side * 0.16
			major_pivot.rotation.z = major_side * 0.05
			major_dactyl.rotation.x = -0.04
			minor_pivot.rotation.x = 0.18 + dab * 0.52
			minor_pivot.rotation.y = -major_side * (0.14 + dab * 0.24)
			minor_dactyl.rotation.x = -dab * 0.32
		else:
			major_pivot.rotation.x = -0.18 + sin(leg_ph * 0.5) * 0.07
			major_pivot.rotation.y = -major_side * 0.12
			major_pivot.rotation.z = major_side * 0.04
			major_dactyl.rotation.x = -0.06
			minor_pivot.rotation.x = 0.06 + sin(leg_ph) * 0.08
			minor_pivot.rotation.y = -major_side * 0.08
			minor_dactyl.rotation.x = -0.05
	elif species == "pom_pom_crab":
		# 拳击蟹招牌动作：左右交替高举粉白海葵拳击舞姿！
		if state == CrabState.WAVE_DISPLAY:
			var punch_r: float = 0.5 + 0.5 * sin(anim_t * 6.4)
			var punch_l: float = 0.5 - 0.5 * sin(anim_t * 6.4)
			major_pivot.rotation.x = lerpf(-0.18, -0.82, punch_r)
			minor_pivot.rotation.x = lerpf(-0.18, -0.82, punch_l)
			major_pivot.rotation.y = major_side * lerpf(0.05, 0.34, punch_r)
			minor_pivot.rotation.y = -major_side * lerpf(0.05, 0.34, punch_l)
			major_pivot.rotation.z = -major_side * 0.22 * punch_r
			minor_pivot.rotation.z = major_side * 0.22 * punch_l
			major_dactyl.rotation.x = -0.06
			minor_dactyl.rotation.x = -0.06
		else:
			var sway: float = sin(anim_t * 3.8) * 0.12
			major_pivot.rotation.x = -0.26 + sway
			minor_pivot.rotation.x = -0.26 - sway
			major_pivot.rotation.y = major_side * 0.12
			minor_pivot.rotation.y = -major_side * 0.12
			major_pivot.rotation.z = 0.0
			minor_pivot.rotation.z = 0.0
			major_dactyl.rotation.x = -0.06
			minor_dactyl.rotation.x = -0.06
	else:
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
		elif state == CrabState.FORAGE_PAUSE or state == CrabState.EAT_PAUSE:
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

	# Blend across state boundaries, including an interrupted wave.
	if dt > 0:
		var weight := 1.0-exp(-10.0*dt)
		var arc := maxf(old_major.angle_to(major_pivot.quaternion),old_minor.angle_to(minor_pivot.quaternion))
		weight = minf(weight,4.8*dt/maxf(arc,0.001))
		major_pivot.quaternion = old_major.slerp(major_pivot.quaternion,weight).normalized()
		minor_pivot.quaternion = old_minor.slerp(minor_pivot.quaternion,weight).normalized()
		major_dactyl.rotation.x = lerpf(old_tip,major_dactyl.rotation.x,weight)
		minor_dactyl.rotation.x = lerpf(old_small_tip,minor_dactyl.rotation.x,weight)

	var eye_l: Node3D = crab["eye_left_pivot"] as Node3D
	var eye_r: Node3D = crab["eye_right_pivot"] as Node3D
	var eye_sway: float = sin(anim_t * 2.1) * 0.06
	eye_l.rotation.z = eye_sway
	eye_r.rotation.z = -eye_sway
