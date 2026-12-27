extends SceneTree

const CreekTerrain = preload("res://scripts/creek/creek_terrain.gd")

func _initialize() -> void:
	run.call_deferred()

func snap(label: String) -> void:
	for _i in range(4):
		await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/creek_" + label + ".png")
	assert(root.get_texture().get_image().save_png(path) == OK)

func _node_world_aabb(node: Node3D) -> AABB:
	var result := AABB()
	var has_box := false
	var stack: Array = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				var b := mi.global_transform * mi.mesh.get_aabb()
				result = b if not has_box else result.merge(b)
				has_box = true
		for ch in n.get_children():
			stack.append(ch)
	return result

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	await process_frame
	w.designer.restore_default_scene()
	w.populate_default_livestock()

	var before_paused := paused
	w._open_creek()
	await process_frame
	await process_frame
	var creek = w.creek
	assert(is_instance_valid(creek) and creek.active, "Creek scene must be active")
	assert(paused and root.disable_3d, "Home tank must pause while in creek")

	# Verify articulated playable character exists at realistic human height
	assert(is_instance_valid(creek.forager), "Foraging character must exist")
	var f_box := _node_world_aabb(creek.forager)
	assert(f_box.size.y >= 1.35 and f_box.size.y <= 1.75, "Forager height out of range: %.3f" % f_box.size.y)

	# Verify wild creatures spawned across all 3 zones inside water bounds AND realistic metric scale
	var zone_counts := [0, 0, 0]
	var max_creature_dim := 0.0
	var min_creature_dim := 99.0
	for c in creek._wild:
		var zi: int = int(c["zone"])
		zone_counts[zi] += 1
		var p: Vector3 = c["pos"]
		var by: float = CreekTerrain.bed_y(p.x, p.z)
		var wy: float = CreekTerrain.water_y(p.z)
		assert(p.y >= by - 0.01 and p.y <= wy + 0.01, "Creature out of water bounds: %s y=%.3f bed=%.3f water=%.3f" % [String(c["id"]), p.y, by, wy])
		var cb := _node_world_aabb(c["node"])
		var m_dim := maxf(cb.size.x, maxf(cb.size.y, cb.size.z))
		max_creature_dim = maxf(max_creature_dim, m_dim)
		min_creature_dim = minf(min_creature_dim, m_dim)
		assert(m_dim >= 0.06 and m_dim <= 0.34, "Creature size out of realistic range: %s %.3f m" % [String(c["id"]), m_dim])
	assert(zone_counts[0] > 0 and zone_counts[1] > 0 and zone_counts[2] > 0, "All 3 zones must have wild creatures: " + str(zone_counts))

	var initial: bool = w.styles.detailed
	for detail in [not initial, initial]:
		creek.set_detailed(detail)
		assert(w.styles.detailed == initial)
		for c in creek._wild:
			assert(c.node.position.is_equal_approx(c.pos))
			if c.node.has_meta("fish_pack_id"):
				assert(c.node.get_meta("fish_pack_detailed") == detail)

	# 1. Zone 0 screenshot (下游浅滩)
	await snap("shallows")

	# 2. Close-up character + net grip + bucket + river cobbles & fish scale
	creek.cam_dist = 2.9
	creek.cam_yaw = 0.48
	creek.cam_pitch = -0.32
	creek._update_camera(1.0)
	await snap("closeup")

	# Reset default camera for remaining zone views
	creek.cam_dist = 4.8
	creek.cam_yaw = 0.0
	creek.cam_pitch = -0.44

	# 3. Zone 1 screenshot (青石溪潭)
	creek.wade_to_zone(1, true)
	await snap("pool")

	# 4. Zone 2 screenshot (林荫清潭 / waterfall grotto)
	creek.wade_to_zone(2, true)
	await snap("headwater")

	# 5. Catch a real wild fish using the bamboo hand net!
	creek.wade_to_zone(0, true)
	var target_entry: Dictionary = {}
	for c in creek._wild:
		if int(c["zone"]) == 0 and not bool(c["benthic"]):
			target_entry = c
			break
	assert(not target_entry.is_empty(), "Expected a wild fish in zone 0")
	var target_id: String = String(target_entry["id"])
	var before_stock: int = w.stock_count(target_id)
	var tp: Vector3 = target_entry["pos"]
	var twy: float = CreekTerrain.water_y(tp.z)
	# Position character slightly left-rear of the target fish so right-hand bamboo net scoops clearly
	creek.wade_x = tp.x - 0.55
	creek.wade_z = tp.z + 1.12
	creek.forager.position = Vector3(creek.wade_x, CreekTerrain.bed_y(creek.wade_x, creek.wade_z), creek.wade_z)
	creek._update_camera(1.0)
	var scoop_origin := Vector3(tp.x, twy, tp.z + 0.22)
	creek._cursor_water = scoop_origin
	creek.net.update_hover(scoop_origin, twy, 0.05)
	assert(creek.net.start_scoop(scoop_origin, twy, 0.0), "Net scoop must start")
	var got_lift := false
	for _i in range(45):
		await process_frame
		if creek.net.state == creek.net.NetState.LIFT:
			got_lift = true
			break
	assert(got_lift, "Net must enter LIFT phase")
	await snap("scoop")
	assert(int(creek.catches.get(target_id, 0)) >= 1, "Expected caught %s in bucket, got %s" % [target_id, str(creek.catches)])

	# Bring home and verify catch deposited into live home aquarium
	var expected_catches: Dictionary = creek.catches.duplicate(true)
	creek._finish_and_bring_home()
	await process_frame
	await process_frame
	assert(not is_instance_valid(w.creek), "Creek must close on return home")
	assert(paused == before_paused and not root.disable_3d, "Home viewport must resume")
	for sid_v in expected_catches:
		var sid: String = String(sid_v)
		var added: int = int(expected_catches[sid])
		if sid == target_id:
			assert(w.stock_count(sid) == before_stock + added, "Home stock must include caught %s" % sid)

	print("CREEK_FORAGING_OK zones=%s forager_h=%.2fm creatures=[%.3f, %.3f]m caught=%s home_delta=%d" % [
		str(zone_counts), f_box.size.y, min_creature_dim, max_creature_dim, str(expected_catches), w.stock_count(target_id) - before_stock
	])
	quit()
