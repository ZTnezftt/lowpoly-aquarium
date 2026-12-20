extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var shrimp := w.shrimp_colony
	var crabs := w.crab_colony
	for tidal in [false,true]:
		if tidal: w.designer.start_tidal_tank_scene()
		else: w.designer.restore_default_scene()
		w._refresh_obstacles()
		for fps in [20,30,60]:
			if tidal: w.tidal_tank.reset_tide()
			var dt: float = 1.0/fps
			shrimp.setup(w,w.shader_caustics,fps!=20)
			crabs.setup(w,w.shader_caustics,fps!=20)
			crabs.step(w,dt)
			var animals := shrimp._shrimps + crabs._crabs
			var previous := {}
			var jumps := 0
			var waves := 0
			var peak_claw := 0.0
			var peak_turn := Vector2.ZERO
			var peak_speed := Vector2.ZERO
			for frame in 45*fps:
				var tick: int = frame % (15*fps)
				if tidal:
					if tick == 2*fps: w.tidal_tank.set_target_tide(0.0)
					if tick == 11*fps: w.tidal_tank.set_target_tide(1.0)
					w.tidal_tank._process(dt)
				shrimp.step(w,dt)
				crabs.step(w,dt)
				for a in animals:
					var k := 0 if a.has("variety") else 1
					var old: Dictionary = previous.get(a.root,{})
					var rate := 0.0
					if not old.is_empty():
						rate = angle_difference(old.yaw,a.yaw)/dt
						# Large opposite turns must have a braking frame between them.
						assert(rate*old.rate > -0.04)
						peak_turn[k] = maxf(peak_turn[k],absf(rate))
						peak_speed[k] = maxf(peak_speed[k],a.pos.distance_to(old.pos)/dt)
						if k == 1:
							peak_claw = maxf(peak_claw,old.major.angle_to(a.major_pivot.quaternion)/dt)
							peak_claw = maxf(peak_claw,old.minor.angle_to(a.minor_pivot.quaternion)/dt)
							if old.state != a.state and a.state == crabs.CrabState.WAVE_DISPLAY: waves += 1
						else:
							if old.state != a.state and a.state == shrimp.ShrimpState.TAIL_FLICK: jumps += 1
							if tidal and tick == 10*fps: assert(a.pos.x < w.tidal_tank.DROP_X)
					var sample := {"yaw":a.yaw,"rate":rate,"pos":a.pos,"state":a.state}
					if k == 1:
						sample.major = a.major_pivot.quaternion
						sample.minor = a.minor_pivot.quaternion
					previous[a.root] = sample
			print("tidal=",tidal," fps=",fps," turn=",peak_turn," speed=",peak_speed," claw=",peak_claw," jumps=",jumps," waves=",waves)
			assert(peak_turn.x < 3.21 and peak_turn.y < 1.66 and peak_claw < 4.82)
			assert(peak_speed.x < 0.85 and peak_speed.y < 0.60)
			assert(jumps > 0 and waves > 0)
	print("CRUSTACEAN_MOTION_OK")
	quit()
