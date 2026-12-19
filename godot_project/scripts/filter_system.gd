extends Node3D

# =============================================================================
# 多款过滤器与水流系统 · Modular Filter & Stream Flow System
# 0: 经典外置百合管（柔和循环，原有 Blender 滤筒 + 玻璃百合管）
# 1: 潮汐低位涌浪泵（深水低位潜泵 + 广口鸭嘴，退潮不露空 + 柔和涌浪脉冲）
# 2: 溪流造浪强流器（磁吸涡轮造浪头 + 2.2x 强劲定向平推流 + 密集快波与迎流冲浪）
# =============================================================================

enum Mode { LILY_PIPE, TIDAL_PUMP, STREAM_WAVEMAKER }

const NAMES := [
	"经典外置百合管",
	"潮汐低位涌浪泵",
	"溪流造浪强流器",
]

var mode: int = Mode.LILY_PIPE
var edit_mode := false
var flow_enabled := true
var detailed := true

var tidal_pump_root: Node3D
var stream_pump_root: Node3D
var rotor_node: Node3D
var pulse_time := 0.0

var dark_body_mat := StandardMaterial3D.new()
var accent_mat := StandardMaterial3D.new()
var metal_mat := StandardMaterial3D.new()

func setup() -> void:
	dark_body_mat.albedo_color = Color(0.10, 0.12, 0.14)
	dark_body_mat.roughness = 0.42
	dark_body_mat.metallic = 0.15

	accent_mat.albedo_color = Color(0.18, 0.86, 0.96)
	accent_mat.emission_enabled = true
	accent_mat.emission = Color(0.14, 0.82, 0.95)
	accent_mat.emission_energy_multiplier = 1.8

	metal_mat.albedo_color = Color(0.45, 0.50, 0.54)
	metal_mat.roughness = 0.28
	metal_mat.metallic = 0.72

	_build_tidal_pump()
	_build_stream_wavemaker()
	_apply_visibility()

func set_mode(new_mode: int) -> void:
	mode = clampi(new_mode, 0, 2)
	_apply_visibility()

func set_edit_mode(on: bool) -> void:
	edit_mode = on
	_apply_visibility()

func set_detailed(value: bool) -> void:
	detailed = value

func _apply_visibility() -> void:
	if tidal_pump_root:
		tidal_pump_root.visible = (not edit_mode) and (mode == Mode.TIDAL_PUMP)
	if stream_pump_root:
		stream_pump_root.visible = (not edit_mode) and (mode == Mode.STREAM_WAVEMAKER)

func get_flow_origin(tank_hx: float, water_y: float, is_tidal: bool) -> Vector3:
	if mode == Mode.TIDAL_PUMP:
		var y_pos := clampf(water_y * 0.42, 0.24, 0.52)
		return Vector3(-tank_hx + 0.16, y_pos, -0.18)
	elif mode == Mode.STREAM_WAVEMAKER:
		var y_pos := clampf(water_y * 0.68, 0.28, water_y - 0.14)
		return Vector3(-tank_hx + 0.14, y_pos, -0.06)
	else:
		var y_pos := clampf(water_y - 0.11, 0.30, water_y - 0.08)
		if is_tidal:
			y_pos = clampf(water_y - 0.10, 0.32, 1.21)
		return Vector3(-tank_hx + 0.40, y_pos, -0.16)

func get_flow_dir() -> Vector3:
	if mode == Mode.TIDAL_PUMP:
		return Vector3(0.96, 0.22, 0.14).normalized()
	elif mode == Mode.STREAM_WAVEMAKER:
		return Vector3(0.995, -0.04, 0.06).normalized()
	return Vector3(0.982, -0.059, 0.177).normalized()

func get_flow_strength() -> float:
	if not flow_enabled:
		return 0.16
	if mode == Mode.STREAM_WAVEMAKER:
		return 2.25
	elif mode == Mode.TIDAL_PUMP:
		return 1.15 + 0.35 * sin(pulse_time * 1.4)
	return 1.0

func get_wave_speed() -> float:
	if not flow_enabled:
		return 0.85
	if mode == Mode.STREAM_WAVEMAKER:
		return 2.15
	elif mode == Mode.TIDAL_PUMP:
		return 1.45
	return 1.25

func get_wave_height() -> float:
	if not flow_enabled:
		return 0.012
	if mode == Mode.STREAM_WAVEMAKER:
		return 0.032
	elif mode == Mode.TIDAL_PUMP:
		return 0.025
	return 0.024

func update_layout(tank_hx: float, _tank_hz: float, water_y: float, is_tidal: bool, dt: float) -> void:
	pulse_time += dt
	if tidal_pump_root:
		var py := clampf(water_y * 0.42, 0.24, 0.52)
		tidal_pump_root.position = Vector3(-tank_hx + 0.08, py, -0.18)
	if stream_pump_root:
		var sy := clampf(water_y * 0.68, 0.28, maxf(0.30, water_y - 0.14))
		stream_pump_root.position = Vector3(-tank_hx + 0.07, sy, -0.06)
	if rotor_node and mode == Mode.STREAM_WAVEMAKER and not edit_mode:
		rotor_node.rotate_x(dt * (18.0 if flow_enabled else 3.0))

func compute_water_current(pos: Vector3, origin: Vector3, dir: Vector3, water_y: float) -> Vector3:
	var strength := get_flow_strength()
	var fd := dir.normalized()
	var rel := pos - origin
	var along := rel.dot(fd)
	var radial := (rel - fd * along).length()
	var jet := Vector3.ZERO

	if mode == Mode.STREAM_WAVEMAKER:
		# 溪流造浪泵：宽幅强劲贯穿平推流，营造自然溪流质感！
		if along > -0.06:
			var cone_r := 0.24 + maxf(along, 0.0) * 0.42
			var axial_fall := smoothstep(-0.06, 0.08, along) * exp(-maxf(along, 0.0) * 0.42)
			var rad_fall := exp(-pow(radial / cone_r, 2.0))
			jet = fd * (axial_fall * rad_fall * 0.62)
		var stream_push := Vector3(0.14, 0.0, sin(pos.x * 2.2 + pulse_time * 1.6) * 0.025)
		return (jet + stream_push) * strength

	elif mode == Mode.TIDAL_PUMP:
		# 潮汐低位涌浪泵：自深水下层斜向上推动，形成轻柔循环与涌浪感
		if along > -0.08:
			var cone_r := 0.20 + maxf(along, 0.0) * 0.46
			var axial_fall := smoothstep(-0.08, 0.08, along) * exp(-maxf(along, 0.0) * 0.68)
			var rad_fall := exp(-pow(radial / cone_r, 2.0))
			jet = fd * (axial_fall * rad_fall * 0.52)
		var gyre := Vector3(-0.04 * clampf((water_y * 0.5 - pos.y) * 1.5, 0.0, 1.0), 0.0, -0.015 * sin(pos.x * 1.4))
		return (jet + gyre) * strength

	# 默认经典百合管
	if along > -0.08:
		var cone_r := 0.12 + maxf(along, 0.0) * 0.32
		var axial_fall := smoothstep(-0.08, 0.06, along) * exp(-maxf(along, 0.0) * 0.85)
		var rad_fall := exp(-pow(radial / cone_r, 2.0))
		jet = fd * (axial_fall * rad_fall * 0.56)
	var gyre := Vector3.ZERO
	var lower_bias := clampf((water_y * 0.52 - pos.y) * 1.4, 0.0, 1.0)
	gyre.x = -0.045 * lower_bias
	gyre.z = -0.018 * sin(pos.x * 1.2)
	return (jet + gyre) * strength

func _build_tidal_pump() -> void:
	# 紧凑型哑光黑低位潜泵 + 广口鸭嘴出水 + 青蓝状态灯
	tidal_pump_root = Node3D.new()
	tidal_pump_root.name = "TidalSubmersiblePump"
	add_child(tidal_pump_root)

	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.11, 0.16, 0.14)
	body.mesh = bm
	body.material_override = dark_body_mat
	tidal_pump_root.add_child(body)

	# 进水格栅条
	for i in range(4):
		var slat := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.012, 0.09, 0.014)
		slat.mesh = sm
		slat.position = Vector3(0.056, -0.02, -0.042 + i * 0.028)
		slat.material_override = metal_mat
		tidal_pump_root.add_child(slat)

	# 广口斜向上鸭嘴出水口
	var nozzle := MeshInstance3D.new()
	var nm := BoxMesh.new()
	nm.size = Vector3(0.10, 0.042, 0.11)
	nozzle.mesh = nm
	nozzle.position = Vector3(0.08, 0.055, 0.0)
	nozzle.rotation_degrees = Vector3(0, 0, 16)
	nozzle.material_override = dark_body_mat
	tidal_pump_root.add_child(nozzle)

	var led := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.008, 0.014, 0.055)
	led.mesh = lm
	led.position = Vector3(0.058, 0.055, 0.0)
	led.material_override = accent_mat
	tidal_pump_root.add_child(led)

func _build_stream_wavemaker() -> void:
	# 磁吸涡轮溪流造浪泵（吸盘底座 + 导流罩 + 旋转叶轮 + 环状金属护圈）
	stream_pump_root = Node3D.new()
	stream_pump_root.name = "StreamWavemaker"
	add_child(stream_pump_root)

	var mount := MeshInstance3D.new()
	var mm := CylinderMesh.new()
	mm.top_radius = 0.046
	mm.bottom_radius = 0.052
	mm.height = 0.032
	mount.mesh = mm
	mount.rotation_degrees = Vector3(0, 0, 90)
	mount.position = Vector3(-0.045, 0.0, 0.0)
	mount.material_override = dark_body_mat
	stream_pump_root.add_child(mount)

	var shroud := MeshInstance3D.new()
	var shm := CylinderMesh.new()
	shm.top_radius = 0.062
	shm.bottom_radius = 0.056
	shm.height = 0.12
	shroud.mesh = shm
	shroud.rotation_degrees = Vector3(0, 0, 90)
	shroud.position = Vector3(0.04, 0.0, 0.0)
	shroud.material_override = dark_body_mat
	stream_pump_root.add_child(shroud)

	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.066
	rm.bottom_radius = 0.066
	rm.height = 0.016
	ring.mesh = rm
	ring.rotation_degrees = Vector3(0, 0, 90)
	ring.position = Vector3(0.095, 0.0, 0.0)
	ring.material_override = metal_mat
	stream_pump_root.add_child(ring)

	rotor_node = Node3D.new()
	rotor_node.position = Vector3(0.098, 0.0, 0.0)
	stream_pump_root.add_child(rotor_node)
	for i in range(3):
		var blade := MeshInstance3D.new()
		var blm := BoxMesh.new()
		blm.size = Vector3(0.012, 0.095, 0.018)
		blade.mesh = blm
		blade.rotation_degrees = Vector3(i * 60.0, 18.0, 0.0)
		blade.material_override = accent_mat
		rotor_node.add_child(blade)
