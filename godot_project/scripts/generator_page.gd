extends PanelContainer

const Template = preload("res://scripts/scenery_template.gd")
const ThemeUI = preload("res://scripts/ui/ui_theme.gd")
signal closed(result: Template, tool: int)
const INK := Color("eaf4f5")
const DIM := Color("a0b8c3")
const MINT := Color("67e3ce")
const PRESETS := {
	1: [["溪石", 316, 0.36, 0.52], ["主石", 101, 0.55, 1.0], ["峰石", 874, 0.64, 1.76]],
	2: [["疏枝", 853, 0.79, 0.42, 3], ["横展", 202, 0.76, 0.87, 5], ["高冠", 374, 1.14, 0.58, 7]],
}
var styles := preload("res://scripts/model_styles.gd").new()
var draft: Template
var plants := []
var replacing := false
var direct_place := false
var library := preload("res://scripts/scenery_library.gd").new()
var previous_assets := {}
var previous_names := {}
var tool := 1
var guide := Control.new()
var point_index := 2
var moving := false
var fork_drag := false
var fork_button: Button
var cap_button: Button
var cap_panel: VBoxContainer
var cap_sliders: Array[HSlider] = []
var cap_labels: Array[Label] = []
var panning := false
var info: Label
var mark: Button
var remove_point: Button
var tip: Label
var stage := SubViewportContainer.new()
var view := SubViewport.new()
var model := MeshInstance3D.new()
var camera := Camera3D.new()
var orbit := Node3D.new()
var controls := VBoxContainer.new()
var details := Label.new()
var headline := Label.new()
var seed_edit: SpinBox
var tabs: Array[Button] = []
var rotate: Button
var apply_button: Button
var back_button: Button
var side := PanelContainer.new()
var zoom := 1.0
var extent := 1.0
var framing := 1.0
var dragging := false

func _style(bg: Color, pad: int, radius: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s

func _label(parent: Control, value: String, pixels := 15, color := INK) -> Label:
	var l := Label.new()
	l.text = value
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", pixels)
	parent.add_child(l)
	return l

func _button(parent: Control, title: String, action: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size.y = 38
	b.add_theme_font_size_override("font_size", 15)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var bg := Color("223645") if state == "normal" else Color("304c5b")
		if primary or state.ends_with("pressed"):
			bg = MINT.lightened(0.15) if state == "hover" else MINT
		b.add_theme_stylebox_override(state, _style(bg, 9, 7))
		b.add_theme_color_override("font_"+state+"_color", Color("09222a") if bg.g > 0.6 else INK)
	b.add_theme_color_override("font_color", Color("09222a") if primary else INK)
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func _row(parent: Control, space := 10) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", space)
	parent.add_child(row)
	return row

func _ready() -> void:
	hide()
	theme = ThemeUI.build_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_stylebox_override("panel", _style(Color("0c1822"), 0))
	mouse_filter = Control.MOUSE_FILTER_STOP
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 1)
	add_child(stack)
	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel", _style(Color("11212d"), 14))
	stack.add_child(header)
	var bar := _row(header, 14)
	back_button = _button(bar, "‹  返回造景", cancel)
	_label(bar, "程序化生成器", 21).size_flags_horizontal = SIZE_EXPAND_FILL
	_button(bar,"保存资产",library.open.bind(true))
	_button(bar,"我的资产",library.open.bind(false))
	styles.add_button(bar,self)
	for i in [1, 2]:
		var tab := _button(bar, "青龙石" if i == 1 else "盆景沉木", _switch.bind(i))
		tab.toggle_mode = true
		tab.custom_minimum_size.x = 106
		tabs.append(tab)
	var content := _row(stack, 1)
	content.size_flags_vertical = SIZE_EXPAND_FILL
	var left := VBoxContainer.new()
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	content.add_child(left)
	var frame := Control.new()
	frame.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(frame)
	frame.add_child(stage)
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.stretch = true
	stage.gui_input.connect(_orbit_input)
	stage.resized.connect(_fit)
	stage.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_build_stage()
	frame.add_child(guide)
	guide.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide.draw.connect(_draw_path)
	frame.add_child(headline)
	headline.position = Vector2(24, 20)
	headline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	headline.add_theme_font_size_override("font_size", 19)
	headline.add_theme_color_override("font_color", INK)
	frame.add_child(details)
	details.position = Vector2(24, 54)
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_theme_font_size_override("font_size", 14)
	details.add_theme_color_override("font_color", DIM)
	var footer := PanelContainer.new()
	footer.add_theme_stylebox_override("panel", _style(Color("11212d"), 12))
	left.add_child(footer)
	var footer_row := _row(footer)
	tip = _label(footer_row, "拖动旋转   ·   滚轮缩放", 14, DIM)
	tip.size_flags_horizontal = SIZE_EXPAND_FILL
	tip.clip_text = true
	rotate = _button(footer_row, "自动旋转", func(): dragging = false)
	rotate.toggle_mode = true
	_button(footer_row, "看全", _frame_all)
	_button(footer_row, "重置视角", _reset_view)
	content.add_child(side)
	side.add_theme_stylebox_override("panel", _style(Color("142532"), 20))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	side.add_child(column)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(scroll)
	controls.size_flags_horizontal = SIZE_EXPAND_FILL
	controls.add_theme_constant_override("separation", 15)
	scroll.add_child(controls)
	apply_button = _button(column, "使用此模型，返回放置  →", _commit, true)
	apply_button.custom_minimum_size.y = 48
	resized.connect(_resize_panel)
	_resize_panel()
	add_child(library)
	library.setup(self)

func _resize_panel() -> void:
	side.custom_minimum_size.x = clampf(size.x * 0.28, 292, 380)

func _build_stage() -> void:
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	stage.add_child(view)
	view.gui_disable_input = true
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("192f3c")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d8eaff")
	env.ambient_light_energy = 0.32
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	environment.environment = env
	view.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52, -32, 0)
	light.light_energy = 0.94
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 12.0
	light.shadow_blur = 2.0
	view.add_child(light)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-24, 143, 0)
	rim.light_color = Color("b2fff4")
	rim.light_energy = 0.55
	view.add_child(rim)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80,80)
	floor_mesh.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/generator_grid.gdshader")
	floor_mesh.material_override = mat
	floor_mesh.position.y = -0.002
	view.add_child(floor_mesh)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/underwater_caustics.gdshader")
	material.set_shader_parameter("water_level",-10.)
	material.set_shader_parameter("albedo_scale",.62)
	model.material_override = material
	view.add_child(model)
	view.add_child(orbit)
	orbit.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.z = 5.0
	camera.current = true

func open(source: Template, index: int) -> void:
	direct_place=false
	previous_assets=library.current.duplicate()
	previous_names=library.names.duplicate()
	draft = source.duplicate(true) as Template
	show()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_switch(index)

func _switch(index: int) -> void:
	tool = index
	apply_button.text="应用到选中物件" if replacing else "使用此模型，返回放置  →"
	for i in range(2):
		tabs[i].visible=not replacing
		tabs[i].set_pressed_no_signal(i+1 == tool)
	_controls()
	_refresh()
	_reset_view()

func _controls() -> void:
	moving = false
	fork_drag = false
	panning = false
	apply_button.disabled = false
	for child in controls.get_children():
		controls.remove_child(child)
		child.queue_free()
	guide.visible = _editing_wood()
	tip.text = "中键平移 · 滚轮缩放 · 右键旋转"
	stage.tooltip_text="中键或 Shift + 左键平移，滚轮缩放，右键旋转"
	if tool==3:
		_label(controls,"植物与珊瑚",18)
		var pflow := HFlowContainer.new()
		pflow.add_theme_constant_override("h_separation", 8)
		pflow.add_theme_constant_override("v_separation", 8)
		controls.add_child(pflow)
		var pbtns: Array[Button] = []
		for i in range(plants.size()):
			var idx := i
			var cname: String = String(plants[i].name).get_slice(" ", 0)
			var pb := ThemeUI.make_button(pflow, cname, func() -> void:
				draft.plant_index = idx
				for j in range(pbtns.size()): pbtns[j].set_pressed_no_signal(j == idx)
				_refresh()
				_frame_all()
			, "chip", 13)
			pb.toggle_mode = true
			pb.button_pressed = (idx == draft.plant_index)
			pbtns.append(pb)
		_slider("缩放","plant_scale",.3,2.5,.05)
		_slider("摆放朝向","plant_yaw",0,360,1)
		return
	_label(controls, "形态预设", 18)
	var presets := _row(controls, 6)
	for data in PRESETS[tool]:
		_button(presets, data[0], _preset.bind(data)).size_flags_horizontal = SIZE_EXPAND_FILL
	_label(controls, "生成种子", 15, DIM)
	var seed_row := _row(controls)
	seed_edit = SpinBox.new()
	seed_edit.min_value = 1
	seed_edit.max_value = 9999
	seed_edit.value = draft.seed_for(tool)
	seed_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	seed_edit.value_changed.connect(_seed_changed)
	seed_row.add_child(seed_edit)
	_button(seed_row, "随机生成", _randomize)
	if _editing_wood():
		point_index = mini(point_index,draft.wood_points.size()-1)
		_label(controls,"空处续接 · 线上插点 · 拖点改形",14,DIM)
		info = _label(controls,"",16,MINT)
		cap_button = _button(controls,"添加莫斯冠",_toggle_cap,true)
		cap_panel = VBoxContainer.new()
		controls.add_child(cap_panel)
		cap_sliders.clear()
		cap_labels.clear()
		for i in range(4):
			var line := _row(cap_panel,5)
			_label(line,["冠幅","厚度","倾角","朝向"][i],14,DIM)
			var slider := HSlider.new()
			slider.min_value=[.06,.025,-85.,0.][i]
			slider.max_value=[.8,.32,85.,360.][i]
			slider.step=.005 if i<2 else 1.
			slider.size_flags_horizontal=SIZE_EXPAND_FILL
			slider.custom_minimum_size.y=27
			line.add_child(slider)
			var label := _label(line,"",14,MINT)
			label.custom_minimum_size.x=58
			cap_sliders.append(slider)
			cap_labels.append(label)
			slider.value_changed.connect(_cap_change.bind(i))
		var actions := _row(controls,5)
		mark = _button(actions,"附着莫斯",_toggle_moss)
		remove_point = _button(actions,"删点",_delete_point)
		fork_button = _button(actions,"生侧枝",_fork)
		var views := _row(controls,6)
		_button(views,"正面",_front)
		_button(views,"俯视",func(): orbit.rotation=Vector3(-PI*.5,0,0); rotate.button_pressed=false)
		_button(views,"重画",_restart)
		_slider("木头粗细","wood_radius",.025,.13,.005," m")
		_slider("莫斯范围","wood_patch",.045,.21,.005," m")
		_slider("整体高度比例","wood_height",.40,1.35,.01)
		_slider("整体展幅比例","wood_spread",.25,1.10,.01)
		_slider("摆放朝向","wood_yaw",0,360,1)
		_sync()
		return
	controls.add_child(HSeparator.new())
	_label(controls,"缸景原石",15,DIM)
	var rflow := HFlowContainer.new()
	rflow.add_theme_constant_override("h_separation", 8)
	rflow.add_theme_constant_override("v_separation", 8)
	controls.add_child(rflow)
	var rnames: Array = Template.ROCK_NAMES.duplicate()
	rnames.append("经典圆石")
	var rbtns: Array[Button] = []
	var cur_form := draft.rock_form if draft.rock_form >= 0 else 5
	for i in range(rnames.size()):
		var idx := i
		var rb := ThemeUI.make_button(rflow, String(rnames[i]), func() -> void:
			draft.rock_form = idx if idx < 5 else -1
			for j in range(rbtns.size()): rbtns[j].set_pressed_no_signal(j == idx)
			_refresh()
			_frame_all()
		, "chip", 13)
		rb.toggle_mode = true
		rb.button_pressed = (idx == cur_form)
		rbtns.append(rb)
	_slider("岩面变化","rock_variation",0.,1.,.01)
	_slider("整体大小", "rock_scale", 0.25, 1.15, 0.01)
	_slider("高耸度", "rock_height_mul", 0.45, 1.85, 0.01)
	_slider("前后厚度", "rock_depth", .45, 1.8, .01)
	_slider("摆放朝向", "rock_yaw", 0, 360, 1)
	_slider("入砂比例","rock_sink",0,.6,.01)
	_slider("边缘堆砂","rock_bank",0,1,.01)
	_button(controls, "恢复默认参数", _defaults)

func _slider(title: String, key: String, low: float, high: float, step: float, unit := "") -> void:
	var group := VBoxContainer.new()
	controls.add_child(group)
	var line := _row(group)
	_label(line, title, 15, DIM).size_flags_horizontal = SIZE_EXPAND_FILL
	var angle := key.ends_with("yaw")
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = rad_to_deg(draft.get(key)) if angle else float(draft.get(key))
	slider.custom_minimum_size.y = 22
	var fmt := "%d°" if angle else ("%d" if step == 1 else "%.2f"+unit)
	var value := _label(line, fmt % slider.value, 15, MINT)
	group.add_child(slider)
	slider.value_changed.connect(func(v):
		value.text = fmt % v
		if angle:
			draft.set(key, deg_to_rad(v))
		elif key in ["wood_height","wood_spread"]:
			var ratio := float(v)/float(draft.get(key))
			var scale_by := Vector3(1,ratio,1) if key=="wood_height" else Vector3(ratio,1,ratio)
			var root := draft.wood_points[0]
			for i in range(1,draft.wood_points.size()):
				draft.wood_points[i]=root+(draft.wood_points[i]-root)*scale_by
			for i in draft.wood_forks:
				draft.wood_forks[i]=draft.wood_forks[i]*scale_by
			draft.set(key,v)
		else:
			draft.set(key, v)
		_refresh()
	)


func _preset(data: Array) -> void:
	_reset_identity()
	if tool == 1:
		draft.rock_form=0 if data[1]==316 else (1 if data[1]==101 else 2)
		draft.rock_variation=.48
		draft.rock_depth=1.
		draft.rock_seed = data[1]
		draft.rock_scale = data[2]
		draft.rock_height_mul = data[3]
	else:
		draft.wood_offsets.clear()
		draft.wood_radius=.075
		draft.wood_patch=.105
		draft.wood_seed = data[1]
		draft.wood_height = data[2]
		draft.wood_spread = data[3]
		draft.wood_branches = data[4]
		draft.seed_points()
		point_index=1
	_controls()
	_refresh()
	_reset_view()

func _defaults() -> void:
	_reset_identity()
	var defaults := Template.new()
	for property in defaults.get_property_list():
		var key := String(property.name)
		if key.begins_with("rock_" if tool == 1 else "wood_"):
			draft.set(key, defaults.get(key))
	_controls()
	_refresh()
	_reset_view()

func _randomize() -> void:
	seed_edit.value = (draft.seed_for(tool) + randi_range(1,9998) - 1) % 9999 + 1

func _seed_changed(value: float) -> void:
	if draft.seed_for(tool)==int(value): return
	_reset_identity()
	if tool == 1:
		draft.rock_seed = int(value)
		if draft.rock_form>=0 and draft.rock_variation==0.:
			draft.rock_variation=.38
			_controls.call_deferred()
	else:
		draft.wood_offsets.clear()
		draft.wood_seed = int(value)
		draft.seed_points()
		point_index=1
		fork_drag=false
		_sync()
	_refresh()
	if tool==2: _frame_all()

func _refresh(keep_view := false) -> void:
	guide.queue_redraw()
	model.scale=Vector3.ONE
	if tool==3:
		var path: String=plants[draft.plant_index].path
		if not styles.detailed: path=path.replace("/detail_","/low_")
		var tree := (load(path) as PackedScene).instantiate()
		model.mesh=tree.find_children("*","MeshInstance3D",true,false)[0].mesh
		tree.free()
		model.material_override.set_shader_parameter("surface_kind",0)
		model.material_override.set_shader_parameter("facet_blend",0. if styles.detailed else 1.)
		model.scale=Vector3.ONE*draft.plant_scale
		model.rotation.y=draft.plant_yaw
		extent=model.get_aabb().size.length()*draft.plant_scale
		if not keep_view:
			orbit.position=model.transform*model.get_aabb().get_center()
			framing=maxf(framing,extent)
		headline.text=plants[draft.plant_index].name
		details.text="缩放 %.2f 倍" % draft.plant_scale
		_fit()
		return
	if _editing_wood() and draft.wood_points.size()<2:
		model.mesh=null
		headline.text="控制点绘制"
		details.text="点击画面添加下一点"
		return
	model.mesh = draft.generate(tool)
	model.material_override.set_shader_parameter("surface_kind",tool if styles.detailed else 0)
	model.material_override.set_shader_parameter("facet_blend",styles.facet_blend("stone" if tool==1 else "wood"))
	if styles.detailed:
		model.mesh = styles.Detail.refine(model.mesh,"stone" if tool == 1 else "wood")
	model.rotation.y = draft.yaw(tool)
	var bounds := model.get_aabb()
	if _editing_wood():
		headline.text="沉木走向   ·   %d 个点" % draft.wood_points.size()
		details.text="选中主枝或侧枝圆点，可添加莫斯冠"
		return
	extent = bounds.size.length()
	if not keep_view:
		orbit.position = model.transform * bounds.get_center()
		framing = maxf(framing, extent * 0.93)
	headline.text = "%s    /    #%04d" % ["青龙石" if tool == 1 else "盆景沉木", draft.seed_for(tool)]
	details.text = "宽 %.2f    高 %.2f    深 %.2f m" % [bounds.size.x, bounds.size.y, bounds.size.z]
	_fit()

func _fit() -> void:
	var aspect := stage.size.x / maxf(stage.size.y, 1.0)
	camera.size = framing * 1.10 / maxf(0.1, minf(aspect, 1.0)) / zoom
	camera.position.z=maxf(5.,camera.size*2.)

func _frame_all() -> void:
	if model.mesh==null:
		_front()
		return
	rotate.button_pressed=false
	var box := model.get_aabb()
	orbit.position=model.transform*box.get_center()
	framing=maxf(.35,box.size.length()*model.scale.x*1.07)
	zoom=1.
	_fit()

func _reset_view() -> void:
	if _editing_wood():
		_front()
		_frame_all()
		return
	orbit.rotation = Vector3(-0.38, -0.38, 0)
	framing = extent
	zoom = 1.0
	rotate.button_pressed = false
	_fit()

func _zoom_at(point: Vector2, factor: float) -> void:
	if factor <= 0.0:
		return
	var before := camera.project_position(point, camera.position.z)
	zoom = clampf(zoom * factor, 0.06, 8.0)
	_fit()
	orbit.position += before - camera.project_position(point, camera.position.z)

func _pan_view(delta: Vector2) -> void:
	orbit.position += camera.global_basis * Vector3(-delta.x, delta.y, 0) * camera.size / maxf(stage.size.y, 1.0)

func _rotate_view(delta: Vector2) -> void:
	orbit.rotation.y -= delta.x * 0.009
	orbit.rotation.x = clampf(orbit.rotation.x - delta.y * 0.007, -1.48, -0.06)

func _orbit_input(event: InputEvent) -> void:
	if event is InputEventPanGesture or event is InputEventMagnifyGesture:
		stage.accept_event()
		if library.visible or moving or dragging or panning:
			return
		rotate.button_pressed = false
		if event is InputEventMagnifyGesture:
			_zoom_at(event.position, event.factor)
		elif event.shift_pressed:
			_pan_view(-event.delta)
		else:
			_rotate_view(-event.delta)
		return
	if event is InputEventMouseButton and (event.button_index==MOUSE_BUTTON_MIDDLE or (event.button_index==MOUSE_BUTTON_LEFT and (event.shift_pressed or panning))):
		panning=event.pressed
		moving=false
		dragging=false
		rotate.button_pressed=false
		stage.accept_event()
		return
	if panning and event is InputEventMouseMotion:
		_pan_view(event.relative)
		stage.accept_event()
		return
	if _editing_wood() and _edit_path(event):
		stage.accept_event()
		return
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			dragging = event.pressed
			rotate.button_pressed = false
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom_at(event.position, 1.13 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0/1.13)
	elif event is InputEventMouseMotion and dragging:
		_rotate_view(event.relative)
	stage.accept_event()

func _process(delta: float) -> void:
	if visible and (_editing_wood()): guide.queue_redraw()
	if visible and rotate.button_pressed:
		orbit.rotation.y += delta * 0.48

func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if library.visible:
			library.dismiss()
			return
		cancel()

func _commit() -> void:
	if tool==1 and draft.wood_points.size()<2:
		draft.wood_points=Template.new().wood_points
		draft.wood_forks.clear()
		draft.wood_caps.clear()
		draft.seed_points()
	if _editing_wood() and draft.wood_points.size()<2: return
	if tool!=3 and seed_edit.get_line_edit().has_focus():
		seed_edit.apply()
	_finish(draft)

func cancel() -> void:
	_finish(null)

func _finish(result: Template) -> void:
	if result==null:
		library.current=previous_assets
		library.names=previous_names
	library.dismiss()
	dragging = false
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	hide()
	closed.emit(result, tool)
	replacing=false
	draft = null

func _editing_wood() -> bool:
	return tool==2 and draft!=null

func _front() -> void:
	orbit.rotation=Vector3(0,draft.wood_yaw,0)
	orbit.position=Basis(Vector3.UP,draft.wood_yaw)*Vector3(.43,.4,0)
	framing=1.26
	zoom=1.
	rotate.button_pressed=false
	_fit()

func _cap_key() -> Vector2i:
	return Vector2i(point_index,int(fork_drag))

func _toggle_cap() -> void:
	var key := _cap_key()
	if draft.wood_caps.has(key): draft.wood_caps.erase(key)
	else: draft.wood_caps[key]=Vector4(.155,.086,0,0)
	_sync()
	_refresh()

func _cap_change(value: float, index: int) -> void:
	var shape: Vector4=draft.wood_caps[_cap_key()]
	shape[index]=value*.5 if index==0 else value
	draft.wood_caps[_cap_key()]=shape
	_sync()
	_refresh()

func _sync() -> void:
	var present := draft.wood_caps.has(_cap_key())
	cap_panel.visible=present
	cap_button.disabled=draft.wood_points.size()<2
	cap_button.text="移除莫斯冠" if present else "＋ 添加莫斯冠"
	if present:
		var shape: Vector4=draft.wood_caps[_cap_key()]
		for i in range(4):
			var value := shape[i]*2. if i==0 else shape[i]
			cap_sliders[i].set_value_no_signal(value)
			cap_labels[i].text=("%.1f cm" % (value*100.)) if i<2 else ("%d°" % value)
	fork_button.text="去侧枝" if draft.wood_forks.has(point_index) else "生侧枝"
	fork_button.disabled=draft.wood_points.size()<2
	var tagged := draft.wood_marks.has(point_index) and draft.wood_moss_enabled
	info.text="选中第 %d 点  ·  %s" % [point_index+1,"莫斯" if tagged else "裸木"]
	if fork_drag: info.text="第 %d 点 · 侧枝尖端" % (point_index+1)
	elif point_index==draft.wood_points.size()-1: info.text="主枝尖端"
	elif present: info.text="第 %d 点 · 莫斯冠" % (point_index+1)
	mark.disabled=fork_drag
	mark.text="移除莫斯" if tagged else "附着莫斯"
	remove_point.disabled=point_index==0 or fork_drag
	apply_button.disabled=draft.wood_points.size()<2
	guide.queue_redraw()

func _restart() -> void:
	_reset_identity()
	fork_drag=false
	draft.wood_caps.clear()
	draft.wood_forks.clear()
	draft.wood_points=PackedVector3Array([Vector3(0,.045,0)])
	draft.wood_marks=PackedInt32Array()
	point_index=0
	_front()
	_sync()
	_refresh()

func _fork() -> void:
	if draft.wood_forks.has(point_index):
		draft.wood_caps.erase(Vector2i(point_index,1))
		draft.wood_forks.erase(point_index)
		fork_drag=false
	else:
		draft.wood_forks[point_index]=Vector3(-.14,.22,.10)
		fork_drag=true
	_sync()
	_refresh()

func _reindex(at: int, delta: int) -> void:
	var caps := {}
	for key in draft.wood_caps:
		if key.x==at and delta<0: continue
		var next: Vector2i=key
		if key.x>=at: next.x+=delta
		caps[next]=draft.wood_caps[key]
	draft.wood_caps=caps
	var updated := {}
	for i in draft.wood_forks:
		if i==at and delta<0: continue
		updated[i+delta if i>=at else i]=draft.wood_forks[i]
	draft.wood_forks=updated

func _toggle_moss() -> void:
	if not draft.wood_moss_enabled: draft.wood_marks.clear()
	draft.wood_moss_enabled=true
	var k := draft.wood_marks.find(point_index)
	if k<0: draft.wood_marks.append(point_index)
	else: draft.wood_marks.remove_at(k)
	_sync()
	_refresh()

func _delete_point() -> void:
	if point_index==0: return
	_reindex(point_index,-1)
	draft.wood_points.remove_at(point_index)
	var marks := PackedInt32Array()
	for k in draft.wood_marks:
		if k!=point_index: marks.append(k-int(k>point_index))
	draft.wood_marks=marks
	point_index-=1
	_sync()
	_refresh()

func _screen(p: Vector3) -> Vector2:
	return camera.unproject_position(model.to_global(p))

func _draw_path() -> void:
	if not _editing_wood(): return
	var path := draft.wood_points
	for i in draft.wood_forks:
		var branch := draft.fork_path(i)
		guide.draw_line(_screen(branch[0]),_screen(branch[1]),MINT,1.5,true)
		guide.draw_line(_screen(branch[1]),_screen(branch[2]),MINT,1.5,true)
		guide.draw_circle(_screen(branch[2]),9.,MINT)
		if fork_drag and point_index==i: guide.draw_arc(_screen(branch[2]),14,0,TAU,32,Color.WHITE,2,true)
	for i in range(1,path.size()):
		var a := path[i-1]
		var b := path[i]
		var prev := _screen(a)
		for j in range(1,13):
			var q := _screen(a.cubic_interpolate(b,path[maxi(i-2,0)],path[mini(i+1,path.size()-1)],j/12.))
			guide.draw_line(prev,q,Color("e0fff2bb"),2,true)
			prev=q
	for i in range(path.size()):
		var p := _screen(path[i])
		guide.draw_circle(p,11.,Color("102535"))
		guide.draw_circle(p,8.,Color("74e679") if draft.wood_marks.has(i) and draft.wood_moss_enabled else Color("ffce89"))
		if i==point_index and not fork_drag: guide.draw_arc(p,14,0,TAU,32,Color.WHITE,2,true)

func _reset_identity() -> void:
	library.current.erase(tool)
	library.names.erase(tool)

func _edit_path(event: InputEvent) -> bool:
	var path := draft.wood_points
	var insert := -1
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		moving=false
		if not event.pressed: return true
		rotate.button_pressed=false
		fork_drag=false
		for i in draft.wood_forks:
			if event.position.distance_to(_screen(draft.fork_path(i)[2]))<12.:
				fork_drag=true
				moving=true
				point_index=i
				_sync()
				return true
		for i in range(path.size()):
			if event.position.distance_to(_screen(path[i]))<15.:
				point_index=i
				moving=i>0
				_sync()
				return true
		insert=path.size()
		for i in range(1,path.size()):
			var a := path[i-1]
			var prev := _screen(a)
			for j in range(1,13):
				var q := _screen(a.cubic_interpolate(path[i],path[maxi(i-2,0)],path[mini(i+1,path.size()-1)],j/12.))
				if Geometry2D.get_closest_point_to_segment(event.position,prev,q).distance_to(event.position)<10.:
					insert=i
					break
				prev=q
			if insert==i: break
	elif event is InputEventMouseMotion and moving and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		pass
	else: return false
	var ref := path[insert-1] if insert>=0 else path[point_index]
	if fork_drag: ref=draft.fork_path(point_index)[2]
	if insert>=0 and insert<path.size(): ref=ref.lerp(path[insert],.5)
	var origin := camera.project_ray_origin(event.position)
	var dir := camera.project_ray_normal(event.position)
	var p := model.to_local(origin+dir*dir.dot(model.to_global(ref)-origin))
	p.y=clampf(p.y,.025,1.32)
	if fork_drag:
		if p.distance_to(path[point_index])>.065:
			draft.wood_forks[point_index]=p-path[point_index]
			_refresh()
		return true
	for i in range(path.size()):
		if (insert>=0 or i!=point_index) and path[i].distance_to(p)<.055: return true
	if insert>=0:
		_reindex(insert,1)
		for k in range(draft.wood_marks.size()):
			if draft.wood_marks[k]>=insert: draft.wood_marks[k]+=1
		draft.wood_points.insert(insert,p)
		point_index=insert
		moving=true
	else:
		draft.wood_points[point_index]=p
	_sync()
	_refresh()
	return true

