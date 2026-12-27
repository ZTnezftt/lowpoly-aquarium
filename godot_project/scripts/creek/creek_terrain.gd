extends Node3D
class_name CreekTerrain

# =============================================================================
# Mountain Creek Valley Terrain, Water Ribbon, Waterfall Grotto & Flora
# Unified metric scale (1.0 unit = 1.0 m) anchored to the 1.52 m foraging character:
# - Winding 34 m wadeable stream (Z in [-22.0, 12.0]), width 4.3-5.3 m
# - 3 terraced pools: 下游浅滩 (0.42 m), 青石溪潭 (0.60 m), 林荫清潭 (0.80 m)
# - Water depth: ankle-deep shallows (~0.18-0.24 m), knee-deep pools (~0.34-0.46 m)
# - MultiMesh river cobbles, stepping stones, reeds/cattails, ferns, wildflowers
# - Real aquascape_rocks.glb, aquascape_driftwood.glb & detail_/low_ aquatic plants
# - Tall broadleaf & conifer valley forest (5.5-9.5 m) + misty distant mountains
# =============================================================================

const WATER_SHADER = preload("res://shaders/creek_water.gdshader")
const BED_SHADER = preload("res://shaders/creek_bed.gdshader")

const Z_MIN := -22.0
const Z_MAX := 12.0

const ZONE_NAMES := ["下游浅滩", "青石溪潭", "林荫清潭"]
const ZONE_DESCS := [
	"下游浅滩 · 暖阳卵石与小鱼群",
	"青石溪潭 · 苔石深潭与溪虾",
	"林荫清潭 · 飞瀑秘境与珍稀生物",
]
const ZONE_Z := [6.2, -3.2, -14.2]

const RIPPLE_SLOTS := 12

var water_mat: ShaderMaterial
var bed_mat: ShaderMaterial
var boulder_obstacles: Array[Dictionary] = []
var _plant_nodes: Array[Dictionary] = [] # {fine, low}
var _cascade_mat: ShaderMaterial
var _foam_bubbles: Array[Dictionary] = []
var _detailed := true
var _clock := 0.0
var _ripples: Array[Vector4] = []
var _ripple_cursor := 0
var _wave_data := PackedVector4Array()


static func center_x(z: float) -> float:
	return sin(z * 0.16) * 1.45 + cos(z * 0.08) * 0.45


static func channel_half_width(z: float) -> float:
	return 2.25 + 0.45 * sin(z * 0.28 + 0.5)


static func _smooth01(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / maxf(0.0001, edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


# Matches creek_bed.gdshader & creek_water.gdshader identically
static func water_y(z: float) -> float:
	var t1 := 1.0 - _smooth01(1.4, 3.6, z)
	var t2 := 1.0 - _smooth01(-9.6, -7.4, z)
	return 0.42 + t1 * 0.18 + t2 * 0.20


static func bed_y(x: float, z: float) -> float:
	var cx := center_x(z)
	var hw := channel_half_width(z)
	var wy := water_y(z)
	var lat := absf(x - cx)
	var ripple := 0.020 * sin(x * 2.8 + z * 1.7) * cos(z * 2.2 - x * 1.6)

	# Ankle-deep downstream shallows (~0.20-0.25 m), knee-deep mid/headwater pools (~0.36-0.46 m)
	var pool_boost := 0.14 * exp(-pow((z + 3.2) / 4.2, 2.0)) + 0.20 * exp(-pow((z + 14.2) / 3.8, 2.0))
	var riffle_lift := 0.08 * exp(-pow((z - 2.5) / 1.0, 2.0)) + 0.08 * exp(-pow((z + 8.5) / 1.05, 2.0))
	var max_depth := clampf(0.24 + pool_boost - riffle_lift, 0.16, 0.46)

	# Upstream rock cliff amphitheater rising behind the headwater waterfall
	var cliff := 0.0
	if z < -19.2:
		cliff = pow(_smooth01(-19.2, -23.8, z), 1.35) * 4.4
		# Wrap cliff inward around the waterfall grotto
		var wrap := _smooth01(1.8, 6.2, lat) * _smooth01(-17.8, -22.5, z) * 1.6
		cliff += wrap

	if lat < hw:
		var u := lat / hw
		var bowl := 1.0 - pow(u, 2.6)
		return wy - max_depth * bowl + ripple * (1.0 - u * 0.55) + cliff
	else:
		var bank_d := lat - hw
		var shore := _smooth01(0.0, 1.35, bank_d) * 0.36
		var terrace := _smooth01(1.35, 4.8, bank_d) * 0.78
		var slope := pow(maxf(0.0, bank_d - 3.6) * 0.16, 1.32) * 3.8
		var undul := 0.26 * sin(z * 0.22 + x * 0.24) * _smooth01(0.8, 4.2, bank_d)
		return wy + shore + terrace + slope + undul + ripple * 0.4 + cliff


static func zone_of_z(z: float) -> int:
	if z >= 2.5:
		return 0
	if z >= -8.5:
		return 1
	return 2


static func zone_name(zone_idx: int) -> String:
	return ZONE_NAMES[clampi(zone_idx, 0, ZONE_NAMES.size() - 1)]


static func zone_desc(zone_idx: int) -> String:
	return ZONE_DESCS[clampi(zone_idx, 0, ZONE_DESCS.size() - 1)]


func build(detailed: bool, shader_caustics: Shader = null) -> void:
	_detailed = detailed
	boulder_obstacles.clear()
	_plant_nodes.clear()
	_foam_bubbles.clear()
	_init_ripples()

	_build_bed_mesh()
	_build_water_ribbon()
	_build_river_cobbles()
	_build_upstream_cascade()
	_build_boulders_and_logs(shader_caustics)
	_build_aquatic_plants(shader_caustics)
	_build_trees_and_ferns()
	_build_distant_mountains()
	set_detailed(detailed)


func _init_ripples() -> void:
	_ripples.clear()
	for _i in range(RIPPLE_SLOTS):
		_ripples.append(Vector4(0.0, 0.0, 8.0, 0.0))
	_wave_data.resize(RIPPLE_SLOTS)


func add_ripple(wx: float, wz: float, amp: float = 0.75) -> void:
	if _ripples.size() < RIPPLE_SLOTS:
		return
	_ripples[_ripple_cursor] = Vector4(wx, wz, 0.02, clampf(amp, 0.1, 1.0))
	_ripple_cursor = (_ripple_cursor + 1) % RIPPLE_SLOTS


func step(dt: float) -> void:
	_clock += dt
	for i in range(_ripples.size()):
		var r: Vector4 = _ripples[i]
		if r.w > 0.001:
			r.z += dt * 0.90
			if r.z > 2.8:
				r.w = 0.0
			_ripples[i] = r
		_wave_data[i] = Vector4(r.x, r.y, r.z, r.w * exp(-r.z * 1.55) if r.w > 0.001 else 0.0)
	if water_mat:
		water_mat.set_shader_parameter("net_ripples", _wave_data)

	for b in _foam_bubbles:
		var node: MeshInstance3D = b["node"]
		var phase: float = float(b["phase"]) + dt * float(b["speed"])
		b["phase"] = phase
		var t := fmod(phase, 1.0)
		var base_p: Vector3 = b["base"]
		node.position = base_p + Vector3(sin(phase * 3.0) * 0.08, sin(t * PI) * 0.22, t * 0.85)
		var sc := 0.45 + 0.75 * sin(t * PI)
		node.scale = Vector3.ONE * float(b["size"]) * sc


func set_detailed(value: bool) -> void:
	_detailed = value
	if bed_mat:
		bed_mat.set_shader_parameter("facet_blend", 0.0 if value else 0.72)
	for pair in _plant_nodes:
		var fine_n: Node3D = pair["fine"]
		var low_n: Node3D = pair["low"]
		if is_instance_valid(fine_n):
			fine_n.visible = value
		if is_instance_valid(low_n):
			low_n.visible = not value


func _build_bed_mesh() -> void:
	var nx := 96
	var nz := 148
	var x0 := -24.0
	var x1 := 24.0
	var z0 := -24.5
	var z1 := 15.0

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_sand_shallow := Color(0.58, 0.51, 0.38)
	var c_sand_deep := Color(0.28, 0.30, 0.26)
	var c_wet_pebble := Color(0.26, 0.25, 0.21)
	var c_moss := Color(0.24, 0.38, 0.16)
	var c_meadow := Color(0.32, 0.46, 0.20)
	var c_forest := Color(0.20, 0.32, 0.15)
	var c_slate := Color(0.30, 0.36, 0.39)

	var stride := nx + 1
	var verts: Array[Vector3] = []
	var cols: Array[Color] = []
	verts.resize(stride * (nz + 1))
	cols.resize(stride * (nz + 1))

	for iz in range(nz + 1):
		var z := lerpf(z0, z1, float(iz) / float(nz))
		var wy := water_y(z)
		for ix in range(nx + 1):
			var x := lerpf(x0, x1, float(ix) / float(nx))
			var y := bed_y(x, z)
			var idx := iz * stride + ix
			verts[idx] = Vector3(x, y, z)
			var depth := wy - y
			var col: Color
			if depth > 0.0:
				var dt := clampf(depth / 0.42, 0.0, 1.0)
				col = c_sand_shallow.lerp(c_sand_deep, dt)
			elif z < -19.0 and y > wy + 0.35:
				var rt := clampf((y - wy) / 2.6, 0.0, 1.0)
				col = c_wet_pebble.lerp(c_slate, rt)
			else:
				var h := y - wy
				if h < 0.20:
					col = c_wet_pebble.lerp(c_moss, _smooth01(0.03, 0.20, h))
				elif h < 1.2:
					col = c_moss.lerp(c_meadow, _smooth01(0.20, 1.15, h))
				else:
					col = c_meadow.lerp(c_forest, _smooth01(1.2, 3.8, h))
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
	mi.name = "CreekBed"
	mi.mesh = st.commit()
	bed_mat = ShaderMaterial.new()
	bed_mat.shader = BED_SHADER
	bed_mat.set_shader_parameter("facet_blend", 0.0 if _detailed else 0.72)
	mi.material_override = bed_mat
	add_child(mi)


func _build_water_ribbon() -> void:
	var n_along := 136
	var n_across := 22
	var z0 := -21.8
	var z1 := 13.0

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stride := n_across + 1
	var verts: Array[Vector3] = []
	verts.resize(stride * (n_along + 1))

	for iz in range(n_along + 1):
		var z := lerpf(z0, z1, float(iz) / float(n_along))
		var cx := center_x(z)
		var hw := channel_half_width(z) + 0.55
		var wy := water_y(z)
		for ix in range(n_across + 1):
			var u := lerpf(-1.0, 1.0, float(ix) / float(n_across))
			var x := cx + u * hw
			verts[iz * stride + ix] = Vector3(x, wy, z)

	for iz in range(n_along):
		for ix in range(n_across):
			var a := iz * stride + ix
			var b := a + 1
			var c := a + stride + 1
			var d := a + stride
			st.add_vertex(verts[a]); st.add_vertex(verts[b]); st.add_vertex(verts[c])
			st.add_vertex(verts[a]); st.add_vertex(verts[c]); st.add_vertex(verts[d])

	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "CreekWater"
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water_mat = ShaderMaterial.new()
	water_mat.shader = WATER_SHADER
	water_mat.set_shader_parameter("net_ripples", _wave_data)
	mi.material_override = water_mat
	add_child(mi)


func _build_river_cobbles() -> void:
	# Rounded river pebbles/cobbles scattered heavily across bed, riffles, and wet shoreline
	var cobble_m := SphereMesh.new()
	cobble_m.radius = 0.5
	cobble_m.height = 0.58
	cobble_m.radial_segments = 8
	cobble_m.rings = 4

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.76
	mat.albedo_color = Color.WHITE

	var rng := RandomNumberGenerator.new()
	rng.seed = 40821
	var count := 420
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = cobble_m
	mm.instance_count = count

	var hues: Array[Color] = [
		Color("6f7675"), # slate grey
		Color("8c826e"), # warm river tan
		Color("525d56"), # mossy river stone
		Color("9a958b"), # pale granite
	]

	var placed := 0
	var attempts := 0
	while placed < count and attempts < 2400:
		attempts += 1
		var z := rng.randf_range(-20.2, 11.4)
		var cx := center_x(z)
		var hw := channel_half_width(z)
		# Concentrate more cobbles near banks and riffles
		var lat := rng.randf_range(-hw * 1.18, hw * 1.18)
		var x := cx + lat
		var y := bed_y(x, z)
		var wy := water_y(z)
		var d := rng.randf_range(0.08, 0.30)
		if absf(lat) > hw * 0.72:
			d *= rng.randf_range(1.0, 1.35)
		var sx := d * rng.randf_range(0.85, 1.35)
		var sy := d * rng.randf_range(0.45, 0.78)
		var sz := d * rng.randf_range(0.80, 1.30)
		var basis := Basis.from_euler(Vector3(
			rng.randf_range(-0.18, 0.18),
			rng.randf_range(0.0, TAU),
			rng.randf_range(-0.18, 0.18)
		)).scaled(Vector3(sx, sy, sz))
		mm.set_instance_transform(placed, Transform3D(basis, Vector3(x, y + sy * 0.14 - 0.02, z)))
		var col: Color = hues[rng.randi() % hues.size()]
		if y < wy:
			col = col.darkened(0.14)
		mm.set_instance_color(placed, col)
		placed += 1

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "RiverCobbles"
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)

	# Flat natural river flagstones bridging the downstream shallows (z ~ 7.2)
	var step_z := 7.2
	var step_cx := center_x(step_z)
	var step_cols: Array[Color] = [Color("646d68"), Color("736e63"), Color("5a635e"), Color("7d7668"), Color("636a65")]
	for i in range(5):
		var sx := step_cx + lerpf(-1.85, 1.85, float(i) / 4.0)
		var sz := step_z + sin(float(i) * 1.4) * 0.24
		var sy := water_y(sz) - 0.015
		var step_mat := StandardMaterial3D.new()
		step_mat.albedo_color = step_cols[i]
		step_mat.roughness = 0.80
		var slab := SphereMesh.new()
		slab.radius = rng.randf_range(0.30, 0.39)
		slab.height = 0.30
		slab.radial_segments = 11
		slab.rings = 5
		var smi := MeshInstance3D.new()
		smi.mesh = slab
		smi.material_override = step_mat
		smi.position = Vector3(sx, sy - 0.06, sz)
		smi.scale = Vector3(1.18, 0.68, 0.86)
		smi.rotation.y = rng.randf_range(0.0, TAU)
		add_child(smi)


func _build_upstream_cascade() -> void:
	var cz := -20.8
	var cx := center_x(cz)
	var wy := water_y(cz)

	_cascade_mat = ShaderMaterial.new()
	_cascade_mat.shader = Shader.new()
	_cascade_mat.shader.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
void fragment() {
	float s1 = sin(UV.x * 24.0 + sin(UV.y * 9.0 - TIME * 4.8)) * 0.5 + 0.5;
	float s2 = cos(UV.x * 40.0 - UV.y * 15.0 + TIME * 6.4) * 0.5 + 0.5;
	float foam = smoothstep(0.30, 0.82, s1 * 0.62 + s2 * 0.52);
	float foot = smoothstep(0.68, 1.0, UV.y);
	float edge = smoothstep(0.0, 0.16, UV.x) * smoothstep(1.0, 0.84, UV.x);
	vec3 col = mix(vec3(0.36, 0.74, 0.80), vec3(0.95, 0.99, 1.0), clamp(foam * 0.74 + foot * 0.58, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.20;
	ALPHA = clamp((0.42 + foam * 0.36 + foot * 0.28) * edge, 0.0, 0.88);
}"""

	# Main cascade + two flanking rocky side trickles
	var sheets := [
		{"dx": 0.0, "dz": 0.0, "w": 2.15, "top": 3.45, "bulge": 0.78},
		{"dx": -1.45, "dz": 0.32, "w": 0.72, "top": 2.45, "bulge": 0.52},
		{"dx": 1.38, "dz": 0.28, "w": 0.68, "top": 2.25, "bulge": 0.48},
	]
	for sh_spec in sheets:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var nx := 12
		var ny := 10
		var width: float = float(sh_spec["w"])
		var top_y: float = wy + float(sh_spec["top"])
		var bot_y: float = wy - 0.10
		var bulge_amp: float = float(sh_spec["bulge"])
		var ox: float = cx + float(sh_spec["dx"])
		var oz: float = cz + float(sh_spec["dz"])
		var verts: Array[Vector3] = []
		var uvs: Array[Vector2] = []
		for iy in range(ny + 1):
			var ty := float(iy) / float(ny)
			var y := lerpf(top_y, bot_y, ty)
			var bulge := sin(ty * PI * 0.65) * bulge_amp + ty * 0.45
			for ix in range(nx + 1):
				var tx := float(ix) / float(nx)
				var x := ox + lerpf(-width * 0.5, width * 0.5, tx)
				var edge_curve := absf(tx - 0.5) * 0.18
				verts.append(Vector3(x, y, oz + bulge - edge_curve))
				uvs.append(Vector2(tx, ty))
		var stride := nx + 1
		for iy in range(ny):
			for ix in range(nx):
				var a := iy * stride + ix
				var b := a + 1
				var c := a + stride + 1
				var d := a + stride
				st.set_uv(uvs[a]); st.add_vertex(verts[a])
				st.set_uv(uvs[b]); st.add_vertex(verts[b])
				st.set_uv(uvs[c]); st.add_vertex(verts[c])
				st.set_uv(uvs[a]); st.add_vertex(verts[a])
				st.set_uv(uvs[c]); st.add_vertex(verts[c])
				st.set_uv(uvs[d]); st.add_vertex(verts[d])
		st.generate_normals()
		var fall := MeshInstance3D.new()
		fall.mesh = st.commit()
		fall.material_override = _cascade_mat
		fall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fall)

	# Rolling plunge-pool foam spheres at cascade base
	var rng := RandomNumberGenerator.new()
	rng.seed = 7731
	var foam_mat := StandardMaterial3D.new()
	foam_mat.albedo_color = Color(0.95, 0.99, 1.0, 0.72)
	foam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	foam_mat.roughness = 0.4
	var sph := SphereMesh.new()
	sph.radial_segments = 8
	sph.rings = 5
	sph.radius = 0.18
	sph.height = 0.28
	for _i in range(22):
		var bm := MeshInstance3D.new()
		bm.mesh = sph
		bm.material_override = foam_mat
		bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(bm)
		_foam_bubbles.append({
			"node": bm,
			"base": Vector3(cx + rng.randf_range(-1.45, 1.45), wy - 0.02, cz + rng.randf_range(0.85, 1.45)),
			"phase": rng.randf_range(0.0, 1.0),
			"speed": rng.randf_range(0.45, 0.85),
			"size": rng.randf_range(0.55, 1.35),
		})

	# Concentric mist/foam ring in the plunge pool
	var ring_m := TorusMesh.new()
	ring_m.inner_radius = 1.25
	ring_m.outer_radius = 1.55
	ring_m.rings = 28
	ring_m.ring_segments = 6
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.92, 0.98, 1.0, 0.34)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.roughness = 0.3
	var ring_mi := MeshInstance3D.new()
	ring_mi.mesh = ring_m
	ring_mi.material_override = ring_mat
	ring_mi.position = Vector3(cx, wy + 0.015, cz + 1.45)
	ring_mi.scale = Vector3(1.15, 0.18, 0.72)
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring_mi)


func _build_boulders_and_logs(shader_caustics: Shader) -> void:
	var rocks_path := "res://assets/models/aquascape_rocks.glb"
	var rock_meshes: Array[Mesh] = []
	if ResourceLoader.exists(rocks_path):
		var packed := load(rocks_path) as PackedScene
		if packed:
			var inst := packed.instantiate()
			for ch in inst.get_children():
				if ch is MeshInstance3D and (ch as MeshInstance3D).mesh != null:
					rock_meshes.append((ch as MeshInstance3D).mesh)
			inst.free()

	var rock_mat: Material
	if shader_caustics != null:
		var sm := ShaderMaterial.new()
		sm.shader = shader_caustics
		sm.set_shader_parameter("surface_kind", 1)
		sm.set_shader_parameter("roughness_val", 0.86)
		sm.set_shader_parameter("albedo_scale", 0.90)
		sm.set_shader_parameter("facet_blend", 0.42)
		sm.set_shader_parameter("water_level", 0.80)
		sm.set_shader_parameter("caustic_strength", 0.24)
		rock_mat = sm
	else:
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.86
		rock_mat = m

	var rng := RandomNumberGenerator.new()
	rng.seed = 202612
	var fall_cx := center_x(-20.8)

	# Dramatic Seiryu cliff boulders framing the waterfall grotto tightly (2.2 - 4.4 m)
	var cliff_specs := [
		[Vector3(fall_cx - 1.95, 0.0, -20.1), 3.1],
		[Vector3(fall_cx + 1.90, 0.0, -20.0), 3.2],
		[Vector3(fall_cx - 1.25, 0.0, -21.1), 3.9],
		[Vector3(fall_cx + 1.25, 0.0, -21.0), 3.7],
		[Vector3(fall_cx - 3.35, 0.0, -19.2), 2.8],
		[Vector3(fall_cx + 3.25, 0.0, -19.0), 2.9],
		[Vector3(fall_cx + 0.05, 0.0, -21.5), 4.4],
	]
	for spec in cliff_specs:
		var p: Vector3 = spec[0]
		var sc: float = float(spec[1])
		_spawn_rock(rock_meshes, rock_mat, p.x, p.z, sc, rng, false, -0.25 * sc)

	# Overhanging upper ledge behind the main waterfall crest
	var ledge := _spawn_rock(rock_meshes, rock_mat, fall_cx, -20.8, 2.5, rng, false, 0.0)
	if ledge != null:
		ledge.position.y = water_y(-20.8) + 3.05
		ledge.scale = Vector3(4.2, 1.65, 2.4)

	# Bank boulders (0.65 - 1.85 m) & submerged pool boulders (0.38 - 0.78 m)
	var z := -18.5
	while z <= 10.6:
		var cx := center_x(z)
		var hw := channel_half_width(z)
		for side: float in [-1.0, 1.0]:
			if rng.randf() < 0.78:
				var bx: float = cx + side * (hw + rng.randf_range(-0.22, 1.25))
				var bz := z + rng.randf_range(-0.55, 0.55)
				var sc := rng.randf_range(0.75, 1.75)
				_spawn_rock(rock_meshes, rock_mat, bx, bz, sc, rng, absf(bx - cx) < hw + 0.15)
		if rng.randf() < 0.42 and z > -16.8 and z < 8.6:
			var rx := cx + rng.randf_range(-hw * 0.62, hw * 0.62)
			var rz := z + rng.randf_range(-0.45, 0.45)
			var rsc := rng.randf_range(0.42, 0.82)
			_spawn_rock(rock_meshes, rock_mat, rx, rz, rsc, rng, true)
		z += 1.65

	# Sculpted gnarled curved mossy fallen logs w/ flared root stump, forked limb & shelf mushrooms!
	var wood_placements := [
		{"z": -5.6, "lat_f": -0.78, "len": 2.35, "ry": 0.48},
		{"z": -12.8, "lat_f": 0.76, "len": 2.15, "ry": -0.58},
	]
	var bark_log_mat := StandardMaterial3D.new()
	bark_log_mat.albedo_color = Color("5a402b")
	bark_log_mat.roughness = 0.90
	var moss_cap_mat := StandardMaterial3D.new()
	moss_cap_mat.albedo_color = Color("466e34")
	moss_cap_mat.roughness = 0.88
	var shroom_mat := StandardMaterial3D.new()
	shroom_mat.albedo_color = Color("d8b98a")
	shroom_mat.roughness = 0.76
	for wp in wood_placements:
		var wz: float = float(wp["z"])
		var wx: float = center_x(wz) + channel_half_width(wz) * float(wp["lat_f"])
		var log_len: float = float(wp["len"])
		var lgrp := Node3D.new()
		lgrp.position = Vector3(wx, bed_y(wx, wz) + 0.06, wz)
		lgrp.rotation = Vector3(0.05, float(wp["ry"]), 0.03)
		add_child(lgrp)

		var l_st := SurfaceTool.new()
		l_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var l_segs := 12
		var l_sides := 9
		var l_verts: Array[Vector3] = []
		for i in range(l_segs + 1):
			var t := float(i) / float(l_segs)
			var lx := lerpf(-log_len * 0.5, log_len * 0.5, t)
			var ly := sin(t * PI) * 0.07
			var lz := cos(t * PI * 1.6) * 0.08
			var r := lerpf(0.16, 0.085, t) * (1.0 + 0.25 * pow(maxf(0.0, 1.0 - t * 4.0), 2.0))
			for j in range(l_sides):
				var a := TAU * float(j) / float(l_sides)
				l_verts.append(Vector3(lx, ly + sin(a) * r, lz + cos(a) * r))
		for i in range(l_segs):
			var r0 := i * l_sides
			var r1 := (i + 1) * l_sides
			for j in range(l_sides):
				var jn := (j + 1) % l_sides
				l_st.add_vertex(l_verts[r0 + j]); l_st.add_vertex(l_verts[r1 + jn]); l_st.add_vertex(l_verts[r1 + j])
				l_st.add_vertex(l_verts[r0 + j]); l_st.add_vertex(l_verts[r0 + jn]); l_st.add_vertex(l_verts[r1 + jn])
		l_st.generate_normals()
		var main_mi := MeshInstance3D.new()
		main_mi.mesh = l_st.commit()
		main_mi.material_override = bark_log_mat
		lgrp.add_child(main_mi)

		# Forked branch stub
		var stub_m := CylinderMesh.new()
		stub_m.top_radius = 0.022; stub_m.bottom_radius = 0.056; stub_m.height = 0.58; stub_m.radial_segments = 7
		var stub_mi := MeshInstance3D.new()
		stub_mi.mesh = stub_m; stub_mi.material_override = bark_log_mat
		stub_mi.position = Vector3(0.28, 0.17, 0.05)
		stub_mi.rotation_degrees = Vector3(24.0, 0.0, 38.0)
		lgrp.add_child(stub_mi)

		# Soft mossy cushions & shelf bracket mushrooms
		for mx: float in [-0.52, 0.04, 0.46]:
			var mm_sph := SphereMesh.new()
			mm_sph.radius = 0.13; mm_sph.height = 0.09; mm_sph.radial_segments = 8; mm_sph.rings = 4
			var mmi_cap := MeshInstance3D.new()
			mmi_cap.mesh = mm_sph; mmi_cap.material_override = moss_cap_mat
			mmi_cap.scale = Vector3(1.55, 0.58, 0.88)
			mmi_cap.position = Vector3(mx, 0.125, 0.0)
			lgrp.add_child(mmi_cap)
		for sh_x: float in [-0.62, -0.44, -0.28]:
			var sh_m := SphereMesh.new()
			sh_m.radius = 0.055; sh_m.height = 0.028; sh_m.radial_segments = 7; sh_m.rings = 3
			var sh_mi := MeshInstance3D.new()
			sh_mi.mesh = sh_m; sh_mi.material_override = shroom_mat
			sh_mi.position = Vector3(sh_x, 0.04, 0.145)
			lgrp.add_child(sh_mi)
		boulder_obstacles.append({"pos": Vector3(wx, bed_y(wx, wz), wz), "r": 0.46})

	# Rustic wooden trail marker post near downstream shallows bank
	_build_trail_marker(center_x(5.8) - channel_half_width(5.8) - 1.15, 5.8)
	# Stacked river-stone cairn near 青石溪潭 edge
	_build_stone_cairn(center_x(-1.8) + channel_half_width(-1.8) + 0.72, -1.8)


func _build_trail_marker(x: float, z: float) -> void:
	var y := bed_y(x, z)
	var grp := Node3D.new()
	grp.position = Vector3(x, y - 0.06, z)
	grp.rotation.y = 0.42
	add_child(grp)

	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color("7b5a3c")
	wood_mat.roughness = 0.88
	var sign_mat := StandardMaterial3D.new()
	sign_mat.albedo_color = Color("b99262")
	sign_mat.roughness = 0.78

	var post_m := CylinderMesh.new()
	post_m.top_radius = 0.055
	post_m.bottom_radius = 0.068
	post_m.height = 1.28
	post_m.radial_segments = 8
	var post := MeshInstance3D.new()
	post.mesh = post_m
	post.material_override = wood_mat
	post.position.y = 0.64
	grp.add_child(post)

	var board_m := BoxMesh.new()
	board_m.size = Vector3(0.56, 0.22, 0.04)
	var board := MeshInstance3D.new()
	board.mesh = board_m
	board.material_override = sign_mat
	board.position = Vector3(0.18, 1.06, 0.045)
	board.rotation.z = -0.05
	grp.add_child(board)


func _build_stone_cairn(x: float, z: float) -> void:
	var y := bed_y(x, z)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("78807d")
	mat.roughness = 0.82
	var cur_y := y - 0.03
	var sizes := [0.22, 0.16, 0.11, 0.075]
	for i in range(sizes.size()):
		var r: float = sizes[i]
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 1.15
		sm.radial_segments = 8
		sm.rings = 4
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		mi.material_override = mat
		mi.scale = Vector3(1.18, 0.62, 1.04)
		var h := r * 1.15 * 0.62
		mi.position = Vector3(x + sin(float(i) * 1.7) * 0.015, cur_y + h * 0.45, z)
		cur_y += h * 0.78
		add_child(mi)


func _apply_material_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for ch in node.get_children():
		_apply_material_recursive(ch, mat)


func _spawn_rock(rock_meshes: Array[Mesh], mat: Material, x: float, z: float, sc: float, rng: RandomNumberGenerator, add_obstacle: bool, y_bias: float = -0.10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if not rock_meshes.is_empty():
		mi.mesh = rock_meshes[rng.randi() % rock_meshes.size()]
	else:
		var sm := SphereMesh.new()
		sm.radius = 0.42
		sm.height = 0.65
		sm.radial_segments = 7
		sm.rings = 4
		mi.mesh = sm
	mi.material_override = mat
	var sy := bed_y(x, z)
	mi.position = Vector3(x, sy + y_bias * sc if y_bias == -0.10 else sy + y_bias, z)
	mi.rotation = Vector3(rng.randf_range(-0.14, 0.14), rng.randf_range(0.0, TAU), rng.randf_range(-0.14, 0.14))
	mi.scale = Vector3(sc * rng.randf_range(0.85, 1.25), sc * rng.randf_range(0.75, 1.15), sc * rng.randf_range(0.85, 1.25))
	add_child(mi)
	if add_obstacle:
		boulder_obstacles.append({"pos": Vector3(x, sy, z), "r": 0.30 * sc})
	return mi


func _build_aquatic_plants(shader_caustics: Shader) -> void:
	# Realistic greens dominate mountain streams; tigerlotus kept sparse along calm deep pools
	var specs := [
		{"fine": "res://assets/models/detail_vallisneria.glb", "low": "res://assets/models/low_vallisneria.glb", "sway": 0.040, "target_h": 0.36},
		{"fine": "res://assets/models/detail_hairgrass.glb", "low": "res://assets/models/low_hairgrass.glb", "sway": 0.025, "target_h": 0.24},
		{"fine": "res://assets/models/detail_anubias.glb", "low": "res://assets/models/low_anubias.glb", "sway": 0.016, "target_h": 0.25},
		{"fine": "res://assets/models/detail_corkscrewval.glb", "low": "res://assets/models/low_corkscrewval.glb", "sway": 0.036, "target_h": 0.34},
		{"fine": "res://assets/models/detail_tigerlotus.glb", "low": "res://assets/models/low_tigerlotus.glb", "sway": 0.022, "target_h": 0.30},
	]
	var fine_scenes: Array[PackedScene] = []
	var low_scenes: Array[PackedScene] = []
	for s in specs:
		fine_scenes.append(load(String(s["fine"])) as PackedScene)
		low_scenes.append(load(String(s["low"])) as PackedScene)

	var rng := RandomNumberGenerator.new()
	rng.seed = 55091
	var lotus_placed := 0
	var z := -18.5
	while z <= 10.6:
		var cx := center_x(z)
		var hw := channel_half_width(z)
		var wy := water_y(z)
		for _k in range(3):
			var side: float = -1.0 if rng.randf() < 0.5 else 1.0
			var px := cx + side * rng.randf_range(hw * 0.42, hw * 0.94)
			var pz := z + rng.randf_range(-0.65, 0.65)
			var py := bed_y(px, pz)
			if wy - py < 0.07:
				continue
			var idx := rng.randi() % 4
			if z < -2.0 and lotus_placed < 3 and rng.randf() < 0.14:
				idx = 4
				lotus_placed += 1
			var rot_y := rng.randf_range(0.0, TAU)
			var target_h: float = float(specs[idx]["target_h"]) * rng.randf_range(0.82, 1.18)
			var sway: float = float(specs[idx]["sway"])

			var f_node: Node3D = fine_scenes[idx].instantiate() as Node3D if fine_scenes[idx] else Node3D.new()
			var l_node: Node3D = low_scenes[idx].instantiate() as Node3D if low_scenes[idx] else Node3D.new()
			for node in [f_node, l_node]:
				var box := _compute_local_aabb(node)
				var raw_h := maxf(0.05, box.size.y)
				var sc := target_h / raw_h
				node.position = Vector3(px, py - 0.015, pz)
				node.rotation.y = rot_y
				node.scale = Vector3.ONE * sc
				if shader_caustics != null:
					_apply_plant_shader(node, shader_caustics, sway, wy)
				add_child(node)
			_plant_nodes.append({"fine": f_node, "low": l_node})
		z += 1.10


func _compute_local_aabb(root: Node3D) -> AABB:
	var result := AABB()
	var has_box := false
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var n: Node = pair[0]
		var xf: Transform3D = pair[1]
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				var b := xf * mi.mesh.get_aabb()
				result = b if not has_box else result.merge(b)
				has_box = true
		for ch in n.get_children():
			if ch is Node3D:
				stack.append([ch, xf * (ch as Node3D).transform])
			else:
				stack.append([ch, xf])
	return result


func _apply_plant_shader(node: Node, sh: Shader, sway: float, wy: float) -> void:
	if node is MeshInstance3D:
		var sm := ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("botanical", true)
		sm.set_shader_parameter("sway_amount", sway)
		sm.set_shader_parameter("water_level", wy)
		sm.set_shader_parameter("caustic_strength", 0.24)
		sm.set_shader_parameter("roughness_val", 0.68)
		sm.set_shader_parameter("flow_origin", Vector3(0.0, wy, -20.0))
		sm.set_shader_parameter("flow_dir", Vector3(0.0, 0.0, 1.0))
		(node as MeshInstance3D).material_override = sm
	for ch in node.get_children():
		_apply_plant_shader(ch, sh, sway, wy)


func _build_trees_and_ferns() -> void:
	var bark_mat := StandardMaterial3D.new()
	bark_mat.albedo_color = Color("6b4f37")
	bark_mat.roughness = 0.90

	var pine_bark_mat := StandardMaterial3D.new()
	pine_bark_mat.albedo_color = Color("563e2c")
	pine_bark_mat.roughness = 0.92

	var leaf_palette: Array[Color] = [
		Color("4b7a38"),
		Color("5f9040"),
		Color("78a348"),
		Color("3b6731"),
	]
	var pine_palette: Array[Color] = [
		Color("2e5536"),
		Color("37653e"),
		Color("264730"),
	]
	var leaf_mats: Array[StandardMaterial3D] = []
	for col in leaf_palette:
		var lm := StandardMaterial3D.new()
		lm.albedo_color = col
		lm.roughness = 0.80
		leaf_mats.append(lm)
	var pine_mats: Array[StandardMaterial3D] = []
	for col in pine_palette:
		var pm := StandardMaterial3D.new()
		pm.albedo_color = col
		pm.roughness = 0.82
		pine_mats.append(pm)

	var rng := RandomNumberGenerator.new()
	rng.seed = 81203

	# Tall mountain broadleaf & cedar/pine forest (5.5 - 9.5 m)
	var z := -20.5
	while z <= 11.2:
		var cx := center_x(z)
		var hw := channel_half_width(z)
		for side: float in [-1.0, 1.0]:
			var density := 0.92 if z < -7.0 else 0.72
			var rows := 2
			for row_i in range(rows):
				if rng.randf() > density:
					continue
				var dist_out := rng.randf_range(2.2, 4.6) if row_i == 0 else rng.randf_range(5.2, 10.8)
				var tx: float = cx + side * (hw + dist_out)
				var tz := z + rng.randf_range(-1.4, 1.4)
				var ty := bed_y(tx, tz)
				var is_conifer := (row_i == 1 and rng.randf() < 0.62) or (z < -12.0 and rng.randf() < 0.45)
				if is_conifer:
					_spawn_conifer_tree(tx, ty, tz, rng.randf_range(6.4, 9.6), pine_bark_mat, pine_mats, rng)
				else:
					var lean := side * rng.randf_range(0.05, 0.14) if (row_i == 0 and z < -8.0) else 0.0
					_spawn_broadleaf_tree(tx, ty, tz, rng.randf_range(5.4, 8.2), lean, bark_mat, leaf_mats, rng)
		z += 2.6

	# Background forest rim behind the cliff amphitheater
	for i in range(12):
		var tx := lerpf(-16.0, 16.0, float(i) / 11.0) + rng.randf_range(-0.9, 0.9)
		var tz := rng.randf_range(-24.2, -21.8)
		var ty := bed_y(tx, tz)
		_spawn_conifer_tree(tx, ty, tz, rng.randf_range(7.0, 10.2), pine_bark_mat, pine_mats, rng)

	# Shoreline reeds & cattails (MultiMeshInstance3D)
	_build_shoreline_reeds(rng)
	# Lush bank ferns & wildflower tufts
	_build_ferns_and_wildflowers(leaf_mats, rng)


func _spawn_broadleaf_tree(x: float, y: float, z: float, th: float, lean: float, bark_mat: StandardMaterial3D, leaf_mats: Array[StandardMaterial3D], rng: RandomNumberGenerator) -> void:
	var grp := Node3D.new()
	grp.position = Vector3(x, y - 0.18, z)
	grp.rotation.z = lean
	add_child(grp)

	var r_bot := lerpf(0.17, 0.28, (th - 5.4) / 2.8)
	var trunk_h := th * 0.62
	var trunk_m := CylinderMesh.new()
	trunk_m.top_radius = r_bot * 0.46
	trunk_m.bottom_radius = r_bot
	trunk_m.height = trunk_h
	trunk_m.radial_segments = 8
	var trunk := MeshInstance3D.new()
	trunk.mesh = trunk_m
	trunk.material_override = bark_mat
	trunk.position.y = trunk_h * 0.5
	grp.add_child(trunk)

	# Forked boughs supporting the canopy
	for b_i in range(2):
		var b_len := th * rng.randf_range(0.26, 0.34)
		var bm_m := CylinderMesh.new()
		bm_m.top_radius = r_bot * 0.18
		bm_m.bottom_radius = r_bot * 0.32
		bm_m.height = b_len
		bm_m.radial_segments = 6
		var limb := MeshInstance3D.new()
		limb.mesh = bm_m
		limb.material_override = bark_mat
		var ba := rng.randf_range(0.0, TAU)
		limb.position = Vector3(cos(ba) * 0.35, trunk_h * 0.88 + b_len * 0.3, sin(ba) * 0.35)
		limb.rotation = Vector3(sin(ba) * 0.55, 0.0, -cos(ba) * 0.55)
		grp.add_child(limb)

	# Flared root buttresses + organic displaced multi-lobe broadleaf foliage puffs!
	var puffs := rng.randi_range(5, 7)
	for p_i in range(puffs):
		var cr := rng.randf_range(1.18, 1.88) * (th / 6.8)
		var f_st := SurfaceTool.new()
		f_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var lat_s := 6
		var lon_s := 9
		var f_verts: Array[Vector3] = []
		var seed_p := float(p_i) * 1.7 + x * 0.3
		for il in range(lat_s + 1):
			var lat := PI * (0.5 - float(il) / float(lat_s))
			for io in range(lon_s + 1):
				var lon := TAU * float(io) / float(lon_s)
				var d := Vector3(cos(lat) * sin(lon), sin(lat) * 0.78, cos(lat) * cos(lon))
				var lump := 1.0 + 0.18 * sin(d.x * 5.0 + seed_p) * cos(d.z * 4.0) + 0.12 * sin(d.y * 6.0)
				f_verts.append(d * cr * lump)
		var stride := lon_s + 1
		for il in range(lat_s):
			for io in range(lon_s):
				var a := il * stride + io
				var b := a + 1
				var c := a + stride + 1
				var d := a + stride
				f_st.add_vertex(f_verts[a]); f_st.add_vertex(f_verts[b]); f_st.add_vertex(f_verts[c])
				f_st.add_vertex(f_verts[a]); f_st.add_vertex(f_verts[c]); f_st.add_vertex(f_verts[d])
		f_st.generate_normals()
		var puff := MeshInstance3D.new()
		puff.mesh = f_st.commit()
		puff.material_override = leaf_mats[rng.randi() % leaf_mats.size()]
		var spread := 0.28 if p_i == 0 else 1.25
		puff.position = Vector3(
			rng.randf_range(-spread, spread),
			trunk_h + rng.randf_range(0.25, 1.55) + (0.55 if p_i == 0 else 0.0),
			rng.randf_range(-spread, spread)
		)
		grp.add_child(puff)


func _spawn_conifer_tree(x: float, y: float, z: float, th: float, bark_mat: StandardMaterial3D, pine_mats: Array[StandardMaterial3D], rng: RandomNumberGenerator) -> void:
	var grp := Node3D.new()
	grp.position = Vector3(x, y - 0.18, z)
	add_child(grp)

	var r_bot := lerpf(0.16, 0.26, (th - 6.4) / 3.8)
	var trunk_m := CylinderMesh.new()
	trunk_m.top_radius = r_bot * 0.28
	trunk_m.bottom_radius = r_bot
	trunk_m.height = th * 0.72
	trunk_m.radial_segments = 7
	var trunk := MeshInstance3D.new()
	trunk.mesh = trunk_m
	trunk.material_override = bark_mat
	trunk.position.y = th * 0.36
	grp.add_child(trunk)

	# Irregular scalloped drooping conifer branch skirts (not plain cones!)
	var tiers := 4
	var base_y := th * 0.28
	var top_y := th * 1.02
	for t_i in range(tiers):
		var tf := float(t_i) / float(tiers - 1)
		var tier_h := lerpf(th * 0.34, th * 0.26, tf)
		var tier_r := lerpf(2.12, 0.88, tf) * (th / 8.0)
		var c_st := SurfaceTool.new()
		c_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var segs := 14
		var apex := Vector3(0.0, tier_h * 0.55, 0.0)
		var rim_pts: Array[Vector3] = []
		for j in range(segs):
			var a := TAU * float(j) / float(segs)
			var scallop := 1.0 + 0.18 * sin(a * 7.0 + float(t_i) * 1.5)
			var droop := -0.14 * tier_h * (0.5 + 0.5 * sin(a * 7.0 + float(t_i) * 1.5))
			rim_pts.append(Vector3(cos(a) * tier_r * scallop, -tier_h * 0.45 + droop, sin(a) * tier_r * scallop))
		for j in range(segs):
			var jn := (j + 1) % segs
			c_st.add_vertex(apex); c_st.add_vertex(rim_pts[jn]); c_st.add_vertex(rim_pts[j])
		c_st.generate_normals()
		var tier := MeshInstance3D.new()
		tier.mesh = c_st.commit()
		var tm := pine_mats[rng.randi() % pine_mats.size()].duplicate() as StandardMaterial3D
		tm.cull_mode = BaseMaterial3D.CULL_DISABLED
		tier.material_override = tm
		tier.position.y = lerpf(base_y, top_y - tier_h * 0.45, tf)
		tier.rotation.y = rng.randf_range(0.0, TAU)
		grp.add_child(tier)


func _build_shoreline_reeds(rng: RandomNumberGenerator) -> void:
	# Gently arching tapered reed blade mesh
	var r_st := SurfaceTool.new()
	r_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r_segs := 5
	var r_verts: Array[Vector3] = []
	for i in range(r_segs + 1):
		var t := float(i) / float(r_segs)
		var y := t - 0.5
		var bend := t * t * 0.14
		var hw := lerpf(0.022, 0.004, t)
		r_verts.append(Vector3(-hw, y, bend))
		r_verts.append(Vector3(hw, y, bend))
	for i in range(r_segs):
		var a := i * 2
		var b := a + 1
		var c := a + 3
		var d := a + 2
		r_st.add_vertex(r_verts[a]); r_st.add_vertex(r_verts[b]); r_st.add_vertex(r_verts[c])
		r_st.add_vertex(r_verts[a]); r_st.add_vertex(r_verts[c]); r_st.add_vertex(r_verts[d])
	r_st.generate_normals()
	var reed_m := r_st.commit()
	var reed_mat := StandardMaterial3D.new()
	reed_mat.vertex_color_use_as_albedo = true
	reed_mat.albedo_color = Color.WHITE
	reed_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	reed_mat.roughness = 0.80

	var count := 260
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = reed_m
	mm.instance_count = count

	var cattail_head_m := CylinderMesh.new()
	cattail_head_m.top_radius = 0.022
	cattail_head_m.bottom_radius = 0.022
	cattail_head_m.height = 0.14
	cattail_head_m.radial_segments = 6
	var cattail_mat := StandardMaterial3D.new()
	cattail_mat.albedo_color = Color("5a3821")
	cattail_mat.roughness = 0.90

	var reed_cols: Array[Color] = [Color("59883a"), Color("6e9c46"), Color("467332"), Color("82a24c")]
	var placed := 0
	var z := -18.5
	while z <= 10.6 and placed < count:
		var cx := center_x(z)
		var hw := channel_half_width(z)
		for side: float in [-1.0, 1.0]:
			if rng.randf() < 0.72 and placed < count:
				var cl_x: float = cx + side * (hw + rng.randf_range(-0.18, 0.72))
				var cl_z := z + rng.randf_range(-0.4, 0.4)
				var blades := rng.randi_range(4, 7)
				for b_i in range(blades):
					if placed >= count:
						break
					var bx := cl_x + rng.randf_range(-0.22, 0.22)
					var bz := cl_z + rng.randf_range(-0.22, 0.22)
					var by := bed_y(bx, bz)
					var bh := rng.randf_range(0.72, 1.28)
					var basis := Basis.from_euler(Vector3(rng.randf_range(-0.16, 0.16), rng.randf_range(0.0, TAU), rng.randf_range(-0.16, 0.16))).scaled(Vector3(1.0, bh, 1.0))
					mm.set_instance_transform(placed, Transform3D(basis, Vector3(bx, by + bh * 0.42, bz)))
					mm.set_instance_color(placed, reed_cols[rng.randi() % reed_cols.size()])
					placed += 1
					if b_i == 0 and rng.randf() < 0.35:
						var ct := MeshInstance3D.new()
						ct.mesh = cattail_head_m
						ct.material_override = cattail_mat
						ct.position = Vector3(bx, by + bh * 0.80, bz)
						add_child(ct)
		z += 0.85
	mm.visible_instance_count = placed

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ShorelineReeds"
	mmi.multimesh = mm
	mmi.material_override = reed_mat
	add_child(mmi)


func _build_ferns_and_wildflowers(leaf_mats: Array[StandardMaterial3D], rng: RandomNumberGenerator) -> void:
	# Sculpted arched tapering serrated fern fronds (not flat box strips!)
	var f_st := SurfaceTool.new()
	f_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var f_segs := 6
	var fv: Array[Vector3] = []
	for i in range(f_segs + 1):
		var t := float(i) / float(f_segs)
		var z := t * 0.52
		var y := sin(t * PI * 0.85) * 0.14 - t * t * 0.08
		var w := sin(t * PI) * 0.085 * (1.0 + 0.25 * sin(t * PI * 5.0))
		fv.append(Vector3(-w, y, z))
		fv.append(Vector3(w, y, z))
	for i in range(f_segs):
		var a := i * 2
		var b := a + 1
		var c := a + 3
		var d := a + 2
		f_st.add_vertex(fv[a]); f_st.add_vertex(fv[b]); f_st.add_vertex(fv[c])
		f_st.add_vertex(fv[a]); f_st.add_vertex(fv[c]); f_st.add_vertex(fv[d])
	f_st.generate_normals()
	var frond_m := f_st.commit()
	var z := -18.5
	while z <= 10.6:
		var cx := center_x(z)
		var hw := channel_half_width(z)
		for side: float in [-1.0, 1.0]:
			if rng.randf() < 0.78:
				var fx: float = cx + side * (hw + rng.randf_range(0.45, 2.8))
				var fz := z + rng.randf_range(-0.5, 0.5)
				var fy := bed_y(fx, fz)
				var fg := Node3D.new()
				fg.position = Vector3(fx, fy + 0.02, fz)
				add_child(fg)
				var fronds := rng.randi_range(6, 8)
				var fsc := rng.randf_range(0.85, 1.35)
				var lmat := leaf_mats[rng.randi() % leaf_mats.size()].duplicate() as StandardMaterial3D
				lmat.cull_mode = BaseMaterial3D.CULL_DISABLED
				for f_i in range(fronds):
					var fm := MeshInstance3D.new()
					fm.mesh = frond_m
					fm.material_override = lmat
					var ya := TAU * float(f_i) / float(fronds) + rng.randf_range(-0.18, 0.18)
					fm.rotation = Vector3(-rng.randf_range(0.08, 0.24), ya, 0.0)
					fm.scale = Vector3(fsc, fsc, fsc)
					fg.add_child(fm)
		z += 1.05

	# Subtle wildflower blossom specks across sunny grassy slopes
	var petal_m := SphereMesh.new()
	petal_m.radius = 0.045
	petal_m.height = 0.045
	petal_m.radial_segments = 6
	petal_m.rings = 3
	var petal_mat := StandardMaterial3D.new()
	petal_mat.vertex_color_use_as_albedo = true
	petal_mat.albedo_color = Color.WHITE
	petal_mat.roughness = 0.70

	var flower_count := 160
	var fmm := MultiMesh.new()
	fmm.transform_format = MultiMesh.TRANSFORM_3D
	fmm.use_colors = true
	fmm.mesh = petal_m
	fmm.instance_count = flower_count
	var flower_cols: Array[Color] = [Color("fff6df"), Color("f4d159"), Color("9bd0ec"), Color("f4b6c2")]

	var f_placed := 0
	for _i in range(flower_count):
		var fz := rng.randf_range(-16.5, 10.8)
		var side: float = -1.0 if rng.randf() < 0.5 else 1.0
		var fx: float = center_x(fz) + side * (channel_half_width(fz) + rng.randf_range(0.95, 4.6))
		var fy := bed_y(fx, fz)
		var sc := rng.randf_range(0.75, 1.45)
		fmm.set_instance_transform(f_placed, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), Vector3(fx, fy + rng.randf_range(0.08, 0.22), fz)))
		fmm.set_instance_color(f_placed, flower_cols[rng.randi() % flower_cols.size()])
		f_placed += 1

	var fmmi := MultiMeshInstance3D.new()
	fmmi.name = "BankWildflowers"
	fmmi.multimesh = fmm
	fmmi.material_override = petal_mat
	add_child(fmmi)


func _build_distant_mountains() -> void:
	# Stylized layered misty mountain ridges matching the sunroom window backdrop
	var ridge_specs := [
		{"z": -30.0, "h": 11.5, "w": 68.0, "col": Color(0.46, 0.60, 0.56), "freq": 0.10, "phase": 0.4},
		{"z": -42.0, "h": 18.0, "w": 92.0, "col": Color(0.55, 0.68, 0.69), "freq": 0.07, "phase": 1.9},
		{"z": -56.0, "h": 25.0, "w": 118.0, "col": Color(0.66, 0.77, 0.80), "freq": 0.055, "phase": 3.1},
	]
	for rs in ridge_specs:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var segs := 36
		var width: float = float(rs["w"])
		var h_max: float = float(rs["h"])
		var rz: float = float(rs["z"])
		var freq: float = float(rs["freq"])
		var ph: float = float(rs["phase"])
		for i in range(segs):
			var t0 := float(i) / float(segs)
			var t1 := float(i + 1) / float(segs)
			var x0 := lerpf(-width * 0.5, width * 0.5, t0)
			var x1 := lerpf(-width * 0.5, width * 0.5, t1)
			var env0 := sin(t0 * PI)
			var env1 := sin(t1 * PI)
			var y0 := h_max * env0 * (0.55 + 0.30 * sin(x0 * freq + ph) + 0.18 * cos(x0 * freq * 2.1 - ph))
			var y1 := h_max * env1 * (0.55 + 0.30 * sin(x1 * freq + ph) + 0.18 * cos(x1 * freq * 2.1 - ph))
			var a := Vector3(x0, -1.0, rz)
			var b := Vector3(x1, -1.0, rz)
			var c := Vector3(x1, y1, rz - 2.0)
			var d := Vector3(x0, y0, rz - 2.0)
			st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
			st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)
		st.generate_normals()
		var rm := StandardMaterial3D.new()
		rm.albedo_color = rs["col"]
		rm.roughness = 0.96
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.cull_mode = BaseMaterial3D.CULL_DISABLED
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = rm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
