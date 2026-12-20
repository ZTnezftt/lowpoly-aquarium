extends RefCounted

# Every non-fish species the showroom can preview and release, keyed to its colony.
const CRITTER_GROUPS := {
	"cherry_shrimp":"shrimp", "crystal_shrimp":"shrimp", "blue_bolt_shrimp":"shrimp",
	"fiddler_crab":"crab", "vampire_crab":"crab", "pom_pom_crab":"crab",
	"nerite_snail":"snail", "mystery_snail":"snail", "assassin_snail":"snail", "pleco":"snail",
	"moon_jelly":"exotic", "axolotl":"exotic", "reef_starfish":"exotic",
}
const CRITTER_LIMITS := {"moon_jelly":6, "axolotl":4, "reef_starfish":6}

const DEFAULT_CRITTER_PROFILE := {
	"locomotion": "floor_only",
	"can_climb_shelf": false,
	"amphibious": false,
	"min_safe_depth": 0.12,
	"entry_margin": 0.04,
	"retreat_margin": 0.04,
	"sense_radius": 1.25,
	"eat_range": 0.08,
	"body_radius": 0.06,
	"body_height": 0.045,
	"sand_clearance": 0.0,
	"crawl_speed": 0.06,
	"climb_speed": 0.06,
	"transit_speed": 0.22,
	"retreat_speed": 0.18,
	"diet": [],
	"food_prefs": {},
}

const CRITTER_PROFILES := {
	"cherry_shrimp": {
		"locomotion": "swim_hop", "can_climb_shelf": false, "amphibious": false,
		"min_safe_depth": 0.16, "entry_margin": 0.05, "retreat_margin": 0.04,
		"sense_radius": 1.55, "eat_range": 0.085, "body_radius": 0.05, "body_height": 0.04, "sand_clearance": 0.002,
		"crawl_speed": 0.068, "climb_speed": 0.0, "transit_speed": 0.28, "retreat_speed": 0.42,
		"diet": ["algae_wafer", "shrimp_pellet"],
		"food_prefs": {"shrimp_pellet": 1.25, "algae_wafer": 1.0},
	},
	"crystal_shrimp": {
		"locomotion": "swim_hop", "can_climb_shelf": false, "amphibious": false,
		"min_safe_depth": 0.16, "entry_margin": 0.05, "retreat_margin": 0.04,
		"sense_radius": 1.55, "eat_range": 0.085, "body_radius": 0.05, "body_height": 0.04, "sand_clearance": 0.002,
		"crawl_speed": 0.066, "climb_speed": 0.0, "transit_speed": 0.27, "retreat_speed": 0.42,
		"diet": ["algae_wafer", "shrimp_pellet"],
		"food_prefs": {"shrimp_pellet": 1.25, "algae_wafer": 1.0},
	},
	"blue_bolt_shrimp": {
		"locomotion": "swim_hop", "can_climb_shelf": false, "amphibious": false,
		"min_safe_depth": 0.16, "entry_margin": 0.05, "retreat_margin": 0.04,
		"sense_radius": 1.55, "eat_range": 0.085, "body_radius": 0.05, "body_height": 0.04, "sand_clearance": 0.002,
		"crawl_speed": 0.065, "climb_speed": 0.0, "transit_speed": 0.27, "retreat_speed": 0.42,
		"diet": ["algae_wafer", "shrimp_pellet"],
		"food_prefs": {"shrimp_pellet": 1.25, "algae_wafer": 1.0},
	},
	"pom_pom_crab": {
		"locomotion": "climb_surface", "can_climb_shelf": true, "amphibious": false,
		"min_safe_depth": 0.14, "entry_margin": 0.05, "retreat_margin": 0.05,
		"sense_radius": 1.55, "eat_range": 0.11, "body_radius": 0.085, "body_height": 0.05, "sand_clearance": 0.0,
		"crawl_speed": 0.18, "climb_speed": 0.13, "transit_speed": 0.0, "retreat_speed": 0.22,
		"diet": ["crab_pellet", "algae_wafer", "protein_pellet"],
		"food_prefs": {"crab_pellet": 1.30, "protein_pellet": 1.15, "algae_wafer": 1.0},
	},
	"vampire_crab": {
		"locomotion": "climb_surface", "can_climb_shelf": true, "amphibious": false,
		"min_safe_depth": 0.08, "entry_margin": 0.04, "retreat_margin": 0.04,
		"sense_radius": 1.55, "eat_range": 0.11, "body_radius": 0.085, "body_height": 0.055, "sand_clearance": 0.0,
		"crawl_speed": 0.20, "climb_speed": 0.14, "transit_speed": 0.0, "retreat_speed": 0.23,
		"diet": ["crab_pellet", "algae_wafer", "protein_pellet"],
		"food_prefs": {"crab_pellet": 1.30, "protein_pellet": 1.10, "algae_wafer": 1.0},
	},
	"fiddler_crab": {
		"locomotion": "climb_surface", "can_climb_shelf": true, "amphibious": true,
		"min_safe_depth": -1.0, "entry_margin": 0.0, "retreat_margin": 0.0,
		"sense_radius": 1.55, "eat_range": 0.11, "body_radius": 0.09, "body_height": 0.06, "sand_clearance": 0.0,
		"crawl_speed": 0.23, "climb_speed": 0.13, "transit_speed": 0.0, "retreat_speed": 0.24,
		"diet": ["algae_wafer", "crab_pellet"],
		"food_prefs": {"algae_wafer": 1.20, "crab_pellet": 1.0},
	},
	"nerite_snail": {
		"locomotion": "climb_surface", "can_climb_shelf": true, "amphibious": false,
		"min_safe_depth": 0.045, "entry_margin": 0.04, "retreat_margin": 0.05,
		"sense_radius": 1.15, "eat_range": 0.07, "body_radius": 0.055, "body_height": 0.04, "sand_clearance": 0.0,
		"crawl_speed": 0.017, "climb_speed": 0.016, "transit_speed": 0.0, "retreat_speed": 0.016,
		"diet": ["algae_wafer"],
		"food_prefs": {"algae_wafer": 1.0},
	},
	"mystery_snail": {
		"locomotion": "climb_surface", "can_climb_shelf": true, "amphibious": false,
		"min_safe_depth": 0.045, "entry_margin": 0.04, "retreat_margin": 0.05,
		"sense_radius": 1.15, "eat_range": 0.07, "body_radius": 0.055, "body_height": 0.045, "sand_clearance": 0.0,
		"crawl_speed": 0.021, "climb_speed": 0.018, "transit_speed": 0.0, "retreat_speed": 0.018,
		"diet": ["algae_wafer"],
		"food_prefs": {"algae_wafer": 1.0},
	},
	"assassin_snail": {
		"locomotion": "climb_surface", "can_climb_shelf": true, "amphibious": false,
		"min_safe_depth": 0.045, "entry_margin": 0.04, "retreat_margin": 0.05,
		"sense_radius": 1.15, "eat_range": 0.07, "body_radius": 0.055, "body_height": 0.045, "sand_clearance": 0.0,
		"crawl_speed": 0.023, "climb_speed": 0.020, "transit_speed": 0.0, "retreat_speed": 0.020,
		"diet": ["protein_pellet"],
		"food_prefs": {"protein_pellet": 1.2},
	},
	"pleco": {
		"locomotion": "swim_hop", "can_climb_shelf": false, "amphibious": false,
		"min_safe_depth": 0.24, "entry_margin": 0.04, "retreat_margin": 0.05,
		"sense_radius": 1.40, "eat_range": 0.12, "body_radius": 0.085, "body_height": 0.06, "sand_clearance": 0.0,
		"crawl_speed": 0.22, "climb_speed": 0.0, "transit_speed": 0.30, "retreat_speed": 0.34,
		"diet": ["algae_wafer"],
		"food_prefs": {"algae_wafer": 1.2},
	},
}

static func get_critter_profile(species_id: String) -> Dictionary:
	if CRITTER_PROFILES.has(species_id):
		return CRITTER_PROFILES[species_id]
	return DEFAULT_CRITTER_PROFILE

const DEFAULT_PROFILE := {
	"max_bank": 0.22,
	"turn_resp": 3.0,
	"sep_radius": 0.26,
	"sep_weight": 3.0,
	"forage_radius": 1.45,
	"forage_boost": 1.38,
	"rest_chance": 0.0,
	"level_poise": false,
	"traits": [],
}

const SPECIES_PROFILES := {
	"tetra": {
		"max_bank": 0.34, "turn_resp": 4.2, "sep_radius": 0.155, "sep_weight": 6.5,
		"forage_radius": 1.35, "forage_boost": 1.42, "rest_chance": 0.0, "level_poise": false,
		"school_radius": 0.62, "coh_w": 2.2, "ali_w": 1.9, "anchor_key": "school", "anchor_w": 1.55,
		"traits": ["schooling", "current_surf", "tidal_explorer"],
	},
	"guppy": {
		"max_bank": 0.26, "turn_resp": 3.6, "sep_radius": 0.21, "sep_weight": 4.5,
		"forage_radius": 1.65, "forage_boost": 1.45, "rest_chance": 0.0, "level_poise": false,
		"school_radius": 0.72, "coh_w": 0.95, "ali_w": 0.85, "anchor_key": "guppy", "anchor_w": 0.68,
		"traits": ["schooling", "surface_cruise", "tidal_explorer"],
	},
	"clownfish": {
		"max_bank": 0.22, "turn_resp": 4.6, "sep_radius": 0.20, "sep_weight": 3.8,
		"forage_radius": 1.25, "forage_boost": 1.35, "rest_chance": 0.0, "level_poise": false,
		"tether_radius": 0.42,
		"traits": ["reef_tether", "tidal_explorer"],
	},
	"angelfish": {
		"max_bank": 0.10, "turn_resp": 2.0, "sep_radius": 0.34, "sep_weight": 2.8,
		"forage_radius": 1.30, "forage_boost": 1.25, "rest_chance": 0.55, "level_poise": true,
		"traits": ["hover_inspect"],
	},
	"discus": {
		"max_bank": 0.10, "turn_resp": 1.9, "sep_radius": 0.34, "sep_weight": 2.8,
		"forage_radius": 1.25, "forage_boost": 1.22, "rest_chance": 0.55, "level_poise": true,
		"traits": ["hover_inspect"],
	},
	"betta": {
		"max_bank": 0.14, "turn_resp": 2.1, "sep_radius": 0.32, "sep_weight": 3.2,
		"forage_radius": 1.40, "forage_boost": 1.30, "rest_chance": 0.45, "level_poise": true,
		"traits": ["hover_inspect"],
	},
	"goldfish": {
		"max_bank": 0.18, "turn_resp": 2.6, "sep_radius": 0.30, "sep_weight": 2.8,
		"forage_radius": 1.85, "forage_boost": 1.50, "rest_chance": 0.0, "level_poise": false,
		"traits": ["surface_cruise", "tidal_explorer"],
	},
	"koicarp": {
		"max_bank": 0.18, "turn_resp": 2.5, "sep_radius": 0.32, "sep_weight": 2.8,
		"forage_radius": 1.95, "forage_boost": 1.52, "rest_chance": 0.0, "level_poise": false,
		"traits": ["surface_cruise", "tidal_explorer"],
	},
	"bluetang": {
		"max_bank": 0.28, "turn_resp": 3.5, "sep_radius": 0.26, "sep_weight": 3.0,
		"forage_radius": 1.50, "forage_boost": 1.40, "rest_chance": 0.0, "level_poise": false,
		"traits": ["current_surf", "tidal_explorer"],
	},
	"yellowtang": {
		"max_bank": 0.28, "turn_resp": 3.5, "sep_radius": 0.26, "sep_weight": 3.0,
		"forage_radius": 1.50, "forage_boost": 1.40, "rest_chance": 0.0, "level_poise": false,
		"traits": ["current_surf", "tidal_explorer"],
	},
	"mandarin": {
		"max_bank": 0.16, "turn_resp": 2.8, "sep_radius": 0.22, "sep_weight": 2.8,
		"forage_radius": 1.00, "forage_boost": 1.25, "rest_chance": 0.35, "level_poise": false,
		"traits": ["bottom_forage", "hover_inspect"],
	},
	"puffer": {
		"max_bank": 0.16, "turn_resp": 3.0, "sep_radius": 0.24, "sep_weight": 3.0,
		"forage_radius": 1.55, "forage_boost": 1.40, "rest_chance": 0.50, "level_poise": true,
		"traits": ["hover_inspect", "tidal_explorer"],
	},
	"bannerfish": {
		"max_bank": 0.10, "turn_resp": 2.2, "sep_radius": 0.32, "sep_weight": 2.8,
		"forage_radius": 1.35, "forage_boost": 1.28, "rest_chance": 0.40, "level_poise": true,
		"traits": ["hover_inspect"],
	},
	"cardinal": {
		"max_bank": 0.16, "turn_resp": 2.6, "sep_radius": 0.22, "sep_weight": 3.2,
		"forage_radius": 1.30, "forage_boost": 1.30, "rest_chance": 0.45, "level_poise": true,
		"school_radius": 0.68, "coh_w": 1.0, "ali_w": 0.9, "anchor_key": "", "anchor_w": 0.0,
		"traits": ["schooling", "hover_inspect"],
	},
	"gramma": {
		"max_bank": 0.20, "turn_resp": 3.8, "sep_radius": 0.22, "sep_weight": 3.4,
		"forage_radius": 1.35, "forage_boost": 1.35, "rest_chance": 0.25, "level_poise": false,
		"tether_radius": 0.48,
		"traits": ["reef_tether"],
	},
	"danio": {
		"max_bank": 0.30, "turn_resp": 4.2, "sep_radius": 0.17, "sep_weight": 5.5,
		"forage_radius": 1.60, "forage_boost": 1.45, "rest_chance": 0.0, "level_poise": false,
		"school_radius": 0.68, "coh_w": 1.8, "ali_w": 1.6, "anchor_key": "guppy", "anchor_w": 0.85,
		"traits": ["schooling", "surface_cruise", "tidal_explorer"],
	},
	"rummynose": {
		"max_bank": 0.32, "turn_resp": 4.4, "sep_radius": 0.16, "sep_weight": 6.0,
		"forage_radius": 1.45, "forage_boost": 1.42, "rest_chance": 0.0, "level_poise": false,
		"school_radius": 0.65, "coh_w": 2.1, "ali_w": 1.8, "anchor_key": "school", "anchor_w": 1.35,
		"traits": ["schooling", "current_surf", "tidal_explorer"],
	},
	"corydoras": {
		"max_bank": 0.16, "turn_resp": 3.0, "sep_radius": 0.20, "sep_weight": 3.2,
		"forage_radius": 1.25, "forage_boost": 1.30, "rest_chance": 0.30, "level_poise": false,
		"school_radius": 0.58, "coh_w": 1.1, "ali_w": 0.9, "anchor_key": "", "anchor_w": 0.0,
		"traits": ["bottom_forage", "schooling"],
	},
	"gourami": {
		"max_bank": 0.12, "turn_resp": 2.2, "sep_radius": 0.30, "sep_weight": 2.8,
		"forage_radius": 1.45, "forage_boost": 1.30, "rest_chance": 0.50, "level_poise": true,
		"traits": ["hover_inspect", "surface_cruise"],
	},
}

static func get_profile(species: String) -> Dictionary:
	if SPECIES_PROFILES.has(species): return SPECIES_PROFILES[species]
	# Procedural additions may declare traits before receiving custom tuning.
	var entry := preload("res://scripts/freshwater_fish_pack.gd").get_entry(species)
	if not entry.is_empty():
		var profile := DEFAULT_PROFILE.duplicate()
		profile.traits = entry.traits
		return profile
	return DEFAULT_PROFILE
