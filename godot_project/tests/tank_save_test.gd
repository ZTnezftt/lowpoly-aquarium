extends SceneTree

const TankStorage = preload("res://scripts/tank_storage.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var tmp_path := "user://test_tank_save_%d.json" % Time.get_ticks_usec()
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame

	var d := w.designer

	# --- Case 0: True empty tank (0 scenery, 0 fish, 0 critters) save & reload ---
	d.start_blank_empty_scene()
	w.clear_all_livestock()
	assert(w.fishes.is_empty(), "Expected 0 fish after clear_all_livestock")
	for cid_v: Variant in w.CRITTER_GROUPS:
		assert(w.stock_count(String(cid_v)) == 0, "Expected 0 %s after clear" % String(cid_v))
	assert(w.save_tank(tmp_path), "save empty tank failed")
	w.populate_default_livestock()
	assert(w.fishes.size() == 62, "populate_default_livestock should spawn 62 fish")
	assert(w.load_tank(tmp_path), "load empty tank failed")
	assert(w.fishes.is_empty(), "Loaded empty tank must have 0 fish")
	for cid_v: Variant in w.CRITTER_GROUPS:
		assert(w.stock_count(String(cid_v)) == 0, "Loaded empty tank must have 0 %s" % String(cid_v))

	# --- Case 1: Release exact species from empty tank + custom scenery + save/reload ---
	d.sand.sand_w = 2.6
	d.sand.sand_d = 1.4
	d.tank_h = 0.85
	w._fit_tank_to_sand()
	d.brush_radius = 0.40
	for _i in 6:
		d.sculpt_sand_at(Vector3(-0.3, 0.0, 0.1), 0.12)
	d._rebuild_sand_geometry()
	var mound_h: float = d.sand.base_height_at(-0.3, 0.1)
	assert(mound_h > 0.12, "Expected sculpted mound > 0.12, got %f" % mound_h)

	# Place lifted, rotated, non-uniformly scaled stone
	d._select_tool(1)
	d._place_template(Vector3(-0.4, 0.0, 0.1))
	var rock: Node3D = d.placed_nodes.back()
	rock.position = Vector3(-0.4, 0.28, 0.1)
	rock.basis = Basis.from_euler(Vector3(0.22, 0.75, -0.14)).orthonormalized()
	rock.scale = Vector3(1.25, 0.90, 1.10)
	var rock_c = d.surface.contacts.back()
	rock_c.rebuild_profile((rock as MeshInstance3D).mesh, rock.rotation.y, rock.scale)
	rock_c.progress = 1.0
	rock_c.y_offset = rock.position.y - rock_c.seat(d.sand, Vector2(rock.position.x, rock.position.z))
	var rock_pos: Vector3 = rock.position
	var rock_rot: Vector3 = rock.rotation
	var rock_scl: Vector3 = rock.scale
	var rock_yoff: float = rock_c.y_offset

	# Place driftwood (tests non-String keys in wood_forks / PackedVector3Array)
	d._select_tool(2)
	d._place_template(Vector3(0.35, 0.0, -0.15))
	var wood: Node3D = d.placed_nodes.back()
	wood.rotation_degrees = Vector3(0, 42, 0)
	wood.scale = Vector3.ONE * 0.80
	var wood_pos: Vector3 = wood.position
	var wood_rot: Vector3 = wood.rotation
	var wood_scl: Vector3 = wood.scale

	# Place procedural coral
	d._select_tool(3)
	d.plant_idx = d.PLANT_ASSETS.find_custom(func(item): return item.get("coral_kind") == "bubble_anemone") # bubble_anemone
	d.plant_scale = 1.35
	d._spawn_plant_asset(Vector3(0.65, 0.0, 0.22))
	var coral: Node3D = d.placed_nodes.back()
	coral.scale = Vector3.ONE * 1.35
	var coral_pos: Vector3 = coral.position
	var coral_scl: Vector3 = coral.scale

	# Release exact custom livestock FROM ZERO FISH
	d.set_filter_mode(2) # STREAM_WAVEMAKER
	w.filter_flow_enabled = false
	w._sync_filter_params()
	w._apply_mood(2)
	w.selected_food_type = "algae_wafer"
	assert(w.release_fish("tetra", 3).is_empty())
	assert(w.release_fish("betta", 1).is_empty())
	assert(w.release_fish("corydoras", 2).is_empty())
	assert(w.release_fish("cherry_shrimp", 2).is_empty())
	assert(w.release_fish("fiddler_crab", 1).is_empty())
	assert(w.release_fish("nerite_snail", 1).is_empty())
	assert(w.release_fish("pleco", 1).is_empty())
	assert(w.release_fish("moon_jelly", 1).is_empty())
	assert(w.release_fish("garden_eel", 2).is_empty())
	assert(w.release_fish("seahorse", 2).is_empty())
	assert(w.release_fish("lanternfish", 1).is_empty())

	assert(w.save_tank(tmp_path), "save_tank failed")
	assert(TankStorage.has_save(tmp_path), "Save file missing")

	# Overwrite with default showcase tank (62 fish + 28 critters) & reset settings
	d.start_blank_empty_scene()
	w.populate_default_livestock()
	d.sand.sand_w = 3.2
	d.sand.sand_d = 1.7
	d.tank_h = 1.45
	d.set_filter_mode(0)
	w.filter_flow_enabled = true
	w._apply_mood(0)
	w.selected_food_type = "general_pellet"
	assert(w.fishes.size() == 62)

	# Load back and verify EXACT livestock + scenery restoration!
	assert(w.load_tank(tmp_path), "load_tank failed")
	assert(d.tank_mode == 0)
	assert(is_equal_approx(d.sand.sand_w, 2.6))
	assert(is_equal_approx(d.sand.sand_d, 1.4))
	assert(is_equal_approx(d.tank_h, 0.85))
	assert(is_equal_approx(w.tank_half_x, 1.3))
	assert(is_equal_approx(w.tank_half_z, 0.7))
	assert(absf(d.sand.base_height_at(-0.3, 0.1) - mound_h) < 0.005, "Sculpted sand mound must persist")
	assert(d.placed_nodes.size() == 3, "Expected 3 placed nodes, got %d" % d.placed_nodes.size())

	var r2: Node3D = d.placed_nodes[0]
	assert(r2.position.distance_to(rock_pos) < 0.005)
	assert(r2.rotation.distance_to(rock_rot) < 0.01)
	assert(r2.scale.distance_to(rock_scl) < 0.01)
	var found_yoff := false
	for c in d.surface.contacts:
		if c.node == r2:
			found_yoff = absf(c.y_offset - rock_yoff) < 0.005
	assert(found_yoff, "Rock y_offset must persist")

	var wd2: Node3D = d.placed_nodes[1]
	assert(wd2.position.distance_to(wood_pos) < 0.005)
	assert(wd2.rotation.distance_to(wood_rot) < 0.01)
	assert(wd2.scale.distance_to(wood_scl) < 0.01)

	var cr2: Node3D = d.placed_nodes[2]
	assert(cr2.has_meta("coral_kind") and String(cr2.get_meta("coral_kind")) == "bubble_anemone")
	assert(cr2.position.distance_to(coral_pos) < 0.005)
	assert(cr2.scale.distance_to(coral_scl) < 0.01)

	assert(w.filter_sys.mode == 2)
	assert(not w.filter_flow_enabled)
	assert(w.current_mood == 2)
	assert(w.selected_food_type == "algae_wafer")

	assert(w.fishes.size() == 9, "Expected exact 9 fish, got %d" % w.fishes.size())
	assert(w.stock_count("seahorse") == 2 and w.stock_count("lanternfish") == 1)
	assert(w.marine_nodes.size() == 3)
	assert(w.stock_count("tetra") == 3)
	assert(w.stock_count("betta") == 1)
	assert(w.stock_count("corydoras") == 2)
	assert(w.stock_count("guppy") == 0)
	assert(w.stock_count("clownfish") == 0)
	assert(w.stock_count("cherry_shrimp") == 2)
	assert(w.stock_count("crystal_shrimp") == 0)
	assert(w.stock_count("fiddler_crab") == 1)
	assert(w.stock_count("vampire_crab") == 0)
	assert(w.stock_count("nerite_snail") == 1)
	assert(w.stock_count("pleco") == 1)
	assert(w.stock_count("garden_eel") == 2)
	assert(w.stock_count("moon_jelly") == 1)
	assert(w.stock_count("axolotl") == 0)

	# --- Case 2: Tidal tank state ---
	d.start_tidal_tank_scene()
	w.tidal_tank.set_target_tide(0.0)
	w.tidal_tank.auto_cycle = true
	assert(w.save_tank(tmp_path))
	d.start_blank_empty_scene()
	assert(w.load_tank(tmp_path))
	assert(d.tank_mode == 2 and w.tidal_tank.active)
	assert(is_equal_approx(w.tidal_tank.target_tide, 0.0))
	assert(w.tidal_tank.auto_cycle)

	# --- Case 3: Default preset with hidden & moved preset item ---
	d.restore_default_scene()
	var p0: Node3D = d.preset_items[0]
	var p1: Node3D = d.preset_items[1]
	p0.visible = false
	p1.position += Vector3(0.15, 0.0, -0.08)
	p1.scale = Vector3.ONE * 1.2
	var p1_pos: Vector3 = p1.position
	assert(w.save_tank(tmp_path))
	d.start_blank_empty_scene()
	assert(w.load_tank(tmp_path))
	assert(d.tank_mode == 1)
	assert(not d.preset_items[0].visible)
	assert(d.preset_items[1].position.distance_to(p1_pos) < 0.005)
	assert(d.preset_items[1].scale.distance_to(Vector3.ONE * 1.2) < 0.01)

	# --- Case 4: Unlimited stocking + remove_fish + showroom add/remove UI ---
	d.start_blank_empty_scene()
	w.clear_all_livestock()
	assert(w.release_fish("tetra", 25).is_empty(), "Should release 25 tetras")
	assert(w.release_fish("cherry_shrimp", 20).is_empty(), "Should exceed old 16 shrimp cap")
	assert(w.release_fish("axolotl", 8).is_empty(), "Should exceed old 4 axolotl cap")
	assert(w.release_fish("moon_jelly", 8).is_empty(), "Should exceed old 6 jelly cap")
	assert(w.release_fish("fiddler_crab", 6).is_empty(), "Should release 6 fiddler crabs")
	assert(w.release_fish("nerite_snail", 6).is_empty(), "Should release 6 nerite snails")
	assert(w.release_fish("pleco", 3).is_empty(), "Should release 3 plecos")
	assert(w.stock_count("tetra") == 25)
	assert(w.stock_count("cherry_shrimp") == 20)
	assert(w.stock_count("axolotl") == 8)
	assert(w.stock_count("moon_jelly") == 8)
	assert(w.stock_count("fiddler_crab") == 6)
	assert(w.stock_count("nerite_snail") == 6)
	assert(w.stock_count("pleco") == 3)

	# Partial removal across all categories
	assert(w.remove_fish("tetra", 10).is_empty())
	assert(w.remove_fish("cherry_shrimp", 7).is_empty())
	assert(w.remove_fish("axolotl", 3).is_empty())
	assert(w.remove_fish("moon_jelly", 2).is_empty())
	assert(w.remove_fish("fiddler_crab", 2).is_empty())
	assert(w.remove_fish("nerite_snail", 2).is_empty())
	assert(w.remove_fish("pleco", 1).is_empty())
	await process_frame
	# Ensure no dangling node/material refs after freeing
	w._apply_style(true)
	w._apply_mood(0)
	assert(w.stock_count("tetra") == 15)
	assert(w.stock_count("cherry_shrimp") == 13)
	assert(w.stock_count("axolotl") == 5)
	assert(w.stock_count("moon_jelly") == 6)
	assert(w.stock_count("fiddler_crab") == 4)
	assert(w.stock_count("nerite_snail") == 4)
	assert(w.stock_count("pleco") == 2)
	assert(w.fishes.size() == 15)

	# Save and reload reduced high-count stock
	assert(w.save_tank(tmp_path))
	w.clear_all_livestock()
	assert(w.fishes.is_empty())
	assert(w.load_tank(tmp_path))
	assert(w.stock_count("tetra") == 15)
	assert(w.stock_count("cherry_shrimp") == 13)
	assert(w.stock_count("axolotl") == 5)
	assert(w.stock_count("moon_jelly") == 6)
	assert(w.stock_count("fiddler_crab") == 4)
	assert(w.stock_count("nerite_snail") == 4)
	assert(w.stock_count("pleco") == 2)

	# Removing to 0 and removing when empty
	assert(w.remove_fish("pleco", 10).is_empty())
	assert(w.stock_count("pleco") == 0)
	assert(not w.remove_fish("pleco", 1).is_empty(), "Removing absent pleco should return error")
	assert(not w.remove_fish("ray", 1).is_empty(), "Removing absent ray should return error")

	# Stock controls live on the dock. The showroom only observes the tank.
	w._open_studio("livestock")
	var dock = w.studio_dock
	var card: Dictionary = dock.bio_cards["tetra"]
	assert(not card.minus_btn.disabled and card.count_lbl.text == "×15")
	card.plus5_btn.pressed.emit()
	card.plus_btn.pressed.emit()
	assert(w.stock_count("tetra") == 21 and card.count_lbl.text == "×21")
	card.minus_btn.pressed.emit()
	assert(w.stock_count("tetra") == 20 and card.count_lbl.text == "×20")
	dock._adjust_stock("tetra", -20)
	assert(w.stock_count("tetra") == 0 and card.minus_btn.disabled)
	dock._set_bio_group("marine")
	var marine: Dictionary = dock.bio_cards["emperor_angelfish"]
	assert(marine.panel.visible and not card.panel.visible)
	marine.plus_btn.pressed.emit()
	assert(w.marine_nodes.size() == 1 and marine.count_lbl.text == "×1")
	w._open_showroom_at("emperor_angelfish")
	await process_frame
	var panel = w.showroom
	assert(panel != null and panel.active)
	assert("(1)" in panel.buttons["emperor_angelfish"].text)
	var tank_mesh: MeshInstance3D = w.marine_nodes[0].get_node("FishMesh")
	var tank_mat: ShaderMaterial = tank_mesh.get_active_material(0)
	assert(tank_mat.get_shader_parameter("marine_pattern") == 1)
	var previous: bool = w.styles.detailed
	panel._set_detail(not previous)
	assert(w.styles.detailed == previous and tank_mat.get_shader_parameter("detailed") == previous)
	panel.close()
	marine.minus_btn.pressed.emit()
	assert(w.marine_nodes.is_empty() and marine.minus_btn.disabled)
	w._close_studio()

	TankStorage.delete_save(tmp_path)
	assert(not TankStorage.has_save(tmp_path))
	print("TANK_SAVE_ALL_OK")
	w.queue_free()
	quit()
