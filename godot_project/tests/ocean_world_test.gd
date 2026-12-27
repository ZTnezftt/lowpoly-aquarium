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
	w.styles.changed.disconnect(w._save_style)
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

	var total: int = ocean._creatures.size()
	var home_detail: bool = w.styles.detailed
	for level in [not home_detail, home_detail]:
		ocean.set_detailed(level)
		assert(w.styles.detailed == home_detail)
		for c in ocean._creatures:
			if c.marine:
				assert(c.node.get_meta("marine_pack_detailed") == level)
			else:
				var mesh: MeshInstance3D = c.node.find_children("*", "MeshInstance3D", true, false)[0]
				assert(mesh.get_active_material(0).get_shader_parameter("detailed") == level)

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
	ocean.interact_with_creature(target) # stale pick must not award a second fish
	for c in ocean._creatures:
		if not c.marine:
			ocean.interact_with_creature(c)
			break
	var scanned: int = ocean.scanned.size()
	assert(scanned == 2, "Classic reef fish do not count against the 32 marine entries")
	assert(int(ocean.catches.get(tid, 0)) == 1, "Capture must add %s to catches" % tid)
	await snap("ocean_capture")

	ocean._finish_and_bring_home()
	await process_frame
	await process_frame
	assert(not is_instance_valid(w.ocean), "OceanWorld must close cleanly")
	assert(paused == before_paused and not root.disable_3d, "Home viewport must resume")
	assert(w.stock_count(tid) == before_stock + 1, "Home tank must receive captured marine species %s" % tid)

	assert(w.marine_nodes.size() == 1)
	var home_fish: MeshInstance3D = w.marine_nodes[0].get_node("FishMesh")
	for detail in [false, true]:
		w.styles.set_style(detail)
		assert(home_fish.get_active_material(0).get_shader_parameter("detailed") == detail)
		assert(home_fish.get_active_material(0).get_shader_parameter("marine_pattern") == MarinePack.PIGMENT[tid])
	w._open_showroom_at("leafy_seadragon")
	w.showroom._set_detail(true)
	w.showroom.still.button_pressed = true
	await snap("marine_showroom")
	assert(w.showroom.category_group == "海洋生物")
	var selected_rect: Rect2 = w.showroom.buttons["leafy_seadragon"].get_global_rect()
	assert(w.showroom.scroll.get_global_rect().has_point(selected_rect.get_center()))
	w.showroom.close()

	# Simulate one of each species in the real tank. Freeze the same poses
	# for both screenshots, with the normal aquarium lighting and glass.
	w.clear_all_livestock()
	w.rng.seed = 20261227
	for sid in MarinePack.all_ids():
		assert(w.release_fish(sid, 1).is_empty(), sid)
	assert(w.marine_nodes.size() == MarinePack.ENTRIES.size())
	for i in 150:
		w._update_fish(1.0 / 30.0)
	for fish in w.fishes:
		var bounds: AABB = fish.node.transform * fish.swim_bounds
		assert(bounds.end.y <= w.habitat.water_y + 0.01, fish.species)
	w.set_process(false)
	w.hud_root.hide()
	w.home_toast_panel.hide()
	w.cam_dist = 2.72
	w.cam_target = Vector3(0.0,0.72,0.0)
	w.cam_pitch = -0.085
	w.cam_yaw = -0.10
	w._update_camera_transform()
	for n in w.marine_nodes:
		n.get_node("FishMesh").set_instance_shader_parameter("pose_time", 5.0)
	for level in [false, true]:
		w.styles.set_style(level)
		for n in w.marine_nodes:
			assert(n.global_transform.is_finite())
			var mesh: MeshInstance3D = n.get_node("FishMesh")
			var mat: ShaderMaterial = mesh.get_active_material(0)
			var id: String = n.get_meta("marine_pack_id")
			assert(mat.get_shader_parameter("marine_motion") == MarinePack.MOTION.get(id, 1), id)
			assert(mat.get_shader_parameter("marine_pattern") == MarinePack.PIGMENT.get(id, 0), id)
			assert(mat.get_shader_parameter("detailed") == level, id)
		await snap("marine_tank_fine" if level else "marine_tank_low")
	print("OCEAN_WORLD_OK total=%d biomes=%s marine_seen=%d captured=%s scanned=%d home_delta=1" % [
		total, str(biome_counts), MarinePack.ENTRIES.size(), tid, scanned
	])
	quit()
