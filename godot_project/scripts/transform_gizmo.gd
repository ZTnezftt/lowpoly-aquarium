extends Node3D

# Reusable Blender-style 3D Transform Gizmo (XYZ Translation + XYZ Rotation + XYZ/Uniform Scale)
# - Arrows sit outside rotation rings (shaft 0.10..0.96, cone 0.96..1.18, rings r=0.68)
#   so Mode.BOTH stays visually crisp and easy to pick.
# - Mode.SCALE renders classic cube-tipped XYZ handles + white center cube + outer uniform ring (r=0.88).
# - Unshaded, no_depth_test, high render_priority so handles always stay readable.

enum Mode { BOTH, TRANSLATE, ROTATE, SCALE }
enum Handle { NONE, MOVE_X, MOVE_Y, MOVE_Z, FREE_XZ, ROT_X, ROT_Y, ROT_Z, SCALE_X, SCALE_Y, SCALE_Z, SCALE_UNI }

const COLOR_X := Color(1.0, 0.27, 0.33)
const COLOR_Y := Color(0.26, 0.89, 0.39)
const COLOR_Z := Color(0.24, 0.55, 1.0)
const COLOR_FREE := Color(0.96, 0.98, 1.0)
const COLOR_HIGHLIGHT := Color(1.0, 0.88, 0.30)

const RING_RADIUS := 0.68
const SCALE_RING_RADIUS := 0.88
const RING_TUBE := 0.020
const RING_SEGS := 48
const RING_SIDES := 8
const SHAFT_START := 0.10
const SHAFT_END := 0.96
const CONE_END := 1.18
const SCALE_SHAFT_END := 0.92
const SCALE_CUBE_CENTER := 0.98
const SCALE_CUBE_SIZE := 0.11

var mode: int = Mode.BOTH
var active_handle: int = Handle.NONE
var hover_handle: int = Handle.NONE

var _handle_nodes: Dictionary = {} # Handle -> Array[MeshInstance3D]
var _handle_mats: Dictionary = {}  # Handle -> StandardMaterial3D
var _handle_colors: Dictionary = {} # Handle -> Color
var _guide_mi: MeshInstance3D

# Drag state
var _start_target_pos: Vector3 = Vector3.ZERO
var _start_target_basis: Basis = Basis.IDENTITY
var _start_target_scale: Vector3 = Vector3.ONE
var _start_pivot: Vector3 = Vector3.ZERO
var _drag_plane: Plane = Plane(Vector3.UP, 0.0)
var _start_hit: Vector3 = Vector3.ZERO
var _start_rot_vec: Vector3 = Vector3.RIGHT
var _prev_rot_vec: Vector3 = Vector3.RIGHT
var _accum_angle: float = 0.0
var _last_screen_pos: Vector2 = Vector2.ZERO
var _start_screen_pos: Vector2 = Vector2.ZERO
var _start_screen_radius: float = 40.0
var _rot_edge_fallback: bool = false


func _ready() -> void:
	_build_meshes()
	_apply_mode_visibility()


func _make_unshaded_mat(col: Color, priority: int = 22) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.render_priority = priority
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = col
	return mat


func _register_part(handle: int, mi: MeshInstance3D, col: Color) -> void:
	if not _handle_mats.has(handle):
		_handle_mats[handle] = _make_unshaded_mat(col, 22)
		_handle_colors[handle] = col
		_handle_nodes[handle] = []
	mi.material_override = _handle_mats[handle]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var list: Array = _handle_nodes[handle]
	list.append(mi)


func _build_torus_mesh(major_r: float, tube_r: float, major_segs: int, minor_segs: int, axis: Vector3) -> ArrayMesh:
	var basis := Basis.IDENTITY
	if axis.is_equal_approx(Vector3.RIGHT):
		basis = Basis(Vector3.FORWARD, PI * 0.5)
	elif axis.is_equal_approx(Vector3.BACK):
		basis = Basis(Vector3.RIGHT, PI * 0.5)

	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in range(major_segs + 1):
		var u: float = (float(i) / float(major_segs)) * TAU
		var cu := cos(u)
		var su := sin(u)
		var ring_center := Vector3(cu * major_r, 0.0, su * major_r)
		var radial := Vector3(cu, 0.0, su)
		for j in range(minor_segs + 1):
			var v: float = (float(j) / float(minor_segs)) * TAU
			var pt := ring_center + radial * (cos(v) * tube_r) + Vector3.UP * (sin(v) * tube_r)
			verts.append(basis * pt)
	var stride := minor_segs + 1
	for i in range(major_segs):
		for j in range(minor_segs):
			var a := i * stride + j
			var b := (i + 1) * stride + j
			var c := (i + 1) * stride + j + 1
			var d := i * stride + j + 1
			indices.append(a); indices.append(b); indices.append(c)
			indices.append(a); indices.append(c); indices.append(d)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


func _build_axis_arrow(handle: int, axis: Vector3, col: Color) -> void:
	var shaft_len := SHAFT_END - SHAFT_START
	var cone_len := CONE_END - SHAFT_END

	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.022
	shaft_mesh.bottom_radius = 0.022
	shaft_mesh.height = shaft_len
	shaft_mesh.radial_segments = 10

	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.0
	cone_mesh.bottom_radius = 0.068
	cone_mesh.height = cone_len
	cone_mesh.radial_segments = 12

	var rot_q := Quaternion(Vector3.UP, axis.normalized())

	var shaft := MeshInstance3D.new()
	shaft.mesh = shaft_mesh
	shaft.position = axis * (SHAFT_START + shaft_len * 0.5)
	shaft.basis = Basis(rot_q)
	_register_part(handle, shaft, col)

	var cone := MeshInstance3D.new()
	cone.mesh = cone_mesh
	cone.position = axis * (SHAFT_END + cone_len * 0.5)
	cone.basis = Basis(rot_q)
	_register_part(handle, cone, col)


func _build_scale_handle(handle: int, axis: Vector3, col: Color) -> void:
	var shaft_len := SCALE_SHAFT_END - SHAFT_START

	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.022
	shaft_mesh.bottom_radius = 0.022
	shaft_mesh.height = shaft_len
	shaft_mesh.radial_segments = 10

	var cube_mesh := BoxMesh.new()
	cube_mesh.size = Vector3.ONE * SCALE_CUBE_SIZE

	var rot_q := Quaternion(Vector3.UP, axis.normalized())

	var shaft := MeshInstance3D.new()
	shaft.mesh = shaft_mesh
	shaft.position = axis * (SHAFT_START + shaft_len * 0.5)
	shaft.basis = Basis(rot_q)
	_register_part(handle, shaft, col)

	var cube := MeshInstance3D.new()
	cube.mesh = cube_mesh
	cube.position = axis * SCALE_CUBE_CENTER
	cube.basis = Basis(rot_q)
	_register_part(handle, cube, col)


func _build_meshes() -> void:
	_build_axis_arrow(Handle.MOVE_X, Vector3.RIGHT, COLOR_X)
	_build_axis_arrow(Handle.MOVE_Y, Vector3.UP, COLOR_Y)
	_build_axis_arrow(Handle.MOVE_Z, Vector3.BACK, COLOR_Z)

	var center_mesh := SphereMesh.new()
	center_mesh.radius = 0.072
	center_mesh.height = 0.144
	center_mesh.radial_segments = 12
	center_mesh.rings = 8
	var center := MeshInstance3D.new()
	center.mesh = center_mesh
	_register_part(Handle.FREE_XZ, center, COLOR_FREE)

	var rx := MeshInstance3D.new()
	rx.mesh = _build_torus_mesh(RING_RADIUS, RING_TUBE, RING_SEGS, RING_SIDES, Vector3.RIGHT)
	_register_part(Handle.ROT_X, rx, COLOR_X)

	var ry := MeshInstance3D.new()
	ry.mesh = _build_torus_mesh(RING_RADIUS, RING_TUBE, RING_SEGS, RING_SIDES, Vector3.UP)
	_register_part(Handle.ROT_Y, ry, COLOR_Y)

	var rz := MeshInstance3D.new()
	rz.mesh = _build_torus_mesh(RING_RADIUS, RING_TUBE, RING_SEGS, RING_SIDES, Vector3.BACK)
	_register_part(Handle.ROT_Z, rz, COLOR_Z)

	_build_scale_handle(Handle.SCALE_X, Vector3.RIGHT, COLOR_X)
	_build_scale_handle(Handle.SCALE_Y, Vector3.UP, COLOR_Y)
	_build_scale_handle(Handle.SCALE_Z, Vector3.BACK, COLOR_Z)

	var uni_cube_mesh := BoxMesh.new()
	uni_cube_mesh.size = Vector3.ONE * 0.13
	var uni_cube := MeshInstance3D.new()
	uni_cube.mesh = uni_cube_mesh
	_register_part(Handle.SCALE_UNI, uni_cube, COLOR_FREE)

	var uni_ring_xz := MeshInstance3D.new()
	uni_ring_xz.mesh = _build_torus_mesh(SCALE_RING_RADIUS, 0.015, RING_SEGS, RING_SIDES, Vector3.UP)
	_register_part(Handle.SCALE_UNI, uni_ring_xz, COLOR_FREE)

	var uni_ring_xy := MeshInstance3D.new()
	uni_ring_xy.mesh = _build_torus_mesh(SCALE_RING_RADIUS, 0.012, RING_SEGS, RING_SIDES, Vector3.BACK)
	_register_part(Handle.SCALE_UNI, uni_ring_xy, COLOR_FREE)

	_guide_mi = MeshInstance3D.new()
	_guide_mi.material_override = _make_unshaded_mat(COLOR_HIGHLIGHT, 21)
	_guide_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_guide_mi.visible = false
	add_child(_guide_mi)


func _handle_visible_for_mode(h: int) -> bool:
	match mode:
		Mode.TRANSLATE:
			return h in [Handle.MOVE_X, Handle.MOVE_Y, Handle.MOVE_Z, Handle.FREE_XZ]
		Mode.ROTATE:
			return h in [Handle.ROT_X, Handle.ROT_Y, Handle.ROT_Z]
		Mode.SCALE:
			return h in [Handle.SCALE_X, Handle.SCALE_Y, Handle.SCALE_Z, Handle.SCALE_UNI]
		_:
			return h in [Handle.MOVE_X, Handle.MOVE_Y, Handle.MOVE_Z, Handle.FREE_XZ, Handle.ROT_X, Handle.ROT_Y, Handle.ROT_Z]


func _apply_mode_visibility() -> void:
	for h_key: Variant in _handle_nodes:
		var h: int = int(h_key)
		var show_h: bool = _handle_visible_for_mode(h)
		var list: Array = _handle_nodes[h]
		for mi: Node in list:
			(mi as MeshInstance3D).visible = show_h


func _refresh_colors() -> void:
	var lit: int = active_handle if active_handle != Handle.NONE else hover_handle
	for h_key: Variant in _handle_mats:
		var h: int = int(h_key)
		var mat: StandardMaterial3D = _handle_mats[h] as StandardMaterial3D
		var base_col: Color = _handle_colors[h] as Color
		mat.albedo_color = COLOR_HIGHLIGHT if h == lit else base_col


func _axis_for_handle(h: int) -> Vector3:
	match h:
		Handle.MOVE_X, Handle.ROT_X, Handle.SCALE_X:
			return Vector3.RIGHT
		Handle.MOVE_Y, Handle.ROT_Y, Handle.SCALE_Y:
			return Vector3.UP
		Handle.MOVE_Z, Handle.ROT_Z, Handle.SCALE_Z:
			return Vector3.BACK
		_:
			return Vector3.UP


func _axis_name(h: int) -> String:
	match h:
		Handle.MOVE_X, Handle.ROT_X, Handle.SCALE_X:
			return "X"
		Handle.MOVE_Y, Handle.ROT_Y, Handle.SCALE_Y:
			return "Y"
		Handle.MOVE_Z, Handle.ROT_Z, Handle.SCALE_Z:
			return "Z"
		Handle.FREE_XZ:
			return "XZ"
		Handle.SCALE_UNI:
			return "XYZ"
		_:
			return ""


func set_mode(m: int) -> void:
	mode = m
	_apply_mode_visibility()
	if not _handle_visible_for_mode(hover_handle):
		hover_handle = Handle.NONE
	_refresh_colors()


func attach(pivot_world: Vector3) -> void:
	global_position = pivot_world
	global_basis = Basis.IDENTITY
	visible = true


func detach() -> void:
	end_drag()
	hover_handle = Handle.NONE
	_refresh_colors()
	visible = false


func is_dragging() -> bool:
	return active_handle != Handle.NONE


func update_scale(camera: Camera3D) -> void:
	if camera == null or not visible:
		return
	var dist: float = camera.global_position.distance_to(global_position)
	var s: float = clampf(dist * 0.145, 0.28, 1.05)
	scale = Vector3.ONE * s


static func _dist_to_segment_2d(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.0001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _ring_min_dist(camera: Camera3D, screen_pos: Vector2, origin: Vector3, s: float, radius: float, u_vec: Vector3, v_vec: Vector3) -> float:
	var min_d: float = INF
	var prev_w: Vector3 = origin + u_vec * (radius * s)
	for i in range(1, RING_SEGS + 1):
		var ang: float = (float(i) / float(RING_SEGS)) * TAU
		var next_w: Vector3 = origin + (u_vec * cos(ang) + v_vec * sin(ang)) * (radius * s)
		if not camera.is_position_behind(prev_w) and not camera.is_position_behind(next_w):
			var d_seg: float = _dist_to_segment_2d(
				screen_pos,
				camera.unproject_position(prev_w),
				camera.unproject_position(next_w)
			)
			if d_seg < min_d:
				min_d = d_seg
		prev_w = next_w
	return min_d


func pick_handle(camera: Camera3D, screen_pos: Vector2) -> int:
	if not visible or camera == null:
		return Handle.NONE
	var origin: Vector3 = global_position
	var s: float = scale.x
	var best_handle: int = Handle.NONE
	var best_dist: float = INF

	if _handle_visible_for_mode(Handle.FREE_XZ):
		if not camera.is_position_behind(origin):
			var d_org: float = screen_pos.distance_to(camera.unproject_position(origin))
			if d_org <= 18.0 and d_org < best_dist:
				best_dist = d_org
				best_handle = Handle.FREE_XZ

	if _handle_visible_for_mode(Handle.SCALE_UNI):
		if not camera.is_position_behind(origin):
			var d_uni_c: float = screen_pos.distance_to(camera.unproject_position(origin))
			if d_uni_c <= 20.0 and d_uni_c < best_dist:
				best_dist = d_uni_c
				best_handle = Handle.SCALE_UNI
		var d_uni_r: float = minf(
			_ring_min_dist(camera, screen_pos, origin, s, SCALE_RING_RADIUS, Vector3.RIGHT, Vector3.BACK),
			_ring_min_dist(camera, screen_pos, origin, s, SCALE_RING_RADIUS, Vector3.RIGHT, Vector3.UP)
		)
		if d_uni_r <= 14.0 and d_uni_r < best_dist:
			best_dist = d_uni_r
			best_handle = Handle.SCALE_UNI

	var move_handles: Array[int] = [Handle.MOVE_X, Handle.MOVE_Y, Handle.MOVE_Z]
	for h: int in move_handles:
		if not _handle_visible_for_mode(h):
			continue
		var axis: Vector3 = _axis_for_handle(h)
		var w0: Vector3 = origin + axis * (0.14 * s)
		var w1: Vector3 = origin + axis * (CONE_END * s)
		if camera.is_position_behind(w0) or camera.is_position_behind(w1):
			continue
		var d: float = _dist_to_segment_2d(screen_pos, camera.unproject_position(w0), camera.unproject_position(w1))
		if d <= 16.0 and d < best_dist:
			best_dist = d
			best_handle = h

	var scale_handles: Array[int] = [Handle.SCALE_X, Handle.SCALE_Y, Handle.SCALE_Z]
	for h: int in scale_handles:
		if not _handle_visible_for_mode(h):
			continue
		var axis: Vector3 = _axis_for_handle(h)
		var w0: Vector3 = origin + axis * (0.14 * s)
		var w1: Vector3 = origin + axis * (1.06 * s)
		if camera.is_position_behind(w0) or camera.is_position_behind(w1):
			continue
		var d: float = _dist_to_segment_2d(screen_pos, camera.unproject_position(w0), camera.unproject_position(w1))
		if d <= 16.0 and d < best_dist:
			best_dist = d
			best_handle = h

	var rot_handles: Array[int] = [Handle.ROT_X, Handle.ROT_Y, Handle.ROT_Z]
	for h: int in rot_handles:
		if not _handle_visible_for_mode(h):
			continue
		var u_vec := Vector3.RIGHT
		var v_vec := Vector3.BACK
		if h == Handle.ROT_X:
			u_vec = Vector3.UP
			v_vec = Vector3.BACK
		elif h == Handle.ROT_Z:
			u_vec = Vector3.RIGHT
			v_vec = Vector3.UP
		var min_d: float = _ring_min_dist(camera, screen_pos, origin, s, RING_RADIUS, u_vec, v_vec)
		if min_d <= 14.0 and min_d < best_dist:
			best_dist = min_d
			best_handle = h

	return best_handle


func update_hover(camera: Camera3D, screen_pos: Vector2) -> int:
	if active_handle != Handle.NONE:
		return active_handle
	var h: int = pick_handle(camera, screen_pos)
	if h != hover_handle:
		hover_handle = h
		_refresh_colors()
	return h


func _update_guide_line(h: int) -> void:
	if _guide_mi == null:
		return
	if h in [Handle.MOVE_X, Handle.MOVE_Y, Handle.MOVE_Z, Handle.SCALE_X, Handle.SCALE_Y, Handle.SCALE_Z]:
		var axis: Vector3 = _axis_for_handle(h)
		var inv_s: float = 1.0 / maxf(scale.x, 0.001)
		var im := ImmediateMesh.new()
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		im.surface_add_vertex(-axis * 4.0 * inv_s)
		im.surface_add_vertex(axis * 4.0 * inv_s)
		im.surface_end()
		_guide_mi.mesh = im
		var gmat: StandardMaterial3D = _guide_mi.material_override as StandardMaterial3D
		if gmat:
			gmat.albedo_color = Color(_handle_colors[h].r, _handle_colors[h].g, _handle_colors[h].b, 0.85)
		_guide_mi.visible = true
	else:
		_guide_mi.visible = false


func begin_drag(
	handle: int,
	camera: Camera3D,
	screen_pos: Vector2,
	target_pos: Vector3,
	target_basis: Basis,
	pivot_world: Vector3,
	target_scale: Vector3 = Vector3.ONE
) -> bool:
	if handle == Handle.NONE or camera == null:
		return false
	active_handle = handle
	_start_target_pos = target_pos
	_start_target_basis = target_basis.orthonormalized()
	_start_target_scale = target_scale
	_start_pivot = pivot_world
	_last_screen_pos = screen_pos
	_start_screen_pos = screen_pos
	_accum_angle = 0.0
	_rot_edge_fallback = false

	var ray_o: Vector3 = camera.project_ray_origin(screen_pos)
	var ray_d: Vector3 = camera.project_ray_normal(screen_pos)
	var cam_fwd: Vector3 = -camera.global_basis.z

	if handle in [Handle.MOVE_X, Handle.MOVE_Y, Handle.MOVE_Z, Handle.SCALE_X, Handle.SCALE_Y, Handle.SCALE_Z]:
		var axis: Vector3 = _axis_for_handle(handle)
		var side: Vector3 = cam_fwd.cross(axis)
		var plane_n: Vector3 = axis.cross(side)
		if plane_n.length_squared() < 0.0001:
			plane_n = cam_fwd
		else:
			plane_n = plane_n.normalized()
		_drag_plane = Plane(plane_n, pivot_world)
		var hit: Variant = _drag_plane.intersects_ray(ray_o, ray_d)
		if hit == null:
			_start_hit = pivot_world
		else:
			_start_hit = hit as Vector3
	elif handle == Handle.FREE_XZ:
		_drag_plane = Plane(Vector3.UP, pivot_world.y)
		var hit: Variant = _drag_plane.intersects_ray(ray_o, ray_d)
		if hit == null:
			_start_hit = pivot_world
		else:
			_start_hit = hit as Vector3
	elif handle == Handle.SCALE_UNI:
		if not camera.is_position_behind(pivot_world):
			_start_screen_radius = screen_pos.distance_to(camera.unproject_position(pivot_world))
		else:
			_start_screen_radius = 0.0
	else:
		var axis: Vector3 = _axis_for_handle(handle)
		if absf(axis.dot(cam_fwd)) < 0.18:
			_rot_edge_fallback = true
		else:
			_drag_plane = Plane(axis, pivot_world)
			var hit: Variant = _drag_plane.intersects_ray(ray_o, ray_d)
			if hit == null:
				_rot_edge_fallback = true
			else:
				var v: Vector3 = (hit as Vector3) - pivot_world
				if v.length_squared() < 0.0001:
					_rot_edge_fallback = true
				else:
					_start_rot_vec = v.normalized()
					_prev_rot_vec = _start_rot_vec

	_update_guide_line(handle)
	_refresh_colors()
	return true


func update_drag(camera: Camera3D, screen_pos: Vector2, snap: bool = false) -> Dictionary:
	if active_handle == Handle.NONE or camera == null:
		return {"ok": false}
	var ray_o: Vector3 = camera.project_ray_origin(screen_pos)
	var ray_d: Vector3 = camera.project_ray_normal(screen_pos)

	if active_handle in [Handle.MOVE_X, Handle.MOVE_Y, Handle.MOVE_Z]:
		var axis: Vector3 = _axis_for_handle(active_handle)
		var hit: Variant = _drag_plane.intersects_ray(ray_o, ray_d)
		if hit == null:
			return {"ok": false}
		var delta_v: Vector3 = (hit as Vector3) - _start_hit
		var scalar: float = delta_v.dot(axis)
		if snap:
			scalar = snappedf(scalar, 0.05)
		return {
			"ok": true,
			"kind": "move",
			"axis": _axis_name(active_handle),
			"pos": _start_target_pos + axis * scalar,
			"basis": _start_target_basis,
			"scale": _start_target_scale,
			"delta_scalar": scalar,
		}

	if active_handle == Handle.FREE_XZ:
		var hit: Variant = _drag_plane.intersects_ray(ray_o, ray_d)
		if hit == null:
			return {"ok": false}
		var delta_v: Vector3 = (hit as Vector3) - _start_hit
		var dx: float = snappedf(delta_v.x, 0.05) if snap else delta_v.x
		var dz: float = snappedf(delta_v.z, 0.05) if snap else delta_v.z
		return {
			"ok": true,
			"kind": "move",
			"axis": "XZ",
			"pos": _start_target_pos + Vector3(dx, 0.0, dz),
			"basis": _start_target_basis,
			"scale": _start_target_scale,
			"delta_scalar": Vector2(dx, dz).length(),
		}

	if active_handle in [Handle.SCALE_X, Handle.SCALE_Y, Handle.SCALE_Z]:
		var axis: Vector3 = _axis_for_handle(active_handle)
		var hit: Variant = _drag_plane.intersects_ray(ray_o, ray_d)
		if hit == null:
			return {"ok": false}
		var delta_v: Vector3 = (hit as Vector3) - _start_hit
		var scalar: float = delta_v.dot(axis)
		var factor: float = clampf(1.0 + scalar * 1.35, 0.25, 3.5)
		if snap:
			factor = snappedf(factor, 0.05)
		var new_scale: Vector3 = _start_target_scale
		if Input.is_key_pressed(KEY_SHIFT):
			new_scale = _start_target_scale * factor
		elif active_handle == Handle.SCALE_X:
			new_scale.x = _start_target_scale.x * factor
		elif active_handle == Handle.SCALE_Y:
			new_scale.y = _start_target_scale.y * factor
		elif active_handle == Handle.SCALE_Z:
			new_scale.z = _start_target_scale.z * factor
		new_scale = new_scale.clamp(Vector3.ONE * 0.20, Vector3.ONE * 4.0)
		return {
			"ok": true,
			"kind": "scale",
			"axis": "XYZ" if Input.is_key_pressed(KEY_SHIFT) else _axis_name(active_handle),
			"pos": _start_target_pos,
			"basis": _start_target_basis,
			"scale": new_scale,
			"delta_scalar": factor,
		}

	if active_handle == Handle.SCALE_UNI:
		var factor := 1.0
		if _start_screen_radius >= 22.0 and not camera.is_position_behind(_start_pivot):
			var cur_r: float = screen_pos.distance_to(camera.unproject_position(_start_pivot))
			factor = clampf(cur_r / _start_screen_radius, 0.25, 3.5)
		else:
			factor = clampf(1.0 + (screen_pos.x - _start_screen_pos.x) * 0.008, 0.25, 3.5)
		if snap:
			factor = snappedf(factor, 0.05)
		var new_scale: Vector3 = (_start_target_scale * factor).clamp(Vector3.ONE * 0.20, Vector3.ONE * 4.0)
		return {
			"ok": true,
			"kind": "scale",
			"axis": "XYZ",
			"pos": _start_target_pos,
			"basis": _start_target_basis,
			"scale": new_scale,
			"delta_scalar": factor,
		}

	# Rotation handles
	var rot_axis: Vector3 = _axis_for_handle(active_handle)
	if not _rot_edge_fallback:
		var hit: Variant = _drag_plane.intersects_ray(ray_o, ray_d)
		if hit == null:
			_rot_edge_fallback = true
		else:
			var cur_v: Vector3 = (hit as Vector3) - _start_pivot
			if cur_v.length_squared() < 0.0001:
				return {"ok": false}
			cur_v = cur_v.normalized()
			var step_ang: float = _prev_rot_vec.signed_angle_to(cur_v, rot_axis)
			_accum_angle += step_ang
			_prev_rot_vec = cur_v
			_last_screen_pos = screen_pos
	if _rot_edge_fallback:
		var dx_px: float = screen_pos.x - _last_screen_pos.x
		_last_screen_pos = screen_pos
		_accum_angle += dx_px * 0.014

	var angle: float = snappedf(_accum_angle, deg_to_rad(15.0)) if snap else _accum_angle
	var rot := Basis(rot_axis, angle)
	var new_basis: Basis = (rot * _start_target_basis).orthonormalized()
	var new_pos: Vector3 = _start_pivot + rot * (_start_target_pos - _start_pivot)
	return {
		"ok": true,
		"kind": "rotate",
		"axis": _axis_name(active_handle),
		"pos": new_pos,
		"basis": new_basis,
		"scale": _start_target_scale,
		"delta_scalar": rad_to_deg(angle),
	}


func end_drag() -> void:
	active_handle = Handle.NONE
	if _guide_mi:
		_guide_mi.visible = false
	_refresh_colors()
