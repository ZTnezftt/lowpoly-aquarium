extends SceneTree

# Comprehensive acceptance test suite for autonomous tidal foraging.
# Covers all 8 acceptance scenarios in TIDAL_FORAGING.md plus snail bidirectional
# continuous surface traversal verification.

const Habitat = preload("res://scripts/ai/habitat.gd")
const ForageBrain = preload("res://scripts/ai/forage_brain.gd")

const DT := 1.0 / 30.0


func _initialize() -> void:
	run.call_deferred()


func _make_world() -> Node3D:
	var w: Node3D = preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.designer.start_tidal_tank_scene()
	w.tidal_tank.reset_tide()
	w._refresh_obstacles()
	# Warm up one tick so all colonies complete their tank-mode layout transition.
	_step_world(w, 1, true, true, true)
	return w


func _place_shrimp_at(w: Node3D, s: Dictionary, xz: Vector2) -> void:
	var sy: float = w.habitat.sand_y(xz.x, xz.y)
	s["pos"] = Vector3(xz.x, sy + w.shrimp_colony.SAND_CLEARANCE, xz.y)
	s["vel"] = Vector3.ZERO
	s["yaw"] = PI * 0.5 if xz.x < Habitat.DROP_X else -PI * 0.5
	s["turn_rate"] = 0.0
	s["state"] = w.shrimp_colony.ShrimpState.GRAZE
	s["state_t"] = 2.0
	s["spontaneous_flick_t"] = 999.0
	s["transit"] = {}
	ForageBrain.clear_goal(s["forage"], "test_reset")
	s["forage"]["scan_cd"] = 0.0
	s["forage"]["eaten_count"] = 0
	s["forage"]["crossed_shelf"] = false
	s["forage"]["retreat_count"] = 0
	w.shrimp_colony._apply_shrimp_transform(s, 0.0)


func _place_crab_at(w: Node3D, c: Dictionary, xz: Vector2) -> void:
	var sy: float = w.habitat.sand_y(xz.x, xz.y)
	c["pos"] = Vector3(xz.x, sy, xz.y)
	c["vel_xz"] = Vector2.ZERO
	c["yaw"] = 0.0
	c["turn_rate"] = 0.0
	c["tidal_zone"] = "deep" if xz.x < Habitat.DROP_X else "shallow"
	c["state"] = w.crab_colony.CrabState.FORAGE_PAUSE
	c["state_t"] = 2.0
	c["display_cd"] = 99.0
	c["climb_aligning"] = false
	c["climb_seg"] = {}
	c["use_climb_basis"] = false
	c["shelf_arc"].active = false
	ForageBrain.clear_goal(c["forage"], "test_reset")
	c["forage"]["scan_cd"] = 0.0
	c["forage"]["eaten_count"] = 0
	c["forage"]["crossed_shelf"] = false
	c["forage"]["retreat_count"] = 0
	w.crab_colony._apply_crab_transform(c, w, 0.0)


func _step_world(w: Node3D, steps: int, step_shrimp := true, step_crabs := true, step_snails := false) -> void:
	for _i in steps:
		w.tidal_tank._process(DT)
		w.food_registry.step(DT)
		if step_shrimp:
			w.shrimp_colony.step(w, DT)
		if step_crabs:
			w.crab_colony.step(w, DT)
		if step_snails:
			w.bottom_critters.step(w, DT)


func _find_crab(w: Node3D, species: String, skip := 0) -> Dictionary:
	var seen := 0
	for c in w.crab_colony._crabs:
		if String(c["species"]) == species:
			if seen == skip:
				return c
			seen += 1
	return {}


func _test_0_snail_bidirectional() -> void:
	print("[0] Snail bidirectional shelf traversal + mid-climb ebb reversal")
	var w := _make_world()
	var s = w.bottom_critters._snails[0]
	s.glass.active = false
	s.glass.wait = 999.0
	s.prefer_shallow = false
	s.pos = Vector3(-0.42, w.habitat.sand_y(-0.42, 0.02), 0.02)
	s.smooth_up = w.habitat.sand_normal(s.pos.x, s.pos.z)
	s.yaw = PI * 0.5
	s.target_yaw = s.yaw

	# Deep -> Shallow
	var up_plan: Dictionary = w.bottom_critters.command_snail_route(s, Vector3(0.42, w.habitat.sand_y(0.42, 0.02), 0.02))
	assert(bool(up_plan.get("ok", false)), "Snail upward route should succeed")
	var saw_wall_up := false
	var arrived_shallow := false
	for frame in 3600:
		var old_p: Vector3 = s.pos
		var old_q: Quaternion = s.root.quaternion
		w.bottom_critters.step(w, DT)
		assert(old_p.distance_to(s.pos) <= 0.05 * DT, "Snail step jump")
		if frame > 0:
			assert(old_q.angle_to(s.root.quaternion) <= 0.65 * DT, "Snail rot jump")
		if s.smooth_up.x < -0.95 and s.pos.y > 0.25 and s.pos.y < 0.72:
			assert(absf(s.pos.x - Habitat.DROP_X) < 0.005)
			saw_wall_up = true
		if not s.directed_active and s.pos.x > Habitat.DROP_X + 0.14:
			arrived_shallow = true
			break
	assert(saw_wall_up and arrived_shallow, "Snail must continuously climb wall and arrive on shallow")
	assert(absf(s.pos.y - w.habitat.sand_y(s.pos.x, s.pos.z)) < 0.005)

	# Shallow -> Deep
	var down_plan: Dictionary = w.bottom_critters.command_snail_route(s, Vector3(-0.42, w.habitat.sand_y(-0.42, 0.02), 0.02))
	assert(bool(down_plan.get("ok", false)), "Snail downward route should succeed")
	var arrived_deep := false
	for frame in 3600:
		var old_p: Vector3 = s.pos
		var old_q: Quaternion = s.root.quaternion
		w.bottom_critters.step(w, DT)
		assert(old_p.distance_to(s.pos) <= 0.05 * DT)
		if frame > 0:
			assert(old_q.angle_to(s.root.quaternion) <= 0.65 * DT)
		if not s.directed_active and s.pos.x < Habitat.DROP_X - 0.14:
			arrived_deep = true
			break
	assert(arrived_deep, "Snail must descend back to deep continuously")

	# Mid-climb ebb reversal
	var up2: Dictionary = w.bottom_critters.command_snail_route(s, Vector3(0.42, w.habitat.sand_y(0.42, 0.02), 0.02))
	assert(bool(up2.get("ok", false)))
	var triggered_ebb := false
	var retreated_deep := false
	for frame in 3600:
		var old_p: Vector3 = s.pos
		var old_q: Quaternion = s.root.quaternion
		w.tidal_tank._process(DT)
		w.bottom_critters.step(w, DT)
		assert(old_p.distance_to(s.pos) <= 0.05 * DT)
		if frame > 0:
			assert(old_q.angle_to(s.root.quaternion) <= 0.65 * DT)
		if not triggered_ebb and s.shelf_arc.active and s.pos.y > 0.35 and s.pos.y < 0.65:
			w.tidal_tank.set_target_tide(0.0)
			triggered_ebb = true
		if triggered_ebb and not s.shelf_arc.active and s.pos.x < Habitat.DROP_X - 0.14:
			retreated_deep = true
			break
	assert(triggered_ebb and retreated_deep, "Snail mid-climb ebb must smoothly reverse to deep")
	w.queue_free()
	print("  OK")


func _test_1_control_vs_forage() -> void:
	print("[1] Control (no food) vs shallow foraging (shrimp, crab, mixed)")
	# 1a. Control group (no food)
	var w0 := _make_world()
	for s in w0.shrimp_colony._shrimps:
		_place_shrimp_at(w0, s, Vector2(-0.55, 0.0))
	for c in w0.crab_colony._crabs:
		_place_crab_at(w0, c, Vector2(-0.62, 0.0))
	_step_world(w0, 360, true, true)
	for s in w0.shrimp_colony._shrimps:
		assert(int(s["forage"]["food_id"]) == -1 and int(s["forage"]["eaten_count"]) == 0)
	for c in w0.crab_colony._crabs:
		assert(int(c["forage"]["food_id"]) == -1 and int(c["forage"]["eaten_count"]) == 0)
	w0.queue_free()

	# 1b. Shrimp alone
	var ws := _make_world()
	var s0: Dictionary = ws.shrimp_colony._shrimps[0]
	for i in ws.shrimp_colony._shrimps.size():
		_place_shrimp_at(ws, ws.shrimp_colony._shrimps[i], Vector2(-1.45, -0.65) if i > 0 else Vector2(-0.48, 0.02))
	var fid_s: int = ws.place_food(Vector2(0.46, 0.02), "shrimp_pellet", 2)
	assert(fid_s > 0)
	var peak_y := 0.0
	var max_spd := 0.0
	var saw_target := false
	for _f in 900:
		var old_p: Vector3 = s0["pos"]
		_step_world(ws, 1, true, false)
		max_spd = maxf(max_spd, old_p.distance_to(s0["pos"]) / DT)
		peak_y = maxf(peak_y, float(s0["pos"].y))
		if int(s0["forage"]["food_id"]) == fid_s:
			saw_target = true
		if ws.food_registry.get_food(fid_s).is_empty():
			break
	assert(saw_target, "Shrimp must target shallow food ID")
	assert(bool(s0["forage"]["crossed_shelf"]) and peak_y > Habitat.SHELF_Y + 0.08, "Shrimp must swim over shelf lip")
	assert(int(s0["forage"]["eaten_count"]) >= 1 and ws.food_registry.get_food(fid_s).is_empty(), "Shrimp must actually consume food")
	assert(max_spd < 0.85, "Shrimp speed must remain continuous: %f" % max_spd)
	# After depletion, shrimp recovers normal idle activity without being forced back to deep.
	_step_world(ws, 45, true, false)
	assert(int(s0["forage"]["food_id"]) == -1 and float(s0["pos"].x) > Habitat.DROP_X)
	ws.queue_free()

	# 1c. Crab alone (pom_pom_crab)
	var wc := _make_world()
	var c0 := _find_crab(wc, "pom_pom_crab")
	for c in wc.crab_colony._crabs:
		_place_crab_at(wc, c, Vector2(-1.42, -0.65) if c != c0 else Vector2(-0.50, 0.02))
	var fid_c: int = wc.place_food(Vector2(0.46, 0.02), "crab_pellet", 2)
	assert(fid_c > 0)
	var saw_wall_crab := false
	var crab_max_spd := 0.0
	for _f in 900:
		var old_p: Vector3 = c0["pos"]
		_step_world(wc, 1, false, true)
		crab_max_spd = maxf(crab_max_spd, old_p.distance_to(c0["pos"]) / DT)
		if bool(c0["use_climb_basis"]) and float(c0["pos"].y) > 0.30 and float(c0["pos"].y) < 0.70:
			saw_wall_crab = true
		if wc.food_registry.get_food(fid_c).is_empty():
			break
	assert(saw_wall_crab and bool(c0["forage"]["crossed_shelf"]), "Crab must climb vertical surface onto shallow")
	assert(int(c0["forage"]["eaten_count"]) >= 1 and wc.food_registry.get_food(fid_c).is_empty(), "Crab must consume shallow food")
	assert(crab_max_spd < 0.60, "Crab speed must remain continuous: %f" % crab_max_spd)
	_step_world(wc, 45, false, true)
	assert(int(c0["forage"]["food_id"]) == -1 and float(c0["pos"].x) > Habitat.DROP_X)
	wc.queue_free()

	# 1d. Mixed shrimp + crab foraging
	var wm := _make_world()
	var sm: Dictionary = wm.shrimp_colony._shrimps[0]
	var cm := _find_crab(wm, "pom_pom_crab")
	for i in wm.shrimp_colony._shrimps.size():
		_place_shrimp_at(wm, wm.shrimp_colony._shrimps[i], Vector2(-1.45, -0.65) if i > 0 else Vector2(-0.46, -0.05))
	for c in wm.crab_colony._crabs:
		_place_crab_at(wm, c, Vector2(-1.42, -0.65) if c != cm else Vector2(-0.48, 0.06))
	var fid_m: int = wm.place_food(Vector2(0.44, 0.02), "algae_wafer", 6)
	for _f in 900:
		_step_world(wm, 1, true, true)
		if int(sm["forage"]["eaten_count"]) >= 1 and int(cm["forage"]["eaten_count"]) >= 1:
			break
	assert(int(sm["forage"]["eaten_count"]) >= 1 and int(cm["forage"]["eaten_count"]) >= 1, "Mixed shrimp & crab should both cross and eat")
	wm.queue_free()
	print("  OK")


func _test_2_low_tide_then_rise() -> void:
	print("[2] Low tide food placed first -> wait -> high tide triggers foraging")
	var w := _make_world()
	w.tidal_tank.tide = 0.0
	w.tidal_tank.target_tide = 0.0
	w.tidal_tank._apply_tide_visuals()
	var s0: Dictionary = w.shrimp_colony._shrimps[0]
	var c0 := _find_crab(w, "pom_pom_crab")
	for i in w.shrimp_colony._shrimps.size():
		_place_shrimp_at(w, w.shrimp_colony._shrimps[i], Vector2(-1.45, -0.65) if i > 0 else Vector2(-0.48, -0.04))
	for c in w.crab_colony._crabs:
		_place_crab_at(w, c, Vector2(-1.42, -0.65) if c != c0 else Vector2(-0.50, 0.06))
	var fid: int = w.place_food(Vector2(0.46, 0.02), "algae_wafer", 4)
	assert(fid > 0)

	# Low tide: must NOT depart
	_step_world(w, 180, true, true)
	assert(int(s0["forage"]["food_id"]) == -1 and float(s0["pos"].x) < Habitat.DROP_X)
	assert(int(c0["forage"]["food_id"]) == -1 and float(c0["pos"].x) < Habitat.DROP_X)
	assert(int(w.food_registry.get_food(fid)["portions"]) == 4)

	# Now raise tide
	w.tidal_tank.set_target_tide(1.0)
	for _f in 1100:
		_step_world(w, 1, true, true)
		if int(s0["forage"]["eaten_count"]) >= 1 and int(c0["forage"]["eaten_count"]) >= 1:
			break
	assert(int(s0["forage"]["eaten_count"]) >= 1 and int(c0["forage"]["eaten_count"]) >= 1, "Both must autonomously forage once water depth becomes safe")
	w.queue_free()
	print("  OK")


func _test_3_stable_high_bidirectional() -> void:
	print("[3] Stable high tide: shallow food then reverse deep food (no tide event)")
	var w := _make_world()
	var s0: Dictionary = w.shrimp_colony._shrimps[0]
	var c0 := _find_crab(w, "pom_pom_crab")
	for i in w.shrimp_colony._shrimps.size():
		_place_shrimp_at(w, w.shrimp_colony._shrimps[i], Vector2(-1.45, -0.65) if i > 0 else Vector2(-0.46, -0.04))
	for c in w.crab_colony._crabs:
		_place_crab_at(w, c, Vector2(-1.42, -0.65) if c != c0 else Vector2(-0.48, 0.06))
	# Hold stable high tide for 2s before placing food
	_step_world(w, 60, true, true)
	assert(is_equal_approx(w.tidal_tank.tide, 1.0))

	# Place shallow food while tide is already stable
	var fid1: int = w.place_food(Vector2(0.44, 0.02), "algae_wafer", 3)
	for _f in 900:
		_step_world(w, 1, true, true)
		if int(s0["forage"]["eaten_count"]) >= 1 and int(c0["forage"]["eaten_count"]) >= 1:
			break
	assert(int(s0["forage"]["eaten_count"]) >= 1 and int(c0["forage"]["eaten_count"]) >= 1)
	assert(float(s0["pos"].x) > Habitat.DROP_X and float(c0["pos"].x) > Habitat.DROP_X)
	w.remove_food(fid1)
	_step_world(w, 30, true, true)

	# Now place deep food while both are on shallow, still at stable high tide!
	# Move bystander critters to shallow far corner so they don't exhaust deep food before s0 descends.
	for i in range(1, w.shrimp_colony._shrimps.size()):
		_place_shrimp_at(w, w.shrimp_colony._shrimps[i], Vector2(1.40, 0.65))
	for c in w.crab_colony._crabs:
		if c != c0:
			_place_crab_at(w, c, Vector2(1.38, -0.65))
	var s_before := int(s0["forage"]["eaten_count"])
	var c_before := int(c0["forage"]["eaten_count"])
	var fid2: int = w.place_food(Vector2(-0.46, 0.02), "algae_wafer", 8)
	assert(fid2 > 0)
	for _f in 1000:
		_step_world(w, 1, true, true)
		if int(s0["forage"]["eaten_count"]) > s_before and int(c0["forage"]["eaten_count"]) > c_before:
			break
	assert(int(s0["forage"]["eaten_count"]) > s_before and float(s0["pos"].x) < Habitat.DROP_X, "Shrimp must reverse forage into deep water")
	assert(int(c0["forage"]["eaten_count"]) > c_before and float(c0["pos"].x) < Habitat.DROP_X, "Crab must reverse climb into deep water")
	w.queue_free()
	print("  OK")


func _test_4_blocked_then_unblocked() -> void:
	print("[4] Completely blocked drop-off -> remove obstacle -> rediscover route")
	var w := _make_world()
	var wall := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.32, 1.25, 1.90)
	wall.mesh = bm
	wall.position = Vector3(Habitat.DROP_X, 0.62, 0.0)
	wall.set_meta("model_kind", "stone")
	w.add_child(wall)
	w.designer.placed_nodes.append(wall)
	w._refresh_obstacles()
	var rev_blocked: int = w.habitat.hardscape_revision

	var s0: Dictionary = w.shrimp_colony._shrimps[0]
	var c0 := _find_crab(w, "pom_pom_crab")
	for i in w.shrimp_colony._shrimps.size():
		_place_shrimp_at(w, w.shrimp_colony._shrimps[i], Vector2(-1.45, -0.65) if i > 0 else Vector2(-0.46, 0.0))
	for c in w.crab_colony._crabs:
		_place_crab_at(w, c, Vector2(-1.42, -0.65) if c != c0 else Vector2(-0.50, 0.05))
	var fid: int = w.place_food(Vector2(0.45, 0.02), "algae_wafer", 10)

	# Blocked phase: must NOT target, must NOT eat through wall, must stay on deep side
	_step_world(w, 240, true, true)
	assert(int(w.food_registry.get_food(fid)["portions"]) == 10, "Must not eat through sealed barrier")
	assert(float(s0["pos"].x) < Habitat.DROP_X - 0.05 and float(c0["pos"].x) < Habitat.DROP_X - 0.05)
	assert(int(s0["forage"]["food_id"]) == -1 and int(c0["forage"]["food_id"]) == -1)

	# Remove barrier & refresh hardscape
	wall.hide()
	w._refresh_obstacles()
	assert(w.habitat.hardscape_revision > rev_blocked, "Hardscape revision must increment on obstacle removal")

	for _f in 1000:
		_step_world(w, 1, true, true)
		if int(s0["forage"]["eaten_count"]) >= 1 and int(c0["forage"]["eaten_count"]) >= 1:
			break
	assert(int(s0["forage"]["eaten_count"]) >= 1 and int(c0["forage"]["eaten_count"]) >= 1, "Must rediscover route after obstacle removed")
	w.queue_free()
	print("  OK")


func _test_5_diet_and_sense_range() -> void:
	print("[5] Wrong diet & out-of-range food ignored")
	var w := _make_world()
	var s0: Dictionary = w.shrimp_colony._shrimps[0]
	for i in w.shrimp_colony._shrimps.size():
		_place_shrimp_at(w, w.shrimp_colony._shrimps[i], Vector2(-1.42, -0.62))
	# Shrimp do not eat protein_pellet, even close by
	var fid_wrong: int = w.place_food(Vector2(-1.15, -0.55), "protein_pellet", 2)
	# Shrimp_pellet far out of sense_radius (dist > 2.8m > 1.55m)
	var fid_far: int = w.place_food(Vector2(1.32, 0.60), "shrimp_pellet", 2)
	assert(fid_wrong > 0 and fid_far > 0)
	_step_world(w, 180, true, false)
	assert(int(s0["forage"]["food_id"]) == -1 and int(s0["forage"]["eaten_count"]) == 0)
	assert(int(w.food_registry.get_food(fid_wrong)["portions"]) == 2)
	assert(int(w.food_registry.get_food(fid_far)["portions"]) == 2)
	w.queue_free()
	print("  OK")


func _test_6_competition_and_deletion() -> void:
	print("[6] Last-portion contention & mid-climb food deletion")
	# 6a. Two shrimp competing for 1 portion
	var w := _make_world()
	var s0: Dictionary = w.shrimp_colony._shrimps[0]
	var s1: Dictionary = w.shrimp_colony._shrimps[1]
	for i in w.shrimp_colony._shrimps.size():
		if i == 0: _place_shrimp_at(w, w.shrimp_colony._shrimps[i], Vector2(0.38, 0.02))
		elif i == 1: _place_shrimp_at(w, w.shrimp_colony._shrimps[i], Vector2(0.46, 0.02))
		else: _place_shrimp_at(w, w.shrimp_colony._shrimps[i], Vector2(-1.45, -0.65))
	var fid: int = w.place_food(Vector2(0.42, 0.02), "shrimp_pellet", 1)
	_step_world(w, 90, true, false)
	var total_eaten := int(s0["forage"]["eaten_count"]) + int(s1["forage"]["eaten_count"])
	assert(total_eaten == 1, "Single portion must be consumed exactly once, got %d" % total_eaten)
	assert(w.food_registry.get_food(fid).is_empty(), "Depleted food must be removed")
	assert(int(s0["forage"]["food_id"]) == -1 and int(s1["forage"]["food_id"]) == -1)

	# 6b. Mid-climb food deletion: crab must settle onto floor cleanly (not freeze on wall!)
	var c0 := _find_crab(w, "pom_pom_crab")
	for c in w.crab_colony._crabs:
		_place_crab_at(w, c, Vector2(-1.42, -0.65) if c != c0 else Vector2(-0.46, 0.02))
	var fid_del: int = w.place_food(Vector2(0.46, 0.02), "crab_pellet", 3)
	var deleted_on_wall := false
	for _f in 900:
		_step_world(w, 1, false, true)
		if not deleted_on_wall and c0["shelf_arc"].active and c0["shelf_arc"].is_on_wall():
			w.remove_food(fid_del)
			deleted_on_wall = true
		if deleted_on_wall and not c0["shelf_arc"].active and int(c0["state"]) != w.crab_colony.CrabState.CLIMB_SHELF:
			break
	assert(deleted_on_wall, "Crab should have entered wall climb before deletion")
	assert(not c0["shelf_arc"].active and not bool(c0["use_climb_basis"]), "Crab must settle cleanly off wall after food removed")
	assert(int(c0["forage"]["food_id"]) == -1)
	assert(absf(float(c0["pos"].y) - w.habitat.sand_y(float(c0["pos"].x), float(c0["pos"].z))) < 0.01)
	w.queue_free()
	print("  OK")


func _test_7_ebb_interrupts() -> void:
	print("[7] Mid-climb ebb & eating-time ebb safety retreat")
	# 7a. Mid-climb ebb on crab
	var w := _make_world()
	var c0 := _find_crab(w, "pom_pom_crab")
	for c in w.crab_colony._crabs:
		_place_crab_at(w, c, Vector2(-1.42, -0.65) if c != c0 else Vector2(-0.46, 0.02))
	var fid: int = w.place_food(Vector2(0.46, 0.02), "crab_pellet", 5)
	var triggered := false
	var max_spd := 0.0
	for _f in 900:
		var old_p: Vector3 = c0["pos"]
		_step_world(w, 1, false, true)
		max_spd = maxf(max_spd, old_p.distance_to(c0["pos"]) / DT)
		if not triggered and c0["shelf_arc"].active and float(c0["pos"].y) > 0.35:
			w.tidal_tank.set_target_tide(0.0)
			triggered = true
		if triggered and not c0["shelf_arc"].active and float(c0["pos"].x) < Habitat.DROP_X - 0.14:
			break
	assert(triggered, "Crab must reach wall before ebb trigger")
	assert(float(c0["pos"].x) < Habitat.DROP_X - 0.14 and int(c0["forage"]["food_id"]) == -1, "Crab must abort climb and retreat to deep")
	assert(max_spd < 0.60, "Mid-climb ebb retreat must have zero teleport: %f" % max_spd)
	assert(not w.food_registry.get_food(fid).is_empty(), "Food remains untouched on shallow after abort")
	w.queue_free()

	# 7b. Eating-time ebb for both shrimp and crab on shallow
	var w2 := _make_world()
	var s0: Dictionary = w2.shrimp_colony._shrimps[0]
	var c1 := _find_crab(w2, "pom_pom_crab")
	for i in w2.shrimp_colony._shrimps.size():
		_place_shrimp_at(w2, w2.shrimp_colony._shrimps[i], Vector2(-1.45, -0.65) if i > 0 else Vector2(0.42, -0.02))
	for c in w2.crab_colony._crabs:
		_place_crab_at(w2, c, Vector2(-1.42, -0.65) if c != c1 else Vector2(0.44, 0.04))
	var fid2: int = w2.place_food(Vector2(0.44, 0.0), "algae_wafer", 8)
	# Let them start eating at high tide
	_step_world(w2, 60, true, true)
	assert(int(s0["forage"]["eaten_count"]) >= 1 or int(c1["forage"]["eaten_count"]) >= 1)
	assert(not w2.food_registry.get_food(fid2).is_empty())

	# Trigger ebb while food is still there!
	w2.tidal_tank.set_target_tide(0.0)
	var s_max := 0.0
	var c_max := 0.0
	for _f in 600:
		var sp0: Vector3 = s0["pos"]
		var cp0: Vector3 = c1["pos"]
		_step_world(w2, 1, true, true)
		s_max = maxf(s_max, sp0.distance_to(s0["pos"]) / DT)
		c_max = maxf(c_max, cp0.distance_to(c1["pos"]) / DT)
		if float(s0["pos"].x) < Habitat.DROP_X - 0.14 and float(c1["pos"].x) < Habitat.DROP_X - 0.14:
			break
	assert(float(s0["pos"].x) < Habitat.DROP_X - 0.14, "Shrimp must abandon shallow food and retreat to deep")
	assert(float(c1["pos"].x) < Habitat.DROP_X - 0.14, "Crab must abandon shallow food and retreat to deep")
	assert(int(s0["forage"]["food_id"]) == -1 and int(c1["forage"]["food_id"]) == -1)
	assert(s_max < 0.85 and c_max < 0.60, "Retreat motion must remain continuous")
	w2.queue_free()
	print("  OK")


func _test_8_normal_switch_showroom_focus() -> void:
	print("[8] Normal tank, tank switch cleanup, showroom isolation, focus camera")
	var w := _make_world()
	var s0: Dictionary = w.shrimp_colony._shrimps[0]
	var c0 := _find_crab(w, "pom_pom_crab")
	for i in w.shrimp_colony._shrimps.size():
		_place_shrimp_at(w, w.shrimp_colony._shrimps[i], Vector2(-1.45, -0.65) if i > 0 else Vector2(-0.46, 0.02))
	for c in w.crab_colony._crabs:
		_place_crab_at(w, c, Vector2(-1.42, -0.65) if c != c0 else Vector2(-0.50, 0.04))
	var fid: int = w.place_food(Vector2(0.46, 0.02), "algae_wafer", 8)
	_step_world(w, 60, true, true)

	# Focus camera tracking across shelf
	w.focus._saved = {
		"center": w.cam_target, "yaw": w.cam_yaw, "pitch": w.cam_pitch,
		"fov": w.camera.fov, "attributes": w.camera.attributes, "hud": w.hud_root.visible,
	}
	w.focus.active = true
	w.focus.target = c0["root"]
	w.focus.species = "pom_pom_crab"
	w.focus._span = 0.15
	w.focus._offset = Vector3(0.0, 0.03, 0.0)
	for _f in 45:
		_step_world(w, 1, true, true)
		w.focus.step(w, DT)
		assert(w.focus.active and is_finite(w.cam_target.x) and is_finite(w.cam_target.y) and is_finite(w.cam_target.z))
	w.focus.stop(w)

	# Showroom preview isolation: building/animating previews must not touch tank food
	var rem_before := int(w.food_registry.get_food(fid)["portions"])
	var prev_s: Node3D = w.shrimp_colony.build_preview("cherry_shrimp", true)
	var prev_c: Node3D = w.crab_colony.build_preview("pom_pom_crab", true)
	var prev_n: Node3D = w.bottom_critters.build_preview("nerite_snail", true)
	for k in 10:
		w.shrimp_colony.animate_preview(prev_s, "cherry_shrimp", float(k) * 0.1)
		w.crab_colony.animate_preview(prev_c, "pom_pom_crab", float(k) * 0.1)
		w.bottom_critters.animate_preview(prev_n, "nerite_snail", float(k) * 0.1)
	assert(int(w.food_registry.get_food(fid)["portions"]) == rem_before, "Showroom preview must not consume tank food")
	prev_s.queue_free()
	prev_c.queue_free()
	prev_n.queue_free()

	# Tank switch must clear food and all cross-tank foraging routes
	w.designer.restore_default_scene()
	w._refresh_obstacles()
	assert(w.food_registry.is_empty(), "Tank switch must clear benthic food")
	for s in w.shrimp_colony._shrimps:
		assert(int(s["forage"]["food_id"]) == -1 and s["transit"].is_empty())
	for c in w.crab_colony._crabs:
		assert(int(c["forage"]["food_id"]) == -1 and not c["shelf_arc"].active)

	# Normal rectangular tank: benthic food foraging + original fish pellets still work
	w._process(DT)
	var fid_rect: int = w.place_food(Vector2(0.0, 0.0), "algae_wafer", 4)
	assert(fid_rect > 0)
	var rect_eaten := 0
	for _f in 300:
		w._process(DT)
		if w.food_registry.get_food(fid_rect).is_empty():
			break
	for s in w.shrimp_colony._shrimps:
		rect_eaten += int(s["forage"]["eaten_count"])
	for c in w.crab_colony._crabs:
		rect_eaten += int(c["forage"]["eaten_count"])
	assert(rect_eaten >= 1 and w.food_registry.get_food(fid_rect).is_empty(), "Normal tank benthic foraging should work")
	w._drop_food_pellets()
	assert(not w.pellets.is_empty(), "Original pellet feeding must still work")
	for _f in 30:
		w._process(DT)
	w.queue_free()
	print("  OK")


func run() -> void:
	_test_0_snail_bidirectional()
	_test_1_control_vs_forage()
	_test_2_low_tide_then_rise()
	_test_3_stable_high_bidirectional()
	_test_4_blocked_then_unblocked()
	_test_5_diet_and_sense_range()
	_test_6_competition_and_deletion()
	_test_7_ebb_interrupts()
	_test_8_normal_switch_showroom_focus()
	print("TIDAL_FORAGING_ALL_OK")
	quit()
