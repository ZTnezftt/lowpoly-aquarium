extends SceneTree

func _initialize() -> void:
	check.call_deferred()

func check() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	w._open_showroom()
	var panel = w.showroom
	var marine_count := preload("res://scripts/marine_fish_pack.gd").ENTRIES.size()
	assert(panel.ids.size() == 50 + marine_count, str(panel.ids.size()))
	var original: bool = w.styles.detailed
	var materials := w.caustics_mats.size()
	var fish_count := 0
	var releasable_count := 0
	for id in panel.ids:
		panel._select(id)
		assert(panel.model.get_child_count() == 1)
		panel.heading = 0.77
		panel.zoom = 1.7
		var counts := []
		for detail in [false,true]:
			panel._set_detail(detail)
			assert(w.styles.detailed == original)
			assert(panel.heading == 0.77 and panel.zoom == 1.7)
			for source in panel.colonies.values(): assert(not source.is_visible_in_tree())
			var vertices := 0
			for mesh in panel.model.find_children("*","MeshInstance3D",true,false):
				assert(mesh.is_visible_in_tree())
				if panel.categories[id] == "虾蟹螺": check_closed(mesh.mesh, id + "/" + str(mesh.get_path()))
				for i in mesh.mesh.get_surface_count():
					vertices += mesh.mesh.surface_get_array_len(i)
			counts.append(vertices)
			if panel.still.visible:
				panel.still.button_pressed = true
				panel._process(0.1)
				var frozen: float = panel.critter_clock
				panel._process(1.0)
				assert(panel.critter_clock == frozen)
				panel.still.button_pressed = false
				panel._process(0.1)
				assert(panel.critter_clock > frozen)
		assert(counts[0] > 0 and counts[1] > counts[0],id)
		if not panel._releasable():
			continue
		releasable_count += 1
		if panel.categories[id] == "鱼类":
			fish_count += 1
		var previous := w.stock_count(id)
		var error := w.release_fish(id, 1)
		assert(error.is_empty(), error)
		assert(w.stock_count(id) == previous + 1)
	assert(fish_count == 23 and releasable_count == 36 + marine_count and materials == w.caustics_mats.size())
	panel.category_group = "虾蟹螺"
	panel._filter("虾")
	assert(panel.counter.text == "3 种")
	panel._cycle(1)
	assert(panel.selected.ends_with("_shrimp"))
	panel.close()
	assert(not paused and not root.disable_3d)
	assert(w.fishes.size() == 83 + marine_count)
	for detailed in [false, true]:
		w.styles.set_style(detailed)
		for snail in w.bottom_critters._snails:
			# The lowest vertex is anchored inside the foot, even during rocking.
			var verts: PackedVector3Array = snail.shell_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			assert(verts.has(Vector3.ZERO))
			assert(snail.body_mi.get_aabb().has_point(snail.shell_mi.position))
	var colony = w.shrimp_colony
	var s: Dictionary = colony._shrimps[0]
	for tidal in [false, true]:
		if tidal:
			w.designer.start_tidal_tank_scene()
			assert(not w.release_fish("ray",1).is_empty())
		for fps in [20,30,60,120]:
			var dt: float = 1.0/fps
			for kick in 24:
				var x := -0.12 if tidal else -0.58
				s.pos = Vector3(x, w.habitat.sand_y(x,0.14)+colony.SAND_CLEARANCE,0.14)
				s.yaw = -PI/2
				s.state = colony.ShrimpState.GRAZE
				s.spontaneous_flick_t = 0.0
				s.flick_cd = 0.0
				for frame in 3*fps:
					var previous: Vector3 = s.pos
					colony.step(w,dt)
					assert(previous.distance_to(s.pos) <= dt*0.85)
					if frame == 0: assert(s.state == colony.ShrimpState.TAIL_FLICK)
					if s.state != colony.ShrimpState.TAIL_FLICK: break
				assert(s.state == colony.ShrimpState.GRAZE)
	print("SHOWROOM_OK entries=%d styles=2 jumps=192" % (50 + marine_count))
	quit()

# Every directed edge of a closed surface has exactly one reverse edge.
func check_closed(mesh: Mesh, id: String) -> void:
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var edges := {}
		var volume := 0.0
		for i in range(0, indices.size(), 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i+1]]
			var c := vertices[indices[i+2]]
			var normal := (c-a).cross(b-a)
			assert(normal.length_squared() > 0, id)
			volume += a.dot(normal)
			for j in 3:
				var pair := Vector2i(indices[i+j], indices[i+(j+1)%3])
				assert(not edges.has(pair), id)
				edges[pair] = true
		assert(volume > 0, id)
		for edge: Vector2i in edges:
			assert(edges.has(Vector2i(edge.y, edge.x)), id)
