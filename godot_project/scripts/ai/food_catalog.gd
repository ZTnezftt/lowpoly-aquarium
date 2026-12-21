extends RefCounted

# Data-driven food catalog loaded from res://data/foods.json.
# Stores only physical/visual food properties; attraction/perception radii
# remain strictly creature-owned in species.json.

const DATA_PATH := "res://data/foods.json"

static var _order: Array[String] = []
static var _foods: Dictionary = {}
static var _loaded := false


static func _static_init() -> void:
	reload()


static func reload() -> void:
	_order.clear()
	_foods.clear()
	_loaded = true
	if not FileAccess.file_exists(DATA_PATH):
		push_error("FoodCatalog: missing config file at %s" % DATA_PATH)
		return
	var file: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("FoodCatalog: failed to open %s" % DATA_PATH)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("FoodCatalog: invalid JSON root in %s" % DATA_PATH)
		return
	var root_dict: Dictionary = parsed
	var raw_list: Variant = root_dict.get("foods", [])
	if not (raw_list is Array):
		push_error("FoodCatalog: 'foods' must be an Array in %s" % DATA_PATH)
		return
	for raw_item: Variant in (raw_list as Array):
		if not (raw_item is Dictionary):
			continue
		var entry: Dictionary = (raw_item as Dictionary).duplicate(true)
		var fid: String = String(entry.get("id", ""))
		if fid.is_empty():
			continue
		_order.append(fid)
		_foods[fid] = entry


static func _ensure_loaded() -> void:
	if not _loaded:
		reload()


static func get_all_ids() -> Array[String]:
	_ensure_loaded()
	return _order.duplicate()


static func has_food(id: String) -> bool:
	_ensure_loaded()
	return _foods.has(id)


static func get_food(id: String) -> Dictionary:
	_ensure_loaded()
	if _foods.has(id):
		return _foods[id] as Dictionary
	return {}


static func get_label(id: String) -> String:
	var entry: Dictionary = get_food(id)
	if entry.is_empty():
		return id
	return String(entry.get("name", id))


static func get_color(id: String) -> Color:
	var entry: Dictionary = get_food(id)
	if entry.is_empty():
		return Color(0.55, 0.42, 0.24)
	var hex_str: String = String(entry.get("color", "#8C6B3D"))
	return Color.html(hex_str)
