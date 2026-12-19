extends PanelContainer

const Template = preload("res://scripts/scenery_template.gd")
var folder := "user://scenery_library"
var page
var body := VBoxContainer.new()
var title_edit := LineEdit.new()
var message := Label.new()
var current := {}
var names := {}
var listing := VBoxContainer.new()
var update : Button
var save : Button
var scroll := ScrollContainer.new()

func setup(owner_page: Control) -> void:
	page=owner_page
	hide()
	add_theme_stylebox_override("panel",page._style(Color("07131add"),16))
	var center := CenterContainer.new()
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	panel.add_theme_stylebox_override("panel",page._style(Color("142532"),18,12))
	body.custom_minimum_size.x=590
	body.add_theme_constant_override("separation",12)
	panel.add_child(body)
	var header: HBoxContainer=page._row(body)
	page._label(header,"我的造景资产",21).size_flags_horizontal=SIZE_EXPAND_FILL
	page._button(header,"返回编辑",dismiss)
	var row: HBoxContainer=page._row(body)
	title_edit.max_length=48
	title_edit.placeholder_text="给当前模型起个名字"
	title_edit.size_flags_horizontal=SIZE_EXPAND_FILL
	row.add_child(title_edit)
	save=page._button(row,"保存新资产",store.bind(false),true)
	update=page._button(row,"更新原件",store.bind(true))
	message.add_theme_color_override("font_color",Color("91d9ce"))
	message.clip_text=true
	body.add_child(message)
	body.add_child(HSeparator.new())
	body.add_child(scroll)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	listing.size_flags_horizontal=SIZE_EXPAND_FILL
	listing.add_theme_constant_override("separation",8)
	scroll.add_child(listing)
	resized.connect(_resize_list)

func _resize_list() -> void:
	scroll.custom_minimum_size.y=clampf(size.y-265,100,430)
	body.custom_minimum_size.x=clampf(size.x-112,380,660)

func dismiss() -> void:
	title_edit.release_focus()
	page.stage.tooltip_text="中键或 Shift + 左键平移，滚轮缩放，右键旋转"
	hide()

func open(focus_name: bool) -> void:
	page.stage.tooltip_text=""
	if page.tool!=3: page.seed_edit.apply()
	page.rotate.button_pressed=false
	page.dragging=false
	page.moving=false
	page.panning=false
	show()
	_resize_list()
	var tool: int=page.tool
	var active := current.has(tool)
	var kind := "青龙石" if tool==1 else "沉木"
	if tool==3: kind=page.plants[page.draft.plant_index].name.get_slice(" ",0)
	title_edit.text=names.get(tool,"%s  #%04d" % [kind,page.draft.seed_for(tool)])
	update.visible=active
	save.text="另存副本" if active else "保存新资产"
	save.disabled=page.apply_button.disabled
	update.disabled=save.disabled
	message.text=("正在编辑「%s」 · 更新原件将覆盖这份资产" % names[tool]) if active else "保存在本机，打开编辑会替换当前类别的草稿。"
	if save.disabled: message.text="至少绘制两个点才能保存。"
	refresh()
	if focus_name:
		title_edit.grab_focus()
		title_edit.select_all()

func read_asset(path: String) -> Dictionary:
	var file := FileAccess.open(path,FileAccess.READ)
	if not file: return {}
	var data = file.get_var(false)
	if not data is Dictionary or data.get("version") not in [1,2] or data.get("tool") not in [1,2,3]: return {}
	if not data.get("params") is Dictionary or not data.get("name") is String: return {}
	return data

func store(overwrite: bool) -> void:
	var title := title_edit.text.strip_edges()
	if title.is_empty():
		message.text="请输入资产名称。"
		return
	var tool: int=page.tool
	if page.apply_button.disabled or (overwrite and not current.has(tool)): return
	var path: String=current[tool] if overwrite else folder.path_join("%d_%d.aqua" % [int(Time.get_unix_time_from_system()*1000),Time.get_ticks_usec()])
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		message.text="无法创建本地资产目录。"
		return
	var data := {"version":2,"name":title,"tool":tool,"params":page.draft.parameters(tool),"seed":page.draft.seed_for(tool),"saved":Time.get_unix_time_from_system()}
	var image: Image=page.view.get_texture().get_image()
	if image and not image.is_empty():
		image.resize(240,maxi(1,roundi(240.*image.get_height()/image.get_width())),Image.INTERPOLATE_LANCZOS)
		data.preview=image.save_png_to_buffer()
	var file := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if not file:
		message.text="无法写入资产，请检查本地目录。"
		return
	file.store_var(data,false)
	file.flush()
	var error := file.get_error()
	file.close()
	if error!=OK or DirAccess.rename_absolute(path+".tmp",path)!=OK:
		message.text="保存失败，原资产未更新。"
		return
	current[tool]=path
	names[tool]=title
	message.text="已保存「%s」  ·  可关闭游戏后再打开编辑" % title
	update.show()
	save.text="另存副本"
	title_edit.release_focus()
	refresh()

func edit(path: String,place := false) -> void:
	var data := read_asset(path)
	if data.is_empty():
		message.text="无法读取这份资产。"
		return
	var tool: int=data.tool
	var copy: Template=page.draft.duplicate(true)
	var defaults := Template.new().parameters(tool)
	for key in defaults:
		var value = data.params.get(key,defaults[key])
		if typeof(value)!=typeof(defaults[key]):
			message.text="资产参数不兼容。"
			return
		copy.set(key,value)
	if tool==1 and not data.params.has("rock_form"): copy.rock_form=-1
	if tool==2 and data.version==1 and not data.params.get("wood_manual",false):
		copy.import_legacy_preset()
	if tool==2 and copy.wood_points.size()<2: return
	if tool==3 and (copy.plant_index<0 or copy.plant_index>=page.plants.size()): return
	current[tool]=path
	names[tool]=data.name
	page.draft=copy
	page.point_index=0
	if place:
		page.direct_place=true
		page.tool=tool
		page._finish(copy)
		return
	page._switch(tool)
	dismiss()

func refresh() -> void:
	for child in listing.get_children():
		listing.remove_child(child)
		child.queue_free()
	var items := []
	if DirAccess.dir_exists_absolute(folder):
		for filename in DirAccess.get_files_at(folder):
			if not filename.ends_with(".aqua"): continue
			var path := folder.path_join(filename)
			var data := read_asset(path)
			if not data.is_empty():
				data.path=path
				items.append(data)
	items.sort_custom(func(a,b): return a.saved>b.saved)
	if items.is_empty(): page._label(listing,"还没有资产。保存后，可在这里查看缩略图并继续编辑。",15,Color("afc3cd"))
	for item in items:
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel",page._style(Color("1d3443"),9,8))
		listing.add_child(panel)
		var row: HBoxContainer=page._row(panel,14)
		var pic := TextureRect.new()
		pic.custom_minimum_size=Vector2(120,76)
		pic.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var image := Image.new()
		if item.has("preview") and image.load_png_from_buffer(item.preview)==OK: pic.texture=ImageTexture.create_from_image(image)
		row.add_child(pic)
		var column := VBoxContainer.new()
		column.size_flags_horizontal=SIZE_EXPAND_FILL
		column.alignment=BoxContainer.ALIGNMENT_CENTER
		row.add_child(column)
		var label: Label=page._label(column,item.name,17)
		label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		label.tooltip_text=item.name
		var kind := "青龙石" if item.tool==1 else "沉木"
		if item.tool==3: kind="植物 / 珊瑚"
		page._label(column,"%s   ·   #%04d" % [kind,item.seed],14,Color("96ccca"))
		page._button(row,"打开编辑",edit.bind(item.path))
		page._button(row,"直接放置",edit.bind(item.path,true),true)
	scroll.scroll_vertical=0
