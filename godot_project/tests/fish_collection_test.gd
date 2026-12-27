extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(world)
	print(world.school_description)
	assert(world.fishes.size() == 62)
	# A cached material may be shared by a school. Verify the active skin
	# of each imported model instead of counting material instances.
	for f in world.fishes:
		if f.node.has_meta("uses_freshwater_mesh"):
			continue
		var patterned := false
		for mi in f.node.find_children("*", "MeshInstance3D", true, false):
			for surface in mi.mesh.get_surface_count():
				var mat: ShaderMaterial = mi.get_active_material(surface)
				if mat.get_shader_parameter("patterned"):
					assert(mat.get_shader_parameter("skin") != null, f.species)
					patterned = true
		assert(patterned == (f.species not in ["guppy","goldfish","betta"]), f.species)
	for frame in range(120):
		await RenderingServer.frame_post_draw
	for entry in world.Collection.ENTRIES:
		var matches := world.fishes.filter(func(f): return f.species == entry[0])
		assert(matches.size()==1)
		var fish: Dictionary = matches[0]
		assert(fish.node.visible and fish.node.position.distance_to(entry[2])>.001)
		assert(world.camera.is_position_in_frustum(fish.node.position))
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../godot_shots/fish_tank.png"))
	print("FISH_COLLECTION_OK")
	quit()
