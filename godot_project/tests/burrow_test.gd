extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var d := w.designer
	var b := d.burrow
	if not b.visible:
		assert(w.release_fish("ray", 1).is_empty())
	b.repeat = false
	assert(b.target.y > 0.4)
	var baseline := d.sand.sand_heights.duplicate()
	var shots := {48:"swim",95:"dig",143:"sink",195:"rest",343:"rise",395:"hollow",545:"end"}
	for frame in range(555):
		await RenderingServer.frame_post_draw
		if frame in shots:
			var path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/burrow_"+shots[frame]+".png")
			assert(root.get_texture().get_image().save_png(path)==OK)
			print(frame," ",b.phase," ",b.pit," ",b.covered)
	assert(b.pit == 0.0 and d.sand.sand_heights == baseline)
	w._toggle_design_mode()
	d.start_blank_empty_scene()
	d._select_tool(4)
	b.rest_seconds = 0.0
	var point := Vector3(.12, d.surface.height_at(.12,.43), .43)
	assert(d.handle_viewport_click(w.camera,w.camera.unproject_position(point),false,.05))
	assert(b.target.distance_to(Vector2(point.x,point.z)) < .025, "expected %s, hit %s, target %s" % [point,d.last_cursor_hit,b.target])
	for i in range(140): b._process(.1)
	assert(b.phase == b.Phase.REST)
	b.wake()
	assert(b.phase == b.Phase.RISE)
	b.stop()
	assert(not b.visible and b.pit == 0.0 and not b.is_processing())
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../godot_shots/burrow_editor.png"))
	print("BURROW_TEST_OK")
	quit()
