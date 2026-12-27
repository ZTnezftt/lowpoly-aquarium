extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var d = w.designer
	w._update_fish(0.05)
	var clown: Dictionary
	var gramma: Dictionary
	for f in w.fishes:
		if f.species == "clownfish": clown = f
		if f.species == "gramma": gramma = f
	assert(clown.host_id == 0 and gramma.host_id == 0)
	var spans := {}
	for i in 1200:
		w._update_fish(0.05)
		for f in w.fishes:
			if f.species not in ["clownfish","gramma","puffer","bannerfish","cardinal"]: continue
			var span: Vector2 = spans.get(f.node,Vector2(INF,-INF))
			spans[f.node] = Vector2(minf(span.x,f.pos.x),maxf(span.y,f.pos.x))
	for node in spans:
		print(node.name," travel=",spans[node].y-spans[node].x)
		assert(spans[node].y-spans[node].x > 0.95)
	d.plant_idx = d.PLANT_ASSETS.find_custom(func(item): return item.get("coral_kind") == "bubble_anemone")
	assert(d.plant_idx >= 0)
	d._spawn_plant_asset(Vector3(-0.85,0,0.2))
	var plant = d.placed_nodes.back()
	w._update_fish(0.05)
	assert(clown.host_id == plant.get_instance_id())
	assert(clown.target.distance_to(clown.host_position) < 0.65)
	plant.position.x = 0.85
	w._update_fish(0.05)
	assert(clown.host_position.x > 0.8 and clown.target.x > 0.4)
	d._highlight(plant)
	d._delete_object()
	w._update_fish(0.05)
	assert(clown.host_id == 0)
	d.restore_default_scene()
	w._update_fish(0.05)
	assert(gramma.host_id != 0 and clown.host_id == 0)
	var rock = instance_from_id(gramma.host_id)
	var old_id: int = gramma.host_id
	d._highlight(rock)
	d._delete_object()
	w._update_fish(0.05)
	assert(gramma.host_id != old_id)
	for ob in w.obstacles: assert(ob.get("id",0) != old_id)
	d.start_blank_empty_scene()
	w._update_fish(0.05)
	assert(gramma.host_id == 0)
	d.start_tidal_tank_scene()
	w.tidal_tank.water_y = w.tidal_tank.WATER_HIGH
	w._update_fish(0.05)
	assert(clown.host_id != 0)
	clown.pos = Vector3(-0.8,0.42,0)
	w.tidal_tank.water_y = w.tidal_tank.WATER_LOW
	w._update_fish(0.05)
	assert(clown.host_id == 0 and clown.target.x < w.tidal_tank.DROP_X)
	print("HABITAT_OK")
	quit()
