extends SceneTree

const FoodCatalog = preload("res://scripts/ai/food_catalog.gd")
const Species = preload("res://scripts/ai/species.gd")
const MarinePack = preload("res://scripts/marine_fish_pack.gd")
const FreshwaterPack = preload("res://scripts/freshwater_fish_pack.gd")

func _initialize() -> void:
	run.call_deferred()

func _clear_pellets(w: Node3D) -> void:
	for p: Dictionary in w.pellets:
		var n: Node3D = p.get("node") as Node3D
		if is_instance_valid(n):
			n.queue_free()
	w.pellets.clear()

func _find_fish(w: Node3D, species_id: String) -> Dictionary:
	for f: Dictionary in w.fishes:
		if String(f["species"]) == species_id:
			return f
	return {}

func _spawn_test_pellet(w: Node3D, pos: Vector3, food_type: String, age: float = 4.0) -> void:
	var mi := MeshInstance3D.new()
	mi.position = pos
	w.add_child(mi)
	var cfg: Dictionary = FoodCatalog.get_food(food_type)
	w.pellets.append({
		"node": mi,
		"pos": pos,
		"age": age,
		"food_type": food_type,
		"sink_speed": float(cfg.get("sink_speed", 0.058)),
		"drift_scale": float(cfg.get("drift_scale", 0.72)),
		"max_sink_depth": float(cfg.get("max_sink_depth", 0.0)),
		"ttl": float(cfg.get("ttl", 14.0)),
		"settles_to_benthic": bool(cfg.get("settles_to_benthic", false)),
		"benthic_portions": int(cfg.get("benthic_portions", 3)),
		"benthic_ttl": float(cfg.get("benthic_ttl", 45.0)),
	})

func run() -> void:
	# 1. Verify JSON catalogs loaded cleanly
	var food_ids: Array[String] = FoodCatalog.get_all_ids()
	assert(food_ids.size() == 6, "Expected 6 foods, got %d" % food_ids.size())
	for fid in ["general_pellet", "floating_flake", "protein_pellet", "algae_wafer", "shrimp_pellet", "crab_pellet"]:
		assert(FoodCatalog.has_food(fid), "Missing food %s" % fid)
	assert(Species.SPECIES_PROFILES.size() == 21 + MarinePack.ENTRIES.size())
	assert(Species.CRITTER_PROFILES.size() == 10, "Expected 10 critter profiles, got %d" % Species.CRITTER_PROFILES.size())

	# 2. Verify model pack is display-only (no traits/diet fields)
	for entry: Dictionary in FreshwaterPack.ENTRIES + MarinePack.ENTRIES:
		assert(not entry.has("traits"), "Model entry %s must not contain traits" % str(entry.get("id", "")))
		assert(not entry.has("diet"), "Model entry %s must not contain diet" % str(entry.get("id", "")))

	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame

	# 3. Verify picky eating: ordinary midwater/surface fish ignore benthic shrimp/crab pellets
	_clear_pellets(w)
	w.clear_food()
	var drop_pos := Vector3(0.0, 0.55, 0.0)
	_spawn_test_pellet(w, drop_pos, "shrimp_pellet", 4.0)
	_spawn_test_pellet(w, drop_pos + Vector3(0.08, 0.0, 0.0), "crab_pellet", 4.0)
	for f: Dictionary in w.fishes:
		f["bite_cooldown"] = 0.0
		if String(f["species"]) in ["tetra", "guppy", "danio", "angelfish", "betta", "bluetang", "corydoras"]:
			f["pos"] = drop_pos + Vector3(-0.22, 0.0, 0.0)
			f["vel"] = Vector3.RIGHT * 0.2
	w._update_fish(0.05)
	for sid in ["tetra", "guppy", "danio", "angelfish", "betta", "bluetang"]:
		var f: Dictionary = _find_fish(w, sid)
		assert(int(f["ai_state"]) != w.FishAI.State.FORAGE, "%s should ignore shrimp/crab pellets" % sid)
	var cory: Dictionary = _find_fish(w, "corydoras")
	assert(int(cory["ai_state"]) == w.FishAI.State.FORAGE, "corydoras should forage on shrimp_pellet")

	# 4. Verify settling handoff to food_registry -> shrimp consumes it
	_clear_pellets(w)
	w.clear_food()
	var floor_y: float = w.habitat.sand_y(0.0, 0.0)
	_spawn_test_pellet(w, Vector3(0.0, floor_y + 0.025, 0.0), "shrimp_pellet", 0.5)
	w._update_pellets(0.2)
	assert(w.pellets.is_empty(), "Settled shrimp_pellet should leave water-column pellets")
	assert(w.food_registry.count() == 1, "Settled shrimp_pellet should register in food_registry")
	var sh: Dictionary = w.shrimp_colony._shrimps[0]
	sh["pos"] = Vector3(-0.25, w.habitat.sand_y(-0.25, 0.0) + 0.002, 0.0)
	w.shrimp_colony.clear_foraging()
	var sh_ate := false
	for _i in 240:
		w.shrimp_colony.step(w, 0.05)
		if int(sh["forage"]["eaten_count"]) >= 1:
			sh_ate = true
			break
	assert(sh_ate, "Shrimp should consume settled shrimp_pellet from food_registry")

	# 5. Verify preference ranking: equidistant protein_pellet vs floating_flake
	# betta prefers protein_pellet (1.50 > 0.85); danio prefers floating_flake (1.45 > 0.85)
	_clear_pellets(w)
	w.clear_food()
	var base_p := Vector3(0.0, 0.80, 0.0)
	var flake_p := base_p + Vector3(-0.30, 0.0, 0.0)
	var prot_p := base_p + Vector3(0.30, 0.0, 0.0)
	_spawn_test_pellet(w, flake_p, "floating_flake", 4.0)
	_spawn_test_pellet(w, prot_p, "protein_pellet", 4.0)

	var betta: Dictionary = _find_fish(w, "betta")
	var danio: Dictionary = _find_fish(w, "danio")
	for other: Dictionary in w.fishes:
		if other != betta and other != danio:
			other["bite_cooldown"] = 10.0
	betta["pos"] = base_p
	betta["vel"] = Vector3.FORWARD * 0.1
	betta["bite_cooldown"] = 0.0
	danio["pos"] = base_p
	danio["vel"] = Vector3.FORWARD * 0.1
	danio["bite_cooldown"] = 0.0
	w._update_fish(0.05)
	assert(int(betta["ai_state"]) == w.FishAI.State.FORAGE and float(betta["vel"].x) > 0.0, "betta should steer toward protein_pellet (+X)")
	assert(int(danio["ai_state"]) == w.FishAI.State.FORAGE and float(danio["vel"].x) < 0.0, "danio should steer toward floating_flake (-X)")

	# 6. Verify bottom critters foraging diet filtering (nerite_snail, assassin_snail, pleco)
	_clear_pellets(w)
	w.clear_food()
	var nerite = null
	var assassin = null
	for s in w.bottom_critters._snails:
		s.glass.active = false
		s.glass.wait = 999.0
		if s.kind == "nerite_snail" and nerite == null:
			nerite = s
		elif s.kind == "assassin_snail" and assassin == null:
			assassin = s
	assert(nerite != null and assassin != null)
	w.bottom_critters.clear_foraging()
	nerite.pos = Vector3(-0.30, w.habitat.sand_y(-0.30, 0.0), 0.0)
	assassin.pos = Vector3(-0.30, w.habitat.sand_y(-0.30, 0.0), 0.0)
	var pleco = w.bottom_critters._plecos[0]
	pleco.glass.active = false
	pleco.glass.wait = 999.0
	pleco.pos = Vector3(-0.35, w.habitat.sand_y(-0.35, 0.25), 0.25)

	# Place protein_pellet only -> nerite & pleco ignore, assassin targets
	var fid_prot: int = w.place_food(Vector2(-0.18, 0.0), "protein_pellet", 2)
	for _i in 20:
		w.bottom_critters.step(w, 0.05)
	assert(int(nerite.forage["food_id"]) == -1, "nerite_snail must ignore protein_pellet")
	assert(int(pleco.forage["food_id"]) == -1, "pleco must ignore protein_pellet")
	assert(int(assassin.forage["food_id"]) == fid_prot, "assassin_snail must target protein_pellet")

	# Place algae_wafer -> nerite & pleco target and eat
	w.clear_food()
	w.bottom_critters.clear_foraging()
	var fid_alg: int = w.place_food(Vector2(-0.26, 0.02), "algae_wafer", 4)
	nerite.pos = Vector3(-0.28, w.habitat.sand_y(-0.28, 0.02), 0.02)
	pleco.pos = Vector3(-0.38, w.habitat.sand_y(-0.38, 0.02), 0.02)
	var nerite_ate := false
	var pleco_ate := false
	for _i in 180:
		w.bottom_critters.step(w, 0.05)
		if int(nerite.forage["eaten_count"]) >= 1:
			nerite_ate = true
		if int(pleco.forage["eaten_count"]) >= 1:
			pleco_ate = true
		if nerite_ate and pleco_ate:
			break
	assert(nerite_ate, "nerite_snail should eat algae_wafer")
	assert(pleco_ate, "pleco should eat algae_wafer")

	# 7. Verify UI food selector switches dropped food type
	assert(w.food_selector != null and w.food_selector.item_count == 6)
	_clear_pellets(w)
	w._drop_food_pellets()
	assert(not w.pellets.is_empty() and String(w.pellets[0]["food_type"]) == "general_pellet")
	_clear_pellets(w)
	var alg_idx := -1
	for i in w.food_selector.item_count:
		if String(w.food_selector.get_item_metadata(i)) == "algae_wafer":
			alg_idx = i
			break
	assert(alg_idx >= 0)
	w.food_selector.select(alg_idx)
	w.food_selector.item_selected.emit(alg_idx)
	assert(w.selected_food_type == "algae_wafer")
	w._drop_food_pellets()
	assert(not w.pellets.is_empty() and String(w.pellets[0]["food_type"]) == "algae_wafer")

	print("FOOD_PREF_ALL_OK foods=", food_ids.size(), " fish=", Species.SPECIES_PROFILES.size(), " critters=", Species.CRITTER_PROFILES.size())
	w.queue_free()
	quit()
