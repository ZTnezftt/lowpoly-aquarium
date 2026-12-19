extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(world)
	print(world.school_description)
	assert(world.fishes.size()==43)
	var patterned := 0
	for mat in world.fish_mats:
		if mat.get_shader_parameter("patterned") == true:
			patterned += 1
	var expected := 0
	for f in world.fishes:
		if f.species not in ["guppy","goldfish","betta"]: expected += 1
	assert(patterned == expected)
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
