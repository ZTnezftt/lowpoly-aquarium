extends RefCounted

const FoodCatalog = preload("res://scripts/ai/food_catalog.gd")

const DATA_PATH := "res://data/species.json"

# Every non-fish species the showroom can preview and release, keyed to its colony.
# Kept as const because aquarium_world.gd aliases them as const.
const CRITTER_GROUPS := {
	"cherry_shrimp":"shrimp", "crystal_shrimp":"shrimp", "blue_bolt_shrimp":"shrimp",
	"fiddler_crab":"crab", "vampire_crab":"crab", "pom_pom_crab":"crab",
	"nerite_snail":"snail", "mystery_snail":"snail", "assassin_snail":"snail", "pleco":"snail",
	"moon_jelly":"exotic", "axolotl":"exotic", "reef_starfish":"exotic", "garden_eel":"exotic",
}
const CRITTER_LIMITS := {"moon_jelly":6, "axolotl":4, "reef_starfish":6}

static var DEFAULT_CRITTER_PROFILE: Dictionary = {}
static var CRITTER_PROFILES: Dictionary = {}
static var DEFAULT_PROFILE: Dictionary = {}
static var SPECIES_PROFILES: Dictionary = {}
static var _loaded := false


static func _static_init() -> void:
	reload()


static func reload() -> void:
	DEFAULT_CRITTER_PROFILE = {}
	CRITTER_PROFILES = {}
	DEFAULT_PROFILE = {}
	SPECIES_PROFILES = {}
	_loaded = true

	if not FileAccess.file_exists(DATA_PATH):
		push_error("Species: missing config file at %s" % DATA_PATH)
		return
	var file: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("Species: failed to open %s" % DATA_PATH)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("Species: invalid JSON root in %s" % DATA_PATH)
		return
	var root_dict: Dictionary = parsed

	var raw_def_crit: Variant = root_dict.get("default_critter", {})
	if raw_def_crit is Dictionary:
		DEFAULT_CRITTER_PROFILE = (raw_def_crit as Dictionary).duplicate(true)

	var raw_crits: Variant = root_dict.get("critters", {})
	if raw_crits is Dictionary:
		for key: Variant in (raw_crits as Dictionary):
			var sid: String = String(key)
			var raw_p: Variant = (raw_crits as Dictionary)[key]
			if raw_p is Dictionary:
				CRITTER_PROFILES[sid] = (raw_p as Dictionary).duplicate(true)

	var raw_def_fish: Variant = root_dict.get("default_fish", {})
	if raw_def_fish is Dictionary:
		DEFAULT_PROFILE = (raw_def_fish as Dictionary).duplicate(true)

	var raw_fish: Variant = root_dict.get("fish", {})
	if raw_fish is Dictionary:
		for key: Variant in (raw_fish as Dictionary):
			var fid: String = String(key)
			var raw_p: Variant = (raw_fish as Dictionary)[key]
			if raw_p is Dictionary:
				SPECIES_PROFILES[fid] = (raw_p as Dictionary).duplicate(true)


static func _ensure_loaded() -> void:
	if not _loaded:
		reload()


static func get_critter_profile(species_id: String) -> Dictionary:
	_ensure_loaded()
	if CRITTER_PROFILES.has(species_id):
		return CRITTER_PROFILES[species_id] as Dictionary
	return DEFAULT_CRITTER_PROFILE


static func get_profile(species: String) -> Dictionary:
	_ensure_loaded()
	if SPECIES_PROFILES.has(species):
		return SPECIES_PROFILES[species] as Dictionary
	return DEFAULT_PROFILE


static func get_diet(profile: Dictionary) -> Array:
	var raw: Variant = profile.get("diet", [])
	if raw is Array:
		return raw as Array
	return []


static func get_food_pref(profile: Dictionary, food_type: String) -> float:
	var raw_prefs: Variant = profile.get("food_prefs", {})
	if raw_prefs is Dictionary and (raw_prefs as Dictionary).has(food_type):
		return float((raw_prefs as Dictionary)[food_type])
	if can_eat(profile, food_type):
		return 1.0
	return 0.0


static func can_eat(profile: Dictionary, food_type: String) -> bool:
	var diet: Array = get_diet(profile)
	if not (food_type in diet):
		return false
	var raw_prefs: Variant = profile.get("food_prefs", {})
	if raw_prefs is Dictionary and (raw_prefs as Dictionary).has(food_type):
		return float((raw_prefs as Dictionary)[food_type]) > 0.0
	return true


static func format_diet_summary(profile: Dictionary) -> String:
	var diet: Array = get_diet(profile)
	if diet.is_empty():
		return ""
	var items: Array[Dictionary] = []
	for raw_ft: Variant in diet:
		var ft: String = String(raw_ft)
		var pref: float = get_food_pref(profile, ft)
		if pref <= 0.0:
			continue
		items.append({"id": ft, "pref": pref})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["pref"]) > float(b["pref"]))
	var labels: Array[String] = []
	var cap: int = mini(3, items.size())
	for i in cap:
		labels.append(FoodCatalog.get_label(String(items[i]["id"])))
	return " / ".join(labels)
