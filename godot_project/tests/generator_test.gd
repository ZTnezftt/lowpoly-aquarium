extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func click(button: Button) -> void:
	var p := button.get_global_rect().get_center()
	for state in [true,false]:
		var e := InputEventMouseButton.new()
		e.position = p
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = state
		root.push_input(e)
		await process_frame

func capture(label: String) -> void:
	for i in range(5):
		await RenderingServer.frame_post_draw
	var file := ProjectSettings.globalize_path("res://").path_join("../godot_shots/generator_"+label+"_"+str(root.size.x)+".png")
	assert(root.get_texture().get_image().save_png(file) == OK)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var d := w.designer
	var page := d.generator
	if "--generator" in OS.get_cmdline_user_args():
		assert(page.visible and not d.active)
		await capture("direct")
		await click(page.back_button)
	await capture("home")
	assert(w.hud_root.visible and not page.visible)
	w._toggle_settings_popover()
	await process_frame
	await click(w.generator_btn)
	assert(page.visible and not d.active)
	await click(page.back_button)
	assert(w.hud_root.visible and not d.active)
	var key := InputEventKey.new()
	key.keycode = KEY_G
	key.pressed = true
	root.push_input(key)
	await process_frame
	assert(page.visible and not d.active)
	await click(page.apply_button)
	assert(d.active and d.current_tool == 1 and not page.visible)
	d._select_tool(0)
	await capture("editor")
	w.studio_dock.generator_requested.emit(1)
	await capture("rock")
	assert(page.visible and page.tool == 1)
	var original := d.template.rock_seed
	page._randomize()
	assert(page.draft.rock_seed != original)
	await click(page.back_button)
	assert(not page.visible and d.current_tool == 0 and d.template.rock_seed == original)
	w.studio_dock.generator_requested.emit(1)
	await process_frame
	await click(page.tabs[1])
	await capture("wood")
	assert(page.tool == 2)
	var mouse := InputEventMouseButton.new()
	mouse.position = page.stage.get_global_rect().get_center()
	mouse.pressed = true
	mouse.button_index = MOUSE_BUTTON_WHEEL_UP
	var distance := w.cam_dist
	root.push_input(mouse)
	mouse.pressed = false
	root.push_input(mouse)
	await process_frame
	assert(page.zoom > 1.0 and w.cam_dist == distance)
	page._preset(page.PRESETS[2][2])
	await process_frame
	page.seed_edit.value = 2222
	var mesh := page.model.mesh
	await click(page.apply_button)
	assert(not page.visible and d.current_tool == 2 and d.template.wood_seed == 2222)
	d._place_template(Vector3.ZERO)
	assert(d.placed_nodes[-1].mesh.get_aabb() == mesh.get_aabb())
	await capture("placement")
	d._undo_last()
	w.studio_dock.generator_requested.emit(1)
	await process_frame
	page.seed_edit.value = 986
	await click(page.apply_button)
	assert(d.current_tool == 1 and d.template.rock_seed == 986)
	d._place_template(Vector3.ZERO)
	assert(d.placed_nodes.size() == 1)
	w._toggle_design_mode()
	assert(not d.active and not page.visible)
	print("GENERATOR_TEST_OK")
	quit()
