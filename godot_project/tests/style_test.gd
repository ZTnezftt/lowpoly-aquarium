extends SceneTree
func _initialize() -> void:
	run.call_deferred()

func triangles(node: Node) -> int:
	var count := 0
	if node is MeshInstance3D and node.mesh != null:
		for s in range(node.mesh.get_surface_count()):
			count += maxi(node.mesh.surface_get_array_index_len(s),node.mesh.surface_get_array_len(s))/3
	for child in node.get_children():
		count += triangles(child)
	return count

func shot(label: String) -> void:
	for i in range(5): await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://../godot_shots/style_"+label+".png")
	assert(root.get_texture().get_image().save_png(path)==OK)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	w.styles.set_style(true)
	var d := w.designer
	assert(w.fishes.size()==43)
	assert(w.styles.buttons.size()==3)
	print("variants ",w.styles.variants.size())
	var items: Array = w.default_scape_list.duplicate()
	for f in w.fishes: items.append(f.node)
	items.append(d.burrow.ray)
	items.append(d.live_sand_mi)
	var before := items.map(triangles)
	await shot("fine")
	w.styles.buttons[0].pressed.emit()
	assert(not w.styles.detailed and w.room_models[0].visible)
	for i in range(items.size()):
		if triangles(items[i])>=before[i]: print("FAILED ",i," ",items[i]," ",before[i]," ",triangles(items[i]))
		assert(triangles(items[i])<before[i])
	await shot("low")
	w._toggle_design_mode()
	d.start_blank_empty_scene()
	d._select_tool(1)
	d._place_template(Vector3(-.55,0,0))
	d._select_tool(2)
	d._place_template(Vector3(.65,0,0))
	for i in range(d.PLANT_ASSETS.size()):
		d.plant_idx = i
		d._spawn_plant_asset(Vector3(-1.2+i*.34,0,-.48))
	var base := d.placed_nodes.map(triangles)
	var heights := d.sand.sand_heights.duplicate()
	var contact = d.surface.contacts[0]
	d.burrow.start(Vector2(0,.50))
	d.burrow._process(2.3)
	w.styles.buttons[1].pressed.emit()
	assert(d.burrow.phase == d.burrow.Phase.DIG)
	assert(d.surface.contacts[0] == contact and d.sand.sand_heights == heights)
	for i in range(base.size()): assert(triangles(d.placed_nodes[i])>base[i])
	await shot("editor")
	d.open_generator(1)
	var fine := triangles(d.generator.model)
	var key := InputEventKey.new()
	key.keycode = KEY_V
	key.pressed = true
	root.push_input(key)
	assert(triangles(d.generator.model)<fine)
	await shot("rock_low")
	w.styles.buttons[2].pressed.emit()
	assert(triangles(d.generator.model)==fine)
	await shot("rock_fine")
	print("STYLE_TEST_OK")
	quit()
