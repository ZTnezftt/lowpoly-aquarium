extends SceneTree

const GizmoScript = preload("res://scripts/transform_gizmo.gd")

func _initialize() -> void:
	run.call_deferred()

func _drag_handle(d: Node3D, cam: Camera3D, handle: int, target: Node3D, amount_px: float) -> Dictionary:
	var pivot: Vector3 = d._gizmo_pivot_for(target)
	d.gizmo.attach(pivot)
	d.gizmo.update_scale(cam)
	var s: float = d.gizmo.scale.x
	var start_world: Vector3 = pivot
	var dir_world: Vector3 = Vector3.RIGHT
	match handle:
		GizmoScript.Handle.MOVE_X:
			start_world = pivot + Vector3.RIGHT * (0.7 * s)
			dir_world = Vector3.RIGHT
		GizmoScript.Handle.MOVE_Y:
			start_world = pivot + Vector3.UP * (0.7 * s)
			dir_world = Vector3.UP
		GizmoScript.Handle.MOVE_Z:
			start_world = pivot + Vector3.BACK * (0.7 * s)
			dir_world = Vector3.BACK
		GizmoScript.Handle.ROT_Y:
			start_world = pivot + Vector3.RIGHT * (GizmoScript.RING_RADIUS * s)
			dir_world = Vector3.BACK
		GizmoScript.Handle.ROT_X:
			start_world = pivot + Vector3.UP * (GizmoScript.RING_RADIUS * s)
			dir_world = Vector3.BACK
		GizmoScript.Handle.SCALE_X:
			start_world = pivot + Vector3.RIGHT * (0.7 * s)
			dir_world = Vector3.RIGHT
		GizmoScript.Handle.SCALE_Y:
			start_world = pivot + Vector3.UP * (0.7 * s)
			dir_world = Vector3.UP
		GizmoScript.Handle.SCALE_Z:
			start_world = pivot + Vector3.BACK * (0.7 * s)
			dir_world = Vector3.BACK
		GizmoScript.Handle.SCALE_UNI:
			start_world = pivot + Vector3.RIGHT * (GizmoScript.SCALE_RING_RADIUS * s)
			dir_world = Vector3.RIGHT
	var p0: Vector2 = cam.unproject_position(start_world)
	var p_dir: Vector2 = (cam.unproject_position(start_world + dir_world * 0.2 * s) - p0).normalized()
	var picked: int = d.gizmo.pick_handle(cam, p0)
	if picked != handle:
		print("PICK_FAIL expected=", handle, " got=", picked, " p0=", p0, " pivot=", pivot, " scale=", s, " vp=", root.size)
		quit(1)
	assert(picked == handle, "Expected to pick handle %d, got %d" % [handle, picked])
	var ok_begin: bool = d.gizmo.begin_drag(handle, cam, p0, target.position, target.basis, pivot, target.scale)
	assert(ok_begin, "begin_drag failed for handle %d" % handle)
	var p1: Vector2 = p0 + p_dir * amount_px
	var res: Dictionary = d.gizmo.update_drag(cam, p1, false)
	if not bool(res.get("ok", false)):
		print("FAIL handle=", handle, " pivot=", pivot, " cam=", cam.global_position, " p0=", p0, " p1=", p1)
		quit(1)
	return res

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w._toggle_design_mode()
	w.cam_target = Vector3(0.0, 0.35, 0.0)
	w.cam_yaw = -0.35
	w.cam_pitch = -0.35
	w.cam_dist = 4.2
	w._update_camera_transform()
	await process_frame

	var d := w.designer
	d.direct_place_mode = false
	var cam: Camera3D = w.camera
	d.start_blank_empty_scene()

	# 1. Hover in Tool 1 (rock) shows high-contrast ghost + anchor ring + gizmo
	d._select_tool(1)
	var center_px: Vector2 = cam.unproject_position(Vector3(0.0, d.get_sand_height_at(0.0, 0.0), 0.0))
	d.update_cursor_preview(cam, center_px)
	assert(d.ghost_root.visible, "Ghost root should be visible on hover")
	assert(d.ghost_anchor_mi.visible, "Ghost ground anchor ring should be visible on hover")
	assert(d.gizmo.visible, "Gizmo should be visible on ghost hover")
	assert(d.ghost_mat is ShaderMaterial, "Ghost material must be high-contrast ShaderMaterial")

	# 2. Clicking sand stages the ghost instead of immediately committing
	d.handle_viewport_click(cam, center_px, false, 0.05)
	assert(d.ghost_staged, "Clicking sand in placement tool must stage ghost")
	assert(d.placed_nodes.is_empty(), "No object should be committed before confirmation")
	assert(d.gizmo_panel.visible and d.stage_actions_row.visible, "Gizmo stage UI must be visible")

	# 3. Test mode switching toggles handle visibility correctly
	d.set_gizmo_mode(GizmoScript.Mode.TRANSLATE)
	assert(d.gizmo._handle_visible_for_mode(GizmoScript.Handle.MOVE_X))
	assert(not d.gizmo._handle_visible_for_mode(GizmoScript.Handle.ROT_Y))
	assert(not d.gizmo._handle_visible_for_mode(GizmoScript.Handle.SCALE_X))
	d.set_gizmo_mode(GizmoScript.Mode.ROTATE)
	assert(not d.gizmo._handle_visible_for_mode(GizmoScript.Handle.MOVE_X))
	assert(d.gizmo._handle_visible_for_mode(GizmoScript.Handle.ROT_Y))
	assert(not d.gizmo._handle_visible_for_mode(GizmoScript.Handle.SCALE_X))
	d.set_gizmo_mode(GizmoScript.Mode.SCALE)
	assert(not d.gizmo._handle_visible_for_mode(GizmoScript.Handle.MOVE_X))
	assert(not d.gizmo._handle_visible_for_mode(GizmoScript.Handle.ROT_Y))
	assert(d.gizmo._handle_visible_for_mode(GizmoScript.Handle.SCALE_X))
	assert(d.gizmo._handle_visible_for_mode(GizmoScript.Handle.SCALE_UNI))
	d.set_gizmo_mode(GizmoScript.Mode.BOTH)

	# 4. Drag MOVE_X, MOVE_Y, MOVE_Z on staged ghost via real handle picking
	var p_start: Vector3 = d.ghost_root.position
	var rx := _drag_handle(d, cam, GizmoScript.Handle.MOVE_X, d.ghost_root, 18.0)
	d.ghost_root.position = rx["pos"]
	d.gizmo.end_drag()
	assert(absf(d.ghost_root.position.x - p_start.x) > 0.08, "MOVE_X must move X")
	assert(is_equal_approx(d.ghost_root.position.y, p_start.y), "MOVE_X must keep Y constant")
	assert(is_equal_approx(d.ghost_root.position.z, p_start.z), "MOVE_X must keep Z constant")

	var p_before_y: Vector3 = d.ghost_root.position
	var ry := _drag_handle(d, cam, GizmoScript.Handle.MOVE_Y, d.ghost_root, 14.0)
	d.ghost_root.position = ry["pos"]
	d.ghost_manual_y = true
	d.gizmo.end_drag()
	assert(d.ghost_root.position.y > p_before_y.y + 0.06, "MOVE_Y must lift Y")
	assert(is_equal_approx(d.ghost_root.position.x, p_before_y.x), "MOVE_Y must keep X constant")
	assert(is_equal_approx(d.ghost_root.position.z, p_before_y.z), "MOVE_Y must keep Z constant")

	var p_before_z: Vector3 = d.ghost_root.position
	var rz := _drag_handle(d, cam, GizmoScript.Handle.MOVE_Z, d.ghost_root, 14.0)
	d.ghost_root.position = rz["pos"]
	d.gizmo.end_drag()
	assert(absf(d.ghost_root.position.z - p_before_z.z) > 0.04, "MOVE_Z must move Z")
	assert(is_equal_approx(d.ghost_root.position.x, p_before_z.x), "MOVE_Z must keep X constant")
	assert(is_equal_approx(d.ghost_root.position.y, p_before_z.y), "MOVE_Z must keep Y constant")

	# 5. Drag ROT_Y and ROT_X on staged ghost
	var b_before: Basis = d.ghost_root.basis
	var rry := _drag_handle(d, cam, GizmoScript.Handle.ROT_Y, d.ghost_root, 16.0)
	d.ghost_root.basis = rry["basis"]
	d.gizmo.end_drag()
	assert(d.ghost_root.basis.z.angle_to(b_before.z) > 0.10, "ROT_Y must rotate ghost")

	var b_before_x: Basis = d.ghost_root.basis
	var rrx := _drag_handle(d, cam, GizmoScript.Handle.ROT_X, d.ghost_root, 16.0)
	d.ghost_root.basis = rrx["basis"]
	d.gizmo.end_drag()
	assert(d.ghost_root.basis.y.angle_to(b_before_x.y) > 0.10, "ROT_X must tilt ghost")

	# 5b. Drag SCALE_X, SCALE_Y, SCALE_UNI on staged ghost in Mode.SCALE
	d.set_gizmo_mode(GizmoScript.Mode.SCALE)
	var sc_x_res := _drag_handle(d, cam, GizmoScript.Handle.SCALE_X, d.ghost_root, 12.0)
	d.ghost_root.basis = (sc_x_res["basis"] as Basis).orthonormalized()
	d.ghost_root.scale = sc_x_res["scale"]
	d.gizmo.end_drag()
	assert(d.ghost_root.scale.x > 1.05, "SCALE_X must enlarge X scale: %s" % str(d.ghost_root.scale))
	assert(is_equal_approx(d.ghost_root.scale.y, 1.0), "SCALE_X must preserve Y scale")

	var sx_before_u: Vector3 = d.ghost_root.scale
	var sc_u_res := _drag_handle(d, cam, GizmoScript.Handle.SCALE_UNI, d.ghost_root, 10.0)
	d.ghost_root.basis = (sc_u_res["basis"] as Basis).orthonormalized()
	d.ghost_root.scale = sc_u_res["scale"]
	d.gizmo.end_drag()
	assert(d.ghost_root.scale.y > sx_before_u.y + 0.05 and d.ghost_root.scale.x > sx_before_u.x + 0.05, "SCALE_UNI must scale all axes")

	# Rotating afterward must preserve custom non-uniform scale
	d.set_gizmo_mode(GizmoScript.Mode.ROTATE)
	var sc_before_rot: Vector3 = d.ghost_root.scale
	var r_keep := _drag_handle(d, cam, GizmoScript.Handle.ROT_Y, d.ghost_root, 12.0)
	d.ghost_root.basis = (r_keep["basis"] as Basis).orthonormalized()
	d.ghost_root.scale = r_keep["scale"]
	d.gizmo.end_drag()
	assert(d.ghost_root.scale.is_equal_approx(sc_before_rot), "Rotation must preserve custom scale")
	d.set_gizmo_mode(GizmoScript.Mode.BOTH)

	# 6. Confirm placement preserves exact lifted XYZ, 3D rotation & non-uniform scale even after sand rebuild
	var committed_pos: Vector3 = d.ghost_root.position
	var committed_basis: Basis = d.ghost_root.basis
	var committed_scale: Vector3 = d.ghost_root.scale
	var placed: Node3D = d.confirm_staged_placement()
	assert(placed != null and not d.ghost_staged)
	d._rebuild_sand_geometry()
	assert(placed.position.distance_to(committed_pos) < 0.005, "Lifted stone Y must survive sand rebuild")
	assert(placed.basis.y.normalized().angle_to(committed_basis.y.normalized()) < 0.01, "Stone 3D rotation must match staged ghost")
	assert(placed.scale.distance_to(committed_scale) < 0.01, "Stone scale must match staged ghost")

	# 7. Select stone in Tool 5 and adjust with gizmo + snap/reset helpers
	d._select_tool(5)
	d._highlight(placed)
	assert(d.gizmo.visible and d.gizmo_panel.visible and not d.stage_actions_row.visible)
	var s_res := _drag_handle(d, cam, GizmoScript.Handle.MOVE_X, placed, -18.0)
	d._apply_gizmo_to_selected(s_res)
	d.gizmo.end_drag()
	assert(placed.position.x < committed_pos.x - 0.10, "Selected gizmo MOVE_X must move stone")
	assert(placed.scale.distance_to(committed_scale) < 0.01, "MOVE_X on selected must preserve scale")

	d.set_gizmo_mode(GizmoScript.Mode.SCALE)
	var s_sc := _drag_handle(d, cam, GizmoScript.Handle.SCALE_Y, placed, 12.0)
	d._apply_gizmo_to_selected(s_sc)
	d.gizmo.end_drag()
	assert(placed.scale.y > committed_scale.y + 0.05, "Selected SCALE_Y must enlarge Y")

	d._snap_active_to_sand()
	assert(placed.position.y < committed_pos.y - 0.05, "Snap to sand must lower lifted stone")
	var found_zero := false
	for c in d.surface.contacts:
		if c.node == placed:
			found_zero = is_equal_approx(c.y_offset, 0.0)
	assert(found_zero, "Snap to sand must reset stone y_offset to 0")

	d._reset_active_rotation()
	assert(placed.basis.orthonormalized().is_equal_approx(Basis.IDENTITY), "Reset rotation must restore identity rotation")
	d._reset_active_scale()
	assert(placed.scale.is_equal_approx(Vector3.ONE), "Reset scale must restore Vector3.ONE")

	print("GIZMO_PLACEMENT_OK")
	w.queue_free()
	quit()
