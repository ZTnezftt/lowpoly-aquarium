extends SceneTree

const World = preload("res://scripts/aquarium_world.gd")
const Collection = preload("res://scripts/fish_collection.gd")
var studio := World.new()
var models: Array[Node3D] = []
var camera := Camera3D.new()
var selected := -1
var angle := 0.0
var tilt := 0.0
var zoom := 1.0
var labels: Array[Label] = []
var v_down := false
var hint: Label
var page := 0
var arrow_down := false
const CLASSICS := {
	"detail_betta":"斗鱼", "detail_goldfish":"琉金金鱼", "detail_guppy":"孔雀鱼",
	"detail_neontetra":"霓虹灯鱼", "detail_koicarp":"锦鲤",
	"detail_angelfish":"神仙鱼", "detail_bluetang":"蓝吊", "detail_clownfish":"小丑鱼",
	"detail_discus":"七彩神仙", "detail_yellowtang":"黄吊",
}

func register(asset: Node3D, title: String, kind: String) -> void:
	var pivot := Node3D.new()
	root.add_child(pivot)
	pivot.add_child(asset)
	pivot.set_meta("kind",kind)
	var mesh := asset as MeshInstance3D
	if not mesh: mesh = asset.find_children("*","MeshInstance3D",true,false)[0]
	var bounds := mesh.get_aabb()
	asset.position -= bounds.get_center()
	pivot.scale = Vector3.ONE * minf(1.05/maxf(bounds.size.z,bounds.size.x),.86/bounds.size.y)
	models.append(pivot)
	labels.append(caption("%02d   %s" % [(models.size()-1)%5+1,title],19))

func refresh_style() -> void:
	for fish in models:
		studio.styles.apply(fish,fish.get_meta("kind"))
	hint.text = "← →  翻页   %d / 5       ·       1 – 5   单独查看       ·       拖动旋转       ·       空格   全览       ·       " % (page+1) + studio.styles.caption()

func _initialize() -> void:
	build.call_deferred()

func build() -> void:
	studio.shader_fish = preload("res://shaders/fish_swim.gdshader")
	studio.shader_caustics = preload("res://shaders/underwater_caustics.gdshader")
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0a2233")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("ebfbff")
	env.ambient_light_energy = .52
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.z = 4
	root.add_child(camera)
	root.add_child(GalleryControls.new())
	for side in [-1,1]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-36,side*50,0)
		light.light_energy = 1.05 if side < 0 else .36
		root.add_child(light)
	for entry in Collection.ENTRIES:
		var fish := Collection.model(entry[0]).instantiate() as Node3D
		studio._setup_fish_materials(fish,entry[5],entry[6],.6,.045)
		register(fish,entry[1],"fish")
	for id in CLASSICS:
		var fish := (load("res://assets/models/%s.glb" % id) as PackedScene).instantiate() as Node3D
		studio._setup_fish_materials(fish,6.,.065,.6,.045)
		register(fish,CLASSICS[id],"fish")
	for item in preload("res://scripts/aquascape_designer.gd").PLANT_ASSETS:
		# The five gallery pages use file-backed plants, followed by stone and wood.
		if not item.has("path"):
			continue
		var plant := (load(item.path) as PackedScene).instantiate() as Node3D
		studio._apply_caustics_recursive(plant,item.sway,.68)
		register(plant,item.name.get_slice(" ",0),"plant")
	var template := preload("res://scripts/scenery_template.gd").new()
	for tool in [1,2]:
		var model := MeshInstance3D.new()
		model.mesh = template.generate(tool)
		studio._apply_caustics_recursive(model,0.,.8)
		register(model,"青龙石" if tool==1 else "盆景沉木","stone" if tool==1 else "wood")
	for material in studio.caustics_mats:
		material.set_shader_parameter("water_level",-10.)
	hint = caption("",16)
	refresh_style()
	hint.reset_size()
	hint.modulate = Color("80c6d0")
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position.y -= 24
	root.size_changed.connect(layout)
	layout()
	if "--capture" in OS.get_cmdline_user_args():
		for i in range(8): await RenderingServer.frame_post_draw
		for p in range(5):
			page = p
			layout()
			for suffix in ["","_low"]:
				refresh_style()
				for i in range(3): await RenderingServer.frame_post_draw
				var name := "fish_collection" if p==0 else "models_%d" % (p+1)
				var path := ProjectSettings.globalize_path("res://../godot_shots/"+name+suffix+".png")
				assert(root.get_texture().get_image().save_png(path)==OK)
				studio.styles.toggle()
		quit()

func caption(txt: String, pixels: int) -> Label:
	var label := Label.new()
	label.text = txt
	label.add_theme_font_size_override("font_size",pixels)
	label.modulate = Color("daeff6")
	root.add_child(label)
	label.reset_size()
	return label

func _reset_view() -> void:
	angle = 0.0
	tilt = 0.0
	zoom = 1.0
	camera.position = Vector3(0, 0, 4)

class GalleryControls extends Node:
	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventPanGesture or event is InputEventMagnifyGesture:
			get_tree()._gallery_gesture(event)

func _gallery_gesture(event: InputEvent) -> void:
	if models.is_empty():
		return
	if event is InputEventMagnifyGesture and event.factor > 0:
		zoom = clampf(zoom * event.factor, 0.6, 4.0)
	elif event is InputEventPanGesture:
		if event.shift_pressed:
			var units := camera.size / maxf(root.size.y, 1.0)
			camera.position.x = clampf(camera.position.x + event.delta.x * units, -1.5, 1.5)
			camera.position.y = clampf(camera.position.y - event.delta.y * units, -0.8, 0.8)
		else:
			angle -= event.delta.x * 0.006
			tilt = clampf(tilt + event.delta.y * 0.006, -1.4, 1.4)
	else:
		return
	layout()

func layout() -> void:
	var size := Vector2(root.size)
	camera.size = maxf(2.82,4.32*size.y/size.x) if selected < 0 else maxf(1.62,1.65*size.y/size.x)
	camera.size /= zoom
	for index in range(models.size()):
		var fish := models[index]
		var i := index%5
		if index/5 != page:
			fish.hide()
			labels[index].hide()
			continue
		fish.visible = selected < 0 or selected == i
		var pos := Vector3((i%3-1)*1.41,.69,0) if i<3 else Vector3((i-3.5)*1.5,-.54,0)
		fish.position = pos if selected<0 else Vector3(0,.04,0)
		fish.rotation = Vector3(tilt, (PI*.5 if page<3 else .38) + angle, 0)
		labels[index].visible = fish.visible
		var loc := camera.unproject_position(fish.position)
		labels[index].position = loc + Vector2(-labels[index].size.x*.5,size.y*(.178 if selected<0 else .32))

func _process(_delta: float) -> bool:
	if models.is_empty(): return false
	if Input.is_key_pressed(KEY_ESCAPE): return true
	if Input.is_key_pressed(KEY_V) and not v_down:
		studio.styles.toggle()
		refresh_style()
	v_down = Input.is_key_pressed(KEY_V)
	var step := int(Input.is_key_pressed(KEY_RIGHT))-int(Input.is_key_pressed(KEY_LEFT))
	if step != 0 and not arrow_down:
		page = posmod(page+step,5)
		selected = -1
		_reset_view()
		refresh_style()
		layout()
	arrow_down = step != 0
	for i in range(5):
		if Input.is_key_pressed(KEY_1+i) and selected != i:
			selected = i
			_reset_view()
			layout()
	if Input.is_key_pressed(KEY_SPACE):
		selected = -1
		_reset_view()
		layout()
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		angle += Input.get_last_mouse_velocity().x * _delta * .006
		layout()
	return false

func _finalize() -> void:
	studio.free()
