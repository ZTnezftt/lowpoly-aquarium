extends SceneTree
func _initialize() -> void: run.call_deferred()
func shot(label: String) -> void:
	for i in range(6): await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../godot_shots/selection_"+label+".png"))
func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w._toggle_design_mode()
	w.cam_dist=4.1
	w.cam_pitch=-.37
	w._update_camera_transform()
	var d := w.designer
	d.start_blank_empty_scene()
	d._select_tool(1)
	d._place_template(Vector3(-.6,0,.1))
	d._select_tool(3)
	d.plant_idx=2
	d._spawn_plant_asset(Vector3(.32,0,.1))
	var g := d.generator
	var lib := g.library
	lib.folder="user://selection_test_%d" % Time.get_ticks_usec()
	await shot("before")
	d._select_tool(5)
	var p := w.camera.unproject_position(Vector3(-.6,.2,.1))
	assert(d.handle_viewport_click(w.camera,p,false,.05))
	assert(d.selected==d.placed_nodes[0])
	await shot("stone")
	d.handle_viewport_click(w.camera,p+Vector2(-40,10),true,.05)
	assert(d.selected.position.x<-.65)
	d._edit_object()
	g.draft.rock_scale=.32
	g.draft.rock_sink=.48
	g._commit()
	assert(d.placed_nodes.size()==2 and d.surface.contacts.size()==1)
	assert(d.surface.contacts[0].depth==.48)
	var plant := d.placed_nodes[1]
	var leaf: MeshInstance3D=plant.find_children("*","MeshInstance3D",true,false)[0]
	var verts := leaf.mesh.get_faces()
	for i in range(0,verts.size(),3):
		var mid := leaf.to_global((verts[i]+verts[i+1]+verts[i+2])/3.)
		if mid.y<.22: continue
		d.handle_viewport_click(w.camera,w.camera.unproject_position(mid),false,.05)
		if d.selected==plant: break
	assert(d.selected==plant)
	d._edit_object()
	var sliders := g.controls.find_children("*","HSlider",true,false)
	sliders[0].value=1.3
	sliders[1].value=72
	await shot("plant")
	g._commit()
	assert(d.selected.scale.is_equal_approx(Vector3.ONE*1.3))
	d._save_object()
	await shot("save")
	lib.store(false)
	var saved: String=lib.current[3]
	lib.edit(saved,true)
	assert(d.current_tool==3 and d.placed_nodes.size()==2)
	d._spawn_plant_asset(Vector3(.75,0,.2))
	assert(is_equal_approx(d.placed_nodes[2].rotation.y,deg_to_rad(72.)))
	d._select_tool(5)
	d._highlight(d.placed_nodes[0])
	d._delete_object()
	assert(d.surface.contacts.is_empty() and d.placed_nodes.size()==2)
	DirAccess.remove_absolute(saved)
	DirAccess.remove_absolute(lib.folder)
	print("SELECTION_OK")
	quit()
