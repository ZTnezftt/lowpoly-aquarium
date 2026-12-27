extends Node3D
class_name FishingRod

# =============================================================================
# Stylized Physics Fishing Rod & Line (风格化物理钓竿与鱼线)
# - 2.25 m metric fishing rod: cork grip, spinning reel (animated crank),
#   12 tapered flexible blank segments, 5 metallic line guide rings
# - Non-linear elastic cantilever beam bend (constant arc length under C-curve)
# - 18-node Verlet physics fishing line with camera-facing ImmediateMesh ribbon
#   (silver-white -> amber -> coral-red tension glow + strum vibration)
# - Balsa bobber buoyancy, bite tells, cast charge ring & 8-state fish fight
# =============================================================================

const CreekTerrain = preload("res://scripts/creek/creek_terrain.gd")

enum RodState { IDLE, CHARGING, CASTING, WAITING, NIBBLE, BITE, FIGHTING, LANDING }
enum FishBehavior { RUN, DART_LEFT, DART_RIGHT, TIRED }

signal water_ripple(world_pos: Vector3, amplitude: float)
signal bite_started(fish_entry: Dictionary)
signal fish_landed(fish_entry: Dictionary)
signal line_snapped(fish_entry: Dictionary)
signal state_changed(new_state: int)

const N_SEG := 12
const SEG_LEN := 0.166 # 12 * 0.166 = 1.992 m blank (+ 0.26 m handle = ~2.25 m total)
const BLANK_START_Z := -0.18 # start of blank relative to hand grip origin
const N_LINE := 18
const MIN_CAST_DIST := 1.55
const MAX_CAST_DIST := 5.85

# Spring-damper cantilever physics
const SPRING_K := 190.0
const SPRING_DAMP := 14.5

var state: int = RodState.IDLE
var state_t := 0.0
var charge_ratio := 0.0
var is_reeling := false

# Live fight telemetry (read by HUD & tests)
var line_tension := 0.0
var line_length := 2.4
var initial_line_length := 2.4
var fish_stamina := 4.0
var fish_max_stamina := 4.0
var fish_behavior: int = FishBehavior.TIRED
var counter_steer_active := false
var hooked_fish: Dictionary = {}
var bobber_pos := Vector3.ZERO
var cast_target := Vector3.ZERO

# Internal nodes
var _butt_root := Node3D.new()
var _reel_crank := Node3D.new()
var _reel_eye := Node3D.new()
var _seg_nodes: Array[Node3D] = []
var _guide_nodes: Array[Node3D] = []
var _tip_marker := Node3D.new()
var _bobber_root := Node3D.new()
var _bait_mi: MeshInstance3D
var _target_ring: MeshInstance3D
var _line_mi := MeshInstance3D.new()
var _line_mesh := ImmediateMesh.new()
var _line_mat := StandardMaterial3D.new()

# Cantilever bending state (rod-local XY perpendicular load)
var _tip_load := Vector2.ZERO
var _tip_vel := Vector2.ZERO
var _prev_butt_pos := Vector3.ZERO
var _prev_butt_vel := Vector3.ZERO
var _straight_tip_world := Vector3.ZERO
var _has_prev_butt := false
var _last_bend_angle := Vector2.ZERO

# Verlet fishing line state
var _line_pts := PackedVector3Array()
var _line_prev := PackedVector3Array()

# Bobber, casting & fighting dynamics
var _cast_origin := Vector3.ZERO
var _cast_dur := 0.36
var _bobber_vel_y := 0.0
var _nibble_left := 2
var _nibble_cd := 0.5
var _behavior_t := 1.0
var _overload_t := 0.0
var _ripple_t := 0.0
var _land_start := Vector3.ZERO
var _fish_strength := 0.65
var _fish_speed := 1.65
var _fish_run_dur := 1.25
var _fight_pos := Vector3.ZERO
var _fight_vel := Vector3.ZERO
var _fight_yaw := 0.0
var _clock := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 20261229
	_build_rod_geometry()
	_build_bobber_and_ring()
	_build_line_renderer()
	_init_verlet_line(Vector3.ZERO)


func _build_rod_geometry() -> void:
	add_child(_butt_root)

	var cork_mat := StandardMaterial3D.new()
	cork_mat.albedo_color = Color("c99e63")
	cork_mat.roughness = 0.86

	var seat_mat := StandardMaterial3D.new()
	seat_mat.albedo_color = Color("1f424a")
	seat_mat.roughness = 0.36
	seat_mat.metallic = 0.45

	var blank_a := StandardMaterial3D.new()
	blank_a.albedo_color = Color("6b4f32")
	blank_a.roughness = 0.42
	blank_a.metallic = 0.14

	var blank_b := StandardMaterial3D.new()
	blank_b.albedo_color = Color("82623f")
	blank_b.roughness = 0.42
	blank_b.metallic = 0.14

	var wrap_mat := StandardMaterial3D.new()
	wrap_mat.albedo_color = Color("2b5a58")
	wrap_mat.roughness = 0.38

	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = Color("cfd7da")
	metal_mat.roughness = 0.28
	metal_mat.metallic = 0.80

	# Cork handle extending behind hand (+Z = +0.08) to reel seat (-Z = -0.18)
	var cork_m := CylinderMesh.new()
	cork_m.top_radius = 0.015
	cork_m.bottom_radius = 0.016
	cork_m.height = 0.26
	cork_m.radial_segments = 10
	var cork := MeshInstance3D.new()
	cork.mesh = cork_m
	cork.material_override = cork_mat
	cork.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	cork.position = Vector3(0.0, 0.0, -0.04)
	_butt_root.add_child(cork)

	# Dark teal reel seat collar
	var seat_m := CylinderMesh.new()
	seat_m.top_radius = 0.017
	seat_m.bottom_radius = 0.017
	seat_m.height = 0.065
	seat_m.radial_segments = 10
	var seat := MeshInstance3D.new()
	seat.mesh = seat_m
	seat.material_override = seat_mat
	seat.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	seat.position = Vector3(0.0, 0.0, -0.09)
	_butt_root.add_child(seat)

	# Stylized spinning reel hung beneath the seat (-Y)
	var reel_grp := Node3D.new()
	reel_grp.position = Vector3(0.0, -0.052, -0.095)
	_butt_root.add_child(reel_grp)

	var stem_m := BoxMesh.new()
	stem_m.size = Vector3(0.014, 0.045, 0.020)
	var stem := MeshInstance3D.new()
	stem.mesh = stem_m
	stem.material_override = seat_mat
	stem.position = Vector3(0.0, 0.028, 0.0)
	reel_grp.add_child(stem)

	var body_m := SphereMesh.new()
	body_m.radius = 0.028
	body_m.height = 0.054
	body_m.radial_segments = 10
	body_m.rings = 6
	var rbody := MeshInstance3D.new()
	rbody.mesh = body_m
	rbody.material_override = seat_mat
	reel_grp.add_child(rbody)

	var spool_m := CylinderMesh.new()
	spool_m.top_radius = 0.024
	spool_m.bottom_radius = 0.026
	spool_m.height = 0.040
	spool_m.radial_segments = 12
	var spool := MeshInstance3D.new()
	spool.mesh = spool_m
	spool.material_override = metal_mat
	spool.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	spool.position = Vector3(0.0, 0.002, -0.032)
	reel_grp.add_child(spool)

	_reel_eye.position = Vector3(0.0, -0.026, -0.052)
	reel_grp.add_child(_reel_eye)

	# Animated reel crank handle
	_reel_crank.position = Vector3(0.032, 0.0, 0.0)
	reel_grp.add_child(_reel_crank)
	var arm_m := BoxMesh.new()
	arm_m.size = Vector3(0.008, 0.052, 0.010)
	var arm := MeshInstance3D.new()
	arm.mesh = arm_m
	arm.material_override = metal_mat
	arm.position = Vector3(0.006, 0.022, 0.0)
	_reel_crank.add_child(arm)
	var knob_m := CylinderMesh.new()
	knob_m.top_radius = 0.009
	knob_m.bottom_radius = 0.009
	knob_m.height = 0.028
	knob_m.radial_segments = 8
	var knob := MeshInstance3D.new()
	knob.mesh = knob_m
	knob.material_override = cork_mat
	knob.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	knob.position = Vector3(0.020, 0.046, 0.0)
	_reel_crank.add_child(knob)

	# 12 tapered flexible blank segments arranged sequentially from _butt_root
	_seg_nodes.clear()
	_guide_nodes.clear()
	var guide_indices := [2, 4, 6, 8, 11]
	for i in range(N_SEG):
		var seg_root := Node3D.new()
		seg_root.name = "RodSeg_%d" % i
		add_child(seg_root)

		var t0 := float(i) / float(N_SEG)
		var t1 := float(i + 1) / float(N_SEG)
		var r_bot := lerpf(0.0108, 0.0028, pow(t0, 0.85))
		var r_top := lerpf(0.0108, 0.0023, pow(t1, 0.85))
		var seg_m := CylinderMesh.new()
		seg_m.top_radius = r_top
		seg_m.bottom_radius = r_bot
		seg_m.height = SEG_LEN * 1.03
		seg_m.radial_segments = 8
		var seg_mi := MeshInstance3D.new()
		seg_mi.mesh = seg_m
		seg_mi.material_override = blank_a if (i % 2 == 0) else blank_b
		seg_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		seg_mi.position = Vector3(0.0, 0.0, -SEG_LEN * 0.5)
		seg_root.add_child(seg_mi)

		# Subtle dark teal node ferrule wrap
		var wrap_m := CylinderMesh.new()
		wrap_m.top_radius = r_bot * 1.24
		wrap_m.bottom_radius = r_bot * 1.24
		wrap_m.height = 0.016
		wrap_m.radial_segments = 8
		var wrap_mi := MeshInstance3D.new()
		wrap_mi.mesh = wrap_m
		wrap_mi.material_override = wrap_mat
		wrap_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		wrap_mi.position = Vector3(0.0, 0.0, -0.008)
		seg_root.add_child(wrap_mi)

		if i in guide_indices:
			var gr := lerpf(0.017, 0.007, t1)
			var gm := TorusMesh.new()
			gm.inner_radius = gr * 0.72
			gm.outer_radius = gr
			gm.rings = 10
			gm.ring_segments = 6
			var g_mi := MeshInstance3D.new()
			g_mi.mesh = gm
			g_mi.material_override = metal_mat
			g_mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
			g_mi.position = Vector3(0.0, -(gr + r_top * 0.75), -SEG_LEN)
			seg_root.add_child(g_mi)
			_guide_nodes.append(g_mi)

		_seg_nodes.append(seg_root)

	# Tip marker sits strictly at the distal end of the final segment
	_tip_marker.position = Vector3(0.0, -0.004, -SEG_LEN)
	_seg_nodes[N_SEG - 1].add_child(_tip_marker)


func _build_bobber_and_ring() -> void:
	# Stylized balsa wood bobber (0.048 m diameter, bright coral-red top / warm cream bottom)
	add_child(_bobber_root)
	var red_mat := StandardMaterial3D.new()
	red_mat.albedo_color = Color("f05b4d")
	red_mat.roughness = 0.28
	red_mat.emission_enabled = true
	red_mat.emission = Color("f05b4d")
	red_mat.emission_energy_multiplier = 0.22

	var cream_mat := StandardMaterial3D.new()
	cream_mat.albedo_color = Color("f8f2e4")
	cream_mat.roughness = 0.34

	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = Color("ffd94a")
	tip_mat.emission_enabled = true
	tip_mat.emission = Color("ffd94a")
	tip_mat.emission_energy_multiplier = 0.45

	var bot_m := SphereMesh.new()
	bot_m.radius = 0.026
	bot_m.height = 0.052
	bot_m.radial_segments = 12
	bot_m.rings = 6
	var bot_mi := MeshInstance3D.new()
	bot_mi.mesh = bot_m
	bot_mi.material_override = cream_mat
	bot_mi.position.y = -0.006
	_bobber_root.add_child(bot_mi)

	var top_m := SphereMesh.new()
	top_m.radius = 0.027
	top_m.height = 0.032
	top_m.radial_segments = 12
	top_m.rings = 5
	var top_mi := MeshInstance3D.new()
	top_mi.mesh = top_m
	top_mi.material_override = red_mat
	top_mi.position.y = 0.012
	_bobber_root.add_child(top_mi)

	var ant_m := CylinderMesh.new()
	ant_m.top_radius = 0.003
	ant_m.bottom_radius = 0.004
	ant_m.height = 0.095
	ant_m.radial_segments = 6
	var ant_mi := MeshInstance3D.new()
	ant_mi.mesh = ant_m
	ant_mi.material_override = red_mat
	ant_mi.position.y = 0.052
	_bobber_root.add_child(ant_mi)

	var glow_m := SphereMesh.new()
	glow_m.radius = 0.009
	glow_m.height = 0.018
	var glow_mi := MeshInstance3D.new()
	glow_mi.mesh = glow_m
	glow_mi.material_override = tip_mat
	glow_mi.position.y = 0.102
	_bobber_root.add_child(glow_mi)

	# Tiny underwater bait bead dangling below bobber
	var bait_m := SphereMesh.new()
	bait_m.radius = 0.015
	bait_m.height = 0.022
	var bait_mat := StandardMaterial3D.new()
	bait_mat.albedo_color = Color("f2a84b")
	bait_mat.emission_enabled = true
	bait_mat.emission = Color("f2a84b")
	bait_mat.emission_energy_multiplier = 0.35
	_bait_mi = MeshInstance3D.new()
	_bait_mi.mesh = bait_m
	_bait_mi.material_override = bait_mat
	add_child(_bait_mi)

	# Translucent water landing ring shown during IDLE & CHARGING
	var ring_m := TorusMesh.new()
	ring_m.inner_radius = 0.14
	ring_m.outer_radius = 0.175
	ring_m.rings = 28
	ring_m.ring_segments = 8
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.76, 0.98, 0.94, 0.62)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(0.32, 0.90, 0.78)
	ring_mat.emission_energy_multiplier = 0.55
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_target_ring = MeshInstance3D.new()
	_target_ring.mesh = ring_m
	_target_ring.material_override = ring_mat
	_target_ring.scale = Vector3(1.0, 0.25, 1.0)
	_target_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_target_ring)


func _build_line_renderer() -> void:
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_line_mat.albedo_color = Color(0.92, 0.98, 0.98, 0.88)
	_line_mat.no_depth_test = false
	_line_mi.mesh = _line_mesh
	_line_mi.material_override = _line_mat
	_line_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_line_mi)


func _init_verlet_line(origin: Vector3) -> void:
	_line_pts.resize(N_LINE)
	_line_prev.resize(N_LINE)
	for i in range(N_LINE):
		_line_pts[i] = origin
		_line_prev[i] = origin


# -----------------------------------------------------------------------------
# Public Control API
# -----------------------------------------------------------------------------
func get_tip_world_pos() -> Vector3:
	return _tip_marker.global_position


func get_tip_deflection() -> float:
	return get_tip_world_pos().distance_to(_straight_tip_world)


func get_bait_world_pos() -> Vector3:
	var bait := bobber_pos - Vector3.UP * 0.18
	bait.y = maxf(bait.y, CreekTerrain.bed_y(bait.x, bait.z) + 0.035)
	return bait


func begin_charge(aim_world: Vector3) -> bool:
	if state != RodState.IDLE:
		return false
	cast_target = aim_world
	charge_ratio = 0.08
	is_reeling = false
	_set_state(RodState.CHARGING)
	return true


func release_cast() -> bool:
	if state != RodState.CHARGING:
		return false
	var butt := _butt_root.global_position
	var flat := Vector2(cast_target.x - butt.x, cast_target.z - butt.z)
	var dir := flat.normalized() if flat.length_squared() > 0.001 else Vector2(0.0, -1.0)
	var desired_d := lerpf(MIN_CAST_DIST, MAX_CAST_DIST, clampf(charge_ratio, 0.0, 1.0))
	var lz := clampf(butt.z + dir.y * desired_d, -19.5, 10.8)
	var cx := CreekTerrain.center_x(lz)
	var hw := CreekTerrain.channel_half_width(lz) - 0.25
	var lx := clampf(butt.x + dir.x * desired_d, cx - hw, cx + hw)
	cast_target = Vector3(lx, CreekTerrain.water_y(lz), lz)
	_cast_origin = get_tip_world_pos()
	bobber_pos = _cast_origin
	_cast_dur = lerpf(0.28, 0.50, charge_ratio)
	# Snap whip impulse forward on release
	_tip_vel += Vector2(0.0, 26.0 + charge_ratio * 22.0)
	_init_verlet_line(_cast_origin)
	_set_state(RodState.CASTING)
	return true


func cancel_cast() -> Dictionary:
	var released: Dictionary = {}
	if not hooked_fish.is_empty():
		released = hooked_fish
		hooked_fish = {}
	is_reeling = false
	line_tension = 0.0
	_overload_t = 0.0
	charge_ratio = 0.0
	counter_steer_active = false
	_set_state(RodState.IDLE)
	return released


func trigger_nibble_by(fish_entry: Dictionary) -> bool:
	if state != RodState.WAITING or fish_entry.is_empty():
		return false
	hooked_fish = fish_entry
	_nibble_left = _rng.randi_range(1, 2)
	_nibble_cd = 0.34
	_set_state(RodState.NIBBLE)
	return true


func set_hook() -> bool:
	if state != RodState.BITE:
		return false
	if hooked_fish.is_empty():
		_set_state(RodState.IDLE)
		return false
	var sid: String = String(hooked_fish.get("id", "danio"))
	var prof := _fight_profile(sid)
	_fish_strength = float(prof["strength"])
	fish_max_stamina = float(prof["stamina"])
	fish_stamina = fish_max_stamina
	_fish_speed = float(prof["speed"])
	_fish_run_dur = float(prof["run_dur"])

	_fight_pos = bobber_pos
	_fight_pos.y = maxf(CreekTerrain.bed_y(_fight_pos.x, _fight_pos.z) + 0.06, CreekTerrain.water_y(_fight_pos.z) - 0.09)
	_fight_vel = Vector3.ZERO
	line_length = maxf(1.2, get_tip_world_pos().distance_to(_fight_pos))
	initial_line_length = line_length
	line_tension = 0.38
	_overload_t = 0.0
	fish_behavior = FishBehavior.RUN
	_behavior_t = _fish_run_dur * 0.75
	_tip_vel += Vector2(0.0, -34.0) # crisp hook-set snap upward/back
	water_ripple.emit(_fight_pos, 0.95)
	_set_state(RodState.FIGHTING)
	return true


func set_reeling(reeling: bool) -> void:
	is_reeling = reeling


func _set_state(ns: int) -> void:
	if state == ns:
		return
	state = ns
	state_t = 0.0
	state_changed.emit(ns)


func _fight_profile(species_id: String) -> Dictionary:
	if species_id in ["pleco", "axolotl"]:
		return {"strength": 1.0, "stamina": 7.2, "speed": 1.95, "run_dur": 1.75}
	if species_id in ["corydoras", "german_ram", "goldfish"]:
		return {"strength": 0.72, "stamina": 5.2, "speed": 1.75, "run_dur": 1.35}
	return {"strength": 0.48, "stamina": 3.4, "speed": 1.48, "run_dur": 0.95}


# -----------------------------------------------------------------------------
# Main Simulation Step: Rod Mount -> Bending Physics -> Fight AI -> Verlet Line
# -----------------------------------------------------------------------------
func step(dt: float, hand_xform: Transform3D, aim_world: Vector3, steer_x: float, camera: Camera3D) -> void:
	var sub_dt := minf(dt, 0.033)
	_clock += sub_dt
	state_t += sub_dt

	# Update cast target when IDLE or CHARGING
	if state == RodState.IDLE or state == RodState.CHARGING:
		cast_target = aim_world

	# Compute rod butt orientation (slightly pitched upward, yaw steered by mouse)
	var base_dir := Vector3(aim_world.x - hand_xform.origin.x, 0.0, aim_world.z - hand_xform.origin.z)
	if base_dir.length_squared() < 0.001:
		base_dir = -hand_xform.basis.z
	base_dir.y = 0.0
	base_dir = base_dir.normalized()
	var base_yaw := atan2(-base_dir.x, -base_dir.z)
	if state == RodState.FIGHTING:
		base_yaw -= steer_x * 0.78 # ±45° steer arc

	var base_pitch := 0.52 # ~30° upward resting hold
	if state == RodState.CHARGING:
		base_pitch = lerpf(0.58, 1.36, charge_ratio)
	elif state == RodState.CASTING:
		var ct := clampf(state_t / maxf(0.1, _cast_dur), 0.0, 1.0)
		base_pitch = lerpf(1.26, 0.34, clampf(ct * 2.1, 0.0, 1.0))
	elif state == RodState.BITE:
		base_pitch = 0.42
	elif state == RodState.FIGHTING:
		base_pitch = lerpf(0.68, 0.92, line_tension)
	elif state == RodState.LANDING:
		base_pitch = 1.05

	var butt_basis := Basis.from_euler(Vector3(base_pitch, base_yaw, 0.0))
	_butt_root.global_position = hand_xform.origin
	_butt_root.global_basis = butt_basis

	# Track inertial whip acceleration of the rod butt
	var butt_pos := _butt_root.global_position
	var butt_accel := Vector3.ZERO
	if _has_prev_butt and sub_dt > 0.0005:
		var butt_vel := (butt_pos - _prev_butt_pos) / sub_dt
		butt_accel = (butt_vel - _prev_butt_vel) / sub_dt
		_prev_butt_vel = butt_vel
	_prev_butt_pos = butt_pos
	_has_prev_butt = true

	# Advance state machine & bobber/fish positions
	_step_state_logic(sub_dt, butt_pos, base_dir, steer_x)

	# Compute rod-local cantilever bending load from line tension, whip, charge & head-shakes
	var inv_b := butt_basis.inverse()
	var target_load := Vector2.ZERO

	# Inertial whip force
	var local_acc := inv_b * (-butt_accel * 0.025)
	target_load += Vector2(local_acc.x, local_acc.y)

	if state == RodState.CHARGING:
		charge_ratio = minf(1.0, charge_ratio + sub_dt * 0.92)
		# Pull backward smoothly so player feels rod loading up!
		target_load.y += charge_ratio * 0.85
	elif state == RodState.CASTING:
		target_load.y -= 0.18
	elif state == RodState.NIBBLE:
		var dip := maxf(0.0, sin(_clock * 18.0)) * 0.22
		target_load.y -= dip
	elif state == RodState.BITE:
		target_load.y -= 0.42 + sin(_clock * 24.0) * 0.18
	elif state == RodState.FIGHTING:
		var to_fish := (_fight_pos - get_tip_world_pos()).normalized()
		var lf := inv_b * (to_fish * (0.55 + line_tension * 2.15))
		target_load += Vector2(lf.x * 1.15, lf.y * 1.25)
		# High-frequency fish head-shake pulses
		if fish_behavior != FishBehavior.TIRED:
			var shake := sin(_clock * 32.0) * 0.16 * _fish_strength * (0.45 + line_tension * 0.55)
			target_load += Vector2(shake * 1.2, shake * 0.7)
	elif state == RodState.LANDING:
		target_load.y -= 0.45

	# Clamp load to sane elastic limits
	target_load.x = clampf(target_load.x, -2.4, 2.4)
	target_load.y = clampf(target_load.y, -2.8, 1.4)

	# Integrate spring-damper ODE
	var spring_f := (target_load - _tip_load) * SPRING_K - _tip_vel * SPRING_DAMP
	_tip_vel += spring_f * sub_dt
	_tip_load += _tip_vel * sub_dt
	_last_bend_angle = _tip_load

	# Apply sequential constant-arc-length parabolic bending to all 12 rod segments
	_update_rod_segments(butt_pos, butt_basis)

	# Spin reel crank when reeling
	if is_reeling and state == RodState.FIGHTING:
		_reel_crank.rotation.x += sub_dt * 18.0

	# Update Verlet fishing line & draw ribbon
	_step_verlet_line(sub_dt)
	_render_line_ribbon(camera)

	# Visibility of bobber, bait & landing ring
	var in_water_mode := state in [RodState.CASTING, RodState.WAITING, RodState.NIBBLE, RodState.BITE, RodState.FIGHTING]
	_bobber_root.visible = in_water_mode
	_bait_mi.visible = state in [RodState.WAITING, RodState.NIBBLE]
	_target_ring.visible = state in [RodState.IDLE, RodState.CHARGING]
	if _target_ring.visible:
		var ring_d := lerpf(MIN_CAST_DIST, MAX_CAST_DIST, charge_ratio if state == RodState.CHARGING else 0.38)
		var rp := butt_pos + base_dir * ring_d
		var rz := clampf(rp.z, -19.5, 10.8)
		var cx := CreekTerrain.center_x(rz)
		var hw := CreekTerrain.channel_half_width(rz) - 0.25
		var rx := clampf(rp.x, cx - hw, cx + hw)
		var wy := CreekTerrain.water_y(rz)
		cast_target = Vector3(rx, wy, rz)
		var pulse := 1.0 + 0.06 * sin(_clock * 4.5)
		_target_ring.global_position = Vector3(rx, wy + 0.018, rz)
		_target_ring.scale = Vector3(pulse * (0.95 + charge_ratio * 0.35), 0.25, pulse * (0.95 + charge_ratio * 0.35))
	if in_water_mode:
		_bobber_root.global_position = bobber_pos
		_bobber_root.rotation.z = sin(_clock * 3.8) * 0.12 if state == RodState.WAITING else 0.22
	if _bait_mi.visible:
		_bait_mi.global_position = get_bait_world_pos() + Vector3(sin(_clock * 2.5) * 0.02, 0.0, 0.03)


func _update_rod_segments(butt_pos: Vector3, butt_basis: Basis) -> void:
	# Reference straight-rod tip position for deflection measurement
	_straight_tip_world = butt_pos + butt_basis * Vector3(0.0, 0.0, BLANK_START_Z - float(N_SEG) * SEG_LEN)

	var cur_pos := butt_pos + butt_basis * Vector3(0.0, 0.0, BLANK_START_Z)
	var cur_basis := butt_basis
	for i in range(N_SEG):
		var s := (float(i) + 0.5) / float(N_SEG)
		# Fast-action parabolic stiffness: stiff butt, dramatic whippy tip
		var flex := pow(s, 2.05)
		var d_pitch := _tip_load.y * flex * 0.26
		var d_yaw := -_tip_load.x * flex * 0.26
		var local_bend := Basis.from_euler(Vector3(d_pitch, d_yaw, 0.0))
		cur_basis = (cur_basis * local_bend).orthonormalized()
		var seg_node := _seg_nodes[i]
		seg_node.global_position = cur_pos
		seg_node.global_basis = cur_basis
		cur_pos += cur_basis * Vector3(0.0, 0.0, -SEG_LEN)


func _step_state_logic(dt: float, butt_pos: Vector3, base_dir: Vector3, steer_x: float) -> void:
	if state == RodState.IDLE:
		bobber_pos = get_tip_world_pos() + Vector3(0.0, -0.38, 0.0)
		line_tension = lerpf(line_tension, 0.0, clampf(dt * 8.0, 0.0, 1.0))
	elif state == RodState.CHARGING:
		bobber_pos = get_tip_world_pos() + Vector3(0.0, -0.36, 0.0)
	elif state == RodState.CASTING:
		var t := clampf(state_t / maxf(0.1, _cast_dur), 0.0, 1.0)
		bobber_pos = _cast_origin.lerp(cast_target, t)
		bobber_pos.y += sin(t * PI) * (0.95 + charge_ratio * 0.85)
		if t >= 1.0:
			var wy := CreekTerrain.water_y(cast_target.z)
			bobber_pos = Vector3(cast_target.x, wy + 0.01, cast_target.z)
			_bobber_vel_y = -0.85
			line_length = get_tip_world_pos().distance_to(bobber_pos) + 0.35
			water_ripple.emit(bobber_pos, 0.82)
			_set_state(RodState.WAITING)
	elif state == RodState.WAITING:
		var wy := CreekTerrain.water_y(bobber_pos.z)
		var target_y := wy + 0.008 + sin(_clock * 2.6) * 0.006
		_bobber_vel_y += (target_y - bobber_pos.y) * 48.0 * dt - _bobber_vel_y * 6.0 * dt
		bobber_pos.y += _bobber_vel_y * dt
		# Slight downstream drift along +Z
		bobber_pos.z = clampf(bobber_pos.z + 0.04 * dt, -19.5, 10.8)
		line_length = get_tip_world_pos().distance_to(bobber_pos) + 0.32
	elif state == RodState.NIBBLE:
		var wy := CreekTerrain.water_y(bobber_pos.z)
		_nibble_cd -= dt
		if _nibble_cd <= 0.0:
			if _nibble_left > 0:
				_nibble_left -= 1
				_nibble_cd = _rng.randf_range(0.36, 0.56)
				_bobber_vel_y = -1.15
				water_ripple.emit(bobber_pos, 0.45)
			else:
				_bobber_vel_y = -2.4
				water_ripple.emit(bobber_pos, 0.90)
				_set_state(RodState.BITE)
				bite_started.emit(hooked_fish)
				return
		_bobber_vel_y += (wy - bobber_pos.y) * 42.0 * dt - _bobber_vel_y * 6.5 * dt
		bobber_pos.y += _bobber_vel_y * dt
	elif state == RodState.BITE:
		var wy := CreekTerrain.water_y(bobber_pos.z)
		bobber_pos.y = lerpf(bobber_pos.y, wy - 0.14, clampf(dt * 14.0, 0.0, 1.0))
		if state_t >= 1.45:
			# Missed bite window — release fish calmly back to waiting
			hooked_fish = {}
			_set_state(RodState.WAITING)
	elif state == RodState.FIGHTING:
		_step_fighting(dt, butt_pos, base_dir, steer_x)
	elif state == RodState.LANDING:
		var t := clampf(state_t / 0.68, 0.0, 1.0)
		var bucket_target := butt_pos + Vector3(-0.22, -0.05, 0.08)
		_fight_pos = _land_start.lerp(bucket_target, t)
		_fight_pos.y += sin(t * PI) * 0.72
		bobber_pos = _fight_pos + Vector3(0.0, 0.14, 0.0)
		_apply_hooked_fish_transform(true)
		if t >= 1.0:
			var caught := hooked_fish
			hooked_fish = {}
			is_reeling = false
			line_tension = 0.0
			_overload_t = 0.0
			fish_landed.emit(caught)
			_set_state(RodState.IDLE)


func _step_fighting(dt: float, butt_pos: Vector3, base_dir: Vector3, steer_x: float) -> void:
	# Cycle fish fighting behavior
	_behavior_t -= dt
	if _behavior_t <= 0.0:
		if fish_stamina <= 0.35:
			fish_behavior = FishBehavior.TIRED
			_behavior_t = 1.6
		else:
			var r := _rng.randf()
			if r < 0.38:
				fish_behavior = FishBehavior.RUN
				_behavior_t = _fish_run_dur * _rng.randf_range(0.75, 1.15)
			elif r < 0.66:
				fish_behavior = FishBehavior.DART_LEFT
				_behavior_t = _rng.randf_range(0.85, 1.35)
			elif r < 0.90:
				fish_behavior = FishBehavior.DART_RIGHT
				_behavior_t = _rng.randf_range(0.85, 1.35)
			else:
				fish_behavior = FishBehavior.TIRED
				_behavior_t = _rng.randf_range(1.1, 1.7)

	# Compute fish desired direction relative to angler
	var away := Vector2(_fight_pos.x - butt_pos.x, _fight_pos.z - butt_pos.z)
	if away.length_squared() < 0.01:
		away = Vector2(base_dir.x, base_dir.z)
	away = away.normalized()
	var right_v := Vector2(-away.y, away.x)

	var desired_dir := Vector2.ZERO
	var lat_sign := 0.0
	if fish_behavior == FishBehavior.RUN:
		desired_dir = away * _fish_speed
	elif fish_behavior == FishBehavior.DART_LEFT:
		desired_dir = (away * 0.25 - right_v * 1.15).normalized() * _fish_speed * 0.95
		lat_sign = -1.0
	elif fish_behavior == FishBehavior.DART_RIGHT:
		desired_dir = (away * 0.25 + right_v * 1.15).normalized() * _fish_speed * 0.95
		lat_sign = 1.0
	else:
		desired_dir = right_v * (sin(_clock * 2.2) * 0.22)

	# Counter-steer detection: steering mouse opposite to fish lateral dart tires it 2x faster!
	counter_steer_active = (lat_sign != 0.0 and signf(steer_x) == -lat_sign and absf(steer_x) > 0.25)

	# Tension & line length physics
	if is_reeling:
		if fish_behavior == FishBehavior.TIRED:
			line_length -= 1.68 * dt
			line_tension += 0.14 * dt
		elif fish_behavior == FishBehavior.RUN:
			line_length -= 0.50 * dt
			line_tension += 0.72 * _fish_strength * dt
		else:
			line_length -= 0.95 * dt
			line_tension += 0.42 * _fish_strength * dt
		fish_stamina -= (1.40 if counter_steer_active else 0.78) * dt
	else:
		# Releasing reel quickly bleeds tension; running fish slips drag gently
		line_tension -= 0.92 * dt
		if fish_behavior == FishBehavior.RUN:
			line_length += 0.42 * _fish_strength * dt
		fish_stamina -= (0.98 if counter_steer_active else 0.24) * dt

	if counter_steer_active:
		line_tension -= 0.24 * dt

	fish_stamina = clampf(fish_stamina, 0.0, fish_max_stamina)
	line_tension = clampf(line_tension, 0.08, 1.02)
	line_length = clampf(line_length, 0.75, 7.2)

	# Move hooked fish constrained cleanly within creek channel & current line_length radius
	var steer_v3 := Vector3(desired_dir.x, 0.0, desired_dir.y)
	_fight_vel = _fight_vel.lerp(steer_v3, clampf(dt * 5.0, 0.0, 1.0))
	_fight_pos += _fight_vel * dt
	# Pull fish inward along taut line chord
	var tip_p := get_tip_world_pos()
	var to_f := _fight_pos - tip_p
	var fd := to_f.length()
	if fd > line_length:
		_fight_pos = tip_p + (to_f / fd) * line_length
	# Clamp strictly inside creek channel
	_fight_pos.z = clampf(_fight_pos.z, -19.2, 10.6)
	var cx := CreekTerrain.center_x(_fight_pos.z)
	var hw := CreekTerrain.channel_half_width(_fight_pos.z) - 0.28
	_fight_pos.x = clampf(_fight_pos.x, cx - hw, cx + hw)
	var by := CreekTerrain.bed_y(_fight_pos.x, _fight_pos.z)
	var wy := CreekTerrain.water_y(_fight_pos.z)
	_fight_pos.y = clampf(wy - 0.08 + sin(_clock * 10.0) * 0.025, by + 0.05, wy - 0.02)
	bobber_pos = _fight_pos + Vector3(0.0, 0.14, 0.0)

	# Emit water ripples from thrashing fish & slicing line
	_ripple_t -= dt
	if _ripple_t <= 0.0:
		_ripple_t = 0.22 if fish_behavior != FishBehavior.TIRED else 0.48
		water_ripple.emit(_fight_pos, 0.72 if fish_behavior == FishBehavior.RUN else 0.45)

	_apply_hooked_fish_transform(false)

	# Overload snap check
	if line_tension >= 0.98:
		_overload_t += dt
		if _overload_t >= 0.48:
			var lost := hooked_fish
			hooked_fish = {}
			is_reeling = false
			line_tension = 0.0
			_overload_t = 0.0
			_tip_vel += Vector2(0.0, 42.0) # dramatic snap recoil!
			line_snapped.emit(lost)
			_set_state(RodState.IDLE)
			return
	else:
		_overload_t = maxf(0.0, _overload_t - dt * 1.5)

	# Landing check
	if line_length <= 1.08:
		_land_start = _fight_pos
		line_tension = 0.22
		water_ripple.emit(_land_start, 0.85)
		_set_state(RodState.LANDING)


func _apply_hooked_fish_transform(leaping: bool) -> void:
	if hooked_fish.is_empty():
		return
	var node: Node3D = hooked_fish.get("node")
	if not is_instance_valid(node):
		return
	var hv := Vector2(_fight_vel.x, _fight_vel.z)
	if hv.length_squared() > 0.002:
		_fight_yaw = lerp_angle(_fight_yaw, atan2(-hv.x, -hv.y), 0.18)
	var thrash := sin(_clock * (28.0 if leaping else 22.0)) * (0.34 if fish_behavior != FishBehavior.TIRED else 0.14)
	hooked_fish["pos"] = _fight_pos
	hooked_fish["vel"] = _fight_vel
	hooked_fish["yaw"] = _fight_yaw
	node.position = _fight_pos
	node.rotation = Vector3(0.32 if leaping else 0.06, _fight_yaw + thrash, thrash * 0.55)


# -----------------------------------------------------------------------------
# Dynamic 18-node Verlet Fishing Line & Camera-Facing Ribbon Rendering
# -----------------------------------------------------------------------------
func _step_verlet_line(dt: float) -> void:
	var tip_p := get_tip_world_pos()
	var end_p := bobber_pos if state != RodState.FIGHTING and state != RodState.LANDING else _fight_pos
	if state == RodState.IDLE or state == RodState.CHARGING:
		end_p = tip_p + Vector3(0.0, -0.36, 0.0)

	var chord := tip_p.distance_to(end_p)
	var seg_rest := maxf(0.025, maxf(chord, line_length * 0.92 if state == RodState.WAITING else chord) / float(N_LINE - 1))

	if _line_pts.size() != N_LINE:
		_init_verlet_line(tip_p)

	_line_pts[0] = tip_p
	_line_prev[0] = tip_p
	_line_pts[N_LINE - 1] = end_p
	_line_prev[N_LINE - 1] = end_p

	for i in range(1, N_LINE - 1):
		var p := _line_pts[i]
		var vel := (p - _line_prev[i]) * 0.96
		_line_prev[i] = p
		p += vel
		p.y -= 9.8 * dt * dt
		var wy := CreekTerrain.water_y(p.z)
		if p.y < wy:
			p.y = lerpf(p.y, wy + 0.008, 0.45)
			p.z += 0.14 * dt # gentle downstream current drift
		_line_pts[i] = p

	# Distance constraint relaxation
	for _it in range(6):
		_line_pts[0] = tip_p
		_line_pts[N_LINE - 1] = end_p
		for i in range(N_LINE - 1):
			var a := _line_pts[i]
			var b := _line_pts[i + 1]
			var diff := b - a
			var d := diff.length()
			if d < 0.0001:
				continue
			var err := (d - seg_rest) / d
			if i > 0 and i + 1 < N_LINE - 1:
				_line_pts[i] += diff * (err * 0.5)
				_line_pts[i + 1] -= diff * (err * 0.5)
			elif i == 0 and i + 1 < N_LINE - 1:
				_line_pts[i + 1] -= diff * err
			elif i > 0:
				_line_pts[i] += diff * err

	# Progressive tautness blend + subtle high-frequency strum vibration under tension
	if state in [RodState.FIGHTING, RodState.LANDING] and line_tension > 0.12:
		var taut := clampf((line_tension - 0.10) * 1.15, 0.0, 0.96)
		for i in range(1, N_LINE - 1):
			var u := float(i) / float(N_LINE - 1)
			var straight := tip_p.lerp(end_p, u)
			var vib := sin(u * PI) * sin(_clock * 56.0) * line_tension * 0.008
			straight.x += vib
			_line_pts[i] = _line_pts[i].lerp(straight, taut)


func _render_line_ribbon(camera: Camera3D) -> void:
	_line_mesh.clear_surfaces()
	var cam_pos := camera.global_position if camera != null else Vector3(0.0, 4.0, 4.0)

	# Color smoothly reflects tension: silver-white -> warm amber -> coral red
	var col := Color(0.92, 0.98, 0.98, 0.88)
	if state == RodState.FIGHTING:
		if line_tension < 0.55:
			col = col.lerp(Color(0.98, 0.86, 0.44, 0.95), clampf(line_tension / 0.55, 0.0, 1.0))
		else:
			col = Color(0.98, 0.86, 0.44, 0.95).lerp(Color(0.98, 0.36, 0.30, 1.0), clampf((line_tension - 0.55) / 0.35, 0.0, 1.0))
	_line_mat.albedo_color = col

	var pts: Array[Vector3] = []
	pts.append(_reel_eye.global_position)
	for g in _guide_nodes:
		pts.append(g.global_position)
	for i in range(_line_pts.size()):
		pts.append(_line_pts[i])
	if state in [RodState.WAITING, RodState.NIBBLE]:
		pts.append(get_bait_world_pos())

	if pts.size() < 2:
		return

	_line_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := 0.0044 if state != RodState.FIGHTING else lerpf(0.0046, 0.0068, line_tension)
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := b - a
		if seg.length_squared() < 0.000001:
			continue
		var mid := (a + b) * 0.5
		var to_cam := (cam_pos - mid).normalized()
		var side := seg.cross(to_cam).normalized() * half_w
		if side.length_squared() < 0.0000001:
			side = Vector3.RIGHT * half_w
		var v0 := a - side
		var v1 := a + side
		var v2 := b + side
		var v3 := b - side
		_line_mesh.surface_add_vertex(v0)
		_line_mesh.surface_add_vertex(v1)
		_line_mesh.surface_add_vertex(v2)
		_line_mesh.surface_add_vertex(v0)
		_line_mesh.surface_add_vertex(v2)
		_line_mesh.surface_add_vertex(v3)
	_line_mesh.surface_end()
