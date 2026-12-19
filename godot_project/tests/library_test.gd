extends SceneTree
func _initialize() -> void: run.call_deferred()
func shot(label: String) -> void:
	for frame in range(5): await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../godot_shots/library_"+label+".png"))

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var d := w.designer
	d.open_generator(2)
	var g := d.generator
	var lib := g.library
	lib.folder="user://test_assets_%d" % Time.get_ticks_usec()
	g._preset(g.PRESETS[2][1])
	g.seed_edit.value=1931
	await shot("tips")
	var old_tip := g.draft.fork_path(1)[2]
	var pos := g._screen(old_tip)
	var event := InputEventMouseButton.new()
	event.position=pos
	event.button_index=MOUSE_BUTTON_LEFT
	event.pressed=true
	g._orbit_input(event)
	var drag := InputEventMouseMotion.new()
	drag.button_mask=MOUSE_BUTTON_MASK_LEFT
	drag.position=pos+Vector2(24,-32)
	g._orbit_input(drag)
	assert(g.draft.fork_path(1)[2].distance_to(old_tip)>.01)
	g._toggle_cap()
	var expected := g.model.mesh.surface_get_arrays(0)[0] as PackedVector3Array
	await shot("tuned")
	lib.open(true)
	lib.title_edit.text="横展沉木 · 右侧挑枝"
	lib.store(false)
	assert(lib.current.has(2))
	var wood: String=lib.current[2]
	lib.dismiss()
	g._switch(1)
	g._preset(g.PRESETS[1][2])
	await shot("stone")
	lib.open(true)
	lib.title_edit.text="峰石 · 后景"
	lib.store(false)
	assert(lib.current.has(1))
	lib.dismiss()
	g._switch(2)
	g._defaults()
	g._toggle_cap()
	await shot("manual")
	lib.open(true)
	lib.title_edit.text="双叉沉木 · 莫斯冠"
	lib.store(false)
	var manual: String=lib.current[2]
	await shot("shelf")
	lib.dismiss()
	g.cancel()
	d.open_generator(1)
	lib.current.clear()
	lib.open(false)
	lib.edit(wood)
	assert(g.tool==2 and g.model.mesh.surface_get_arrays(0)[0]==expected)
	g.draft.wood_radius=.11
	g._refresh()
	lib.open(true)
	lib.store(false)
	assert(lib.current[2]!=wood and lib.read_asset(wood).params.wood_radius!=.11)
	lib.edit(wood)
	g.draft.wood_radius=.123
	lib.open(true)
	lib.store(true)
	assert(lib.read_asset(wood).params.wood_radius==.123)
	lib.edit(manual)
	assert(g.draft.wood_caps.size()==1 and g.draft.wood_forks.size()==2)
	g.cancel()
	assert(not lib.current.has(2))
	d.open_generator(1)
	lib.open(false)
	lib.edit(wood,true)
	assert(d.active and d.current_tool==2 and not g.visible)
	assert(d.template.wood_caps.has(Vector2i(1,1)))
	d._place_template(Vector3.ZERO)
	assert(d.placed_nodes.size()==1)
	var old := lib.read_asset(wood)
	old.version=1
	old.params.wood_manual=false
	old.params.wood_branches=10
	var legacy := lib.folder.path_join("legacy.aqua")
	var file := FileAccess.open(legacy,FileAccess.WRITE)
	file.store_var(old)
	file.close()
	d.open_generator(1)
	lib.edit(legacy)
	assert(g.draft.wood_forks.size()==10)
	assert(g.draft.wood_points.size()>=12)
	for f in DirAccess.get_files_at(lib.folder): DirAccess.remove_absolute(lib.folder.path_join(f))
	DirAccess.remove_absolute(lib.folder)
	print("LIBRARY_OK")
	quit()
