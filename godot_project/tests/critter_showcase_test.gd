extends SceneTree

# Windowed render check for every reworked critter and the new fauna.
# Run without --headless, e.g.
#   Godot --path godot_project --resolution 1440x900 --script res://tests/critter_showcase_test.gd -- out=/abs/dir
# Saves showroom close-ups, contact sheets, low/fine pairs and live tank shots.

const CRUSTACEANS := ["fiddler_crab","vampire_crab","pom_pom_crab","nerite_snail","mystery_snail",
	"assassin_snail","cherry_shrimp","crystal_shrimp","blue_bolt_shrimp","pleco"]
const NEW_FAUNA := ["german_ram","threadfin_rainbow","moon_jelly","axolotl","reef_starfish"]
const CELL := Vector2i(480,300)

var out_dirs: Array[String] = []
var w
var failures: Array[String] = []

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error("CHECK FAILED: " + message)

func frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw

func save(image: Image, label: String) -> void:
	for dir in out_dirs:
		var err := image.save_png(dir.path_join("critter_" + label + ".png"))
		check(err == OK, "save " + label)

func run() -> void:
	var local := ProjectSettings.globalize_path("res://").path_join("../godot_shots").simplify_path()
	out_dirs.append(local)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="): out_dirs.append(arg.trim_prefix("out="))
	for dir in out_dirs: DirAccess.make_dir_recursive_absolute(dir)

	w = preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	if w.styles.changed.is_connected(w._save_style):
		w.styles.changed.disconnect(w._save_style)
	w.styles.set_style(true)
	w.hud_root.hide()
	await frames(6)

	# --- Showroom close-ups -------------------------------------------------
	w._open_showroom()
	var panel = w.showroom
	for id in CRUSTACEANS + NEW_FAUNA:
		check(panel.ids.has(id), "showroom lists " + id)
	var crops := {}
	for id in CRUSTACEANS + NEW_FAUNA:
		if not panel.ids.has(id): continue
		panel._select(id)
		check(panel._releasable(), "release button for " + id)
		for detail in [false, true]:
			panel._set_detail(detail)
			await frames(3)
			var shot: Image = root.get_texture().get_image()
			var rect: Rect2 = panel.stage.get_global_rect()
			var scale := Vector2(shot.get_size()) / root.get_visible_rect().size
			var crop := shot.get_region(Rect2i(Vector2i(rect.position * scale), Vector2i(rect.size * scale)))
			crops[id + ("_fine" if detail else "_low")] = crop
			if detail: save(crop, "hero_" + id)
	save(sheet(CRUSTACEANS.map(func(id): return id + "_fine"), crops, 3), "sheet_crustaceans_fine")
	save(sheet(NEW_FAUNA.map(func(id): return id + "_fine"), crops, 3), "sheet_new_fauna_fine")
	var pairs := []
	for id in CRUSTACEANS: pairs.append_array([id + "_low", id + "_fine"])
	save(sheet(pairs, crops, 4, Vector2i(360,225)), "sheet_crustaceans_low_vs_fine")
	pairs.clear()
	for id in NEW_FAUNA: pairs.append_array([id + "_low", id + "_fine"])
	save(sheet(pairs, crops, 2, Vector2i(560,350)), "sheet_new_fauna_low_vs_fine")

	# Release each critter through the same entry as the showroom button.
	for id in CRUSTACEANS + NEW_FAUNA:
		if not panel.ids.has(id) or id == "pleco": continue
		var before: int = w.stock_count(id)
		var err: String = w.release_fish(id, 1)
		check(err.is_empty() and w.stock_count(id) == before + 1, "release %s: '%s' %d->%d" % [id, err, before, w.stock_count(id)])
	panel.close()
	await frames(2)

	# --- Live tank -----------------------------------------------------------
	w._toggle_design_mode()
	w.designer.restore_default_scene()
	w._toggle_design_mode()
	await frames(90)
	w.cam_yaw = -0.34; w.cam_pitch = -0.155; w.cam_dist = 5.2; w.cam_target = Vector3(0.0, 0.55, -0.05)
	w._update_camera_transform()
	await frames(30)
	save(root.get_texture().get_image(), "tank_full")
	w.cam_yaw = 0.0; w.cam_pitch = -0.30; w.cam_dist = 2.1; w.cam_target = Vector3(-0.1, 0.30, 0.25)
	w._update_camera_transform()
	await frames(30)
	save(root.get_texture().get_image(), "tank_floor_close")
	for detailed in [false, true]:
		w.styles.set_style(detailed)
		await frames(6)
		save(root.get_texture().get_image(), "tank_floor_" + ("fine" if detailed else "low"))

	w.designer.start_tidal_tank_scene()
	await frames(120)
	w.cam_yaw = -0.34; w.cam_pitch = -0.18; w.cam_dist = 5.0; w.cam_target = Vector3(0.0, 0.55, -0.05)
	w._update_camera_transform()
	await frames(30)
	save(root.get_texture().get_image(), "tidal_full")
	w.cam_yaw = 0.1; w.cam_pitch = -0.34; w.cam_dist = 2.2; w.cam_target = Vector3(-0.6, 0.35, 0.2)
	w._update_camera_transform()
	await frames(30)
	save(root.get_texture().get_image(), "tidal_close")
	for id in ["moon_jelly","axolotl","reef_starfish","pom_pom_crab","blue_bolt_shrimp"]:
		if w.CRITTER_GROUPS.has(id) and w.critter_colony(id) != null:
			var err: String = w.release_fish(id, 1)
			check(err.is_empty() or err.begins_with("缸内最多"), "tidal release %s: %s" % [id, err])
	await frames(30)

	if failures.is_empty():
		print("CRITTER_SHOWCASE_OK species=%d shots=%s" % [crops.size() / 2, out_dirs])
	else:
		print("CRITTER_SHOWCASE_FAILED ", failures)
	quit()

func sheet(keys: Array, crops: Dictionary, cols: int, cell := CELL) -> Image:
	var rows := ceili(keys.size() / float(cols))
	var img := Image.create(cell.x * cols, cell.y * rows, false, Image.FORMAT_RGBA8)
	img.fill(Color("081923"))
	for i in keys.size():
		if not crops.has(keys[i]): continue
		var crop: Image = crops[keys[i]].duplicate()
		crop.convert(Image.FORMAT_RGBA8)
		# Fit the stage crop inside the cell while keeping its aspect.
		var k := minf(cell.x / float(crop.get_width()), cell.y / float(crop.get_height()))
		var size := Vector2i(int(crop.get_width() * k), int(crop.get_height() * k))
		crop.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
		var origin := Vector2i((i % cols) * cell.x, (i / cols) * cell.y) + (cell - size) / 2
		img.blit_rect(crop, Rect2i(Vector2i.ZERO, size), origin)
	return img
