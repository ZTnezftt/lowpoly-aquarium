extends Node3D

# =============================================================================
# Biome Pack 5: Freshwater Snails & Bristlenose Pleco (底栖清洁微生态)
# - 斑马螺 (nerite_snail × 2) & 黄金苹果螺 (mystery_snail × 2):
#   程序化对数螺线贝壳 (ArrayMesh + 顶点色条纹/琥珀渐变)、软体腹足与摆动触角，
#   贴合砂面法线缓慢爬行；兼容矩形缸与 7 字形潮汐缸。
# - 胡子异形 / 清道夫 (pleco × 2):
#   约 0.18m 扁平装甲底栖鲶鱼，宽大帆状背鳍、宽胸鳍、深褐/橄榄斑点骨板、
#   口部胡须与腹面吸盘口；执行短促底栖突进 + 长时间静止贴砂啃食停顿，
#   潮汐缸落潮时自动撤退至左侧深水区。
# =============================================================================

const DEFAULT_HALF_X: float = 1.60
const DEFAULT_HALF_Z: float = 0.85
const DEFAULT_WATER_LEVEL: float = 1.32
const TIDAL_DROP_X: float = -0.06
const TIDAL_SHELF_Y: float = 0.72

class SnailAgent:
	var kind: String = "nerite_snail" # "nerite_snail" or "mystery_snail"
	var root: Node3D
	var shell_mi: MeshInstance3D
	var body_mi: MeshInstance3D
	var antenna_l: MeshInstance3D
	var antenna_r: MeshInstance3D
	var pos: Vector3 = Vector3.ZERO
	var yaw: float = 0.0
	var target_yaw: float = 0.0
	var speed: float = 0.016
	var base_speed: float = 0.016
	var scale_factor: float = 1.0
	var pause_timer: float = 0.0
	var move_timer: float = 4.0
	var is_paused: bool = false
	var tuck_amount: float = 0.0
	var anim_phase: float = 0.0
	var prefer_shallow: bool = false
	var smooth_up: Vector3 = Vector3.UP

class PlecoAgent:
	var root: Node3D
	var body_mi: MeshInstance3D
	var dorsal_fin: MeshInstance3D
	var pec_l: MeshInstance3D
	var pec_r: MeshInstance3D
	var caudal_fin: MeshInstance3D
	var pos: Vector3 = Vector3.ZERO
	var yaw: float = 0.0
	var target_pos: Vector3 = Vector3.ZERO
	var scale_factor: float = 1.0
	var state: String = "rest" # "rest", "dart", "retreat"
	var state_timer: float = 5.0
	var dart_speed: float = 0.28
	var current_speed: float = 0.0
	var swim_phase: float = 0.0
	var flare_phase: float = 0.0
	var hover_y: float = 0.0
	var smooth_up: Vector3 = Vector3.UP

var _world: Node3D = null
var _shader_caustics: Shader = null
var _detailed: bool = true
var _edit_mode: bool = false
var _initialized: bool = false
var _rng := RandomNumberGenerator.new()

var _snails: Array[SnailAgent] = []
var _plecos: Array[PlecoAgent] = []
var _caustics_mats: Array[ShaderMaterial] = []

# Mesh caches keyed by bool (detailed vs low-poly)
var _mesh_nerite_shell: Dictionary = {}
var _mesh_mystery_shell: Dictionary = {}
var _mesh_nerite_body: Dictionary = {}
var _mesh_mystery_body: Dictionary = {}
var _mesh_antenna: Dictionary = {}
var _mesh_pleco_body: Dictionary = {}
var _mesh_pleco_dorsal: Dictionary = {}
var _mesh_pleco_pec_l: Dictionary = {}
var _mesh_pleco_pec_r: Dictionary = {}
var _mesh_pleco_caudal: Dictionary = {}

var _mat_shell: Material = null
var _mat_soft_body: Material = null
var _mat_pleco_armor: Material = null
var _mat_pleco_fin: Material = null


func setup(world: Node3D, shader_caustics: Shader, detailed: bool = true) -> void:
	_world = world
	_shader_caustics = shader_caustics
	_detailed = detailed
	_rng.seed = 202655

	_clear_existing()
	_build_materials()
	_ensure_meshes(_detailed)
	_spawn_snails()
	_spawn_plecos()
	_initialized = true
	set_edit_mode(_edit_mode)


func set_detailed(value: bool) -> void:
	_detailed = value
	if not _initialized:
		return
	_ensure_meshes(_detailed)
	_apply_detail_to_materials()
	for s: SnailAgent in _snails:
		if s.kind == "nerite_snail":
			s.shell_mi.mesh = _mesh_nerite_shell[_detailed] as ArrayMesh
			s.body_mi.mesh = _mesh_nerite_body[_detailed] as ArrayMesh
		else:
			s.shell_mi.mesh = _mesh_mystery_shell[_detailed] as ArrayMesh
			s.body_mi.mesh = _mesh_mystery_body[_detailed] as ArrayMesh
		s.antenna_l.mesh = _mesh_antenna[_detailed] as ArrayMesh
		s.antenna_r.mesh = _mesh_antenna[_detailed] as ArrayMesh
	for p: PlecoAgent in _plecos:
		p.body_mi.mesh = _mesh_pleco_body[_detailed] as ArrayMesh
		p.dorsal_fin.mesh = _mesh_pleco_dorsal[_detailed] as ArrayMesh
		p.pec_l.mesh = _mesh_pleco_pec_l[_detailed] as ArrayMesh
		p.pec_r.mesh = _mesh_pleco_pec_r[_detailed] as ArrayMesh
		p.caudal_fin.mesh = _mesh_pleco_caudal[_detailed] as ArrayMesh


func set_edit_mode(on: bool) -> void:
	_edit_mode = on
	visible = not on
	var wl: float = -10.0 if on else _get_water_level(_world)
	for sm: ShaderMaterial in _caustics_mats:
		sm.set_shader_parameter("water_level", wl)


func step(world: Node3D, dt: float) -> void:
	if not _initialized or _edit_mode:
		return
	if world != null:
		_world = world
	var clamped_dt: float = clampf(dt, 0.0001, 0.08)

	var water_y: float = _get_water_level(_world)
	for sm: ShaderMaterial in _caustics_mats:
		sm.set_shader_parameter("water_level", water_y)

	var is_tidal: bool = _is_tidal_active(_world)
	var half_x: float = _get_half_x(_world)
	var half_z: float = _get_half_z(_world)

	for s: SnailAgent in _snails:
		_step_snail(s, clamped_dt, is_tidal, water_y, half_x, half_z)
	for p: PlecoAgent in _plecos:
		_step_pleco(p, clamped_dt, is_tidal, water_y, half_x, half_z)


# =============================================================================
# Setup & Materials
# =============================================================================

func _clear_existing() -> void:
	for child: Node in get_children():
		child.queue_free()
	_snails.clear()
	_plecos.clear()
	_caustics_mats.clear()


func _make_critter_material(roughness: float, albedo_scale: float, caustic_str: float, facet: float) -> Material:
	if _shader_caustics != null:
		var sm := ShaderMaterial.new()
		sm.shader = _shader_caustics
		sm.set_shader_parameter("roughness_val", roughness)
		sm.set_shader_parameter("albedo_scale", albedo_scale)
		sm.set_shader_parameter("caustic_strength", caustic_str)
		sm.set_shader_parameter("water_level", _get_water_level(_world))
		sm.set_shader_parameter("facet_blend", facet)
		sm.set_shader_parameter("surface_kind", 0)
		_caustics_mats.append(sm)
		return sm
	var std := StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.roughness = roughness
	std.cull_mode = BaseMaterial3D.CULL_DISABLED
	return std


func _build_materials() -> void:
	var f_smooth: float = 0.22 if _detailed else 1.0
	var f_armor: float = 0.32 if _detailed else 1.0
	_mat_shell = _make_critter_material(0.34, 0.96, 0.42, f_smooth)
	_mat_soft_body = _make_critter_material(0.74, 0.92, 0.30, f_smooth)
	_mat_pleco_armor = _make_critter_material(0.62, 0.92, 0.38, f_armor)
	_mat_pleco_fin = _make_critter_material(0.54, 0.94, 0.34, f_smooth)


func _apply_detail_to_materials() -> void:
	var f_smooth: float = 0.22 if _detailed else 1.0
	var f_armor: float = 0.32 if _detailed else 1.0
	if _mat_shell is ShaderMaterial:
		(_mat_shell as ShaderMaterial).set_shader_parameter("facet_blend", f_smooth)
	if _mat_soft_body is ShaderMaterial:
		(_mat_soft_body as ShaderMaterial).set_shader_parameter("facet_blend", f_smooth)
	if _mat_pleco_armor is ShaderMaterial:
		(_mat_pleco_armor as ShaderMaterial).set_shader_parameter("facet_blend", f_armor)
	if _mat_pleco_fin is ShaderMaterial:
		(_mat_pleco_fin as ShaderMaterial).set_shader_parameter("facet_blend", f_smooth)


func _ensure_meshes(det: bool) -> void:
	if not _mesh_nerite_shell.has(det):
		_mesh_nerite_shell[det] = _build_snail_shell_mesh(true, det)
	if not _mesh_mystery_shell.has(det):
		_mesh_mystery_shell[det] = _build_snail_shell_mesh(false, det)
	if not _mesh_nerite_body.has(det):
		_mesh_nerite_body[det] = _build_snail_body_mesh(true, det)
	if not _mesh_mystery_body.has(det):
		_mesh_mystery_body[det] = _build_snail_body_mesh(false, det)
	if not _mesh_antenna.has(det):
		_mesh_antenna[det] = _build_snail_antenna_mesh(det)
	if not _mesh_pleco_body.has(det):
		_mesh_pleco_body[det] = _build_pleco_body_mesh(det)
	if not _mesh_pleco_dorsal.has(det):
		_mesh_pleco_dorsal[det] = _build_pleco_dorsal_fin_mesh(det)
	if not _mesh_pleco_pec_l.has(det):
		_mesh_pleco_pec_l[det] = _build_pleco_pectoral_fin_mesh(1.0, det)
	if not _mesh_pleco_pec_r.has(det):
		_mesh_pleco_pec_r[det] = _build_pleco_pectoral_fin_mesh(-1.0, det)
	if not _mesh_pleco_caudal.has(det):
		_mesh_pleco_caudal[det] = _build_pleco_caudal_fin_mesh(det)


# =============================================================================
# Spawning Critters
# =============================================================================

func _spawn_snails() -> void:
	# 2 × Nerite Snail (斑马螺) + 2 × Golden Mystery Snail (黄金苹果螺)
	var specs: Array[Dictionary] = [
		{"kind": "nerite_snail", "x": -0.68, "z": 0.42, "scale": 0.96, "shallow": false},
		{"kind": "nerite_snail", "x": 0.56, "z": -0.24, "scale": 1.06, "shallow": true},
		{"kind": "mystery_snail", "x": -0.32, "z": -0.34, "scale": 0.98, "shallow": false},
		{"kind": "mystery_snail", "x": 0.84, "z": 0.30, "scale": 1.08, "shallow": true},
	]
	for i: int in range(specs.size()):
		var spec: Dictionary = specs[i]
		var s := SnailAgent.new()
		s.kind = str(spec["kind"])
		s.scale_factor = float(spec["scale"])
		s.prefer_shallow = bool(spec["shallow"])
		s.base_speed = _rng.randf_range(0.013, 0.022) if s.kind == "nerite_snail" else _rng.randf_range(0.016, 0.026)
		s.speed = s.base_speed
		s.yaw = _rng.randf_range(0.0, TAU)
		s.target_yaw = s.yaw
		s.move_timer = _rng.randf_range(4.0, 9.0)
		s.anim_phase = _rng.randf_range(0.0, TAU)

		var sx: float = float(spec["x"])
		var sz: float = float(spec["z"])
		var sy: float = _get_sand_height(_world, sx, sz)
		s.pos = Vector3(sx, sy, sz)
		s.smooth_up = _get_sand_normal(_world, sx, sz)

		var root := Node3D.new()
		root.name = "%s_%d" % [s.kind, i]
		add_child(root)
		s.root = root

		var body_mi := MeshInstance3D.new()
		body_mi.mesh = (_mesh_nerite_body[_detailed] if s.kind == "nerite_snail" else _mesh_mystery_body[_detailed]) as ArrayMesh
		body_mi.material_override = _mat_soft_body
		root.add_child(body_mi)
		s.body_mi = body_mi

		var shell_mi := MeshInstance3D.new()
		shell_mi.mesh = (_mesh_nerite_shell[_detailed] if s.kind == "nerite_snail" else _mesh_mystery_shell[_detailed]) as ArrayMesh
		shell_mi.material_override = _mat_shell
		if s.kind == "nerite_snail":
			shell_mi.position = Vector3(0.0, 0.004, -0.003)
			shell_mi.rotation = Vector3.ZERO
		else:
			shell_mi.position = Vector3(0.0, 0.005, -0.004)
			shell_mi.rotation = Vector3.ZERO
		root.add_child(shell_mi)
		s.shell_mi = shell_mi

		var ant_z: float = 0.020 if s.kind == "nerite_snail" else 0.026
		var ant_y: float = 0.006 if s.kind == "nerite_snail" else 0.008
		var ant_x: float = 0.005 if s.kind == "nerite_snail" else 0.0065

		var ant_l := MeshInstance3D.new()
		ant_l.mesh = _mesh_antenna[_detailed] as ArrayMesh
		ant_l.material_override = _mat_soft_body
		ant_l.position = Vector3(ant_x, ant_y, ant_z)
		root.add_child(ant_l)
		s.antenna_l = ant_l

		var ant_r := MeshInstance3D.new()
		ant_r.mesh = _mesh_antenna[_detailed] as ArrayMesh
		ant_r.material_override = _mat_soft_body
		ant_r.position = Vector3(-ant_x, ant_y, ant_z)
		root.add_child(ant_r)
		s.antenna_r = ant_r

		_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)
		_snails.append(s)


func _spawn_plecos() -> void:
	# 2 × Bristlenose Pleco (胡子异形 / 清道夫, ~0.18m long)
	var specs: Array[Dictionary] = [
		{"x": -0.52, "z": 0.26, "yaw": 0.45, "scale": 0.96, "rest": 3.5},
		{"x": -0.96, "z": -0.18, "yaw": -1.15, "scale": 1.05, "rest": 6.5},
	]
	for i: int in range(specs.size()):
		var spec: Dictionary = specs[i]
		var p := PlecoAgent.new()
		p.scale_factor = float(spec["scale"])
		p.yaw = float(spec["yaw"])
		p.state = "rest"
		p.state_timer = float(spec["rest"])
		p.swim_phase = _rng.randf_range(0.0, TAU)
		p.flare_phase = _rng.randf_range(0.0, TAU)

		var px: float = float(spec["x"])
		var pz: float = float(spec["z"])
		var py: float = _get_sand_height(_world, px, pz)
		p.pos = Vector3(px, py, pz)
		p.target_pos = p.pos
		p.smooth_up = _get_sand_normal(_world, px, pz)

		var root := Node3D.new()
		root.name = "pleco_%d" % i
		add_child(root)
		p.root = root

		var body_mi := MeshInstance3D.new()
		body_mi.mesh = _mesh_pleco_body[_detailed] as ArrayMesh
		body_mi.material_override = _mat_pleco_armor
		root.add_child(body_mi)
		p.body_mi = body_mi

		var dorsal := MeshInstance3D.new()
		dorsal.mesh = _mesh_pleco_dorsal[_detailed] as ArrayMesh
		dorsal.material_override = _mat_pleco_fin
		dorsal.position = Vector3(0.0, 0.028, 0.020)
		root.add_child(dorsal)
		p.dorsal_fin = dorsal

		var pec_l := MeshInstance3D.new()
		pec_l.mesh = _mesh_pleco_pec_l[_detailed] as ArrayMesh
		pec_l.material_override = _mat_pleco_fin
		pec_l.position = Vector3(0.024, 0.008, 0.024)
		root.add_child(pec_l)
		p.pec_l = pec_l

		var pec_r := MeshInstance3D.new()
		pec_r.mesh = _mesh_pleco_pec_r[_detailed] as ArrayMesh
		pec_r.material_override = _mat_pleco_fin
		pec_r.position = Vector3(-0.024, 0.008, 0.024)
		root.add_child(pec_r)
		p.pec_r = pec_r

		var caudal := MeshInstance3D.new()
		caudal.mesh = _mesh_pleco_caudal[_detailed] as ArrayMesh
		caudal.material_override = _mat_pleco_fin
		caudal.position = Vector3(0.0, 0.013, -0.068)
		root.add_child(caudal)
		p.caudal_fin = caudal

		_apply_surface_transform(p.root, p.pos, p.yaw, p.smooth_up, p.scale_factor)
		_plecos.append(p)


# =============================================================================
# Dual-Tank World Queries (Rectangular Tank + Tidal Tank)
# =============================================================================

func _is_tidal_active(world: Node3D) -> bool:
	if world == null:
		return false
	var tt: Variant = world.get("tidal_tank")
	if tt != null and tt is Node3D:
		return bool(tt.get("active"))
	return false


func _get_water_level(world: Node3D) -> float:
	if world == null:
		return DEFAULT_WATER_LEVEL
	var tt: Variant = world.get("tidal_tank")
	if tt != null and tt is Node3D and bool(tt.get("active")):
		return float(tt.get("water_y"))
	return DEFAULT_WATER_LEVEL


func _get_half_x(world: Node3D) -> float:
	if world == null:
		return DEFAULT_HALF_X
	var hx: Variant = world.get("tank_half_x")
	if hx != null:
		return float(hx)
	return DEFAULT_HALF_X


func _get_half_z(world: Node3D) -> float:
	if world == null:
		return DEFAULT_HALF_Z
	var hz: Variant = world.get("tank_half_z")
	if hz != null:
		return float(hz)
	return DEFAULT_HALF_Z


func _get_sand_height(world: Node3D, x: float, z: float) -> float:
	if world != null:
		var tt: Variant = world.get("tidal_tank")
		if tt != null and tt is Node3D and bool(tt.get("active")):
			return float(tt.call("sand_height_at", x, z))
		var des: Variant = world.get("designer")
		if des != null and des is Node3D and des.has_method("get_sand_height_at"):
			return float(des.call("get_sand_height_at", x, z))
	# Fallback gentle dune floor
	return 0.12 + 0.012 * sin(x * 2.1 + z * 1.7)


func _get_sand_normal(world: Node3D, x: float, z: float) -> Vector3:
	var eps: float = 0.04
	var x_min: float = x - eps
	var x_max: float = x + eps
	# Avoid sampling across the vertical tidal drop-off cliff
	if _is_tidal_active(world):
		if x < TIDAL_DROP_X and x_max >= TIDAL_DROP_X:
			x_max = TIDAL_DROP_X - 0.01
		elif x >= TIDAL_DROP_X and x_min < TIDAL_DROP_X:
			x_min = TIDAL_DROP_X + 0.01
	var dx: float = maxf(x_max - x_min, 0.01)
	var hx0: float = _get_sand_height(world, x_min, z)
	var hx1: float = _get_sand_height(world, x_max, z)
	var hz0: float = _get_sand_height(world, x, z - eps)
	var hz1: float = _get_sand_height(world, x, z + eps)
	var n := Vector3(-(hx1 - hx0) / dx, 1.0, -(hz1 - hz0) / (2.0 * eps)).normalized()
	return n


func _compute_obstacle_repulsion(pos: Vector3, clearance: float) -> Vector2:
	if _world == null or _is_tidal_active(_world):
		return Vector2.ZERO
	var obs_v: Variant = _world.get("obstacles")
	if obs_v == null or not (obs_v is Array):
		return Vector2.ZERO
	var obs_arr: Array = obs_v as Array
	var push := Vector2.ZERO
	for item: Variant in obs_arr:
		if not (item is Dictionary):
			continue
		var d: Dictionary = item as Dictionary
		var opos: Vector3 = d["pos"] as Vector3
		var rad: float = float(d["r"]) * 0.72 + clearance
		var delta := Vector2(pos.x - opos.x, pos.z - opos.z)
		var dist: float = delta.length()
		if dist < rad and dist > 0.001:
			push += (delta / dist) * ((rad - dist) / rad)
	return push


# =============================================================================
# Critter AI & Animation Step
# =============================================================================

func _step_snail(s: SnailAgent, dt: float, is_tidal: bool, water_y: float, half_x: float, half_z: float) -> void:
	s.anim_phase += dt * (2.6 if s.kind == "mystery_snail" else 2.1)

	# Keep snails clear of tank glass and the tidal drop-off cliff
	var margin_x: float = half_x - 0.11
	var margin_z: float = half_z - 0.11

	var sand_y: float = _get_sand_height(_world, s.pos.x, s.pos.z)
	var water_depth: float = water_y - sand_y
	var exposed: bool = is_tidal and water_depth < 0.035

	# If tidal ebb exposes a shallow snail, gently tuck antennae & retreat slightly downslope
	var desired_tuck: float = 1.0 if exposed else 0.0
	s.tuck_amount = lerpf(s.tuck_amount, desired_tuck, clampf(dt * 2.5, 0.0, 1.0))

	if exposed:
		# Slowly creep downslope toward water (-X on shallow shelf) or rest tucked in
		s.target_yaw = -PI * 0.5
		s.speed = s.base_speed * 0.35
	else:
		if s.is_paused:
			s.pause_timer -= dt
			s.speed = lerpf(s.speed, 0.0, clampf(dt * 3.0, 0.0, 1.0))
			if s.pause_timer <= 0.0:
				s.is_paused = false
				s.move_timer = _rng.randf_range(5.0, 12.0)
				s.target_yaw += _rng.randf_range(-1.1, 1.1)
		else:
			s.move_timer -= dt
			s.speed = lerpf(s.speed, s.base_speed, clampf(dt * 2.0, 0.0, 1.0))
			# Gentle organic meandering
			s.target_yaw += sin(s.anim_phase * 0.19) * dt * 0.18
			if s.move_timer <= 0.0:
				s.is_paused = true
				s.pause_timer = _rng.randf_range(2.0, 5.5)

	# Boundary & obstacle steering
	var steer := Vector2(sin(s.target_yaw), cos(s.target_yaw))
	if s.pos.x > margin_x - 0.12:
		steer.x -= 1.8
	elif s.pos.x < -margin_x + 0.12:
		steer.x += 1.8
	if s.pos.z > margin_z - 0.12:
		steer.y -= 1.8
	elif s.pos.z < -margin_z + 0.12:
		steer.y += 1.8

	if is_tidal:
		# Prevent walking off the vertical drop-off cliff at TIDAL_DROP_X
		if s.pos.x < TIDAL_DROP_X and s.pos.x > TIDAL_DROP_X - 0.22:
			steer.x -= 2.4
		elif s.pos.x >= TIDAL_DROP_X and s.pos.x < TIDAL_DROP_X + 0.22:
			steer.x += 2.4

	steer += _compute_obstacle_repulsion(s.pos, 0.08) * 2.2
	if steer.length_squared() > 0.0001:
		s.target_yaw = atan2(steer.x, steer.y)

	s.yaw = lerp_angle(s.yaw, s.target_yaw, clampf(dt * 1.4, 0.0, 1.0))

	var fwd := Vector2(sin(s.yaw), cos(s.yaw))
	s.pos.x += fwd.x * s.speed * dt
	s.pos.z += fwd.y * s.speed * dt
	s.pos.x = clampf(s.pos.x, -margin_x, margin_x)
	s.pos.z = clampf(s.pos.z, -margin_z, margin_z)

	if is_tidal:
		# Hard guard against stepping onto the cliff seam
		if s.prefer_shallow and s.pos.x < TIDAL_DROP_X + 0.14:
			s.pos.x = TIDAL_DROP_X + 0.14
		elif not s.prefer_shallow and s.pos.x > TIDAL_DROP_X - 0.14:
			s.pos.x = TIDAL_DROP_X - 0.14

	var new_sand_y: float = _get_sand_height(_world, s.pos.x, s.pos.z)
	s.pos.y = lerpf(s.pos.y, new_sand_y, clampf(dt * 8.0, 0.0, 1.0))
	var target_up: Vector3 = _get_sand_normal(_world, s.pos.x, s.pos.z)
	s.smooth_up = s.smooth_up.lerp(target_up, clampf(dt * 5.0, 0.0, 1.0)).normalized()

	_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)

	# Waving antennae & subtle shell gliding rock
	var ext: float = 1.0 - s.tuck_amount * 0.78
	var wave_l: float = sin(s.anim_phase * 1.35) * 0.28 * ext
	var wave_r: float = cos(s.anim_phase * 1.22 + 0.7) * 0.28 * ext
	var nod: float = sin(s.anim_phase * 0.9) * 0.14 * ext
	s.antenna_l.scale = Vector3(ext, ext, ext)
	s.antenna_r.scale = Vector3(ext, ext, ext)
	s.antenna_l.rotation = Vector3(-0.18 + nod, 0.42 + wave_l, 0.18)
	s.antenna_r.rotation = Vector3(-0.18 - nod, -0.42 + wave_r, -0.18)

	var glide_rock: float = sin(s.anim_phase * 0.85) * 0.025 * (s.speed / maxf(s.base_speed, 0.001))
	if s.kind == "nerite_snail":
		s.shell_mi.rotation = Vector3(glide_rock, 0.0, glide_rock * 0.6)
	else:
		s.shell_mi.rotation = Vector3(glide_rock, 0.0, glide_rock * 0.6)


func _step_pleco(p: PlecoAgent, dt: float, is_tidal: bool, water_y: float, half_x: float, half_z: float) -> void:
	p.flare_phase += dt * 0.9
	var margin_x: float = half_x - 0.18
	var margin_z: float = half_z - 0.16

	var sand_y: float = _get_sand_height(_world, p.pos.x, p.pos.z)
	var shallow_ebbing: bool = false
	if is_tidal:
		var depth_here: float = water_y - sand_y
		if p.pos.x > TIDAL_DROP_X - 0.16 and depth_here < 0.24:
			shallow_ebbing = true

	# Force immediate retreat to deep left chamber when tidal tank ebbs!
	if shallow_ebbing and p.state != "retreat":
		p.state = "retreat"
		p.target_pos = Vector3(
			_rng.randf_range(-margin_x + 0.14, TIDAL_DROP_X - 0.34),
			0.0,
			_rng.randf_range(-margin_z + 0.14, margin_z - 0.14)
		)
		p.dart_speed = 0.34

	if p.state == "rest":
		p.state_timer -= dt
		p.current_speed = lerpf(p.current_speed, 0.0, clampf(dt * 5.0, 0.0, 1.0))
		p.hover_y = lerpf(p.hover_y, 0.0, clampf(dt * 4.5, 0.0, 1.0))
		p.swim_phase += dt * 1.6

		if p.state_timer <= 0.0:
			p.state = "dart"
			p.dart_speed = _rng.randf_range(0.22, 0.34)
			p.state_timer = _rng.randf_range(0.75, 1.65)
			p.target_pos = _pick_pleco_target(p.pos, is_tidal, water_y, margin_x, margin_z)
	else:
		# "dart" or "retreat"
		var to_target := Vector2(p.target_pos.x - p.pos.x, p.target_pos.z - p.pos.z)
		var dist: float = to_target.length()
		var desired_speed: float = p.dart_speed if p.state == "retreat" else p.dart_speed * clampf(dist * 2.5, 0.35, 1.0)
		p.current_speed = lerpf(p.current_speed, desired_speed, clampf(dt * 6.5, 0.0, 1.0))
		p.swim_phase += dt * (14.0 + p.current_speed * 26.0)

		var steer := to_target.normalized() if dist > 0.01 else Vector2(sin(p.yaw), cos(p.yaw))
		steer += _compute_obstacle_repulsion(p.pos, 0.14) * 1.8
		if steer.length_squared() > 0.0001:
			var desired_yaw: float = atan2(steer.x, steer.y)
			p.yaw = lerp_angle(p.yaw, desired_yaw, clampf(dt * 6.5, 0.0, 1.0))

		var fwd := Vector2(sin(p.yaw), cos(p.yaw))
		p.pos.x += fwd.x * p.current_speed * dt
		p.pos.z += fwd.y * p.current_speed * dt
		p.pos.x = clampf(p.pos.x, -margin_x, margin_x)
		p.pos.z = clampf(p.pos.z, -margin_z, margin_z)

		# Lift slightly off the sand during a dart (and lift over the tidal drop-off shelf if crossing)
		var target_hover: float = 0.022 if p.state == "dart" else 0.055
		p.hover_y = lerpf(p.hover_y, target_hover, clampf(dt * 5.0, 0.0, 1.0))

		if p.state == "retreat":
			if p.pos.x < TIDAL_DROP_X - 0.28 and dist < 0.22:
				p.state = "rest"
				p.state_timer = _rng.randf_range(5.5, 10.5)
		else:
			p.state_timer -= dt
			if dist < 0.09 or p.state_timer <= 0.0:
				p.state = "rest"
				p.state_timer = _rng.randf_range(4.5, 11.0)

	# Ground height + smooth drop-off crossing in tidal mode
	var ground_y: float = _get_sand_height(_world, p.pos.x, p.pos.z)
	var target_y: float = ground_y + p.hover_y
	if is_tidal:
		# Stay safely submerged beneath the water surface
		target_y = minf(target_y, water_y - 0.06)
		# Prevent clipping into the vertical cliff wall from the deep side
		if p.pos.y < TIDAL_SHELF_Y + 0.04 and p.pos.x > TIDAL_DROP_X - 0.14:
			if p.state == "retreat":
				# Crossing from shallow to deep: glide down smoothly
				pass
			else:
				p.pos.x = minf(p.pos.x, TIDAL_DROP_X - 0.14)
				ground_y = _get_sand_height(_world, p.pos.x, p.pos.z)
				target_y = ground_y + p.hover_y

	var y_lerp_rate: float = 4.2 if p.state == "retreat" else 7.5
	p.pos.y = lerpf(p.pos.y, target_y, clampf(dt * y_lerp_rate, 0.0, 1.0))

	var target_up: Vector3 = _get_sand_normal(_world, p.pos.x, p.pos.z)
	if p.state != "rest":
		target_up = target_up.lerp(Vector3.UP, 0.45).normalized()
	p.smooth_up = p.smooth_up.lerp(target_up, clampf(dt * 5.0, 0.0, 1.0)).normalized()

	# Subtle breathing/rasping micro-bob during rest
	var rest_bob: float = sin(p.flare_phase * 2.4) * 0.0014 if p.state == "rest" else 0.0
	_apply_surface_transform(p.root, p.pos + Vector3(0.0, rest_bob, 0.0), p.yaw, p.smooth_up, p.scale_factor)

	# Animate fins: brisk tail wag & pectoral rowing when darting, proud sail flare when resting
	var dart_blend: float = clampf(p.current_speed / 0.24, 0.0, 1.0)
	var tail_amp: float = lerpf(0.06, 0.44, dart_blend)
	p.caudal_fin.rotation.y = sin(p.swim_phase) * tail_amp

	# Sail-like dorsal fin: flares upright proudly at rest, sweeps sleekly back during fast darts
	var sail_breathe: float = sin(p.flare_phase * 0.8) * 0.08
	var target_dorsal_pitch: float = lerpf(-0.04 + sail_breathe, -0.36, dart_blend)
	p.dorsal_fin.rotation.x = lerpf(p.dorsal_fin.rotation.x, target_dorsal_pitch, clampf(dt * 5.0, 0.0, 1.0))

	# Broad pectoral fins: splayed flat on sand at rest, rowing during darts
	var pec_row: float = sin(p.swim_phase * 0.85) * 0.24 * dart_blend
	var pec_lift: float = lerpf(-0.04, 0.14, dart_blend)
	p.pec_l.rotation = Vector3(0.0, -pec_row, pec_lift)
	p.pec_r.rotation = Vector3(0.0, pec_row, -pec_lift)


func _pick_pleco_target(origin: Vector3, is_tidal: bool, water_y: float, margin_x: float, margin_z: float) -> Vector3:
	for _attempt: int in range(8):
		var angle: float = _rng.randf_range(0.0, TAU)
		var dist: float = _rng.randf_range(0.22, 0.56)
		var tx: float = clampf(origin.x + sin(angle) * dist, -margin_x + 0.08, margin_x - 0.08)
		var tz: float = clampf(origin.z + cos(angle) * dist, -margin_z + 0.08, margin_z - 0.08)

		if is_tidal:
			# In tidal tank, plecos strongly favor the deep left chamber; only venture onto shallow shelf at high tide
			var shallow_depth: float = water_y - _get_sand_height(_world, maxf(tx, TIDAL_DROP_X + 0.20), tz)
			if shallow_depth < 0.30 or _rng.randf() < 0.78:
				tx = clampf(tx, -margin_x + 0.10, TIDAL_DROP_X - 0.24)
			elif tx > TIDAL_DROP_X - 0.22 and tx < TIDAL_DROP_X + 0.22:
				tx = TIDAL_DROP_X - 0.26

		var cand := Vector3(tx, _get_sand_height(_world, tx, tz), tz)
		if _compute_obstacle_repulsion(cand, 0.12).length_squared() < 0.04:
			return cand

	var fallback_x: float = _rng.randf_range(-margin_x + 0.15, TIDAL_DROP_X - 0.28) if is_tidal else _rng.randf_range(-0.7, 0.7)
	return Vector3(fallback_x, 0.0, _rng.randf_range(-margin_z + 0.15, margin_z - 0.15))


func _apply_surface_transform(node: Node3D, pos: Vector3, yaw: float, up: Vector3, s: float) -> void:
	var fwd_flat := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := up.cross(fwd_flat)
	if right.length_squared() < 0.0001:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	var fwd := right.cross(up).normalized()
	var b := Basis(right, up, fwd).scaled(Vector3(s, s, s))
	node.transform = Transform3D(b, pos)


# =============================================================================
# Procedural Mesh Builders: Snails (Logarithmic Spiral Shell + Foot + Antennae)
# =============================================================================

func _build_snail_shell_mesh(is_nerite: bool, det: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 沿 YZ 平面自然卷曲：末端落在 ~285° (sin ≈ -0.96)，使壳口朝下紧扣腹足、顶部为圆润饱满穹顶
	var turns: float = 2.78 if is_nerite else 2.82
	var b_growth: float = 0.215 if is_nerite else 0.210
	var a_rad: float = 0.00038 if is_nerite else 0.00034
	var c_tube: float = 0.00066 if is_nerite else 0.00060
	var d_spire: float = 0.00028 if is_nerite else 0.00060

	var steps_t: int = (44 if is_nerite else 56) if det else 20
	var steps_p: int = 16 if det else 8
	var t_max: float = turns * TAU
	var spire_max: float = d_spire * exp(b_growth * t_max)
	# 微倾 14° 让螺壳自然贴合背部曲线
	var tilt_basis := Basis.from_euler(Vector3(-0.18, 0.16, 0.20) if is_nerite else Vector3(-0.22, 0.20, 0.28))

	var grid_v: Array[Vector3] = []
	var grid_c: Array[Color] = []
	grid_v.resize((steps_t + 1) * (steps_p + 1))
	grid_c.resize((steps_t + 1) * (steps_p + 1))

	var min_y: float = INF
	var sum_x: float = 0.0
	var sum_z: float = 0.0

	for i: int in range(steps_t + 1):
		var u: float = float(i) / float(steps_t)
		var theta: float = u * t_max
		var eb: float = exp(b_growth * theta)
		var r_s: float = a_rad * eb
		var r_t: float = c_tube * eb
		# 螺尖在侧后方(-X)，越接近壳口越居中
		var x_s: float = -(spire_max - d_spire * eb)

		var cos_t: float = cos(theta)
		var sin_t: float = sin(theta)
		# 在 YZ 平面盘旋：sin_t = +1 为顶部圆弧，末端落在底前侧紧贴腹足
		var center := Vector3(x_s, r_s * sin_t, r_s * cos_t)
		var radial := Vector3(0.0, sin_t, cos_t)
		var side_axis := Vector3.RIGHT

		for j: int in range(steps_p + 1):
			var v: float = float(j) / float(steps_p)
			var phi: float = v * TAU
			var cp: float = cos(phi)
			var sp: float = sin(phi)

			var rx: float = r_t * (1.05 if is_nerite else 0.98)
			var ry: float = r_t * (0.94 if is_nerite else 1.04)
			var pt: Vector3 = tilt_basis * (center + radial * (rx * cp) + side_axis * (ry * sp))

			min_y = minf(min_y, pt.y)
			sum_x += pt.x
			sum_z += pt.z

			var col: Color
			if is_nerite:
				# 斑马螺: bold striped black-gold zebra bands across the spiral
				var stripe_wave: float = sin(theta * 5.2 + sin(phi) * 1.15)
				var band: float = smoothstep(-0.18, 0.22, stripe_wave)
				var dark_stripe := Color(0.10, 0.075, 0.055)
				var gold_stripe := Color(0.86, 0.64, 0.20)
				col = dark_stripe.lerp(gold_stripe, band)
				var suture_ao: float = lerpf(0.76, 1.06, 0.5 + 0.5 * sp)
				col = Color(col.r * suture_ao, col.g * suture_ao, col.b * suture_ao)
			else:
				# 黄金苹果螺: luminous warm-amber / golden-honey gradient with subtle growth rings
				var apex_col := Color(0.66, 0.36, 0.08)
				var body_col := Color(0.96, 0.75, 0.22)
				col = apex_col.lerp(body_col, pow(u, 0.65))
				var growth_ring: float = 0.94 + 0.06 * sin(theta * 14.0)
				var suture_ao: float = lerpf(0.78, 1.05, 0.5 + 0.5 * cp)
				col = Color(col.r * growth_ring * suture_ao, col.g * growth_ring * suture_ao, col.b * growth_ring * suture_ao)

			var idx: int = i * (steps_p + 1) + j
			grid_v[idx] = pt
			grid_c[idx] = col

	# 将壳底精确对齐到 y=0、XZ 对齐中心，稳稳扣在腹足背上
	var count_f: float = float(grid_v.size())
	var offset := Vector3(sum_x / count_f, min_y, sum_z / count_f)
	for k: int in range(grid_v.size()):
		grid_v[k] -= offset

	for i: int in range(steps_t):
		for j: int in range(steps_p):
			var i00: int = i * (steps_p + 1) + j
			var i10: int = (i + 1) * (steps_p + 1) + j
			var i11: int = (i + 1) * (steps_p + 1) + (j + 1)
			var i01: int = i * (steps_p + 1) + (j + 1)
			_st_quad(st, grid_v[i00], grid_v[i10], grid_v[i11], grid_v[i01], grid_c[i00], grid_c[i10], grid_c[i11], grid_c[i01])

	# 封闭壳口厣片（防止从任何角度看到空心管壁）
	var cap_center := Vector3.ZERO
	var last_row: int = steps_t * (steps_p + 1)
	for j: int in range(steps_p):
		cap_center += grid_v[last_row + j]
	cap_center /= float(steps_p)
	var cap_col := Color(0.32, 0.24, 0.14) if is_nerite else Color(0.62, 0.44, 0.18)
	for j: int in range(steps_p):
		var a: Vector3 = grid_v[last_row + j]
		var b: Vector3 = grid_v[last_row + j + 1]
		st.set_color(cap_col); st.add_vertex(cap_center)
		st.set_color(cap_col); st.add_vertex(a)
		st.set_color(cap_col); st.add_vertex(b)

	st.generate_normals()
	return st.commit()


func _build_snail_body_mesh(is_nerite: bool, det: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var length: float = 0.056 if is_nerite else 0.068
	var width: float = 0.020 if is_nerite else 0.024
	var height: float = 0.011 if is_nerite else 0.014

	var base_col := Color(0.46, 0.42, 0.34) if is_nerite else Color(0.92, 0.82, 0.54)
	var foot_col := Color(0.64, 0.59, 0.48) if is_nerite else Color(0.97, 0.90, 0.68)

	var segs_u: int = 12 if det else 6
	var segs_v: int = 14 if det else 7

	# Soft muscular gliding foot + rounded head lobe
	for i: int in range(segs_u):
		var u0: float = float(i) / float(segs_u)
		var u1: float = float(i + 1) / float(segs_u)
		var z0: float = lerpf(-length * 0.52, length * 0.54, u0)
		var z1: float = lerpf(-length * 0.52, length * 0.54, u1)
		var w0: float = width * sin(clampf(u0, 0.0, 1.0) * PI) * (1.12 if u0 > 0.55 else 0.94)
		var w1: float = width * sin(clampf(u1, 0.0, 1.0) * PI) * (1.12 if u1 > 0.55 else 0.94)
		var h0: float = height * sin(clampf(u0, 0.0, 1.0) * PI)
		var h1: float = height * sin(clampf(u1, 0.0, 1.0) * PI)

		for j: int in range(segs_v):
			var a0: float = float(j) / float(segs_v) * TAU
			var a1: float = float(j + 1) / float(segs_v) * TAU

			var p00 := Vector3(cos(a0) * w0, maxf(0.0005, (0.5 + 0.5 * sin(a0)) * h0), z0)
			var p10 := Vector3(cos(a0) * w1, maxf(0.0005, (0.5 + 0.5 * sin(a0)) * h1), z1)
			var p11 := Vector3(cos(a1) * w1, maxf(0.0005, (0.5 + 0.5 * sin(a1)) * h1), z1)
			var p01 := Vector3(cos(a1) * w0, maxf(0.0005, (0.5 + 0.5 * sin(a1)) * h0), z0)

			var c0: Color = foot_col.lerp(base_col, clampf(0.5 + 0.5 * sin(a0), 0.0, 1.0))
			var c1: Color = foot_col.lerp(base_col, clampf(0.5 + 0.5 * sin(a1), 0.0, 1.0))
			_st_quad(st, p00, p10, p11, p01, c0, c0, c1, c1)

	st.generate_normals()
	return st.commit()


func _build_snail_antenna_mesh(det: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs_l: int = 5 if det else 2
	var segs_r: int = 6 if det else 4
	var length: float = 0.017
	var base_r: float = 0.0016
	var tip_r: float = 0.00035
	var col_base := Color(0.84, 0.72, 0.46)
	var col_tip := Color(0.42, 0.34, 0.22)

	for i: int in range(segs_l):
		var u0: float = float(i) / float(segs_l)
		var u1: float = float(i + 1) / float(segs_l)
		var r0: float = lerpf(base_r, tip_r, u0)
		var r1: float = lerpf(base_r, tip_r, u1)
		var z0: float = u0 * length
		var z1: float = u1 * length
		var y0: float = sin(u0 * PI * 0.7) * 0.0025
		var y1: float = sin(u1 * PI * 0.7) * 0.0025
		var c0: Color = col_base.lerp(col_tip, u0)
		var c1: Color = col_base.lerp(col_tip, u1)

		for j: int in range(segs_r):
			var a0: float = float(j) / float(segs_r) * TAU
			var a1: float = float(j + 1) / float(segs_r) * TAU
			var p00 := Vector3(cos(a0) * r0, y0 + sin(a0) * r0, z0)
			var p10 := Vector3(cos(a0) * r1, y1 + sin(a0) * r1, z1)
			var p11 := Vector3(cos(a1) * r1, y1 + sin(a1) * r1, z1)
			var p01 := Vector3(cos(a1) * r0, y0 + sin(a1) * r0, z0)
			_st_quad(st, p00, p10, p11, p01, c0, c1, c1, c0)

	st.generate_normals()
	return st.commit()


# =============================================================================
# Procedural Mesh Builders: Bristlenose Pleco (胡子异形 / 清道夫 ~0.18m)
# =============================================================================

func _pleco_spot_color(pt: Vector3, is_belly: bool) -> Color:
	if is_belly:
		return Color(0.42, 0.37, 0.27)
	var base_dark := Color(0.15, 0.13, 0.10)
	var olive_plate := Color(0.26, 0.24, 0.16)
	var warm_spot := Color(0.62, 0.50, 0.28)

	# Armored plate bands along Z + spotted dorsal pattern
	var band: float = 0.5 + 0.5 * sin(pt.z * 95.0)
	var col: Color = base_dark.lerp(olive_plate, band * 0.65)

	var s1: float = sin(pt.x * 165.0 + sin(pt.z * 78.0) * 1.4)
	var s2: float = cos(pt.z * 145.0 - pt.y * 110.0 + cos(pt.x * 92.0))
	var spot_mask: float = smoothstep(0.46, 0.78, s1 * s2)
	return col.lerp(warm_spot, spot_mask * 0.85)


func _build_pleco_body_mesh(det: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Local +Z forward toward snout (+0.084), -Z toward caudal peduncle (-0.072) -> body ~0.156m (+0.044 tail = ~0.18m+)
	var segs_z: int = 24 if det else 10
	var segs_a: int = 18 if det else 8

	for i: int in range(segs_z):
		var u0: float = float(i) / float(segs_z)
		var u1: float = float(i + 1) / float(segs_z)
		for j: int in range(segs_a):
			var v0: float = float(j) / float(segs_a)
			var v1: float = float(j + 1) / float(segs_a)

			var p00: Vector3 = _pleco_body_point(u0, v0)
			var p10: Vector3 = _pleco_body_point(u1, v0)
			var p11: Vector3 = _pleco_body_point(u1, v1)
			var p01: Vector3 = _pleco_body_point(u0, v1)

			var c00: Color = _pleco_spot_color(p00, sin(v0 * TAU) < -0.35)
			var c10: Color = _pleco_spot_color(p10, sin(v0 * TAU) < -0.35)
			var c11: Color = _pleco_spot_color(p11, sin(v1 * TAU) < -0.35)
			var c01: Color = _pleco_spot_color(p01, sin(v1 * TAU) < -0.35)
			_st_quad(st, p00, p10, p11, p01, c00, c10, c11, c01)

	# Ventral sucker mouth disc under the snout (z ≈ +0.060, y ≈ 0.002)
	var mouth_segs: int = 12 if det else 6
	var mouth_center := Vector3(0.0, 0.0018, 0.058)
	var lip_col := Color(0.56, 0.48, 0.36)
	var oral_col := Color(0.24, 0.18, 0.14)
	for j: int in range(mouth_segs):
		var a0: float = float(j) / float(mouth_segs) * TAU
		var a1: float = float(j + 1) / float(mouth_segs) * TAU
		var o0 := mouth_center + Vector3(cos(a0) * 0.014, 0.0, sin(a0) * 0.011)
		var o1 := mouth_center + Vector3(cos(a1) * 0.014, 0.0, sin(a1) * 0.011)
		var in0 := mouth_center + Vector3(cos(a0) * 0.005, 0.0012, sin(a0) * 0.004)
		var in1 := mouth_center + Vector3(cos(a1) * 0.005, 0.0012, sin(a1) * 0.004)
		_st_quad(st, o0, o1, in1, in0, lip_col, lip_col, oral_col, oral_col)

	# Signature Bristlenose whiskers / snout bristles ("胡子")
	var bristle_count: int = 7 if det else 4
	var bristle_col := Color(0.32, 0.27, 0.19)
	for b: int in range(bristle_count):
		var t: float = lerpf(-0.92, 0.92, float(b) / float(maxf(bristle_count - 1, 1)))
		var ang: float = t * 0.82
		var base := Vector3(sin(ang) * 0.019, 0.007 + (1.0 - absf(t)) * 0.003, 0.068 + cos(ang) * 0.015)
		var tip := base + Vector3(sin(ang) * 0.009, 0.0055, cos(ang) * 0.009)
		_st_spike(st, base, tip, 0.0016, bristle_col)

	# Dorsal-lateral golden-rimmed dark eyes
	for sx: float in [-1.0, 1.0]:
		var eye_pos := Vector3(sx * 0.017, 0.022, 0.048)
		_st_octa_sphere(st, eye_pos, Vector3(0.0042, 0.0036, 0.0044), Color(0.76, 0.58, 0.20))
		_st_octa_sphere(st, eye_pos + Vector3(sx * 0.0014, 0.0010, 0.0014), Vector3(0.0024, 0.0022, 0.0024), Color(0.05, 0.05, 0.05))

	# Small horizontal pelvic/ventral stabilizer fins
	for sx: float in [-1.0, 1.0]:
		var root_f := Vector3(sx * 0.015, 0.006, -0.012)
		var lead_f := Vector3(sx * 0.036, 0.005, -0.018)
		var trail_f := Vector3(sx * 0.028, 0.005, -0.036)
		var back_f := Vector3(sx * 0.011, 0.006, -0.030)
		var fc := Color(0.24, 0.21, 0.14)
		var ft := Color(0.48, 0.39, 0.24)
		_st_quad(st, root_f, lead_f, trail_f, back_f, fc, ft, ft, fc)

	st.generate_normals()
	return st.commit()


func _pleco_body_point(u: float, v: float) -> Vector3:
	# u = 0 at caudal peduncle (-0.072), u = 1 at snout tip (+0.084)
	var z: float = lerpf(-0.072, 0.084, u)
	var phi: float = v * TAU
	var cp: float = cos(phi)
	var sp: float = sin(phi)

	# Broad spade-shaped armored head tapering smoothly to muscular peduncle
	var w: float
	if u < 0.65:
		var t: float = u / 0.65
		w = lerpf(0.0065, 0.032, pow(t, 0.72))
	else:
		var t: float = (u - 0.65) / 0.35
		w = 0.032 * sqrt(maxf(0.002, 1.0 - t * t * 0.96))

	var h_top: float
	if u < 0.58:
		var t: float = u / 0.58
		h_top = lerpf(0.0095, 0.030, pow(t, 0.68))
	else:
		var t: float = (u - 0.58) / 0.42
		h_top = 0.030 * cos(t * PI * 0.47)

	# Subtle armored scute ridge along dorsolateral flank
	var armor_ridge: float = 1.0 + 0.055 * cos(phi * 4.0) * (1.0 - absf(u - 0.5) * 1.4)
	var x: float = cp * w * armor_ridge

	# Flat benthic belly (y >= 0.002) and arched dorsal armor
	var y: float
	if sp >= 0.0:
		y = 0.007 + sp * h_top * armor_ridge
	else:
		y = 0.007 + sp * 0.0052
	return Vector3(x, maxf(0.0018, y), z)


func _build_pleco_dorsal_fin_mesh(det: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Tall sweeping sail-like dorsal fin pivoted at leading base (0, 0, 0)
	var segs_u: int = 10 if det else 5
	var segs_v: int = 5 if det else 2
	var base_len: float = 0.062

	for i: int in range(segs_u):
		var u0: float = float(i) / float(segs_u)
		var u1: float = float(i + 1) / float(segs_u)
		for j: int in range(segs_v):
			var v0: float = float(j) / float(segs_v)
			var v1: float = float(j + 1) / float(segs_v)

			var p00: Vector3 = _dorsal_point(u0, v0, base_len)
			var p10: Vector3 = _dorsal_point(u1, v0, base_len)
			var p11: Vector3 = _dorsal_point(u1, v1, base_len)
			var p01: Vector3 = _dorsal_point(u0, v1, base_len)

			var c00: Color = _pleco_fin_color(u0, v0)
			var c10: Color = _pleco_fin_color(u1, v0)
			var c11: Color = _pleco_fin_color(u1, v1)
			var c01: Color = _pleco_fin_color(u0, v1)
			_st_quad(st, p00, p10, p11, p01, c00, c10, c11, c01)

	st.generate_normals()
	return st.commit()


func _dorsal_point(u: float, v: float, base_len: float) -> Vector3:
	# u = 0 leading spine, u = 1 trailing edge; v = 0 base, v = 1 sail crest
	var z_base: float = -u * base_len
	var sweep: float = -0.028 * v * (0.45 + 0.55 * u)
	var crest_h: float = (0.050 * sin(u * PI * 0.78 + 0.35) + 0.012 * (1.0 - u))
	# Slight scalloped ray undulation along crest
	var ray_wave: float = 1.0 + 0.04 * sin(u * 26.0) * v
	var y: float = v * crest_h * ray_wave
	var x: float = sin(u * PI) * v * 0.0022
	return Vector3(x, y, z_base + sweep)


func _build_pleco_pectoral_fin_mesh(side_x: float, det: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Broad horizontal paddle/wing pectoral fin
	var segs_u: int = 8 if det else 4
	var segs_v: int = 4 if det else 2

	for i: int in range(segs_u):
		var u0: float = float(i) / float(segs_u)
		var u1: float = float(i + 1) / float(segs_u)
		for j: int in range(segs_v):
			var v0: float = float(j) / float(segs_v)
			var v1: float = float(j + 1) / float(segs_v)

			var p00: Vector3 = _pectoral_point(u0, v0, side_x)
			var p10: Vector3 = _pectoral_point(u1, v0, side_x)
			var p11: Vector3 = _pectoral_point(u1, v1, side_x)
			var p01: Vector3 = _pectoral_point(u0, v1, side_x)

			var c00: Color = _pleco_fin_color(u0, v0)
			var c10: Color = _pleco_fin_color(u1, v0)
			var c11: Color = _pleco_fin_color(u1, v1)
			var c01: Color = _pleco_fin_color(u0, v1)
			_st_quad(st, p00, p10, p11, p01, c00, c10, c11, c01)

	st.generate_normals()
	return st.commit()


func _pectoral_point(u: float, v: float, side_x: float) -> Vector3:
	# u = 0 leading strong spine, u = 1 trailing edge; v = 0 root, v = 1 outer tip
	var span: float = 0.044 * (1.0 - 0.36 * u * u)
	var x: float = side_x * v * span
	var z: float = -u * 0.026 - v * (0.012 + 0.022 * u)
	var y: float = -0.002 * v + 0.0025 * sin(u * PI) * (1.0 - v)
	return Vector3(x, y, z)


func _build_pleco_caudal_fin_mesh(det: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Broad slightly lunate / forked caudal tail fin extending along -Z
	var segs_u: int = 8 if det else 4
	var segs_v: int = 5 if det else 2

	for i: int in range(segs_u):
		var u0: float = float(i) / float(segs_u)
		var u1: float = float(i + 1) / float(segs_u)
		for j: int in range(segs_v):
			var v0: float = float(j) / float(segs_v)
			var v1: float = float(j + 1) / float(segs_v)

			var p00: Vector3 = _caudal_point(u0, v0)
			var p10: Vector3 = _caudal_point(u1, v0)
			var p11: Vector3 = _caudal_point(u1, v1)
			var p01: Vector3 = _caudal_point(u0, v1)

			var c00: Color = _pleco_fin_color(u0, v0)
			var c10: Color = _pleco_fin_color(u1, v0)
			var c11: Color = _pleco_fin_color(u1, v1)
			var c01: Color = _pleco_fin_color(u0, v1)
			_st_quad(st, p00, p10, p11, p01, c00, c10, c11, c01)

	st.generate_normals()
	return st.commit()


func _caudal_point(u: float, v: float) -> Vector3:
	# u = 0 bottom lobe, u = 1 top lobe; v = 0 peduncle root, v = 1 trailing tip
	var s: float = (u - 0.5) * 2.0 # -1..+1
	var fork_notch: float = 1.0 - 0.22 * (1.0 - s * s)
	var len_z: float = 0.044 * fork_notch * (1.06 if s > 0.0 else 0.96)
	var spread_y: float = lerpf(0.008, 0.028, v)
	var y: float = s * spread_y + 0.004 * v
	var z: float = -v * len_z
	return Vector3(0.0, y, z)


func _pleco_fin_color(u: float, v: float) -> Color:
	var dark := Color(0.14, 0.12, 0.09)
	var olive := Color(0.28, 0.24, 0.16)
	var amber_spot := Color(0.68, 0.54, 0.28)
	var rays: float = 0.5 + 0.5 * sin(u * 28.0)
	var dots: float = smoothstep(0.35, 0.78, sin(u * 22.0) * cos(v * 18.0))
	var col: Color = dark.lerp(olive, rays * 0.55)
	col = col.lerp(amber_spot, dots * 0.72)
	# Subtle warm gold-rimmed fin tip
	if v > 0.82:
		col = col.lerp(amber_spot, (v - 0.82) * 2.6)
	return col


# =============================================================================
# Geometry Helpers
# =============================================================================

func _st_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_color(cc)
	st.add_vertex(c)
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cc)
	st.add_vertex(c)
	st.set_color(cd)
	st.add_vertex(d)


func _st_spike(st: SurfaceTool, base: Vector3, tip: Vector3, rad: float, col: Color) -> void:
	var axis: Vector3 = (tip - base).normalized()
	var up_ref: Vector3 = Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT
	var r1: Vector3 = axis.cross(up_ref).normalized() * rad
	var r2: Vector3 = axis.cross(r1).normalized() * rad
	var tip_col: Color = col.lightened(0.25)
	var ring: Array[Vector3] = [base + r1, base + r2, base - r1, base - r2]
	for i: int in range(4):
		var p0: Vector3 = ring[i]
		var p1: Vector3 = ring[(i + 1) % 4]
		st.set_color(col)
		st.add_vertex(p0)
		st.set_color(col)
		st.add_vertex(p1)
		st.set_color(tip_col)
		st.add_vertex(tip)


func _st_octa_sphere(st: SurfaceTool, center: Vector3, radii: Vector3, col: Color) -> void:
	var top := center + Vector3(0.0, radii.y, 0.0)
	var bot := center - Vector3(0.0, radii.y, 0.0)
	var ring: Array[Vector3] = [
		center + Vector3(radii.x, 0.0, 0.0),
		center + Vector3(0.0, 0.0, radii.z),
		center + Vector3(-radii.x, 0.0, 0.0),
		center + Vector3(0.0, 0.0, -radii.z),
	]
	for i: int in range(4):
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		st.set_color(col)
		st.add_vertex(top)
		st.set_color(col)
		st.add_vertex(a)
		st.set_color(col)
		st.add_vertex(b)
		st.set_color(col)
		st.add_vertex(bot)
		st.set_color(col)
		st.add_vertex(b)
		st.set_color(col)
		st.add_vertex(a)
