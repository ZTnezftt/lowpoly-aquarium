extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func _shot(label: String, frames: int = 8) -> void:
	for _i in range(frames):
		await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://../godot_shots/room_tour_%s.png" % label)
	var err := root.get_texture().get_image().save_png(path)
	if err != OK:
		push_error("Failed to save %s: %d" % [path, err])
		quit(err)

func _check_bounds(w) -> void:
	var saved_target: Vector3 = w.cam_target
	var saved_yaw: float = w.cam_yaw
	var saved_pitch: float = w.cam_pitch
	var saved_dist: float = w.cam_dist
	w.cam_target = Vector3(0.20, 0.52, -0.10)
	w.cam_dist = 12.0
	for yi in range(8):
		w.cam_yaw = yi * PI * 0.25
		for pitch in [-1.15, -0.15, 0.35]:
			w.cam_pitch = pitch
			w._update_camera_transform()
			var p: Vector3 = w.camera.global_position
			var ok := (
				p.x >= -7.45 and p.x <= 7.45 and
				p.y >= -1.35 and p.y <= 4.50 and
				p.z >= -2.48 and p.z <= 7.45
			)
			if not ok:
				push_error("Camera escaped room bounds at yaw=%.2f pitch=%.2f -> %s" % [w.cam_yaw, pitch, str(p)])
				quit(1)
				return
	w.cam_target = saved_target
	w.cam_yaw = saved_yaw
	w.cam_pitch = saved_pitch
	w.cam_dist = saved_dist
	w._update_camera_transform()
	print("ROOM_BOUNDS_OK")

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	w.styles.set_style(true)

	# Verify required resize nodes remain present in both low and fine room models.
	for i in range(2):
		var rm: Node = w.room_models[i]
		assert(rm.find_child("AquariumTop", true, false) != null, "Missing AquariumTop in room_models[%d]" % i)
		assert(rm.find_child("Leveling mat", true, false) != null, "Missing Leveling mat in room_models[%d]" % i)
	print("ROOM_NODES_OK")

	_check_bounds(w)

	# Wait a moment for shaders/lighting to settle.
	await _shot("front_day", 12)
	w._apply_mood(1)
	await _shot("front_golden", 10)
	w._apply_mood(2)
	await _shot("front_night", 10)

	# Switch back to Daylight and hide HUD for clean 360° room inspection.
	w._apply_mood(0)
	w.hud_root.visible = false

	# Looking South across the room from clear center-east (clear of aquarium & floor plant).
	w.cam_target = Vector3(0.15, 0.72, 6.2)
	w.cam_yaw = PI - 0.34
	w.cam_pitch = -0.09
	w.cam_dist = 4.6
	w._update_camera_transform()
	await _shot("south", 10)

	# Looking West (credenza, table lamp, botanical prints, bookcase, SW reading nook).
	w.cam_target = Vector3(-1.4, 0.65, 1.8)
	w.cam_yaw = PI * 0.5 - 0.14
	w.cam_pitch = -0.04
	w.cam_dist = 7.4
	w._update_camera_transform()
	await _shot("west", 10)

	# Looking West in Golden Hour to verify LampGlow shades & warm atmosphere.
	w._apply_mood(1)
	await _shot("west_golden", 10)
	w._apply_mood(0)

	# Looking East (new French window, sky/hills, curtains, plant bench, wall slats, ficus).
	w.cam_target = Vector3(1.4, 0.70, 2.3)
	w.cam_yaw = -PI * 0.5 + 0.12
	w.cam_pitch = -0.03
	w.cam_dist = 7.4
	w._update_camera_transform()
	await _shot("east", 10)

	# Looking up at the ceiling beams, crown moulding, and pendant lamp (unobstructed).
	w.cam_target = Vector3(0.0, 2.45, 4.8)
	w.cam_yaw = PI - 0.42
	w.cam_pitch = 0.24
	w.cam_dist = 5.4
	w._update_camera_transform()
	await _shot("ceiling", 10)

	# Low-poly mode rear-diagonal view confirming low_sunroom.glb is complete (unobstructed).
	w.styles.set_style(false)
	w.cam_target = Vector3(0.15, 0.72, 6.2)
	w.cam_yaw = PI - 0.34
	w.cam_pitch = -0.09
	w.cam_dist = 4.6
	w._update_camera_transform()
	await _shot("low_south", 10)

	print("ROOM_TOUR_OK")
	quit()
