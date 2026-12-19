extends SceneTree
func _initialize() -> void: run.call_deferred()

func run() -> void:
	var w:=preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var d:=w.designer
	var width:=d.ui_panel.find_child("TankWidth",true,false) as HSlider
	var depth:=d.ui_panel.find_child("TankDepth",true,false) as HSlider
	var count:=w.tank_hide_list.size()
	var filter_start:Vector3=w.filter_parts[0].position
	for size in [Vector2(4.2,2.2),Vector2(5.,3.),Vector2(1.8,1.),Vector2(3.2,1.7)]:
		w._toggle_design_mode()
		width.value=size.x
		depth.value=size.y
		d.apply_requested.emit()
		assert(w.water_grid.size.is_equal_approx(size))
		assert(is_equal_approx(w.panes_mesh[1].position.z,size.y*.5))
		assert(is_equal_approx(w.panes_mesh[0].mesh.size.x,size.x+.056))
		assert(is_equal_approx(w.tank_slab.size.z,size.y-.004))
		assert(w.lamp.scale.is_equal_approx(Vector3(size.x/3.2,1.,size.y/1.7)))
		assert(is_equal_approx(w.lamp_strip.size.x,2.7*size.x/3.2))
		assert(is_equal_approx(w.filter_parts[0].position.x,filter_start.x+1.6-size.x*.5))
		assert(w.tank_hide_list.size()==count)
		assert(w.table_half.x>size.x*.5 and w.table_half.y>size.y*.5)
		assert(w.room_models[0].find_child("Leveling mat",true,false)!=null)
		for i in 4: await RenderingServer.frame_post_draw
		if size.x>4.:
			root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../godot_shots/tank_width_%d.png"%int(size.x*10)))
	print("TANK_RESIZE_OK")
	quit()
