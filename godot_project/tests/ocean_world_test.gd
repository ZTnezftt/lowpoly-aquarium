extends SceneTree

const MarinePack = preload("res://scripts/marine_fish_pack.gd")

func _initialize() -> void:
	run.call_deferred()

func snap(name_tag: String) -> void:
	for _i in range(5):
		await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/" + name_tag + ".png")
	assert(root.get_texture().get_image().save_png(path) == OK)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	await process_frame
	w.designer.restore_default_scene()
	w.populate_default_livestock()
	await snap("ocean_home_nav")

	var before_paused := paused
	w._open_ocean()
	await process_frame
	await process_frame
	var ocean = w.ocean
	assert(is_instance_valid(ocean) and ocean.active, "OceanWorld must be active")
	assert(paused and root.disable_3d, "Home tank must pause while in OceanWorld")

	# Verify all 32 new marine species are present in OceanWorld!
	var seen := {}
	var biome_counts := [0, 0, 0, 0]
	for c in ocean._creatures:
		seen[String(c["id"])] = true
		biome_counts[int(c["biome"])] += 1
	for mid: String in MarinePack.all_ids():
		assert(seen.has(mid), "Missing marine species in ocean: %s" % mid)
	assert(biome_counts[0] > 0 and biome_counts[1] > 0 and biome_counts[2] > 0 and biome_counts[3] > 0)

	# 1. Coral Reef (Zone 0)
	await snap("ocean_reef")
	# 2. Kelp Forest & Shipwreck (Zone 1)
	ocean.swim_to_zone(1, true)
	await snap("ocean_kelp")
	# 3. Pelagic Blue Drop-Off (Zone 2)
	ocean.swim_to_zone(2, true)
	await snap("ocean_pelagic")
	# 4. Abyssal Deep Vents & Bioluminescence (Zone 3)
	ocean.swim_to_zone(3, true)
	await snap("ocean_abyss")

	# 5. Test pelagic eco-scan + reef species capture + return home!
	ocean.swim_to_zone(2, true)
	for c in ocean._creatures:
		if bool(c.get("giant", false)):
			ocean.interact_with_creature(c)
			break
	assert(ocean.scanned.size() >= 1, "Giant pelagic scan must register")

	ocean.swim_to_zone(0, true)
	var target: Dictionary = {}
	for c in ocean._creatures:
		if int(c["biome"]) == 0 and not bool(c.get("giant", false)) and bool(c.get("marine", false)):
			target = c
			break
	assert(not target.is_empty(), "Expected capturable marine species in zone 0")
	var tid: String = String(target["id"])
	var before_stock: int = w.stock_count(tid)
	ocean.interact_with_creature(target)
	assert(int(ocean.catches.get(tid, 0)) == 1, "Capture must add %s to catches" % tid)
	await snap("ocean_capture")

	ocean._finish_and_bring_home()
	await process_frame
	await process_frame
	assert(not is_instance_valid(w.ocean), "OceanWorld must close cleanly")
	assert(paused == before_paused and not root.disable_3d, "Home viewport must resume")
	assert(w.stock_count(tid) == before_stock + 1, "Home tank must receive captured marine species %s" % tid)

	print("OCEAN_WORLD_OK total=%d biomes=%s marine_seen=%d captured=%s scanned=%d home_delta=1" % [
		ocean._creatures.size() if is_instance_valid(ocean) else 0,
		str(biome_counts), seen.size(), tid, 1
	])
	quit()
