extends RefCounted

const SKIN = preload("res://shaders/garden_eel.gdshader")
const Hunger = preload("res://scripts/ai/hunger.gd")
const HEIGHT := 0.338
const DIET := ["floating_flake", "general_pellet", "protein_pellet"]

static func site(world, group: Array, rng: RandomNumberGenerator, preferred: Variant) -> Variant:
	var h = world.habitat
	var right: float = h.DROP_X if h.tidal else h.half_x
	for attempt in 64:
		var p := Vector3.ZERO
		if preferred is Vector3:
			if attempt > 0: break
			p = preferred
		else:
			p.x = rng.randf_range(-h.half_x+0.16,right-0.16)
			p.z = rng.randf_range(-h.half_z+0.15,h.half_z-0.15)
		p.y = h.sand_y(p.x,p.z)
		if not valid(world,p) or h.water_y-p.y < 0.23: continue
		var free := true
		for other in group:
			if other.species == "garden_eel" and p.distance_to(other.pos) < 0.24:
				free = false
				break
		if free: return p
	return null

static func valid(world, p: Vector3) -> bool:
	var h = world.habitat
	var right: float = h.DROP_X if h.tidal else h.half_x
	return p.x > -h.half_x+0.13 and p.x < right-0.13 and absf(p.z) < h.half_z-0.13 \
		and h.sand_normal(p.x,p.z).y > 0.88 and world.hardscape.segment_clear(p,p+Vector3.UP*HEIGHT,0.12)

static func build(root: Node3D, preview: bool) -> void:
	var body := MeshInstance3D.new()
	body.name = "Body"
	var mat := ShaderMaterial.new()
	mat.shader = SKIN
	body.material_override = mat
	body.extra_cull_margin = 0.13
	root.add_child(body)
	var rim := MeshInstance3D.new()
	rim.name = "Rim"
	root.add_child(rim)
	if preview:
		mat.set_shader_parameter("cutoff",0.0)
		var sand := StandardMaterial3D.new()
		sand.vertex_color_use_as_albedo = true
		rim.material_override = sand
		rim.mesh = entrance(null,Vector3.ZERO)

# Sample each ring on the same bed as the anchor. Bury the outer edge.
static func entrance(h, p: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N := 22
	var rings := 5 if h else 7
	for j in rings:
		for i in N:
			var a := TAU*i/N
			var r: float = [0.0,0.018,0.024,0.034,0.055,0.05,0.0][j] * (1.0+0.085*sin(5*a)+0.06*cos(3*a))
			var v := Vector3(cos(a)*r,0,sin(a)*r)
			if h: v.y = h.sand_y(p.x+v.x,p.z+v.z)-p.y
			var sand := Color(0.76,0.66,0.49).lerp(Color(0.90,0.84,0.68),clampf((p.y+v.y-0.06)*2.8,0,1))
			v.y += [0.002,0.003,0.009,0.005,-0.004,-0.014,-0.014][j]
			if j in [2,3]: v.y += 0.0015*sin(7*a)
			st.set_color(sand.darkened([0.92,0.86,0.36,0.0,0.0,0.22,0.32][j]))
			st.add_vertex(v)
	for j in range(rings-1):
		for i in N:
			var k := j*N+i
			var next := j*N+(i+1)%N
			for index in [k,k+N,next+N,k,next+N,next]:
				st.add_index(index)
	st.generate_normals()
	return st.commit()

static func pose(root: Node3D, t: float, drop: float, flow: Vector3, food_lean: Vector2 = Vector2.ZERO, yaw: float = 0.0) -> void:
	var body := root.get_node("Body") as MeshInstance3D
	body.visible = drop < HEIGHT
	body.position.y = -drop
	body.rotation.y = yaw
	var mat := body.material_override as ShaderMaterial
	mat.set_shader_parameter("drop",drop)
	var sway := Vector2(0.018+0.032*sin(t),0.016*cos(t*0.79))
	# Rotate world flow into the eel's local XZ space so lean stays gentle and never shears the head.
	var cf := cos(-yaw)
	var sf := sin(-yaw)
	var f_world := Vector2(flow.x, flow.z).limit_length(0.15) * 0.14
	var f_local := Vector2(f_world.x * cf - f_world.y * sf, f_world.x * sf + f_world.y * cf)
	mat.set_shader_parameter("lean", (sway + f_local + food_lean).limit_length(0.055))

static func step(world, c: Dictionary, dt: float, group: Array, rng: RandomNumberGenerator) -> void:
	var h = world.habitat
	var p: Vector3 = c.pos
	var root: Node3D = c.root
	var y: float = h.sand_y(p.x,p.z)
	if c.get("revision",-1) != h.hardscape_revision or not is_equal_approx(p.y,y):
		p.y = y
		c.usable = valid(world,p)
		if not c.usable:
			var replacement = site(world,group,rng,null)
			if replacement != null:
				p = replacement
				y = p.y
				c.usable = true
				c.drop = HEIGHT
		c.pos = p
		root.position = p
		c.revision = h.hardscape_revision
		var rim := root.get_node("Rim") as MeshInstance3D
		rim.mesh = entrance(h,p)
		rim.material_override = world.tidal_tank.deep_sand_mat if h.tidal else world.designer.live_sand_mi.material_override
	var dig = world.designer.burrow
	root.visible = c.usable and (h.tidal or dig.pit <= 0 or Vector2(p.x,p.z).distance_to(dig.target) > 0.4)
	if not root.visible: return
	Hunger.tick(c, dt)
	c.phase += dt*0.94
	c.state_t -= dt
	c.alert = maxf(0,c.alert-dt)
	c["peck_t"] = maxf(0.0, float(c.get("peck_t", 0.0)) - dt)
	c["eat_cd"] = maxf(0.0, float(c.get("eat_cd", 0.0)) - dt)
	if c.state_t <= 0:
		c.state_t = 0.15
		for f in world.fishes:
			if f.node.visible and p.distance_squared_to(f.node.position) < 0.095:
				c.alert = 1.6
				break
	var target := 0.026+0.023*sin(c.phase*0.46)
	var base_yaw: float = float(c.get("base_yaw", 0.0))
	var cur_yaw: float = float(c.get("eel_yaw", base_yaw))
	var target_yaw: float = base_yaw
	var food_lean := Vector2.ZERO
	if c.alert <= 0.0 and float(c["eat_cd"]) <= 0.0 and Hunger.wants_food(c, 0.9):
		# Real world muzzle tip (local +X muzzle rotated by cur_yaw)
		var muzzle_h := maxf(0.06, HEIGHT - 0.03 - c.drop)
		var muzzle_dir := Vector3(cos(cur_yaw), 0.0, -sin(cur_yaw))
		var muzzle_pos := p + Vector3(0.0, muzzle_h, 0.0) + muzzle_dir * 0.055
		var best_p: Dictionary = {}
		var best_d := 0.36
		for pel: Dictionary in world.pellets:
			if bool(pel.get("shrinking", false)): continue
			var ftype: String = String(pel.get("food_type", "general_pellet"))
			if ftype not in DIET: continue
			var d := muzzle_pos.distance_to(pel["pos"] as Vector3)
			if d < best_d and world.hardscape.segment_clear(muzzle_pos, pel.pos, 0.018, 0.03):
				best_d = d
				best_p = pel
		if not best_p.is_empty():
			var pp: Vector3 = best_p["pos"]
			var rel_xz := Vector2(pp.x - p.x, pp.z - p.z)
			if rel_xz.length_squared() > 0.0004:
				# Muzzle points along local +X, so yaw = atan2(-dz, dx)
				target_yaw = atan2(-rel_xz.y, rel_xz.x)
			# Extend smoothly toward the pellet height (clamped to natural burrow range)
			target = clampf(HEIGHT - 0.03 - (pp.y - p.y), 0.0, 0.14)
			# Gentle local-forward reach (<= 0.028 so the neck never shears/deforms!)
			var facing_err := absf(angle_difference(cur_yaw, target_yaw))
			if facing_err < 0.55:
				food_lean = Vector2(clampf(best_d * 0.18, 0.0, 0.028), 0.0)
			if best_d <= 0.10 and facing_err < 0.65:
				best_p["shrinking"] = true
				best_p["shrink_t"] = 0.18
				best_p["shrink_dur"] = 0.18
				best_p["mouth_pos"] = muzzle_pos
				Hunger.on_eat(c, 0.90)
				c["peck_t"] = 0.32
				c["eat_cd"] = 2.6
	if float(c["peck_t"]) > 0.0:
		target += 0.028 * sin(clampf(float(c["peck_t"]) / 0.32, 0.0, 1.0) * PI)
	if c.alert > 0: target = HEIGHT
	var limit := clampf(HEIGHT+0.035-(h.water_y-y),0,HEIGHT)
	c.drop = maxf(limit,move_toward(c.drop,target,dt*(0.68 if target > c.drop else 0.095)))
	cur_yaw = lerp_angle(cur_yaw, target_yaw, clampf(dt * 5.5, 0.0, 1.0))
	c["eel_yaw"] = cur_yaw
	var cur_lean: Vector2 = c.get("food_lean", Vector2.ZERO)
	cur_lean = cur_lean.lerp(food_lean, clampf(dt * 7.0, 0.0, 1.0))
	c["food_lean"] = cur_lean
	pose(root,c.phase,c.drop,h.current(p+Vector3.UP*0.19),cur_lean,cur_yaw)
