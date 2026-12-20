extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var colony := w.bottom_critters
	var cases := 0
	for scene in ["preset","edge","tidal"]:
		if scene == "preset": w.designer.restore_default_scene()
		else: w.designer.start_tidal_tank_scene()
		w._refresh_obstacles()
		for fps in [20,30,60]:
			var dt: float = 1.0 / fps
			colony.setup(w,w.shader_caustics,fps != 20)
			for s in colony._snails:
				var tidal: bool = scene != "preset"
				if tidal and not s.prefer_shallow: continue
				s.glass.wait = 1000.0
				if scene == "edge":
					# Former oscillation point at the shallow shelf guard.
					s.pos = Vector3(0.17,w.tidal_tank.sand_height_at(0.17,0.02),0.02)
					s.smooth_up = w.habitat.sand_normal(s.pos.x,s.pos.z)
					s.yaw = -PI/2
					s.target_yaw = s.yaw
				var initial := s.pos
				var arc := 0.0
				var wall := false
				var landed := false
				for frame in range((260 if tidal else 60)*fps):
					var previous := s.yaw
					var old_position := s.pos
					var q := s.root.quaternion
					var water := w.water_level
					if tidal:
						water = 0.8
						# A rising tide mid-trip must not snap the snail back.
						if scene == "edge" and frame > 6*fps: water = 1.28
					colony._step_snail(s,dt,tidal,water,w.tank_half_x,w.tank_half_z)
					var turn := absf(angle_difference(previous,s.yaw))
					assert(turn <= 0.481*dt)
					arc += turn
					if not tidal: continue
					assert(old_position.distance_to(s.pos) < 0.05*dt)
					if frame > 0: assert(q.angle_to(s.root.quaternion) < 0.65*dt)
					if s.smooth_up.x < -0.999 and s.pos.y < 0.65:
						assert(absf(s.pos.x-w.tidal_tank.DROP_X)<0.001)
						assert(s.root.basis.z.normalized().y < -0.99)
						wall = true
					if not s.prefer_shallow:
						assert(wall and not s.retreating and s.smooth_up.y>0.95)
						assert(s.pos.x < w.tidal_tank.DROP_X-0.14)
						assert(absf(s.pos.y-w.habitat.sand_y(s.pos.x,s.pos.z)) < 0.001)
						var landing := s.pos
						colony._step_snail(s,dt,true,1.28,w.tank_half_x,w.tank_half_z)
						assert(s.pos.distance_to(landing)<dt*0.05)
						landed = true
						break
				if tidal: assert(landed and arc<12.0)
				else: assert(arc < 14.0 and s.pos.distance_to(initial)>0.03)
				cases += 1
	assert(cases == 36)
	print("SNAIL_MOTION_OK cases=",cases)
	quit()
