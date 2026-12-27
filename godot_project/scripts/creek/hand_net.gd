extends Node3D
class_name HandNet

# =============================================================================
# Interactive 3D Bamboo Hand Net (竹柄抄网) — Physically gripped by CreekForager
# - Real stream dip-net dimensions: D-hoop 0.30 m x 0.34 m, pouch depth 0.24 m
# - Bamboo handle (1.32 m) dynamically oriented from hoop ferrule straight
#   through the character's right hand grip so it never floats or detaches
# - 4-state animation: HOVER -> DIP -> SWEEP -> LIFT -> HOVER
# =============================================================================

enum NetState { HOVER, DIP, SWEEP, LIFT }

signal scoop_sweep(hoop_world_pos: Vector3, capture_radius: float)
signal scoop_splash(world_pos: Vector3, amplitude: float)
signal scoop_finished()

const DIP_DUR := 0.13
const SWEEP_DUR := 0.24
const LIFT_DUR := 0.52
const HANDLE_LEN := 1.32

var state: int = NetState.HOVER
var state_t := 0.0
var move_speed := 0.0
var hoop_world_pos := Vector3.ZERO

var _pivot: Node3D
var _ferrule_anchor: Node3D
var _handle_grp: Node3D
var _shaft_mi: MeshInstance3D
var _node_rings: Array[MeshInstance3D] = []
var _catch_anchor: Node3D
var _pouch_mi: MeshInstance3D
var _aim_ring: MeshInstance3D
var _cur_target := Vector3(0.0, 0.42, 4.0)
var _cur_water_y := 0.42
var _scoop_origin := Vector3.ZERO
var _scoop_dir := Vector3(0.0, 0.0, -1.0)
var _scoop_water_y := 0.42
var _checked_mid_sweep := false
var _clock := 0.0


func _ready() -> void:
	_build_net()


func _build_net() -> void:
	_pivot = Node3D.new()
	_pivot.name = "NetPivot"
	add_child(_pivot)

	var handle_mat := StandardMaterial3D.new()
	handle_mat.albedo_color = Color("c8a064")
	handle_mat.roughness = 0.62

	var node_mat := StandardMaterial3D.new()
	node_mat.albedo_color = Color("8b6b3e")
	node_mat.roughness = 0.72

	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color("223f47")
	rim_mat.roughness = 0.42
	rim_mat.metallic = 0.20

	# Woven translucent mesh shader for the net pouch
	var pouch_mat := ShaderMaterial.new()
	pouch_mat.shader = Shader.new()
	pouch_mat.shader.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
void fragment() {
	float gx = abs(sin(UV.x * 58.0));
	float gy = abs(sin(UV.y * 26.0));
	float mesh = smoothstep(0.66, 0.94, max(gx, gy));
	ALBEDO = mix(vec3(0.62, 0.88, 0.90), vec3(0.88, 0.97, 0.96), mesh);
	ROUGHNESS = 0.72;
	ALPHA = mix(0.18, 0.62, mesh);
}"""

	# Ferrule anchor at the back of the D-frame rim (+Z = 0.165)
	_ferrule_anchor = Node3D.new()
	_ferrule_anchor.position = Vector3(0.0, 0.0, 0.165)
	_pivot.add_child(_ferrule_anchor)

	# Handle group lives directly under HandNet so it can aim smoothly from ferrule through hand!
	_handle_grp = Node3D.new()
	_handle_grp.name = "BambooHandle"
	add_child(_handle_grp)

	var ferrule_m := CylinderMesh.new()
	ferrule_m.top_radius = 0.017
	ferrule_m.bottom_radius = 0.017
	ferrule_m.height = 0.065
	var ferrule := MeshInstance3D.new()
	ferrule.mesh = ferrule_m
	ferrule.material_override = rim_mat
	ferrule.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	ferrule.position = Vector3(0.0, 0.0, -0.025)
	_handle_grp.add_child(ferrule)

	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.013
	shaft_mesh.bottom_radius = 0.016
	shaft_mesh.height = HANDLE_LEN
	shaft_mesh.radial_segments = 10
	_shaft_mi = MeshInstance3D.new()
	_shaft_mi.mesh = shaft_mesh
	_shaft_mi.material_override = handle_mat
	_shaft_mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	_shaft_mi.position = Vector3(0.0, 0.0, -HANDLE_LEN * 0.5)
	_handle_grp.add_child(_shaft_mi)

	_node_rings.clear()
	for zi in [0.18, 0.46, 0.74, 1.02, 1.24]:
		var ring_m := TorusMesh.new()
		ring_m.inner_radius = 0.013
		ring_m.outer_radius = 0.019
		ring_m.rings = 10
		ring_m.ring_segments = 6
		var node_r := MeshInstance3D.new()
		node_r.mesh = ring_m
		node_r.material_override = node_mat
		node_r.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		node_r.position = Vector3(0.0, 0.0, -zi)
		_handle_grp.add_child(node_r)
		_node_rings.append(node_r)

	# Rounded D-frame hoop centered at local origin (0.30 m wide x 0.34 m long)
	var rim_st := SurfaceTool.new()
	rim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 24
	var tube_segs := 8
	var tube_r := 0.010
	var ring_pts: Array[Vector3] = []
	for i in range(segs):
		var a := TAU * float(i) / float(segs)
		var rx := 0.15 * sin(a)
		var rz := -0.17 * cos(a)
		if rz < 0.0:
			rz = lerpf(rz, -0.165, 0.25 * (1.0 - absf(sin(a))))
		ring_pts.append(Vector3(rx, 0.0, rz))

	var verts: Array[Vector3] = []
	for i in range(segs):
		var p_cur: Vector3 = ring_pts[i]
		var p_next: Vector3 = ring_pts[(i + 1) % segs]
		var p_prev: Vector3 = ring_pts[(i - 1 + segs) % segs]
		var tangent := (p_next - p_prev).normalized()
		var up := Vector3.UP
		var out := tangent.cross(up).normalized()
		for j in range(tube_segs):
			var ta := TAU * float(j) / float(tube_segs)
			verts.append(p_cur + out * (cos(ta) * tube_r) + up * (sin(ta) * tube_r))

	for i in range(segs):
		var ni := (i + 1) % segs
		for j in range(tube_segs):
			var nj := (j + 1) % tube_segs
			var a := i * tube_segs + j
			var b := ni * tube_segs + j
			var c := ni * tube_segs + nj
			var d := i * tube_segs + nj
			rim_st.add_vertex(verts[a]); rim_st.add_vertex(verts[b]); rim_st.add_vertex(verts[c])
			rim_st.add_vertex(verts[a]); rim_st.add_vertex(verts[c]); rim_st.add_vertex(verts[d])
	rim_st.generate_normals()
	var rim_mi := MeshInstance3D.new()
	rim_mi.mesh = rim_st.commit()
	rim_mi.material_override = rim_mat
	_pivot.add_child(rim_mi)

	# Woven translucent mesh pouch hanging below the hoop (depth 0.24 m)
	var pouch_st := SurfaceTool.new()
	pouch_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 6
	var p_verts: Array[Vector3] = []
	var p_uvs: Array[Vector2] = []
	for r_i in range(rings + 1):
		var tf := float(r_i) / float(rings)
		var scale_xz := 1.0 - pow(tf, 1.35) * 0.86
		var py := -0.24 * sin(tf * PI * 0.5)
		var drag_z := 0.06 * tf * tf
		for i in range(segs + 1):
			var rp: Vector3 = ring_pts[i % segs]
			p_verts.append(Vector3(rp.x * scale_xz, py, rp.z * scale_xz + drag_z))
			p_uvs.append(Vector2(float(i) / float(segs), tf))
	var row_w := segs + 1
	for r_i in range(rings):
		for i in range(segs):
			var a := r_i * row_w + i
			var b := a + 1
			var c := a + row_w + 1
			var d := a + row_w
			pouch_st.set_uv(p_uvs[a]); pouch_st.add_vertex(p_verts[a])
			pouch_st.set_uv(p_uvs[b]); pouch_st.add_vertex(p_verts[b])
			pouch_st.set_uv(p_uvs[c]); pouch_st.add_vertex(p_verts[c])
			pouch_st.set_uv(p_uvs[a]); pouch_st.add_vertex(p_verts[a])
			pouch_st.set_uv(p_uvs[c]); pouch_st.add_vertex(p_verts[c])
			pouch_st.set_uv(p_uvs[d]); pouch_st.add_vertex(p_verts[d])
	pouch_st.generate_normals()
	_pouch_mi = MeshInstance3D.new()
	_pouch_mi.mesh = pouch_st.commit()
	_pouch_mi.material_override = pouch_mat
	_pouch_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pivot.add_child(_pouch_mi)

	# Anchor inside pouch for caught creature wiggle during LIFT
	_catch_anchor = Node3D.new()
	_catch_anchor.position = Vector3(0.0, -0.13, 0.01)
	_pivot.add_child(_catch_anchor)

	# Floating translucent water aim ring (shown only in HOVER)
	var aim_mesh := TorusMesh.new()
	aim_mesh.inner_radius = 0.155
	aim_mesh.outer_radius = 0.180
	aim_mesh.rings = 28
	aim_mesh.ring_segments = 8
	var aim_mat := StandardMaterial3D.new()
	aim_mat.albedo_color = Color(0.76, 0.98, 0.94, 0.62)
	aim_mat.emission_enabled = true
	aim_mat.emission = Color(0.42, 0.91, 0.81)
	aim_mat.emission_energy_multiplier = 0.50
	aim_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	aim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_aim_ring = MeshInstance3D.new()
	_aim_ring.mesh = aim_mesh
	_aim_ring.material_override = aim_mat
	_aim_ring.scale = Vector3(1.0, 0.25, 1.12)
	_aim_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_aim_ring)


func get_catch_anchor() -> Node3D:
	return _catch_anchor


func clear_caught_preview() -> void:
	for ch in _catch_anchor.get_children():
		ch.queue_free()


func update_hover(target_pos: Vector3, water_y: float, dt: float) -> void:
	_cur_water_y = water_y
	var prev := _cur_target
	var clamped := Vector3(target_pos.x, water_y, target_pos.z)
	if dt > 0.0001:
		var spd := Vector2(clamped.x - prev.x, clamped.z - prev.z).length() / dt
		move_speed = lerpf(move_speed, spd, clampf(dt * 8.0, 0.0, 1.0))
	if state == NetState.HOVER:
		_cur_target = _cur_target.lerp(clamped, clampf(dt * 14.0, 0.0, 1.0))


func start_scoop(target_pos: Vector3, water_y: float, aim_yaw: float = 0.0) -> bool:
	if state != NetState.HOVER:
		return false
	_scoop_origin = Vector3(target_pos.x, water_y, target_pos.z)
	_scoop_water_y = water_y
	_scoop_dir = Vector3(-sin(aim_yaw), 0.0, -cos(aim_yaw)).normalized()
	_pivot.rotation.y = aim_yaw
	state = NetState.DIP
	state_t = 0.0
	_checked_mid_sweep = false
	_aim_ring.hide()
	scoop_splash.emit(_scoop_origin, 0.85)
	return true


func align_handle_to_hand(hand_world_pos: Vector3) -> void:
	var fpos := _ferrule_anchor.global_position
	var delta := hand_world_pos - fpos
	var dist := delta.length()
	if dist < 0.05:
		return
	var dir := delta / dist
	var total_len := maxf(HANDLE_LEN, dist + 0.30)
	_handle_grp.global_position = fpos
	_handle_grp.look_at(fpos + dir, Vector3.UP)
	_shaft_mi.scale = Vector3(1.0, total_len / HANDLE_LEN, 1.0)
	_shaft_mi.position = Vector3(0.0, 0.0, -total_len * 0.5)
	for i in range(_node_rings.size()):
		var frac := float(i + 1) / float(_node_rings.size() + 1)
		_node_rings[i].position = Vector3(0.0, 0.0, -total_len * frac)


func step(dt: float, cam_yaw: float = 0.0) -> void:
	_clock += dt
	if state == NetState.HOVER:
		_aim_ring.show()
		var pulse := 1.0 + 0.045 * sin(_clock * 4.2)
		_aim_ring.position = Vector3(_cur_target.x, _cur_water_y + 0.015, _cur_target.z)
		_aim_ring.scale = Vector3(pulse, 0.25, pulse * 1.12)
		_aim_ring.rotation.y = cam_yaw

		var hover_pos := Vector3(_cur_target.x, _cur_water_y + 0.26 + 0.016 * sin(_clock * 2.4), _cur_target.z)
		_pivot.position = _pivot.position.lerp(hover_pos, clampf(dt * 14.0, 0.0, 1.0))
		_pivot.rotation.y = lerp_angle(_pivot.rotation.y, cam_yaw, clampf(dt * 10.0, 0.0, 1.0))
		_pivot.rotation.x = lerpf(_pivot.rotation.x, -0.14, clampf(dt * 10.0, 0.0, 1.0))
		_pivot.rotation.z = lerpf(_pivot.rotation.z, 0.05 * sin(_clock * 1.8), clampf(dt * 8.0, 0.0, 1.0))
		_pouch_mi.scale = _pouch_mi.scale.lerp(Vector3.ONE, clampf(dt * 8.0, 0.0, 1.0))
		hoop_world_pos = _pivot.position
		return

	state_t += dt
	if state == NetState.DIP:
		var t := clampf(state_t / DIP_DUR, 0.0, 1.0)
		var e := t * t
		_pivot.position = _scoop_origin + Vector3(0.0, lerpf(0.26, -0.18, e), 0.0)
		_pivot.rotation.x = lerpf(-0.14, -0.44, e)
		_pouch_mi.scale = Vector3(1.0, 1.0 + 0.14 * e, 1.0)
		if t >= 1.0:
			state = NetState.SWEEP
			state_t = 0.0
	elif state == NetState.SWEEP:
		var t := clampf(state_t / SWEEP_DUR, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 2.2)
		var fwd := _scoop_dir * (0.36 * e)
		var lift := lerpf(-0.18, -0.04, e)
		_pivot.position = _scoop_origin + fwd + Vector3(0.0, lift, 0.0)
		_pivot.rotation.x = lerpf(-0.44, 0.22, e)
		_pouch_mi.scale = Vector3(1.0, 1.18, 1.0 + 0.20 * sin(t * PI))
		if not _checked_mid_sweep and t >= 0.42:
			_checked_mid_sweep = true
			scoop_sweep.emit(_pivot.position, 0.34)
			scoop_splash.emit(_pivot.position, 0.95)
		if t >= 1.0:
			state = NetState.LIFT
			state_t = 0.0
	elif state == NetState.LIFT:
		var t := clampf(state_t / LIFT_DUR, 0.0, 1.0)
		var e := sin(t * PI * 0.5)
		var end_xz := _scoop_origin + _scoop_dir * 0.34
		_pivot.position = Vector3(end_xz.x, _scoop_water_y + lerpf(-0.04, 0.42, e), end_xz.z)
		_pivot.rotation.x = lerpf(0.22, 0.06, e)
		if _catch_anchor.get_child_count() > 0:
			var wiggle := sin(_clock * 28.0) * 0.26 * (1.0 - t * 0.4)
			_catch_anchor.rotation = Vector3(wiggle * 0.45, wiggle, wiggle * 0.32)
		_pouch_mi.scale = Vector3(1.0, lerpf(1.20, 0.96, e), 1.0)
		if t >= 1.0:
			clear_caught_preview()
			state = NetState.HOVER
			state_t = 0.0
			_catch_anchor.rotation = Vector3.ZERO
			scoop_finished.emit()
	hoop_world_pos = _pivot.position
