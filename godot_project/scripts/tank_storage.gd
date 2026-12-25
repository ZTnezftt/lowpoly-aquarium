extends RefCounted

# Persistent full-tank save/load manager using lossless JSON Variant encoding.
# Stores tank mode, dimensions, sculpted sand heights, filter & lighting mood,
# selected food, tidal state, preset transforms/visibility, placed objects
# (with full 3D pos/rot/scale + StoneContact y_offset + Template params),
# and extra released stock counts.

const Template = preload("res://scripts/scenery_template.gd")
const Contact = preload("res://scripts/stone_contact.gd")

const DEFAULT_PATH := "user://saved_tank.json"
const FORMAT_VERSION := 2


static func has_save(path: String = DEFAULT_PATH) -> bool:
	return FileAccess.file_exists(path)


static func delete_save(path: String = DEFAULT_PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


static func _encode_val(v: Variant) -> Variant:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_FLOAT, TYPE_STRING:
			return v
		TYPE_INT:
			return {"__t": "i", "v": v}
		TYPE_VECTOR2:
			var v2: Vector2 = v
			return {"__t": "v2", "x": v2.x, "y": v2.y}
		TYPE_VECTOR2I:
			var v2i: Vector2i = v
			return {"__t": "v2i", "x": v2i.x, "y": v2i.y}
		TYPE_VECTOR3:
			var v3: Vector3 = v
			return {"__t": "v3", "x": v3.x, "y": v3.y, "z": v3.z}
		TYPE_VECTOR4:
			var v4: Vector4 = v
			return {"__t": "v4", "x": v4.x, "y": v4.y, "z": v4.z, "w": v4.w}
		TYPE_COLOR:
			var c: Color = v
			return {"__t": "col", "r": c.r, "g": c.g, "b": c.b, "a": c.a}
		TYPE_PACKED_VECTOR3_ARRAY:
			var pv3: PackedVector3Array = v
			var arr: Array = []
			for pt: Vector3 in pv3:
				arr.append([pt.x, pt.y, pt.z])
			return {"__t": "pv3", "a": arr}
		TYPE_PACKED_INT32_ARRAY:
			var pi: PackedInt32Array = v
			var arr: Array = []
			for val: int in pi:
				arr.append(val)
			return {"__t": "pi32", "a": arr}
		TYPE_PACKED_FLOAT32_ARRAY:
			var pf: PackedFloat32Array = v
			var arr: Array = []
			for val: float in pf:
				arr.append(val)
			return {"__t": "pf32", "a": arr}
		TYPE_ARRAY:
			var out: Array = []
			for item: Variant in (v as Array):
				out.append(_encode_val(item))
			return out
		TYPE_DICTIONARY:
			var pairs: Array = []
			var d: Dictionary = v
			for k: Variant in d:
				pairs.append([_encode_val(k), _encode_val(d[k])])
			return {"__t": "dict", "p": pairs}
		_:
			return str(v)


static func _decode_val(v: Variant) -> Variant:
	if v is Dictionary:
		var d: Dictionary = v
		if d.has("__t"):
			var tag: String = String(d["__t"])
			match tag:
				"i":
					return int(d["v"])
				"v2":
					return Vector2(float(d["x"]), float(d["y"]))
				"v2i":
					return Vector2i(int(d["x"]), int(d["y"]))
				"v3":
					return Vector3(float(d["x"]), float(d["y"]), float(d["z"]))
				"v4":
					return Vector4(float(d["x"]), float(d["y"]), float(d["z"]), float(d["w"]))
				"col":
					return Color(float(d["r"]), float(d["g"]), float(d["b"]), float(d["a"]))
				"pv3":
					var pv3 := PackedVector3Array()
					for raw_pt: Variant in (d["a"] as Array):
						var pa: Array = raw_pt
						pv3.append(Vector3(float(pa[0]), float(pa[1]), float(pa[2])))
					return pv3
				"pi32":
					var pi := PackedInt32Array()
					for val: Variant in (d["a"] as Array):
						pi.append(int(val))
					return pi
				"pf32":
					var pf := PackedFloat32Array()
					for val: Variant in (d["a"] as Array):
						pf.append(float(val))
					return pf
				"dict":
					var out := {}
					for raw_pair: Variant in (d["p"] as Array):
						var pair: Array = raw_pair
						out[_decode_val(pair[0])] = _decode_val(pair[1])
					return out
		var plain := {}
		for k: Variant in d:
			plain[k] = _decode_val(d[k])
		return plain
	if v is Array:
		var out_arr: Array = []
		for item: Variant in (v as Array):
			out_arr.append(_decode_val(item))
		return out_arr
	return v


static func _find_contact(designer: Node3D, node: Node3D) -> Contact:
	for c: Contact in designer.surface.contacts:
		if c.node == node:
			return c
	return null


static func save_tank(world: Node3D, path: String = DEFAULT_PATH) -> bool:
	if world == null or world.designer == null:
		return false
	var d: Node3D = world.designer

	var heights_arr: Array = []
	for h: float in d.sand.sand_heights:
		heights_arr.append(snappedf(h, 0.0001))

	var presets_data: Array = []
	if d.tank_mode == 1:
		for i in range(d.preset_items.size()):
			var item: Node3D = d.preset_items[i]
			if not is_instance_valid(item):
				continue
			var contact := _find_contact(d, item)
			presets_data.append({
				"index": i,
				"visible": item.visible,
				"pos": [item.position.x, item.position.y, item.position.z],
				"rot": [item.rotation.x, item.rotation.y, item.rotation.z],
				"scale": [item.scale.x, item.scale.y, item.scale.z],
				"has_contact": contact != null,
				"y_offset": contact.y_offset if contact != null else 0.0,
			})

	var placed_data: Array = []
	for item: Node3D in d.placed_nodes:
		if not is_instance_valid(item):
			continue
		var tool_id: int = int(item.get_meta("tool", 2))
		var entry := {
			"tool": tool_id,
			"pos": [item.position.x, item.position.y, item.position.z],
			"rot": [item.rotation.x, item.rotation.y, item.rotation.z],
			"scale": [item.scale.x, item.scale.y, item.scale.z],
			"replaces_preset": bool(item.get_meta("replaces_preset", false)),
			"model_kind": String(item.get_meta("model_kind", "")),
			"y_offset": 0.0,
			"sink": d.sink,
			"bank": d.bank_strength,
		}
		if item.has_meta("template"):
			var tpl: Template = item.get_meta("template") as Template
			entry["template_params"] = _encode_val(tpl.parameters(tool_id))
			if tool_id == 1:
				entry["sink"] = tpl.rock_sink
				entry["bank"] = tpl.rock_bank
		if tool_id == 1:
			var c := _find_contact(d, item)
			if c != null:
				entry["y_offset"] = c.y_offset
				entry["sink"] = c.depth
				entry["bank"] = c.bank
		if item.has_meta("carpet_patches"):
			var cp_arr: Array = []
			for p in item.get_meta("carpet_patches"):
				var c2: Vector2 = p["pos"]
				cp_arr.append({"x": c2.x, "z": c2.y, "r": float(p["radius"]), "y": float(p.get("yaw", 0.0)), "s": int(p.get("seed", 1))})
			entry["carpet_patches"] = cp_arr
		placed_data.append(entry)

	var stock_counts: Dictionary = {}
	var all_ids: Array = []
	for sid: Variant in world.stock_specs:
		all_ids.append(String(sid))
	for cid: Variant in world.CRITTER_GROUPS:
		var c_str: String = String(cid)
		if not (c_str in all_ids):
			all_ids.append(c_str)
	for sid_v: Variant in all_ids:
		var sid: String = String(sid_v)
		var cur_n: int = int(world.stock_count(sid))
		if cur_n > 0:
			stock_counts[sid] = cur_n

	var data := {
		"version": FORMAT_VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"tank_mode": int(d.tank_mode),
		"sand_w": float(d.sand.sand_w),
		"sand_d": float(d.sand.sand_d),
		"tank_h": float(d.tank_h),
		"sand_nx": int(d.sand.nx),
		"sand_nz": int(d.sand.nz),
		"smooth_sand_shading": bool(d.smooth_sand_shading),
		"substrate_type": int(d.substrate_type),
		"sand_heights": heights_arr,
		"filter_mode": int(world.filter_sys.mode) if world.filter_sys else 0,
		"filter_flow_enabled": bool(world.filter_flow_enabled),
		"current_mood": int(world.current_mood),
		"selected_food_type": String(world.selected_food_type),
		"tidal_target_tide": float(world.tidal_tank.target_tide) if world.tidal_tank else 1.0,
		"tidal_auto_cycle": bool(world.tidal_tank.auto_cycle) if world.tidal_tank else false,
		"presets": presets_data,
		"placed": placed_data,
		"stock": stock_counts,
		"ray_active": bool(d.burrow.visible) if d.burrow else false,
	}

	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("TankStorage: failed to write %s" % path)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true


static func _arr_to_v3(a: Variant, fallback: Vector3) -> Vector3:
	if a is Array and (a as Array).size() >= 3:
		var arr: Array = a
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback


static func _apply_size_sliders(d: Node3D) -> void:
	if d.size_row != null:
		for ch: Node in d.size_row.get_children():
			if ch is HSlider:
				var sl := ch as HSlider
				if sl.name == "TankWidth":
					sl.set_value_no_signal(d.sand.sand_w)
				elif sl.name == "TankDepth":
					sl.set_value_no_signal(d.sand.sand_d)
				elif sl.name == "TankHeight":
					sl.set_value_no_signal(d.tank_h)
	if d.size_lbl != null:
		d.size_lbl.text = "缸内宽 × 进深 × 高  %.1f × %.1f × %.2f m" % [d.sand.sand_w, d.sand.sand_d, d.tank_h]


static func load_tank(world: Node3D, path: String = DEFAULT_PATH) -> bool:
	if world == null or world.designer == null or not FileAccess.file_exists(path):
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		push_error("TankStorage: invalid JSON in %s" % path)
		return false
	var data: Dictionary = parsed
	var save_ver: int = int(data.get("version", 0))
	if save_ver not in [1, FORMAT_VERSION]:
		push_error("TankStorage: unsupported save version in %s" % path)
		return false

	var prev_loading: bool = bool(world.get("_loading_save"))
	world._loading_save = true
	var d: Node3D = world.designer
	d._cancel_staged_placement(false)
	d._highlight(null)

	# 1. Switch tank mode first (this resets default scene/contacts cleanly)
	var mode: int = clampi(int(data.get("tank_mode", 0)), 0, 2)
	if mode == 0:
		d.start_blank_empty_scene()
	elif mode == 1:
		d.restore_default_scene()
	else:
		d.start_tidal_tank_scene()

	# 2. Restore dimensions & sculpted sand heightfield
	if mode != 2:
		d.sand.sand_w = float(data.get("sand_w", d.sand.sand_w))
		d.sand.sand_d = float(data.get("sand_d", d.sand.sand_d))
		d.tank_h = clampf(float(data.get("tank_h", d.tank_h)), 0.65, 1.65)
		d.smooth_sand_shading = bool(data.get("smooth_sand_shading", d.smooth_sand_shading))
		d.set_substrate_type(int(data.get("substrate_type", 0)))
		var saved_nx: int = int(data.get("sand_nx", d.sand.nx))
		var saved_nz: int = int(data.get("sand_nz", d.sand.nz))
		var raw_heights: Variant = data.get("sand_heights", [])
		if raw_heights is Array and (raw_heights as Array).size() == (saved_nx + 1) * (saved_nz + 1):
			d.sand.nx = saved_nx
			d.sand.nz = saved_nz
			var pf := PackedFloat32Array()
			for hv: Variant in (raw_heights as Array):
				pf.append(float(hv))
			d.sand.sand_heights = pf
		_apply_size_sliders(d)
		d._rebuild_footprint_grid()
		world._fit_tank_to_sand()
		world._update_camera_transform()
	elif world.tidal_tank != null:
		var t_tgt: float = clampf(float(data.get("tidal_target_tide", 1.0)), 0.0, 1.0)
		var t_auto: bool = bool(data.get("tidal_auto_cycle", false))
		world.tidal_tank.set_target_tide(t_tgt)
		world.tidal_tank.tide = t_tgt
		world.tidal_tank.auto_cycle = t_auto
		world.tidal_tank._apply_tide_visuals()
		if d.tide_auto_chk != null:
			d.tide_auto_chk.set_pressed_no_signal(t_auto)
		world._refresh_tide_buttons()

	# 3. Restore preset visibility/transforms (only meaningful in default preset mode)
	if mode == 1:
		var raw_presets: Variant = data.get("presets", [])
		if raw_presets is Array:
			for raw_p: Variant in (raw_presets as Array):
				if not (raw_p is Dictionary):
					continue
				var pd: Dictionary = raw_p
				var idx: int = int(pd.get("index", -1))
				if idx < 0 or idx >= d.preset_items.size():
					continue
				var item: Node3D = d.preset_items[idx]
				if not is_instance_valid(item):
					continue
				item.visible = bool(pd.get("visible", true))
				var p_pos := _arr_to_v3(pd.get("pos"), item.position)
				var p_rot := _arr_to_v3(pd.get("rot"), item.rotation)
				var p_scl := _arr_to_v3(pd.get("scale"), item.scale)
				var y_off: float = float(pd.get("y_offset", 0.0))
				item.position = p_pos
				item.basis = Basis.from_euler(p_rot).orthonormalized()
				item.scale = p_scl
				if int(item.get_meta("tool", 0)) == 1 and item.visible and item.has_meta("template") and bool(pd.get("has_contact", false)):
					var tpl: Template = item.get_meta("template") as Template
					var contact := Contact.new(tpl.generate(1), p_rot.y, p_scl)
					contact.node = item
					contact.depth = tpl.rock_sink
					contact.bank = tpl.rock_bank
					contact.y_offset = y_off
					contact.progress = 1.0
					d.surface.contacts.append(contact)

	# 4. Restore placed objects while backing up designer working state
	var bak_tool: int = d.current_tool
	var bak_template: Template = d.template.duplicate(true) as Template
	var bak_plant_idx: int = d.plant_idx
	var bak_plant_scale: float = d.plant_scale
	var bak_sink: float = d.sink
	var bak_bank: float = d.bank_strength
	var bak_fixed: bool = d.fixed_plant_angle

	var raw_placed: Variant = data.get("placed", [])
	if raw_placed is Array:
		for raw_entry: Variant in (raw_placed as Array):
			if not (raw_entry is Dictionary):
				continue
			var ed: Dictionary = raw_entry
			var tool_id: int = int(ed.get("tool", 1))
			var pos := _arr_to_v3(ed.get("pos"), Vector3.ZERO)
			var rot := _arr_to_v3(ed.get("rot"), Vector3.ZERO)
			var scl := _arr_to_v3(ed.get("scale"), Vector3.ONE)
			var y_off: float = float(ed.get("y_offset", 0.0))
			var sink_v: float = float(ed.get("sink", 0.30))
			var bank_v: float = float(ed.get("bank", 0.75))

			var tpl := Template.new()
			if ed.has("template_params"):
				var dec_params: Variant = _decode_val(ed["template_params"])
				if dec_params is Dictionary:
					var dp: Dictionary = dec_params
					for k: Variant in dp:
						tpl.set(String(k), dp[k])

			d.template = tpl
			d.current_tool = tool_id
			d.sink = sink_v
			d.bank_strength = bank_v
			d.plant_idx = clampi(tpl.plant_index, 0, d.PLANT_ASSETS.size() - 1)
			d.plant_scale = tpl.plant_scale
			d.fixed_plant_angle = true

			var before_count: int = d.placed_nodes.size()
			if ed.has("carpet_patches") and ed["carpet_patches"] is Array:
				var restored_patches: Array = []
				for raw_p: Variant in (ed["carpet_patches"] as Array):
					if raw_p is Dictionary:
						var pd: Dictionary = raw_p
						restored_patches.append({
							"pos": Vector2(float(pd.get("x", 0.0)), float(pd.get("z", 0.0))),
							"radius": float(pd.get("r", 0.175)),
							"yaw": float(pd.get("y", 0.0)),
							"seed": int(pd.get("s", 1)),
						})
				d._restore_carpet_group(restored_patches, d.plant_idx)
				continue
			if tool_id in [1, 2]:
				d._place_template(pos)
			elif tool_id == 3:
				d._spawn_plant_asset(pos)
			else:
				continue

			if d.placed_nodes.size() <= before_count:
				continue
			var node: Node3D = d.placed_nodes.back()
			node.position = pos
			node.basis = Basis.from_euler(rot).orthonormalized()
			node.scale = scl
			if bool(ed.get("replaces_preset", false)):
				node.set_meta("replaces_preset", true)
			if tool_id == 1:
				var c := _find_contact(d, node)
				if c != null:
					c.rebuild_profile((node as MeshInstance3D).mesh, rot.y, scl)
					c.depth = sink_v
					c.bank = bank_v
					c.y_offset = y_off
					c.progress = 1.0

	# Restore designer working state
	d.current_tool = bak_tool
	d.template = bak_template
	d.plant_idx = bak_plant_idx
	d.plant_scale = bak_plant_scale
	d.sink = bak_sink
	d.bank_strength = bak_bank
	d.fixed_plant_angle = bak_fixed
	d.ghost_built_key = ""

	# 5. Rebuild geometry, styles, UI list, and hardscape obstacles
	d._rebuild_sand_geometry()
	world._apply_style(world.styles.detailed)
	d._relist()
	world._refresh_obstacles()

	# 6. Restore filter, lighting mood, and selected food
	var fmode: int = clampi(int(data.get("filter_mode", 0)), 0, 2)
	d.set_filter_mode(fmode)
	world.filter_flow_enabled = bool(data.get("filter_flow_enabled", true))
	world._sync_filter_params()
	var mood_idx: int = clampi(int(data.get("current_mood", 0)), 0, 2)
	world._apply_mood(mood_idx)
	var saved_food: String = String(data.get("selected_food_type", "general_pellet"))
	if world.FoodCatalog.has_food(saved_food):
		world.selected_food_type = saved_food
		if world.food_selector != null:
			for fi in range(world.food_selector.item_count):
				if String(world.food_selector.get_item_metadata(fi)) == saved_food:
					world.food_selector.select(fi)
					break

	# 7. Restore exact stock counts (v2) or additive extra_stock (v1 fallback)
	if data.has("stock") and (data["stock"] is Dictionary):
		world.clear_all_livestock()
		var stock_dict: Dictionary = data["stock"]
		for sid_v: Variant in stock_dict:
			var sid: String = String(sid_v)
			var want_n: int = maxi(0, int(stock_dict[sid_v]))
			if want_n > 0:
				world.release_fish(sid, want_n)
		if bool(data.get("ray_active", false)) and mode != 2 and not d.burrow.visible:
			d.demo_burrow()
	else:
		var raw_stock: Variant = data.get("extra_stock", {})
		if raw_stock is Dictionary:
			var initial_stock: Dictionary = world._initial_stock if world.get("_initial_stock") != null else {}
			for sid_v: Variant in (raw_stock as Dictionary):
				var sid: String = String(sid_v)
				var extra_n: int = maxi(0, int((raw_stock as Dictionary)[sid_v]))
				var want: int = int(initial_stock.get(sid, 0)) + extra_n
				var cur: int = int(world.stock_count(sid))
				if want > cur:
					world.release_fish(sid, want - cur)
		if bool(data.get("ray_active", false)) and mode != 2 and not d.burrow.visible:
			d.demo_burrow()

	world._refresh_school_description()
	world._apply_mood(world.current_mood)
	world._loading_save = prev_loading
	return true
