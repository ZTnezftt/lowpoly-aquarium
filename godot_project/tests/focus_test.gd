extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func click(w, point: Vector2, drag := Vector2.ZERO) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	w._unhandled_input(event)
	if not drag.is_zero_approx():
		var motion := InputEventMouseMotion.new()
		motion.position = point + drag
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		w._unhandled_input(motion)
	event.position += drag
	event.pressed = false
	w._unhandled_input(event)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	var f = w.focus
	var cam := w.camera
	var previous := cam.global_transform
	var angle := cam.fov
	var attrs := cam.attributes
	var fish: Node3D = w.fishes[0].node
	var spot := cam.unproject_position(fish.global_position)
	click(w,spot)
	assert(f.active and f.target == fish)
	for i in 90:
		w._update_fish(1.0/60)
		f.step(w,1.0/60)
		assert(f.target == fish)
	assert(cam.fov < angle and cam.attributes.dof_blur_far_enabled)
	assert(w.cam_target.distance_to(fish.global_position) < 0.08)
	var gesture := InputEventMagnifyGesture.new()
	gesture.factor = 1.2
	w._unhandled_input(gesture)
	var old := cam.fov
	f.step(w,0.1)
	assert(cam.fov < old)
	click(w,spot,Vector2(22,13))
	assert(f.active)
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	w._input(esc)
	assert(not f.active and cam.global_transform.is_equal_approx(previous))
	assert(cam.attributes == attrs and is_equal_approx(cam.fov,angle))
	var jelly = w.exotic_fauna._creatures[0]
	var mat = jelly.bell_mi.material_override
	click(w,cam.unproject_position(jelly.root.global_position))
	assert(f.target == jelly.root and jelly.bell_mi.material_override != mat)
	f.step(w,1.0)
	# A moving fish may cross any one corner. Try the other edges as needed.
	for uv in [Vector2(0.01,0.01),Vector2(0.99,0.99),Vector2(0.01,0.99),Vector2(0.99,0.01)]:
		click(w,cam.get_viewport().get_visible_rect().size * uv)
		if not f.active: break
		if f.target != jelly.root: assert(jelly.bell_mi.material_override == mat)
	assert(not f.active and jelly.bell_mi.material_override == mat)
	click(w,spot,Vector2(40,0))
	assert(not f.active)
	click(w,cam.unproject_position(jelly.root.global_position))
	assert(f.active)
	w._open_showroom()
	assert(not f.active and cam.attributes == attrs)
	w.showroom.close()
	print("FOCUS_OK tracking, drag, zoom, Esc, blank, transparent materials, showroom")
	quit()
