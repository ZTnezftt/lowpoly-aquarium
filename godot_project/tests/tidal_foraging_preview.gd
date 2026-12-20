extends SceneTree

# Interactive 3D viewer & screenshot verification scene for autonomous tidal foraging.
# Double-click launch_tidal_foraging.command to launch and operate interactively.
# Pass `-- --shots` to auto-capture inspection screenshots to godot_shots/foraging_*.png and quit.

const Habitat = preload("res://scripts/ai/habitat.gd")
const ForageBrain = preload("res://scripts/ai/forage_brain.gd")

var _world: Node3D
var _capture_shots := false
var _shot_dir := ""
var _ebb_triggered := false
var _food_id := -1
var _barrier: MeshInstance3D
var _barrier_on := false
var _status_lbl: Label
var _barrier_btn: Button
var _food_rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_capture_shots = "--shots" in OS.get_cmdline_user_args()
	_shot_dir = ProjectSettings.globalize_path("res://").path_join("../godot_shots").simplify_path()
	_food_rng.seed = 20261221
	_setup_scene.call_deferred()


func _setup_scene() -> void:
	_world = preload("res://scripts/aquarium_world.gd").new()
	root.add_child(_world)
	await process_frame

	_world.designer.start_tidal_tank_scene()
	_world.tidal_tank.reset_tide()
	_world._refresh_obstacles()
	_world.shrimp_colony.step(_world, 1.0 / 30.0)
	_world.crab_colony.step(_world, 1.0 / 30.0)
	_world.bottom_critters.step(_world, 1.0 / 30.0)

	# Frame the drop-off cliff + shallow terrace cleanly for visual inspection.
	_world.cam_target = Vector3(0.06, 0.54, 0.0)
	_world.cam_yaw = -0.22
	_world.cam_pitch = -0.20
	_world.cam_dist = 2.45
	_world._update_camera_transform()

	_reset_demo(true)
	print("TIDAL_FORAGING_PREVIEW ready food_id=", _food_id, " shots=", _capture_shots)

	if _capture_shots:
		DirAccess.make_dir_recursive_absolute(_shot_dir)
		_run_shot_sequence()
	else:
		_build_control_panel()
		process_frame.connect(_update_status_hud)


func _reset_demo(with_initial_food := true) -> void:
	_set_barrier(false)
	_world.clear_food()
	_world.tidal_tank.reset_tide()

	for i in _world.shrimp_colony._shrimps.size():
		var s: Dictionary = _world.shrimp_colony._shrimps[i]
		var xz := Vector2(-0.42 - float(i % 3) * 0.14, -0.18 + float(i / 3) * 0.16)
		s["pos"] = Vector3(xz.x, _world.habitat.sand_y(xz.x, xz.y) + _world.shrimp_colony.SAND_CLEARANCE, xz.y)
		s["vel"] = Vector3.ZERO
		s["yaw"] = PI * 0.5
		s["turn_rate"] = 0.0
		s["state"] = _world.shrimp_colony.ShrimpState.GRAZE
		s["state_t"] = 1.0
		s["spontaneous_flick_t"] = 999.0
		s["transit"] = {}
		ForageBrain.clear_goal(s["forage"], "preview_init")
		s["forage"]["scan_cd"] = 0.05 * float(i % 3)
		s["forage"]["eaten_count"] = 0
		s["forage"]["crossed_shelf"] = false
		_world.shrimp_colony._apply_shrimp_transform(s, 0.0)

	var crab_idx := 0
	for c in _world.crab_colony._crabs:
		var xz: Vector2
		if String(c["species"]) in ["pom_pom_crab", "vampire_crab"]:
			xz = Vector2(-0.46 - float(crab_idx) * 0.12, -0.10 + float(crab_idx) * 0.14)
			crab_idx += 1
		else:
			xz = Vector2(1.28, -0.35 + float(crab_idx) * 0.25)
		c["pos"] = Vector3(xz.x, _world.habitat.sand_y(xz.x, xz.y), xz.y)
		c["tidal_zone"] = "deep" if xz.x < Habitat.DROP_X else "shallow"
		c["vel_xz"] = Vector2.ZERO
		c["yaw"] = 0.0
		c["turn_rate"] = 0.0
		c["state"] = _world.crab_colony.CrabState.FORAGE_PAUSE
		c["state_t"] = 1.0
		c["display_cd"] = 99.0
		c["climb_aligning"] = false
		c["climb_seg"] = {}
		c["use_climb_basis"] = false
		c["shelf_arc"].active = false
		ForageBrain.clear_goal(c["forage"], "preview_init")
		c["forage"]["scan_cd"] = 0.05
		c["forage"]["eaten_count"] = 0
		c["forage"]["crossed_shelf"] = false
		_world.crab_colony._apply_crab_transform(c, _world, 0.0)

	if with_initial_food:
		_food_id = _world.place_food(Vector2(0.46, 0.02), "algae_wafer", 24 if _capture_shots else 8)


func _place_shallow_food() -> void:
	var x := _food_rng.randf_range(0.32, 0.72)
	var z := _food_rng.randf_range(-0.22, 0.22)
	_food_id = _world.place_food(Vector2(x, z), "algae_wafer", 6)


func _place_deep_food() -> void:
	var x := _food_rng.randf_range(-0.78, -0.36)
	var z := _food_rng.randf_range(-0.24, 0.24)
	_food_id = _world.place_food(Vector2(x, z), "algae_wafer", 6)


func _set_barrier(on: bool) -> void:
	_barrier_on = on
	if on:
		if not is_instance_valid(_barrier):
			_barrier = MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.28, 1.18, 1.72)
			_barrier.mesh = bm
			_barrier.position = Vector3(Habitat.DROP_X, 0.60, 0.0)
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.85, 0.34, 0.24, 0.38)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = 0.5
			_barrier.material_override = mat
			_barrier.set_meta("model_kind", "stone")
			_world.add_child(_barrier)
			_world.designer.placed_nodes.append(_barrier)
		_barrier.show()
	elif is_instance_valid(_barrier):
		_barrier.hide()
	_world._refresh_obstacles()
	if is_instance_valid(_barrier_btn):
		_barrier_btn.text = "移除断崖屏障" if _barrier_on else "封堵断崖测试"


func _build_control_panel() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 76)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.11, 0.15, 0.84)
	sb.border_color = Color(0.38, 0.78, 0.72, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", sb)
	_world.ui_canvas.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "浅滩自主觅食 · 互动测试台"
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.68, 0.96, 0.88))
	vbox.add_child(title)

	_status_lbl = Label.new()
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.88, 0.94, 0.97))
	vbox.add_child(_status_lbl)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	vbox.add_child(row1)
	row1.add_child(_make_btn("浅滩放食", _place_shallow_food))
	row1.add_child(_make_btn("深水放食", _place_deep_food))
	row1.add_child(_make_btn("清空食物", func(): _world.clear_food()))

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	vbox.add_child(row2)
	row2.add_child(_make_btn("涨水 / 落水", func(): _world._toggle_tidal_test()))
	_barrier_btn = _make_btn("封堵断崖测试", func(): _set_barrier(not _barrier_on))
	row2.add_child(_barrier_btn)
	row2.add_child(_make_btn("重置演练", func(): _reset_demo(true)))


func _make_btn(label: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 12)
	b.pressed.connect(action)
	return b


func _update_status_hud() -> void:
	if not is_instance_valid(_status_lbl) or not is_instance_valid(_world):
		return
	var portions := 0
	for id in _world.food_registry.get_all_ids():
		var item: Dictionary = _world.food_registry.get_food(id)
		portions += int(item.get("portions", 0))
	var s_eat := 0
	var s_cross := 0
	for s in _world.shrimp_colony._shrimps:
		s_eat += int(s["forage"]["eaten_count"])
		if int(s["state"]) == _world.shrimp_colony.ShrimpState.SWIM_TRANSIT:
			s_cross += 1
	var c_eat := 0
	var c_climb := 0
	for c in _world.crab_colony._crabs:
		c_eat += int(c["forage"]["eaten_count"])
		if bool(c.get("use_climb_basis", false)):
			c_climb += 1
	var tide_txt: String = _world.tidal_tank.get_tide_status_text()
	_status_lbl.text = "%s | 剩余食物:%d份 | 虾进食:%d(越阶:%d) | 蟹进食:%d(攀壁:%d)" % [
		tide_txt, portions, s_eat, s_cross, c_eat, c_climb
	]


func _snap(label: String) -> void:
	for _i in 3:
		await RenderingServer.frame_post_draw
	var path := _shot_dir + "/foraging_" + label + ".png"
	root.get_texture().get_image().save_png(path)
	print("SAVED ", path)


func _run_shot_sequence() -> void:
	await _snap("01_start")
	var snapped_climb := false
	var snapped_shrimp := false
	var snapped_eat := false
	for frame in 1200:
		await process_frame
		if not snapped_climb:
			for c in _world.crab_colony._crabs:
				if bool(c.get("use_climb_basis", false)) and float(c["pos"].y) > 0.35 and float(c["pos"].y) < 0.72:
					await _snap("02_crab_climb")
					snapped_climb = true
					break
		if not snapped_shrimp:
			for s in _world.shrimp_colony._shrimps:
				if int(s["state"]) == _world.shrimp_colony.ShrimpState.SWIM_TRANSIT and float(s["pos"].y) > 0.55:
					await _snap("02b_shrimp_cross")
					snapped_shrimp = true
					break
		if not snapped_eat and snapped_climb:
			var eaten := 0
			for s in _world.shrimp_colony._shrimps:
				if bool(s["forage"].get("crossed_shelf", false)):
					eaten += int(s["forage"]["eaten_count"])
			for c in _world.crab_colony._crabs:
				if bool(c["forage"].get("crossed_shelf", false)):
					eaten += int(c["forage"]["eaten_count"])
			if eaten >= 2:
				await _snap("03_shallow_eat")
				snapped_eat = true
				_world.tidal_tank.set_target_tide(0.0)
				_ebb_triggered = true
		if _ebb_triggered and _world.tidal_tank.tide < 0.35:
			await _snap("04_ebb_retreat")
			break
	print("FORAGING_PREVIEW_SHOTS_OK climb=", snapped_climb, " shrimp=", snapped_shrimp, " eat=", snapped_eat, " ebb=", _ebb_triggered)
	quit()
