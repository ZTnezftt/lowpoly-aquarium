extends RefCounted

const Habitat = preload("res://scripts/ai/habitat.gd")
const TidalRoutes = preload("res://scripts/ai/tidal_routes.gd")
const FishMotion = preload("res://scripts/ai/fish_motion.gd")
const Species = preload("res://scripts/ai/species.gd")

# 鱼群感知、状态与目标选择。物种参数由 Species 提供，移动和姿态交给 FishMotion。
const State = FishMotion.State
const T_SCHOOLING      := 1 << 0
const T_REEF_TETHER    := 1 << 1
const T_BOTTOM_FORAGE  := 1 << 2
const T_HOVER_INSPECT  := 1 << 3
const T_SURFACE_CRUISE := 1 << 4
const T_TIDAL_EXPLORER := 1 << 5
const T_CURRENT_SURF   := 1 << 6
const SEP_CELL := 0.36
const SCHOOL_CELL := 0.72
var _motion := FishMotion.new()
var _species_ids: Dictionary = {}
var _next_species_id: int = 1
var _sep_grid: Dictionary = {}
var _school_grid: Dictionary = {}
var _sep_used: Array[int] = []
var _school_used: Array[int] = []
var _step_tick: int = 0

static func _pack_cell(cx: int, cy: int, cz: int) -> int:
	return ((cx + 64) << 14) | ((cy + 64) << 7) | (cz + 64)

static func _pack_sp_cell(sp_id: int, cx: int, cy: int, cz: int) -> int:
	return (sp_id << 21) | ((cx + 64) << 14) | ((cy + 64) << 7) | (cz + 64)

func init_fish(f: Dictionary) -> void:
	var sp: String = String(f.get("species", ""))
	var profile := Species.get_profile(sp)
	f["profile"] = profile
	var traits: Array = profile.get("traits", [])
	f["traits"] = traits
	var tmask := 0
	if "schooling" in traits: tmask |= T_SCHOOLING
	if "reef_tether" in traits: tmask |= T_REEF_TETHER
	if "bottom_forage" in traits: tmask |= T_BOTTOM_FORAGE
	if "hover_inspect" in traits: tmask |= T_HOVER_INSPECT
	if "surface_cruise" in traits: tmask |= T_SURFACE_CRUISE
	if "tidal_explorer" in traits: tmask |= T_TIDAL_EXPLORER
	if "current_surf" in traits: tmask |= T_CURRENT_SURF
	f["tmask"] = tmask
	if not _species_ids.has(sp):
		_species_ids[sp] = _next_species_id
		_next_species_id += 1
	f["sp_id"] = int(_species_ids[sp])
	f["turn_resp"] = float(profile.get("turn_resp", 3.0))
	f["max_bank"] = float(profile.get("max_bank", 0.22))
	var sr: float = float(profile.get("sep_radius", 0.26))
	f["sep_r"] = sr
	f["sep_r_sq"] = sr * sr
	f["sep_w"] = float(profile.get("sep_weight", 3.0))
	f["forage_r"] = float(profile.get("forage_radius", 1.45))
	f["forage_boost"] = float(profile.get("forage_boost", 1.38))
	f["rest_chance"] = float(profile.get("rest_chance", 0.0))
	var sch_r: float = float(profile.get("school_radius", 0.65))
	f["school_r"] = sch_r
	f["school_r_sq"] = sch_r * sch_r
	f["coh_w"] = float(profile.get("coh_w", 1.2))
	f["ali_w"] = float(profile.get("ali_w", 1.0))
	f["anchor_w"] = float(profile.get("anchor_w", 1.0))
	var ak: String = String(profile.get("anchor_key", ""))
	f["anchor_kind"] = 1 if ak == "school" else (2 if ak == "guppy" else 0)
	var rh: String = String(profile.get("swim_rhythm", "steady"))
	f["rhythm_kind"] = 1 if rh == "school_pulse" else (2 if rh == "dart_burst" else 0)
	f["level_poise"] = bool(profile.get("level_poise", false))
	f["hover_cadence"] = bool(profile.get("hover_cadence", false))
	f["benthic_forage"] = bool(profile.get("benthic_forage", false))
	f["tether_anemone"] = String(profile.get("tether_target", "reef")) == "anemone"
	f["ai_state"] = State.CRUISE
	f["state_t"] = 0.0
	f["bite_cooldown"] = 0.0
	f["reaction"] = 0.85 + 0.15 * sin(float(f.get("swim_phase",0.0)))
	if not f.has("pause_t"):
		f["pause_t"] = 0.0

func has_trait(f: Dictionary, trait_name: String) -> bool:
	var traits: Array = f.get("traits", [])
	return trait_name in traits

# Only living anemones provide a territory. Preview meshes and decorative
# coral groups are not habitats. Rebuild once per step for all clownfish.
func _collect_hosts(world: Node3D, nodes: Array, hosts: Dictionary, water: float) -> void:
	for plant in nodes:
		if not is_instance_valid(plant) or plant.is_queued_for_deletion(): continue
		if plant.get_meta("coral_kind","") != "bubble_anemone" or not plant.is_visible_in_tree(): continue
		var mesh := plant.get_node_or_null("Mesh") as MeshInstance3D
		if not mesh or not mesh.mesh: continue
		var bounds := mesh.get_aabb()
		var crown: Vector3 = world.to_local(mesh.to_global(Vector3(0,bounds.end.y,0)))
		if absf(crown.x) >= world.habitat.half_x or absf(crown.z) >= world.habitat.half_z: continue
		var floor_y: float = world.habitat.sand_y(crown.x,crown.z)
		if crown.y <= floor_y or crown.y > water-0.06 or water-floor_y < 0.28: continue
		hosts[plant.get_instance_id()] = crown


func step(world: Node3D, dt: float) -> void:
	var fishes: Array = world.fishes
	var pellets: Array = world.pellets
	var obstacles: Array = world.obstacles
	var rng: RandomNumberGenerator = world.rng
	var env: Habitat = world.habitat
	_motion.begin_step(env)
	var is_tidal := _motion.is_tidal
	var water_y := _motion.water_y
	var tank_hz := _motion.tank_hz
	var drop_x: float = Habitat.DROP_X
	var shelf_y: float = Habitat.SHELF_Y

	var ebbing: bool = env.ebbing
	var lanes := PackedFloat32Array()
	var checked_exit := false
	var hosts := {}
	if world.designer:
		_collect_hosts(world,world.designer.placed_nodes,hosts,water_y)
	if is_tidal:
		_collect_hosts(world,world.tidal_tank.coral_nodes,hosts,water_y)

	# Reuse packed-int spatial hash buckets to avoid per-frame allocations.
	for k: int in _sep_used:
		(_sep_grid[k] as Array).clear()
	_sep_used.clear()
	for k: int in _school_used:
		(_school_grid[k] as Array).clear()
	_school_used.clear()
	var n_fish := fishes.size()
	_step_tick += 1
	var stride: int = 1 if n_fish <= 80 else (2 if n_fish <= 240 else 3)
	var positions := PackedVector3Array()
	var velocities := PackedVector3Array()
	positions.resize(n_fish)
	velocities.resize(n_fish)
	var has_food: bool = (not pellets.is_empty()) or (world.food_registry != null and not world.food_registry.is_empty())
	for j in n_fish:
		var member: Dictionary = fishes[j]
		if not member.has("tmask"):
			init_fish(member)
		var mpos: Vector3 = member["pos"]
		positions[j] = mpos
		velocities[j] = member["vel"]
		var sk := _pack_cell(int(floor(mpos.x / SEP_CELL)), int(floor(mpos.y / SEP_CELL)), int(floor(mpos.z / SEP_CELL)))
		var sb = _sep_grid.get(sk)
		if sb == null:
			sb = [j]
			_sep_grid[sk] = sb
			_sep_used.append(sk)
		else:
			if (sb as Array).is_empty():
				_sep_used.append(sk)
			(sb as Array).append(j)
		if (int(member["tmask"]) & T_SCHOOLING) != 0:
			var sck := _pack_sp_cell(int(member["sp_id"]), int(floor(mpos.x / SCHOOL_CELL)), int(floor(mpos.y / SCHOOL_CELL)), int(floor(mpos.z / SCHOOL_CELL)))
			var scb = _school_grid.get(sck)
			if scb == null:
				scb = [j]
				_school_grid[sck] = scb
				_school_used.append(sck)
			else:
				if (scb as Array).is_empty():
					_school_used.append(sck)
				(scb as Array).append(j)
	var reefs := {}
	for obs in obstacles:
		if obs.get("reef",false):
			var perch: Vector3 = Vector3(obs.pos.x,obs.top,obs.pos.z)
			if perch.y < water_y-0.10 and water_y-env.sand_y(perch.x,perch.z) >= 0.28:
				reefs[obs.id] = perch

	for i in range(n_fish):
		var f: Dictionary = fishes[i]
		var profile: Dictionary = f["profile"]
		var tmask: int = int(f["tmask"])
		var pos: Vector3 = positions[i]
		var spd: float = float(f["base_speed"]) * float(f["speed_var"])
		var sw_ph: float = float(f["swim_phase"]) + dt * 2.0
		f["swim_phase"] = sw_ph

		var turn_resp: float = float(f["turn_resp"])
		var steer := Vector3.ZERO

		# --- 1. 统一环境感知：水深与安全水位判断 ---
		var local_sand_y: float = env.sand_y(pos.x, pos.z)
		var local_depth := water_y - local_sand_y
		var territorial: bool = (tmask & T_REEF_TETHER) != 0
		var shallow_danger := is_tidal and pos.x > drop_x - 0.08 and (local_depth < 0.26 or ebbing)

		# --- 2. 饲料感知（无食物时直接跳过） ---
		var sense_r: float = float(f["forage_r"])
		var best_pellet_idx := -1
		var best_pellet_dist: float = sense_r
		var best_pellet_pref: float = 0.0
		var best_pellet_score: float = -1.0
		var best_benthic: Dictionary = {}
		var best_benthic_dist: float = sense_r
		var best_benthic_pref: float = 0.0
		f.bite_cooldown = maxf(0.0, f.bite_cooldown - dt)
		if has_food and not shallow_danger and f.bite_cooldown <= 0.0:
			for pi in range(pellets.size()):
				var pellet: Dictionary = pellets[pi]
				var ftype: String = String(pellet.get("food_type", "general_pellet"))
				if not Species.can_eat(profile, ftype):
					continue
				var pref: float = Species.get_food_pref(profile, ftype)
				if pref <= 0.0:
					continue
				var pp: Vector3 = pellet["pos"]
				if is_tidal and pp.x > drop_x and (water_y - env.sand_y(pp.x, pp.z)) < 0.22:
					continue
				var d: float = pos.distance_to(pp)
				if d >= sense_r:
					continue
				# Nearby fish react to the splash first. A sinking pellet
				# gradually attracts more distant fish within their own range.
				var age: float = float(pellet.get("age", 0.0))
				if not is_tidal and d > (0.48 + age * 0.54) * f.reaction:
					continue
				var score: float = pref / (d + 0.25)
				if score > best_pellet_score:
					best_pellet_score = score
					best_pellet_idx = pi
					best_pellet_dist = d
					best_pellet_pref = pref

			if best_pellet_idx == -1 and bool(f["benthic_forage"]) and world.food_registry != null and not world.food_registry.is_empty():
				var diet: Array = Species.get_diet(profile)
				var cands: Array[Dictionary] = world.food_registry.query_candidates(pos, sense_r, diet)
				var best_b_score: float = -1.0
				for cand: Dictionary in cands:
					var ctype: String = String(cand.get("food_type", ""))
					var cpref: float = Species.get_food_pref(profile, ctype)
					if cpref <= 0.0:
						continue
					var cpos: Vector3 = cand["pos"]
					if is_tidal and cpos.x > drop_x and (water_y - env.sand_y(cpos.x, cpos.z)) < 0.22:
						continue
					var cd: float = pos.distance_to(cpos)
					var cscore: float = cpref / (cd + 0.25)
					if cscore > best_b_score:
						best_b_score = cscore
						best_benthic = cand
						best_benthic_dist = cd
						best_benthic_pref = cpref

		# --- 3. 通用四态状态机调度 ---
		if shallow_danger:
			f["benthic_nibble_t"] = 0.0
			f["ai_state"] = State.EVADE
			if not checked_exit:
				lanes = TidalRoutes.swim_lanes(world)
				checked_exit = true
			# Head toward the open water between the rocks before the shelf dries.
			var lane := pos.z
			var best_lane := INF
			for z in lanes:
				var distance := absf(pos.z-z)
				if distance < best_lane:
					lane = z
					best_lane = distance
			var retreat_target := Vector3(drop_x - 0.45, minf(water_y-0.10,local_sand_y+0.16), lane)
			if pos.x > drop_x+0.14 and absf(pos.z-lane) > 0.08:
				retreat_target.x = maxf(drop_x+0.36,pos.x-0.28)
			steer += (retreat_target - pos).normalized() * 4.5
			spd = maxf(spd*1.35,0.58 + 0.24*smoothstep(0.35,1.35,pos.x-drop_x))
			turn_resp = maxf(turn_resp, 7.0)
		elif best_pellet_idx != -1:
			f["benthic_nibble_t"] = 0.0
			f["ai_state"] = State.FORAGE
			var ppos: Vector3 = pellets[best_pellet_idx]["pos"]
			steer += (ppos - pos).normalized() * 2.6
			spd *= lerpf(0.95, float(profile.get("forage_boost", 1.38)), clampf(best_pellet_pref, 0.0, 1.0))
			if best_pellet_dist < 0.11:
				(pellets[best_pellet_idx]["node"] as Node3D).queue_free()
				pellets.remove_at(best_pellet_idx)
				if not is_tidal: f.bite_cooldown = rng.randf_range(1.2,3.0)
				if world.has_method("_add_ripple") and ppos.y > water_y - 0.25:
					world._add_ripple(ppos.x, ppos.z, 0.62)
		elif not best_benthic.is_empty():
			f["ai_state"] = State.FORAGE
			var bpos: Vector3 = best_benthic["pos"]
			var target_b := bpos + Vector3(0.0, 0.075, 0.0)
			steer += (target_b - pos).normalized() * 2.2
			spd *= lerpf(0.95, float(profile.get("forage_boost", 1.38)), clampf(best_benthic_pref, 0.0, 1.0))
			var horiz_b: float = Vector2(pos.x - bpos.x, pos.z - bpos.z).length()
			if horiz_b <= 0.12 and absf(pos.y - bpos.y) <= 0.14:
				var nibble_t: float = float(f.get("benthic_nibble_t", 0.0)) + dt
				f["benthic_nibble_t"] = nibble_t
				spd *= 0.25
				if nibble_t >= 2.2:
					var diet_b: Array = Species.get_diet(profile)
					var fid_b: int = int(best_benthic["id"])
					world.food_registry.consume_portion(world, fid_b, pos, 0.13, diet_b)
					f["benthic_nibble_t"] = 0.0
					f.bite_cooldown = rng.randf_range(3.2, 4.8)
			else:
				f["benthic_nibble_t"] = 0.0
		else:
			f["benthic_nibble_t"] = 0.0
			# 巡游 / 悬停状态切换
			f["pause_t"] = maxf(0.0, float(f.get("pause_t", 0.0)) - dt)
			if f["pause_t"] > 0.0 and (tmask & T_HOVER_INSPECT) != 0:
				f["ai_state"] = State.REST
			else:
				f["ai_state"] = State.CRUISE

			# --- 4. 挂载物种特化行为模块（Traits） ---
			var handled_primary := false
			var refresh_neighbors: bool = stride == 1 or ((i + _step_tick) % stride == 0) or not f.has("sep_steer")

			if (tmask & T_SCHOOLING) != 0:
				if refresh_neighbors or not f.has("school_steer"):
					var res := _trait_schooling(world, f, i, positions, velocities, _school_grid, is_tidal, water_y, drop_x)
					f["school_steer"] = res.steer
					f["school_mul"] = res.speed_mul
					f["school_primary"] = res.primary
					steer += res.steer
					spd *= res.speed_mul
					handled_primary = res.primary
				else:
					var cached_s: Vector3 = f["school_steer"]
					steer += cached_s * (0.25 if float(f.get("detour_t", 0.0)) > 0.0 else 1.0)
					spd *= float(f["school_mul"])
					handled_primary = bool(f["school_primary"])

			if territorial:
				var patrol := _reef_patrol(world,f,rng,dt,hosts if bool(f["tether_anemone"]) else reefs,is_tidal,water_y,drop_x)
				steer += patrol.steer
				spd *= patrol.speed_mul
				handled_primary = true
			if (tmask & T_BOTTOM_FORAGE) != 0:
				var res := _trait_bottom_forage(world, f, rng, dt, is_tidal, water_y, drop_x)
				steer += res.steer
				spd *= res.speed_mul
				handled_primary = true

			if not handled_primary:
				steer += _base_cruise(world, f, profile, rng, dt, is_tidal, water_y, drop_x)

			if (tmask & T_HOVER_INSPECT) != 0:
				var hres := _trait_hover_inspect(f, sw_ph)
				steer.y *= hres.y_damp
				spd *= hres.speed_mul

			if (tmask & T_SURFACE_CRUISE) != 0:
				var pref_y := clampf(water_y - 0.28, 0.42, water_y - 0.14)
				if not (is_tidal and pos.x > drop_x and local_depth < 0.30):
					steer.y += (pref_y - pos.y) * 0.55

			if (tmask & T_TIDAL_EXPLORER) != 0 and is_tidal and not territorial:
				steer += _trait_tidal_explorer(world, f, water_y, drop_x, shelf_y)

		var refresh_sep_now: bool = stride == 1 or ((i + _step_tick) % stride == 0) or not f.has("sep_steer")
		_motion.advance(world, f, i, positions, _sep_grid, tmask, steer, spd, turn_resp, local_sand_y, dt, refresh_sep_now)
		positions[i] = f.pos
		velocities[i] = f.vel


# -----------------------------------------------------------------------------
# 内部辅助：统一底砂高度采样与通用巡游
# -----------------------------------------------------------------------------

func _pick_safe_target(world: Node3D, f: Dictionary, rng: RandomNumberGenerator, is_tidal: bool, water_y: float, drop_x: float) -> Vector3:
	var mn: Vector3 = f["zone_min"]
	var mx: Vector3 = f["zone_max"]
	var min_x := maxf(mn.x, -world.habitat.half_x + 0.18)
	var max_x := minf(mx.x, world.habitat.half_x - 0.18)
	var min_z := maxf(mn.z, -world.habitat.half_z + 0.18)
	var max_z := minf(mx.z, world.habitat.half_z - 0.18)
	var min_y := mn.y
	var max_y := minf(mx.y, water_y - 0.14)
	if is_tidal:
		# 退潮浅水不足时，只把新目标选在左侧深水区；涨潮时允许探索浅水台地
		var shallow_mid_depth: float = water_y - world.habitat.sand_y(0.45, 0.0)
		if shallow_mid_depth < 0.24 or not has_trait(f, "tidal_explorer"):
			max_x = minf(max_x, drop_x - 0.22)
	var best_pt := Vector3.ZERO
	var best_pen := INF
	for _attempt in 8:
		var tx := rng.randf_range(minf(min_x, max_x), max_x)
		var tz := rng.randf_range(minf(min_z, max_z), max_z)
		var floor_y: float = world.habitat.sand_y(tx, tz) + 0.16
		var hi_y := minf(water_y - 0.14, maxf(floor_y + 0.05, max_y))
		var lo_y := minf(hi_y, maxf(min_y, floor_y))
		var cand := Vector3(tx, rng.randf_range(lo_y, hi_y), tz)
		var pen: float = world.hardscape.push(cand, 0.14).length()
		if pen < best_pen:
			best_pen = pen
			best_pt = cand
			if pen == 0.0:
				break
	return best_pt

func _base_cruise(world: Node3D, f: Dictionary, profile: Dictionary, rng: RandomNumberGenerator, dt: float, is_tidal: bool, water_y: float, drop_x: float) -> Vector3:
	var pos: Vector3 = f["pos"]
	f["retarget_t"] = float(f.get("retarget_t", 0.0)) - dt
	var tgt: Vector3 = f["target"]
	var tgt_unsafe: bool = is_tidal and tgt.x > drop_x - 0.08 and (water_y - world.habitat.sand_y(tgt.x, tgt.z)) < 0.24
	if f["retarget_t"] <= 0.0 or pos.distance_to(tgt) < 0.22 or tgt_unsafe or tgt.y > water_y - 0.13:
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

func _trait_schooling(world: Node3D, f: Dictionary, idx: int, positions: PackedVector3Array, velocities: PackedVector3Array, school_grid: Dictionary, is_tidal: bool, water_y: float, drop_x: float) -> Dictionary:
	var pos: Vector3 = positions[idx]
	var sp_id: int = int(f["sp_id"])
	var rad: float = float(f["school_r"])
	var rad_sq: float = float(f["school_r_sq"])
	var coh := Vector3.ZERO
	var ali := Vector3.ZERO
	var cnt := 0
	var x0 := int(floor((pos.x - rad) / SCHOOL_CELL)) + 64
	var x1 := int(floor((pos.x + rad) / SCHOOL_CELL)) + 64
	var y0 := int(floor((pos.y - rad) / SCHOOL_CELL)) + 64
	var y1 := int(floor((pos.y + rad) / SCHOOL_CELL)) + 64
	var z0 := int(floor((pos.z - rad) / SCHOOL_CELL)) + 64
	var z1 := int(floor((pos.z + rad) / SCHOOL_CELL)) + 64
	var sp_key := sp_id << 21
	for cx in range(x0, x1 + 1):
		if cnt >= 12: break
		var kx := sp_key | (cx << 14)
		for cy in range(y0, y1 + 1):
			if cnt >= 12: break
			var kxy := kx | (cy << 7)
			for cz in range(z0, z1 + 1):
				var bucket = school_grid.get(kxy | cz)
				if bucket == null: continue
				for j: int in bucket:
					if j == idx:
						continue
					var opos: Vector3 = positions[j]
					var d_sq := pos.distance_squared_to(opos)
					if d_sq < rad_sq and d_sq > 0.000001:
						coh += opos
						ali += velocities[j]
						cnt += 1
						if cnt >= 12: break
				if cnt >= 12: break
	var detouring := float(f.get("detour_t", 0.0)) > 0.0
	var pull_scale := 0.25 if detouring else 1.0
	var steer := Vector3.ZERO
	if cnt > 0:
		var inv_cnt := 1.0 / float(cnt)
		steer += ((coh * inv_cnt) - pos).limit_length(0.55) * float(f["coh_w"]) * pull_scale
		var avg_v := ali * inv_cnt
		if avg_v.length_squared() > 0.000001:
			steer += avg_v.normalized() * float(f["ali_w"]) * (0.5 if detouring else 1.0)

	var anchor_kind: int = int(f["anchor_kind"])
	var primary := false
	if anchor_kind != 0:
		primary = true
		var anchor: Vector3 = world.school_anchor if anchor_kind == 1 else world.guppy_anchor
		if is_tidal:
			var shallow_depth: float = water_y - world.habitat.sand_y(0.45, 0.0)
			if shallow_depth < 0.26:
				anchor.x = minf(anchor.x, drop_x - 0.45)
			anchor.y = clampf(anchor.y, 0.36, water_y - 0.18)
		steer += (anchor - pos).limit_length(0.85) * float(f["anchor_w"]) * pull_scale

	var speed_mul := 1.0
	var rhythm_kind: int = int(f["rhythm_kind"])
	if rhythm_kind == 1:
		speed_mul = 0.90 + 0.11 * sin(world.school_time * 1.8) + 0.08 * sin(float(f["swim_phase"]) * 0.82)
	elif rhythm_kind == 2:
		speed_mul = 0.76 + 0.32 * absf(sin(float(f["swim_phase"]) * 0.65))
	return {"steer": steer, "speed_mul": speed_mul, "primary": primary}

# Without a host, roam the open tank. Otherwise patrol the real habitat. Pick reachable
# destinations once per leg, accounting for the current tank and moved rocks.
func _reef_patrol(world: Node3D, f: Dictionary, rng: RandomNumberGenerator, dt: float,
		hosts: Dictionary, tidal: bool, water: float, drop_x: float) -> Dictionary:
	var pos: Vector3 = f.pos
	var vel: Vector3 = f.vel
	var goal: Vector3 = f.target
	var host_id: int = f.get("host_id",0)
	var old_home: Vector3 = f.get("host_position",Vector3.ZERO)
	var nearest_host := INF
	var selected := 0
	for id in hosts:
		var distance := pos.distance_to(hosts[id])
		if id == host_id: distance -= 0.25 # Avoid alternating between two nearby hosts.
		if distance < nearest_host:
			nearest_host = distance
			selected = id
	var home: Vector3 = hosts.get(selected,Vector3.ZERO)
	var free := selected == 0
	var changed: bool = f.get("tank_size") != Vector3(world.habitat.half_x,water,world.habitat.half_z) and not tidal
	changed = changed or selected != host_id or old_home.distance_to(home) > 0.025 or f.get("tidal",tidal) != tidal
	if changed:
		f.erase("reef_time")
		f.reef_hold = false
	f.tank_size = Vector3(world.habitat.half_x,water,world.habitat.half_z)
	f.host_id = selected
	f.host_position = home
	f.tidal = tidal
	var remaining := float(f.get("reef_time", 0.0)) - dt
	var holding := bool(f.get("reef_hold", false))
	# Abandon a missed waypoint before the fish circles it.
	var missed := float(f.get("reef_turn",0.0)) >= 2.85
	if not holding and f.has("reef_time") and (pos.distance_to(goal) < 0.095 or remaining <= 0.0 or missed):
		holding = true
		remaining = rng.randf_range(0.45, 1.65)
		goal = pos
	if remaining <= 0.0:
		holding = false
		f.reef_turn = 0.0
		var x_limit: float = world.habitat.half_x - 0.24
		var z_limit: float = world.habitat.half_z - 0.23
		var max_x := x_limit
		if tidal and water - world.habitat.sand_y(drop_x+0.2,0) < 0.30:
			max_x = drop_x - 0.24
		var best := -INF
		for attempt in 12:
			var point: Vector3
			if free:
				point = Vector3(rng.randf_range(-x_limit,max_x),rng.randf_range(0.28,water-0.16),rng.randf_range(-z_limit,z_limit))
			else:
				point = home + Vector3(rng.randf_range(-0.42,0.42),rng.randf_range(-0.04,0.28),rng.randf_range(-0.35,0.35))
				point.x = clampf(point.x,-x_limit,max_x)
				point.z = clampf(point.z,-z_limit,z_limit)
			var floor_y: float = world.habitat.sand_y(point.x,point.z)
			if floor_y + 0.29 > water: continue
			point.y = clampf(point.y,floor_y+0.14,water-0.14)
			var leg := point - pos
			var score := minf(leg.length(),1.15 if free else 0.48) + 0.14 * vel.normalized().dot(leg.normalized())
			score -= absf(leg.y)*(0.20 if free else 0.55)
			score -= 16.0 * world.hardscape.push(point,0.13).length()
			for fraction in [0.25,0.5,0.75]:
				score -= 4.0 * world.hardscape.push(pos.lerp(point,fraction),0.10).length()
			for other in world.fishes:
				if other.species == f.species and other.node != f.node:
					score -= maxf(0.0,0.25-point.distance_to(other.target))
			if score > best:
				best = score
				goal = point
		remaining = clampf(pos.distance_to(goal)/float(f.base_speed)+1.5,2.4,10.0 if free else 5.8)
	f.reef_hold = holding
	f.reef_time = remaining
	f.target = goal
	if holding:
		f.ai_state = State.REST
		return {"steer":Vector3.ZERO,"speed_mul":0.0}
	var delta := goal-pos
	var pace := lerpf(0.18,0.94,smoothstep(0.08,0.36,delta.length()))
	return {"steer":delta.normalized()*1.12,"speed_mul":pace}


func _trait_hover_inspect(f: Dictionary, sw_ph: float) -> Dictionary:
	var y_damp := 0.45 if bool(f["level_poise"]) else 1.0
	var speed_mul := 1.0
	if int(f.get("ai_state", State.CRUISE)) == State.REST:
		speed_mul = 0.36
	elif bool(f["hover_cadence"]):
		speed_mul = 0.58 + 0.42 * smoothstep(0.0, 0.6, absf(cos(sw_ph * 0.35)))
	return {"y_damp": y_damp, "speed_mul": speed_mul}

func _trait_bottom_forage(world: Node3D, f: Dictionary, rng: RandomNumberGenerator, dt: float, is_tidal: bool, water_y: float, drop_x: float) -> Dictionary:
	var pos: Vector3 = f["pos"]
	f["retarget_t"] = float(f.get("retarget_t", 0.0)) - dt
	if f["retarget_t"] <= 0.0 or pos.distance_to(f["target"]) < 0.18:
		var max_x: float = (drop_x - 0.20) if is_tidal else (float(world.habitat.half_x) - 0.25)
		var best_pt: Vector3 = f["target"]
		var best_pen := INF
		for _attempt in 8:
			var tx := rng.randf_range(-world.habitat.half_x + 0.25, max_x)
			var tz := rng.randf_range(-world.habitat.half_z + 0.22, world.habitat.half_z - 0.22)
			var sy: float = world.habitat.sand_y(tx, tz)
			var cand := Vector3(tx, minf(sy + rng.randf_range(0.11, 0.20), water_y - 0.14), tz)
			var pen: float = world.hardscape.push(cand, 0.12).length()
			if pen < best_pen:
				best_pen = pen
				best_pt = cand
				if pen == 0.0:
					break
		f["target"] = best_pt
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
	var shallow_depth: float = water_y - world.habitat.sand_y(0.55, 0.0)
	if shallow_depth < 0.30:
		return Vector3.ZERO
	var phase := sin(world.school_time * 0.22 + float(f["swim_phase"]) * 0.08)
	if phase > 0.35 and f["pos"].x < drop_x + 0.35:
		var goal := Vector3(drop_x + 0.65, clampf(shelf_y + 0.28, shelf_y + 0.16, water_y - 0.14), f["pos"].z * 0.6)
		return (goal - f["pos"]).normalized() * 0.45
	return Vector3.ZERO
