extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func block(w: Node3D, kind: String, pos: Vector3, size: Vector3) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = BoxMesh.new()
	item.mesh.size = size
	item.position = pos
	item.set_meta("model_kind",kind)
	w.add_child(item)
	w.designer.placed_nodes.append(item)
	return item

func check_dense_bins() -> bool:
	var h := preload("res://scripts/hardscape.gd").new()
	# Prime both distance classes from the far edge of a negative cell.
	# The same cache must still see a thin obstacle at the opposite edge.
	var obstacles := []
	for i in 12:
		h._index(AABB(Vector3(0.05 + 0.01 * i, 0.01, 0.01), Vector3(0.005, 0.12, 0.12)))
	for r in [0.08, 0.14]:
		assert(h.push(Vector3(-0.15, 0.08, 0.08), r).is_zero_approx())
		assert(h.push(Vector3(-0.01, 0.08, 0.08), r).is_equal_approx(Vector3.LEFT * (r - 0.06)))
	h.rebuild(obstacles, AABB(Vector3(1, 1, 1), Vector3.ONE * 0.05))
	for i in 12:
		h._index(AABB(Vector3(0.15, 0.01, 0.01), Vector3(0.005, 0.12, 0.12)))
	assert(h.push(Vector3(-0.01, 0.08, 0.08), 0.14).is_zero_approx())
	assert(h.push(Vector3(-0.01, 0.08, 0.08), 0.08).is_zero_approx())
	return true

func run() -> void:
	if not check_dense_bins():
		quit(1)
		return
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var h := w.hardscape
	var wood := block(w,"wood",Vector3(0,0.62,0),Vector3(2.1,0.1,0.12))
	w._refresh_obstacles()
	assert(not h.push(Vector3(0.98,0.62,0),0.06).is_zero_approx())
	assert(h.push(Vector3(0.1,0.22,0),0.12).is_zero_approx())
	assert(w.bottom_target_clear(Vector2.ZERO,0.10))
	wood.rotation.y = PI/2
	w._refresh_obstacles()
	assert(h.push(Vector3(0.98,0.62,0),0.06).is_zero_approx())
	assert(not h.push(Vector3(0,0.62,0.6),0.06).is_zero_approx())
	wood.hide()
	var left := block(w,"stone",Vector3(-0.29,0.42,0),Vector3(0.4,0.72,0.38))
	var right := block(w,"stone",Vector3(0.29,0.42,0),Vector3(0.4,0.72,0.38))
	w._refresh_obstacles()
	assert(w.bottom_target_clear(Vector2.ZERO,0.055))
	assert(not w.bottom_target_clear(Vector2.ZERO,0.105))
	var small := Vector3(0,0.4,-0.5)
	var large := small
	for i in 100:
		small = h.slide(1.0/30.0,small,Vector3.BACK*0.01,0.055)
		large = h.slide(1.0/30.0,large,Vector3.BACK*0.01,0.105)
	print("gap small=",small," large=",large)
	assert(small.z > 0.45 and large.z < -0.18)
	left.position.x = -1.1
	w._refresh_obstacles()
	assert(w.bottom_target_clear(Vector2(-0.29,0),0.08))
	assert(not w.bottom_target_clear(Vector2(-1.1,0),0.08))
	left.hide()
	right.hide()
	w.designer.restore_default_scene()
	var start := Time.get_ticks_usec()
	w._refresh_obstacles()
	print("build ms=", (Time.get_ticks_usec()-start)/1000.0," bins=",h.bins.size())
	start = Time.get_ticks_usec()
	var contacts := 0
	var max_depth := 0.0
	var others := {}
	var animals := {"crab":w.crab_colony._crabs,"shrimp":w.shrimp_colony._shrimps,"snail":w.bottom_critters._snails,"pleco":w.bottom_critters._plecos,"exotic":w.exotic_fauna._creatures}
	for i in 1800:
		w._process(1.0/30.0)
		if i < 240: continue
		for kind in animals:
			for critter in animals[kind]:
				if h.push(critter.pos,0.035).length()>0.001:
					others[kind] = others.get(kind,0)+1
					if others[kind] == 1: print(kind,critter.pos)
		for f in w.fishes:
			var depth := h.push(f.pos,0.04).length()
			if depth > 0.001: contacts += 1
			if depth > 0.001 and i%100==0: print(f.species," ",f.pos," ",h.push(f.pos,0.04)," vel ",f.vel)
			max_depth = maxf(max_depth,depth)
	print("other contacts ",others)
	print("60s preset contacts=",contacts," depth=",max_depth," ms/frame=",(Time.get_ticks_usec()-start)/1800000.0)
	assert(contacts==0 and others.is_empty())
	print("HARDSCAPE_OK")
	quit()
