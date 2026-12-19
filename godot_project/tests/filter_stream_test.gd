extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func shot(label: String) -> void:
	for i in range(6):
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(
		ProjectSettings.globalize_path("res://../godot_shots/" + label + ".png")
	)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	var d := w.designer

	# 1. 进入编辑模式，把鱼缸高度拉低到 0.65m（矮溪流缸），宽度拉宽到 3.8m，并切到溪流造浪强流器
	w._toggle_design_mode()
	var sl_w := d.ui_panel.find_child("TankWidth", true, false) as HSlider
	var sl_h := d.ui_panel.find_child("TankHeight", true, false) as HSlider
	assert(sl_h != null and is_equal_approx(sl_h.min_value, 0.65))
	sl_w.value = 3.8
	sl_h.value = 0.65
	d.set_filter_mode(w.FilterSystem.Mode.STREAM_WAVEMAKER)
	assert(is_equal_approx(w.tank_height, 0.65))
	assert(is_equal_approx(w.water_level, 0.52))
	assert(is_equal_approx((w.panes_mesh[0].mesh as QuadMesh).size.y, 0.65))

	# 回到观赏模式，验证溪流造浪强流器可见、强流生效、鱼群全在矮水位内
	w._toggle_design_mode()
	assert(w.filter_sys.stream_pump_root.visible)
	assert(not w.filter_parts[0].visible)
	assert(w.filter_sys.get_flow_strength() >= 2.2)
	for _i in range(24):
		w._process(0.05)
	for f in w.fishes:
		assert(f["pos"].y <= w.water_level)
	await shot("stream_tank_shallow")

	# 2. 切回默认百合管再切到 7 字潮汐缸，验证自动切换为潮汐低位涌浪泵（退潮时不悬空）
	d.set_filter_mode(w.FilterSystem.Mode.LILY_PIPE)
	d.start_tidal_tank_scene()
	assert(w.filter_sys.mode == w.FilterSystem.Mode.TIDAL_PUMP)
	assert(w.filter_sys.tidal_pump_root.visible)
	assert(not w.filter_parts[0].visible)
	w._toggle_tidal_test()
	for _i in range(60):
		w.tidal_tank._process(0.08)
		w._process(0.05)
	assert(w.filter_sys.tidal_pump_root.position.y < w.tidal_tank.water_y)
	await shot("tidal_pump_low")

	print("FILTER_STREAM_OK shallow_h=", w.tank_height, " stream_fs=", w.filter_sys.get_flow_strength())
	quit()
