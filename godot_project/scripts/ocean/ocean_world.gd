extends Control
class_name OceanWorld

# =============================================================================
# 海洋世界 (Ocean World) — 4-Biome Underwater Exploration Scene
# - Isolated SubViewport (own_world_3d) pausing home tank with zero leak
# - 80+ live swimming marine creatures spanning all 32 new MarineFishPack
#   species + classic marine reef fish
# - Playable articulated scuba diver (1.60 m) with dive lamp & bubble trail
# - Smooth underwater atmosphere transitions across 珊瑚浅礁 / 海藻奇境 /
#   蔚蓝远洋 / 幽蓝深海
# - Left-click captures reef/deep species into 采集箱 (deposits to home tank)
#   or eco-scans giant pelagic species (蝠鲼/鲨鱼/海龟/旗鱼/翻车鱼/皇带鱼)
# =============================================================================

signal finished(catches: Dictionary)

const ThemeUI = preload("res://scripts/ui/ui_theme.gd")
const OceanTerrain = preload("res://scripts/ocean/ocean_terrain.gd")
const OceanDiver = preload("res://scripts/ocean/ocean_diver.gd")
const MarinePack = preload("res://scripts/marine_fish_pack.gd")
const Collection = preload("res://scripts/fish_collection.gd")
const Showroom = preload("res://scripts/fish_showroom.gd")

const BIOME_Z_BOUNDS := [
	Vector2(6.2, 17.2),   # 珊瑚浅礁
	Vector2(-7.2, 5.2),   # 海藻奇境
	Vector2(-21.2, -8.8), # 蔚蓝远洋
	Vector2(-35.0, -23.0),# 幽蓝深海
]

# Atmosphere presets per biome [bg_col, fog_col, fog_dens, sun_e, amb_e, lamp_s]
const BIOME_ATMO := [
	{"bg": Color("1d859c"), "fog": Color("228aa0"), "dens": 0.020, "sun": 0.96, "amb": 0.40, "lamp": 0.0},
	{"bg": Color("185d5a"), "fog": Color("1b5d5a"), "dens": 0.025, "sun": 0.80, "amb": 0.36, "lamp": 0.18},
	{"bg": Color("0d3f70"), "fog": Color("0e3d6c"), "dens": 0.022, "sun": 0.68, "amb": 0.32, "lamp": 0.38},
	{"bg": Color("071426"), "fog": Color("081426"), "dens": 0.028, "sun": 0.24, "amb": 0.24, "lamp": 1.0},
]

var world
var active := false
var catches: Dictionary = {}
var scanned: Dictionary = {}
var _names: Dictionary = {}
var _detailed := true
var _last_paused := false
var _last_disabled := false

# 3D scene
var stage := SubViewportContainer.new()
var view := SubViewport.new()
var env := Environment.new()
var sun := DirectionalLight3D.new()
var terrain := OceanTerrain.new()
var diver := OceanDiver.new()
var creatures_root := Node3D.new()
var plankton_mm: MultiMeshInstance3D
var cam_pivot := Node3D.new()
var camera := Camera3D.new()

var _creatures: Array[Dictionary] = []
var _marine_nodes: Array[Node3D] = []
var _rng := RandomNumberGenerator.new()

# Swimming & camera state
var diver_pos := Vector3(0.0, -1.8, 12.0)
var _diver_vel := Vector3.ZERO
var _auto_target := Vector3(NAN, NAN, NAN)
var cam_yaw := -0.46
var cam_pitch := -0.22
var cam_dist := 5.4
var _orbit_dragging := false
var _last_mouse := Vector2.ZERO
var _cur_zone := 0
var _scan_pulse_t := 0.0
var _toast_t := 0.0
var _clock := 0.0

# HUD widgets
var _zone_subtitle: Label
var _zone_btns: Array[Button] = []
var _fine_btn: Button
var _low_btn: Button
var _toast_panel: PanelContainer
var _toast_lbl: Label
var _bucket_strip: HBoxContainer
var _scan_lbl: Label
var _bring_home_btn: Button


func setup(host_world) -> void:
	world = host_world
	_rng.seed = 20261227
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

	_init_names()
	_build_viewport()
	_build_hud()
	_populate_ocean()
	_build_plankton()

	diver_pos = OceanTerrain.ZONE_CENTERS[0]
	diver.position = diver_pos
	_apply_atmosphere(0, 1.0)
	_update_camera(1.0)
	_refresh_zone_ui()
	_refresh_bucket_ui()


func _init_names() -> void:
	_names = Showroom.CLASSICS.duplicate()
	for entry in Collection.ENTRIES:
		_names[String(entry[0])] = String(entry[1])
	for entry: Dictionary in MarinePack.ENTRIES:
		_names[String(entry["id"])] = String(entry["name"])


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

	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2a9db4")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.56, 0.86, 0.96)
	env.ambient_light_energy = 0.56
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.88
	env.glow_enabled = true
	env.glow_intensity = 0.22
	env.glow_bloom = 0.08
	env.fog_enabled = true
	env.fog_light_color = Color("2f9eb2")
	env.fog_density = 0.022
	var we := WorldEnvironment.new()
	we.environment = env
	view.add_child(we)

	sun.rotation_degrees = Vector3(-64.0, 26.0, 0.0)
	sun.light_color = Color(0.92, 0.98, 1.0)
	sun.light_energy = 1.32
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 48.0
	view.add_child(sun)

	var bounce := DirectionalLight3D.new()
	bounce.rotation_degrees = Vector3(58.0, -140.0, 0.0)
	bounce.light_color = Color(0.28, 0.72, 0.86)
	bounce.light_energy = 0.34
	view.add_child(bounce)

	view.add_child(terrain)
	terrain.build(_detailed)
	view.add_child(creatures_root)
	view.add_child(diver)

	view.add_child(cam_pivot)
	cam_pivot.rotation_order = EULER_ORDER_YXZ
	camera.fov = 52.0
	camera.far = 110.0
	cam_pivot.add_child(camera)
	camera.current = true


func _build_plankton() -> void:
	var sm := SphereMesh.new()
	sm.radius = 0.026
	sm.height = 0.026
	sm.radial_segments = 5
	sm.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.96, 1.0, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(0.56, 0.92, 1.0)
	mat.emission_energy_multiplier = 0.55
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var count := 220
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sm
	mm.instance_count = count
	for i in range(count):
		var px := _rng.randf_range(-16.0, 16.0)
		var pz := _rng.randf_range(-35.0, 18.0)
		var py := _rng.randf_range(OceanTerrain.bed_y(px, pz) + 0.5, -0.5)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(px, py, pz)))
	plankton_mm = MultiMeshInstance3D.new()
	plankton_mm.name = "MarineSnow"
	plankton_mm.multimesh = mm
	plankton_mm.material_override = mat
	view.add_child(plankton_mm)


func _build_hud() -> void:
	var hud := Control.new()
	hud.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hud.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(hud)

	# Top-left frosted biome badge
	var top_left := PanelContainer.new()
	top_left.position = Vector2(24, 20)
	top_left.add_theme_stylebox_override("panel", ThemeUI.glass_panel(18, 12, 16))
	hud.add_child(top_left)
	var tl_box := VBoxContainer.new()
	tl_box.add_theme_constant_override("separation", 4)
	top_left.add_child(tl_box)
	ThemeUI.make_label(tl_box, "海洋世界 · 潜游探索", 17, ThemeUI.INK)
	_zone_subtitle = ThemeUI.make_label(tl_box, OceanTerrain.zone_desc(0), 13, ThemeUI.ACCENT)
	ThemeUI.make_label(tl_box, "WASD 潜游 · 空格上浮/Shift下潜 · 左键采集或扫描", 12, ThemeUI.INK_MUTED)

	# Top-right style toggle & return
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

	# Top-center discovery toast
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

	# Bottom-center spacious glass dock: 4 Biome Pills | Scanned | Bucket | 带回鱼缸
	var dock := PanelContainer.new()
	dock.anchor_left = 0.5
	dock.anchor_right = 0.5
	dock.anchor_top = 1.0
	dock.anchor_bottom = 1.0
	dock.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dock.offset_top = -84
	dock.offset_bottom = -20
	dock.custom_minimum_size.x = 920
	dock.add_theme_stylebox_override("panel", ThemeUI.glass_panel(18, 12, 24))
	dock.mouse_filter = MOUSE_FILTER_STOP
	hud.add_child(dock)

	var d_row := HBoxContainer.new()
	d_row.add_theme_constant_override("separation", 14)
	d_row.alignment = BoxContainer.ALIGNMENT_CENTER
	dock.add_child(d_row)

	var z_row := HBoxContainer.new()
	z_row.add_theme_constant_override("separation", 6)
	d_row.add_child(z_row)
	_zone_btns.clear()
	for i in range(OceanTerrain.ZONE_NAMES.size()):
		var zi := i
		var zb := ThemeUI.make_button(z_row, OceanTerrain.ZONE_NAMES[i], func() -> void: swim_to_zone(zi, false), "chip", 13)
		zb.toggle_mode = true
		zb.button_pressed = (i == 0)
		_zone_btns.append(zb)

	_scan_lbl = ThemeUI.make_label(d_row, "图鉴 0/32", 12, ThemeUI.ACCENT)

	var b_wrap := HBoxContainer.new()
	b_wrap.add_theme_constant_override("separation", 8)
	b_wrap.size_flags_horizontal = SIZE_EXPAND_FILL
	d_row.add_child(b_wrap)
	ThemeUI.make_label(b_wrap, "采集箱", 13, ThemeUI.INK_MUTED)
	var b_scroll := ScrollContainer.new()
	b_scroll.custom_minimum_size = Vector2(200, 36)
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

	_bring_home_btn = ThemeUI.make_button(d_row, "带回鱼缸", _finish_and_bring_home, "primary", 14)
	_bring_home_btn.custom_minimum_size = Vector2(124, 40)


func set_detailed(value: bool) -> void:
	if _detailed == value:
		return
	_detailed = value
	if _fine_btn:
		_fine_btn.set_pressed_no_signal(value)
	if _low_btn:
		_low_btn.set_pressed_no_signal(not value)
	terrain.set_detailed(value)
	for mn in _marine_nodes:
		MarinePack.set_detailed(mn, value)


func swim_to_zone(zone_idx: int, instant: bool = false) -> void:
	var zi := clampi(zone_idx, 0, OceanTerrain.ZONE_CENTERS.size() - 1)
	var target: Vector3 = OceanTerrain.ZONE_CENTERS[zi]
	if instant:
		_auto_target = Vector3(NAN, NAN, NAN)
		diver_pos = target
		diver.position = diver_pos
		_apply_atmosphere(zi, 1.0)
		_update_camera(1.0)
	else:
		_auto_target = target
	_cur_zone = zi
	_refresh_zone_ui()


func _refresh_zone_ui() -> void:
	if _zone_subtitle:
		_zone_subtitle.text = OceanTerrain.zone_desc(_cur_zone)
	for i in range(_zone_btns.size()):
		_zone_btns[i].set_pressed_no_signal(i == _cur_zone)


func _refresh_bucket_ui() -> void:
	var total := 0
	for sid_v in catches:
		total += int(catches[String(sid_v)])
	if _scan_lbl:
		_scan_lbl.text = "图鉴 %d/%d" % [scanned.size(), MarinePack.ENTRIES.size()]
	if _bucket_strip == null:
		return
	for ch in _bucket_strip.get_children():
		ch.queue_free()
	if catches.is_empty():
		var empty_l := ThemeUI.make_label(_bucket_strip, "点击生物采集", 13, ThemeUI.INK_MUTED)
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
# Populate All 4 Ocean Biomes (32 NEW Marine Species + Classics = 80+ Live!)
# -----------------------------------------------------------------------------
func _populate_ocean() -> void:
	var school_mult := {
		"blue_green_chromis": 5, "purple_anthias": 5, "firefish_goby": 3,
		"emperor_angelfish": 2, "moorish_idol": 2, "copperband_butterfly": 2, "lionfish": 2, "boxfish": 2,
		"garibaldi": 3, "seahorse": 2, "leafy_seadragon": 2, "kelp_rockfish": 3, "blue_parrotfish": 2,
		"spotted_box_puffer": 2, "green_moray": 2, "pipefish": 3,
		"manta_ray": 2, "green_sea_turtle": 2, "blacktip_shark": 2, "hammerhead_shark": 2,
		"sailfish": 2, "bluefin_tuna": 4, "mahi_mahi": 3, "ocean_sunfish": 1,
		"anglerfish": 2, "oarfish": 1, "vampire_squid": 2, "dumbo_octopus": 2,
		"nautilus": 3, "lanternfish": 5, "flashlight_fish": 4, "ghost_catshark": 2,
	}
	for entry: Dictionary in MarinePack.ENTRIES:
		var sid: String = String(entry["id"])
		var biome: int = int(entry["biome"])
		var count: int = int(school_mult.get(sid, 2))
		for _i in range(count):
			_spawn_marine(entry, biome)

	# Mix in classic marine reef favorites for instant continuity with home tank
	var classics := [
		["clownfish", 0, 3], ["bluetang", 0, 3], ["yellowtang", 0, 3],
		["bannerfish", 0, 2], ["mandarin", 0, 2],
	]
	for item: Array in classics:
		var cid: String = String(item[0])
		if world != null and world.stock_specs.has(cid):
			var spec: Dictionary = world.stock_specs[cid]
			if spec.get("scene") != null:
				for _i in range(int(item[2])):
					_spawn_classic(cid, spec, int(item[1]))


func _spawn_marine(entry: Dictionary, biome: int) -> void:
	var sid: String = String(entry["id"])
	var zb: Vector2 = BIOME_Z_BOUNDS[biome]
	var giant: bool = bool(entry.get("giant", false))
	var spread_x := 11.5 if giant else 9.5
	var sx := _rng.randf_range(-spread_x, spread_x)
	var sz := _rng.randf_range(zb.x, zb.y)
	var by := OceanTerrain.bed_y(sx, sz)
	var top_y := -1.1 if biome == 0 else (-1.8 if biome == 1 else (-2.6 if biome == 2 else -6.8))
	var sy := _rng.randf_range(by + 0.85, maxf(by + 1.2, top_y))
	if sid in ["manta_ray", "blacktip_shark", "hammerhead_shark", "sailfish"]:
		sy = _rng.randf_range(-6.6, -2.8)
	elif sid in ["seahorse", "leafy_seadragon", "pipefish", "green_moray"]:
		sy = clampf(by + _rng.randf_range(0.65, 2.2), by + 0.5, -1.5)

	var node := MarinePack.build(sid, _detailed)
	var ocean_len: float = float(entry.get("ocean_len", 0.35))
	node.scale = Vector3.ONE * ocean_len
	node.position = Vector3(sx, sy, sz)
	creatures_root.add_child(node)
	_marine_nodes.append(node)

	_creatures.append({
		"id": sid,
		"node": node,
		"biome": biome,
		"giant": giant,
		"ocean_len": ocean_len,
		"pos": Vector3(sx, sy, sz),
		"vel": Vector3(0.25, 0.0, 0.0),
		"yaw": _rng.randf_range(-PI, PI),
		"target": Vector3(sx, sy, sz),
		"state_t": _rng.randf_range(0.8, 3.8),
		"speed": float(entry.get("speed", 0.25)) * (2.6 if giant else 2.2),
		"phase": _rng.randf_range(0.0, TAU),
		"marine": true,
	})


func _spawn_classic(cid: String, spec: Dictionary, biome: int) -> void:
	var zb: Vector2 = BIOME_Z_BOUNDS[biome]
	var sx := _rng.randf_range(-8.5, 8.5)
	var sz := _rng.randf_range(zb.x, zb.y)
	var by := OceanTerrain.bed_y(sx, sz)
	var sy := _rng.randf_range(by + 0.7, -1.2)
	var inst: Node3D = (spec["scene"] as PackedScene).instantiate() as Node3D
	world._setup_fish_materials(inst, float(spec["freq"]), float(spec["amp"]), _rng.randf_range(0.0, TAU), float(spec["emit"]), false)
	world.styles.apply(inst, "fish")
	var sc := float(spec["length"]) * 1.45
	inst.scale = Vector3.ONE * sc
	inst.position = Vector3(sx, sy, sz)
	creatures_root.add_child(inst)
	_creatures.append({
		"id": cid,
		"node": inst,
		"biome": biome,
		"giant": false,
		"ocean_len": sc,
		"pos": Vector3(sx, sy, sz),
		"vel": Vector3(0.25, 0.0, 0.0),
		"yaw": _rng.randf_range(-PI, PI),
		"target": Vector3(sx, sy, sz),
		"state_t": _rng.randf_range(0.8, 3.8),
		"speed": float(spec["speed"]) * 2.2,
		"phase": _rng.randf_range(0.0, TAU),
		"marine": false,
	})


# -----------------------------------------------------------------------------
# Simulation Loop: 3D Swimming, Atmosphere Interpolation & Creature AI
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
	if _scan_pulse_t > 0.0:
		_scan_pulse_t = maxf(0.0, _scan_pulse_t - dt)

	_step_swimming(dt)
	terrain.step(dt)
	_apply_atmosphere(_cur_zone, dt * 2.2)
	var lamp_t: float = float(BIOME_ATMO[_cur_zone]["lamp"])
	diver.step(dt, _diver_vel, lamp_t, _scan_pulse_t > 0.0)
	_step_creatures(dt)
	_update_camera(dt)


func _step_swimming(dt: float) -> void:
	var in_fwd := 0.0
	var in_right := 0.0
	var in_up := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): in_fwd += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): in_fwd -= 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): in_right -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): in_right += 1.0
	if Input.is_key_pressed(KEY_SPACE): in_up += 1.0
	if Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_C): in_up -= 1.0

	var target_vel := Vector3.ZERO
	if absf(in_fwd) > 0.01 or absf(in_right) > 0.01 or absf(in_up) > 0.01:
		_auto_target = Vector3(NAN, NAN, NAN)
		var fwd := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
		var right := Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw))
		var dir := (fwd * in_fwd + right * in_right + Vector3.UP * in_up).normalized()
		target_vel = dir * 4.2
	elif not is_nan(_auto_target.z):
		var diff := _auto_target - diver_pos
		var d := diff.length()
		if d > 0.35:
			target_vel = (diff / d) * minf(9.5, d * 3.5)
		else:
			_auto_target = Vector3(NAN, NAN, NAN)

	_diver_vel = _diver_vel.lerp(target_vel, clampf(dt * 8.0, 0.0, 1.0))
	diver_pos += _diver_vel * dt
	diver_pos.x = clampf(diver_pos.x, -16.5, 16.5)
	diver_pos.z = clampf(diver_pos.z, OceanTerrain.Z_MIN + 1.5, OceanTerrain.Z_MAX - 1.5)
	var floor_y := OceanTerrain.bed_y(diver_pos.x, diver_pos.z) + 0.65
	diver_pos.y = clampf(diver_pos.y, floor_y, -0.85)
	diver.position = diver_pos

	var nz := OceanTerrain.zone_of_z(diver_pos.z)
	if nz != _cur_zone:
		_cur_zone = nz
		_refresh_zone_ui()


func _apply_atmosphere(zone_idx: int, blend: float) -> void:
	var a: Dictionary = BIOME_ATMO[clampi(zone_idx, 0, BIOME_ATMO.size() - 1)]
	var w := clampf(blend, 0.0, 1.0)
	env.background_color = env.background_color.lerp(a["bg"] as Color, w)
	env.fog_light_color = env.fog_light_color.lerp(a["fog"] as Color, w)
	env.fog_density = lerpf(env.fog_density, float(a["dens"]), w)
	env.ambient_light_energy = lerpf(env.ambient_light_energy, float(a["amb"]), w)
	sun.light_energy = lerpf(sun.light_energy, float(a["sun"]), w)


func _step_creatures(dt: float) -> void:
	for c in _creatures:
		var pos: Vector3 = c["pos"]
		var vel: Vector3 = c["vel"]
		var node: Node3D = c["node"]
		var biome: int = int(c["biome"])
		var zb: Vector2 = BIOME_Z_BOUNDS[biome]
		c["state_t"] = float(c["state_t"]) - dt
		c["phase"] = float(c["phase"]) + dt * 1.8

		if float(c["state_t"]) <= 0.0:
			c["state_t"] = _rng.randf_range(2.2, 5.2)
			var tx := _rng.randf_range(-11.5, 11.5)
			var tz := _rng.randf_range(zb.x, zb.y)
			var by := OceanTerrain.bed_y(tx, tz)
			var top_y := -1.2 if biome == 0 else (-1.8 if biome == 1 else (-2.6 if biome == 2 else -6.8))
			var ty := _rng.randf_range(by + 0.85, maxf(by + 1.2, top_y))
			c["target"] = Vector3(tx, ty, tz)

		var tgt: Vector3 = c["target"]
		var spd: float = float(c["speed"])
		var to_t := tgt - pos
		var steer := to_t.normalized() * spd if to_t.length_squared() > 0.04 else Vector3(0.0, 0.0, -spd * 0.3)
		vel = vel.lerp(steer, clampf(dt * 1.8, 0.0, 1.0))
		pos += vel * dt
		pos.x = clampf(pos.x, -14.5, 14.5)
		pos.z = clampf(pos.z, zb.x - 0.8, zb.y + 0.8)
		var by_now := OceanTerrain.bed_y(pos.x, pos.z)
		pos.y = clampf(pos.y, by_now + 0.65, -0.95)
		c["pos"] = pos
		c["vel"] = vel
		node.position = pos

		var hv := Vector2(vel.x, vel.z)
		if hv.length_squared() > 0.0008:
			c["yaw"] = lerp_angle(float(c["yaw"]), atan2(-vel.x, -vel.z), clampf(dt * 4.5, 0.0, 1.0))
		var pitch := clampf(vel.y * 0.35, -0.30, 0.30)
		node.rotation = Vector3(pitch, float(c["yaw"]), 0.0)


func interact_with_creature(c: Dictionary) -> void:
	if c.is_empty():
		return
	var sid: String = String(c["id"])
	var dname: String = String(_names.get(sid, sid))
	scanned[sid] = true
	_scan_pulse_t = 0.85
	diver.trigger_scan_pulse()

	if bool(c.get("giant", false)):
		_refresh_bucket_ui()
		_show_toast("已扫描远洋巨兽 · %s！已录入海洋图鉴" % dname, 2.8)
		return

	# Capture aquarium-sized species into the collector box!
	catches[sid] = int(catches.get(sid, 0)) + 1
	var idx := _creatures.find(c)
	if idx >= 0:
		_creatures.remove_at(idx)
	var node: Node3D = c.get("node")
	if is_instance_valid(node):
		_marine_nodes.erase(node)
		node.queue_free()
	_refresh_bucket_ui()
	_show_toast("采集到 %s！已收入采集箱" % dname, 2.6)


func _try_pick_creature(screen_pos: Vector2) -> void:
	var orig := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var best_idx := -1
	var best_t := INF
	for i in range(_creatures.size()):
		var c: Dictionary = _creatures[i]
		var cp: Vector3 = c["pos"]
		var to_c := cp - orig
		var proj := to_c.dot(dir)
		if proj < 0.0 or proj > 24.0:
			continue
		var perp := (orig + dir * proj - cp).length()
		var hit_r := maxf(0.55, float(c["ocean_len"]) * 0.65)
		if perp <= hit_r and proj < best_t:
			best_t = proj
			best_idx = i
	if best_idx >= 0:
		interact_with_creature(_creatures[best_idx])


func _update_camera(dt: float) -> void:
	var w := 1.0 if dt >= 0.99 else clampf(dt * 7.0, 0.0, 1.0)
	cam_pivot.position = cam_pivot.position.lerp(diver_pos + Vector3(0.0, 0.25, 0.0), w)
	cam_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)
	camera.position = Vector3(0.0, 0.0, cam_dist)


func _on_stage_input(event: InputEvent) -> void:
	if event is InputEventMagnifyGesture:
		if event.factor > 0.0:
			cam_dist = clampf(cam_dist / event.factor, 2.8, 11.5)
		accept_event()
	elif event is InputEventPanGesture:
		var d: Vector2 = event.delta * 3.0
		cam_yaw -= d.x * 0.0065
		cam_pitch = clampf(cam_pitch - d.y * 0.0055, -1.05, 0.55)
		accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			cam_dist = clampf(cam_dist - 0.45, 2.8, 11.5)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			cam_dist = clampf(cam_dist + 0.45, 2.8, 11.5)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_orbit_dragging = mb.pressed
			_last_mouse = mb.position
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_try_pick_creature(mb.position)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _orbit_dragging:
			var delta := mm.position - _last_mouse
			_last_mouse = mm.position
			cam_yaw -= delta.x * 0.0065
			cam_pitch = clampf(cam_pitch - delta.y * 0.0055, -1.05, 0.55)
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
		swim_to_zone(0, false); get_viewport().set_input_as_handled()
	elif kc == KEY_2:
		swim_to_zone(1, false); get_viewport().set_input_as_handled()
	elif kc == KEY_3:
		swim_to_zone(2, false); get_viewport().set_input_as_handled()
	elif kc == KEY_4:
		swim_to_zone(3, false); get_viewport().set_input_as_handled()


func _finish_and_bring_home() -> void:
	if not active:
		return
	active = false
	var result := catches.duplicate(true)
	get_viewport().disable_3d = _last_disabled
	get_tree().paused = _last_paused
	if world != null:
		world.ocean = null
	finished.emit(result)
	hide()
	queue_free()
