extends Control

const Pack = preload("res://scripts/freshwater_fish_pack.gd")
const MarinePack = preload("res://scripts/marine_fish_pack.gd")
const Collection = preload("res://scripts/fish_collection.gd")
const Ray = preload("res://scripts/sand_ray.gd")
const Species = preload("res://scripts/ai/species.gd")
const MINT := Color("74e9cf")
const DIM := Color("9fbec9")
const INK := Color("e7f7fa")
const CLASSICS := {"clownfish":"小丑鱼","guppy":"孔雀鱼","tetra":"霓虹灯鱼","angelfish":"神仙鱼","goldfish":"琉金金鱼","betta":"斗鱼","bluetang":"蓝吊","yellowtang":"黄吊","discus":"七彩神仙","koicarp":"锦鲤"}
const Coral = preload("res://scripts/coral_anemone_pack.gd")
const DwarfBabyTears = preload("res://scripts/dwarf_baby_tears.gd")
const Designer = preload("res://scripts/aquascape_designer.gd")
const ThemeUI = preload("res://scripts/ui/ui_theme.gd")
const INVERTEBRATES := {
	"cherry_shrimp":"极火樱花虾", "crystal_shrimp":"水晶红白虾", "blue_bolt_shrimp":"蓝金刚虾",
	"fiddler_crab":"招潮蟹", "vampire_crab":"吸血鬼蟹", "pom_pom_crab":"拳击蟹",
	"nerite_snail":"斑马螺", "mystery_snail":"黄金苹果螺", "assassin_snail":"杀手螺"
}
const EXOTICS := {"moon_jelly":"月光水母", "axolotl":"六角恐龙", "reef_starfish":"朱红海星", "garden_eel":"斑点花园鳗"}
# Default stage pose per critter: [heading, tilt].
const POSES := {
	"manta_ray":[2.78,0.99], "green_sea_turtle":[2.52,0.82], "hammerhead_shark":[2.05,0.67],
	"dumbo_octopus":[2.86,0.16], "vampire_squid":[2.73,0.19], "lionfish":[2.25,0.22],
	"anglerfish":[2.06,0.08], "nautilus":[1.89,0.13], "boxfish":[2.08,0.19],
	"crab":[-0.47,0.44], "shrimp":[-1.13,0.40], "snail":[-1.08,0.22],
	"moon_jelly":[0.0,0.16], "axolotl":[-1.15,0.30], "reef_starfish":[0.0,0.92], "garden_eel":[-0.28,0.19],
}
var styles := preload("res://scripts/model_styles.gd").new()
var categories := {}
var plants := {}
var colonies := {}
var category_group := "全部"
var category_chips := {}
var fine: Button
var low: Button
var world
var names := CLASSICS.duplicate()
var ids: Array = []
var selected := ""
var buttons := {}
var scroll := ScrollContainer.new()
var search := LineEdit.new()
var title := Label.new()
var caption := Label.new()
var status := Label.new()
var counter := Label.new()
var spin: Button
var still: Button
var critter_clock := 0.0
var stage := SubViewportContainer.new()
var view := SubViewport.new()
var camera := Camera3D.new()
var pivot := Node3D.new()
var model: Node3D
var clock := 0.0
var heading := 0.0
var tilt := 0.0
var zoom := 1.0
var frame_height := 1.04
var last_paused := false
var last_disabled := false
var active := false

func _style(color: Color, radius := 10) -> StyleBoxFlat:
	var bg := StyleBoxFlat.new()
	bg.bg_color = color
	bg.set_corner_radius_all(radius)
	bg.content_margin_left = 14
	bg.content_margin_right = 14
	return bg

func _label(parent: Node, item: Label, text: String, font_size: int, color: Color) -> Label:
	parent.add_child(item)
	item.text = text
	item.add_theme_font_size_override("font_size",font_size)
	item.add_theme_color_override("font_color",color)
	return item

func _row(parent: Node) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",10)
	parent.add_child(row)
	return row

func _space(parent: Node) -> void:
	var c := Control.new()
	c.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(c)

func _button(parent: Control, text: String, callback: Callable, primary := false) -> Button:
	var b := Button.new()
	parent.add_child(b)
	b.text = text
	b.focus_mode = FOCUS_NONE
	b.custom_minimum_size.y = 40
	b.add_theme_font_size_override("font_size",16)
	for mode in ["normal","hover","pressed","hover_pressed","disabled"]:
		var col := Color("183848") if mode == "normal" else Color("27586a")
		if primary: col = MINT if mode == "normal" else MINT.lightened(0.18)
		if mode == "disabled": col = Color("162f3c")
		b.add_theme_stylebox_override(mode,_style(col))
		if mode != "disabled": b.add_theme_color_override("font_"+mode+"_color",Color("07262b") if primary else INK)
	b.add_theme_color_override("font_color",Color("07262b") if primary else INK)
	b.pressed.connect(callback)
	return b

func setup(host) -> void:
	world = host
	theme = ThemeUI.build_theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	last_paused = get_tree().paused
	last_disabled = get_viewport().disable_3d
	get_tree().paused = true
	get_viewport().disable_3d = true
	active = true
	for entry in Collection.ENTRIES: names[entry[0]] = entry[1]
	for entry in Pack.ENTRIES: names[entry.id] = entry.name
	names["pleco"] = "胡子异形"
	names["ray"] = "魟鱼"
	styles.detailed = world.styles.detailed
	for id in names: categories[id] = "鱼类"
	for entry: Dictionary in MarinePack.ENTRIES:
		var mid: String = String(entry["id"])
		names[mid] = String(entry["name"])
		categories[mid] = "海洋生物"
	for id in INVERTEBRATES:
		names[id] = INVERTEBRATES[id]
		categories[id] = "虾蟹螺"
	if world.exotic_fauna:
		for id in EXOTICS:
			names[id] = EXOTICS[id]
			categories[id] = "奇趣生物"
	for entry in Designer.PLANT_ASSETS:
		var id: String = entry.coral_kind if entry.has("coral_kind") else (entry.plant_kind if entry.has("plant_kind") else entry.path.get_file().get_basename().trim_prefix("detail_"))
		names[id] = entry.name.get_slice(" ",0)
		categories[id] = "珊瑚与海葵" if entry.has("coral_kind") else "水草"
		plants[id] = entry
	names["reef"] = "珊瑚组合"
	categories["reef"] = "珊瑚与海葵"
	plants["reef"] = {"path":"res://assets/models/aquascape_corals.glb","sway":0.0}
	ids = names.keys()
	var bg := ColorRect.new()
	bg.color = Color("081923")
	add_child(bg)
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var outer := MarginContainer.new()
	add_child(outer)
	outer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for edge in ["top","bottom","left","right"]: outer.add_theme_constant_override("margin_"+edge,28)
	var body := _row(outer)
	body.add_theme_constant_override("separation",26)
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 296
	side.add_theme_constant_override("separation",12)
	body.add_child(side)
	var head := _row(side)
	_label(head,Label.new(),"生物与造景图鉴",22,INK)
	_space(head)
	_label(head,counter,"%d 种" % ids.size(),14,MINT)
	side.add_child(search)
	search.placeholder_text = "搜索名称…"
	search.clear_button_enabled = true
	search.custom_minimum_size.y = 40
	search.text_changed.connect(_filter)
	var chip_flow := HFlowContainer.new()
	chip_flow.add_theme_constant_override("h_separation", 8)
	chip_flow.add_theme_constant_override("v_separation", 8)
	side.add_child(chip_flow)
	category_chips.clear()
	for grp in ["全部","鱼类","海洋生物","虾蟹螺","奇趣生物","珊瑚与海葵","水草"]:
		var gname: String = grp
		var cb := ThemeUI.make_button(chip_flow, gname, _set_category.bind(gname), "chip", 13)
		cb.toggle_mode = true
		cb.button_pressed = (gname == category_group)
		category_chips[gname] = cb
	side.add_child(scroll)
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	scroll.add_child(list)
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",4)
	for id in ids:
		var b := _button(list,"",_select.bind(id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 44
		b.toggle_mode = true
		b.add_theme_stylebox_override("normal",_style(Color("0e2531")))
		b.add_theme_stylebox_override("pressed",_style(Color("175356")))
		b.add_theme_color_override("font_pressed_color",MINT)
		buttons[id] = b
	_update_list()
	var main := VBoxContainer.new()
	main.size_flags_horizontal = SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation",12)
	body.add_child(main)
	var bar := _row(main)
	_label(bar,Label.new(),"3D 观察台",19,MINT)
	_space(bar)
	var group := ButtonGroup.new()
	low = _button(bar,"低模",_set_detail.bind(false))
	fine = _button(bar,"精细",_set_detail.bind(true))
	for b in [low,fine]:
		b.toggle_mode = true
		b.button_group = group
		b.tooltip_text = "仅切换展台风格（V）"
		for state in ["pressed","hover_pressed"]:
			b.add_theme_stylebox_override(state,_style(MINT))
			b.add_theme_color_override("font_"+state+"_color",Color("07262b"))
	(fine if styles.detailed else low).button_pressed = true
	_space(bar)
	_button(bar,"返回鱼缸  Esc",close)
	_build_stage(main)
	var tools := _row(main)
	spin = _button(tools,"自动旋转",func(): pass)
	spin.toggle_mode = true
	still = _button(tools,"静止观察",func(): spin.button_pressed = false)
	still.toggle_mode = true
	_button(tools,"复位  R",_reset)
	_label(tools,status,"",14,DIM)
	status.size_flags_horizontal = SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.clip_text = true
	_button(tools,"上一种",_cycle.bind(-1))
	_button(tools,"下一种",_cycle.bind(1))
	_select(ids[0])

func _build_stage(parent: Control) -> void:
	var base := Panel.new()
	base.size_flags_vertical = SIZE_EXPAND_FILL
	base.clip_contents = true
	parent.add_child(base)
	var background := ColorRect.new()
	base.add_child(background)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """shader_type canvas_item;
	void fragment(){
		vec2 pt = UV - vec2(0.5,0.45);
		vec3 c = mix(vec3(0.035,0.105,0.175),vec3(0.09,0.39,0.47),exp(-5.0*dot(pt,pt)));
		c += vec3(0.05,0.15,0.16)*exp(-3.7*length(UV-vec2(0.30,0.01)));
		float r = length((UV-vec2(0.5,0.78))*vec2(1.,4.8));
		c += vec3(.11,.40,.41)*(.12*exp(-260.*abs(r-.31))+.08*exp(-190.*abs(r-.34)));
		c *= 1.0-.2*exp(-60.*r*r);
		COLOR=vec4(c,1.0);
	}"""
	background.material = mat
	base.add_child(stage)
	stage.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	stage.stretch = true
	stage.mouse_filter = MOUSE_FILTER_STOP
	stage.gui_input.connect(_gesture)
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	stage.add_child(view)
	view.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.z = 4
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e4f7ff")
	env.ambient_light_energy = 0.39
	camera.environment = env
	view.add_child(pivot)
	pivot.rotation_order = EULER_ORDER_XYZ
	for side in [-1,1]:
		var key := DirectionalLight3D.new()
		key.rotation_degrees = Vector3(-32,side*44,0)
		key.light_energy = 0.64 if side == -1 else 0.24
		view.add_child(key)
	_label(base,title,"",30,INK)
	title.position = Vector2(24,18)
	_label(base,caption,"",15,MINT)
	caption.position = Vector2(26,63)
	var hint := _label(base,Label.new(),"拖动或双指滑动旋转   ·   捏合或滚轮缩放   ·   Shift 平移",14,DIM)
	hint.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM)
	hint.position.y -= 16
	for item in [title,caption,hint]: item.mouse_filter = MOUSE_FILTER_IGNORE
	stage.resized.connect(_fit)

func _update_list() -> void:
	for id in ids:
		var n: int = world.stock_count(id) if categories[id] in ["鱼类","海洋生物","虾蟹螺","奇趣生物"] else 0
		buttons[id].text = "%02d  %s  (%d)" % [ids.find(id)+1,names[id],n] if n > 0 else "%02d  %s" % [ids.find(id)+1,names[id]]

func _set_category(group: String) -> void:
	category_group = group
	for k in category_chips:
		category_chips[k].set_pressed_no_signal(k == group)
	_filter(search.text)

func inspect(id: String) -> void:
	if not buttons.has(id): return
	_select(id)
	_set_category(categories[id])
	# Wait for the list to reflow after hiding other categories.
	get_tree().process_frame.connect(scroll.ensure_control_visible.bind(buttons[id]), CONNECT_ONE_SHOT)

func _filter(text: String) -> void:
	var matches := 0
	for id in ids:
		var ok: bool = text.strip_edges().is_empty() or text.strip_edges() in names[id] or text.strip_edges().to_lower() in id
		ok = ok and (category_group == "全部" or categories[id] == category_group)
		buttons[id].visible = ok
		if ok: matches += 1
	counter.text = "%d 种" % matches
	scroll.scroll_vertical = 0
	if matches == 0:
		status.text = "没有匹配条目，请修改搜索词"
	elif not buttons[selected].visible:
		_cycle(1)
	else:
		_change(0)

func _cycle(step: int) -> void:
	for n in range(1,ids.size()+1):
		var id: String = ids[posmod(ids.find(selected)+step*n,ids.size())]
		if buttons[id].visible:
			_select(id)
			scroll.ensure_control_visible(buttons[id])
			return

func _select(id: String) -> void:
	selected = id
	critter_clock = 0.0
	still.visible = MarinePack.has_species(id) or id.ends_with("_shrimp") or id.ends_with("_crab") or id.ends_with("_snail")
	for key in buttons: buttons[key].set_pressed_no_signal(key == id)
	_build_model()
	_change(0)
	_reset()

func _set_detail(value: bool) -> void:
	if styles.detailed == value: return
	styles.detailed = value
	(fine if value else low).button_pressed = true
	_build_model()
	_fit()

# Keep procedural rigs and their materials separate from the live tank.
func _critter(id: String) -> Node3D:
	var kind: String = world.CRITTER_GROUPS[id]
	if not colonies.has(kind):
		var script: Script = {"shrimp":world.ShrimpColony,"crab":world.CrabColony,"snail":world.BottomCritters,"exotic":world.ExoticFaunaPack}[kind]
		var colony = script.new()
		view.add_child(colony)
		colony.setup(world,world.shader_caustics,styles.detailed)
		colony.hide()
		colonies[kind] = colony
	var source = colonies[kind]
	source.set_detailed(styles.detailed)
	if source.has_method("build_preview"):
		var built = source.build_preview(id,styles.detailed)
		if built is Node3D:
			if built.get_parent(): built.get_parent().remove_child(built)
			built.show()
			return built
	var rig: Node3D
	if id == "pleco":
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
		push_warning("No preview rig for " + id)
		return Node3D.new()
	var copy := rig.duplicate(0) as Node3D
	copy.transform = Transform3D.IDENTITY
	copy.show()
	return copy

func _build_model() -> void:
	var id := selected
	if model:
		model.hide()
		model.queue_free()
	model = Node3D.new()
	pivot.add_child(model)
	var asset: Node3D
	if world.CRITTER_GROUPS.has(id):
		asset = _critter(id)
	elif id in plants:
		var entry: Dictionary = plants[id]
		if entry.has("coral_kind"):
			asset = Coral.build(id,styles.detailed)
		elif entry.has("plant_kind"):
			asset = DwarfBabyTears.build(styles.detailed)
			world._apply_caustics_recursive(asset,entry.sway,0.68,false)
		else:
			asset = load(entry.path).instantiate()
			world._apply_caustics_recursive(asset,entry.sway,0.68,false)
			styles.apply(asset,"plant")
	elif id == "ray":
		asset = Ray.new()
		asset.set_detailed(styles.detailed)
	else:
		var spec: Dictionary = world.stock_specs[id]
		if spec.scene:
			asset = spec.scene.instantiate()
			world._setup_fish_materials(asset,spec.freq,spec.amp,0.5,spec.emit,false)
			styles.apply(asset,"fish")
		else:
			asset = MarinePack.build(id,styles.detailed) if MarinePack.has_species(id) else Pack.build(id,styles.detailed)
	model.add_child(asset)
	if MarinePack.has_species(id):
		asset.get_node("FishMesh").set_instance_shader_parameter("pose_time", critter_clock)
	if id == "ray":
		asset.ray_material.set_shader_parameter("limits",Vector2(5,5))
		asset.ray_material.set_shader_parameter("lift",0.065)
		asset.ray_material.set_shader_parameter("effort",0.35)
	var meshes := asset.find_children("*","MeshInstance3D",true,false)
	if asset is MeshInstance3D: meshes.append(asset)
	var box := AABB()
	var first := true
	for mesh in meshes:
		var bounds: AABB = model.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		box = bounds if first else box.merge(bounds)
		first = false
	model.scale = Vector3.ONE / maxf(0.001,box.size[box.size.max_axis_index()])
	frame_height = maxf(1.04,box.size.y * model.scale.x * 1.42)
	if still.visible:
		# Leave room for the diagonal span of legs and antennae during rotation.
		frame_height = maxf(frame_height, 1.18)
	model.position = -box.get_center() * model.scale.x
	if id == "ray": model.position.y -= 0.065 * model.scale.x
	title.text = names[id]
	_refresh_caption()

func _refresh_caption() -> void:
	if selected.is_empty(): return
	var id := selected
	caption.text = "NO. %02d    /    %02d       %s" % [ids.find(id)+1,ids.size(),categories[id]]
	if _releasable(): caption.text += "   ·   缸内 %d %s" % [world.stock_count(id),_unit()]
	var diet_summary := ""
	if Species.SPECIES_PROFILES.has(id):
		diet_summary = Species.format_diet_summary(Species.get_profile(id))
	elif Species.CRITTER_PROFILES.has(id):
		diet_summary = Species.format_diet_summary(Species.get_critter_profile(id))
	if not diet_summary.is_empty():
		caption.text += "   ·   食性: %s" % diet_summary
	if MarinePack.has_species(id):
		var me: Dictionary = MarinePack.get_entry(id)
		caption.text += "   ·   %s · %s" % [MarinePack.biome_name(int(me.get("biome", 0))), String(me.get("bio_desc", ""))]

func _releasable() -> bool:
	return categories[selected] in ["鱼类","海洋生物","虾蟹螺","奇趣生物"]

func _unit() -> String:
	if selected in ["green_sea_turtle", "vampire_squid", "dumbo_octopus", "nautilus"]: return "只"
	return "尾" if categories[selected] in ["鱼类","海洋生物"] or selected.ends_with("_shrimp") or selected == "axolotl" else "只"

func _change(_delta: int) -> void:
	if selected.is_empty():
		return
	if _releasable():
		var stock: int = world.stock_count(selected)
		status.text = "当前缸内 %d %s  ·  可在「布置鱼缸 → 生物」中投放或调整" % [stock, _unit()]
	else:
		status.text = "可在「布置鱼缸 → 造景」中摆放" if (selected in plants and selected != "reef") else "缸内预设造景组合  ·  仅供观察"

func _reset() -> void:
	spin.button_pressed = false
	heading = -PI/2 if selected in ["pleco","ray"] else PI/2
	if MarinePack.has_species(selected): heading = 1.78
	tilt = 0.84 if selected == "ray" else 0.11
	if selected in plants:
		heading = -0.28
		tilt = 0.34
	elif POSES.has(selected):
		heading = POSES[selected][0]
		tilt = POSES[selected][1]
	elif world.CRITTER_GROUPS.has(selected) and selected != "pleco":
		var pose: Array = POSES[world.CRITTER_GROUPS[selected]]
		heading = pose[0]
		tilt = pose[1]
	zoom = 1.0
	camera.position = Vector3(0,0,4)
	_fit()

func _fit() -> void:
	var ratio := stage.size.x/maxf(stage.size.y,1.0)
	camera.size = maxf(frame_height,1.42/maxf(0.01,ratio))/zoom
	pivot.rotation = Vector3(tilt,heading,0)

func _gesture(event: InputEvent) -> void:
	var d := Vector2.ZERO
	if event is InputEventMagnifyGesture:
		zoom *= event.factor
	elif event is InputEventPanGesture:
		d = event.delta * 3.0
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		d = event.relative
	elif event is InputEventMouseButton and event.pressed:
		if event.double_click: _reset()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP: zoom *= 1.12
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: zoom /= 1.12
	else: return
	if d != Vector2.ZERO:
		if event.shift_pressed:
			var units := camera.size / maxf(stage.size.y,1.0)
			camera.position.x = clampf(camera.position.x-d.x*units,-0.6,0.6)
			camera.position.y = clampf(camera.position.y+d.y*units,-0.6,0.6)
		else:
			spin.button_pressed = false
			heading += d.x*0.009
			tilt = clampf(tilt+d.y*0.009,-1.5,1.5)
	zoom = clampf(zoom,0.6,4.0)
	_fit()
	accept_event()

func _input(event: InputEvent) -> void:
	if not active or not event is InputEventKey or not event.pressed: return
	if event.keycode == KEY_ESCAPE:
		close()
	elif search.has_focus(): return
	elif event.keycode == KEY_V and not event.echo: _set_detail(not styles.detailed)
	elif event.keycode == KEY_R: _reset()
	elif event.keycode in [KEY_LEFT,KEY_RIGHT]: _cycle(1 if event.keycode == KEY_RIGHT else -1)
	else: return
	get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	clock += delta
	if spin and spin.button_pressed:
		heading += delta*0.55
		_fit()
	if model == null or model.get_child_count() == 0:
		return
	var asset: Node = model.get_child(0)
	if selected == "ray":
		asset.ray_material.set_shader_parameter("clock",clock)
		asset.ray_material.set_shader_parameter("beat",clock*5.0)
	elif MarinePack.has_species(selected):
		if not still.button_pressed: critter_clock += delta
		asset.get_node("FishMesh").set_instance_shader_parameter("pose_time", critter_clock)
	elif world != null and world.CRITTER_GROUPS.has(selected):
		var kind: String = world.CRITTER_GROUPS[selected]
		if colonies.has(kind):
			var source = colonies[kind]
			if source.has_method("animate_preview"):
				if still.visible:
					if not still.button_pressed: critter_clock += delta
					source.animate_preview(asset, selected, critter_clock)
				else:
					source.animate_preview(asset, selected, clock)

func close() -> void:
	if not active: return
	active = false
	get_viewport().disable_3d = last_disabled
	get_tree().paused = last_paused
	world.showroom = null
	hide()
	queue_free()
