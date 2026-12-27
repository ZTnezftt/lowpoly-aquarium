extends SceneTree

const DT := 1.0 / 30.0

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	w.rng.seed = 76
	w.populate_default_livestock()

	# The glass planner and the bottom planner share one appetite clock.
	var colony = w.bottom_critters
	var walkers := [colony._snails[0], colony._plecos[0]]
	for a in walkers:
		a.glass.wait = 1000.0
	walkers.append(w.shrimp_colony._shrimps[0])
	walkers.append(w.crab_colony._crabs[0])
	for a in walkers:
		a.forage.hunger = 0.42
		a.forage.hunger_rate = 0.02
		a.forage.eat_cd = 1.0
	colony.step(w, 0.05)
	w.shrimp_colony.step(w, 0.05)
	w.crab_colony.step(w, 0.05)
	for a in walkers:
		assert(is_equal_approx(a.forage.hunger, 0.421))
		assert(is_equal_approx(a.forage.eat_cd, 0.95))

	w.designer.start_blank_empty_scene()
	var tested := 0
	for sid in w.stock_specs:
		var profile := w.Species.get_profile(sid)
		if not profile.benthic_forage: continue
		w.clear_all_livestock()
		w.clear_food()
		assert(w.release_fish(sid, 1).is_empty(), sid)
		var f: Dictionary = w.fishes[0]
		var fid := w.place_food(Vector2.ZERO, profile.diet[0], 2)
		f.pos = w.food_registry.get_food(fid).pos + Vector3(0.02, 0.116, 0)
		f.vel = Vector3.ZERO
		f.hunger = 0.93
		for _frame in 45:
			w._update_fish(DT)
		assert(f.benthic_nibble_t > 1.3 and f.meals_eaten == 0, sid)
		# Even identical food at the same site requires a fresh series of pecks.
		w.food_registry.remove_food(fid)
		fid = w.place_food(Vector2.ZERO, profile.diet[0], 2)
		for _frame in 30:
			w._update_fish(DT)
		assert(f.meals_eaten == 0 and f.benthic_food_id == fid, sid)
		for _frame in 105:
			w._update_fish(DT)
		assert(f.meals_eaten == 1 and w.food_registry.get_food(fid).portions == 1, sid)
		tested += 1
	assert(tested >= 8)

	for sid in ["axolotl", "reef_starfish"]:
		w.clear_all_livestock()
		w.clear_food()
		assert(w.release_fish(sid, 1).is_empty(), sid)
		var c: Dictionary = w.exotic_fauna._creatures[0]
		c.hunger = 0.95
		c.pos = Vector3(0, w.habitat.sand_y(0, 0), 0)
		var far := w.place_food(Vector2(0.5, 0), "protein_pellet", 3)
		var near := w.place_food(Vector2(0.04, 0), "protein_pellet", 3)
		for _frame in 15:
			w.exotic_fauna.step(w, DT)
		assert(c.meals_eaten == 1, sid)
		assert(w.food_registry.get_food(near).portions == 2, sid)
		assert(w.food_registry.get_food(far).portions == 3, sid)

	w.clear_all_livestock()
	w.clear_food()
	w.hardscape._index(AABB(Vector3(0.07, 0.61, -0.13), Vector3(0.012, 0.29, 0.26)))
	w.pellets.append({"pos": Vector3(0.11, 0.75, 0), "age": 2.5, "food_type": "general_pellet"})
	for sid in ["blue_green_chromis", "moon_jelly"]:
		w.clear_all_livestock()
		assert(w.release_fish(sid, 1).is_empty(), sid)
		var jelly: bool = sid == "moon_jelly"
		var c: Dictionary = w.exotic_fauna._creatures[0] if jelly else w.fishes[0]
		c.pos = Vector3(0, 0.75, 0)
		c.hunger = 0.8
		if jelly:
			w.exotic_fauna.step(w, DT)
		else:
			w.fish_ai.step(w, DT)
		assert(c.meals_eaten == 0 and not w.pellets[0].get("shrinking", false), sid)
	w.pellets.clear()

	# At the first moment of ebb the shelf is still deep, but a pellet on
	# it must not lure a fish back across the drop.
	w.designer.start_tidal_tank_scene()
	w.clear_all_livestock()
	assert(w.release_fish("blue_green_chromis", 1).is_empty())
	var fish: Dictionary = w.fishes[0]
	var drop: float = w.tidal_tank.DROP_X
	fish.pos = Vector3(drop - 0.2, w.habitat.water_y - 0.18, 0)
	fish.hunger = 0.85
	var goal := Vector3(drop + 0.2, fish.pos.y, 0)
	w.pellets.append({"pos": goal, "age": 2.5, "food_type": "general_pellet"})
	w._update_fish(DT)
	assert(fish.ai_state == w.FishAI.State.FORAGE)
	w._toggle_tidal_test()
	assert(w.habitat.ebbing and w.habitat.depth(goal.x, goal.z) > 0.26)
	w._update_fish(DT)
	assert(fish.ai_state != w.FishAI.State.FORAGE)
	w.pellets.clear()
	print("CREATURE_FEEDING_OK benthic=", tested)
	quit()
