extends RefCounted

# =============================================================================
# 通用鱼类 AI 内核 + 物种特化行为挂载系统 · Modular Fish AI
#
# 第一层（通用内核）：
#   - 统一环境感知：实时水位、深浅底砂高程（兼容方形缸 & 7字潮汐缸）、障碍物、水流、饲料
#   - 四态基础状态机：CRUISE（巡游） / FORAGE（抢食） / REST（悬停） / EVADE（避险撤离）
#   - 通用运动学：分离力、避障、边界柔顺约束、惯性转向、侧倾角与姿态更新
#
# 第二层（物种特化挂载 traits）：
#   - schooling      : Boids 紧凑/松散群游（灯鱼、孔雀鱼、邦盖天竺鲷）
#   - tidal_explorer : 涨潮主动探索浅滩、退潮感知水深变浅提前撤回深水区
#   - reef_tether    : 领地护巢与贴礁律动（小丑鱼、皇家草莓）
#   - hover_inspect  : 周期性优雅刹停悬停与水平姿态（神仙、七彩、斗鱼、娃娃鱼、马夫鱼）
#   - bottom_forage  : 贴底砂滑行与间歇俯身啄食（青蛙鱼）
#   - current_surf   : 过滤出水口逆流冲浪（灯鱼、蓝吊、黄吊）
#   - surface_cruise : 上层巡航与高积极度抢食（锦鲤、金鱼、孔雀鱼）
# =============================================================================

enum State { CRUISE, FORAGE, REST, EVADE }

const DEFAULT_PROFILE := {
	"max_bank": 0.22,
	"turn_resp": 3.0,
	"sep_radius": 0.26,
	"sep_weight": 3.0,
	"forage_radius": 1.45,
	"forage_boost": 1.38,
	"rest_chance": 0.0,
	"level_poise": false,
	"traits": [],
}

const SPECIES_PROFILES := {
	"tetra": {
		"max_bank": 0.34, "turn_resp": 4.2, "sep_radius": 0.155, "sep_weight": 6.5,
		"forage_radius": 1.35, "forage_boost": 1.42, "rest_chance": 0.0, "level_poise": false,
		"school_radius": 0.62, "coh_w": 2.2, "ali_w": 1.9, "anchor_key": "school", "anchor_w": 1.55,
		"traits": ["schooling", "current_surf", "tidal_explorer"],
	},
	"guppy": {
		"max_bank": 0.26, "turn_resp": 3.6, "sep_radius": 0.21, "sep_weight": 4.5,
		"forage_radius": 1.65, "forage_boost": 1.45, "rest_chance": 0.0, "level_poise": false,
		"school_radius": 0.72, "coh_w": 0.95, "ali_w": 0.85, "anchor_key": "guppy", "anchor_w": 0.68,
		"traits": ["schooling", "surface_cruise", "tidal_explorer"],
	},
	"clownfish": {
		"max_bank": 0.22, "turn_resp": 4.6, "sep_radius": 0.20, "sep_weight": 3.8,
		"forage_radius": 1.25, "forage_boost": 1.35, "rest_chance": 0.0, "level_poise": false,
		"tether_radius": 0.42,
		"traits": ["reef_tether", "tidal_explorer"],
	},
	"angelfish": {
		"max_bank": 0.10, "turn_resp": 2.0, "sep_radius": 0.34, "sep_weight": 2.8,
		"forage_radius": 1.30, "forage_boost": 1.25, "rest_chance": 0.55, "level_poise": true,
		"traits": ["hover_inspect"],
	},
	"discus": {
		"max_bank": 0.10, "turn_resp": 1.9, "sep_radius": 0.34, "sep_weight": 2.8,
		"forage_radius": 1.25, "forage_boost": 1.22, "rest_chance": 0.55, "level_poise": true,
		"traits": ["hover_inspect"],
	},
	"betta": {
		"max_bank": 0.14, "turn_resp": 2.1, "sep_radius": 0.32, "sep_weight": 3.2,
		"forage_radius": 1.40, "forage_boost": 1.30, "rest_chance": 0.45, "level_poise": true,
		"traits": ["hover_inspect"],
	},
	"goldfish": {
		"max_bank": 0.18, "turn_resp": 2.6, "sep_radius": 0.30, "sep_weight": 2.8,
		"forage_radius": 1.85, "forage_boost": 1.50, "rest_chance": 0.0, "level_poise": false,
		"traits": ["surface_cruise", "tidal_explorer"],
	},
	"koicarp": {
		"max_bank": 0.18, "turn_resp": 2.5, "sep_radius": 0.32, "sep_weight": 2.8,
		"forage_radius": 1.95, "forage_boost": 1.52, "rest_chance": 0.0, "level_poise": false,
		"traits": ["surface_cruise", "tidal_explorer"],
	},
	"bluetang": {
		"max_bank": 0.28, "turn_resp": 3.5, "sep_radius": 0.26, "sep_weight": 3.0,
		"forage_radius": 1.50, "forage_boost": 1.40, "rest_chance": 0.0, "level_poise": false,
		"traits": ["current_surf", "tidal_explorer"],
	},
	"yellowtang": {
		"max_bank": 0.28, "turn_resp": 3.5, "sep_radius": 0.26, "sep_weight": 3.0,
		"forage_radius": 1.50, "forage_boost": 1.40, "rest_chance": 0.0, "level_poise": false,
		"traits": ["current_surf", "tidal_explorer"],
	},
	"mandarin": {
		"max_bank": 0.16, "turn_resp": 2.8, "sep_radius": 0.22, "sep_weight": 2.8,
		"forage_radius": 1.00, "forage_boost": 1.25, "rest_chance": 0.35, "level_poise": false,
		"traits": ["bottom_forage", "hover_inspect"],
	},
	"puffer": {
		"max_bank": 0.16, "turn_resp": 3.0, "sep_radius": 0.24, "sep_weight": 3.0,
		"forage_radius": 1.55, "forage_boost": 1.40, "rest_chance": 0.50, "level_poise": true,
		"traits": ["hover_inspect", "tidal_explorer"],
	},
	"bannerfish": {
		"max_bank": 0.10, "turn_resp": 2.2, "sep_radius": 0.32, "sep_weight": 2.8,
		"forage_radius": 1.35, "forage_boost": 1.28, "rest_chance": 0.40, "level_poise": true,
		"traits": ["hover_inspect"],
	},
	"cardinal": {
		"max_bank": 0.16, "turn_resp": 2.6, "sep_radius": 0.22, "sep_weight": 3.2,
		"forage_radius": 1.30, "forage_boost": 1.30, "rest_chance": 0.45, "level_poise": true,
		"school_radius": 0.68, "coh_w": 1.0, "ali_w": 0.9, "anchor_key": "", "anchor_w": 0.0,
		"traits": ["schooling", "hover_inspect"],
	},
	"gramma": {
		"max_bank": 0.20, "turn_resp": 3.8, "sep_radius": 0.22, "sep_weight": 3.4,
		"forage_radius": 1.35, "forage_boost": 1.35, "rest_chance": 0.25, "level_poise": false,
		"tether_radius": 0.48,
		"traits": ["reef_tether"],
	},
	"danio": {
		"max_bank": 0.30, "turn_resp": 4.2, "sep_radius": 0.17, "sep_weight": 5.5,
		"forage_radius": 1.60, "forage_boost": 1.45, "rest_chance": 0.0, "level_poise": false,
		"school_radius": 0.68, "coh_w": 1.8, "ali_w": 1.6, "anchor_key": "guppy", "anchor_w": 0.85,
		"traits": ["schooling", "surface_cruise", "tidal_explorer"],
	},
	"rummynose": {
		"max_bank": 0.32, "turn_resp": 4.4, "sep_radius": 0.16, "sep_weight": 6.0,
		"forage_radius": 1.45, "forage_boost": 1.42, "rest_chance": 0.0, "level_poise": false,
		"school_radius": 0.65, "coh_w": 2.1, "ali_w": 1.8, "anchor_key": "school", "anchor_w": 1.35,
		"traits": ["schooling", "current_surf", "tidal_explorer"],
	},
	"corydoras": {
		"max_bank": 0.16, "turn_resp": 3.0, "sep_radius": 0.20, "sep_weight": 3.2,
		"forage_radius": 1.25, "forage_boost": 1.30, "rest_chance": 0.30, "level_poise": false,
		"school_radius": 0.58, "coh_w": 1.1, "ali_w": 0.9, "anchor_key": "", "anchor_w": 0.0,
		"traits": ["bottom_forage", "schooling"],
	},
	"gourami": {
		"max_bank": 0.12, "turn_resp": 2.2, "sep_radius": 0.30, "sep_weight": 2.8,
		"forage_radius": 1.45, "forage_boost": 1.30, "rest_chance": 0.50, "level_poise": true,
		"traits": ["hover_inspect", "surface_cruise"],
	},
}

func get_profile(species: String) -> Dictionary:
	return SPECIES_PROFILES.get(species, DEFAULT_PROFILE)

func init_fish(f: Dictionary) -> void:
	var profile := get_profile(String(f.get("species", "")))
	f["profile"] = profile
	f["traits"] = profile.get("traits", [])
	f["ai_state"] = State.CRUISE
	f["state_t"] = 0.0
	if not f.has("pause_t"):
		f["pause_t"] = 0.0

func has_trait(f: Dictionary, trait_name: String) -> bool:
	var traits: Array = f.get("traits", [])
	return trait_name in traits

func step(world: Node3D, dt: float) -> void:
	var fishes: Array = world.fishes
	var pellets: Array = world.pellets
	var obstacles: Array = world.obstacles
	var rng: RandomNumberGenerator = world.rng
	var is_tidal: bool = world.tidal_tank != null and world.tidal_tank.active
	var water_y: float = world.tidal_tank.water_y if is_tidal else world.water_level
	var tank_hx: float = world.tank_half_x
	var tank_hz: float = world.tank_half_z
	var drop_x: float = world.tidal_tank.DROP_X if is_tidal else 99.0
	var shelf_y: float = world.tidal_tank.SHELF_Y if is_tidal else 0.0

	for i in range(fishes.size()):
		var f: Dictionary = fishes[i]
		if not f.has("profile"):
			init_fish(f)
		var profile: Dictionary = f["profile"]
		var species: String = f["species"]
		var pos: Vector3 = f["pos"]
		var vel: Vector3 = f["vel"]
		var spd: float = float(f["base_speed"]) * float(f["speed_var"])
		var sw_ph: float = float(f["swim_phase"]) + dt * 2.0
		f["swim_phase"] = sw_ph

		var max_bank: float = float(profile.get("max_bank", 0.22))
		var turn_resp: float = float(profile.get("turn_resp", 3.0))
		var steer := Vector3.ZERO

		# --- 1. 统一环境感知：水深与安全水位判断 ---
		var local_sand_y := _sand_y(world, is_tidal, pos.x, pos.z)
		var local_depth := water_y - local_sand_y
		var shallow_danger := is_tidal and pos.x > drop_x - 0.08 and local_depth < 0.26

		# --- 2. 饲料感知（最高主动优先级，但浅滩险境优先撤离） ---
		var nearest_pellet_idx := -1
		var nearest_pd: float = float(profile.get("forage_radius", 1.45))
		if not shallow_danger:
			for pi in range(pellets.size()):
				var pp: Vector3 = pellets[pi]["pos"]
				if is_tidal and pp.x > drop_x and (water_y - _sand_y(world, true, pp.x, pp.z)) < 0.22:
					continue
				var d: float = pos.distance_to(pp)
				if d < nearest_pd:
					nearest_pd = d
					nearest_pellet_idx = pi

		# --- 3. 通用四态状态机调度 ---
		if shallow_danger:
			f["ai_state"] = State.EVADE
			# 顺着跌落沿口快速游回左侧深水安全区
			var retreat_target := Vector3(drop_x - 0.45, clampf(water_y - 0.28, 0.36, water_y - 0.14), clampf(pos.z, -tank_hz + 0.25, tank_hz - 0.25))
			var urgency := clampf((0.28 - local_depth) * 14.0, 2.2, 7.5)
			steer += (retreat_target - pos).normalized() * urgency
			spd *= 1.35
			turn_resp = maxf(turn_resp, 4.8)
		elif nearest_pellet_idx != -1:
			f["ai_state"] = State.FORAGE
			var ppos: Vector3 = pellets[nearest_pellet_idx]["pos"]
			steer += (ppos - pos).normalized() * 2.6
			spd *= float(profile.get("forage_boost", 1.38))
			if nearest_pd < 0.11:
				(pellets[nearest_pellet_idx]["node"] as Node3D).queue_free()
				pellets.remove_at(nearest_pellet_idx)
				if world.has_method("_add_ripple") and ppos.y > water_y - 0.25:
					world._add_ripple(ppos.x, ppos.z, 0.62)
		else:
			# 巡游 / 悬停状态切换
			f["pause_t"] = maxf(0.0, float(f.get("pause_t", 0.0)) - dt)
			if f["pause_t"] > 0.0 and has_trait(f, "hover_inspect"):
				f["ai_state"] = State.REST
			else:
				f["ai_state"] = State.CRUISE

			# --- 4. 挂载物种特化行为模块（Traits） ---
			var handled_primary := false

			if has_trait(f, "schooling"):
				var res := _trait_schooling(world, f, i, profile, is_tidal, water_y, drop_x)
				steer += res.steer
				spd *= res.speed_mul
				handled_primary = res.primary

			if has_trait(f, "reef_tether"):
				var res := _trait_reef_tether(world, f, profile, rng, dt, is_tidal, water_y, drop_x, shelf_y)
				steer += res.steer
				spd *= res.speed_mul
				handled_primary = true

			if has_trait(f, "bottom_forage"):
				var res := _trait_bottom_forage(world, f, rng, dt, is_tidal, water_y, drop_x)
				steer += res.steer
				spd *= res.speed_mul
				handled_primary = true

			if not handled_primary:
				steer += _base_cruise(world, f, profile, rng, dt, is_tidal, water_y, drop_x)

			if has_trait(f, "hover_inspect"):
				var hres := _trait_hover_inspect(f, profile, sw_ph)
				steer.y *= hres.y_damp
				spd *= hres.speed_mul

			if has_trait(f, "surface_cruise"):
				var pref_y := clampf(water_y - 0.28, 0.42, water_y - 0.14)
				if not (is_tidal and pos.x > drop_x and local_depth < 0.30):
					steer.y += (pref_y - pos.y) * 0.55

			if has_trait(f, "tidal_explorer") and is_tidal:
				steer += _trait_tidal_explorer(world, f, water_y, drop_x, shelf_y)

		# --- 5. 通用分离力（避免鱼群相互穿模） ---
		var sep_r: float = float(profile.get("sep_radius", 0.26))
		var sep_w: float = float(profile.get("sep_weight", 3.0))
		for j in range(fishes.size()):
			if i == j:
				continue
			var diff: Vector3 = pos - fishes[j]["pos"]
			var d := diff.length()
			if d < sep_r and d > 0.001:
				steer += diff.normalized() * (sep_r - d) * sep_w

		# --- 6. 水流耦合（含逆流冲浪特化） ---
		var current: Vector3 = world.get_water_current(pos)
		if has_trait(f, "current_surf") and current.length() > 0.06:
			steer -= current.normalized() * current.length() * 1.10
		else:
			steer += current * 0.80

		# --- 7. 玻璃壁、底砂、水面与异形缸几何安全约束 ---
		var margin := 0.22
		if pos.x < -tank_hx + margin: steer.x += (-tank_hx + margin - pos.x) * 8.0
		if pos.x >  tank_hx - margin: steer.x -= (pos.x - (tank_hx - margin)) * 8.0
		if pos.z < -tank_hz + margin: steer.z += (-tank_hz + margin - pos.z) * 8.0
		if pos.z >  tank_hz - margin: steer.z -= (pos.z - (tank_hz - margin)) * 8.0

		if is_tidal:
			var tc: Dictionary = world.tidal_tank.constrain_fish_geometry(pos, vel, steer)
			pos = tc.pos
			vel = tc.vel
			steer = tc.steer
		else:
			var min_y := maxf(0.24, local_sand_y + 0.12)
			if pos.y < min_y: steer.y += (min_y - pos.y) * 9.0
			if pos.y > water_y - 0.14: steer.y -= (pos.y - (water_y - 0.14)) * 9.0

		# --- 8. 障碍物平滑避让（石头 / 沉木 / 过滤进水管） ---
		for obs in obstacles:
			var diff: Vector3 = pos - obs["pos"]
			if obs.has("node"):
				var model: Node3D = obs.node
				if not model.is_visible_in_tree():
					continue
				diff -= model.position - model.get_meta("initial_transform").origin
			var d := diff.length()
			var safe_r: float = float(obs["r"]) + 0.12
			if d < safe_r and d > 0.001:
				steer += diff.normalized() * (safe_r - d) * 9.5

		# --- 9. 惯性速度积分、硬边界兜底与姿态渲染 ---
		var desired_vel := vel + steer * dt * 2.2
		if desired_vel.length() > 0.001:
			desired_vel = desired_vel.normalized() * spd
		var prev_dir := vel.normalized() if vel.length() > 0.001 else Vector3.FORWARD
		vel = vel.lerp(desired_vel, clampf(dt * turn_resp, 0.0, 1.0))
		pos += (vel + current * 0.30) * dt

		pos.x = clampf(pos.x, -tank_hx + 0.10, tank_hx - 0.10)
		pos.z = clampf(pos.z, -tank_hz + 0.10, tank_hz - 0.10)
		var hard_min_y := (maxf(shelf_y + 0.11, _sand_y(world, true, pos.x, pos.z) + 0.07) if (is_tidal and pos.x > drop_x - 0.05) else 0.20)
		var hard_max_y := maxf(hard_min_y + 0.02, water_y - 0.08)
		pos.y = clampf(pos.y, hard_min_y, hard_max_y)
		# 若处于浅滩且退潮水深已不足，硬把位置推回跌落沿口以防搁浅
		if is_tidal and pos.x > drop_x - 0.04 and (water_y - _sand_y(world, true, pos.x, pos.z)) < 0.12:
			pos.x = move_toward(pos.x, drop_x - 0.12, dt * 0.85)

		f["pos"] = pos
		f["vel"] = vel

		var node := f["node"] as Node3D
		node.position = pos
		var fwd := vel.normalized()
		if fwd.length() > 0.01:
			var turn_cross: float = prev_dir.cross(fwd).y
			var cur_roll: float = float(f["roll"])
			cur_roll = lerpf(cur_roll, clampf(turn_cross * 9.0, -max_bank, max_bank), clampf(dt * 4.5, 0.0, 1.0))
			f["roll"] = cur_roll
			var up_vec := Vector3(sin(cur_roll), cos(cur_roll), 0.0).normalized()
			if absf(fwd.dot(up_vec)) < 0.96:
				node.look_at(pos + fwd, up_vec)

# -----------------------------------------------------------------------------
# 内部辅助：统一底砂高度采样与通用巡游
# -----------------------------------------------------------------------------

func _sand_y(world: Node3D, is_tidal: bool, x: float, z: float) -> float:
	if is_tidal and world.tidal_tank:
		return world.tidal_tank.sand_height_at(x, z)
	if world.designer:
		return world.designer.get_sand_height_at(x, z)
	return 0.12

func _pick_safe_target(world: Node3D, f: Dictionary, rng: RandomNumberGenerator, is_tidal: bool, water_y: float, drop_x: float) -> Vector3:
	var mn: Vector3 = f["zone_min"]
	var mx: Vector3 = f["zone_max"]
	var max_x := mx.x
	var min_y := mn.y
	var max_y := minf(mx.y, water_y - 0.14)
	if is_tidal:
		# 退潮浅水不足时，只把新目标选在左侧深水区；涨潮时允许探索浅水台地
		var shallow_mid_depth: float = water_y - world.tidal_tank.shallow_sand_height(0.45, 0.0)
		if shallow_mid_depth < 0.24 or not has_trait(f, "tidal_explorer"):
			max_x = minf(max_x, drop_x - 0.22)
	var tx := rng.randf_range(minf(mn.x, max_x), max_x)
	var tz := rng.randf_range(mn.z, mx.z)
	var floor_y := _sand_y(world, is_tidal, tx, tz) + 0.16
	var lo_y := maxf(min_y, floor_y)
	var hi_y := maxf(lo_y + 0.05, max_y)
	return Vector3(tx, rng.randf_range(lo_y, hi_y), tz)

func _base_cruise(world: Node3D, f: Dictionary, profile: Dictionary, rng: RandomNumberGenerator, dt: float, is_tidal: bool, water_y: float, drop_x: float) -> Vector3:
	var pos: Vector3 = f["pos"]
	f["retarget_t"] = float(f.get("retarget_t", 0.0)) - dt
	var tgt: Vector3 = f["target"]
	var tgt_unsafe := is_tidal and tgt.x > drop_x - 0.08 and (water_y - _sand_y(world, true, tgt.x, tgt.z)) < 0.24
	if f["retarget_t"] <= 0.0 or pos.distance_to(tgt) < 0.22 or tgt_unsafe:
		f["target"] = _pick_safe_target(world, f, rng, is_tidal, water_y, drop_x)
		f["retarget_t"] = rng.randf_range(3.8, 7.2)
		var rc: float = float(profile.get("rest_chance", 0.0))
		if rc > 0.0 and rng.randf() < rc:
			f["pause_t"] = rng.randf_range(0.6, 1.8)
	var to_tgt: Vector3 = f["target"] - pos
	if to_tgt.length() > 0.001:
		return to_tgt.normalized() * 1.05
	return Vector3.ZERO

# -----------------------------------------------------------------------------
# 第二层：物种特化行为模块（Traits）
# -----------------------------------------------------------------------------

func _trait_schooling(world: Node3D, f: Dictionary, idx: int, profile: Dictionary, is_tidal: bool, water_y: float, drop_x: float) -> Dictionary:
	var fishes: Array = world.fishes
	var pos: Vector3 = f["pos"]
	var species: String = f["species"]
	var rad: float = float(profile.get("school_radius", 0.65))
	var coh := Vector3.ZERO
	var ali := Vector3.ZERO
	var cnt := 0
	for j in range(fishes.size()):
		if idx == j or fishes[j]["species"] != species:
			continue
		var d: float = pos.distance_to(fishes[j]["pos"])
		if d < rad and d > 0.001:
			coh += fishes[j]["pos"]
			ali += fishes[j]["vel"]
			cnt += 1
	var steer := Vector3.ZERO
	if cnt > 0:
		steer += (coh / float(cnt) - pos) * float(profile.get("coh_w", 1.2))
		var avg_v := ali / float(cnt)
		if avg_v.length() > 0.001:
			steer += avg_v.normalized() * float(profile.get("ali_w", 1.0))

	var anchor_key: String = String(profile.get("anchor_key", ""))
	var primary := false
	if anchor_key != "":
		primary = true
		var anchor: Vector3 = world.school_anchor if anchor_key == "school" else world.guppy_anchor
		if is_tidal:
			var shallow_depth: float = water_y - world.tidal_tank.shallow_sand_height(0.45, 0.0)
			if shallow_depth < 0.26:
				anchor.x = minf(anchor.x, drop_x - 0.45)
			anchor.y = clampf(anchor.y, 0.36, water_y - 0.18)
		steer += (anchor - pos) * float(profile.get("anchor_w", 1.0))

	var speed_mul := 1.0
	if species == "tetra":
		speed_mul = 0.88 + 0.18 * sin(world.school_time * 1.8)
	elif species == "guppy":
		speed_mul = 0.76 + 0.32 * absf(sin(float(f["swim_phase"]) * 0.65))
	return {"steer": steer, "speed_mul": speed_mul, "primary": primary}

func _trait_reef_tether(world: Node3D, f: Dictionary, profile: Dictionary, rng: RandomNumberGenerator, dt: float, is_tidal: bool, water_y: float, drop_x: float, shelf_y: float) -> Dictionary:
	var pos: Vector3 = f["pos"]
	var home: Vector3 = world.CLOWN_HOME if f["species"] == "clownfish" else f["home"]
	if is_tidal:
		# 潮汐缸中：涨潮围绕跌落沿口礁石，退潮自动移到深水沿口内侧
		var reef_y: float = world.tidal_tank.shallow_sand_height(drop_x + 0.16, 0.0)
		if water_y - reef_y > 0.24:
			home = Vector3(drop_x + 0.22, clampf(shelf_y + 0.24, shelf_y + 0.16, water_y - 0.14), 0.12)
		else:
			home = Vector3(drop_x - 0.42, clampf(water_y - 0.28, 0.36, water_y - 0.14), 0.12)
	f["retarget_t"] = float(f.get("retarget_t", 0.0)) - dt
	if f["retarget_t"] <= 0.0 or pos.distance_to(f["target"]) < 0.14:
		var off := Vector3(rng.randf_range(-0.26, 0.26), rng.randf_range(-0.10, 0.18), rng.randf_range(-0.22, 0.24))
		f["target"] = home + off
		f["retarget_t"] = rng.randf_range(1.6, 3.2)
	var steer: Vector3 = (f["target"] - pos) * 2.3
	steer.y += sin(float(f["swim_phase"]) * 2.1) * 0.45
	var tether_r: float = float(profile.get("tether_radius", 0.42))
	var hd := pos.distance_to(home)
	if hd > tether_r:
		steer += (home - pos).normalized() * (hd - tether_r) * 4.8
	var speed_mul := 0.72 + 0.35 * pow(sin(float(f["swim_phase"]) * 1.15), 2.0)
	return {"steer": steer, "speed_mul": speed_mul}

func _trait_hover_inspect(f: Dictionary, profile: Dictionary, sw_ph: float) -> Dictionary:
	var y_damp := 0.45 if bool(profile.get("level_poise", false)) else 1.0
	var speed_mul := 1.0
	if int(f.get("ai_state", State.CRUISE)) == State.REST:
		speed_mul = 0.36
	elif f["species"] in ["puffer", "cardinal", "betta"]:
		speed_mul = 0.58 + 0.42 * smoothstep(0.0, 0.6, absf(cos(sw_ph * 0.35)))
	return {"y_damp": y_damp, "speed_mul": speed_mul}

func _trait_bottom_forage(world: Node3D, f: Dictionary, rng: RandomNumberGenerator, dt: float, is_tidal: bool, water_y: float, drop_x: float) -> Dictionary:
	var pos: Vector3 = f["pos"]
	f["retarget_t"] = float(f.get("retarget_t", 0.0)) - dt
	if f["retarget_t"] <= 0.0 or pos.distance_to(f["target"]) < 0.18:
		var max_x: float = (drop_x - 0.20) if is_tidal else (float(world.tank_half_x) - 0.25)
		var tx := rng.randf_range(-world.tank_half_x + 0.25, max_x)
		var tz := rng.randf_range(-world.tank_half_z + 0.22, world.tank_half_z - 0.22)
		var sy := _sand_y(world, is_tidal, tx, tz)
		f["target"] = Vector3(tx, minf(sy + rng.randf_range(0.11, 0.20), water_y - 0.14), tz)
		f["retarget_t"] = rng.randf_range(2.6, 5.2)
		if rng.randf() < 0.45:
			f["pause_t"] = rng.randf_range(0.5, 1.3)
	var to_tgt: Vector3 = f["target"] - pos
	var steer := to_tgt.normalized() * 1.15 if to_tgt.length() > 0.001 else Vector3.ZERO
	# 间歇俯身轻啄底砂
	var peck := sin(float(f["swim_phase"]) * 1.4)
	if peck > 0.78:
		steer.y -= 0.45
	return {"steer": steer, "speed_mul": 0.78}

func _trait_tidal_explorer(world: Node3D, f: Dictionary, water_y: float, drop_x: float, shelf_y: float) -> Vector3:
	# 涨潮满水时，鼓励浅滩探索型鱼种偶尔游上右侧浅水台地觅食；落水时交给 EVADE 撤回深区
	var shallow_depth: float = water_y - world.tidal_tank.shallow_sand_height(0.55, 0.0)
	if shallow_depth < 0.30:
		return Vector3.ZERO
	var phase := sin(world.school_time * 0.22 + float(f["swim_phase"]) * 0.08)
	if phase > 0.35 and f["pos"].x < drop_x + 0.35:
		var goal := Vector3(drop_x + 0.65, clampf(shelf_y + 0.28, shelf_y + 0.16, water_y - 0.14), f["pos"].z * 0.6)
		return (goal - f["pos"]).normalized() * 0.45
	return Vector3.ZERO
