extends SceneTree

# Capture before and after a structural change with the same engine and machine.
# One row per scene, step and colony, in the order listed below.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Expected one output path after --")
		quit(1)
		return
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	if not file:
		push_error("Cannot open trace output")
		quit(1)
		return
	var w = preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	for mode in ["blank", "preset", "tidal"]:
		if mode == "preset": w.designer.restore_default_scene()
		if mode == "tidal": w.designer.start_tidal_tank_scene()
		var groups := [
			w.fishes, w.shrimp_colony._shrimps, w.crab_colony._crabs,
			w.bottom_critters._snails, w.bottom_critters._plecos, w.exotic_fauna._creatures,
		]
		for i in 450:
			if i == 100: w._drop_food_pellets()
			if mode == "tidal":
				if i == 120 or i == 330: w._toggle_tidal_test()
				w.tidal_tank._process(1.0 / 30)
			w._process(1.0 / 30)
			for j in groups.size():
				var points := PackedVector3Array()
				for agent in groups[j]: points.append(agent.pos)
				file.store_line(str(mode, " ", i, " ", j, " ", hash(points)))
	file.close()
	quit()
