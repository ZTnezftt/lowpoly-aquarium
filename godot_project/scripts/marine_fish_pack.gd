extends RefCounted
class_name MarineFishPack

# =============================================================================
# Biome Pack 3: Ocean World Marine Fauna (海洋世界 · 32 种全新海洋生物)
# Zones:
#   0: 珊瑚浅礁 (Coral Reef, 8)
#   1: 海藻奇境 (Kelp Forest, 8)
#   2: 蔚蓝远洋 (Pelagic Blue, 8)
#   3: 幽蓝深海 (Abyssal Deep, 8)
# =============================================================================

const FISH_SHADER: Shader = preload("res://shaders/fish_swim.gdshader")
const Shapes = preload("res://scripts/marine_fish_shapes.gd")

# Shader codes are independent of catalogue order. Zero keeps imported and
# freshwater meshes on their original shading and deformation paths.
const MOTION := {
	"manta_ray": 2, "green_sea_turtle": 3, "dumbo_octopus": 4, "vampire_squid": 4,
	"seahorse": 5, "leafy_seadragon": 5, "nautilus": 6, "green_moray": 7,
	"pipefish": 7, "oarfish": 7, "ocean_sunfish": 8,
}
const PIGMENT := {
	"emperor_angelfish": 1, "moorish_idol": 2, "copperband_butterfly": 3,
	"lionfish": 4, "boxfish": 5, "spotted_box_puffer": 6, "green_sea_turtle": 7,
	"mahi_mahi": 8, "lanternfish": 9, "sailfish": 10, "nautilus": 11,
	"kelp_rockfish": 12, "blue_parrotfish": 13, "ghost_catshark": 14,
	"blacktip_shark": 15, "hammerhead_shark": 15, "oarfish": 16,
	"dumbo_octopus": 17, "vampire_squid": 18, "anglerfish": 19, "seahorse": 20, "leafy_seadragon": 21,
	"green_moray": 22, "pipefish": 23, "ocean_sunfish": 24, "manta_ray": 25,
}
const BIOME_NAMES := ["珊瑚浅礁", "海藻奇境", "蔚蓝远洋", "幽蓝深海"]

const ENTRIES: Array[Dictionary] = [
	# --- Zone 0: 珊瑚浅礁 (8) ---
	{"id": "emperor_angelfish", "name": "帝王神仙", "biome": 0, "body_len": 0.22, "ocean_len": 0.36, "giant": false, "speed": 0.24, "swim_freq": 4.8, "swim_amp": 0.062, "base_emit": 0.10, "bio_desc": "蓝底金纹的珊瑚礁王者"},
	{"id": "moorish_idol", "name": "镰鱼", "biome": 0, "body_len": 0.21, "ocean_len": 0.32, "giant": false, "speed": 0.25, "swim_freq": 5.2, "swim_amp": 0.068, "base_emit": 0.08, "bio_desc": "飘逸白丝背鳍的黑白金条纹鱼"},
	{"id": "copperband_butterfly", "name": "三间火箭", "biome": 0, "body_len": 0.20, "ocean_len": 0.30, "giant": false, "speed": 0.22, "swim_freq": 5.6, "swim_amp": 0.065, "base_emit": 0.08, "bio_desc": "长喙优雅、带假眼斑的蝶鱼"},
	{"id": "lionfish", "name": "狮子鱼", "biome": 0, "body_len": 0.22, "ocean_len": 0.38, "giant": false, "speed": 0.16, "swim_freq": 3.8, "swim_amp": 0.052, "base_emit": 0.09, "bio_desc": "展开斑马纹毒棘的珊瑚猎手"},
	{"id": "boxfish", "name": "黄色箱鲀", "biome": 0, "body_len": 0.16, "ocean_len": 0.26, "giant": false, "speed": 0.18, "swim_freq": 7.4, "swim_amp": 0.036, "base_emit": 0.10, "bio_desc": "圆润立方黄甲配墨点的小可爱"},
	{"id": "firefish_goby", "name": "火焰雷达", "biome": 0, "body_len": 0.14, "ocean_len": 0.22, "giant": false, "speed": 0.30, "swim_freq": 8.0, "swim_amp": 0.072, "base_emit": 0.14, "bio_desc": "橘红尾焰与天线背鳍的礁石鱼"},
	{"id": "purple_anthias", "name": "紫罗兰海金鱼", "biome": 0, "body_len": 0.14, "ocean_len": 0.22, "giant": false, "speed": 0.34, "swim_freq": 8.4, "swim_amp": 0.080, "base_emit": 0.12, "bio_desc": "在珊瑚上空成群跃动的紫金精灵"},
	{"id": "blue_green_chromis", "name": "青魔", "biome": 0, "body_len": 0.13, "ocean_len": 0.20, "giant": false, "speed": 0.36, "swim_freq": 8.8, "swim_amp": 0.082, "base_emit": 0.12, "bio_desc": "莹润青蓝闪烁的群游雀鲷"},
	# --- Zone 1: 海藻奇境 (8) ---
	{"id": "garibaldi", "name": "加里波第雀鲷", "biome": 1, "body_len": 0.21, "ocean_len": 0.34, "giant": false, "speed": 0.24, "swim_freq": 5.4, "swim_amp": 0.068, "base_emit": 0.12, "bio_desc": "海藻林里耀眼的亮橙守护者"},
	{"id": "seahorse", "name": "黄金海马", "biome": 1, "body_len": 0.16, "ocean_len": 0.28, "giant": false, "speed": 0.10, "swim_freq": 4.2, "swim_amp": 0.018, "base_emit": 0.09, "bio_desc": "直立优雅、尾端卷曲的小精灵"},
	{"id": "leafy_seadragon", "name": "叶海龙", "biome": 1, "body_len": 0.21, "ocean_len": 0.38, "giant": false, "speed": 0.09, "swim_freq": 3.4, "swim_amp": 0.022, "base_emit": 0.10, "bio_desc": "身披藻叶伪装的梦幻海龙"},
	{"id": "kelp_rockfish", "name": "海藻岩鱼", "biome": 1, "body_len": 0.22, "ocean_len": 0.42, "giant": false, "speed": 0.20, "swim_freq": 5.0, "swim_amp": 0.065, "base_emit": 0.06, "bio_desc": "栖息巨藻丛中的斑驳岩礁鱼"},
	{"id": "blue_parrotfish", "name": "蓝鹦嘴鱼", "biome": 1, "body_len": 0.24, "ocean_len": 0.48, "giant": false, "speed": 0.25, "swim_freq": 5.2, "swim_amp": 0.070, "base_emit": 0.10, "bio_desc": "碧蓝彩鳞配鹦鹉喙的食藻高手"},
	{"id": "spotted_box_puffer", "name": "白点箱鲀", "biome": 1, "body_len": 0.16, "ocean_len": 0.28, "giant": false, "speed": 0.18, "swim_freq": 7.6, "swim_amp": 0.036, "base_emit": 0.07, "bio_desc": "圆滚滚满身白星的深褐箱鲀"},
	{"id": "green_moray", "name": "绿裸胸鳝", "biome": 1, "body_len": 0.30, "ocean_len": 0.92, "giant": false, "speed": 0.22, "swim_freq": 4.2, "swim_amp": 0.095, "base_emit": 0.08, "bio_desc": "在岩缝间蜿蜒穿梭的翡翠海鳝"},
	{"id": "pipefish", "name": "蓝纹海龙", "biome": 1, "body_len": 0.24, "ocean_len": 0.36, "giant": false, "speed": 0.16, "swim_freq": 5.8, "swim_amp": 0.056, "base_emit": 0.10, "bio_desc": "细长管喙的条纹海草隐士"},
	# --- Zone 2: 蔚蓝远洋 (8, iconic ocean giants) ---
	{"id": "manta_ray", "name": "巨型蝠鲼", "biome": 2, "body_len": 0.30, "ocean_len": 2.95, "giant": true, "speed": 0.38, "swim_freq": 2.0, "swim_amp": 0.038, "base_emit": 0.06, "bio_desc": "展翼滑翔于蔚蓝海域的温和巨人"},
	{"id": "green_sea_turtle", "name": "绿海龟", "biome": 2, "body_len": 0.26, "ocean_len": 1.38, "giant": true, "speed": 0.32, "swim_freq": 2.4, "swim_amp": 0.025, "base_emit": 0.06, "bio_desc": "悠然挥动长鳍的远洋旅者"},
	{"id": "blacktip_shark", "name": "黑鳍鲨", "biome": 2, "body_len": 0.32, "ocean_len": 1.95, "giant": true, "speed": 0.56, "swim_freq": 3.4, "swim_amp": 0.072, "base_emit": 0.05, "bio_desc": "鳍尖染墨的流线巡游鲨"},
	{"id": "hammerhead_shark", "name": "双髻鲨", "biome": 2, "body_len": 0.34, "ocean_len": 2.45, "giant": true, "speed": 0.52, "swim_freq": 3.2, "swim_amp": 0.074, "base_emit": 0.05, "bio_desc": "独特T型双髻头冠的远洋猎手"},
	{"id": "sailfish", "name": "旗鱼", "biome": 2, "body_len": 0.32, "ocean_len": 2.25, "giant": true, "speed": 0.64, "swim_freq": 4.4, "swim_amp": 0.075, "base_emit": 0.09, "bio_desc": "高耸湛蓝斑点背帆的海洋飞箭"},
	{"id": "bluefin_tuna", "name": "蓝鳍金枪鱼", "biome": 2, "body_len": 0.28, "ocean_len": 1.75, "giant": true, "speed": 0.62, "swim_freq": 4.8, "swim_amp": 0.068, "base_emit": 0.07, "bio_desc": "金属靛蓝流线高速远洋泳将"},
	{"id": "mahi_mahi", "name": "鬼头刀", "biome": 2, "body_len": 0.26, "ocean_len": 1.32, "giant": true, "speed": 0.54, "swim_freq": 4.6, "swim_amp": 0.072, "base_emit": 0.12, "bio_desc": "翠金炫彩配湛蓝背冠的阳光鱼"},
	{"id": "ocean_sunfish", "name": "翻车鱼", "biome": 2, "body_len": 0.26, "ocean_len": 1.85, "giant": true, "speed": 0.22, "swim_freq": 2.2, "swim_amp": 0.024, "base_emit": 0.06, "bio_desc": "高耸圆盘身形的奇特远洋巨兽"},
	# --- Zone 3: 幽蓝深海 (8, bioluminescent!) ---
	{"id": "anglerfish", "name": "鮟鱇鱼", "biome": 3, "body_len": 0.22, "ocean_len": 0.64, "giant": false, "speed": 0.16, "swim_freq": 3.6, "swim_amp": 0.045, "base_emit": 0.34, "bio_desc": "额前高悬发光诱饵的深海提灯者"},
	{"id": "oarfish", "name": "皇带鱼", "biome": 3, "body_len": 0.34, "ocean_len": 3.15, "giant": true, "speed": 0.28, "swim_freq": 3.4, "swim_amp": 0.088, "base_emit": 0.22, "bio_desc": "银带红冠宛如海龙的神秘深海鱼"},
	{"id": "vampire_squid", "name": "吸血鬼乌贼", "biome": 3, "body_len": 0.22, "ocean_len": 0.56, "giant": false, "speed": 0.18, "swim_freq": 2.8, "swim_amp": 0.032, "base_emit": 0.36, "bio_desc": "暗红披风配蓝色发光触尖的古老生物"},
	{"id": "dumbo_octopus", "name": "小飞象章鱼", "biome": 3, "body_len": 0.18, "ocean_len": 0.42, "giant": false, "speed": 0.16, "swim_freq": 3.2, "swim_amp": 0.028, "base_emit": 0.18, "bio_desc": "扇动大耳鳍漂浮的粉橘深海萌物"},
	{"id": "nautilus", "name": "鹦鹉螺", "biome": 3, "body_len": 0.19, "ocean_len": 0.38, "giant": false, "speed": 0.14, "swim_freq": 2.2, "swim_amp": 0.016, "base_emit": 0.14, "bio_desc": "螺旋珍珠气室壳的活化石"},
	{"id": "lanternfish", "name": "灯笼鱼", "biome": 3, "body_len": 0.14, "ocean_len": 0.24, "giant": false, "speed": 0.32, "swim_freq": 8.0, "swim_amp": 0.072, "base_emit": 0.45, "bio_desc": "腹侧缀满幽蓝光点的深海群游鱼"},
	{"id": "flashlight_fish", "name": "手电筒鱼", "biome": 3, "body_len": 0.15, "ocean_len": 0.26, "giant": false, "speed": 0.30, "swim_freq": 7.6, "swim_amp": 0.068, "base_emit": 0.48, "bio_desc": "眼下自带青绿探照灯的夜行鱼"},
	{"id": "ghost_catshark", "name": "幽灵猫鲨", "biome": 3, "body_len": 0.28, "ocean_len": 1.12, "giant": false, "speed": 0.30, "swim_freq": 3.6, "swim_amp": 0.068, "base_emit": 0.28, "bio_desc": "泛着冰蓝微光条纹的深海小鲨"},
]

static var _mesh_cache: Dictionary = {}
static var _id_set: Dictionary = {}


static func _ensure_index() -> void:
	if _id_set.is_empty():
		for entry: Dictionary in ENTRIES:
			_id_set[String(entry["id"])] = entry


static func has_species(id: String) -> bool:
	_ensure_index()
	return _id_set.has(id)


static func get_entry(id: String) -> Dictionary:
	_ensure_index()
	if _id_set.has(id):
		return _id_set[id] as Dictionary
	return {}


static func all_ids() -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in ENTRIES:
		out.append(String(entry["id"]))
	return out


static func biome_name(idx: int) -> String:
	return BIOME_NAMES[clampi(idx, 0, BIOME_NAMES.size() - 1)]


static func build(id: String, detailed: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "MarineFish_%s" % id
	root.set_meta("marine_pack_id", id)
	root.set_meta("marine_pack_detailed", detailed)

	var entry := get_entry(id)
	var mi := MeshInstance3D.new()
	mi.name = "FishMesh"
	mi.mesh = _get_mesh(id, detailed)
	mi.set_instance_shader_parameter("swim_freq", float(entry.get("swim_freq", 5.0)))
	mi.set_instance_shader_parameter("swim_amp", float(entry.get("swim_amp", 0.06)))
	mi.extra_cull_margin = 0.55
	root.add_child(mi)
	return root


# Bind the motion envelope at spawn. Changing mesh density must never push
# a swimming animal away from the surface or change its path.
static func swim_bounds(node: Node3D) -> AABB:
	var mesh := node.get_node("FishMesh") as MeshInstance3D
	var id: String = node.get_meta("marine_pack_id")
	var padding := Vector3(1.30 * float(get_entry(id).swim_amp), 0.026, 0.0)
	match id:
		"manta_ray": padding = Vector3(0.058, 0.23, 0.0)
		"green_sea_turtle": padding = Vector3(0.0, 0.17, 0.065)
		"vampire_squid", "dumbo_octopus": padding = Vector3(0.065, 0.08, 0.065)
		"seahorse", "leafy_seadragon": padding.x = 0.029
		"nautilus": padding.y = 0.03
		"ocean_sunfish": padding.x = 0.085
	var box := mesh.get_aabb()
	return AABB(box.position - padding, box.size + 2.0 * padding)


static func set_detailed(node: Node3D, detailed: bool) -> void:
	if node == null or not node.has_meta("marine_pack_id"):
		return
	var id: String = String(node.get_meta("marine_pack_id"))
	var mi: MeshInstance3D = node.get_node_or_null("FishMesh") as MeshInstance3D
	if mi == null:
		for ch: Node in node.get_children():
			if ch is MeshInstance3D:
				mi = ch as MeshInstance3D
				break
	if mi == null:
		return
	mi.mesh = _get_mesh(id, detailed)
	node.set_meta("marine_pack_detailed", detailed)
	var sc: int = mi.mesh.get_surface_count()
	for s: int in range(sc):
		var ov: Material = mi.get_surface_override_material(s)
		if ov is ShaderMaterial:
			(ov as ShaderMaterial).set_shader_parameter("detailed", detailed)


static func _get_mesh(id: String, detailed: bool) -> ArrayMesh:
	var key := "%s_%d" % [id, 1 if detailed else 0]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh
	var entry := get_entry(id)
	var body_buf := Shapes.SurfBuf.new()
	var fin_buf := Shapes.SurfBuf.new()
	var eye_buf := Shapes.SurfBuf.new()
	Shapes.build_species(id, body_buf, fin_buf, eye_buf, detailed)

	var mesh := ArrayMesh.new()
	body_buf.commit_to(mesh, _make_mat("Body", detailed, entry))
	fin_buf.commit_to(mesh, _make_mat("Fin", detailed, entry))
	eye_buf.commit_to(mesh, _make_mat("Eye", detailed, entry))
	_mesh_cache[key] = mesh
	return mesh


static func _make_mat(kind: String, detailed: bool, entry: Dictionary) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = FISH_SHADER
	sm.resource_name = "%s%s" % ["Detail" if detailed else "", kind]
	sm.set_shader_parameter("detailed", detailed)
	sm.set_shader_parameter("patterned", false)
	var id := String(entry["id"])
	sm.set_shader_parameter("marine_motion", MOTION.get(id, 1))
	sm.set_shader_parameter("marine_pattern", PIGMENT.get(id, 0))
	sm.set_shader_parameter("fin", kind == "Fin")
	sm.set_shader_parameter("eye", kind == "Eye")
	var emit_v := float(entry.get("base_emit", 0.08))
	sm.set_shader_parameter("emissive_boost", emit_v * (0.72 if int(entry.get("biome", 0)) == 3 else 0.36))
	sm.set_shader_parameter("roughness_val", 0.36 if kind == "Eye" else (0.52 if kind == "Fin" else 0.44))
	sm.set_shader_parameter("caustic_strength", 0.18 if int(entry.get("biome", 0)) == 3 else 0.24)
	return sm
