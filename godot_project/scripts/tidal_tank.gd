extends Node3D

# =============================================================================
# 7 字形（左深右浅倒 L）跌落潮汐缸 · Seamless Drop-Off Tidal Tank
# - 整片 L 形前/后超白玻璃（无中间竖缝）+ 物理切割绿边 + 一体式石板底座
# - 单一连续水面（连通器原理，绝无中间分割线）+ 水平分层体积雾（无垂直雾缝）
# - 左侧深水区: x ∈ [-1.60, -0.06], y ∈ [0.0, 1.45]
# - 右侧抬高浅水潮汐台地: x ∈ [-0.06, +1.60], y ∈ [0.72, 1.45]
# - 支持造景编辑模式下玻璃缸体全程可见，并支持在深/浅双层砂面直接放石种草
# =============================================================================

const HALF_X := 1.60
const HALF_Z := 0.85
const TANK_H := 1.45
const GLASS_T := 0.028
const DROP_X := -0.06
const SHELF_Y := 0.72

const DEEP_SAND_BASE := 0.09
const WATER_LOW := 0.80   # 退潮：整缸左右同步落水，浅滩大部分自然露出水面
const WATER_HIGH := 1.28  # 涨潮：整缸统一高水位，淹没浅水台地

var active := false
var edit_mode := false
var tide := 1.0          # 0.0 = 退潮露滩, 1.0 = 涨潮满水
var target_tide := 1.0
var auto_cycle := false
var cycle_time := 0.0
var water_y := WATER_HIGH

const CoralPack = preload("res://scripts/coral_anemone_pack.gd")

var water_only_nodes: Array[Node3D] = []
var glass_nodes: Array[Node3D] = []
var coral_nodes: Array[Node3D] = []
var water_mi: MeshInstance3D
var water_mat: ShaderMaterial
var upper_fog: FogVolume
var lower_fog: FogVolume
var deep_sand_mat: ShaderMaterial
var shallow_sand_mat: ShaderMaterial
var rock_nodes: Array[MeshInstance3D] = []
var rock_mats: Array[ShaderMaterial] = []
var rng := RandomNumberGenerator.new()

signal tide_changed(level: float, moving_dir: int)

func setup(
	shader_water: Shader,
	shader_caustics: Shader,
	glass_pane_mat: ShaderMaterial,
	glass_edge_mat: ShaderMaterial
) -> void:
	rng.seed = 202619
	hide()
	_build_glass_shell(glass_pane_mat, glass_edge_mat)
	_build_pedestal()
	_build_sand_and_rocks(shader_caustics)
	_build_continuous_water(shader_water)
	_build_horizontal_fog_volumes()
	_apply_tide_visuals()

func set_active(on: bool) -> void:
	active = on
	visible = on
	if on:
		_apply_edit_visibility()
		_apply_tide_visuals()

func set_edit_mode(on: bool) -> void:
	edit_mode = on
	if active:
		_apply_edit_visibility()

func _apply_edit_visibility() -> void:
	# 玻璃缸体在编辑模式下始终保持可见！仅隐藏水面与体积雾，方便清晰看到异形缸轮廓
	for g in glass_nodes:
		if is_instance_valid(g):
			g.visible = true
	for w in water_only_nodes:
		if is_instance_valid(w):
			w.visible = not edit_mode
	var wl := -10.0 if edit_mode else water_y
	if deep_sand_mat:
		deep_sand_mat.set_shader_parameter("water_level", wl)
	if shallow_sand_mat:
		shallow_sand_mat.set_shader_parameter("water_level", wl)
	for rm in rock_mats:
		rm.set_shader_parameter("water_level", wl)
	for cn in coral_nodes:
		CoralPack.set_water_level(cn, wl)

func set_detailed(value: bool) -> void:
	for cn in coral_nodes:
		CoralPack.set_detailed(cn, value)

func toggle_tide() -> void:
	auto_cycle = false
	target_tide = 0.0 if target_tide > 0.5 else 1.0
	tide_changed.emit(tide, 1 if target_tide > tide else -1)

func set_target_tide(val: float) -> void:
	auto_cycle = false
	target_tide = clampf(val, 0.0, 1.0)
	tide_changed.emit(tide, 1 if target_tide > tide else -1)

func reset_tide() -> void:
	auto_cycle = false
	target_tide = 1.0
	tide = 1.0
	cycle_time = 0.0
	_apply_tide_visuals()
	tide_changed.emit(tide, 0)

func shallow_sand_height(x: float, z: float = 0.0) -> float:
	var t := clampf((x - DROP_X) / (HALF_X - DROP_X), 0.0, 1.0)
	var ridge := 0.016 * sin(z * 2.1 + x * 1.6)
	# 从跌落沿口 0.78 缓坡抬升至右侧 1.04，退潮(0.86)时右半滩自然露水
	return SHELF_Y + 0.06 + pow(t, 1.15) * 0.26 + ridge

func deep_sand_height(x: float, z: float = 0.0) -> float:
	var t := clampf((x + HALF_X) / (DROP_X + HALF_X), 0.0, 1.0)
	var slope := pow(t, 2.0) * 0.055
	var ripple := 0.012 * cos(x * 2.8 - z * 2.0)
	return DEEP_SAND_BASE + slope + ripple

func sand_height_at(x: float, z: float = 0.0) -> float:
	return deep_sand_height(x, z) if x < DROP_X else shallow_sand_height(x, z)

func get_tide_status_text() -> String:
	var pct := int(round(tide * 100.0))
	if absf(tide - target_tide) > 0.015:
		return ("涨潮中 %d%%" if target_tide > tide else "落水中 %d%%") % pct
	return ("涨潮满水 %d%%" if tide >= 0.5 else "退潮露滩 %d%%") % pct

func constrain_fish_geometry(pos: Vector3, vel: Vector3, steer: Vector3) -> Dictionary:
	# 保持鱼群默认游动行为，仅做 7 字形玻璃边界防穿模约束
	var next_steer := steer
	var p := pos
	var v := vel
	if p.x > DROP_X - 0.06:
		var floor_y := maxf(SHELF_Y + 0.12, shallow_sand_height(p.x, p.z) + 0.08)
		if p.y < floor_y:
			p.y = floor_y
			next_steer.y += 4.0
		var max_y := maxf(floor_y + 0.04, water_y - 0.09)
		if water_y - shallow_sand_height(p.x, p.z) < 0.15:
			next_steer.x -= 6.5
		if p.y > max_y:
			next_steer.y -= (p.y - max_y) * 9.0
	else:
		var deep_floor := deep_sand_height(p.x, p.z) + 0.14
		if p.y < deep_floor:
			next_steer.y += (deep_floor - p.y) * 9.0
		if p.y > water_y - 0.12:
			next_steer.y -= (p.y - (water_y - 0.12)) * 9.0
		if p.y < SHELF_Y + 0.08 and p.x > DROP_X - 0.14:
			next_steer.x -= (p.x - (DROP_X - 0.14)) * 16.0
			if p.x > DROP_X - 0.08:
				p.x = DROP_X - 0.08
				v.x = -absf(v.x) * 0.5
	return {"pos": p, "vel": v, "steer": next_steer}

func _process(dt: float) -> void:
	if not active:
		return
	if auto_cycle:
		cycle_time += dt * 0.55
		target_tide = 0.5 + 0.5 * sin(cycle_time)

	var rate := 0.28 if not auto_cycle else 0.65
	if absf(target_tide - tide) > 0.001:
		tide = move_toward(tide, target_tide, dt * rate)
	else:
		tide = target_tide

	_apply_tide_visuals()

func _apply_tide_visuals() -> void:
	var s := smoothstep(0.0, 1.0, tide)
	water_y = lerpf(WATER_LOW, WATER_HIGH, s)

	if water_mi:
		water_mi.position.y = water_y
		water_mat.set_shader_parameter("wave_height", lerpf(0.012, 0.022, s))

	# 水平分层体积雾：上层横跨全缸宽度（零垂直缝），下层仅填深水区
	if upper_fog:
		var uh := maxf(0.03, water_y - SHELF_Y)
		upper_fog.size = Vector3(HALF_X * 2.0 - 0.04, uh, HALF_Z * 2.0 - 0.04)
		upper_fog.position = Vector3(0.0, SHELF_Y + uh * 0.5, 0.0)
		upper_fog.visible = (not edit_mode) and (water_y > SHELF_Y + 0.04)
	if lower_fog:
		var dw := (DROP_X + HALF_X) - 0.04
		var lh := SHELF_Y - 0.03
		lower_fog.size = Vector3(dw, lh, HALF_Z * 2.0 - 0.04)
		lower_fog.position = Vector3((-HALF_X + DROP_X) * 0.5, lh * 0.5 + 0.015, 0.0)
		lower_fog.visible = not edit_mode

	if not edit_mode:
		if deep_sand_mat:
			deep_sand_mat.set_shader_parameter("water_level", water_y)
		if shallow_sand_mat:
			shallow_sand_mat.set_shader_parameter("water_level", water_y)
		for rm in rock_mats:
			rm.set_shader_parameter("water_level", water_y)
		for cn in coral_nodes:
			CoralPack.set_water_level(cn, water_y)

func _build_l_pane_mesh(x_left: float, x_drop: float, x_right: float, y_bot: float, y_shelf: float, y_top: float, z: float, flip_normal: bool) -> ArrayMesh:
	# 整片 7 字形（┏）单面无缝玻璃，用 2 个共面无缝矩形三角形带组成，中间共享顶点无折痕
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := Vector3(0, 0, -1 if flip_normal else 1)
	var v_bl := Vector3(x_left,  y_bot,   z)
	var v_bd := Vector3(x_drop,  y_bot,   z)
	var v_sd := Vector3(x_drop,  y_shelf, z)
	var v_sr := Vector3(x_right, y_shelf, z)
	var v_tr := Vector3(x_right, y_top,   z)
	var v_tl := Vector3(x_left,  y_top,   z)
	var v_sl := Vector3(x_left,  y_shelf, z)
	var tris := [
		# Godot 正面为顺时针（从 +Z 看）：下方深水矩形
		[v_bl, v_sl, v_sd],
		[v_bl, v_sd, v_bd],
		# 上方通长矩形（横跨整缸无竖缝）
		[v_sl, v_tl, v_tr],
		[v_sl, v_tr, v_sr],
	]
	for tri in tris:
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1] if not flip_normal else tri[2]
		var c: Vector3 = tri[2] if not flip_normal else tri[1]
		for v in [a, b, c]:
			st.set_normal(n)
			st.set_uv(Vector2((v.x - x_left) / (x_right - x_left), (y_top - v.y) / (y_top - y_bot)))
			st.add_vertex(v)
	return st.commit()

func _build_glass_shell(pane_mat: ShaderMaterial, edge_mat: ShaderMaterial) -> void:
	var deep_w := DROP_X + HALF_X
	var deep_cx := (-HALF_X + DROP_X) * 0.5
	var sh_w := HALF_X - DROP_X
	var sh_cx := (DROP_X + HALF_X) * 0.5
	var sh_h := TANK_H - SHELF_Y
	var sh_cy := SHELF_Y + sh_h * 0.5
	var hz_in := HALF_Z
	var hz_out := HALF_Z + GLASS_T

	# 1. 前/后 整片 7 字形双层玻璃（彻底消除中间垂直玻璃缝！）
	var l_faces := [
		{"x0": -HALF_X - GLASS_T, "xd": DROP_X + GLASS_T, "x1": HALF_X + GLASS_T, "z":  hz_out, "flip": false},
		{"x0": -HALF_X,           "xd": DROP_X,           "x1": HALF_X,           "z":  hz_in,  "flip": true},
		{"x0": -HALF_X - GLASS_T, "xd": DROP_X + GLASS_T, "x1": HALF_X + GLASS_T, "z": -hz_out, "flip": true},
		{"x0": -HALF_X,           "xd": DROP_X,           "x1": HALF_X,           "z": -hz_in,  "flip": false},
	]
	for lf in l_faces:
		var mi := MeshInstance3D.new()
		mi.mesh = _build_l_pane_mesh(lf.x0, lf.xd, lf.x1, 0.0, SHELF_Y, TANK_H, lf.z, lf.flip)
		mi.material_override = pane_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		glass_nodes.append(mi)

	# 2. 左/右/跌落立面 玻璃面片
	var side_panes := [
		# 最左侧全高玻璃墙
		{"size": Vector2(hz_out * 2.0, TANK_H), "pos": Vector3(-HALF_X - GLASS_T, TANK_H * 0.5, 0.0), "rot": Vector3(0, -90, 0)},
		{"size": Vector2(hz_in  * 2.0, TANK_H), "pos": Vector3(-HALF_X,           TANK_H * 0.5, 0.0), "rot": Vector3(0,  90, 0)},
		# 最右侧浅台玻璃墙
		{"size": Vector2(hz_out * 2.0, sh_h), "pos": Vector3(HALF_X + GLASS_T, sh_cy, 0.0), "rot": Vector3(0,  90, 0)},
		{"size": Vector2(hz_in  * 2.0, sh_h), "pos": Vector3(HALF_X,           sh_cy, 0.0), "rot": Vector3(0, -90, 0)},
		# 中间跌落垂直底墙（仅从 0.0 到 SHELF_Y，不延伸进水体！）
		{"size": Vector2(hz_out * 2.0, SHELF_Y), "pos": Vector3(DROP_X + GLASS_T * 0.5, SHELF_Y * 0.5, 0.0), "rot": Vector3(0,  90, 0)},
		{"size": Vector2(hz_in  * 2.0, SHELF_Y), "pos": Vector3(DROP_X,                 SHELF_Y * 0.5, 0.0), "rot": Vector3(0, -90, 0)},
	]
	for p in side_panes:
		var mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = p.size
		mi.mesh = qm
		mi.position = p.pos
		mi.rotation_degrees = p.rot
		mi.material_override = pane_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		glass_nodes.append(mi)

	# 3. 28mm 超白切割玻璃绿边（仅描外部 L 形轮廓，不切割水面）
	var strips := [
		# 顶部四边
		{"size": Vector3(HALF_X * 2.0 + GLASS_T * 2.0, 0.012, GLASS_T), "pos": Vector3(0.0, TANK_H,  hz_in + GLASS_T * 0.5)},
		{"size": Vector3(HALF_X * 2.0 + GLASS_T * 2.0, 0.012, GLASS_T), "pos": Vector3(0.0, TANK_H, -hz_in - GLASS_T * 0.5)},
		{"size": Vector3(GLASS_T, 0.012, hz_in * 2.0), "pos": Vector3(-HALF_X - GLASS_T * 0.5, TANK_H, 0.0)},
		{"size": Vector3(GLASS_T, 0.012, hz_in * 2.0), "pos": Vector3( HALF_X + GLASS_T * 0.5, TANK_H, 0.0)},
		# 左侧全高立柱
		{"size": Vector3(GLASS_T, TANK_H, GLASS_T), "pos": Vector3(-HALF_X - GLASS_T * 0.5, TANK_H * 0.5,  hz_in + GLASS_T * 0.5)},
		{"size": Vector3(GLASS_T, TANK_H, GLASS_T), "pos": Vector3(-HALF_X - GLASS_T * 0.5, TANK_H * 0.5, -hz_in - GLASS_T * 0.5)},
		# 右侧浅台立柱
		{"size": Vector3(GLASS_T, sh_h, GLASS_T), "pos": Vector3(HALF_X + GLASS_T * 0.5, sh_cy,  hz_in + GLASS_T * 0.5)},
		{"size": Vector3(GLASS_T, sh_h, GLASS_T), "pos": Vector3(HALF_X + GLASS_T * 0.5, sh_cy, -hz_in - GLASS_T * 0.5)},
		# 下方跌落内角竖边（仅 0..SHELF_Y）
		{"size": Vector3(GLASS_T, SHELF_Y, GLASS_T), "pos": Vector3(DROP_X + GLASS_T * 0.5, SHELF_Y * 0.5,  hz_in + GLASS_T * 0.5)},
		{"size": Vector3(GLASS_T, SHELF_Y, GLASS_T), "pos": Vector3(DROP_X + GLASS_T * 0.5, SHELF_Y * 0.5, -hz_in - GLASS_T * 0.5)},
		# 浅水台底边
		{"size": Vector3(sh_w + GLASS_T, 0.022, GLASS_T), "pos": Vector3(sh_cx, SHELF_Y,  hz_in + GLASS_T * 0.5)},
		{"size": Vector3(sh_w + GLASS_T, 0.022, GLASS_T), "pos": Vector3(sh_cx, SHELF_Y, -hz_in - GLASS_T * 0.5)},
		{"size": Vector3(GLASS_T, 0.022, hz_in * 2.0),    "pos": Vector3(HALF_X + GLASS_T * 0.5, SHELF_Y, 0.0)},
		# 深水区底边
		{"size": Vector3(deep_w + GLASS_T, 0.022, GLASS_T), "pos": Vector3(deep_cx, 0.011,  hz_in + GLASS_T * 0.5)},
		{"size": Vector3(deep_w + GLASS_T, 0.022, GLASS_T), "pos": Vector3(deep_cx, 0.011, -hz_in - GLASS_T * 0.5)},
		{"size": Vector3(GLASS_T, 0.022, hz_in * 2.0),      "pos": Vector3(-HALF_X - GLASS_T * 0.5, 0.011, 0.0)},
	]
	for st in strips:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = st.size
		mi.mesh = bm
		mi.position = st.pos
		mi.material_override = edge_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		glass_nodes.append(mi)

func _build_pedestal() -> void:
	var deep_w := DROP_X + HALF_X
	var deep_cx := (-HALF_X + DROP_X) * 0.5
	var sh_w := HALF_X - DROP_X
	var sh_cx := (DROP_X + HALF_X) * 0.5

	var slate_mat := StandardMaterial3D.new()
	slate_mat.albedo_color = Color(0.11, 0.135, 0.15)
	slate_mat.roughness = 0.62

	# 深水区底垫板
	var dbase := MeshInstance3D.new()
	var dbm := BoxMesh.new()
	dbm.size = Vector3(deep_w, 0.022, HALF_Z * 2.0)
	dbase.mesh = dbm
	dbase.position = Vector3(deep_cx, 0.011, 0.0)
	dbase.material_override = slate_mat
	add_child(dbase)

	# 浅水台地玻璃底板衬垫
	var sbase := MeshInstance3D.new()
	var sbm := BoxMesh.new()
	sbm.size = Vector3(sh_w, 0.024, HALF_Z * 2.0)
	sbase.mesh = sbm
	sbase.position = Vector3(sh_cx, SHELF_Y - 0.012, 0.0)
	sbase.material_override = slate_mat
	add_child(sbase)

	# 浅台下方齐平式温润哑光石材底座（与浅台边界柔和内收 4cm，协调无突兀感）
	var plinth_mat := StandardMaterial3D.new()
	plinth_mat.albedo_color = Color(0.19, 0.21, 0.23)
	plinth_mat.roughness = 0.70
	var ped := MeshInstance3D.new()
	var pbm := BoxMesh.new()
	pbm.size = Vector3(sh_w - 0.06, SHELF_Y - 0.024, HALF_Z * 2.0 - 0.08)
	ped.mesh = pbm
	ped.position = Vector3(sh_cx + 0.01, (SHELF_Y - 0.024) * 0.5, 0.0)
	ped.material_override = plinth_mat
	add_child(ped)

func _build_sand_and_rocks(shader_caustics: Shader) -> void:
	deep_sand_mat = ShaderMaterial.new()
	deep_sand_mat.shader = shader_caustics
	deep_sand_mat.set_shader_parameter("facet_blend", 0.35)
	deep_sand_mat.set_shader_parameter("water_level", water_y)

	shallow_sand_mat = ShaderMaterial.new()
	shallow_sand_mat.shader = shader_caustics
	shallow_sand_mat.set_shader_parameter("facet_blend", 0.35)
	shallow_sand_mat.set_shader_parameter("water_level", water_y)

	var deep_mi := MeshInstance3D.new()
	deep_mi.mesh = _build_bed_mesh(-HALF_X + 0.008, DROP_X - 0.008, 0.02, 28, 22, true)
	deep_mi.material_override = deep_sand_mat
	add_child(deep_mi)

	var sh_mi := MeshInstance3D.new()
	sh_mi.mesh = _build_bed_mesh(DROP_X + 0.008, HALF_X - 0.008, SHELF_Y, 30, 22, false)
	sh_mi.material_override = shallow_sand_mat
	add_child(sh_mi)

	# 复用项目原有 Blender 青龙石资产点缀浅滩与跌落沿口（保持统一美术语言）
	var rocks_ps: PackedScene = load("res://assets/models/aquascape_rocks.glb")
	if rocks_ps == null:
		return
	var src := rocks_ps.instantiate()
	var rock_meshes: Array[Mesh] = []
	for child in src.get_children():
		if child is MeshInstance3D and child.mesh:
			rock_meshes.append(child.mesh)
	src.queue_free()
	if rock_meshes.is_empty():
		return

	var placements := [
		{"idx": 2, "pos": Vector3(DROP_X + 0.16, SHELF_Y + 0.04, -0.44), "s": 0.55, "ry": 0.4},
		{"idx": 3, "pos": Vector3(DROP_X + 0.14, SHELF_Y + 0.03,  0.32), "s": 0.50, "ry": 1.9},
		{"idx": 1, "pos": Vector3(1.06,          SHELF_Y + 0.15, -0.26), "s": 0.46, "ry": -0.7},
		{"idx": 4, "pos": Vector3(1.18,          SHELF_Y + 0.17,  0.34), "s": 0.42, "ry": 2.4},
	]
	for p in placements:
		var mi := MeshInstance3D.new()
		mi.mesh = rock_meshes[int(p.idx) % rock_meshes.size()]
		mi.position = p.pos
		mi.scale = Vector3.ONE * float(p.s)
		mi.rotation.y = float(p.ry)
		var mat := ShaderMaterial.new()
		mat.shader = shader_caustics
		mat.set_shader_parameter("roughness_val", 0.78)
		mat.set_shader_parameter("facet_blend", 0.74)
		mat.set_shader_parameter("water_level", water_y)
		mi.material_override = mat
		rock_mats.append(mat)
		rock_nodes.append(mi)
		add_child(mi)

	# 沿跌落礁石与浅滩点缀精致奶嘴海葵、火炬珊瑚与菇珊瑚群
	var coral_specs := [
		{"kind": "bubble_anemone", "x": DROP_X + 0.24, "z":  0.04, "s": 0.85, "ry": 0.4},
		{"kind": "torch_coral",    "x": DROP_X + 0.42, "z": -0.34, "s": 0.78, "ry": 1.3},
		{"kind": "mushroom_coral", "x": -0.42,         "z": -0.26, "s": 0.92, "ry": 0.8},
		{"kind": "brain_coral",    "x": -0.95,         "z":  0.22, "s": 0.88, "ry": -0.5},
	]
	for cs in coral_specs:
		var cn := CoralPack.build(String(cs.kind), true)
		var cx := float(cs.x)
		var cz := float(cs.z)
		cn.position = Vector3(cx, sand_height_at(cx, cz) - 0.01, cz)
		cn.scale = Vector3.ONE * float(cs.s)
		cn.rotation.y = float(cs.ry)
		CoralPack.set_water_level(cn, water_y)
		add_child(cn)
		coral_nodes.append(cn)

func _build_bed_mesh(x0: float, x1: float, base_y: float, nx: int, nz: int, is_deep: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var low_col := Color(0.76, 0.66, 0.49)
	var high_col := Color(0.90, 0.84, 0.68)
	var side_top := Color(0.66, 0.54, 0.37)
	var side_bot := Color(0.28, 0.22, 0.16)
	for iz in range(nz):
		for ix in range(nx):
			var xa := lerpf(x0, x1, float(ix) / nx)
			var xb := lerpf(x0, x1, float(ix + 1) / nx)
			var za := lerpf(-HALF_Z + 0.008, HALF_Z - 0.008, float(iz) / nz)
			var zb := lerpf(-HALF_Z + 0.008, HALF_Z - 0.008, float(iz + 1) / nz)
			var y00 := deep_sand_height(xa, za) if is_deep else shallow_sand_height(xa, za)
			var y10 := deep_sand_height(xb, za) if is_deep else shallow_sand_height(xb, za)
			var y11 := deep_sand_height(xb, zb) if is_deep else shallow_sand_height(xb, zb)
			var y01 := deep_sand_height(xa, zb) if is_deep else shallow_sand_height(xa, zb)
			var c00 := low_col.lerp(high_col, clampf((y00 - base_y - 0.04) * 3.0, 0.0, 1.0))
			var c10 := low_col.lerp(high_col, clampf((y10 - base_y - 0.04) * 3.0, 0.0, 1.0))
			var c11 := low_col.lerp(high_col, clampf((y11 - base_y - 0.04) * 3.0, 0.0, 1.0))
			var c01 := low_col.lerp(high_col, clampf((y01 - base_y - 0.04) * 3.0, 0.0, 1.0))
			_add_quad_vc(st, Vector3(xa, y00, za), Vector3(xb, y10, za), Vector3(xb, y11, zb), Vector3(xa, y01, zb), c00, c10, c11, c01)
	# 前后与左右封边（带真实河沙剖面渐变）
	for ix in range(nx):
		var xa := lerpf(x0, x1, float(ix) / nx)
		var xb := lerpf(x0, x1, float(ix + 1) / nx)
		var yf0 := deep_sand_height(xa, HALF_Z - 0.008) if is_deep else shallow_sand_height(xa, HALF_Z - 0.008)
		var yf1 := deep_sand_height(xb, HALF_Z - 0.008) if is_deep else shallow_sand_height(xb, HALF_Z - 0.008)
		_add_quad_vc(st, Vector3(xa, yf0, HALF_Z - 0.008), Vector3(xb, yf1, HALF_Z - 0.008), Vector3(xb, base_y, HALF_Z - 0.008), Vector3(xa, base_y, HALF_Z - 0.008), side_top, side_top, side_bot, side_bot)
		var yb0 := deep_sand_height(xb, -HALF_Z + 0.008) if is_deep else shallow_sand_height(xb, -HALF_Z + 0.008)
		var yb1 := deep_sand_height(xa, -HALF_Z + 0.008) if is_deep else shallow_sand_height(xa, -HALF_Z + 0.008)
		_add_quad_vc(st, Vector3(xb, yb0, -HALF_Z + 0.008), Vector3(xa, yb1, -HALF_Z + 0.008), Vector3(xa, base_y, -HALF_Z + 0.008), Vector3(xb, base_y, -HALF_Z + 0.008), side_top, side_top, side_bot, side_bot)
	for iz in range(nz):
		var za := lerpf(-HALF_Z + 0.008, HALF_Z - 0.008, float(iz) / nz)
		var zb := lerpf(-HALF_Z + 0.008, HALF_Z - 0.008, float(iz + 1) / nz)
		var yl0 := deep_sand_height(x0, za) if is_deep else shallow_sand_height(x0, za)
		var yl1 := deep_sand_height(x0, zb) if is_deep else shallow_sand_height(x0, zb)
		_add_quad_vc(st, Vector3(x0, yl0, za), Vector3(x0, yl1, zb), Vector3(x0, base_y, zb), Vector3(x0, base_y, za), side_top, side_top, side_bot, side_bot)
		var yr0 := deep_sand_height(x1, zb) if is_deep else shallow_sand_height(x1, zb)
		var yr1 := deep_sand_height(x1, za) if is_deep else shallow_sand_height(x1, za)
		_add_quad_vc(st, Vector3(x1, yr0, zb), Vector3(x1, yr1, za), Vector3(x1, base_y, za), Vector3(x1, base_y, zb), side_top, side_top, side_bot, side_bot)
	st.generate_normals()
	return st.commit()

func _add_quad_vc(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	st.set_color(ca); st.add_vertex(a)
	st.set_color(cb); st.add_vertex(b)
	st.set_color(cc); st.add_vertex(c)
	st.set_color(ca); st.add_vertex(a)
	st.set_color(cc); st.add_vertex(c)
	st.set_color(cd); st.add_vertex(d)

func _build_continuous_water(shader_water: Shader) -> void:
	# 单一连续水面覆盖整缸，绝无中间分割线！
	water_mat = ShaderMaterial.new()
	water_mat.shader = shader_water
	water_mat.set_shader_parameter("tank_half", Vector2(HALF_X, HALF_Z))
	water_mat.set_shader_parameter("flow_origin", Vector2(-1.20, -0.16))
	water_mat.set_shader_parameter("flow_dir", Vector2(0.984, 0.178))
	water_mat.set_shader_parameter("flow_strength", 0.65)
	var pm := PlaneMesh.new()
	pm.size = Vector2(HALF_X * 2.0, HALF_Z * 2.0)
	pm.subdivide_width = 104
	pm.subdivide_depth = 58
	water_mi = MeshInstance3D.new()
	water_mi.mesh = pm
	water_mi.position = Vector3(0.0, water_y, 0.0)
	water_mi.material_override = water_mat
	water_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water_mi)
	water_only_nodes.append(water_mi)

func _build_horizontal_fog_volumes() -> void:
	var fmat := FogMaterial.new()
	fmat.density = 0.12
	fmat.albedo = Color(0.28, 0.78, 0.88)
	fmat.emission = Color(0.012, 0.052, 0.075)
	fmat.height_falloff = 0.55
	fmat.edge_fade = 0.08

	upper_fog = FogVolume.new()
	upper_fog.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	upper_fog.material = fmat
	add_child(upper_fog)
	water_only_nodes.append(upper_fog)

	lower_fog = FogVolume.new()
	lower_fog.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	lower_fog.material = fmat
	add_child(lower_fog)
	water_only_nodes.append(lower_fog)
