extends RefCounted

# Authoritative per-tank benthic food registry.
# Uses monotonic stable IDs (never array indices) and atomic portion consumption.
# Completely isolated from showroom previews and cleared on tank switches.

const Habitat = preload("res://scripts/ai/habitat.gd")
const FoodCatalog = preload("res://scripts/ai/food_catalog.gd")

const FOOD_COLORS := {
	"algae_wafer": Color(0.24, 0.46, 0.22),
	"shrimp_pellet": Color(0.62, 0.34, 0.18),
	"crab_pellet": Color(0.76, 0.46, 0.20),
	"protein_pellet": Color(0.58, 0.22, 0.20),
}

var _next_id := 0
var _items := {} # int -> Dictionary
var _root: Node3D
var _edit_mode := false


func setup(world: Node3D) -> void:
	if is_instance_valid(_root):
		_root.queue_free()
	_root = Node3D.new()
	_root.name = "BenthicFoodRoot"
	world.add_child(_root)
	_items.clear()


func set_edit_mode(on: bool) -> void:
	_edit_mode = on
	if is_instance_valid(_root):
		_root.visible = not on


func is_empty() -> bool:
	return _items.is_empty()


func count() -> int:
	return _items.size()


func clear_all() -> void:
	for id in _items:
		var node: Node3D = _items[id].get("node") as Node3D
		if is_instance_valid(node):
			node.queue_free()
	_items.clear()


func place_food(
	world: Node3D,
	pos_xz: Vector2,
	food_type := "algae_wafer",
	portions := 3,
	ttl := -1.0,
	radius := 0.036
) -> int:
	if world == null or portions <= 0:
		return -1
	var env: Habitat = world.habitat
	if not env.in_bounds_xz(pos_xz, 0.08, 0.08):
		return -1
	if not is_instance_valid(_root):
		setup(world)
	var sy := env.sand_y(pos_xz.x, pos_xz.y)
	var pos := Vector3(pos_xz.x, sy, pos_xz.y)
	var zone := env.zone_of_x(pos.x)
	_next_id += 1
	var id := _next_id
	var visual := _build_visual(food_type, radius, pos, env.sand_normal(pos.x, pos.z))
	_root.add_child(visual)
	_items[id] = {
		"id": id,
		"food_type": food_type,
		"pos": pos,
		"zone": zone,
		"portions": portions,
		"max_portions": portions,
		"radius": radius,
		"ttl": ttl,
		"age": 0.0,
		"active": true,
		"node": visual,
	}
	return id


func remove_food(food_id: int) -> bool:
	if not _items.has(food_id):
		return false
	var item: Dictionary = _items[food_id]
	item["active"] = false
	item["portions"] = 0
	var node: Node3D = item.get("node") as Node3D
	if is_instance_valid(node):
		node.queue_free()
	_items.erase(food_id)
	return true


func get_food(food_id: int) -> Dictionary:
	if food_id <= 0 or not _items.has(food_id):
		return {}
	var item: Dictionary = _items[food_id]
	if not bool(item.get("active", false)) or int(item.get("portions", 0)) <= 0:
		return {}
	return item


func get_all_ids() -> Array[int]:
	var ids: Array[int] = []
	for id in _items:
		var item: Dictionary = _items[id]
		if bool(item.get("active", false)) and int(item.get("portions", 0)) > 0:
			ids.append(int(id))
	return ids


func step(dt: float) -> void:
	if _items.is_empty():
		return
	var expired: Array[int] = []
	for id in _items:
		var item: Dictionary = _items[id]
		item["age"] = float(item["age"]) + dt
		var ttl: float = float(item["ttl"])
		if int(item["portions"]) <= 0 or (ttl > 0.0 and float(item["age"]) >= ttl):
			expired.append(int(id))
	for id in expired:
		remove_food(id)


func query_candidates(origin: Vector3, radius: float, edible_types: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _items.is_empty() or edible_types.is_empty():
		return out
	var max_r2 := radius * radius
	for id in _items:
		var item: Dictionary = _items[id]
		if not bool(item.get("active", false)) or int(item.get("portions", 0)) <= 0:
			continue
		if not (String(item["food_type"]) in edible_types):
			continue
		var pos: Vector3 = item["pos"]
		if origin.distance_squared_to(pos) <= max_r2:
			out.append(item)
	return out


# Candidate selection and the final, atomic bite must agree about cover.
func bite_clear(world: Node3D, origin: Vector3, food: Vector3) -> bool:
	var offset := Vector3.UP * 0.035
	return not world.hardscape or world.hardscape.segment_clear(origin + offset, food + offset, 0.022, 0.035)


func consume_portion(
	world: Node3D,
	food_id: int,
	consumer_pos: Vector3,
	eat_range: float,
	edible_types: Array
) -> Dictionary:
	var item := get_food(food_id)
	if item.is_empty():
		return {"ok": false, "reason": "depleted"}
	var ftype: String = String(item["food_type"])
	if not (ftype in edible_types):
		return {"ok": false, "reason": "wrong_diet"}
	var env: Habitat = world.habitat
	var fpos: Vector3 = item["pos"]
	if env.zone_of_x(consumer_pos.x) != String(item["zone"]):
		return {"ok": false, "reason": "wrong_zone"}
	if absf(consumer_pos.y - fpos.y) > 0.16:
		return {"ok": false, "reason": "too_high"}
	var horiz := Vector2(consumer_pos.x - fpos.x, consumer_pos.z - fpos.z).length()
	if horiz > eat_range + float(item["radius"]):
		return {"ok": false, "reason": "too_far"}
	# Prevent eating through rock walls or solid hardscape barriers.
	if not bite_clear(world, consumer_pos, fpos):
		return {"ok": false, "reason": "blocked"}

	var rem := int(item["portions"]) - 1
	item["portions"] = maxi(0, rem)
	if rem <= 0:
		remove_food(food_id)
	else:
		var node: Node3D = item.get("node") as Node3D
		if is_instance_valid(node):
			var frac := clampf(float(rem) / float(maxi(1, int(item["max_portions"]))), 0.35, 1.0)
			node.scale = Vector3.ONE * sqrt(frac)
	return {"ok": true, "food_id": food_id, "food_type": ftype, "remaining": maxi(0, rem)}


func _build_visual(food_type: String, radius: float, pos: Vector3, up_n: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Food_%s_%d" % [food_type, _next_id]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = FoodCatalog.get_color(food_type) if FoodCatalog.has_food(food_type) else FOOD_COLORS.get(food_type, Color(0.55, 0.42, 0.24))
	mat.roughness = 0.72
	mat.metallic = 0.02

	var visual_kind: String = String(FoodCatalog.get_food(food_type).get("visual", ""))
	if visual_kind == "wafer" or food_type == "algae_wafer":
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = radius
		cm.bottom_radius = radius * 1.06
		cm.height = 0.010
		cm.radial_segments = 10
		mi.mesh = cm
		mi.position = Vector3(0.0, 0.005, 0.0)
		mi.material_override = mat
		root.add_child(mi)
	else:
		var offsets := [Vector3(0.0, 0.006, 0.0), Vector3(radius * 0.42, 0.005, radius * 0.25), Vector3(-radius * 0.38, 0.005, radius * 0.22), Vector3(0.05 * radius, 0.005, -radius * 0.42)]
		for off in offsets:
			var mi := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = radius * 0.34
			sm.height = radius * 0.50
			sm.radial_segments = 8
			sm.rings = 4
			mi.mesh = sm
			mi.position = off
			mi.material_override = mat
			root.add_child(mi)

	var up := up_n.normalized() if up_n.length_squared() > 0.001 else Vector3.UP
	var right := up.cross(Vector3.BACK)
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	var fwd := right.cross(up).normalized()
	root.position = pos
	root.basis = Basis(right, up, fwd)
	return root
