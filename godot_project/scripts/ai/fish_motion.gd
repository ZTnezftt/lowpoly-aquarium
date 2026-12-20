extends RefCounted

const Habitat = preload("res://scripts/ai/habitat.gd")

enum State { CRUISE, FORAGE, REST, EVADE }

var env: Habitat
var is_tidal: bool
var water_y: float
var tank_hx: float
var tank_hz: float

# One instance per FishAI. Only bounds are shared across the current step.
func begin_step(habitat: Habitat) -> void:
	env = habitat
	is_tidal = env.tidal
	water_y = env.water_y
	tank_hx = env.half_x
	tank_hz = env.half_z

func advance(world: Node3D, f: Dictionary, positions: PackedVector3Array,
		steer: Vector3, spd: float, turn_resp: float, local_sand_y: float, dt: float) -> void:
	var drop_x := Habitat.DROP_X
	var shelf_y := Habitat.SHELF_Y
	var pos: Vector3 = f.pos
	var vel: Vector3 = f.vel
	var profile: Dictionary = f.profile
	var max_bank: float = profile.get("max_bank",0.22)
	var territorial: bool = "reef_tether" in f.traits
	# --- 5. 通用分离力（避免鱼群相互穿模） ---
	var sep_r: float = float(profile.get("sep_radius", 0.26))
	var sep_w: float = float(profile.get("sep_weight", 3.0))
	# The distance guard also rejects the fish itself.
	for other: Vector3 in positions:
		var d := pos.distance_to(other)
		if d < sep_r and d > 0.001:
			steer += (pos - other).normalized() * (sep_r - d) * sep_w

	# --- 6. 水流耦合（含逆流冲浪特化） ---
	var current: Vector3 = env.current(pos)
	if "current_surf" in f.traits and current.length() > 0.06:
		steer -= current.normalized() * current.length() * 1.10
	else:
		steer += current * 0.80

	# --- 7. 玻璃壁、底砂、水面与异形缸几何安全约束 ---
	var margin := 0.22
	if not is_tidal:
		# Look ahead before reaching the glass, including sideways drift.
		var ahead := pos + (vel + current*0.30) * 0.56
		var inner := Vector3(tank_hx-0.18,water_y-0.13,tank_hz-0.18)
		var safe := ahead.clamp(Vector3(-inner.x,local_sand_y+0.12,-inner.z),inner)
		steer += (safe-ahead)*13.0
	if pos.x < -tank_hx + margin: steer.x += (-tank_hx + margin - pos.x) * 8.0
	if pos.x >  tank_hx - margin: steer.x -= (pos.x - (tank_hx - margin)) * 8.0
	if pos.z < -tank_hz + margin: steer.z += (-tank_hz + margin - pos.z) * 8.0
	if pos.z >  tank_hz - margin: steer.z -= (pos.z - (tank_hz - margin)) * 8.0

	if is_tidal:
		var tc: Dictionary = world.tidal_tank.constrain_fish_geometry(pos, vel, steer)
		pos = tc.pos
		vel = tc.vel
		steer = tc.steer
	else:
		var min_y := maxf(0.24, local_sand_y + 0.12)
		if pos.y < min_y: steer.y += (min_y - pos.y) * 9.0
		if pos.y > water_y - 0.14: steer.y -= (pos.y - (water_y - 0.14)) * 9.0

	# --- 8. 障碍物平滑避让（石头 / 沉木 / 过滤进水管） ---
	var radius := clampf(f.node.scale.x * 0.42,0.045,0.11)
	var ahead_pos := pos + (vel+current*0.30).limit_length(0.38)*0.32
	var avoidance: Vector3 = world.hardscape.push(ahead_pos,radius+0.075)
	if not avoidance.is_zero_approx():
		steer += avoidance * 18.0
		if avoidance.normalized().dot(vel.normalized()) < -0.82:
			steer += Vector3(-vel.z,0,vel.x).normalized()*0.95

	# --- 9. 惯性速度积分、硬边界兜底与姿态渲染 ---
	# Steering is a velocity target. Apply dt only to the response,
	# otherwise steering authority collapses at high frame rates.
	var desired_vel := vel * 0.55 + steer * 0.30
	if desired_vel.length() > 0.001:
		desired_vel = desired_vel.normalized() * spd
	var prev_dir := vel.normalized() if vel.length() > 0.001 else Vector3.FORWARD
	if territorial and f.ai_state != State.EVADE:
		if f.ai_state == State.REST and steer.length() > 0.65:
			spd = minf(0.14, steer.length()*0.12)
		vel = _reef_velocity(vel,steer,spd,dt)
		if f.ai_state == State.CRUISE:
			f.reef_turn += prev_dir.angle_to(vel.normalized())
	else:
		vel = vel.lerp(desired_vel, 1.0 - exp(-dt * turn_resp))
	var motion := (vel + current * 0.30)*dt
	# Brake before reaching the submerged step so its hard stop never
	# has to reflect an incoming fish straight back in the next frame.
	if is_tidal and pos.x <= drop_x-0.08 and pos.y < shelf_y+0.14 and motion.x > 0.0:
		var gap := drop_x-0.08-pos.x
		motion.x = minf(motion.x,gap*(1.0-exp(-8.0*dt)))
		vel.x = minf(vel.x,motion.x/maxf(dt,0.00001))
	pos = world.hardscape.slide(dt,pos,motion,radius)

	pos.x = clampf(pos.x, -tank_hx + 0.10, tank_hx - 0.10)
	pos.z = clampf(pos.z, -tank_hz + 0.10, tank_hz - 0.10)
	var hard_min_y: float = (maxf(shelf_y + 0.11, env.sand_y(pos.x, pos.z) + 0.07) if (is_tidal and pos.x > drop_x - 0.05) else 0.20)
	var hard_max_y := maxf(hard_min_y + 0.02, water_y - 0.08)
	if is_tidal and pos.x <= drop_x:
		# The floor drops at the lip. Let a retreating fish descend
		# continuously instead of snapping down to the new ceiling.
		hard_max_y = maxf(hard_max_y,f.pos.y-0.62*dt)
	pos.y = clampf(pos.y, hard_min_y, hard_max_y)
	f["pos"] = pos
	f["vel"] = vel

	var node := f["node"] as Node3D
	node.position = pos
	_pose_fish(f,node,vel,dt,max_bank,turn_resp,territorial)


# Keep a horizontal heading through stops and vertical climbs. The direction
# of a nearly vertical velocity is too noisy to define a stable body frame.
static func _pose_fish(f: Dictionary, node: Node3D, velocity: Vector3, dt: float,
		max_bank: float, response: float, territorial: bool) -> void:
	var horizontal := Vector2(velocity.x,velocity.z).length()
	var heading := atan2(-velocity.x,-velocity.z)
	var yaw: float = f.get("body_yaw",heading)
	var pitch: float = f.get("body_pitch",0.0)
	var rate: float = f.get("yaw_rate",0.0)
	var active := smoothstep(0.004,0.045,horizontal)
	var error := angle_difference(yaw,heading)
	# Commit to a side when the new goal lies directly behind the fish.
	if absf(error)>2.75 and absf(rate)>0.35: error = signf(rate)*absf(error)
	var limit := 2.15 if territorial else clampf(response*1.12,2.6,5.1)
	var desired := clampf(error*10.0,-limit,limit)*active
	rate = lerpf(rate,desired,1.0-exp(-19.0*dt))
	yaw = wrapf(yaw+rate*dt,-PI,PI)
	var incline := clampf(atan2(velocity.y,maxf(horizontal,0.035)),-0.62,0.62)
	var rise := (incline-pitch)*(1.0-exp(-9.0*dt))
	var pitch_rate := 1.10 if territorial else 2.0
	pitch += clampf(rise,-pitch_rate*dt,pitch_rate*dt)
	var bank := clampf(-rate*0.065,-max_bank,max_bank)
	f.roll = lerpf(f.roll,bank,1.0-exp(-6.0*dt))
	f.body_yaw = yaw
	f.body_pitch = pitch
	f.yaw_rate = rate
	node.rotation = Vector3(pitch,yaw,f.roll)


static func _reef_velocity(vel: Vector3, steer: Vector3, speed: float, dt: float) -> Vector3:
	# Retain the heading at a stop. Turning through a reversal by blending
	# opposite velocities makes the model flip as speed passes through zero.
	var direction := vel.normalized()
	if direction.is_zero_approx(): direction = Vector3.FORWARD
	var yaw := atan2(direction.x,direction.z)
	var pitch := asin(clampf(direction.y,-1,1))
	if speed > 0 and steer.length_squared() > 0.001:
		var desired := atan2(steer.x,steer.z)
		var error := angle_difference(yaw,desired)
		yaw = rotate_toward(yaw,desired,dt * 2.15)
		var rise := clampf(steer.normalized().y,-0.46,0.46)
		pitch = move_toward(pitch,asin(rise),dt * 1.0)
		speed *= lerpf(1.0,0.36,smoothstep(0.6,2.3,absf(error)))
	else:
		pitch = move_toward(pitch,0.0,dt * 0.50)
	var magnitude := lerpf(vel.length(),maxf(speed,0.003),1.0-exp(-4.8*dt))
	return Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))*magnitude
