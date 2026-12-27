extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func shot(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	for i in range(6):
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(
		ProjectSettings.globalize_path("res://../godot_shots/" + label + ".png")
	)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	await process_frame

	# 1. 验证全部 21 物种 62 尾鱼正确挂载通用内核与特化 traits
	assert(w.fishes.size() == 62)
	var species_seen := {}
	for f in w.fishes:
		assert(f.has("profile") and f.has("traits") and f.has("ai_state"))
		species_seen[f["species"]] = true
		if f.species in ["german_ram","threadfin_rainbow"]:
			assert(w.Species.SPECIES_PROFILES.has(f.species))
			assert(f.traits == w.Species.get_profile(f.species).traits)
	assert(species_seen.size() == 21)
	assert(w.shrimp_colony != null and w.crab_colony != null and w.bottom_critters != null)

	# 2. 验证投喂触发通用 FORAGE 状态
	w._drop_food_pellets()
	w._update_fish(0.05)
	var foraging := 0
	for f in w.fishes:
		if int(f["ai_state"]) == w.FishAI.State.FORAGE:
			foraging += 1
	assert(foraging > 0 and foraging < w.fishes.size())

	# 3. 验证造景列表可放置新的程序化奶嘴海葵
	assert(w.designer.PLANT_ASSETS.size() == 13)
	w.designer.plant_idx = w.designer.PLANT_ASSETS.find_custom(func(item): return item.get("coral_kind") == "bubble_anemone")
	w.designer._spawn_plant_asset(Vector3(-0.6, 0.0, 0.1))
	assert(w.designer.placed_nodes.size() == 1 and w.designer.placed_nodes[0].has_meta("coral_kind"))

	# 4. 切到 7 字潮汐缸：验证涨潮满水生态（珊瑚、鱼群、虾、蟹、螺、清道夫）
	w.designer.start_tidal_tank_scene()
	for _i in range(20):
		w.tidal_tank._process(0.05)
		w._update_fish(0.05)
		w.shrimp_colony.step(w, 0.05)
		w.crab_colony.step(w, 0.05)
		w.bottom_critters.step(w, 0.05)
	await shot("biome_tidal_high")

	# 5. 触发落水测试：鱼群与虾撤回深水区，招潮蟹上浅滩挥螯
	w._toggle_tidal_test()
	var saw_evade := false
	for _step_i in range(90):
		w.tidal_tank._process(0.08)
		w._update_fish(0.05)
		w.shrimp_colony.step(w, 0.05)
		w.crab_colony.step(w, 0.05)
		w.bottom_critters.step(w, 0.05)
		for f in w.fishes:
			if int(f["ai_state"]) == w.FishAI.State.EVADE:
				saw_evade = true
	assert(saw_evade)
	assert(is_equal_approx(w.tidal_tank.tide, 0.0))

	var stranded := 0
	for f in w.fishes:
		var p: Vector3 = f["pos"]
		if p.x > w.tidal_tank.DROP_X:
			assert(p.y >= w.tidal_tank.SHELF_Y + 0.08)
		if p.x > w.tidal_tank.DROP_X + 0.25:
			stranded += 1
	assert(stranded == 0)
	await shot("biome_tidal_low")

	# 6. 验证低模/精细双档切换零报错
	w.styles.set_style(false)
	w.styles.set_style(true)
	print("BIOME_ALL_OK species=", species_seen.size(), " fish=", w.fishes.size(), " foraging=", foraging, " stranded=", stranded)
	quit()
