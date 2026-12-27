extends Node3D

const Eel = preload("res://scripts/garden_eel.gd")

const Habitat = preload("res://scripts/ai/habitat.gd")
const Hunger = preload("res://scripts/ai/hunger.gd")

# =============================================================================
# Biome Pack 6: Exotic Aquatic Fauna · 奇趣水生生物群落
# - 月光水母 (moon_jelly × 3): 半透冰青紫伞盖 + 16 瓣扇贝伞缘 + 伞内4枚玫瑰紫马蹄生殖腺 + 4条荷叶口腕 + 缘触手，节律搏动浮游
# - 六角恐龙 (axolotl × 2): 白化粉白圆润微笑头 + 3对绯红羽状外鳃 + 半透背尾鳍褶 + 四足指趾 + 黑亮高光眼，贴底漫步与偶发滑翔
# - 朱红海星 (reef_starfish × 2): 有机五腕饱满曲面 + 背面奶油橙疣突颗粒 + 微翘腕尖，贴合底砂法线缓慢蠕行
# =============================================================================

const TIDAL_DROP_X := Habitat.DROP_X
const AXOLOTL_DIET := ["protein_pellet", "shrimp_pellet", "crab_pellet", "general_pellet"]
const STARFISH_DIET := ["algae_wafer"] + AXOLOTL_DIET

class _SurfBuf:
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	func add_vert(p: Vector3, c: Color) -> int:
		var idx: int = verts.size()
		verts.append(p)
		cols.append(c)
		return idx

	func add_tri(a: int, b: int, c: int) -> void:
		indices.append(a)
		indices.append(b)
		indices.append(c)

	func add_quad(a: int, b: int, c: int, d: int) -> void:
		indices.append(a)
		indices.append(b)
		indices.append(c)
		indices.append(a)
		indices.append(c)
		indices.append(d)

	func commit_to_mesh(am: ArrayMesh, mat: Material = null) -> void:
		if verts.is_empty() or indices.is_empty():
			return
		var vc: int = verts.size()
		var norms: PackedVector3Array = PackedVector3Array()
		norms.resize(vc)
		for i: int in range(vc):
			norms[i] = Vector3.ZERO
		var ic: int = indices.size()
		for i: int in range(0, ic, 3):
			var i0: int = indices[i]
			var i1: int = indices[i + 1]
			var i2: int = indices[i + 2]
			var v0: Vector3 = verts[i0]
			var v1: Vector3 = verts[i1]
			var v2: Vector3 = verts[i2]
			var fn: Vector3 = (v2 - v0).cross(v1 - v0)
			norms[i0] += fn
			norms[i1] += fn
			norms[i2] += fn
		for i: int in range(vc):
			var n: Vector3 = norms[i]
			norms[i] = n.normalized() if n.length_squared() > 1e-12 else Vector3.UP
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_INDEX] = indices
		var surf_idx: int = am.get_surface_count()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mat != null:
			am.surface_set_material(surf_idx, mat)


var _world: Node3D = null
var _shader_caustics: Shader = null
var _detailed: bool = true
var _edit_mode: bool = false
var _initialized: bool = false
var _rng := RandomNumberGenerator.new()

var _creatures: Array[Dictionary] = []
var _caustic_mats: Array[ShaderMaterial] = []
var _mesh_cache: Dictionary = {}
var _material_water_y: float = NAN

var _mat_jelly_bell: StandardMaterial3D = null
var _mat_jelly_gonad: StandardMaterial3D = null
var _mat_jelly_arms: StandardMaterial3D = null
var _mat_axolotl_skin: Material = null
var _mat_axolotl_gill: StandardMaterial3D = null
var _mat_axolotl_fin: StandardMaterial3D = null
var _mat_eye_gloss: StandardMaterial3D = null
var _mat_starfish: Material = null


# =============================================================================
# 公共生命周期与展台 / 投放接口
# =============================================================================

func setup(world: Node3D, shader_caustics: Shader, detailed: bool = true, spawn_default: bool = true) -> void:
	_material_water_y = NAN
	_world = world
	_shader_caustics = shader_caustics
	_detailed = detailed
	_rng.seed = 202666

	_clear_existing()
	_build_materials()
	_ensure_meshes(_detailed)

	if spawn_default:
		spawn_defaults(world)

	_initialized = true
	set_edit_mode(_edit_mode)


func spawn_defaults(world: Node3D) -> void:
	# 默认群落：3 只月光水母 + 2 只六角恐龙 + 2 只朱红海星
	for _i: int in range(3):
		add_creature("moon_jelly", world, null)
	for _j: int in range(2):
		add_creature("axolotl", world, null)
	for _k: int in range(2):
		add_creature("reef_starfish", world, null)


func clear_all() -> void:
	for child: Node in get_children():
		child.queue_free()
	_creatures.clear()
	_initialized = true


func set_detailed(value: bool) -> void:
	if _detailed == value and _initialized:
		return
	_detailed = value
	if not _initialized:
		return
	_ensure_meshes(_detailed)
	_apply_detail_to_materials()
	for c: Dictionary in _creatures:
		_assign_creature_meshes(c, _detailed)


func set_edit_mode(on: bool) -> void:
	if _edit_mode and not on:
		for c in _creatures:
			if c.species == "garden_eel": c.erase("revision")
	_edit_mode = on
	visible = not on
	_sync_water_level(-10.0 if on else _world.habitat.water_y if _world else 1.32)


func count_species(id: String) -> int:
	var n: int = 0
	for c: Dictionary in _creatures:
		if String(c.get("species", "")) == id:
			n += 1
	return n


func remove_species(id: String, count: int) -> int:
	if count <= 0:
		return 0
	var removed: int = 0
	for i: int in range(_creatures.size() - 1, -1, -1):
		if String(_creatures[i].get("species", "")) == id:
			var root: Node3D = _creatures[i].get("root") as Node3D
			if is_instance_valid(root):
				root.queue_free()
			_creatures.remove_at(i)
			removed += 1
			if removed >= count:
				break
	return removed


func add_creature(id: String, world: Node3D, pos: Variant = null) -> bool:
	if id not in ["moon_jelly", "axolotl", "reef_starfish", "garden_eel"]:
		return false
	if world != null:
		_world = world
	if _mat_jelly_bell == null:
		_build_materials()
	_ensure_meshes(_detailed)

	var is_tidal: bool = _world.habitat.tidal
	var half_x: float = _world.habitat.half_x
	var half_z: float = _world.habitat.half_z
	var water_y: float = _world.habitat.water_y
	var idx: int = _creatures.size()

	var spawn_pos: Vector3
	if id == "garden_eel":
		var site = Eel.site(world,_creatures,_rng,pos)
		if site == null: return false
		spawn_pos = site
	elif pos is Vector3:
		spawn_pos = pos as Vector3
	else:
		var x_max: float = (TIDAL_DROP_X - 0.28) if is_tidal else (half_x - 0.26)
		var x_min: float = -half_x + 0.26
		var sx: float = _rng.randf_range(x_min, x_max)
		var sz: float = _rng.randf_range(-half_z + 0.20, half_z - 0.20)
		var sy: float = _world.habitat.sand_y(sx, sz)
		if id == "moon_jelly":
			spawn_pos = Vector3(sx, clampf(_rng.randf_range(sy + 0.30, water_y - 0.22), 0.35, water_y - 0.16), sz)
		else:
			spawn_pos = Vector3(sx, sy, sz)

	if id == "moon_jelly":
		spawn_pos.z = clampf(spawn_pos.z,-half_z+0.22,half_z-0.22)
	else:
		spawn_pos.y = _world.habitat.sand_y(spawn_pos.x,spawn_pos.z)
	var rig: Dictionary = _create_creature_rig(id, idx, true, _detailed, false)
	rig["pos"] = spawn_pos
	Hunger.init_agent(rig, {}, _rng)
	rig["yaw"] = _rng.randf_range(0.0, TAU)
	rig["target_yaw"] = float(rig["yaw"])
	rig["phase"] = _rng.randf_range(0.0, TAU)
	rig["vel"] = Vector3.ZERO
	rig["state_t"] = _rng.randf_range(2.0, 5.5)
	rig["is_paused"] = false
	rig["pace"] = 0.0
	rig["stride"] = 0.052 if id == "axolotl" else 0.0075
	rig["pulse_rate"] = 2.35
	rig["drift"] = 0.0
	rig["smooth_up"] = _world.habitat.sand_normal(spawn_pos.x, spawn_pos.z)
	rig["gill_flick"] = _rng.randf_range(2.0, 5.0)
	rig["scale"] = _rng.randf_range(0.92, 1.08)

	_creatures.append(rig)
	if id == "garden_eel":
		rig.alert = 0.0
		rig.drop = 0.04
		rig.state_t = 0.0
		Eel.step(world,rig,0.0,_creatures,_rng)
	else:
		_apply_creature_transform(rig, 0.0)
	return true


func build_preview(id: String, detailed: bool = true) -> Node3D:
	if id not in ["moon_jelly", "axolotl", "reef_starfish", "garden_eel"]:
		id = "moon_jelly"
	_ensure_meshes(detailed)
	var rig: Dictionary = _create_creature_rig(id, 0, false, detailed, true)
	var root: Node3D = rig["root"] as Node3D
	animate_preview(root, id, 0.5)
	return root


func animate_preview(root: Node3D, id: String, t: float) -> void:
	if root == null:
		return
	if id == "moon_jelly":
		var ph: float = t * 2.35
		var pulse: float = sin(ph)
		var bell_p: Node3D = root.get_node_or_null("BellPivot") as Node3D
		var arms_p: Node3D = root.get_node_or_null("ArmsPivot") as Node3D
		if bell_p != null:
			var xz_sc: float = 1.0 - 0.14 * pulse
			var y_sc: float = 1.0 + 0.16 * pulse
			bell_p.scale = Vector3(xz_sc, y_sc, xz_sc)
			bell_p.position.y = sin(ph - 0.5) * 0.006
		if arms_p != null:
			arms_p.rotation = Vector3(sin(ph - 0.7) * 0.12, ph * 0.12, cos(ph - 0.5) * 0.10)
			arms_p.position.y = 0.004 + sin(ph - 0.5) * 0.006
	elif id == "axolotl":
		var tail_p: Node3D = root.get_node_or_null("TailPivot") as Node3D
		var gill_l: Node3D = root.get_node_or_null("GillsL") as Node3D
		var gill_r: Node3D = root.get_node_or_null("GillsR") as Node3D
		var legs_a: Node3D = root.get_node_or_null("LegsA") as Node3D
		var legs_b: Node3D = root.get_node_or_null("LegsB") as Node3D
		if tail_p != null:
			tail_p.rotation.y = sin(t * 2.6) * 0.22
		if legs_a != null and legs_b != null:
			var w: float = sin(t * 3.4) * 0.14
			legs_a.rotation.x = w
			legs_b.rotation.x = -w
		if gill_l != null and gill_r != null:
			var cycle: float = fmod(t, 3.8)
			var flick: float = sin(cycle * 24.0) * 0.24 if cycle < 0.42 else sin(t * 1.6) * 0.05
			gill_l.rotation.y = flick
			gill_r.rotation.y = -flick
	elif id == "garden_eel":
		Eel.pose(root,t,0.0,Vector3.ZERO)
	else:
		# 朱红海星：轻柔呼吸感起伏
		var breathe: float = 1.0 + sin(t * 1.6) * 0.028
		root.scale = Vector3(breathe, 1.0 + sin(t * 1.6 + 0.6) * 0.05, breathe)


func step(world: Node3D, dt: float) -> void:
	if not _initialized or _edit_mode or _creatures.is_empty():
		return
	if world != null:
		_world = world
	var safe_dt: float = clampf(dt, 0.0001, 0.06)
	var is_tidal: bool = _world.habitat.tidal
	var water_y: float = _world.habitat.water_y
	var half_x: float = _world.habitat.half_x
	var half_z: float = _world.habitat.half_z
	_sync_water_level(water_y)

	for c: Dictionary in _creatures:
		var sp: String = String(c["species"])
		if sp == "moon_jelly":
			_step_moon_jelly(c, safe_dt, is_tidal, water_y, half_x, half_z)
		elif sp == "axolotl":
			_step_axolotl(c, safe_dt, is_tidal, water_y, half_x, half_z)
		elif sp == "garden_eel":
			Eel.step(_world,c,safe_dt,_creatures,_rng)
		else:
			_step_starfish(c, safe_dt, is_tidal, water_y, half_x, half_z)


# =============================================================================
# 材质构造（半透发光水母 / 粉润美西螈 / 珊瑚质感海星）
# =============================================================================

func _clear_existing() -> void:
	for child: Node in get_children():
		child.queue_free()
	_creatures.clear()
	_caustic_mats.clear()


func _make_jelly_bell_material(detailed: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
	m.alpha_hash_scale = 0.55
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.roughness = 0.14 if detailed else 0.36
	m.clearcoat_enabled = detailed
	m.clearcoat = 0.85 if detailed else 0.0
	m.clearcoat_roughness = 0.10
	m.emission_enabled = true
	m.emission = Color(0.56, 0.82, 1.00)
	m.emission_energy_multiplier = 0.36
	return m


func _make_jelly_gonad_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
	m.alpha_hash_scale = 0.55
	m.roughness = 0.25
	m.emission_enabled = true
	m.emission = Color(0.96, 0.44, 0.82)
	m.emission_energy_multiplier = 0.65
	return m


func _make_jelly_arms_material(detailed: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
	m.alpha_hash_scale = 0.55
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.roughness = 0.24 if detailed else 0.48
	m.emission_enabled = true
	m.emission = Color(0.74, 0.72, 1.00)
	m.emission_energy_multiplier = 0.28
	return m


func _make_skin_material(roughness: float, detailed: bool, is_preview: bool) -> Material:
	if is_preview or _shader_caustics == null:
		var s := StandardMaterial3D.new()
		s.vertex_color_use_as_albedo = true
		s.roughness = roughness if detailed else minf(0.75, roughness + 0.26)
		s.clearcoat_enabled = detailed
		s.clearcoat = 0.42 if detailed else 0.0
		s.clearcoat_roughness = 0.22
		return s
	var sm := ShaderMaterial.new()
	sm.shader = _shader_caustics
	sm.set_shader_parameter("roughness_val", roughness)
	sm.set_shader_parameter("albedo_scale", 1.0)
	sm.set_shader_parameter("caustic_strength", 0.24)
	sm.set_shader_parameter("facet_blend", 0.08 if detailed else 0.78)
	sm.set_shader_parameter("water_level", _world.habitat.water_y if _world else 1.32)
	_caustic_mats.append(sm)
	return sm


func _make_gill_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.36
	m.emission_enabled = true
	m.emission = Color(0.92, 0.22, 0.36)
	m.emission_energy_multiplier = 0.22
	return m


func _make_axolotl_fin_material(detailed: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
	m.alpha_hash_scale = 0.55
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.22 if detailed else 0.48
	m.emission_enabled = true
	m.emission = Color(0.98, 0.84, 0.88)
	m.emission_energy_multiplier = 0.14
	return m


func _make_eye_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.04
	m.metallic = 0.06
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	m.clearcoat_roughness = 0.03
	return m


func _build_materials() -> void:
	_mat_jelly_bell = _make_jelly_bell_material(_detailed)
	_mat_jelly_gonad = _make_jelly_gonad_material()
	_mat_jelly_arms = _make_jelly_arms_material(_detailed)
	_mat_axolotl_skin = _make_skin_material(0.32, _detailed, false)
	_mat_axolotl_gill = _make_gill_material()
	_mat_axolotl_fin = _make_axolotl_fin_material(_detailed)
	_mat_eye_gloss = _make_eye_material()
	_mat_starfish = _make_skin_material(0.46, _detailed, false)


func _apply_detail_to_materials() -> void:
	var fb: float = 0.08 if _detailed else 0.78
	for sm: ShaderMaterial in _caustic_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("facet_blend", fb)
	if _mat_jelly_bell != null:
		_mat_jelly_bell.roughness = 0.14 if _detailed else 0.36
		_mat_jelly_bell.clearcoat_enabled = _detailed


func _sync_water_level(wl: float) -> void:
	if wl == _material_water_y:
		return
	_material_water_y = wl
	for sm: ShaderMaterial in _caustic_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("water_level", wl)


# =============================================================================
# Rig 装配
# =============================================================================

func _create_creature_rig(species: String, idx: int, attach: bool, detailed: bool, is_preview: bool) -> Dictionary:
	var root := Node3D.new()
	root.name = "%s_%d" % [species, idx]
	if attach:
		add_child(root)

	var rig: Dictionary = {"species": species, "root": root}

	if species == "moon_jelly":
		var bell_pivot := Node3D.new()
		bell_pivot.name = "BellPivot"
		root.add_child(bell_pivot)

		var bell_mi := MeshInstance3D.new()
		bell_mi.name = "Bell"
		bell_mi.material_override = _make_jelly_bell_material(detailed) if is_preview else _mat_jelly_bell
		bell_pivot.add_child(bell_mi)

		var gonad_mi := MeshInstance3D.new()
		gonad_mi.name = "Gonads"
		gonad_mi.material_override = _make_jelly_gonad_material() if is_preview else _mat_jelly_gonad
		bell_pivot.add_child(gonad_mi)

		var arms_pivot := Node3D.new()
		arms_pivot.name = "ArmsPivot"
		arms_pivot.position = Vector3(0.0, 0.004, 0.0)
		root.add_child(arms_pivot)

		var arms_mi := MeshInstance3D.new()
		arms_mi.name = "OralArms"
		arms_mi.material_override = _make_jelly_arms_material(detailed) if is_preview else _mat_jelly_arms
		arms_pivot.add_child(arms_mi)

		rig["bell_pivot"] = bell_pivot
		rig["bell_mi"] = bell_mi
		rig["gonad_mi"] = gonad_mi
		rig["arms_pivot"] = arms_pivot
		rig["arms_mi"] = arms_mi

	elif species == "axolotl":
		var skin_mat: Material = _make_skin_material(0.32, detailed, true) if is_preview else _mat_axolotl_skin
		var gill_mat: Material = _make_gill_material() if is_preview else _mat_axolotl_gill
		var fin_mat: Material = _make_axolotl_fin_material(detailed) if is_preview else _mat_axolotl_fin
		var eye_mat: Material = _make_eye_material() if is_preview else _mat_eye_gloss

		var body_mi := MeshInstance3D.new()
		body_mi.name = "Body"
		body_mi.material_override = skin_mat
		root.add_child(body_mi)

		var eye_mi := MeshInstance3D.new()
		eye_mi.name = "Eyes"
		eye_mi.material_override = eye_mat
		root.add_child(eye_mi)

		var gill_l := Node3D.new()
		gill_l.name = "GillsL"
		gill_l.position = Vector3(0.020, 0.022, 0.036)
		root.add_child(gill_l)
		var gill_l_mi := MeshInstance3D.new()
		gill_l_mi.material_override = gill_mat
		gill_l.add_child(gill_l_mi)

		var gill_r := Node3D.new()
		gill_r.name = "GillsR"
		gill_r.position = Vector3(-0.020, 0.022, 0.036)
		root.add_child(gill_r)
		var gill_r_mi := MeshInstance3D.new()
		gill_r_mi.material_override = gill_mat
		gill_r.add_child(gill_r_mi)

		var tail_pivot := Node3D.new()
		tail_pivot.name = "TailPivot"
		tail_pivot.position = Vector3(0.0, 0.017, -0.024)
		root.add_child(tail_pivot)

		var tail_mi := MeshInstance3D.new()
		tail_mi.name = "TailCore"
		tail_mi.material_override = skin_mat
		tail_pivot.add_child(tail_mi)

		var tail_fin_mi := MeshInstance3D.new()
		tail_fin_mi.name = "TailFin"
		tail_fin_mi.material_override = fin_mat
		tail_pivot.add_child(tail_fin_mi)

		var legs_a := Node3D.new()
		legs_a.name = "LegsA"
		root.add_child(legs_a)
		var legs_a_mi := MeshInstance3D.new()
		legs_a_mi.material_override = skin_mat
		legs_a.add_child(legs_a_mi)

		var legs_b := Node3D.new()
		legs_b.name = "LegsB"
		root.add_child(legs_b)
		var legs_b_mi := MeshInstance3D.new()
		legs_b_mi.material_override = skin_mat
		legs_b.add_child(legs_b_mi)

		rig["body_mi"] = body_mi
		rig["eye_mi"] = eye_mi
		rig["gill_l"] = gill_l
		rig["gill_r"] = gill_r
		rig["gill_l_mi"] = gill_l_mi
		rig["gill_r_mi"] = gill_r_mi
		rig["tail_pivot"] = tail_pivot
		rig["tail_mi"] = tail_mi
		rig["tail_fin_mi"] = tail_fin_mi
		rig["legs_a"] = legs_a
		rig["legs_b"] = legs_b
		rig["legs_a_mi"] = legs_a_mi
		rig["legs_b_mi"] = legs_b_mi

	elif species == "garden_eel":
		Eel.build(root,is_preview)
	else:
		var star_mi := MeshInstance3D.new()
		star_mi.name = "Starfish"
		star_mi.material_override = _make_skin_material(0.46, detailed, true) if is_preview else _mat_starfish
		root.add_child(star_mi)
		rig["star_mi"] = star_mi

	_assign_creature_meshes(rig, detailed)
	return rig


func _assign_creature_meshes(rig: Dictionary, det: bool) -> void:
	var sp: String = String(rig["species"])
	if sp == "moon_jelly":
		(rig["bell_mi"] as MeshInstance3D).mesh = _get_mesh("jelly_bell", det)
		(rig["gonad_mi"] as MeshInstance3D).mesh = _get_mesh("jelly_gonad", det)
		(rig["arms_mi"] as MeshInstance3D).mesh = _get_mesh("jelly_arms", det)
	elif sp == "axolotl":
		(rig["body_mi"] as MeshInstance3D).mesh = _get_mesh("axo_body", det)
		(rig["eye_mi"] as MeshInstance3D).mesh = _get_mesh("axo_eyes", det)
		(rig["gill_l_mi"] as MeshInstance3D).mesh = _get_mesh("axo_gill_l", det)
		(rig["gill_r_mi"] as MeshInstance3D).mesh = _get_mesh("axo_gill_r", det)
		(rig["tail_mi"] as MeshInstance3D).mesh = _get_mesh("axo_tail", det)
		(rig["tail_fin_mi"] as MeshInstance3D).mesh = _get_mesh("axo_tail_fin", det)
		(rig["legs_a_mi"] as MeshInstance3D).mesh = _get_mesh("axo_legs_a", det)
		(rig["legs_b_mi"] as MeshInstance3D).mesh = _get_mesh("axo_legs_b", det)
	elif sp == "garden_eel":
		var key := "eel_" + str(det)
		if not _mesh_cache.has(key): _mesh_cache[key] = _build_eel(det)
		var body := rig.root.get_node("Body") as MeshInstance3D
		body.mesh = _mesh_cache[key]
		body.material_override.set_shader_parameter("fine",det)
	else:
		(rig["star_mi"] as MeshInstance3D).mesh = _get_mesh("starfish", det)


func _get_mesh(key: String, det: bool) -> ArrayMesh:
	var full: String = "%s_%s" % [key, "hi" if det else "lo"]
	if not _mesh_cache.has(full):
		_ensure_meshes(det)
	return _mesh_cache[full] as ArrayMesh


func _ensure_meshes(det: bool) -> void:
	var tag: String = "hi" if det else "lo"
	if _mesh_cache.has("jelly_bell_" + tag):
		return
	_mesh_cache["jelly_bell_" + tag] = _build_jelly_bell_mesh(det)
	_mesh_cache["jelly_gonad_" + tag] = _build_jelly_gonad_mesh(det)
	_mesh_cache["jelly_arms_" + tag] = _build_jelly_arms_mesh(det)
	_mesh_cache["axo_body_" + tag] = _build_axolotl_body_mesh(det)
	_mesh_cache["axo_eyes_" + tag] = _build_axolotl_eyes_mesh(det)
	_mesh_cache["axo_gill_l_" + tag] = _build_axolotl_gills_mesh(1.0, det)
	_mesh_cache["axo_gill_r_" + tag] = _build_axolotl_gills_mesh(-1.0, det)
	_mesh_cache["axo_tail_" + tag] = _build_axolotl_tail_mesh(det)
	_mesh_cache["axo_tail_fin_" + tag] = _build_axolotl_tail_fin_mesh(det)
	_mesh_cache["axo_legs_a_" + tag] = _build_axolotl_legs_mesh(0, det)
	_mesh_cache["axo_legs_b_" + tag] = _build_axolotl_legs_mesh(1, det)
	_mesh_cache["starfish_" + tag] = _build_starfish_mesh(det)


# =============================================================================
# 1. 月光水母几何构造器 (Moon Jellyfish)
# =============================================================================

func _build_jelly_bell_mesh(det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var rings: int = 16 if det else 7
	var segs: int = 40 if det else 16
	var max_r: float = 0.064
	var bell_h: float = 0.044

	var apex_col := Color(0.68, 0.88, 1.00, 0.42)
	var mid_col := Color(0.76, 0.72, 0.99, 0.34)
	var rim_col := Color(0.88, 0.68, 0.98, 0.62)

	var top_idx: int = buf.add_vert(Vector3(0.0, bell_h, 0.0), apex_col)
	var grid: Array[PackedInt32Array] = []
	for ri: int in range(1, rings + 1):
		var u: float = float(ri) / float(rings)
		var theta: float = u * PI * 0.56
		var r_base: float = sin(theta) * max_r
		var y_base: float = cos(theta) * bell_h
		# 伞缘微向内收 + 16 瓣扇贝形波浪缘瓣 (Scalloped lappets)
		var lappet_w: float = smoothstep(0.68, 1.0, u)
		var row := PackedInt32Array()
		row.resize(segs)
		for si: int in range(segs):
			var phi: float = TAU * float(si) / float(segs)
			var scallop: float = 1.0 + lappet_w * (0.065 if det else 0.03) * sin(phi * 16.0)
			var y_scallop: float = -lappet_w * 0.0038 * (0.5 + 0.5 * sin(phi * 16.0))
			var x: float = cos(phi) * r_base * scallop
			var z: float = sin(phi) * r_base * scallop
			var y: float = y_base + y_scallop
			var c: Color = apex_col.lerp(mid_col, smoothstep(0.0, 0.65, u)).lerp(rim_col, lappet_w)
			row[si] = buf.add_vert(Vector3(x, y, z), c)
		grid.append(row)

	for si: int in range(segs):
		var sn: int = (si + 1) % segs
		buf.add_tri(top_idx, grid[0][si], grid[0][sn])

	for ri: int in range(rings - 1):
		var r0: PackedInt32Array = grid[ri]
		var r1: PackedInt32Array = grid[ri + 1]
		for si: int in range(segs):
			var sn: int = (si + 1) % segs
			buf.add_quad(r0[si], r1[si], r1[sn], r0[sn])

	buf.commit_to_mesh(am)
	return am


func _build_jelly_gonad_mesh(det: bool) -> ArrayMesh:
	# 伞内 4 枚标志性四叶草玫瑰紫马蹄形生殖腺环！
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var arc_segs: int = 12 if det else 6
	var tube_sides: int = 8 if det else 4
	var c_in := Color(0.96, 0.44, 0.78, 0.88)
	var c_out := Color(0.99, 0.68, 0.90, 0.76)

	for gi: int in range(4):
		var base_a: float = gi * PI * 0.5 + PI * 0.25
		var center := Vector3(cos(base_a) * 0.022, 0.026, sin(base_a) * 0.022)
		var pts: Array[Vector3] = []
		var rads: Array[float] = []
		var cols: Array[Color] = []
		for ai: int in range(arc_segs + 1):
			var t: float = float(ai) / float(arc_segs)
			var ang: float = base_a + PI + lerpf(-2.15, 2.15, t)
			var r_loop: float = 0.0115
			pts.append(center + Vector3(cos(ang) * r_loop, sin(t * PI) * 0.004, sin(ang) * r_loop))
			rads.append(0.0032 * (0.55 + 0.45 * sin(t * PI)))
			cols.append(c_in.lerp(c_out, sin(t * PI) * 0.6))
		_append_chain_tube_buf(buf, pts, rads, cols, tube_sides, true, true)

	buf.commit_to_mesh(am)
	return am


func _build_jelly_arms_mesh(det: bool) -> ArrayMesh:
	# 4 条荷叶褶边飘逸口腕 + 16 条纤细伞缘触手
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var segs_u: int = 18 if det else 8
	var segs_v: int = 4 if det else 2
	var arm_root := Color(0.92, 0.72, 0.98, 0.74)
	var arm_tip := Color(0.76, 0.88, 1.00, 0.24)

	for ai: int in range(4):
		var ang: float = ai * PI * 0.5
		var dx: float = cos(ang)
		var dz: float = sin(ang)
		var px: float = -dz
		var pz: float = dx
		var grid: Array[PackedInt32Array] = []
		for i: int in range(segs_u + 1):
			var u: float = float(i) / float(segs_u)
			var y: float = 0.014 - u * 0.125
			var sway: float = sin(u * 6.5 + float(ai) * 1.4) * 0.014 * u
			var spread: float = 0.008 + u * 0.018
			var w: float = (0.013 * (1.0 - u * 0.68)) * (0.85 + 0.35 * sin(u * 22.0))
			var row := PackedInt32Array()
			row.resize(segs_v + 1)
			for j: int in range(segs_v + 1):
				var v: float = float(j) / float(segs_v) * 2.0 - 1.0
				var frill: float = sin(u * 28.0 + v * 3.0) * 0.004 * absf(v)
				var cx: float = dx * (spread + frill) + px * (v * w + sway)
				var cz: float = dz * (spread + frill) + pz * (v * w + sway)
				var col: Color = arm_root.lerp(arm_tip, pow(u, 0.85))
				row[j] = buf.add_vert(Vector3(cx, y, cz), col)
			grid.append(row)
		for i: int in range(segs_u):
			for j: int in range(segs_v):
				buf.add_quad(grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])

	# 伞缘纤细触手丝
	var tent_count: int = 16 if det else 8
	var tent_segs: int = 8 if det else 4
	var t_c0 := Color(0.84, 0.86, 1.00, 0.58)
	var t_c1 := Color(0.70, 0.84, 1.00, 0.14)
	for ti: int in range(tent_count):
		var phi: float = TAU * float(ti) / float(tent_count)
		var rx: float = cos(phi) * 0.060
		var rz: float = sin(phi) * 0.060
		var t_len: float = 0.088 + 0.028 * sin(float(ti) * 2.3)
		var pts: Array[Vector3] = []
		var rads: Array[float] = []
		var cols: Array[Color] = []
		for k: int in range(tent_segs + 1):
			var u: float = float(k) / float(tent_segs)
			var curl: float = sin(u * 5.0 + float(ti)) * 0.008 * u
			pts.append(Vector3(rx * (1.0 - u * 0.14) + curl, -0.002 - u * t_len, rz * (1.0 - u * 0.14) - curl * 0.6))
			rads.append(lerpf(0.0010, 0.00025, u))
			cols.append(t_c0.lerp(t_c1, u))
		_append_chain_tube_buf(buf, pts, rads, cols, 4, false, true)

	buf.commit_to_mesh(am)
	return am


# =============================================================================
# 2. 六角恐龙 / 白化美西螈几何构造器 (Leucistic Axolotl)
# =============================================================================

func _build_axolotl_body_mesh(det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var segs_z: int = 30 if det else 12
	var segs_a: int = 22 if det else 10

	var cream := Color(0.99, 0.91, 0.91)
	var blush := Color(0.98, 0.78, 0.82)
	var belly := Color(0.99, 0.95, 0.95)
	var cheek := Color(0.97, 0.68, 0.74)

	var grid: Array[PackedInt32Array] = []
	for i: int in range(segs_z + 1):
		var u: float = float(i) / float(segs_z) # 0=尾基(-0.028), 1=微笑吻端(+0.080)
		var z: float = lerpf(-0.028, 0.080, u)
		# 宽扁萌头 (u ∈ [0.60, 0.96]) + 饱满圆润躯干
		var head_bulge: float = exp(-pow((u - 0.76) * 5.8, 2.0))
		var neck_pinch: float = 1.0 - 0.18 * exp(-pow((u - 0.56) * 9.0, 2.0))
		var rx: float = (0.0175 * sin(clampf(u * 0.92 + 0.06, 0.05, 0.98) * PI) * neck_pinch + 0.0115 * head_bulge)
		var ry: float = (0.0155 * sin(clampf(u * 0.90 + 0.08, 0.05, 0.98) * PI) * neck_pinch + 0.0042 * head_bulge)
		if u > 0.88:
			var t_snout: float = (u - 0.88) / 0.12
			rx *= cos(t_snout * PI * 0.45)
			ry *= lerpf(1.0, 0.44, t_snout)
		rx = maxf(rx, 0.002)
		ry = maxf(ry, 0.002)
		var center_y: float = 0.0185 + 0.002 * head_bulge

		var row := PackedInt32Array()
		row.resize(segs_a)
		for j: int in range(segs_a):
			var a: float = TAU * float(j) / float(segs_a)
			var ca: float = cos(a)
			var sa: float = sin(a)
			# 腹部微扁贴近地面，头顶微圆
			var y: float = center_y + (sa * ry if sa >= 0.0 else sa * ry * 0.78)
			var x: float = ca * rx
			var col: Color = belly.lerp(cream, clampf(sa * 0.6 + 0.5, 0.0, 1.0))
			if sa > 0.25:
				col = col.lerp(blush, smoothstep(0.25, 0.95, sa) * 0.55)
			if u > 0.65 and u < 0.86 and absf(ca) > 0.55:
				col = col.lerp(cheek, 0.35)
			# 微笑嘴角微暗线
			if u > 0.84 and sa > -0.35 and sa < -0.05 and absf(ca) < 0.85:
				col = col.lerp(Color(0.76, 0.44, 0.50), 0.48)
			row[j] = buf.add_vert(Vector3(x, y, z), col)
		grid.append(row)

	for i: int in range(segs_z):
		for j: int in range(segs_a):
			var jn: int = (j + 1) % segs_a
			buf.add_quad(grid[i][j], grid[i + 1][j], grid[i + 1][jn], grid[i][jn])

	var rear_c: int = buf.add_vert(Vector3(0.0, 0.018, -0.029), cream)
	var front_c: int = buf.add_vert(Vector3(0.0, 0.017, 0.0815), blush)
	for j: int in range(segs_a):
		var jn: int = (j + 1) % segs_a
		buf.add_tri(rear_c, grid[0][j], grid[0][jn])
		buf.add_tri(front_c, grid[segs_z][jn], grid[segs_z][j])

	buf.commit_to_mesh(am)
	return am


func _build_axolotl_eyes_mesh(det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var rings: int = 10 if det else 5
	var segs: int = 14 if det else 7
	for sx: float in [-1.0, 1.0]:
		var center := Vector3(sx * 0.0165, 0.0245, 0.064)
		var look_n: Vector3 = Vector3(sx * 0.62, 0.22, 0.75).normalized()
		var spec_n: Vector3 = (look_n + Vector3(0.24, 0.62, 0.25)).normalized()
		var grid: Array[PackedInt32Array] = []
		for ri: int in range(rings + 1):
			var v: float = float(ri) / float(rings)
			var phi: float = PI * (v - 0.5)
			var row := PackedInt32Array()
			row.resize(segs)
			for si: int in range(segs):
				var th: float = TAU * float(si) / float(segs)
				var d := Vector3(cos(phi) * sin(th), sin(phi), cos(phi) * cos(th))
				var p: Vector3 = center + d * 0.0040
				var c := Color(0.06, 0.05, 0.08)
				var ld: float = d.dot(look_n)
				if ld > 0.55 and ld < 0.78:
					c = Color(0.42, 0.34, 0.24) # 细金虹膜圈
				elif ld >= 0.78:
					c = Color(0.01, 0.01, 0.02)
				if d.dot(spec_n) > 0.90:
					c = Color(0.99, 1.0, 1.0)
				row[si] = buf.add_vert(p, c)
			grid.append(row)
		for ri: int in range(rings):
			for si: int in range(segs):
				var sn: int = (si + 1) % segs
				buf.add_quad(grid[ri][si], grid[ri][sn], grid[ri + 1][sn], grid[ri + 1][si])
	buf.commit_to_mesh(am)
	return am


func _build_axolotl_gills_mesh(side: float, det: bool) -> ArrayMesh:
	# 3 支树枝状绯红羽鳃（每支带密集羽毛鳃丝！）
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var sides: int = 6 if det else 4
	var stalk_c0 := Color(0.95, 0.44, 0.54)
	var stalk_c1 := Color(0.86, 0.14, 0.28)
	var fil_c := Color(0.96, 0.24, 0.38)

	var pitches: Array[float] = [0.58, 0.14, -0.26]
	var z_offs: Array[float] = [0.004, 0.0, -0.004]
	var lens: Array[float] = [0.024, 0.027, 0.022]

	for gi: int in range(3):
		var pa: float = pitches[gi]
		var glen: float = lens[gi]
		var z0: float = z_offs[gi]
		var p0 := Vector3(0.0, 0.0, z0)
		var p1 := Vector3(side * cos(pa) * glen * 0.55, sin(pa) * glen * 0.55, z0 - 0.004)
		var p2 := Vector3(side * cos(pa) * glen, sin(pa) * glen + 0.003, z0 - 0.009)
		_append_chain_tube_buf(buf, [p0, p1, p2], [0.0022, 0.0016, 0.0007], [stalk_c0, stalk_c1, stalk_c1], sides, true, true)

		# 每支主干两侧萌发出羽毛状鳃丝 (Gill filaments)
		var fil_pairs: int = 5 if det else 2
		for fi: int in range(fil_pairs):
			var t: float = lerpf(0.28, 0.90, float(fi) / float(maxf(1, fil_pairs - 1)))
			var base_p: Vector3 = p0.lerp(p2, t)
			for f_sign: float in [-1.0, 1.0]:
				var tip_p: Vector3 = base_p + Vector3(side * 0.002, f_sign * 0.0055 * (1.0 - t * 0.3), -0.0045)
				_append_chain_tube_buf(buf, [base_p, tip_p], [0.00085, 0.00028], [stalk_c1, fil_c], 4, false, true)

	buf.commit_to_mesh(am)
	return am


func _build_axolotl_tail_mesh(det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var segs: int = 16 if det else 7
	var sides: int = 12 if det else 6
	var c0 := Color(0.99, 0.90, 0.90)
	var c1 := Color(0.98, 0.78, 0.84)

	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	var cols: Array[Color] = []
	for i: int in range(segs + 1):
		var u: float = float(i) / float(segs)
		pts.append(Vector3(0.0, 0.0, -u * 0.088))
		rads.append(lerpf(0.0115, 0.0014, pow(u, 0.78)))
		cols.append(c0.lerp(c1, u))
	_append_chain_tube_buf(buf, pts, rads, cols, sides, true, true)
	buf.commit_to_mesh(am)
	return am


func _build_axolotl_tail_fin_mesh(det: bool) -> ArrayMesh:
	# 标志性半透粉白背尾鳍褶（包覆尾背与尾腹）
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var segs_u: int = 20 if det else 8
	var segs_v: int = 6 if det else 3
	var inner_c := Color(0.99, 0.86, 0.90, 0.76)
	var outer_c := Color(1.00, 0.94, 0.96, 0.34)

	var grid: Array[PackedInt32Array] = []
	for i: int in range(segs_u + 1):
		var u: float = float(i) / float(segs_u)
		var z: float = lerpf(0.030, -0.102, u)
		var top_h: float = 0.022 * sin(pow(u, 0.72) * PI)
		var bot_h: float = 0.012 * smoothstep(0.32, 0.65, u) * sin(clampf((u - 0.28) / 0.72, 0.0, 1.0) * PI)
		var row := PackedInt32Array()
		row.resize(segs_v + 1)
		for j: int in range(segs_v + 1):
			var v: float = float(j) / float(segs_v)
			var y: float = lerpf(-bot_h, top_h, v)
			var edge_dist: float = absf(v * 2.0 - 1.0)
			var wave_x: float = sin(u * 14.0) * 0.0014 * edge_dist
			var c: Color = inner_c.lerp(outer_c, smoothstep(0.35, 1.0, edge_dist))
			row[j] = buf.add_vert(Vector3(wave_x, y, z), c)
		grid.append(row)

	for i: int in range(segs_u):
		for j: int in range(segs_v):
			buf.add_quad(grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])

	buf.commit_to_mesh(am)
	return am


func _build_axolotl_legs_mesh(group_idx: int, det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var sides: int = 8 if det else 5
	var skin := Color(0.99, 0.90, 0.90)
	var toe_c := Color(0.98, 0.78, 0.82)

	# 对角分组 (group 0: 左前 + 右后; group 1: 右前 + 左后)
	var pairs: Array[Vector2] = [Vector2(1.0, 0.026), Vector2(-1.0, -0.016)]
	if group_idx != 0:
		pairs = [Vector2(-1.0, 0.026), Vector2(1.0, -0.016)]
	for pair: Vector2 in pairs:
		var sx: float = pair.x
		var lz: float = pair.y
		var fwd_s: float = 0.008 if lz > 0.0 else -0.005
		var p0 := Vector3(sx * 0.014, 0.013, lz)
		var p1 := Vector3(sx * 0.026, 0.010, lz + fwd_s * 0.5)
		var p2 := Vector3(sx * 0.030, 0.003, lz + fwd_s)
		_append_chain_tube_buf(buf, [p0, p1, p2], [0.0048, 0.0040, 0.0034], [skin, skin, toe_c], sides, true, true)
		# 4 根可爱小脚趾
		var toes: int = 4 if det else 3
		for ti: int in range(toes):
			var ta: float = lerpf(-0.65, 0.65, float(ti) / float(toes - 1))
			var tp: Vector3 = p2 + Vector3(sx * cos(ta) * 0.0075, -0.0015, sin(ta) * 0.0075 + (0.003 if lz > 0.0 else -0.002))
			_append_chain_tube_buf(buf, [p2, tp], [0.0014, 0.0007], [toe_c, toe_c.lightened(0.08)], 5 if det else 4, false, true)

	buf.commit_to_mesh(am)
	return am


# =============================================================================
# 3. 朱红海星 / 琳琪海星几何构造器 (Reef Starfish)
# =============================================================================

func _build_starfish_mesh(det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()

	var rings: int = 18 if det else 8
	var segs: int = 60 if det else 25
	var base_r: float = 0.026
	var arm_r: float = 0.048
	var top_h: float = 0.0155
	var bot_h: float = 0.0035

	var vermilion := Color(0.94, 0.24, 0.14)
	var deep_crimson := Color(0.68, 0.10, 0.08)
	var coral_tip := Color(0.99, 0.46, 0.24)
	var cream_belly := Color(0.96, 0.86, 0.72)

	for side_sign: float in [1.0, -1.0]:
		var c_y: float = top_h if side_sign > 0.0 else 0.0005
		var c_col: Color = deep_crimson.lerp(vermilion, 0.5) if side_sign > 0.0 else cream_belly
		var center_idx: int = buf.add_vert(Vector3(0.0, c_y, 0.0), c_col)

		var ring_rows: Array[PackedInt32Array] = []
		for ri: int in range(1, rings + 1):
			var u: float = float(ri) / float(rings)
			var row := PackedInt32Array()
			row.resize(segs)
			for si: int in range(segs):
				var phi: float = TAU * float(si) / float(segs)
				# 有机五腕轮廓（饱满圆润腕基 + 自然微不对称弯曲）
				var arm_wave: float = 0.5 + 0.5 * cos(phi * 5.0 + 0.18 * sin(phi * 2.0))
				var arm_shape: float = pow(arm_wave, 2.2)
				var max_rad: float = base_r + arm_r * arm_shape
				var rad: float = u * max_rad
				# 腕尖自然微微上翘！
				var tip_curl: float = pow(u, 2.6) * arm_shape * 0.0065
				var dome: float = pow(maxf(0.0, 1.0 - u * u * 0.92), 0.58) * (0.68 + 0.32 * arm_shape)
				var y: float
				if side_sign > 0.0:
					y = 0.0035 + top_h * dome + tip_curl
				else:
					y = maxf(0.0005, 0.0035 - bot_h * dome + tip_curl * 0.85)
				var x: float = cos(phi) * rad
				var z: float = sin(phi) * rad

				var col: Color
				if side_sign < 0.0:
					col = cream_belly.lerp(vermilion, smoothstep(0.65, 1.0, u) * 0.55)
				else:
					var mottle: float = 0.5 + 0.5 * sin(phi * 15.0 + u * 18.0) * cos(u * 12.0)
					col = deep_crimson.lerp(vermilion, 0.35 + 0.55 * mottle).lerp(coral_tip, smoothstep(0.55, 1.0, u) * arm_shape * 0.65)
				row[si] = buf.add_vert(Vector3(x, y, z), col)
			ring_rows.append(row)

		for si: int in range(segs):
			var sn: int = (si + 1) % segs
			if side_sign > 0.0:
				buf.add_tri(center_idx, ring_rows[0][si], ring_rows[0][sn])
			else:
				buf.add_tri(center_idx, ring_rows[0][sn], ring_rows[0][si])

		for ri: int in range(rings - 1):
			var r0: PackedInt32Array = ring_rows[ri]
			var r1: PackedInt32Array = ring_rows[ri + 1]
			for si: int in range(segs):
				var sn: int = (si + 1) % segs
				if side_sign > 0.0:
					buf.add_quad(r0[si], r1[si], r1[sn], r0[sn])
				else:
					buf.add_quad(r0[si], r0[sn], r1[sn], r1[si])

	# 精细档在海星中央盘与五腕背脊雕刻奶油橙黄立体疣突颗粒 (Dorsal tubercles!)
	var tub_col0 := Color(0.92, 0.44, 0.22)
	var tub_col1 := Color(0.99, 0.82, 0.48)
	var per_arm: int = 5 if det else 2
	for arm_i: int in range(5):
		var a_ang: float = TAU * float(arm_i) / 5.0
		for ti: int in range(per_arm):
			var u: float = lerpf(0.18, 0.78, float(ti) / float(maxf(1, per_arm - 1)))
			var r_pos: float = u * (base_r + arm_r)
			var h_pos: float = 0.0035 + top_h * pow(maxf(0.0, 1.0 - u * u * 0.92), 0.58) + pow(u, 2.6) * 0.0065
			var rad_t: float = lerpf(0.0032, 0.0018, u)
			_append_ellipsoid_buf(
				buf,
				Vector3(cos(a_ang) * r_pos, h_pos, sin(a_ang) * r_pos),
				Vector3(rad_t, rad_t * 1.15, rad_t),
				tub_col0,
				tub_col1,
				4 if det else 3,
				7 if det else 5
			)

	buf.commit_to_mesh(am)
	return am


# =============================================================================
# 行为步进（水母节律搏动 / 六角恐龙漫步颤鳃 / 海星贴底蠕行）
# =============================================================================

func _step_moon_jelly(c: Dictionary, dt: float, is_tidal: bool, water_y: float, half_x: float, half_z: float) -> void:
	if not is_tidal:
		c.state_t -= dt
		if c.state_t <= 0:
			c.state_t = _rng.randf_range(3.2,8.5)
			c.pulse_rate = _rng.randf_range(1.65,2.85)
			c.drift = _rng.randf_range(-0.28,0.28)
	c["phase"] = float(c["phase"]) + dt * float(c.pulse_rate)
	var ph: float = float(c["phase"])
	var pos: Vector3 = c["pos"] as Vector3
	var vel: Vector3 = c["vel"] as Vector3
	var yaw: float = float(c["yaw"])

	var x_min: float = -half_x + 0.22
	var x_max: float = (TIDAL_DROP_X - 0.24) if is_tidal else (half_x - 0.22)
	var z_lim: float = half_z - 0.22

	# 节律性收缩推进 (pulse > 0 时向上+斜前轻推，随后舒张缓降)
	var pulse: float = sin(ph)
	var thrust: float = maxf(0.0, pulse)
	yaw += dt * (float(c.drift) + sin(ph * 0.23) * 0.12)

	var steer := Vector2(sin(yaw), cos(yaw))
	if pos.x < x_min + 0.16:
		steer.x += 1.6
	elif pos.x > x_max - 0.16:
		steer.x -= 1.6
	if pos.z < -z_lim + 0.16:
		steer.y += 1.6
	elif pos.z > z_lim - 0.16:
		steer.y -= 1.6
	if steer.length_squared() > 0.001:
		yaw = lerp_angle(yaw, atan2(steer.x, steer.y), clampf(dt * 1.6, 0.0, 1.0))

	var fwd_xz := Vector2(sin(yaw), cos(yaw))
	var sand_y: float = _world.habitat.sand_y(pos.x, pos.z)
	Hunger.tick(c, dt)
	c["eat_cd"] = maxf(0.0, float(c.get("eat_cd", 0.0)) - dt)
	var max_y := water_y - 0.12
	var jelly_clear := 0.22
	var min_y := sand_y + jelly_clear
	var food_vy := 0.0
	if float(c["eat_cd"]) <= 0.0 and Hunger.wants_food(c, 0.85) and _world.pellets.size() > 0:
		var best_pel: Dictionary = {}
		var best_d := 1.25
		for pel: Dictionary in _world.pellets:
			if bool(pel.get("shrinking", false)): continue
			var ft: String = String(pel.get("food_type", "general_pellet"))
			if ft not in ["floating_flake", "general_pellet", "protein_pellet"]: continue
			var d := pos.distance_to(pel["pos"] as Vector3)
			if d < best_d and (d > 0.15 or _world.hardscape.segment_clear(pos, pel.pos, 0.018, 0.03)):
				best_d = d
				best_pel = pel
		if not best_pel.is_empty():
			var pp: Vector3 = best_pel["pos"]
			var to_p := Vector2(pp.x - pos.x, pp.z - pos.z)
			if to_p.length_squared() > 0.0004:
				steer += to_p.normalized() * 1.4
				yaw = lerp_angle(yaw, atan2(to_p.x, to_p.y), clampf(dt * 1.8, 0.0, 1.0))
			food_vy = clampf((pp.y - pos.y) * 0.45, -0.04, 0.05)
			if best_d <= 0.15:
				best_pel["shrinking"] = true
				best_pel["shrink_t"] = 0.32
				best_pel["shrink_dur"] = 0.32
				best_pel["mouth_pos"] = pos + Vector3(0.0, -0.04, 0.0)
				Hunger.on_eat(c, 0.85)
				c["eat_cd"] = 2.8
	if min_y > max_y - 0.04:
		# Sculpted sand mound is too shallow here — drift downhill into deeper water.
		var n: Vector3 = _world.habitat.sand_normal(pos.x, pos.z)
		var downhill := Vector2(n.x, n.z)
		if downhill.length_squared() < 0.001:
			downhill = Vector2(-pos.x, -pos.z)
		downhill = downhill.normalized()
		steer += downhill * 3.0
		vel.x = lerpf(vel.x, downhill.x * 0.14, clampf(dt * 4.0, 0.0, 1.0))
		vel.z = lerpf(vel.z, downhill.y * 0.14, clampf(dt * 4.0, 0.0, 1.0))

	var target_vy: float = lerpf(-0.022, 0.052, thrust) + food_vy
	if pos.y < min_y + 0.08:
		target_vy += 0.08
	elif pos.y > max_y - 0.08:
		target_vy -= 0.06

	var flow := Vector3.ZERO
	if not is_tidal:
		flow = _world.habitat.current(pos).limit_length(0.18) * 0.32
	var drift := fwd_xz * (0.018 + 0.036 * thrust) + Vector2(flow.x,flow.z)
	vel.x = lerpf(vel.x, drift.x, dt * 2.5)
	vel.z = lerpf(vel.z, drift.y, dt * 2.5)
	target_vy += flow.y
	vel.y = lerpf(vel.y, target_vy, dt * 3.0)

	vel += _world.hardscape.push(pos,0.16)*dt*4.0
	pos = _world.hardscape.slide(dt,pos,vel*dt,0.105)
	pos.x = clampf(pos.x, x_min, x_max)
	pos.z = clampf(pos.z, -z_lim, z_lim)
	var post_sand_y: float = _world.habitat.sand_y(pos.x, pos.z)
	var post_min_y: float = post_sand_y + 0.18
	pos.y = maxf(clampf(pos.y, post_min_y, maxf(post_min_y, max_y)), post_min_y)

	c["pos"] = pos
	c["vel"] = vel
	c["yaw"] = yaw

	_apply_creature_transform(c, dt)


# These two walkers cannot climb the tidal shelf. Skip unreachable sites,
# including food trapped behind a rock within biting distance.
func _nearest_bottom_food(pos: Vector3, radius: float, diet: Array, reach: float, area: Rect2) -> Dictionary:
	var env: Habitat = _world.habitat
	var best := {}
	var best_d2 := INF
	for item: Dictionary in _world.food_registry.query_candidates(pos, radius, diet):
		var p: Vector3 = item.pos
		var d2 := pos.distance_squared_to(p)
		if d2 >= best_d2 or env.depth(p.x,p.z) < 0.08 or item.zone != env.zone_of_x(pos.x):
			continue
		var site := Vector2(p.x, p.z)
		if site.distance_to(site.clamp(area.position, area.end)) > reach:
			continue
		if site.distance_to(Vector2(pos.x, pos.z)) <= reach:
			if absf(pos.y-p.y) > 0.16 or not _world.food_registry.bite_clear(_world, pos, p):
				continue
		best_d2 = d2
		best = item
	return best


func _step_axolotl(c: Dictionary, dt: float, is_tidal: bool, water_y: float, half_x: float, half_z: float) -> void:
	Hunger.tick(c, dt)
	c["eat_cd"] = maxf(0.0, float(c.get("eat_cd", 0.0)) - dt)
	c["phase"] = float(c["phase"]) + dt * 3.2
	c["state_t"] = float(c["state_t"]) - dt
	c["gill_flick"] = float(c["gill_flick"]) - dt
	var pos: Vector3 = c["pos"] as Vector3
	var yaw: float = float(c["yaw"])
	var target_yaw: float = float(c["target_yaw"])
	var paused: bool = bool(c["is_paused"])

	if float(c["state_t"]) <= 0.0:
		paused = not paused and (is_tidal or _rng.randf() < 0.72)
		c["is_paused"] = paused
		c["state_t"] = _rng.randf_range(2.2, 5.2) if paused else _rng.randf_range(3.5, 7.5)
		if not paused:
			target_yaw += _rng.randf_range(-1.3, 1.3)
			c.stride = 0.052 if is_tidal else _rng.randf_range(0.026,0.072)

	var x_min: float = -half_x + 0.22
	var x_max: float = (TIDAL_DROP_X - 0.24) if is_tidal else (half_x - 0.22)
	var z_lim: float = half_z - 0.20

	var steer := Vector2(sin(target_yaw), cos(target_yaw))
	var chasing_food := false
	if c.eat_cd <= 0.0 and _world.food_registry != null and not _world.food_registry.is_empty() and Hunger.wants_food(c, 0.9):
		var area := Rect2(x_min, -z_lim, x_max - x_min, 2.0 * z_lim)
		var best_f := _nearest_bottom_food(pos, 1.6, AXOLOTL_DIET, 0.14, area)
		if not best_f.is_empty():
			var fpos: Vector3 = best_f["pos"]
			var to_f := Vector2(fpos.x - pos.x, fpos.z - pos.z)
			if to_f.length() <= 0.14:
				var res: Dictionary = _world.food_registry.consume_portion(_world, int(best_f["id"]), pos, 0.16, AXOLOTL_DIET)
				if bool(res.get("ok", false)):
					Hunger.on_eat(c, 1.0)
					c["eat_cd"] = 2.6
					c["gill_flick"] = 0.45
			else:
				steer = to_f.normalized() * 2.4
				paused = false
				chasing_food = true
	if pos.x < x_min + 0.18:
		steer.x += 2.0
	elif pos.x > x_max - 0.18:
		steer.x -= 2.0
	if pos.z < -z_lim + 0.18:
		steer.y += 2.0
	elif pos.z > z_lim - 0.18:
		steer.y -= 2.0
	steer += _world.hardscape.ground_push(pos,0.16)*2.8
	if steer.length_squared() > 0.001:
		target_yaw = atan2(steer.x, steer.y)

	yaw = lerp_angle(yaw, target_yaw, clampf(dt * 1.8, 0.0, 1.0))
	var desired := 0.0 if paused else (0.095 if chasing_food else float(c.stride))
	c.pace = move_toward(c.pace,desired,dt*0.11)
	var spd: float = c.pace
	pos = _world.hardscape.slide(dt,pos,Vector3(sin(yaw),0,cos(yaw))*spd*dt,0.10,true)
	pos.x = clampf(pos.x,x_min,x_max)
	pos.z = clampf(pos.z,-z_lim,z_lim)

	var sy: float = _world.habitat.sand_y(pos.x, pos.z)
	var up_t: Vector3 = _world.habitat.sand_normal(pos.x, pos.z)
	if sy > water_y - 0.08:
		var dh := Vector2(up_t.x, up_t.z)
		if dh.length_squared() < 0.001: dh = Vector2(-pos.x, -pos.z)
		dh = dh.normalized()
		pos.x = clampf(pos.x + dh.x * dt * 0.12, x_min, x_max)
		pos.z = clampf(pos.z + dh.y * dt * 0.12, -z_lim, z_lim)
		sy = _world.habitat.sand_y(pos.x, pos.z)
		up_t = _world.habitat.sand_normal(pos.x, pos.z)
	pos.y = maxf(lerpf(pos.y, sy, clampf(dt * 12.0, 0.0, 1.0)), sy)
	c["smooth_up"] = (c["smooth_up"] as Vector3).lerp(up_t, clampf(dt * 5.0, 0.0, 1.0)).normalized()

	c["pos"] = pos
	c["yaw"] = yaw
	c["target_yaw"] = target_yaw
	if float(c["gill_flick"]) < -0.45:
		c["gill_flick"] = _rng.randf_range(3.0, 7.0)

	_apply_creature_transform(c, dt)


func _step_starfish(c: Dictionary, dt: float, is_tidal: bool, water_y: float, half_x: float, half_z: float) -> void:
	Hunger.tick(c, dt)
	c["eat_cd"] = maxf(0.0, float(c.get("eat_cd", 0.0)) - dt)
	c["phase"] = float(c["phase"]) + dt * 1.1
	var pos: Vector3 = c["pos"] as Vector3
	var yaw: float = float(c["yaw"])
	var target_yaw: float = c.target_yaw
	c.state_t -= dt
	if c.state_t <= 0.0:
		c.is_paused = not c.is_paused and _rng.randf() < 0.40
		c.state_t = _rng.randf_range(2.0,6.0) if c.is_paused else _rng.randf_range(5.0,14.0)
		if not c.is_paused:
			target_yaw += _rng.randf_range(-1.1,1.1)
			c.stride = _rng.randf_range(0.004,0.011)
			c.drift = _rng.randf_range(-0.09,0.09)
	target_yaw += float(c.drift) * dt

	var x_min: float = -half_x + 0.18
	var x_max: float = (TIDAL_DROP_X - 0.22) if is_tidal else (half_x - 0.18)
	var z_lim: float = half_z - 0.18

	var steer := Vector2(sin(target_yaw), cos(target_yaw))
	var chasing_food := false
	if float(c["eat_cd"]) <= 0.0 and _world.food_registry != null and not _world.food_registry.is_empty() and Hunger.wants_food(c, 0.85):
		var area := Rect2(x_min, -z_lim, x_max - x_min, 2.0 * z_lim)
		var bf := _nearest_bottom_food(pos, 1.4, STARFISH_DIET, 0.12, area)
		if not bf.is_empty():
			var fp: Vector3 = bf["pos"]
			var to_f := Vector2(fp.x - pos.x, fp.z - pos.z)
			if to_f.length() <= 0.12:
				var res: Dictionary = _world.food_registry.consume_portion(_world, int(bf["id"]), pos, 0.15, STARFISH_DIET)
				if bool(res.get("ok", false)):
					Hunger.on_eat(c, 0.95)
					c["eat_cd"] = 3.5
			else:
				steer = to_f.normalized() * 2.2
				c["is_paused"] = false
				chasing_food = true
	if pos.x < x_min + 0.14:
		steer.x += 1.6
	elif pos.x > x_max - 0.14:
		steer.x -= 1.6
	if pos.z < -z_lim + 0.14:
		steer.y += 1.6
	elif pos.z > z_lim - 0.14:
		steer.y -= 1.6
	steer += _world.hardscape.ground_push(pos,0.16)*2.8
	if steer.length_squared() > 0.001:
		target_yaw = atan2(steer.x, steer.y)

	yaw = rotate_toward(yaw,target_yaw,dt * minf(0.28,float(c.pace)*40.0))
	c.pace = move_toward(c.pace, 0.0 if c.is_paused else (0.022 if chasing_food else float(c.stride)), dt*0.008)
	var spd: float = c.pace
	pos = _world.hardscape.slide(dt,pos,Vector3(sin(yaw),0,cos(yaw))*spd*dt,0.08,true)
	pos.x = clampf(pos.x,x_min,x_max)
	pos.z = clampf(pos.z,-z_lim,z_lim)

	var sy: float = _world.habitat.sand_y(pos.x, pos.z)
	var up_t: Vector3 = _world.habitat.sand_normal(pos.x, pos.z)
	if sy > water_y - 0.04:
		var dh := Vector2(up_t.x, up_t.z)
		if dh.length_squared() < 0.001: dh = Vector2(-pos.x, -pos.z)
		dh = dh.normalized()
		pos.x = clampf(pos.x + dh.x * dt * 0.08, x_min, x_max)
		pos.z = clampf(pos.z + dh.y * dt * 0.08, -z_lim, z_lim)
		sy = _world.habitat.sand_y(pos.x, pos.z)
		up_t = _world.habitat.sand_normal(pos.x, pos.z)
	pos.y = maxf(lerpf(pos.y, sy, clampf(dt * 10.0, 0.0, 1.0)), sy)
	c["smooth_up"] = (c["smooth_up"] as Vector3).lerp(up_t, clampf(dt * 4.0, 0.0, 1.0)).normalized()

	c["pos"] = pos
	c["yaw"] = yaw
	c["target_yaw"] = target_yaw
	_apply_creature_transform(c, dt)


func _apply_creature_transform(c: Dictionary, _dt: float) -> void:
	var sp: String = String(c["species"])
	var root: Node3D = c["root"] as Node3D
	var pos: Vector3 = c["pos"] as Vector3
	var yaw: float = float(c["yaw"])
	var ph: float = float(c["phase"])
	var sc: float = float(c.get("scale", 1.0))

	if sp == "moon_jelly":
		var tilt_x: float = sin(ph * 0.5) * 0.14
		var tilt_z: float = cos(ph * 0.4) * 0.12
		root.position = pos
		root.basis = Basis.from_euler(Vector3(tilt_x, yaw, tilt_z)).scaled(Vector3(sc, sc, sc))
		var pulse: float = sin(ph)
		var bell_p: Node3D = c["bell_pivot"] as Node3D
		var xz_sc: float = 1.0 - 0.16 * pulse
		var y_sc: float = 1.0 + 0.18 * pulse
		bell_p.scale = Vector3(xz_sc, y_sc, xz_sc)
		var arms_p: Node3D = c["arms_pivot"] as Node3D
		arms_p.rotation = Vector3(sin(ph - 0.7) * 0.10, ph * 0.08, cos(ph - 0.5) * 0.08)
	else:
		var up_n: Vector3 = c["smooth_up"] as Vector3
		var fwd_flat := Vector3(sin(yaw), 0.0, cos(yaw))
		var right := up_n.cross(fwd_flat)
		right = Vector3.RIGHT if right.length_squared() < 0.0001 else right.normalized()
		var fwd := right.cross(up_n).normalized()
		root.position = pos
		root.basis = Basis(right, up_n, fwd).scaled(Vector3(sc, sc, sc))

		if sp == "axolotl":
			var moving := clampf(float(c.pace) / 0.065,0.0,1.0)
			var tail_p: Node3D = c["tail_pivot"] as Node3D
			tail_p.rotation.y = sin(ph * 1.4) * lerpf(0.08, 0.28, moving)
			var legs_a: Node3D = c["legs_a"] as Node3D
			var legs_b: Node3D = c["legs_b"] as Node3D
			var walk: float = sin(ph * 2.2) * 0.16 * moving
			legs_a.rotation.x = walk
			legs_b.rotation.x = -walk
			# 招牌羽鳃间歇性灵动轻颤
			var gf: float = float(c.get("gill_flick", 1.0))
			var flick_a: float = sin(gf * 22.0) * 0.24 if gf < 0.0 else sin(ph * 0.7) * 0.04
			(c["gill_l"] as Node3D).rotation.y = flick_a
			(c["gill_r"] as Node3D).rotation.y = -flick_a


# =============================================================================
# 通用索引几何辅助与世界查询
# =============================================================================

func _append_chain_tube_buf(
	buf: _SurfBuf,
	pts: Array[Vector3],
	rads: Array[float],
	cols: Array[Color],
	sides: int,
	cap_start: bool,
	cap_end: bool
) -> void:
	var n_pts: int = pts.size()
	if n_pts < 2:
		return
	var rings: Array[PackedInt32Array] = []
	var prev_u := Vector3.ZERO
	for pi: int in range(n_pts):
		var tangent: Vector3
		if pi == 0:
			tangent = pts[1] - pts[0]
		elif pi == n_pts - 1:
			tangent = pts[n_pts - 1] - pts[n_pts - 2]
		else:
			tangent = pts[pi + 1] - pts[pi - 1]
		tangent = tangent.normalized() if tangent.length_squared() > 1e-10 else Vector3.FORWARD
		var u: Vector3
		if prev_u.length_squared() < 0.5:
			var ref := Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
			u = tangent.cross(ref).normalized()
		else:
			u = prev_u - tangent * prev_u.dot(tangent)
			if u.length_squared() < 1e-6:
				var ref2 := Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
				u = tangent.cross(ref2).normalized()
			else:
				u = u.normalized()
		var v: Vector3 = tangent.cross(u).normalized()
		prev_u = u
		var row := PackedInt32Array()
		row.resize(sides)
		for si: int in range(sides):
			var ang: float = TAU * float(si) / float(sides)
			row[si] = buf.add_vert(pts[pi] + (u * cos(ang) + v * sin(ang)) * rads[pi], cols[pi])
		rings.append(row)
	for pi: int in range(n_pts - 1):
		var r0: PackedInt32Array = rings[pi]
		var r1: PackedInt32Array = rings[pi + 1]
		for si: int in range(sides):
			var sn: int = (si + 1) % sides
			buf.add_quad(r0[si], r1[si], r1[sn], r0[sn])
	if cap_start:
		var c0: int = buf.add_vert(pts[0], cols[0])
		for si: int in range(sides):
			buf.add_tri(c0, rings[0][si], rings[0][(si + 1) % sides])
	if cap_end:
		var cn: int = buf.add_vert(pts[n_pts - 1], cols[n_pts - 1])
		for si: int in range(sides):
			buf.add_tri(cn, rings[n_pts - 1][(si + 1) % sides], rings[n_pts - 1][si])


func _append_ellipsoid_buf(
	buf: _SurfBuf,
	center: Vector3,
	radii: Vector3,
	bot_col: Color,
	top_col: Color,
	rings: int,
	segs: int
) -> void:
	var grid: Array[PackedInt32Array] = []
	for ri: int in range(rings + 1):
		var v: float = float(ri) / float(rings)
		var phi: float = PI * (v - 0.5)
		var c: Color = bot_col.lerp(top_col, v)
		var row := PackedInt32Array()
		row.resize(segs)
		for si: int in range(segs):
			var th: float = TAU * float(si) / float(segs)
			var p: Vector3 = center + radii * Vector3(cos(phi) * sin(th), sin(phi), cos(phi) * cos(th))
			row[si] = buf.add_vert(p, c)
		grid.append(row)
	for ri: int in range(rings):
		for si: int in range(segs):
			var sn: int = (si + 1) % segs
			buf.add_quad(grid[ri][si], grid[ri][sn], grid[ri + 1][sn], grid[ri + 1][si])


func _build_eel(det: bool) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var points: Array[Vector3] = []
	var radii: Array[float] = []
	var colors: Array[Color] = []
	var n := 42 if det else 20
	for i in n+1:
		var t := float(i)/n
		points.append(Vector3.UP*lerpf(-0.023,0.305,t))
		radii.append(lerpf(0.012,0.014,t))
		colors.append(Color("c3af83").lerp(Color("fff3ce"),t))
	for pair in [[0.313,0.015],[0.321,0.014],[0.329,0.011],[0.333,0.006],[0.334,0.002]]:
		points.append(Vector3.UP*pair[0])
		radii.append(pair[1])
		colors.append(Color("fff1c7"))
	var sides := 16 if det else 9
	_append_chain_tube_buf(buf,points,radii,colors,sides,true,true)
	var dark := Color("101929")
	for side in [-1,1]:
		var eye := Vector3(-0.002,0.315,0.012*side)
		_append_ellipsoid_buf(buf,eye,Vector3.ONE*0.006,Color("ce8624"),Color("ffdf65"),6,sides)
		_append_ellipsoid_buf(buf,eye+Vector3(0,0.0006,0.003*side),Vector3.ONE*0.0044,dark,dark,6,sides)
		_append_ellipsoid_buf(buf,eye+Vector3(-0.002,0.002,0.0066*side),Vector3.ONE*0.0013,Color.WHITE,Color.WHITE,4,7)
	_append_ellipsoid_buf(buf,Vector3(0.005,0.332,0),Vector3(0.0009,0.002,0.006),dark,dark,4,10)
	buf.commit_to_mesh(mesh)
	return mesh
