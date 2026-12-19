extends SceneTree
func _initialize() -> void: run.call_deferred()
func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w._toggle_design_mode()
	w.cam_dist=4.1
	w.cam_pitch=-.37
	w._update_camera_transform()
	var d := w.designer
	await process_frame
	print(d._items().size()," items, tool ",d.current_tool)
	assert(d._items().is_empty() and d.current_tool==5 and d.tank_choice.selected==0)
	d.restore_default_scene()
	assert(d._items().size()==49 and d.tank_choice.selected==1)
	var rock: Node3D
	for item in d.preset_items:
		if item.name=="Rock_Soeishi_Left": rock=item
	var initial:=rock.position
	for height in [.13,.09,.17,.04]:
		var p:=w.camera.unproject_position(initial+Vector3.UP*height)
		d.handle_viewport_click(w.camera,p,false,.05)
		if d.selected==rock:
			d.handle_viewport_click(w.camera,p+Vector2(50,10),true,.05)
			break
	assert(d.selected==rock and rock.position.distance_to(initial)>.03)
	d._process(.4)
	assert(d.surface.contacts.size()==1)
	d._edit_object()
	assert(d.generator.draft.rock_form==3)
	d.generator.draft.rock_variation=.6
	d.generator._commit()
	assert(not rock.visible and d.placed_nodes.size()==1)
	for item in d.preset_items:
		d._highlight(item)
		d._move_selected(item.position+Vector3(.1,0,0))
	d.restore_default_scene()
	assert(rock.visible and rock.position==initial and d.placed_nodes.is_empty() and d.surface.contacts.is_empty())
	d.start_blank_empty_scene()
	assert(d._items().is_empty())
	d.restore_default_scene()
	assert(d._items().size()==49)
	print("PRESETS_OK")
	quit()
