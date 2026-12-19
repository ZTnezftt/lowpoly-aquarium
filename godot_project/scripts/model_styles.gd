extends RefCounted

const Detail = preload("res://scripts/mesh_detail.gd")
const DIR := "res://assets/models/"
var detailed := true
var variants := {}
var buttons: Array[Button] = []
signal changed(value: bool)

func facet_blend(kind: String) -> float:
	if not detailed: return 1.
	return .74 if kind=="stone" else 0.

func add_button(parent: Control, builder: Node) -> void:
	var button: Button = builder._button(parent,caption(),toggle)
	button.tooltip_text = "切换全缸模型风格（V）"
	button.focus_mode = Control.FOCUS_NONE
	buttons.append(button)

func caption() -> String:
	return "精细   V" if detailed else "低模   V"

func toggle() -> void:
	set_style(not detailed)

func set_style(value: bool) -> void:
	detailed = value
	for button in buttons:
		button.text = caption()
	changed.emit(value)

func _asset(name: String) -> Mesh:
	var instance := (load(DIR+name+".glb") as PackedScene).instantiate()
	var mesh := (instance.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D).mesh
	instance.free()
	return mesh

func _pair(original: Mesh, id: String, kind: String) -> Array:
	if variants.has(original):
		return variants[original]
	var low := original
	var fine := original
	if id.begins_with("detail_"):
		low = _asset(id.replace("detail_","low_"))
	elif id == "aquascape_driftwood":
		low = preload("res://scripts/moss_tree.gd").new().tank_tree()
		fine = Detail.refine(low,kind)
	else:
		fine = Detail.refine(original,kind)
	assert(low.get_surface_count()==fine.get_surface_count(),id)
	var pair := [low,fine]
	variants[original] = pair
	return pair

func apply(node: Node, kind: String, id := "") -> void:
	if node.is_queued_for_deletion(): return
	if not node.scene_file_path.is_empty():
		id = node.scene_file_path.get_file().get_basename()
	if node is MeshInstance3D and node.mesh != null:
		var mi := node as MeshInstance3D
		if not mi.has_meta("style_meshes"):
			var pair: Array
			if id.is_empty():
				# Generated meshes live exactly as long as their placed instance.
				pair = [mi.mesh,Detail.refine(mi.mesh,kind)]
			else:
				pair = _pair(mi.mesh,id,kind)
			mi.set_meta("style_meshes",pair)
		var meshes: Array = mi.get_meta("style_meshes")
		mi.mesh = meshes[int(detailed)]
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s) as ShaderMaterial
			if not mat: continue
			if mat.shader == preload("res://shaders/fish_swim.gdshader"):
				mat.set_shader_parameter("detailed",detailed)
			elif mat.shader == preload("res://shaders/underwater_caustics.gdshader"):
				mat.set_shader_parameter("facet_blend",facet_blend(kind))
				mat.set_shader_parameter("botanical",detailed and id.begins_with("detail_"))
				mat.set_shader_parameter("surface_kind", (1 if kind=="stone" else (2 if kind=="wood" else 0)) if detailed else 0)
	for child in node.get_children():
		apply(child,kind,id)
