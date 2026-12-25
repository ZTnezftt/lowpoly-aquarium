extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	await process_frame
	w.designer.restore_default_scene()
	w.populate_default_livestock()

	# 1. Verify wall algae seeded random patches
	assert(w.wall_algae != null, "wall_algae must be initialized")
	var initial_algae: float = w.wall_algae.total_algae()
	assert(initial_algae > 4.0, "Expected seeded algae > 4.0, got %.2f" % initial_algae)

	var patch: Dictionary = w.wall_algae.find_best_patch(Vector3.ZERO, false, w.water_level, 0.0)
	assert(not patch.is_empty(), "Expected to find a best algae patch")

	# 2. Verify grazing carves a clean trail, half-eaten patch logic, and mid-trip abort
	var mass_before: float = w.wall_algae.sample_mass(patch["outward"], patch["pos"], 0.10)
	assert(mass_before >= w.wall_algae.MIN_TARGET_MASS, "Seeded patch must exceed MIN_TARGET_MASS")
	var eaten: float = w.wall_algae.graze_at(patch["outward"], patch["pos"], 0.10)
	assert(eaten > 0.1, "Grazing on algae patch must consume algae")
	assert(w.wall_algae.total_algae() < initial_algae - 0.1, "Total algae must decrease after grazing")

	# 2b. Verify mid-trip abort when target algae gets eaten while snail is walking to wall
	var snail = w.bottom_critters._snails[0]
	snail.forage["hunger"] = 0.85
	snail.glass.active = false
	snail.glass.wait = 0.0
	var planned: bool = w.bottom_critters._plan_glass(snail, false, w.water_level, w.tank_half_x, w.tank_half_z)
	assert(planned, "Snail should plan a glass trip")
	if snail.glass.is_algae_trip:
		w.wall_algae.graze_at(snail.glass.outward, snail.glass.target_pos, 0.25)
		snail.glass.recheck_t = 0.0
		w.bottom_critters._step_glass(snail, 0.05, false, w.water_level, w.tank_half_x, w.tank_half_z)
		assert(not snail.glass.active, "Snail on floor must abort algae trip when target patch is depleted")

	# 2c. Verify casual natural wall-climbing STILL works when glass is completely clean & snail is full!
	w.wall_algae.clear_all()
	snail.forage["hunger"] = 0.05
	snail.glass.active = false
	var casual_ok: bool = w.bottom_critters._plan_glass(snail, false, w.water_level, w.tank_half_x, w.tank_half_z)
	assert(casual_ok and not snail.glass.is_algae_trip, "Satiated snail on clean glass must still climb casually")
	w.wall_algae.seed_initial_patches()

	# 3. Verify fish bite animation & shrinking pellet (not instant delete)
	var f: Dictionary = w.fishes[0]
	f["hunger"] = 0.85
	f["bite_cooldown"] = 0.0
	w._drop_food_pellets("general_pellet")
	var p0: Dictionary = w.pellets[0]
	p0["pos"] = (f["pos"] as Vector3) + Vector3(0.08, 0.0, 0.0)
	p0["age"] = 1.0
	var triggered_anim := false
	for _i in range(40):
		w.fish_ai.step(w, 0.05)
		if float(f.get("eat_anim_t", 0.0)) > 0.0 and float(f.get("chew_t", 0.0)) > 0.0:
			triggered_anim = true
			break
	assert(triggered_anim, "Fish must trigger eat_anim_t and chew_t on bite")

	# 3b. Verify garden eel, moon jelly, and starfish feeding!
	w.release_fish("garden_eel", 1)
	var eel := {}
	var jelly := {}
	var star := {}
	for c in w.exotic_fauna._creatures:
		if c.species == "garden_eel": eel = c
		elif c.species == "moon_jelly" and jelly.is_empty(): jelly = c
		elif c.species == "reef_starfish" and star.is_empty(): star = c
	assert(not eel.is_empty() and not jelly.is_empty() and not star.is_empty())

	# Garden eel peck-feeds on drifting pellet near its head
	eel["hunger"] = 0.85
	eel["alert"] = 0.0
	eel["drop"] = 0.04
	eel["eat_cd"] = 0.0
	w._drop_food_pellets("general_pellet")
	var ep: Dictionary = w.pellets.back()
	ep["pos"] = (eel["pos"] as Vector3) + Vector3(0.05, 0.28, 0.0)
	ep["shrinking"] = false
	w.exotic_fauna.step(w, 0.05)
	assert(int(eel.get("meals_eaten", 0)) >= 1, "Garden eel must peck-eat nearby drifting pellet")

	# Moon jelly absorbs drifting pellet
	jelly["hunger"] = 0.85
	jelly["eat_cd"] = 0.0
	w._drop_food_pellets("floating_flake")
	var jp: Dictionary = w.pellets.back()
	jp["pos"] = (jelly["pos"] as Vector3) + Vector3(0.06, 0.0, 0.0)
	jp["shrinking"] = false
	w.exotic_fauna.step(w, 0.05)
	assert(int(jelly.get("meals_eaten", 0)) >= 1, "Moon jelly must absorb nearby drifting pellet")

	# Starfish consumes settled benthic food
	star["hunger"] = 0.85
	star["eat_cd"] = 0.0
	star["pos"] = Vector3(0.0, w.habitat.sand_y(0.0, 0.35), 0.35)
	var fid_sf: int = w.food_registry.place_food(w, Vector2(0.02, 0.35), "algae_wafer", 3, 45.0)
	assert(fid_sf > 0, "Expected valid benthic food placement")
	w.exotic_fauna.step(w, 0.05)
	assert(int(star.get("meals_eaten", 0)) >= 1, "Reef starfish must eat nearby benthic food")

	# 3c. Verify algae remnant snap-clear when depleted
	w.wall_algae.graze_at(patch["outward"], patch["pos"], 0.22)
	assert(w.wall_algae.sample_mass(patch["outward"], patch["pos"], 0.11) == 0.0, "Depleted algae patch remnants must snap-clear to 0")

	# 4. Capture live screenshot to visually inspect glass wall algae patches
	for _j in range(6):
		await RenderingServer.frame_post_draw
	var shot_path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/verify_wall_algae.png")
	assert(root.get_texture().get_image().save_png(shot_path) == OK)

	print("ALGAE_AND_EAT_OK algae=%.1f eaten=%.2f eat_anim=%.2f" % [initial_algae, eaten, float(f.get("eat_anim_t", 0.0))])
	quit()
