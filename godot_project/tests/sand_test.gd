extends SceneTree

# Run with --headless --script res://tests/sand_test.gd
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(world)
	world._toggle_design_mode()
	var editor := world.designer
	var field := editor.sand
	var surface := editor.surface
	assert(editor.active)
	assert(editor.live_sand_mi.material_override.get_shader_parameter("facet_blend") == 0.0)
	for size in [Vector2i(48, 26), Vector2i(84, 46), Vector2i(120, 66)]:
		editor.start_blank_empty_scene()
		editor.resample_and_remesh(size.x, size.y, 2)
		assert(is_equal_approx(surface.height_at(0, 0), 0.1))
		editor.sand_mode = 0
		var start := Time.get_ticks_usec()
		for i in range(10):
			editor.sculpt_sand_at(Vector3.ZERO, 0.04)
			editor._process(0.016)
		var elapsed := Time.get_ticks_usec() - start
		assert(surface.height_at(0, 0) > 0.29)
		editor._process(0.15)
		assert(surface._size == size * 2)
		var peak := surface.height_at(0, 0)
		editor.sand_mode = 2
		editor.sculpt_sand_at(Vector3.ZERO, 0.08)
		editor._process(0.016)
		assert(surface.height_at(0, 0) < peak)
		editor.sand_mode = 1
		editor.sculpt_sand_at(Vector3.ZERO, 0.05)
		editor.resample_and_remesh(size.x, size.y, 4)
		assert(surface.height_at(0, 0) < peak - 0.02)
		for z in range(field.nz + 1):
			for x in range(field.nx + 1):
				var h := surface.height_at((float(x) / field.nx - 0.5) * field.sand_w, (float(z) / field.nz - 0.5) * field.sand_d)
				assert(absf(h - field.sand_heights[z * (field.nx + 1) + x]) < 0.00001)
		var idx := surface._indices
		var v := surface._vertices
		for i in range(0, idx.size(), 3):
			var a := idx[i]
			var face := (v[idx[i+2]] - v[a]).cross(v[idx[i+1]] - v[a])
			assert(face.dot(surface._normals[a]) > 0)
		print(size, " brush + mesh CPU ms (mean): ", elapsed / 10000.0)
	editor.restore_default_scene()
	editor.apply_requested.emit()
	assert(not editor.active)
	assert(is_equal_approx(editor.live_sand_mi.material_override.get_shader_parameter("water_level"), 1.32))
	print("SAND_TEST_OK")
	quit()
