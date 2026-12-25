extends RefCounted

const Catalog = preload("res://scripts/fish_showroom.gd")
const Hunger = preload("res://scripts/ai/hunger.gd")
const CLICK_SLOP := 6.0
var active := false
var target: Node3D
var species := ""
var _agent: Dictionary = {}
var _hud_t := 0.0
var zoom := 1.0
var _offset := Vector3.ZERO
var _span := 0.0
var _start := Vector3.ZERO
var _start_pitch := 0.0
var _start_fov := 0.0
var _end_pitch := 0.0
var _elapsed := 0.0
var _saved := {}
var _blur := CameraAttributesPractical.new()
var _button: Button
var _materials := {}
var _names := {}
var _press := Vector2.ZERO
var _candidate := {}
var _best := INF
var _tap := false


func setup(w) -> void:
	_names = Catalog.CLASSICS.duplicate()
	_names.merge(Catalog.INVERTEBRATES)
	_names.merge(Catalog.EXOTICS)
	_names["ray"] = "魟鱼"
	_names["pleco"] = "胡子异形"
	for entry in Catalog.Collection.ENTRIES: _names[entry[0]] = entry[1]
	for entry in Catalog.Pack.ENTRIES: _names[entry.id] = entry.name
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.ui_canvas.add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_button = w.designer.generator._button(layer, "", stop.bind(w), true)
	_button.focus_mode = Control.FOCUS_NONE
	_button.hide()
	_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_button.position = Vector2(w.get_viewport().get_visible_rect().size.x * 0.5, w.get_viewport().get_visible_rect().size.y - 70)
	_blur.dof_blur_far_enabled = true
	_blur.dof_blur_near_enabled = true


func _consider(w, node: Node3D, id: String, origin: Vector3, ray: Vector3, agent: Dictionary = {}) -> void:
	if not is_instance_valid(node) or not node.is_visible_in_tree(): return
	var camera: Camera3D = w.camera
	var pose := node.global_transform
	if id == "ray":
		var burrow = w.designer.burrow
		pose.origin.y += burrow.surface.height_at(burrow.center.x,burrow.center.y) + burrow.lift
	if camera.is_position_behind(pose.origin): return
	var inv := pose.affine_inverse()
	var local_origin := inv * origin
	var local_end := inv * (origin + ray * camera.far)
	var bounds := AABB()
	var hit := INF
	var meshes := node.find_children("*","MeshInstance3D",true,false)
	if node is MeshInstance3D: meshes.append(node)
	var to_root := node.global_transform.affine_inverse()
	for mesh: MeshInstance3D in meshes:
		if not mesh.mesh or not mesh.is_visible_in_tree(): continue
		var relative := to_root * mesh.global_transform
		var box := mesh.get_aabb()
		bounds = bounds.merge(relative * box) if bounds.has_surface() else relative * box
		var inverse := relative.affine_inverse()
		var point = box.intersects_segment(inverse * local_origin, inverse * local_end)
		if point != null:
			hit = minf(hit, origin.distance_to(pose * (relative * point)))
	if not bounds.has_surface(): return
	var center := pose * bounds.get_center()
	var extent := bounds.size * pose.basis.get_scale().abs()
	var span := extent[extent.max_axis_index()]
	# A small tap allowance for distant shrimp. Direct hits always take priority.
	if hit == INF:
		var miss := camera.unproject_position(center).distance_to(_press)
		if miss > 9.0: return
		hit = camera.far + miss
	if hit < _best:
		_best = hit
		_candidate = {"node":node,"id":id,"offset":bounds.get_center(),"span":span,"agent":agent}


func press(w, point: Vector2) -> void:
	_tap = true
	_press = point
	_candidate = {}
	_best = INF
	var origin: Vector3 = w.camera.project_ray_origin(point)
	var ray: Vector3 = w.camera.project_ray_normal(point)
	for f in w.fishes: _consider(w,f.node,f.species,origin,ray,f)
	if w.shrimp_colony:
		for s in w.shrimp_colony._shrimps: _consider(w,s.root,s.variety,origin,ray,s.get("forage", {}))
	if w.crab_colony:
		for c in w.crab_colony._crabs: _consider(w,c.root,c.species,origin,ray,c.get("forage", {}))
	if w.bottom_critters:
		for s in w.bottom_critters._snails: _consider(w,s.root,s.kind,origin,ray,s.forage)
		for p in w.bottom_critters._plecos: _consider(w,p.root,"pleco",origin,ray,p.forage)
	if w.exotic_fauna:
		for e in w.exotic_fauna._creatures: _consider(w,e.root,e.species,origin,ray,e)
	if w.designer.burrow.visible: _consider(w,w.designer.burrow.ray,"ray",origin,ray)


func dragging(point: Vector2) -> bool:
	if point.distance_to(_press) > CLICK_SLOP: _tap = false
	return not _tap


func release(w, point: Vector2) -> void:
	if dragging(point): return
	_tap = false
	if _candidate.is_empty() or not is_instance_valid(_candidate.node):
		stop(w)
		return
	if not active:
		_saved = {"center":w.cam_target,"yaw":w.cam_yaw,"pitch":w.cam_pitch,
			"fov":w.camera.fov,"attributes":w.camera.attributes,"hud":w.hud_root.visible}
	_restore_materials()
	target = _candidate.node
	# Only the tracked animal writes depth for translucent fins and jelly tissue.
	for mesh: MeshInstance3D in target.find_children("*","MeshInstance3D",true,false):
		var mat := mesh.material_override as StandardMaterial3D
		if mat and mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
			_materials[mesh] = mat
			var copy := mat.duplicate() as StandardMaterial3D
			copy.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
			if _candidate.id == "moon_jelly" and mesh.name == "Bell": copy.render_priority = 1
			mesh.material_override = copy
	species = _candidate.id
	_agent = _candidate.get("agent", {})
	_hud_t = 0.0
	_offset = _candidate.offset
	_span = maxf(0.04,_candidate.span)
	_start = w.cam_target
	_start_pitch = w.cam_pitch
	_end_pitch = minf(_start_pitch,-0.34) if w.CRITTER_GROUPS.has(species) or species == "ray" else _start_pitch
	_start_fov = w.camera.fov
	_elapsed = 0
	zoom = 1.0
	active = true
	w.hud_root.hide()
	w.camera.attributes = _blur
	_refresh_badge(w)
	_button.show()


func _refresh_badge(w) -> void:
	var name_str: String = _names.get(species, species)
	if not _agent.is_empty() and _agent.has("hunger"):
		_button.text = "  %s  ·  饱食 %d%%（%s）   |   返回鱼缸  Esc  " % [name_str, Hunger.satiety_percent(_agent), Hunger.label(_agent)]
	else:
		_button.text = "  追踪中 · %s     |     返回鱼缸  Esc  " % name_str
	_button.reset_size()
	_button.position.x = (w.get_viewport().get_visible_rect().size.x - _button.size.x) * 0.5


func manual_pitch(pitch: float) -> void:
	_start_pitch = pitch
	_end_pitch = pitch


func step(w, dt: float) -> void:
	if not active: return
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		stop(w)
		return
	_hud_t += dt
	if _hud_t >= 0.25:
		_hud_t = 0.0
		_refresh_badge(w)
	var center := target.to_global(_offset)
	if species == "ray":
		var b = w.designer.burrow
		center.y += b.surface.height_at(b.center.x,b.center.y) + b.lift
	_elapsed += dt
	var t := smoothstep(0.0,0.65,_elapsed)
	w.cam_target = _start.lerp(center,t)
	if _elapsed - dt < 0.65: w.cam_pitch = lerpf(_start_pitch,_end_pitch,t)
	w._update_camera_transform()
	var cam: Camera3D = w.camera
	var depth := cam.global_position.distance_to(w.cam_target)
	var size := cam.get_viewport().get_visible_rect().size
	var height := _span * maxf(1.42,1.85 * size.y / size.x) / zoom
	var angle := rad_to_deg(2.0 * atan(height / (2.0 * depth)))
	cam.fov = exp(lerpf(log(_start_fov),log(clampf(angle,1.1,60.0)),t))
	var band := maxf(_span * 0.52,0.026)
	_blur.dof_blur_far_distance = depth + band
	_blur.dof_blur_near_distance = maxf(0.05,depth - band)
	_blur.dof_blur_far_transition = maxf(0.14,_span * 1.4)
	_blur.dof_blur_near_transition = maxf(0.16,_span * 1.5)
	_blur.dof_blur_amount = 0.27 * t


func _restore_materials() -> void:
	for mesh in _materials:
		if is_instance_valid(mesh): mesh.material_override = _materials[mesh]
	_materials.clear()


func stop(w) -> void:
	_tap = false
	_candidate = {}
	if not active: return
	_restore_materials()
	active = false
	target = null
	_button.hide()
	w.is_dragging = false
	w.cam_target = _saved.center
	w.cam_pitch = _saved.pitch
	w.cam_yaw = _saved.yaw
	w.camera.fov = _saved.fov
	w.camera.attributes = _saved.attributes
	w.hud_root.visible = _saved.hud
	w._update_camera_transform()
	_saved.clear()
