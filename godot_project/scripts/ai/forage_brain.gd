extends RefCounted

# Stateless decision & risk evaluation helper for autonomous tidal foraging.
# Holds NO location memory, NO hunger model, and NEVER writes agent.pos directly.
# Priority order:
#   1. Safety / Hazard check (tide depth + predicted retreat horizon)
#   2. Active goal & route integrity validation + atomic consumption
#   3. Staggered idle food discovery (pref/dist top-K -> real path + return check)
#   4. Fallback to native colony free behavior

const Habitat = preload("res://scripts/ai/habitat.gd")
const Hunger = preload("res://scripts/ai/hunger.gd")

enum GoalKind { NONE, FORAGE, RETREAT }


static func make_state(agent_idx: int) -> Dictionary:
	var s := {
		"goal_kind": GoalKind.NONE,
		"food_id": -1,
		"reason": "idle",
		"route": {},
		"seg_idx": 0,
		"wp_idx": 0,
		"route_rev": -1,
		"scan_cd": float(agent_idx % 5) * 0.09,
		"recheck_cd": 0.5,
		"eat_cd": 0.0,
		"commit_t": 0.0,
		"eaten_count": 0,
		"crossed_shelf": false,
		"retreat_count": 0,
	}
	Hunger.init_agent(s)
	s["hunger"] = 0.58 + float(agent_idx % 4) * 0.05
	return s


static func clear_goal(f: Dictionary, reason := "idle") -> void:
	f["goal_kind"] = GoalKind.NONE
	f["food_id"] = -1
	f["reason"] = reason
	f["route"] = {}
	f["seg_idx"] = 0
	f["wp_idx"] = 0
	f["route_rev"] = -1
	f["commit_t"] = 0.0


static func reset_for_tank_switch(f: Dictionary) -> void:
	clear_goal(f, "tank_switch")
	f["scan_cd"] = 0.1
	f["recheck_cd"] = 0.5
	f["eat_cd"] = 0.0


static func install_route(f: Dictionary, plan: Dictionary) -> void:
	f["route"] = plan
	f["seg_idx"] = 0
	f["wp_idx"] = 0
	f["route_rev"] = int(plan.get("revision", -1))


static func current_segment(f: Dictionary) -> Dictionary:
	var route: Dictionary = f.get("route", {})
	var segs: Array = route.get("segments", [])
	var idx: int = int(f.get("seg_idx", 0))
	if idx < 0 or idx >= segs.size():
		return {}
	return segs[idx]


static func advance_segment(f: Dictionary) -> bool:
	var route: Dictionary = f.get("route", {})
	var segs: Array = route.get("segments", [])
	var next_idx: int = int(f.get("seg_idx", 0)) + 1
	f["seg_idx"] = next_idx
	f["wp_idx"] = 0
	return next_idx < segs.size()


static func check_safety(
	env: Habitat,
	pos: Vector3,
	cap: Dictionary,
	on_wall := false,
	descending_to_deep := false
) -> Dictionary:
	if not env.tidal or bool(cap.get("amphibious", false)):
		return {"danger": false, "reason": ""}
	var on_shallow := pos.x > Habitat.DROP_X - 0.08 and pos.y > Habitat.SHELF_Y - 0.05
	if not on_shallow and not on_wall:
		return {"danger": false, "reason": ""}
	if on_wall and descending_to_deep:
		# Already heading safely down to deep water.
		return {"danger": false, "reason": ""}

	var min_d := float(cap.get("min_safe_depth", 0.12))
	var margin := float(cap.get("retreat_margin", 0.04))
	var d_now := env.depth(Habitat.DROP_X + 0.14, pos.z) if on_wall else env.depth(pos.x, pos.z)
	if d_now < min_d:
		return {"danger": true, "reason": "retreat_depth"}

	if env.ebbing:
		var horiz := maxf(0.0, pos.x - Habitat.DROP_X) + 0.22
		var retreat_spd := maxf(0.015, float(cap.get("retreat_speed", 0.15)))
		var loco := String(cap.get("locomotion", "floor_only"))
		var cross_spd := maxf(0.015, float(cap.get("climb_speed", retreat_spd)) if loco == "climb_surface" else float(cap.get("transit_speed", retreat_spd)))
		var t_retreat := horiz / retreat_spd + 0.72 / cross_spd
		var d_pred := env.predicted_depth(Habitat.DROP_X + 0.14 if on_wall else pos.x, pos.z, t_retreat)
		if d_pred < min_d + margin:
			return {"danger": true, "reason": "retreat_ebb"}
	return {"danger": false, "reason": ""}


# Run once per agent, including steps spent climbing a pane or retreating.
static func tick(f: Dictionary, dt: float) -> void:
	f["scan_cd"] = maxf(0.0, float(f.get("scan_cd", 0.0)) - dt)
	f["recheck_cd"] = maxf(0.0, float(f.get("recheck_cd", 0.0)) - dt)
	f["eat_cd"] = maxf(0.0, float(f.get("eat_cd", 0.0)) - dt)
	f["commit_t"] = maxf(0.0, float(f.get("commit_t", 0.0)) - dt)
	Hunger.tick(f, dt)


static func evaluate_forage(
	world: Node3D,
	f: Dictionary,
	pos: Vector3,
	cap: Dictionary,
	busy_mid_transit: bool
) -> Dictionary:
	var registry = world.food_registry
	if registry == null or registry.is_empty():
		if int(f.get("goal_kind", GoalKind.NONE)) == GoalKind.FORAGE:
			clear_goal(f, "food_gone")
			if busy_mid_transit:
				return {"action": "ABORT_SETTLE"}
		return {"action": "IDLE"}

	var env: Habitat = world.habitat
	var nav = world.nav_cache
	var diet: Array = cap.get("diet", [])
	if diet.is_empty():
		return {"action": "IDLE"}

	# --- Tier 2: Validate existing FORAGE goal ---
	if int(f.get("goal_kind", GoalKind.NONE)) == GoalKind.FORAGE:
		var food_id: int = int(f.get("food_id", -1))
		var food: Dictionary = registry.get_food(food_id)
		if food.is_empty():
			clear_goal(f, "food_gone")
			return {"action": "ABORT_SETTLE" if busy_mid_transit else "IDLE"}

		var fpos: Vector3 = food["pos"]
		var amphibious := bool(cap.get("amphibious", false))
		if env.tidal and String(food["zone"]) == "shallow" and not amphibious:
			var min_d := float(cap.get("min_safe_depth", 0.12))
			if env.ebbing or env.depth(fpos.x, fpos.z) < min_d:
				clear_goal(f, "food_unsafe")
				return {"action": "ABORT_SETTLE" if busy_mid_transit else "IDLE"}

		# Check arrival & atomic consumption when on floor.
		if not busy_mid_transit:
			var eat_range := float(cap.get("eat_range", 0.085))
			var same_zone := env.zone_of_x(pos.x) == String(food["zone"])
			var horiz := Vector2(pos.x - fpos.x, pos.z - fpos.z).length()
			if same_zone and horiz <= eat_range + float(food["radius"]) and absf(pos.y - fpos.y) <= 0.16:
				if float(f.get("eat_cd", 0.0)) <= 0.0:
					var res: Dictionary = registry.consume_portion(world, food_id, pos, eat_range, diet)
					if bool(res.get("ok", false)):
						f["eaten_count"] = int(f.get("eaten_count", 0)) + 1
						f["eat_cd"] = 0.85
						Hunger.on_eat(f, 0.90)
						if int(res.get("remaining", 0)) <= 0:
							clear_goal(f, "food_depleted")
						elif not Hunger.wants_food(f, 0.8):
							clear_goal(f, "satiated")
						return {"action": "ATE", "food_pos": fpos, "remaining": int(res.get("remaining", 0))}
					elif String(res.get("reason", "")) != "blocked":
						clear_goal(f, "food_gone")
						return {"action": "IDLE"}
				else:
					return {"action": "EAT_WAIT", "food_pos": fpos}

			# Replan if hardscape changed or route exhausted without reaching food.
			var rev_changed := int(f.get("route_rev", -1)) != env.hardscape_revision
			var route_empty := current_segment(f).is_empty()
			if rev_changed or route_empty:
				var plan: Dictionary = nav.plan_route(world, pos, fpos, cap, false)
				if not bool(plan.get("ok", false)):
					clear_goal(f, String(plan.get("reason", "blocked")))
					return {"action": "IDLE"}
				install_route(f, plan)

		return {"action": "FOLLOW_ROUTE", "food_pos": fpos}

	# --- Tier 3: Idle candidate discovery (staggered) ---
	if int(f.get("goal_kind", GoalKind.NONE)) != GoalKind.NONE or busy_mid_transit:
		return {"action": "IDLE"}
	if float(f.get("scan_cd", 0.0)) > 0.0:
		return {"action": "IDLE"}
	f["scan_cd"] = 0.35

	var sense_r := float(cap.get("sense_radius", 1.5))
	var cands: Array[Dictionary] = registry.query_candidates(pos, sense_r, diet)
	if cands.is_empty():
		f["reason"] = "idle"
		return {"action": "IDLE"}

	var prefs: Dictionary = cap.get("food_prefs", {})
	var amphibious := bool(cap.get("amphibious", false))
	var min_d := float(cap.get("min_safe_depth", 0.12))
	var entry_m := float(cap.get("entry_margin", 0.04))

	# Pre-filter by basic water safety and sort top-3 by preference / straight distance.
	var scored: Array[Dictionary] = []
	for c in cands:
		var cpos: Vector3 = c["pos"]
		if env.tidal and String(c["zone"]) == "shallow" and not amphibious:
			if env.ebbing or env.depth(cpos.x, cpos.z) < min_d + entry_m:
				continue
		var w := float(prefs.get(String(c["food_type"]), 1.0))
		if not Hunger.wants_food(f, w):
			continue
		var d := pos.distance_to(cpos)
		scored.append({"item": c, "pre": (w * Hunger.urgency(f)) / (d + 0.25), "weight": w})

	if scored.is_empty():
		f["reason"] = "unsafe_depth"
		return {"action": "IDLE"}

	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.pre) > float(b.pre))
	var top_k := mini(3, scored.size())

	var best_score := -1.0
	var best_item := {}
	var best_plan := {}
	var last_fail := "blocked"
	for k in top_k:
		var entry := scored[k]
		var item: Dictionary = entry.item
		var plan: Dictionary = nav.plan_route(world, pos, item["pos"], cap, false)
		if not bool(plan.get("ok", false)):
			last_fail = String(plan.get("reason", "blocked"))
			continue
		var final_score := float(entry.weight) / (float(plan.get("total_cost", 1.0)) + 0.30)
		if final_score > best_score:
			best_score = final_score
			best_item = item
			best_plan = plan

	if best_item.is_empty():
		f["reason"] = last_fail
		return {"action": "IDLE"}

	f["goal_kind"] = GoalKind.FORAGE
	f["food_id"] = int(best_item["id"])
	f["reason"] = "forage_" + String(best_item["zone"])
	f["commit_t"] = 2.0
	f["recheck_cd"] = 0.75
	install_route(f, best_plan)
	return {"action": "FOLLOW_ROUTE", "food_pos": best_item["pos"]}
