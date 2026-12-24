extends SceneTree

# Pass count=1000, reef or tide after --. Timing excludes
# rendering and the distance checks below. Only behavior is a pass/fail gate.
const Neighbors = preload("res://scripts/ai/fish_neighbors.gd")
const DT := 1.0 / 30.0
const CLOSE_DISTANCE := 0.04

class Tank extends "res://scripts/aquarium_world.gd":
	var fish_us := 0

	func _update_fish(dt: float) -> void:
		var start := Time.get_ticks_usec()
		super._update_fish(dt)
		fish_us = Time.get_ticks_usec() - start

func _initialize() -> void:
	run.call_deferred()


func check_neighbors() -> bool:
	var grid := Neighbors.new()
	grid.begin(4)
	grid.add(0, Vector3.ZERO, Vector3.RIGHT, 1)
	grid.add(1, Vector3.LEFT * 0.02, Vector3.LEFT, 2)
	grid.add(2, Vector3.BACK * 0.3, Vector3.FORWARD, 1)
	grid.add(3, Vector3.RIGHT * 0.8, Vector3.RIGHT, 1)
	# The closer fish of another species repels, but cannot lead the school.
	assert(grid.separation(0, 0.12, 1.0, 0).is_equal_approx(Vector3.RIGHT * 0.1))
	assert(grid.flock(0, 1, 0.6, 0.0, 1.0).is_equal_approx(Vector3.FORWARD))
	assert(grid.flock(1, 2, 0.6, 1.0, 1.0).is_zero_approx())

	# Crossing the direct-to-cell threshold must not link a distant school.
	for count in [Neighbors.DIRECT_LIMIT, Neighbors.DIRECT_LIMIT + 1]:
		grid.begin(count)
		grid.add(0, Vector3.ZERO, Vector3.RIGHT, 1)
		grid.add(1, Vector3.BACK * 0.06, Vector3.FORWARD, 1)
		for j in range(2, count):
			grid.add(j, Vector3.LEFT, Vector3.BACK, 1)
		assert(grid.flock(0, 1, 0.62, 0.0, 1.0).is_equal_approx(Vector3.FORWARD))
		assert(grid.flock(1, 1, 0.62, 0.0, 1.0).is_equal_approx(Vector3.RIGHT))

	# More than 12/14 neighbors on either side. A scan that stops early
	# steers left or right despite a perfectly symmetric arrangement.
	grid.begin(42)
	grid.add(0, Vector3.ZERO, Vector3.BACK, 1)
	for j in 40:
		var side := -1.0 if j < 20 else 1.0
		var offset := Vector3.RIGHT * side * (0.025 + (j % 20) * 0.004)
		grid.add(j + 1, offset, Vector3.FORWARD + Vector3.RIGHT * side, 1)
	grid.add(41, Vector3.RIGHT * 0.01, Vector3.BACK, 2)
	assert(grid.flock(0, 1, 0.62, 2.2, 1.0).is_equal_approx(Vector3.FORWARD))
	assert(grid.separation(0, 0.12, 1.0, 0).is_equal_approx(Vector3.LEFT * 0.11))

	# An overfull spawn cell must still produce a bounded escape force.
	grid.begin(200)
	for j in 200: grid.add(j, Vector3.ZERO, Vector3.RIGHT, 1)
	var force := grid.separation(0, 0.12, 6.5, 1)
	assert(force.is_finite() and force.length() > 0.0 and force.length() <= 3.801)
	grid.begin(1)
	grid.add(0, Vector3.ZERO, Vector3.RIGHT, 1)
	assert(grid.flock(0, 1, 0.62, 1.0, 1.0).is_zero_approx())
	assert(grid.separation(0, 0.12, 1.0, 0).is_zero_approx())
	return true


# Independent of the AI's grids and refresh schedule. Check each pair once
# outside the timed step. A fish with several close neighbors counts once.
func close_count(positions: PackedVector3Array) -> int:
	var close := PackedByteArray()
	close.resize(positions.size())
	for i in positions.size():
		var p := positions[i]
		for j in i:
			if p.distance_squared_to(positions[j]) < CLOSE_DISTANCE * CLOSE_DISTANCE:
				close[i] = 1
				close[j] = 1
	return close.count(1)


func run() -> void:
	if not check_neighbors():
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var count := 500
	for arg in args:
		if arg.begins_with("count="): count = int(arg.trim_prefix("count="))
	assert(count > 0)
	var tide := args.has("tide")
	var reef := args.has("reef")
	var w := Tank.new()
	root.add_child(w)
	assert(not w._is_main_app)
	if reef: w.designer.restore_default_scene()
	if tide: w.designer.start_tidal_tank_scene()
	w.clear_all_livestock()
	w.rng.seed = 761
	var error := w.release_fish("tetra", count)
	assert(error.is_empty() and w.fishes.size() == count)
	w.rng.seed = 761 + 12345
	# Surface ripples consume a variable number of draws from the route RNG.
	if not tide: w.ripple_spawn_t = INF
	var times := PackedInt32Array()
	var alignment := 0.0
	var crowded := 0
	var observations := 0
	var on_shelf := 0
	var steps := 210 if tide else 450
	for frame in 150 + steps:
		if tide:
			if frame == 150: w._toggle_tidal_test()
			w.tidal_tank._process(DT)
		w._process(DT)
		if frame < 150: continue
		times.append(w.fish_us)
		if (frame + 1) % 15 != 0: continue
		var directions := Vector3.ZERO
		var positions := PackedVector3Array()
		for f in w.fishes:
			assert(f.pos.is_finite() and f.vel.is_finite())
			directions += f.vel.normalized()
			positions.append(f.pos)
			if tide and f.pos.x > w.tidal_tank.DROP_X: on_shelf += 1
		alignment += directions.length() / count
		crowded += close_count(positions)
		observations += positions.size()
	times.sort()
	var close_fraction := float(crowded) / observations
	alignment /= steps / 15
	print("fish=", count, " median_ms=", times[steps / 2] / 1000.0,
		" p95_ms=", times[ceili(steps * 0.95) - 1] / 1000.0,
		" alignment=", alignment, " close_fraction=", close_fraction)
	if tide:
		assert(is_zero_approx(w.tidal_tank.tide))
		if count == 1000: assert(on_shelf > 0)
		for f in w.fishes: assert(f.pos.x <= w.tidal_tank.DROP_X)
	elif not reef and count in [500, 1000, 2000]:
		assert(alignment > 0.82 and close_fraction < 0.30)
	print("SCHOOLING_OK")
	quit()
