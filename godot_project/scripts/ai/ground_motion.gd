extends RefCounted

# Limit both angular speed and acceleration. Preserve the chosen turn side
# when a retreat or a nearby obstacle puts the goal directly behind us.
static func turn(agent: Dictionary, goal: float, limit: float, dt: float) -> float:
	var rate: float = agent.get("turn_rate",0.0)
	var error := angle_difference(agent.yaw,goal)
	if absf(error)>2.7 and absf(rate)>0.15: error = signf(rate)*absf(error)
	var desired := clampf(error*4.5,-limit,limit)
	# Brake before changing sides when competing avoidance forces alternate.
	if rate*desired < 0.0:
		rate = move_toward(rate,0.0,limit*5.0*dt)
	else:
		rate = lerpf(rate,desired,1.0-exp(-10.0*dt))
	agent.turn_rate = rate
	return wrapf(agent.yaw+rate*dt,-PI,PI)
