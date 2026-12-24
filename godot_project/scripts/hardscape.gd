extends RefCounted

# Sample only when geometry changes. Rocks are solid vertical columns, while
# branches keep separate height bands so swimmers can pass underneath.
const CELL := 0.06
const BIN := 0.16
const REACH := 0.20
var bins := {}
# Lazily narrow dense bins for repeated body and look-ahead queries.
# Filtering uses the entire bin plus the largest radius in the class, so
# the result and the order of potentially intersecting boxes stay unchanged.
const SHORT_REACH := 0.08
const MEDIUM_REACH := 0.14
var _short_bins := {}
var _medium_bins := {}
var solids: Array[AABB] = []
var signature := []
var sources := []
var descriptors := []
var pipe := AABB()
var revision := 0

func begin() -> void:
	sources.clear()
	descriptors.clear()

func add(item: Node3D, to_tank: Transform3D, reef: bool, owner_id: int) -> void:
	if not item.is_visible_in_tree() or item.is_queued_for_deletion(): return
	if item is MeshInstance3D and item.mesh:
		sources.append(item.mesh)
		descriptors.append([owner_id, item.mesh.get_rid(), to_tank * item.global_transform, reef, item.mesh.get_aabb()])
	for child in item.get_children():
		if child is Node3D: add(child, to_tank, reef, owner_id)

func rebuild(obstacles: Array, filter_box: AABB) -> void:
	if descriptors == signature and pipe == filter_box: return
	signature = descriptors.duplicate()
	pipe = filter_box
	revision += 1
	bins.clear()
	_short_bins.clear()
	_medium_bins.clear()
	solids.clear()
	obstacles.clear()
	if pipe.has_volume(): _index(pipe)
	for i in sources.size():
		var mesh: Mesh = sources[i]
		var spec: Array = descriptors[i]
		var transform: Transform3D = spec[2]
		var bounds: AABB = transform * mesh.get_aabb()
		if spec[3]:
			solids.append(bounds)
			obstacles.append({"id":spec[0],"pos":bounds.get_center(),"top":bounds.end.y,"reef":true})
		var vertices := transform * mesh.get_faces()
		var cells := {}
		for j in range(0,vertices.size(),3):
			var a := vertices[j]
			var b := vertices[j+1]
			var c := vertices[j+2]
			var rows := maxi(1,ceili(maxf(a.distance_to(b),a.distance_to(c))/(CELL*0.45)))
			for row in rows+1:
				var u := a.lerp(b,float(row)/rows)
				var v := a.lerp(c,float(row)/rows)
				var steps := maxi(1,ceili(u.distance_to(v)/(CELL*0.45)))
				for k in steps+1:
					var p := u.lerp(v,float(k)/steps)
					var key := Vector3i((p/CELL).floor())
					if spec[3]: key.y = 0
					var box: AABB = cells.get(key,AABB(p,Vector3.ZERO))
					cells[key] = box.expand(p)
		for box: AABB in cells.values(): _index(box.grow(0.012))

func _index(box: AABB) -> void:
	var padded := box.grow(REACH)
	var lo := Vector3i((padded.position/BIN).floor())
	var hi := Vector3i((padded.end/BIN).floor())
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			for z in range(lo.z,hi.z+1):
				var key := Vector3i(x,y,z)
				if not bins.has(key): bins[key] = []
				bins[key].append(box)

# Shortest displacement to clearance. On the floor only steer horizontally.
func push(p: Vector3, radius: float, floor_only := false) -> Vector3:
	if bins.is_empty(): return Vector3.ZERO
	var key := Vector3i((p/BIN).floor())
	var boxes = bins.get(key)
	if boxes == null: return Vector3.ZERO
	if radius <= MEDIUM_REACH and (boxes as Array).size() >= 12:
		var cache := _short_bins if radius <= SHORT_REACH else _medium_bins
		var nearby = cache.get(key)
		if nearby == null:
			var reach := SHORT_REACH if radius <= SHORT_REACH else MEDIUM_REACH
			var bounds := AABB(Vector3(key) * BIN, Vector3.ONE * BIN).grow(reach + 0.00001)
			nearby = []
			for box: AABB in boxes:
				if box.intersects(bounds):
					nearby.append(box)
			cache[key] = nearby
		boxes = nearby
	var best := radius*radius
	var delta := Vector3.ZERO
	for box: AABB in boxes:
		var d := p - p.clamp(box.position,box.end)
		var dist := d.length_squared()
		if dist >= best: continue
		best = dist
		delta = d
		if dist < 0.0000001:
			delta = p - box.get_center()
			for solid in solids:
				if solid.has_point(p):
					delta = p - solid.get_center()
					break
			if delta.is_zero_approx(): delta = Vector3.RIGHT
			break
	if floor_only:
		delta.y = 0
		if best < radius*radius and delta.is_zero_approx(): delta = Vector3.RIGHT
	return delta.normalized() * (radius-sqrt(best))

func ground_push(pos: Vector3, radius: float) -> Vector2:
	var d := push(pos + Vector3.UP*0.05, radius, true)
	return Vector2(d.x,d.z)/radius

func point_clear(p: Vector3, radius: float) -> bool:
	return push(p, radius).is_zero_approx()

func segment_clear(a: Vector3, b: Vector3, radius: float, step_len := 0.05) -> bool:
	if bins.is_empty(): return true
	var dist := a.distance_to(b)
	var steps := maxi(1, ceili(dist / maxf(step_len, 0.01)))
	for i in range(steps + 1):
		if not push(a.lerp(b, float(i) / float(steps)), radius).is_zero_approx():
			return false
	return true

func slide(dt: float, pos: Vector3, motion: Vector3, radius: float, floor_only := false) -> Vector3:
	if bins.is_empty(): return pos + motion
	var hit := push(pos + motion, radius, floor_only)
	if hit.is_zero_approx(): return pos + motion
	var motion_len := motion.length()
	var max_step := motion_len + dt * 0.14
	# 1. Multi-pass depenetration handles voxel staircase corners where two AABBs meet.
	var cand := pos + motion
	for _iter in 4:
		var corr := push(cand, radius, floor_only)
		if corr.is_zero_approx():
			break
		cand += corr
		var d := cand - pos
		if d.length() > max_step:
			cand = pos + d.normalized() * max_step
	if push(cand, radius - 0.0005, floor_only).is_zero_approx():
		return cand
	# 2. Explicit tangential slide along the primary obstacle normal.
	var n := hit.normalized()
	var tan_m := motion - n * minf(0.0, motion.dot(n))
	var horiz_l := Vector3(-n.z, 0.0, n.x)
	if horiz_l.length_squared() < 1e-6:
		horiz_l = Vector3.RIGHT
	else:
		horiz_l = horiz_l.normalized()
	var horiz_r := -horiz_l
	var first_h := horiz_l if horiz_l.dot(motion) >= horiz_r.dot(motion) else horiz_r
	var second_h := horiz_r if first_h == horiz_l else horiz_l
	var candidates: Array[Vector3] = [tan_m + n * 0.004, first_h * motion_len, second_h * motion_len]
	if not floor_only:
		candidates.append(Vector3.UP * motion_len)
	for cm: Vector3 in candidates:
		if cm.length_squared() < 1e-8:
			continue
		var c := pos + cm
		for _iter in 3:
			var cp := push(c, radius, floor_only)
			if cp.is_zero_approx():
				break
			c += cp
		var cd := c - pos
		if cd.length() > max_step:
			c = pos + cd.normalized() * max_step
		if push(c, radius - 0.0005, floor_only).is_zero_approx() and (c - pos).length() > motion_len * 0.15:
			return c
	# 3. Already enclosed after a scene change. Seek the nearest open lane
	# instead of bouncing back and forth between two opposing faces.
	var old := push(pos, radius - 0.0005, floor_only)
	if old.is_zero_approx(): return pos
	for i in range(1, 15):
		for axis: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD, Vector3.UP, Vector3.DOWN]:
			if floor_only and axis.y != 0: continue
			if push(pos + axis * (i * 0.045), radius, floor_only).is_zero_approx():
				return pos + axis * max_step
	return pos + old.limit_length(max_step)
