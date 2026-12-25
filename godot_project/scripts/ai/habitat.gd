extends RefCounted

# One live view per aquarium. No scene nodes or per-frame arrays are created here.
# The scene owns this object. Only the scene switches tank models and sizes.
const TidalTank = preload("res://scripts/tidal_tank.gd")
const DROP_X := TidalTank.DROP_X
const SHELF_Y := TidalTank.SHELF_Y
var _world: Node3D

func _init(world: Node3D) -> void:
	_world = world

var tidal: bool:
	get: return _world.tidal_tank != null and _world.tidal_tank.active
var water_y: float:
	get: return _world.tidal_tank.water_y if tidal else _world.water_level
var tide: float:
	get: return _world.tidal_tank.tide if tidal else 1.0
var ebbing: bool:
	get: return tidal and _world.tidal_tank.target_tide < _world.tidal_tank.tide
var half_x: float:
	get: return _world.tank_half_x
var half_z: float:
	get: return _world.tank_half_z
var hardscape_revision: int:
	get: return _world.hardscape.revision if _world and _world.hardscape else 0

func deep_sand_y(x: float, z: float) -> float:
	if tidal: return _world.tidal_tank.deep_sand_height(x, z)
	return sand_y(x, z)

func shallow_sand_y(x: float, z: float) -> float:
	if tidal: return _world.tidal_tank.shallow_sand_height(x, z)
	return sand_y(x, z)

func zone_of_x(x: float) -> String:
	if not tidal: return "rect"
	return "shallow" if x >= DROP_X else "deep"

func water_vy() -> float:
	if not tidal: return 0.0
	var tt = _world.tidal_tank
	var delta: float = tt.target_tide - tt.tide
	if absf(delta) <= 0.001: return 0.0
	var rate: float = 0.65 if tt.auto_cycle else 0.28
	var slope: float = maxf(6.0 * tt.tide * (1.0 - tt.tide), 0.75)
	return signf(delta) * rate * slope * (TidalTank.WATER_HIGH - TidalTank.WATER_LOW)

func predicted_depth(x: float, z: float, horizon_sec: float) -> float:
	var d := depth(x, z)
	var vy := water_vy()
	if vy < 0.0 and horizon_sec > 0.0:
		return d + vy * horizon_sec
	return d

func in_bounds_xz(point: Vector2, margin_x := 0.12, margin_z := 0.12) -> bool:
	return absf(point.x) <= half_x - margin_x and absf(point.y) <= half_z - margin_z

func sand_y(x: float, z: float) -> float:
	var base: float = _world.tidal_tank.sand_height_at(x,z) if tidal else (_world.designer.get_sand_height_at(x,z) if _world.designer else 0.12)
	return base + (_world.designer.get_carpet_offset_at(x,z) if _world.designer else 0.0)

func depth(x: float, z: float) -> float:
	return water_y - sand_y(x,z)

func current(pos: Vector3) -> Vector3:
	return _world.get_water_current(pos)

# Never sample across the vertical face of a tidal shelf.
func sand_normal(x: float, z: float, eps := 0.04, slope_limit := INF) -> Vector3:
	var left := x-eps
	var right := x+eps
	if tidal:
		if x < DROP_X and right >= DROP_X: right = DROP_X-0.01
		elif x >= DROP_X and left < DROP_X: left = DROP_X+0.01
	var dx := (sand_y(right,z)-sand_y(left,z))/maxf(right-left,0.01)
	var dz := (sand_y(x,z+eps)-sand_y(x,z-eps))/(2.0*eps)
	return Vector3(-clampf(dx,-slope_limit,slope_limit),1.0,-clampf(dz,-slope_limit,slope_limit)).normalized()

func bottom_clear(point: Vector2, clearance: float) -> bool:
	var pos := Vector3(point.x,sand_y(point.x,point.y)+0.05,point.y)
	return _world.hardscape.push(pos,clearance).is_zero_approx()
