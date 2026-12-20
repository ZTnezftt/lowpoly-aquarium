extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var fps := 30
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("fps="): fps = maxi(20,arg.trim_prefix("fps=").to_int())
	var dt := 1.0 / fps
	var clown_tracks := {}
	var wall := 0
	var total := 0
	var jumps := 0
	var history := PackedVector3Array()
	var repeat_distance := 0.0
	var period := roundi(TAU/0.34*fps)
	var stopped := false
	var crawling := false
	var previous := {}
	var last_display := {}
	for frame in range(90*fps):
		w._process(dt)
		for f in w.fishes:
			assert(f.pos.is_finite() and f.vel.is_finite())
			if f.species == "clownfish":
				var heading: Vector3 = -f.node.basis.z.normalized()
				if not clown_tracks.has(f.node):
					clown_tracks[f.node] = {"heading":heading,"angle":0.0,"distance":0.0,"last":f.pos}
				var track: Dictionary = clown_tracks[f.node]
				var turn := heading.angle_to(track.heading)
				assert(turn < 2.6*dt and absf(heading.y)<0.60)
				track.angle += turn
				track.distance += f.pos.distance_to(track.last)
				track.last = f.pos
				track.heading = heading
			if absf(f.pos.x) >= w.tank_half_x-0.1001 or absf(f.pos.z) >= w.tank_half_z-0.1001:
				wall += 1
			total += 1
		for s in w.shrimp_colony._shrimps:
			if s.state == w.shrimp_colony.ShrimpState.TAIL_FLICK and s.flick_t <= dt*1.01: jumps += 1
		for c in w.exotic_fauna._creatures:
			assert(c.pos.is_finite())
			if c.species == "reef_starfish" and frame > fps:
				stopped = stopped or c.pace == 0.0
				crawling = crawling or c.pace > 0.004
		for crab in w.crab_colony._crabs:
			if crab.state == w.crab_colony.CrabState.WAVE_DISPLAY and not previous.get(crab.root,false):
				if last_display.has(crab.root):
					assert(frame - last_display[crab.root] >= 8 * fps)
				if crab.has("display_yaw"): last_display[crab.root] = frame
				previous[crab.root] = true
			elif crab.state != w.crab_colony.CrabState.WAVE_DISPLAY:
				previous[crab.root] = false
		if frame >= period:
			repeat_distance += w.school_anchor.distance_to(history[frame-period])
		history.append(w.school_anchor)
	assert(clown_tracks.size() == 3)
	for track in clown_tracks.values():
		# Guard against both endless turning and freezing in place.
		assert(track.angle < 90.0 and track.distance > 4.0)
		print("clownfish path=",track.distance," cumulative angle=",track.angle)
	var fraction := float(wall)/total
	var mean := repeat_distance/(history.size()-period)
	print("90s fps=",fps," wall%=",fraction*100," route difference=",mean," jumps=",jumps)
	assert(fraction < 0.01 and mean > 0.1)
	assert(stopped and crawling)
	w._drop_food_pellets()
	var count := w.pellets.size()
	for frame in 8*fps: w._process(dt)
	print("eaten=",count-w.pellets.size())
	assert(w.pellets.size() < count)
	print("NORMAL_AI_OK")
	quit()
