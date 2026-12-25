extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func snap(label: String) -> void:
	for i in range(4):
		await RenderingServer.frame_post_draw
	var file := ProjectSettings.globalize_path("res://").path_join("../godot_shots/ui_" + label + ".png")
	assert(root.get_texture().get_image().save_png(file) == OK)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	await process_frame
	w.designer.restore_default_scene()
	w.populate_default_livestock()
	await snap("watch")

	# Open food popover + settings popover
	w._toggle_food_popover()
	w.settings_popover.show()
	await snap("popovers")
	w.food_popover.hide()
	w.settings_popover.hide()

	# Open unified StudioDock: Livestock tab (live tank!)
	w._open_studio("livestock")
	assert(w.studio_dock.is_open and not w.designer.active)
	await snap("dock_bio")

	# Switch to Scenery tab (plants/corals/rocks/wood/library) & verify direct placement!
	w.studio_dock.select_tab("scenery")
	assert(w.designer.active)
	w.studio_dock._activate_plant(0)
	var before_placed: int = w.designer.placed_nodes.size()
	var sand_px: Vector2 = w.camera.unproject_position(Vector3(0.0, w.designer.get_sand_height_at(0.0, 0.0), 0.0))
	w.designer.handle_viewport_click(w.camera, sand_px, false, 0.05)
	assert(w.designer.placed_nodes.size() == before_placed + 1, "Direct place must commit immediately on click")
	assert(w.designer.selected == w.designer.placed_nodes.back(), "Direct place must select newly placed item")
	assert(w.designer.gizmo.visible, "Direct place must attach 3D gizmo to newly placed item")
	await snap("dock_scenery")

	# Switch to Tank tab (zero dropdowns)
	w.studio_dock.select_tab("tank")
	await snap("dock_tank")

	# Close dock and open upgraded Showroom
	w._close_studio()
	w._open_showroom()
	assert(is_instance_valid(w.showroom))
	await snap("showroom")
	w.showroom.close()

	print("UI_STUDIO_OK")
	quit()
