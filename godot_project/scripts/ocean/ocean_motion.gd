extends RefCounted

const Terrain = preload("res://scripts/ocean/ocean_terrain.gd")
const Species = preload("res://scripts/ai/species.gd")
const Neighbors = preload("res://scripts/ai/fish_neighbors.gd")

# The ocean is in metres. Scale the snapshot to the aquarium neighbour grid.
const GRID_SCALE := 0.25
const ZONE_TOP := [-1.2,-1.8,-2.6,-6.8]
var _neighbors := Neighbors.new()
var _terrain: Terrain
var _zones: Array
var _rng: RandomNumberGenerator
var _schools := {}
var _frame := 0


func setup(creatures: Array[Dictionary], zones: Array, terrain: Terrain, rng: RandomNumberGenerator) -> void:
	_zones = zones
	_terrain = terrain
	_rng = rng
	_schools.clear()
	for c in creatures:
		var profile := Species.get_profile(c.id)
		var traits: Array = profile.get("traits",[])
		c.near_bed = "bottom_forage" in traits or c.id in ["seahorse","leafy_seadragon","pipefish"]
		c.hover = "hover_inspect" in traits and profile.get("hover_cadence",false)
		c.school = 0
		c.spacing = clampf(c.ocean_len * 0.76,0.34,1.65)
		if c.giant:
			# Reserve room for the entire turn. A narrower footprint that changes
			# every frame can jerk a wing upwards on the lip of a steep shelf.
			var box: AABB = c.swim_bounds
			var extent := box.position.abs().max(box.end.abs())*float(c.ocean_len)
			var tilt := sin(0.30)
			c.turn_radius = Vector2(extent.x,extent.z+extent.y*tilt).length()
			c.bottom_clear = maxf(c.bottom_clear,-box.position.y*c.ocean_len+extent.z*tilt+0.12)
			c.top_clear = maxf(c.top_clear,box.end.y*c.ocean_len+extent.z*tilt+0.12)
		if c.near_bed:
			c.pos.y = _height(c,c.pos)
		if "schooling" in traits:
			# A school owns a waypoint, never a leader node that can be captured.
			if not _schools.has(c.id):
				_schools[c.id] = {"index":_schools.size()+1, "origin":c.pos, "count":0,
					"target":_waypoint(c), "time":5.0}
			var group: Dictionary = _schools[c.id]
			c.school = group.index
			var a: float = group.count * 2.40
			var offset := Vector3(cos(a),0.31*sin(a*2.0),sin(a))*float(c.spacing)
			c.pos = group.origin + offset
			group.count += 1
			c.target = group.target
		else:
			c.target = _waypoint(c)
		var zone: Vector2 = _zones[c.biome]
		c.pos.z = clampf(c.pos.z,zone.x,zone.y)
		_constrain(c)
		if not _terrain_push(c.pos,c.spacing*0.5).is_zero_approx():
			# Find a clear launch point near the original school or habitat.
			var origin: Vector3 = c.pos
			for i in range(1,33):
				var angle := 2.40*i
				c.pos = origin+Vector3(cos(angle),0,sin(angle))*0.15*i
				_constrain(c)
				if _terrain_push(c.pos,c.spacing*0.5).is_zero_approx():
					break
		c.vel = (c.target-c.pos).normalized()*c.speed
		c.yaw = atan2(-c.vel.x,-c.vel.z)
		c.node.rotation = Vector3(0,c.yaw,0)


func _height(c: Dictionary, point: Vector3) -> float:
	var bed := Terrain.bed_y(point.x,point.z)
	var low := bed + float(c.get("bottom_clear",0.65)) + 0.18
	var high := maxf(low,ZONE_TOP[c.biome])
	if c.near_bed:
		high = minf(high,bed+1.75)
	return _rng.randf_range(low,maxf(low,high))


func _waypoint(c: Dictionary) -> Vector3:
	var zone: Vector2 = _zones[c.biome]
	var goal := Vector3.ZERO
	for attempt in 5:
		goal.x = _rng.randf_range(-11.5,11.5)
		goal.z = _rng.randf_range(zone.x,zone.y)
		goal.y = _height(c,goal)
		if c.pos.distance_squared_to(goal) > 1.0 and _terrain_push(goal,c.spacing*0.5).is_zero_approx():
			break
	return goal


func _terrain_push(point: Vector3, radius: float) -> Vector3:
	var push := Vector3.ZERO
	for box in _terrain.swim_obstacles:
		if point.y >= box.end.y+radius: continue
		var delta := point - point.clamp(box.position,box.end)
		var d := delta.length()
		if d < radius:
			push += delta*(1.0/d-1.0/radius) if d>0.0001 else Vector3.UP
	return push.limit_length(1.0)


func step(creatures: Array[Dictionary], dt: float) -> void:
	_frame += 1
	_neighbors.begin(creatures.size())
	for group: Dictionary in _schools.values():
		group.time -= dt
	for i in creatures.size():
		var c := creatures[i]
		_neighbors.add(i,c.pos*GRID_SCALE,c.vel,c.school)
		# Resolve arrivals before moving anyone so every member sees the same goal.
		if c.school:
			var group: Dictionary = _schools[c.id]
			if group.time <= 0.0 or c.pos.distance_squared_to(group.target) < 0.55:
				group.target = _waypoint(c)
				group.time = _rng.randf_range(5.0,9.0)
	for i in creatures.size():
		var c := creatures[i]
		var pos: Vector3 = c.pos
		var speed: float = c.speed
		c.phase += dt
		var steering := Vector3.ZERO
		if c.school:
			c.target = _schools[c.id].target
			speed *= 0.94+0.12*sin(c.phase*1.63)
			steering += _neighbors.flock(i,c.school,maxf(0.65,c.spacing*0.76),1.2,0.72)
		else:
			c.state_t -= dt
			if c.state_t <= 0.0 or pos.distance_squared_to(c.target) < 0.065:
				c.state_t = _rng.randf_range(3.2,6.4)
				c.target = _waypoint(c)
			if c.hover:
				speed *= 0.37+0.63*smoothstep(0.0,0.72,absf(sin(c.phase*0.91)))

		var to_goal: Vector3 = c.target-pos
		if c.near_bed:
			# Use the local bed, not the elevation of a distant waypoint across a ridge.
			var clearance := pos.y-Terrain.bed_y(pos.x,pos.z)
			to_goal.y = 0.0
			steering.y += clampf((1.16+0.30*sin(c.phase*0.72)-clearance)*2.0,-1.8,1.8)
		steering += to_goal.normalized()
		steering += _neighbors.separation(i,c.spacing*GRID_SCALE,14.0,_frame)
		var radius: float = c.spacing*0.45
		var ahead: Vector3 = pos+c.vel*0.7
		if c.giant:
			steering.y += 2.0*smoothstep(-0.45,0.15,_floor_height(c,ahead)-ahead.y)
		var avoid := _terrain_push(ahead,radius+0.36)
		if not avoid.is_zero_approx():
			steering += 2.8*avoid+Vector3.UP*avoid.length()
		var desired := steering.normalized()*speed
		var velocity: Vector3 = c.vel.lerp(desired,1.0-exp(-dt*2.65))
		var next := pos+velocity*dt
		var push := _terrain_push(next,radius)
		if not push.is_zero_approx():
			var normal := push.normalized()
			velocity -= normal*minf(velocity.dot(normal),0.0)
			velocity += push*speed*0.5
		velocity = velocity.limit_length(speed*1.15)
		c.vel = velocity
		c.pos = pos+velocity*dt
		if Vector2(velocity.x,velocity.z).length_squared() > 0.0008:
			c.yaw = lerp_angle(c.yaw,atan2(-velocity.x,-velocity.z),1.0-exp(-dt*4.5))
		var pitch := clampf(velocity.y*0.35,-0.30,0.30)
		c.node.rotation = Vector3(pitch,c.yaw,0)
		_constrain(c)


func _floor_height(c: Dictionary, pos: Vector3) -> float:
	var bed := Terrain.bed_y(pos.x,pos.z)
	if c.giant:
		var r: float = c.turn_radius
		for x in [-r,0.0,r]:
			for z in [-r,0.0,r]:
				bed = maxf(bed,Terrain.bed_y(pos.x+x,pos.z+z))
	return bed+float(c.get("bottom_clear",0.65))


func _constrain(c: Dictionary) -> void:
	var zone: Vector2 = _zones[c.biome]
	var pos: Vector3 = c.pos
	var limit := 14.5-float(c.get("turn_radius",0.0))
	pos.x = clampf(pos.x,-limit,limit)
	pos.z = clampf(pos.z,zone.x,zone.y)
	pos.y = clampf(pos.y,_floor_height(c,pos),-float(c.get("top_clear",0.95)))
	c.pos = pos
	c.node.position = pos
