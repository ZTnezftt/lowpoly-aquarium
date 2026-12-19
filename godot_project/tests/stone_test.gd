extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func capture(suffix: String) -> void:
	for frame in range(28):
		await RenderingServer.frame_post_draw
	var name := "stone_"+("after" if OS.get_cmdline_user_args().is_empty() else OS.get_cmdline_user_args()[0].get_file())+"_"+suffix+".png"
	var path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/"+name)
	assert(root.get_texture().get_image().save_png(path)==OK)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w._toggle_design_mode()
	var d := w.designer
	d.ui_panel.hide()
	d._select_tool(1)
	w.cam_target = Vector3(0,0.24,0)
	w.cam_yaw = -0.22
	w.cam_pitch = -0.17
	w.cam_dist = 1.85
	w._update_camera_transform()
	w.camera.position = Vector3(0,0,w.cam_dist)
	for slope in [false,true]:
		d.start_blank_empty_scene()
		if slope:
			d.brush_radius = 0.71
			for i in range(12):
				d.sculpt_sand_at(Vector3(-0.2,0,0),0.075)
			d._rebuild_sand_geometry()
		var source := d.sand.sand_heights.duplicate()
		var baseline := d.surface._vertices.duplicate()
		d._place_template(Vector3.ZERO)
		await capture("slope" if slope else "flat")
		var rock := d.placed_nodes[-1] as MeshInstance3D
		assert(rock.position.y >= 0.022 and rock.position.y < d.sand.base_height_at(0,0))
		assert(d.get_sand_height_at(0,0) < rock.position.y+rock.mesh.get_aabb().size.y)
		assert(d.sand.sand_heights == source and d.surface._vertices != baseline)
		var settled := d.surface._vertices.duplicate()
		d._rebuild_sand_geometry()
		assert(d.surface._vertices == settled)
		d._undo_last()
		assert(d.surface._vertices == baseline and d.surface.contacts.is_empty())
	d.start_blank_empty_scene()
	d._place_template(Vector3.ZERO)
	d.adjust_last.button_pressed = true
	d.sink = 0.06
	d._adjust_stone()
	d.surface.contacts[0].progress = 1.0
	d._rebuild_sand_geometry()
	assert(d.placed_nodes[0].position.y > 0.05)
	d.template.rock_yaw = 1.0
	d._place_template(Vector3(0.52,0,0.04))
	d.resample_and_remesh(120,66,2)
	await capture("pair")
	d._undo_last()
	assert(d.surface.contacts.size() == 1)
	d.sculpt_sand_at(Vector3(0,0,0),0.07)
	d._rebuild_sand_geometry()
	var edited := d.sand.sand_heights.duplicate()
	d._clear_placed()
	assert(d.sand.sand_heights == edited and d.surface.contacts.is_empty())
	d.start_blank_empty_scene()
	d.template.rock_yaw = 0.0
	d.sink = 0.30
	d._place_template(Vector3.ZERO)
	d.ui_panel.show()
	w._update_camera_transform()
	await capture("controls")
	w._toggle_design_mode()
	w.hud_root.hide()
	w.cam_target = Vector3(0,0.23,0)
	w.cam_dist = 2.10
	w.cam_pitch = -0.15
	w._update_camera_transform()
	await capture("tank")
	print("STONE_TEST_OK")
	quit()
