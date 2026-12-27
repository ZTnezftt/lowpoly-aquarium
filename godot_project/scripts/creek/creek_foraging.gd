extends Control
class_name CreekForaging

# =============================================================================
# 山间小溪 · 野采 (Mountain Creek Wild-Foraging)
# - Isolated SubViewport (own_world_3d) pausing home tank with zero leak
# - Playable 1.52 m articulated character (CreekForager) wading the creek with
#   straw sun hat, 3D catch bucket, and physically gripped bamboo hand net
# - Unified metric scale: every wild creature AABB-normalized (0.08-0.27 m)
# - Camera-relative WASD wading, click-to-scoop with auto-approach reach,
#   schooling & startle AI, dragonflies, drifting leaves, live catch bucket
# =============================================================================

signal finished(catches: Dictionary)

const ThemeUI = preload("res://scripts/ui/ui_theme.gd")
const CreekTerrain = preload("res://scripts/creek/creek_terrain.gd")
const CreekForager = preload("res://scripts/creek/creek_forager.gd")
const HandNet = preload("res://scripts/creek/hand_net.gd")
const FishingRod = preload("res://scripts/creek/fishing_rod.gd")

enum ToolMode { NET, ROD }
const Showroom = preload("res://scripts/fish_showroom.gd")
const Pack = preload("res://scripts/freshwater_fish_pack.gd")
const Collection = preload("res://scripts/fish_collection.gd")

const MIN_REACH := 0.65
const MAX_REACH := 2.35

const ZONE_CONFIG := [
	{
		"z_min": 3.0, "z_max": 10.2,
		"fish": ["danio", "danio", "danio", "danio", "guppy", "guppy", "guppy", "guppy", "danio", "guppy"],
		"critters": ["cherry_shrimp", "cherry_shrimp", "cherry_shrimp", "nerite_snail", "fiddler_crab"],
	},
	{
		"z_min": -7.8, "z_max": 1.8,
		"fish": ["tetra", "tetra", "tetra", "tetra", "rummynose", "rummynose", "rummynose", "corydoras", "corydoras", "threadfin_rainbow", "threadfin_rainbow"],
		"critters": ["mystery_snail", "vampire_crab", "cherry_shrimp", "nerite_snail"],
	},
	{
		"z_min": -18.8, "z_max": -9.2,
		"fish": ["german_ram", "german_ram", "goldfish", "goldfish", "tetra", "tetra", "rummynose", "rummynose"],
		"critters": ["crystal_shrimp", "blue_bolt_shrimp", "pleco", "axolotl"],
	},
]

const SCHOOLING_SPECIES := ["danio", "guppy", "tetra", "rummynose", "threadfin_rainbow"]

var world
var active := false
var catches: Dictionary = {}
var _names: Dictionary = {}
var _detailed := true
var _styles := preload("res://scripts/model_styles.gd").new()
var _last_paused := false
var _last_disabled := false

# 3D Scene
var stage := SubViewportContainer.new()
var view := SubViewport.new()
var terrain := CreekTerrain.new()
var forager := CreekForager.new()
var net := HandNet.new()
var rod := FishingRod.new()
var tool_mode: int = ToolMode.NET
var _rod_steer_x := 0.0
var _wait_elapsed := 0.0
var _hint_lbl: Label
var _net_tool_btn: Button
var _rod_tool_btn: Button
var _fight_hud: PanelContainer
var _fight_title_lbl: Label
var _tension_bar: ProgressBar
var _tension_fill: StyleBoxFlat
var _progress_bar: ProgressBar
var creatures_root := Node3D.new()
var leaves_root := Node3D.new()
var flyers_root := Node3D.new()
var cam_pivot := Node3D.new()
var camera := Camera3D.new()
var _colonies: Dictionary = {}
var _wild: Array[Dictionary] = []
var _respawn_queue: Array[Dictionary] = []
var _leaves: Array[Dictionary] = []
var _flyers: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()

# Wading, Auto-Approach & Camera State
var wade_x := 0.0
var wade_z := 6.2
var _wade_vel := Vector3.ZERO
var _auto_wade_pos := Vector3(NAN, 0.0, NAN)
var _pending_scoop := Vector3(NAN, 0.0, NAN)
var cam_yaw := 0.0
var cam_pitch := -0.44
var cam_dist := 4.8
var _orbit_dragging := false
var _last_mouse := Vector2.ZERO
var _cursor_water := Vector3(0.0, 0.42, 4.8)
var _cur_zone := 0
var _clock := 0.0
var _last_scoop_caught := false
var _toast_t := 0.0

# HUD Widgets
var _zone_subtitle: Label
var _zone_btns: Array[Button] = []
var _fine_btn: Button
var _low_btn: Button
var _toast_panel: PanelContainer
var _toast_lbl: Label
var _bucket_strip: HBoxContainer
var _bring_home_btn: Button


func setup(host_world) -> void:
	world = host_world
	_rng.seed = 20261226
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = ThemeUI.build_theme()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP

	_last_paused = get_tree().paused
	_last_disabled = get_viewport().disable_3d
	get_tree().paused = true
	get_viewport().disable_3d = true
	active = true
	_detailed = bool(world.styles.detailed) if (world and world.get("styles") != null) else true

	_styles.detailed = _detailed
	_init_names()
	_build_viewport()
	_build_hud()
	_populate_all_zones()
	_spawn_drifting_leaves()
	_spawn_dragonflies()

	wade_z = CreekTerrain.ZONE_Z[0]
	wade_x = CreekTerrain.center_x(wade_z)
	forager.position = Vector3(wade_x, CreekTerrain.bed_y(wade_x, wade_z), wade_z)
	_cursor_water = Vector3(wade_x, CreekTerrain.water_y(wade_z), wade_z - 1.45)
	net.update_hover(_cursor_water, CreekTerrain.water_y(_cursor_water.z), 0.1)
	net.step(0.016, cam_yaw)
	forager.step(0.016, Vector3.ZERO, _cursor_water, net.state, false)
	net.align_handle_to_hand(forager.get_hand_world_pos())
	_update_camera(1.0)
	_refresh_zone_ui()
	_refresh_bucket_ui()


func _init_names() -> void:
	_names = Showroom.CLASSICS.duplicate()
	for entry in Collection.ENTRIES:
		_names[String(entry[0])] = String(entry[1])
	for entry in Pack.ENTRIES:
		_names[String(entry.id)] = String(entry.name)
	for id in Showroom.INVERTEBRATES:
		_names[String(id)] = String(Showroom.INVERTEBRATES[id])
	for id in Showroom.EXOTICS:
		_names[String(id)] = String(Showroom.EXOTICS[id])
	_names["pleco"] = "胡子异形"
	_names["ray"] = "魟鱼"


func _build_viewport() -> void:
	stage.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	stage.stretch = true
	stage.mouse_filter = MOUSE_FILTER_STOP
	stage.gui_input.connect(_on_stage_input)
	add_child(stage)

	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	stage.add_child(view)

	# Warm sunlit mountain sky & atmosphere matching the home sunroom window
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.40, 0.70, 0.92)
	sky_mat.sky_horizon_color = Color(0.84, 0.91, 0.88)
	sky_mat.ground_bottom_color = Color(0.30, 0.42, 0.28)
	sky_mat.ground_horizon_color = Color(0.74, 0.82, 0.72)
	sky_mat.sun_angle_max = 26.0
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.36
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.80
	env.glow_enabled = true
	env.glow_intensity = 0.08
	env.glow_bloom = 0.02
	env.fog_enabled = true
	env.fog_light_color = Color(0.74, 0.84, 0.82)
	env.fog_density = 0.0085
	var we := WorldEnvironment.new()
	we.environment = env
	view.add_child(we)

	# Warm golden-daylight sun matching sunroom window light
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46.0, 34.0, 0.0)
	sun.light_color = Color(1.0, 0.91, 0.74)
	sun.light_energy = 1.18
	sun.shadow_enabled = true
	sun.shadow_bias = 0.03
	sun.shadow_blur = 1.6
	sun.directional_shadow_max_distance = 44.0
	view.add_child(sun)

	# Soft sky/water bounce fill
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-28.0, -142.0, 0.0)
	fill.light_color = Color(0.68, 0.86, 0.94)
	fill.light_energy = 0.24
	view.add_child(fill)

	# Mountain valley terrain & shared aquarium assets
	view.add_child(terrain)
	var caustics_sh: Shader = world.shader_caustics if (world and world.get("shader_caustics") != null) else null
	terrain.build(_detailed, caustics_sh)

	# Wild creatures, drifting leaves, dragonflies
	view.add_child(creatures_root)
	view.add_child(leaves_root)
	view.add_child(flyers_root)

	# Playable articulated foraging character (1.52 m tall)
	view.add_child(forager)
	forager.set_detailed(_detailed)
	forager.footstep_splash.connect(func(pos: Vector3) -> void: terrain.add_ripple(pos.x, pos.z, 0.42))

	# Interactive bamboo hand net physically gripped by forager
	view.add_child(net)
	net.scoop_sweep.connect(_on_net_sweep)
	net.scoop_splash.connect(_on_net_splash)
	net.scoop_finished.connect(_on_net_finished)

	# Stylized physics fishing rod & Verlet line
	view.add_child(rod)
	rod.visible = false
	rod.water_ripple.connect(_on_net_splash)
	rod.bite_started.connect(_on_rod_bite)
	rod.fish_landed.connect(_on_fish_landed)
	rod.line_snapped.connect(_on_line_snapped)

	# 3rd-person wading camera rig
	view.add_child(cam_pivot)
	cam_pivot.rotation_order = EULER_ORDER_YXZ
	camera.fov = 48.0
	camera.far = 110.0
	cam_pivot.add_child(camera)
	camera.current = true


func _build_hud() -> void:
	var hud := Control.new()
	hud.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hud.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(hud)

	# Top-left frosted badge
	var top_left := PanelContainer.new()
	top_left.position = Vector2(24, 20)
	top_left.add_theme_stylebox_override("panel", ThemeUI.glass_panel(18, 12, 16))
	hud.add_child(top_left)
	var tl_box := VBoxContainer.new()
	tl_box.add_theme_constant_override("separation", 4)
	top_left.add_child(tl_box)
	ThemeUI.make_label(tl_box, "山间小溪 · 野采", 17, ThemeUI.INK)
	_zone_subtitle = ThemeUI.make_label(tl_box, CreekTerrain.zone_desc(0), 13, ThemeUI.ACCENT)
	_hint_lbl = ThemeUI.make_label(tl_box, "WASD 溯溪 · 左键挥网 · Q/E 切工具", 12, ThemeUI.INK_MUTED)

	# Top-right style toggle & return pill
	var top_right := PanelContainer.new()
	top_right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -280
	top_right.offset_right = -24
	top_right.offset_top = 20
	top_right.add_theme_stylebox_override("panel", ThemeUI.glass_panel(12, 8, 22))
	hud.add_child(top_right)
	var tr_row := HBoxContainer.new()
	tr_row.add_theme_constant_override("separation", 8)
	top_right.add_child(tr_row)

	var grp := ButtonGroup.new()
	_fine_btn = ThemeUI.make_button(tr_row, "精细", func() -> void: set_detailed(true), "chip", 13)
	_low_btn = ThemeUI.make_button(tr_row, "低模", func() -> void: set_detailed(false), "chip", 13)
	for b in [_fine_btn, _low_btn]:
		b.toggle_mode = true
		b.button_group = grp
	(_fine_btn if _detailed else _low_btn).set_pressed_no_signal(true)
	ThemeUI.make_button(tr_row, "返回家庭", _finish_and_bring_home, "ghost", 14)

	# Top-center catch toast
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast_panel.offset_top = 24
	_toast_panel.add_theme_stylebox_override("panel", ThemeUI.glass_panel(20, 10, 22))
	_toast_panel.visible = false
	_toast_panel.mouse_filter = MOUSE_FILTER_IGNORE
	hud.add_child(_toast_panel)
	_toast_lbl = ThemeUI.make_label(_toast_panel, "", 15, ThemeUI.INK)

	# Diegetic Fight / Cast Charge HUD (appears cleanly above bottom dock only when active)
	_fight_hud = PanelContainer.new()
	_fight_hud.anchor_left = 0.5
	_fight_hud.anchor_right = 0.5
	_fight_hud.anchor_top = 1.0
	_fight_hud.anchor_bottom = 1.0
	_fight_hud.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_fight_hud.offset_top = -176
	_fight_hud.offset_bottom = -96
	_fight_hud.custom_minimum_size.x = 460
	_fight_hud.add_theme_stylebox_override("panel", ThemeUI.glass_panel(20, 12, 20))
	_fight_hud.visible = false
	_fight_hud.mouse_filter = MOUSE_FILTER_IGNORE
	hud.add_child(_fight_hud)

	var f_box := VBoxContainer.new()
	f_box.add_theme_constant_override("separation", 8)
	_fight_hud.add_child(f_box)
	_fight_title_lbl = ThemeUI.make_label(f_box, "蓄力抛竿", 14, ThemeUI.INK)
	_fight_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var bars_row := HBoxContainer.new()
	bars_row.add_theme_constant_override("separation", 14)
	bars_row.alignment = BoxContainer.ALIGNMENT_CENTER
	f_box.add_child(bars_row)

	var t_lbl := ThemeUI.make_label(bars_row, "张力", 12, ThemeUI.INK_SOFT)
	t_lbl.custom_minimum_size.x = 28
	_tension_bar = ProgressBar.new()
	_tension_bar.show_percentage = false
	_tension_bar.min_value = 0.0
	_tension_bar.max_value = 1.0
	_tension_bar.custom_minimum_size = Vector2(150, 12)
	_tension_bar.size_flags_vertical = SIZE_SHRINK_CENTER
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.08, 0.16, 0.20, 0.72)
	bar_bg.set_corner_radius_all(6)
	_tension_fill = StyleBoxFlat.new()
	_tension_fill.bg_color = ThemeUI.ACCENT
	_tension_fill.set_corner_radius_all(6)
	_tension_bar.add_theme_stylebox_override("background", bar_bg)
	_tension_bar.add_theme_stylebox_override("fill", _tension_fill)
	bars_row.add_child(_tension_bar)

	var p_lbl := ThemeUI.make_label(bars_row, "收线", 12, ThemeUI.INK_SOFT)
	p_lbl.custom_minimum_size.x = 28
	_progress_bar = ProgressBar.new()
	_progress_bar.show_percentage = false
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 1.0
	_progress_bar.custom_minimum_size = Vector2(130, 12)
	_progress_bar.size_flags_vertical = SIZE_SHRINK_CENTER
	var p_fill := StyleBoxFlat.new()
	p_fill.bg_color = Color("5fd8c0")
	p_fill.set_corner_radius_all(6)
	_progress_bar.add_theme_stylebox_override("background", bar_bg.duplicate())
	_progress_bar.add_theme_stylebox_override("fill", p_fill)
	bars_row.add_child(_progress_bar)

	# Bottom-center spacious floating glass dock: Tools | Zone Pills | Catch Bucket | 带回鱼缸
	var dock := PanelContainer.new()
	dock.anchor_left = 0.5
	dock.anchor_right = 0.5
	dock.anchor_top = 1.0
	dock.anchor_bottom = 1.0
	dock.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dock.offset_top = -84
	dock.offset_bottom = -20
	dock.custom_minimum_size.x = 900
	dock.add_theme_stylebox_override("panel", ThemeUI.glass_panel(18, 12, 24))
	dock.mouse_filter = MOUSE_FILTER_STOP
	hud.add_child(dock)

	var d_row := HBoxContainer.new()
	d_row.add_theme_constant_override("separation", 16)
	d_row.alignment = BoxContainer.ALIGNMENT_CENTER
	dock.add_child(d_row)

	# Dual tool switcher: 抄网 | 钓竿
	var t_row := HBoxContainer.new()
	t_row.add_theme_constant_override("separation", 6)
	d_row.add_child(t_row)
	var tool_grp := ButtonGroup.new()
	_net_tool_btn = ThemeUI.make_button(t_row, "抄网", func() -> void: set_tool_mode(ToolMode.NET), "chip", 13)
	_rod_tool_btn = ThemeUI.make_button(t_row, "钓竿", func() -> void: set_tool_mode(ToolMode.ROD), "chip", 13)
	for b in [_net_tool_btn, _rod_tool_btn]:
		b.toggle_mode = true
		b.button_group = tool_grp
	_net_tool_btn.set_pressed_no_signal(true)

	# Zone jump pills
	var z_row := HBoxContainer.new()
	z_row.add_theme_constant_override("separation", 8)
	d_row.add_child(z_row)
	_zone_btns.clear()
	for i in range(CreekTerrain.ZONE_NAMES.size()):
		var zi := i
		var zb := ThemeUI.make_button(z_row, CreekTerrain.ZONE_NAMES[i], func() -> void: wade_to_zone(zi, false), "chip", 13)
		zb.toggle_mode = true
		zb.button_pressed = (i == 0)
		_zone_btns.append(zb)

	# Live catch bucket chip strip
	var b_wrap := HBoxContainer.new()
	b_wrap.add_theme_constant_override("separation", 8)
	b_wrap.size_flags_horizontal = SIZE_EXPAND_FILL
	d_row.add_child(b_wrap)
	ThemeUI.make_label(b_wrap, "鱼桶", 13, ThemeUI.INK_MUTED)
	var b_scroll := ScrollContainer.new()
	b_scroll.custom_minimum_size = Vector2(210, 36)
	b_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	b_scroll.size_flags_vertical = SIZE_SHRINK_CENTER
	b_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	b_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	b_wrap.add_child(b_scroll)
	_bucket_strip = HBoxContainer.new()
	_bucket_strip.add_theme_constant_override("separation", 6)
	_bucket_strip.custom_minimum_size.y = 36
	_bucket_strip.alignment = BoxContainer.ALIGNMENT_BEGIN
	_bucket_strip.size_flags_vertical = SIZE_SHRINK_CENTER
	b_scroll.add_child(_bucket_strip)

	# Primary mint CTA
	_bring_home_btn = ThemeUI.make_button(d_row, "带回鱼缸", _finish_and_bring_home, "primary", 14)
	_bring_home_btn.custom_minimum_size = Vector2(124, 40)


func set_tool_mode(mode: int) -> void:
	if tool_mode == mode:
		return
	if tool_mode == ToolMode.ROD:
		var released := rod.cancel_cast()
		if not released.is_empty():
			released["flee_t"] = 0.6
	tool_mode = mode
	_wait_elapsed = 0.0
	net.visible = (mode == ToolMode.NET)
	rod.visible = (mode == ToolMode.ROD)
	if _net_tool_btn:
		_net_tool_btn.set_pressed_no_signal(mode == ToolMode.NET)
	if _rod_tool_btn:
		_rod_tool_btn.set_pressed_no_signal(mode == ToolMode.ROD)
	if _hint_lbl:
		_hint_lbl.text = "WASD 溯溪 · 左键挥网 · Q/E 切工具" if mode == ToolMode.NET else "WASD 溯溪 · 长按左键蓄力抛竿 · 咬钩提竿拉鱼"
	if _fight_hud:
		_fight_hud.visible = false
	if mode == ToolMode.ROD:
		forager.step_fishing(0.016, Vector3.ZERO, _cursor_water, rod.state, 0.0, 0.0, 0.0, false)
		rod.step(0.016, forager.get_rod_mount_transform(), _cursor_water, 0.0, camera)


func _on_rod_bite(fish_entry: Dictionary) -> void:
	var sid: String = String(fish_entry.get("id", ""))
	var dname: String = String(_names.get(sid, "溪鱼"))
	_show_toast("%s 咬钩了！点击左键提竿！" % dname, 1.5)


func _on_fish_landed(fish_entry: Dictionary) -> void:
	if fish_entry.is_empty():
		return
	var idx := _wild.find(fish_entry)
	if idx >= 0:
		_wild.remove_at(idx)
	var sid: String = String(fish_entry["id"])
	catches[sid] = int(catches.get(sid, 0)) + 1
	var cnode: Node3D = fish_entry.get("node")
	if is_instance_valid(cnode):
		cnode.queue_free()
	_respawn_queue.append({"id": sid, "zone": int(fish_entry["zone"]), "benthic": bool(fish_entry["benthic"]), "t": 6.0})
	_refresh_bucket_ui()
	var dname: String = String(_names.get(sid, sid))
	_show_toast("钓到了 %s！已放入鱼桶" % dname, 2.6)


func _on_line_snapped(fish_entry: Dictionary) -> void:
	if not fish_entry.is_empty():
		fish_entry["flee_t"] = 2.0
		var bp := Vector3(wade_x, CreekTerrain.water_y(wade_z), wade_z)
		var cp: Vector3 = fish_entry["pos"]
		var away := Vector2(cp.x - bp.x, cp.z - bp.z).normalized()
		if away.length_squared() < 0.01:
			away = Vector2(0.0, -1.0)
		fish_entry["vel"] = Vector3(away.x * 1.15, 0.0, away.y * 1.15)
	_show_toast("张力过载断线了！发力冲刺时松开左键泄力", 2.6)


func _refresh_fight_hud() -> void:
	if _fight_hud == null:
		return
	var st := rod.state
	if st == FishingRod.RodState.CHARGING:
		_fight_hud.visible = true
		var dist := lerpf(FishingRod.MIN_CAST_DIST, FishingRod.MAX_CAST_DIST, rod.charge_ratio)
		_fight_title_lbl.text = "蓄力抛竿 · %.1f m（松开左键抛投）" % dist
		_tension_bar.value = rod.charge_ratio
		_tension_fill.bg_color = ThemeUI.ACCENT
		_progress_bar.value = rod.charge_ratio
	elif st == FishingRod.RodState.BITE:
		_fight_hud.visible = true
		_fight_title_lbl.text = "黑漂咬钩！立即左键提竿！"
		_tension_bar.value = 1.0
		_tension_fill.bg_color = Color("ff7b54")
		_progress_bar.value = 0.0
	elif st == FishingRod.RodState.FIGHTING:
		_fight_hud.visible = true
		var sid: String = String(rod.hooked_fish.get("id", "danio"))
		var dname: String = String(_names.get(sid, sid))
		var hint := ""
		match rod.fish_behavior:
			FishingRod.FishBehavior.RUN:
				hint = "发力冲刺，松开左键泄力！"
			FishingRod.FishBehavior.DART_LEFT:
				hint = "向左横窜 · 鼠标右移控竿消耗体力！"
			FishingRod.FishBehavior.DART_RIGHT:
				hint = "向右横窜 · 鼠标左移控竿消耗体力！"
			_:
				hint = "体力下降，按住左键快速收线！"
		if rod.counter_steer_active:
			hint = "反向控竿生效！体力加速消耗"
		_fight_title_lbl.text = "拉鱼中 · %s · %s" % [dname, hint]
		_tension_bar.value = clampf(rod.line_tension, 0.0, 1.0)
		if rod.line_tension < 0.55:
			_tension_fill.bg_color = ThemeUI.ACCENT
		elif rod.line_tension < 0.80:
			_tension_fill.bg_color = Color("f2bf49")
		else:
			_tension_fill.bg_color = Color("f05b4d")
		var prog := 1.0 - clampf((rod.line_length - 1.08) / maxf(0.4, rod.initial_line_length - 1.08), 0.0, 1.0)
		_progress_bar.value = prog
	else:
		_fight_hud.visible = false


func set_detailed(value: bool) -> void:
	if _detailed == value:
		return
	_detailed = value
	if _fine_btn:
		_fine_btn.set_pressed_no_signal(value)
	if _low_btn:
		_low_btn.set_pressed_no_signal(not value)
	terrain.set_detailed(value)
	forager.set_detailed(value)
	_styles.detailed = value
	for c in _wild:
		var node: Node3D = c.node
		if c.benthic:
			# Preview rigs own multiple meshes. Keep the dictionary used by
			# the rod/net and the current world transform when rebuilding.
			var replacement := _build_critter_preview(c.id)
			replacement.transform = node.transform
			creatures_root.add_child(replacement)
			c.node = replacement
			node.hide()
			node.queue_free()
		elif node.has_meta("fish_pack_id"):
			Pack.set_detailed(node, value)
		else:
			_styles.apply(node, "fish")


func wade_to_zone(zone_idx: int, instant: bool = false) -> void:
	var zi := clampi(zone_idx, 0, CreekTerrain.ZONE_Z.size() - 1)
	var tz: float = CreekTerrain.ZONE_Z[zi]
	var tx: float = CreekTerrain.center_x(tz)
	_pending_scoop = Vector3(NAN, 0.0, NAN)
	if instant:
		_auto_wade_pos = Vector3(NAN, 0.0, NAN)
		wade_z = tz
		wade_x = tx
		forager.position = Vector3(wade_x, CreekTerrain.bed_y(wade_x, wade_z), wade_z)
		_cursor_water = Vector3(wade_x, CreekTerrain.water_y(wade_z), wade_z - 1.45)
		net.update_hover(_cursor_water, CreekTerrain.water_y(_cursor_water.z), 0.1)
		net.align_handle_to_hand(forager.get_hand_world_pos())
		_update_camera(1.0)
	else:
		_auto_wade_pos = Vector3(tx, 0.0, tz)
	_cur_zone = zi
	_refresh_zone_ui()


func _refresh_zone_ui() -> void:
	if _zone_subtitle:
		_zone_subtitle.text = CreekTerrain.zone_desc(_cur_zone)
	for i in range(_zone_btns.size()):
		_zone_btns[i].set_pressed_no_signal(i == _cur_zone)


func _refresh_bucket_ui() -> void:
	var total := 0
	for sid_v in catches:
		total += int(catches[String(sid_v)])
	forager.set_catch_count(total)

	if _bucket_strip == null:
		return
	for ch in _bucket_strip.get_children():
		ch.queue_free()
	if catches.is_empty():
		var empty_l := ThemeUI.make_label(_bucket_strip, "空空如也", 13, ThemeUI.INK_MUTED)
		empty_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty_l.size_flags_vertical = SIZE_SHRINK_CENTER
	else:
		for sid_v in catches:
			var sid: String = String(sid_v)
			var cnt: int = int(catches[sid])
			var dname: String = String(_names.get(sid, sid))
			var chip := ThemeUI.make_button(_bucket_strip, "%s ×%d" % [dname, cnt], Callable(), "chip", 12)
			chip.button_pressed = true
			chip.mouse_filter = MOUSE_FILTER_IGNORE
	if _bring_home_btn:
		_bring_home_btn.text = ("带回鱼缸 (%d)" % total) if total > 0 else "带回鱼缸"


func _show_toast(text: String, duration: float = 2.4) -> void:
	if _toast_lbl and _toast_panel:
		_toast_lbl.text = text
		_toast_panel.show()
		_toast_t = duration


# -----------------------------------------------------------------------------
# Realistic Metric Scale Normalization (anchored to 1.52 m CreekForager)
# -----------------------------------------------------------------------------
func _target_length_for(species_id: String) -> float:
	if species_id in ["nerite_snail", "mystery_snail"]:
		return _rng.randf_range(0.080, 0.095)
	if species_id in ["cherry_shrimp", "crystal_shrimp", "blue_bolt_shrimp"]:
		return _rng.randf_range(0.090, 0.105)
	if species_id in ["fiddler_crab", "vampire_crab"]:
		return _rng.randf_range(0.115, 0.132)
	if species_id in ["danio", "guppy", "tetra", "rummynose", "threadfin_rainbow"]:
		return _rng.randf_range(0.120, 0.150)
	if species_id in ["corydoras", "german_ram", "goldfish"]:
		return _rng.randf_range(0.170, 0.210)
	if species_id in ["pleco", "axolotl"]:
		return _rng.randf_range(0.240, 0.270)
	return 0.145


func _compute_local_aabb(root: Node3D) -> AABB:
	var result := AABB()
	var has_box := false
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var n: Node = pair[0]
		var xf: Transform3D = pair[1]
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				var b := xf * mi.mesh.get_aabb()
				result = b if not has_box else result.merge(b)
				has_box = true
		for ch in n.get_children():
			if ch is Node3D:
				stack.append([ch, xf * (ch as Node3D).transform])
			else:
				stack.append([ch, xf])
	return result


# -----------------------------------------------------------------------------
# Wild Creature Builders & Spawning (Reuses Home Aquarium Assets!)
# -----------------------------------------------------------------------------
func _build_creature_node(id: String) -> Node3D:
	if world != null and world.CRITTER_GROUPS.has(id):
		return _build_critter_preview(id)
	if world != null and world.stock_specs.has(id):
		var spec: Dictionary = world.stock_specs[id]
		if spec.get("scene") != null:
			var inst: Node3D = (spec["scene"] as PackedScene).instantiate() as Node3D
			world._setup_fish_materials(inst, float(spec["freq"]), float(spec["amp"]), 0.5, float(spec["emit"]), false)
			_styles.apply(inst, "fish")
			return inst
	return Pack.build(id, _detailed)


func _build_critter_preview(id: String) -> Node3D:
	var kind: String = String(world.CRITTER_GROUPS[id])
	if not _colonies.has(kind):
		var script: Script = {
			"shrimp": world.ShrimpColony,
			"crab": world.CrabColony,
			"snail": world.BottomCritters,
			"exotic": world.ExoticFaunaPack,
		}[kind]
		if script == null:
			return Node3D.new()
		var colony = script.new()
		view.add_child(colony)
		colony.setup(world, world.shader_caustics, _detailed)
		colony.hide()
		_colonies[kind] = colony
	var source = _colonies[kind]
	source.set_detailed(_detailed)
	if source.has_method("build_preview"):
		var built = source.build_preview(id, _detailed)
		if built is Node3D:
			if built.get_parent():
				built.get_parent().remove_child(built)
			built.show()
			return built as Node3D
	var rig: Node3D = null
	if id == "pleco" and source._plecos.size() > 0:
		rig = source._plecos[0].root
	elif kind == "snail":
		for snail in source._snails:
			if snail.kind == id:
				rig = snail.root
				break
	elif kind == "shrimp":
		for shrimp in source._shrimps:
			if shrimp.variety == id:
				rig = shrimp.root
				break
	elif kind == "crab":
		for crab in source._crabs:
			if crab.species == id:
				rig = crab.root
				break
	if rig == null:
		return Node3D.new()
	var copy := rig.duplicate(0) as Node3D
	copy.transform = Transform3D.IDENTITY
	copy.show()
	return copy


func _populate_all_zones() -> void:
	for zi in range(ZONE_CONFIG.size()):
		var cfg: Dictionary = ZONE_CONFIG[zi]
		for fid_v in cfg["fish"]:
			_spawn_wild(String(fid_v), zi, false)
		for cid_v in cfg["critters"]:
			_spawn_wild(String(cid_v), zi, true)


func _spawn_wild(species_id: String, zone_idx: int, is_benthic: bool) -> Dictionary:
	var cfg: Dictionary = ZONE_CONFIG[zone_idx]
	var z_min: float = float(cfg["z_min"])
	var z_max: float = float(cfg["z_max"])
	var sz: float = _rng.randf_range(z_min, z_max)
	var cx: float = CreekTerrain.center_x(sz)
	var hw: float = CreekTerrain.channel_half_width(sz) * 0.72
	var sx: float = cx + _rng.randf_range(-hw, hw)
	var by: float = CreekTerrain.bed_y(sx, sz)
	var wy: float = CreekTerrain.water_y(sz)
	var sy: float = by + 0.012 if is_benthic else clampf(_rng.randf_range(by + 0.06, wy - 0.06), by + 0.05, wy - 0.05)

	var node := _build_creature_node(species_id)
	var raw_box := _compute_local_aabb(node)
	var max_axis := maxf(raw_box.size.x, maxf(raw_box.size.y, raw_box.size.z))
	var target_len := _target_length_for(species_id)
	var base_sc := 0.50 if max_axis < 0.005 else (target_len / max_axis)
	node.scale = Vector3.ONE * base_sc
	node.position = Vector3(sx, sy, sz)
	creatures_root.add_child(node)

	var entry := {
		"id": species_id,
		"node": node,
		"zone": zone_idx,
		"benthic": is_benthic,
		"pos": Vector3(sx, sy, sz),
		"vel": Vector3(0.0, 0.0, -0.18 if not is_benthic else -0.02),
		"yaw": _rng.randf_range(-0.6, 0.6),
		"target": Vector3(sx, sy, clampf(sz - 1.0, z_min, z_max)),
		"state_t": _rng.randf_range(1.2, 4.0),
		"flee_t": 0.0,
		"speed": _rng.randf_range(0.04, 0.10) if is_benthic else _rng.randf_range(0.28, 0.48),
		"phase": _rng.randf_range(0.0, TAU),
		"base_sc": base_sc,
	}
	_wild.append(entry)
	return entry


func _spawn_drifting_leaves() -> void:
	var leaf_m := SphereMesh.new()
	leaf_m.radius = 0.042
	leaf_m.height = 0.010
	leaf_m.radial_segments = 6
	leaf_m.rings = 3
	var cols: Array[Color] = [Color("c97b38"), Color("d9a441"), Color("6c9a42")]
	for i in range(16):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = cols[i % cols.size()]
		mat.roughness = 0.72
		var mi := MeshInstance3D.new()
		mi.mesh = leaf_m
		mi.material_override = mat
		mi.scale = Vector3(1.25, 1.0, 0.68)
		var lz := _rng.randf_range(-20.0, 11.5)
		var lx := CreekTerrain.center_x(lz) + _rng.randf_range(-1.6, 1.6)
		mi.position = Vector3(lx, CreekTerrain.water_y(lz) + 0.01, lz)
		leaves_root.add_child(mi)
		_leaves.append({
			"node": mi,
			"z": lz,
			"lat": lx - CreekTerrain.center_x(lz),
			"speed": _rng.randf_range(0.28, 0.56),
			"phase": _rng.randf_range(0.0, TAU),
		})


func _spawn_dragonflies() -> void:
	var wing_m := BoxMesh.new()
	wing_m.size = Vector3(0.11, 0.004, 0.022)
	var body_m := CylinderMesh.new()
	body_m.top_radius = 0.006
	body_m.bottom_radius = 0.004
	body_m.height = 0.09
	body_m.radial_segments = 5
	var wing_mat := StandardMaterial3D.new()
	wing_mat.albedo_color = Color(0.84, 0.96, 1.0, 0.68)
	wing_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var colors: Array[Color] = [Color("37b9a4"), Color("4aa6e0"), Color("e8b948")]
	for i in range(6):
		var grp := Node3D.new()
		var b_mat := StandardMaterial3D.new()
		b_mat.albedo_color = colors[i % colors.size()]
		b_mat.roughness = 0.35
		var body := MeshInstance3D.new()
		body.mesh = body_m
		body.material_override = b_mat
		body.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		grp.add_child(body)
		var w1 := MeshInstance3D.new()
		w1.mesh = wing_m
		w1.material_override = wing_mat
		w1.position = Vector3(0.0, 0.008, -0.01)
		grp.add_child(w1)
		var w2 := MeshInstance3D.new()
		w2.mesh = wing_m
		w2.material_override = wing_mat
		w2.position = Vector3(0.0, 0.008, 0.015)
		grp.add_child(w2)
		flyers_root.add_child(grp)
		var az := _rng.randf_range(-16.0, 8.0)
		_flyers.append({
			"node": grp,
			"w1": w1,
			"w2": w2,
			"center_z": az,
			"lat": _rng.randf_range(-1.8, 1.8),
			"alt": _rng.randf_range(0.55, 1.15),
			"radius": _rng.randf_range(0.8, 1.8),
			"phase": _rng.randf_range(0.0, TAU),
			"speed": _rng.randf_range(0.65, 1.25),
		})


# -----------------------------------------------------------------------------
# Simulation Loop: Character Wading, Hand Net Grip, Schooling AI & Ambient Life
# -----------------------------------------------------------------------------
func _process(delta: float) -> void:
	if not active:
		return
	var dt := minf(delta, 0.05)
	_clock += dt

	if _toast_t > 0.0:
		_toast_t -= dt
		if _toast_t <= 0.0 and _toast_panel:
			_toast_panel.hide()

	_step_wading(dt)
	terrain.step(dt)
	if tool_mode == ToolMode.NET:
		net.step(dt, cam_yaw)
		forager.step(dt, _wade_vel, net.hoop_world_pos, net.state, _last_scoop_caught)
		net.align_handle_to_hand(forager.get_hand_world_pos())
	else:
		forager.step_fishing(dt, _wade_vel, _cursor_water, rod.state, rod.charge_ratio, _rod_steer_x, rod.line_tension, rod.state == FishingRod.RodState.LANDING)
		rod.step(dt, forager.get_rod_mount_transform(), _cursor_water, _rod_steer_x, camera)
		_refresh_fight_hud()
		if rod.state == FishingRod.RodState.WAITING:
			_wait_elapsed += dt
		else:
			_wait_elapsed = 0.0
	_step_wild_creatures(dt)
	_step_respawns(dt)
	_step_leaves(dt)
	_step_dragonflies(dt)
	_update_camera(dt)


func _step_wading(dt: float) -> void:
	var in_fwd := 0.0
	var in_right := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		in_fwd += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		in_fwd -= 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		in_right -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		in_right += 1.0

	var target_vel := Vector3.ZERO
	# Freeze auto-wade while actively charging/casting fishing rod
	var hold_still := (tool_mode == ToolMode.ROD and rod.state in [FishingRod.RodState.CHARGING, FishingRod.RodState.CASTING])
	if (absf(in_fwd) > 0.01 or absf(in_right) > 0.01) and not hold_still:
		_auto_wade_pos = Vector3(NAN, 0.0, NAN)
		_pending_scoop = Vector3(NAN, 0.0, NAN)
		var fwd := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
		var right := Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw))
		var move_dir := (fwd * in_fwd + right * in_right).normalized()
		var wade_spd := 1.45 if (tool_mode == ToolMode.ROD and rod.state == FishingRod.RodState.FIGHTING) else 2.55
		target_vel = move_dir * wade_spd
	elif not is_nan(_auto_wade_pos.z):
		var diff := Vector2(_auto_wade_pos.x - wade_x, _auto_wade_pos.z - wade_z)
		var dist := diff.length()
		if dist > 0.14:
			var nd := diff / dist
			target_vel = Vector3(nd.x, 0.0, nd.y) * minf(3.6, dist * 4.5)
		else:
			_auto_wade_pos = Vector3(NAN, 0.0, NAN)
			if not is_nan(_pending_scoop.z):
				var sp := _pending_scoop
				_pending_scoop = Vector3(NAN, 0.0, NAN)
				_execute_scoop_at(sp)

	# Auto-trigger queued scoop as soon as character wades within comfortable net reach
	if not is_nan(_pending_scoop.z):
		var rd := Vector2(_pending_scoop.x - wade_x, _pending_scoop.z - wade_z).length()
		if rd <= MAX_REACH - 0.15:
			var sp := _pending_scoop
			_pending_scoop = Vector3(NAN, 0.0, NAN)
			_auto_wade_pos = Vector3(NAN, 0.0, NAN)
			_execute_scoop_at(sp)

	_wade_vel = _wade_vel.lerp(target_vel, clampf(dt * 12.0, 0.0, 1.0))
	if _wade_vel.length_squared() > 0.0004:
		wade_x += _wade_vel.x * dt
		wade_z = clampf(wade_z + _wade_vel.z * dt, -18.2, 10.6)
		var cx := CreekTerrain.center_x(wade_z)
		var max_lat := maxf(0.45, CreekTerrain.channel_half_width(wade_z) - 0.45)
		wade_x = clampf(wade_x, cx - max_lat, cx + max_lat)

		# Gently slide around large submerged boulders
		for b in terrain.boulder_obstacles:
			var bp: Vector3 = b["pos"]
			var br: float = float(b["r"]) + 0.28
			var dv := Vector2(wade_x - bp.x, wade_z - bp.z)
			var d := dv.length()
			if d < br and d > 0.001:
				var push := dv / d * (br - d)
				wade_x += push.x
				wade_z += push.y

		var nz := CreekTerrain.zone_of_z(wade_z)
		if nz != _cur_zone:
			_cur_zone = nz
			_refresh_zone_ui()

	forager.position = Vector3(wade_x, CreekTerrain.bed_y(wade_x, wade_z), wade_z)

	# Clamp hovered tool target against water plane
	if tool_mode == ToolMode.NET and net.state == HandNet.NetState.HOVER:
		var mpos := stage.get_local_mouse_position()
		var hit: Variant = _raycast_water(mpos)
		if hit != null:
			_cursor_water = _clamp_to_reach(hit as Vector3)
		var wy := CreekTerrain.water_y(_cursor_water.z)
		net.update_hover(_cursor_water, wy, dt)
	elif tool_mode == ToolMode.ROD and rod.state in [FishingRod.RodState.IDLE, FishingRod.RodState.CHARGING]:
		var mpos := stage.get_local_mouse_position()
		var hit: Variant = _raycast_water(mpos)
		if hit != null:
			_cursor_water = hit as Vector3


func _clamp_to_reach(tp: Vector3) -> Vector3:
	var dv := Vector2(tp.x - wade_x, tp.z - wade_z)
	var d := dv.length()
	if d < MIN_REACH:
		var dir := dv / d if d > 0.01 else Vector2(-sin(cam_yaw), -cos(cam_yaw))
		dv = dir * MIN_REACH
	elif d > MAX_REACH:
		dv = (dv / d) * MAX_REACH
	var nx := wade_x + dv.x
	var nz := clampf(wade_z + dv.y, -19.5, 11.2)
	return Vector3(nx, CreekTerrain.water_y(nz), nz)


func _execute_scoop_at(tp: Vector3) -> void:
	var clamped := _clamp_to_reach(tp)
	_cursor_water = clamped
	var aim_yaw := atan2(-(clamped.x - wade_x), -(clamped.z - wade_z))
	net.start_scoop(clamped, CreekTerrain.water_y(clamped.z), aim_yaw)


func _raycast_water(local_pos: Vector2) -> Variant:
	var orig := camera.project_ray_origin(local_pos)
	var dir := camera.project_ray_normal(local_pos)
	var approx_y := CreekTerrain.water_y(wade_z - 1.2)
	var pl := Plane(Vector3.UP, approx_y)
	var hit = pl.intersects_ray(orig, dir)
	if hit == null:
		return null
	var p: Vector3 = hit as Vector3
	var pl2 := Plane(Vector3.UP, CreekTerrain.water_y(clampf(p.z, CreekTerrain.Z_MIN + 1.0, CreekTerrain.Z_MAX - 0.5)))
	var hit2 = pl2.intersects_ray(orig, dir)
	var fp: Vector3 = hit2 as Vector3 if hit2 != null else p
	fp.z = clampf(fp.z, -19.6, 11.2)
	var cx := CreekTerrain.center_x(fp.z)
	var hw := CreekTerrain.channel_half_width(fp.z) + 0.12
	fp.x = clampf(fp.x, cx - hw, cx + hw)
	fp.y = CreekTerrain.water_y(fp.z)
	return fp


func _step_wild_creatures(dt: float) -> void:
	# Find nearest eligible wild fish to attract toward submerged bait during WAITING
	var bait_candidate: Dictionary = {}
	var bait_pos := Vector3.ZERO
	if tool_mode == ToolMode.ROD and rod.state == FishingRod.RodState.WAITING:
		bait_pos = rod.get_bait_world_pos()
		var best_d := 4.4
		for cand in _wild:
			var c_sid: String = String(cand["id"])
			if bool(cand["benthic"]) and not (c_sid in ["pleco", "axolotl"]):
				continue
			if cand.flee_t > 0.0: continue
			var cd: float = cand.pos.distance_to(bait_pos)
			if cd < best_d:
				best_d = cd
				bait_candidate = cand

	for c in _wild:
		# Skip normal AI for the currently hooked/leaping fish (controlled by FishingRod physics)
		if tool_mode == ToolMode.ROD and rod.state in [FishingRod.RodState.NIBBLE, FishingRod.RodState.BITE, FishingRod.RodState.FIGHTING, FishingRod.RodState.LANDING] and c == rod.hooked_fish:
			if rod.state in [FishingRod.RodState.NIBBLE, FishingRod.RodState.BITE]:
				# Follow the bobber without snapping to its centre on the first nibble.
				var fp: Vector3 = c.pos.move_toward(rod.get_bait_world_pos(), dt * 0.72)
				c.vel = (fp - c.pos) / maxf(dt, 0.0001)
				c.pos = fp
				c.node.position = fp
			continue

		var pos: Vector3 = c["pos"]
		var vel: Vector3 = c["vel"]
		var node: Node3D = c["node"]
		var sid: String = String(c["id"])
		var is_benthic: bool = bool(c["benthic"])
		var cfg: Dictionary = ZONE_CONFIG[int(c["zone"])]
		var z_min: float = float(cfg["z_min"])
		var z_max: float = float(cfg["z_max"])
		c["phase"] = float(c["phase"]) + dt * 3.0
		c["state_t"] = float(c["state_t"]) - dt
		c["flee_t"] = maxf(0.0, float(c["flee_t"]) - dt)

		# Attract candidate fish smoothly to bobber bait during WAITING
		var attracted := (not bait_candidate.is_empty() and c == bait_candidate)
		if attracted:
			c["target"] = bait_pos
			if _wait_elapsed >= 0.25 and pos.distance_to(bait_pos) <= 0.12:
				rod.trigger_nibble_by(c)
				continue

		# Startle wild fish & shrimp if the hand net swings fast overhead!
		if tool_mode == ToolMode.NET and net.state == HandNet.NetState.HOVER and net.move_speed > 1.45:
			var nd := Vector2(pos.x - net.hoop_world_pos.x, pos.z - net.hoop_world_pos.z).length()
			if nd < 0.85 and float(c["flee_t"]) <= 0.0:
				c["flee_t"] = 0.85
				var away := Vector2(pos.x - net.hoop_world_pos.x, pos.z - net.hoop_world_pos.z).normalized()
				if away.length_squared() < 0.01:
					away = Vector2(1.0, 0.0)
				vel.x = away.x * (0.48 if is_benthic else 0.96)
				vel.z = away.y * (0.48 if is_benthic else 0.96)

		if not attracted and float(c["state_t"]) <= 0.0:
			c["state_t"] = _rng.randf_range(1.6, 4.2)
			var tz := _rng.randf_range(z_min, z_max)
			var tcx := CreekTerrain.center_x(tz)
			var thw := CreekTerrain.channel_half_width(tz) * 0.72
			var tx := tcx + _rng.randf_range(-thw, thw)
			var tby := CreekTerrain.bed_y(tx, tz)
			var twy := CreekTerrain.water_y(tz)
			var ty := tby + 0.012 if is_benthic else clampf(_rng.randf_range(tby + 0.06, twy - 0.06), tby + 0.05, twy - 0.05)
			c["target"] = Vector3(tx, ty, tz)

		var tgt: Vector3 = c["target"]
		var spd: float = float(c["speed"]) * (2.1 if float(c["flee_t"]) > 0.0 else 1.0)
		if attracted:
			# Waiting increases approach speed, never the distance a fish can bite from.
			spd = maxf(spd, lerpf(0.40, 0.88, smoothstep(0.0, 2.6, _wait_elapsed)))
		var steer := (tgt - pos)
		if steer.length_squared() > 0.002:
			steer = steer.normalized() * spd
		else:
			steer = Vector3(0.0, 0.0, -spd * 0.35)

		# Gentle same-species schooling cohesion for small stream fish
		if not attracted and not is_benthic and sid in SCHOOLING_SPECIES:
			var sum_p := Vector3.ZERO
			var n_cnt := 0
			for other in _wild:
				if other == c or String(other["id"]) != sid:
					continue
				var op: Vector3 = other["pos"]
				var d := pos.distance_to(op)
				if d > 0.14 and d < 1.35:
					sum_p += op
					n_cnt += 1
				elif d > 0.001 and d <= 0.14:
					steer += (pos - op).normalized() * 0.35
			if n_cnt > 0:
				var center_p := sum_p / float(n_cnt)
				steer += (center_p - pos).normalized() * 0.14

		# Avoid submerged river boulders & gently avoid character boots
		for b in terrain.boulder_obstacles:
			var bp: Vector3 = b["pos"]
			var br: float = float(b["r"]) + 0.16
			var diff := Vector2(pos.x - bp.x, pos.z - bp.z)
			var d := diff.length()
			if d < br and d > 0.001:
				var push := diff / d * (br - d) * 3.5
				steer.x += push.x
				steer.z += push.y
		var boot_diff := Vector2(pos.x - wade_x, pos.z - wade_z)
		var bd := boot_diff.length()
		if bd < 0.42 and bd > 0.001:
			var bpush := boot_diff / bd * (0.42 - bd) * 2.2
			steer.x += bpush.x
			steer.z += bpush.y

		if float(c["flee_t"]) <= 0.0:
			vel = vel.lerp(steer, clampf(dt * (3.2 if not is_benthic else 2.2), 0.0, 1.0))
		else:
			vel = vel.lerp(Vector3(vel.x * 0.96, 0.0, vel.z * 0.96), clampf(dt * 1.5, 0.0, 1.0))

		# A cast can land between two home zones. Let fish cross that boundary
		# to investigate, and return gradually if the angler withdraws the bait.
		var start := pos
		pos += vel * dt
		if not attracted:
			var zone_z := clampf(pos.z, z_min - 0.2, z_max + 0.2)
			pos.z = move_toward(start.z, zone_z, maxf(0.52, absf(vel.z)) * dt)
		var cx := CreekTerrain.center_x(pos.z)
		var hw := CreekTerrain.channel_half_width(pos.z) * 0.80
		if attracted:
			hw = maxf(hw, CreekTerrain.channel_half_width(pos.z) - 0.22)
		pos.x = move_toward(start.x, clampf(pos.x, cx - hw, cx + hw), maxf(0.52, absf(vel.x)) * dt)
		var by := CreekTerrain.bed_y(pos.x, pos.z)
		var wy := CreekTerrain.water_y(pos.z)
		if is_benthic and not attracted:
			pos.y = maxf(by + 0.012, move_toward(start.y, by + 0.012, dt * 0.40))
		else:
			var margin := minf(0.05, maxf(0.0, wy - by) * 0.45)
			pos.y = clampf(pos.y, by + margin, wy - margin)

		c["pos"] = pos
		c["vel"] = vel
		node.position = pos

		var hv := Vector2(vel.x, vel.z)
		if hv.length_squared() > 0.0004:
			var tyaw := atan2(-vel.x, -vel.z) if not is_benthic else atan2(vel.x, vel.z)
			c["yaw"] = lerp_angle(float(c["yaw"]), tyaw, clampf(dt * 6.0, 0.0, 1.0))
		node.rotation.y = float(c["yaw"])


func _step_respawns(dt: float) -> void:
	for i in range(_respawn_queue.size() - 1, -1, -1):
		var item: Dictionary = _respawn_queue[i]
		item["t"] = float(item["t"]) - dt
		if float(item["t"]) <= 0.0:
			_spawn_wild(String(item["id"]), int(item["zone"]), bool(item["benthic"]))
			_respawn_queue.remove_at(i)


func _step_leaves(dt: float) -> void:
	for lf in _leaves:
		var z: float = float(lf["z"]) + float(lf["speed"]) * dt
		if z > 12.2:
			z = -20.2
		lf["z"] = z
		var phase: float = float(lf["phase"]) + dt * 1.4
		lf["phase"] = phase
		var x := CreekTerrain.center_x(z) + float(lf["lat"]) + sin(phase) * 0.09
		var node: MeshInstance3D = lf["node"]
		node.position = Vector3(x, CreekTerrain.water_y(z) + 0.012, z)
		node.rotation.y = phase * 0.65


func _step_dragonflies(dt: float) -> void:
	for fl in _flyers:
		var ph: float = float(fl["phase"]) + dt * float(fl["speed"])
		fl["phase"] = ph
		var cz: float = float(fl["center_z"])
		var r: float = float(fl["radius"])
		var cx := CreekTerrain.center_x(cz) + float(fl["lat"])
		var fx := cx + sin(ph) * r
		var fz := cz + cos(ph * 0.8) * r * 0.85
		var fy := CreekTerrain.water_y(fz) + float(fl["alt"]) + sin(ph * 2.4) * 0.14
		var node: Node3D = fl["node"]
		var prev := node.position
		node.position = Vector3(fx, fy, fz)
		var dv := node.position - prev
		if dv.length_squared() > 0.00001:
			node.rotation.y = atan2(-dv.x, -dv.z)
		var flap := sin(_clock * 38.0 + ph) * 0.42
		(fl["w1"] as MeshInstance3D).rotation.z = flap
		(fl["w2"] as MeshInstance3D).rotation.z = -flap


func _on_net_splash(world_pos: Vector3, amplitude: float) -> void:
	terrain.add_ripple(world_pos.x, world_pos.z, amplitude)


func _on_net_sweep(hoop_pos: Vector3, capture_radius: float) -> void:
	_last_scoop_caught = false
	var best_idx := -1
	var best_dist := INF
	for i in range(_wild.size()):
		var c: Dictionary = _wild[i]
		var cp: Vector3 = c["pos"]
		var xz_d := Vector2(cp.x - hoop_pos.x, cp.z - hoop_pos.z).length()
		var max_r := capture_radius + (0.06 if bool(c["benthic"]) else 0.0)
		if xz_d <= max_r and absf(cp.y - hoop_pos.y) <= 0.50:
			if xz_d < best_dist:
				best_dist = xz_d
				best_idx = i

	if best_idx >= 0:
		var caught: Dictionary = _wild[best_idx]
		_wild.remove_at(best_idx)
		_last_scoop_caught = true
		var sid: String = String(caught["id"])
		catches[sid] = int(catches.get(sid, 0)) + 1

		# Reparent caught 3D model into the net pouch preserving exact real-world base_sc
		var cnode: Node3D = caught["node"]
		if cnode.get_parent():
			cnode.get_parent().remove_child(cnode)
		net.get_catch_anchor().add_child(cnode)
		cnode.position = Vector3.ZERO
		cnode.rotation = Vector3(0.0, PI * 0.5, 0.25)
		cnode.scale = Vector3.ONE * float(caught["base_sc"])

		_respawn_queue.append({"id": sid, "zone": int(caught["zone"]), "benthic": bool(caught["benthic"]), "t": 6.0})
		_refresh_bucket_ui()
		var dname: String = String(_names.get(sid, sid))
		_show_toast("捞到了 %s！已放入鱼桶" % dname, 2.5)
	else:
		for c in _wild:
			var cp: Vector3 = c["pos"]
			var d := Vector2(cp.x - hoop_pos.x, cp.z - hoop_pos.z).length()
			if d < 1.35:
				c["flee_t"] = 0.95
				var away := Vector2(cp.x - hoop_pos.x, cp.z - hoop_pos.z).normalized()
				if away.length_squared() < 0.01:
					away = Vector2(0.0, -1.0)
				c["vel"] = Vector3(away.x * 0.88, 0.0, away.y * 0.88)
		_show_toast("空网了，放慢动作再靠近试试", 1.8)


func _on_net_finished() -> void:
	_last_scoop_caught = false


func _update_camera(dt: float) -> void:
	var wy := CreekTerrain.water_y(wade_z)
	var target := Vector3(wade_x, wy + 0.48, wade_z - 0.65)
	var lerp_w := 1.0 if dt >= 0.99 else clampf(dt * 8.0, 0.0, 1.0)
	cam_pivot.position = cam_pivot.position.lerp(target, lerp_w)
	cam_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)
	camera.position = Vector3(0.0, 0.0, cam_dist)


func _on_stage_input(event: InputEvent) -> void:
	if event is InputEventMagnifyGesture:
		if event.factor > 0.0:
			cam_dist = clampf(cam_dist / event.factor, 2.4, 7.8)
		accept_event()
	elif event is InputEventPanGesture:
		var d: Vector2 = event.delta * 3.0
		cam_yaw -= d.x * 0.0065
		cam_pitch = clampf(cam_pitch - d.y * 0.0055, -1.12, -0.18)
		accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			cam_dist = clampf(cam_dist - 0.30, 2.4, 7.8)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			cam_dist = clampf(cam_dist + 0.30, 2.4, 7.8)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_orbit_dragging = mb.pressed
			_last_mouse = mb.position
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if tool_mode == ToolMode.NET:
				if mb.pressed:
					var hit: Variant = _raycast_water(mb.position)
					if hit != null:
						var tp: Vector3 = hit as Vector3
						var dist := Vector2(tp.x - wade_x, tp.z - wade_z).length()
						if dist <= MAX_REACH:
							_execute_scoop_at(tp)
						else:
							var dir := Vector2(tp.x - wade_x, tp.z - wade_z).normalized()
							_auto_wade_pos = Vector3(tp.x - dir.x * (MAX_REACH * 0.65), 0.0, tp.z - dir.y * (MAX_REACH * 0.65))
							_pending_scoop = tp
			else:
				if mb.pressed:
					if rod.state == FishingRod.RodState.IDLE:
						var hit: Variant = _raycast_water(mb.position)
						if hit != null:
							_cursor_water = hit as Vector3
						rod.begin_charge(_cursor_water)
					elif rod.state in [FishingRod.RodState.WAITING, FishingRod.RodState.NIBBLE]:
						rod.cancel_cast()
					elif rod.state == FishingRod.RodState.BITE:
						if rod.set_hook() and _toast_panel:
							_toast_panel.hide()
							_toast_t = 0.0
					elif rod.state == FishingRod.RodState.FIGHTING:
						rod.set_reeling(true)
				else:
					if rod.state == FishingRod.RodState.CHARGING:
						rod.release_cast()
					elif rod.state == FishingRod.RodState.FIGHTING:
						rod.set_reeling(false)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _orbit_dragging:
			var delta := mm.position - _last_mouse
			_last_mouse = mm.position
			cam_yaw -= delta.x * 0.0065
			cam_pitch = clampf(cam_pitch - delta.y * 0.0055, -1.12, -0.18)
		elif tool_mode == ToolMode.ROD and rod.state == FishingRod.RodState.FIGHTING:
			var w_px := maxf(1.0, stage.size.x)
			_rod_steer_x = clampf((mm.position.x / w_px) * 2.0 - 1.0, -1.0, 1.0)
		accept_event()


func _input(event: InputEvent) -> void:
	if not active or not event is InputEventKey or not event.pressed or event.echo:
		return
	var kc := (event as InputEventKey).keycode
	if kc == KEY_ESCAPE:
		_finish_and_bring_home()
		get_viewport().set_input_as_handled()
	elif kc == KEY_V:
		set_detailed(not _detailed)
		get_viewport().set_input_as_handled()
	elif kc == KEY_1:
		wade_to_zone(0, false)
		get_viewport().set_input_as_handled()
	elif kc == KEY_2:
		wade_to_zone(1, false)
		get_viewport().set_input_as_handled()
	elif kc == KEY_3:
		wade_to_zone(2, false)
		get_viewport().set_input_as_handled()
	elif kc == KEY_Q:
		set_tool_mode(ToolMode.NET)
		get_viewport().set_input_as_handled()
	elif kc == KEY_E:
		set_tool_mode(ToolMode.ROD)
		get_viewport().set_input_as_handled()


func _finish_and_bring_home() -> void:
	if not active:
		return
	active = false
	var result := catches.duplicate(true)
	get_viewport().disable_3d = _last_disabled
	get_tree().paused = _last_paused
	if world != null:
		world.creek = null
	finished.emit(result)
	hide()
	queue_free()
