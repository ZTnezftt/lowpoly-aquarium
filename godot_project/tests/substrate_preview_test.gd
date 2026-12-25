extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func snap(name: String) -> void:
	for _i in range(2):
		await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/substrate_" + name + ".png")
	assert(root.get_texture().get_image().save_png(path) == OK)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	await process_frame
	w.designer.restore_default_scene()
	w.populate_default_livestock()

	# 1. ADA Aquasoil + place 6 adjacent Dwarf Baby Tears patches (including right up against glass walls!)
	w.designer.set_substrate_type(1)
	w.designer.plant_idx = 7  # 矮珍珠草坪 MonteCarlo
	w.designer.plant_scale = 1.25
	var hx: float = w.designer.sand.sand_w * 0.5
	var hz: float = w.designer.sand.sand_d * 0.5
	for pt in [
		Vector3(-0.55, 0.15, 0.52),
		Vector3(-0.22, 0.15, 0.56),
		Vector3(0.10, 0.15, 0.54),
		Vector3(0.42, 0.15, 0.58),
		Vector3(0.74, 0.15, hz - 0.01),   # Right against front glass!
		Vector3(hx - 0.01, 0.15, hz - 0.01), # Right into front-right corner!
	]:
		w.designer._spawn_plant_asset(pt)

	# Assert auto-merge (first 5 form 1 seamless lawn, or all 6 if within merge range)
	assert(w.designer.placed_nodes.size() <= 2, "Adjacent carpet patches must auto-merge, got %d nodes" % w.designer.placed_nodes.size())
	var total_patches := 0
	for n in w.designer.placed_nodes:
		if n.has_meta("carpet_patches"):
			total_patches += (n.get_meta("carpet_patches") as Array).size()
			var mi := n.get_node("CarpetMesh") as MeshInstance3D
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				assert(absf(v.x) <= hx + 0.001, "Carpet vertex poked outside X wall: %.4f > %.4f" % [absf(v.x), hx])
				assert(absf(v.z) <= hz + 0.001, "Carpet vertex poked outside Z wall: %.4f > %.4f" % [absf(v.z), hz])
	assert(total_patches == 6, "Expected 6 merged patches, got %d" % total_patches)
	# Verify bottom creatures walk ON TOP of the carpet rather than clipping underneath
	var bare_on: float = w.designer.get_sand_height_at(0.10, 0.54)
	var surf_on: float = w.habitat.sand_y(0.10, 0.54)
	assert(surf_on >= bare_on + 0.025, "Habitat surface must lift over carpet: bare=%.3f surf=%.3f" % [bare_on, surf_on])
	var bare_off: float = w.designer.get_sand_height_at(-1.10, -0.50)
	var surf_off: float = w.habitat.sand_y(-1.10, -0.50)
	assert(is_equal_approx(surf_off, bare_off), "Habitat surface outside carpet must equal bare sand")
	await snap("carpet")

	# Verify Undo pops only 1 patch from a merged carpet
	w.designer._undo_last()
	var after_undo := 0
	for n in w.designer.placed_nodes:
		if n.has_meta("carpet_patches"):
			after_undo += (n.get_meta("carpet_patches") as Array).size()
	assert(after_undo == 5, "Undo must pop 1 patch from merged carpet, got %d" % after_undo)

	print("SUBSTRATE_MERGE_OK nodes=%d patches=%d" % [w.designer.placed_nodes.size(), after_undo])

	print("SUBSTRATE_OK")
	quit()
