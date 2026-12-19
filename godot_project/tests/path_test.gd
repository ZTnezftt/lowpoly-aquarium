extends SceneTree
func _initialize() -> void:
	run.call_deferred()

func capture(label: String) -> void:
	for i in range(4): await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../godot_shots/"+label+".png"))

func click(pos: Vector2) -> void:
	for state in [true,false]:
		var e := InputEventMouseButton.new()
		e.position=pos
		e.button_index=MOUSE_BUTTON_LEFT
		e.pressed=state
		root.push_input(e)
		await process_frame

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	w.styles.set_style(true)
	var d := w.designer
	d.open_generator(2)
	var g := d.generator
	await capture("wood_path")
	for i in [1,3]:
		await click(g.stage.global_position+g._screen(g.draft.fork_path(i)[2]))
		assert(g.fork_drag)
		g.cap_button.pressed.emit()
		g.cap_sliders[0].value=.22 if i==3 else .32
		g.cap_sliders[2].value=-14 if i==1 else 10
	await click(g.stage.global_position+g._screen(g.draft.wood_points[-1]))
	g.cap_button.pressed.emit()
	g.cap_sliders[0].value=.365
	g.cap_sliders[2].value=16.
	g.cap_sliders[3].value=24.
	assert(g.draft.wood_caps.size()==3)
	g._frame_all()
	await capture("moss_caps")
	var original := g.draft.wood_points.duplicate()
	g.draft.wood_points[4]=Vector3(4.7,.65,.4)
	g._refresh()
	g._frame_all()
	for i in range(8):
		var corner := g._screen(g.model.get_aabb().get_endpoint(i))
		assert(Rect2(Vector2.ZERO,g.stage.size).has_point(corner))
	g.draft.wood_points=original
	g._refresh()
	g._frame_all()
	var view_start := g.orbit.position
	var mouse := InputEventMouseButton.new()
	mouse.button_index=MOUSE_BUTTON_MIDDLE
	mouse.pressed=true
	g._orbit_input(mouse)
	var motion := InputEventMouseMotion.new()
	motion.relative=Vector2(350,-60)
	g._orbit_input(motion)
	assert(view_start.distance_to(g.orbit.position)>.1)
	mouse.pressed=false
	g._orbit_input(mouse)
	mouse.button_index=MOUSE_BUTTON_WHEEL_DOWN
	mouse.pressed=true
	for i in range(11): g._orbit_input(mouse)
	assert(g.zoom<.4)
	g._frame_all()
	assert(view_start.is_equal_approx(g.orbit.position))
	var cap_mesh := g.model.mesh
	g._commit()
	d._place_template(Vector3.ZERO)
	assert(d.placed_nodes.back().mesh.get_aabb()==cap_mesh.get_aabb())
	d._undo_last()
	d.open_generator(2)
	assert(g.draft.wood_caps.size()==3)
	g._restart()
	for pos in [Vector3(.23,.19,0),Vector3(.54,.37,0),Vector3(.88,.31,0),Vector3(1.13,.5,0)]:
		await click(g.stage.global_position+g._screen(pos))
	assert(g.draft.wood_points.size()==5)
	await click(g.stage.global_position+g._screen(g.draft.wood_points[2]))
	assert(g.point_index==2)
	g._toggle_moss()
	g._fork()
	assert(g.draft.wood_forks.has(2))
	await click(g.stage.global_position+g._screen(Vector3(.39,.29,0)))
	assert(g.draft.wood_points.size()==6 and g.draft.wood_marks.has(3))
	assert(g.draft.wood_forks.has(3))
	g._delete_point()
	assert(g.draft.wood_marks.has(2))
	assert(g.draft.wood_forks.has(2))
	g._commit()
	d._place_template(Vector3.ZERO)
	assert(d.placed_nodes.size()==1)
	d.open_generator(2)
	g._restart()
	g.cancel()
	assert(d.template.wood_points.size()==5)
	print("PATH_TEST_OK")
	quit()
