extends Node3D

# =============================================================================
# 交互式独立空地拼装工坊 · Live Aquascape Assembly Studio (Godot 4.8)
# - 84 x 46 High-Density Fine Sand Sculpting (Fast PackedArray ArrayMesh!)
# - Strictly Outward-Wound Solid Procedural Seiryu Rocks & 3D Spline Driftwood
# - Exact Ray-Marched Terrain Hit + Live Cursor Brush Ring & Translucent Ghost Preview
# - Unbounded Open-Ground Studio + Adjustable Tank Size + Blank Flat Start
# - Real-Time Aquatic Plant Growth System (Sprout 0.22 -> Full Lush 1.0!)
# =============================================================================

signal apply_requested
signal plant_created(plant: Node3D, sway: float, roughness: float)
signal tank_mode_changed(mode: int)
signal filter_mode_changed(mode: int)
signal save_requested
signal load_requested
signal clear_livestock_requested
signal default_livestock_requested
signal ui_state_changed

var use_legacy_panel := false
var direct_place_mode := true

var world: Node3D
var shader_caustics: Shader

var active := false
var current_tool := 0  # 0=Sand, 1=Rock, 2=Spline Wood, 3=Plant, 4=Ray
var sand_mode := 0     # 0=Raise, 1=Lower, 2=Smooth
var substrate_type := 0  # 0=细沙, 1=水草泥, 2=矮珍珠草坪
var brush_radius := 0.24
var smooth_sand_shading := true
var styles := preload("res://scripts/model_styles.gd").new()
var plant_idx := 0
var plant_scale := 0.85
var growth_speed := 1.0   # 0=pause, 1=normal, 5=fast preview
var spawn_as_sprout := true

var sand := preload("res://scripts/sand_heightfield.gd").new()
var burrow := preload("res://scripts/burrow_controller.gd").new()
var surface := preload("res://scripts/sand_surface.gd").new()
var live_sand_mi: MeshInstance3D
var orig_sand_node: Node3D
var sand_dirty := false
var refine_delay := 0.0

const Template = preload("res://scripts/scenery_template.gd")
const Contact = preload("res://scripts/stone_contact.gd")
const TransformGizmo = preload("res://scripts/transform_gizmo.gd")
const GHOST_SHADER = preload("res://shaders/placement_ghost.gdshader")
var stone_preview: Contact
var sink := 0.30
var bank_strength := 0.75
var adjust_last := CheckBox.new()
var template := Template.new()
var generator := preload("res://scripts/generator_page.gd").new()
var tool_panels := {}
var tool_buttons: Array[Button] = []
var summary := Label.new()

var wood_drop_line_mi: MeshInstance3D
var wood_use_vertical_plane := true

# Placed custom objects + living plant growth registry
var preset_items: Array[Node3D] = []
var drag_plane := Plane(Vector3.UP,0.)
var placed_nodes: Array[Node3D] = []
var selected: Node3D
var editing: Node3D
var select_list := OptionButton.new()
var selection_actions := VBoxContainer.new()
var drag_delta := Vector3.ZERO
var drag_ready := false
var fixed_plant_angle := false
var plant_choice := OptionButton.new()
var plant_slider := HSlider.new()
var depth_slider := HSlider.new()
var bank_slider := HSlider.new()
var tool_scroll := ScrollContainer.new()
var growing_plants: Array[Dictionary] = []
var spline_pts: Array[Vector3] = []
var spline_markers: Array[MeshInstance3D] = []
var spline_line_mi: MeshInstance3D
var spline_y_height := 0.62

# Live cursor preview visuals (exact ray-marched height!)
var brush_ring_mi: MeshInstance3D
var ghost_root: Node3D
var ghost_mat: ShaderMaterial
var ghost_anchor_mi: MeshInstance3D
var gizmo: TransformGizmo
var ghost_built_key := ""
var ghost_staged := false
var ghost_manual_y := false
var last_cursor_hit := Vector3.ZERO
var has_cursor_hit := false

# Gizmo control panel widgets
var gizmo_panel: VBoxContainer
var stage_actions_row: HBoxContainer
var gizmo_mode_btns: Array[Button] = []
var gizmo_scale_slider: HSlider
var gizmo_scale_lbl: Label
var transform_readout: Label
var load_save_btn: Button
var save_tank_btn: Button

# Open-ground studio visuals & tank toggle list
var workbench_root: Node3D
var grid_mi: MeshInstance3D
var tank_env_nodes: Array[Node3D] = []
var default_scape_nodes: Array[Node3D] = []

const PANEL_WIDTH := 316
const HEADER_HEIGHT := 68
var ui_panel: Control
var generator_button: Button
var status_lbl: Label
var spline_y_lbl: Label
var brush_lbl: Label
var size_lbl: Label
var size_row: HBoxContainer
var tank_choice: OptionButton
var filter_choice: OptionButton
var tank_h := 1.45
var tank_mode := 0 # 0: 空缸（平沙）, 1: 默认生态缸, 2: 潮汐缸（7字形深浅）
var tide_panel: VBoxContainer
var tide_test_btn: Button
var tide_auto_chk: CheckBox
var tide_status_lbl: Label
var grow_lbl: Label
var apply_btn: Button

const CoralPack = preload("res://scripts/coral_anemone_pack.gd")
const DwarfBabyTears = preload("res://scripts/dwarf_baby_tears.gd")

const PLANT_ASSETS := [
	{"name": "苦草 Vallisneria",  "path": "res://assets/models/detail_vallisneria.glb", "sway": 0.044},
	{"name": "螺旋苦草 Corkscrew", "path": "res://assets/models/detail_corkscrewval.glb", "sway": 0.044},
	{"name": "红睡莲 TigerLotus", "path": "res://assets/models/detail_tigerlotus.glb", "sway": 0.032},
	{"name": "绿菊花草 Cabomba",   "path": "res://assets/models/detail_cabomba.glb", "sway": 0.046},
	{"name": "小水榕 Anubias",    "path": "res://assets/models/detail_anubias.glb", "sway": 0.020},
	{"name": "红蝴蝶 Ludwigia",   "path": "res://assets/models/detail_ludwigia.glb", "sway": 0.038},
	{"name": "前景矮草 Hairgrass", "path": "res://assets/models/detail_hairgrass.glb", "sway": 0.028},
	{"name": "矮珍珠草坪 MonteCarlo", "plant_kind": "dwarf_baby_tears", "sway": 0.008},
	{"name": "奶嘴海葵 Bubble-Tip", "coral_kind": "bubble_anemone", "sway": 0.0},
	{"name": "火炬珊瑚 Torch",     "coral_kind": "torch_coral",    "sway": 0.0},
	{"name": "脑珊瑚 Brain",       "coral_kind": "brain_coral",    "sway": 0.0},
	{"name": "菇珊瑚群 Mushroom",   "coral_kind": "mushroom_coral", "sway": 0.0},
	{"name": "精致鹿角珊瑚 Staghorn", "coral_kind": "staghorn_fine",  "sway": 0.0},
]

var rng := RandomNumberGenerator.new()

func setup(parent_world: Node3D, caustics_sh: Shader, orig_sand: Node3D, canvas: CanvasLayer, hide_in_studio: Array[Node3D] = [], scape_defaults: Array[Node3D] = []) -> void:
	world = parent_world
	shader_caustics = caustics_sh
	orig_sand_node = orig_sand
	tank_env_nodes = hide_in_studio
	default_scape_nodes = scape_defaults
	rng.seed = 4042

	sand.reset(false)
	_build_live_sand_mesh()
	world.add_child(burrow)
	burrow.setup(surface, sand, live_sand_mi.material_override, Callable(world, "get_water_current"))
	burrow.underwater = true
	_build_workbench_floor()
	_build_cursor_previews()
	_build_spline_preview()
	generator.styles = styles
	_build_ui(canvas)

func _build_workbench_floor() -> void:
	workbench_root = Node3D.new()
	workbench_root.visible = false
	world.add_child(workbench_root)

	# Expansive unbounded open-ground matte studio floor!
	var gm := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(28.0, 28.0)
	gm.mesh = pm; gm.position = Vector3(0.0, -0.004, 0.0)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.14, 0.17, 0.21)
	gmat.roughness = 0.90
	gm.material_override = gmat
	workbench_root.add_child(gm)

	grid_mi = MeshInstance3D.new()
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(0.36, 0.84, 0.96, 0.65)
	lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lmat.emission_enabled = true; lmat.emission = Color(0.28, 0.78, 0.94); lmat.emission_energy_multiplier = 0.65
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	grid_mi.material_override = lmat
	workbench_root.add_child(grid_mi)
	_rebuild_footprint_grid()

func _rebuild_footprint_grid() -> void:
	if grid_mi == null: return
	var im := ImmediateMesh.new()
	var hw := sand.sand_w * 0.5 + 0.03
	var hd := sand.sand_d * 0.5 + 0.03
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var corners := [Vector3(-hw, 0.012, -hd), Vector3(hw, 0.012, -hd), Vector3(hw, 0.012, hd), Vector3(-hw, 0.012, hd)]
	for i in range(4):
		im.surface_add_vertex(corners[i])
		im.surface_add_vertex(corners[(i + 1) % 4])
	# Subtle 0.4m guide lines extending cleanly inside adjustable footprint
	var x := -floorf(hw / 0.4) * 0.4
	while x <= hw:
		im.surface_add_vertex(Vector3(x, 0.008, -hd))
		im.surface_add_vertex(Vector3(x, 0.008,  hd))
		x += 0.4
	var z := -floorf(hd / 0.4) * 0.4
	while z <= hd:
		im.surface_add_vertex(Vector3(-hw, 0.008, z))
		im.surface_add_vertex(Vector3( hw, 0.008, z))
		z += 0.4
	im.surface_end()
	grid_mi.mesh = im

func _build_cursor_previews() -> void:
	# 1. Bold 3D Glowing Ribbon Brush Ring (NO thin 1px lines! Visible from EVERY angle!)
	brush_ring_mi = MeshInstance3D.new()
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(1.0, 0.78, 0.22, 0.92)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.emission_enabled = true
	rm.emission = Color(1.0, 0.72, 0.16)
	rm.emission_energy_multiplier = 2.6
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.no_depth_test = true
	rm.render_priority = 10
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	brush_ring_mi.material_override = rm
	brush_ring_mi.visible = false
	world.add_child(brush_ring_mi)

	# Vertical dashed drop-line helper so 3D spline driftwood control points read clearly above sand!
	wood_drop_line_mi = MeshInstance3D.new()
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(1.0, 0.85, 0.30, 0.85)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.no_depth_test = true
	dm.render_priority = 9
	wood_drop_line_mi.material_override = dm
	wood_drop_line_mi.visible = false
	world.add_child(wood_drop_line_mi)

	# 2. High-contrast hologram ghost preview for exact Rock / Plant / Coral placement!
	ghost_root = Node3D.new()
	ghost_root.visible = false
	world.add_child(ghost_root)

	ghost_mat = ShaderMaterial.new()
	ghost_mat.shader = GHOST_SHADER
	ghost_mat.render_priority = 12
	ghost_mat.set_shader_parameter("staged", false)

	# Crisp ground footprint ring + plumb line under ghost preview
	ghost_anchor_mi = MeshInstance3D.new()
	var gam := StandardMaterial3D.new()
	gam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gam.no_depth_test = true
	gam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gam.albedo_color = Color(0.24, 1.0, 0.88, 0.90)
	gam.cull_mode = BaseMaterial3D.CULL_DISABLED
	gam.render_priority = 11
	ghost_anchor_mi.material_override = gam
	ghost_anchor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost_anchor_mi.visible = false
	world.add_child(ghost_anchor_mi)

	# 3. Blender-style 3D XYZ translation + rotation gizmo
	gizmo = TransformGizmo.new()
	gizmo.visible = false
	world.add_child(gizmo)

func _apply_ghost_mat_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = ghost_mat
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in node.get_children():
		_apply_ghost_mat_recursive(ch)

func apply_style(value: bool) -> void:
	burrow.ray.set_detailed(value)
	for item in placed_nodes:
		if item.has_meta("coral_kind"):
			CoralPack.set_detailed(item, value)
		elif item.has_meta("plant_kind"):
			DwarfBabyTears.set_detailed(item, value, self)
		else:
			styles.apply(item,item.get_meta("model_kind","plant"))
	ghost_built_key = ""
	_rebuild_ghost_mesh()
	live_sand_mi.material_override.set_shader_parameter("facet_blend", (0.0 if value else .35) if smooth_sand_shading else 1.)
	_rebuild_sand_geometry()
	if generator.visible and generator.draft: generator._refresh(true)

func _rebuild_ghost_mesh() -> void:
	var key := "%d_%d_%.2f" % [current_tool, plant_idx, plant_scale]
	if key == ghost_built_key:
		return
	ghost_built_key = key
	for ch in ghost_root.get_children():
		ch.queue_free()
	if current_tool in [1, 2]:
		var preview := MeshInstance3D.new()
		preview.mesh = template.generate(current_tool)
		if current_tool == 1:
			stone_preview = Contact.new(preview.mesh, template.yaw(current_tool) if not ghost_staged else ghost_root.rotation.y)
		preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		preview.rotation = Vector3.ZERO
		ghost_root.add_child(preview)
		styles.apply(preview,"stone" if current_tool==1 else "wood")
		_apply_ghost_mat_recursive(ghost_root)
		if not ghost_staged:
			ghost_root.basis = Basis(Vector3.UP, template.yaw(current_tool))
			ghost_root.scale = Vector3.ONE
	elif current_tool == 3:
		var cfg: Dictionary = PLANT_ASSETS[plant_idx]
		if cfg.has("coral_kind"):
			var inst := CoralPack.build(String(cfg["coral_kind"]), styles.detailed)
			inst.scale = Vector3.ONE
			ghost_root.add_child(inst)
			_apply_ghost_mat_recursive(ghost_root)
		elif cfg.has("plant_kind"):
			var inst := DwarfBabyTears.build(styles.detailed)
			inst.scale = Vector3.ONE
			ghost_root.add_child(inst)
			_apply_ghost_mat_recursive(ghost_root)
		else:
			var ps: PackedScene = plant_scene(plant_idx)
			if ps:
				var inst := ps.instantiate() as Node3D
				inst.scale = Vector3.ONE
				ghost_root.add_child(inst)
				styles.apply(inst,"plant")
				_apply_ghost_mat_recursive(ghost_root)
		if not ghost_staged:
			ghost_root.basis = Basis(Vector3.UP, template.plant_yaw if fixed_plant_angle else 0.0)
			ghost_root.scale = Vector3.ONE * plant_scale

func _update_brush_ring(pos: Vector3) -> void:
	var radius := .21 if current_tool == 4 else brush_radius
	# Color-code mode clearly: Gold=Raise, Coral=Lower, Cyan=Smooth!
	var bmat := brush_ring_mi.material_override as StandardMaterial3D
	if bmat:
		var c := Color(1.0, 0.78, 0.20) if sand_mode == 0 else (Color(1.0, 0.36, 0.36) if sand_mode == 1 else Color(0.28, 0.94, 1.0))
		if current_tool == 4:
			c = Color("67e3ce") if burrow.fits(Vector2(pos.x, pos.z)) else Color("ff6958")
		bmat.albedo_color = Color(c.r, c.g, c.b, 0.92)
		bmat.emission = c
	# Build a thick, unmistakable 3D flat ribbon ring + center dot hovering cleanly over terrain!
	var segs := 40
	var half_w := clampf(radius * 0.09, 0.014, 0.032)
	var verts := PackedVector3Array()
	for i in range(segs):
		var a0 := (float(i) / float(segs)) * TAU
		var a1 := (float(i + 1) / float(segs)) * TAU
		var r_in := maxf(0.01, radius - half_w)
		var r_out := radius + half_w
		var p0i := Vector3(pos.x + cos(a0) * r_in,  0.0, pos.z + sin(a0) * r_in)
		var p0o := Vector3(pos.x + cos(a0) * r_out, 0.0, pos.z + sin(a0) * r_out)
		var p1i := Vector3(pos.x + cos(a1) * r_in,  0.0, pos.z + sin(a1) * r_in)
		var p1o := Vector3(pos.x + cos(a1) * r_out, 0.0, pos.z + sin(a1) * r_out)
		p0i.y = get_sand_height_at(p0i.x, p0i.z) + 0.035
		p0o.y = get_sand_height_at(p0o.x, p0o.z) + 0.035
		p1i.y = get_sand_height_at(p1i.x, p1i.z) + 0.035
		p1o.y = get_sand_height_at(p1o.x, p1o.z) + 0.035
		verts.append(p0i); verts.append(p0o); verts.append(p1o)
		verts.append(p0i); verts.append(p1o); verts.append(p1i)
	# Small bold center crosshair diamond
	var ch := 0.032
	var cy := get_sand_height_at(pos.x, pos.z) + 0.04
	var c0 := Vector3(pos.x - ch, cy, pos.z); var c1 := Vector3(pos.x, cy, pos.z - ch)
	var c2 := Vector3(pos.x + ch, cy, pos.z); var c3 := Vector3(pos.x, cy, pos.z + ch)
	verts.append(c0); verts.append(c1); verts.append(c2)
	verts.append(c0); verts.append(c2); verts.append(c3)

	var am := ArrayMesh.new()
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	brush_ring_mi.mesh = am

func set_active(on: bool) -> void:
	if not on: _highlight(null)
	else: _select_tool(5)
	if not on and generator.visible:
		generator.cancel()
	active = on
	burrow.underwater = not on
	if ui_panel:
		ui_panel.visible = on and use_legacy_panel
	if workbench_root:
		workbench_root.visible = on
	if brush_ring_mi:
		brush_ring_mi.visible = false
	if ghost_root:
		ghost_root.visible = false
	if ghost_anchor_mi:
		ghost_anchor_mi.visible = false
	if gizmo:
		gizmo.detach()
	_cancel_staged_placement(false)
	for contact in surface.contacts:
		var rock_material := contact.node.material_override as ShaderMaterial
		rock_material.set_shader_parameter("water_level", -10.0 if on else world.water_level)
	for n in tank_env_nodes:
		if is_instance_valid(n):
			n.visible = not on
	if live_sand_mi:
		live_sand_mi.visible = (tank_mode != 2)
	if live_sand_mi and live_sand_mi.material_override is ShaderMaterial:
		var sm := live_sand_mi.material_override as ShaderMaterial
		sm.set_shader_parameter("water_level", -10.0 if on else world.water_level)
	if on:
		_rebuild_ghost_mesh()
		_update_status("左键拖动物件 · 右键旋转视角")
	else:
		_clear_spline_markers()

func set_substrate_type(kind: int) -> void:
	substrate_type = clampi(kind, 0, 1)
	surface.substrate_type = substrate_type
	if live_sand_mi and live_sand_mi.material_override is ShaderMaterial:
		var sm := live_sand_mi.material_override as ShaderMaterial
		sm.set_shader_parameter("surface_kind", 0 if substrate_type == 0 else 3)
		sm.set_shader_parameter("roughness_val", 0.84 if substrate_type == 0 else 0.93)
	_rebuild_sand_geometry()

func set_filter_mode(mode: int) -> void:
	if filter_choice:
		filter_choice.select(clampi(mode, 0, 2))
	filter_mode_changed.emit(clampi(mode, 0, 2))

func start_blank_empty_scene() -> void:
	# Hide default rocks/wood/plants/corals & clear placed items -> pure flat empty sand bed!
	tank_mode = 0
	_highlight(null)
	for n in default_scape_nodes:
		if is_instance_valid(n):
			n.visible = false
	_clear_placed()
	sand.reset(true)
	_rebuild_sand_geometry()
	if live_sand_mi:
		live_sand_mi.visible = true
	if grid_mi:
		grid_mi.visible = true
	if size_lbl:
		size_lbl.visible = true
	if size_row:
		size_row.visible = true
	if tide_panel:
		tide_panel.visible = false
	_relist()
	if tank_choice:
		tank_choice.select(0)
	tank_mode_changed.emit(0)
	_update_status("已切换为空缸（平沙），可从零造景或切换其他鱼缸")

func start_tidal_tank_scene() -> void:
	tank_mode = 2
	burrow.stop()
	_highlight(null)
	for n in default_scape_nodes:
		if is_instance_valid(n):
			n.visible = false
	_clear_placed()
	if live_sand_mi:
		live_sand_mi.visible = false
	if grid_mi:
		grid_mi.visible = false
	if size_lbl:
		size_lbl.visible = false
	if size_row:
		size_row.visible = false
	if tide_panel:
		tide_panel.visible = true
	_relist()
	if tank_choice:
		tank_choice.select(2)
	tank_mode_changed.emit(2)
	_update_status("已切换为 7 字形潮汐缸（左深右浅跌落），可点击「涨水/落水测试」观察水流与鱼群")

func restore_default_scene() -> void:
	tank_mode = 1
	burrow.stop()
	for n in default_scape_nodes:
		if is_instance_valid(n):
			n.visible = true
	_highlight(null)
	for item in placed_nodes.duplicate():
		if item.has_meta("replaces_preset"):
			placed_nodes.erase(item)
			item.queue_free()
	surface.contacts=surface.contacts.filter(func(c): return placed_nodes.has(c.node))
	adjust_last.disabled=surface.contacts.is_empty()
	for item in preset_items:
		item.transform=item.get_meta("initial_transform")
		item.show()
	if live_sand_mi:
		live_sand_mi.visible = true
	if grid_mi:
		grid_mi.visible = true
	if size_lbl:
		size_lbl.visible = true
	if size_row:
		size_row.visible = true
	if tide_panel:
		tide_panel.visible = false
	_relist()
	sand.reset(false)
	_rebuild_sand_geometry()
	if tank_choice:
		tank_choice.select(1)
	tank_mode_changed.emit(1)
	_update_status("已切换为默认生态缸（预设造景与底砂）")

func resample_and_remesh(new_nx: int, new_nz: int, smooth_passes: int = 3) -> void:
	sand.remesh(new_nx, new_nz, smooth_passes)
	_rebuild_sand_geometry()
	_update_status("底砂已重构 · %d×%d · 平滑 %d 轮" % [sand.nx, sand.nz, smooth_passes])

func _build_live_sand_mesh() -> void:
	if orig_sand_node:
		orig_sand_node.visible = false
	live_sand_mi = MeshInstance3D.new()
	var sm := ShaderMaterial.new()
	sm.shader = shader_caustics
	sm.set_shader_parameter("facet_blend", 0.0 if smooth_sand_shading else 1.0)
	sm.set_shader_parameter("sway_amount", 0.0)
	sm.set_shader_parameter("roughness_val", 0.88)
	sm.set_shader_parameter("water_level", 1.32)
	live_sand_mi.material_override = sm
	live_sand_mi.mesh = surface.mesh
	world.add_child(live_sand_mi)
	_rebuild_sand_geometry()

func _rebuild_sand_geometry() -> void:
	surface.rebuild(sand,2 if styles.detailed else 1)
	refine_delay = 0.0
	sand_dirty = false
	_rebuild_all_carpets()

func _rebuild_all_carpets() -> void:
	for item in placed_nodes:
		if is_instance_valid(item) and item.has_meta("carpet_patches"):
			DwarfBabyTears.set_detailed(item, styles.detailed, self)

func get_sand_height_at(x: float, z: float) -> float:
	if tank_mode == 2 and world and world.tidal_tank:
		return world.tidal_tank.sand_height_at(x, z)
	return surface.height_at(x, z)

func get_carpet_offset_at(x: float, z: float) -> float:
	var best := 0.0
	for item in placed_nodes:
		if is_instance_valid(item) and item.has_meta("carpet_patches"):
			var off := DwarfBabyTears.sample_offset(x, z, item.get_meta("carpet_patches"))
			if off > best:
				best = off
	return best

# Exact Ray-Marching against sand heightfield — OR Vertical Camera-Facing Plane for UPWARD Driftwood!
func _raycast_sand_surface(camera: Camera3D, screen_pos: Vector2) -> Variant:
	var orig := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if current_tool == 2 and spline_pts.size() >= 1 and wood_use_vertical_plane:
		# Anchor a vertical camera-facing plane through the previous spline point so dragging UP grows UPWARD!
		var anchor: Vector3 = spline_pts[-1]
		var cam_fwd := -camera.global_transform.basis.z
		var pn := Vector3(cam_fwd.x, 0.0, cam_fwd.z)
		if pn.length_squared() < 1e-4: pn = Vector3.BACK
		pn = pn.normalized()
		var pl := Plane(pn, pn.dot(anchor))
		var hit_v = pl.intersects_ray(orig, dir)
		if hit_v != null:
			var hv: Vector3 = hit_v
			hv.y = clampf(hv.y, 0.05, 1.38)
			return hv

	var prev_t := 0.1
	var step := 0.08
	var t := prev_t
	var max_t := 16.0
	while t < max_t:
		var p := orig + dir * t
		var target_y := get_sand_height_at(p.x, p.z) if (absf(p.x) <= sand.sand_w * 0.5 and absf(p.z) <= sand.sand_d * 0.5) else 0.0
		if p.y <= target_y:
			var lo := prev_t; var hi := t
			for _k in range(8):
				var mid := (lo + hi) * 0.5
				var mp := orig + dir * mid
				var my := get_sand_height_at(mp.x, mp.z) if (absf(mp.x) <= sand.sand_w * 0.5 and absf(mp.z) <= sand.sand_d * 0.5) else 0.0
				if mp.y <= my: hi = mid
				else: lo = mid
			var hp := orig + dir * hi
			hp.y = get_sand_height_at(hp.x, hp.z) if (absf(hp.x) <= sand.sand_w * 0.5 and absf(hp.z) <= sand.sand_d * 0.5) else 0.0
			return hp
		prev_t = t
		t += step
	return null

func sculpt_sand_at(hit: Vector3, dt: float) -> void:
	sand.sculpt(hit, dt, brush_radius, sand_mode)
	sand_dirty = true

func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	for contact in surface.contacts:
		if contact.progress < 1.0:
			contact.progress = minf(1.0, contact.progress + delta / 0.32)
			sand_dirty = true
	if sand_dirty:
		# Coalesce motion events. Refine only once the stroke settles.
		surface.rebuild(sand, 1)
		sand_dirty = false
		refine_delay = 0.12
	elif refine_delay > 0.0:
		refine_delay -= delta
		if refine_delay <= 0.0:
			_rebuild_sand_geometry()

	if active and gizmo and gizmo.visible and world and world.get("camera") != null:
		var target_node: Node3D = ghost_root if ghost_staged else (selected if selected != null else (ghost_root if current_tool in [1, 2, 3] and ghost_root.visible else null))
		if target_node != null and is_instance_valid(target_node):
			gizmo.attach(_gizmo_pivot_for(target_node))
			gizmo.update_scale(world.camera)
		else:
			gizmo.detach()

	# Real-Time Aquatic Plant Growth Simulation (sprout 0.22 -> lush 1.0!)
	if growth_speed > 0.001 and growing_plants.size() > 0:
		for i in range(growing_plants.size() - 1, -1, -1):
			var gp := growing_plants[i]
			var node := gp["node"] as Node3D
			if not is_instance_valid(node):
				growing_plants.remove_at(i)
				continue
			var g: float = float(gp["growth"])
			if g < 1.0:
				g = minf(1.0, g + dt * 0.055 * growth_speed)
				gp["growth"] = g
				var tgt: float = float(gp["target_scale"])
				var e := 0.22 + 0.78 * (1.0 - pow(1.0 - g, 2.2))
				node.scale = Vector3(tgt * (0.45 + 0.55 * e), tgt * e, tgt * (0.45 + 0.55 * e))

func _stone_height(point: Vector3) -> float:
	if absf(point.x) > sand.sand_w*0.5 or absf(point.z) > sand.sand_d*0.5:
		return 0.0
	stone_preview.depth = sink
	return stone_preview.seat(sand, Vector2(point.x,point.z))

func _adjust_stone() -> void:
	if current_tool == 1 and has_cursor_hit and stone_preview:
		ghost_root.position.y = _stone_height(last_cursor_hit)
	if adjust_last.button_pressed and not surface.contacts.is_empty():
		var latest := surface.contacts.back() as Contact
		latest.depth = sink
		latest.bank = bank_strength
		var saved: Template=latest.node.get_meta("template")
		saved.rock_sink=sink
		saved.rock_bank=bank_strength
		sand_dirty = true

func _place_template(pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = template.generate(current_tool)
	var sm := ShaderMaterial.new()
	sm.shader = shader_caustics
	sm.set_shader_parameter("roughness_val", 0.78 if current_tool == 1 else 0.84)
	sm.set_shader_parameter("water_level", -10.0 if active else 1.32)
	mi.material_override = sm
	var sy := get_sand_height_at(pos.x, pos.z) if (absf(pos.x) <= sand.sand_w * 0.5 and absf(pos.z) <= sand.sand_d * 0.5) else 0.0
	mi.position = Vector3(pos.x, sy - 0.02, pos.z)
	mi.rotation.y = template.yaw(current_tool)
	world.add_child(mi)
	placed_nodes.append(mi)
	if current_tool == 1:
		var contact := Contact.new(mi.mesh, mi.rotation.y)
		contact.node = mi
		contact.depth = sink
		contact.bank = bank_strength
		contact.progress = 0.0
		surface.contacts.append(contact)
		adjust_last.disabled = false
		mi.position.y = sy
		ghost_root.hide()
		sand_dirty = true
	mi.set_meta("model_kind","stone" if current_tool==1 else "wood")
	var copy := template.duplicate(true) as Template
	copy.rock_sink=sink
	copy.rock_bank=bank_strength
	mi.set_meta("template",copy)
	mi.set_meta("tool",current_tool)
	styles.apply(mi,mi.get_meta("model_kind"))
	_update_status("已放置 %s" % summary.text)

# --------------------- 3D SPLINE DRIFTWOOD BUILDER (SOLID!) ------------------
func _build_spline_preview() -> void:
	spline_line_mi = MeshInstance3D.new()
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.32, 0.95, 1.0)
	lm.emission_enabled = true; lm.emission = Color(0.28, 0.90, 1.0); lm.emission_energy_multiplier = 1.6
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spline_line_mi.material_override = lm
	world.add_child(spline_line_mi)

func _add_spline_point(pt: Vector3) -> void:
	spline_pts.append(pt)
	var mk := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.04; sm.height = 0.08
	mk.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.78, 0.25)
	mat.emission_enabled = true; mat.emission = Color(1.0, 0.74, 0.22); mat.emission_energy_multiplier = 1.8
	mk.material_override = mat
	mk.position = pt
	world.add_child(mk)
	spline_markers.append(mk)
	_refresh_spline_line()
	_update_status("已添加沉木控制点 #%d (高度 %.2f m)" % [spline_pts.size(), pt.y])

func _refresh_spline_line() -> void:
	if spline_pts.size() < 2:
		spline_line_mi.mesh = null
		return
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p in spline_pts: im.surface_add_vertex(p)
	im.surface_end()
	spline_line_mi.mesh = im

func _generate_spline_wood() -> void:
	if spline_pts.size() < 2:
		_update_status("请先点击至少 2 个三维曲线点再生成沉木！")
		return
	var n := spline_pts.size()
	var mi := MeshInstance3D.new()
	var pads := []
	if template.wood_moss_enabled:
		for k in range(1,n):
			pads.append([spline_pts[k]+Vector3.UP*.025,lerpf(.18,.11,float(k)/n)])
	var radii := PackedFloat32Array()
	for k in range(n): radii.append(lerpf(.085,.024,float(k)/(n-1)))
	mi.mesh = preload("res://scripts/moss_tree.gd").new().build({"seed":template.wood_seed,"limbs":[[PackedVector3Array(spline_pts),radii]],"pads":pads,"drawn":true},true)
	var sm := ShaderMaterial.new()
	sm.shader = shader_caustics
	sm.set_shader_parameter("sway_amount", 0.0)
	sm.set_shader_parameter("roughness_val", 0.84)
	sm.set_shader_parameter("water_level", -10.0 if active else 1.32)
	mi.material_override = sm
	world.add_child(mi)
	placed_nodes.append(mi)
	mi.set_meta("model_kind","wood")
	styles.apply(mi,"wood")
	_clear_spline_markers()
	_update_status("已生成实心三维曲线沉木！")

func _clear_spline_markers() -> void:
	spline_pts.clear()
	for m in spline_markers: m.queue_free()
	spline_markers.clear()
	spline_line_mi.mesh = null

# --------------------- PLANT PLACEMENT WITH GROWTH SYSTEM --------------------
func plant_scene(index: int) -> PackedScene:
	var cfg: Dictionary = PLANT_ASSETS[index]
	if cfg.has("coral_kind") or cfg.has("plant_kind"):
		return null
	var path: String = cfg["path"]
	return load(path) as PackedScene

func _place_or_merge_carpet(pos: Vector3, scale_mul: float, yaw_val: float, sway: float) -> Node3D:
	var hx: float = sand.sand_w * 0.5
	var hz: float = sand.sand_d * 0.5
	var max_x: float = minf(hx - 0.04, -0.06) if tank_mode == 2 else (hx - 0.04)
	var cx := clampf(pos.x, -hx + 0.04, max_x)
	var cz := clampf(pos.z, -hz + 0.04, hz - 0.04)
	var rad := DwarfBabyTears.BASE_RADIUS * clampf(scale_mul, 0.3, 2.5)
	var new_patch := {
		"pos": Vector2(cx, cz),
		"radius": rad,
		"yaw": yaw_val,
		"seed": rng.randi_range(1, 9999),
	}
	# Find all existing carpet groups touching/overlapping this new patch
	var neighbors: Array[Node3D] = []
	for item in placed_nodes:
		if not is_instance_valid(item) or not item.has_meta("carpet_patches"):
			continue
		var patches: Array = item.get_meta("carpet_patches")
		for ep in patches:
			var dist := Vector2(cx, cz).distance_to(ep["pos"] as Vector2)
			if dist <= (float(ep["radius"]) + rad) * 1.18:
				neighbors.append(item)
				break

	var host: Node3D
	var merged: Array = []
	if not neighbors.is_empty():
		host = neighbors[0]
		for nb in neighbors:
			var ps: Array = nb.get_meta("carpet_patches")
			for ep in ps:
				merged.append(ep)
		# Absorb any additional bridged carpet nodes into the primary host
		for i in range(1, neighbors.size()):
			var extra: Node3D = neighbors[i]
			if selected == extra:
				_highlight(null)
			placed_nodes.erase(extra)
			extra.queue_free()
		merged.append(new_patch)
		host.set_meta("carpet_patches", merged)
		# Move host to end of placed_nodes so Undo targets the latest merged patch
		placed_nodes.erase(host)
		placed_nodes.append(host)
		DwarfBabyTears.set_detailed(host, styles.detailed, self)
		_update_status("已自动合并矮珍珠草坪（共 %d 块）" % merged.size())
	else:
		host = DwarfBabyTears.build(styles.detailed)
		merged.append(new_patch)
		host.set_meta("carpet_patches", merged)
		host.set_meta("tool", 3)
		var copy := template.duplicate(true) as Template
		copy.plant_index = plant_idx
		copy.plant_scale = scale_mul
		copy.plant_yaw = fposmod(yaw_val, TAU)
		host.set_meta("template", copy)
		host.position = Vector3.ZERO
		host.basis = Basis.IDENTITY
		host.scale = Vector3.ONE
		DwarfBabyTears.set_detailed(host, styles.detailed, self)
		plant_created.emit(host, sway, 0.72)
		world.add_child(host)
		placed_nodes.append(host)
		_update_status("已放置矮珍珠草坪（靠近铺设会自动合并）")
	_relist()
	return host

func _restore_carpet_group(patches: Array, plant_index: int) -> Node3D:
	if patches.is_empty():
		return null
	var host := DwarfBabyTears.build(styles.detailed)
	host.set_meta("carpet_patches", patches.duplicate(true))
	host.set_meta("tool", 3)
	var copy := Template.new()
	copy.plant_index = plant_index
	copy.plant_scale = 1.0
	host.set_meta("template", copy)
	host.position = Vector3.ZERO
	host.basis = Basis.IDENTITY
	host.scale = Vector3.ONE
	DwarfBabyTears.set_detailed(host, styles.detailed, self)
	plant_created.emit(host, 0.008, 0.72)
	world.add_child(host)
	placed_nodes.append(host)
	return host

func _spawn_plant_asset(pos: Vector3) -> void:
	var cfg: Dictionary = PLANT_ASSETS[plant_idx]
	var inst: Node3D
	var is_coral: bool = cfg.has("coral_kind")
	var is_proc_plant: bool = cfg.has("plant_kind")
	if is_proc_plant:
		var yaw_v: float = template.plant_yaw if fixed_plant_angle else rng.randf_range(0.0, TAU)
		_place_or_merge_carpet(pos, plant_scale, yaw_v, float(cfg["sway"]))
		return
	if is_coral:
		inst = CoralPack.build(String(cfg["coral_kind"]), styles.detailed)
	else:
		var ps: PackedScene = plant_scene(plant_idx)
		if not ps:
			_update_status("资产未找到: " + String(cfg["name"]))
			return
		inst = ps.instantiate() as Node3D
	var sy := get_sand_height_at(pos.x, pos.z) if (absf(pos.x) <= sand.sand_w * 0.5 and absf(pos.z) <= sand.sand_d * 0.5) else 0.0
	inst.position = Vector3(pos.x, sy - (0.002 if is_proc_plant else 0.01), pos.z)
	inst.rotation.y = template.plant_yaw if fixed_plant_angle else rng.randf_range(0.0,TAU)
	var copy := template.duplicate(true) as Template
	copy.plant_index=plant_idx
	copy.plant_scale=plant_scale
	copy.plant_yaw=fposmod(inst.rotation.y,TAU)
	inst.set_meta("template",copy)
	inst.set_meta("tool",3)
	# Placed plants spawn immediately at full crisp scale (growth system paused for future dedicated rework!)
	inst.scale = Vector3.ONE * plant_scale
	if not is_coral:
		plant_created.emit(inst, float(cfg["sway"]), 0.68)
	world.add_child(inst)
	placed_nodes.append(inst)
	if not is_coral and not is_proc_plant:
		styles.apply(inst,"plant")
	_update_status("已放置 " + String(cfg["name"]))

func _gizmo_pivot_for(node: Node3D) -> Vector3:
	if node == null or not is_instance_valid(node):
		return Vector3.ZERO
	var anchor: Vector3 = node.get_meta("anchor", Vector3.ZERO)
	var min_y: float = INF
	var max_y: float = -INF
	var inv: Transform3D = node.global_transform.affine_inverse()
	for part in _meshes(node):
		var mi := part as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var aabb: AABB = mi.get_aabb()
		var local_box: AABB = (inv * mi.global_transform) * aabb
		min_y = minf(min_y, local_box.position.y)
		max_y = maxf(max_y, local_box.end.y)
	var h: float = maxf(0.12, (max_y - min_y) if max_y > min_y else 0.24)
	var lift: float = clampf(h * 0.42, 0.08, 0.26)
	return node.global_position + anchor + Vector3(0.0, lift, 0.0)

func _update_ghost_anchor() -> void:
	if ghost_anchor_mi == null or ghost_root == null or not ghost_root.visible:
		if ghost_anchor_mi:
			ghost_anchor_mi.visible = false
		return
	var gp: Vector3 = ghost_root.position
	var sy: float = get_sand_height_at(gp.x, gp.z) if (absf(gp.x) <= sand.sand_w * 0.5 and absf(gp.z) <= sand.sand_d * 0.5) else 0.0
	var radius := 0.14
	var inv: Transform3D = ghost_root.global_transform.affine_inverse()
	for part in _meshes(ghost_root):
		var mi := part as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var local_box: AABB = (inv * mi.global_transform) * mi.get_aabb()
		var rx := maxf(absf(local_box.position.x), absf(local_box.end.x))
		var rz := maxf(absf(local_box.position.z), absf(local_box.end.z))
		radius = maxf(radius, Vector2(rx, rz).length() * 0.88)
	radius = clampf(radius, 0.10, 0.48)
	var gam: StandardMaterial3D = ghost_anchor_mi.material_override as StandardMaterial3D
	if gam:
		gam.albedo_color = Color(1.0, 0.86, 0.30, 0.94) if ghost_staged else Color(0.24, 1.0, 0.88, 0.88)
	var verts := PackedVector3Array()
	var segs := 32
	var half_w := clampf(radius * 0.08, 0.012, 0.024)
	for i in range(segs):
		var a0 := (float(i) / float(segs)) * TAU
		var a1 := (float(i + 1) / float(segs)) * TAU
		var r_in := maxf(0.02, radius - half_w)
		var r_out := radius + half_w
		var p0i := Vector3(gp.x + cos(a0) * r_in, 0.0, gp.z + sin(a0) * r_in)
		var p0o := Vector3(gp.x + cos(a0) * r_out, 0.0, gp.z + sin(a0) * r_out)
		var p1i := Vector3(gp.x + cos(a1) * r_in, 0.0, gp.z + sin(a1) * r_in)
		var p1o := Vector3(gp.x + cos(a1) * r_out, 0.0, gp.z + sin(a1) * r_out)
		p0i.y = get_sand_height_at(p0i.x, p0i.z) + 0.025
		p0o.y = get_sand_height_at(p0o.x, p0o.z) + 0.025
		p1i.y = get_sand_height_at(p1i.x, p1i.z) + 0.025
		p1o.y = get_sand_height_at(p1o.x, p1o.z) + 0.025
		verts.append(p0i); verts.append(p0o); verts.append(p1o)
		verts.append(p0i); verts.append(p1o); verts.append(p1i)
	# Vertical plumb ribbon connecting ground to lifted ghost!
	if absf(gp.y - sy) > 0.025:
		var y0 := minf(sy, gp.y)
		var y1 := maxf(sy, gp.y)
		var w := 0.008
		var a := Vector3(gp.x - w, y0, gp.z)
		var b := Vector3(gp.x + w, y0, gp.z)
		var c := Vector3(gp.x + w, y1, gp.z)
		var d := Vector3(gp.x - w, y1, gp.z)
		verts.append(a); verts.append(b); verts.append(c)
		verts.append(a); verts.append(c); verts.append(d)
	var am := ArrayMesh.new()
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	ghost_anchor_mi.mesh = am
	ghost_anchor_mi.visible = true

func _update_gizmo_ui() -> void:
	var show_panel: bool = ghost_staged or selected != null
	if gizmo_panel:
		gizmo_panel.visible = show_panel
	if stage_actions_row:
		stage_actions_row.visible = ghost_staged
	if gizmo:
		for i in range(gizmo_mode_btns.size()):
			gizmo_mode_btns[i].set_pressed_no_signal(i == gizmo.mode)
	_update_transform_readout()

func _update_transform_readout() -> void:
	if transform_readout == null:
		return
	var target: Node3D = ghost_root if ghost_staged else selected
	if target == null or not is_instance_valid(target):
		transform_readout.text = ""
		return
	var p: Vector3 = target.position
	var e: Vector3 = target.rotation_degrees
	var sc: Vector3 = target.scale
	transform_readout.text = "位置  X %.2f  Y %.2f  Z %.2f m\n旋转  X %.0f°  Y %.0f°  Z %.0f°\n缩放  X %.2f  Y %.2f  Z %.2f" % [p.x, p.y, p.z, e.x, e.y, e.z, sc.x, sc.y, sc.z]
	var avg_s: float = clampf((sc.x + sc.y + sc.z) / 3.0, 0.20, 4.0)
	if gizmo_scale_slider != null:
		gizmo_scale_slider.set_value_no_signal(clampf(avg_s, gizmo_scale_slider.min_value, gizmo_scale_slider.max_value))
	if gizmo_scale_lbl != null:
		gizmo_scale_lbl.text = "等比缩放  %.2f×" % avg_s
	ui_state_changed.emit()

func set_gizmo_mode(m: int) -> void:
	if gizmo:
		gizmo.set_mode(m)
	_update_gizmo_ui()

func refresh_save_buttons(has_saved: bool) -> void:
	if load_save_btn != null:
		load_save_btn.disabled = not has_saved

func _stage_ghost_at(hp: Vector3) -> void:
	_rebuild_ghost_mesh()
	ghost_staged = true
	ghost_manual_y = false
	ghost_root.visible = true
	ghost_root.position = hp
	if current_tool == 1:
		ghost_root.position.y = _stone_height(hp)
	ghost_mat.set_shader_parameter("staged", true)
	_update_ghost_anchor()
	gizmo.attach(_gizmo_pivot_for(ghost_root))
	if world and world.get("camera") != null:
		gizmo.update_scale(world.camera)
	_update_gizmo_ui()
	_update_status("已定位虚影 · 拖动红/绿/蓝轴移动或旋转，Enter 确认放置，Esc 取消")

func _cancel_staged_placement(reset_rot := true) -> void:
	ghost_staged = false
	ghost_manual_y = false
	if ghost_mat:
		ghost_mat.set_shader_parameter("staged", false)
	if gizmo:
		gizmo.end_drag()
		if selected == null:
			gizmo.detach()
	if reset_rot and ghost_root and current_tool in [1, 2]:
		ghost_root.basis = Basis(Vector3.UP, template.yaw(current_tool))
		ghost_root.scale = Vector3.ONE
	elif reset_rot and ghost_root and current_tool == 3:
		ghost_root.scale = Vector3.ONE * plant_scale
	if ghost_anchor_mi and not (ghost_root and ghost_root.visible):
		ghost_anchor_mi.visible = false
	_update_gizmo_ui()

func confirm_staged_placement() -> Node3D:
	if not ghost_staged or current_tool not in [1, 2, 3]:
		return null
	var target_pos: Vector3 = ghost_root.position
	var target_basis: Basis = ghost_root.basis.orthonormalized()
	var target_scale: Vector3 = ghost_root.scale
	var manual_y: bool = ghost_manual_y
	var placing_tool: int = current_tool
	var placed: Node3D
	if placing_tool in [1, 2]:
		_place_template(target_pos)
	elif placing_tool == 3:
		_spawn_plant_asset(target_pos)
	if placed_nodes.is_empty():
		return null
	placed = placed_nodes.back()
	if not placed.has_meta("carpet_patches"):
		placed.position = target_pos
		placed.basis = target_basis
		placed.scale = target_scale
	if placed.has_meta("template"):
		var tpl: Template = placed.get_meta("template") as Template
		if placing_tool == 1:
			tpl.rock_yaw = fposmod(placed.rotation.y, TAU)
		elif placing_tool == 2:
			tpl.wood_yaw = fposmod(placed.rotation.y, TAU)
		elif placing_tool == 3:
			tpl.plant_yaw = fposmod(placed.rotation.y, TAU)
			tpl.plant_scale = (target_scale.x + target_scale.y + target_scale.z) / 3.0
	if placing_tool == 1 and not surface.contacts.is_empty():
		var contact := surface.contacts.back() as Contact
		contact.rebuild_profile((placed as MeshInstance3D).mesh, placed.rotation.y, target_scale)
		contact.progress = 1.0
		if manual_y:
			var base_seat: float = contact.seat(sand, Vector2(target_pos.x, target_pos.z))
			contact.y_offset = target_pos.y - base_seat
		else:
			contact.y_offset = 0.0
		sand_dirty = true
	_cancel_staged_placement(false)
	ghost_root.visible = false
	if ghost_anchor_mi:
		ghost_anchor_mi.visible = false
	if gizmo:
		gizmo.detach()
	_update_status("已放置！可继续点击空砂面摆放下一件")
	return placed

func _apply_gizmo_to_selected(res: Dictionary) -> void:
	if selected == null or not is_instance_valid(selected):
		return
	var anchor: Vector3 = selected.get_meta("anchor", Vector3.ZERO)
	var new_pos: Vector3 = res["pos"]
	var new_basis: Basis = (res["basis"] as Basis).orthonormalized()
	var new_scale: Vector3 = res.get("scale", selected.scale)
	var ax_pos: Vector3 = new_pos + anchor
	ax_pos.x = clampf(ax_pos.x, -sand.sand_w * 0.5, sand.sand_w * 0.5)
	ax_pos.z = clampf(ax_pos.z, -sand.sand_d * 0.5, sand.sand_d * 0.5)
	ax_pos.y = clampf(ax_pos.y, 0.01, maxf(0.5, tank_h))
	new_pos = ax_pos - anchor
	selected.position = new_pos
	selected.basis = new_basis
	selected.scale = new_scale
	var kind: int = int(selected.get_meta("tool", 2))
	var res_kind: String = String(res.get("kind", ""))
	if kind == 1:
		var contact: Contact = null
		for c in surface.contacts:
			if c.node == selected:
				contact = c
				break
		if contact == null and selected.has_meta("preset_label"):
			var data: Template = selected.get_meta("template") as Template
			contact = Contact.new(data.generate(1), selected.rotation.y, new_scale)
			contact.node = selected
			contact.depth = data.rock_sink
			contact.bank = data.rock_bank
			contact.progress = 1.0
			surface.contacts.append(contact)
		if contact != null:
			if res_kind == "scale":
				contact.rebuild_profile((selected as MeshInstance3D).mesh, selected.rotation.y, new_scale)
			if String(res.get("axis", "")) == "Y" and res_kind == "move":
				var base_seat: float = contact.seat(sand, Vector2(selected.position.x, selected.position.z))
				contact.y_offset = selected.position.y - base_seat
			sand_dirty = true
	if selected.has_meta("template"):
		var tpl: Template = selected.get_meta("template") as Template
		if kind == 1:
			tpl.rock_yaw = fposmod(selected.rotation.y, TAU)
		elif kind == 2:
			tpl.wood_yaw = fposmod(selected.rotation.y, TAU)
		elif kind == 3:
			tpl.plant_yaw = fposmod(selected.rotation.y, TAU)
			tpl.plant_scale = (new_scale.x + new_scale.y + new_scale.z) / 3.0
	gizmo.attach(_gizmo_pivot_for(selected))
	_update_transform_readout()
	if res_kind == "rotate":
		_update_status("旋转 %s 轴 · %.0f°（按住 Ctrl 按 15° 吸附）" % [String(res["axis"]), float(res["delta_scalar"])])
	elif res_kind == "scale":
		_update_status("缩放 %s · %.2f×（Shift 等比，Ctrl 吸附）" % [String(res["axis"]), float(res["delta_scalar"])])
	else:
		_update_status("移动 %s 轴 · %.2f m（按住 Ctrl 按 5cm 吸附）" % [String(res["axis"]), float(res["delta_scalar"])])

func _apply_uniform_scale_to_active(target_s: float) -> void:
	var s: float = clampf(target_s, 0.20, 4.0)
	var vec := Vector3.ONE * s
	if ghost_staged:
		ghost_root.scale = vec
		_update_ghost_anchor()
		gizmo.attach(_gizmo_pivot_for(ghost_root))
		_update_transform_readout()
		_update_status("虚影缩放 · %.2f×" % s)
	elif selected != null and is_instance_valid(selected):
		selected.scale = vec
		var kind: int = int(selected.get_meta("tool", 2))
		if kind == 1:
			for c in surface.contacts:
				if c.node == selected:
					c.rebuild_profile((selected as MeshInstance3D).mesh, selected.rotation.y, vec)
					sand_dirty = true
					break
		elif kind == 3 and selected.has_meta("template"):
			(selected.get_meta("template") as Template).plant_scale = s
		gizmo.attach(_gizmo_pivot_for(selected))
		_update_transform_readout()
		_update_status("物件缩放 · %.2f×" % s)

func _scale_active_by(mul: float) -> void:
	var target: Node3D = ghost_root if ghost_staged else selected
	if target == null or not is_instance_valid(target):
		return
	var avg_s: float = (target.scale.x + target.scale.y + target.scale.z) / 3.0
	_apply_uniform_scale_to_active(avg_s * mul)

func _reset_active_scale() -> void:
	var base_s := plant_scale if (ghost_staged and current_tool == 3) else 1.0
	_apply_uniform_scale_to_active(base_s)

func _snap_active_to_sand() -> void:
	if ghost_staged:
		ghost_manual_y = false
		ghost_root.position.y = _stone_height(ghost_root.position) if current_tool == 1 else (get_sand_height_at(ghost_root.position.x, ghost_root.position.z) - 0.01)
		_update_ghost_anchor()
		gizmo.attach(_gizmo_pivot_for(ghost_root))
		_update_transform_readout()
		_update_status("虚影已贴合底砂表面")
	elif selected != null and is_instance_valid(selected):
		var anchor: Vector3 = selected.get_meta("anchor", Vector3.ZERO)
		var kind: int = int(selected.get_meta("tool", 2))
		if kind == 1:
			for c in surface.contacts:
				if c.node == selected:
					c.y_offset = 0.0
					selected.position.y = c.seat(sand, Vector2(selected.position.x, selected.position.z))
					sand_dirty = true
					break
		else:
			var p: Vector3 = selected.position + anchor
			selected.position.y = get_sand_height_at(p.x, p.z) - (0.01 if kind == 3 else 0.02) - anchor.y
		gizmo.attach(_gizmo_pivot_for(selected))
		_update_transform_readout()
		_update_status("物件已贴合底砂表面")

func _reset_active_rotation() -> void:
	if ghost_staged:
		var saved_scale: Vector3 = ghost_root.scale
		ghost_root.basis = Basis.IDENTITY
		ghost_root.scale = saved_scale
		_update_ghost_anchor()
		gizmo.attach(_gizmo_pivot_for(ghost_root))
		_update_transform_readout()
		_update_status("虚影旋转已归零")
	elif selected != null and is_instance_valid(selected):
		var saved_scale: Vector3 = selected.scale
		selected.basis = Basis.IDENTITY
		selected.scale = saved_scale
		var kind: int = int(selected.get_meta("tool", 2))
		if selected.has_meta("template"):
			var tpl: Template = selected.get_meta("template") as Template
			if kind == 1:
				tpl.rock_yaw = 0.0
			elif kind == 2:
				tpl.wood_yaw = 0.0
			elif kind == 3:
				tpl.plant_yaw = 0.0
		if kind == 1:
			sand_dirty = true
		gizmo.attach(_gizmo_pivot_for(selected))
		_update_transform_readout()
		_update_status("物件旋转已归零")

func handle_viewport_release() -> void:
	if gizmo and gizmo.is_dragging():
		gizmo.end_drag()
		_update_transform_readout()
	drag_ready = false

func handle_key(event: InputEventKey) -> bool:
	if not active:
		return false
	var kc := event.keycode
	if kc == KEY_Q:
		set_gizmo_mode(TransformGizmo.Mode.BOTH)
		return true
	elif kc == KEY_W:
		set_gizmo_mode(TransformGizmo.Mode.TRANSLATE)
		return true
	elif kc == KEY_E:
		set_gizmo_mode(TransformGizmo.Mode.ROTATE)
		return true
	elif kc == KEY_S:
		set_gizmo_mode(TransformGizmo.Mode.SCALE)
		return true
	elif (kc == KEY_BRACKETLEFT or kc == KEY_MINUS) and (ghost_staged or selected != null):
		_scale_active_by(0.9)
		return true
	elif (kc == KEY_BRACKETRIGHT or kc == KEY_EQUAL) and (ghost_staged or selected != null):
		_scale_active_by(1.1)
		return true
	elif (kc == KEY_ENTER or kc == KEY_KP_ENTER) and ghost_staged:
		confirm_staged_placement()
		return true
	elif kc == KEY_ESCAPE:
		if ghost_staged:
			_cancel_staged_placement(true)
			_update_status("已取消本次虚影定位")
			return true
		elif selected != null:
			_highlight(null)
			return true
	elif kc == KEY_DELETE and selected != null:
		_delete_object()
		return true
	return false

func update_cursor_preview(camera: Camera3D, screen_pos: Vector2) -> void:
	if not active:
		brush_ring_mi.visible = false
		ghost_root.visible = false
		if ghost_anchor_mi:
			ghost_anchor_mi.visible = false
		if gizmo:
			gizmo.detach()
		return
	if gizmo and gizmo.visible and not gizmo.is_dragging():
		gizmo.update_hover(camera, screen_pos)
	if current_tool < 0:
		brush_ring_mi.visible = false
		ghost_root.visible = false
		if ghost_anchor_mi:
			ghost_anchor_mi.visible = false
		if gizmo:
			gizmo.detach()
		return
	if current_tool == 5:
		brush_ring_mi.visible = false
		ghost_root.visible = false
		if ghost_anchor_mi:
			ghost_anchor_mi.visible = false
		if selected != null and is_instance_valid(selected):
			gizmo.attach(_gizmo_pivot_for(selected))
			gizmo.update_scale(camera)
		else:
			gizmo.detach()
		return
	if current_tool in [1, 2, 3] and ghost_staged:
		brush_ring_mi.visible = false
		ghost_root.visible = true
		_update_ghost_anchor()
		gizmo.attach(_gizmo_pivot_for(ghost_root))
		gizmo.update_scale(camera)
		return
	var hit = _raycast_sand_surface(camera, screen_pos)
	if hit == null:
		brush_ring_mi.visible = false
		ghost_root.visible = false
		if ghost_anchor_mi:
			ghost_anchor_mi.visible = false
		if gizmo:
			if selected != null and is_instance_valid(selected):
				gizmo.attach(_gizmo_pivot_for(selected))
				gizmo.update_scale(camera)
			else:
				gizmo.detach()
		has_cursor_hit = false
		return
	var hp: Vector3 = hit
	last_cursor_hit = hp
	has_cursor_hit = true
	if current_tool in [0, 4]:
		brush_ring_mi.visible = true
		ghost_root.visible = false
		if ghost_anchor_mi:
			ghost_anchor_mi.visible = false
		if gizmo:
			gizmo.detach()
		_update_brush_ring(hp)
	else:
		brush_ring_mi.visible = false
		var over_gizmo: bool = gizmo != null and gizmo.visible and selected != null and is_instance_valid(selected) and gizmo.pick_handle(camera, screen_pos) != TransformGizmo.Handle.NONE
		if over_gizmo:
			ghost_root.visible = false
			if ghost_anchor_mi:
				ghost_anchor_mi.visible = false
			gizmo.attach(_gizmo_pivot_for(selected))
			gizmo.update_scale(camera)
			return
		_rebuild_ghost_mesh()
		ghost_root.visible = true
		ghost_root.position = hp
		if current_tool == 1:
			ghost_root.position.y = _stone_height(hp)
		_update_ghost_anchor()
		if direct_place_mode:
			if selected != null and is_instance_valid(selected):
				gizmo.attach(_gizmo_pivot_for(selected))
				gizmo.update_scale(camera)
			else:
				gizmo.detach()
		else:
			gizmo.attach(_gizmo_pivot_for(ghost_root))
			gizmo.update_scale(camera)

func handle_viewport_click(camera: Camera3D, screen_pos: Vector2, is_drag: bool, dt: float) -> bool:
	if not active or current_tool < 0:
		return false
	# 1. Active gizmo drag takes highest priority
	if is_drag and gizmo and gizmo.is_dragging():
		var snap := Input.is_key_pressed(KEY_CTRL)
		var res := gizmo.update_drag(camera, screen_pos, snap)
		if bool(res.get("ok", false)):
			if ghost_staged:
				var np: Vector3 = res["pos"]
				np.x = clampf(np.x, -sand.sand_w * 0.5, sand.sand_w * 0.5)
				np.z = clampf(np.z, -sand.sand_d * 0.5, sand.sand_d * 0.5)
				np.y = clampf(np.y, 0.01, maxf(0.5, tank_h))
				ghost_root.position = np
				ghost_root.basis = (res["basis"] as Basis).orthonormalized()
				ghost_root.scale = res.get("scale", ghost_root.scale)
				if String(res.get("axis", "")) == "Y" and String(res.get("kind", "")) == "move":
					ghost_manual_y = true
				_update_ghost_anchor()
				gizmo.attach(_gizmo_pivot_for(ghost_root))
				_update_transform_readout()
				var rkind: String = String(res.get("kind", ""))
				if rkind == "rotate":
					_update_status("虚影旋转 %s 轴 · %.0f°（Enter 确认，Ctrl 吸附）" % [String(res["axis"]), float(res["delta_scalar"])])
				elif rkind == "scale":
					_update_status("虚影缩放 %s · %.2f×（Shift 等比，Enter 确认）" % [String(res["axis"]), float(res["delta_scalar"])])
				else:
					_update_status("虚影移动 %s 轴 · %.2f m（Enter 确认，Ctrl 吸附）" % [String(res["axis"]), float(res["delta_scalar"])])
			elif selected != null:
				_apply_gizmo_to_selected(res)
		return true

	if not is_drag:
		drag_ready = false
		# 2. Check gizmo handle click first (when staged ghost or selected object exists)
		if gizmo and gizmo.visible and (ghost_staged or selected != null):
			var h := gizmo.pick_handle(camera, screen_pos)
			if h != TransformGizmo.Handle.NONE:
				var target: Node3D = ghost_root if ghost_staged else selected
				gizmo.begin_drag(h, camera, screen_pos, target.position, target.basis, _gizmo_pivot_for(target), target.scale)
				return true
		# 3. Only Edit tool (5) picks/selects arbitrary objects; no raw body-drag conflict with 3D Gizmo
		if current_tool == 5 and not ghost_staged:
			var picked := _pick(camera, screen_pos)
			_highlight(picked)
			return picked != null
	if current_tool == 5:
		return false
	var hit = _raycast_sand_surface(camera, screen_pos)
	if hit == null:
		if not is_drag and direct_place_mode and selected != null:
			_highlight(null)
		return false
	var hp: Vector3 = hit
	last_cursor_hit = hp
	has_cursor_hit = true

	if current_tool == 0:
		sculpt_sand_at(hp, dt if is_drag else 0.08)
		_update_brush_ring(hp)
		return true
	elif not is_drag:
		if current_tool == 4:
			brush_ring_mi.hide()
			if not burrow.start(Vector2(hp.x, hp.z)):
				_update_status("请选择远离石头和缸边的空砂面")
			return true
		if current_tool in [1, 2, 3]:
			_stage_ghost_at(hp)
			if direct_place_mode:
				var placed := confirm_staged_placement()
				if placed != null:
					_highlight(placed)
					_update_status("已放置 · 可拖坐标轴微调，或继续点击砂面放置下一件")
			return true
	return false

func _undo_last() -> void:
	if placed_nodes.size() > 0:
		var last_n: Node3D = placed_nodes.back()
		if is_instance_valid(last_n) and last_n.has_meta("carpet_patches"):
			var patches: Array = last_n.get_meta("carpet_patches")
			if patches.size() > 1:
				patches.pop_back()
				last_n.set_meta("carpet_patches", patches)
				DwarfBabyTears.set_detailed(last_n, styles.detailed, self)
				_update_status("已撤销上一块矮珍珠草坪（剩余 %d 块）" % patches.size())
				return
		_highlight(last_n)
		_delete_object()
		_update_status("已撤销上一个放置对象")

func _clear_placed() -> void:
	_highlight(null)
	burrow.stop()
	if not surface.contacts.is_empty():
		surface.contacts=surface.contacts.filter(func(c): return c.node.has_meta("preset_label") and c.node.is_visible_in_tree())
		adjust_last.disabled = surface.contacts.is_empty()
		adjust_last.button_pressed = false
		_rebuild_sand_geometry()
	for n in placed_nodes: n.queue_free()
	placed_nodes.clear()
	_relist()
	growing_plants.clear()
	_clear_spline_markers()
	_update_status("已清空自定义造景")

func _grow_all_now() -> void:
	for gp in growing_plants:
		var n := gp["node"] as Node3D
		if is_instance_valid(n):
			n.scale = Vector3.ONE * float(gp["target_scale"])
		gp["growth"] = 1.0
	growing_plants.clear()
	_update_status("所有水草嫩芽已长满至成熟形态！")

func _meshes(item: Node3D) -> Array:
	var meshes := item.find_children("*","MeshInstance3D",true,false)
	if item is MeshInstance3D: meshes.append(item)
	return meshes

func register_preset(item: Node3D,kind: int,data: Template,label: String,anchor:=Vector3.ZERO) -> void:
	item.set_meta("initial_transform",item.transform)
	item.set_meta("preset_label",label)
	item.set_meta("anchor",anchor)
	item.set_meta("tool",kind)
	if data: item.set_meta("template",data)
	preset_items.append(item)

func _items() -> Array[Node3D]:
	var items := placed_nodes.duplicate()
	for item in preset_items:
		if item.is_visible_in_tree(): items.append(item)
	return items

func _pick(camera: Camera3D, pos: Vector2) -> Node3D:
	var origin := camera.project_ray_origin(pos)
	var dir := camera.project_ray_normal(pos)
	var nearest := INF
	var best: Node3D
	for item in (_items() if current_tool==5 else placed_nodes):
		if not item.visible or not item.has_meta("tool"): continue
		for part in _meshes(item):
			var mi := part as MeshInstance3D
			var local := mi.to_local(origin)
			var ray := mi.global_basis.inverse()*dir
			if mi.get_aabb().intersects_ray(local,ray)==null: continue
			var faces := mi.mesh.get_faces()
			for i in range(0,faces.size(),3):
				var hit = Geometry3D.ray_intersects_triangle(local,ray,faces[i],faces[i+1],faces[i+2])
				if hit==null: continue
				var p := mi.to_global(hit)
				var dist := origin.distance_squared_to(p)
				if dist<nearest and p.y>=get_sand_height_at(p.x,p.z)-.012:
					nearest=dist
					drag_plane=Plane(Vector3.UP,p.y)
					best=item
	return best

func _relist() -> void:
	var items:=_items()
	select_list.clear()
	select_list.add_item("已放置物件（%d）" % items.size())
	for i in range(items.size()):
		var item := items[i]
		var kind: int=item.get_meta("tool",2)
		var title := "青龙石" if kind==1 else "沉木"
		if item.has_meta("preset_label"): title="预设 · "+str(item.get_meta("preset_label"))
		elif kind==3: title=PLANT_ASSETS[item.get_meta("template").plant_index].name.get_slice(" ",0)
		select_list.add_item("%02d    %s" % [i+1,title])
	select_list.select(items.find(selected)+1)
	ui_state_changed.emit()

func _highlight(item: Node3D) -> void:
	if is_instance_valid(selected):
		for mi in _meshes(selected): mi.material_overlay=null
	selected=item
	drag_ready=false
	selection_actions.visible=item!=null
	_relist()
	if not item:
		if gizmo and not ghost_staged:
			gizmo.detach()
		_update_gizmo_ui()
		return
	for i in 2:
		selection_actions.get_child(0).get_child(i).visible=item.has_meta("template")
	var tint := StandardMaterial3D.new()
	tint.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	tint.albedo_color=Color(.16,1.,.79,.37)
	tint.cull_mode=BaseMaterial3D.CULL_DISABLED
	for mi in _meshes(item): mi.material_overlay=tint
	if gizmo:
		gizmo.attach(_gizmo_pivot_for(item))
		if world and world.get("camera") != null:
			gizmo.update_scale(world.camera)
	_update_gizmo_ui()
	_update_status("已选中 · 拖动红/绿/蓝轴移动或旋转，或直接拖动物件" if item.has_meta("template") else "组合预设可拖动轴微调或整体删除")

func _move_selected(pos: Vector3) -> void:
	var anchor: Vector3=selected.get_meta("anchor",Vector3.ZERO)
	pos+=anchor
	pos.x=clampf(pos.x,-sand.sand_w*.5,sand.sand_w*.5)
	pos.z=clampf(pos.z,-sand.sand_d*.5,sand.sand_d*.5)
	var kind: int=selected.get_meta("tool")
	if kind==1:
		if selected.has_meta("preset_label") and not surface.contacts.any(func(c): return c.node==selected):
			var data: Template=selected.get_meta("template")
			var contact:=Contact.new(data.generate(1),selected.rotation.y)
			contact.node=selected
			contact.depth=data.rock_sink
			contact.bank=data.rock_bank
			contact.progress=1.
			surface.contacts.append(contact)
		selected.position=Vector3(pos.x,selected.position.y,pos.z)
		sand_dirty=true
	else:
		pos.y=get_sand_height_at(pos.x,pos.z)-(.01 if kind==3 else .02)
		selected.position=pos-anchor

func _sync_placement(index: int) -> void:
	if index==1:
		adjust_last.button_pressed=false
		sink=template.rock_sink
		bank_strength=template.rock_bank
		depth_slider.value=sink*100.
		bank_slider.value=bank_strength*100.
	elif index==3:
		plant_idx=template.plant_index
		plant_scale=template.plant_scale
		plant_choice.select(plant_idx)
		plant_slider.value=plant_scale
		fixed_plant_angle=true

func _edit_object() -> void:
	if not selected: return
	editing=selected
	open_generator(selected.get_meta("tool"))

func _save_object() -> void:
	if selected and not selected.has_meta("template"):
		_update_status("组合预设暂不支持保存为生成器资产")
		return
	if not selected and current_tool not in [1,2,3]:
		if _items().is_empty():
			_update_status("先放置物件，或在程序化生成器中保存模型")
			return
		_select_tool(5)
		_update_status("先点击石头、沉木或水草，再保存资产")
		return
	if selected: _edit_object()
	else:
		if current_tool==3:
			template.plant_index=plant_idx
			template.plant_scale=plant_scale
		elif current_tool==1:
			template.rock_sink=sink
			template.rock_bank=bank_strength
		open_generator(current_tool)
	generator.library.open(true)

func _copy_object() -> void:
	if not selected: return
	var kind: int=selected.get_meta("tool")
	template=selected.get_meta("template").duplicate(true)
	_sync_placement(kind)
	ghost_built_key=""
	_select_tool(kind)
	_update_status("点击空砂面放置副本")

func _delete_object() -> void:
	if not selected: return
	var item := selected
	_highlight(null)
	placed_nodes.erase(item)
	for i in range(surface.contacts.size()-1,-1,-1):
		if surface.contacts[i].node==item:
			surface.contacts.remove_at(i)
			adjust_last.disabled=surface.contacts.is_empty()
			adjust_last.button_pressed=false
			_rebuild_sand_geometry()
	if item.has_meta("preset_label"): item.hide()
	else: item.queue_free()
	_relist()
	_update_status("已移除选中物件")

func _replace_selected(result: Template,index: int) -> void:
	var pos := selected.position
	var order := placed_nodes.find(selected)
	var replaces := order<0 or selected.has_meta("replaces_preset")
	_delete_object()
	template=result
	_sync_placement(index)
	current_tool=index
	if index==3: _spawn_plant_asset(pos)
	else: _place_template(pos)
	var replacement: Node3D=placed_nodes.pop_back()
	if replaces: replacement.set_meta("replaces_preset",true)
	placed_nodes.insert(placed_nodes.size() if order<0 else order,replacement)
	if index==1:
		surface.contacts[-1].progress=1.
		surface.contacts.sort_custom(func(a,b): return placed_nodes.find(a.node)<placed_nodes.find(b.node))
		_rebuild_sand_geometry()
	_select_tool(5)
	_highlight(replacement)

func _update_status(msg: String) -> void:
	if status_lbl:
		status_lbl.text = msg

func demo_burrow() -> void:
	brush_ring_mi.hide()
	for x in [0.0, -0.52, 0.52, -0.96, 0.96]:
		if burrow.start(Vector2(x, minf(sand.sand_d*0.5-.22,.53))):
			return
	_update_status("前景空间不足，请点击一处空砂面")

func _select_tool(index: int) -> void:
	_cancel_staged_placement(true)
	if selected: _highlight(null)
	summary.visible = index in [1, 2]
	current_tool = index
	for k in tool_panels:
		tool_panels[k].visible = k == index
	for k in range(tool_buttons.size()):
		tool_buttons[k].set_pressed_no_signal(k == index)
	brush_ring_mi.hide()
	ghost_root.hide()
	if ghost_anchor_mi:
		ghost_anchor_mi.hide()
	if gizmo:
		gizmo.detach()
	_rebuild_ghost_mesh()
	if index in [1, 2]:
		summary.text = "%s   #%04d   ·   %d°" % ["青龙石" if index == 1 else "盆景沉木", template.seed_for(index), roundi(rad_to_deg(template.yaw(index)))]
	_update_status("移动鼠标预览 · 点击砂面锁定虚影并用坐标轴微调" if index in [1, 2, 3] else "左键雕刻 · 右键旋转视角")
	if index == 4:
		_update_status("点击空砂面卧沙 · 按 B 起身")
	if index==5:
		_relist()
		tool_scroll.scroll_vertical=0
		_update_status("点击物件选中并用坐标轴移动/旋转，也可从列表选择")

func open_generator(index: int) -> void:
	if generator.visible:
		return
	ui_panel.hide()
	ghost_root.hide()
	if ghost_anchor_mi:
		ghost_anchor_mi.hide()
	if gizmo:
		gizmo.detach()
	brush_ring_mi.hide()
	generator.back_button.text = "‹  返回造景" if active else "‹  返回鱼缸"
	generator.replacing=editing!=null
	if editing:
		generator.open(editing.get_meta("template"),index)
		generator.library.current.erase(index)
		generator.library.names.erase(index)
		generator.back_button.text="‹  取消修改"
	else:
		generator.open(template, index)

func _generator_closed(result: Template, index: int) -> void:
	ui_panel.visible = active and use_legacy_panel
	var target := editing
	editing=null
	if target and not generator.direct_place and (not result or index==target.get_meta("tool")):
		if result: _replace_selected(result,index)
		return
	if result:
		template = result
		_sync_placement(index)
		ghost_built_key = ""
		_select_tool(index)
	else:
		_select_tool(current_tool)

func _build_ui(canvas: CanvasLayer) -> void:
	ui_panel = Control.new()
	ui_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_panel.hide()
	canvas.add_child(ui_panel)
	ui_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var header := PanelContainer.new()
	ui_panel.add_child(header)
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	header.custom_minimum_size.y = HEADER_HEIGHT
	header.add_theme_stylebox_override("panel", generator._style(Color("11212d"), 12))
	var bar := generator._row(header, 16)
	generator._button(bar, "‹  返回鱼缸", apply_requested.emit)
	generator._label(bar, "造景编辑", 21).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	generator.plants=PLANT_ASSETS
	styles.add_button(bar,generator)
	save_tank_btn = generator._button(bar, "保存鱼缸", func() -> void: save_requested.emit(), true)
	generator._button(bar,"保存资产",_save_object)
	generator._button(bar,"我的资产",func():
		open_generator(2 if current_tool==2 else 1)
		generator.library.open(false)
	)
	generator_button = generator._button(bar, "程序化生成    G", func(): open_generator(2 if current_tool == 2 else 1), true)
	generator_button.custom_minimum_size.x = 180

	var panel := PanelContainer.new()
	ui_panel.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_top = HEADER_HEIGHT
	panel.offset_left = -PANEL_WIDTH
	panel.add_theme_stylebox_override("panel", generator._style(Color("142532"), 16))
	var column := VBoxContainer.new()
	panel.add_child(column)
	column.add_theme_constant_override("separation", 14)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	var scroll := tool_scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	scroll.add_child(v)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	generator._label(v, "造景工具", 18)

	# Tank preset selector (default: empty tank; switchable to default aquascape tank)
	generator._label(v, "鱼缸选择", 13)
	var erow := HBoxContainer.new(); v.add_child(erow)
	tank_choice = OptionButton.new()
	tank_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tank_choice.add_item("空缸（平沙）", 0)
	tank_choice.add_item("默认生态缸", 1)
	tank_choice.add_item("潮汐缸（7字形深浅）", 2)
	tank_choice.select(0)
	tank_choice.item_selected.connect(func(idx):
		if idx == 0: start_blank_empty_scene()
		elif idx == 1: restore_default_scene()
		else: start_tidal_tank_scene()
	)
	erow.add_child(tank_choice)
	var tank_btns := HBoxContainer.new()
	tank_btns.add_theme_constant_override("separation", 6)
	v.add_child(tank_btns)
	var b_rst := Button.new(); b_rst.text = "重置当前"; b_rst.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_rst.pressed.connect(func():
		if tank_choice.selected == 1: restore_default_scene()
		elif tank_choice.selected == 2: start_tidal_tank_scene()
		else: start_blank_empty_scene()
	)
	tank_btns.add_child(b_rst)
	load_save_btn = Button.new(); load_save_btn.text = "读取存档"; load_save_btn.disabled = true; load_save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_save_btn.pressed.connect(func() -> void: load_requested.emit())
	tank_btns.add_child(load_save_btn)

	var stock_btns := HBoxContainer.new()
	stock_btns.add_theme_constant_override("separation", 6)
	v.add_child(stock_btns)
	var b_clear_bio := Button.new(); b_clear_bio.text = "清空生物"; b_clear_bio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_clear_bio.pressed.connect(func() -> void: clear_livestock_requested.emit())
	var b_def_bio := Button.new(); b_def_bio.text = "放入默认生物"; b_def_bio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_def_bio.pressed.connect(func() -> void: default_livestock_requested.emit())
	stock_btns.add_child(b_clear_bio); stock_btns.add_child(b_def_bio)

	generator._label(v, "过滤器选择", 13)
	filter_choice = OptionButton.new()
	filter_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_choice.add_item("经典外置百合管", 0)
	filter_choice.add_item("潮汐低位涌浪泵", 1)
	filter_choice.add_item("溪流造浪强流器", 2)
	filter_choice.select(0)
	filter_choice.item_selected.connect(func(idx): filter_mode_changed.emit(idx))
	v.add_child(filter_choice)

	tide_panel = VBoxContainer.new()
	tide_panel.add_theme_constant_override("separation", 6)
	tide_panel.visible = false
	v.add_child(tide_panel)
	tide_status_lbl = generator._label(tide_panel, "潮汐状态：涨潮满水 100%", 13, Color("86edd8"))
	tide_test_btn = generator._button(tide_panel, "落水测试  ↓", func(): pass, true)
	tide_auto_chk = CheckBox.new()
	tide_auto_chk.text = "自动涨落循环"
	tide_panel.add_child(tide_auto_chk)

	# Adjustable tank size (宽 × 进深 × 高，最低高度 0.65m 支持矮溪流缸)
	size_lbl = Label.new(); size_lbl.text = "缸内宽 × 进深 × 高  %.1f × %.1f × %.2f m" % [sand.sand_w, sand.sand_d, tank_h]
	size_lbl.add_theme_font_size_override("font_size", 13); v.add_child(size_lbl)
	size_row = HBoxContainer.new(); v.add_child(size_row)
	var szrow := size_row
	var sl_w := HSlider.new(); sl_w.min_value = 1.8; sl_w.max_value = 5.0; sl_w.step = 0.2; sl_w.value = sand.sand_w; sl_w.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sl_d := HSlider.new(); sl_d.min_value = 1.0; sl_d.max_value = 3.0; sl_d.step = 0.1; sl_d.value = sand.sand_d; sl_d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sl_h := HSlider.new(); sl_h.min_value = 0.65; sl_h.max_value = 1.65; sl_h.step = 0.05; sl_h.value = tank_h; sl_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var update_size := func():
		_rebuild_footprint_grid()
		_rebuild_sand_geometry()
		size_lbl.text = "缸内宽 × 进深 × 高  %.1f × %.1f × %.2f m" % [sand.sand_w, sand.sand_d, tank_h]
		if world and world.has_method("_fit_tank_to_sand"):
			world._fit_tank_to_sand()
			world._update_camera_transform()
	sl_w.value_changed.connect(func(val): sand.sand_w = val; update_size.call())
	sl_d.value_changed.connect(func(val): sand.sand_d = val; update_size.call())
	sl_h.value_changed.connect(func(val): tank_h = val; update_size.call())
	sl_w.name="TankWidth"
	sl_d.name="TankDepth"
	sl_h.name="TankHeight"
	sl_w.tooltip_text="缸内宽度（左右）"
	sl_d.tooltip_text="缸内进深（前后）"
	sl_h.tooltip_text="鱼缸高度（最低 0.65m 可做矮溪流缸）"
	szrow.add_child(sl_w); szrow.add_child(sl_d); szrow.add_child(sl_h)

	# Tool selector row
	var tbox := GridContainer.new(); tbox.columns = 2
	tbox.add_theme_constant_override("h_separation", 6); tbox.add_theme_constant_override("v_separation", 5)
	v.add_child(tbox)
	v.move_child(tbox, 1)
	var sub_sand := VBoxContainer.new()
	var sub_plant := VBoxContainer.new()
	var stone_options := VBoxContainer.new()
	var ray_options := VBoxContainer.new()
	tool_panels = {0: sub_sand, 1: stone_options, 3: sub_plant, 4: ray_options}

	var tnames: Array[String] = ["底砂雕刻", "生成石头", "生成沉木", "水草摆放"]
	for i in range(4):
		var b := Button.new(); b.custom_minimum_size.y = 38; b.text = tnames[i]; b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		tool_buttons.append(b)
		b.toggle_mode = true
		b.pressed.connect(func():
			if idx in [1, 2]:
				b.set_pressed_no_signal(current_tool == idx)
				open_generator(idx)
			else:
				_select_tool(idx)
		)
		tbox.add_child(b)

	var ray_btn := generator._button(v,"魟鱼卧沙   B",func(): _select_tool(4); tool_buttons[4].button_pressed = true)
	ray_btn.toggle_mode = true
	tool_buttons.append(ray_btn)
	var select_btn := generator._button(tbox,"选择 / 移动",func(): _select_tool(5))
	select_btn.toggle_mode=true
	tool_buttons.append(select_btn)
	tbox.move_child(select_btn,0)
	ray_btn.reparent(tbox)
	var selection_panel := VBoxContainer.new()
	tool_panels[5]=selection_panel
	v.add_child(selection_panel)
	v.move_child(selection_panel,2)
	selection_panel.add_child(select_list)
	select_list.fit_to_longest_item=false
	select_list.item_selected.connect(func(i): _highlight(_items()[i-1] if i else null))
	selection_panel.add_child(selection_actions)
	var actions_row := generator._row(selection_actions,5)
	generator._button(actions_row,"编辑物件",_edit_object,true)
	generator._button(actions_row,"复制",_copy_object)
	generator._button(actions_row,"删除",_delete_object)
	selection_actions.hide()
	selection_panel.hide()

	# Shared Blender-style 3D Gizmo Control Panel (visible while ghost staged or object selected)
	gizmo_panel = VBoxContainer.new()
	gizmo_panel.add_theme_constant_override("separation", 6)
	gizmo_panel.visible = false
	v.add_child(gizmo_panel)
	v.move_child(gizmo_panel, 2)

	stage_actions_row = HBoxContainer.new()
	stage_actions_row.add_theme_constant_override("separation", 6)
	stage_actions_row.visible = false
	gizmo_panel.add_child(stage_actions_row)
	var confirm_btn := generator._button(stage_actions_row, "✓ 确认放置  Enter", confirm_staged_placement, true)
	confirm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cancel_btn := generator._button(stage_actions_row, "取消  Esc", func() -> void: _cancel_staged_placement(true); _update_status("已取消本次虚影定位"))
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var mode_row := GridContainer.new()
	mode_row.columns = 2
	mode_row.add_theme_constant_override("h_separation", 6)
	mode_row.add_theme_constant_override("v_separation", 4)
	gizmo_panel.add_child(mode_row)
	var m_labels := ["全部 Q", "移动 W", "旋转 E", "缩放 S"]
	gizmo_mode_btns.clear()
	for mi in range(4):
		var mb := Button.new()
		mb.text = m_labels[mi]
		mb.toggle_mode = true
		mb.focus_mode = Control.FOCUS_NONE
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var mid := mi
		mb.pressed.connect(func() -> void: set_gizmo_mode(mid))
		mode_row.add_child(mb)
		gizmo_mode_btns.append(mb)
	gizmo_mode_btns[0].set_pressed_no_signal(true)

	var scale_row := HBoxContainer.new()
	scale_row.add_theme_constant_override("separation", 6)
	gizmo_panel.add_child(scale_row)
	gizmo_scale_lbl = Label.new()
	gizmo_scale_lbl.text = "等比缩放  1.00×"
	gizmo_scale_lbl.add_theme_font_size_override("font_size", 12)
	gizmo_scale_lbl.custom_minimum_size.x = 96
	scale_row.add_child(gizmo_scale_lbl)
	gizmo_scale_slider = HSlider.new()
	gizmo_scale_slider.min_value = 0.25
	gizmo_scale_slider.max_value = 3.0
	gizmo_scale_slider.step = 0.05
	gizmo_scale_slider.value = 1.0
	gizmo_scale_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gizmo_scale_slider.value_changed.connect(func(val: float) -> void: _apply_uniform_scale_to_active(val))
	scale_row.add_child(gizmo_scale_slider)

	var quick_row := HBoxContainer.new()
	quick_row.add_theme_constant_override("separation", 4)
	gizmo_panel.add_child(quick_row)
	var snap_btn := generator._button(quick_row, "贴砂", _snap_active_to_sand)
	snap_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rst_btn := generator._button(quick_row, "归零旋转", _reset_active_rotation)
	rst_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rsts_btn := generator._button(quick_row, "归零缩放", _reset_active_scale)
	rsts_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	transform_readout = Label.new()
	transform_readout.add_theme_font_size_override("font_size", 12)
	transform_readout.add_theme_color_override("font_color", Color(0.76, 0.94, 0.98))
	gizmo_panel.add_child(transform_readout)
	v.add_child(ray_options)
	v.move_child(ray_options,3)
	ray_options.hide()
	ray_options.add_theme_constant_override("separation",8)
	var phase_label := generator._label(ray_options,"点击砂面选择卧沙位置",15,Color("86edd8"))
	burrow.phase_changed.connect(func(text): phase_label.text = text)
	generator._button(ray_options,"在前景演示",demo_burrow)
	var actions := generator._row(ray_options)
	generator._button(actions,"立即起身",burrow.wake).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	generator._button(actions,"移除魟鱼",burrow.stop).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stay := CheckBox.new()
	stay.text = "保持卧沙，直到手动起身"
	stay.toggled.connect(func(on): burrow.rest_seconds = 0.0 if on else 6.0)
	ray_options.add_child(stay)

	# --- 0. Sand Sculpt Controls ---
	v.add_child(sub_sand)
	var srow := HBoxContainer.new(); sub_sand.add_child(srow)
	var s_names: Array[String] = ["隆起", "凹陷", "平滑"]
	for i in range(3):
		var sn: String = s_names[i]
		var sb_b := Button.new(); sb_b.text = sn; sb_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var midx := i
		sb_b.pressed.connect(func(): sand_mode = midx)
		srow.add_child(sb_b)
	brush_lbl = Label.new(); brush_lbl.text = "笔刷半径: %.2f m" % brush_radius; brush_lbl.add_theme_font_size_override("font_size", 13)
	var sl_r := HSlider.new(); sl_r.min_value = 0.08; sl_r.max_value = 0.72; sl_r.step = 0.02; sl_r.value = brush_radius
	sl_r.value_changed.connect(func(val): brush_radius = val; brush_lbl.text = "笔刷半径: %.2f m" % val)
	sub_sand.add_child(brush_lbl); sub_sand.add_child(sl_r)

	# ZRemesher-style Multi-Res + Taubin Volume-Preserving Remesh!
	var rm_l := Label.new(); rm_l.text = "底砂控制网格 · 分辨率"; rm_l.add_theme_font_size_override("font_size", 13)
	sub_sand.add_child(rm_l)
	var res_row := HBoxContainer.new(); sub_sand.add_child(res_row)
	var res_opts := [["低 48", 48, 26], ["中 84", 84, 46], ["高 120", 120, 66]]
	for ro in res_opts:
		var rb := Button.new(); rb.text = String(ro[0]); rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tnx: int = int(ro[1]); var tnz: int = int(ro[2])
		rb.pressed.connect(func(): resample_and_remesh(tnx, tnz, 2))
		res_row.add_child(rb)
	var btn_remesh := Button.new(); btn_remesh.text = "🔄 平滑重构底砂"
	btn_remesh.pressed.connect(func(): resample_and_remesh(sand.nx, sand.nz, 4))
	sub_sand.add_child(btn_remesh)
	var chk_sm := CheckButton.new(); chk_sm.text = "平滑着色（关闭显示切面）"; chk_sm.button_pressed = smooth_sand_shading
	chk_sm.toggled.connect(func(on):
		smooth_sand_shading = on
		if live_sand_mi and live_sand_mi.material_override is ShaderMaterial:
			(live_sand_mi.material_override as ShaderMaterial).set_shader_parameter("facet_blend", (0.0 if styles.detailed else .35) if on else 1.0)
	)
	sub_sand.add_child(chk_sm)

	v.add_child(summary)
	v.move_child(summary, 2)
	v.add_child(stone_options)
	v.move_child(stone_options, 3)
	stone_options.hide()
	stone_options.add_theme_constant_override("separation", 8)
	var depth_label := generator._label(stone_options, "入砂深度   30%", 15)
	depth_slider.max_value = 60
	depth_slider.value = sink*100
	depth_slider.value_changed.connect(func(value):
		sink = value/100.0
		depth_label.text = "入砂深度   %d%%" % value
		_adjust_stone()
	)
	stone_options.add_child(depth_slider)
	var bank_label := generator._label(stone_options, "边缘堆砂   75%", 15)
	bank_slider.value = bank_strength*100
	bank_slider.value_changed.connect(func(value):
		bank_strength = value/100.0
		bank_label.text = "边缘堆砂   %d%%" % value
		_adjust_stone()
	)
	stone_options.add_child(bank_slider)
	adjust_last.text = "同步调整上一块石头"
	adjust_last.toggled.connect(func(on):
		if on: _adjust_stone()
	)
	adjust_last.disabled = true
	stone_options.add_child(adjust_last)
	generator._label(stone_options, "按石高计算，触及缸底时停止下沉", 13, Color("a0b8c3"))
	summary.hide()
	tool_buttons[0].button_pressed = true
	# --- 3. Plant & Coral Placement ---
	sub_plant.visible = false; v.add_child(sub_plant)
	var opt := plant_choice
	for p in PLANT_ASSETS: opt.add_item(String(p["name"]))
	opt.item_selected.connect(func(idx): fixed_plant_angle=false; plant_idx = idx; _rebuild_ghost_mesh())
	sub_plant.add_child(opt)
	var psl := Label.new(); psl.text = "植物缩放"; psl.add_theme_font_size_override("font_size", 13)
	var sl_ps := plant_slider; sl_ps.min_value = .3; sl_ps.max_value = 2.5; sl_ps.step = 0.05; sl_ps.value = plant_scale
	sl_ps.value_changed.connect(func(val):
		plant_scale = val
		if ghost_staged and current_tool == 3:
			ghost_root.scale = Vector3.ONE * val
			_update_ghost_anchor()
			gizmo.attach(_gizmo_pivot_for(ghost_root))
			_update_transform_readout()
		else:
			_rebuild_ghost_mesh()
	)
	sub_plant.add_child(psl); sub_plant.add_child(sl_ps)

	# Bottom Undo / Clear / Assemble CTA
	var brow := HBoxContainer.new(); column.add_child(brow)
	var ub := Button.new(); ub.text = "↩ 撤销"; ub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ub.pressed.connect(_undo_last)
	var cb := Button.new(); cb.text = "清空新增"; cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cb.pressed.connect(_clear_placed)
	brow.add_child(ub); brow.add_child(cb)

	apply_btn = Button.new()
	apply_btn.text = "装入鱼缸并运行    Tab"
	apply_btn.add_theme_color_override("font_color", Color(0.06, 0.14, 0.18))
	var cta_sb := StyleBoxFlat.new()
	cta_sb.bg_color = Color(0.32, 0.88, 0.92)
	cta_sb.set_corner_radius_all(8)
	cta_sb.content_margin_top = 6; cta_sb.content_margin_bottom = 6
	apply_btn.add_theme_stylebox_override("normal", cta_sb)
	apply_btn.pressed.connect(apply_requested.emit)
	column.add_child(apply_btn)

	status_lbl = Label.new()
	status_lbl.text = "移动鼠标查看虚影 · 左键操作 · 右键拖拽旋转"
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	status_lbl.add_theme_font_size_override("font_size", 13)
	status_lbl.add_theme_color_override("font_color", Color(0.65, 0.88, 0.96))
	column.add_child(status_lbl)
	column.move_child(status_lbl, 1)
	canvas.add_child(generator)
	generator.closed.connect(_generator_closed)
