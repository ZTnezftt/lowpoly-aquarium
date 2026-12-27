extends Node3D

const Habitat = preload("res://scripts/ai/habitat.gd")
const GroundMotion = preload("res://scripts/ai/ground_motion.gd")
const TidalRoutes = preload("res://scripts/ai/tidal_routes.gd")
const Species = preload("res://scripts/ai/species.gd")
const ForageBrain = preload("res://scripts/ai/forage_brain.gd")

const CritterSurface = preload("res://scripts/critter_surface.gd")

# =============================================================================
# 淡水观赏虾群落 · Freshwater Ornamental Shrimp Colony (Biome Pack 3)
#
# - 9 只高精度三材质程序化观赏虾，涵盖三大经典品系：
#   1. 极火樱花虾 (cherry_shrimp): 浓郁宝石红至樱桃绯红通透甲壳、红宝石步足与半透五叶尾扇
#   2. 水晶红白虾 (crystal_shrimp): 瓷白与朱红锐利分界环纹、红白双色尾扇与瓷白触须
#   3. 蓝金刚虾 (blue_bolt_shrimp): 浓郁钴蓝头胸甲渐变至冰透雪青腹节与蓝边尾扇
# - 解剖级造型：锯齿额剑、眼柄高光复眼、第2腹节鞍状叠覆侧甲、五叶半透尾扇、泳足与双分支触角
# - 支持方形缸与 7 字形潮汐缸，退潮水深不足 0.16m 自动撤回深水区 + 受惊弹尾倒射逃逸
# =============================================================================

enum ShrimpState { GRAZE, CRAWL, TAIL_FLICK, TIDE_RETREAT, FORAGE_MOVE, SWIM_TRANSIT, EAT_PAUSE }

const COLONY_COUNT: int = 9
const FISH_STARTLE_DIST: float = 0.22
const SHALLOW_MIN_DEPTH: float = 0.16
const SHALLOW_EXPLORE_DEPTH: float = 0.23
const SAND_CLEARANCE: float = 0.002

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


var _initialized: bool = false
var _detailed: bool = true
var _edit_mode: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _shader_caustics: Shader = null
var _mat_cherry: ShaderMaterial = null
var _mat_crystal: ShaderMaterial = null
var _mat_blue_bolt: ShaderMaterial = null
var _mat_eye_gloss: StandardMaterial3D = null
var _mat_fin_trans: StandardMaterial3D = null

var _mesh_cache: Dictionary = {}
var _shrimps: Array[Dictionary] = []
var _material_water_y: float = NAN


# =============================================================================
# 公共接口 · Public API
# =============================================================================

func setup(world: Node3D, shader_caustics: Shader, detailed: bool = true, spawn_default: bool = true) -> void:
	_material_water_y = NAN
	_shader_caustics = shader_caustics
	_clear_colony()
	_detailed = detailed
	_edit_mode = false
	_rng.seed = 20260319

	_mat_cherry = _make_shrimp_material(shader_caustics, 0.18, 1.04)
	_mat_crystal = _make_shrimp_material(shader_caustics, 0.22, 1.02)
	_mat_blue_bolt = _make_shrimp_material(shader_caustics, 0.18, 1.04)
	_mat_eye_gloss = _make_eye_material()
	_mat_fin_trans = _make_fin_material(_detailed)
	_sync_material_detail()
	_build_mesh_cache_for_detail(_detailed)

	_sync_material_water_level(world.habitat.water_y)

	if spawn_default:
		spawn_defaults(world)

	_initialized = true
	visible = true


func spawn_defaults(world: Node3D) -> void:
	var varieties: Array[String] = [
		"cherry_shrimp", "crystal_shrimp", "blue_bolt_shrimp",
		"cherry_shrimp", "crystal_shrimp", "blue_bolt_shrimp",
		"cherry_shrimp", "crystal_shrimp", "blue_bolt_shrimp",
	]
	for i: int in range(COLONY_COUNT):
		add_shrimp(varieties[i], world, null)


func clear_all() -> void:
	for s: Dictionary in _shrimps:
		var root: Node3D = s.get("root") as Node3D
		if is_instance_valid(root):
			root.queue_free()
	_shrimps.clear()
	_initialized = true


func set_detailed(value: bool) -> void:
	if _detailed == value and _mesh_cache.has(_cache_key("cherry_shrimp", "body", value)):
		return
	_detailed = value
	_sync_material_detail()
	if not _initialized:
		return
	_build_mesh_cache_for_detail(_detailed)
	for i: int in range(_shrimps.size()):
		var s: Dictionary = _shrimps[i]
		var variety: String = String(s["variety"])
		(s["carapace_mi"] as MeshInstance3D).mesh = _get_cached_mesh(variety, "body", _detailed)
		(s["eyes_mi"] as MeshInstance3D).mesh = _get_cached_mesh(variety, "eyes", _detailed)
		(s["tail_mi"] as MeshInstance3D).mesh = _get_cached_mesh(variety, "tail", _detailed)
		(s["antenna_l_mi"] as MeshInstance3D).mesh = _get_cached_mesh(variety, "ant_l", _detailed)
		(s["antenna_r_mi"] as MeshInstance3D).mesh = _get_cached_mesh(variety, "ant_r", _detailed)
		(s["legs_a_mi"] as MeshInstance3D).mesh = _get_cached_mesh(variety, "legs_a", _detailed)
		(s["legs_b_mi"] as MeshInstance3D).mesh = _get_cached_mesh(variety, "legs_b", _detailed)


func set_edit_mode(on: bool) -> void:
	_edit_mode = on
	visible = not _edit_mode
	if _edit_mode:
		_sync_material_water_level(-10.0)


func count_species(variety_id: String) -> int:
	var n: int = 0
	for s: Dictionary in _shrimps:
		if String(s.get("variety", "")) == variety_id:
			n += 1
	return n


func remove_species(variety_id: String, count: int) -> int:
	if count <= 0:
		return 0
	var removed: int = 0
	for i: int in range(_shrimps.size() - 1, -1, -1):
		if String(_shrimps[i].get("variety", "")) == variety_id:
			var root: Node3D = _shrimps[i].get("root") as Node3D
			if is_instance_valid(root):
				root.queue_free()
			_shrimps.remove_at(i)
			removed += 1
			if removed >= count:
				break
	return removed


func add_shrimp(variety_id: String, world: Node3D, pos: Variant = null) -> bool:
	if variety_id not in ["cherry_shrimp", "crystal_shrimp", "blue_bolt_shrimp"]:
		return false
	if _mat_cherry == null:
		_mat_cherry = _make_shrimp_material(_shader_caustics, 0.18, 1.04)
		_mat_crystal = _make_shrimp_material(_shader_caustics, 0.22, 1.02)
		_mat_blue_bolt = _make_shrimp_material(_shader_caustics, 0.18, 1.04)
		_mat_eye_gloss = _make_eye_material()
		_mat_fin_trans = _make_fin_material(_detailed)
	_build_mesh_cache_for_detail(_detailed)

	var is_tidal: bool = world.habitat.tidal
	var water_y: float = world.habitat.water_y
	var tank_hx: float = world.habitat.half_x
	var tank_hz: float = world.habitat.half_z
	var drop_x: float = Habitat.DROP_X

	var idx: int = _shrimps.size()
	var spawn_pos: Vector3
	if pos is Vector3:
		var pv: Vector3 = pos as Vector3
		var sy0: float = world.habitat.sand_y(pv.x, pv.z)
		spawn_pos = Vector3(pv.x, sy0 + SAND_CLEARANCE, pv.z)
	else:
		var sx: float = _pick_spawn_x(idx, is_tidal, tank_hx, drop_x, water_y, world)
		var sz: float = _rng.randf_range(-tank_hz + 0.18, tank_hz - 0.16)
		var sy: float = world.habitat.sand_y(sx, sz)
		spawn_pos = Vector3(sx, sy + SAND_CLEARANCE, sz)

	var yaw: float = _rng.randf_range(0.0, TAU)
	var body_scale: float = _rng.randf_range(0.90, 1.08)
	var rig: Dictionary = _create_shrimp_rig(variety_id, body_scale, _detailed, false)
	var root: Node3D = rig["root"] as Node3D
	root.name = "%s_%d" % [variety_id, idx]
	add_child(root)

	var shrimp: Dictionary = {
		"variety": variety_id,
		"tidal": is_tidal,
		"root": root,
		"body_pivot": rig["body_pivot"],
		"carapace_mi": rig["carapace_mi"],
		"eyes_mi": rig["eyes_mi"],
		"tail_pivot": rig["tail_pivot"],
		"tail_mi": rig["tail_mi"],
		"antenna_l": rig["antenna_l"],
		"antenna_r": rig["antenna_r"],
		"antenna_l_mi": rig["antenna_l_mi"],
		"antenna_r_mi": rig["antenna_r_mi"],
		"legs_a": rig["legs_a"],
		"legs_b": rig["legs_b"],
		"legs_a_mi": rig["legs_a_mi"],
		"legs_b_mi": rig["legs_b_mi"],
		"scale": body_scale,
		"pos": spawn_pos,
		"vel": Vector3.ZERO,
		"yaw": yaw,
		"target": spawn_pos,
		"state": ShrimpState.GRAZE if (idx % 2 == 0) else ShrimpState.CRAWL,
		"state_t": _rng.randf_range(1.2, 4.2),
		"phase": _rng.randf_range(0.0, TAU),
		"ant_phase_l": _rng.randf_range(0.0, TAU),
		"ant_phase_r": _rng.randf_range(0.0, TAU),
		"crawl_speed": _rng.randf_range(0.045, 0.072),
		"flick_t": 0.0,
		"flick_dur": 0.65,
		"flick_cd": _rng.randf_range(1.5, 4.0),
		"spontaneous_flick_t": _rng.randf_range(26.0, 68.0),
		"startled": false,
		"flick_dir": Vector3.ZERO,
		"flick_lift": 0.14,
		"surface_normal": Vector3.UP,
		"pitch_cur": 0.0,
		"forage": ForageBrain.make_state(idx),
		"transit": {},
		"eat_focus_pos": spawn_pos,
		"retreat_retry": 0.0,
		"retreat_rev": -1,
	}
	shrimp["target"] = _pick_forage_target(world, is_tidal, water_y, tank_hx, tank_hz, drop_x, spawn_pos)
	_apply_shrimp_transform(shrimp, 0.0)
	_shrimps.append(shrimp)
	return true


func build_preview(variety_id: String, detailed: bool = true) -> Node3D:
	if variety_id not in ["cherry_shrimp", "crystal_shrimp", "blue_bolt_shrimp"]:
		variety_id = "cherry_shrimp"
	_build_mesh_cache_for_detail(detailed)
	var rig: Dictionary = _create_shrimp_rig(variety_id, 1.0, detailed, true)
	var root: Node3D = rig["root"] as Node3D
	animate_preview(root, variety_id, 0.4)
	return root


func animate_preview(root: Node3D, _variety_id: String, t: float) -> void:
	if root == null:
		return
	var body_pivot: Node3D = root.get_node_or_null("BodyPivot") as Node3D
	if body_pivot == null:
		return
	var left := body_pivot.get_node("AntennaL") as Node3D
	var right := body_pivot.get_node("AntennaR") as Node3D
	left.rotation = Vector3(0.022 * sin(t), 0.040 * sin(t * 0.86), 0)
	right.rotation = Vector3(0.022 * sin(t * 0.91), -0.040 * sin(t * 0.74), 0)


func step(world: Node3D, dt: float) -> void:
	if not _initialized or _edit_mode or world == null:
		return
	var clamped_dt: float = clampf(dt, 0.001, 0.05)
	var is_tidal: bool = world.habitat.tidal
	var water_y: float = world.habitat.water_y
	var tank_hx: float = world.habitat.half_x
	var tank_hz: float = world.habitat.half_z
	var drop_x: float = Habitat.DROP_X
	var shelf_y: float = Habitat.SHELF_Y

	_sync_material_water_level(water_y)

	var positions := PackedVector3Array()
	if world.get("fishes") != null:
		for fish: Dictionary in world.fishes:
			if fish.has("pos"):
				positions.append(fish["pos"])
	for i: int in range(_shrimps.size()):
		var s: Dictionary = _shrimps[i]
		if s.tidal != is_tidal:
			s.tidal = is_tidal
			s.pos.y = world.habitat.sand_y(s.pos.x,s.pos.z) + SAND_CLEARANCE
			s.vel = Vector3.ZERO
			s.turn_rate = 0.0
			s.state = ShrimpState.GRAZE
			s.state_t = _rng.randf_range(0.6,2.2)
			s.surface_normal = world.habitat.sand_normal(s.pos.x,s.pos.z,0.03,0.45)
			s["transit"] = {}
			ForageBrain.reset_for_tank_switch(s["forage"])
		_step_single_shrimp(
			world, s, i, clamped_dt, is_tidal, water_y,
			tank_hx, tank_hz, drop_x, shelf_y, positions
		)


func clear_foraging() -> void:
	for s: Dictionary in _shrimps:
		ForageBrain.reset_for_tank_switch(s["forage"])
		s["transit"] = {}
		if int(s["state"]) in [ShrimpState.FORAGE_MOVE, ShrimpState.SWIM_TRANSIT, ShrimpState.EAT_PAUSE]:
			s["state"] = ShrimpState.GRAZE
			s["vel"] = Vector3.ZERO


# =============================================================================
# 单个观赏虾状态机与运动学
# =============================================================================

func _step_single_shrimp(
	world: Node3D,
	s: Dictionary,
	idx: int,
	dt: float,
	is_tidal: bool,
	water_y: float,
	tank_hx: float,
	tank_hz: float,
	drop_x: float,
	shelf_y: float,
	positions: PackedVector3Array
) -> void:
	var pos: Vector3 = s["pos"]
	var vel: Vector3 = s["vel"]
	var yaw: float = float(s["yaw"])
	var state: int = int(s["state"])
	var state_t: float = float(s["state_t"]) - dt
	var flick_cd: float = maxf(0.0, float(s["flick_cd"]) - dt)
	var spont_t: float = float(s["spontaneous_flick_t"]) - dt

	s["flick_cd"] = flick_cd
	s["spontaneous_flick_t"] = spont_t
	s["phase"] = float(s["phase"]) + dt * (11.0 if state in [ShrimpState.CRAWL, ShrimpState.TIDE_RETREAT, ShrimpState.FORAGE_MOVE, ShrimpState.SWIM_TRANSIT] else 4.2)
	s["ant_phase_l"] = float(s["ant_phase_l"]) + dt * (5.8 if state in [ShrimpState.GRAZE, ShrimpState.EAT_PAUSE] else 3.4)
	s["ant_phase_r"] = float(s["ant_phase_r"]) + dt * (6.7 if state in [ShrimpState.GRAZE, ShrimpState.EAT_PAUSE] else 3.9)

	var local_sand_y: float = world.habitat.sand_y(pos.x, pos.z)
	var local_depth: float = water_y - local_sand_y
	var cap: Dictionary = Species.get_critter_profile(String(s["variety"]))
	var forage: Dictionary = s["forage"]
	ForageBrain.tick(forage,dt)
	var transit: Dictionary = s["transit"]

	var on_shallow: bool = is_tidal and pos.x > drop_x - 0.08 and pos.y > shelf_y-0.05
	var ebbing: bool = world.habitat.ebbing
	var mid_up_transit: bool = (state == ShrimpState.SWIM_TRANSIT and String(transit.get("kind", "")) == "SWIM_UP" and String(transit.get("phase", "")) != "ABORT_DESCEND")
	var safety_res: Dictionary = ForageBrain.check_safety(world.habitat, pos, cap, mid_up_transit, false)
	var shallow_danger := (on_shallow and (local_depth < SHALLOW_MIN_DEPTH or ebbing)) or (mid_up_transit and bool(safety_res.get("danger", false)))
	if shallow_danger:
		if int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.FORAGE:
			ForageBrain.clear_goal(forage, String(safety_res.get("reason", "retreat_ebb" if ebbing else "retreat_depth")))
		if state == ShrimpState.SWIM_TRANSIT and pos.x < drop_x - 0.04:
			transit["phase"] = "ABORT_DESCEND"
			forage["retreat_count"] = int(forage.get("retreat_count", 0)) + 1
		elif state != ShrimpState.TIDE_RETREAT:
			state = ShrimpState.TIDE_RETREAT
			transit.clear()
			forage["retreat_count"] = int(forage.get("retreat_count", 0)) + 1
			forage["reason"] = String(safety_res.get("reason", "retreat_ebb" if ebbing else "retreat_depth"))
			var retreat_x: float = _rng.randf_range(-tank_hx + 0.25, drop_x - 0.30)
			var retreat_z: float = clampf(pos.z + _rng.randf_range(-0.22, 0.22), -tank_hz + 0.16, tank_hz - 0.16)
			var retreat_y: float = world.habitat.sand_y(retreat_x, retreat_z) + SAND_CLEARANCE
			s["target"] = Vector3(retreat_x, retreat_y, retreat_z)
			s.escape_path = TidalRoutes.escape_path(world,pos)
			s["retreat_retry"] = 0.6
			s["retreat_rev"] = world.habitat.hardscape_revision
			state_t = 6.0

	# Tier 2 & 3: Autonomous benthic foraging (zero-overhead fast path when no benthic food exists).
	var has_food_work: bool = (world.food_registry != null and not world.food_registry.is_empty()) or int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.FORAGE or state in [ShrimpState.FORAGE_MOVE, ShrimpState.SWIM_TRANSIT, ShrimpState.EAT_PAUSE]
	if not shallow_danger and has_food_work and state != ShrimpState.TAIL_FLICK and state != ShrimpState.TIDE_RETREAT:
		var busy_transit := (state == ShrimpState.SWIM_TRANSIT)
		var decision := ForageBrain.evaluate_forage(world, forage, pos, cap, busy_transit)
		var act: String = String(decision.get("action", "IDLE"))
		if act == "ABORT_SETTLE":
			if busy_transit:
				if pos.x < drop_x - 0.04:
					transit["phase"] = "ABORT_DESCEND"
				else:
					transit["phase"] = "DESCEND"
		elif act == "ATE":
			state = ShrimpState.EAT_PAUSE
			state_t = 0.75
			s["eat_focus_pos"] = decision.get("food_pos", pos)
		elif act == "EAT_WAIT":
			state = ShrimpState.EAT_PAUSE
			s["eat_focus_pos"] = decision.get("food_pos", pos)
		elif act == "FOLLOW_ROUTE":
			if state != ShrimpState.SWIM_TRANSIT:
				state = ShrimpState.FORAGE_MOVE
		elif act == "IDLE":
			if state in [ShrimpState.FORAGE_MOVE, ShrimpState.EAT_PAUSE]:
				state = ShrimpState.GRAZE
				state_t = 1.2
				vel *= 0.3

	# A fish lingering nearby is one encounter, not a new surprise every cooldown.
	if s.startled and flick_cd <= 0.0:
		if _find_nearby_fish_threat(pos,positions,FISH_STARTLE_DIST * 1.35).is_zero_approx():
			s.startled = false
	if state != ShrimpState.TAIL_FLICK and state != ShrimpState.TIDE_RETREAT and state != ShrimpState.SWIM_TRANSIT and flick_cd <= 0.0:
		var threat_dir: Vector3 = _find_nearby_fish_threat(pos, positions)
		var should_flick: bool = threat_dir.length_squared() > 0.0001 and not s.startled
		if not should_flick and spont_t <= 0.0 and state not in [ShrimpState.FORAGE_MOVE, ShrimpState.EAT_PAUSE]:
			should_flick = true
		if should_flick:
			s.startled = not threat_dir.is_zero_approx()
			s["spontaneous_flick_t"] = _rng.randf_range(14.0,28.0) if is_tidal else _rng.randf_range(35.0,85.0)
			state = ShrimpState.TAIL_FLICK
			s["flick_t"] = 0.0
			s["flick_dur"] = _rng.randf_range(0.58, 0.78)
			s["flick_cd"] = _rng.randf_range(2.6, 4.8)
			var fwd: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
			var back_dir: Vector3 = -fwd
			if threat_dir.length_squared() > 0.0001:
				back_dir = (back_dir * 0.65 + threat_dir * 0.55).normalized()
			else:
				var jitter_a: float = _rng.randf_range(-0.38, 0.38)
				back_dir = back_dir.rotated(Vector3.UP, jitter_a).normalized()
			if is_tidal and pos.x > drop_x - 0.15 and back_dir.x > 0.1 and local_depth < 0.22:
				back_dir.x = -absf(back_dir.x) - 0.35
				back_dir = back_dir.normalized()
			s["flick_dir"] = back_dir
			s["flick_lift"] = _rng.randf_range(0.11, 0.17)
			vel = back_dir * _rng.randf_range(0.46, 0.64) + Vector3(0.0, _rng.randf_range(0.28, 0.42), 0.0)

	if state == ShrimpState.TAIL_FLICK:
		var ft: float = float(s["flick_t"]) + dt
		var fdur: float = float(s["flick_dur"])
		s["flick_t"] = ft

		if ft < 0.18:
			var fdir: Vector3 = s["flick_dir"]
			vel.x = lerpf(vel.x, fdir.x * 0.42, dt * 4.0)
			vel.z = lerpf(vel.z, fdir.z * 0.42, dt * 4.0)
			vel.y += 0.35 * dt
		else:
			vel.x *= exp(-4.8 * dt)
			vel.z *= exp(-4.8 * dt)
			vel.y = lerpf(vel.y, -0.26, dt * 4.2)

		if ft > fdur:
			vel.y = move_toward(vel.y, -0.24, 0.9 * dt)
		var old_pos := pos
		pos += vel * dt
		if is_tidal and pos.x > drop_x - 0.05 and old_pos.x <= drop_x - 0.05 and pos.y < shelf_y + 0.04:
			pos.x = drop_x - 0.05
			vel.x = 0.0
		var floor_y: float = world.habitat.sand_y(pos.x, pos.z) + SAND_CLEARANCE
		if is_tidal and pos.x > drop_x - 0.05:
			floor_y = maxf(floor_y, shelf_y + 0.04)

		var max_y: float = maxf(floor_y + 0.02, water_y - 0.05)
		if pos.y > max_y:
			pos.y = max_y
			vel.y = minf(vel.y, -0.05)

		if floor_y > old_pos.y + 0.52 * dt and pos.y < floor_y:
			pos.x = old_pos.x
			pos.z = old_pos.z
			vel.x = 0.0
			vel.z = 0.0
			floor_y = local_sand_y + SAND_CLEARANCE
		if pos.y <= floor_y and vel.y <= 0.0:
			pos.y = floor_y
			vel = Vector3.ZERO
			state = ShrimpState.GRAZE
			state_t = _rng.randf_range(1.4, 3.2)
			s["target"] = _pick_forage_target(world, is_tidal, water_y, tank_hx, tank_hz, drop_x, pos)

	elif state == ShrimpState.TIDE_RETREAT:
		var tgt: Vector3 = s["target"]
		var path: PackedVector2Array = s.get("escape_path",PackedVector2Array())
		var here := Vector2(pos.x,pos.z)
		if on_shallow and path.is_empty():
			s["retreat_retry"] = float(s.get("retreat_retry", 0.0)) - dt
			if int(s.get("retreat_rev", -1)) != world.habitat.hardscape_revision or float(s["retreat_retry"]) <= 0.0:
				s["retreat_rev"] = world.habitat.hardscape_revision
				s["retreat_retry"] = 0.65
				path = TidalRoutes.escape_path(world, pos)
				if path.is_empty():
					var rplan: Dictionary = world.nav_cache.plan_retreat(world, pos, cap)
					var fb: PackedVector2Array = rplan.get("fallback_path", PackedVector2Array())
					if not fb.is_empty():
						path = fb
				s.escape_path = path
		while not path.is_empty() and here.distance_to(path[0]) < 0.052:
			path.remove_at(0)
			s.escape_path = path
		var retreat_blocked := on_shallow and path.is_empty() and pos.x > drop_x + 0.06
		if not path.is_empty():
			tgt = Vector3(path[0].x,pos.y,path[0].y)
		var to_tgt_xz: Vector3 = Vector3(tgt.x - pos.x, 0.0, tgt.z - pos.z)
		var dist_xz: float = to_tgt_xz.length()
		var retreat_spd: float = 0.42 if on_shallow else 0.11
		if retreat_blocked:
			vel *= exp(-10.0 * dt)
		elif dist_xz > 0.02:
			var dir_xz: Vector3 = to_tgt_xz / dist_xz
			var desired_yaw: float = atan2(dir_xz.x, dir_xz.z)
			yaw = GroundMotion.turn(s,desired_yaw,3.2,dt)
			var follow := 1.0-exp(-16.0*dt)
			vel.x = lerpf(vel.x, dir_xz.x * retreat_spd, follow)
			vel.z = lerpf(vel.z, dir_xz.z * retreat_spd, follow)
		pos.x += vel.x * dt
		pos.z += vel.z * dt

		var target_y: float = world.habitat.sand_y(pos.x, pos.z) + SAND_CLEARANCE
		if is_tidal and pos.x > drop_x - 0.05:
			target_y = maxf(target_y, shelf_y + 0.04)
		var desired_y: float = target_y
		if pos.y > desired_y + 0.015:
			pos.y = maxf(desired_y, pos.y - 0.28 * dt)
		else:
			pos.y = lerpf(pos.y, desired_y, clampf(dt * 12.0, 0.0, 1.0))

		if pos.x < drop_x - 0.22 and absf(pos.y - target_y) < 0.02:
			state = ShrimpState.GRAZE
			state_t = _rng.randf_range(1.6, 3.6)
			vel = Vector3.ZERO
			s["target"] = _pick_forage_target(world, is_tidal, water_y, tank_hx, tank_hz, drop_x, pos)

	elif state == ShrimpState.SWIM_TRANSIT:
		var t_kind: String = String(transit.get("kind", "SWIM_UP"))
		var t_phase: String = String(transit.get("phase", "ASCEND"))
		var gz: float = float(transit.get("z", pos.z))
		var land_x: float = float(transit.get("land_x", drop_x + 0.16))
		var launch_x: float = float(transit.get("launch_x", drop_x - 0.18))
		var crest_y: float = minf(water_y - 0.045, float(transit.get("crest_y", shelf_y + 0.12)))
		var transit_spd: float = float(cap.get("transit_speed", 0.28))

		if t_phase == "ABORT_DESCEND":
			var safe_x := minf(pos.x, drop_x - 0.12)
			var deep_y: float = world.habitat.deep_sand_y(safe_x, pos.z) + SAND_CLEARANCE
			var goal_p := Vector3(safe_x, deep_y, pos.z)
			var to_g := goal_p - pos
			var d := to_g.length()
			if d < 0.018:
				pos = goal_p
				vel = Vector3.ZERO
				transit.clear()
				state = ShrimpState.GRAZE
				state_t = 1.0
			else:
				var desired_v := (to_g / d) * transit_spd
				vel = vel.lerp(desired_v, 1.0 - exp(-10.0 * dt))
				pos += vel * dt
		elif t_kind == "SWIM_UP":
			if t_phase == "ASCEND":
				var asc_goal := Vector3(minf(launch_x + 0.06, drop_x - 0.10), crest_y, gz)
				var to_a := asc_goal - pos
				var d := to_a.length()
				var desired_yaw := atan2(1.0, (gz - pos.z) * 0.5)
				yaw = GroundMotion.turn(s, desired_yaw, 2.4, dt)
				if pos.y >= crest_y - 0.02 and absf(pos.z - gz) < 0.06:
					transit["phase"] = "CROSS"
				else:
					var desired_v := (to_a / maxf(d, 0.001)) * transit_spd
					vel = vel.lerp(desired_v, 1.0 - exp(-10.0 * dt))
					pos += vel * dt
					pos.x = minf(pos.x, drop_x - 0.08)
			elif t_phase == "CROSS":
				var cross_y := maxf(crest_y, world.habitat.shallow_sand_y(maxf(drop_x, pos.x), gz) + 0.06)
				cross_y = minf(cross_y, water_y - 0.04)
				var cross_goal := Vector3(land_x, cross_y, gz)
				var to_c := cross_goal - pos
				var d := to_c.length()
				var desired_yaw := atan2(to_c.x, to_c.z) if Vector2(to_c.x, to_c.z).length() > 0.01 else yaw
				yaw = GroundMotion.turn(s, desired_yaw, 2.4, dt)
				if pos.x >= land_x - 0.03:
					transit["phase"] = "DESCEND"
				else:
					var desired_v := (to_c / maxf(d, 0.001)) * transit_spd
					vel = vel.lerp(desired_v, 1.0 - exp(-12.0 * dt))
					pos += vel * dt
			else: # DESCEND onto shallow sand
				var land_y: float = world.habitat.shallow_sand_y(pos.x, gz) + SAND_CLEARANCE
				var desc_goal := Vector3(maxf(pos.x, land_x), land_y, gz)
				var to_d := desc_goal - pos
				var d := to_d.length()
				if d < 0.018 or pos.y <= land_y + 0.012:
					pos = Vector3(pos.x, land_y, pos.z)
					vel = Vector3.ZERO
					transit.clear()
					forage["crossed_shelf"] = true
					if int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.FORAGE and ForageBrain.advance_segment(forage):
						state = ShrimpState.FORAGE_MOVE
					else:
						state = ShrimpState.GRAZE
						state_t = 1.0
				else:
					var desired_v := (to_d / d) * (transit_spd * 0.85)
					vel = vel.lerp(desired_v, 1.0 - exp(-10.0 * dt))
					pos += vel * dt
		else: # SWIM_DOWN (shallow -> deep)
			if t_phase == "CROSS":
				var cross_y := maxf(world.habitat.shallow_sand_y(drop_x + 0.04, gz) + 0.06, shelf_y + 0.10)
				cross_y = minf(cross_y, water_y - 0.04)
				var cross_goal := Vector3(land_x, cross_y, gz)
				var to_c := cross_goal - pos
				var d := to_c.length()
				var desired_yaw := atan2(to_c.x, to_c.z) if Vector2(to_c.x, to_c.z).length() > 0.01 else yaw
				yaw = GroundMotion.turn(s, desired_yaw, 2.4, dt)
				if pos.x <= drop_x - 0.12:
					transit["phase"] = "DESCEND"
				else:
					var desired_v := (to_c / maxf(d, 0.001)) * transit_spd
					vel = vel.lerp(desired_v, 1.0 - exp(-12.0 * dt))
					pos += vel * dt
			else: # DESCEND onto deep sand
				var deep_y: float = world.habitat.deep_sand_y(pos.x, gz) + SAND_CLEARANCE
				var desc_goal := Vector3(minf(pos.x, land_x), deep_y, gz)
				var to_d := desc_goal - pos
				var d := to_d.length()
				if d < 0.02 or pos.y <= deep_y + 0.015:
					pos = Vector3(pos.x, deep_y, pos.z)
					vel = Vector3.ZERO
					transit.clear()
					forage["crossed_shelf"] = true
					if int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.FORAGE and ForageBrain.advance_segment(forage):
						state = ShrimpState.FORAGE_MOVE
					else:
						state = ShrimpState.GRAZE
						state_t = 1.0
				else:
					var desired_v := (to_d / d) * transit_spd
					vel = vel.lerp(desired_v, 1.0 - exp(-10.0 * dt))
					pos += vel * dt

	elif state == ShrimpState.EAT_PAUSE:
		vel *= exp(-10.0 * dt)
		pos.x += vel.x * dt
		pos.z += vel.z * dt
		var floor_y: float = world.habitat.sand_y(pos.x, pos.z) + SAND_CLEARANCE
		pos.y = lerpf(pos.y, floor_y, clampf(dt * 10.0, 0.0, 1.0))
		var fpos: Vector3 = s.get("eat_focus_pos", pos)
		var to_f := Vector2(fpos.x - pos.x, fpos.z - pos.z)
		if to_f.length() > 0.01:
			yaw = GroundMotion.turn(s, atan2(to_f.x, to_f.y), 2.0, dt)
		if int(forage.get("goal_kind", 0)) == ForageBrain.GoalKind.NONE and state_t <= 0.0:
			state = ShrimpState.GRAZE
			state_t = 1.4

	elif state == ShrimpState.FORAGE_MOVE:
		var seg := ForageBrain.current_segment(forage)
		var seg_kind := String(seg.get("kind", ""))
		if seg_kind == "SWIM_UP" or seg_kind == "SWIM_DOWN":
			transit.clear()
			transit["kind"] = seg_kind
			transit["phase"] = "ASCEND" if seg_kind == "SWIM_UP" else "CROSS"
			transit["z"] = float(seg["z"])
			transit["launch_x"] = float(seg["launch_x"])
			transit["land_x"] = float(seg["land_x"])
			transit["crest_y"] = float(seg["crest_y"])
			state = ShrimpState.SWIM_TRANSIT
		elif seg_kind == "FLOOR":
			var pts: PackedVector2Array = seg.get("points", PackedVector2Array())
			var wp_idx: int = int(forage.get("wp_idx", 0))
			var here := Vector2(pos.x, pos.z)
			while wp_idx < pts.size() - 1 and here.distance_to(pts[wp_idx]) < 0.055:
				wp_idx += 1
				forage["wp_idx"] = wp_idx
			if pts.is_empty() or (wp_idx >= pts.size() - 1 and here.distance_to(pts[pts.size() - 1]) < 0.045):
				if ForageBrain.advance_segment(forage):
					var next_seg := ForageBrain.current_segment(forage)
					var nk := String(next_seg.get("kind", ""))
					if nk == "SWIM_UP" or nk == "SWIM_DOWN":
						transit.clear()
						transit["kind"] = nk
						transit["phase"] = "ASCEND" if nk == "SWIM_UP" else "CROSS"
						transit["z"] = float(next_seg["z"])
						transit["launch_x"] = float(next_seg["launch_x"])
						transit["land_x"] = float(next_seg["land_x"])
						transit["crest_y"] = float(next_seg["crest_y"])
						state = ShrimpState.SWIM_TRANSIT
				else:
					vel *= exp(-8.0 * dt)
			else:
				var wp: Vector2 = pts[wp_idx]
				var to_wp := Vector3(wp.x - pos.x, 0.0, wp.y - pos.z)
				var dist := to_wp.length()
				if dist > 0.005:
					var dir := to_wp / dist
					var sep: Vector3 = _compute_separation(pos, idx) * 0.45 + world.hardscape.push(pos, 0.095, true) * 16.0
					var steer_xz: Vector3 = dir + sep
					steer_xz.y = 0.0
					if steer_xz.length_squared() > 0.0001:
						steer_xz = steer_xz.normalized()
					var desired_yaw := atan2(steer_xz.x, steer_xz.z)
					yaw = GroundMotion.turn(s, desired_yaw, 2.3, dt)
					var spd := maxf(float(s["crawl_speed"]) * 1.65, 0.11)
					var fwd_xz := Vector3(sin(yaw), 0.0, cos(yaw))
					vel.x = lerpf(vel.x, fwd_xz.x * spd, clampf(dt * 8.0, 0.0, 1.0))
					vel.z = lerpf(vel.z, fwd_xz.z * spd, clampf(dt * 8.0, 0.0, 1.0))
					pos.x += vel.x * dt
					pos.z += vel.z * dt
					var next_sand_y: float = world.habitat.sand_y(pos.x, pos.z) + SAND_CLEARANCE
					if is_tidal and pos.x > drop_x - 0.05:
						next_sand_y = maxf(next_sand_y, shelf_y + 0.04)
					pos.y = lerpf(pos.y, next_sand_y, clampf(dt * 12.0, 0.0, 1.0))
		else:
			state = ShrimpState.GRAZE
			state_t = 1.0

	elif state == ShrimpState.GRAZE:
		vel *= exp(-8.0 * dt)
		pos.x += vel.x * dt
		pos.z += vel.z * dt
		var floor_y: float = world.habitat.sand_y(pos.x, pos.z) + SAND_CLEARANCE
		pos.y = lerpf(pos.y, floor_y, clampf(dt * 10.0, 0.0, 1.0))
		yaw = GroundMotion.turn(s,yaw + sin(s.phase*0.45+idx)*0.04,0.18,dt)
		if state_t <= 0.0:
			state = ShrimpState.CRAWL
			state_t = _rng.randf_range(3.0, 7.5)
			s["target"] = _pick_forage_target(world, is_tidal, water_y, tank_hx, tank_hz, drop_x, pos)

	else:
		var tgt: Vector3 = s["target"]
		if is_tidal and tgt.x > drop_x - 0.08:
			var tgt_depth: float = water_y - world.habitat.sand_y(tgt.x, tgt.z)
			if tgt_depth < SHALLOW_MIN_DEPTH + 0.03:
				tgt = _pick_forage_target(world, is_tidal, water_y, tank_hx, tank_hz, drop_x, pos)
				s["target"] = tgt

		var to_tgt: Vector3 = Vector3(tgt.x - pos.x, 0.0, tgt.z - pos.z)
		var dist: float = to_tgt.length()
		if dist < 0.045 or state_t <= 0.0:
			state = ShrimpState.GRAZE
			state_t = _rng.randf_range(1.8, 4.8)
			vel *= 0.3
		else:
			var dir: Vector3 = to_tgt / dist
			var sep: Vector3 = _compute_separation(pos, idx) + world.hardscape.push(pos,0.11,true)*22.0
			var steer_xz: Vector3 = (dir + sep * 0.85)
			steer_xz.y = 0.0
			if steer_xz.length_squared() > 0.0001:
				steer_xz = steer_xz.normalized()
			var desired_yaw: float = atan2(steer_xz.x, steer_xz.z)
			if steer_xz.length_squared() < 0.001: desired_yaw = yaw
			yaw = GroundMotion.turn(s,desired_yaw,1.9,dt)

			var spd: float = float(s["crawl_speed"])
			var forward_xz: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
			vel.x = lerpf(vel.x, forward_xz.x * spd, clampf(dt * 5.0, 0.0, 1.0))
			vel.z = lerpf(vel.z, forward_xz.z * spd, clampf(dt * 5.0, 0.0, 1.0))
			pos.x += vel.x * dt
			pos.z += vel.z * dt

			var next_sand_y: float = world.habitat.sand_y(pos.x, pos.z) + SAND_CLEARANCE
			if is_tidal and pos.x > drop_x - 0.05:
				next_sand_y = maxf(next_sand_y, shelf_y + 0.04)
			var dy: float = next_sand_y - pos.y
			if absf(dy) > 0.04:
				pos.y += clampf(dy, -0.22 * dt, 0.26 * dt)
			else:
				pos.y = lerpf(pos.y, next_sand_y, clampf(dt * 12.0, 0.0, 1.0))

	pos = world.hardscape.slide(dt,s.pos,pos-s.pos,0.05,state != ShrimpState.TAIL_FLICK and state != ShrimpState.SWIM_TRANSIT)
	if state == ShrimpState.TAIL_FLICK:
		s.turn_rate = 0.0
	var margin_x: float = 0.12
	var margin_z: float = 0.12
	pos.x = clampf(pos.x, -tank_hx + margin_x, tank_hx - margin_x)
	pos.z = clampf(pos.z, -tank_hz + margin_z, tank_hz - margin_z)

	if is_tidal:
		var post_sand_y: float = world.habitat.sand_y(pos.x, pos.z)
		if pos.x > drop_x - 0.05 and pos.y < shelf_y + 0.04:
			if pos.y < shelf_y - 0.08:
				pos.x = minf(pos.x, drop_x - 0.06)
				vel.x = minf(vel.x, 0.0)
			else:
				pos.y = maxf(pos.y, post_sand_y + SAND_CLEARANCE)
		# A falling waterline must never push a shrimp through the shelf.
		if pos.x >= drop_x:
			pos.y = maxf(pos.y,post_sand_y + SAND_CLEARANCE)
		pos.y = minf(pos.y,maxf(post_sand_y+SAND_CLEARANCE,water_y-0.03))
	else:
		var rect_sand_y: float = world.habitat.sand_y(pos.x, pos.z) + SAND_CLEARANCE
		if state != ShrimpState.TAIL_FLICK and state != ShrimpState.SWIM_TRANSIT:
			pos.y = maxf(pos.y, rect_sand_y)
		pos.y = minf(pos.y, water_y - 0.04)

	var target_normal: Vector3 = Vector3.UP
	if state != ShrimpState.TAIL_FLICK and state != ShrimpState.SWIM_TRANSIT:
		target_normal = world.habitat.sand_normal(pos.x,pos.z,0.03,0.45)
	var cur_normal: Vector3 = s["surface_normal"]
	cur_normal = cur_normal.lerp(target_normal, clampf(dt * 6.0, 0.0, 1.0)).normalized()

	s["pos"] = pos
	s["vel"] = vel
	s["yaw"] = yaw
	s["state"] = state
	s["state_t"] = state_t
	s["surface_normal"] = cur_normal

	_apply_shrimp_transform(s, dt)


func _apply_shrimp_transform(s: Dictionary, dt: float) -> void:
	var root: Node3D = s["root"]
	var body_pivot: Node3D = s["body_pivot"]
	var tail_pivot: Node3D = s["tail_pivot"]
	var ant_l: Node3D = s["antenna_l"]
	var ant_r: Node3D = s["antenna_r"]
	var legs_a: Node3D = s["legs_a"]
	var legs_b: Node3D = s["legs_b"]

	var pos: Vector3 = s["pos"]
	var yaw: float = float(s["yaw"])
	var state: int = int(s["state"])
	var phase: float = float(s["phase"])
	var ant_pl: float = float(s["ant_phase_l"])
	var ant_pr: float = float(s["ant_phase_r"])
	var up_n: Vector3 = s["surface_normal"]

	var fwd_flat: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
	var right: Vector3 = up_n.cross(fwd_flat)
	if right.length_squared() < 0.0001:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	var fwd: Vector3 = right.cross(up_n).normalized()
	var basis_oriented: Basis = Basis(right, up_n, fwd)
	var sc: float = float(s["scale"])
	root.position = pos
	root.basis = basis_oriented.scaled(Vector3(sc, sc, sc))

	var target_pitch: float = 0.0
	var body_bob_y: float = 0.0
	var tail_pitch: float = 0.0
	var leg_amp: float = 0.0
	var ant_amp: float = 0.14

	if state == ShrimpState.GRAZE or state == ShrimpState.EAT_PAUSE:
		target_pitch = 0.14 + 0.08 * sin(phase * 1.9)
		body_bob_y = 0.0010 * sin(phase * 1.9)
		tail_pitch = 0.04 * sin(phase * 0.9)
		leg_amp = 0.18
		ant_amp = 0.24
	elif state == ShrimpState.CRAWL or state == ShrimpState.TIDE_RETREAT or state == ShrimpState.FORAGE_MOVE:
		target_pitch = -0.02 + 0.03 * sin(phase * 2.0)
		body_bob_y = 0.0012 * absf(sin(phase))
		tail_pitch = 0.07 * sin(phase * 1.5)
		leg_amp = 0.34 if state == ShrimpState.CRAWL else 0.48
		ant_amp = 0.16
	elif state == ShrimpState.SWIM_TRANSIT:
		var t_ph: String = String(s.get("transit", {}).get("phase", "CROSS"))
		target_pitch = -0.28 if t_ph == "ASCEND" else (0.20 if t_ph in ["DESCEND", "ABORT_DESCEND"] else -0.03)
		body_bob_y = 0.001 * sin(phase * 1.6)
		tail_pitch = 0.09 * sin(phase * 2.0)
		leg_amp = 0.56
		ant_amp = 0.12
	else:
		var ft: float = float(s["flick_t"])
		var snap: float = exp(-ft * 9.5)
		target_pitch = -0.42 * snap + 0.16 * (1.0 - snap)
		body_bob_y = 0.0
		tail_pitch = -0.95 * snap + 0.12 * sin(ft * 26.0) * snap
		leg_amp = 0.12
		ant_amp = 0.08

	var cur_pitch: float = float(s["pitch_cur"])
	cur_pitch = lerpf(cur_pitch, target_pitch, clampf(dt * 14.0, 0.0, 1.0) if dt > 0.0 else 1.0)
	s["pitch_cur"] = cur_pitch

	body_pivot.position = Vector3(0.0, body_bob_y, 0.0)
	body_pivot.rotation = Vector3(cur_pitch, 0.0, 0.0)
	tail_pivot.rotation.x = lerp_angle(tail_pivot.rotation.x, tail_pitch, 1.0 - exp(-36.0 * dt)) if dt > 0.0 else tail_pitch

	ant_l.rotation = Vector3(
		sin(ant_pl * 1.7) * ant_amp * 0.65,
		sin(ant_pl * 1.1) * ant_amp,
		cos(ant_pl * 1.3) * ant_amp * 0.45
	)
	ant_r.rotation = Vector3(
		sin(ant_pr * 1.5 + 0.8) * ant_amp * 0.65,
		-sin(ant_pr * 1.2 + 0.5) * ant_amp,
		-cos(ant_pr * 1.4 + 0.3) * ant_amp * 0.45
	)

	var leg_wave: float = sin(phase * 2.2) * leg_amp * 0.18
	legs_a.rotation = Vector3(leg_wave, 0.0, 0.0)
	legs_b.rotation = Vector3(-leg_wave, 0.0, 0.0)


# =============================================================================
# 环境感知与目标选择
# =============================================================================

func _find_nearby_fish_threat(pos: Vector3, positions: PackedVector3Array, radius := FISH_STARTLE_DIST) -> Vector3:
	var closest_d: float = radius
	var flee_dir: Vector3 = Vector3.ZERO
	for fpos: Vector3 in positions:
		var d: float = pos.distance_to(fpos)
		if d < closest_d and d > 0.0001:
			closest_d = d
			var away: Vector3 = pos - fpos
			away.y = 0.0
			if away.length_squared() > 0.0001:
				flee_dir = away.normalized()
	return flee_dir


func _compute_separation(pos: Vector3, self_idx: int) -> Vector3:
	var force: Vector3 = Vector3.ZERO
	for i: int in range(_shrimps.size()):
		if i == self_idx:
			continue
		var other_pos: Vector3 = _shrimps[i]["pos"]
		var diff: Vector3 = pos - other_pos
		diff.y = 0.0
		var d: float = diff.length()
		if d > 0.0001 and d < 0.13:
			force += (diff / d) * ((0.13 - d) / 0.13) * 1.6

	return force


func _pick_spawn_x(idx: int, is_tidal: bool, tank_hx: float, drop_x: float, water_y: float, world: Node3D) -> float:
	if is_tidal:
		var shallow_mid_depth: float = water_y - world.habitat.sand_y(0.45, 0.0)
		if shallow_mid_depth >= SHALLOW_EXPLORE_DEPTH and idx >= COLONY_COUNT - 2:
			return _rng.randf_range(drop_x + 0.18, tank_hx - 0.25)
		return _rng.randf_range(-tank_hx + 0.22, drop_x - 0.22)
	return _rng.randf_range(-tank_hx + 0.25, tank_hx - 0.25)


func _pick_forage_target(
	world: Node3D,
	is_tidal: bool,
	water_y: float,
	tank_hx: float,
	tank_hz: float,
	drop_x: float,
	cur_pos: Vector3
) -> Vector3:
	var min_x: float = -tank_hx + 0.18
	var max_x: float = tank_hx - 0.18
	if is_tidal:
		var shallow_mid_depth: float = water_y - world.habitat.sand_y(0.45, 0.0)
		if shallow_mid_depth < SHALLOW_EXPLORE_DEPTH:
			max_x = minf(max_x, drop_x - 0.20)
		elif cur_pos.x < drop_x:
			max_x = minf(max_x, drop_x - 0.18)

	for attempt in 8:
		var tx: float = clampf(cur_pos.x + _rng.randf_range(-0.55, 0.55), min_x, max_x)
		var tz: float = clampf(cur_pos.z + _rng.randf_range(-0.42, 0.42), -tank_hz + 0.16, tank_hz - 0.16)
		if is_tidal and tx > drop_x - 0.08 and (water_y - world.habitat.sand_y(tx, tz)) < SHALLOW_MIN_DEPTH + 0.04:
			tx = _rng.randf_range(min_x, drop_x - 0.22)
		if Vector2(tx-cur_pos.x,tz-cur_pos.z).length() < 0.075: continue
		if not world.habitat.bottom_clear(Vector2(tx, tz), 0.06): continue
		var ty: float = world.habitat.sand_y(tx, tz) + SAND_CLEARANCE
		return Vector3(tx, ty, tz)
	return cur_pos


# =============================================================================
# 材质与三层物理分层装配（壳体 / 半透尾扇泳足 / 高光立体复眼）
# =============================================================================

func _make_shrimp_material(shader_caustics: Shader, roughness_val: float, albedo_scale: float) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	if shader_caustics != null:
		mat.shader = shader_caustics
		mat.set_shader_parameter("roughness_val", roughness_val)
		mat.set_shader_parameter("albedo_scale", albedo_scale)
		mat.set_shader_parameter("caustic_strength", 0.24)
		mat.set_shader_parameter("surface_kind", 0)
		mat.set_shader_parameter("botanical", false)
		mat.set_shader_parameter("sway_amount", 0.0)
	return mat


func _make_preview_shell_material(variety: String, detailed: bool) -> StandardMaterial3D:
	var std := StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.roughness = (0.16 if variety != "crystal_shrimp" else 0.22) if detailed else 0.48
	std.metallic = 0.04
	std.clearcoat_enabled = detailed
	std.clearcoat = 0.78 if detailed else 0.0
	std.clearcoat_roughness = 0.12
	if variety == "blue_bolt_shrimp":
		std.emission_enabled = true
		std.emission = Color(0.10, 0.28, 0.56)
		std.emission_energy_multiplier = 0.16
	return std


func _make_eye_material() -> StandardMaterial3D:
	var std := StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.roughness = 0.04
	std.metallic = 0.08
	std.clearcoat_enabled = true
	std.clearcoat = 1.0
	std.clearcoat_roughness = 0.03
	return std


func _make_fin_material(detailed: bool) -> StandardMaterial3D:
	var std := StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.roughness = 0.24 if detailed else 0.48
	std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	std.clearcoat_enabled = detailed
	std.clearcoat = 0.45 if detailed else 0.0
	return std


func _sync_material_detail() -> void:
	var fb: float = 0.08 if _detailed else 0.82
	for mat: ShaderMaterial in [_mat_cherry, _mat_crystal, _mat_blue_bolt]:
		if mat != null:
			mat.set_shader_parameter("facet_blend", fb)
	if _mat_fin_trans != null:
		_mat_fin_trans.roughness = 0.24 if _detailed else 0.48


func _sync_material_water_level(wl: float) -> void:
	if wl == _material_water_y:
		return
	_material_water_y = wl
	for mat: ShaderMaterial in [_mat_cherry, _mat_crystal, _mat_blue_bolt]:
		if mat != null:
			mat.set_shader_parameter("water_level", wl)


func _create_shrimp_rig(variety: String, body_scale: float, detailed: bool, is_preview: bool) -> Dictionary:
	var shell_mat: Material
	var fin_mat: Material
	var eye_mat: Material
	if is_preview:
		shell_mat = _make_preview_shell_material(variety, detailed)
		fin_mat = _make_fin_material(detailed)
		eye_mat = _make_eye_material()
	else:
		shell_mat = _mat_cherry if variety == "cherry_shrimp" else (_mat_blue_bolt if variety == "blue_bolt_shrimp" else _mat_crystal)
		fin_mat = _mat_fin_trans
		eye_mat = _mat_eye_gloss

	var root: Node3D = Node3D.new()
	root.scale = Vector3(body_scale, body_scale, body_scale)

	var body_pivot: Node3D = Node3D.new()
	body_pivot.name = "BodyPivot"
	root.add_child(body_pivot)

	var carapace_mi: MeshInstance3D = MeshInstance3D.new()
	carapace_mi.name = "Carapace"
	carapace_mi.mesh = _get_cached_mesh(variety, "body", detailed)
	carapace_mi.material_override = shell_mat
	body_pivot.add_child(carapace_mi)

	var eyes_mi: MeshInstance3D = MeshInstance3D.new()
	eyes_mi.name = "Eyes"
	eyes_mi.mesh = _get_cached_mesh(variety, "eyes", detailed)
	eyes_mi.material_override = eye_mat
	body_pivot.add_child(eyes_mi)

	var tail_pivot: Node3D = Node3D.new()
	tail_pivot.name = "TailPivot"
	tail_pivot.position = Vector3(0.0, 0.0112, -0.025)
	body_pivot.add_child(tail_pivot)

	var tail_mi: MeshInstance3D = MeshInstance3D.new()
	tail_mi.name = "TailFan"
	tail_mi.mesh = _get_cached_mesh(variety, "tail", detailed)
	tail_mi.material_override = fin_mat
	tail_pivot.add_child(tail_mi)

	var antenna_l: Node3D = Node3D.new()
	antenna_l.name = "AntennaL"
	antenna_l.position = Vector3(-0.0032, 0.0146, 0.032)
	body_pivot.add_child(antenna_l)

	var antenna_l_mi: MeshInstance3D = MeshInstance3D.new()
	antenna_l_mi.mesh = _get_cached_mesh(variety, "ant_l", detailed)
	antenna_l_mi.material_override = shell_mat
	antenna_l.add_child(antenna_l_mi)

	var antenna_r: Node3D = Node3D.new()
	antenna_r.name = "AntennaR"
	antenna_r.position = Vector3(0.0032, 0.0146, 0.032)
	body_pivot.add_child(antenna_r)

	var antenna_r_mi: MeshInstance3D = MeshInstance3D.new()
	antenna_r_mi.mesh = _get_cached_mesh(variety, "ant_r", detailed)
	antenna_r_mi.material_override = shell_mat
	antenna_r.add_child(antenna_r_mi)

	var legs_a: Node3D = Node3D.new()
	legs_a.name = "LegsA"
	legs_a.position = Vector3(0.0, 0.0095, 0.008)
	body_pivot.add_child(legs_a)

	var legs_a_mi: MeshInstance3D = MeshInstance3D.new()
	legs_a_mi.mesh = _get_cached_mesh(variety, "legs_a", detailed)
	legs_a_mi.material_override = shell_mat
	legs_a.add_child(legs_a_mi)

	var legs_b: Node3D = Node3D.new()
	legs_b.name = "LegsB"
	legs_b.position = Vector3(0.0, 0.0095, 0.008)
	body_pivot.add_child(legs_b)

	var legs_b_mi: MeshInstance3D = MeshInstance3D.new()
	legs_b_mi.mesh = _get_cached_mesh(variety, "legs_b", detailed)
	legs_b_mi.material_override = shell_mat
	legs_b.add_child(legs_b_mi)

	return {
		"root": root,
		"body_pivot": body_pivot,
		"carapace_mi": carapace_mi,
		"eyes_mi": eyes_mi,
		"tail_pivot": tail_pivot,
		"tail_mi": tail_mi,
		"antenna_l": antenna_l,
		"antenna_r": antenna_r,
		"antenna_l_mi": antenna_l_mi,
		"antenna_r_mi": antenna_r_mi,
		"legs_a": legs_a,
		"legs_b": legs_b,
		"legs_a_mi": legs_a_mi,
		"legs_b_mi": legs_b_mi,
	}


func _clear_colony() -> void:
	for i: int in range(_shrimps.size()):
		var root: Node3D = _shrimps[i].get("root") as Node3D
		if root != null and is_instance_valid(root):
			root.queue_free()
	_shrimps.clear()
	_initialized = false


# =============================================================================
# 高精度解剖虾体几何构建器
# =============================================================================

func _cache_key(variety: String, part: String, detailed: bool) -> String:
	return "%s_%s_%s" % [variety, part, "hi" if detailed else "lo"]


func _get_cached_mesh(variety: String, part: String, detailed: bool) -> ArrayMesh:
	var key: String = _cache_key(variety, part, detailed)
	if not _mesh_cache.has(key):
		_build_mesh_cache_for_detail(detailed)
	return _mesh_cache[key] as ArrayMesh


func _build_mesh_cache_for_detail(detailed: bool) -> void:
	for variety: String in ["cherry_shrimp", "crystal_shrimp", "blue_bolt_shrimp"]:
		var body_key: String = _cache_key(variety, "body", detailed)
		if not _mesh_cache.has(body_key):
			_mesh_cache[body_key] = _build_body_mesh(variety, detailed)
			_mesh_cache[_cache_key(variety, "eyes", detailed)] = _build_eyes_mesh(detailed)
			_mesh_cache[_cache_key(variety, "tail", detailed)] = _build_tail_mesh(variety, detailed)
			_mesh_cache[_cache_key(variety, "ant_l", detailed)] = _build_antenna_mesh(variety, -1.0, detailed)
			_mesh_cache[_cache_key(variety, "ant_r", detailed)] = _build_antenna_mesh(variety, 1.0, detailed)
			_mesh_cache[_cache_key(variety, "legs_a", detailed)] = _build_legs_mesh(variety, 0, detailed)
			_mesh_cache[_cache_key(variety, "legs_b", detailed)] = _build_legs_mesh(variety, 1, detailed)


func _body_color_at(variety: String, u: float, radial_y: float) -> Color:
	if variety == "cherry_shrimp":
		var dorsal := Color(0.84, 0.05, 0.05)
		var flank := Color(0.98, 0.16, 0.13)
		var belly := Color(1.00, 0.36, 0.28)
		var col: Color = flank.lerp(dorsal, clampf(radial_y * 0.9, 0.0, 1.0))
		col = col.lerp(belly, clampf(-radial_y * 0.85, 0.0, 1.0))
		if radial_y > 0.72:
			col = col.lerp(Color(1.0, 0.32, 0.22), 0.36)
		return col

	if variety == "blue_bolt_shrimp":
		# 蓝金刚虾：浓郁钴蓝头胸甲 -> 冰透雪蓝渐变腹节 -> 蓝宝石背线
		var cobalt := Color(0.10, 0.34, 0.86)
		var sapphire := Color(0.24, 0.56, 0.96)
		var ice_white := Color(0.82, 0.92, 0.99)
		var head_w: float = smoothstep(0.42, 0.86, u)
		var base: Color = ice_white.lerp(sapphire, 0.42 + 0.58 * head_w)
		if radial_y > 0.25:
			base = base.lerp(cobalt, smoothstep(0.25, 0.95, radial_y) * (0.45 + 0.45 * head_w))
		else:
			base = base.lerp(ice_white, clampf(-radial_y * 0.7, 0.0, 0.55))
		return base

	# 水晶红白虾：瓷白与朱红超锐利高品级环纹
	var crimson := Color(0.86, 0.07, 0.07)
	var crimson_hi := Color(0.96, 0.16, 0.14)
	var porcelain := Color(0.99, 0.98, 0.96)
	var porcelain_sh := Color(0.90, 0.88, 0.85)
	var is_white: bool = (u >= 0.20 and u < 0.42) or (u >= 0.56 and u < 0.74) or (u >= 0.86)
	if is_white:
		return porcelain_sh.lerp(porcelain, clampf(radial_y * 0.5 + 0.55, 0.0, 1.0))
	return crimson_hi.lerp(crimson, clampf(radial_y * 0.5 + 0.45, 0.0, 1.0))


func _build_body_mesh(variety: String, detailed: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()

	var radial_segs: int = 20 if detailed else 9
	# 为水晶红白虾在色带分界处插入双倍密环，彻底消除脏边粉红插值！
	var u_samples: Array[float] = []
	var base_rings: int = 44 if detailed else 16
	for i: int in range(base_rings + 1):
		u_samples.append(float(i) / float(base_rings))
	if variety == "crystal_shrimp":
		for edge_u: float in [0.20, 0.42, 0.56, 0.74, 0.86]:
			u_samples.append(edge_u - 0.003)
			u_samples.append(edge_u + 0.003)
		u_samples.sort()

	var n_rings: int = u_samples.size()
	var grid: Array[PackedInt32Array] = []

	for ri: int in range(n_rings):
		var u: float = u_samples[ri] # 0=尾基(-Z), 1=额前(+Z)
		var z: float = lerpf(-0.026, 0.036, u)
		# 真实米虾/水晶虾弓背曲线：头部前倾、第3腹节高拱、尾柄向后下收
		var arch_y: float = 0.0110 + 0.0056 * sin(u * PI) + 0.0034 * smoothstep(0.55, 1.0, u)

		# 头胸甲(u>0.55)饱满 + 第2腹节鞍状侧甲(u≈0.44)明显外扩 + 6节腹甲节沟微凹
		var env: float = sin(clampf(u, 0.04, 0.98) * PI)
		var rx: float = 0.0034 + 0.0056 * pow(env, 0.62) * (1.10 if u > 0.52 else 0.95)
		var ry: float = 0.0036 + 0.0064 * pow(env, 0.64) * (1.06 if u > 0.50 else 0.98)

		# 6节腹甲叠覆节纹（u ∈ [0.08, 0.56]）
		var somite_bump: float = 1.0
		if u > 0.06 and u < 0.56:
			var s_phase: float = (u - 0.06) / 0.50 * 5.0 * TAU
			somite_bump = 1.0 + (0.055 if detailed else 0.025) * sin(s_phase)

		# 第2腹节鞍状侧甲板 (Pleuron 2) 下缘明显外包
		var saddle_w: float = exp(-pow((u - 0.44) * 11.0, 2.0))
		# 头部额端自然收束
		if u > 0.86:
			var t_head: float = (u - 0.86) / 0.14
			rx *= lerpf(1.0, 0.68, t_head)
			ry *= lerpf(1.0, 0.76, t_head)

		var row := PackedInt32Array()
		row.resize(radial_segs)
		for si: int in range(radial_segs):
			var ang: float = TAU * float(si) / float(radial_segs)
			var ca: float = cos(ang)
			var sa: float = sin(ang)
			# 腹甲侧板下垂包覆感（尤其是第2腹节与头胸甲鳃盖）
			var gill_skirt: float = 1.0 + (0.14 * saddle_w + 0.10 * smoothstep(0.56, 0.78, u)) * maxf(0.0, -sa)
			var x: float = ca * rx * somite_bump * (1.0 + 0.10 * saddle_w * absf(ca))
			var y: float = arch_y + sa * ry * somite_bump * gill_skirt
			var col: Color = _body_color_at(variety, u, sa)
			# 节沟微暗影增强分段立体感
			if u > 0.06 and u < 0.56 and somite_bump < 0.98:
				col = col.darkened(0.10)
			row[si] = buf.add_vert(Vector3(x, y, z), col)
		grid.append(row)

	for ri: int in range(n_rings - 1):
		var r0: PackedInt32Array = grid[ri]
		var r1: PackedInt32Array = grid[ri + 1]
		for si: int in range(radial_segs):
			var sn: int = (si + 1) % radial_segs
			buf.add_quad(r0[si], r1[si], r1[sn], r0[sn])

	# 封闭首尾
	var tail_c: int = buf.add_vert(Vector3(0.0, 0.0112, -0.027), _body_color_at(variety, 0.0, 0.0))
	var head_c: int = buf.add_vert(Vector3(0.0, 0.0142, 0.0375), _body_color_at(variety, 1.0, 0.2))
	for si: int in range(radial_segs):
		var sn: int = (si + 1) % radial_segs
		buf.add_tri(tail_c, grid[0][si], grid[0][sn])
		buf.add_tri(head_c, grid[n_rings - 1][sn], grid[n_rings - 1][si])

	# 1. 微翘锯齿额剑 (Rostrum)
	var rost_col: Color = _body_color_at(variety, 0.94, 0.6)
	var rost_pts: Array[Vector3] = [
		Vector3(0.0, 0.0155, 0.033),
		Vector3(0.0, 0.0168, 0.041),
		Vector3(0.0, 0.0180, 0.049),
	]
	_append_chain_tube_buf(buf, rost_pts, [0.0022, 0.0014, 0.00035], [rost_col, rost_col.lightened(0.08), rost_col.lightened(0.18)], 7 if detailed else 4, true, true)

	# 2. 额下双侧触角鳞片 (Scaphocerites) + 眼柄基座
	for sx: float in [-1.0, 1.0]:
		_append_ellipsoid_buf(
			buf,
			Vector3(sx * 0.0037, 0.0132, 0.0370),
			Vector3(0.0024, 0.0010, 0.0058),
			rost_col.darkened(0.08),
			rost_col.lightened(0.10),
			4 if detailed else 3,
			8 if detailed else 5
		)
		# 短眼柄
		_append_chain_tube_buf(
			buf,
			[Vector3(sx * 0.0032, 0.0162, 0.0335), Vector3(sx * 0.0062, 0.0182, 0.0365)],
			[0.0014, 0.0012],
			[rost_col.darkened(0.12), rost_col],
			6 if detailed else 4,
			true,
			true
		)

	buf.commit_to_mesh(am)
	return am


func _build_eyes_mesh(detailed: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var rings: int = 10 if detailed else 5
	var segs: int = 14 if detailed else 7
	for sx: float in [-1.0, 1.0]:
		var center := Vector3(sx * 0.0066, 0.0185, 0.0372)
		var look_n: Vector3 = Vector3(sx * 0.55, 0.25, 0.80).normalized()
		var spec_n: Vector3 = (look_n + Vector3(0.25, 0.62, 0.25)).normalized()
		var grid: Array[PackedInt32Array] = []
		for ri: int in range(rings + 1):
			var v: float = float(ri) / float(rings)
			var phi: float = PI * (v - 0.5)
			var row := PackedInt32Array()
			row.resize(segs)
			for si: int in range(segs):
				if si > 0 and (ri == 0 or ri == rings):
					break
				var th: float = TAU * float(si) / float(segs)
				var d := Vector3(cos(phi) * sin(th), sin(phi), cos(phi) * cos(th))
				var p: Vector3 = center + d * 0.0024
				var c := Color(0.04, 0.03, 0.05)
				var sd: float = d.dot(spec_n)
				if sd > 0.90:
					c = c.lerp(Color(0.98, 1.0, 1.0), smoothstep(0.90, 0.97, sd))
				row[si] = buf.add_vert(p, c)
			grid.append(row)
		CritterSurface.close_latitudes(buf, grid)
	buf.commit_to_mesh(am)
	return am


func _build_tail_mesh(variety: String, detailed: bool) -> ArrayMesh:
	# 精致五叶半透舒展尾扇：中央尖尾节 (Telson) + 左右内外四片椭圆尾肢 (Uropods)
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var segs_u: int = 8 if detailed else 4
	var segs_v: int = 6 if detailed else 3

	var root_c: Color
	var tip_c: Color
	if variety == "cherry_shrimp":
		root_c = Color(0.94, 0.14, 0.12, 0.90)
		tip_c = Color(1.00, 0.42, 0.34, 0.52)
	elif variety == "blue_bolt_shrimp":
		root_c = Color(0.24, 0.56, 0.96, 0.88)
		tip_c = Color(0.84, 0.94, 1.00, 0.54)
	else:
		root_c = Color(0.92, 0.10, 0.10, 0.92)
		tip_c = Color(0.99, 0.98, 0.96, 0.68)

	# 5 片扇叶角度、长度与宽度
	var lobe_angles: Array[float] = [-0.62, -0.30, 0.0, 0.30, 0.62]
	var lobe_lens: Array[float] = [0.0175, 0.0190, 0.0165, 0.0190, 0.0175]
	var lobe_widths: Array[float] = [0.0044, 0.0046, 0.0028, 0.0046, 0.0044]

	for li: int in range(5):
		var yaw_a: float = lobe_angles[li]
		var l_len: float = lobe_lens[li]
		var l_w: float = lobe_widths[li]
		var dir_x: float = sin(yaw_a)
		var dir_z: float = -cos(yaw_a)
		var perp_x: float = cos(yaw_a)
		var perp_z: float = sin(yaw_a)

		# Flattened closed lobes, each with its own root and tapered tip.
		var grid: Array[PackedInt32Array] = []
		for i in range(segs_u + 1):
			var u := float(i) / segs_u
			var span := sin(pow(u, 0.80) * PI)
			var center := Vector3(dir_x, 0, dir_z) * (u * l_len)
			center.y = -u * u * 0.0042 + (2 - absi(li - 2)) * 0.00065
			var c := root_c.lerp(tip_c, smoothstep(0.25, 0.92, u))
			var row := PackedInt32Array()
			for j in (1 if i == 0 or i == segs_u else segs_v * 2):
				var a := TAU * j / (segs_v * 2)
				var offset := Vector3(perp_x, 0, perp_z) * cos(a) * l_w
				offset.y = -sin(a) * 0.00046
				row.append(buf.add_vert(center + offset * span, c))
			grid.append(row)
		CritterSurface.close_latitudes(buf, grid)

	buf.commit_to_mesh(am)
	return am


func _build_antenna_mesh(variety: String, side: float, detailed: bool) -> ArrayMesh:
	# 超长飘逸后掠第二触角 + 额前分叉第一触角 (Antennules)
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var sides: int = 6 if detailed else 4
	var segs: int = 14 if detailed else 6

	var base_c: Color
	var tip_c: Color
	if variety == "cherry_shrimp":
		base_c = Color(0.96, 0.34, 0.28)
		tip_c = Color(1.00, 0.76, 0.72)
	elif variety == "blue_bolt_shrimp":
		base_c = Color(0.76, 0.90, 0.99)
		tip_c = Color(0.96, 0.99, 1.00)
	else:
		base_c = Color(0.98, 0.97, 0.95)
		tip_c = Color(0.96, 0.88, 0.86)

	# 1. 长主触角（沿额剑两侧向前舒展）
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	var cols: Array[Color] = []
	for i: int in range(segs + 1):
		var u: float = float(i) / float(segs)
		var x: float = side * (0.010 * u + 0.021 * u * u)
		var y: float = 0.006 * sin(u * PI) - u * 0.003
		var z: float = 0.042 * sin(u * 1.35)
		pts.append(Vector3(x, y, z))
		rads.append(lerpf(0.00072, 0.00014, pow(u, 0.65)))
		cols.append(base_c.lerp(tip_c, u))
	_append_chain_tube_buf(buf, pts, rads, cols, sides, true, true)

	# 2. 额前短触角 (Antennule)
	var short_pts: Array[Vector3] = [
		Vector3(side * 0.0001, 0.0002, 0.0),
		Vector3(side * 0.0035, 0.0065, 0.011),
		Vector3(side * 0.0075, 0.0085, 0.022),
	]
	_append_chain_tube_buf(buf, short_pts, [0.00058, 0.00036, 0.00012], [base_c, base_c.lerp(tip_c, 0.5), tip_c], sides, true, true)

	buf.commit_to_mesh(am)
	return am


func _build_legs_mesh(variety: String, group_idx: int, detailed: bool) -> ArrayMesh:
	# 5 对分节步足（含前对微螯）+ 腹部律动游泳足 (Pleopods)
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var sides: int = 7 if detailed else 4

	var leg_c: Color
	var tip_c: Color
	if variety == "cherry_shrimp":
		leg_c = Color(0.95, 0.18, 0.14)
		tip_c = Color(1.00, 0.48, 0.40)
	elif variety == "blue_bolt_shrimp":
		leg_c = Color(0.42, 0.68, 0.96)
		tip_c = Color(0.88, 0.96, 1.00)
	else:
		leg_c = Color(0.98, 0.96, 0.94)
		tip_c = Color(0.94, 0.24, 0.20)

	# 步足 (Pereiopods) 交错分组
	var z_list: Array[float] = [0.020, 0.013, 0.006]
	if group_idx != 0:
		z_list = [0.0165, 0.0095]
	for zi: int in range(z_list.size()):
		var lz: float = z_list[zi]
		var fwd_reach: float = 0.007 if (group_idx == 0 and zi == 0) else 0.002
		for sx: float in [-1.0, 1.0]:
			var pts: Array[Vector3] = [
				Vector3(sx * 0.0030, 0.004, lz),
				Vector3(sx * 0.0092, -0.0022, lz + fwd_reach * 0.5),
				Vector3(sx * 0.0110, -0.0062, lz + fwd_reach),
				Vector3(sx * 0.0094, -0.0096, lz + fwd_reach * 1.25),
			]
			_append_chain_tube_buf(buf, pts, [0.00085, 0.00070, 0.00052, 0.00024], [leg_c, leg_c, leg_c.lerp(tip_c, 0.5), tip_c], sides, true, true)

	# 腹部游泳足 (Pleopods)
	var pleo_z: Array[float] = [-0.004, -0.014]
	if group_idx != 0:
		pleo_z = [-0.009, -0.019]
	for pz: float in pleo_z:
		for sx: float in [-1.0, 1.0]:
			var ppts: Array[Vector3] = [
				Vector3(sx * 0.0028, 0.0036, pz),
				Vector3(sx * 0.0052, -0.0042, pz - 0.0025),
				Vector3(sx * 0.0042, -0.0076, pz - 0.0048),
			]
			_append_chain_tube_buf(buf, ppts, [0.00075, 0.00060, 0.00022], [leg_c.lerp(tip_c, 0.3), tip_c, tip_c], sides, true, true)

	buf.commit_to_mesh(am)
	return am


func _append_chain_tube_buf(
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
	var prev_u := Vector3.ZERO
	for pi: int in range(n_pts):
		var tangent: Vector3
		if pi == 0:
			tangent = pts[1] - pts[0]
		elif pi == n_pts - 1:
			tangent = pts[n_pts - 1] - pts[n_pts - 2]
		else:
			tangent = pts[pi + 1] - pts[pi - 1]
		tangent = tangent.normalized() if tangent.length_squared() > 1e-10 else Vector3.FORWARD
		var u: Vector3
		if prev_u.length_squared() < 0.5:
			var ref := Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
			u = tangent.cross(ref).normalized()
		else:
			u = prev_u - tangent * prev_u.dot(tangent)
			if u.length_squared() < 1e-6:
				var ref2 := Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
				u = tangent.cross(ref2).normalized()
			else:
				u = u.normalized()
		var v: Vector3 = tangent.cross(u).normalized()
		prev_u = u
		var row := PackedInt32Array()
		row.resize(sides)
		for si: int in range(sides):
			var ang: float = TAU * float(si) / float(sides)
			row[si] = buf.add_vert(pts[pi] + (u * cos(ang) + v * sin(ang)) * rads[pi], cols[pi])
		rings.append(row)
	for pi: int in range(n_pts - 1):
		var r0: PackedInt32Array = rings[pi]
		var r1: PackedInt32Array = rings[pi + 1]
		for si: int in range(sides):
			var sn: int = (si + 1) % sides
			buf.add_quad(r0[si], r1[si], r1[sn], r0[sn])
	if cap_start:
		var c0: int = buf.add_vert(pts[0], cols[0])
		for si: int in range(sides):
			buf.add_tri(c0, rings[0][si], rings[0][(si + 1) % sides])
	if cap_end:
		var cn: int = buf.add_vert(pts[n_pts - 1], cols[n_pts - 1])
		for si: int in range(sides):
			buf.add_tri(cn, rings[n_pts - 1][(si + 1) % sides], rings[n_pts - 1][si])


func _append_ellipsoid_buf(
	buf: _SurfBuf,
	center: Vector3,
	radii: Vector3,
	bot_col: Color,
	top_col: Color,
	rings: int,
	segs: int
) -> void:
	var grid: Array[PackedInt32Array] = []
	for ri: int in range(rings + 1):
		var v: float = float(ri) / float(rings)
		var phi: float = PI * (v - 0.5)
		var c: Color = bot_col.lerp(top_col, v)
		var row := PackedInt32Array()
		row.resize(segs)
		for si: int in range(segs):
			if si > 0 and (ri == 0 or ri == rings):
				break
			var th: float = TAU * float(si) / float(segs)
			var p: Vector3 = center + radii * Vector3(cos(phi) * sin(th), sin(phi), cos(phi) * cos(th))
			row[si] = buf.add_vert(p, c)
		grid.append(row)
	CritterSurface.close_latitudes(buf, grid)
