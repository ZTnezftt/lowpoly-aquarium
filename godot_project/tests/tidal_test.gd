extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func shot(label: String) -> void:
	for i in range(6):
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(
		ProjectSettings.globalize_path("res://../godot_shots/tidal_" + label + ".png")
	)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	var d := w.designer
	d.start_tidal_tank_scene()
	assert(w.tidal_tank.active and w.tidal_tank.visible)
	assert(w.room_root.visible and w.lamp.visible)
	assert(w.tide_btn.visible)
	assert(d.tank_choice.selected == 2)
	await shot("high")

	# 触发落水测试：左右单一连续水面一起平滑下降
	w._toggle_tidal_test()
	assert(w.tidal_tank.target_tide == 0.0)
	for i in range(45):
		w.tidal_tank._process(0.1)
		w._update_fish(0.05)
	assert(is_equal_approx(w.tidal_tank.tide, 0.0))
	assert(is_equal_approx(w.tidal_tank.water_y, w.tidal_tank.WATER_LOW))
	for f in w.fishes:
		var p: Vector3 = f.pos
		if p.x > w.tidal_tank.DROP_X:
			assert(p.y >= w.tidal_tank.SHELF_Y + 0.07)
	await shot("low")

	# 进入造景编辑模式，验证 7 字形玻璃缸体依然清晰可见且仅隐藏水面
	w._toggle_design_mode()
	assert(w.tidal_tank.visible and w.tidal_tank.glass_nodes[0].visible)
	assert(not w.tidal_tank.water_mi.visible)
	await shot("edit")
	w._toggle_design_mode()

	# 再切回涨水测试
	w._toggle_tidal_test()
	assert(w.tidal_tank.target_tide == 1.0)
	print("TIDAL_OK water_low=", w.tidal_tank.water_y)
	quit()
