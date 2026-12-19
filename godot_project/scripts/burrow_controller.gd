extends Node3D

const Surface = preload("res://scripts/sand_surface.gd")
const Field = preload("res://scripts/sand_heightfield.gd")
const Ray = preload("res://scripts/sand_ray.gd")
enum Phase { OFF, SWIM, DIG, SINK, REST, RISE, RECOVER, HOVER }
const LABELS := ["点击砂面选择卧沙位置", "贴底游动", "摆鳍挖砂", "缓慢下沉", "卧沙休息", "起身扬砂", "游动中 · 砂面回填", "砂面已恢复 · 点击砂面再次卧沙"]
signal phase_changed(text: String)

var phase := Phase.OFF
var elapsed := 0.0
var clock_time := 0.0
var beat := 0.0
var target := Vector2.ZERO
var center := Vector2.ZERO
var heading := 0.0
var pit := 0.0
var covered := 0.0
var rest_seconds := 6.0
var repeat := false
var underwater := false
var ray := Ray.new()
var grains := MultiMeshInstance3D.new()
var plume := ShaderMaterial.new()
var bed := PackedFloat32Array()
var surface: Surface
var field: Field
var sand_material: ShaderMaterial
var current: Callable
var departure_cover := 0.0
var departure_pit := 0.0
var departure_lift := 0.0
var lift := 0.0
var approach := 0.0
var turn_side := -1.0

func setup(s: Surface, f: Field, mat: ShaderMaterial, flow: Callable) -> void:
	surface = s
	field = f
	sand_material = mat
	current = flow
	add_child(ray)
	bed.resize(81)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = 640
	var rng := RandomNumberGenerator.new()
	rng.seed = 8197
	for i in range(batch.instance_count):
		batch.set_instance_transform(i, Transform3D.IDENTITY)
		batch.set_instance_custom_data(i, Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
	grains.multimesh = batch
	plume.shader = preload("res://shaders/sand_plume.gdshader")
	grains.material_override = plume
	grains.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grains.extra_cull_margin = 1.0
	add_child(grains)
	stop()

func _enter(next: Phase) -> void:
	phase = next
	elapsed = 0.0
	phase_changed.emit(LABELS[phase])
	if phase == Phase.DIG or phase == Phase.RISE:
		grains.show()
		grains.position = Vector3(target.x,0.,target.y)
		plume.set_shader_parameter("duration", 1.75 if phase == Phase.DIG else 0.46)
		plume.set_shader_parameter("elapsed", 0.0)

func stop() -> void:
	_enter(Phase.OFF)
	hide()
	grains.hide()
	pit = 0.0
	covered = 0.0
	sand_material.set_shader_parameter("hollow",Vector4.ZERO)
	set_process(false)

func fits(p: Vector2) -> bool:
	if absf(p.x) > field.sand_w*.5-.255 or absf(p.y) > field.sand_d*.5-.20:
		return false
	for rock in surface.contacts:
		if p.distance_to(Vector2(rock.node.position.x,rock.node.position.z)) < rock.radius+.18:
			return false
	return true

func start(p: Vector2) -> bool:
	if not fits(p):
		return false
	target = p
	approach = clampf(target.y + field.sand_d*.5-.22, 0., .20)
	turn_side = -1.0 if target.x > -0.16 else 1.0
	pit = 0.0
	covered = 0.0
	beat = 0.0
	grains.hide()
	show()
	set_process(true)
	_enter(Phase.SWIM)
	_process(0.0)
	return true

func can_wake() -> bool:
	return phase in [Phase.DIG, Phase.SINK, Phase.REST]

func wake() -> void:
	if can_wake():
		departure_cover = covered
		departure_lift = lift
		departure_pit = pit
		_enter(Phase.RISE)

func _process(delta: float) -> void:
	if phase == Phase.OFF:
		return
	if not fits(target):
		stop()
		return
	elapsed += delta
	clock_time += delta
	var effort := 0.0
	center = target
	heading = 0.0
	match phase:
		Phase.SWIM:
			var a := 1.0-smoothstep(0.0,2.2,elapsed)
			center.y -= approach*a
			center.x += -.048*turn_side*sin(a*PI)
			heading = .26*turn_side*sin(a*TAU)
			lift = .019 + a*.055
			effort = .46
			if elapsed>=2.2: _enter(Phase.DIG)
		Phase.DIG:
			pit = smoothstep(0.0,1.75,elapsed)
			effort = 1.
			lift = .019-.022*pit
			if elapsed>=1.75: _enter(Phase.SINK)
		Phase.SINK:
			covered = smoothstep(0.,.92,elapsed)
			lift = -.003-.037*covered
			effort = .72*(1.-covered)
			if elapsed>=.92: _enter(Phase.REST)
		Phase.REST:
			if rest_seconds>0. and elapsed>=rest_seconds: wake()
		Phase.RISE:
			var t := smoothstep(0.,.78,elapsed)
			lift = lerpf(departure_lift,.108,t)
			covered = departure_cover*(1.-t)
			effort = 1.
			if elapsed>=.78: _enter(Phase.RECOVER)
		Phase.RECOVER:
			pit = departure_pit*(1.-smoothstep(0.,6.,elapsed))
			effort = .48
			var a := smoothstep(0., 2.4, elapsed)
			lift = .108+.075*a
			heading = turn_side * 1.38*a
			center.x += turn_side*.355*a
			center.y += .030*sin(a*PI)
			if repeat:
				# Sweep back to the approach point rather than teleporting for the next dive.
				var u := smoothstep(2.4,6.,elapsed)
				center.x += turn_side*(.105*sin(TAU*u)-.355*u)
				center.y -= approach*smoothstep(.05,.82,u)
				heading += turn_side*(TAU-1.38)*u
				lift += .115*sin(u*PI) - .109*u
			if elapsed>=6.0:
				_enter(Phase.SWIM if repeat else Phase.HOVER)
		Phase.HOVER:
			effort = .32
			heading = turn_side * (1.38+.21*sin(elapsed*1.7))
			center.x += turn_side*(.355+.039*sin(elapsed*1.4))
			center.y += .026*sin(elapsed*1.8)
			lift = .183+.018*sin(elapsed*1.92)
	beat += delta*(5.0+16.8*effort*effort)
	_pose(effort)
	_update_sand()

func _pose(effort: float) -> void:
	ray.position = Vector3(center.x,0.,center.y)
	ray.rotation.y = heading
	# A small patch sampled under the animal follows slopes without a mesh rebuild.
	for z in range(9):
		for x in range(9):
			var p := center+Vector2(x*.075-.30,z*.10-.60).rotated(-heading)
			bed[z*9+x] = surface.height_at(p.x,p.y)
	ray.ray_material.set_shader_parameter("bed",bed)
	ray.ray_material.set_shader_parameter("clock",clock_time)
	ray.ray_material.set_shader_parameter("beat",beat)
	ray.ray_material.set_shader_parameter("lift",lift)
	ray.ray_material.set_shader_parameter("limits",Vector2(field.sand_w,field.sand_d)*0.5-Vector2.ONE*.012)
	ray.ray_material.set_shader_parameter("buried",covered)
	ray.ray_material.set_shader_parameter("effort",effort)
	ray.ray_material.set_shader_parameter("underwater",underwater)

func _update_sand() -> void:
	var h := surface.height_at(target.x,target.y)
	var depth := minf(.030,maxf(0.,h-.026))*pit
	sand_material.set_shader_parameter("hollow",Vector4(target.x,target.y,depth,.024*pit))
	if not grains.visible:
		return
	var age := elapsed
	if phase == Phase.SINK: age += 1.75
	if phase == Phase.REST: age += 2.67
	if phase == Phase.RECOVER: age += .78
	if age>3.9 or (phase==Phase.RECOVER and age>2.5):
		grains.hide()
		return
	var flow: Vector3 = current.call(Vector3(target.x,h,target.y)) if current.is_valid() else Vector3.ZERO
	plume.set_shader_parameter("flow",flow)
	plume.set_shader_parameter("elapsed",age)
	plume.set_shader_parameter("side_height",Vector2(surface.height_at(target.x-.15,target.y),surface.height_at(target.x+.15,target.y)))

