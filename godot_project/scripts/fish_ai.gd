extends RefCounted

const Habitat = preload("res://scripts/ai/habitat.gd")
const TidalRoutes = preload("res://scripts/ai/tidal_routes.gd")
const FishMotion = preload("res://scripts/ai/fish_motion.gd")
const Species = preload("res://scripts/ai/species.gd")
const Hunger = preload("res://scripts/ai/hunger.gd")

# 鱼群感知、状态与目标选择。物种参数由 Species 提供，移动和姿态交给 FishMotion。
const State = FishMotion.State
const T_SCHOOLING      := 1 << 0
const T_REEF_TETHER    := 1 << 1
const T_BOTTOM_FORAGE  := 1 << 2
const T_HOVER_INSPECT  := 1 << 3
const T_SURFACE_CRUISE := 1 << 4
const T_TIDAL_EXPLORER := 1 << 5
const T_CURRENT_SURF   := 1 << 6
# Schooling uses a shorter, firmer repulsion zone so fish can turn together
# without applying the full force of a tightly packed group at long range.
const SCHOOL_SEP_RADIUS_SCALE := 0.82
const SCHOOL_SEP_WEIGHT_SCALE := 3.0
var _neighbors := preload("res://scripts/ai/fish_neighbors.gd").new()
var _motion := FishMotion.new()
var _species_ids: Dictionary = {}
var _next_species_id: int = 1
var _step_tick: int = 0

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
	var schooling := (tmask & T_SCHOOLING) != 0
	f["sep_r"] = sr * (SCHOOL_SEP_RADIUS_SCALE if schooling else 1.0)
	f["sep_w"] = float(profile.get("sep_weight", 3.0)) * (SCHOOL_SEP_WEIGHT_SCALE if schooling else 1.0)
	f["forage_r"] = float(profile.get("forage_radius", 1.45))
	f["forage_boost"] = float(profile.get("forage_boost", 1.38))
	f["rest_chance"] = float(profile.get("rest_chance", 0.0))
	var sch_r: float = float(profile.get("school_radius", 0.65))
	f["school_r"] = sch_r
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
	f["benthic_food_id"] = -1
	f["benthic_nibble_t"] = 0.0
	f["eat_anim_t"] = 0.0
	f["chew_t"] = 0.0
	f["reaction"] = 0.85 + 0.15 * sin(float(f.get("swim_phase",0.0)))
	Hunger.init_agent(f, profile)
	f["hunger"] = clampf(0.56 + 0.14 * sin(float(f.get("swim_phase", 0.0)) * 1.7), 0.38, 0.76)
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
	_motion.begin_step(env, world.hardscape)
	var is_tidal := _motion.is_tidal
	var water_y := _motion.water_y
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

	var n_fish := fishes.size()
	_step_tick += 1
	# Only neighbor forces are staggered. Use the current anchor, speed and detour every step.
	var stride := 1 if n_fish <= 80 else (2 if n_fish <= 240 else 3)
	var mid_anchor: Vector3 = world.school_anchor
	var upper_anchor: Vector3 = world.guppy_anchor
	if is_tidal:
		if ebbing or env.depth(0.45, 0.0) < 0.26:
			mid_anchor.x = minf(mid_anchor.x, drop_x - 0.45)
			upper_anchor.x = minf(upper_anchor.x, drop_x - 0.45)
		mid_anchor.y = clampf(mid_anchor.y, 0.36, water_y - 0.18)
		upper_anchor.y = clampf(upper_anchor.y, 0.36, water_y - 0.18)
	var pulse := 0.90 + 0.11 * sin(world.school_time * 1.8)
	var has_food: bool = (not pellets.is_empty()) or (world.food_registry != null and not world.food_registry.is_empty())
	_neighbors.begin(n_fish)
	for j in n_fish:
		var member: Dictionary = fishes[j]
		if not member.has("tmask"):
			init_fish(member)
		var school := int(member.sp_id) if (int(member.tmask) & T_SCHOOLING) != 0 else 0
		_neighbors.add(j, member.pos, member.vel, school)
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
		var pos: Vector3 = f.pos
		var refresh := stride == 1 or (i + _step_tick) % stride == 0 or not f.has("sep_steer")
		var returning: bool = f.ai_state == State.FORAGE or f.ai_state == State.EVADE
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

		# --- 2. 统一饥饿演化 & 饲料感知（饱足或无食物时直接跳过） ---
		Hunger.tick(f, dt)
		var hunger_urg: float = Hunger.urgency(f)
		var sense_r: float = float(f["forage_r"]) * lerpf(0.85, 1.25, clampf(float(f.get("hunger", 0.5)), 0.0, 1.0))
		var best_pellet_idx := -1
		var best_pellet_dist: float = sense_r
		var best_pellet_pref: float = 0.0
		var best_pellet_score: float = -1.0
		var best_benthic: Dictionary = {}
		var best_benthic_pref: float = 0.0
		f.bite_cooldown = maxf(0.0, f.bite_cooldown - dt)
		f["eat_anim_t"] = maxf(0.0, float(f.get("eat_anim_t", 0.0)) - dt)
		f["chew_t"] = maxf(0.0, float(f.get("chew_t", 0.0)) - dt)
		# Pecks animate every third of a second during one continuous bite.
		# Only the animation after a completed meal should suspend sensing.
		var nibbling := float(f.benthic_nibble_t) > 0.0
		var bite_reach := maxf(0.115, float(profile.get("body_radius",0.05)) + 0.075)
		if has_food and not shallow_danger and f.bite_cooldown <= 0.0 and (nibbling or f.eat_anim_t <= 0.0):
			for pi in range(pellets.size()):
				var pellet: Dictionary = pellets[pi]
				if bool(pellet.get("shrinking", false)):
					continue
				var ftype: String = String(pellet.get("food_type", "general_pellet"))
				if not Species.can_eat(profile, ftype):
					continue
				var pref: float = Species.get_food_pref(profile, ftype)
				if not Hunger.wants_food(f, pref):
					continue
				var pp: Vector3 = pellet["pos"]
				if is_tidal and pp.x >= drop_x and (ebbing or env.depth(pp.x,pp.z) < 0.26):
					continue
				var d: float = pos.distance_to(pp)
				if d >= sense_r:
					continue
				# Nearby fish react to the splash first. A sinking pellet
				# gradually attracts more distant fish within their own range.
				var age: float = float(pellet.get("age", 0.0))
				if not is_tidal and d > (0.55 + age * 0.62) * f.reaction * hunger_urg:
					continue
				if d < bite_reach and not world.hardscape.segment_clear(pos,pp,0.018,0.03):
					continue
				var score: float = (pref * hunger_urg) / (d + 0.22)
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
					if not Hunger.wants_food(f, cpref):
						continue
					var cpos: Vector3 = cand["pos"]
					if is_tidal and cpos.x >= drop_x and (ebbing or env.depth(cpos.x,cpos.z) < 0.26):
						continue
					var cd: float = pos.distance_to(cpos)
					if cd < 0.21 and not world.food_registry.bite_clear(world, pos, cpos):
						continue
					var cscore: float = (cpref * hunger_urg) / (cd + 0.25)
					if cscore > best_b_score:
						best_b_score = cscore
						best_benthic = cand
						best_benthic_pref = cpref

		# Never transfer partial progress to a different portion or another site.
		var food_id := int(best_benthic.get("id",-1))
		if food_id != int(f.benthic_food_id):
			f.benthic_food_id = food_id
			f.benthic_nibble_t = 0.0

		# --- 3. 通用四态状态机调度 ---
		if shallow_danger:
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
			f["ai_state"] = State.FORAGE
			var ppos: Vector3 = pellets[best_pellet_idx]["pos"]
			steer += (ppos - pos).normalized() * (2.6 + 0.8 * hunger_urg)
			var approach_damp := lerpf(0.48, 1.0, clampf(best_pellet_dist / 0.24, 0.0, 1.0))
			spd *= lerpf(1.0, float(profile.get("forage_boost", 1.38)) * clampf(hunger_urg, 0.85, 1.28), clampf(best_pellet_pref, 0.0, 1.0)) * approach_damp
			turn_resp = maxf(turn_resp, 5.8)
			if best_pellet_dist < bite_reach:
				var p_item: Dictionary = pellets[best_pellet_idx]
				p_item["shrinking"] = true
				p_item["shrink_t"] = 0.28
				p_item["shrink_dur"] = 0.28
				p_item["mouth_pos"] = pos + (ppos - pos).normalized() * 0.03
				Hunger.on_eat(f, 0.85 + 0.30 * best_pellet_pref)
				f["eat_anim_t"] = 0.48
				f["chew_t"] = 0.80
				if not is_tidal: f.bite_cooldown = rng.randf_range(2.2, 3.8)
				if world.has_method("_add_ripple") and ppos.y > water_y - 0.30:
					world._add_ripple(ppos.x, ppos.z, 0.72)
		elif not best_benthic.is_empty():
			f["ai_state"] = State.FORAGE
			var bpos: Vector3 = best_benthic["pos"]
			var target_b := bpos + Vector3(0.0, 0.075, 0.0)
			steer += (target_b - pos).normalized() * (2.2 + 0.5 * hunger_urg)
			spd *= lerpf(0.95, float(profile.get("forage_boost", 1.38)), clampf(best_benthic_pref, 0.0, 1.0))
			turn_resp = maxf(turn_resp, 5.0)
			var horiz_b: float = Vector2(pos.x - bpos.x, pos.z - bpos.z).length()
			if horiz_b <= 0.13 and absf(pos.y-bpos.y) <= 0.15 and env.zone_of_x(pos.x) == best_benthic.zone:
				var nibble_t: float = float(f.get("benthic_nibble_t", 0.0)) + dt
				f["benthic_nibble_t"] = nibble_t
				spd *= 0.22
				if int(nibble_t * 3.0) != int((nibble_t - dt) * 3.0):
					f["eat_anim_t"] = 0.32
				if nibble_t >= 2.2:
					var diet_b: Array = Species.get_diet(profile)
					var res_b: Dictionary = world.food_registry.consume_portion(world, food_id, pos, 0.14, diet_b)
					if bool(res_b.get("ok", false)):
						Hunger.on_eat(f, 0.90)
						f["eat_anim_t"] = 0.45
						f["chew_t"] = 0.75
						f.bite_cooldown = rng.randf_range(2.6, 4.2)
					f["benthic_nibble_t"] = 0.0
			else:
				f["benthic_nibble_t"] = 0.0
		else:
			if float(f.get("chew_t", 0.0)) > 0.0:
				spd *= 0.42
			# 巡游 / 悬停状态切换
			f["pause_t"] = maxf(0.0, float(f.get("pause_t", 0.0)) - dt)
			if f["pause_t"] > 0.0 and (tmask & T_HOVER_INSPECT) != 0:
				f["ai_state"] = State.REST
			else:
				f["ai_state"] = State.CRUISE

			# --- 4. 挂载物种特化行为模块（Traits） ---
			var handled_primary := false

			if (tmask & T_SCHOOLING) != 0:
				if refresh or returning or not f.has("school_steer"):
					f.school_steer = _neighbors.flock(i, f.sp_id, f.school_r, f.coh_w, f.ali_w)
				var pull := 0.25 if float(f.get("detour_t", 0.0)) > 0.0 else 1.0
				steer += (f.school_steer as Vector3) * pull
				if f.anchor_kind != 0:
					var anchor := mid_anchor if f.anchor_kind == 1 else upper_anchor
					steer += (anchor - pos).limit_length(0.85) * float(f.anchor_w) * pull
					handled_primary = true
				if f.rhythm_kind == 1:
					spd *= pulse + 0.08 * sin(sw_ph * 0.82)
				elif f.rhythm_kind == 2:
					spd *= 0.76 + 0.32 * absf(sin(sw_ph * 0.65))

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

		# --- 5. Avoid all nearby fish, including other species and foragers. ---
		if refresh:
			f.sep_steer = _neighbors.separation(i, f.sep_r, f.sep_w, _step_tick / stride)
		steer += f.sep_steer as Vector3
		_motion.advance(world, f, i, tmask, steer, spd, turn_resp, local_sand_y, dt)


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
		if world.habitat.ebbing or shallow_mid_depth < 0.26 or not has_trait(f, "tidal_explorer"):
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
	var tgt_unsafe: bool = is_tidal and tgt.x > drop_x - 0.08 and (world.habitat.ebbing or world.habitat.depth(tgt.x, tgt.z) < 0.26)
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
	if changed or (tidal and world.habitat.ebbing and goal.x > drop_x - 0.08):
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
		if tidal and (world.habitat.ebbing or world.habitat.depth(drop_x+0.2,0) < 0.30):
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
	if world.habitat.ebbing or shallow_depth < 0.30:
		return Vector3.ZERO
	var phase := sin(world.school_time * 0.22 + float(f["swim_phase"]) * 0.08)
	if phase > 0.35 and f["pos"].x < drop_x + 0.35:
		var goal := Vector3(drop_x + 0.65, clampf(shelf_y + 0.28, shelf_y + 0.16, water_y - 0.14), f["pos"].z * 0.6)
		return (goal - f["pos"]).normalized() * 0.45
	return Vector3.ZERO
