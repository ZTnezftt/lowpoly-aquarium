extends SceneTree

const MarinePack = preload("res://scripts/marine_fish_pack.gd")
const Species = preload("res://scripts/ai/species.gd")

func _initialize() -> void:
	run.call_deferred()

func _node_aabb(node: Node3D) -> AABB:
	var box := AABB()
	var has_b := false
	for ch in node.find_children("*", "MeshInstance3D", true, false):
		var mi := ch as MeshInstance3D
		if mi.mesh != null:
			var b := mi.mesh.get_aabb()
			box = b if not has_b else box.merge(b)
			has_b = true
	return box

func run() -> void:
	assert(MarinePack.ENTRIES.size() >= 30, "Expected 30+ marine species, got %d" % MarinePack.ENTRIES.size())
	var ids := MarinePack.all_ids()
	for sid: String in ids:
		assert(Species.SPECIES_PROFILES.has(sid), "Missing species.json profile for %s" % sid)
		for det: bool in [true, false]:
			var node := MarinePack.build(sid, det)
			var mi := node.get_node_or_null("FishMesh") as MeshInstance3D
			assert(mi != null and mi.mesh != null, "Missing mesh for %s det=%s" % [sid, str(det)])
			assert(mi.mesh.get_surface_count() >= 2, "Expected at least Body+Fin surfaces for %s" % sid)
			var b := _node_aabb(node)
			assert(b.size.length() > 0.2, "Degenerate AABB for %s: %s" % [sid, str(b.size)])
			node.free()

	# Render 4 crisp 2x4 gallery contact sheets (all 32 species!) on Metal GPU
	var vp := root
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0c2a3a")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.90, 0.98)
	env.ambient_light_energy = 0.46
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.88
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-28.0, 38.0, 0.0)
	key.light_energy = 1.12
	vp.add_child(key)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18.0, -145.0, 0.0)
	rim.light_color = Color(0.55, 0.88, 1.0)
	rim.light_energy = 0.44
	vp.add_child(rim)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 3.85
	cam.position = Vector3(0.0, 0.0, 5.0)
	vp.add_child(cam)
	cam.current = true

	var stage := Node3D.new()
	vp.add_child(stage)

	for page in range(4):
		for ch in stage.get_children():
			ch.queue_free()
		for i in range(8):
			var idx := page * 8 + i
			if idx >= MarinePack.ENTRIES.size():
				break
			var entry: Dictionary = MarinePack.ENTRIES[idx]
			var sid: String = String(entry["id"])
			var col_i := i % 4
			var row_i := int(i / 4)
			var node := MarinePack.build(sid, true)
			var box := _node_aabb(node)
			var max_dim := maxf(box.size.x, maxf(box.size.y, box.size.z))
			var sc := 1.15 / maxf(0.05, max_dim)
			node.scale = Vector3.ONE * sc
			# Face side-3/4 toward camera so profile, fins, stripes & eyes all shine
			node.rotation = Vector3(0.08, -PI * 0.40, 0.0)
			if sid in ["manta_ray", "green_sea_turtle"]:
				node.rotation = Vector3(0.72, -0.48, 0.0)
			elif sid in ["dumbo_octopus", "vampire_squid"]:
				node.rotation = Vector3(0.18, -0.35, 0.0)
			var gx := lerpf(-2.4, 2.4, float(col_i) / 3.0)
			var gy := 0.88 if row_i == 0 else -0.88
			node.position = Vector3(gx, gy, 0.0) - (node.basis * box.get_center() * sc)
			stage.add_child(node)
		for _f in range(5):
			await RenderingServer.frame_post_draw
		var out_path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/marine_gallery_%d.png" % page)
		assert(vp.get_texture().get_image().save_png(out_path) == OK)

	print("MARINE_PACK_OK species=%d galleries=4" % MarinePack.ENTRIES.size())
	quit()
