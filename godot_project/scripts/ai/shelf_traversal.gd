extends RefCounted

# Continuous bidirectional arc-length traversal across the tidal drop-off wall.
# Parameterized by u in [0, total_len]:
#   u = 0         -> deep sand floor (x = DROP_X - deep_exit)
#   u = total_len -> shallow sand floor (x = DROP_X + shallow_exit)
# Moving UP increases u (+1); moving DOWN decreases u (-1).
# Reversing mid-climb simply flips direction on the same u with zero position jump.

const Habitat = preload("res://scripts/ai/habitat.gd")

var active := false
var z := 0.0
var radius := 0.055
var deep_exit := 0.16
var shallow_exit := 0.14
var wall_offset := 0.0
var direction := 1 # +1 = deep -> shallow, -1 = shallow -> deep
var u := 0.0
var total_len := 0.0

var floor_y := 0.14
var top_y := 0.78
var u_deep_end := 0.0
var u_fillet_end := 0.0
var u_wall_end := 0.0
var u_lip_end := 0.0

# Orientation state for smooth, gimbal-lock-free surface alignment.
var heading_angle := 0.0   # For forward crawlers (snails): 0 = +u (UP), PI = -u (DOWN)
var side_sign := 1.0       # For sidestepping crawlers (crabs): +1 = face +Z, -1 = face -Z


func begin(
	env: Habitat,
	crossing_z: float,
	going_up: bool,
	arc_radius: float,
	deep_dist: float,
	shallow_dist: float,
	surface_offset := 0.0,
	crab_side := 1.0
) -> void:
	z = crossing_z
	radius = maxf(0.02, arc_radius)
	deep_exit = maxf(radius, deep_dist)
	shallow_exit = maxf(0.0, shallow_dist)
	wall_offset = surface_offset
	direction = 1 if going_up else -1
	side_sign = 1.0 if crab_side >= 0.0 else -1.0
	heading_angle = 0.0 if going_up else PI
	_measure(env)
	u = 0.0 if going_up else total_len
	active = true


func reverse_to_deep() -> void:
	if not active:
		return
	direction = -1


func _measure(env: Habitat) -> void:
	var drop_x := Habitat.DROP_X - wall_offset
	floor_y = env.deep_sand_y(drop_x - radius, z)
	top_y = env.shallow_sand_y(Habitat.DROP_X, z)
	var bend := PI * 0.5 * radius
	u_deep_end = maxf(0.0, deep_exit - radius)
	u_fillet_end = u_deep_end + bend
	u_wall_end = u_fillet_end + maxf(0.01, top_y - floor_y - radius)
	u_lip_end = u_wall_end + bend
	total_len = u_lip_end + shallow_exit


func progress_fraction() -> float:
	if total_len <= 0.0001:
		return 0.0
	return clampf(u / total_len, 0.0, 1.0)


func is_on_wall() -> bool:
	return active and u >= u_deep_end and u <= u_lip_end


func sample(env: Habitat) -> Dictionary:
	_measure(env)
	var drop_x := Habitat.DROP_X - wall_offset
	var bend := PI * 0.5 * radius
	var pos := Vector3(drop_x, top_y, z)
	var up := Vector3.UP
	var tangent_up := Vector3.RIGHT # Unit direction of increasing u

	if u < u_deep_end:
		var x := drop_x - deep_exit + u
		pos = Vector3(x, env.deep_sand_y(x, z), z)
		var sn := env.sand_normal(x, z)
		var blend := smoothstep(maxf(0.0, u_deep_end - 0.07), maxf(0.001, u_deep_end), u)
		up = sn.slerp(Vector3.UP, blend).normalized()
		tangent_up = Vector3.RIGHT.slide(up).normalized()
	elif u < u_fillet_end:
		var angle := clampf((u - u_deep_end) / radius, 0.0, PI * 0.5)
		pos = Vector3(
			drop_x - radius * (1.0 - sin(angle)),
			floor_y + radius * (1.0 - cos(angle)),
			z
		)
		up = Vector3(-sin(angle), cos(angle), 0.0).normalized()
		tangent_up = Vector3(cos(angle), sin(angle), 0.0).normalized()
	elif u < u_wall_end:
		pos = Vector3(drop_x, floor_y + radius + (u - u_fillet_end), z)
		up = Vector3.LEFT
		tangent_up = Vector3.UP
	elif u < u_lip_end:
		var t := clampf((u - u_wall_end) / maxf(bend, 0.0001), 0.0, 1.0)
		var lip_normal := env.sand_normal(Habitat.DROP_X, z)
		pos = Vector3(drop_x, top_y, z)
		up = Vector3.LEFT.slerp(lip_normal, t).normalized()
		tangent_up = up.cross(Vector3.BACK).normalized()
	else:
		var x := Habitat.DROP_X + (u - u_lip_end)
		pos = Vector3(x, env.shallow_sand_y(x, z), z)
		var sn := env.sand_normal(x, z)
		var blend := smoothstep(u_lip_end, u_lip_end + 0.06, u)
		var lip_normal := env.sand_normal(Habitat.DROP_X, z)
		up = lip_normal.slerp(sn, blend).normalized()
		tangent_up = Vector3.RIGHT.slide(up).normalized()

	return {
		"pos": pos,
		"up": up,
		"tangent_up": tangent_up,
		"done_up": u >= total_len - 0.0001,
		"done_down": u <= 0.0001,
	}


func step_crawler(env: Habitat, speed: float, dt: float, turn_limit := 0.48) -> Dictionary:
	# Forward-oriented surface crawler (snails).
	# If reversed mid-wall, smoothly turns heading_angle before moving in new direction.
	var target_h := 0.0 if direction > 0 else PI
	var err := absf(angle_difference(heading_angle, target_h))
	var align := 1.0
	if err > 0.001:
		heading_angle = wrapf(rotate_toward(heading_angle, target_h, turn_limit * dt), -PI, PI)
		align = maxf(0.0, cos(angle_difference(heading_angle, target_h)))
	var step_dist := speed * align * dt * float(direction)
	u = clampf(u + step_dist, 0.0, total_len)
	var s := sample(env)
	var up: Vector3 = s.up
	var t_up: Vector3 = s.tangent_up
	var side_z := up.cross(t_up).normalized()
	var fwd := (t_up * cos(heading_angle) + side_z * sin(heading_angle)).normalized()
	var right := up.cross(fwd).normalized()
	fwd = right.cross(up).normalized()
	var finished: bool = (direction > 0 and bool(s.done_up)) or (direction < 0 and bool(s.done_down))
	if finished:
		active = false
	return {
		"pos": s.pos,
		"up": up,
		"basis": Basis(right, up, fwd),
		"speed": speed * align,
		"finished": finished,
		"arrived_shallow": finished and direction > 0,
		"arrived_deep": finished and direction < 0,
		"yaw": atan2(fwd.x, fwd.z),
	}


func step_sidestepper(env: Habitat, speed: float, dt: float) -> Dictionary:
	# Sideways-oriented surface crawler (crabs).
	# Body faces +-Z parallel to the wall so legs grip along the climb tangent.
	# Reversing direction mid-wall requires zero body flip.
	u = clampf(u + speed * dt * float(direction), 0.0, total_len)
	var s := sample(env)
	var up: Vector3 = s.up
	var fwd := Vector3(0.0, 0.0, side_sign).slide(up)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(0.0, 0.0, side_sign)
	else:
		fwd = fwd.normalized()
	var right := up.cross(fwd).normalized()
	fwd = right.cross(up).normalized()
	var finished: bool = (direction > 0 and bool(s.done_up)) or (direction < 0 and bool(s.done_down))
	if finished:
		active = false
	return {
		"pos": s.pos,
		"up": up,
		"basis": Basis(right, up, fwd),
		"speed": speed,
		"finished": finished,
		"arrived_shallow": finished and direction > 0,
		"arrived_deep": finished and direction < 0,
		"yaw": 0.0 if side_sign > 0.0 else PI,
	}
