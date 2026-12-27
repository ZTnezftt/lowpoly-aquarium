extends Node3D

const Habitat = preload("res://scripts/ai/habitat.gd")
const TidalRoutes = preload("res://scripts/ai/tidal_routes.gd")
const ShelfArc = preload("res://scripts/ai/shelf_traversal.gd")
const Species = preload("res://scripts/ai/species.gd")
const ForageBrain = preload("res://scripts/ai/forage_brain.gd")
const Hunger = preload("res://scripts/ai/hunger.gd")

const CritterSurface = preload("res://scripts/critter_surface.gd")

# =============================================================================
# Biome Pack 5: Freshwater Snails & Bristlenose Pleco (底栖清洁微生态)
# - 斑马螺 (nerite_snail × 2): 扁圆壳、黑金波纹、青色足缘
# - 黄金苹果螺 (mystery_snail × 2): 蜜金色螺旋壳、桃色软体、长触角
# - 杀手螺 (assassin_snail × 2): 纵肋圆锥高塔螺壳、黑褐/亮黄交替环带与前伸管状呼吸虹管
# - 胡子异形 (pleco × 2): 三材质标杆（骨板躯干+分叉肉质吻须+脂鳍 / 斑纹半透帆鳍 / 3D琥珀金环高光眼）
# =============================================================================

const TIDAL_DROP_X := Habitat.DROP_X
const TIDAL_SHELF_Y := Habitat.SHELF_Y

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
			norms[i] = n.normalized() if n.length_squared() > 1e-24 else Vector3.UP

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


class GlassTrip:
	var active := false
	var wait := 0.0
	var tidal := false
	var size := Vector2.ZERO
	var outward := Vector3.ZERO
	var side := Vector3.ZERO
	var edge := Vector3.ZERO
	var radius := 0.0
	var pad := 0.0
	var gap := 0.0
	var distance := 0.0
	var pause := 0.0
	var stop_at := 0.0
	var pace := 1.0
	var base := 0.0
	var end_base := 0.0
	var top := 0.0
	var is_algae_trip := false
	var target_pos := Vector3.ZERO
	var start_pos := Vector3.ZERO
	var recheck_t := 0.0


class SnailAgent:
	var glass := GlassTrip.new()
	var kind: String = "nerite_snail" # "nerite_snail", "mystery_snail", "assassin_snail"
	var root: Node3D
	var shell_mi: MeshInstance3D
	var body_mi: MeshInstance3D
	var eye_mi: MeshInstance3D
	var antenna_l: MeshInstance3D
	var antenna_r: MeshInstance3D
	var siphon_mi: MeshInstance3D
	var pos: Vector3 = Vector3.ZERO
	var yaw: float = 0.0
	var target_yaw: float = 0.0
	var turn_rate := 0.0
	var exposed := false
	var in_tidal := false
	var retreating := false
	var route := PackedVector2Array()
	var retry := 0.0
	var descent := -1.0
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
	var shelf_arc: ShelfArc = ShelfArc.new()
	var directed_active: bool = false
	var directed_route: Dictionary = {}
	var directed_seg_idx: int = 0
	var directed_wp_idx: int = 0
	var directed_aligning: bool = false
	var directed_goal: Vector3 = Vector3.ZERO
	var directed_crossed: bool = false
	var forage: Dictionary = {}

class PlecoAgent:
	var glass := GlassTrip.new()
	var root: Node3D
	var body_mi: MeshInstance3D
	var eye_mi: MeshInstance3D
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
	var forage: Dictionary = {}

var _world: Node3D = null
var _shader_caustics: Shader = null
var _detailed: bool = true
var _edit_mode: bool = false
var _initialized: bool = false
var _rng := RandomNumberGenerator.new()

var _snails: Array[SnailAgent] = []
var _plecos: Array[PlecoAgent] = []
var _caustics_mats: Array[ShaderMaterial] = []

# Mesh caches keyed by "<kind>_<det>"
var _mesh_cache: Dictionary = {}

var _mat_shell: Material = null
var _mat_soft_body: Material = null
var _mat_eye_gloss: StandardMaterial3D = null
var _mat_pleco_armor: Material = null
var _mat_pleco_fin: Material = null

var _material_water_y: float = NAN


# =============================================================================
# Public API (Colony Lifecycle + Showroom & Release)
# =============================================================================

func setup(world: Node3D, shader_caustics: Shader, detailed: bool = true, spawn_default: bool = true) -> void:
	_material_water_y = NAN
	_world = world
	_shader_caustics = shader_caustics
	_detailed = detailed
	_rng.seed = 202655

	_clear_existing()
	_build_materials()
	_ensure_meshes(_detailed)
	if spawn_default:
		spawn_defaults()
	_initialized = true
	set_edit_mode(_edit_mode)


func spawn_defaults() -> void:
	_spawn_snails()
	_spawn_plecos()


func clear_all() -> void:
	for child: Node in get_children():
		child.queue_free()
	_snails.clear()
	_plecos.clear()
	_initialized = true


func set_detailed(value: bool) -> void:
	_detailed = value
	if not _initialized:
		return
	_ensure_meshes(_detailed)
	_apply_detail_to_materials()
	for s: SnailAgent in _snails:
		s.shell_mi.mesh = _get_mesh("shell_" + s.kind, _detailed)
		s.shell_mi.position = _shell_offset_for_kind(s.kind, s.shell_mi.mesh)
		s.body_mi.mesh = _get_mesh("body_" + s.kind, _detailed)
		s.eye_mi.mesh = _get_mesh("eyes_" + s.kind, _detailed)
		s.antenna_l.mesh = _get_mesh("antenna_" + s.kind, _detailed)
		s.antenna_r.mesh = _get_mesh("antenna_" + s.kind, _detailed)
		if s.siphon_mi != null:
			s.siphon_mi.mesh = _get_mesh("siphon_assassin", _detailed)
	for p: PlecoAgent in _plecos:
		p.body_mi.mesh = _get_mesh("pleco_body", _detailed)
		p.eye_mi.mesh = _get_mesh("pleco_eyes", _detailed)
		p.dorsal_fin.mesh = _get_mesh("pleco_dorsal", _detailed)
		p.pec_l.mesh = _get_mesh("pleco_pec_l", _detailed)
		p.pec_r.mesh = _get_mesh("pleco_pec_r", _detailed)
		p.caudal_fin.mesh = _get_mesh("pleco_caudal", _detailed)


func set_edit_mode(on: bool) -> void:
	_edit_mode = on
	visible = not on
	var wl: float = -10.0 if on else _world.habitat.water_y
	_sync_material_water_level(wl)


func count_species(id: String) -> int:
	if id == "pleco":
		return _plecos.size()
	var n: int = 0
	for s: SnailAgent in _snails:
		if s.kind == id:
			n += 1
	return n


func remove_species(id: String, count: int) -> int:
	if count <= 0:
		return 0
	var removed: int = 0
	if id == "pleco":
		for i: int in range(_plecos.size() - 1, -1, -1):
			var p: PlecoAgent = _plecos[i]
			if is_instance_valid(p.root):
				p.root.queue_free()
			_plecos.remove_at(i)
			removed += 1
			if removed >= count:
				break
		return removed
	for i: int in range(_snails.size() - 1, -1, -1):
		var s: SnailAgent = _snails[i]
		if s.kind == id:
			if is_instance_valid(s.root):
				s.root.queue_free()
			_snails.remove_at(i)
			removed += 1
			if removed >= count:
				break
	return removed


func add_snail(kind: String, cfg: Dictionary = {}) -> bool:
	if kind not in ["nerite_snail", "mystery_snail", "assassin_snail"]:
		return false
	_ensure_meshes(_detailed)
	if _mat_shell == null:
		_build_materials()
	var is_tidal: bool = _world.habitat.tidal
	var half_x: float = _world.habitat.half_x
	var half_z: float = _world.habitat.half_z
	var sx: float
	var sz: float
	var prefer_shallow: bool = bool(cfg.get("shallow", _rng.randf() < 0.45))
	if cfg.has("x") and cfg.has("z"):
		sx = float(cfg["x"])
		sz = float(cfg["z"])
	else:
		if is_tidal:
			sx = _rng.randf_range(TIDAL_DROP_X + 0.24, half_x - 0.18) if prefer_shallow else _rng.randf_range(-half_x + 0.18, TIDAL_DROP_X - 0.24)
		else:
			sx = _rng.randf_range(-half_x + 0.22, half_x - 0.22)
		sz = _rng.randf_range(-half_z + 0.18, half_z - 0.18)

	var spec: Dictionary = {
		"kind": kind,
		"x": sx,
		"z": sz,
		"scale": float(cfg.get("scale", _rng.randf_range(0.95, 1.08))),
		"shallow": prefer_shallow,
	}
	_spawn_single_snail(spec, _snails.size())
	return true


func build_preview(id: String, detailed: bool = true) -> Node3D:
	_ensure_meshes(detailed)
	var mat_shell_prev: StandardMaterial3D = _make_preview_material(0.24 if detailed else 0.52, 0.65 if detailed else 0.0)
	var mat_soft_prev: StandardMaterial3D = _make_preview_material(0.56 if detailed else 0.78, 0.18 if detailed else 0.0)
	var mat_armor_prev: StandardMaterial3D = _make_preview_material(0.46 if detailed else 0.72, 0.24 if detailed else 0.0)
	var mat_fin_prev: StandardMaterial3D = _make_preview_fin_material(detailed)
	var mat_eye_prev: StandardMaterial3D = _make_eye_material()

	var root := Node3D.new()
	root.name = "Preview_%s" % id

	if id == "pleco":
		var body_mi := MeshInstance3D.new()
		body_mi.name = "Body"
		body_mi.mesh = _get_mesh("pleco_body", detailed)
		body_mi.material_override = mat_armor_prev
		root.add_child(body_mi)

		var eye_mi := MeshInstance3D.new()
		eye_mi.name = "Eyes"
		eye_mi.mesh = _get_mesh("pleco_eyes", detailed)
		eye_mi.material_override = mat_eye_prev
		root.add_child(eye_mi)

		var dorsal := MeshInstance3D.new()
		dorsal.name = "DorsalFin"
		dorsal.mesh = _get_mesh("pleco_dorsal", detailed)
		dorsal.material_override = mat_fin_prev
		dorsal.position = Vector3(0.0, 0.027, 0.018)
		root.add_child(dorsal)

		var pec_l := MeshInstance3D.new()
		pec_l.name = "PecL"
		pec_l.mesh = _get_mesh("pleco_pec_l", detailed)
		pec_l.material_override = mat_fin_prev
		pec_l.position = Vector3(0.024, 0.008, 0.024)
		root.add_child(pec_l)

		var pec_r := MeshInstance3D.new()
		pec_r.name = "PecR"
		pec_r.mesh = _get_mesh("pleco_pec_r", detailed)
		pec_r.material_override = mat_fin_prev
		pec_r.position = Vector3(-0.024, 0.008, 0.024)
		root.add_child(pec_r)

		var caudal := MeshInstance3D.new()
		caudal.name = "CaudalFin"
		caudal.mesh = _get_mesh("pleco_caudal", detailed)
		caudal.material_override = mat_fin_prev
		caudal.position = Vector3(0.0, 0.013, -0.068)
		root.add_child(caudal)
		return root

	var kind: String = id if id in ["nerite_snail", "mystery_snail", "assassin_snail"] else "nerite_snail"
	var body_mi := MeshInstance3D.new()
	body_mi.name = "Body"
	body_mi.mesh = _get_mesh("body_" + kind, detailed)
	body_mi.material_override = mat_soft_prev
	root.add_child(body_mi)

	var shell_mi := MeshInstance3D.new()
	shell_mi.name = "Shell"
	shell_mi.mesh = _get_mesh("shell_" + kind, detailed)
	shell_mi.material_override = mat_shell_prev
	shell_mi.position = _shell_offset_for_kind(kind, shell_mi.mesh)
	root.add_child(shell_mi)

	var eye_mi := MeshInstance3D.new()
	eye_mi.name = "Eyes"
	eye_mi.mesh = _get_mesh("eyes_" + kind, detailed)
	eye_mi.material_override = mat_eye_prev
	root.add_child(eye_mi)

	var ant_pos: Vector3 = _antenna_offset_for_kind(kind)
	var ant_l := MeshInstance3D.new()
	ant_l.name = "AntennaL"
	ant_l.mesh = _get_mesh("antenna_" + kind, detailed)
	ant_l.material_override = mat_soft_prev
	ant_l.position = Vector3(ant_pos.x, ant_pos.y, ant_pos.z)
	ant_l.rotation = Vector3(-0.22, 0.51, 0.10)
	root.add_child(ant_l)

	var ant_r := MeshInstance3D.new()
	ant_r.name = "AntennaR"
	ant_r.mesh = _get_mesh("antenna_" + kind, detailed)
	ant_r.material_override = mat_soft_prev
	ant_r.position = Vector3(-ant_pos.x, ant_pos.y, ant_pos.z)
	ant_r.rotation = Vector3(-0.22, -0.51, -0.10)
	root.add_child(ant_r)

	if kind == "assassin_snail":
		var sip := MeshInstance3D.new()
		sip.name = "Siphon"
		sip.mesh = _get_mesh("siphon_assassin", detailed)
		sip.material_override = mat_soft_prev
		sip.position = Vector3(-0.009, 0.008, 0.014)
		sip.rotation = Vector3(-0.22, 0.12, 0.0)
		root.add_child(sip)

	return root


func animate_preview(root: Node3D, id: String, t: float) -> void:
	if root == null:
		return
	if id == "pleco":
		var caudal: Node3D = root.get_node_or_null("CaudalFin") as Node3D
		var dorsal: Node3D = root.get_node_or_null("DorsalFin") as Node3D
		var pec_l: Node3D = root.get_node_or_null("PecL") as Node3D
		var pec_r: Node3D = root.get_node_or_null("PecR") as Node3D
		if caudal != null:
			caudal.rotation.y = sin(t * 3.8) * 0.22
		if dorsal != null:
			dorsal.rotation.x = -0.06 + sin(t * 1.4) * 0.09
		if pec_l != null and pec_r != null:
			var row_v: float = sin(t * 3.2) * 0.16
			pec_l.rotation = Vector3(0.0, -row_v, 0.04 + sin(t * 1.6) * 0.04)
			pec_r.rotation = Vector3(0.0, row_v, -0.04 - sin(t * 1.6) * 0.04)
		return
	var ant_l: Node3D = root.get_node_or_null("AntennaL") as Node3D
	var ant_r: Node3D = root.get_node_or_null("AntennaR") as Node3D
	if ant_l and ant_r:
		ant_l.rotation.y = 0.51 + sin(t * 0.86) * 0.055
		ant_r.rotation.y = -0.51 + sin(t * 0.74) * 0.055


func _sync_material_water_level(wl: float) -> void:
	if wl == _material_water_y:
		return
	_material_water_y = wl
	for sm: ShaderMaterial in _caustics_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("water_level", wl)


func step(world: Node3D, dt: float) -> void:
	if not _initialized or _edit_mode:
		return
	if world != null:
		_world = world
	var clamped_dt: float = clampf(dt, 0.0001, 0.08)

	var water_y: float = _world.habitat.water_y
	_sync_material_water_level(water_y)

	var is_tidal: bool = _world.habitat.tidal
	var half_x: float = _world.habitat.half_x
	var half_z: float = _world.habitat.half_z

	for s: SnailAgent in _snails:
		_step_snail(s, clamped_dt, is_tidal, water_y, half_x, half_z)
	for p: PlecoAgent in _plecos:
		_step_pleco(p, clamped_dt, is_tidal, water_y, half_x, half_z)


func clear_foraging() -> void:
	for s: SnailAgent in _snails:
		s.directed_active = false
		s.directed_route = {}
		s.directed_seg_idx = 0
		s.directed_wp_idx = 0
		s.directed_aligning = false
		s.shelf_arc.active = false
		if s.forage.is_empty():
			s.forage = ForageBrain.make_state(0)
		else:
			ForageBrain.reset_for_tank_switch(s.forage)
	for p: PlecoAgent in _plecos:
		if p.forage.is_empty():
			p.forage = ForageBrain.make_state(0)
		else:
			ForageBrain.reset_for_tank_switch(p.forage)


func command_snail_route(s: SnailAgent, goal: Vector3) -> Dictionary:
	if _world == null or s == null:
		return {"ok": false, "reason": "no_world"}
	var cap := Species.get_critter_profile(s.kind)
	var plan: Dictionary = _world.nav_cache.plan_route(_world, s.pos, goal, cap, false)
	if not bool(plan.get("ok", false)):
		return plan
	s.glass.active = false
	s.retreating = false
	s.descent = -1.0
	s.is_paused = false
	s.directed_active = true
	s.directed_route = plan
	s.directed_seg_idx = 0
	s.directed_wp_idx = 0
	s.directed_aligning = false
	s.directed_goal = goal
	s.directed_crossed = false
	s.shelf_arc.active = false
	return plan


func _step_directed_snail(s: SnailAgent, dt: float, water_y: float) -> bool:
	if not s.directed_active:
		return false
	var env: Habitat = _world.habitat
	var cap := Species.get_critter_profile(s.kind)
	var on_wall := s.shelf_arc.active
	var desc_to_deep := on_wall and s.shelf_arc.direction < 0
	var safety := ForageBrain.check_safety(env, s.pos, cap, on_wall, desc_to_deep)
	if bool(safety.get("danger", false)):
		if s.shelf_arc.active and s.shelf_arc.direction > 0:
			s.shelf_arc.reverse_to_deep()
		elif not s.shelf_arc.active and env.zone_of_x(s.pos.x) == "shallow":
			s.directed_active = false
			s.directed_route = {}
			s.prefer_shallow = true
			s.retreating = true
			return false
		elif not s.shelf_arc.active:
			s.directed_active = false
			s.directed_route = {}
			return false

	var pace := s.base_speed * 0.95
	s.is_paused = false
	s.turn_rate = 0.0
	s.tuck_amount = move_toward(s.tuck_amount, 0.35 if s.pos.y > water_y - 0.015 else 0.0, dt * 0.65)

	if s.shelf_arc.active:
		var res := s.shelf_arc.step_crawler(env, pace, dt, 0.44)
		s.pos = res.pos
		s.smooth_up = res.up
		s.speed = float(res.speed)
		s.yaw = float(res.yaw)
		s.target_yaw = s.yaw
		s.root.transform = Transform3D((res.basis as Basis).scaled(Vector3.ONE * s.scale_factor), s.pos)
		if bool(res.finished):
			s.directed_crossed = true
			s.prefer_shallow = bool(res.arrived_shallow)
			if bool(res.arrived_deep) and bool(safety.get("danger", false)):
				s.directed_active = false
				s.directed_route = {}
			else:
				s.directed_seg_idx += 1
				s.directed_wp_idx = 0
		return true

	var segs: Array = s.directed_route.get("segments", [])
	if s.directed_seg_idx >= segs.size():
		s.directed_active = false
		s.directed_route = {}
		s.speed = 0.0
		return false

	var seg: Dictionary = segs[s.directed_seg_idx]
	var kind: String = String(seg.get("kind", ""))
	if kind == "FLOOR":
		var pts: PackedVector2Array = seg.get("points", PackedVector2Array())
		var here := Vector2(s.pos.x, s.pos.z)
		while s.directed_wp_idx < pts.size() - 1 and here.distance_to(pts[s.directed_wp_idx]) < 0.045:
			s.directed_wp_idx += 1
		if pts.is_empty() or (s.directed_wp_idx >= pts.size() - 1 and here.distance_to(pts[pts.size() - 1]) < 0.025):
			s.directed_seg_idx += 1
			s.directed_wp_idx = 0
			return true
		var wp: Vector2 = pts[s.directed_wp_idx]
		var delta := wp - here
		s.target_yaw = atan2(delta.x, delta.y)
		s.yaw = rotate_toward(s.yaw, s.target_yaw, dt * 0.44)
		var align := maxf(0.0, cos(angle_difference(s.yaw, s.target_yaw)))
		s.speed = move_toward(s.speed, pace * align, s.base_speed * dt * 1.8)
		var step_len := minf(delta.length(), s.speed * align * dt)
		var offset := Vector3(delta.x, 0.0, delta.y).normalized() * step_len if delta.length() > 0.0001 else Vector3.ZERO
		var next: Vector3 = _world.hardscape.slide(dt, s.pos, offset, 0.05, true)
		if String(seg.get("zone", "")) == "shallow":
			next.x = maxf(TIDAL_DROP_X + 0.02, next.x)
		elif String(seg.get("zone", "")) == "deep":
			next.x = minf(TIDAL_DROP_X - 0.06, next.x)
		next.y = env.sand_y(next.x, next.z)
		s.pos = next
		s.smooth_up = s.smooth_up.lerp(env.sand_normal(next.x, next.z), 1.0 - exp(-dt * 6.0)).normalized()
		_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)
		return true

	if kind == "CLIMB_UP" or kind == "CLIMB_DOWN":
		var going_up := (kind == "CLIMB_UP")
		var gz: float = float(seg["z"])
		var deep_x: float = float(seg["deep_x"])
		var shallow_x: float = float(seg["shallow_x"])
		var entry_pt := Vector2(deep_x if going_up else shallow_x, gz)
		var here := Vector2(s.pos.x, s.pos.z)
		var to_entry := entry_pt - here
		if to_entry.length() > 0.0008:
			s.target_yaw = atan2(to_entry.x, to_entry.y)
			s.yaw = rotate_toward(s.yaw, s.target_yaw, dt * 0.44)
			var align := maxf(0.0, cos(angle_difference(s.yaw, s.target_yaw)))
			var step_len := minf(to_entry.length(), pace * align * dt)
			var next_xz := here + to_entry.normalized() * step_len
			s.pos = Vector3(next_xz.x, env.sand_y(next_xz.x, next_xz.y), next_xz.y)
			s.smooth_up = s.smooth_up.lerp(env.sand_normal(s.pos.x, s.pos.z), 1.0 - exp(-dt * 6.0)).normalized()
			_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)
			return true
		var want_yaw := PI * 0.5 if going_up else -PI * 0.5
		s.target_yaw = want_yaw
		s.yaw = rotate_toward(s.yaw, want_yaw, dt * 0.44)
		s.speed = 0.0
		_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)
		if absf(angle_difference(s.yaw, want_yaw)) < 0.015:
			s.pos = Vector3(entry_pt.x, env.deep_sand_y(entry_pt.x, entry_pt.y) if going_up else env.shallow_sand_y(entry_pt.x, entry_pt.y), entry_pt.y)
			s.shelf_arc.begin(
				env, gz, going_up,
				0.055 * s.scale_factor,
				absf(TIDAL_DROP_X - deep_x),
				absf(shallow_x - TIDAL_DROP_X),
				0.0, 1.0
			)
		return true

	s.directed_active = false
	return false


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
		sm.set_shader_parameter("water_level", _world.habitat.water_y if _world else 1.32)
		sm.set_shader_parameter("facet_blend", facet)
		sm.set_shader_parameter("surface_kind", 0)
		_caustics_mats.append(sm)
		return sm
	var std := StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.roughness = roughness
	std.cull_mode = BaseMaterial3D.CULL_DISABLED
	return std


func _make_preview_material(roughness: float, clearcoat_val: float) -> StandardMaterial3D:
	var std := StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.roughness = roughness
	std.metallic = 0.03
	std.clearcoat_enabled = clearcoat_val > 0.01
	std.clearcoat = clearcoat_val
	std.clearcoat_roughness = 0.16
	return std


func _make_preview_fin_material(detailed: bool) -> StandardMaterial3D:
	var std := StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.roughness = 0.34 if detailed else 0.56
	std.cull_mode = BaseMaterial3D.CULL_DISABLED
	std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	std.emission_enabled = true
	std.emission = Color(0.18, 0.14, 0.08)
	std.emission_energy_multiplier = 0.22
	return std


func _make_eye_material() -> StandardMaterial3D:
	var std := StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.roughness = 0.05
	std.metallic = 0.06
	std.clearcoat_enabled = true
	std.clearcoat = 1.0
	std.clearcoat_roughness = 0.04
	return std


func _build_materials() -> void:
	var f_smooth: float = 0.10 if _detailed else 0.85
	var f_armor: float = 0.20 if _detailed else 0.88
	_mat_shell = _make_critter_material(0.24, 0.98, 0.28, f_smooth)
	_mat_soft_body = _make_critter_material(0.62, 0.95, 0.22, f_smooth)
	_mat_eye_gloss = _make_eye_material()
	_mat_pleco_armor = _make_critter_material(0.50, 0.96, 0.26, f_armor)
	_mat_pleco_fin = _make_preview_fin_material(_detailed)


func _apply_detail_to_materials() -> void:
	var f_smooth: float = 0.10 if _detailed else 0.85
	var f_armor: float = 0.20 if _detailed else 0.88
	if _mat_shell is ShaderMaterial:
		(_mat_shell as ShaderMaterial).set_shader_parameter("facet_blend", f_smooth)
	if _mat_soft_body is ShaderMaterial:
		(_mat_soft_body as ShaderMaterial).set_shader_parameter("facet_blend", f_smooth)
	if _mat_pleco_armor is ShaderMaterial:
		(_mat_pleco_armor as ShaderMaterial).set_shader_parameter("facet_blend", f_armor)
	if _mat_pleco_fin is StandardMaterial3D:
		(_mat_pleco_fin as StandardMaterial3D).roughness = 0.34 if _detailed else 0.56


func _get_mesh(key: String, det: bool) -> ArrayMesh:
	var full_key: String = "%s_%s" % [key, "hi" if det else "lo"]
	if not _mesh_cache.has(full_key):
		_ensure_meshes(det)
	return _mesh_cache[full_key] as ArrayMesh


func _ensure_meshes(det: bool) -> void:
	var tag: String = "hi" if det else "lo"
	if _mesh_cache.has("shell_nerite_snail_" + tag):
		return
	for k: String in ["nerite_snail", "mystery_snail", "assassin_snail"]:
		_mesh_cache["shell_%s_%s" % [k, tag]] = _build_snail_shell_mesh(k, det)
		_mesh_cache["body_%s_%s" % [k, tag]] = _build_snail_body_mesh(k, det)
		_mesh_cache["eyes_%s_%s" % [k, tag]] = _build_snail_eyes_mesh(k, det)
		_mesh_cache["antenna_%s_%s" % [k, tag]] = _build_snail_antenna_mesh(k, det)
	_mesh_cache["siphon_assassin_" + tag] = _build_assassin_siphon_mesh(det)
	_mesh_cache["pleco_body_" + tag] = _build_pleco_body_mesh(det)
	_mesh_cache["pleco_eyes_" + tag] = _build_pleco_eyes_mesh(det)
	_mesh_cache["pleco_dorsal_" + tag] = _build_pleco_dorsal_fin_mesh(det)
	_mesh_cache["pleco_pec_l_" + tag] = _build_pleco_pectoral_fin_mesh(1.0, det)
	_mesh_cache["pleco_pec_r_" + tag] = _build_pleco_pectoral_fin_mesh(-1.0, det)
	_mesh_cache["pleco_caudal_" + tag] = _build_pleco_caudal_fin_mesh(det)


func _shell_offset_for_kind(kind: String, mesh: Mesh) -> Vector3:
	var origin := Vector3(0,0.004,-0.005)
	if kind == "assassin_snail": origin = Vector3(0,0.004,0.003)
	return origin + Vector3(mesh.get_meta("contact_xz"))


func _antenna_offset_for_kind(_kind: String) -> Vector3:
	return Vector3(0.0046,0.014,0.021)


# =============================================================================
# Spawning Critters
# =============================================================================

func _spawn_snails() -> void:
	var specs: Array[Dictionary] = [
		{"kind": "nerite_snail", "x": -0.68, "z": 0.42, "scale": 0.96, "shallow": false},
		{"kind": "nerite_snail", "x": _world.habitat.half_x - 0.13, "z": 0.08, "scale": 1.06, "shallow": true},
		{"kind": "mystery_snail", "x": -0.32, "z": -0.34, "scale": 0.98, "shallow": false},
		{"kind": "mystery_snail", "x": 0.84, "z": 0.30, "scale": 1.08, "shallow": true},
		{"kind": "assassin_snail", "x": -0.18, "z": 0.36, "scale": 1.02, "shallow": false},
		{"kind": "assassin_snail", "x": 0.38, "z": 0.16, "scale": 0.96, "shallow": true},
	]
	for i: int in range(specs.size()):
		_spawn_single_snail(specs[i], i)


func _spawn_single_snail(spec: Dictionary, idx: int) -> void:
	var s := SnailAgent.new()
	s.kind = str(spec["kind"])
	s.forage = ForageBrain.make_state(idx)
	s.glass.wait = 0.5 if idx == 1 else (42.0 if idx == 0 else _rng.randf_range(12.0, 52.0))
	s.scale_factor = float(spec["scale"])
	s.prefer_shallow = bool(spec["shallow"])
	s.in_tidal = _world.habitat.tidal
	if s.kind == "nerite_snail":
		s.base_speed = _rng.randf_range(0.013, 0.021)
	elif s.kind == "assassin_snail":
		s.base_speed = _rng.randf_range(0.018, 0.028)
	else:
		s.base_speed = _rng.randf_range(0.016, 0.026)
	s.speed = s.base_speed
	s.yaw = _rng.randf_range(0.0, TAU)
	s.target_yaw = s.yaw
	s.move_timer = _rng.randf_range(4.0, 9.0)
	s.anim_phase = _rng.randf_range(0.0, TAU)

	var sx: float = float(spec["x"])
	var sz: float = float(spec["z"])
	var sy: float = _world.habitat.sand_y(sx, sz)
	s.pos = Vector3(sx, sy, sz)
	s.smooth_up = _world.habitat.sand_normal(sx, sz)

	var root := Node3D.new()
	root.name = "%s_%d" % [s.kind, idx]
	add_child(root)
	s.root = root

	var body_mi := MeshInstance3D.new()
	body_mi.mesh = _get_mesh("body_" + s.kind, _detailed)
	body_mi.material_override = _mat_soft_body
	root.add_child(body_mi)
	s.body_mi = body_mi

	var shell_mi := MeshInstance3D.new()
	shell_mi.mesh = _get_mesh("shell_" + s.kind, _detailed)
	shell_mi.material_override = _mat_shell
	shell_mi.position = _shell_offset_for_kind(s.kind, shell_mi.mesh)
	root.add_child(shell_mi)
	s.shell_mi = shell_mi

	var eye_mi := MeshInstance3D.new()
	eye_mi.mesh = _get_mesh("eyes_" + s.kind, _detailed)
	eye_mi.material_override = _mat_eye_gloss
	root.add_child(eye_mi)
	s.eye_mi = eye_mi

	var ant_pos: Vector3 = _antenna_offset_for_kind(s.kind)
	var ant_l := MeshInstance3D.new()
	ant_l.mesh = _get_mesh("antenna_" + s.kind, _detailed)
	ant_l.material_override = _mat_soft_body
	ant_l.position = Vector3(ant_pos.x, ant_pos.y, ant_pos.z)
	root.add_child(ant_l)
	s.antenna_l = ant_l

	var ant_r := MeshInstance3D.new()
	ant_r.mesh = _get_mesh("antenna_" + s.kind, _detailed)
	ant_r.material_override = _mat_soft_body
	ant_r.position = Vector3(-ant_pos.x, ant_pos.y, ant_pos.z)
	root.add_child(ant_r)
	s.antenna_r = ant_r

	if s.kind == "assassin_snail":
		var sip := MeshInstance3D.new()
		sip.mesh = _get_mesh("siphon_assassin", _detailed)
		sip.material_override = _mat_soft_body
		sip.position = Vector3(-0.009, 0.008, 0.014)
		root.add_child(sip)
		s.siphon_mi = sip

	_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)
	_snails.append(s)


func _spawn_plecos() -> void:
	var specs: Array[Dictionary] = [
		{"x": -0.52, "z": 0.26, "yaw": 0.45, "scale": 0.96, "rest": 3.5},
		{"x": -0.96, "z": -0.18, "yaw": -1.15, "scale": 1.05, "rest": 6.5},
	]
	for i: int in range(specs.size()):
		add_pleco(specs[i])


func add_pleco(spec: Dictionary) -> void:
	_ensure_meshes(_detailed)
	if _mat_pleco_armor == null:
		_build_materials()
	var p := PlecoAgent.new()
	p.forage = ForageBrain.make_state(_plecos.size())
	p.scale_factor = float(spec.get("scale", 1.0))
	p.yaw = float(spec.get("yaw", 0.0))
	p.state = "rest"
	p.state_timer = float(spec.get("rest", 3.0))
	p.glass.wait = 1.0 if _plecos.is_empty() else _rng.randf_range(11,24)
	p.swim_phase = _rng.randf_range(0.0, TAU)
	p.flare_phase = _rng.randf_range(0.0, TAU)

	var px: float = float(spec.get("x", -0.5))
	var pz: float = float(spec.get("z", 0.1))
	var py: float = _world.habitat.sand_y(px, pz)
	p.pos = Vector3(px, py, pz)
	p.target_pos = p.pos
	p.smooth_up = _world.habitat.sand_normal(px, pz)

	var root := Node3D.new()
	root.name = "pleco_%d" % _plecos.size()
	add_child(root)
	p.root = root

	var body_mi := MeshInstance3D.new()
	body_mi.mesh = _get_mesh("pleco_body", _detailed)
	body_mi.material_override = _mat_pleco_armor
	root.add_child(body_mi)
	p.body_mi = body_mi

	var eye_mi := MeshInstance3D.new()
	eye_mi.mesh = _get_mesh("pleco_eyes", _detailed)
	eye_mi.material_override = _mat_eye_gloss
	root.add_child(eye_mi)
	p.eye_mi = eye_mi

	var dorsal := MeshInstance3D.new()
	dorsal.mesh = _get_mesh("pleco_dorsal", _detailed)
	dorsal.material_override = _mat_pleco_fin
	dorsal.position = Vector3(0.0, 0.027, 0.018)
	root.add_child(dorsal)
	p.dorsal_fin = dorsal

	var pec_l := MeshInstance3D.new()
	pec_l.mesh = _get_mesh("pleco_pec_l", _detailed)
	pec_l.material_override = _mat_pleco_fin
	pec_l.position = Vector3(0.024, 0.008, 0.024)
	root.add_child(pec_l)
	p.pec_l = pec_l

	var pec_r := MeshInstance3D.new()
	pec_r.mesh = _get_mesh("pleco_pec_r", _detailed)
	pec_r.material_override = _mat_pleco_fin
	pec_r.position = Vector3(-0.024, 0.008, 0.024)
	root.add_child(pec_r)
	p.pec_r = pec_r

	var caudal := MeshInstance3D.new()
	caudal.mesh = _get_mesh("pleco_caudal", _detailed)
	caudal.material_override = _mat_pleco_fin
	caudal.position = Vector3(0.0, 0.013, -0.068)
	root.add_child(caudal)
	p.caudal_fin = caudal

	_apply_surface_transform(p.root, p.pos, p.yaw, p.smooth_up, p.scale_factor)
	_plecos.append(p)


# =============================================================================
# Dual-Tank World Queries
# =============================================================================

func _compute_obstacle_repulsion(pos: Vector3, clearance: float) -> Vector2:
	if _world == null:
		return Vector2.ZERO
	return _world.hardscape.ground_push(pos,clearance)


# =============================================================================
# Critter AI & Animation Step
# =============================================================================

# Treat the floor and a pane as two local surfaces sharing a horizontal edge.
# A trip has two parallel lanes joined by a semicircle on the glass.
func _collect_claimed_algae(exclude) -> Array:
	var claimed: Array = []
	for s in _snails:
		if s != exclude and s.glass.active and s.glass.is_algae_trip:
			claimed.append({"outward": s.glass.outward, "pos": s.glass.target_pos})
	for p in _plecos:
		if p != exclude and p.glass.active and p.glass.is_algae_trip:
			claimed.append({"outward": p.glass.outward, "pos": p.glass.target_pos})
	return claimed


# Glass routes store flat XZ endpoints. Check the foot and shell along
# the actual sand surface, including the second lane after the U-turn.
func _glass_walk_clear(start: Vector3, end: Vector3, pad: float) -> bool:
	var steps := maxi(1,ceili(start.distance_to(end)/0.035))
	for i in steps+1:
		var probe := start.lerp(end,float(i)/steps)
		probe.y = _world.habitat.sand_y(probe.x,probe.z)
		if not _world.hardscape.point_clear(probe,pad) or not _world.hardscape.point_clear(probe+Vector3.UP*0.05,pad):
			return false
	return true


func _plan_glass(a, tidal: bool, water: float, hx: float, hz: float) -> bool:
	var g: GlassTrip = a.glass
	var fish := a is PlecoAgent
	var pad: float = (0.13 if fish else 0.05) * a.scale_factor
	var radius := _rng.randf_range(0.092,0.14) if fish else _rng.randf_range(0.034,0.073)
	var limit := minf(water, 0.80) if tidal else water
	var start: Vector3 = a.pos
	start.y = 0
	if tidal and start.x > TIDAL_DROP_X - 0.26: return false
	var best := INF
	var planned_algae := false
	var algae_patch := {}
	if _world and _world.get("wall_algae") != null and Hunger.wants_food(a.forage, 0.9):
		algae_patch = _world.wall_algae.find_best_patch(a.pos, tidal, limit, TIDAL_DROP_X, _collect_claimed_algae(a))

	# 1. Try targeted algae trip directly under the patch first (walks diagonally to wall foot).
	if not algae_patch.is_empty():
		var outward: Vector3 = algae_patch["outward"]
		if not (tidal and outward == Vector3.RIGHT):
			var ppos: Vector3 = algae_patch["pos"]
			var side: Vector3 = Vector3.UP.cross(outward)
			var edge := Vector3(
				outward.x * (hx - 0.001) if outward.x != 0.0 else clampf(ppos.x, -hx + pad + 0.05, hx - pad - 0.05),
				0.0,
				outward.z * (hz - 0.001) if outward.z != 0.0 else clampf(ppos.z, -hz + pad + 0.05, hz - pad - 0.05)
			)
			var foot := edge - outward * pad
			var walk_len := Vector2(foot.x - start.x, foot.z - start.z).length()
			var nearest_wall := minf(minf(hx - start.x, hx + start.x), minf(hz - start.z, hz + start.z))
			if walk_len >= 0.02 and walk_len <= minf(1.6, nearest_wall + 0.45):
				if side.dot(edge) > 0: side = -side
				for direction in [side, -side]:
					var exit: Vector3 = edge + direction * radius * 2
					var lane_limit := (hz if outward.x else hx) - pad - 0.035
					if maxf(absf(edge.dot(side)), absf(exit.dot(side))) > lane_limit: continue
					if tidal and exit.x > TIDAL_DROP_X - 0.24: continue
					var base: float = _world.habitat.sand_y(edge.x, edge.z)
					var end_base: float = _world.habitat.sand_y(exit.x, exit.z)
					var ceiling := limit - pad - radius - 0.045
					if ceiling < maxf(base, end_base) + pad + 0.06: continue
					if not _glass_walk_clear(start,foot,pad): continue
					if not _glass_walk_clear(exit,exit-outward*0.24,pad): continue
					best = walk_len + pad
					g.outward = outward
					g.side = direction
					g.edge = edge
					g.base = base
					g.end_base = end_base
					g.top = clampf(ppos.y + 0.06, maxf(base, end_base) + pad + 0.08, ceiling)
					g.target_pos = ppos
					planned_algae = true
					break

	# 2. Natural casual wall-climbing fallback (snails & plecos climb glass anytime even without algae!).
	if not planned_algae:
		for outward in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			if tidal and outward == Vector3.RIGHT: continue
			var gap: float = (hx if outward.x else hz) - start.dot(outward) - 0.001
			if gap >= best or gap < pad: continue
			var edge: Vector3 = start + outward * gap
			var side: Vector3 = Vector3.UP.cross(outward)
			if side.dot(edge) > 0: side = -side
			for direction in [side, -side]:
				var exit: Vector3 = edge + direction * radius * 2
				var lane_limit := (hz if outward.x else hx) - pad - 0.035
				if maxf(absf(edge.dot(side)),absf(exit.dot(side))) > lane_limit: continue
				if tidal and exit.x > TIDAL_DROP_X - 0.24: continue
				var base: float = _world.habitat.sand_y(edge.x,edge.z)
				var end_base: float = _world.habitat.sand_y(exit.x,exit.z)
				var ceiling := limit - pad - radius - 0.045
				if ceiling < maxf(base,end_base) + pad + 0.06: continue
				if not _glass_walk_clear(start,edge,pad): continue
				if not _glass_walk_clear(exit,exit-outward*0.24,pad): continue
				best = gap
				g.outward = outward
				g.side = direction
				g.edge = edge
				g.base = base
				g.end_base = end_base
				g.top = minf(ceiling,maxf(base,end_base) + _rng.randf_range(0.32,0.72))
				g.target_pos = Vector3.ZERO
				break

	if best == INF: return false
	g.size = Vector2(hx,hz)
	g.tidal = tidal
	g.radius = radius
	g.pad = pad
	g.gap = best
	g.start_pos = start
	g.is_algae_trip = planned_algae
	g.recheck_t = 0.4
	g.distance = 0
	g.pause = _rng.randf_range(1.2, 3.0) if planned_algae else _rng.randf_range(0.8, 4.8)
	g.stop_at = 0.85 if planned_algae else _rng.randf_range(0.18, 0.94)
	g.pace = _rng.randf_range(0.85, 1.15)
	g.active = true
	return true


func _step_glass(a, dt: float, tidal: bool, water: float, hx: float, hz: float) -> bool:
	var g: GlassTrip = a.glass
	var fish := a is PlecoAgent
	if g.active and (g.tidal != tidal or g.size != Vector2(hx,hz) or water < g.top + g.radius + g.pad):
		# The editor replaced the tank. Discard the old pane in its entirety.
		g.active = false
		g.wait = 2.0
		a.pos.x = clampf(a.pos.x, -hx+0.2, hx-0.2)
		a.pos.z = clampf(a.pos.z, -hz+0.2, hz-0.2)
		a.pos.y = _world.habitat.sand_y(a.pos.x,a.pos.z)
		a.smooth_up = Vector3.UP
	if not g.active:
		var algae_boost := 2.4 if (_world and _world.get("wall_algae") != null and Hunger.wants_food(a.forage, 0.9) and _world.wall_algae.total_algae() > 0.5) else 1.0
		g.wait -= dt * algae_boost
		if g.wait > 0 or (fish and a.state != "rest"): return false
		g.wait = _rng.randf_range(4.0, 9.0)
		if not _plan_glass(a,tidal,water,hx,hz): return false

	var speed: float = 0.18 if fish else a.base_speed * 1.35
	speed *= g.pace
	var approach := maxf(0.001, g.gap - g.pad)
	var climb := approach + PI * 0.5 * g.pad
	var turn := climb + maxf(0.01, g.top - g.base - g.pad)
	var descent := turn + PI * g.radius
	var landing := descent + maxf(0.01, g.top - g.end_base - g.pad)
	var floor_start := landing + PI * 0.5 * g.pad

	# Dynamic recheck for algae trips: abort on floor or smoothly U-turn on glass
	# if another critter ate the patch or this critter is already satiated.
	if g.is_algae_trip and _world and _world.get("wall_algae") != null:
		g.recheck_t -= dt
		if g.recheck_t <= 0.0:
			g.recheck_t = 0.40
			var rem_mass: float = _world.wall_algae.sample_mass(g.outward, g.target_pos, 0.10)
			var still_hungry: bool = Hunger.wants_food(a.forage, 0.5)
			if rem_mass < _world.wall_algae.DEPLETED_MASS or not still_hungry:
				if g.distance < approach:
					g.active = false
					g.wait = 1.5
					return false
				elif g.distance >= climb and g.distance < turn:
					g.top = maxf(g.base + g.pad + 0.04, a.pos.y)
					g.pause = 0.0
					turn = climb + maxf(0.01, g.top - g.base - g.pad)
					descent = turn + PI * g.radius
					landing = descent + maxf(0.01, g.top - g.end_base - g.pad)
					floor_start = landing + PI * 0.5 * g.pad

	var foot_pt := g.edge - g.outward * g.pad
	var approach_dir := Vector2(foot_pt.x - g.start_pos.x, foot_pt.z - g.start_pos.z)
	var yaw := atan2(approach_dir.x, approach_dir.y) if (g.distance < approach and approach_dir.length_squared() > 0.0004) else atan2(g.outward.x, g.outward.z)
	var moving := true
	if g.distance == 0:
		a.yaw = rotate_toward(a.yaw,yaw,dt * (3.0 if fish else 0.55))
		moving = absf(angle_difference(a.yaw,yaw)) < 0.001
	if g.distance >= lerpf(climb,turn,g.stop_at) and g.pause > 0:
		g.pause -= dt
		moving = false
	if moving: g.distance += speed * dt
	var d := g.distance
	var edge := g.edge
	var normal := -g.outward
	var forward := Vector3.UP
	if d >= descent:
		edge += g.side * (2*g.radius)
		forward = Vector3.DOWN
	if d < approach or d >= floor_start:
		var returning := d >= floor_start
		var inset := g.pad + d - floor_start if returning else g.gap - d
		var pos: Vector3
		if returning:
			pos = edge - g.outward * inset
		else:
			var frac := clampf(d / approach, 0.0, 1.0)
			pos = g.start_pos.lerp(foot_pt, frac)
			a.yaw = rotate_toward(a.yaw, atan2(g.outward.x, g.outward.z) if frac > 0.78 else yaw, dt * (3.0 if fish else 1.2))
		var ground: float = _world.habitat.sand_y(pos.x,pos.z)
		var blend := smoothstep(g.pad,g.pad+0.08,inset)
		pos.y = lerpf(g.end_base if returning else g.base, ground, blend)
		# Allow a resting fish to settle from the previous swim.
		pos.y = move_toward(a.pos.y,pos.y,dt * 0.28)
		a.pos = pos
		if returning: a.yaw = yaw + PI
		a.smooth_up = Vector3.UP.lerp(_world.habitat.sand_normal(pos.x,pos.z),blend).normalized()
		_apply_surface_transform(a.root,pos,a.yaw,a.smooth_up,a.scale_factor)
		if returning and inset >= (0.23 if fish else 0.16):
			g.active = false
			g.wait = _rng.randf_range(24,55) if fish else _rng.randf_range(54,108)
			if fish:
				a.state_timer = 2.0
			else:
				a.target_yaw = a.yaw
				a.turn_rate = 0.0
				a.move_timer = 6.0
				a.is_paused = false
	else:
		if d < climb or d >= landing:
			# Pivot from horizontal to vertical with room for nose and tail.
			var leaving := d >= landing
			var angle := (floor_start-d if leaving else d-approach) / g.pad
			normal = Vector3.UP*cos(angle) - g.outward*sin(angle)
			forward = (g.outward*cos(angle) + Vector3.UP*sin(angle)) * (-1 if leaving else 1)
			a.pos = edge - g.outward * (g.pad*cos(angle))
			a.pos.y = (g.end_base if leaving else g.base) + g.pad*sin(angle)
		elif d < turn:
			a.pos = edge + Vector3.UP * (g.top - (turn-d))
		elif d < descent:
			var angle := (d-turn)/g.radius
			a.pos = edge + g.side*g.radius*(1-cos(angle)) + Vector3.UP*(g.top + g.radius*sin(angle))
			forward = Vector3.UP*cos(angle) + g.side*sin(angle)
		else:
			a.pos = edge + Vector3.UP * (g.top - (d-descent))
		a.smooth_up = normal
		a.root.transform = Transform3D(Basis(normal.cross(forward),normal,forward).scaled(Vector3.ONE*a.scale_factor),a.pos)
		if d >= climb and d < landing and _world and _world.get("wall_algae") != null:
			var graze_r := 0.095 if fish else 0.072
			var eaten: float = _world.wall_algae.graze_at(g.outward, a.pos, graze_r)
			if eaten > 0.0:
				Hunger.on_eat(a.forage, clampf(eaten * 0.25, 0.04, 0.30))
	if fish:
		a.hover_y = 0.0
		a.current_speed = speed if moving else 0.0
		a.swim_phase += dt * (11.0 if moving else 1.6)
	else:
		a.speed = speed if moving else 0.0
		a.tuck_amount = move_toward(a.tuck_amount,0.0,dt)
	return true


func _steer_snail(s: SnailAgent, dt: float, tidal: bool, mx: float, mz: float) -> void:
	# Keep the preferred heading separate from the instantaneous avoidance
	# force. Feeding the force back into the goal caused frame-rate-dependent spins.
	var heading := Vector2(sin(s.target_yaw),cos(s.target_yaw))
	var left := TIDAL_DROP_X + 0.14 if tidal and s.prefer_shallow else -mx
	var right := TIDAL_DROP_X - 0.14 if tidal and not s.prefer_shallow else mx
	var push := Vector2(
		smoothstep(0.0,0.13,left+0.13-s.pos.x)-smoothstep(0.0,0.13,s.pos.x-right+0.13),
		smoothstep(0.0,0.13,0.13-mz-s.pos.z)-smoothstep(0.0,0.13,s.pos.z-mz+0.13))
	push += _compute_obstacle_repulsion(s.pos,0.105)
	if push.length_squared() > 0.04 and heading.dot(push) < 0.0:
		# Select the nearer tangent once, then crawl along the obstacle.
		var normal := push.normalized()
		var tangent := normal.orthogonal()
		if tangent.dot(heading) < 0: tangent = -tangent
		heading = (tangent + normal*0.35).normalized()
		s.target_yaw = atan2(heading.x,heading.y)
	var steer := heading + push*1.4
	var error := angle_difference(s.yaw,atan2(steer.x,steer.y))
	if absf(error)>2.7 and absf(s.turn_rate)>0.05: error = signf(s.turn_rate)*absf(error)
	var desired := clampf(error*1.2,-0.48,0.48)
	s.turn_rate = move_toward(s.turn_rate,desired,dt*0.75)
	s.yaw = wrapf(s.yaw+s.turn_rate*dt,-PI,PI)


func _retreat_snail(s: SnailAgent, dt: float, water: float) -> void:
	var pace := s.base_speed*0.85
	s.is_paused = false
	s.turn_rate = 0.0
	s.tuck_amount = move_toward(s.tuck_amount,0.38 if s.pos.y > water-0.015 else 0.0,dt*0.65)
	if s.descent >= 0:
		_descend_shelf(s,dt,pace)
		return

	s.retry -= dt
	if s.route.is_empty() and s.retry <= 0:
		s.route = TidalRoutes.escape_path(_world,s.pos,true)
		s.retry = 3.0
	var here := Vector2(s.pos.x,s.pos.z)
	while s.route.size()>1 and here.distance_to(s.route[0]) < 0.047:
		s.route.remove_at(0)
	if s.route.is_empty():
		s.speed = 0.0
		_apply_surface_transform(s.root,s.pos,s.yaw,s.smooth_up,s.scale_factor)
		return
	var delta := s.route[0]-here
	var at_rim := s.route.size()==1 and delta.length() < 0.0002
	s.target_yaw = -PI/2 if at_rim else atan2(delta.x,delta.y)
	s.yaw = rotate_toward(s.yaw,s.target_yaw,dt*0.44)
	var alignment := maxf(0.0,cos(angle_difference(s.yaw,s.target_yaw)))
	s.speed = move_toward(s.speed,pace*alignment,s.base_speed*dt*1.6)
	var step := minf(delta.length(),s.speed*alignment*dt)
	var offset := Vector3(delta.x,0,delta.y).normalized()*step if not at_rim else Vector3.ZERO
	var next: Vector3 = _world.hardscape.slide(dt,s.pos,offset,0.05,true)
	if step>0.0 and not at_rim and next.distance_to(s.pos)<step*0.1:
		s.route.clear()
		return
	next.x = maxf(TIDAL_DROP_X,next.x)
	next.y = _world.habitat.sand_y(next.x,next.z)
	s.pos = next
	var up: Vector3 = _world.habitat.sand_normal(next.x,next.z)
	s.smooth_up = s.smooth_up.lerp(up,1.0-exp(-dt*6.0)).normalized()
	_apply_surface_transform(s.root,s.pos,s.yaw,s.smooth_up,s.scale_factor)
	if at_rim and alignment > 0.99999:
		s.descent = 0.0
		s.pos.x = TIDAL_DROP_X
		s.route.clear()


func _descend_shelf(s: SnailAgent, dt: float, pace: float) -> void:
	# Roll around the upper lip, crawl down the vertical pane, then round
	# the inside corner and continue far enough to clear the floor guard.
	var top: float = _world.habitat.sand_y(TIDAL_DROP_X,s.pos.z)
	var radius := 0.055*s.scale_factor
	var floor_y: float = _world.habitat.sand_y(TIDAL_DROP_X-radius,s.pos.z)
	var bend := PI*0.5*radius
	var foot := bend+top-floor_y-radius
	var flat := foot+bend
	s.speed = pace
	s.descent += pace*dt
	var d := s.descent
	var angle := 0.0
	if d < bend:
		angle = d/radius
		s.pos.x = TIDAL_DROP_X
		s.pos.y = top
	elif d < foot:
		angle = PI/2
		s.pos.y = top-(d-bend)
	elif d < flat:
		angle = (flat-d)/radius
		s.pos.x = TIDAL_DROP_X-radius*(1.0-sin(angle))
		s.pos.y = floor_y+radius*(1.0-cos(angle))
	else:
		s.pos.x = TIDAL_DROP_X-radius-(d-flat)
		s.pos.y = _world.habitat.sand_y(s.pos.x,s.pos.z)
	s.smooth_up = Vector3(-sin(angle),cos(angle),0)
	if d < bend:
		var up: Vector3 = _world.habitat.sand_normal(TIDAL_DROP_X,s.pos.z)
		s.smooth_up = up.lerp(Vector3.LEFT,d/bend).normalized()
	elif d >= flat:
		var up: Vector3 = _world.habitat.sand_normal(s.pos.x,s.pos.z)
		s.smooth_up = Vector3.UP.lerp(up,smoothstep(flat,flat+0.07,d)).normalized()
	var right := Vector3.BACK.slide(s.smooth_up).normalized()
	var forward := right.cross(s.smooth_up)
	s.root.transform = Transform3D(Basis(right,s.smooth_up,forward).scaled(Vector3.ONE*s.scale_factor),s.pos)
	if s.pos.x <= TIDAL_DROP_X-0.16:
		s.prefer_shallow = false
		s.retreating = false
		s.descent = -1.0
		s.yaw = -PI/2
		s.target_yaw = s.yaw
		s.move_timer = 6.0
		s.glass.wait = 18.0


func _step_snail(s: SnailAgent, dt: float, is_tidal: bool, water_y: float, half_x: float, half_z: float) -> void:
	s.anim_phase += dt * (2.6 if s.kind == "mystery_snail" else 2.2)

	var sand_y: float = _world.habitat.sand_y(s.pos.x,s.pos.z)
	var depth := water_y - sand_y
	if s.in_tidal != is_tidal:
		s.in_tidal = is_tidal
		if is_tidal: s.prefer_shallow = s.pos.x >= TIDAL_DROP_X
		s.pos.y = sand_y
		s.retry = 0.0
		s.retreating = false
		s.descent = -1.0
		s.route.clear()
		s.directed_active = false
		s.directed_route = {}
		s.shelf_arc.active = false
		if s.forage.is_empty():
			s.forage = ForageBrain.make_state(0)
		else:
			ForageBrain.reset_for_tank_switch(s.forage)
		s.smooth_up = _world.habitat.sand_normal(s.pos.x,s.pos.z)
	ForageBrain.tick(s.forage,dt)
	if s.directed_active and _step_directed_snail(s, dt, water_y):
		_animate_snail(s)
		return
	s.exposed = is_tidal and depth < (0.065 if s.exposed else 0.035)
	if is_tidal and s.prefer_shallow and not s.glass.active:
		var ebbing: bool = _world.habitat.ebbing
		if s.exposed or ebbing: s.retreating = true
		if s.retreating:
			if not s.forage.is_empty():
				ForageBrain.clear_goal(s.forage, "retreat")
			_retreat_snail(s,dt,water_y)
			_animate_snail(s)
			return
	if not s.glass.active and not s.exposed and _step_forage_snail(s, dt, is_tidal, water_y):
		_animate_snail(s)
		return
	if (s.glass.active or not s.exposed) and s.kind != "assassin_snail" and _step_glass(s,dt,is_tidal,water_y,half_x,half_z):
		_animate_snail(s)
		return
	var margin_x: float = half_x - 0.11
	var margin_z: float = half_z - 0.11
	s.tuck_amount = move_toward(s.tuck_amount,0.0,dt*0.85)
	if s.is_paused:
		s.pause_timer -= dt
		s.speed = move_toward(s.speed,0.0,s.base_speed*dt*1.8)
		s.turn_rate = move_toward(s.turn_rate,0.0,dt*0.9)
		if s.pause_timer <= 0.0:
			s.is_paused = false
			s.move_timer = _rng.randf_range(5.0,12.0)
			s.target_yaw = s.yaw + _rng.randf_range(-0.8,0.8)
	else:
		s.move_timer -= dt
		s.speed = move_toward(s.speed,s.base_speed,s.base_speed*dt*1.2)
		s.target_yaw += sin(s.anim_phase*0.19)*dt*0.10
		if s.move_timer <= 0.0:
			s.is_paused = true
			s.pause_timer = _rng.randf_range(2.0,5.5)
		_steer_snail(s,dt,is_tidal,margin_x,margin_z)

	var fwd := Vector2(sin(s.yaw), cos(s.yaw))
	s.pos = _world.hardscape.slide(dt,s.pos,Vector3(fwd.x,0,fwd.y)*s.speed*dt,0.055,true)
	s.pos.x = clampf(s.pos.x, -margin_x, margin_x)
	s.pos.z = clampf(s.pos.z, -margin_z, margin_z)

	if is_tidal:
		if s.prefer_shallow and s.pos.x < TIDAL_DROP_X + 0.14:
			s.pos.x = TIDAL_DROP_X + 0.14
		elif not s.prefer_shallow and s.pos.x > TIDAL_DROP_X - 0.14:
			s.pos.x = TIDAL_DROP_X - 0.14

	var new_sand_y: float = _world.habitat.sand_y(s.pos.x, s.pos.z)
	s.pos.y = maxf(lerpf(s.pos.y, new_sand_y, clampf(dt * 10.0, 0.0, 1.0)), new_sand_y)
	var target_up: Vector3 = _world.habitat.sand_normal(s.pos.x, s.pos.z)
	s.smooth_up = s.smooth_up.lerp(target_up, clampf(dt * 5.0, 0.0, 1.0)).normalized()

	_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)

	_animate_snail(s)


func _step_forage_snail(s: SnailAgent, dt: float, is_tidal: bool, water_y: float) -> bool:
	if s.forage.is_empty():
		s.forage = ForageBrain.make_state(0)
	var env: Habitat = _world.habitat
	var cap: Dictionary = Species.get_critter_profile(s.kind)
	var on_wall: bool = s.shelf_arc.active
	var desc_to_deep: bool = on_wall and s.shelf_arc.direction < 0
	var safety: Dictionary = ForageBrain.check_safety(env, s.pos, cap, on_wall, desc_to_deep)
	if bool(safety.get("danger", false)):
		if int(s.forage.get("goal_kind", ForageBrain.GoalKind.NONE)) == ForageBrain.GoalKind.FORAGE:
			ForageBrain.clear_goal(s.forage, String(safety.get("reason", "retreat")))
		if s.shelf_arc.active and s.shelf_arc.direction > 0:
			s.shelf_arc.reverse_to_deep()
			return _step_forage_snail_arc(s, env, dt, water_y, true)
		if not s.shelf_arc.active and env.zone_of_x(s.pos.x) == "shallow":
			s.prefer_shallow = true
			s.retreating = true
			return false
		return false

	var dec: Dictionary = ForageBrain.evaluate_forage(_world, s.forage, s.pos, cap, s.shelf_arc.active)
	var act: String = String(dec.get("action", "IDLE"))
	if act == "ABORT_SETTLE":
		if s.shelf_arc.active:
			return _step_forage_snail_arc(s, env, dt, water_y, false)
		return false
	if act == "ATE" or act == "EAT_WAIT":
		s.is_paused = true
		s.speed = move_toward(s.speed, 0.0, s.base_speed * dt * 3.0)
		s.turn_rate = 0.0
		var fpos: Vector3 = dec.get("food_pos", s.pos)
		var d2 := Vector2(fpos.x - s.pos.x, fpos.z - s.pos.z)
		if d2.length_squared() > 0.0001:
			s.target_yaw = atan2(d2.x, d2.y)
			s.yaw = rotate_toward(s.yaw, s.target_yaw, dt * 0.44)
		s.pos.y = env.sand_y(s.pos.x, s.pos.z)
		s.smooth_up = s.smooth_up.lerp(env.sand_normal(s.pos.x, s.pos.z), 1.0 - exp(-dt * 6.0)).normalized()
		_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)
		return true
	if act != "FOLLOW_ROUTE":
		return false

	if s.shelf_arc.active:
		return _step_forage_snail_arc(s, env, dt, water_y, false)

	var seg: Dictionary = ForageBrain.current_segment(s.forage)
	if seg.is_empty():
		return false
	var pace: float = s.base_speed * 0.95
	s.is_paused = false
	s.turn_rate = 0.0
	s.tuck_amount = move_toward(s.tuck_amount, 0.35 if s.pos.y > water_y - 0.015 else 0.0, dt * 0.65)
	var kind: String = String(seg.get("kind", ""))
	if kind == "FLOOR":
		var pts: PackedVector2Array = seg.get("points", PackedVector2Array())
		var wp_idx: int = int(s.forage.get("wp_idx", 0))
		var here := Vector2(s.pos.x, s.pos.z)
		while wp_idx < pts.size() - 1 and here.distance_to(pts[wp_idx]) < 0.045:
			wp_idx += 1
		s.forage["wp_idx"] = wp_idx
		if pts.is_empty() or (wp_idx >= pts.size() - 1 and here.distance_to(pts[pts.size() - 1]) < 0.03):
			ForageBrain.advance_segment(s.forage)
			return true
		var wp: Vector2 = pts[wp_idx]
		var delta := wp - here
		s.target_yaw = atan2(delta.x, delta.y)
		s.yaw = rotate_toward(s.yaw, s.target_yaw, dt * 0.44)
		var align := maxf(0.0, cos(angle_difference(s.yaw, s.target_yaw)))
		s.speed = move_toward(s.speed, pace * align, s.base_speed * dt * 1.8)
		var step_len := minf(delta.length(), s.speed * align * dt)
		var offset := Vector3(delta.x, 0.0, delta.y).normalized() * step_len if delta.length() > 0.0001 else Vector3.ZERO
		var next: Vector3 = _world.hardscape.slide(dt, s.pos, offset, 0.05, true)
		if is_tidal:
			if String(seg.get("zone", "")) == "shallow":
				next.x = maxf(TIDAL_DROP_X + 0.02, next.x)
			elif String(seg.get("zone", "")) == "deep":
				next.x = minf(TIDAL_DROP_X - 0.06, next.x)
		next.y = env.sand_y(next.x, next.z)
		s.pos = next
		s.smooth_up = s.smooth_up.lerp(env.sand_normal(next.x, next.z), 1.0 - exp(-dt * 6.0)).normalized()
		_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)
		return true
	if kind == "CLIMB_UP" or kind == "CLIMB_DOWN":
		var going_up := (kind == "CLIMB_UP")
		var gz: float = float(seg["z"])
		var deep_x: float = float(seg["deep_x"])
		var shallow_x: float = float(seg["shallow_x"])
		var entry_pt := Vector2(deep_x if going_up else shallow_x, gz)
		var here := Vector2(s.pos.x, s.pos.z)
		var to_entry := entry_pt - here
		if to_entry.length() > 0.0008:
			s.target_yaw = atan2(to_entry.x, to_entry.y)
			s.yaw = rotate_toward(s.yaw, s.target_yaw, dt * 0.44)
			var align := maxf(0.0, cos(angle_difference(s.yaw, s.target_yaw)))
			var step_len := minf(to_entry.length(), pace * align * dt)
			var next_xz := here + to_entry.normalized() * step_len
			s.pos = Vector3(next_xz.x, env.sand_y(next_xz.x, next_xz.y), next_xz.y)
			s.smooth_up = s.smooth_up.lerp(env.sand_normal(s.pos.x, s.pos.z), 1.0 - exp(-dt * 6.0)).normalized()
			_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)
			return true
		var want_yaw := PI * 0.5 if going_up else -PI * 0.5
		s.target_yaw = want_yaw
		s.yaw = rotate_toward(s.yaw, want_yaw, dt * 0.44)
		s.speed = 0.0
		_apply_surface_transform(s.root, s.pos, s.yaw, s.smooth_up, s.scale_factor)
		if absf(angle_difference(s.yaw, want_yaw)) < 0.015:
			s.pos = Vector3(entry_pt.x, env.deep_sand_y(entry_pt.x, entry_pt.y) if going_up else env.shallow_sand_y(entry_pt.x, entry_pt.y), entry_pt.y)
			s.shelf_arc.begin(
				env, gz, going_up,
				0.055 * s.scale_factor,
				absf(TIDAL_DROP_X - deep_x),
				absf(shallow_x - TIDAL_DROP_X),
				0.0, 1.0
			)
		return true
	return false


func _step_forage_snail_arc(s: SnailAgent, env: Habitat, dt: float, water_y: float, retreat_done: bool) -> bool:
	var pace: float = s.base_speed * 0.95
	s.tuck_amount = move_toward(s.tuck_amount, 0.35 if s.pos.y > water_y - 0.015 else 0.0, dt * 0.65)
	var res := s.shelf_arc.step_crawler(env, pace, dt, 0.44)
	s.pos = res.pos
	s.smooth_up = res.up
	s.speed = float(res.speed)
	s.yaw = float(res.yaw)
	s.target_yaw = s.yaw
	s.root.transform = Transform3D((res.basis as Basis).scaled(Vector3.ONE * s.scale_factor), s.pos)
	if bool(res.finished):
		s.prefer_shallow = bool(res.arrived_shallow)
		s.forage["crossed_shelf"] = true
		if retreat_done:
			ForageBrain.clear_goal(s.forage, "retreat_done")
		else:
			ForageBrain.advance_segment(s.forage)
	return true


func _animate_snail(s: SnailAgent) -> void:
	var ext: float = 1.0 - s.tuck_amount * 0.78
	var activity := 1.0 - s.tuck_amount
	var wave_l: float = sin(s.anim_phase * 1.35) * 0.28 * activity
	var wave_r: float = cos(s.anim_phase * 1.22 + 0.7) * 0.28 * activity
	var nod: float = sin(s.anim_phase * 0.9) * 0.14 * activity
	s.antenna_l.scale = Vector3(ext, ext, ext)
	s.antenna_r.scale = Vector3(ext, ext, ext)
	s.antenna_l.rotation = Vector3(-0.18 + nod, 0.42 + wave_l, 0.18)
	s.antenna_r.rotation = Vector3(-0.18 - nod, -0.42 + wave_r, -0.18)

	if s.siphon_mi != null:
		s.siphon_mi.scale = Vector3(ext, ext, ext)
		s.siphon_mi.rotation = Vector3(-0.22 + sin(s.anim_phase * 1.1) * 0.10 * activity, sin(s.anim_phase * 1.5) * 0.24 * activity, 0.0)

	var glide_rock: float = sin(s.anim_phase * 0.85) * 0.008 * (s.speed / maxf(s.base_speed, 0.001))
	s.shell_mi.rotation = Vector3(glide_rock, 0.0, glide_rock * 0.6)


func _step_pleco(p: PlecoAgent, dt: float, is_tidal: bool, water_y: float, half_x: float, half_z: float) -> void:
	ForageBrain.tick(p.forage,dt)
	p.flare_phase += dt * 0.9
	if _step_glass(p,dt,is_tidal,water_y,half_x,half_z):
		_animate_pleco(p,dt)
		return
	var margin_x: float = half_x - 0.18
	var margin_z: float = half_z - 0.16

	var sand_y: float = _world.habitat.sand_y(p.pos.x, p.pos.z)
	var shallow_ebbing: bool = false
	if is_tidal:
		var depth_here: float = water_y - sand_y
		if p.pos.x > TIDAL_DROP_X - 0.16 and depth_here < 0.24:
			shallow_ebbing = true

	if shallow_ebbing and p.state != "retreat":
		if not p.forage.is_empty():
			ForageBrain.clear_goal(p.forage, "retreat")
		p.state = "retreat"
		p.target_pos = Vector3(
			_rng.randf_range(-margin_x + 0.14, TIDAL_DROP_X - 0.34),
			0.0,
			_rng.randf_range(-margin_z + 0.14, margin_z - 0.14)
		)
		p.dart_speed = 0.34

	var foraging_pleco := false
	if p.state != "retreat":
		if p.forage.is_empty():
			p.forage = ForageBrain.make_state(0)
		var pcap: Dictionary = Species.get_critter_profile("pleco")
		var pdec: Dictionary = ForageBrain.evaluate_forage(_world, p.forage, p.pos, pcap, false)
		var pact: String = String(pdec.get("action", "IDLE"))
		if pact == "FOLLOW_ROUTE":
			foraging_pleco = true
			var pseg: Dictionary = ForageBrain.current_segment(p.forage)
			var pts: PackedVector2Array = pseg.get("points", PackedVector2Array()) if not pseg.is_empty() else PackedVector2Array()
			var tgt_pt: Vector3 = pdec.get("food_pos", p.pos)
			if not pts.is_empty():
				var wpi: int = int(p.forage.get("wp_idx", 0))
				var here_p := Vector2(p.pos.x, p.pos.z)
				while wpi < pts.size() - 1 and here_p.distance_to(pts[wpi]) < 0.08:
					wpi += 1
				p.forage["wp_idx"] = wpi
				var wp2: Vector2 = pts[wpi]
				tgt_pt = Vector3(wp2.x, _world.habitat.sand_y(wp2.x, wp2.y), wp2.y)
				if wpi >= pts.size() - 1 and here_p.distance_to(wp2) < 0.06:
					ForageBrain.advance_segment(p.forage)
			p.state = "dart"
			p.dart_speed = float(pcap.get("crawl_speed", 0.22))
			p.state_timer = 1.0
			p.target_pos = tgt_pt
		elif pact == "ATE" or pact == "EAT_WAIT":
			foraging_pleco = true
			p.state = "rest"
			p.state_timer = 1.2
			p.target_pos = pdec.get("food_pos", p.pos)

	if p.state == "rest":
		p.pos = _world.hardscape.slide(dt,p.pos,Vector3.ZERO,0.085,true)
		p.pos.x = clampf(p.pos.x,-margin_x,margin_x)
		p.pos.z = clampf(p.pos.z,-margin_z,margin_z)
		p.state_timer -= dt
		p.current_speed = lerpf(p.current_speed, 0.0, clampf(dt * 5.0, 0.0, 1.0))
		p.hover_y = lerpf(p.hover_y, 0.0, clampf(dt * 4.5, 0.0, 1.0))
		p.swim_phase += dt * 1.6

		if not foraging_pleco and p.state_timer <= 0.0:
			p.state = "dart"
			p.dart_speed = _rng.randf_range(0.22, 0.34)
			p.state_timer = _rng.randf_range(0.75, 1.65)
			p.target_pos = _pick_pleco_target(p.pos, is_tidal, water_y, margin_x, margin_z)
	else:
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
		p.pos = _world.hardscape.slide(dt,p.pos,Vector3(fwd.x,0,fwd.y)*p.current_speed*dt,0.085,true)
		p.pos.x = clampf(p.pos.x, -margin_x, margin_x)
		p.pos.z = clampf(p.pos.z, -margin_z, margin_z)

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

	var ground_y: float = _world.habitat.sand_y(p.pos.x, p.pos.z)
	var target_y: float = ground_y + p.hover_y
	if is_tidal:
		target_y = minf(target_y, water_y - 0.06)
		if p.pos.y < TIDAL_SHELF_Y + 0.04 and p.pos.x > TIDAL_DROP_X - 0.14:
			if p.state != "retreat":
				p.pos.x = minf(p.pos.x, TIDAL_DROP_X - 0.14)
				ground_y = _world.habitat.sand_y(p.pos.x, p.pos.z)
				target_y = ground_y + p.hover_y

	var y_lerp_rate: float = 4.2 if p.state == "retreat" else 7.5
	p.pos.y = maxf(lerpf(p.pos.y, target_y, clampf(dt * y_lerp_rate, 0.0, 1.0)), ground_y + 0.015)

	var target_up: Vector3 = _world.habitat.sand_normal(p.pos.x, p.pos.z)
	if p.state != "rest":
		target_up = target_up.lerp(Vector3.UP, 0.45).normalized()
	p.smooth_up = p.smooth_up.lerp(target_up, clampf(dt * 5.0, 0.0, 1.0)).normalized()

	var rest_bob: float = sin(p.flare_phase * 2.4) * 0.0014 if p.state == "rest" else 0.0
	_apply_surface_transform(p.root, p.pos + Vector3(0.0, rest_bob, 0.0), p.yaw, p.smooth_up, p.scale_factor)

	_animate_pleco(p,dt)


func _animate_pleco(p: PlecoAgent, dt: float) -> void:
	# Lift the lower lobe away from the glass as the belly settles.
	p.caudal_fin.rotation.x = 0.28 * (1.0 - clampf(p.smooth_up.y,0,1)) if p.glass.active else 0.0
	var dart_blend: float = clampf(p.current_speed / 0.24, 0.0, 1.0)
	var tail_amp: float = lerpf(0.06, 0.44, dart_blend)
	p.caudal_fin.rotation.y = sin(p.swim_phase) * tail_amp

	var sail_breathe: float = sin(p.flare_phase * 0.8) * 0.08
	var target_dorsal_pitch: float = lerpf(-0.04 + sail_breathe, -0.36, dart_blend)
	p.dorsal_fin.rotation.x = lerpf(p.dorsal_fin.rotation.x, target_dorsal_pitch, clampf(dt * 5.0, 0.0, 1.0))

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
			var shallow_depth: float = water_y - _world.habitat.sand_y(maxf(tx, TIDAL_DROP_X + 0.20), tz)
			if shallow_depth < 0.30 or _rng.randf() < 0.78:
				tx = clampf(tx, -margin_x + 0.10, TIDAL_DROP_X - 0.24)
			elif tx > TIDAL_DROP_X - 0.22 and tx < TIDAL_DROP_X + 0.22:
				tx = TIDAL_DROP_X - 0.26

		var cand: Vector3 = Vector3(tx, _world.habitat.sand_y(tx, tz), tz)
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
# 全新重构：真实 3D 腹足纲螺壳与纤细贴底螺体（斑马螺 / 黄金苹果螺 / 杀手螺）
# =============================================================================

# Shell profiles are authored in millimetres. The axial coordinate advances
# from the aperture side to the spire. One continuous skin carries the suture.
func _build_snail_shell_mesh(kind: String, det: bool) -> ArrayMesh:
	var buf := _SurfBuf.new()
	var cone := kind == "assassin_snail"
	var zebra := kind == "nerite_snail"
	var rows := (64 if det else 24) if cone else (52 if det else 22)
	var sides := 64 if det else 32
	var axis := Vector3(0.95, 0.29, -0.31).normalized()
	if cone: axis = Vector3(0.10, 0.55, -0.83).normalized()
	var across := axis.cross(Vector3.UP).normalized()
	var down := axis.cross(across)
	var grid: Array[PackedInt32Array] = []
	var lowest := 0
	for i in range(rows + 1):
		var t := float(i) / rows
		var row := PackedInt32Array()
		for j in (1 if i == 0 or i == rows else sides):
			var a := TAU * j / sides
			if zebra:
				# Let the meridians follow the stripes, including at low resolution.
				a -= 0.30 * sin(t * 8.0)
			var radial := down * sin(a) + across * cos(a)
			var p: Vector3
			var color: Color
			if cone:
				var step_phase := 4.8 * TAU * t + a
				var groove := pow(0.5 + 0.5 * cos(step_phase), 4.0)
				var radius := 16.5 * pow(1.0 - t, 0.86) * sqrt(1.0 - pow(1.0 - t, 13.0))
				radius *= 1.0 - 0.15 * groove + 0.019 * cos(16.0 * a + 5.0 * t)
				p = axis * (46.0 * t - 10.0) + radial * radius
				var band := smoothstep(-0.20, 0.20, sin(step_phase + 0.78))
				color = Color("311b26").lerp(Color("ffae24"), band)
				color = color.lerp(Color("ffdf74"), 0.48 * band * (1.0 - groove))
				color = color.darkened(0.42 * groove)
			else:
				var phi := (t - 0.5) * PI
				var r := cos(phi)
				var spiral := (1.0 - t) * TAU * (4.6 if zebra else 5.0) + a
				var strength := smoothstep(0.42, 0.68, t) * smoothstep(0.0, 0.08, r)
				var seam := pow(0.5 + 0.5 * cos(spiral), 3.0) * strength
				var axial := sin(phi) * (15.4 if zebra else 16.0)
				axial += (2.5 if zebra else 6.0) * smoothstep(0.55, 1.0, t)
				p = axis * axial + radial * r * (17.8 if zebra else 19.0)
				p *= 1.0 - (0.055 if zebra else 0.10) * seam
				if zebra:
					p.y *= 0.80
					var stripe := 8.0 * (a + 0.30 * sin(t * 8.0))
					var ink := smoothstep(-0.22, 0.14, cos(stripe) + 0.06)
					color = Color("ffa929").lerp(Color("090e1d"), ink)
					color = color.lerp(Color("17101f"), smoothstep(0.57, 0.85, absf(2*t - 1)))
				else:
					var amber := 0.5 + 0.5 * cos(spiral + 1.6)
					color = Color("e36b09").lerp(Color("ffdc4b"), 0.54 + 0.45 * amber)
					color = color.lerp(Color("fff2a3"), 0.38 * smoothstep(0.76, 1.0, amber))
				color = color.lerp(Color("732710") if not zebra else Color("e89a29"), seam * 0.88)
			color = color.darkened(0.27 * smoothstep(4.0, 15.0, -p.y))
			var index := buf.add_vert(p * 0.001, color)
			if buf.verts[index].y < buf.verts[lowest].y: lowest = index
			row.append(index)
		grid.append(row)
	CritterSurface.close_latitudes(buf, grid)
	# Centre the shell laterally, keeping a real contact vertex at the pivot.
	var contact := buf.verts[lowest]
	for i in buf.verts.size():
		buf.verts[i] -= contact
	var am := ArrayMesh.new()
	am.set_meta("contact_xz", Vector3(contact.x, 0, contact.z))
	buf.commit_to_mesh(am)
	return am


func _snail_skin(kind: String) -> Color:
	if kind == "nerite_snail": return Color("36717a")
	if kind == "assassin_snail": return Color("92634c")
	return Color("ffb06c")


func _build_snail_body_mesh(kind: String, det: bool) -> ArrayMesh:
	var buf := _SurfBuf.new()
	var skin := _snail_skin(kind)
	var cream := Color("ffe1a1") if kind != "nerite_snail" else Color("9ddcbd")
	var sides := 32 if det else 12
	var rows := 30 if det else 14
	var grid: Array[PackedInt32Array] = []
	# A broad trailing sole with a rolled, contrasting edge.
	for i in range(rows + 1):
		var u := float(i) / rows
		var row := PackedInt32Array()
		var width := pow(maxf(0, sin(PI * u)), 0.60) * (9.0 + 5.5 * u)
		var z := lerpf(-27, 29, u)
		for j in (1 if i == 0 or i == rows else sides):
			var a := TAU * j / sides
			var y := sin(a)
			var frill := (1.0 + 0.035 * cos(u * 39.0)) * (1.0 - 0.21 * y)
			var p := Vector3(width * cos(a) * frill, 0.3 + width * pow(0.5 + 0.5 * y, 1.4) * 0.88, z)
			var color := cream.lerp(skin, smoothstep(-0.26, 0.35, y))
			row.append(buf.add_vert(p * 0.001, color))
		grid.append(row)
	CritterSurface.close_latitudes(buf, grid)
	# Loft the mantle, neck and rounded face as a single surface.
	grid.clear()
	var sections := 44 if det else 20
	for i in range(sections + 1):
		var t := float(i) / sections
		var z := 6.0 - 23.0 * cos(PI * t)
		var head := exp(-pow((z - 20.0) / 7.6, 2.0))
		var mantle := exp(-pow((z + 1.0) / 12.0, 2.0))
		var taper := sqrt(clampf(minf((z+17.0)/11.0, (29.0-z)/8.0), 0, 1))
		var rx := (7.6 + 2.6 * head + 4.0 * mantle) * taper
		var ry := (5.0 + 3.0 * head + 2.5 * mantle) * taper
		var center_y := 7.1 + 2.4 * head + 1.0 * mantle
		var row := PackedInt32Array()
		for j in (1 if i == 0 or i == sections else sides):
			var a := TAU * j / sides
			var y := sin(a)
			var p := Vector3(rx*cos(a), center_y + ry*y, z)
			var color := skin.lerp(cream, 0.68 * (1.0 - smoothstep(-0.72, 0.15, y)))
			color = color.darkened(0.30 * mantle * smoothstep(0.0, 0.85, y))
			row.append(buf.add_vert(p * 0.001, color))
		grid.append(row)
	# This loft runs along +Z, so longitude starts on +X towards +Y.
	CritterSurface.close_latitudes(buf, grid)
	for side in [-1.0, 1.0]:
		var spot := Color("ffc38a") if kind != "mystery_snail" else Color("ff7754")
		_append_ellipsoid_buf(buf, Vector3(side * 6.5, 8.6, 24.9)*0.001,
			Vector3(1.55, 0.74, 1.05)*0.001, spot, spot, 5, 8)
	var mouth := Color("412127")
	_append_chain_tube_buf(buf, [Vector3(-1.45,8.7,28.60)*0.001,Vector3(0,8.1,28.92)*0.001,
		Vector3(1.45,8.7,28.60)*0.001], [0.00019,0.00026,0.00019],
		[mouth,mouth,mouth], 6, true, true)
	var am := ArrayMesh.new()
	buf.commit_to_mesh(am)
	return am


func _build_snail_eyes_mesh(_kind: String, det: bool) -> ArrayMesh:
	var buf := _SurfBuf.new()
	for side in [-1.0, 1.0]:
		var center := Vector3(side * 5.10, 11.4, 25.55) * 0.001
		var look := Vector3(side * 0.45, 0.20, 0.9).normalized()
		_append_glossy_eye_buf(buf, center, 0.00215, Color("25172a"), Color("090817"),
			10 if det else 6, 16 if det else 10, look)
	var am := ArrayMesh.new()
	buf.commit_to_mesh(am)
	return am


func _build_snail_antenna_mesh(kind: String, det: bool) -> ArrayMesh:
	var buf := _SurfBuf.new()
	var skin := _snail_skin(kind)
	var tip := Color("ffce64") if kind != "mystery_snail" else Color("fff2ae")
	var length := 17.0 if kind == "mystery_snail" else 12.0
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var cols: Array[Color] = []
	var steps := 10 if det else 5
	for i in range(steps + 1):
		var t := float(i) / steps
		pts.append(Vector3(0, 9.0 * sin(t * 1.85), length * pow(t, 1.38)) * 0.001)
		radii.append(lerpf(0.00165, 0.00062, t))
		cols.append(skin.lerp(tip, t*t))
	_append_chain_tube_buf(buf, pts, radii, cols, 9 if det else 5, true, true)
	_append_ellipsoid_buf(buf, pts.back(), Vector3.ONE * 0.00128, tip, tip.lightened(0.3), 6 if det else 4, 10 if det else 6)
	var am := ArrayMesh.new()
	buf.commit_to_mesh(am)
	return am


func _build_assassin_siphon_mesh(det: bool) -> ArrayMesh:
	var buf := _SurfBuf.new()
	var skin := _snail_skin("assassin_snail")
	_append_chain_tube_buf(buf, [Vector3.ZERO, Vector3(-0.003,0.003,0.004), Vector3(-0.004,0.005,0.010),
		Vector3(-0.004,0.005,0.012), Vector3(-0.004,0.005,0.0125)],
		[0.0021,0.0018,0.00125,0.0015,0.0011],
		[skin,skin,Color("633624"),Color("f4ba56"),Color("321f21")], 10 if det else 6,true,true)
	var am := ArrayMesh.new()
	buf.commit_to_mesh(am)
	return am


# =============================================================================
# 高精度三材质胡子异形构造器 (Bristlenose Pleco)
# =============================================================================

func _build_pleco_body_mesh(det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()

	var segs_z: int = 34 if det else 12
	var segs_a: int = 24 if det else 10
	var half_len: float = 0.090

	var dark_armor := Color(0.14, 0.11, 0.085)
	var warm_olive := Color(0.32, 0.25, 0.16)
	var gold_spot := Color(0.84, 0.68, 0.34)
	var belly_col := Color(0.54, 0.48, 0.38)

	var grid: Array[PackedInt32Array] = []
	for i: int in range(segs_z + 1):
		var u: float = float(i) / float(segs_z) # 0=尾柄(-Z), 1=吻端(+Z)
		var z: float = lerpf(-half_len * 0.84, half_len * 0.94, u)
		# 甲鲶流线扁阔轮廓：宽扁圆盾头部 -> 饱满躯干 -> 修长扁平尾柄
		var width: float = 0.035 * pow(sin(clampf(u, 0.0, 1.0) * PI), 0.58) * lerpf(0.34, 1.24, smoothstep(0.05, 0.72, u))
		var height: float = 0.029 * pow(sin(clampf(u, 0.0, 1.0) * PI), 0.65) * lerpf(0.42, 1.14, smoothstep(0.15, 0.66, u))
		if u > 0.82:
			var t_snout: float = (u - 0.82) / 0.18
			width *= cos(t_snout * PI * 0.48)
			height *= lerpf(1.0, 0.32, t_snout)
		width = maxf(width, 0.0018)
		height = maxf(height, 0.0018)

		var row := PackedInt32Array()
		row.resize(segs_a)
		for j: int in range(segs_a):
			var a: float = float(j) / float(segs_a) * TAU
			var ca: float = cos(a)
			var sa: float = sin(a)

			# 平贴底砂的腹部 + 轻微骨板背脊与侧棱
			var scute_ridge: float = 1.0 + (0.045 if det else 0.015) * (cos(a * 4.0) * 0.5 + 0.5) * smoothstep(0.0, 0.4, sa) * smoothstep(0.15, 0.65, u)
			var x: float = ca * width * scute_ridge
			var y: float
			if sa >= 0.0:
				y = 0.004 + pow(sa, 0.82) * height * scute_ridge
			else:
				y = maxf(0.0006, 0.004 + sa * 0.0032)

			var col: Color
			if sa < -0.15:
				col = belly_col
			else:
				var mix_v: float = clampf(sa, 0.0, 1.0)
				col = warm_olive.lerp(dark_armor, mix_v * 0.78)
				# 精细豹纹/珍珠斑点（胡子异形标志性暖金圆斑）
				var spot_a: float = sin(u * 42.0 + ca * 5.2) * cos(a * 8.0 + u * 18.0)
				var spot_b: float = sin(u * 26.0 - a * 5.0)
				if spot_a > 0.56 or (spot_b > 0.76 and u > 0.55):
					col = col.lerp(gold_spot, 0.72)

			row[j] = buf.add_vert(Vector3(x, y, z), col)
		grid.append(row)

	for i: int in range(segs_z):
		var r0: PackedInt32Array = grid[i]
		var r1: PackedInt32Array = grid[i + 1]
		for j: int in range(segs_a):
			var jn: int = (j + 1) % segs_a
			buf.add_quad(r0[j], r1[j], r1[jn], r0[jn])

	# 封闭前后两端
	var tail_c: int = buf.add_vert(Vector3(0.0, 0.008, -half_len * 0.85), dark_armor)
	var snout_c: int = buf.add_vert(Vector3(0.0, 0.005, half_len * 0.95), dark_armor)
	for j: int in range(segs_a):
		var jn: int = (j + 1) % segs_a
		buf.add_tri(tail_c, grid[0][j], grid[0][jn])
		buf.add_tri(snout_c, grid[segs_z][jn], grid[segs_z][j])

	# 1. 腹面圆润吸盘唇口 (Ventral sucker disc)
	_append_ellipsoid_buf(
		buf,
		Vector3(0.0, 0.0022, 0.056),
		Vector3(0.013, 0.0024, 0.011),
		Color(0.68, 0.60, 0.48),
		Color(0.54, 0.46, 0.36),
		5 if det else 3,
		12 if det else 6
	)

	# 2. 招牌分叉肉质吻须群 (Bristlenose snout tentacles — 柔性弯曲圆柱，非四面体刺)
	var bristle_count: int = 9 if det else 5
	for bi: int in range(bristle_count):
		var t: float = float(bi) / float(bristle_count - 1) - 0.5
		var ang: float = t * 1.65
		var bx: float = sin(ang) * 0.023
		var bz: float = 0.068 + cos(ang) * 0.016
		var b_len: float = (0.013 - absf(t) * 0.006)
		var p0 := Vector3(bx, 0.0075, bz)
		var p1 := Vector3(bx + sin(ang) * b_len * 0.62, 0.011 + (0.003 if bi % 2 == 0 else 0.001), bz + cos(ang) * b_len * 0.62)
		var p2 := Vector3(bx + sin(ang) * b_len, 0.0145, bz + cos(ang) * b_len)
		_append_chain_tube_buf(
			buf,
			[p0, p1, p2],
			[0.0016, 0.0011, 0.00045],
			[warm_olive, gold_spot.lerp(warm_olive, 0.45), gold_spot],
			6 if det else 4,
			true,
			true
		)
		# 精细档在中央触须上增加 Y 形小分叉！
		if det and absf(t) < 0.30:
			var p_fork := p1 + Vector3(sin(ang + 0.35) * 0.0055, 0.0045, cos(ang + 0.35) * 0.0045)
			_append_chain_tube_buf(buf, [p1, p_fork], [0.0009, 0.00035], [warm_olive.lightened(0.15), gold_spot], 5, false, true)

	# 3. 背部后方小脂鳍 (Adipose fin)
	_append_ellipsoid_buf(
		buf,
		Vector3(0.0, 0.0165, -0.044),
		Vector3(0.0022, 0.0065, 0.0095),
		dark_armor,
		warm_olive,
		5 if det else 3,
		8 if det else 5
	)

	buf.commit_to_mesh(am)
	return am


func _build_pleco_eyes_mesh(det: bool) -> ArrayMesh:
	# 3D 立体高光琥珀金环 Ω 瞳孔眼（告别 8 面体菱形假眼）
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var rings: int = 10 if det else 5
	var segs: int = 14 if det else 8
	for side_x: float in [-1.0, 1.0]:
		var center := Vector3(side_x * 0.0195, 0.0205, 0.047)
		_append_glossy_eye_buf(
			buf,
			center,
			0.0052,
			Color(0.95, 0.76, 0.24),
			Color(0.03, 0.02, 0.02),
			rings,
			segs,
			Vector3(side_x * 0.75, 0.42, 0.50).normalized()
		)
	buf.commit_to_mesh(am)
	return am


func _build_pleco_dorsal_fin_mesh(det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var segs_u: int = 14 if det else 6
	var segs_v: int = 7 if det else 3
	var dark_c := Color(0.16, 0.12, 0.09, 0.90)
	var spot_c := Color(0.86, 0.68, 0.34, 0.84)
	var edge_c := Color(0.68, 0.54, 0.30, 0.68)

	var grid: Array[PackedInt32Array] = []
	for i: int in range(segs_u + 1):
		var u: float = float(i) / float(segs_u)
		var z_base: float = lerpf(0.022, -0.036, u)
		var sail_h: float = lerpf(0.048, 0.020, pow(u, 0.80)) * (0.94 + 0.06 * sin(u * PI))
		var row := PackedInt32Array()
		row.resize(segs_v + 1)
		for j: int in range(segs_v + 1):
			var v: float = float(j) / float(segs_v)
			var z: float = z_base - v * (0.014 + 0.012 * u)
			var y: float = v * sail_h
			var wave_x: float = sin(u * 20.0) * 0.0009 * v
			var ray_band: float = 0.5 + 0.5 * sin(u * 30.0) * cos(v * 14.0)
			var col: Color = dark_c.lerp(spot_c, smoothstep(0.55, 0.85, ray_band) * 0.75).lerp(edge_c, smoothstep(0.72, 1.0, v) * 0.55)
			row[j] = buf.add_vert(Vector3(wave_x, y, z), col)
		grid.append(row)

	for i: int in range(segs_u):
		for j: int in range(segs_v):
			buf.add_quad(grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])

	buf.commit_to_mesh(am)
	return am


func _build_pleco_pectoral_fin_mesh(side: float, det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var segs_u: int = 10 if det else 5
	var segs_v: int = 6 if det else 3
	var dark_c := Color(0.18, 0.14, 0.10, 0.90)
	var spot_c := Color(0.84, 0.66, 0.32, 0.80)

	var grid: Array[PackedInt32Array] = []
	for i: int in range(segs_u + 1):
		var u: float = float(i) / float(segs_u)
		var row := PackedInt32Array()
		row.resize(segs_v + 1)
		for j: int in range(segs_v + 1):
			var v: float = float(j) / float(segs_v)
			var span: float = 0.044 * (0.72 + 0.28 * sin(u * PI))
			var x: float = side * v * span
			var z: float = lerpf(0.014, -0.028, u) - v * 0.022
			var y: float = -v * 0.0045 + sin(u * PI) * 0.002 * v
			var ray: float = smoothstep(0.45, 0.80, 0.5 + 0.5 * sin(u * 24.0) * cos(v * 12.0))
			var col: Color = dark_c.lerp(spot_c, ray * 0.65)
			col.a = lerpf(0.92, 0.62, v)
			row[j] = buf.add_vert(Vector3(x, y, z), col)
		grid.append(row)

	for i: int in range(segs_u):
		for j: int in range(segs_v):
			buf.add_quad(grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])

	buf.commit_to_mesh(am)
	return am


func _build_pleco_caudal_fin_mesh(det: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var buf := _SurfBuf.new()
	var segs_u: int = 10 if det else 5
	var segs_v: int = 10 if det else 5
	var dark_c := Color(0.16, 0.12, 0.09, 0.92)
	var spot_c := Color(0.88, 0.70, 0.36, 0.80)

	var grid: Array[PackedInt32Array] = []
	for i: int in range(segs_u + 1):
		var u: float = float(i) / float(segs_u) # 0=尾柄根部, 1=新月尾尖
		var row := PackedInt32Array()
		row.resize(segs_v + 1)
		for j: int in range(segs_v + 1):
			var v: float = float(j) / float(segs_v) * 2.0 - 1.0 # -1下叶, +1上叶
			var lunate_cut: float = 0.010 * (1.0 - v * v) * u
			var z: float = -u * 0.044 + lunate_cut
			var y: float = v * lerpf(0.006, 0.025, pow(u, 0.75)) + 0.003 * u
			var x: float = sin(v * 6.0) * 0.0008 * u
			var bar: float = smoothstep(0.45, 0.85, 0.5 + 0.5 * sin(u * 22.0) * cos(v * 10.0))
			var col: Color = dark_c.lerp(spot_c, bar * 0.70)
			col.a = lerpf(0.92, 0.62, u)
			row[j] = buf.add_vert(Vector3(x, y, z), col)
		grid.append(row)

	for i: int in range(segs_u):
		for j: int in range(segs_v):
			buf.add_quad(grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])

	buf.commit_to_mesh(am)
	return am


# =============================================================================
# 通用索引几何辅助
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
			if si > 0 and (ri == 0 or ri == rings):
				break
			var th: float = TAU * float(si) / float(segs)
			var p: Vector3 = center + radii * Vector3(cos(phi) * sin(th), sin(phi), cos(phi) * cos(th))
			row[si] = buf.add_vert(p, c)
		grid.append(row)

	CritterSurface.close_latitudes(buf, grid)


func _append_glossy_eye_buf(
	buf: _SurfBuf,
	center: Vector3,
	r: float,
	iris_col: Color,
	pupil_col: Color,
	rings: int,
	segs: int,
	look_dir: Vector3 = Vector3(0.0, 0.25, 0.97)
) -> void:
	var look_n: Vector3 = look_dir.normalized()
	var spec_n: Vector3 = (look_n + Vector3(0.28, 0.58, 0.20)).normalized()
	var grid: Array[PackedInt32Array] = []
	for ri: int in range(rings + 1):
		var v: float = float(ri) / float(rings)
		var phi: float = PI * (v - 0.5)
		var row := PackedInt32Array()
		row.resize(segs)
		for si: int in range(segs):
			if si > 0 and (ri == 0 or ri == rings):
				break
			var th: float = TAU * float(si) / float(segs)
			var d := Vector3(cos(phi) * sin(th), sin(phi), cos(phi) * cos(th))
			var p: Vector3 = center + d * r
			var ld: float = d.dot(look_n)
			var sd: float = d.dot(spec_n)
			var c: Color = iris_col.darkened(clampf((0.45 - ld) * 0.40, 0.0, 0.35))
			if ld > 0.76:
				c = c.lerp(pupil_col, smoothstep(0.76, 0.88, ld))
			if sd > 0.92:
				c = c.lerp(Color(0.98, 1.0, 1.0), smoothstep(0.92, 0.97, sd))
			row[si] = buf.add_vert(p, c)
		grid.append(row)

	CritterSurface.close_latitudes(buf, grid)
