extends RefCounted

# Sample only when geometry changes. Rocks are solid vertical columns, while
# branches keep separate height bands so swimmers can pass underneath.
const CELL := 0.06
const BIN := 0.16
const REACH := 0.20
var bins := {}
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
	var boxes = bins.get(Vector3i((p/BIN).floor()))
	if boxes == null: return Vector3.ZERO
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
	var correction := push(pos+motion,radius,floor_only)
	if correction.is_zero_approx(): return pos + motion
	# Limit recovery when a user moves scenery onto an animal.
	var candidate := pos + motion + correction.limit_length(motion.length()+dt*0.10)
	# A second wall may occupy the first wall's projected escape point.
	if not push(candidate,radius-0.0001,floor_only).is_zero_approx():
		var old := push(pos,radius-0.0001,floor_only)
		if old.is_zero_approx(): return pos
		# Already enclosed after a scene change. Seek the nearest open lane
		# instead of bouncing back and forth between two opposing faces.
		var step := motion.length()+dt*0.10
		for i in range(1,15):
			for axis: Vector3 in [Vector3.RIGHT,Vector3.LEFT,Vector3.BACK,Vector3.FORWARD,Vector3.UP,Vector3.DOWN]:
				if floor_only and axis.y != 0: continue
				if push(pos+axis*(i*0.045),radius,floor_only).is_zero_approx():
					return pos + axis * step
		return pos + old.limit_length(step)
	return candidate
