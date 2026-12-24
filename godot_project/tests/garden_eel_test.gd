extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.hud_root.hide()
	assert(w.release_fish("garden_eel",3).is_empty())
	assert(w.stock_count("garden_eel")==3)
	var pack = w.exotic_fauna
	var c = pack._creatures.back()
	assert(not pack.add_creature("garden_eel",w,c.pos))
	assert(is_equal_approx(c.root.position.y,w.habitat.sand_y(c.pos.x,c.pos.z)))
	for detail in [false,true]:
		pack.set_detailed(detail)
		var preview = pack.build_preview("garden_eel",detail)
		assert(preview.get_node("Body").mesh != null)
		preview.free()
	var anchor: Vector3 = c.pos
	w.designer.brush_radius = 0.34

	w.designer.sculpt_sand_at(anchor+Vector3.LEFT*0.12,0.12)
	w.designer._rebuild_sand_geometry()
	pack.set_edit_mode(true)
	pack.set_edit_mode(false)
	pack.step(w,0.016)
	assert(c.root.visible and c.pos.y > anchor.y)
	assert(is_equal_approx(c.root.position.y,w.habitat.sand_y(anchor.x,anchor.z)))
	w.set_process(false)
	if "--shots" in OS.get_cmdline_user_args():
		w.camera.global_position = c.pos+Vector3(0.21,0.29,0.73)
		w.camera.look_at(c.pos+Vector3.UP*0.15)
		w.camera.near = 0.005
		w.camera.fov = 33
		for i in 12: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/eel.png")
		w._open_showroom()
		w.showroom._select("garden_eel")
		for i in 8: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/eel_show.png")
	else:
		var fish = w.fishes[0].node
		fish.position = c.pos+Vector3.UP*0.18
		fish.show()
		for i in 60: pack.step(w,0.016)
		assert(not c.root.get_node("Body").visible)
		for f in w.fishes: f.node.hide()
		for i in 500: pack.step(w,0.016)
		assert(c.drop < 0.06 and c.root.get_node("Body").visible)
		w.designer.sculpt_sand_at(anchor+Vector3.LEFT*0.12,0.24)
		w.designer._rebuild_sand_geometry()
		pack.step(w,0.016)
		assert(c.root.visible and c.pos.distance_to(anchor) > 0.2)
		assert(w.remove_fish("garden_eel",3).is_empty())
		assert(w.stock_count("garden_eel")==0)
		w.designer.start_tidal_tank_scene()
		assert(w.release_fish("garden_eel",1).is_empty())
		var tidal = pack._creatures.back()
		assert(tidal.pos.x < w.habitat.DROP_X)
		assert(tidal.root.get_node("Rim").material_override == w.tidal_tank.deep_sand_mat)
	print("garden eel PASS")
	quit()
