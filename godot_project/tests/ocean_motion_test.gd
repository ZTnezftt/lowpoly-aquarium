extends SceneTree

const Terrain = preload("res://scripts/ocean/ocean_terrain.gd")
const DT := 1.0 / 30.0

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	w.rng.seed = 76
	w.designer.start_blank_empty_scene()
	w._open_ocean()
	var ocean = w.ocean
	var school: Array[Dictionary] = []
	var bottom_species := {}
	var seen := {}
	var previous := PackedVector3Array()
	assert(not ocean.terrain.swim_obstacles.is_empty())
	for c in ocean._creatures:
		previous.append(c.pos)
		if c.id == "blue_green_chromis": school.append(c)
		if c.marine:
			seen[c.id] = true
			var traits: Array = w.Species.get_profile(c.id).traits
			if "bottom_forage" in traits or c.id in ["seahorse", "leafy_seadragon", "pipefish"]:
				bottom_species[c.id] = true
		for box: AABB in ocean.terrain.swim_obstacles:
			assert(not box.has_point(c.pos), "Spawn inside obstacle: " + c.id)
	assert(seen.size() >= 32 and school.size() >= 3 and bottom_species.has("nautilus"))

	var pairs := 0
	var alignment := 0.0
	var spacing := 0.0
	var peak := 0.0
	for frame in 1200:
		ocean._step_creatures(DT)
		for i in ocean._creatures.size():
			var c: Dictionary = ocean._creatures[i]
			assert(c.pos.is_finite() and c.vel.is_finite(), c.id)
			assert(previous[i].distance_to(c.pos) <= 1.7 * c.speed * DT + 0.001, c.id)
			previous[i] = c.pos
			if frame % 6 != 0: continue
			assert(Terrain.zone_of_z(c.pos.z) == c.biome, c.id)
			for box: AABB in ocean.terrain.swim_obstacles:
				assert(not box.has_point(c.pos), "Inside obstacle: " + c.id)
			if bottom_species.has(c.id):
				peak = maxf(peak, c.pos.y - Terrain.bed_y(c.pos.x, c.pos.z))
			if not c.marine: continue
			var bounds: AABB = c.node.transform * c.swim_bounds
			assert(bounds.end.y <= 0, c.id)
			for x in [bounds.position.x, bounds.end.x]:
				for z in [bounds.position.z, bounds.end.z]:
					assert(bounds.position.y >= Terrain.bed_y(x, z), c.id)
		if frame % 6 != 0: continue
		for j in school.size():
			for k in j:
				alignment += school[j].vel.normalized().dot(school[k].vel.normalized())
				spacing += school[j].pos.distance_to(school[k].pos)
				pairs += 1
	alignment /= pairs
	spacing /= pairs
	assert(peak < 2.4)
	assert(alignment > 0.7 and spacing > 0.15 and spacing < 2.0)

	# Capture the first member, then advance past the next school decision.
	var caught: Dictionary = school.pop_front()
	ocean.interact_with_creature(caught)
	assert(not ocean._creatures.has(caught))
	for _frame in 300:
		ocean._step_creatures(DT)
		for c in school:
			assert(c.target == school[0].target and c.pos.is_finite())
	ocean._finish_and_bring_home()
	print("OCEAN_MOTION_OK species=%d alignment=%.3f spacing=%.3f max_height=%.3f" % [
		seen.size(), alignment, spacing, peak])
	quit()
