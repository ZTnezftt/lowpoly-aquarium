extends Node3D
class_name OceanTerrain

# =============================================================================
# 4-Biome Sculpted Underwater Seascape (60 m x 56 m, Z in [-38, 20])
# - Zone 0 珊瑚浅礁: real CoralPack (brain/torch/bubble/mushroom/staghorn),
#   tiered table corals, aquascape_corals.glb & soft god-ray shafts
# - Zone 1 海藻奇境: authentic multi-blade wavy Macrocystis kelp forest,
#   curved U-arched shipwreck hull ribs, broken mast & sculpted iron anchor
# - Zone 2 蔚蓝远洋: reef drop-off wall opening into cobalt pelagic blue
# - Zone 3 幽蓝深海: craggy displaced basalt hydrothermal chimneys w/ glowing
#   magma fissures & curved glowing plume-crowned tube worm clusters
# =============================================================================

const TERRAIN_SHADER = preload("res://shaders/ocean_terrain.gdshader")
const SURFACE_SHADER = preload("res://shaders/ocean_surface.gdshader")
const CoralPack = preload("res://scripts/coral_anemone_pack.gd")

const Z_MIN := -36.5
const Z_MAX := 18.5
const X_LIMIT := 22.0

const ZONE_NAMES := ["珊瑚浅礁", "海藻奇境", "蔚蓝远洋", "幽蓝深海"]
const ZONE_DESCS := [
	"珊瑚浅礁 · 暖阳沙床与五彩礁鱼",
	"海藻奇境 · 巨藻森林与沉船遗迹",
	"蔚蓝远洋 · 断崖蓝洞与巡游巨兽",
	"幽蓝深海 · 热液烟囱与发光奇生物",
]
const ZONE_CENTERS := [
	Vector3(0.0, -1.8, 12.0),
	Vector3(0.0, -3.4, -1.0),
	Vector3(0.0, -5.8, -14.8),
	Vector3(0.0, -10.8, -29.2),
]

var terrain_mat: ShaderMaterial
var surface_mat: ShaderMaterial
var _coral_nodes: Array[Node3D] = []
var _kelp_mm: MultiMeshInstance3D
var _kelp_data: Array[Dictionary] = []
var _vent_bubbles: Array[Dictionary] = []
# Static envelopes for swimming. The kelp blades and light shafts are permeable.
var swim_obstacles: Array[AABB] = []
var _clock := 0.0
var _detailed := true


static func _smooth01(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / maxf(0.0001, edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func bed_y(x: float, z: float) -> float:
	var t1 := 1.0 - _smooth01(3.0, 8.0, z)
	var t2 := 1.0 - _smooth01(-11.0, -6.0, z)
	var t3 := 1.0 - _smooth01(-25.5, -20.0, z)
	var base := -3.2 - t1 * 2.3 - t2 * 3.5 - t3 * 4.2
	var edge := maxf(0.0, absf(x) - 14.5)
	var wall := pow(edge * 0.14, 1.55) * 6.5
	var dune := 0.35 * sin(x * 0.24 + z * 0.19) + 0.22 * cos(z * 0.34 - x * 0.15)
	return base + wall + dune


static func zone_of_z(z: float) -> int:
	if z >= 5.5: return 0
	if z >= -8.0: return 1
	if z >= -22.0: return 2
	return 3


static func zone_name(idx: int) -> String:
	return ZONE_NAMES[clampi(idx, 0, ZONE_NAMES.size() - 1)]


static func zone_desc(idx: int) -> String:
	return ZONE_DESCS[clampi(idx, 0, ZONE_DESCS.size() - 1)]


func build(detailed: bool) -> void:
	_detailed = detailed
	_coral_nodes.clear()
	_kelp_data.clear()
	_vent_bubbles.clear()
	swim_obstacles.clear()

	_build_seabed()
	_build_water_surface()
	_build_sunlight_shafts()
	_build_coral_reef()
	_build_kelp_forest_and_wreck()
	_build_abyss_vents_and_glow()
	set_detailed(detailed)


func set_detailed(value: bool) -> void:
	_detailed = value
	if terrain_mat:
		terrain_mat.set_shader_parameter("facet_blend", 0.0 if value else 0.72)
	for cn in _coral_nodes:
		if is_instance_valid(cn):
			CoralPack.set_detailed(cn, value)
			CoralPack.set_water_level(cn, 0.5)


func step(dt: float) -> void:
	_clock += dt
	if _kelp_mm != null and _kelp_mm.multimesh != null:
		var mm := _kelp_mm.multimesh
		for i in range(_kelp_data.size()):
			var kd: Dictionary = _kelp_data[i]
			var sway := sin(_clock * 1.15 + float(kd["phase"])) * 0.10
			var basis := Basis.from_euler(Vector3(sway, float(kd["yaw"]), sway * 0.55)).scaled(kd["scale"] as Vector3)
			mm.set_instance_transform(i, Transform3D(basis, kd["pos"] as Vector3))

	for vb in _vent_bubbles:
		var ph: float = float(vb["phase"]) + dt * float(vb["speed"])
		vb["phase"] = ph
		var t := fmod(ph, 1.0)
		var base_p: Vector3 = vb["base"]
		var node: MeshInstance3D = vb["node"]
		node.position = base_p + Vector3(sin(ph * 4.5) * 0.28, t * 4.6, cos(ph * 3.8) * 0.24)
		node.scale = Vector3.ONE * lerpf(0.55, 2.0, t) * float(vb["size"])


func _build_seabed() -> void:
	var nx := 72
	var nz := 96
	var x0 := -28.0
	var x1 := 28.0
	var z0 := -39.0
	var z1 := 21.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_reef := Color("a8966e")
	var c_kelp := Color("34523f")
	var c_pelagic := Color("1a3e5c")
	var c_abyss := Color("121a28")
	var c_cliff := Color("283644")

	var stride := nx + 1
	var verts: Array[Vector3] = []
	var cols: Array[Color] = []
	verts.resize(stride * (nz + 1))
	cols.resize(stride * (nz + 1))

	for iz in range(nz + 1):
		var z := lerpf(z0, z1, float(iz) / float(nz))
		for ix in range(nx + 1):
			var x := lerpf(x0, x1, float(ix) / float(nx))
			var y := bed_y(x, z)
			var idx := iz * stride + ix
			verts[idx] = Vector3(x, y, z)
			var col: Color
			if z >= 5.5:
				col = c_reef.lerp(c_kelp, 1.0 - _smooth01(4.0, 9.0, z))
			elif z >= -8.0:
				col = c_kelp.lerp(c_pelagic, 1.0 - _smooth01(-10.0, -5.0, z))
			elif z >= -22.0:
				col = c_pelagic.lerp(c_abyss, 1.0 - _smooth01(-24.0, -18.0, z))
			else:
				col = c_abyss
			if absf(x) > 15.0:
				col = col.lerp(c_cliff, _smooth01(15.0, 22.0, absf(x)))
			cols[idx] = col

	for iz in range(nz):
		for ix in range(nx):
			var a := iz * stride + ix
			var b := a + 1
			var c := a + stride + 1
			var d := a + stride
			st.set_color(cols[a]); st.add_vertex(verts[a])
			st.set_color(cols[b]); st.add_vertex(verts[b])
			st.set_color(cols[c]); st.add_vertex(verts[c])
			st.set_color(cols[a]); st.add_vertex(verts[a])
			st.set_color(cols[c]); st.add_vertex(verts[c])
			st.set_color(cols[d]); st.add_vertex(verts[d])

	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "OceanSeabed"
	mi.mesh = st.commit()
	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = TERRAIN_SHADER
	terrain_mat.set_shader_parameter("facet_blend", 0.0 if _detailed else 0.72)
	mi.material_override = terrain_mat
	add_child(mi)


func _build_water_surface() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(72.0, 74.0)
	plane.subdivide_width = 24
	plane.subdivide_depth = 24
	var mi := MeshInstance3D.new()
	mi.name = "OceanSurface"
	mi.mesh = plane
	mi.position = Vector3(0.0, 0.0, -9.0)
	surface_mat = ShaderMaterial.new()
	surface_mat.shader = SURFACE_SHADER
	mi.material_override = surface_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_sunlight_shafts() -> void:
	# A constant-alpha cone shows up as a hard wall as the diver crosses
	# its end cap. Use the tank's feathered, edge-on fading light ribbons.
	var shaft_mat := ShaderMaterial.new()
	shaft_mat.shader = preload("res://shaders/god_rays.gdshader")
	shaft_mat.set_shader_parameter("ray_intensity", 0.10)
	var ribbon := QuadMesh.new()
	ribbon.size = Vector2(4.1, 7.8)
	var specs := [
		Vector3(-4.5, -1.8, 13.5),
		Vector3(3.8, -2.0, 10.5),
		Vector3(-1.8, -2.4, 1.5),
		Vector3(5.2, -2.6, -3.0),
		Vector3(-3.2, -3.2, -13.0),
		Vector3(2.8, -3.4, -16.5),
	]
	for sp: Vector3 in specs:
		var mi := MeshInstance3D.new()
		mi.mesh = ribbon
		mi.material_override = shaft_mat
		mi.position = sp
		mi.rotation_degrees = Vector3(12.0, 0.0, -16.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func _build_table_coral_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers := [[0.0, 0.14, 0.34], [0.22, 0.72, 0.12], [0.42, 0.92, 0.09]]
	for t_i in range(tiers.size()):
		var spec: Array = tiers[t_i]
		var y0: float = float(spec[0])
		var r_bot: float = float(spec[1])
		var r_top: float = float(spec[2])
		var segs := 16
		for j in range(segs):
			var a0 := TAU * float(j) / float(segs)
			var a1 := TAU * float(j + 1) / float(segs)
			var w0 := 1.0 + 0.14 * sin(a0 * 5.0 + float(t_i))
			var w1 := 1.0 + 0.14 * sin(a1 * 5.0 + float(t_i))
			var p0 := Vector3(cos(a0) * r_bot * w0, y0, sin(a0) * r_bot * w0)
			var p1 := Vector3(cos(a1) * r_bot * w1, y0, sin(a1) * r_bot * w1)
			var p2 := Vector3(cos(a1) * r_top * w1, y0 + 0.16, sin(a1) * r_top * w1)
			var p3 := Vector3(cos(a0) * r_top * w0, y0 + 0.16, sin(a0) * r_top * w0)
			st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
			st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p3)
			var center := Vector3(0.0, y0 + 0.18, 0.0)
			st.add_vertex(p3); st.add_vertex(p2); st.add_vertex(center)
	st.generate_normals()
	return st.commit()


func _build_coral_reef() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 91021

	# Reef boulders from real aquascape_rocks.glb
	var rocks_pack := load("res://assets/models/aquascape_rocks.glb") as PackedScene
	var rock_meshes: Array[Mesh] = []
	if rocks_pack != null:
		var tmp := rocks_pack.instantiate()
		for ch in tmp.get_children():
			if ch is MeshInstance3D and (ch as MeshInstance3D).mesh != null:
				rock_meshes.append((ch as MeshInstance3D).mesh)
		tmp.free()

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color("7e887d")
	rock_mat.roughness = 0.86

	for _i in range(18):
		var rx := rng.randf_range(-13.5, 13.5)
		var rz := rng.randf_range(5.8, 17.6)
		var ry := bed_y(rx, rz)
		var mi := MeshInstance3D.new()
		if not rock_meshes.is_empty():
			mi.mesh = rock_meshes[rng.randi() % rock_meshes.size()]
		else:
			var sm := SphereMesh.new()
			sm.radius = 0.7; sm.height = 1.4
			mi.mesh = sm
		mi.material_override = rock_mat
		var sc := rng.randf_range(1.2, 2.7)
		mi.position = Vector3(rx, ry - 0.14 * sc, rz)
		mi.scale = Vector3(sc * rng.randf_range(0.8, 1.3), sc * rng.randf_range(0.65, 1.1), sc)
		mi.rotation.y = rng.randf_range(0.0, TAU)
		add_child(mi)
		swim_obstacles.append(mi.transform * mi.get_aabb())

	# REAL CoralPack corals & anemones (NO plain smooth spheres!)
	var kinds := ["brain_coral", "bubble_anemone", "torch_coral", "mushroom_coral", "staghorn_fine"]
	for i in range(42):
		var kind: String = kinds[i % kinds.size()]
		var cx := rng.randf_range(-13.0, 13.0)
		var cz := rng.randf_range(5.6, 17.6)
		var cy := bed_y(cx, cz)
		var node := CoralPack.build(kind, _detailed)
		var sc := rng.randf_range(2.2, 4.2)
		node.position = Vector3(cx, cy - 0.04, cz)
		node.rotation.y = rng.randf_range(0.0, TAU)
		node.scale = Vector3.ONE * sc
		CoralPack.set_water_level(node, 0.5)
		add_child(node)
		_coral_nodes.append(node)

	# Sculpted layered table corals spaced cleanly away from CoralPack clusters
	var table_m := _build_table_coral_mesh()
	var table_cols: Array[Color] = [Color("d96852"), Color("c98242"), Color("38988e"), Color("b25698")]
	var placed_t := 0
	for _attempt in range(60):
		if placed_t >= 10:
			break
		var tx := rng.randf_range(-12.5, 12.5)
		var tz := rng.randf_range(6.4, 16.5)
		var clear := true
		for cn in _coral_nodes:
			if Vector2(tx - cn.position.x, tz - cn.position.z).length() < 1.55:
				clear = false
				break
		if not clear:
			continue
		var tmat := StandardMaterial3D.new()
		tmat.albedo_color = table_cols[placed_t % table_cols.size()]
		tmat.roughness = 0.72
		tmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var mi := MeshInstance3D.new()
		mi.mesh = table_m
		mi.material_override = tmat
		var sc := rng.randf_range(0.62, 1.12)
		mi.position = Vector3(tx, bed_y(tx, tz) - 0.04, tz)
		mi.scale = Vector3(sc * 1.12, sc * 0.85, sc * 1.12)
		mi.rotation.y = rng.randf_range(0.0, TAU)
		add_child(mi)
		swim_obstacles.append(mi.transform * mi.get_aabb())
		placed_t += 1

	# Bundled aquascape_corals.glb reef centerpiece clusters
	var coral_pack := load("res://assets/models/aquascape_corals.glb") as PackedScene
	if coral_pack != null:
		for pos_xz: Vector2 in [Vector2(-4.2, 12.6), Vector2(3.8, 13.4), Vector2(-0.8, 9.6), Vector2(6.5, 10.2)]:
			var inst := coral_pack.instantiate() as Node3D
			inst.position = Vector3(pos_xz.x, bed_y(pos_xz.x, pos_xz.y) - 0.05, pos_xz.y)
			inst.scale = Vector3.ONE * 2.15
			inst.rotation.y = rng.randf_range(0.0, TAU)
			add_child(inst)


func _build_macrocystis_kelp_mesh() -> ArrayMesh:
	# Authentic Macrocystis giant kelp: undulating central stipe + 6 curved serrated side blades!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 12
	var verts: Array[Vector3] = []
	for iy in range(segs + 1):
		var t := float(iy) / float(segs)
		var y := t - 0.5
		var wx := sin(t * PI * 2.6) * 0.06
		var wz := cos(t * PI * 2.1) * 0.03
		var hw := lerpf(0.022, 0.010, t)
		verts.append(Vector3(wx - hw, y, wz))
		verts.append(Vector3(wx + hw, y, wz))
	for iy in range(segs):
		var a := iy * 2
		var b := a + 1
		var c := a + 3
		var d := a + 2
		st.add_vertex(verts[a]); st.add_vertex(verts[b]); st.add_vertex(verts[c])
		st.add_vertex(verts[a]); st.add_vertex(verts[c]); st.add_vertex(verts[d])
	# 6 alternating curving lateral kelp leaf blades
	for k in range(6):
		var kt := lerpf(0.14, 0.90, float(k) / 5.0)
		var y0 := kt - 0.5
		var sx: float = -1.0 if (k % 2 == 0) else 1.0
		var wx := sin(kt * PI * 2.6) * 0.06
		var wz := cos(kt * PI * 2.1) * 0.03
		var b_len := lerpf(0.28, 0.16, kt)
		var b_segs := 4
		var b_pts: Array[Vector3] = []
		for j in range(b_segs + 1):
			var u := float(j) / float(b_segs)
			var w := sin(u * PI) * 0.055
			var px := wx + sx * b_len * u
			var py := y0 + 0.04 * sin(u * PI * 0.8) - 0.04 * u * u
			var pz := wz + 0.035 * sin(u * PI)
			b_pts.append(Vector3(px, py + w, pz))
			b_pts.append(Vector3(px, py - w, pz))
		for j in range(b_segs):
			var a := j * 2
			var b := a + 1
			var c := a + 3
			var d := a + 2
			st.add_vertex(b_pts[a]); st.add_vertex(b_pts[b]); st.add_vertex(b_pts[c])
			st.add_vertex(b_pts[a]); st.add_vertex(b_pts[c]); st.add_vertex(b_pts[d])
	st.generate_normals()
	return st.commit()


func _build_kelp_forest_and_wreck() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 44219

	var kelp_m := _build_macrocystis_kelp_mesh()
	var kelp_mat := StandardMaterial3D.new()
	kelp_mat.vertex_color_use_as_albedo = true
	kelp_mat.albedo_color = Color.WHITE
	kelp_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	kelp_mat.roughness = 0.72

	var count := 130
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = kelp_m
	mm.instance_count = count
	var kelp_cols: Array[Color] = [Color("346e30"), Color("428036"), Color("5a8a32"), Color("285626")]

	for i in range(count):
		var kx := rng.randf_range(-14.5, 14.5)
		var kz := rng.randf_range(-7.8, 3.8)
		if absf(kx) < 2.6:
			kx += 3.2 if rng.randf() < 0.5 else -3.2
		var ky := bed_y(kx, kz)
		var h := rng.randf_range(3.2, 5.8)
		var w := rng.randf_range(1.6, 2.8)
		var pos := Vector3(kx, ky + h * 0.48, kz)
		var sc := Vector3(w, h, w * 0.75)
		var yaw := rng.randf_range(0.0, TAU)
		_kelp_data.append({"pos": pos, "scale": sc, "yaw": yaw, "phase": rng.randf_range(0.0, TAU)})
		mm.set_instance_transform(i, Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(sc), pos))
		mm.set_instance_color(i, kelp_cols[rng.randi() % kelp_cols.size()])

	_kelp_mm = MultiMeshInstance3D.new()
	_kelp_mm.name = "GiantKelpForest"
	_kelp_mm.multimesh = mm
	_kelp_mm.material_override = kelp_mat
	add_child(_kelp_mm)

	# Curved U-arched wooden shipwreck hull ribs, broken mast & iron anchor
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color("4f3e2f")
	wood_mat.roughness = 0.92
	var iron_mat := StandardMaterial3D.new()
	iron_mat.albedo_color = Color("3a4046")
	iron_mat.roughness = 0.65
	iron_mat.metallic = 0.68

	var wreck := Node3D.new()
	wreck.position = Vector3(-4.6, bed_y(-4.6, -2.0) - 0.14, -2.0)
	wreck.rotation = Vector3(0.08, 0.52, -0.14)
	add_child(wreck)

	var keel_m := BoxMesh.new()
	keel_m.size = Vector3(0.32, 0.34, 5.6)
	var keel := MeshInstance3D.new()
	keel.mesh = keel_m
	keel.material_override = wood_mat
	keel.position.y = 0.16
	wreck.add_child(keel)

	var rib_st := SurfaceTool.new()
	rib_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(6):
		var rz := lerpf(-2.3, 2.3, float(i) / 5.0)
		for sx: float in [-1.0, 1.0]:
			var segs := 6
			for j in range(segs):
				var t0 := float(j) / float(segs)
				var t1 := float(j + 1) / float(segs)
				var p0 := Vector3(sx * sin(t0 * PI * 0.52) * 1.25, 0.15 + pow(t0, 1.35) * 1.75, rz)
				var p1 := Vector3(sx * sin(t1 * PI * 0.52) * 1.25, 0.15 + pow(t1, 1.35) * 1.75, rz)
				var d := Vector3(0.0, 0.0, 0.14)
				var o := Vector3(sx * 0.12, 0.0, 0.0)
				rib_st.add_vertex(p0 - d); rib_st.add_vertex(p1 - d); rib_st.add_vertex(p1 + d)
				rib_st.add_vertex(p0 - d); rib_st.add_vertex(p1 + d); rib_st.add_vertex(p0 + d)
				rib_st.add_vertex(p0 + o - d); rib_st.add_vertex(p1 + o + d); rib_st.add_vertex(p1 + o - d)
				rib_st.add_vertex(p0 + o - d); rib_st.add_vertex(p0 + o + d); rib_st.add_vertex(p1 + o + d)
	rib_st.generate_normals()
	var ribs_mi := MeshInstance3D.new()
	ribs_mi.mesh = rib_st.commit()
	var r_mat := wood_mat.duplicate() as StandardMaterial3D
	r_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ribs_mi.material_override = r_mat
	wreck.add_child(ribs_mi)

	# Weathered fallen mast spar across ribs
	var mast_m := CylinderMesh.new()
	mast_m.top_radius = 0.09
	mast_m.bottom_radius = 0.14
	mast_m.height = 4.6
	var mast := MeshInstance3D.new()
	mast.mesh = mast_m
	mast.material_override = wood_mat
	mast.position = Vector3(0.95, 0.65, 0.4)
	mast.rotation_degrees = Vector3(72.0, 22.0, 18.0)
	wreck.add_child(mast)
	for solid: MeshInstance3D in [keel,ribs_mi,mast]:
		swim_obstacles.append(wreck.transform * solid.transform * solid.get_aabb())

	# Sculpted iron ship anchor resting on the sand beside wreck
	var anc := Node3D.new()
	anc.position = Vector3(2.2, 0.25, 1.8)
	anc.rotation_degrees = Vector3(68.0, -35.0, 18.0)
	wreck.add_child(anc)
	var shank_m := CylinderMesh.new()
	shank_m.top_radius = 0.045; shank_m.bottom_radius = 0.055; shank_m.height = 1.15
	var shank := MeshInstance3D.new()
	shank.mesh = shank_m; shank.material_override = iron_mat
	anc.add_child(shank)
	var stock_m := CylinderMesh.new()
	stock_m.top_radius = 0.032; stock_m.bottom_radius = 0.032; stock_m.height = 0.68
	var stock := MeshInstance3D.new()
	stock.mesh = stock_m; stock.material_override = iron_mat
	stock.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	stock.position.y = 0.42
	anc.add_child(stock)
	var fluke_m := TorusMesh.new()
	fluke_m.inner_radius = 0.26; fluke_m.outer_radius = 0.34; fluke_m.rings = 14; fluke_m.ring_segments = 6
	var fluke := MeshInstance3D.new()
	fluke.mesh = fluke_m; fluke.material_override = iron_mat
	fluke.position.y = -0.34; fluke.scale = Vector3(1.0, 0.62, 1.0)
	anc.add_child(fluke)


func _build_craggy_chimney_mesh(h: float, r_bot: float, r_top: float, seed_off: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ny := 10
	var na := 12
	var verts: Array[Vector3] = []
	for iy in range(ny + 1):
		var t := float(iy) / float(ny)
		var y := t * h
		var base_r := lerpf(r_bot, r_top, pow(t, 0.78))
		var ledge := 1.0 + 0.14 * sin(t * PI * 4.0 + seed_off)
		for ia in range(na + 1):
			var a := TAU * float(ia) / float(na)
			var crag := 1.0 + 0.22 * sin(a * 3.0 + t * 5.0 + seed_off) + 0.14 * cos(a * 5.0 - t * 4.0)
			var r := base_r * ledge * crag
			verts.append(Vector3(cos(a) * r, y, sin(a) * r))
	var stride := na + 1
	for iy in range(ny):
		for ia in range(na):
			var a := iy * stride + ia
			var b := a + 1
			var c := a + stride + 1
			var d := a + stride
			st.add_vertex(verts[a]); st.add_vertex(verts[b]); st.add_vertex(verts[c])
			st.add_vertex(verts[a]); st.add_vertex(verts[c]); st.add_vertex(verts[d])
	st.generate_normals()
	return st.commit()


func _build_abyss_vents_and_glow() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77312
	var vent_mat := StandardMaterial3D.new()
	vent_mat.albedo_color = Color("242b38")
	vent_mat.roughness = 0.94

	var magma_mat := StandardMaterial3D.new()
	magma_mat.albedo_color = Color("ff7a32")
	magma_mat.emission_enabled = true
	magma_mat.emission = Color("ff5c1a")
	magma_mat.emission_energy_multiplier = 2.4

	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.albedo_color = Color(0.24, 0.34, 0.44, 0.46)
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.roughness = 0.92

	var vents := [Vector3(-4.2, 0.0, -29.0), Vector3(4.8, 0.0, -31.5), Vector3(0.2, 0.0, -34.0)]
	var sph := SphereMesh.new()
	sph.radius = 0.22; sph.height = 0.40; sph.radial_segments = 8; sph.rings = 5

	for idx in range(vents.size()):
		var vp: Vector3 = vents[idx]
		var vy := bed_y(vp.x, vp.z)
		var vh := rng.randf_range(2.4, 3.6)
		var ch := MeshInstance3D.new()
		ch.mesh = _build_craggy_chimney_mesh(vh, 1.35, 0.42, float(idx) * 2.1)
		ch.material_override = vent_mat
		ch.position = Vector3(vp.x, vy - 0.15, vp.z)
		add_child(ch)
		swim_obstacles.append(ch.transform * ch.get_aabb())

		var rim := MeshInstance3D.new()
		var rm := TorusMesh.new()
		rm.inner_radius = 0.24; rm.outer_radius = 0.42; rm.rings = 14; rm.ring_segments = 6
		rim.mesh = rm
		rim.material_override = magma_mat
		rim.position = Vector3(vp.x, vy + vh - 0.18, vp.z)
		add_child(rim)

		var pl := OmniLight3D.new()
		pl.position = Vector3(vp.x, vy + vh + 0.5, vp.z)
		pl.light_color = Color("ff8038")
		pl.omni_range = 11.0
		pl.light_energy = 2.8
		add_child(pl)

		for _k in range(7):
			var sm := MeshInstance3D.new()
			sm.mesh = sph
			sm.material_override = smoke_mat
			add_child(sm)
			_vent_bubbles.append({
				"node": sm,
				"base": Vector3(vp.x + rng.randf_range(-0.20, 0.20), vy + vh - 0.10, vp.z + rng.randf_range(-0.20, 0.20)),
				"phase": rng.randf_range(0.0, 1.0),
				"speed": rng.randf_range(0.24, 0.44),
				"size": rng.randf_range(0.70, 1.30),
			})

	# Curved clustered hydrothermal tube worms crowned with glowing feathery plumes!
	var glow_cols: Array[Color] = [Color("4af5ff"), Color("a47eff"), Color("38f2c2"), Color("ff789a")]
	var stalk_mat := StandardMaterial3D.new()
	stalk_mat.albedo_color = Color("3a4654")
	stalk_mat.roughness = 0.85
	var plume_m := SphereMesh.new()
	plume_m.radius = 0.085; plume_m.height = 0.14; plume_m.radial_segments = 7; plume_m.rings = 4
	for i in range(18):
		var wx := rng.randf_range(-13.0, 13.0)
		var wz := rng.randf_range(-35.2, -23.0)
		var wy := bed_y(wx, wz)
		var c: Color = glow_cols[i % glow_cols.size()]
		var wm := StandardMaterial3D.new()
		wm.albedo_color = c
		wm.emission_enabled = true
		wm.emission = c
		wm.emission_energy_multiplier = 1.85
		var grp := Node3D.new()
		grp.position = Vector3(wx, wy - 0.06, wz)
		add_child(grp)
		for k in range(3):
			var sh := rng.randf_range(0.65, 1.45)
			var lean := Vector3(rng.randf_range(-0.28, 0.28), rng.randf_range(0.0, TAU), rng.randf_range(-0.28, 0.28))
			var stalk_m := CylinderMesh.new()
			stalk_m.top_radius = 0.042; stalk_m.bottom_radius = 0.056; stalk_m.height = sh; stalk_m.radial_segments = 7
			var stalk := MeshInstance3D.new()
			stalk.mesh = stalk_m; stalk.material_override = stalk_mat
			stalk.position = Vector3(sin(float(k) * 2.1) * 0.14, sh * 0.46, cos(float(k) * 2.1) * 0.14)
			stalk.rotation = lean
			grp.add_child(stalk)
			var plume := MeshInstance3D.new()
			plume.mesh = plume_m; plume.material_override = wm
			plume.position = Vector3(0.0, sh * 0.54, 0.0)
			stalk.add_child(plume)
