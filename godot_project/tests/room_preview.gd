extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(world)
	var args := OS.get_cmdline_user_args()
	var label := args[0].get_file() if args.size() else "preview"
	for mode in range(3):
		world._apply_mood(mode)
		for frame in range(22):
			await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/room_%s_%d.png" % [label, mode])
		var err := root.get_texture().get_image().save_png(path)
		if err != OK:
			quit(err)
			return
	quit()
