extends SceneTree

const Hunger = preload("res://scripts/ai/hunger.gd")
const FishMotion = preload("res://scripts/ai/fish_motion.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	await process_frame
	w.designer.restore_default_scene()
	w.populate_default_livestock()

	assert(w.fishes.size() > 0, "Expected fish")
	assert(w.shrimp_colony._shrimps.size() > 0, "Expected shrimp")
	assert(w.crab_colony._crabs.size() > 0, "Expected crabs")
	assert(w.exotic_fauna._creatures.size() > 0, "Expected exotics")

	# 1. Verify unified hunger initialized across all creature types
	for f in w.fishes:
		assert(f.has("hunger"), "Fish missing hunger")
	for s in w.shrimp_colony._shrimps:
		assert(s["forage"].has("hunger"), "Shrimp missing hunger")
	for c in w.crab_colony._crabs:
		assert(c["forage"].has("hunger"), "Crab missing hunger")
	for e in w.exotic_fauna._creatures:
		assert(e.has("hunger"), "Exotic missing hunger")

	# 2. Verify stuffed fish ignore food
	for f in w.fishes:
		f["hunger"] = 0.05
		f["meals_eaten"] = 0
		f["bite_cooldown"] = 0.0
	w._drop_food_pellets("general_pellet")
	var initial_pellets: int = w.pellets.size()
	assert(initial_pellets > 0)
	for _i in range(20):
		w.fish_ai.step(w, 0.05)
	assert(w.pellets.size() == initial_pellets, "Stuffed fish should not eat pellets")

	# 3. Verify hungry fish actively forage, eat pellets, and become more satiated
	var target_fish: Dictionary = w.fishes[0]
	target_fish["hunger"] = 0.85
	target_fish["bite_cooldown"] = 0.0
	var before_h: float = float(target_fish["hunger"])
	# Place a pellet right ahead of target_fish
	var p0: Dictionary = w.pellets[0]
	p0["pos"] = (target_fish["pos"] as Vector3) + Vector3(0.18, 0.0, 0.0)
	p0["age"] = 1.0
	var ate := false
	for _i in range(80):
		w.fish_ai.step(w, 0.05)
		if int(target_fish.get("meals_eaten", 0)) > 0:
			ate = true
			break
	assert(ate, "Hungry fish must eat reachable pellet")
	assert(float(target_fish["hunger"]) < before_h - 0.15, "Eating must reduce fish hunger")

	# 4. Verify hunger increases over time
	var h_after_eat: float = float(target_fish["hunger"])
	Hunger.tick(target_fish, 45.0)
	assert(float(target_fish["hunger"]) > h_after_eat + 0.05, "Hunger must rise over time")

	print("HUNGER_FEEDING_OK meals=%d hunger_after=%.2f label=%s" % [int(target_fish["meals_eaten"]), float(target_fish["hunger"]), Hunger.label(target_fish)])
	quit()
