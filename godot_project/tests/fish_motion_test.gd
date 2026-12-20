extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.designer.restore_default_scene()
	var fps := 30
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("fps="): fps = maxi(20,arg.trim_prefix("fps=").to_int())
	var dt := 1.0 / fps
	assert(w.fishes.size() == 62)
	for scene in ["reef","tide","blank"]:
		if scene == "tide": w.designer.start_tidal_tank_scene()
		if scene == "blank": w.designer.start_blank_empty_scene()
		var peak_turn := 0.0
		var peak_speed := 0.0
		var path := 0.0
		# Match the preview's eight seconds of warm-up before recording.
		var warmup := 8 * fps if scene == "reef" else 0
		for i in range(warmup + 8 * fps):
			if scene == "tide":
				if i == 2 * fps: w._toggle_tidal_test()
				w.tidal_tank._process(dt)
			if scene == "blank" and i == 4 * fps: w._drop_food_pellets()
			var rotations: Array[Quaternion] = []
			var positions := PackedVector3Array()
			for f in w.fishes:
				rotations.append(f.node.basis.get_rotation_quaternion())
				positions.append(f.pos)
			w._process(dt)
			# Switching tanks may relocate fish. Ignore only the initial placement.
			if i < maxi(1,warmup): continue
			for j in w.fishes.size():
				var f: Dictionary = w.fishes[j]
				var rotation: Quaternion = f.node.basis.get_rotation_quaternion()
				var distance := positions[j].distance_to(f.pos)
				peak_turn = maxf(peak_turn,rotation.angle_to(rotations[j])/dt)
				peak_speed = maxf(peak_speed,distance/dt)
				path += distance
		print(scene," fps=",fps," max degrees/frame=",rad_to_deg(peak_turn*dt)," max speed=",peak_speed," path=",path)
		assert(peak_turn < 6.0 and peak_speed < 1.5 and path > 60.0)
	print("FISH_MOTION_OK")
	quit()
