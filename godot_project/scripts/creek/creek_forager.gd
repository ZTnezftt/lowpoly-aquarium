extends Node3D
class_name CreekForager

# =============================================================================
# Studio-Sculpted Articulated Foraging Character (1.52 m tall)
# Grounded at y = 0.0 (boot soles on streambed).
# - Smooth CapsuleMesh limbs, waist belt w/ brass buckle, sage foraging vest
# - Rounded rain boots (toe cap, heel lug sole, glossy cuff & strap)
# - Sculpted wavy woven straw sun hat (SurfaceTool) + mint bow & fluttering tails
# - Rounded canvas daypack w/ curved flap, straps, brass buckles & rolled bedroll
# - Flared enamel catch bucket (0.24 m) w/ wooden handle grip & bobbing fish
# =============================================================================

signal footstep_splash(world_pos: Vector3)

const TOTAL_HEIGHT := 1.52

var _body_root := Node3D.new()
var _left_leg := Node3D.new()
var _right_leg := Node3D.new()
var _torso := Node3D.new()
var _head := Node3D.new()
var _ribbon_tails: Array[MeshInstance3D] = []
var _left_arm := Node3D.new()
var _right_shoulder := Node3D.new()
var _right_upper := Node3D.new()
var _right_hand := Node3D.new()
var _bucket_root := Node3D.new()
var _bucket_fish: Array[MeshInstance3D] = []

var _all_mats: Array[StandardMaterial3D] = []
var _detailed := true
var _clock := 0.0
var _walk_phase := 0.0
var _step_trigger := 0
var _body_yaw := 0.0
var _catch_count := 0


func _ready() -> void:
	_build_character()


func _mk_mat(hex: String, rough: float = 0.78, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = rough
	m.metallic = metal
	_all_mats.append(m)
	return m


func _sphere(r: float, h: float, segs: int = 12, rings: int = 8) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = h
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


func _build_wavy_straw_hat() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rad_segs := 28
	var ring_segs := 6
	var r_inner := 0.145
	var r_outer := 0.315
	var verts: Array[Vector3] = []
	for ir in range(ring_segs + 1):
		var t := float(ir) / float(ring_segs)
		var r := lerpf(r_inner, r_outer, t)
		for ia in range(rad_segs + 1):
			var a := TAU * float(ia) / float(rad_segs)
			# Graceful gentle wavy brim droop
			var droop := -0.048 * t * t + 0.016 * t * sin(a * 2.0 + 0.4) + 0.010 * t * cos(a * 3.0)
			verts.append(Vector3(cos(a) * r, droop, sin(a) * r))
	var stride := rad_segs + 1
	for ir in range(ring_segs):
		for ia in range(rad_segs):
			var a := ir * stride + ia
			var b := a + 1
			var c := a + stride + 1
			var d := a + stride
			st.add_vertex(verts[a]); st.add_vertex(verts[b]); st.add_vertex(verts[c])
			st.add_vertex(verts[a]); st.add_vertex(verts[c]); st.add_vertex(verts[d])
	st.generate_normals()
	return st.commit()


func _build_character() -> void:
	var skin_mat := _mk_mat("f4cbb0", 0.70)
	var hair_mat := _mk_mat("442e22", 0.82)
	var eye_mat := _mk_mat("1a2228", 0.18)
	var glint_mat := _mk_mat("ffffff", 0.10)
	var blush_mat := _mk_mat("f09690", 0.85)
	var shirt_mat := _mk_mat("f3ede0", 0.84)
	var vest_mat := _mk_mat("68805a", 0.86)
	var pocket_mat := _mk_mat("526946", 0.88)
	var leather_mat := _mk_mat("7e5432", 0.68)
	var brass_mat := _mk_mat("d9b24c", 0.32, 0.75)
	var shorts_mat := _mk_mat("45647c", 0.84)
	var boot_mat := _mk_mat("dfa43b", 0.34)
	var sole_mat := _mk_mat("352e27", 0.88)
	var hat_mat := _mk_mat("e0b86e", 0.82)
	hat_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ribbon_mat := _mk_mat("46d1b4", 0.58)
	var enamel_mat := _mk_mat("dbe8e5", 0.28, 0.08)
	var rim_mat := _mk_mat("24525a", 0.32, 0.42)
	var pack_mat := _mk_mat("9a7048", 0.84)
	var roll_mat := _mk_mat("527d78", 0.86)

	add_child(_body_root)

	# --- Smooth Capsule Legs & Sculpted Rain Boots (hip pivot y = 0.74 m) ---
	for side_i in range(2):
		var sx: float = -0.105 if side_i == 0 else 0.105
		var leg_p := _left_leg if side_i == 0 else _right_leg
		leg_p.position = Vector3(sx, 0.74, 0.0)
		_body_root.add_child(leg_p)

		var thigh := MeshInstance3D.new()
		thigh.mesh = _cap(0.064, 0.28, 12)
		thigh.material_override = shorts_mat
		thigh.position.y = -0.12
		leg_p.add_child(thigh)

		var calf := MeshInstance3D.new()
		calf.mesh = _cap(0.047, 0.24, 12)
		calf.material_override = skin_mat
		calf.position.y = -0.31
		leg_p.add_child(calf)

		# Sculpted rain boot shaft + flared glossy cuff + side buckle strap
		var boot_m := CylinderMesh.new()
		boot_m.top_radius = 0.060
		boot_m.bottom_radius = 0.055
		boot_m.height = 0.31
		boot_m.radial_segments = 14
		var boot := MeshInstance3D.new()
		boot.mesh = boot_m
		boot.material_override = boot_mat
		boot.position.y = -0.525
		leg_p.add_child(boot)

		var cuff_m := TorusMesh.new()
		cuff_m.inner_radius = 0.052
		cuff_m.outer_radius = 0.068
		cuff_m.rings = 16
		cuff_m.ring_segments = 8
		var cuff := MeshInstance3D.new()
		cuff.mesh = cuff_m
		cuff.material_override = boot_mat
		cuff.position.y = -0.372
		leg_p.add_child(cuff)

		var strap := MeshInstance3D.new()
		var strap_m := BoxMesh.new()
		strap_m.size = Vector3(0.018, 0.022, 0.055)
		strap.mesh = strap_m
		strap.material_override = leather_mat
		strap.position = Vector3((0.062 if side_i == 1 else -0.062), -0.40, 0.0)
		leg_p.add_child(strap)

		# Rounded sculpted toe cap & sole heel
		var foot := MeshInstance3D.new()
		foot.mesh = _cap(0.052, 0.19, 12)
		foot.material_override = boot_mat
		foot.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		foot.scale = Vector3(1.06, 1.0, 0.78)
		foot.position = Vector3(0.0, -0.68, -0.045)
		leg_p.add_child(foot)

		var sole := MeshInstance3D.new()
		sole.mesh = _cap(0.054, 0.20, 10)
		sole.material_override = sole_mat
		sole.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		sole.scale = Vector3(1.08, 1.0, 0.28)
		sole.position = Vector3(0.0, -0.725, -0.045)
		leg_p.add_child(sole)

	# --- Sculpted Torso, Belt, Vest & Rounded Daypack ---
	_torso.position = Vector3(0.0, 0.74, 0.0)
	_body_root.add_child(_torso)

	var hip := MeshInstance3D.new()
	hip.mesh = _cap(0.148, 0.26, 14)
	hip.material_override = shorts_mat
	hip.position.y = 0.05
	hip.scale = Vector3(1.12, 0.72, 0.78)
	_torso.add_child(hip)

	# Leather waist belt & brass buckle
	var belt_m := CylinderMesh.new()
	belt_m.top_radius = 0.155
	belt_m.bottom_radius = 0.158
	belt_m.height = 0.036
	belt_m.radial_segments = 16
	var belt := MeshInstance3D.new()
	belt.mesh = belt_m
	belt.material_override = leather_mat
	belt.position.y = 0.125
	belt.scale = Vector3(1.14, 1.0, 0.80)
	_torso.add_child(belt)

	var buckle_m := BoxMesh.new()
	buckle_m.size = Vector3(0.048, 0.042, 0.018)
	var buckle := MeshInstance3D.new()
	buckle.mesh = buckle_m
	buckle.material_override = brass_mat
	buckle.position = Vector3(0.0, 0.125, -0.128)
	_torso.add_child(buckle)

	var shirt := MeshInstance3D.new()
	shirt.mesh = _cap(0.138, 0.44, 14)
	shirt.material_override = shirt_mat
	shirt.position.y = 0.305
	shirt.scale = Vector3(1.18, 1.0, 0.76)
	_torso.add_child(shirt)

	var vest_m := CylinderMesh.new()
	vest_m.top_radius = 0.148
	vest_m.bottom_radius = 0.158
	vest_m.height = 0.31
	vest_m.radial_segments = 14
	var vest := MeshInstance3D.new()
	vest.mesh = vest_m
	vest.material_override = vest_mat
	vest.position = Vector3(0.0, 0.285, 0.005)
	vest.scale = Vector3(1.18, 1.0, 0.80)
	_torso.add_child(vest)

	# Vest front pockets & brass snap buttons
	for px: float in [-0.088, 0.088]:
		var pk := MeshInstance3D.new()
		var pk_m := BoxMesh.new()
		pk_m.size = Vector3(0.068, 0.072, 0.024)
		pk.mesh = pk_m
		pk.material_override = pocket_mat
		pk.position = Vector3(px, 0.23, -0.118)
		_torso.add_child(pk)

		var btn := MeshInstance3D.new()
		btn.mesh = _sphere(0.008, 0.016, 6, 4)
		btn.material_override = brass_mat
		btn.position = Vector3(px, 0.252, -0.132)
		_torso.add_child(btn)

	# Rounded capsule-contoured canvas daypack + curved flap + rolled bedroll + straps
	var pack := MeshInstance3D.new()
	pack.mesh = _cap(0.095, 0.29, 12)
	pack.material_override = pack_mat
	pack.scale = Vector3(1.30, 1.0, 0.66)
	pack.position = Vector3(0.0, 0.30, 0.152)
	_torso.add_child(pack)

	var flap := MeshInstance3D.new()
	flap.mesh = _cap(0.088, 0.24, 12)
	flap.material_override = pocket_mat
	flap.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	flap.scale = Vector3(0.65, 1.0, 0.72)
	flap.position = Vector3(0.0, 0.39, 0.156)
	_torso.add_child(flap)

	var p_buckle := MeshInstance3D.new()
	var pb_m := BoxMesh.new()
	pb_m.size = Vector3(0.036, 0.028, 0.016)
	p_buckle.mesh = pb_m
	p_buckle.material_override = brass_mat
	p_buckle.position = Vector3(0.0, 0.34, 0.214)
	_torso.add_child(p_buckle)

	var roll := MeshInstance3D.new()
	var roll_m := CylinderMesh.new()
	roll_m.top_radius = 0.044
	roll_m.bottom_radius = 0.044
	roll_m.height = 0.27
	roll_m.radial_segments = 10
	roll.mesh = roll_m
	roll.material_override = roll_mat
	roll.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	roll.position = Vector3(0.0, 0.165, 0.168)
	_torso.add_child(roll)

	for sx_s: float in [-0.088, 0.088]:
		var strap := MeshInstance3D.new()
		var st_m := BoxMesh.new()
		st_m.size = Vector3(0.030, 0.29, 0.024)
		strap.mesh = st_m
		strap.material_override = leather_mat
		strap.position = Vector3(sx_s, 0.31, -0.118)
		_torso.add_child(strap)

	# Solid neck + snug mint-teal collar scarf
	var neck := MeshInstance3D.new()
	neck.mesh = _cap(0.050, 0.12, 10)
	neck.material_override = skin_mat
	neck.position.y = 0.50
	_torso.add_child(neck)

	var scarf_m := TorusMesh.new()
	scarf_m.inner_radius = 0.058
	scarf_m.outer_radius = 0.088
	scarf_m.rings = 16
	scarf_m.ring_segments = 8
	var scarf := MeshInstance3D.new()
	scarf.mesh = scarf_m
	scarf.material_override = ribbon_mat
	scarf.position.y = 0.478
	_torso.add_child(scarf)

	# --- Sculpted Head, Hair Bangs, Glossy Eyes & Wavy Straw Sun Hat ---
	_head.position = Vector3(0.0, 0.515, 0.0)
	_torso.add_child(_head)

	var head_mi := MeshInstance3D.new()
	head_mi.mesh = _sphere(0.132, 0.260, 16, 10)
	head_mi.material_override = skin_mat
	head_mi.position.y = 0.135
	_head.add_child(head_mi)

	var hair_mi := MeshInstance3D.new()
	hair_mi.mesh = _sphere(0.140, 0.242, 14, 9)
	hair_mi.material_override = hair_mat
	hair_mi.position = Vector3(0.0, 0.165, 0.024)
	_head.add_child(hair_mi)

	# Side hair locks framing face
	for sx_h: float in [-0.115, 0.115]:
		var lock := MeshInstance3D.new()
		lock.mesh = _cap(0.036, 0.13, 8)
		lock.material_override = hair_mat
		lock.position = Vector3(sx_h, 0.115, -0.02)
		lock.rotation.z = sx_h * 1.4
		_head.add_child(lock)

	# Expressive glossy eyes w/ white catchlights + warm blush
	for ex: float in [-0.048, 0.048]:
		var eye := MeshInstance3D.new()
		eye.mesh = _sphere(0.017, 0.036, 10, 6)
		eye.material_override = eye_mat
		eye.position = Vector3(ex, 0.132, -0.118)
		_head.add_child(eye)

		var glint := MeshInstance3D.new()
		glint.mesh = _sphere(0.006, 0.012, 6, 4)
		glint.material_override = glint_mat
		glint.position = Vector3(ex + 0.005, 0.139, -0.134)
		_head.add_child(glint)

	for bx: float in [-0.072, 0.072]:
		var bl := MeshInstance3D.new()
		bl.mesh = _sphere(0.022, 0.018, 8, 5)
		bl.material_override = blush_mat
		bl.position = Vector3(bx, 0.105, -0.106)
		bl.scale = Vector3(1.15, 0.72, 0.55)
		_head.add_child(bl)

	# Sculpted wavy straw sun hat + domed crown + mint bow + fluttering ribbon tails
	var brim := MeshInstance3D.new()
	brim.mesh = _build_wavy_straw_hat()
	brim.material_override = hat_mat
	brim.position = Vector3(0.0, 0.228, 0.0)
	brim.rotation.x = -0.04
	_head.add_child(brim)

	var crown := MeshInstance3D.new()
	crown.mesh = _sphere(0.156, 0.22, 16, 10)
	crown.material_override = hat_mat
	crown.scale = Vector3(1.0, 0.88, 1.04)
	crown.position = Vector3(0.0, 0.258, 0.005)
	crown.rotation.x = -0.04
	_head.add_child(crown)

	var band_m := CylinderMesh.new()
	band_m.top_radius = 0.156
	band_m.bottom_radius = 0.162
	band_m.height = 0.030
	band_m.radial_segments = 18
	var band := MeshInstance3D.new()
	band.mesh = band_m
	band.material_override = ribbon_mat
	band.position = Vector3(0.0, 0.242, 0.004)
	band.rotation.x = -0.04
	_head.add_child(band)

	# Bow knot behind crown
	var bow := MeshInstance3D.new()
	bow.mesh = _sphere(0.026, 0.042, 8, 6)
	bow.material_override = ribbon_mat
	bow.scale = Vector3(1.4, 0.7, 0.7)
	bow.position = Vector3(0.0, 0.244, 0.162)
	_head.add_child(bow)

	_ribbon_tails.clear()
	for r_i in range(2):
		var tail_m := BoxMesh.new()
		tail_m.size = Vector3(0.026, 0.007, 0.21)
		var tail := MeshInstance3D.new()
		tail.mesh = tail_m
		tail.material_override = ribbon_mat
		var side := -0.032 if r_i == 0 else 0.032
		tail.position = Vector3(side, 0.236, 0.23)
		tail.rotation = Vector3(-0.34, side * 3.2, 0.0)
		_head.add_child(tail)
		_ribbon_tails.append(tail)

	# --- Smooth Capsule Arms + Flared Enamel Catch Bucket ---
	_left_arm.position = Vector3(-0.205, 0.445, 0.0)
	_torso.add_child(_left_arm)
	var l_cap := MeshInstance3D.new()
	l_cap.mesh = _sphere(0.050, 0.100, 10, 6)
	l_cap.material_override = shirt_mat
	_left_arm.add_child(l_cap)

	var l_arm := MeshInstance3D.new()
	l_arm.mesh = _cap(0.040, 0.36, 10)
	l_arm.material_override = shirt_mat
	l_arm.position = Vector3(-0.04, -0.16, -0.02)
	l_arm.rotation.z = -0.18
	_left_arm.add_child(l_arm)

	var l_hand := MeshInstance3D.new()
	l_hand.mesh = _sphere(0.037, 0.074, 10, 6)
	l_hand.material_override = skin_mat
	l_hand.position = Vector3(-0.072, -0.325, -0.03)
	_left_arm.add_child(l_hand)

	_bucket_root.position = Vector3(-0.075, -0.44, -0.03)
	_left_arm.add_child(_bucket_root)
	_build_bucket(enamel_mat, rim_mat, leather_mat)

	_right_shoulder.position = Vector3(0.205, 0.445, 0.0)
	_torso.add_child(_right_shoulder)
	var r_cap := MeshInstance3D.new()
	r_cap.mesh = _sphere(0.050, 0.100, 10, 6)
	r_cap.material_override = shirt_mat
	_right_shoulder.add_child(r_cap)
	_right_shoulder.add_child(_right_upper)

	var r_arm := MeshInstance3D.new()
	r_arm.mesh = _cap(0.040, 0.42, 10)
	r_arm.material_override = shirt_mat
	r_arm.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	r_arm.position = Vector3(0.0, 0.0, -0.21)
	_right_upper.add_child(r_arm)

	_right_hand.position = Vector3(0.0, 0.0, -0.42)
	_right_upper.add_child(_right_hand)
	var r_hand := MeshInstance3D.new()
	r_hand.mesh = _sphere(0.039, 0.078, 10, 6)
	r_hand.material_override = skin_mat
	_right_hand.add_child(r_hand)


func _build_bucket(enamel_mat: StandardMaterial3D, rim_mat: StandardMaterial3D, wood_mat: StandardMaterial3D) -> void:
	var body_m := CylinderMesh.new()
	body_m.top_radius = 0.122
	body_m.bottom_radius = 0.092
	body_m.height = 0.24
	body_m.radial_segments = 18
	var body := MeshInstance3D.new()
	body.mesh = body_m
	body.material_override = enamel_mat
	body.position.y = -0.10
	_bucket_root.add_child(body)

	var rim_m := TorusMesh.new()
	rim_m.inner_radius = 0.114
	rim_m.outer_radius = 0.129
	rim_m.rings = 18
	rim_m.ring_segments = 8
	var rim := MeshInstance3D.new()
	rim.mesh = rim_m
	rim.material_override = rim_mat
	rim.position.y = 0.018
	_bucket_root.add_child(rim)

	var bail_m := TorusMesh.new()
	bail_m.inner_radius = 0.120
	bail_m.outer_radius = 0.128
	bail_m.rings = 18
	bail_m.ring_segments = 6
	var bail := MeshInstance3D.new()
	bail.mesh = bail_m
	bail.material_override = rim_mat
	bail.rotation.z = PI * 0.5
	bail.position.y = 0.018
	_bucket_root.add_child(bail)

	# Turned wooden grip sleeve on top of bucket handle
	var grip_m := CylinderMesh.new()
	grip_m.top_radius = 0.012
	grip_m.bottom_radius = 0.012
	grip_m.height = 0.068
	var grip := MeshInstance3D.new()
	grip.mesh = grip_m
	grip.material_override = wood_mat
	grip.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	grip.position.y = 0.142
	_bucket_root.add_child(grip)

	var water_m := CylinderMesh.new()
	water_m.top_radius = 0.110
	water_m.bottom_radius = 0.106
	water_m.height = 0.01
	water_m.radial_segments = 16
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.24, 0.76, 0.80, 0.86)
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.roughness = 0.10
	var water_disc := MeshInstance3D.new()
	water_disc.mesh = water_m
	water_disc.material_override = water_mat
	water_disc.position.y = -0.015
	_bucket_root.add_child(water_disc)

	_bucket_fish.clear()
	var fish_cols: Array[Color] = [Color("ff8b4f"), Color("4fc6e8"), Color("f5d25c"), Color("e86b72"), Color("8fe0b5")]
	var fm := _sphere(0.018, 0.022, 6, 4)
	for i in range(5):
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = fish_cols[i]
		fmat.roughness = 0.42
		var fmi := MeshInstance3D.new()
		fmi.mesh = fm
		fmi.material_override = fmat
		fmi.scale = Vector3(0.7, 0.65, 2.2)
		fmi.visible = false
		_bucket_root.add_child(fmi)
		_bucket_fish.append(fmi)


func get_hand_world_pos() -> Vector3:
	return _right_hand.global_position


func get_rod_mount_transform() -> Transform3D:
	return _right_hand.global_transform


func set_catch_count(total: int) -> void:
	_catch_count = total
	for i in range(_bucket_fish.size()):
		_bucket_fish[i].visible = i < total


func set_detailed(value: bool) -> void:
	_detailed = value
	for m in _all_mats:
		m.roughness = clampf(m.roughness, 0.20, 0.92)


func step(dt: float, move_vel: Vector3, aim_world: Vector3, net_state: int, celebratory: bool) -> void:
	_clock += dt
	var speed := Vector2(move_vel.x, move_vel.z).length()
	var moving := speed > 0.08
	var aim_dir := Vector2(aim_world.x - global_position.x, aim_world.z - global_position.z)
	var aim_yaw := atan2(-aim_dir.x, -aim_dir.y) if aim_dir.length_squared() > 0.01 else _body_yaw
	var move_yaw := atan2(-move_vel.x, -move_vel.z) if moving else aim_yaw
	var target_yaw := lerp_angle(move_yaw, aim_yaw, 0.42 if moving else 0.85)
	_body_yaw = lerp_angle(_body_yaw, target_yaw, clampf(dt * 8.0, 0.0, 1.0))
	_body_root.rotation.y = _body_yaw

	if moving:
		_walk_phase += dt * clampf(speed * 3.8, 4.5, 9.0)
		var swing := sin(_walk_phase) * 0.46
		_left_leg.rotation.x = swing
		_right_leg.rotation.x = -swing
		_body_root.position.y = absf(sin(_walk_phase)) * 0.042
		var cur_step := int(floor(_walk_phase / PI))
		if cur_step != _step_trigger:
			_step_trigger = cur_step
			footstep_splash.emit(global_position)
	else:
		_left_leg.rotation.x = lerpf(_left_leg.rotation.x, 0.0, clampf(dt * 10.0, 0.0, 1.0))
		_right_leg.rotation.x = lerpf(_right_leg.rotation.x, 0.0, clampf(dt * 10.0, 0.0, 1.0))
		_body_root.position.y = lerpf(_body_root.position.y, sin(_clock * 2.2) * 0.008, clampf(dt * 8.0, 0.0, 1.0))

	var target_pitch := -0.05
	var target_twist := 0.0
	var hop := 0.0
	if net_state == 1:
		target_pitch = -0.24; target_twist = -0.18
	elif net_state == 2:
		target_pitch = -0.16; target_twist = 0.24
	elif net_state == 3:
		target_pitch = 0.04 if celebratory else -0.04; target_twist = 0.08
		if celebratory:
			hop = absf(sin(_clock * 12.0)) * 0.035

	_torso.rotation.x = lerpf(_torso.rotation.x, target_pitch, clampf(dt * 10.0, 0.0, 1.0))
	_torso.rotation.y = lerpf(_torso.rotation.y, target_twist, clampf(dt * 10.0, 0.0, 1.0))
	_torso.position.y = lerpf(_torso.position.y, 0.74 + hop, clampf(dt * 12.0, 0.0, 1.0))
	_head.rotation.x = lerpf(_head.rotation.x, 0.14 if net_state == 1 else 0.08, clampf(dt * 8.0, 0.0, 1.0))
	_head.rotation.z = sin(_clock * 1.4) * 0.02

	for i in range(_ribbon_tails.size()):
		var t := _ribbon_tails[i]
		var wave := sin(_clock * 5.2 + float(i) * 1.4 + speed * 2.0) * 0.14
		t.rotation.x = -0.32 + wave * 0.6 - speed * 0.08
		t.rotation.y = (-0.12 if i == 0 else 0.12) + wave

	_left_arm.rotation.x = lerpf(_left_arm.rotation.x, sin(_walk_phase) * 0.08 if moving else 0.0, clampf(dt * 8.0, 0.0, 1.0))
	_bucket_root.rotation.z = sin(_clock * 2.6) * 0.04
	for i in range(_bucket_fish.size()):
		if _bucket_fish[i].visible:
			var a := _clock * (1.8 + float(i) * 0.35) + float(i) * 1.25
			var r := 0.032 + 0.022 * float(i % 2)
			_bucket_fish[i].position = Vector3(cos(a) * r, -0.004 + sin(a * 2.0) * 0.004, sin(a) * r)
			_bucket_fish[i].rotation.y = -a

	var shoulder_wp := _right_shoulder.global_position
	var to_aim := aim_world - shoulder_wp
	var aim_dist := to_aim.length()
	if aim_dist > 0.05:
		var grip_dir := to_aim / aim_dist
		var grip_target := shoulder_wp + grip_dir * minf(0.42, aim_dist * 0.52)
		grip_target.y = maxf(shoulder_wp.y - 0.18, minf(shoulder_wp.y + 0.22, grip_target.y + (0.14 if net_state == 3 else 0.02)))
		_right_upper.look_at(grip_target, Vector3.UP)


func step_fishing(dt: float, move_vel: Vector3, aim_world: Vector3, rod_state: int, charge_ratio: float, steer_x: float, tension: float, celebratory: bool) -> void:
	_clock += dt
	var speed := Vector2(move_vel.x, move_vel.z).length()
	var moving := speed > 0.08
	var aim_dir := Vector2(aim_world.x - global_position.x, aim_world.z - global_position.z)
	var aim_yaw := atan2(-aim_dir.x, -aim_dir.y) if aim_dir.length_squared() > 0.01 else _body_yaw
	var move_yaw := atan2(-move_vel.x, -move_vel.z) if moving else aim_yaw
	var target_yaw := lerp_angle(move_yaw, aim_yaw, 0.72 if moving else 0.96)
	_body_yaw = lerp_angle(_body_yaw, target_yaw, clampf(dt * 8.0, 0.0, 1.0))
	_body_root.rotation.y = _body_yaw

	if moving:
		_walk_phase += dt * clampf(speed * 3.8, 4.2, 8.6)
		var swing := sin(_walk_phase) * 0.42
		_left_leg.rotation.x = swing
		_right_leg.rotation.x = -swing
		_body_root.position.y = absf(sin(_walk_phase)) * 0.036
		var cur_step := int(floor(_walk_phase / PI))
		if cur_step != _step_trigger:
			_step_trigger = cur_step
			footstep_splash.emit(global_position)
	else:
		var brace := 0.14 if rod_state == 6 else 0.0
		_left_leg.rotation.x = lerpf(_left_leg.rotation.x, -brace, clampf(dt * 10.0, 0.0, 1.0))
		_right_leg.rotation.x = lerpf(_right_leg.rotation.x, brace, clampf(dt * 10.0, 0.0, 1.0))
		_body_root.position.y = lerpf(_body_root.position.y, sin(_clock * 2.2) * 0.008, clampf(dt * 8.0, 0.0, 1.0))

	var target_pitch := -0.02
	var target_twist := 0.0
	var hop := 0.0
	var arm_pitch := 0.24
	var arm_yaw := 0.0
	if rod_state == 1:
		target_pitch = lerpf(0.02, 0.22, charge_ratio)
		target_twist = -0.22 * charge_ratio
		arm_pitch = lerpf(0.32, 1.15, charge_ratio)
	elif rod_state == 2:
		target_pitch = -0.22; target_twist = 0.22; arm_pitch = -0.10
	elif rod_state == 5:
		target_pitch = -0.14; arm_pitch = 0.18
	elif rod_state == 6:
		target_pitch = lerpf(0.08, 0.34, tension)
		target_twist = -steer_x * 0.45
		arm_pitch = lerpf(0.45, 0.72, tension)
		arm_yaw = -steer_x * 0.48
	elif rod_state == 7:
		target_pitch = 0.08; arm_pitch = 0.85
		if celebratory:
			hop = absf(sin(_clock * 12.0)) * 0.036

	_torso.rotation.x = lerpf(_torso.rotation.x, target_pitch, clampf(dt * 10.0, 0.0, 1.0))
	_torso.rotation.y = lerpf(_torso.rotation.y, target_twist, clampf(dt * 10.0, 0.0, 1.0))
	_torso.position.y = lerpf(_torso.position.y, 0.74 + hop, clampf(dt * 12.0, 0.0, 1.0))
	_head.rotation.x = lerpf(_head.rotation.x, -target_pitch * 0.5 + 0.06, clampf(dt * 8.0, 0.0, 1.0))
	_head.rotation.z = sin(_clock * 1.4) * 0.02

	for i in range(_ribbon_tails.size()):
		var t := _ribbon_tails[i]
		var wave := sin(_clock * 5.2 + float(i) * 1.4 + speed * 2.0) * 0.14
		t.rotation.x = -0.32 + wave * 0.6 - speed * 0.08
		t.rotation.y = (-0.12 if i == 0 else 0.12) + wave

	var left_bal := -0.32 if rod_state == 6 else (sin(_walk_phase) * 0.08 if moving else 0.0)
	_left_arm.rotation.x = lerpf(_left_arm.rotation.x, left_bal, clampf(dt * 8.0, 0.0, 1.0))
	_bucket_root.rotation.x = lerpf(_bucket_root.rotation.x, -left_bal * 0.85, clampf(dt * 10.0, 0.0, 1.0))
	_bucket_root.rotation.z = sin(_clock * 2.6) * 0.04
	for i in range(_bucket_fish.size()):
		if _bucket_fish[i].visible:
			var a := _clock * (1.8 + float(i) * 0.35) + float(i) * 1.25
			var r := 0.032 + 0.022 * float(i % 2)
			_bucket_fish[i].position = Vector3(cos(a) * r, -0.004 + sin(a * 2.0) * 0.004, sin(a) * r)
			_bucket_fish[i].rotation.y = -a

	_right_upper.rotation = Vector3(
		lerpf(_right_upper.rotation.x, arm_pitch, clampf(dt * 12.0, 0.0, 1.0)),
		lerpf(_right_upper.rotation.y, arm_yaw, clampf(dt * 12.0, 0.0, 1.0)),
		lerpf(_right_upper.rotation.z, 0.0, clampf(dt * 12.0, 0.0, 1.0))
	)
