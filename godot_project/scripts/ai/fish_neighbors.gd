extends RefCounted

# Both grids describe the same pre-move snapshot. Separation crosses species;
# school cells only contribute to their own species' cohesion and alignment.
const SEP_CELL := 0.16
const SCHOOL_CELL := 0.42
const SEP_SAMPLES := 48
const DIRECT_LIMIT := 24

class SchoolCell:
	var count := 0
	var position_sum := Vector3.ZERO
	var velocity_sum := Vector3.ZERO
	var weighted_pos := Vector3.ZERO
	var weighted_vel := Vector3.ZERO
	var mass := 0.0

var _spacing: Dictionary[Vector3i, Array] = {}
var _members: Dictionary[int, Array] = {}
var _schools: Dictionary[Vector4i, SchoolCell] = {}
var _positions := PackedVector3Array()
var _velocities := PackedVector3Array()

func begin(count: int) -> void:
	_spacing.clear()
	_members.clear()
	_schools.clear()
	_positions.resize(count)
	_velocities.resize(count)

func add(i: int, pos: Vector3, vel: Vector3, school: int) -> void:
	_positions[i] = pos
	var cell := Vector3i((pos / SEP_CELL).floor())
	var bucket = _spacing.get(cell)
	if bucket == null:
		_spacing[cell] = [i]
	else:
		(bucket as Array).append(i)
	if school == 0: return
	_velocities[i] = vel
	if not _members.has(school):
		_members[school] = []
	_members[school].append(i)


# Build only for species too numerous to check individually, and only if
# at least one of their members is actually cruising on this step.
func _index_school(school: int) -> void:
	for j: int in _members[school]:
		var pos := _positions[j]
		var c := Vector3i((pos / SCHOOL_CELL).floor())
		var key := Vector4i(c.x, c.y, c.z, school)
		var group: SchoolCell = _schools.get(key)
		if group == null:
			group = SchoolCell.new()
			_schools[key] = group
		group.count += 1
		group.position_sum += pos
		group.velocity_sum += _velocities[j]


func separation(i: int, radius: float, weight: float, phase: int) -> Vector3:
	var pos := _positions[i]
	var lo := Vector3i(((pos - Vector3.ONE * radius) / SEP_CELL).floor())
	var hi := Vector3i(((pos + Vector3.ONE * radius) / SEP_CELL).floor())
	var r2 := radius * radius
	var total := Vector3.ZERO
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var bucket = _spacing.get(Vector3i(x, y, z))
				if bucket == null: continue
				var ids: Array = bucket
				# Only for extreme overlap. Thin each cell evenly and rotate the
				# sample instead of stopping on the first crowded side of a fish.
				if ids.size() > SEP_SAMPLES:
					var stride := 1 + (ids.size() - 1) / SEP_SAMPLES
					ids = ids.slice((i + phase) % stride, ids.size(), stride)
				for j: int in ids:
					if j == i: continue
					var diff := pos - _positions[j]
					var d2 := diff.length_squared()
					if d2 >= r2: continue
					if d2 > 0.000001:
						total += diff * (radius / sqrt(d2) - 1.0)
					else:
						var angle := float((i * 137 + j * 53) % 360) * PI / 180.0
						total += Vector3(cos(angle), 0.15, sin(angle)) * radius
	return (total * weight).limit_length(3.8)


# Schoolmates share the local average, but each fish removes its own contribution.
# Cell centers near the edge of the sight radius contribute less.
func _sample_cells(group: SchoolCell, school: int, radius: float) -> void:
	var origin := group.position_sum / float(group.count)
	var lo := Vector3i(((origin - Vector3.ONE * radius) / SCHOOL_CELL).floor())
	var hi := Vector3i(((origin + Vector3.ONE * radius) / SCHOOL_CELL).floor())
	var r2 := radius * radius
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var other: SchoolCell = _schools.get(Vector4i(x, y, z, school))
				if other == null: continue
				var n := float(other.count)
				var dist_sq := origin.distance_squared_to(other.position_sum / n)
				if dist_sq >= r2: continue
				# Give close companions equal influence across cell boundaries.
				# Taper only in the outer half of the sight radius.
				var w := 1.0 - smoothstep(0.25 * r2, r2, dist_sq)
				group.weighted_pos += other.position_sum * w
				group.weighted_vel += other.velocity_sum * w
				group.mass += n * w


func flock(i: int, school: int, radius: float, cohesion: float, alignment: float) -> Vector3:
	var pos := _positions[i]
	var members := _members[school]
	var points := Vector3.ZERO
	var velocity := Vector3.ZERO
	var mass := 0.0
	if members.size() <= DIRECT_LIMIT:
		# Sparse schools need an exact range check even in a busy mixed tank.
		var r2 := radius * radius
		for j: int in members:
			if j == i or pos.distance_squared_to(_positions[j]) >= r2: continue
			points += _positions[j]
			velocity += _velocities[j]
			mass += 1.0
	else:
		var c := Vector3i((pos / SCHOOL_CELL).floor())
		var key := Vector4i(c.x, c.y, c.z, school)
		var group: SchoolCell = _schools.get(key)
		if group == null:
			_index_school(school)
			group = _schools[key]
		if group.mass == 0.0:
			_sample_cells(group, school, radius)
		points = group.weighted_pos - pos
		velocity = group.weighted_vel - _velocities[i]
		mass = group.mass - 1.0
	if mass < 0.00001: return Vector3.ZERO
	var result := (points / mass - pos).limit_length(0.55) * cohesion
	if velocity.length_squared() > 0.000001 * mass * mass:
		result += velocity.normalized() * alignment
	return result
