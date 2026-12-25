extends RefCounted
class_name Hunger

# =============================================================================
# Unified Hunger & Satiety Model (Fish, Shrimp, Crabs, Snails, Exotics)
# - hunger in [0.0, 1.0]: 0.0 = completely full, 1.0 = very hungry
# - Cozy non-lethal ecology: hunger drives foraging eagerness, swim boost,
#   and food selectivity without ever killing creatures.
# =============================================================================

const DEFAULT_RATE := 0.0014      # ~12 minutes from full (0.0) to very hungry (1.0)
const DEFAULT_MEAL := 0.34        # ~3 bites from hungry to full
const FULL_THRESHOLD := 0.16      # Below this, creature is stuffed and ignores food
const NORMAL_THRESHOLD := 0.30    # Standard appetite threshold
const FAVORITE_THRESHOLD := 0.20  # Favorite food (pref >= 0.9) tempts earlier


static func init_agent(agent: Dictionary, profile: Dictionary = {}, rng: RandomNumberGenerator = null) -> void:
	# Start moderately hungry (0.48..0.72) so newly spawned tanks respond lively to feeding.
	var initial := 0.58 if rng == null else rng.randf_range(0.48, 0.74)
	agent["hunger"] = clampf(float(profile.get("initial_hunger", initial)), 0.0, 1.0)
	agent["hunger_rate"] = float(profile.get("hunger_rate", DEFAULT_RATE))
	agent["meal_satiety"] = float(profile.get("meal_satiety", DEFAULT_MEAL))
	agent["meals_eaten"] = 0
	agent["eat_pulse"] = 0.0


static func ensure(agent: Dictionary) -> void:
	if not agent.has("hunger"):
		agent["hunger"] = 0.58
		agent["hunger_rate"] = DEFAULT_RATE
		agent["meal_satiety"] = DEFAULT_MEAL
		agent["meals_eaten"] = 0
		agent["eat_pulse"] = 0.0


static func tick(agent: Dictionary, dt: float) -> float:
	ensure(agent)
	var rate: float = float(agent.get("hunger_rate", DEFAULT_RATE))
	var h: float = clampf(float(agent["hunger"]) + rate * dt, 0.0, 1.0)
	agent["hunger"] = h
	var pulse: float = float(agent.get("eat_pulse", 0.0))
	if pulse > 0.0:
		agent["eat_pulse"] = maxf(0.0, pulse - dt * 2.8)
	return h


static func wants_food(agent: Dictionary, pref: float = 0.8) -> bool:
	if pref <= 0.0:
		return false
	ensure(agent)
	var h: float = float(agent["hunger"])
	if h < FULL_THRESHOLD:
		return false
	var thresh: float = FAVORITE_THRESHOLD if pref >= 0.9 else NORMAL_THRESHOLD
	return h >= thresh


static func urgency(agent: Dictionary) -> float:
	ensure(agent)
	var h: float = float(agent["hunger"])
	# Smoothly scales from 0.65 (mildly hungry) to 1.35 (very hungry).
	return lerpf(0.65, 1.35, clampf((h - FULL_THRESHOLD) / (1.0 - FULL_THRESHOLD), 0.0, 1.0))


static func on_eat(agent: Dictionary, nutrition_scale: float = 1.0) -> void:
	ensure(agent)
	var meal: float = float(agent.get("meal_satiety", DEFAULT_MEAL)) * maxf(0.25, nutrition_scale)
	agent["hunger"] = clampf(float(agent["hunger"]) - meal, 0.0, 1.0)
	agent["meals_eaten"] = int(agent.get("meals_eaten", 0)) + 1
	agent["eat_pulse"] = 1.0


static func satiety_percent(agent: Dictionary) -> int:
	ensure(agent)
	return roundi((1.0 - clampf(float(agent["hunger"]), 0.0, 1.0)) * 100.0)


static func label(agent: Dictionary) -> String:
	ensure(agent)
	var h: float = float(agent["hunger"])
	if h < 0.20:
		return "饱足"
	if h < 0.42:
		return "舒适"
	if h < 0.68:
		return "微饿"
	if h < 0.86:
		return "饥饿"
	return "很饿"
