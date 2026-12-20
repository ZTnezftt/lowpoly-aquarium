extends SceneTree

const Species = preload("res://scripts/ai/species.gd")
const Habitat = preload("res://scripts/ai/habitat.gd")

func _initialize() -> void:
	run.call_deferred()

func check_floor(w: Node3D, env: Habitat) -> void:
	for x in [-0.8, Habitat.DROP_X - 0.001, Habitat.DROP_X, 0.7]:
		var y: float = w.designer.get_sand_height_at(x, 0.1)
		assert(is_equal_approx(env.sand_y(x, 0.1), y))
		assert(is_equal_approx(env.depth(x, 0.1), env.water_y - y))
		if env.tidal:
			assert(is_equal_approx(y, w.tidal_tank.sand_height_at(x, 0.1)))
			assert(env.sand_normal(x, 0.1).y > 0.9)

func run() -> void:
	var w = preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var env: Habitat = w.habitat
	assert(not env.tidal and env.water_y == w.water_level)
	check_floor(w, env)
	var old_x: float = w.tank_half_x
	w.tank_half_x += 0.25
	assert(env.half_x == w.tank_half_x)
	w.tank_half_x = old_x
	assert(w.stock_specs.size() == 21)
	for id in w.stock_specs:
		var profile := Species.get_profile(id)
		assert(Species.SPECIES_PROFILES.has(id) or id in ["german_ram", "threadfin_rainbow"])
		assert(not profile.traits.is_empty(), id)
	assert(Species.CRITTER_GROUPS.size() == 13)
	for id in Species.CRITTER_GROUPS:
		assert(w.critter_colony(id) != null, id)
	w.designer.restore_default_scene()
	check_floor(w, env)
	w.designer.start_tidal_tank_scene()
	assert(env.tidal)
	check_floor(w, env)
	var old_water := env.water_y
	w._toggle_tidal_test()
	for i in 30:
		w.tidal_tank._process(1.0 / 30.0)
	assert(env.ebbing and env.water_y < old_water and env.water_y == w.tidal_tank.water_y)
	var count: int = w.stock_count("corydoras")
	var error: String = w.release_fish("corydoras", 1)
	assert(error.is_empty(), error)
	assert(w.stock_count("corydoras") == count + 1)
	var pos: Vector3 = w.fishes.back().pos
	assert(pos.x < Habitat.DROP_X)
	assert(is_equal_approx(pos.y, maxf(0.24, w.tidal_tank.sand_height_at(pos.x, pos.z) + 0.13)))
	w.designer.start_blank_empty_scene()
	assert(not env.tidal and env.water_y == w.water_level)
	check_floor(w, env)
	print("AI contracts OK")
	quit()
