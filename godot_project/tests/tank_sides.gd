extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(world)
	world.hud_root.hide()
	var args := OS.get_cmdline_user_args()
	var label := args[0].get_file() if args.size() else "check"
	for side in [-1, 1]:
		for view in ["side", "low", "near"]:
			var low: bool = view == "low"
			world.cam_target = Vector3(0, 0.34, 0)
			world.cam_dist = 3.85
			world.cam_pitch = 0.22 if low else -0.09
			world.cam_yaw = side * (1.35 if low else PI / 2)
			if view == "near":
				world.cam_target = Vector3(0.25, 0.78, -0.15)
				world.cam_dist = 1.55
				world.cam_pitch = 0.45
			world._update_camera_transform()
			for frame in range(5):
				await RenderingServer.frame_post_draw
			var name := "tank_%s_%s_%s.png" % [label, "left" if side < 0 else "right", view]
			var path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/" + name)
			var err := root.get_texture().get_image().save_png(path)
			if err != OK:
				quit(err)
				return
	quit()
