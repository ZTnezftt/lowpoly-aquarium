extends Node3D
class_name OceanDiver

# =============================================================================
# Studio-Sculpted Stylized Scuba Diver (1.60 m long)
# - Smooth CapsuleMesh wetsuit torso/limbs w/ knee & elbow pads
# - Contoured BCD vest w/ shoulder straps & brass/dark buckles
# - Dome-capped yellow air cylinder, black tank boot, twin straps & curved
#   regulator air hose (SurfaceTool) looping cleanly to mouthpiece
# - Sculpted hydrodynamic curved dive fins (SurfaceTool tapered blade w/ rails)
# - Panoramic dive mask, helmet dive lamp & rising scuba bubble trail
# =============================================================================

var _body_root := Node3D.new()
var _left_leg := Node3D.new()
var _right_leg := Node3D.new()
var _left_arm := Node3D.new()
var _right_arm := Node3D.new()
var _scanner_ring: MeshInstance3D
var _head_lamp := SpotLight3D.new()
var _fill_omni := OmniLight3D.new()
var _bubbles: Array[Dictionary] = []
var _bubble_root := Node3D.new()

var _clock := 0.0
var _swim_phase := 0.0
var _yaw := 0.0
var _pitch := 0.0
var _roll := 0.0
var _lamp_energy := 0.0


func _ready() -> void:
	_build_diver()
	_build_bubbles()


func _mat(hex: String, rough: float = 0.56, metal: float = 0.0, emit_hex: String = "", emit_e: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = rough
	m.metallic = metal
	if not emit_hex.is_empty():
		m.emission_enabled = true
		m.emission = Color(emit_hex)
		m.emission_energy_multiplier = emit_e
	return m


func _sphere(r: float, segs: int = 12, rings: int = 8) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = segs
	s.rings = rings
	return s


func _cap(r: float, h: float, segs: int = 12) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = segs
	c.rings = 4
	return c


func _build_dive_fin_mesh() -> ArrayMesh:
	# Tapered curved hydrodynamic scuba flipper (foot pocket -> flared blade -> notched tip)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs_l := 8
	var verts: Array[Vector3] = []
	for i in range(segs_l + 1):
		var t := float(i) / float(segs_l)
		var z := t * 0.44
		var hw := lerpf(0.055, 0.115, pow(t, 0.65))
		var thick := lerpf(0.022, 0.006, t)
		var droop := -0.025 * sin(t * PI)
		verts.append(Vector3(-hw, droop + thick, z))
		verts.append(Vector3(hw, droop + thick, z))
		verts.append(Vector3(hw, droop - thick, z))
		verts.append(Vector3(-hw, droop - thick, z))
	for i in range(segs_l):
		var b0 := i * 4
		var b1 := (i + 1) * 4
		for s in range(4):
			var sn := (s + 1) % 4
			st.add_vertex(verts[b0 + s]); st.add_vertex(verts[b0 + sn]); st.add_vertex(verts[b1 + sn])
			st.add_vertex(verts[b0 + s]); st.add_vertex(verts[b1 + sn]); st.add_vertex(verts[b1 + s])
	st.generate_normals()
	return st.commit()


func _build_hose_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 14
	var sides := 7
	var pts: Array[Vector3] = []
	for i in range(segs + 1):
		var t := float(i) / float(segs)
		# Loops gracefully from tank valve (0, 0.18, -0.22) over right shoulder to mouth (0.0, -0.02, -0.50)
		var p := Vector3(
			sin(t * PI) * 0.145,
			lerpf(0.18, -0.02, t) + sin(t * PI) * 0.06,
			lerpf(-0.22, -0.50, t)
		)
		pts.append(p)
	var ring_verts: Array[Vector3] = []
	for i in range(segs + 1):
		var p0 := pts[maxi(0, i - 1)]
		var p1 := pts[mini(segs, i + 1)]
		var tan_v := (p1 - p0).normalized()
		var n := tan_v.cross(Vector3.UP if absf(tan_v.y) < 0.9 else Vector3.RIGHT).normalized()
		var bn := tan_v.cross(n).normalized()
		for j in range(sides):
			var a := TAU * float(j) / float(sides)
			ring_verts.append(pts[i] + (n * cos(a) + bn * sin(a)) * 0.012)
	for i in range(segs):
		var r0 := i * sides
		var r1 := (i + 1) * sides
		for j in range(sides):
			var jn := (j + 1) % sides
			st.add_vertex(ring_verts[r0 + j]); st.add_vertex(ring_verts[r0 + jn]); st.add_vertex(ring_verts[r1 + jn])
			st.add_vertex(ring_verts[r0 + j]); st.add_vertex(ring_verts[r1 + jn]); st.add_vertex(ring_verts[r1 + j])
	st.generate_normals()
	return st.commit()


func _build_diver() -> void:
	add_child(_body_root)
	var suit_navy := _mat("1c384e", 0.50)
	var suit_mint := _mat("46d1b4", 0.44)
	var pad_mat := _mat("142430", 0.72)
	var skin_mat := _mat("f2c6ab", 0.70)
	var hair_mat := _mat("3a2920", 0.85)
	var tank_mat := _mat("f2bf34", 0.28, 0.28)
	var fin_mat := _mat("247888", 0.44)
	var mask_glass := StandardMaterial3D.new()
	mask_glass.albedo_color = Color(0.55, 0.90, 0.96, 0.58)
	mask_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mask_glass.roughness = 0.06
	var rim_mat := _mat("18262e", 0.36, 0.52)
	var lamp_glow := _mat("dffcff", 0.18, 0.0, "92f2ff", 1.8)

	# Smooth Capsule wetsuit torso
	var torso := MeshInstance3D.new()
	torso.mesh = _cap(0.142, 0.66, 14)
	torso.material_override = suit_navy
	torso.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	torso.scale = Vector3(1.14, 1.0, 0.76)
	_body_root.add_child(torso)

	# Contoured mint-teal BCD vest + twin shoulder straps
	var vest_m := CylinderMesh.new()
	vest_m.top_radius = 0.156
	vest_m.bottom_radius = 0.152
	vest_m.height = 0.26
	vest_m.radial_segments = 14
	var vest := MeshInstance3D.new()
	vest.mesh = vest_m
	vest.material_override = suit_mint
	vest.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	vest.position.z = -0.05
	vest.scale = Vector3(1.16, 1.0, 0.80)
	_body_root.add_child(vest)

	for sx_s: float in [-0.088, 0.088]:
		var strap := MeshInstance3D.new()
		var st_m := BoxMesh.new()
		st_m.size = Vector3(0.036, 0.025, 0.28)
		strap.mesh = st_m
		strap.material_override = pad_mat
		strap.position = Vector3(sx_s, 0.125, -0.08)
		_body_root.add_child(strap)

	# Dome-capped yellow scuba cylinder + black tank boot + twin straps + valve
	var tank := MeshInstance3D.new()
	tank.mesh = _cap(0.082, 0.56, 14)
	tank.material_override = tank_mat
	tank.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	tank.position = Vector3(0.0, 0.168, 0.04)
	_body_root.add_child(tank)

	var boot_m := CylinderMesh.new()
	boot_m.top_radius = 0.086
	boot_m.bottom_radius = 0.086
	boot_m.height = 0.09
	var t_boot := MeshInstance3D.new()
	t_boot.mesh = boot_m
	t_boot.material_override = pad_mat
	t_boot.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	t_boot.position = Vector3(0.0, 0.168, 0.25)
	_body_root.add_child(t_boot)

	for bz: float in [-0.04, 0.12]:
		var ring_m := TorusMesh.new()
		ring_m.inner_radius = 0.078
		ring_m.outer_radius = 0.088
		ring_m.rings = 16
		ring_m.ring_segments = 6
		var tr := MeshInstance3D.new()
		tr.mesh = ring_m
		tr.material_override = pad_mat
		tr.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		tr.position = Vector3(0.0, 0.168, bz)
		_body_root.add_child(tr)

	var valve_m := CylinderMesh.new()
	valve_m.top_radius = 0.032
	valve_m.bottom_radius = 0.042
	valve_m.height = 0.065
	var valve := MeshInstance3D.new()
	valve.mesh = valve_m
	valve.material_override = rim_mat
	valve.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	valve.position = Vector3(0.0, 0.168, -0.24)
	_body_root.add_child(valve)

	# Curved black regulator air hose over right shoulder to mouthpiece!
	var hose := MeshInstance3D.new()
	hose.mesh = _build_hose_mesh()
	hose.material_override = pad_mat
	_body_root.add_child(hose)

	# Head, hood, panoramic dive mask & dive lamp
	var head_p := Node3D.new()
	head_p.position = Vector3(0.0, 0.04, -0.42)
	_body_root.add_child(head_p)

	var head := MeshInstance3D.new()
	head.mesh = _sphere(0.125, 14, 10)
	head.material_override = skin_mat
	head_p.add_child(head)

	var hood := MeshInstance3D.new()
	hood.mesh = _sphere(0.132, 14, 10)
	hood.material_override = suit_navy
	hood.scale = Vector3(1.0, 0.92, 1.0)
	hood.position = Vector3(0.0, 0.02, 0.035)
	head_p.add_child(hood)

	var mask := MeshInstance3D.new()
	var mask_m := BoxMesh.new()
	mask_m.size = Vector3(0.185, 0.098, 0.056)
	mask.mesh = mask_m
	mask.material_override = mask_glass
	mask.position = Vector3(0.0, 0.015, -0.106)
	head_p.add_child(mask)

	var rim := MeshInstance3D.new()
	var rim_m := BoxMesh.new()
	rim_m.size = Vector3(0.20, 0.114, 0.026)
	rim.mesh = rim_m
	rim.material_override = rim_mat
	rim.position = Vector3(0.0, 0.015, -0.092)
	head_p.add_child(rim)

	var hair := MeshInstance3D.new()
	hair.mesh = _sphere(0.046, 8, 6)
	hair.material_override = hair_mat
	hair.position = Vector3(0.0, 0.02, 0.12)
	head_p.add_child(hair)

	var lamp_m := CylinderMesh.new()
	lamp_m.top_radius = 0.030
	lamp_m.bottom_radius = 0.026
	lamp_m.height = 0.075
	var lamp := MeshInstance3D.new()
	lamp.mesh = lamp_m
	lamp.material_override = lamp_glow
	lamp.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	lamp.position = Vector3(0.0, 0.145, -0.04)
	head_p.add_child(lamp)

	_head_lamp.position = Vector3(0.0, 0.145, -0.12)
	_head_lamp.light_color = Color(0.76, 0.96, 1.0)
	_head_lamp.light_energy = 0.0
	_head_lamp.spot_range = 22.0
	_head_lamp.spot_angle = 38.0
	_head_lamp.spot_attenuation = 1.12
	head_p.add_child(_head_lamp)

	_fill_omni.position = Vector3(0.0, 0.25, -0.15)
	_fill_omni.light_color = Color(0.45, 0.85, 0.98)
	_fill_omni.omni_range = 8.0
	_fill_omni.light_energy = 0.0
	head_p.add_child(_fill_omni)

	# Smooth Capsule Legs, Knee Pads & Sculpted Hydrodynamic Dive Fins
	var fin_mesh := _build_dive_fin_mesh()
	for side_i in range(2):
		var sx: float = -0.105 if side_i == 0 else 0.105
		var leg_p := _left_leg if side_i == 0 else _right_leg
		leg_p.position = Vector3(sx, -0.02, 0.27)
		_body_root.add_child(leg_p)

		var leg := MeshInstance3D.new()
		leg.mesh = _cap(0.056, 0.62, 12)
		leg.material_override = suit_navy
		leg.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		leg.position.z = 0.28
		leg_p.add_child(leg)

		var knee := MeshInstance3D.new()
		knee.mesh = _sphere(0.058, 10, 6)
		knee.material_override = pad_mat
		knee.scale = Vector3(0.95, 0.65, 1.15)
		knee.position = Vector3(0.0, -0.032, 0.29)
		leg_p.add_child(knee)

		var fl := MeshInstance3D.new()
		fl.mesh = fin_mesh
		fl.material_override = fin_mat if side_i == 0 else suit_mint
		fl.position = Vector3(0.0, -0.015, 0.56)
		leg_p.add_child(fl)

	# Smooth Capsule Arms, Rounded Shoulder Caps & Glowing Eco-Scanner Ring
	for side_i in range(2):
		var sx: float = -0.185 if side_i == 0 else 0.185
		var arm_p := _left_arm if side_i == 0 else _right_arm
		arm_p.position = Vector3(sx, 0.02, -0.16)
		_body_root.add_child(arm_p)

		var cap := MeshInstance3D.new()
		cap.mesh = _sphere(0.048, 10, 6)
		cap.material_override = suit_navy
		arm_p.add_child(cap)

		var arm := MeshInstance3D.new()
		arm.mesh = _cap(0.038, 0.44, 10)
		arm.material_override = suit_navy
		arm.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		arm.position = Vector3(0.04 * signf(sx), -0.03, -0.18)
		arm_p.add_child(arm)

		var glove := MeshInstance3D.new()
		glove.mesh = _sphere(0.038, 10, 6)
		glove.material_override = suit_mint
		glove.position = Vector3(0.05 * signf(sx), -0.04, -0.39)
		arm_p.add_child(glove)

	var sc_m := TorusMesh.new()
	sc_m.inner_radius = 0.09
	sc_m.outer_radius = 0.108
	sc_m.rings = 16
	sc_m.ring_segments = 6
	var sc_mat := _mat("7ef8e6", 0.2, 0.0, "48e5d2", 1.2)
	_scanner_ring = MeshInstance3D.new()
	_scanner_ring.mesh = sc_m
	_scanner_ring.material_override = sc_mat
	_scanner_ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	_scanner_ring.position = Vector3(0.05, -0.04, -0.52)
	_scanner_ring.visible = false
	_right_arm.add_child(_scanner_ring)


func _build_bubbles() -> void:
	add_child(_bubble_root)
	var b_mat := StandardMaterial3D.new()
	b_mat.albedo_color = Color(0.86, 0.98, 1.0, 0.62)
	b_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	b_mat.roughness = 0.08
	b_mat.emission_enabled = true
	b_mat.emission = Color(0.65, 0.94, 1.0)
	b_mat.emission_energy_multiplier = 0.28
	var sm := _sphere(0.04, 8, 5)
	for i in range(14):
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		mi.material_override = b_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bubble_root.add_child(mi)
		_bubbles.append({
			"node": mi,
			"phase": float(i) / 14.0,
			"speed": 0.48 + 0.18 * sin(float(i) * 2.1),
			"size": 0.45 + 0.72 * fmod(float(i) * 0.37, 1.0),
			"ox": sin(float(i) * 1.9) * 0.14,
			"oz": cos(float(i) * 2.3) * 0.12,
		})


func trigger_scan_pulse() -> void:
	if _scanner_ring:
		_scanner_ring.show()


func step(dt: float, move_vel: Vector3, lamp_strength: float, pulse_active: bool) -> void:
	_clock += dt
	var speed := move_vel.length()
	if speed > 0.12:
		var flat := Vector2(move_vel.x, move_vel.z)
		if flat.length() > 0.05:
			_yaw = lerp_angle(_yaw, atan2(-move_vel.x, -move_vel.z), clampf(dt * 6.5, 0.0, 1.0))
		_pitch = lerpf(_pitch, clampf(move_vel.y * 0.24, -0.58, 0.58), clampf(dt * 6.0, 0.0, 1.0))
		_roll = lerpf(_roll, 0.0, clampf(dt * 6.0, 0.0, 1.0))
	else:
		_pitch = lerpf(_pitch, sin(_clock * 1.6) * 0.05, clampf(dt * 4.0, 0.0, 1.0))
		_roll = sin(_clock * 1.2) * 0.04
	_body_root.rotation = Vector3(_pitch, _yaw, _roll)

	_swim_phase += dt * lerpf(2.8, 7.6, clampf(speed / 3.8, 0.0, 1.0))
	var kick := sin(_swim_phase) * lerpf(0.16, 0.42, clampf(speed / 3.5, 0.0, 1.0))
	_left_leg.rotation.x = kick
	_right_leg.rotation.x = -kick
	_left_arm.rotation = Vector3(0.18 + sin(_clock * 2.0) * 0.08, 0.14, 0.0)
	_right_arm.rotation = Vector3(-0.18 if pulse_active else (0.14 - sin(_clock * 2.0) * 0.08), -0.14, 0.0)
	_body_root.position.y = sin(_clock * 1.8) * 0.045

	_lamp_energy = lerpf(_lamp_energy, lamp_strength, clampf(dt * 4.0, 0.0, 1.0))
	_head_lamp.light_energy = _lamp_energy * 4.2
	_fill_omni.light_energy = _lamp_energy * 1.6

	if _scanner_ring:
		_scanner_ring.visible = pulse_active
		if pulse_active:
			var sc := 1.0 + 0.25 * sin(_clock * 12.0)
			_scanner_ring.scale = Vector3(sc, sc, sc)

	for b in _bubbles:
		var ph: float = float(b["phase"]) + dt * float(b["speed"])
		b["phase"] = ph
		var t := fmod(ph, 1.0)
		var mi: MeshInstance3D = b["node"]
		mi.position = Vector3(
			float(b["ox"]) + sin(ph * 6.0) * 0.10,
			0.22 + t * 2.45,
			float(b["oz"]) + t * 0.35
		)
		mi.scale = Vector3.ONE * float(b["size"]) * (0.55 + t * 0.95)
