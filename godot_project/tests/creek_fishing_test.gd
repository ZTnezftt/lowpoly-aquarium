extends SceneTree

const CreekTerrain = preload("res://scripts/creek/creek_terrain.gd")
const FishingRod = preload("res://scripts/creek/fishing_rod.gd")

func _initialize() -> void:
	run.call_deferred()

func snap(label: String) -> void:
	for _i in range(4):
		await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://").path_join("../godot_shots/creek_fish_" + label + ".png")
	assert(root.get_texture().get_image().save_png(path) == OK)

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	await process_frame
	await process_frame
	w.designer.restore_default_scene()
	w.populate_default_livestock()

	w._open_creek()
	await process_frame
	await process_frame
	var creek = w.creek
	assert(is_instance_valid(creek) and creek.active, "Creek must be active")

	# 1. Wade to 青石溪潭 (zone 1) and switch to Fishing Rod
	creek.wade_to_zone(1, true)
	creek.set_tool_mode(creek.ToolMode.ROD)
	for _i in range(4):
		await process_frame
	assert(creek.rod.visible and not creek.net.visible, "Rod must be visible and net hidden")

	# Verify rod butt sits solidly inside character's right hand
	var hand_d: float = creek.rod._butt_root.global_position.distance_to(creek.forager.get_hand_world_pos())
	assert(hand_d <= 0.12, "Rod butt detached from hand: %.3f m" % hand_d)

	# 2. Charge cast & verify elastic back-flex on rod blank
	var aim := Vector3(creek.wade_x + 0.1, CreekTerrain.water_y(creek.wade_z - 3.6), creek.wade_z - 3.6)
	creek._cursor_water = aim
	assert(creek.rod.begin_charge(aim), "Must begin charging")
	for _i in range(28):
		await process_frame
	var charge_deflect: float = creek.rod.get_tip_deflection()
	assert(charge_deflect > 0.04, "Rod must flex back while charging, got %.4f" % charge_deflect)

	# Release cast & wait for bobber to settle in WAITING
	assert(creek.rod.release_cast(), "Must release cast")
	var waited := false
	for _i in range(80):
		await process_frame
		if creek.rod.state == FishingRod.RodState.WAITING:
			waited = true
			break
	assert(waited, "Cast must settle into WAITING")
	await snap("wait")

	# 3. Wait for a real approach. A timer alone must never pull a distant
	# fish under the bobber when transitioning from WAITING to NIBBLE.
	for _i in 360:
		if creek.rod.state != FishingRod.RodState.WAITING: break
		await process_frame
	assert(creek.rod.state == FishingRod.RodState.NIBBLE, "No wild fish reached the bait")
	var target_fish: Dictionary = creek.rod.hooked_fish
	assert(creek._wild.has(target_fish))
	assert(target_fish.pos.distance_to(creek.rod.get_bait_world_pos()) <= 0.125)
	var target_id: String = String(target_fish["id"])
	var before_stock: int = w.stock_count(target_id)
	var got_bite := false
	for _i in range(180):
		await process_frame
		if creek.rod.state == FishingRod.RodState.BITE:
			got_bite = true
			break
	assert(got_bite, "Nibble must progress to BITE")

	# 4. Set hook -> FIGHTING with dramatic rod bend & taut glowing line
	assert(creek.rod.set_hook(), "Hook-set must enter FIGHTING")
	if creek._toast_panel:
		creek._toast_panel.hide()
	assert(creek.rod.state == FishingRod.RodState.FIGHTING)
	creek.rod.set_reeling(true)
	var max_fight_deflect := 0.0
	var max_tension := 0.0
	for _i in range(26):
		await process_frame
		max_fight_deflect = maxf(max_fight_deflect, creek.rod.get_tip_deflection())
		max_tension = maxf(max_tension, creek.rod.line_tension)
	assert(max_fight_deflect >= 0.25, "Rod must visibly bend in fight, got %.3f m" % max_fight_deflect)
	assert(max_tension > 0.15, "Line tension must build during reel, got %.3f" % max_tension)

	# Wide fight shot with fight HUD
	await snap("fight")

	# Close-up hero shot framing hand grip, spinning reel, full C-curve rod bend & taut glowing line
	creek.cam_dist = 3.55
	creek.cam_yaw = -0.78
	creek.cam_pitch = -0.26
	creek._update_camera(1.0)
	await snap("fight_close")

	# Reset camera & smart-fight until fish lands cleanly!
	creek.cam_dist = 4.8
	creek.cam_yaw = 0.0
	creek.cam_pitch = -0.44
	creek._update_camera(1.0)
	var landed := false
	for _i in range(650):
		if creek.rod.state == FishingRod.RodState.FIGHTING:
			# Release briefly if tension approaches overload
			creek.rod.set_reeling(creek.rod.line_tension < 0.72)
			# Counter-steer opposite dart direction
			if creek.rod.fish_behavior == FishingRod.FishBehavior.DART_LEFT:
				creek._rod_steer_x = 0.8
			elif creek.rod.fish_behavior == FishingRod.FishBehavior.DART_RIGHT:
				creek._rod_steer_x = -0.8
			else:
				creek._rod_steer_x = 0.0
		await process_frame
		if creek.rod.state == FishingRod.RodState.LANDING:
			landed = true
			await snap("land")
			break
		if int(creek.catches.get(target_id, 0)) >= 1:
			landed = true
			await snap("land")
			break
	assert(landed, "Smart fight must reach LANDING state, ended in state=%d len=%.2f tension=%.2f" % [
		creek.rod.state, creek.rod.line_length, creek.rod.line_tension
	])

	# Finish landing into bucket
	for _i in range(90):
		if int(creek.catches.get(target_id, 0)) >= 1:
			break
		await process_frame
	assert(int(creek.catches.get(target_id, 0)) >= 1, "Landed fish must enter catches bucket")

	# Return home and verify catch deposited
	creek._finish_and_bring_home()
	await process_frame
	await process_frame
	assert(w.stock_count(target_id) == before_stock + 1, "Home tank must include fished %s" % target_id)

	print("CREEK_FISHING_OK species=%s charge_deflect=%.3fm max_fight_deflect=%.3fm max_tension=%.2f home_delta=1" % [
		target_id, charge_deflect, max_fight_deflect, max_tension
	])
	quit()
