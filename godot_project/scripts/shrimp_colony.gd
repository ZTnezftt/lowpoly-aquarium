extends Node3D

# =============================================================================
# 淡水观赏虾群落 · Freshwater Ornamental Shrimp Colony (Biome Pack 3)
#
# - 8 只精致程序化观赏虾，涵盖两大经典品系：
#   1. 极火樱花虾 (cherry_shrimp): 透亮宝石红分段拱背甲壳、扇形尾扇、细长触须、黑豆眼与律动步足
#   2. 水晶红白虾 (crystal_shrimp): 鲜明深红与瓷白交替环纹、红白双色尾扇与瓷白长触须
# - 真实微景观比例（体长约 0.08~0.10m），贴合实时底砂起伏爬行与觅食
# - 支持方形缸与 7 字形潮汐缸（深水区 + 浅水台地），退潮水深不足 0.16m 时自动顺坡撤回深水区
# - 招牌生态行为：低头啄食微晃 + 触须独立颤动 + 受惊/鱼近身(<0.22m) 弹尾倒射逃逸 (tail_flick)
# =============================================================================

enum ShrimpState { GRAZE, CRAWL, TAIL_FLICK, TIDE_RETREAT }

const COLONY_COUNT: int = 8
const FISH_STARTLE_DIST: float = 0.22
const SHALLOW_MIN_DEPTH: float = 0.16
const SHALLOW_EXPLORE_DEPTH: float = 0.23
const SAND_CLEARANCE: float = 0.002

var _initialized: bool = false
var _detailed: bool = true
var _edit_mode: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _mat_cherry: ShaderMaterial = null
var _mat_crystal: ShaderMaterial = null
var _mesh_cache: Dictionary = {}
var _shrimps: Array[Dictionary] = []

# =============================================================================
# 公共接口 · Public API
# =============================================================================

func setup(world: Node3D, shader_caustics: Shader, detailed: bool = true) -> void:
	_clear_colony()
	_detailed = detailed
	_edit_mode = false
	_rng.seed = 20260319

	_mat_cherry = _make_shrimp_material(shader_caustics, 0.22, 1.02)
	_mat_crystal = _make_shrimp_material(shader_caustics, 0.25, 1.00)
	_sync_material_detail()
	_build_mesh_cache_for_detail(_detailed)

	var is_tidal: bool = _is_tidal(world)
	var water_y: float = _get_water_y(world, is_tidal)
	_sync_material_water_level(water_y)

	var tank_hx: float = _get_tank_hx(world)
	var tank_hz: float = _get_tank_hz(world)
	var drop_x: float = _get_drop_x(world, is_tidal)

	# 8 只虾：4 只极火樱花虾 + 4 只水晶红白虾，错落分布在底砂前景与中景
	var varieties: Array[String] = [
		"cherry_shrimp", "crystal_shrimp", "cherry_shrimp", "crystal_shrimp",
		"cherry_shrimp", "crystal_shrimp", "cherry_shrimp", "crystal_shrimp",
	]

	for i in range(COLONY_COUNT):
		var variety: String = varieties[i]
		var spawn_x: float = _pick_spawn_x(i, is_tidal, tank_hx, drop_x, water_y, world)
		var spawn_z: float = _rng.randf_range(-tank_hz + 0.18, tank_hz - 0.16)
		var sy: float = _sand_y(world, is_tidal, spawn_x, spawn_z)
		var pos: Vector3 = Vector3(spawn_x, sy + SAND_CLEARANCE, spawn_z)
		var yaw: float = _rng.randf_range(0.0, TAU)
		var body_scale: float = _rng.randf_range(0.88, 1.08)

		var rig: Dictionary = _create_shrimp_rig(variety, body_scale)
		var root: Node3D = rig["root"]
		root.name = "%s_%d" % [variety, i]
		add_child(root)

		var shrimp: Dictionary = {
			"variety": variety,
			"root": root,
			"body_pivot": rig["body_pivot"],
			"carapace_mi": rig["carapace_mi"],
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
			"pos": pos,
			"vel": Vector3.ZERO,
			"yaw": yaw,
			"target": pos,
			"state": ShrimpState.GRAZE if (i % 2 == 0) else ShrimpState.CRAWL,
			"state_t": _rng.randf_range(1.2, 4.2),
			"phase": _rng.randf_range(0.0, TAU),
			"ant_phase_l": _rng.randf_range(0.0, TAU),
			"ant_phase_r": _rng.randf_range(0.0, TAU),
			"crawl_speed": _rng.randf_range(0.045, 0.072),
			"flick_t": 0.0,
			"flick_dur": 0.65,
			"flick_cd": _rng.randf_range(1.5, 4.0),
			"spontaneous_flick_t": _rng.randf_range(10.0, 24.0),
			"flick_dir": Vector3.ZERO,
			"flick_lift": 0.14,
			"surface_normal": Vector3.UP,
			"pitch_cur": 0.0,
		}
		shrimp["target"] = _pick_forage_target(world, is_tidal, water_y, tank_hx, tank_hz, drop_x, pos)
		_apply_shrimp_transform(shrimp, 0.0)
		_shrimps.append(shrimp)

	_initialized = true
	visible = true

func set_detailed(value: bool) -> void:
	if _detailed == value and _mesh_cache.has(_cache_key("cherry_shrimp", "body", value)):
		return
	_detailed = value
	_sync_material_detail()
	if not _initialized:
		return
	_build_mesh_cache_for_detail(_detailed)
	for i in range(_shrimps.size()):
		var s: Dictionary = _shrimps[i]
		var variety: String = s["variety"]
		(s["carapace_mi"] as MeshInstance3D).mesh = _get_cached_mesh(variety, "body", _detailed)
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

func step(world: Node3D, dt: float) -> void:
	if not _initialized or _edit_mode or world == null:
		return
	var clamped_dt: float = clampf(dt, 0.001, 0.05)
	var is_tidal: bool = _is_tidal(world)
	var water_y: float = _get_water_y(world, is_tidal)
	var tank_hx: float = _get_tank_hx(world)
	var tank_hz: float = _get_tank_hz(world)
	var drop_x: float = _get_drop_x(world, is_tidal)
	var shelf_y: float = _get_shelf_y(world, is_tidal)

	_sync_material_water_level(water_y)

	var fishes: Array = world.fishes if world.get("fishes") != null else []
	var obstacles: Array = world.obstacles if world.get("obstacles") != null else []

	for i in range(_shrimps.size()):
		var s: Dictionary = _shrimps[i]
		_step_single_shrimp(
			world, s, i, clamped_dt, is_tidal, water_y,
			tank_hx, tank_hz, drop_x, shelf_y, fishes, obstacles
		)

# =============================================================================
# 单个观赏虾状态机与运动学 · Single Shrimp AI & Kinematics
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
	fishes: Array,
	obstacles: Array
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
	s["phase"] = float(s["phase"]) + dt * (11.0 if state == ShrimpState.CRAWL or state == ShrimpState.TIDE_RETREAT else 4.2)
	s["ant_phase_l"] = float(s["ant_phase_l"]) + dt * (5.8 if state == ShrimpState.GRAZE else 3.4)
	s["ant_phase_r"] = float(s["ant_phase_r"]) + dt * (6.7 if state == ShrimpState.GRAZE else 3.9)

	var local_sand_y: float = _sand_y(world, is_tidal, pos.x, pos.z)
	var local_depth: float = water_y - local_sand_y

	# --- 1. 潮汐安全检测：浅水台地水深 < 0.16m 时果断撤回左侧深水区 ---
	var on_shallow: bool = is_tidal and pos.x > drop_x - 0.08
	var shallow_danger: bool = on_shallow and local_depth < SHALLOW_MIN_DEPTH
	if shallow_danger and state != ShrimpState.TIDE_RETREAT:
		state = ShrimpState.TIDE_RETREAT
		var retreat_x: float = _rng.randf_range(-tank_hx + 0.25, drop_x - 0.30)
		var retreat_z: float = clampf(pos.z + _rng.randf_range(-0.22, 0.22), -tank_hz + 0.16, tank_hz - 0.16)
		var retreat_y: float = _sand_y(world, is_tidal, retreat_x, retreat_z) + SAND_CLEARANCE
		s["target"] = Vector3(retreat_x, retreat_y, retreat_z)
		state_t = 6.0

	# --- 2. 鱼类近身受惊 / 周期性弹尾倒射逃逸 (TAIL_FLICK) ---
	if state != ShrimpState.TAIL_FLICK and state != ShrimpState.TIDE_RETREAT and flick_cd <= 0.0:
		var threat_dir: Vector3 = _find_nearby_fish_threat(pos, fishes)
		var should_flick: bool = threat_dir.length_squared() > 0.0001
		if not should_flick and spont_t <= 0.0:
			should_flick = true
			s["spontaneous_flick_t"] = _rng.randf_range(14.0, 28.0)
		if should_flick:
			state = ShrimpState.TAIL_FLICK
			s["flick_t"] = 0.0
			s["flick_dur"] = _rng.randf_range(0.58, 0.78)
			s["flick_cd"] = _rng.randf_range(2.6, 4.8)
			var fwd: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
			var back_dir: Vector3 = -fwd
			if threat_dir.length_squared() > 0.0001:
				# 优先朝远离鱼的方向 + 自身后方综合倒射
				back_dir = (back_dir * 0.65 + threat_dir * 0.55).normalized()
			else:
				var jitter_a: float = _rng.randf_range(-0.38, 0.38)
				back_dir = back_dir.rotated(Vector3.UP, jitter_a).normalized()
			# 若在浅水边缘，确保逃逸方向偏向深水侧
			if is_tidal and pos.x > drop_x - 0.15 and back_dir.x > 0.1 and local_depth < 0.22:
				back_dir.x = -absf(back_dir.x) - 0.35
				back_dir = back_dir.normalized()
			s["flick_dir"] = back_dir
			s["flick_lift"] = _rng.randf_range(0.11, 0.17)
			vel = back_dir * _rng.randf_range(0.46, 0.64) + Vector3(0.0, _rng.randf_range(0.28, 0.42), 0.0)

	# --- 3. 按当前状态更新位移与朝向 ---
	if state == ShrimpState.TAIL_FLICK:
		var ft: float = float(s["flick_t"]) + dt
		var fdur: float = float(s["flick_dur"])
		s["flick_t"] = ft
		var frac: float = clampf(ft / maxf(fdur, 0.01), 0.0, 1.0)

		# 前 0.18s 为爆发倒射冲刺，之后水阻衰减并缓缓滑落回砂面
		if ft < 0.18:
			var fdir: Vector3 = s["flick_dir"]
			vel.x = lerpf(vel.x, fdir.x * 0.42, dt * 4.0)
			vel.z = lerpf(vel.z, fdir.z * 0.42, dt * 4.0)
			vel.y += 0.35 * dt
		else:
			vel.x *= exp(-4.8 * dt)
			vel.z *= exp(-4.8 * dt)
			vel.y = lerpf(vel.y, -0.26, dt * 4.2)

		pos += vel * dt
		var floor_y: float = _sand_y(world, is_tidal, pos.x, pos.z) + SAND_CLEARANCE
		if is_tidal and pos.x > drop_x - 0.05:
			floor_y = maxf(floor_y, shelf_y + 0.04)

		# 限制水面以下，避免跃出水面
		var max_y: float = maxf(floor_y + 0.02, water_y - 0.05)
		if pos.y > max_y:
			pos.y = max_y
			vel.y = minf(vel.y, -0.05)

		if (ft > 0.22 and pos.y <= floor_y + 0.004) or frac >= 1.0:
			pos.y = floor_y
			vel = Vector3.ZERO
			state = ShrimpState.GRAZE
			state_t = _rng.randf_range(1.4, 3.2)
			s["target"] = _pick_forage_target(world, is_tidal, water_y, tank_hx, tank_hz, drop_x, pos)

	elif state == ShrimpState.TIDE_RETREAT:
		var tgt: Vector3 = s["target"]
		var to_tgt_xz: Vector3 = Vector3(tgt.x - pos.x, 0.0, tgt.z - pos.z)
		var dist_xz: float = to_tgt_xz.length()
		var retreat_spd: float = 0.165 if on_shallow else 0.11
		if dist_xz > 0.02:
			var dir_xz: Vector3 = to_tgt_xz / dist_xz
			var desired_yaw: float = atan2(dir_xz.x, dir_xz.z)
			yaw = lerp_angle(yaw, desired_yaw, clampf(dt * 6.5, 0.0, 1.0))
			vel.x = lerpf(vel.x, dir_xz.x * retreat_spd, dt * 5.0)
			vel.z = lerpf(vel.z, dir_xz.z * retreat_spd, dt * 5.0)
		pos.x += vel.x * dt
		pos.z += vel.z * dt

		# 经过跌落沿口时平滑滑降至深水底砂，绝不瞬移或穿入台地底板
		var target_y: float = _sand_y(world, is_tidal, pos.x, pos.z) + SAND_CLEARANCE
		if is_tidal and pos.x > drop_x - 0.05:
			target_y = maxf(target_y, shelf_y + 0.04)
		var max_water_y: float = maxf(target_y, water_y - 0.04)
		var desired_y: float = minf(target_y, max_water_y)
		if pos.y > desired_y + 0.015:
			pos.y = maxf(desired_y, pos.y - 0.28 * dt)
		else:
			pos.y = lerpf(pos.y, desired_y, clampf(dt * 12.0, 0.0, 1.0))

		if pos.x < drop_x - 0.22 and absf(pos.y - target_y) < 0.02:
			state = ShrimpState.GRAZE
			state_t = _rng.randf_range(1.6, 3.6)
			vel = Vector3.ZERO
			s["target"] = _pick_forage_target(world, is_tidal, water_y, tank_hx, tank_hz, drop_x, pos)

	elif state == ShrimpState.GRAZE:
		vel *= exp(-8.0 * dt)
		pos.x += vel.x * dt
		pos.z += vel.z * dt
		var floor_y: float = _sand_y(world, is_tidal, pos.x, pos.z) + SAND_CLEARANCE
		pos.y = lerpf(pos.y, floor_y, clampf(dt * 10.0, 0.0, 1.0))
		# 觅食时轻微左右微摆调整朝向
		yaw += sin(float(s["phase"]) * 0.45 + float(idx)) * 0.18 * dt
		if state_t <= 0.0:
			state = ShrimpState.CRAWL
			state_t = _rng.randf_range(3.0, 7.5)
			s["target"] = _pick_forage_target(world, is_tidal, water_y, tank_hx, tank_hz, drop_x, pos)

	else: # ShrimpState.CRAWL
		var tgt: Vector3 = s["target"]
		# 若潮水退去导致目标在浅水变得不安全，重新选取安全目标
		if is_tidal and tgt.x > drop_x - 0.08:
			var tgt_depth: float = water_y - _sand_y(world, true, tgt.x, tgt.z)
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
			# 轻微同伴分离 + 障碍物绕行，避免堆叠或穿石
			var sep: Vector3 = _compute_separation_and_avoidance(pos, idx, obstacles)
			var steer_xz: Vector3 = (dir + sep * 0.85)
			steer_xz.y = 0.0
			if steer_xz.length_squared() > 0.0001:
				steer_xz = steer_xz.normalized()
			var desired_yaw: float = atan2(steer_xz.x, steer_xz.z)
			yaw = lerp_angle(yaw, desired_yaw, clampf(dt * 4.5, 0.0, 1.0))

			var spd: float = float(s["crawl_speed"])
			var forward_xz: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
			vel.x = lerpf(vel.x, forward_xz.x * spd, clampf(dt * 5.0, 0.0, 1.0))
			vel.z = lerpf(vel.z, forward_xz.z * spd, clampf(dt * 5.0, 0.0, 1.0))
			pos.x += vel.x * dt
			pos.z += vel.z * dt

			# 7字潮汐缸跨越跌落沿口（从深水向浅滩游升或平滑下潜）
			var next_sand_y: float = _sand_y(world, is_tidal, pos.x, pos.z) + SAND_CLEARANCE
			if is_tidal and pos.x > drop_x - 0.05:
				next_sand_y = maxf(next_sand_y, shelf_y + 0.04)
			var dy: float = next_sand_y - pos.y
			if absf(dy) > 0.04:
				# 跨越台阶时顺滑浮游过渡
				pos.y += clampf(dy, -0.22 * dt, 0.26 * dt)
			else:
				pos.y = lerpf(pos.y, next_sand_y, clampf(dt * 12.0, 0.0, 1.0))

	# --- 4. 硬边界与潮汐防搁浅/防穿底板兜底约束 ---
	var margin_x: float = 0.12
	var margin_z: float = 0.12
	pos.x = clampf(pos.x, -tank_hx + margin_x, tank_hx - margin_x)
	pos.z = clampf(pos.z, -tank_hz + margin_z, tank_hz - margin_z)

	if is_tidal:
		var post_sand_y: float = _sand_y(world, true, pos.x, pos.z)
		var post_depth: float = water_y - post_sand_y
		# 绝不悬空于浅水台地玻璃底板之下
		if pos.x > drop_x - 0.05 and pos.y < shelf_y + 0.04:
			if pos.y < shelf_y - 0.08:
				# 在深水侧撞到垂直挡板 -> 推回深水区
				pos.x = minf(pos.x, drop_x - 0.06)
				vel.x = minf(vel.x, 0.0)
			else:
				pos.y = maxf(pos.y, post_sand_y + SAND_CLEARANCE)
		# 退潮极端低水位时，强制不搁浅在干砂上
		if pos.x > drop_x - 0.04 and post_depth < 0.08:
			pos.x = maxf(drop_x - 0.18, pos.x - 0.35 * dt)
			state = ShrimpState.TIDE_RETREAT
		# 绝不浮出水面
		pos.y = minf(pos.y, water_y - 0.03)
	else:
		var rect_sand_y: float = _sand_y(world, false, pos.x, pos.z) + SAND_CLEARANCE
		if state != ShrimpState.TAIL_FLICK:
			pos.y = maxf(pos.y, rect_sand_y)
		pos.y = minf(pos.y, water_y - 0.04)

	# 采样局部砂面法线，让虾体自然贴合沙丘坡度
	var target_normal: Vector3 = Vector3.UP
	if state != ShrimpState.TAIL_FLICK:
		target_normal = _sand_normal(world, is_tidal, pos.x, pos.z)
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

	# 构建贴合底砂坡度的右手法线坐标系（本地 +Z 朝向虾头）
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

	# 身体俯仰、尾扇弹射、触须颤动与步足拨动动画
	var target_pitch: float = 0.0
	var body_bob_y: float = 0.0
	var tail_pitch: float = 0.0
	var leg_amp: float = 0.0
	var ant_amp: float = 0.14

	if state == ShrimpState.GRAZE:
		# 低头轻啄底砂微晃 + 灵敏触须独立探索颤动
		target_pitch = 0.14 + 0.08 * sin(phase * 1.9)
		body_bob_y = 0.0010 * sin(phase * 1.9)
		tail_pitch = 0.04 * sin(phase * 0.9)
		leg_amp = 0.18
		ant_amp = 0.24
	elif state == ShrimpState.CRAWL or state == ShrimpState.TIDE_RETREAT:
		target_pitch = -0.02 + 0.03 * sin(phase * 2.0)
		body_bob_y = 0.0012 * absf(sin(phase))
		tail_pitch = 0.07 * sin(phase * 1.5)
		leg_amp = 0.34 if state == ShrimpState.CRAWL else 0.48
		ant_amp = 0.16
	else: # ShrimpState.TAIL_FLICK
		var ft: float = float(s["flick_t"])
		var snap: float = exp(-ft * 9.5)
		# 弹尾瞬间弓背抬头 + 尾扇猛力下扣拍水，随后舒展滑翔落地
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
	tail_pivot.rotation = Vector3(tail_pitch, 0.0, 0.0)

	# 左右触须不同频率独立颤动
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

	# 步足与游泳足交错划动
	var leg_wave: float = sin(phase * 2.2) * leg_amp
	legs_a.rotation = Vector3(leg_wave, 0.0, 0.0)
	legs_b.rotation = Vector3(-leg_wave, 0.0, 0.0)

# =============================================================================
# 环境感知与目标选择 · Environment Queries & Steering Helpers
# =============================================================================

func _find_nearby_fish_threat(pos: Vector3, fishes: Array) -> Vector3:
	var closest_d: float = FISH_STARTLE_DIST
	var flee_dir: Vector3 = Vector3.ZERO
	for i in range(fishes.size()):
		var f: Dictionary = fishes[i]
		if not f.has("pos"):
			continue
		var fpos: Vector3 = f["pos"]
		var d: float = pos.distance_to(fpos)
		if d < closest_d and d > 0.0001:
			closest_d = d
			var away: Vector3 = pos - fpos
			away.y = 0.0
			if away.length_squared() > 0.0001:
				flee_dir = away.normalized()
	return flee_dir

func _compute_separation_and_avoidance(pos: Vector3, self_idx: int, obstacles: Array) -> Vector3:
	var force: Vector3 = Vector3.ZERO
	# 同伴柔顺间距
	for i in range(_shrimps.size()):
		if i == self_idx:
			continue
		var other_pos: Vector3 = _shrimps[i]["pos"]
		var diff: Vector3 = pos - other_pos
		diff.y = 0.0
		var d: float = diff.length()
		if d > 0.0001 and d < 0.13:
			force += (diff / d) * ((0.13 - d) / 0.13) * 1.6

	# 绕开石头/沉木硬景中心
	for j in range(obstacles.size()):
		var ob: Dictionary = obstacles[j]
		if not ob.has("pos") or not ob.has("r"):
			continue
		var opos: Vector3 = ob["pos"]
		var orad: float = float(ob["r"]) * 0.85 + 0.06
		var diff_o: Vector3 = pos - opos
		diff_o.y = 0.0
		var do_len: float = diff_o.length()
		if do_len > 0.0001 and do_len < orad:
			force += (diff_o / do_len) * ((orad - do_len) / orad) * 2.4

	return force

func _pick_spawn_x(idx: int, is_tidal: bool, tank_hx: float, drop_x: float, water_y: float, world: Node3D) -> float:
	if is_tidal:
		var shallow_mid_depth: float = water_y - _sand_y(world, true, 0.45, 0.0)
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
		var shallow_mid_depth: float = water_y - _sand_y(world, true, 0.45, 0.0)
		if shallow_mid_depth < SHALLOW_EXPLORE_DEPTH:
			max_x = minf(max_x, drop_x - 0.20)
		elif cur_pos.x < drop_x and _rng.randf() > 0.22:
			# 大多数时候在当前深水区就近觅食，偶发探索浅滩
			max_x = minf(max_x, drop_x - 0.18)

	# 优先在当前位置周围 0.18~0.58m 范围内漫步觅食，呈现自然群落生态感
	var tx: float = clampf(cur_pos.x + _rng.randf_range(-0.55, 0.55), min_x, max_x)
	var tz: float = clampf(cur_pos.z + _rng.randf_range(-0.42, 0.42), -tank_hz + 0.16, tank_hz - 0.16)
	if is_tidal and tx > drop_x - 0.08 and (water_y - _sand_y(world, true, tx, tz)) < SHALLOW_MIN_DEPTH + 0.04:
		tx = _rng.randf_range(min_x, drop_x - 0.22)
	var ty: float = _sand_y(world, is_tidal, tx, tz) + SAND_CLEARANCE
	return Vector3(tx, ty, tz)

func _is_tidal(world: Node3D) -> bool:
	if world == null:
		return false
	var tt: Variant = world.get("tidal_tank")
	return tt != null and bool(tt.get("active"))

func _get_water_y(world: Node3D, is_tidal: bool) -> float:
	if is_tidal and world.tidal_tank != null:
		return float(world.tidal_tank.water_y)
	if world != null:
		return float(world.water_level)
	return 1.32

func _get_tank_hx(world: Node3D) -> float:
	if world != null and world.get("tank_half_x") != null:
		return float(world.tank_half_x)
	return 1.60

func _get_tank_hz(world: Node3D) -> float:
	if world != null and world.get("tank_half_z") != null:
		return float(world.tank_half_z)
	return 0.85

func _get_drop_x(world: Node3D, is_tidal: bool) -> float:
	if is_tidal and world.tidal_tank != null:
		return float(world.tidal_tank.DROP_X)
	return 99.0

func _get_shelf_y(world: Node3D, is_tidal: bool) -> float:
	if is_tidal and world.tidal_tank != null:
		return float(world.tidal_tank.SHELF_Y)
	return 0.0

func _sand_y(world: Node3D, is_tidal: bool, x: float, z: float) -> float:
	if is_tidal and world.tidal_tank != null:
		return float(world.tidal_tank.sand_height_at(x, z))
	if world != null and world.get("designer") != null and world.designer != null:
		return float(world.designer.get_sand_height_at(x, z))
	return 0.12

func _sand_normal(world: Node3D, is_tidal: bool, x: float, z: float) -> Vector3:
	var eps: float = 0.03
	var hx1: float = _sand_y(world, is_tidal, x + eps, z)
	var hx0: float = _sand_y(world, is_tidal, x - eps, z)
	var hz1: float = _sand_y(world, is_tidal, x, z + eps)
	var hz0: float = _sand_y(world, is_tidal, x, z - eps)
	# 在潮汐跌落沿口避免梯度突变导致虾体过度倾倒
	var dx: float = clampf((hx1 - hx0) / (2.0 * eps), -0.45, 0.45)
	var dz: float = clampf((hz1 - hz0) / (2.0 * eps), -0.45, 0.45)
	return Vector3(-dx, 1.0, -dz).normalized()

# =============================================================================
# 材质与节点装配 · Materials & Articulated Rig Builder
# =============================================================================

func _make_shrimp_material(shader_caustics: Shader, roughness_val: float, albedo_scale: float) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	if shader_caustics != null:
		mat.shader = shader_caustics
		mat.set_shader_parameter("roughness_val", roughness_val)
		mat.set_shader_parameter("albedo_scale", albedo_scale)
		mat.set_shader_parameter("caustic_strength", 0.36)
		mat.set_shader_parameter("surface_kind", 0)
		mat.set_shader_parameter("botanical", false)
		mat.set_shader_parameter("sway_amount", 0.0)
	return mat

func _sync_material_detail() -> void:
	var fb: float = 0.18 if _detailed else 1.0
	if _mat_cherry != null:
		_mat_cherry.set_shader_parameter("facet_blend", fb)
	if _mat_crystal != null:
		_mat_crystal.set_shader_parameter("facet_blend", fb)

func _sync_material_water_level(wl: float) -> void:
	if _mat_cherry != null:
		_mat_cherry.set_shader_parameter("water_level", wl)
	if _mat_crystal != null:
		_mat_crystal.set_shader_parameter("water_level", wl)

func _create_shrimp_rig(variety: String, body_scale: float) -> Dictionary:
	var mat: ShaderMaterial = _mat_cherry if variety == "cherry_shrimp" else _mat_crystal
	var root: Node3D = Node3D.new()
	root.scale = Vector3(body_scale, body_scale, body_scale)

	var body_pivot: Node3D = Node3D.new()
	body_pivot.name = "BodyPivot"
	root.add_child(body_pivot)

	var carapace_mi: MeshInstance3D = MeshInstance3D.new()
	carapace_mi.name = "Carapace"
	carapace_mi.mesh = _get_cached_mesh(variety, "body", _detailed)
	carapace_mi.material_override = mat
	body_pivot.add_child(carapace_mi)

	var tail_pivot: Node3D = Node3D.new()
	tail_pivot.name = "TailPivot"
	tail_pivot.position = Vector3(0.0, 0.0115, -0.024)
	body_pivot.add_child(tail_pivot)

	var tail_mi: MeshInstance3D = MeshInstance3D.new()
	tail_mi.name = "TailFan"
	tail_mi.mesh = _get_cached_mesh(variety, "tail", _detailed)
	tail_mi.material_override = mat
	tail_pivot.add_child(tail_mi)

	var antenna_l: Node3D = Node3D.new()
	antenna_l.name = "AntennaL"
	antenna_l.position = Vector3(-0.0040, 0.0168, 0.0345)
	body_pivot.add_child(antenna_l)

	var antenna_l_mi: MeshInstance3D = MeshInstance3D.new()
	antenna_l_mi.mesh = _get_cached_mesh(variety, "ant_l", _detailed)
	antenna_l_mi.material_override = mat
	antenna_l.add_child(antenna_l_mi)

	var antenna_r: Node3D = Node3D.new()
	antenna_r.name = "AntennaR"
	antenna_r.position = Vector3(0.0040, 0.0168, 0.0345)
	body_pivot.add_child(antenna_r)

	var antenna_r_mi: MeshInstance3D = MeshInstance3D.new()
	antenna_r_mi.mesh = _get_cached_mesh(variety, "ant_r", _detailed)
	antenna_r_mi.material_override = mat
	antenna_r.add_child(antenna_r_mi)

	var legs_a: Node3D = Node3D.new()
	legs_a.name = "LegsA"
	legs_a.position = Vector3(0.0, 0.0095, 0.008)
	body_pivot.add_child(legs_a)

	var legs_a_mi: MeshInstance3D = MeshInstance3D.new()
	legs_a_mi.mesh = _get_cached_mesh(variety, "legs_a", _detailed)
	legs_a_mi.material_override = mat
	legs_a.add_child(legs_a_mi)

	var legs_b: Node3D = Node3D.new()
	legs_b.name = "LegsB"
	legs_b.position = Vector3(0.0, 0.0095, 0.008)
	body_pivot.add_child(legs_b)

	var legs_b_mi: MeshInstance3D = MeshInstance3D.new()
	legs_b_mi.mesh = _get_cached_mesh(variety, "legs_b", _detailed)
	legs_b_mi.material_override = mat
	legs_b.add_child(legs_b_mi)

	return {
		"root": root,
		"body_pivot": body_pivot,
		"carapace_mi": carapace_mi,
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
	for i in range(_shrimps.size()):
		var root: Node3D = _shrimps[i].get("root") as Node3D
		if root != null and is_instance_valid(root):
			root.queue_free()
	_shrimps.clear()
	_initialized = false

# =============================================================================
# 程序化虾体几何构建 · Procedural Shrimp Mesh Builder (Detailed & Low-Poly)
# =============================================================================

func _cache_key(variety: String, part: String, detailed: bool) -> String:
	return "%s_%s_%s" % [variety, part, "hi" if detailed else "lo"]

func _get_cached_mesh(variety: String, part: String, detailed: bool) -> ArrayMesh:
	var key: String = _cache_key(variety, part, detailed)
	if not _mesh_cache.has(key):
		_build_mesh_cache_for_detail(detailed)
	return _mesh_cache[key] as ArrayMesh

func _build_mesh_cache_for_detail(detailed: bool) -> void:
	var varieties: Array[String] = ["cherry_shrimp", "crystal_shrimp"]
	for v_idx in range(varieties.size()):
		var variety: String = varieties[v_idx]
		var body_key: String = _cache_key(variety, "body", detailed)
		if not _mesh_cache.has(body_key):
			_mesh_cache[body_key] = _build_body_mesh(variety, detailed)
			_mesh_cache[_cache_key(variety, "tail", detailed)] = _build_tail_mesh(variety, detailed)
			_mesh_cache[_cache_key(variety, "ant_l", detailed)] = _build_antenna_mesh(variety, -1.0, detailed)
			_mesh_cache[_cache_key(variety, "ant_r", detailed)] = _build_antenna_mesh(variety, 1.0, detailed)
			_mesh_cache[_cache_key(variety, "legs_a", detailed)] = _build_legs_mesh(variety, 0, detailed)
			_mesh_cache[_cache_key(variety, "legs_b", detailed)] = _build_legs_mesh(variety, 1, detailed)

func _body_color_at(variety: String, u: float, radial_y: float) -> Color:
	if variety == "cherry_shrimp":
		# 极火樱花虾：背部深宝石红 + 腹侧透亮珊瑚樱花红 + 细微背线高光
		var dorsal: Color = Color(0.86, 0.06, 0.06)
		var flank: Color = Color(0.97, 0.18, 0.14)
		var belly: Color = Color(1.00, 0.36, 0.28)
		var col: Color = flank.lerp(dorsal, clampf(radial_y * 0.9, 0.0, 1.0))
		col = col.lerp(belly, clampf(-radial_y * 0.85, 0.0, 1.0))
		if radial_y > 0.72:
			col = col.lerp(Color(1.0, 0.29, 0.20), 0.35)
		return col

	# 水晶红白虾：经典深红 + 纯瓷白锐利环纹
	var crimson: Color = Color(0.86, 0.08, 0.08)
	var crimson_light: Color = Color(0.95, 0.18, 0.16)
	var porcelain: Color = Color(0.98, 0.97, 0.95)
	var porcelain_shade: Color = Color(0.90, 0.88, 0.86)
	var is_white_band: bool = (u >= 0.21 and u < 0.41) or (u >= 0.56 and u < 0.72) or (u >= 0.87)
	if is_white_band:
		return porcelain_shade.lerp(porcelain, clampf(radial_y * 0.5 + 0.55, 0.0, 1.0))
	return crimson_light.lerp(crimson, clampf(radial_y * 0.5 + 0.45, 0.0, 1.0))

func _build_body_mesh(variety: String, detailed: bool) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	# 1. 分段拱背虾身（从额角尖 z=+0.046 到尾基 z=-0.025，全长含尾扇约 0.090m）
	var rings: int = 24 if detailed else 12
	var sides: int = 12 if detailed else 6

	for i in range(rings + 1):
		var u: float = float(i) / float(rings) # 0 = 额角尖, 1 = 尾节基部
		var z: float = lerpf(0.046, -0.025, u)

		# 拱背脊椎曲线：头胸平顺，第 2 腹节微拱，尾端优雅下收
		var spine_y: float
		var rx: float
		var ry: float
		if u < 0.14:
			# 尖锐微翘额角 (Rostrum)
			var t_r: float = u / 0.14
			spine_y = lerpf(0.0195, 0.0168, t_r)
			rx = lerpf(0.0007, 0.0052, t_r)
			ry = lerpf(0.0007, 0.0056, t_r)
		elif u < 0.44:
			# 头胸甲 (Cephalothorax)
			var t_c: float = (u - 0.14) / 0.30
			spine_y = 0.0155 + 0.0018 * sin(t_c * PI)
			rx = lerpf(0.0052, 0.0096, sin(t_c * PI * 0.5))
			ry = lerpf(0.0056, 0.0102, sin(t_c * PI * 0.5))
		else:
			# 5 节拱曲腹部甲壳 (Segmented Abdomen)
			var t_a: float = (u - 0.44) / 0.56
			var arch: float = sin(t_a * PI * 0.85) * 0.0028 - t_a * t_a * 0.0068
			spine_y = 0.0166 + arch
			# 分段甲壳微微凹凸节纹
			var seg_ridge: float = 1.0 + 0.065 * sin(t_a * 5.0 * TAU)
			rx = lerpf(0.0094, 0.0044, pow(t_a, 1.15)) * seg_ridge
			ry = lerpf(0.0098, 0.0042, pow(t_a, 1.15)) * seg_ridge

		for j in range(sides + 1):
			var v: float = float(j) / float(sides)
			var ang: float = v * TAU
			var cx: float = cos(ang)
			var sy: float = sin(ang)
			# 腹侧稍平、背侧饱满圆拱
			var y_mod: float = sy * (1.0 if sy >= 0.0 else 0.78)
			var px: float = cx * rx
			var py: float = spine_y + y_mod * ry
			var n: Vector3 = Vector3(cx / maxf(rx, 0.001), sy / maxf(ry, 0.001), 0.0).normalized()
			verts.append(Vector3(px, py, z))
			norms.append(n)
			cols.append(_body_color_at(variety, u, sy))

	var stride: int = sides + 1
	for i in range(rings):
		for j in range(sides):
			var a: int = i * stride + j
			var b: int = a + 1
			var c: int = a + stride
			var d: int = c + 1
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))

	# 2. 两颗小巧黑亮眼柄与复眼
	var eye_col: Color = Color(0.025, 0.025, 0.035)
	var stalk_col: Color = Color(0.88, 0.14, 0.12) if variety == "cherry_shrimp" else Color(0.84, 0.10, 0.10)
	var eye_segs: int = 8 if detailed else 5
	for sign_x in [-1.0, 1.0]:
		var stalk_base: Vector3 = Vector3(0.0036 * sign_x, 0.0176, 0.0320)
		var eye_center: Vector3 = Vector3(0.0056 * sign_x, 0.0196, 0.0355)
		_append_tube_segment(verts, norms, cols, indices, stalk_base, eye_center, 0.0012, 0.0011, 5, stalk_col)
		_append_sphere(verts, norms, cols, indices, eye_center, Vector3(0.0021, 0.0022, 0.0024), eye_segs, eye_col)

	return _finalize_mesh(verts, norms, cols, indices)

func _build_tail_mesh(variety: String, detailed: bool) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	# 5 片扇形尾肢 (中央尾节 + 左右各两片尾扇)
	var base_col: Color = Color(0.96, 0.22, 0.18) if variety == "cherry_shrimp" else Color(0.97, 0.96, 0.94)
	var tip_col: Color = Color(1.00, 0.42, 0.34) if variety == "cherry_shrimp" else Color(0.88, 0.10, 0.10)

	var fan_angles: Array[float] = [-0.52, -0.26, 0.0, 0.26, 0.52]
	var fan_lengths: Array[float] = [0.0175, 0.0195, 0.0180, 0.0195, 0.0175]
	var fan_widths: Array[float] = [0.0036, 0.0040, 0.0034, 0.0040, 0.0036]
	var sub_steps: int = 3 if detailed else 2

	for k in range(fan_angles.size()):
		var ang: float = fan_angles[k]
		var flen: float = fan_lengths[k]
		var fw: float = fan_widths[k]
		var dir: Vector3 = Vector3(sin(ang), -0.18, -cos(ang)).normalized()
		var side: Vector3 = Vector3(cos(ang), 0.0, sin(ang)).normalized()
		var up_v: Vector3 = side.cross(dir).normalized()
		var start_idx: int = verts.size()

		for s_i in range(sub_steps + 1):
			var t: float = float(s_i) / float(sub_steps)
			var w: float = fw * sin(clampf(t * 0.85 + 0.12, 0.0, 1.0) * PI)
			var center: Vector3 = dir * (flen * t)
			var col: Color = base_col.lerp(tip_col, pow(t, 1.25))
			verts.append(center - side * w)
			norms.append(up_v)
			cols.append(col)
			verts.append(center + up_v * 0.0009)
			norms.append(up_v)
			cols.append(col.lightened(0.08))
			verts.append(center + side * w)
			norms.append(up_v)
			cols.append(col)

		for s_i in range(sub_steps):
			var r0: int = start_idx + s_i * 3
			var r1: int = r0 + 3
			indices.append_array(PackedInt32Array([
				r0, r1, r0 + 1, r0 + 1, r1, r1 + 1,
				r0 + 1, r1 + 1, r0 + 2, r0 + 2, r1 + 1, r1 + 2,
			]))

	return _finalize_mesh(verts, norms, cols, indices)

func _build_antenna_mesh(variety: String, side_sign: float, detailed: bool) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	var ant_col: Color = Color(0.98, 0.64, 0.56) if variety == "cherry_shrimp" else Color(0.98, 0.98, 0.96)
	var ant_tip: Color = Color(1.00, 0.78, 0.72) if variety == "cherry_shrimp" else Color(0.94, 0.94, 0.92)
	var sides: int = 5 if detailed else 4

	# 1. 飘逸细长主触须（先向前外展，再优雅向后弧形甩出）
	var whip_pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.007 * side_sign, 0.004, 0.016),
		Vector3(0.017 * side_sign, 0.009, 0.018),
		Vector3(0.025 * side_sign, 0.013, 0.002),
		Vector3(0.027 * side_sign, 0.015, -0.022),
		Vector3(0.024 * side_sign, 0.014, -0.044),
	]
	var whip_rads: Array[float] = [0.00095, 0.00080, 0.00068, 0.00056, 0.00044, 0.00032]
	var max_seg: int = whip_pts.size() - 1 if detailed else whip_pts.size() - 2
	for i in range(max_seg):
		var t0: float = float(i) / float(max_seg)
		_append_tube_segment(
			verts, norms, cols, indices,
			whip_pts[i], whip_pts[i + 1],
			whip_rads[i], whip_rads[i + 1],
			sides, ant_col.lerp(ant_tip, t0)
		)

	# 2. 前伸短小触角（探路小须）
	var short_pts: Array[Vector3] = [
		Vector3(0.0, 0.0005, 0.0),
		Vector3(0.0035 * side_sign, 0.0025, 0.012),
		Vector3(0.0065 * side_sign, 0.0010, 0.023),
	]
	_append_tube_segment(verts, norms, cols, indices, short_pts[0], short_pts[1], 0.00075, 0.00055, sides, ant_col)
	_append_tube_segment(verts, norms, cols, indices, short_pts[1], short_pts[2], 0.00055, 0.00034, sides, ant_tip)

	return _finalize_mesh(verts, norms, cols, indices)

func _build_legs_mesh(variety: String, group_parity: int, detailed: bool) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	var leg_upper: Color = Color(0.95, 0.24, 0.20) if variety == "cherry_shrimp" else Color(0.90, 0.16, 0.16)
	var leg_lower: Color = Color(0.99, 0.45, 0.36) if variety == "cherry_shrimp" else Color(0.96, 0.95, 0.94)
	var sides: int = 5 if detailed else 4

	# 5 对步足（位于头胸甲下方）+ 3 对游泳足（位于腹部下方），按奇偶拆入两组实现交替爬行
	var z_offsets: Array[float] = [0.020, 0.013, 0.006, -0.001, -0.008, -0.015, -0.021]
	for idx in range(z_offsets.size()):
		if idx % 2 != group_parity:
			continue
		var z_off: float = z_offsets[idx]
		var is_pleopod: bool = idx >= 4
		for sign_x in [-1.0, 1.0]:
			var hip: Vector3 = Vector3(0.0052 * sign_x, 0.0015, z_off)
			if is_pleopod:
				# 腹部游泳足较短，略向后倾
				var tip_p: Vector3 = Vector3(0.0072 * sign_x, -0.0055, z_off - 0.0045)
				_append_tube_segment(verts, norms, cols, indices, hip, tip_p, 0.00085, 0.00045, sides, leg_lower)
			else:
				# 前步足双节弯折，稳稳撑在砂面 (y ≈ -0.0095 相对 LegsPivot y=0.0095 -> 触地 y=0.0)
				var knee: Vector3 = Vector3(0.0115 * sign_x, -0.0020, z_off + 0.0025)
				var foot: Vector3 = Vector3(0.0102 * sign_x, -0.0095, z_off + 0.0045)
				_append_tube_segment(verts, norms, cols, indices, hip, knee, 0.00095, 0.00070, sides, leg_upper)
				_append_tube_segment(verts, norms, cols, indices, knee, foot, 0.00070, 0.00040, sides, leg_lower)

	return _finalize_mesh(verts, norms, cols, indices)

func _append_tube_segment(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	indices: PackedInt32Array,
	p0: Vector3,
	p1: Vector3,
	r0: float,
	r1: float,
	sides: int,
	col: Color
) -> void:
	var axis: Vector3 = p1 - p0
	if axis.length_squared() < 0.0000001:
		return
	var tangent: Vector3 = axis.normalized()
	var ref: Vector3 = Vector3.UP if absf(tangent.y) < 0.92 else Vector3.RIGHT
	var u_vec: Vector3 = tangent.cross(ref).normalized()
	var v_vec: Vector3 = tangent.cross(u_vec).normalized()
	var base: int = verts.size()

	for k in range(2):
		var c: Vector3 = p0 if k == 0 else p1
		var r: float = r0 if k == 0 else r1
		for j in range(sides + 1):
			var ang: float = (float(j) / float(sides)) * TAU
			var radial: Vector3 = u_vec * cos(ang) + v_vec * sin(ang)
			verts.append(c + radial * r)
			norms.append(radial)
			cols.append(col)

	var stride: int = sides + 1
	for j in range(sides):
		var a: int = base + j
		var b: int = a + 1
		var c_idx: int = a + stride
		var d: int = c_idx + 1
		indices.append_array(PackedInt32Array([a, c_idx, b, b, c_idx, d]))

func _append_sphere(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	indices: PackedInt32Array,
	center: Vector3,
	radii: Vector3,
	segs: int,
	col: Color
) -> void:
	var stacks: int = maxi(4, segs / 2)
	var base: int = verts.size()
	for i in range(stacks + 1):
		var phi: float = PI * (float(i) / float(stacks) - 0.5)
		var cp: float = cos(phi)
		var sp: float = sin(phi)
		for j in range(segs + 1):
			var theta: float = TAU * float(j) / float(segs)
			var n: Vector3 = Vector3(cp * cos(theta), sp, cp * sin(theta)).normalized()
			verts.append(center + Vector3(n.x * radii.x, n.y * radii.y, n.z * radii.z))
			norms.append(n)
			cols.append(col)
	var stride: int = segs + 1
	for i in range(stacks):
		for j in range(segs):
			var a: int = base + i * stride + j
			var b: int = a + 1
			var c: int = a + stride
			var d: int = c + 1
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))

func _finalize_mesh(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	indices: PackedInt32Array
) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	if verts.size() > 0 and indices.size() > 0:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
