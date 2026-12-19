extends SceneTree

# Render a repeatable brush stroke under grazing light without the HUD.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var designer := preload("res://scripts/aquascape_designer.gd").new()
	scene.add_child(designer)
	var canvas := CanvasLayer.new()
	scene.add_child(canvas)
	designer.setup(scene, load("res://shaders/underwater_caustics.gdshader"), null, canvas)
	designer.set_active(true)
	canvas.hide()
	designer.start_blank_empty_scene()
	designer.brush_radius = 0.44
	for i in range(17):
		designer.sculpt_sand_at(Vector3(-0.32 + i * 0.04, 0, sin(i * 0.32) * 0.12), 0.065)
	designer.resample_and_remesh(84, 46, 4)
	var camera := Camera3D.new()
	scene.add_child(camera)
	camera.position = Vector3(0.38, 0.92, 1.13)
	camera.look_at(Vector3(0, 0.17, 0))
	camera.fov = 38
	var light := DirectionalLight3D.new()
	scene.add_child(light)
	light.rotation_degrees = Vector3(-36, -56, 0)
	light.light_energy = 1.4
	for i in range(4):
		await RenderingServer.frame_post_draw
	var args := OS.get_cmdline_user_args()
	var filename := "sand_" + (args[0].get_file() if args.size() else "preview") + ".png"
	var error := root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://").path_join("../godot_shots/" + filename))
	print(filename, " ", error_string(error))
	quit(error)
