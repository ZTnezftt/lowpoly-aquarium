extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	var s = w.bottom_critters._snails[2] # mystery_snail
	var s2 = w.bottom_critters._snails[0] # nerite_snail
	s.pos = Vector3(-0.08, w.designer.get_sand_height_at(-0.08, 0.35), 0.35)
	s2.pos = Vector3(0.08, w.designer.get_sand_height_at(0.08, 0.35), 0.35)
	w.bottom_critters._apply_surface_transform(s.root, s.pos, 0.6, Vector3.UP, 1.8)
	w.bottom_critters._apply_surface_transform(s2.root, s2.pos, -0.5, Vector3.UP, 1.8)
	w.cam_target = Vector3(0.0, s.pos.y + 0.04, 0.35)
	w.cam_dist = 0.55
	w.cam_pitch = -0.32
	w.cam_yaw = 0.0
	w._update_camera_transform()
	w.hud_root.hide()
	for _i in range(6):
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../godot_shots/snail_closeup.png"))
	print("SNAIL_OK")
	quit()
