extends RefCounted

const Habitat = preload("res://scripts/ai/habitat.gd")
const TidalRoutes = preload("res://scripts/ai/tidal_routes.gd")
const FishMotion = preload("res://scripts/ai/fish_motion.gd")
const Species = preload("res://scripts/ai/species.gd")

# 鱼群感知、状态与目标选择。物种参数由 Species 提供，移动和姿态交给 FishMotion。
const State = FishMotion.State
var _motion := FishMotion.new()

func init_fish(f: Dictionary) -> void:
	var profile := Species.get_profile(String(f.get("species", "")))
	f["profile"] = profile
	f["traits"] = profile.get("traits", [])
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

	# Rebuild each tick so editing and spawning take effect immediately.
	# Preserve iteration order and sequential position updates.
	var schools := {}
	var positions := PackedVector3Array()
	positions.resize(fishes.size())
	for j in fishes.size():
		var member: Dictionary = fishes[j]
		positions[j] = member["pos"]
		var key: String = member["species"]
		if not schools.has(key):
			schools[key] = []
		schools[key].append(j)
	var reefs := {}
	for obs in obstacles:
		if obs.get("reef",false):
			var perch: Vector3 = Vector3(obs.pos.x,obs.top,obs.pos.z)
			if perch.y < water_y-0.10 and water_y-env.sand_y(perch.x,perch.z) >= 0.28:
				reefs[obs.id] = perch

	for i in range(fishes.size()):
		var f: Dictionary = fishes[i]
		if not f.has("profile"):
			init_fish(f)
		var profile: Dictionary = f["profile"]
		var species: String = f["species"]
		var pos: Vector3 = f["pos"]
		var spd: float = float(f["base_speed"]) * float(f["speed_var"])
		var sw_ph: float = float(f["swim_phase"]) + dt * 2.0
		f["swim_phase"] = sw_ph

		var turn_resp: float = float(profile.get("turn_resp", 3.0))
		var steer := Vector3.ZERO

		# --- 1. 统一环境感知：水深与安全水位判断 ---
		var local_sand_y: float = env.sand_y(pos.x, pos.z)
		var local_depth := water_y - local_sand_y
		var territorial := has_trait(f,"reef_tether")
		var shallow_danger := is_tidal and pos.x > drop_x - 0.08 and (local_depth < 0.26 or ebbing)

		# --- 2. 饲料感知（最高主动优先级，但浅滩险境优先撤离） ---
		var nearest_pellet_idx := -1
		var nearest_pd: float = float(profile.get("forage_radius", 1.45))
		f.bite_cooldown = maxf(0.0, f.bite_cooldown - dt)
		if not shallow_danger and f.bite_cooldown <= 0.0:
			for pi in range(pellets.size()):
				var pp: Vector3 = pellets[pi]["pos"]
				if is_tidal and pp.x > drop_x and (water_y - env.sand_y(pp.x, pp.z)) < 0.22:
					continue
				var d: float = pos.distance_to(pp)
				# Nearby fish react to the splash first. A sinking pellet
				# gradually attracts more distant fish within their own range.
				var age: float = pellets[pi].get("age",0.0)
				if not is_tidal and d > (0.48 + age*0.54)*f.reaction: continue
				if d < nearest_pd:
					nearest_pd = d
					nearest_pellet_idx = pi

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
		elif nearest_pellet_idx != -1:
			f["ai_state"] = State.FORAGE
			var ppos: Vector3 = pellets[nearest_pellet_idx]["pos"]
			steer += (ppos - pos).normalized() * 2.6
			spd *= float(profile.get("forage_boost", 1.38))
			if nearest_pd < 0.11:
				(pellets[nearest_pellet_idx]["node"] as Node3D).queue_free()
				pellets.remove_at(nearest_pellet_idx)
				if not is_tidal: f.bite_cooldown = rng.randf_range(1.2,3.0)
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
				var res := _trait_schooling(world, f, i, schools[species], profile, is_tidal, water_y, drop_x)
				steer += res.steer
				spd *= res.speed_mul
				handled_primary = res.primary

			if territorial:
				var patrol := _reef_patrol(world,f,rng,dt,hosts if species == "clownfish" else reefs,is_tidal,water_y,drop_x)
				steer += patrol.steer
				spd *= patrol.speed_mul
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

			if has_trait(f, "tidal_explorer") and is_tidal and not territorial:
				steer += _trait_tidal_explorer(world, f, water_y, drop_x, shelf_y)

		_motion.advance(world, f, positions, steer, spd, turn_resp, local_sand_y, dt)
		# Later fish see the new position, exactly as in the original sequential update.
		positions[i] = f.pos


# -----------------------------------------------------------------------------
# 内部辅助：统一底砂高度采样与通用巡游
# -----------------------------------------------------------------------------

func _pick_safe_target(world: Node3D, f: Dictionary, rng: RandomNumberGenerator, is_tidal: bool, water_y: float, drop_x: float) -> Vector3:
	var mn: Vector3 = f["zone_min"]
	var mx: Vector3 = f["zone_max"]
	var max_x := mx.x
	var min_y := mn.y
	var max_y := minf(mx.y, water_y - 0.14)
	if is_tidal:
		# 退潮浅水不足时，只把新目标选在左侧深水区；涨潮时允许探索浅水台地
		var shallow_mid_depth: float = water_y - world.habitat.sand_y(0.45, 0.0)
		if shallow_mid_depth < 0.24 or not has_trait(f, "tidal_explorer"):
			max_x = minf(max_x, drop_x - 0.22)
	var tx := rng.randf_range(minf(mn.x, max_x), max_x)
	var tz := rng.randf_range(mn.z, mx.z)
	var floor_y: float = world.habitat.sand_y(tx, tz) + 0.16
	var hi_y := minf(water_y - 0.14, maxf(floor_y + 0.05, max_y))
	var lo_y := minf(hi_y, maxf(min_y, floor_y))
	return Vector3(tx, rng.randf_range(lo_y, hi_y), tz)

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

func _trait_schooling(world: Node3D, f: Dictionary, idx: int, members: Array, profile: Dictionary, is_tidal: bool, water_y: float, drop_x: float) -> Dictionary:
	var fishes: Array = world.fishes
	var pos: Vector3 = f["pos"]
	var species: String = f["species"]
	var rad: float = float(profile.get("school_radius", 0.65))
	var coh := Vector3.ZERO
	var ali := Vector3.ZERO
	var cnt := 0
	for j: int in members:
		if idx == j:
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
			var shallow_depth: float = water_y - world.habitat.sand_y(0.45, 0.0)
			if shallow_depth < 0.26:
				anchor.x = minf(anchor.x, drop_x - 0.45)
			anchor.y = clampf(anchor.y, 0.36, water_y - 0.18)
		steer += (anchor - pos) * float(profile.get("anchor_w", 1.0))

	var speed_mul := 1.0
	if species == "tetra":
		speed_mul = 0.90 + 0.11 * sin(world.school_time * 1.8) + 0.08 * sin(float(f["swim_phase"]) * 0.82)
	elif species == "guppy":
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
		var max_x: float = (drop_x - 0.20) if is_tidal else (float(world.habitat.half_x) - 0.25)
		var tx := rng.randf_range(-world.habitat.half_x + 0.25, max_x)
		var tz := rng.randf_range(-world.habitat.half_z + 0.22, world.habitat.half_z - 0.22)
		var sy: float = world.habitat.sand_y(tx, tz)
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
	var shallow_depth: float = water_y - world.habitat.sand_y(0.55, 0.0)
	if shallow_depth < 0.30:
		return Vector3.ZERO
	var phase := sin(world.school_time * 0.22 + float(f["swim_phase"]) * 0.08)
	if phase > 0.35 and f["pos"].x < drop_x + 0.35:
		var goal := Vector3(drop_x + 0.65, clampf(shelf_y + 0.28, shelf_y + 0.16, water_y - 0.14), f["pos"].z * 0.6)
		return (goal - f["pos"]).normalized() * 0.45
	return Vector3.ZERO
