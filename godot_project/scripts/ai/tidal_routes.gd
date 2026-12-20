extends RefCounted

const Habitat = preload("res://scripts/ai/habitat.gd")

const GRID_SPACING := 0.065
const MARGIN_X := 0.14
const MARGIN_Z := 0.14

# Cached per-world navigation data invalidated lazily on hardscape revision or tank switch.
var _revision := -1
var _tidal := false
var _half_x := 0.0
var _half_z := 0.0
var _grids := {}       # key: "zone:clearance_mm" -> AStarGrid2D
var _gates := {}       # key: "loco:clearance_mm" -> Array[Dictionary]


func invalidate() -> void:
	_revision = -1
	_grids.clear()
	_gates.clear()


func _sync_cache(world: Node3D) -> void:
	var env: Habitat = world.habitat
	var rev := env.hardscape_revision
	if rev != _revision or env.tidal != _tidal or not is_equal_approx(env.half_x, _half_x) or not is_equal_approx(env.half_z, _half_z):
		_revision = rev
		_tidal = env.tidal
		_half_x = env.half_x
		_half_z = env.half_z
		_grids.clear()
		_gates.clear()


func _clearance_key(radius: float) -> int:
	return maxi(40, int(round(radius * 1000.0 / 10.0)) * 10)


func _get_zone_grid(world: Node3D, zone: String, clearance: float) -> AStarGrid2D:
	_sync_cache(world)
	var key := "%s:%d" % [zone, _clearance_key(clearance)]
	if _grids.has(key):
		return _grids[key]
	var env: Habitat = world.habitat
	var hx := env.half_x
	var hz := env.half_z
	var drop_x := Habitat.DROP_X
	var x_min := -hx + MARGIN_X
	var x_max := hx - MARGIN_X
	if env.tidal:
		if zone == "deep":
			x_max = drop_x - 0.08
		elif zone == "shallow":
			x_min = drop_x + 0.04
	var grid := AStarGrid2D.new()
	grid.offset = Vector2(x_min, -hz + MARGIN_Z)
	grid.cell_size = Vector2.ONE * GRID_SPACING
	var nx := maxi(2, 1 + floori((x_max - x_min) / GRID_SPACING))
	var nz := maxi(2, 1 + floori((hz - MARGIN_Z - grid.offset.y) / GRID_SPACING))
	grid.region = Rect2i(0, 0, nx, nz)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	var probe_r := clearance
	for x in nx:
		for z in nz:
			var cell := Vector2i(x, z)
			var pt := grid.get_point_position(cell)
			var sy := env.deep_sand_y(pt.x, pt.y) if zone == "deep" else (env.shallow_sand_y(pt.x, pt.y) if zone == "shallow" else env.sand_y(pt.x, pt.y))
			if not world.hardscape.push(Vector3(pt.x, sy + 0.04, pt.y), probe_r).is_zero_approx():
				grid.set_point_solid(cell)
	_grids[key] = grid
	return grid


func _nearest_open_cell(grid: AStarGrid2D, pt: Vector2, max_ring := 2) -> Vector2i:
	var c := Vector2i(((pt - grid.offset) / GRID_SPACING).round()).clamp(Vector2i.ZERO, grid.region.end - Vector2i.ONE)
	if not grid.is_point_solid(c):
		return c
	var best := Vector2i(-1, -1)
	var best_d := INF
	for ring in range(1, max_ring + 1):
		for dx in range(-ring, ring + 1):
			for dz in range(-ring, ring + 1):
				if absf(dx) != ring and absf(dz) != ring:
					continue
				var cand := c + Vector2i(dx, dz)
				if not grid.region.has_point(cand) or grid.is_point_solid(cand):
					continue
				var d := pt.distance_squared_to(grid.get_point_position(cand))
				if d < best_d:
					best_d = d
					best = cand
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


func _run_grid_path(
	world: Node3D,
	grid: AStarGrid2D,
	start_xz: Vector2,
	goal_xz: Vector2,
	zone: String,
	min_depth: float,
	check_depth: bool
) -> PackedVector2Array:
	var env: Habitat = world.habitat
	var masked: Array[Vector2i] = []
	if check_depth and env.tidal and zone == "shallow":
		for x in grid.region.size.x:
			for z in grid.region.size.y:
				var cell := Vector2i(x, z)
				if grid.is_point_solid(cell):
					continue
				var pt := grid.get_point_position(cell)
				if env.depth(pt.x, pt.y) < min_depth:
					grid.set_point_solid(cell, true)
					masked.append(cell)

	var start_cell := _nearest_open_cell(grid, start_xz, 2)
	var goal_cell := _nearest_open_cell(grid, goal_xz, 1)
	var path := PackedVector2Array()
	if start_cell.x >= 0 and goal_cell.x >= 0:
		path = grid.get_point_path(start_cell, goal_cell)
		if not path.is_empty():
			# Replace final grid center with exact goal_xz if clear on sand.
			if goal_xz.distance_to(path[path.size() - 1]) < GRID_SPACING * 1.4:
				path[path.size() - 1] = goal_xz

	for cell in masked:
		grid.set_point_solid(cell, false)
	return path


func _get_crossing_gates(world: Node3D, loco: String, body_r: float, body_h: float) -> Array:
	_sync_cache(world)
	var key := "%s:%d" % [loco, _clearance_key(body_r)]
	if _gates.has(key):
		return _gates[key]
	var env: Habitat = world.habitat
	var result: Array = []
	if not env.tidal:
		_gates[key] = result
		return result
	var drop_x := Habitat.DROP_X
	var hz := env.half_z
	var z_start := -hz + MARGIN_Z + 0.04
	var z_end := hz - MARGIN_Z - 0.04
	var steps := maxi(1, floori((z_end - z_start) / GRID_SPACING))
	var wall_r := maxf(0.055, body_r * 0.85)
	var land_r := maxf(0.065, body_r + 0.01)

	for i in range(steps + 1):
		var z := z_start + float(i) * GRID_SPACING
		var deep_y := env.deep_sand_y(drop_x - 0.14, z)
		var shallow_y := env.shallow_sand_y(drop_x + 0.08, z)
		if loco == "climb_surface":
			var deep_x := drop_x - (0.20 if body_r >= 0.08 else 0.16)
			var shallow_x := drop_x + (0.22 if body_r >= 0.08 else 0.15)
			if not env.bottom_clear(Vector2(deep_x, z), land_r):
				continue
			if not env.bottom_clear(Vector2(shallow_x, z), land_r):
				continue
			# Vertical wall column + lower fillet + upper lip check.
			var blocked := false
			var probe_top := shallow_y + maxf(0.04, body_h)
			var y := deep_y + 0.03
			while y <= probe_top:
				if not world.hardscape.push(Vector3(drop_x - 0.02, y, z), wall_r).is_zero_approx():
					blocked = true
					break
				y += 0.05
			if blocked:
				continue
			# Upper lip edge and shallow lip transition.
			if not world.hardscape.segment_clear(
				Vector3(drop_x - 0.03, shallow_y + body_h * 0.55, z),
				Vector3(shallow_x, shallow_y + body_h * 0.55, z),
				wall_r, 0.04
			):
				continue
			# Deep approach to foot of wall.
			if not world.hardscape.segment_clear(
				Vector3(deep_x, deep_y + 0.04, z),
				Vector3(drop_x - 0.04, deep_y + 0.04, z),
				wall_r, 0.04
			):
				continue
			result.append({
				"z": z,
				"deep_x": deep_x,
				"shallow_x": shallow_x,
				"deep_y": deep_y,
				"shallow_y": shallow_y,
				"crest_y": shallow_y + body_h,
			})
		elif loco == "swim_hop":
			var launch_x := drop_x - 0.18
			var land_x := drop_x + 0.16
			var crest_y := maxf(shallow_y + 0.08, Habitat.SHELF_Y + 0.12)
			if not env.bottom_clear(Vector2(launch_x, z), land_r):
				continue
			if not env.bottom_clear(Vector2(land_x, z), land_r):
				continue
			var swim_r := maxf(0.05, body_r)
			# Ascent column on deep side.
			if not world.hardscape.segment_clear(
				Vector3(launch_x, deep_y + 0.05, z),
				Vector3(drop_x - 0.10, crest_y, z),
				swim_r, 0.05
			):
				continue
			# Horizontal crossing over the upper lip.
			if not world.hardscape.segment_clear(
				Vector3(drop_x - 0.10, crest_y, z),
				Vector3(land_x, crest_y, z),
				swim_r, 0.04
			):
				continue
			# Descent to shallow landing.
			if not world.hardscape.segment_clear(
				Vector3(land_x, crest_y, z),
				Vector3(land_x, shallow_y + 0.04, z),
				swim_r, 0.04
			):
				continue
			result.append({
				"z": z,
				"deep_x": launch_x,
				"shallow_x": land_x,
				"deep_y": deep_y,
				"shallow_y": shallow_y,
				"crest_y": crest_y,
			})
	_gates[key] = result
	return result


static func _path_length(path: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(path.size() - 1):
		total += path[i].distance_to(path[i + 1])
	return total


func plan_route(
	world: Node3D,
	start: Vector3,
	goal: Vector3,
	cap: Dictionary,
	retreat := false
) -> Dictionary:
	_sync_cache(world)
	var env: Habitat = world.habitat
	var rev := env.hardscape_revision
	var loco: String = String(cap.get("locomotion", "floor_only"))
	var amphibious: bool = bool(cap.get("amphibious", false))
	var min_depth: float = float(cap.get("min_safe_depth", 0.12))
	var entry_margin: float = float(cap.get("entry_margin", 0.04))
	var body_r: float = float(cap.get("body_radius", 0.06))
	var body_h: float = float(cap.get("body_height", 0.045))
	var crawl_spd: float = maxf(0.015, float(cap.get("crawl_speed", 0.08)))
	var cross_spd: float = maxf(0.015, float(cap.get("climb_speed", 0.08)) if loco == "climb_surface" else float(cap.get("transit_speed", 0.25)))
	var retreat_spd: float = maxf(0.015, float(cap.get("retreat_speed", crawl_spd)))
	var grid_clear := maxf(0.055, body_r + 0.008)

	var start_xz := Vector2(start.x, start.z)
	var goal_xz := Vector2(goal.x, goal.z)
	var start_zone := env.zone_of_x(start.x)
	var goal_zone := env.zone_of_x(goal.x)

	# Non-tidal or same-zone planning.
	if start_zone == goal_zone:
		var check_d := env.tidal and goal_zone == "shallow" and not amphibious and not retreat
		var req_depth := min_depth + entry_margin
		if check_d:
			if env.ebbing or env.depth(goal.x, goal.z) < req_depth:
				return {"ok": false, "reason": "unsafe_depth", "revision": rev}
		var grid := _get_zone_grid(world, start_zone, grid_clear)
		var path := _run_grid_path(world, grid, start_xz, goal_xz, start_zone, min_depth, check_d)
		if path.is_empty():
			return {"ok": false, "reason": "blocked", "revision": rev}
		var length := _path_length(path)
		var est_t := length / crawl_spd
		if check_d and env.predicted_depth(goal.x, goal.z, est_t) < min_depth:
			return {"ok": false, "reason": "unsafe_depth", "revision": rev}
		return {
			"ok": true,
			"reason": "same_zone",
			"total_cost": length,
			"est_time": est_t,
			"crossing_z": NAN,
			"revision": rev,
			"segments": [{"kind": "FLOOR", "zone": start_zone, "points": path}],
		}

	# Cross-zone tidal planning (deep <-> shallow).
	if loco == "floor_only":
		return {"ok": false, "reason": "cannot_cross", "revision": rev}
	if loco == "climb_surface" and not bool(cap.get("can_climb_shelf", false)):
		return {"ok": false, "reason": "cannot_cross", "revision": rev}

	var going_up := (start_zone == "deep" and goal_zone == "shallow")
	if going_up and not amphibious:
		if env.ebbing:
			return {"ok": false, "reason": "ebbing", "revision": rev}
		if env.depth(goal.x, goal.z) < min_depth + entry_margin:
			return {"ok": false, "reason": "unsafe_depth", "revision": rev}

	var gates := _get_crossing_gates(world, loco, body_r, body_h)
	if gates.is_empty():
		return {"ok": false, "reason": "blocked", "revision": rev}

	var deep_grid := _get_zone_grid(world, "deep", grid_clear)
	var shallow_grid := _get_zone_grid(world, "shallow", grid_clear)
	var check_shallow_d := not amphibious and not retreat

	# Sort gates by simple 2D heuristic so the optimal gate is found quickly.
	var ordered: Array = gates.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := absf(start.z - float(a.z)) + absf(goal.z - float(a.z))
		var db := absf(start.z - float(b.z)) + absf(goal.z - float(b.z))
		return da < db
	)

	var best_plan := {}
	var best_cost := INF
	var checked := 0

	for g in ordered:
		var gz: float = g.z
		var deep_pt := Vector2(float(g.deep_x), gz)
		var shallow_pt := Vector2(float(g.shallow_x), gz)
		var crest_y: float = g.crest_y

		# Dynamic water-level validation at the crossing lip.
		if not amphibious and not retreat:
			var lip_depth := env.depth(shallow_pt.x, gz)
			var req_lip := min_depth + (entry_margin if going_up else 0.0)
			if lip_depth < req_lip:
				continue
			if loco == "swim_hop" and crest_y > env.water_y - 0.045:
				continue
		elif loco == "swim_hop" and retreat:
			# Even during retreat, shrimp need water over the lip to swim off.
			if env.water_y < float(g.shallow_y) + 0.03:
				continue

		var p1: PackedVector2Array
		var p2: PackedVector2Array
		if going_up:
			p1 = _run_grid_path(world, deep_grid, start_xz, deep_pt, "deep", 0.0, false)
			if p1.is_empty():
				continue
			p2 = _run_grid_path(world, shallow_grid, shallow_pt, goal_xz, "shallow", min_depth, check_shallow_d)
			if p2.is_empty():
				continue
		else:
			p1 = _run_grid_path(world, shallow_grid, start_xz, shallow_pt, "shallow", min_depth, check_shallow_d)
			if p1.is_empty():
				continue
			p2 = _run_grid_path(world, deep_grid, deep_pt, goal_xz, "deep", 0.0, false)
			if p2.is_empty():
				continue

		var vert_len := absf(float(g.shallow_y) - float(g.deep_y)) + absf(float(g.shallow_x) - float(g.deep_x))
		var floor_len := _path_length(p1) + _path_length(p2)
		var cross_time := vert_len / cross_spd
		var est_time := floor_len / crawl_spd + cross_time
		var total_cost := floor_len + vert_len * 1.35

		if going_up and not amphibious:
			# Return channel & safety horizon check: ensure enough time to arrive and still retreat safely.
			var return_time := (_path_length(p2) / retreat_spd) + cross_time
			if env.predicted_depth(goal.x, goal.z, est_time + return_time) < min_depth:
				continue
			if env.predicted_depth(shallow_pt.x, gz, est_time + return_time) < min_depth:
				continue

		if total_cost < best_cost:
			best_cost = total_cost
			var cross_seg: Dictionary
			if loco == "climb_surface":
				cross_seg = {
					"kind": "CLIMB_UP" if going_up else "CLIMB_DOWN",
					"z": gz,
					"deep_x": float(g.deep_x),
					"shallow_x": float(g.shallow_x),
				}
			else:
				cross_seg = {
					"kind": "SWIM_UP" if going_up else "SWIM_DOWN",
					"z": gz,
					"launch_x": float(g.deep_x) if going_up else float(g.shallow_x),
					"land_x": float(g.shallow_x) if going_up else float(g.deep_x),
					"crest_y": crest_y,
				}
			best_plan = {
				"ok": true,
				"reason": "cross_up" if going_up else "cross_down",
				"total_cost": total_cost,
				"est_time": est_time,
				"crossing_z": gz,
				"revision": rev,
				"segments": [
					{"kind": "FLOOR", "zone": start_zone, "points": p1},
					cross_seg,
					{"kind": "FLOOR", "zone": goal_zone, "points": p2},
				],
			}
		checked += 1
		if checked >= 8 and not best_plan.is_empty():
			break

	if best_plan.is_empty():
		return {"ok": false, "reason": "blocked", "revision": rev}
	return best_plan


func plan_retreat(world: Node3D, start: Vector3, cap: Dictionary) -> Dictionary:
	_sync_cache(world)
	var env: Habitat = world.habitat
	var rev := env.hardscape_revision
	if not env.tidal or env.zone_of_x(start.x) != "shallow":
		return {"ok": false, "reason": "already_safe", "revision": rev}

	var loco: String = String(cap.get("locomotion", "floor_only"))
	var body_r: float = float(cap.get("body_radius", 0.06))
	var body_h: float = float(cap.get("body_height", 0.045))
	var gates := _get_crossing_gates(world, loco, body_r, body_h)
	var ordered: Array = gates.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return absf(start.z - float(a.z)) < absf(start.z - float(b.z))
	)
	for g in ordered:
		var gz: float = g.z
		var goal := Vector3(float(g.deep_x) - 0.12, env.deep_sand_y(float(g.deep_x) - 0.12, gz), gz)
		var plan := plan_route(world, start, goal, cap, true)
		if plan.get("ok", false):
			plan["reason"] = "retreat"
			return plan

	# All crossing gates blocked: find safest (deepest) reachable point on shallow shelf.
	var grid_clear := maxf(0.055, body_r + 0.008)
	var shallow_grid := _get_zone_grid(world, "shallow", grid_clear)
	var start_xz := Vector2(start.x, start.z)
	var best_pt := start_xz
	var best_depth := env.depth(start.x, start.z)
	var best_path := PackedVector2Array()
	var start_cell := _nearest_open_cell(shallow_grid, start_xz, 2)
	if start_cell.x >= 0:
		for x in mini(4, shallow_grid.region.size.x):
			for z in shallow_grid.region.size.y:
				var cell := Vector2i(x, z)
				if shallow_grid.is_point_solid(cell):
					continue
				var pt := shallow_grid.get_point_position(cell)
				var d := env.depth(pt.x, pt.y)
				if d <= best_depth + 0.005:
					continue
				var path := shallow_grid.get_point_path(start_cell, cell)
				if not path.is_empty():
					best_depth = d
					best_pt = pt
					best_path = path
	return {
		"ok": false,
		"reason": "blocked",
		"revision": rev,
		"fallback_point": best_pt,
		"fallback_path": best_path,
	}


# Legacy static helpers kept intact for existing callers & regression baselines.
static func escape_path(world: Node3D, pos: Vector3, crawl := false) -> PackedVector2Array:
	var env: Habitat = world.habitat
	var hx := env.half_x
	var hz := env.half_z
	var drop_x := Habitat.DROP_X
	var grid := AStarGrid2D.new()
	var spacing := 0.065
	grid.offset = Vector2(drop_x if crawl else drop_x-0.13,-hz+0.14)
	grid.cell_size = Vector2.ONE*spacing
	grid.region = Rect2i(0,0,1+floori((hx-0.12-grid.offset.x)/spacing),1+floori((hz-0.14-grid.offset.y)/spacing))
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	var start := Vector2i(((Vector2(pos.x,pos.z)-grid.offset)/spacing).round()).clamp(Vector2i.ZERO,grid.region.end-Vector2i.ONE)
	for x in grid.region.size.x:
		for z in grid.region.size.y:
			var cell := Vector2i(x,z)
			var pt := grid.get_point_position(cell)
			var y: float = env.shallow_sand_y(pt.x,pt.y)+0.002
			if cell != start and not world.hardscape.push(Vector3(pt.x,y,pt.y),0.082).is_zero_approx():
				grid.set_point_solid(cell)
	for offset in grid.region.size.y:
		for side in [-1,1]:
			var end := Vector2i(0,start.y+offset*int(side))
			if not grid.region.has_point(end) or grid.is_point_solid(end): continue
			if crawl:
				# A snail needs both the wall and the bottom landing clear.
				var z := grid.get_point_position(end).y
				var floor_y: float = env.deep_sand_y(drop_x-0.06,z)
				var blocked := false
				for j in 12:
					var probe := Vector3(drop_x-0.02,floor_y+j*0.055,z)
					if not world.hardscape.push(probe,0.065).is_zero_approx():
						blocked = true
						break
				if blocked or not world.bottom_target_clear(Vector2(drop_x-0.14,z),0.085): continue
			var path := grid.get_point_path(start,end)
			if not path.is_empty(): return path
	return PackedVector2Array()


static func swim_lanes(world: Node3D) -> PackedFloat32Array:
	var env: Habitat = world.habitat
	var tank_hz := env.half_z
	var drop_x := Habitat.DROP_X
	var lanes := PackedFloat32Array()
	for k in range(-6,7):
		var z := k * (tank_hz-0.20)/6.0
		var open := true
		for j in 7:
			var x := drop_x+0.06*j
			var y := env.sand_y(x,z)+0.11
			if not world.hardscape.push(Vector3(x,y,z),0.115).is_zero_approx():
				open = false
				break
		if open: lanes.append(z)
	return lanes
