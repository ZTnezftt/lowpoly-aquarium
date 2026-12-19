extends SceneTree
const Detail=preload("res://scripts/mesh_detail.gd")

func check(low: ArrayMesh) -> void:
	var fine := Detail.refine(low,"wood")
	var plan: Dictionary = low.get_meta("bonsai")
	assert(is_same(plan,fine.get_meta("bonsai")))
	var a: PackedVector3Array = low.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var b: PackedVector3Array = fine.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var x := 0
	var y := 0
	for branch in plan.limbs:
		var sides: int = branch[2]
		var rings: int = (branch[0].size()-1)*3+1
		for i in range(rings):
			for j in range(sides/2+1):
				assert(a[x+i*(sides/2+1)+j].distance_to(b[y+i*2*(sides+1)+j*2])<.00001)
		x+=rings*(sides/2+1)
		y+=(rings*2-1)*(sides+1)
	assert(a.size()<b.size())
	assert((low.get_aabb().size-fine.get_aabb().size).length()<.06)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var t := preload("res://scripts/scenery_template.gd").new()
	for seed_id in [202,853,874,9999]:
		t.wood_seed=seed_id
		t.seed_points()
		for enabled in [true,false]:
			t.wood_moss_enabled=enabled
			check(t.generate(2))
	check(preload("res://scripts/moss_tree.gd").new().tank_tree())
	t=preload("res://scripts/scenery_template.gd").new()
	t.wood_moss_enabled=true
	t.wood_caps={Vector2i(1,1):Vector4(.15,.08,23,60),Vector2i(4,0):Vector4(.22,.12,-15,120)}
	check(t.generate(2))
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	w.styles.changed.disconnect(w._save_style)
	w.designer.open_generator(2)
	var page := w.designer.generator
	page.rotate.button_pressed=false
	for value in [true,false]:
		w.styles.set_style(value)
		for i in range(5): await RenderingServer.frame_post_draw
		print(value," ",page.model.mesh.get_aabb().size)
		var path := ProjectSettings.globalize_path("res://../godot_shots/wood_"+("fine" if value else "low")+".png")
		assert(root.get_texture().get_image().save_png(path)==OK)
	print("WOOD_STYLE_OK")
	quit()
