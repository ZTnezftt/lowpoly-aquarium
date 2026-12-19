extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	w.styles.set_style(true)
	var d := w.designer
	d.open_generator(2)
	var page := d.generator
	page.rotate.button_pressed = false
	for i in range(10): await RenderingServer.frame_post_draw
	var mesh := page.model.mesh
	var path := ProjectSettings.globalize_path("res://../godot_shots/moss_preview.png")
	assert(root.get_texture().get_image().save_png(path)==OK)
	var a := mesh.surface_get_arrays(0)
	page._commit()
	d._place_template(Vector3.ZERO)
	var placed := d.placed_nodes.back() as MeshInstance3D
	assert(placed.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]==a[Mesh.ARRAY_VERTEX])
	w.styles.set_style(false)
	assert(placed.mesh.surface_get_array_len(0)<mesh.surface_get_array_len(0))
	w.styles.set_style(true)
	assert(placed.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]==a[Mesh.ARRAY_VERTEX])
	d.template.wood_moss_enabled = false
	d._place_template(Vector3(.45,0.,0.))
	assert(d.placed_nodes.back().mesh.surface_get_array_len(0)<mesh.surface_get_array_len(0))
	print("MOSS_TEST_OK")
	quit()
