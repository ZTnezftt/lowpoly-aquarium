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

# The two poles of the eye's optical axis both project to UV (0, 0).
# Require skin to cross the inner part of that diameter on each side.
func _check_eye_seating(mesh: Mesh, id: String) -> void:
	var eyes := mesh.surface_get_arrays(2)
	var vertices: PackedVector3Array = eyes[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = eyes[Mesh.ARRAY_TEX_UV]
	var body := mesh.surface_get_arrays(0)
	var skin: PackedVector3Array = body[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = body[Mesh.ARRAY_INDEX]
	for side: float in [-1.0,1.0]:
		var poles: Array[Vector3] = []
		for i in vertices.size():
			if vertices[i].x * side > 0 and uv[i].length_squared() < 0.000001:
				poles.append(vertices[i])
		assert(poles.size() == 2, id)
		var center := (poles[0]+poles[1])*0.5
		var axis := (poles[1]-poles[0]).normalized()*0.8
		# Work in eye radii to keep tiny marine meshes above ray-test epsilon.
		var radius := center.distance_to(poles[0])
		var seated := false
		for i in range(0,indices.size(),3):
			var hit = Geometry3D.segment_intersects_triangle(-axis,axis,
				(skin[indices[i]]-center)/radius,
				(skin[indices[i+1]]-center)/radius,
				(skin[indices[i+2]]-center)/radius)
			if hit != null:
				seated = true
				break
		assert(seated, "Eye detached or buried on %s side %s" % [id,side])


func run() -> void:
	assert(MarinePack.ENTRIES.size() == 32)
	var ids := MarinePack.all_ids()
	var triangles := [0, 0]
	var framing := {}
	for sid: String in ids:
		assert(Species.SPECIES_PROFILES.has(sid), "Missing species.json profile for %s" % sid)
		var boxes: Array[AABB] = []
		var counts: Array[int] = []
		for det: bool in [false, true]:
			var node := MarinePack.build(sid, det)
			var mi := node.get_node_or_null("FishMesh") as MeshInstance3D
			assert(mi != null and mi.mesh != null, "Missing mesh for %s det=%s" % [sid, str(det)])
			assert(mi.mesh.get_surface_count() == 3, "Expected body, fins and eyes for %s" % sid)
			_check_eye_seating(mi.mesh, "%s det=%s" % [sid,det])
			var count := 0
			for i in 3:
				var arrays := mi.mesh.surface_get_arrays(i)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				for point in verts:
					assert(point.is_finite(), sid)
				for j in range(0, indices.size(), 3):
					var v0 := verts[indices[j]]
					var v1 := verts[indices[j+1]]
					var v2 := verts[indices[j+2]]
					assert((v1-v0).cross(v2-v0).length_squared() > 0.0, sid)
				count += indices.size() / 3
			counts.append(count)
			triangles[int(det)] += count
			var b := _node_aabb(node)
			assert(b.size.length() > 0.2, "Degenerate AABB for %s: %s" % [sid, str(b.size)])
			boxes.append(b)
			node.free()
		framing[sid] = boxes[1]
		assert(counts[1] > counts[0], sid)
		var diff := (boxes[0].size - boxes[1].size).abs()
		assert(diff.length() < 0.04, "LOD size drift %s %s" % [sid, diff])
		assert(boxes[0].get_center().distance_to(boxes[1].get_center()) < 0.02, sid)
	print("MARINE_MESH_OK triangles=", triangles)
	if DisplayServer.get_name() == "headless":
		quit()
		return

	# Render 4 crisp 2x4 gallery contact sheets (all 32 species!) on Metal GPU
	var vp := root
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0c2a3a")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.90, 0.98)
	env.ambient_light_energy = 0.46
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.70
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-28.0, 38.0, 0.0)
	key.light_energy = 0.78
	vp.add_child(key)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18.0, -145.0, 0.0)
	rim.light_color = Color(0.55, 0.88, 1.0)
	rim.light_energy = 0.44
	vp.add_child(rim)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 3.05
	cam.position = Vector3(0.0, 0.0, 5.0)
	vp.add_child(cam)
	cam.current = true

	var stage := Node3D.new()
	vp.add_child(stage)

	var out_dir := ProjectSettings.globalize_path("res://").path_join("../godot_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var sheets: Array[Image] = []
	for page in range(4):
		for detail in [false, true]:
			for ch in stage.get_children():
				ch.free()
			for i in range(8):
				var entry: Dictionary = MarinePack.ENTRIES[page * 8 + i]
				var sid: String = entry.id
				var node := MarinePack.build(sid, detail)
				var box: AABB = framing[sid]
				var sc := 1.05 / box.size[box.size.max_axis_index()]
				var pose: Array = preload("res://scripts/fish_showroom.gd").POSES.get(sid, [1.78,0.11])
				node.rotation_order = EULER_ORDER_XYZ
				node.rotation = Vector3(pose[1], pose[0], 0)
				node.scale = Vector3.ONE * sc
				var gx := lerpf(-1.82, 1.82, float(i % 4) / 3.0)
				var gy := 0.81 if i < 4 else -0.65
				node.position = Vector3(gx, gy, 0.0) - node.basis * box.get_center()
				node.get_node("FishMesh").set_instance_shader_parameter("pose_time", 0.65)
				stage.add_child(node)
				var label := Label.new()
				label.text = entry.name + ("   ·   精细" if detail else "   ·   低模")
				label.add_theme_font_size_override("font_size", 18)
				label.add_theme_color_override("font_color", Color("92d4d9"))
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				label.size.x = 300
				label.position = cam.unproject_position(Vector3(gx, gy - 0.56, 0)) - Vector2(150,0)
				stage.add_child(label)
			for _f in range(4):
				await RenderingServer.frame_post_draw
			var img := vp.get_texture().get_image()
			var path := "marine_gallery_%d%s.png" % [page, "" if detail else "_low"]
			assert(img.save_png(out_dir.path_join(path)) == OK)
			sheets.append(img)
	# One annotated contact sheet per biome, low above fine for each row.
	for page in 4:
		var source := sheets[page * 2]
		var size := source.get_size()
		var pair := Image.create_empty(size.x, size.y * 2, false, source.get_format())
		for i in 4:
			var region := Rect2i(0, (i / 2) * size.y / 2, size.x, size.y / 2)
			pair.blit_rect(sheets[page * 2 + i % 2], region, Vector2i(0, i * size.y / 2))
		assert(pair.save_png(out_dir.path_join("marine_compare_%d.png" % page)) == OK)
	print("MARINE_PACK_OK species=%d galleries=4" % MarinePack.ENTRIES.size())
	quit()
