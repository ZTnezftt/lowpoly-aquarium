extends RefCounted

const Hardscape = preload("res://scripts/hardscape.gd")
const Habitat = preload("res://scripts/ai/habitat.gd")

enum State { CRUISE, FORAGE, REST, EVADE }

const T_SCHOOLING := 1 << 0
const T_REEF_TETHER := 1 << 1
const T_CURRENT_SURF := 1 << 6

var hardscape: Hardscape
var env: Habitat
var is_tidal: bool
var water_y: float
var tank_hx: float
var tank_hz: float

# Keep the current tank's collision index and bounds for this step.
func begin_step(habitat: Habitat, obstacles: Hardscape) -> void:
	hardscape = obstacles
	env = habitat
	is_tidal = env.tidal
	water_y = env.water_y
	tank_hx = env.half_x
	tank_hz = env.half_z

func _ray_penalty(origin: Vector3, dir: Vector3, radius: float) -> float:
	var pen := float(hardscape.push(origin + dir * 0.08, radius + 0.03).length()) * 2.5
	pen += float(hardscape.push(origin + dir * 0.17, radius + 0.03).length()) * 1.5
	pen += float(hardscape.push(origin + dir * 0.26, radius + 0.03).length())
	return pen

func advance(world: Node3D, f: Dictionary, idx: int,
		tmask: int, steer: Vector3, spd: float, turn_resp: float, local_sand_y: float, dt: float) -> void:
	var drop_x := Habitat.DROP_X
	var shelf_y := Habitat.SHELF_Y
	var pos: Vector3 = f.pos
	var vel: Vector3 = f.vel
	var max_bank: float = float(f["max_bank"])
	var territorial: bool = (tmask & T_REEF_TETHER) != 0
	var current_surf: bool = (tmask & T_CURRENT_SURF) != 0

	# --- 6. 水流耦合（含动态 S 型逆流冲浪与切流绕游，避免死锁顶流） ---
	var current: Vector3 = env.current(pos)
	var cur_len := current.length()
	var drift := current.limit_length(0.75) * 0.25
	if current_surf and cur_len > 0.06:
		var cur_dir := current / cur_len
		var sw_ph: float = float(f["swim_phase"])
		var surf_wave := sin(sw_ph * 0.38 + float(idx) * 0.73)
		var lat := Vector3(-cur_dir.z, 0.0, cur_dir.x)
		if lat.length_squared() > 0.0001:
			lat = lat.normalized()
		else:
			lat = Vector3.FORWARD
		if surf_wave > -0.25:
			steer -= cur_dir * minf(cur_len, 0.72) * 0.85
			steer += lat * sin(sw_ph * 0.95 + float(idx) * 0.41) * 0.55
			spd *= 1.0 + minf(cur_len, 0.8) * 0.22
		else:
			var side := 1.0 if (idx & 1) == 0 else -1.0
			steer += lat * side * 0.85
	else:
		steer += current * 0.75

	# --- 7. 玻璃壁、底砂、水面与异形缸几何安全约束 ---
	var margin := 0.22
	var above := 0.08
	var below := 0.0
	var wall_x := 0.10
	var wall_z := 0.10
	if f.has("swim_bounds"):
		# Project the local envelope through pitch, bank and tank scale.
		var box: AABB = Transform3D(f.node.basis, Vector3.ZERO) * f.swim_bounds
		above = maxf(above, box.end.y + 0.015)
		below = -box.position.y + 0.015
		wall_x = clampf(maxf(-box.position.x, box.end.x), 0.10, tank_hx * 0.8)
		wall_z = clampf(maxf(-box.position.z, box.end.z), 0.10, tank_hz * 0.8)
		margin = maxf(margin, maxf(wall_x, wall_z) + 0.045)
	if not is_tidal:
		# Look ahead before reaching the glass, including sideways drift.
		# Leave room for the outside of a turning school.
		var schooling := (tmask & T_SCHOOLING) != 0
		var ahead := pos + (vel + drift) * (0.66 if schooling else 0.56)
		var inner := Vector3(tank_hx-maxf(0.18, wall_x),water_y-0.13,tank_hz-maxf(0.18, wall_z))
		var hi_y := water_y - maxf(0.13, above + 0.03)
		var lo_y := minf(hi_y - 0.02, maxf(0.22, local_sand_y + maxf(0.12, below + 0.03)))
		var safe := ahead.clamp(Vector3(-inner.x, lo_y, -inner.z), Vector3(inner.x, hi_y, inner.z))
		steer += (safe-ahead) * (22.0 if schooling else 13.0)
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
		var max_y := water_y - 0.14
		var min_y := minf(max_y - 0.02, maxf(0.22, local_sand_y + 0.12))
		if pos.y < min_y: steer.y += (min_y - pos.y) * 9.0
		if pos.y > max_y: steer.y -= (pos.y - max_y) * 9.0

	# --- 8. 多点障碍物避让 + 持续绕行（石头 / 沉木 / 过滤进水管） ---
	var radius := clampf(f.node.scale.x * 0.42, 0.045, 0.11)
	var vel_dir := vel.normalized() if vel.length_squared() > 0.0001 else Vector3.FORWARD
	var flow_vel := vel + drift
	var ahead_vec := flow_vel.limit_length(0.42) * 0.36
	var avoidance := Vector3.ZERO
	if not hardscape.bins.is_empty():
		var p_near: Vector3 = hardscape.push(pos, radius + 0.045)
		var p_mid: Vector3 = hardscape.push(pos + ahead_vec * 0.5, radius + 0.065)
		var p_far: Vector3 = hardscape.push(pos + ahead_vec, radius + 0.085)
		avoidance = p_near
		if p_mid.length_squared() > avoidance.length_squared():
			avoidance = p_mid
		if p_far.length_squared() > avoidance.length_squared():
			avoidance = p_far
	var detour_t := maxf(0.0, float(f.get("detour_t", 0.0)) - dt)
	if not avoidance.is_zero_approx():
		var avoid_n := avoidance.normalized()
		steer += avoidance * 22.0 + avoid_n * 0.65
		if avoid_n.dot(vel_dir) < 0.20:
			var left_t := Vector3(-avoid_n.z, 0.0, avoid_n.x)
			if left_t.length_squared() < 0.01:
				left_t = Vector3.RIGHT
			else:
				left_t = left_t.normalized()
			var right_t := -left_t
			var cands: Array[Vector3] = [left_t, right_t]
			if (not territorial and pos.y < water_y - 0.24) or (territorial and pos.y <= 0.35):
				cands.append(Vector3(avoid_n.x * 0.35, 0.75, avoid_n.z * 0.35).normalized())
			var best_cand := left_t
			var best_score := -INF
			for cand: Vector3 in cands:
				var sc: float = -_ray_penalty(pos, cand, radius) * 18.0
				if absf(pos.x + cand.x * 0.28) > tank_hx - 0.16 or absf(pos.z + cand.z * 0.28) > tank_hz - 0.16:
					sc -= 3.0
				sc += cand.dot(vel_dir) * 0.6
				if detour_t > 0.0 and f.has("detour_dir"):
					sc += cand.dot(f["detour_dir"]) * 1.1
				if sc > best_score:
					best_score = sc
					best_cand = cand
			f["detour_dir"] = best_cand
			detour_t = maxf(detour_t, 0.70)
	if detour_t > 0.0 and f.has("detour_dir"):
		var ddir: Vector3 = f["detour_dir"]
		steer += ddir * (1.2 if territorial else 2.2)
		if not territorial:
			turn_resp = maxf(turn_resp, 5.5)
	f["detour_t"] = detour_t

	# --- 9. 惯性速度积分、切向滑移、卡滞脱困与姿态渲染 ---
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
	var motion := (vel + drift) * dt
	# Brake before reaching the submerged step so its hard stop never
	# has to reflect an incoming fish straight back in the next frame.
	if is_tidal and pos.x <= drop_x-0.08 and pos.y < shelf_y+0.14 and motion.x > 0.0:
		var gap := drop_x-0.08-pos.x
		motion.x = minf(motion.x,gap*(1.0-exp(-8.0*dt)))
		vel.x = minf(vel.x,motion.x/maxf(dt,0.00001))
	var prev_pos := pos
	pos = hardscape.slide(dt, pos, motion, radius)
	var moved := (pos - prev_pos).length()
	var wanted := motion.length()
	if wanted > 0.0004 and moved < wanted * 0.45:
		var hit: Vector3 = hardscape.push(prev_pos + motion, radius + 0.02)
		if not hit.is_zero_approx() and not territorial:
			var hn := hit.normalized()
			if vel.dot(hn) < 0.0:
				vel -= hn * vel.dot(hn) * 1.25
		var st := float(f.get("stuck_t", 0.0)) + dt
		f["stuck_t"] = st
		if st >= 0.18:
			var esc_cands: Array[Vector3] = [
				Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD,
				Vector3(0.7071, 0.0, 0.7071), Vector3(-0.7071, 0.0, 0.7071),
				Vector3(0.7071, 0.0, -0.7071), Vector3(-0.7071, 0.0, -0.7071),
			]
			if not territorial and pos.y < water_y - 0.24:
				esc_cands.append(Vector3.UP)
			if not territorial and pos.y > local_sand_y + 0.24:
				esc_cands.append(Vector3.DOWN)
			var hit_n := Vector3.ZERO
			if not hit.is_zero_approx():
				hit_n = hit.normalized()
				esc_cands.append(hit_n)
			var best_esc := Vector3.RIGHT
			var best_esc_score := -INF
			for ec: Vector3 in esc_cands:
				var esc_p := pos + ec * 0.26
				var esc_sc: float = -_ray_penalty(pos, ec, radius) * 20.0
				if absf(esc_p.x) > tank_hx - 0.14 or absf(esc_p.z) > tank_hz - 0.14:
					esc_sc -= 3.0
				if hit_n != Vector3.ZERO and ec.dot(hit_n) < -0.2:
					esc_sc -= 4.0
				if esc_sc > best_esc_score:
					best_esc_score = esc_sc
					best_esc = ec
			f["detour_dir"] = best_esc
			f["detour_t"] = 1.15
			if not territorial:
				vel = best_esc * spd
				if f.has("retarget_t"):
					f["retarget_t"] = 0.0
			f["stuck_t"] = 0.0
	else:
		f["stuck_t"] = maxf(0.0, float(f.get("stuck_t", 0.0)) - dt * 2.0)

	pos.x = clampf(pos.x, -tank_hx + wall_x, tank_hx - wall_x)
	pos.z = clampf(pos.z, -tank_hz + wall_z, tank_hz - wall_z)
	var fish_clear: float = maxf(maxf(0.075, radius * 0.95), below)
	var cur_sand_y: float = env.sand_y(pos.x, pos.z)
	# If the player sculpted a tall sand mound near/above the water surface, push fish downhill into deeper water.
	if not is_tidal and cur_sand_y + fish_clear > water_y - above:
		var sn := env.sand_normal(pos.x, pos.z)
		var dh := Vector2(sn.x, sn.z)
		if dh.length_squared() < 0.001:
			dh = Vector2(-pos.x, -pos.z)
		dh = dh.normalized()
		pos.x = clampf(pos.x + dh.x * maxf(spd, 0.25) * dt * 1.4, -tank_hx + wall_x, tank_hx - wall_x)
		pos.z = clampf(pos.z + dh.y * maxf(spd, 0.25) * dt * 1.4, -tank_hz + wall_z, tank_hz - wall_z)
		vel.x = lerpf(vel.x, dh.x * spd, clampf(dt * 6.0, 0.0, 1.0))
		vel.z = lerpf(vel.z, dh.y * spd, clampf(dt * 6.0, 0.0, 1.0))
		cur_sand_y = env.sand_y(pos.x, pos.z)
	var hard_min_y: float = (maxf(shelf_y + 0.11, cur_sand_y + fish_clear) if (is_tidal and pos.x > drop_x - 0.05) else maxf(0.18, cur_sand_y + fish_clear))
	var hard_max_y := maxf(hard_min_y + 0.02, water_y - above)
	if is_tidal and pos.x <= drop_x:
		# The floor drops at the lip. Let a retreating fish descend
		# continuously instead of snapping down to the new ceiling.
		hard_max_y = maxf(hard_max_y,f.pos.y-0.62*dt)
	elif is_tidal and f.ai_state == State.EVADE and pos.y > hard_max_y:
		# A falling waterline can cut through a rock. Do not undo the
		# collision slide every step while the fish clears its top.
		var lowered := Vector3(pos.x, hard_max_y, pos.z)
		if not hardscape.push(lowered, radius).is_zero_approx():
			hard_max_y = pos.y
	if pos.y < hard_min_y:
		pos.y = hard_min_y
		if vel.y < 0.0:
			vel.y = 0.0
	else:
		pos.y = minf(pos.y, hard_max_y)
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
	var eat_t: float = float(f.get("eat_anim_t", 0.0))
	if eat_t > 0.0:
		var prog: float = clampf(1.0 - eat_t / 0.48, 0.0, 1.0)
		var env: float = sin(prog * PI)
		var chomp_pitch: float = sin(prog * PI * 2.0) * 0.14 * env
		var wiggle_yaw: float = sin(prog * PI * 3.0) * 0.06 * env
		node.rotation = Vector3(pitch + chomp_pitch, yaw + wiggle_yaw, f.roll)
	else:
		node.rotation = Vector3(pitch, yaw, f.roll)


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
