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

	# 1. Overhead top-down view shot to visually verify moon jellyfish through water surface
	w.cam_yaw = 0.0
	w.cam_pitch = -1.05
	w.cam_dist = 3.8
	w.cam_target = Vector3(0.0, 0.55, 0.0)
	w._update_camera_transform()
	for i in range(6):
		await RenderingServer.frame_post_draw
	var shot_path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/verify_topdown_jelly.png")
	assert(root.get_texture().get_image().save_png(shot_path) == OK)

	# 2. Sculpt a tall sand hill in the center and verify NO creature clips below sand!
	for _k in range(16):
		w.designer.sand.sculpt(Vector3(0.0, 0.2, 0.0), 0.25, 0.65, 0)
	w.designer._rebuild_sand_geometry()
	var peak_y: float = w.habitat.sand_y(0.0, 0.0)
	assert(peak_y > 0.45, "Expected sculpted sand mound > 0.45m, got %.2f" % peak_y)

	# Step simulation for 60 frames
	for _f in range(60):
		await process_frame

	for f in w.fishes:
		var p: Vector3 = f.pos
		var sy: float = w.habitat.sand_y(p.x, p.z)
		assert(p.y >= sy + 0.05, "Fish %s clipped sand: y=%.3f sand=%.3f" % [String(f.species), p.y, sy])
	for c in w.exotic_fauna._creatures:
		var p: Vector3 = c.pos
		var sy: float = w.habitat.sand_y(p.x, p.z)
		assert(p.y >= sy - 0.005, "Exotic %s clipped sand: y=%.3f sand=%.3f" % [String(c.species), p.y, sy])
	for s in w.bottom_critters._snails:
		var sy: float = w.habitat.sand_y(s.pos.x, s.pos.z)
		assert(s.pos.y >= sy - 0.005, "Snail clipped sand: y=%.3f sand=%.3f" % [s.pos.y, sy])
	for pl in w.bottom_critters._plecos:
		var sy: float = w.habitat.sand_y(pl.pos.x, pl.pos.z)
		assert(pl.pos.y >= sy - 0.005, "Pleco clipped sand: y=%.3f sand=%.3f" % [pl.pos.y, sy])

	print("JELLY_AND_SAND_OK peak_sand=%.2f fish=%d exotic=%d" % [peak_y, w.fishes.size(), w.exotic_fauna._creatures.size()])
	quit()
