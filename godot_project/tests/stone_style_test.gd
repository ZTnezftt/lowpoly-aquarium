extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	w.styles.set_style(false)
	w._open_generator()
	var page := w.designer.generator
	for form in [-1,0,1,2,3,4]:
		page.draft.rock_form=form
		var mesh := page.draft.generate(1)
		var fine := w.styles.Detail.refine(mesh,"stone")
		assert(mesh.get_aabb().is_equal_approx(fine.get_aabb()))
		assert(fine.get_faces().size()==mesh.get_faces().size()*4)
	page.draft.rock_form=2
	for detail in [false,true]:
		w.styles.set_style(detail)
		page._refresh(true)
		for frame in 6: await RenderingServer.frame_post_draw
		var label := "fine" if detail else "low"
		assert(root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../godot_shots/rock_"+label+".png"))==OK)
	print("STONE_STYLE_OK")
	quit()
