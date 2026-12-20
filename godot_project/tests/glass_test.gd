extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var w := preload("res://scripts/aquarium_world.gd").new()
	root.add_child(w)
	var colony = w.bottom_critters
	var trips := 0
	for tidal in [false,true]:
		if tidal: w.designer.start_tidal_tank_scene()
		for rate in [20,60]:
			var dt: float = 1.0 / rate
			colony.setup(w,w.shader_caustics,rate == 60)
			for a in [colony._snails[0],colony._snails[2],colony._plecos[0]]:
				var fish: bool = a == colony._plecos[0]
				a.pos = Vector3(-0.15 if not tidal else -0.82,0,0.60)
				a.pos.y = w.habitat.sand_y(a.pos.x,a.pos.z)
				a.glass.wait = 0
				a.yaw = 0
				a.smooth_up = Vector3.UP
				var climbed := false
				var down := false
				var highest := 0.0
				var last: Vector3 = a.pos
				var facing := Vector3.BACK
				for frame in range(140 * rate):
					var water := (1.28 if frame < rate*3 else 0.8) if tidal else w.water_level
					if fish: colony._step_pleco(a,dt,tidal,water,w.tank_half_x,w.tank_half_z)
					else: colony._step_snail(a,dt,tidal,water,w.tank_half_x,w.tank_half_z)
					var basis: Basis = a.root.basis.orthonormalized()
					assert(basis.determinant() > 0.99)
					assert(last.distance_to(a.pos) < dt * 0.38, str([frame,last,a.pos]))
					assert(facing.angle_to(basis.z) < dt * 4.5, str([frame,facing,basis.z]))
					facing = basis.z
					last = a.pos
					highest = maxf(highest,a.pos.y)
					assert(a.pos.y < water)
					if basis.y.z < -0.999999:
						climbed = true
						if basis.z.y < -0.99: down = true
						assert(absf(a.pos.z - w.tank_half_z) < 0.002)
					if a.pos.z > w.tank_half_z - 0.14 and frame % 12 == 0:
						for mi in a.root.find_children("*","MeshInstance3D",true,false):
							var points: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
							for p in points:
								var point: Vector3 = mi.global_transform * p
								assert(point.z <= w.tank_half_z + 0.0001, str([mi.get_path(),point]))
					if not a.glass.active: break
				print(a.root.name," tidal=",tidal," rate=",rate," peak=",highest)
				assert(climbed and down and not a.glass.active and a.smooth_up.y > 0.90)
				trips += 1
	print("GLASS_OK trips=",trips)
	quit()
