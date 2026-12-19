extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	var args := OS.get_cmdline_user_args()
	var label := args[0].get_file() if args.size() else "preview"
	w.detailed_fish = not args.has("classic_fish")
	w.detailed_plants = not args.has("classic_plants")
	root.add_child(w)
	w.hud_root.hide()
	for frame in range(50):
		await RenderingServer.frame_post_draw
	var t := Time.get_ticks_usec()
	for frame in range(120):
		await RenderingServer.frame_post_draw
	print("Full scene CPU+GPU ms/frame ", (Time.get_ticks_usec()-t)/120000.0, " primitives ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	if args.has("bench"):
		quit()
		return
	save(label+"_full")
	w.cam_target = Vector3(0, 0.54, 0)
	w.cam_pitch = -0.13
	w.cam_yaw = 0
	w.cam_dist = 2.35
	w._update_camera_transform()
	w._drop_food_pellets()
	for frame in range(20):
		await RenderingServer.frame_post_draw
	save(label+"_tank")
	w.set_process(false)
	for child in w.get_children():
		if child is Node3D and not (child is Light3D or child==w.cam_pivot):
			child.hide()
	var env := w.world_env.environment
	env.background_color = Color("164053")
	env.volumetric_fog_enabled = false
	w.cam_target = Vector3.ZERO
	w.cam_pivot.position = Vector3.ZERO
	w.cam_pivot.rotation = Vector3.ZERO
	w.camera.position = Vector3(0,0,3)
	w.camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	w.camera.size = 1.38
	var objects := []
	for i in range(3):
		var id: String = ["betta","guppy","goldfish"][i]
		var fish = w.fishes.filter(func(f): return f.species==id)[0].node
		fish.show()
		fish.position = [Vector3(-0.52,0.31,0),Vector3(0.52,0.31,0),Vector3(0,-0.31,0)][i]
		fish.rotation = Vector3(0,1.73,0)
		fish.scale = Vector3.ONE*0.82
		objects.append(fish)
	for frame in range(8):
		await RenderingServer.frame_post_draw
	save(label+"_fish")
	for o in objects:
		o.hide()
	w.cam_pivot.rotation.x = -0.38
	w.camera.size = 1.56
	for i in range(4):
		var cfg: Dictionary = w.designer.PLANT_ASSETS[[0,4,2,6][i]]
		var plant = w.designer.plant_scene([0,4,2,6][i]).instantiate()
		w.add_child(plant)
		plant.position = Vector3(-0.99+i*0.67,-0.38,0)
		w._apply_caustics_recursive(plant,cfg.sway,0.68)
	for frame in range(8):
		await RenderingServer.frame_post_draw
	save(label+"_plants")
	assert(w.fishes.size() == 38)
	w._toggle_design_mode()
	var editor := w.designer
	editor.start_blank_empty_scene()
	for i in range(7):
		editor.plant_idx = i
		editor._spawn_plant_asset(Vector3((i-3)*0.36,0,0))
	assert(editor.placed_nodes.size() == 7)
	w._toggle_filter_flow()
	editor._undo_last()
	assert(editor.placed_nodes.size() == 6)
	editor._clear_placed()
	editor.restore_default_scene()
	w._toggle_design_mode()
	assert(editor.placed_nodes.is_empty() and not editor.active)
	print("LIFE_TEST_OK")
	quit()

func save(label: String) -> void:
	var path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/life_"+label+".png")
	var err := root.get_texture().get_image().save_png(path)
	assert(err==OK)
