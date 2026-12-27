extends Control
class_name StudioDock

# =============================================================================
# Unified Live-Tank Studio Dock
# Replaces the fragmented Showroom / Designer / Generator workflow with a
# single spacious, dropdown-free bottom drawer:
#   [生物]  — live stocking right into the running tank (no fullscreen pause!)
#   [造景]  — plants, corals, rocks, driftwood & saved personal assets in one place
#   [底砂]  — raise / lower / smooth sculpting
#   [编辑]  — 3D gizmo transform & scene object chips
#   [鱼缸]  — tank type, filter, dimensions, tidal controls
# =============================================================================

const ThemeUI = preload("res://scripts/ui/ui_theme.gd")
const Species = preload("res://scripts/ai/species.gd")
const Pack = preload("res://scripts/freshwater_fish_pack.gd")
const MarinePack = preload("res://scripts/marine_fish_pack.gd")
const Collection = preload("res://scripts/fish_collection.gd")
const Template = preload("res://scripts/scenery_template.gd")
const Showroom = preload("res://scripts/fish_showroom.gd")
const Generator = preload("res://scripts/generator_page.gd")

signal close_requested
signal save_requested
signal showroom_requested(species_id: String)
signal generator_requested(tool_idx: int)
signal tab_changed(tab_id: String, needs_workbench: bool)

const DOCK_HEIGHT := 284.0
const MARGIN_SIDE := 24.0
const MARGIN_BOTTOM := 18.0

const TABS := [
	{"id": "livestock", "label": "生物", "workbench": false},
	{"id": "scenery",   "label": "造景", "workbench": true},
	{"id": "sand",      "label": "底砂", "workbench": true},
	{"id": "edit",      "label": "编辑", "workbench": true},
	{"id": "tank",      "label": "鱼缸", "workbench": true},
]

const BIO_GROUPS := [
	{"id": "all",    "label": "全部"},
	{"id": "fish",   "label": "鱼类"},
	{"id": "marine", "label": "海洋生物"},
	{"id": "inv",    "label": "虾蟹螺"},
	{"id": "exo",    "label": "奇趣生物"},
]

const SCENERY_GROUPS := [
	{"id": "plant",   "label": "水草"},
	{"id": "coral",   "label": "珊瑚海葵"},
	{"id": "rock",    "label": "青龙石"},
	{"id": "wood",    "label": "盆景沉木"},
	{"id": "library", "label": "我的资产"},
]

var world
var designer
var is_open := false
var active_tab := "livestock"
var bio_group := "all"
var scenery_group := "plant"

var dock_panel: PanelContainer
var tab_buttons := {}
var page_nodes := {}
var hint_label: Label
var undo_btn: Button
var save_btn: Button

# Livestock widgets
var bio_chips := {}
var bio_search: LineEdit
var bio_strip: HBoxContainer
var bio_cards := {}       # id -> {panel, count_lbl, minus_btn, plus_btn, plus5_btn}
var bio_entries: Array[Dictionary] = []

# Scenery widgets
var scenery_chips := {}
var scenery_strip: HBoxContainer
var scenery_extra_bar: HBoxContainer
var plant_scale_lbl: Label
var plant_scale_slider: HSlider
var rock_sliders_box: HBoxContainer
var rock_sink_lbl: Label
var rock_bank_lbl: Label
var active_scenery_key := ""
var scenery_card_panels := {}

# Sand widgets
var sand_mode_btns: Array[Button] = []
var substrate_btns: Array[Button] = []
var sand_radius_lbl: Label
var sand_radius_slider: HSlider

# Edit / Gizmo widgets
var edit_stage_box: HBoxContainer
var edit_gizmo_btns: Array[Button] = []
var edit_scale_lbl: Label
var edit_scale_slider: HSlider
var edit_readout: Label
var edit_item_chips: HBoxContainer
var edit_selected_lbl: Label
var edit_action_btns: Array[Button] = []

# Tank widgets
var tank_mode_btns: Array[Button] = []
var filter_mode_btns: Array[Button] = []
var tank_size_lbl: Label
var sl_tank_w: HSlider
var sl_tank_d: HSlider
var sl_tank_h: HSlider
var tank_tide_box: HBoxContainer
var tank_tide_btn: Button
var tank_tide_auto: CheckButton
var tank_load_btn: Button


func setup(host_world, host_designer) -> void:
	world = host_world
	designer = host_designer
	theme = ThemeUI.build_theme()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()
	_collect_bio_entries()
	_build_ui()
	_rebuild_bio_cards()
	_rebuild_scenery_cards()
	sync_from_world()


func _collect_bio_entries() -> void:
	bio_entries.clear()
	var fish_map := Showroom.CLASSICS.duplicate()
	for entry in Collection.ENTRIES:
		fish_map[entry[0]] = entry[1]
	for entry in Pack.ENTRIES:
		fish_map[entry.id] = entry.name
	fish_map["pleco"] = "胡子异形"
	fish_map["ray"] = "魟鱼"
	for id in fish_map:
		bio_entries.append({"id": id, "name": fish_map[id], "group": "fish", "tag": "鱼类"})
	for entry: Dictionary in MarinePack.ENTRIES:
		var mid: String = String(entry["id"])
		var mtag: String = MarinePack.biome_name(int(entry.get("biome", 0)))
		bio_entries.append({"id": mid, "name": String(entry["name"]), "group": "marine", "tag": mtag})
	for id in Showroom.INVERTEBRATES:
		bio_entries.append({"id": id, "name": Showroom.INVERTEBRATES[id], "group": "inv", "tag": "虾蟹螺"})
	if world != null and world.exotic_fauna != null:
		for id in Showroom.EXOTICS:
			bio_entries.append({"id": id, "name": Showroom.EXOTICS[id], "group": "exo", "tag": "奇趣生物"})


func _build_ui() -> void:
	dock_panel = PanelContainer.new()
	dock_panel.add_theme_stylebox_override("panel", ThemeUI.glass_panel(20, 14, 20))
	dock_panel.anchor_left = 0.0
	dock_panel.anchor_right = 1.0
	dock_panel.anchor_top = 1.0
	dock_panel.anchor_bottom = 1.0
	dock_panel.offset_left = MARGIN_SIDE
	dock_panel.offset_right = -MARGIN_SIDE
	dock_panel.offset_top = -(DOCK_HEIGHT + MARGIN_BOTTOM)
	dock_panel.offset_bottom = -MARGIN_BOTTOM
	dock_panel.mouse_filter = MOUSE_FILTER_STOP
	add_child(dock_panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	dock_panel.add_child(root)

	# --- Header Row: 5 Spacious Tabs + Contextual Hint + Primary Actions ---
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	root.add_child(header)

	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 8)
	header.add_child(tab_bar)
	for td in TABS:
		var tid: String = td.id
		var b := ThemeUI.make_button(tab_bar, td.label, func() -> void: select_tab(tid), "pill", 14)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(78, 36)
		tab_buttons[tid] = b

	hint_label = ThemeUI.make_label(header, "", 13, ThemeUI.INK_SOFT)
	hint_label.size_flags_horizontal = SIZE_EXPAND_FILL
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.clip_text = true

	undo_btn = ThemeUI.make_button(header, "撤销", func() -> void:
		if designer:
			designer._undo_last()
			refresh_edit_panel()
	, "ghost", 13)
	undo_btn.custom_minimum_size = Vector2(64, 34)

	save_btn = ThemeUI.make_button(header, "保存", func() -> void: save_requested.emit(), "default", 13)
	save_btn.custom_minimum_size = Vector2(68, 34)

	var done_btn := ThemeUI.make_button(header, "完成", func() -> void: close_requested.emit(), "primary", 14)
	done_btn.custom_minimum_size = Vector2(82, 36)

	# --- Content Stack ---
	var content := Control.new()
	content.size_flags_vertical = SIZE_EXPAND_FILL
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	root.add_child(content)

	page_nodes["livestock"] = _build_livestock_page(content)
	page_nodes["scenery"] = _build_scenery_page(content)
	page_nodes["sand"] = _build_sand_page(content)
	page_nodes["edit"] = _build_edit_page(content)
	page_nodes["tank"] = _build_tank_page(content)


func _make_page_box(parent: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 12)
	box.visible = false
	parent.add_child(box)
	return box


func _make_card_scroll(parent: Control) -> HBoxContainer:
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = SIZE_EXPAND_FILL
	sc.size_flags_horizontal = SIZE_EXPAND_FILL
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	parent.add_child(sc)
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 12)
	strip.size_flags_vertical = SIZE_EXPAND_FILL
	sc.add_child(strip)
	return strip


# -----------------------------------------------------------------------------
# Tab 1: Livestock (Live Tank — No Fullscreen Pause!)
# -----------------------------------------------------------------------------
func _build_livestock_page(parent: Control) -> VBoxContainer:
	var page := _make_page_box(parent)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	page.add_child(bar)

	for g in BIO_GROUPS:
		var gid: String = g.id
		var chip := ThemeUI.make_button(bar, g.label, func() -> void: _set_bio_group(gid), "chip", 13)
		chip.toggle_mode = true
		chip.button_pressed = (gid == bio_group)
		bio_chips[gid] = chip

	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(spacer)

	bio_search = LineEdit.new()
	bio_search.placeholder_text = "搜索鱼类或底栖生物…"
	bio_search.clear_button_enabled = true
	bio_search.custom_minimum_size = Vector2(210, 34)
	bio_search.text_changed.connect(func(_t: String) -> void: _filter_bio_cards())
	bar.add_child(bio_search)

	ThemeUI.make_button(bar, "3D 图鉴", func() -> void: showroom_requested.emit(""), "ghost", 13)

	bio_strip = _make_card_scroll(page)
	return page


func _rebuild_bio_cards() -> void:
	for c in bio_strip.get_children():
		c.queue_free()
	bio_cards.clear()

	for entry in bio_entries:
		var id: String = entry.id
		var is_ray := id == "ray"
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(196, 114)
		card.add_theme_stylebox_override("panel", ThemeUI.make_card(false))
		bio_strip.add_child(card)

		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 6)
		card.add_child(vb)

		# Subtle category color dot + name + count badge
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 8)
		vb.add_child(top)

		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(8, 8)
		dot.size_flags_vertical = SIZE_SHRINK_CENTER
		dot.color = Color("5fe3cf") if entry.group == "fish" else (Color("4da8f5") if entry.group == "marine" else (Color("f5b26b") if entry.group == "inv" else Color("a89bf5")))
		top.add_child(dot)

		var name_lbl := ThemeUI.make_label(top, entry.name, 15, ThemeUI.INK)
		name_lbl.size_flags_horizontal = SIZE_EXPAND_FILL
		name_lbl.clip_text = true

		var count_lbl := ThemeUI.make_label(top, "", 13, ThemeUI.ACCENT)
		count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

		# Concise diet / role caption
		var sub: String = String(entry.tag)
		var diet := ""
		if Species.SPECIES_PROFILES.has(id):
			diet = Species.format_diet_summary(Species.get_profile(id))
		elif Species.CRITTER_PROFILES.has(id):
			diet = Species.format_diet_summary(Species.get_critter_profile(id))
		if not diet.is_empty():
			sub = diet
		elif is_ray:
			sub = "普通缸专属 · 限 1 尾"
		var sub_lbl := ThemeUI.make_label(vb, sub, 12, ThemeUI.INK_MUTED)
		sub_lbl.clip_text = true

		var gap := Control.new()
		gap.size_flags_vertical = SIZE_EXPAND_FILL
		vb.add_child(gap)

		# Quick live add/remove controls right on the card
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		vb.add_child(row)

		var minus_btn := ThemeUI.make_button(row, "−", func() -> void: _adjust_stock(id, -1), "default", 14)
		minus_btn.custom_minimum_size = Vector2(34, 32)
		ThemeUI.style_button(minus_btn, "default", 10, 8, 4)

		var plus_btn := ThemeUI.make_button(row, "+1", func() -> void: _adjust_stock(id, 1), "primary", 13)
		plus_btn.custom_minimum_size = Vector2(46, 32)
		ThemeUI.style_button(plus_btn, "primary", 10, 10, 4)

		var plus5_btn: Button = null
		if not is_ray:
			plus5_btn = ThemeUI.make_button(row, "+5", func() -> void: _adjust_stock(id, 5), "default", 13)
			plus5_btn.custom_minimum_size = Vector2(42, 32)
			ThemeUI.style_button(plus5_btn, "default", 10, 8, 4)

		var sp := Control.new()
		sp.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(sp)

		var inspect_btn := ThemeUI.make_button(row, "3D", func() -> void: showroom_requested.emit(id), "ghost", 12)
		inspect_btn.custom_minimum_size = Vector2(36, 32)
		ThemeUI.style_button(inspect_btn, "ghost", 10, 6, 4)
		inspect_btn.tooltip_text = "在 3D 观察台查看"

		bio_cards[id] = {
			"panel": card,
			"group": entry.group,
			"name": entry.name,
			"count_lbl": count_lbl,
			"minus_btn": minus_btn,
			"plus_btn": plus_btn,
			"plus5_btn": plus5_btn,
		}
	refresh_bio_counts()


func _set_bio_group(gid: String) -> void:
	bio_group = gid
	for k in bio_chips:
		bio_chips[k].set_pressed_no_signal(k == gid)
	_filter_bio_cards()


func _filter_bio_cards() -> void:
	var q := bio_search.text.strip_edges().to_lower() if bio_search else ""
	for id in bio_cards:
		var info: Dictionary = bio_cards[id]
		var ok: bool = (bio_group == "all" or String(info.group) == bio_group)
		if ok and not q.is_empty():
			ok = (q in String(info.name).to_lower()) or (q in String(id).to_lower())
		info.panel.visible = ok


func _adjust_stock(id: String, delta: int) -> void:
	if world == null:
		return
	var err := ""
	if delta > 0:
		err = world.release_fish(id, delta)
	else:
		err = world.remove_fish(id, -delta)
	if not err.is_empty():
		hint_label.text = err
	else:
		var n: int = world.stock_count(id)
		var label_name: String = bio_cards[id].name if bio_cards.has(id) else id
		hint_label.text = "%s · 当前缸内 %d" % [label_name, n]
	refresh_bio_counts()


func refresh_bio_counts() -> void:
	if world == null:
		return
	for id in bio_cards:
		var info: Dictionary = bio_cards[id]
		var n: int = world.stock_count(id)
		info.count_lbl.text = "×%d" % n if n > 0 else ""
		info.minus_btn.disabled = n <= 0
		if id == "ray":
			info.plus_btn.disabled = n >= 1
		info.panel.add_theme_stylebox_override("panel", ThemeUI.make_card(n > 0))


# -----------------------------------------------------------------------------
# Tab 2: Scenery (Plants, Corals, Rocks, Driftwood, Saved Assets — Unified!)
# -----------------------------------------------------------------------------
func _build_scenery_page(parent: Control) -> VBoxContainer:
	var page := _make_page_box(parent)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	page.add_child(bar)

	for g in SCENERY_GROUPS:
		var gid: String = g.id
		var chip := ThemeUI.make_button(bar, g.label, func() -> void: _set_scenery_group(gid), "chip", 13)
		chip.toggle_mode = true
		chip.button_pressed = (gid == scenery_group)
		scenery_chips[gid] = chip

	var sp := Control.new()
	sp.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(sp)

	scenery_extra_bar = HBoxContainer.new()
	scenery_extra_bar.add_theme_constant_override("separation", 12)
	bar.add_child(scenery_extra_bar)

	# Plant scale inline control
	plant_scale_lbl = ThemeUI.make_label(scenery_extra_bar, "大小  0.85×", 13, ThemeUI.INK_SOFT)
	plant_scale_slider = HSlider.new()
	plant_scale_slider.min_value = 0.3
	plant_scale_slider.max_value = 2.5
	plant_scale_slider.step = 0.05
	plant_scale_slider.value = 0.85
	plant_scale_slider.custom_minimum_size = Vector2(120, 24)
	plant_scale_slider.size_flags_vertical = SIZE_SHRINK_CENTER
	plant_scale_slider.value_changed.connect(func(val: float) -> void:
		plant_scale_lbl.text = "大小  %.2f×" % val
		if designer:
			designer.plant_scale = val
			if designer.ghost_staged and designer.current_tool == 3:
				designer.ghost_root.scale = Vector3.ONE * val
				designer._update_ghost_anchor()
				designer.gizmo.attach(designer._gizmo_pivot_for(designer.ghost_root))
				designer._update_transform_readout()
			elif designer.current_tool == 3:
				designer._rebuild_ghost_mesh()
	)
	scenery_extra_bar.add_child(plant_scale_slider)

	# Rock sink / bank inline controls
	rock_sliders_box = HBoxContainer.new()
	rock_sliders_box.add_theme_constant_override("separation", 10)
	rock_sliders_box.visible = false
	scenery_extra_bar.add_child(rock_sliders_box)
	rock_sink_lbl = ThemeUI.make_label(rock_sliders_box, "入砂 30%", 13, ThemeUI.INK_SOFT)
	var sl_sink := HSlider.new()
	sl_sink.min_value = 0; sl_sink.max_value = 60; sl_sink.value = 30
	sl_sink.custom_minimum_size = Vector2(88, 24)
	sl_sink.size_flags_vertical = SIZE_SHRINK_CENTER
	sl_sink.value_changed.connect(func(v: float) -> void:
		rock_sink_lbl.text = "入砂 %d%%" % int(v)
		if designer:
			designer.sink = v / 100.0
			designer._adjust_stone()
	)
	rock_sliders_box.add_child(sl_sink)
	rock_bank_lbl = ThemeUI.make_label(rock_sliders_box, "堆砂 75%", 13, ThemeUI.INK_SOFT)
	var sl_bank := HSlider.new()
	sl_bank.min_value = 0; sl_bank.max_value = 100; sl_bank.value = 75
	sl_bank.custom_minimum_size = Vector2(88, 24)
	sl_bank.size_flags_vertical = SIZE_SHRINK_CENTER
	sl_bank.value_changed.connect(func(v: float) -> void:
		rock_bank_lbl.text = "堆砂 %d%%" % int(v)
		if designer:
			designer.bank_strength = v / 100.0
			designer._adjust_stone()
	)
	rock_sliders_box.add_child(sl_bank)

	ThemeUI.make_button(bar, "定制造型…", func() -> void:
		var tool_idx := 2 if scenery_group == "wood" else 1
		generator_requested.emit(tool_idx)
	, "default", 13)

	scenery_strip = _make_card_scroll(page)
	return page


func _set_scenery_group(gid: String) -> void:
	scenery_group = gid
	for k in scenery_chips:
		scenery_chips[k].set_pressed_no_signal(k == gid)
	var is_plant := gid in ["plant", "coral"]
	plant_scale_lbl.visible = is_plant
	plant_scale_slider.visible = is_plant
	rock_sliders_box.visible = (gid == "rock")
	_rebuild_scenery_cards()


func _add_scenery_card(key: String, title_text: String, subtitle: String, accent: Color, callback: Callable) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(168, 112)
	card.add_theme_stylebox_override("panel", ThemeUI.make_card(active_scenery_key == key))
	scenery_strip.add_child(card)
	scenery_card_panels[key] = card

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	vb.add_child(top)

	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(6, 18)
	bar.size_flags_vertical = SIZE_SHRINK_CENTER
	bar.color = accent
	top.add_child(bar)

	var lbl := ThemeUI.make_label(top, title_text, 15, ThemeUI.INK)
	lbl.size_flags_horizontal = SIZE_EXPAND_FILL
	lbl.clip_text = true

	var sub := ThemeUI.make_label(vb, subtitle, 12, ThemeUI.INK_MUTED)
	sub.clip_text = true

	var sp := Control.new()
	sp.size_flags_vertical = SIZE_EXPAND_FILL
	vb.add_child(sp)

	var btn := ThemeUI.make_button(vb, "放置到缸内", func() -> void:
		active_scenery_key = key
		_highlight_scenery_card(key)
		callback.call()
	, "default", 13)
	btn.size_flags_horizontal = SIZE_EXPAND_FILL
	ThemeUI.style_button(btn, "default", 10, 10, 5)


func _highlight_scenery_card(key: String) -> void:
	for k in scenery_card_panels:
		var p: PanelContainer = scenery_card_panels[k]
		if is_instance_valid(p):
			p.add_theme_stylebox_override("panel", ThemeUI.make_card(k == key))


func _rebuild_scenery_cards() -> void:
	if scenery_strip == null or designer == null:
		return
	for c in scenery_strip.get_children():
		c.queue_free()
	scenery_card_panels.clear()

	if scenery_group == "plant":
		for i in range(designer.PLANT_ASSETS.size()):
			var entry: Dictionary = designer.PLANT_ASSETS[i]
			if entry.has("coral_kind"):
				continue
			var full := String(entry.name)
			var cn := full.get_slice(" ", 0)
			var en := full.substr(cn.length()).strip_edges()
			var idx := i
			_add_scenery_card("plant_%d" % idx, cn, en if not en.is_empty() else "水草", Color("66d98c"), func() -> void:
				_activate_plant(idx)
			)
	elif scenery_group == "coral":
		for i in range(designer.PLANT_ASSETS.size()):
			var entry: Dictionary = designer.PLANT_ASSETS[i]
			if not entry.has("coral_kind"):
				continue
			var full := String(entry.name)
			var cn := full.get_slice(" ", 0)
			var en := full.substr(cn.length()).strip_edges()
			var idx := i
			_add_scenery_card("plant_%d" % idx, cn, en if not en.is_empty() else "珊瑚海葵", Color("f28b82"), func() -> void:
				_activate_plant(idx)
			)
	elif scenery_group == "rock":
		for form_idx in range(Template.ROCK_NAMES.size()):
			var rname: String = Template.ROCK_NAMES[form_idx]
			var fi := form_idx
			_add_scenery_card("rock_orig_%d" % fi, rname, "原石轮廓 · 可调入砂", Color("8ca9b8"), func() -> void:
				var tpl := Template.new()
				tpl.rock_form = fi
				tpl.rock_variation = 0.0
				_activate_template(tpl, 1, rname)
			)
		for p in Generator.PRESETS[1]:
			var pname: String = p[0]
			var pseed: int = p[1]
			var pscale: float = p[2]
			var phmul: float = p[3]
			_add_scenery_card("rock_pre_%d" % pseed, pname, "程序化青龙石 #%d" % pseed, Color("74c7d4"), func() -> void:
				var tpl := Template.new()
				tpl.rock_form = 0 if pseed == 316 else (1 if pseed == 101 else 2)
				tpl.rock_variation = 0.48
				tpl.rock_depth = 1.0
				tpl.rock_seed = pseed
				tpl.rock_scale = pscale
				tpl.rock_height_mul = phmul
				_activate_template(tpl, 1, pname)
			)
	elif scenery_group == "wood":
		for p in Generator.PRESETS[2]:
			var pname: String = p[0]
			var pseed: int = p[1]
			var ph: float = p[2]
			var psp: float = p[3]
			var pbr: int = p[4]
			_add_scenery_card("wood_pre_%d" % pseed, pname, "莫斯沉木 · %d 分枝" % pbr, Color("c99a6b"), func() -> void:
				var tpl := Template.new()
				tpl.wood_seed = pseed
				tpl.wood_height = ph
				tpl.wood_spread = psp
				tpl.wood_branches = pbr
				tpl.seed_points()
				_activate_template(tpl, 2, pname)
			)
	elif scenery_group == "library":
		var lib = designer.generator.library
		var folder: String = lib.folder
		var found := 0
		var dir := DirAccess.open(folder)
		if dir:
			dir.list_dir_begin()
			var fname := dir.get_next()
			while not fname.is_empty():
				if fname.ends_with(".aqua"):
					var data: Dictionary = lib.read_asset(folder.path_join(fname))
					if not data.is_empty():
						found += 1
						var aname: String = data.name
						var atool: int = int(data.tool)
						var params: Dictionary = data.params
						var kind_lbl := "青龙石" if atool == 1 else ("莫斯沉木" if atool == 2 else "水草")
						_add_scenery_card("lib_%s" % fname, aname, "已保存 · %s" % kind_lbl, Color("6ce8cf"), func() -> void:
							var tpl := Template.new()
							for k in params:
								tpl.set(k, params[k])
							_activate_template(tpl, atool, aname)
						)
				fname = dir.get_next()
			dir.list_dir_end()
		if found == 0:
			var empty_lbl := ThemeUI.make_label(scenery_strip, "还没有保存的自定义资产 · 点击右上角「定制造型…」可创作并保存", 14, ThemeUI.INK_MUTED)
			empty_lbl.size_flags_vertical = SIZE_SHRINK_CENTER


func _activate_plant(idx: int) -> void:
	if designer == null:
		return
	designer.fixed_plant_angle = false
	designer.plant_idx = idx
	if designer.plant_choice and idx < designer.plant_choice.item_count:
		designer.plant_choice.select(idx)
	designer.ghost_built_key = ""
	designer._select_tool(3)
	hint_label.text = "点击砂面直接放置 · 放完可拖坐标轴微调，右键旋转视角"


func _activate_template(tpl: Template, tool_idx: int, label_name: String) -> void:
	if designer == null:
		return
	designer.template = tpl
	designer.ghost_built_key = ""
	designer._select_tool(tool_idx)
	hint_label.text = "正在放置「%s」 · 点击砂面直接落位，放完可拖坐标轴微调" % label_name


func select_plant_by_id(plant_id: String) -> void:
	if designer == null:
		return
	for i in range(designer.PLANT_ASSETS.size()):
		var entry: Dictionary = designer.PLANT_ASSETS[i]
		var eid: String = entry.coral_kind if entry.has("coral_kind") else (entry.plant_kind if entry.has("plant_kind") else entry.path.get_file().get_basename().trim_prefix("detail_"))
		if eid == plant_id:
			open_on_tab("scenery")
			_set_scenery_group("coral" if entry.has("coral_kind") else "plant")
			active_scenery_key = "plant_%d" % i
			_highlight_scenery_card(active_scenery_key)
			_activate_plant(i)
			return


# -----------------------------------------------------------------------------
# Tab 3: Sand Sculpting (Clean, Spacious — No Debug Mesh Clutter)
# -----------------------------------------------------------------------------
func _build_sand_page(parent: Control) -> VBoxContainer:
	var page := _make_page_box(parent)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_child(row)

	# Mode selector
	var mbox := VBoxContainer.new()
	mbox.add_theme_constant_override("separation", 10)
	mbox.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(mbox)
	ThemeUI.make_label(mbox, "雕刻模式", 13, ThemeUI.INK_SOFT)
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 10)
	mbox.add_child(mrow)
	sand_mode_btns.clear()
	var modes := ["隆起", "凹陷", "平滑"]
	for i in range(modes.size()):
		var idx := i
		var b := ThemeUI.make_button(mrow, modes[i], func() -> void:
			if designer:
				designer.sand_mode = idx
				designer._select_tool(0)
			for j in range(sand_mode_btns.size()):
				sand_mode_btns[j].set_pressed_no_signal(j == idx)
		, "pill", 14)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(88, 40)
		b.button_pressed = (i == 0)
		sand_mode_btns.append(b)

	# Substrate type selector (细沙 / ADA 水草泥)
	var sub_box := VBoxContainer.new()
	sub_box.add_theme_constant_override("separation", 10)
	sub_box.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(sub_box)
	ThemeUI.make_label(sub_box, "底床材质", 13, ThemeUI.INK_SOFT)
	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 8)
	sub_box.add_child(sub_row)
	substrate_btns.clear()
	var sub_names := ["细沙", "水草泥"]
	for i in range(sub_names.size()):
		var idx := i
		var sb := ThemeUI.make_button(sub_row, sub_names[i], func() -> void:
			if designer:
				designer.set_substrate_type(idx)
			for j in range(substrate_btns.size()):
				substrate_btns[j].set_pressed_no_signal(j == idx)
		, "pill", 14)
		sb.toggle_mode = true
		sb.custom_minimum_size = Vector2(88, 40)
		sb.button_pressed = (i == 0)
		substrate_btns.append(sb)

	# Brush size
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 10)
	rbox.size_flags_vertical = SIZE_SHRINK_CENTER
	rbox.custom_minimum_size.x = 260
	row.add_child(rbox)
	sand_radius_lbl = ThemeUI.make_label(rbox, "笔刷半径   0.24 m", 13, ThemeUI.INK_SOFT)
	sand_radius_slider = HSlider.new()
	sand_radius_slider.min_value = 0.08
	sand_radius_slider.max_value = 0.72
	sand_radius_slider.step = 0.02
	sand_radius_slider.value = 0.24
	sand_radius_slider.value_changed.connect(func(v: float) -> void:
		sand_radius_lbl.text = "笔刷半径   %.2f m" % v
		if designer:
			designer.brush_radius = v
	)
	rbox.add_child(sand_radius_slider)

	var tip := ThemeUI.make_label(row, "左键在砂面拖拽雕刻地形 · 右键旋转视角\n底砂网格精度可在右上角「设置」中调整", 13, ThemeUI.INK_MUTED)
	tip.size_flags_vertical = SIZE_SHRINK_CENTER
	tip.size_flags_horizontal = SIZE_EXPAND_FILL
	return page


# -----------------------------------------------------------------------------
# Tab 4: Edit / Select + 3D Gizmo + Scrollable Object Chips (No Dropdown!)
# -----------------------------------------------------------------------------
func _build_edit_page(parent: Control) -> VBoxContainer:
	var page := _make_page_box(parent)

	# Top controls: Gizmo modes, scale, staged confirm, object actions
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	page.add_child(top)

	edit_stage_box = HBoxContainer.new()
	edit_stage_box.add_theme_constant_override("separation", 8)
	edit_stage_box.visible = false
	top.add_child(edit_stage_box)
	ThemeUI.make_button(edit_stage_box, "✓ 确认放置", func() -> void:
		if designer:
			designer.confirm_staged_placement()
			refresh_edit_panel()
	, "primary", 13)
	ThemeUI.make_button(edit_stage_box, "取消", func() -> void:
		if designer:
			designer._cancel_staged_placement(true)
			refresh_edit_panel()
	, "default", 13)

	var mode_box := HBoxContainer.new()
	mode_box.add_theme_constant_override("separation", 6)
	top.add_child(mode_box)
	var mlabels := ["全部", "移动", "旋转", "缩放"]
	edit_gizmo_btns.clear()
	for i in range(4):
		var mid := i
		var b := ThemeUI.make_button(mode_box, mlabels[i], func() -> void:
			if designer:
				designer.set_gizmo_mode(mid)
			for j in range(4):
				edit_gizmo_btns[j].set_pressed_no_signal(j == mid)
		, "chip", 13)
		b.toggle_mode = true
		b.button_pressed = (i == 0)
		edit_gizmo_btns.append(b)

	edit_scale_lbl = ThemeUI.make_label(top, "缩放 1.00×", 13, ThemeUI.INK_SOFT)
	edit_scale_slider = HSlider.new()
	edit_scale_slider.min_value = 0.25
	edit_scale_slider.max_value = 3.0
	edit_scale_slider.step = 0.05
	edit_scale_slider.value = 1.0
	edit_scale_slider.custom_minimum_size = Vector2(120, 24)
	edit_scale_slider.size_flags_vertical = SIZE_SHRINK_CENTER
	edit_scale_slider.value_changed.connect(func(v: float) -> void:
		edit_scale_lbl.text = "缩放 %.2f×" % v
		if designer:
			designer._apply_uniform_scale_to_active(v)
	)
	top.add_child(edit_scale_slider)

	var sp := Control.new()
	sp.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(sp)

	var b_snap := ThemeUI.make_button(top, "贴砂", func() -> void:
		if designer: designer._snap_active_to_sand()
	, "default", 13)
	var b_edit := ThemeUI.make_button(top, "重塑造型", func() -> void:
		if designer: designer._edit_object()
	, "default", 13)
	var b_copy := ThemeUI.make_button(top, "复制", func() -> void:
		if designer:
			designer._copy_object()
			refresh_edit_panel()
	, "default", 13)
	var b_del := ThemeUI.make_button(top, "删除", func() -> void:
		if designer:
			designer._delete_object()
			refresh_edit_panel()
	, "danger", 13)
	edit_action_btns = [b_snap, b_edit, b_copy, b_del]

	# Bottom row: clickable scene item chips (replaces OptionButton!)
	var item_row := HBoxContainer.new()
	item_row.add_theme_constant_override("separation", 10)
	item_row.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_child(item_row)

	edit_selected_lbl = ThemeUI.make_label(item_row, "缸内物件", 13, ThemeUI.INK_SOFT)
	edit_selected_lbl.size_flags_vertical = SIZE_SHRINK_CENTER

	var sc := ScrollContainer.new()
	sc.size_flags_horizontal = SIZE_EXPAND_FILL
	sc.size_flags_vertical = SIZE_EXPAND_FILL
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	item_row.add_child(sc)
	edit_item_chips = HBoxContainer.new()
	edit_item_chips.add_theme_constant_override("separation", 8)
	edit_item_chips.size_flags_vertical = SIZE_SHRINK_CENTER
	sc.add_child(edit_item_chips)

	edit_readout = ThemeUI.make_label(page, "", 12, ThemeUI.INK_MUTED)
	return page


func refresh_edit_panel() -> void:
	if designer == null or edit_item_chips == null:
		return
	var staged: bool = designer.ghost_staged
	var sel: Node3D = designer.selected
	edit_stage_box.visible = staged
	var has_target := staged or is_instance_valid(sel)
	edit_scale_slider.editable = has_target
	for i in range(edit_action_btns.size()):
		var b := edit_action_btns[i]
		if i == 0:
			b.disabled = not has_target
		else:
			b.disabled = not is_instance_valid(sel)
	if is_instance_valid(sel):
		edit_scale_slider.set_value_no_signal(clampf(sel.scale.x, 0.25, 3.0))
		edit_scale_lbl.text = "缩放 %.2f×" % sel.scale.x
	elif staged and designer.ghost_root:
		edit_scale_slider.set_value_no_signal(clampf(designer.ghost_root.scale.x, 0.25, 3.0))
		edit_scale_lbl.text = "缩放 %.2f×" % designer.ghost_root.scale.x

	for c in edit_item_chips.get_children():
		c.queue_free()
	var items: Array = designer._items()
	if items.is_empty():
		ThemeUI.make_label(edit_item_chips, "缸内暂无造景物件", 13, ThemeUI.INK_MUTED)
	else:
		for i in range(items.size()):
			var item: Node3D = items[i]
			var label_txt: String = String(item.get_meta("label", item.name))
			var chip := ThemeUI.make_button(edit_item_chips, label_txt, func() -> void:
				designer._select_tool(5)
				designer._highlight(item)
				refresh_edit_panel()
			, "chip", 13)
			chip.toggle_mode = true
			chip.button_pressed = (item == sel)


# -----------------------------------------------------------------------------
# Tab 5: Tank, Filter, Dimensions, Tide (Zero Dropdowns!)
# -----------------------------------------------------------------------------
func _build_tank_page(parent: Control) -> VBoxContainer:
	var page := _make_page_box(parent)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	cols.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_child(cols)

	# Column 1: Tank Type + Reset/Load
	var c1 := VBoxContainer.new()
	c1.add_theme_constant_override("separation", 10)
	c1.size_flags_vertical = SIZE_SHRINK_CENTER
	cols.add_child(c1)
	ThemeUI.make_label(c1, "鱼缸类型", 13, ThemeUI.INK_SOFT)
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 8)
	c1.add_child(trow)
	tank_mode_btns.clear()
	var tlabels := ["空白缸", "默认生态缸", "潮汐缸"]
	for i in range(3):
		var idx := i
		var b := ThemeUI.make_button(trow, tlabels[i], func() -> void: _switch_tank_mode(idx), "chip", 13)
		b.toggle_mode = true
		tank_mode_btns.append(b)
	var tacts := HBoxContainer.new()
	tacts.add_theme_constant_override("separation", 8)
	c1.add_child(tacts)
	ThemeUI.make_button(tacts, "重置当前", func() -> void:
		if designer: _switch_tank_mode(designer.tank_mode)
	, "ghost", 13)
	tank_load_btn = ThemeUI.make_button(tacts, "读取存档", func() -> void:
		if designer: designer.load_requested.emit()
	, "ghost", 13)
	ThemeUI.make_button(tacts, "默认生物", func() -> void:
		if designer: designer.default_livestock_requested.emit()
		refresh_bio_counts()
	, "ghost", 13)
	ThemeUI.make_button(tacts, "清空生物", func() -> void:
		if designer: designer.clear_livestock_requested.emit()
		refresh_bio_counts()
	, "danger", 13)

	# Column 2: Filter & Tide
	var c2 := VBoxContainer.new()
	c2.add_theme_constant_override("separation", 10)
	c2.size_flags_vertical = SIZE_SHRINK_CENTER
	cols.add_child(c2)
	ThemeUI.make_label(c2, "过滤与水流设备", 13, ThemeUI.INK_SOFT)
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 8)
	c2.add_child(frow)
	filter_mode_btns.clear()
	var flabels := ["外置百合管", "潮汐涌浪泵", "溪流造浪器"]
	for i in range(3):
		var idx := i
		var b := ThemeUI.make_button(frow, flabels[i], func() -> void:
			if designer: designer.set_filter_mode(idx)
			for j in range(3): filter_mode_btns[j].set_pressed_no_signal(j == idx)
		, "chip", 13)
		b.toggle_mode = true
		filter_mode_btns.append(b)

	tank_tide_box = HBoxContainer.new()
	tank_tide_box.add_theme_constant_override("separation", 10)
	tank_tide_box.visible = false
	c2.add_child(tank_tide_box)
	tank_tide_btn = ThemeUI.make_button(tank_tide_box, "退潮", func() -> void:
		if world: world._toggle_tidal_test()
		sync_from_world()
	, "primary", 13)
	tank_tide_auto = CheckButton.new()
	tank_tide_auto.text = "自动涨落"
	tank_tide_auto.toggled.connect(func(on: bool) -> void:
		if world and world.tidal_tank:
			world.tidal_tank.auto_cycle = on
	)
	tank_tide_box.add_child(tank_tide_auto)

	# Column 3: Tank Dimensions
	var c3 := VBoxContainer.new()
	c3.add_theme_constant_override("separation", 8)
	c3.size_flags_horizontal = SIZE_EXPAND_FILL
	c3.size_flags_vertical = SIZE_SHRINK_CENTER
	cols.add_child(c3)
	tank_size_lbl = ThemeUI.make_label(c3, "尺寸   3.2 × 1.8 × 1.45 m", 13, ThemeUI.INK_SOFT)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	c3.add_child(srow)
	sl_tank_w = _make_dim_slider(srow, "宽", 1.8, 5.0, 0.2, 3.2)
	sl_tank_d = _make_dim_slider(srow, "深", 1.0, 3.0, 0.1, 1.8)
	sl_tank_h = _make_dim_slider(srow, "高", 0.65, 1.65, 0.05, 1.45)
	var on_dim := func(_v: float) -> void:
		if designer == null: return
		designer.sand.sand_w = sl_tank_w.value
		designer.sand.sand_d = sl_tank_d.value
		designer.tank_h = sl_tank_h.value
		designer._rebuild_footprint_grid()
		designer._rebuild_sand_geometry()
		tank_size_lbl.text = "尺寸   %.1f × %.1f × %.2f m" % [sl_tank_w.value, sl_tank_d.value, sl_tank_h.value]
		if world and world.has_method("_fit_tank_to_sand"):
			world._fit_tank_to_sand()
			world._update_camera_transform()
	sl_tank_w.value_changed.connect(on_dim)
	sl_tank_d.value_changed.connect(on_dim)
	sl_tank_h.value_changed.connect(on_dim)
	return page


func _make_dim_slider(parent: Control, lbl_text: String, lo: float, hi: float, st: float, val: float) -> HSlider:
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 4)
	parent.add_child(vb)
	ThemeUI.make_label(vb, lbl_text, 12, ThemeUI.INK_MUTED)
	var sl := HSlider.new()
	sl.min_value = lo; sl.max_value = hi; sl.step = st; sl.value = val
	vb.add_child(sl)
	return sl


func _switch_tank_mode(idx: int) -> void:
	if designer == null:
		return
	if idx == 0:
		designer.start_blank_empty_scene()
	elif idx == 1:
		designer.restore_default_scene()
	else:
		designer.start_tidal_tank_scene()
	sync_from_world()
	refresh_edit_panel()


# -----------------------------------------------------------------------------
# Public Lifecycle & Sync
# -----------------------------------------------------------------------------
func open_on_tab(tab_id: String = "livestock") -> void:
	is_open = true
	show()
	select_tab(tab_id)


func close_dock() -> void:
	if not is_open:
		return
	is_open = false
	hide()


func select_tab(tab_id: String) -> void:
	active_tab = tab_id
	var needs_wb := false
	for td in TABS:
		var is_cur: bool = td.id == tab_id
		if tab_buttons.has(td.id):
			tab_buttons[td.id].set_pressed_no_signal(is_cur)
		if page_nodes.has(td.id):
			page_nodes[td.id].visible = is_cur
		if is_cur:
			needs_wb = td.workbench
	undo_btn.visible = needs_wb

	if tab_id == "livestock":
		hint_label.text = "点卡片上的 + 直接投放入缸，实时观赏"
		if designer:
			designer._highlight(null)
			designer._select_tool(-1)
		refresh_bio_counts()
	elif tab_id == "scenery":
		hint_label.text = "点击砂面直接放置 · 放完可直接拖坐标轴微调"
		if designer:
			designer._highlight(null)
		_rebuild_scenery_cards()
	elif tab_id == "sand":
		hint_label.text = "在砂面左键拖拽雕刻地形 · 右键旋转视角"
		if designer:
			designer._highlight(null)
			designer._select_tool(0)
		sync_from_world()
	elif tab_id == "edit":
		hint_label.text = "左键点选物件，拖 3D 坐标轴调位置/旋转/缩放 · 右键旋转视角"
		if designer:
			designer._select_tool(5)
		refresh_edit_panel()
	elif tab_id == "tank":
		hint_label.text = "切换鱼缸类型、过滤水流与尺寸 · 左键拖拽可旋转观察"
		if designer:
			designer._highlight(null)
			designer._select_tool(-1)
		sync_from_world()

	tab_changed.emit(tab_id, needs_wb)


func sync_from_world() -> void:
	if designer == null:
		return
	for i in range(substrate_btns.size()):
		substrate_btns[i].set_pressed_no_signal(i == designer.substrate_type)
	for i in range(tank_mode_btns.size()):
		tank_mode_btns[i].set_pressed_no_signal(i == designer.tank_mode)
	var fmode: int = world.filter_sys.mode if (world and world.filter_sys) else 0
	for i in range(filter_mode_btns.size()):
		filter_mode_btns[i].set_pressed_no_signal(i == fmode)
	if sl_tank_w:
		sl_tank_w.set_value_no_signal(designer.sand.sand_w)
		sl_tank_d.set_value_no_signal(designer.sand.sand_d)
		sl_tank_h.set_value_no_signal(designer.tank_h)
		tank_size_lbl.text = "尺寸   %.1f × %.1f × %.2f m" % [designer.sand.sand_w, designer.sand.sand_d, designer.tank_h]
		var can_resize: bool = int(designer.tank_mode) != 2
		sl_tank_w.editable = can_resize
		sl_tank_d.editable = can_resize
		sl_tank_h.editable = can_resize
	if tank_tide_box:
		var is_tidal: bool = int(designer.tank_mode) == 2
		tank_tide_box.visible = is_tidal
		if is_tidal and world and world.tidal_tank:
			tank_tide_btn.text = "涨潮" if world.tidal_tank.target_tide <= 0.5 else "退潮"
			tank_tide_auto.set_pressed_no_signal(world.tidal_tank.auto_cycle)
	if tank_load_btn and designer.load_save_btn:
		tank_load_btn.disabled = designer.load_save_btn.disabled
	refresh_bio_counts()


func covers_point(pos: Vector2) -> bool:
	if not visible or dock_panel == null:
		return false
	return dock_panel.get_global_rect().has_point(pos)
