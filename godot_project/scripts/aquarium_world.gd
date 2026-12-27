extends Node3D

# =============================================================================
# 琉璃生态缸 · Stylized Low-Poly Aquarium (Godot 4.8 Forward+)
# - Schooling fish and individual patrols
# - Stylized Animated Water Surface + Dancing Caustics + God-Ray Shafts + Rimless Glass
# - Interactive Orbit Camera, 3 Lighting Moods (1/2/3), Fish Feeding (Space)
# =============================================================================

const DEFAULT_HALF := Vector2(1.60, .85)
var table_half := Vector2(2.37,1.32)
var tank_half_x := DEFAULT_HALF.x
var tank_half_z := DEFAULT_HALF.y
var panes_mesh: Array[MeshInstance3D] = []
var rims_mesh: Array[MeshInstance3D] = []
var tank_slab := BoxMesh.new()
var volume_box := BoxMesh.new()
var water_mi_node: MeshInstance3D
var led_mi_node: MeshInstance3D
var lamp: Node3D
var lamp_strip := BoxMesh.new()
var filter_parts: Array[Node3D] = []
var lily_offset := Vector3.ZERO
const GLASS_THICKNESS := 0.028
const DEFAULT_HEIGHT := 1.45
var tank_height := DEFAULT_HEIGHT
var water_level := 1.32

const DEFAULT_FLOW := Vector3(-1.20, 1.21, -0.16)
var flow_origin := DEFAULT_FLOW
const FLOW_DIR := Vector3(0.982, -0.059, 0.177)

var shader_water: Shader
var shader_glass: Shader
var shader_caustics: Shader
const Collection = preload("res://scripts/fish_collection.gd")
var styles := preload("res://scripts/model_styles.gd").new()
var room_models: Array[Node] = []
var equipment: Array[Node] = []
var water_grid := PlaneMesh.new()
var school_description: String
var shader_fish: Shader
var shader_lily_pipe: Shader
var shader_bubble: Shader
var mm_airstone: MultiMesh
var mm_jet: MultiMesh

var cam_pivot: Node3D
var camera: Camera3D
var cam_yaw := -0.34
var cam_pitch := -0.155
var cam_dist := 5.95
var cam_target := Vector3(0.20, 0.52, -0.10)
var is_dragging := false
var focus := preload("res://scripts/creature_focus.gd").new()
var last_mouse := Vector2.ZERO

var sun_light: DirectionalLight3D
var rim_light: DirectionalLight3D
var room_fill: OmniLight3D
var room_fill_south: OmniLight3D
var spot_l: SpotLight3D
var spot_r: SpotLight3D
var bounce_light: OmniLight3D
var world_env: WorldEnvironment
var water_fog_vol: FogVolume
var water_fog_mat: FogMaterial
var water_mat: ShaderMaterial
var glass_pane_mat: ShaderMaterial
var glass_edge_mat: ShaderMaterial
var pipe_glass_mat: ShaderMaterial
var volume_mat: StandardMaterial3D
var caustics_mats: Array[ShaderMaterial] = []
var synced_flow_materials := 0
var _last_flow_dir := Vector3.ZERO
var _last_flow_strength := -1.0
var showroom: Control
var creek: Control
var ocean: Control
var home_toast_panel: PanelContainer
var home_toast_lbl: Label
var _home_toast_t := 0.0
var stock_specs := {}
var fish_mats: Array[ShaderMaterial] = []
var _fish_mat_cache: Dictionary = {}
var led_strip_mat: StandardMaterial3D
var lamp_glow_mat: StandardMaterial3D
var sky_backdrop_mat: ShaderMaterial
var shaft_mat := ShaderMaterial.new()
var table_mat := ShaderMaterial.new()
var window_light: SpotLight3D
var east_window_light: SpotLight3D
var room_root: Node3D
var filter_flow_enabled := true
var filter_btn: Button
var generator_btn: Button
var design_btn: Button
const Designer = preload("res://scripts/aquascape_designer.gd")
const TidalTank = preload("res://scripts/tidal_tank.gd")
const FishAI = preload("res://scripts/fish_ai.gd")
const FreshwaterPack = preload("res://scripts/freshwater_fish_pack.gd")
const MarinePack = preload("res://scripts/marine_fish_pack.gd")
const ShrimpColony = preload("res://scripts/shrimp_colony.gd")
const CrabColony = preload("res://scripts/crab_colony.gd")
const BottomCritters = preload("res://scripts/bottom_critters.gd")
const WallAlgae = preload("res://scripts/wall_algae.gd")
const FilterSystem = preload("res://scripts/filter_system.gd")
const EXOTIC_PATH := "res://scripts/exotic_fauna_pack.gd"
# Loaded at runtime so the tank still starts while the exotic pack is absent.
var ExoticFaunaPack: Script = load(EXOTIC_PATH) if ResourceLoader.exists(EXOTIC_PATH) else null
const Species = preload("res://scripts/ai/species.gd")
const FoodCatalog = preload("res://scripts/ai/food_catalog.gd")
const TankStorage = preload("res://scripts/tank_storage.gd")
const UITheme = preload("res://scripts/ui/ui_theme.gd")
const StudioDock = preload("res://scripts/ui/studio_dock.gd")
const CreekForaging = preload("res://scripts/creek/creek_foraging.gd")
const OceanWorld = preload("res://scripts/ocean/ocean_world.gd")
const CRITTER_GROUPS = Species.CRITTER_GROUPS
const CRITTER_LIMITS = Species.CRITTER_LIMITS
var habitat := preload("res://scripts/ai/habitat.gd").new(self)
var nav_cache := preload("res://scripts/ai/tidal_routes.gd").new()
var food_registry := preload("res://scripts/ai/food_registry.gd").new()
var selected_food_type := "general_pellet"
var food_selector: OptionButton
var save_nav_btn: Button
var _initial_stock: Dictionary = {}
var _loading_save := false
var _is_main_app := false
var designer: Designer
var tidal_tank: TidalTank
var fish_ai := FishAI.new()
var filter_sys: FilterSystem
var shrimp_colony: ShrimpColony
var crab_colony: CrabColony
var bottom_critters: BottomCritters
var wall_algae: WallAlgae
var exotic_fauna: Node3D
var freshwater_nodes: Array[Node3D] = []
var marine_nodes: Array[Node3D] = []
var tide_btn: Button
var orig_sand_inst: Node3D
var ui_canvas: CanvasLayer
var tank_hide_list: Array[Node3D] = []
var rect_glass_nodes: Array[Node3D] = []
var rect_water_nodes: Array[Node3D] = []
var default_scape_list: Array[Node3D] = []

var restore_hud := true
var hud_root: Control
var mood_label: Label
var mood_buttons: Array[Button] = []
var current_mood := 0
var studio_dock: StudioDock
var watch_dock: PanelContainer
var food_popover: PanelContainer
var food_pill_btns := {}
var food_chip_btn: Button
var settings_popover: PanelContainer
var zen_restore_btn: Button
var style_low_btn: Button
var style_fine_btn: Button

# Living aquarium entities
@export var detailed_plants := true
@export var detailed_fish := true
var fishes: Array[Dictionary] = []
var bubbles: Array[Dictionary] = []
var jet_bubbles: Array[Dictionary] = []
var pellets: Array[Dictionary] = []
var school_anchor := Vector3(0.0, 0.76, 0.0)
var guppy_anchor := Vector3(-0.15, 0.96, 0.06)
# Live surface ripples fed into stylized_water_surface.gdshader (up to 8 active rings)
var surface_ripples: Array[Vector4] = []
var ripple_cursor := 0
var ripple_spawn_t := 0.0
var school_time := 0.0

# Persistent destinations shared by schoolmates. Choose a new stretch of
# open water only on arrival, with a short glide into each change of course.
class SchoolRoute:
	var pos: Vector3
	var goal: Vector3
	var velocity := Vector3.ZERO
	var pace := 0.0

	func _init(start: Vector3):
		pos = start
		goal = start

	func advance(dt: float, random: RandomNumberGenerator, upper: bool, zone_scale := Vector3.ONE, hardscape = null, habitat = null) -> Vector3:
		var inv_scale := Vector3(1.0 / maxf(zone_scale.x, 0.01), 1.0 / maxf(zone_scale.y, 0.01), 1.0 / maxf(zone_scale.z, 0.01))
		var goal_w := goal * zone_scale
		var goal_blocked: bool = hardscape != null and not hardscape.point_clear(goal_w, 0.22)
		var goal_unsafe := false
		if habitat != null:
			var gsy: float = habitat.sand_y(goal_w.x, goal_w.z)
			goal_unsafe = goal_w.y < gsy + 0.18 or goal_w.y > float(habitat.water_y) - 0.14
			if bool(habitat.tidal) and goal_w.x > float(habitat.DROP_X) - 0.25 and (float(habitat.water_y) - float(habitat.sand_y(0.45, 0.0))) < 0.26:
				goal_unsafe = true
		if pos.distance_to(goal) < 0.12 or goal_blocked or goal_unsafe:
			var pos_w := pos * zone_scale
			var best_goal := goal
			var best_score := -INF
			var y_lo := 0.86 if upper else 0.52
			var y_hi := 1.10 if upper else 0.90
			var x_lo := -1.12
			var x_hi := 1.12
			if habitat != null and bool(habitat.tidal) and (float(habitat.water_y) - float(habitat.sand_y(0.45, 0.0))) < 0.26:
				x_hi = minf(x_hi, (float(habitat.DROP_X) - 0.35) * inv_scale.x)
			for _attempt in 16:
				var cand := Vector3(random.randf_range(minf(x_lo, x_hi), x_hi), random.randf_range(y_lo, y_hi), random.randf_range(-0.48, 0.48))
				var cand_w := cand * zone_scale
				if habitat != null:
					var sy: float = habitat.sand_y(cand_w.x, cand_w.z)
					var w_hi: float = maxf(sy + 0.20, float(habitat.water_y) - 0.15)
					var w_lo: float = minf(w_hi, maxf(sy + 0.18, y_lo * zone_scale.y))
					cand_w.y = clampf(cand_w.y, w_lo, w_hi)
					cand = cand_w * inv_scale
				var score := minf(pos.distance_to(cand), 1.4)
				if pos.distance_to(cand) > 0.50:
					score += 0.6
				if hardscape != null:
					var hp: float = hardscape.push(cand_w, 0.24).length()
					if hp > 0.0:
						score -= hp * 16.0
					elif hardscape.segment_clear(pos_w, cand_w, 0.16, 0.14):
						score += 1.2
				if score > best_score:
					best_score = score
					best_goal = cand
			goal = best_goal
			pace = random.randf_range(0.10, 0.20) if upper else random.randf_range(0.16, 0.31)
		var delta := goal - pos
		velocity = velocity.lerp(delta.limit_length(pace), 1.0 - exp(-2.5 * dt))
		pos += velocity * dt
		if hardscape != null:
			var push_w: Vector3 = hardscape.push(pos * zone_scale, 0.20)
			if not push_w.is_zero_approx():
				pos += (push_w * minf(1.0, dt * 6.0)) * inv_scale
		if habitat != null:
			var pw := pos * zone_scale
			var psy: float = habitat.sand_y(pw.x, pw.z)
			var w_max: float = float(habitat.water_y) - 0.14
			var w_min: float = minf(w_max, psy + 0.16)
			pw.y = clampf(pw.y, w_min, w_max)
			pos.y = pw.y * inv_scale.y
		return pos

var midwater_route := SchoolRoute.new(school_anchor)
var upper_route := SchoolRoute.new(guppy_anchor)
var rng := RandomNumberGenerator.new()

# Soft obstacle spheres inside the tank (matching Seiryu rocks + driftwood + coral bases in Godot coords!)
var obstacles: Array[Dictionary] = []
var hardscape := preload("res://scripts/hardscape.gd").new()
var pipe_position := Vector3(-1.44,0.85,-0.52)

# Screenshot verification mode (--verify-shots)
var verify_mode := false
var verify_timer := 0.0
var verify_stage := 0
var verify_dir := ProjectSettings.globalize_path("res://").path_join("../godot_shots").simplify_path()

# Bound 3D shading cost on Retina displays. Godot composites the HUD at native resolution.
const MAC_3D_PIXELS := 1800000.0

func _update_render_size() -> void:
	var viewport := get_viewport()
	var pixels := viewport.get_visible_rect().size
	var scale_3d := minf(1.0, sqrt(MAC_3D_PIXELS / maxf(pixels.x * pixels.y, 1.0)))
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale_3d < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = scale_3d

# On macOS an unfocused window can still be visible on another display.
# Poll the drawable state even while this scene and its children sleep.
var _occluded_since := -1
var _sleeping := false
var _saved_limit := 0
var _saved_mode := Node.PROCESS_MODE_INHERIT

func _check_visibility() -> void:
	if DisplayServer.window_can_draw():
		_occluded_since = -1
		_wake_aquarium()
	elif _occluded_since < 0:
		_occluded_since = Time.get_ticks_msec()
	elif not _sleeping and Time.get_ticks_msec() - _occluded_since >= 300:
		_saved_limit = Engine.max_fps
		_saved_mode = process_mode
		_sleeping = true
		process_mode = Node.PROCESS_MODE_DISABLED
		Engine.max_fps = 10 if _saved_limit == 0 else mini(10, _saved_limit)

func _wake_aquarium() -> void:
	if _sleeping:
		Engine.max_fps = _saved_limit
		process_mode = _saved_mode
		_sleeping = false

func _exit_tree() -> void:
	if get_tree().process_frame.is_connected(_check_visibility):
		get_tree().process_frame.disconnect(_check_visibility)
	_wake_aquarium()

func _ready() -> void:
	if OS.has_feature("macos") and DisplayServer.get_name() != "headless":
		get_viewport().msaa_3d = Viewport.MSAA_DISABLED
		get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		get_viewport().size_changed.connect(_update_render_size)
		_update_render_size()
		if get_tree().current_scene == self and not OS.get_cmdline_user_args().has("--verify-shots"):
			get_tree().process_frame.connect(_check_visibility)
	rng.seed = 202612
	for arg in OS.get_cmdline_user_args():
		if arg == "--verify-shots":
			verify_mode = true

	shader_water = load("res://shaders/stylized_water_surface.gdshader")
	shader_glass = load("res://shaders/rimless_glass.gdshader")
	shader_caustics = load("res://shaders/underwater_caustics.gdshader")
	shader_fish = load("res://shaders/fish_swim.gdshader")
	shader_lily_pipe = load("res://shaders/lily_pipe_glass.gdshader")
	shader_bubble = load("res://shaders/bubble_optical.gdshader")

	_is_main_app = (get_tree().current_scene == self)
	_build_environment_and_lights()
	_build_studio_room()
	_load_aquascape_models()
	_build_water_glass_and_rays()
	_build_bubbles()
	_register_stock_specs()
	if not _is_main_app:
		_spawn_all_fish()
	_build_camera()
	_build_ui()
	food_registry.setup(self)
	focus.setup(self)
	_init_ripples()
	_apply_mood(0)

	if "--burrow" in OS.get_cmdline_user_args():
		cam_target = Vector3(-0.055,0.135,0.48)
		cam_dist = 1.18
		cam_pitch = -0.59
		cam_yaw = -0.17
		_update_camera_transform()
		hud_root.hide()
		designer.burrow.repeat = true
		designer.demo_burrow()
	if "--generator" in OS.get_cmdline_user_args():
		_open_generator()
	if verify_mode:
		DirAccess.make_dir_recursive_absolute(verify_dir)
		hud_root.visible = true

func _build_environment_and_lights() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.045, 0.065, 0.095)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.28, 0.52, 0.64)
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.96
	env.glow_enabled = true
	env.glow_intensity = 0.28
	env.glow_strength = 0.65
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.48
	env.ssao_enabled = true
	env.ssao_radius = 0.65
	env.ssao_intensity = 2.25
	env.ssao_light_affect = 0.42
	# The active mood controls haze. Local volumes provide water and window scattering.
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0
	env.volumetric_fog_length = 12.0
	env.volumetric_fog_anisotropy = 0.58
	env.volumetric_fog_ambient_inject = 0.18
	env.volumetric_fog_detail_spread = 1.6
	env.volumetric_fog_temporal_reprojection_enabled = true
	world_env.environment = env
	add_child(world_env)

	# Sun direction is animated by _update_sun().
	sun_light = DirectionalLight3D.new()
	sun_light.rotation_degrees = Vector3(-58.0, 26.0, 0.0)
	sun_light.light_color = Color(1.0, 0.97, 0.92)
	sun_light.light_energy = 0.68
	sun_light.light_volumetric_fog_energy = 0.58
	sun_light.shadow_enabled = true
	sun_light.shadow_bias = 0.025
	sun_light.shadow_blur = 1.4
	sun_light.directional_shadow_max_distance = 19.0
	sun_light.light_angular_distance = 0.65
	add_child(sun_light)

	# Subtle rim light from behind-side to catch thick glass edges & fish silhouettes
	rim_light = DirectionalLight3D.new()
	rim_light.rotation_degrees = Vector3(-22.0, -148.0, 0.0)
	rim_light.light_color = Color(0.58, 0.88, 1.0)
	rim_light.light_energy = 0.45
	rim_light.light_volumetric_fog_energy = 0.0
	rim_light.shadow_enabled = false
	add_child(rim_light)

	# Warm bounce from the oak floor.
	room_fill = OmniLight3D.new()
	room_fill.position = Vector3(-2.4, 1.6, 2.8)
	room_fill.omni_range = 15.0
	room_fill.light_energy = 0.95
	room_fill.light_volumetric_fog_energy = 0.0
	room_fill.light_color = Color(1.0, 0.92, 0.84)
	add_child(room_fill)

	# Twin SHADOW-CASTING architectural overhead LED pool spotlights inside the suspended bar!
	spot_l = SpotLight3D.new()
	spot_l.position = Vector3(-0.72, 1.75, 0.0)
	spot_l.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	spot_l.spot_range = 4.5
	spot_l.spot_angle = 64.0
	spot_l.spot_attenuation = 1.05
	spot_l.light_energy = 1.08
	spot_l.light_volumetric_fog_energy = 2.6
	spot_l.light_color = Color(0.92, 0.98, 1.0)
	spot_l.shadow_enabled = true
	spot_l.shadow_bias = 0.012
	spot_l.shadow_blur = 1.8
	add_child(spot_l)

	spot_r = SpotLight3D.new()
	spot_r.position = Vector3(0.72, 1.75, 0.0)
	spot_r.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	spot_r.spot_range = 4.5
	spot_r.spot_angle = 64.0
	spot_r.spot_attenuation = 1.05
	spot_r.light_energy = 1.08
	spot_r.light_volumetric_fog_energy = 2.8
	spot_r.light_color = Color(0.95, 0.98, 1.0)
	spot_r.shadow_enabled = true
	spot_r.shadow_bias = 0.012
	spot_r.shadow_blur = 1.8
	add_child(spot_r)

	# Soft underwater turquoise bounce light so fish bellies glow gently without washing out sand!
	bounce_light = OmniLight3D.new()
	bounce_light.position = Vector3(0.0, 0.62, 0.35)
	bounce_light.omni_range = 3.2
	bounce_light.light_energy = 0.55
	bounce_light.light_volumetric_fog_energy = 0.45
	bounce_light.light_color = Color(0.30, 0.82, 0.92)
	add_child(bounce_light)

func _build_studio_room() -> void:
	# Cozy minimalist Japanese/Nordic living room enclosure + panoramic window & outside view!
	room_root = Node3D.new()
	add_child(room_root)
	tank_hide_list.append(room_root)

	# Blender owns the interior. Godot supplies moving light and water reflections.
	table_mat.shader = preload("res://shaders/sunlit_oak.gdshader")
	var interior := preload("res://assets/models/sunroom.glb").instantiate()
	room_root.add_child(interior)
	var low_room := preload("res://assets/models/low_sunroom.glb").instantiate()
	room_root.add_child(low_room)
	room_models.assign([low_room,interior])
	lamp_glow_mat = StandardMaterial3D.new()
	lamp_glow_mat.albedo_color = Color(0.98, 0.94, 0.86)
	lamp_glow_mat.roughness = 0.78
	lamp_glow_mat.emission_enabled = true
	lamp_glow_mat.emission = Color(1.0, 0.92, 0.78)
	lamp_glow_mat.emission_energy_multiplier = 0.25
	_apply_lamp_glow_recursive(interior)
	_apply_lamp_glow_recursive(low_room)
	var top := interior.find_child("AquariumTop", true, false) as MeshInstance3D
	if top:
		var oak := top.get_active_material(0) as StandardMaterial3D
		if oak:
			table_mat.set_shader_parameter("oak_grain", oak.albedo_texture)
		top.material_override = table_mat
	else:
		push_warning("Missing AquariumTop in sunroom.glb")

	# 4. Scenic Outdoor Backdrop seen right through the panoramic window!
	var sky_mi := MeshInstance3D.new()
	var sqm := QuadMesh.new(); sqm.size = Vector2(40.0, 23.0)
	sky_mi.mesh = sqm; sky_mi.position = Vector3(4.2, 2.0, -10.2)
	sky_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky_backdrop_mat = ShaderMaterial.new()
	sky_backdrop_mat.shader = preload("res://shaders/window_sky.gdshader")
	sky_mi.material_override = sky_backdrop_mat
	room_root.add_child(sky_mi)

	# Second outdoor sky backdrop seen through the East French casement window!
	var sky_mi_east := MeshInstance3D.new()
	var sqm_e := QuadMesh.new(); sqm_e.size = Vector2(34.0, 23.0)
	sky_mi_east.mesh = sqm_e
	sky_mi_east.position = Vector3(13.5, 2.0, 2.2)
	sky_mi_east.rotation_degrees = Vector3(0.0, -90.0, 0.0)
	sky_mi_east.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky_mi_east.material_override = sky_backdrop_mat
	room_root.add_child(sky_mi_east)

	var shafts := FogVolume.new()
	shafts.size = Vector3(11.0, 5.4, 5.5)
	shafts.position = Vector3(0.4, 1.25, 0.18)
	shaft_mat.shader = preload("res://shaders/window_light.gdshader")
	shafts.material = shaft_mat
	room_root.add_child(shafts)

	# Warm window sunlight streaming diagonally into the room!
	window_light = SpotLight3D.new()
	window_light.position = Vector3(4.2, 2.35, -3.4)
	window_light.look_at_from_position(Vector3(4.2, 2.35, -3.4), Vector3(0.0, 0.35, 0.0), Vector3.UP)
	window_light.spot_range = 12.0; window_light.spot_angle = 58.0; window_light.spot_attenuation = 1.15
	window_light.light_energy = 2.2; window_light.light_color = Color(1.0, 0.96, 0.88)
	window_light.shadow_enabled = true; window_light.shadow_blur = 2.2
	room_root.add_child(window_light)

	# Gentle daylight bounce for the enclosed ceiling, South lounge wall, and East side!
	room_fill_south = OmniLight3D.new()
	room_fill_south.position = Vector3(1.2, 2.45, 3.8)
	room_fill_south.omni_range = 15.0
	room_fill_south.light_energy = 0.44
	room_fill_south.light_volumetric_fog_energy = 0.0
	room_fill_south.light_color = Color(1.0, 0.95, 0.88)
	room_fill_south.shadow_enabled = false
	room_root.add_child(room_fill_south)

	east_window_light = SpotLight3D.new()
	east_window_light.position = Vector3(8.5, 2.35, 2.2)
	east_window_light.look_at_from_position(Vector3(8.5, 2.35, 2.2), Vector3(0.2, 0.1, 3.8), Vector3.UP)
	east_window_light.spot_range = 14.0; east_window_light.spot_angle = 64.0; east_window_light.spot_attenuation = 1.15
	east_window_light.light_energy = 0.55; east_window_light.light_color = Color(1.0, 0.96, 0.88)
	east_window_light.light_volumetric_fog_energy = 0.0
	east_window_light.shadow_enabled = false
	room_root.add_child(east_window_light)

	# Glowing emissive LED bar strip tucked cleanly under the overhead lamp housing!
	var led_mi := MeshInstance3D.new()
	led_mi_node = led_mi
	var bm := lamp_strip
	bm.size = Vector3(2.70, 0.018, 0.11)
	led_mi.mesh = bm
	led_mi.position = Vector3(0.0, 1.782, 0.0)
	led_strip_mat = StandardMaterial3D.new()
	led_strip_mat.albedo_color = Color(1.0, 0.98, 0.95)
	led_strip_mat.emission_enabled = true
	led_strip_mat.emission = Color(0.92, 0.98, 1.0)
	led_strip_mat.emission_energy_multiplier = 3.2
	led_mi.material_override = led_strip_mat
	add_child(led_mi); tank_hide_list.append(led_mi)

func _apply_lamp_glow_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s)
				if mat and mat.resource_name == "LampGlow":
					mi.set_surface_override_material(s, lamp_glow_mat)
	for ch in node.get_children():
		_apply_lamp_glow_recursive(ch)

func _apply_caustics_recursive(node: Node, sway: float, rough: float, track := true) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var sm := ShaderMaterial.new()
			sm.shader = shader_caustics
			sm.set_shader_parameter("sway_amount", sway)
			sm.set_shader_parameter("roughness_val", rough)
			sm.set_shader_parameter("water_level", water_level)
			sm.set_shader_parameter("flow_origin", flow_origin)
			sm.set_shader_parameter("flow_dir", FLOW_DIR.normalized())
			sm.set_shader_parameter("flow_strength", 1.0 if filter_flow_enabled else 0.15)
			if track: caustics_mats.append(sm)
			var original := mi.mesh.surface_get_material(0)
			if original and original.resource_name.begins_with("Botanical"):
				sm.set_shader_parameter("botanical", true)
				sm.set_shader_parameter("facet_blend", 0.0)
				for i in range(mi.mesh.get_surface_count()):
					var part := sm
					if i > 0:
						part = sm.duplicate()
						if track: caustics_mats.append(part)
					part.set_shader_parameter("broad_leaf", "Leaf" in mi.mesh.surface_get_material(i).resource_name)
					mi.set_surface_override_material(i, part)
			else:
				mi.material_override = sm
	for ch in node.get_children():
		_apply_caustics_recursive(ch, sway, rough, track)

func _apply_pipe_glass_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = pipe_glass_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in node.get_children():
		_apply_pipe_glass_recursive(ch)

func _apply_vertex_color_std_recursive(node: Node, rough: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.roughness = rough
		sm.metallic = 0.10
		mi.material_override = sm
	for ch in node.get_children():
		_apply_vertex_color_std_recursive(ch, rough)

func _garden_plant(parent: Node3D,index: int,x: float,z: float,size: float) -> void:
	var plant := (load(Designer.PLANT_ASSETS[index].path) as PackedScene).instantiate() as Node3D
	plant.position=Vector3(x,.12,z)
	plant.scale=Vector3.ONE*size
	plant.set_meta("plant_index",index)
	parent.add_child(plant)

func _load_aquascape_models() -> void:
	var lamp_ps: PackedScene = load("res://assets/models/aquarium_lamp.glb")
	if lamp_ps:
		var inst := lamp_ps.instantiate() as Node3D
		lamp=inst
		equipment.append(inst)
		_apply_vertex_color_std_recursive(inst, 0.36)
		add_child(inst); tank_hide_list.append(inst)

	var sand_ps: PackedScene = load("res://assets/models/aquarium_sand.glb")
	if sand_ps:
		orig_sand_inst = sand_ps.instantiate() as Node3D
		_apply_caustics_recursive(orig_sand_inst, 0.0, 0.88)
		add_child(orig_sand_inst)

	var rocks_ps: PackedScene = load("res://assets/models/aquascape_rocks.glb")
	if rocks_ps:
		var inst := rocks_ps.instantiate() as Node3D
		_apply_caustics_recursive(inst, 0.0, 0.78)
		add_child(inst); default_scape_list.append(inst)

	var wood_ps: PackedScene = load("res://assets/models/aquascape_driftwood.glb")
	if wood_ps:
		var inst := wood_ps.instantiate() as Node3D
		_apply_caustics_recursive(inst, 0.0, 0.84)
		add_child(inst); default_scape_list.append(inst)

	var garden := Node3D.new()
	for i in 9:
		_garden_plant(garden,0,[-1.33,-.99,-.66,-.29,.06,.42,.79,1.15,1.32][i],-.55,.94+.09*cos(i))
	for p in [[-1.12,-.02],[-.66,-.04],[-.34,-.26],[-.06,-.18],[.26,-.22],[.58,-.26],[-1.32,.44],[1.30,-.10]]:
		_garden_plant(garden,4,p[0],p[1],.93)
	for x in [-.78,.48]:
		_garden_plant(garden,2,x,-.31,1.02)
	for p in [[-1.12,.56],[-.78,.48],[-.42,.58],[-.18,.26],[.14,.2],[.34,.56],[.72,.56],[1.12,.6],[-.98,.34],[.42,-.04],[-.54,-.42],[.06,-.5]]:
		_garden_plant(garden,6,p[0],p[1],.94)
	for row in [[3,[-.88,-.16,.36,.86],-.56],[1,[-1.16,-.48,.14,1.14],-.44],[5,[-.38,.04,.62],-.40]]:
		for x in row[1]:
			_garden_plant(garden,row[0],x,row[2],1.)
	_apply_caustics_recursive(garden, 0.044, 0.68)
	add_child(garden)
	default_scape_list.append(garden)

	var corals_ps: PackedScene = load("res://assets/models/aquascape_corals.glb")
	if corals_ps:
		var inst := corals_ps.instantiate() as Node3D
		_apply_caustics_recursive(inst, 0.0, 0.72)
		add_child(inst); default_scape_list.append(inst)

	# Sleek external rim-mounted filter housing + translucent glass Lily-Pipe inflow/outflow!
	var fbody_ps: PackedScene = load("res://assets/models/aquarium_filter_body.glb")
	if fbody_ps:
		var inst := fbody_ps.instantiate() as Node3D
		filter_parts.append(inst)
		equipment.append(inst)
		_apply_vertex_color_std_recursive(inst, 0.44)
		add_child(inst); tank_hide_list.append(inst)

	# Glowing cyan status LED bar on the front of the external filter unit!
	var led_f := MeshInstance3D.new()
	var lbm := BoxMesh.new()
	lbm.size = Vector3(0.115, 0.014, 0.008)
	led_f.mesh = lbm
	led_f.position = Vector3(-1.79, 1.24, 0.042)
	var lf_mat := StandardMaterial3D.new()
	lf_mat.albedo_color = Color(0.22, 0.94, 1.0)
	lf_mat.emission_enabled = true
	lf_mat.emission = Color(0.18, 0.88, 1.0)
	lf_mat.emission_energy_multiplier = 2.4
	led_f.material_override = lf_mat
	filter_parts.append(led_f)
	add_child(led_f); tank_hide_list.append(led_f)

	pipe_glass_mat = ShaderMaterial.new()
	pipe_glass_mat.shader = shader_lily_pipe
	var fpipes_ps: PackedScene = load("res://assets/models/aquarium_filter_pipes.glb")
	if fpipes_ps:
		var inst := fpipes_ps.instantiate() as Node3D
		filter_parts.append(inst)
		equipment.append(inst)
		_apply_pipe_glass_recursive(inst)
		add_child(inst); tank_hide_list.append(inst)

func _build_water_glass_and_rays() -> void:
	# 1. Crystal-Clear Optical Water Surface FLUSH with inner 28mm Starphire glass walls (ZERO gap!)
	var water_mi := MeshInstance3D.new()
	water_mi_node = water_mi
	var wpm := water_grid
	wpm.size = Vector2(tank_half_x * 2.0, tank_half_z * 2.0)
	wpm.subdivide_width = 104
	wpm.subdivide_depth = 58
	water_mi.mesh = wpm
	water_mi.position = Vector3(0.0, water_level, 0.0)
	water_mat = ShaderMaterial.new()
	water_mat.shader = shader_water
	water_mat.set_shader_parameter("flow_origin", Vector2(flow_origin.x, flow_origin.z))
	water_mat.set_shader_parameter("flow_dir", Vector2(FLOW_DIR.x, FLOW_DIR.z).normalized())
	water_mat.set_shader_parameter("flow_strength", 1.0 if filter_flow_enabled else 0.15)
	water_mi.material_override = water_mat
	water_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water_mi); rect_water_nodes.append(water_mi)

	# 2. Invisible placeholder kept at alpha=0 so FogVolume handles volumetric scattering cleanly with NO box edge!
	var vol_mi := MeshInstance3D.new()
	var vbm := volume_box
	vbm.size = Vector3(tank_half_x * 2.0, water_level, tank_half_z * 2.0)
	vol_mi.mesh = vbm
	vol_mi.position = Vector3(0.0, water_level * 0.5, 0.0)
	volume_mat = StandardMaterial3D.new()
	volume_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	volume_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	volume_mat.albedo_color = Color(0.10, 0.56, 0.70, 0.0)
	vol_mi.material_override = volume_mat
	vol_mi.visible = false
	vol_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(vol_mi)

	# 3. REAL 3D THICK SOLID STARPHIRE GLASS TANK WALLS (28mm physical thickness!)
	#    Each glass wall has BOTH outer & inner crystal faces AND physical 28mm solid cut-glass
	#    jade-teal edges at the top rim, 4 vertical mitered corners, and tank base!
	
	glass_pane_mat = ShaderMaterial.new()
	glass_pane_mat.shader = shader_glass
	glass_pane_mat.render_priority = 2
	glass_pane_mat.set_shader_parameter("is_cut_edge", 0.0)

	glass_edge_mat = ShaderMaterial.new()
	glass_edge_mat.shader = shader_glass
	glass_edge_mat.render_priority = 3
	glass_edge_mat.set_shader_parameter("is_cut_edge", 1.0)

	_layout_glass()
	# Continuous backing beneath the sand, including uncovered areas of custom beds.
	# The exposed glass edge strips surround this opaque, slate-backed core.
	var base := MeshInstance3D.new()
	base.name = "TankBase"
	base.mesh = tank_slab
	base.position.y = 0.011
	var backing := StandardMaterial3D.new()
	backing.albedo_color = Color(0.075, 0.105, 0.11)
	backing.roughness = 0.65
	base.material_override = backing
	add_child(base)
	rect_glass_nodes.append(base)

	# 4. Physically-Grounded Local Volumetric Water Scattering (replaces artificial striped quad sheets!)
	water_fog_vol = FogVolume.new()
	water_fog_vol.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	water_fog_vol.size = Vector3(tank_half_x * 2.0 - 0.04, water_level - 0.05, tank_half_z * 2.0 - 0.04)
	water_fog_vol.position = Vector3(0.0, water_level * 0.5, 0.0)
	water_fog_mat = FogMaterial.new()
	water_fog_mat.density = 0.13
	water_fog_mat.albedo = Color(0.28, 0.78, 0.88)
	water_fog_mat.emission = Color(0.012, 0.052, 0.075)
	water_fog_mat.height_falloff = 0.58
	water_fog_mat.edge_fade = 0.12
	water_fog_vol.material = water_fog_mat
	add_child(water_fog_vol); rect_water_nodes.append(water_fog_vol)

func _layout_glass() -> void:
	var gt := GLASS_THICKNESS
	tank_slab.size=Vector3(2.*tank_half_x-.004,.021,2.*tank_half_z-.004)
	# Outer & inner crystal glass faces (creates genuine double-wall glass parallax when orbiting!)
	var hx_in := tank_half_x
	var hx_out := tank_half_x + gt
	var hz_in := tank_half_z
	var hz_out := tank_half_z + gt
	var panes := [
		# Front outer & inner
		{"size": Vector2(hx_out * 2.0, tank_height), "pos": Vector3(0.0, tank_height * 0.5,  hz_out), "rot": Vector3(0, 0, 0)},
		{"size": Vector2(hx_in  * 2.0, tank_height), "pos": Vector3(0.0, tank_height * 0.5,  hz_in),  "rot": Vector3(0, 180, 0)},
		# Back outer & inner
		{"size": Vector2(hx_out * 2.0, tank_height), "pos": Vector3(0.0, tank_height * 0.5, -hz_out), "rot": Vector3(0, 180, 0)},
		{"size": Vector2(hx_in  * 2.0, tank_height), "pos": Vector3(0.0, tank_height * 0.5, -hz_in),  "rot": Vector3(0, 0, 0)},
		# Right outer & inner
		{"size": Vector2(hz_out * 2.0, tank_height), "pos": Vector3( hx_out, tank_height * 0.5, 0.0), "rot": Vector3(0, 90, 0)},
		{"size": Vector2(hz_in  * 2.0, tank_height), "pos": Vector3( hx_in,  tank_height * 0.5, 0.0), "rot": Vector3(0, -90, 0)},
		# Left outer & inner
		{"size": Vector2(hz_out * 2.0, tank_height), "pos": Vector3(-hx_out, tank_height * 0.5, 0.0), "rot": Vector3(0, -90, 0)},
		{"size": Vector2(hz_in  * 2.0, tank_height), "pos": Vector3(-hx_in,  tank_height * 0.5, 0.0), "rot": Vector3(0, 90, 0)},
	]
	for i in panes.size():
		if i==panes_mesh.size():
			var part:=MeshInstance3D.new()
			part.mesh=QuadMesh.new()
			part.material_override=glass_pane_mat
			part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(part)
			rect_glass_nodes.append(part)
			panes_mesh.append(part)
		(panes_mesh[i].mesh as QuadMesh).size=panes[i].size
		panes_mesh[i].position=panes[i].pos
		panes_mesh[i].rotation_degrees=panes[i].rot

	# Physical 28mm Solid Cut-Glass Edges (4 top rim thickness strips + 4 vertical thick glass corners + 4 bottom slab edges!)
	var rim_strips := [
		# Top 28mm cut-glass rim (clearly visible green-aqua glass thickness from above & 3/4!)
		{"size": Vector3(hx_out * 2.0, 0.010, gt), "pos": Vector3(0.0, tank_height,  hz_in + gt * 0.5)},
		{"size": Vector3(hx_out * 2.0, 0.010, gt), "pos": Vector3(0.0, tank_height, -hz_in - gt * 0.5)},
		{"size": Vector3(gt, 0.010, hz_in * 2.0),  "pos": Vector3( hx_in + gt * 0.5, tank_height, 0.0)},
		{"size": Vector3(gt, 0.010, hz_in * 2.0),  "pos": Vector3(-hx_in - gt * 0.5, tank_height, 0.0)},
		# Four 28mm × 28mm vertical mitered thick glass corner columns!
		{"size": Vector3(gt, tank_height, gt), "pos": Vector3( hx_in + gt * 0.5, tank_height * 0.5,  hz_in + gt * 0.5)},
		{"size": Vector3(gt, tank_height, gt), "pos": Vector3(-hx_in - gt * 0.5, tank_height * 0.5,  hz_in + gt * 0.5)},
		{"size": Vector3(gt, tank_height, gt), "pos": Vector3( hx_in + gt * 0.5, tank_height * 0.5, -hz_in - gt * 0.5)},
		{"size": Vector3(gt, tank_height, gt), "pos": Vector3(-hx_in - gt * 0.5, tank_height * 0.5, -hz_in - gt * 0.5)},
		# Bottom 22mm thick glass base slab rim resting on dark slate mat
		{"size": Vector3(hx_out * 2.0, 0.022, gt), "pos": Vector3(0.0, 0.011,  hz_in + gt * 0.5)},
		{"size": Vector3(hx_out * 2.0, 0.022, gt), "pos": Vector3(0.0, 0.011, -hz_in - gt * 0.5)},
		{"size": Vector3(gt, 0.022, hz_in * 2.0),  "pos": Vector3( hx_in + gt * 0.5, 0.011, 0.0)},
		{"size": Vector3(gt, 0.022, hz_in * 2.0),  "pos": Vector3(-hx_in - gt * 0.5, 0.011, 0.0)},
	]
	for i in rim_strips.size():
		if i==rims_mesh.size():
			var part:=MeshInstance3D.new()
			part.mesh=BoxMesh.new()
			part.material_override=glass_edge_mat
			part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(part)
			rect_glass_nodes.append(part)
			rims_mesh.append(part)
		(rims_mesh[i].mesh as BoxMesh).size=rim_strips[i].size
		rims_mesh[i].position=rim_strips[i].pos

func _fit_tank_to_sand() -> void:
	var half := Vector2(designer.sand.sand_w,designer.sand.sand_d)*.5
	var target_h := clampf(designer.tank_h, 0.65, 1.65)
	var previous := Vector2(tank_half_x,tank_half_z)
	var prev_h := tank_height
	if half.is_equal_approx(previous) and is_equal_approx(target_h, prev_h): return
	tank_half_x=half.x
	tank_half_z=half.y
	tank_height=target_h
	water_level=maxf(0.45, tank_height - 0.13)
	_layout_glass()
	water_grid.size=half*2.
	if water_mi_node:
		water_mi_node.position.y=water_level
	volume_box.size=Vector3(half.x*2.,water_level,half.y*2.)
	water_fog_vol.size=Vector3(half.x*2.-.04,maxf(.10,water_level-.05),half.y*2.-.04)
	water_fog_vol.position.y=water_level*.5
	water_mat.set_shader_parameter("tank_half",half)
	table_mat.set_shader_parameter("tank_half",half)
	if wall_algae:
		wall_algae.sync_bounds()
	table_half=Vector2(2.37,1.32).max(half+Vector2(.08,.08))
	for room in room_models:
		var pad:=room.find_child("Leveling mat",true,false) as Node3D
		var top:=room.find_child("AquariumTop",true,false) as Node3D
		if pad: pad.scale=Vector3((half.x+.045)/1.645,1.,(half.y+.045)/.895)
		if top: top.scale=Vector3(table_half.x/2.37,1.,table_half.y/1.32)

	# The housing and rear arms share a single Blender mesh.
	var ratio := half/DEFAULT_HALF
	var dh := tank_height - DEFAULT_HEIGHT
	if lamp:
		lamp.scale=Vector3(ratio.x,1.,ratio.y)
		lamp.position.y=dh
	if led_mi_node:
		led_mi_node.position.y=1.782+dh
	lamp_strip.size=Vector3(2.70*ratio.x,.018,.11*ratio.y)
	spot_l.position.x=-.72*ratio.x
	spot_r.position.x=.72*ratio.x
	spot_l.position.y=1.75+dh
	spot_r.position.y=1.75+dh
	spot_l.spot_angle=clampf(64.+(maxf(ratio.x,ratio.y)-1.)*12.,58.,75.)
	spot_r.spot_angle=spot_l.spot_angle

	# Keep the pipe assembly rigid and move the outlet, current and bubbles together.
	var new_lily_offset := Vector3(DEFAULT_HALF.x-half.x, dh, maxf(0.,.70-half.y))
	for part in filter_parts:
		part.position+=new_lily_offset-lily_offset
	lily_offset=new_lily_offset
	pipe_position=Vector3(-1.44,clampf(.85+dh,.25,water_level-.10),-.52)+Vector3(new_lily_offset.x,0.,new_lily_offset.z)
	_sync_filter_params()
	if not designer.active:
		for mat in caustics_mats:
			mat.set_shader_parameter("water_level", water_level)
	for bubble in jet_bubbles: _reset_jet_bubble(bubble)
	var factor:=Vector3(half.x/previous.x,1.,half.y/previous.y)
	for bubble in bubbles:
		bubble.origin*=factor
		bubble.pos*=factor
	for fish in fishes:
		for key in ["pos","home","zone_min","zone_max","target"]:
			fish[key]*=factor
			fish[key].y=clampf(fish[key].y, 0.22, water_level - 0.12)
		fish.node.position=fish.pos
	var old_zoom := maxf(1.,maxf(previous.x/DEFAULT_HALF.x,previous.y/DEFAULT_HALF.y))
	var new_zoom := maxf(1.,maxf(ratio.x,ratio.y))
	cam_dist=clampf(cam_dist*new_zoom/old_zoom,1.55,12.)

func _build_bubbles() -> void:
	# Optical hollow micro-bubble shader + GPU MultiMeshInstance3D (ultra-fine realistic mist & airstone curtain!)
	var b_mesh := SphereMesh.new()
	b_mesh.radial_segments = 12
	b_mesh.rings = 8
	b_mesh.radius = 1.0  # Scaled per-instance to realistic 2.8mm–7.5mm!
	b_mesh.height = 2.0
	var b_mat := ShaderMaterial.new()
	b_mat.shader = shader_bubble

	# 1. Delicate Fine Airstone Curtain (80 tiny rising Fresnel air bubbles in two slender ribbons)
	var air_count := 80
	mm_airstone = MultiMesh.new()
	mm_airstone.transform_format = MultiMesh.TRANSFORM_3D
	mm_airstone.use_colors = true
	mm_airstone.instance_count = air_count
	mm_airstone.mesh = b_mesh
	var mmi_air := MultiMeshInstance3D.new()
	mmi_air.multimesh = mm_airstone
	mmi_air.material_override = b_mat
	mmi_air.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi_air); tank_hide_list.append(mmi_air)

	for i in range(air_count):
		var base_origin := Vector3(-1.00, 0.16, -0.34) if i < 52 else Vector3(0.95, 0.16, -0.22)
		var start_y := rng.randf_range(0.16, water_level - 0.02)
		var r_sz := rng.randf_range(0.0028, 0.0068)
		var pos := Vector3(base_origin.x + rng.randf_range(-0.075, 0.075), start_y, base_origin.z + rng.randf_range(-0.065, 0.065))
		bubbles.append({
			"pos": pos,
			"origin": base_origin,
			"speed": rng.randf_range(0.20, 0.42),
			"phase": rng.randf_range(0.0, TAU),
			"radius": r_sz,
			"wobble": rng.randf_range(0.014, 0.036),
		})

	# 2. Silky Lily-Pipe Outflow Micro-Bubble Mist (210 tiny translucent bubbles dispersing from trumpet bell!)
	var jet_count := 210
	mm_jet = MultiMesh.new()
	mm_jet.transform_format = MultiMesh.TRANSFORM_3D
	mm_jet.use_colors = true
	mm_jet.instance_count = jet_count
	mm_jet.mesh = b_mesh
	var mmi_jet := MultiMeshInstance3D.new()
	mmi_jet.multimesh = mm_jet
	mmi_jet.material_override = b_mat
	mmi_jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi_jet); tank_hide_list.append(mmi_jet)

	for i in range(jet_count):
		# Skew size distribution: mostly ultra-tiny mist (2.2–4.2mm), occasional larger micro-bubble (up to 6.5mm)
		var u := rng.randf()
		var r_sz := 0.0022 + u * u * 0.0044
		var jb := {
			"pos": flow_origin,
			"vel": FLOW_DIR.normalized(),
			"age": rng.randf_range(0.0, 2.4),
			"life": rng.randf_range(1.4, 3.0),
			"spread": Vector3(rng.randf_range(-0.16, 0.16), rng.randf_range(-0.22, 0.05), rng.randf_range(-0.24, 0.24)),
			"phase": rng.randf_range(0.0, TAU),
			"radius": r_sz,
		}
		jet_bubbles.append(jb)
		_reset_jet_bubble(jb, float(jb["age"]))

func _setup_fish_materials(node: Node, freq: float, amp: float, phase: float, base_emit: float, track := true) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			mi.set_instance_shader_parameter("swim_freq", freq)
			mi.set_instance_shader_parameter("swim_amp", amp)
			mi.set_instance_shader_parameter("phase_offset", phase)
			for s in range(mi.mesh.get_surface_count()):
				var orig_m := mi.mesh.surface_get_material(s)
				var mname := orig_m.resource_name if orig_m != null else ""
				var skin: Texture2D = null
				if mname.begins_with("DetailSkin_") and orig_m is BaseMaterial3D:
					skin = (orig_m as BaseMaterial3D).albedo_texture
				var is_fw_mat: bool = orig_m is ShaderMaterial and orig_m.shader == shader_fish
				# Marine meshes already have species-specific skin and motion uniforms.
				# Keep tank lighting overrides out of the shared ocean/showroom materials.
				if is_fw_mat and orig_m.get_shader_parameter("marine_motion"):
					if not track:
						mi.set_surface_override_material(s, orig_m.duplicate())
						continue
					var marine_key := "marine|%d" % orig_m.get_instance_id()
					if not _fish_mat_cache.has(marine_key):
						var local := orig_m.duplicate() as ShaderMaterial
						_fish_mat_cache[marine_key] = local
						fish_mats.append(local)
					mi.set_surface_override_material(s, _fish_mat_cache[marine_key])
					continue
				var fw_id: int = int(orig_m.get_shader_parameter("freshwater")) if is_fw_mat else 0
				var sm: ShaderMaterial = null
				var cache_key := ""
				if track:
					var skin_id := skin.get_rid().get_id() if skin != null else 0
					cache_key = "%s|%d|%d|%d" % [mname, skin_id, fw_id, roundi(base_emit * 100.0)]
					if _fish_mat_cache.has(cache_key):
						sm = _fish_mat_cache[cache_key]
				if sm == null:
					sm = ShaderMaterial.new()
					sm.shader = shader_fish
					if skin != null:
						sm.set_shader_parameter("skin", skin)
						sm.set_shader_parameter("patterned", true)
					sm.set_shader_parameter("detailed", mname.begins_with("Detail"))
					sm.set_shader_parameter("fin", "DetailFin" in mname)
					sm.set_shader_parameter("eye", "DetailEye" in mname)
					if is_fw_mat:
						sm.set_shader_parameter("freshwater", fw_id)
						sm.set_shader_parameter("eye", mname.ends_with("Eye"))
						sm.set_shader_parameter("fin", mname.ends_with("Fin"))
					if "Neon" in mname:
						sm.set_shader_parameter("emissive_boost", 1.15)
						sm.set_shader_parameter("roughness_val", 0.25)
					elif "Eye" in mname:
						sm.set_shader_parameter("emissive_boost", 0.0)
						sm.set_shader_parameter("roughness_val", 0.06)
					elif "Fin" in mname:
						sm.set_shader_parameter("emissive_boost", base_emit + 0.12)
						sm.set_shader_parameter("roughness_val", 0.34)
					else:
						sm.set_shader_parameter("emissive_boost", base_emit)
						sm.set_shader_parameter("roughness_val", 0.42)
					if track:
						_fish_mat_cache[cache_key] = sm
						fish_mats.append(sm)
				mi.set_surface_override_material(s, sm)
	for ch in node.get_children():
		_setup_fish_materials(ch, freq, amp, phase, base_emit, track)

func _register_stock_specs() -> void:
	stock_specs.clear()
	var classic := [
		["guppy", "res://assets/models/detail_guppy.glb", 0.16, 0.32, 8.7, 0.095, Vector3(-1.25, 0.52, -0.54), Vector3(1.25, 1.18, 0.56), 0.12],
		["tetra", "res://assets/models/detail_neontetra.glb", 0.125, 0.47, 11.1, 0.082, Vector3(-1.35, 0.36, -0.60), Vector3(1.35, 1.18, 0.62), 0.14],
		["clownfish", "res://assets/models/detail_clownfish.glb", 0.19, 0.25, 7.6, 0.085, Vector3(0.68, 0.30, -0.10), Vector3(1.24, 0.68, 0.46), 0.06],
		["angelfish", "res://assets/models/detail_angelfish.glb", 0.23, 0.19, 4.6, 0.072, Vector3(-1.26, 0.50, -0.48), Vector3(0.75, 1.04, 0.52), 0.05],
		["goldfish", "res://assets/models/detail_goldfish.glb", 0.20, 0.23, 5.8, 0.088, Vector3(-1.22, 0.42, -0.48), Vector3(1.15, 1.12, 0.56), 0.08],
		["betta", "res://assets/models/detail_betta.glb", 0.23, 0.21, 5.0, 0.095, Vector3(-0.90, 0.46, -0.45), Vector3(0.85, 1.12, 0.50), 0.14],
		["bluetang", "res://assets/models/detail_bluetang.glb", 0.20, 0.34, 8.0, 0.085, Vector3(-0.45, 0.36, -0.45), Vector3(1.26, 1.02, 0.54), 0.08],
		["yellowtang", "res://assets/models/detail_yellowtang.glb", 0.18, 0.32, 7.8, 0.082, Vector3(-0.55, 0.34, -0.45), Vector3(1.22, 0.96, 0.54), 0.10],
		["discus", "res://assets/models/detail_discus.glb", 0.22, 0.17, 4.4, 0.068, Vector3(-1.12, 0.48, -0.40), Vector3(0.62, 0.96, 0.44), 0.08],
		["koicarp", "res://assets/models/detail_koicarp.glb", 0.24, 0.22, 5.2, 0.090, Vector3(-1.26, 0.56, -0.48), Vector3(1.18, 1.14, 0.48), 0.06],
	]
	for item in classic:
		var ps: PackedScene = load(String(item[1])) as PackedScene
		stock_specs[String(item[0])] = {
			"scene": ps, "length": float(item[2]), "speed": float(item[3]),
			"freq": float(item[4]), "amp": float(item[5]),
			"zone_min": item[6], "zone_max": item[7], "emit": float(item[8]),
		}
	for entry in Collection.ENTRIES:
		var home: Vector3 = entry[2]
		stock_specs[String(entry[0])] = {
			"scene": Collection.model(String(entry[0])),
			"length": float(entry[3]), "speed": float(entry[4]),
			"freq": float(entry[5]), "amp": float(entry[6]),
			"zone_min": Vector3(-1.24, maxf(0.27, home.y - 0.13), -0.54),
			"zone_max": Vector3(1.24, minf(1.02, home.y + 0.13), 0.54),
			"emit": 0.055,
		}
	var fw_zones := {
		"danio": [Vector3(-1.25, 0.56, -0.52), Vector3(1.25, 1.16, 0.52)],
		"rummynose": [Vector3(-1.30, 0.40, -0.54), Vector3(1.28, 1.12, 0.54)],
		"corydoras": [Vector3(-1.25, 0.18, -0.48), Vector3(1.15, 0.36, 0.48)],
		"gourami": [Vector3(-1.05, 0.54, -0.46), Vector3(1.05, 1.12, 0.48)],
		"german_ram": [Vector3(-1.10, 0.28, -0.44), Vector3(1.15, 0.78, 0.50)],
		"threadfin_rainbow": [Vector3(-1.25, 0.62, -0.50), Vector3(1.25, 1.14, 0.52)],
	}
	for fid_v: Variant in fw_zones:
		var fid: String = String(fid_v)
		var entry: Dictionary = FreshwaterPack.get_entry(fid)
		if entry.is_empty():
			continue
		var zpair: Array = fw_zones[fid]
		stock_specs[fid] = {
			"scene": null,
			"length": float(entry["body_len"]), "speed": float(entry["speed"]),
			"freq": float(entry["swim_freq"]), "amp": float(entry["swim_amp"]),
			"zone_min": zpair[0], "zone_max": zpair[1],
			"emit": float(entry["base_emit"]),
		}
	for entry: Dictionary in MarinePack.ENTRIES:
		var mid: String = String(entry["id"])
		stock_specs[mid] = {
			"scene": null,
			"length": float(entry["body_len"]), "speed": float(entry["speed"]),
			"freq": float(entry["swim_freq"]), "amp": float(entry["swim_amp"]),
			"zone_min": Vector3(-1.26, 0.30, -0.50),
			"zone_max": Vector3(1.26, 1.12, 0.50),
			"emit": float(entry["base_emit"]),
		}

func _spawn_fish_one(species: String, ps: PackedScene, pos: Vector3, sc: float, speed: float, freq: float, amp: float, zone_min: Vector3, zone_max: Vector3, base_emit: float) -> void:
	if not stock_specs.has(species):
		stock_specs[species] = {"scene": ps, "length": sc, "speed": speed, "freq": freq, "amp": amp, "emit": base_emit, "zone_min": zone_min, "zone_max": zone_max}
	var pivot := Node3D.new()
	var inst := ps.instantiate()
	var phase := rng.randf_range(0.0, TAU)
	_setup_fish_materials(inst, freq, amp, phase, base_emit)
	pivot.add_child(inst)
	pivot.position = pos
	pivot.scale = Vector3.ONE * sc
	add_child(pivot); tank_hide_list.append(pivot)

	var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.15, 0.15), rng.randf_range(-1.0, 1.0)).normalized()
	fishes.append({
		"species": species,
		"node": pivot,
		"pos": pos,
		"vel": dir * speed,
		"base_speed": speed,
		"zone_min": zone_min,
		"zone_max": zone_max,
		"target": Vector3(rng.randf_range(zone_min.x, zone_max.x), rng.randf_range(zone_min.y, zone_max.y), rng.randf_range(zone_min.z, zone_max.z)),
		"retarget_t": rng.randf_range(1.5, 4.5),
		"roll": 0.0,
		"home": pos,
		"swim_phase": rng.randf_range(0.0, TAU),
		"speed_var": rng.randf_range(0.90, 1.12),
		"pause_t": rng.randf_range(0.0, 2.5),
	})
	fish_ai.init_fish(fishes.back())

func _spawn_all_fish() -> void:
	var ps_clown: PackedScene  = load("res://assets/models/detail_clownfish.glb")
	var ps_betta: PackedScene  = load("res://assets/models/detail_betta.glb")
	var ps_gold: PackedScene   = load("res://assets/models/detail_goldfish.glb")
	var ps_tetra: PackedScene  = load("res://assets/models/detail_neontetra.glb")
	var ps_angel: PackedScene  = load("res://assets/models/detail_angelfish.glb")
	var ps_guppy: PackedScene  = load("res://assets/models/detail_guppy.glb")
	var ps_btang: PackedScene  = load("res://assets/models/detail_bluetang.glb")
	var ps_discus: PackedScene = load("res://assets/models/detail_discus.glb")
	var ps_koi: PackedScene    = load("res://assets/models/detail_koicarp.glb")
	var ps_ytang: PackedScene  = load("res://assets/models/detail_yellowtang.glb")

	# Realistic Delicate Nano-Aquarium Scale! (Makes the thick-glass nature tank feel grand & peaceful!)
	# 1. Eight Delicate Fancy Sunset Guppies (孔雀鱼) fluttering gracefully in upper-mid sunlit water!
	if ps_guppy:
		for i in range(8):
			var gp := Vector3(rng.randf_range(-0.95, 0.95), rng.randf_range(0.68, 1.12), rng.randf_range(-0.38, 0.42))
			_spawn_fish_one("guppy", ps_guppy, gp, rng.randf_range(0.145, 0.175),
				rng.randf_range(0.28, 0.36), rng.randf_range(7.8, 9.6), 0.095,
				Vector3(-1.25, 0.52, -0.54), Vector3(1.25, 1.18, 0.56), 0.12)

	# 2. Fourteen Tiny Shimmering Schooling Neon Tetras (霓虹灯鱼) moving in a graceful shoal!
	if ps_tetra:
		for i in range(14):
			var off := Vector3(rng.randf_range(-0.38, 0.38), rng.randf_range(-0.15, 0.15), rng.randf_range(-0.22, 0.22))
			_spawn_fish_one("tetra", ps_tetra, Vector3(-0.12, 0.78, 0.12) + off, rng.randf_range(0.115, 0.135),
				rng.randf_range(0.42, 0.52), rng.randf_range(10.0, 12.2), 0.082,
				Vector3(-1.35, 0.36, -0.60), Vector3(1.35, 1.18, 0.62), 0.14)

	# 3. Initial clownfish positions. Patrols depend on real anemones in the tank.
	if ps_clown:
		_spawn_fish_one("clownfish", ps_clown, Vector3(0.90, 0.48, 0.18), 0.19, 0.25, 7.6, 0.085,
			Vector3(0.68, 0.30, -0.10), Vector3(1.24, 0.68, 0.46), 0.06)
		_spawn_fish_one("clownfish", ps_clown, Vector3(1.06, 0.44, 0.28), 0.16, 0.27, 8.2, 0.085,
			Vector3(0.70, 0.28, -0.08), Vector3(1.26, 0.64, 0.48), 0.06)
		_spawn_fish_one("clownfish", ps_clown, Vector3(0.82, 0.54, 0.04), 0.14, 0.28, 8.6, 0.082,
			Vector3(0.64, 0.32, -0.14), Vector3(1.20, 0.70, 0.42), 0.06)

	# 4. Two Small Pearl Angelfish (神仙燕鱼) gliding majestically near the bonsai driftwood!
	if ps_angel:
		_spawn_fish_one("angelfish", ps_angel, Vector3(-0.56, 0.84, 0.06), 0.23, 0.19, 4.6, 0.072,
			Vector3(-1.26, 0.50, -0.48), Vector3(0.75, 1.04, 0.52), 0.05)
		_spawn_fish_one("angelfish", ps_angel, Vector3(-0.88, 0.72, 0.28), 0.20, 0.21, 5.0, 0.072,
			Vector3(-1.26, 0.48, -0.48), Vector3(0.85, 1.05, 0.54), 0.05)

	# 5. Two Small Ryukin Goldfish (琉金金鱼) & One Elegant Moon Betta (月光斗鱼)
	if ps_gold:
		_spawn_fish_one("goldfish", ps_gold, Vector3(-0.28, 0.88, 0.24), 0.20, 0.23, 5.8, 0.088,
			Vector3(-1.22, 0.42, -0.48), Vector3(1.15, 1.12, 0.56), 0.08)
		_spawn_fish_one("goldfish", ps_gold, Vector3(0.32, 0.70, -0.20), 0.17, 0.25, 6.2, 0.088,
			Vector3(-1.18, 0.40, -0.52), Vector3(1.18, 1.10, 0.54), 0.08)
	if ps_betta:
		_spawn_fish_one("betta", ps_betta, Vector3(0.06, 0.84, 0.08), 0.23, 0.21, 5.0, 0.095,
			Vector3(-0.90, 0.46, -0.45), Vector3(0.85, 1.12, 0.50), 0.14)

	# 6. Tangs, discus and koi
	if ps_btang:
		_spawn_fish_one("bluetang", ps_btang, Vector3(0.55, 0.72, 0.18), 0.20, 0.34, 8.0, 0.085,
			Vector3(-0.45, 0.36, -0.45), Vector3(1.26, 1.02, 0.54), 0.08)
		_spawn_fish_one("bluetang", ps_btang, Vector3(0.78, 0.62, -0.10), 0.17, 0.36, 8.6, 0.085,
			Vector3(-0.35, 0.34, -0.48), Vector3(1.28, 0.98, 0.52), 0.08)
	if ps_ytang:
		_spawn_fish_one("yellowtang", ps_ytang, Vector3(0.32, 0.58, 0.26), 0.18, 0.32, 7.8, 0.082,
			Vector3(-0.55, 0.34, -0.45), Vector3(1.22, 0.96, 0.54), 0.10)
		_spawn_fish_one("yellowtang", ps_ytang, Vector3(0.92, 0.78, 0.12), 0.16, 0.34, 8.4, 0.082,
			Vector3(-0.40, 0.36, -0.42), Vector3(1.25, 1.04, 0.50), 0.10)
	if ps_discus:
		_spawn_fish_one("discus", ps_discus, Vector3(-0.22, 0.68, -0.05), 0.22, 0.17, 4.4, 0.068,
			Vector3(-1.12, 0.48, -0.40), Vector3(0.62, 0.96, 0.44), 0.08)
		_spawn_fish_one("discus", ps_discus, Vector3(-0.44, 0.78, 0.12), 0.19, 0.18, 4.6, 0.068,
			Vector3(-1.12, 0.48, -0.40), Vector3(0.62, 0.96, 0.44), 0.08)
	if ps_koi:
		_spawn_fish_one("koicarp", ps_koi, Vector3(-0.68, 0.94, -0.14), 0.24, 0.22, 5.2, 0.090,
			Vector3(-1.26, 0.56, -0.48), Vector3(1.18, 1.14, 0.48), 0.06)
		_spawn_fish_one("koicarp", ps_koi, Vector3(0.24, 1.00, 0.04), 0.21, 0.23, 5.5, 0.090,
			Vector3(-1.22, 0.56, -0.48), Vector3(1.22, 1.14, 0.48), 0.06)

	for entry in Collection.ENTRIES:
		var home: Vector3 = entry[2]
		_spawn_fish_one(entry[0], Collection.model(entry[0]), home, entry[3], entry[4], entry[5], entry[6],
			Vector3(-1.24,maxf(.27,home.y-.13),-.54), Vector3(1.24,minf(1.02,home.y+.13),.54), .055)

	# 7. Procedural freshwater ornamental fish pack (斑马鱼 / 红鼻剪刀 / 熊猫鼠鱼 / 珍珠马甲)
	var fw_spawns := [
		["danio", 4, Vector3(-0.35, 0.94, 0.08), Vector3(-1.25, 0.56, -0.52), Vector3(1.25, 1.16, 0.52)],
		["rummynose", 4, Vector3(-0.55, 0.72, -0.05), Vector3(-1.30, 0.40, -0.54), Vector3(1.28, 1.12, 0.54)],
		["corydoras", 3, Vector3(-0.48, 0.24, 0.16), Vector3(-1.25, 0.18, -0.48), Vector3(1.15, 0.36, 0.48)],
		["gourami", 2, Vector3(0.18, 0.88, -0.10), Vector3(-1.05, 0.54, -0.46), Vector3(1.05, 1.12, 0.48)],
		["german_ram", 2, Vector3(0.36, 0.42, 0.18), Vector3(-1.10, 0.28, -0.44), Vector3(1.15, 0.78, 0.50)],
		["threadfin_rainbow", 4, Vector3(0.10, 0.96, 0.10), Vector3(-1.25, 0.62, -0.50), Vector3(1.25, 1.14, 0.52)],
	]
	for spec in fw_spawns:
		var fid: String = spec[0]
		var entry: Dictionary = FreshwaterPack.get_entry(fid)
		if entry.is_empty(): continue
		var count: int = int(spec[1])
		var center: Vector3 = spec[2]
		for _k in range(count):
			var off := Vector3(rng.randf_range(-0.28, 0.28), rng.randf_range(-0.08, 0.08), rng.randf_range(-0.18, 0.18))
			_spawn_procedural_fish(fid, center + off, float(entry["body_len"]), float(entry["speed"]),
				float(entry["swim_freq"]), float(entry["swim_amp"]), spec[3], spec[4], float(entry["base_emit"]))

	_refresh_school_description()

func _refresh_school_description() -> void:
	var species_set := {}
	for fish in fishes:
		species_set[fish["species"]] = true
	var critters := 0
	for id in CRITTER_GROUPS:
		if id != "pleco": critters += stock_count(id)
	if fishes.is_empty() and critters == 0:
		school_description = "空缸 · 在「布置鱼缸 → 生物」中放鱼"
	elif fishes.is_empty():
		school_description = "0 尾鱼 · %d 只虾蟹螺与奇趣生物" % critters
	else:
		school_description = "%d 物种 %d 尾鱼群 · %d 只虾蟹螺与奇趣生物" % [species_set.size(), fishes.size(), critters] if critters > 0 else "%d 物种 %d 尾鱼群 · 虾蟹螺生态" % [species_set.size(), fishes.size()]

func clear_all_livestock() -> void:
	for fish in fishes:
		var node: Node3D = fish.get("node") as Node3D
		if is_instance_valid(node):
			tank_hide_list.erase(node)
			node.queue_free()
	fishes.clear()
	freshwater_nodes.clear()
	marine_nodes.clear()
	fish_mats.clear()
	_fish_mat_cache.clear()
	if shrimp_colony and shrimp_colony.has_method("clear_all"):
		shrimp_colony.clear_all()
	if crab_colony and crab_colony.has_method("clear_all"):
		crab_colony.clear_all()
	if bottom_critters and bottom_critters.has_method("clear_all"):
		bottom_critters.clear_all()
	if exotic_fauna and exotic_fauna.has_method("clear_all"):
		exotic_fauna.clear_all()
	if designer and designer.burrow:
		designer.burrow.stop()
	_refresh_school_description()
	_apply_mood(current_mood)
	if _is_main_app and not _loading_save:
		save_tank()

func populate_default_livestock() -> void:
	var prev_loading := _loading_save
	_loading_save = true
	clear_all_livestock()
	_spawn_all_fish()
	if shrimp_colony and shrimp_colony.has_method("spawn_defaults"):
		shrimp_colony.spawn_defaults(self)
	if crab_colony and crab_colony.has_method("spawn_defaults"):
		crab_colony.spawn_defaults(self)
	if bottom_critters and bottom_critters.has_method("spawn_defaults"):
		bottom_critters.spawn_defaults()
	if exotic_fauna and exotic_fauna.has_method("spawn_defaults"):
		exotic_fauna.spawn_defaults(self)
	if designer and designer.active:
		for fish in fishes:
			if is_instance_valid(fish.node):
				fish.node.visible = false
	_apply_style(styles.detailed)
	if shrimp_colony: shrimp_colony.set_edit_mode(designer.active)
	if crab_colony: crab_colony.set_edit_mode(designer.active)
	if bottom_critters: bottom_critters.set_edit_mode(designer.active)
	if exotic_fauna: exotic_fauna.set_edit_mode(designer.active)
	_loading_save = prev_loading
	_refresh_school_description()
	_apply_mood(current_mood)
	if _is_main_app and not _loading_save:
		save_tank()

func _spawn_procedural_fish(species: String, pos: Vector3, sc: float, speed: float, freq: float, amp: float, zone_min: Vector3, zone_max: Vector3, base_emit: float) -> void:
	if not stock_specs.has(species):
		stock_specs[species] = {"scene": null, "length": sc, "speed": speed, "freq": freq, "amp": amp, "emit": base_emit, "zone_min": zone_min, "zone_max": zone_max}
	var pivot := Node3D.new()
	var is_marine := MarinePack.has_species(species)
	var inst := MarinePack.build(species, detailed_fish) if is_marine else FreshwaterPack.build(species, detailed_fish)
	var phase := rng.randf_range(0.0, TAU)
	_setup_fish_materials(inst, freq, amp, phase, base_emit)
	pivot.add_child(inst)
	pivot.position = pos
	pivot.scale = Vector3.ONE * sc
	add_child(pivot); tank_hide_list.append(pivot)
	if is_marine:
		marine_nodes.append(inst)
		pivot.set_meta("uses_marine_mesh", true)
	else:
		freshwater_nodes.append(inst)
		pivot.set_meta("uses_freshwater_mesh", true)

	var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.12, 0.12), rng.randf_range(-1.0, 1.0)).normalized()
	fishes.append({
		"species": species,
		"node": pivot,
		"pos": pos,
		"vel": dir * speed,
		"base_speed": speed,
		"zone_min": zone_min,
		"zone_max": zone_max,
		"target": Vector3(rng.randf_range(zone_min.x, zone_max.x), rng.randf_range(zone_min.y, zone_max.y), rng.randf_range(zone_min.z, zone_max.z)),
		"retarget_t": rng.randf_range(1.5, 4.5),
		"roll": 0.0,
		"home": pos,
		"swim_phase": rng.randf_range(0.0, TAU),
		"speed_var": rng.randf_range(0.90, 1.12),
		"pause_t": rng.randf_range(0.0, 2.5),
	})
	if is_marine:
		fishes.back()["swim_bounds"] = MarinePack.swim_bounds(inst)
	fish_ai.init_fish(fishes.back())

func _build_camera() -> void:
	cam_pivot = Node3D.new()
	cam_pivot.position = cam_target
	add_child(cam_pivot)

	camera = Camera3D.new()
	camera.fov = 38.0
	camera.near = 0.05
	camera.far = 80.0
	cam_pivot.add_child(camera)
	_update_camera_transform()

func _update_camera_transform() -> void:
	cam_pivot.position = cam_target
	cam_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)
	var distance := cam_dist
	if designer == null or not designer.active:
		# Keep the near plane outside the glass and left filter.
		# Preserve the requested zoom so rotating back restores it.
		var ray := cam_pivot.basis.z
		var clearance := camera.near * 2.0
		var left := -1.95 - clearance
		var right := tank_half_x + GLASS_THICKNESS + clearance
		var depth := tank_half_z + GLASS_THICKNESS + clearance
		var edge_x := right if ray.x > 0 else left
		var edge_z := depth if ray.z > 0 else -depth
		var tx := (edge_x - cam_target.x) / ray.x if absf(ray.x) > 0.00001 else INF
		var tz := (edge_z - cam_target.z) / ray.z if absf(ray.z) > 0.00001 else INF
		var ty := (tank_height + clearance - cam_target.y) / ray.y if ray.y > 0.00001 else INF
		var limit := minf(tx, minf(ty, tz))
		distance = maxf(distance, limit)
		# Keep the camera inside the enclosed sunroom walls, floor, and ceiling.
		var room_limit := INF
		if absf(ray.x) > 0.00001:
			var rx := ((7.10 if ray.x > 0.0 else -7.10) - cam_target.x) / ray.x
			if rx > 0.0: room_limit = minf(room_limit, rx)
		if absf(ray.y) > 0.00001:
			var ry := ((4.10 if ray.y > 0.0 else -1.00) - cam_target.y) / ray.y
			if ry > 0.0: room_limit = minf(room_limit, ry)
		if absf(ray.z) > 0.00001:
			var rz := ((7.05 if ray.z > 0.0 else -2.15) - cam_target.z) / ray.z
			if rz > 0.0: room_limit = minf(room_limit, rz)
		if room_limit < INF:
			distance = minf(distance, maxf(limit, room_limit))
		# At close range keep the sand in view instead of aiming through the stand.
		if ray.y < 0.0:
			var offset := ray * distance
			var lift := maxf(0.12 - cam_target.y - offset.y, 0.0)
			# The new table extends beyond the tank on all four sides.
			var pos := cam_target + offset
			var beyond := maxf(absf(pos.x) - table_half.x, absf(pos.z) - table_half.y)
			offset.y += lift * (1.0 - smoothstep(0.12, 0.82, beyond))
			cam_pivot.rotation.x = -asin(offset.normalized().y)
			distance = offset.length()
	camera.position = Vector3(0.0, 0.0, distance)
	if studio_dock != null and studio_dock.is_open:
		var rect := get_viewport().get_visible_rect().size
		var scale_per_pixel := 2.0 * distance * tan(deg_to_rad(camera.fov * 0.5)) / maxf(1.0, rect.y)
		camera.position.x = 0.0
		camera.position.y = -StudioDock.DOCK_HEIGHT * 0.34 * scale_per_pixel
	elif designer != null and designer.active and designer.use_legacy_panel:
		# Center the workbench within the part of the screen left for 3D editing.
		var rect := get_viewport().get_visible_rect().size
		var scale_per_pixel := 2.0 * distance * tan(deg_to_rad(camera.fov * 0.5)) / maxf(1.0, rect.y)
		camera.position.x = Designer.PANEL_WIDTH * 0.5 * scale_per_pixel
		camera.position.y = Designer.HEADER_HEIGHT * 0.5 * scale_per_pixel

func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	ui_canvas = canvas
	add_child(canvas)

	hud_root = Control.new()
	hud_root.theme = UITheme.build_theme()
	hud_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(hud_root)

	# --- Top-left: Airy minimal frosted badge ---
	var top_panel := PanelContainer.new()
	top_panel.position = Vector2(24, 20)
	top_panel.add_theme_stylebox_override("panel", UITheme.glass_panel(18, 12, 16))
	hud_root.add_child(top_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	top_panel.add_child(vbox)
	var title := UITheme.make_label(vbox, "琉璃生态缸", 17, UITheme.INK)
	title.tooltip_text = "单击缸内任意生物可追踪观察"

	mood_label = UITheme.make_label(vbox, "清透日光", 13, UITheme.INK_SOFT)

	# --- Top-right: Calm, spacious utility pills (Save / Creek / Ocean / Encyclopedia / Hide / Settings) ---
	var nav := PanelContainer.new()
	nav.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	nav.offset_left = -562
	nav.offset_right = -24
	nav.offset_top = 20
	nav.add_theme_stylebox_override("panel", UITheme.glass_panel(12, 8, 22))
	hud_root.add_child(nav)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	nav.add_child(actions)

	designer = Designer.new()
	designer.styles = styles
	designer.generator.styles = styles

	save_nav_btn = UITheme.make_button(actions, "保存", func() -> void: save_tank(), "ghost", 14)
	UITheme.make_button(actions, "小溪野采", _open_creek, "chip", 14)
	UITheme.make_button(actions, "海洋世界", _open_ocean, "chip", 14)
	UITheme.make_button(actions, "图鉴", _open_showroom, "ghost", 14)
	UITheme.make_button(actions, "隐藏界面", _toggle_hud_visibility, "ghost", 14)
	var settings_btn := UITheme.make_button(actions, "设置", _toggle_settings_popover, "pill", 14)
	settings_btn.toggle_mode = true

	# --- Floating Home Toast (celebrates wild catches brought home) ---
	home_toast_panel = PanelContainer.new()
	home_toast_panel.anchor_left = 0.5
	home_toast_panel.anchor_right = 0.5
	home_toast_panel.anchor_top = 0.0
	home_toast_panel.anchor_bottom = 0.0
	home_toast_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	home_toast_panel.offset_top = 24
	home_toast_panel.add_theme_stylebox_override("panel", UITheme.glass_panel(20, 10, 22))
	home_toast_panel.visible = false
	home_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(home_toast_panel)
	home_toast_lbl = UITheme.make_label(home_toast_panel, "", 14, UITheme.INK)

	# --- Settings Popover (Style Low/Fine, Advanced Sand Grid, Shortcuts) ---
	settings_popover = PanelContainer.new()
	settings_popover.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	settings_popover.offset_left = -332
	settings_popover.offset_right = -24
	settings_popover.offset_top = 80
	settings_popover.add_theme_stylebox_override("panel", UITheme.glass_panel(20, 18, 18))
	settings_popover.visible = false
	settings_popover.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_root.add_child(settings_popover)

	var set_box := VBoxContainer.new()
	set_box.add_theme_constant_override("separation", 14)
	settings_popover.add_child(set_box)

	UITheme.make_label(set_box, "画面风格", 13, UITheme.INK_SOFT)
	var style_row := HBoxContainer.new()
	style_row.add_theme_constant_override("separation", 10)
	set_box.add_child(style_row)
	style_fine_btn = UITheme.make_button(style_row, "精细模型", func() -> void: styles.set_style(true), "chip", 13)
	style_fine_btn.toggle_mode = true
	style_fine_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_low_btn = UITheme.make_button(style_row, "低模风格", func() -> void: styles.set_style(false), "chip", 13)
	style_low_btn.toggle_mode = true
	style_low_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	UITheme.make_label(set_box, "底砂网格精度（高级）", 13, UITheme.INK_SOFT)
	var res_row := HBoxContainer.new()
	res_row.add_theme_constant_override("separation", 8)
	set_box.add_child(res_row)
	for ro in [["低", 48, 26], ["中", 84, 46], ["高", 120, 66]]:
		var tnx: int = int(ro[1])
		var tnz: int = int(ro[2])
		var rb := UITheme.make_button(res_row, String(ro[0]), func() -> void: designer.resample_and_remesh(tnx, tnz, 2), "chip", 13)
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sand_adv_row := HBoxContainer.new()
	sand_adv_row.add_theme_constant_override("separation", 10)
	set_box.add_child(sand_adv_row)
	var remesh_btn := UITheme.make_button(sand_adv_row, "平滑重构底砂", func() -> void: designer.resample_and_remesh(designer.sand.nx, designer.sand.nz, 4), "default", 13)
	remesh_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var smooth_chk := CheckButton.new()
	smooth_chk.text = "平滑着色"
	smooth_chk.button_pressed = true
	smooth_chk.toggled.connect(func(on: bool) -> void:
		designer.smooth_sand_shading = on
		if designer.live_sand_mi and designer.live_sand_mi.material_override is ShaderMaterial:
			(designer.live_sand_mi.material_override as ShaderMaterial).set_shader_parameter("facet_blend", (0.0 if styles.detailed else 0.35) if on else 1.0)
	)
	set_box.add_child(smooth_chk)

	generator_btn = UITheme.make_button(set_box, "打开程序化造景生成器", func() -> void:
		settings_popover.hide()
		_open_generator()
	, "default", 13)
	generator_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var shortcut_lbl := UITheme.make_label(set_box, "Space 投喂 · 1/2/3 灯光 · F 水流\nTab 布置 · I 图鉴 · H 隐藏 · R 复位", 12, UITheme.INK_MUTED)
	shortcut_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# --- Bottom-center Watch Mode Capsule (spacious, zero dropdowns!) ---
	watch_dock = PanelContainer.new()
	watch_dock.anchor_left = 0.5; watch_dock.anchor_right = 0.5
	watch_dock.anchor_top = 1.0; watch_dock.anchor_bottom = 1.0
	watch_dock.grow_horizontal = Control.GROW_DIRECTION_BOTH
	watch_dock.offset_top = -76; watch_dock.offset_bottom = -20
	watch_dock.add_theme_stylebox_override("panel", UITheme.glass_panel(16, 10, 26))
	watch_dock.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_root.add_child(watch_dock)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 10)
	watch_dock.add_child(hbox)

	# Lighting mood pills
	var moods := ["日光", "暮光", "荧光"]
	mood_buttons.clear()
	for i in range(moods.size()):
		var idx := i
		var btn := UITheme.make_button(hbox, moods[i], func() -> void: _apply_mood(idx), "chip", 14)
		btn.toggle_mode = true
		mood_buttons.append(btn)

	# Flow pill
	filter_btn = UITheme.make_button(hbox, "水流 · 强", _toggle_filter_flow, "pill", 14)

	# Tide pill (visible only in tidal tank)
	tide_btn = UITheme.make_button(hbox, "退潮", _toggle_tidal_test, "pill", 14)
	tide_btn.visible = false

	# Food selector: hidden compatibility OptionButton + spacious visual pill popover!
	food_selector = OptionButton.new()
	food_selector.visible = false
	hud_root.add_child(food_selector)
	var food_ids: Array[String] = FoodCatalog.get_all_ids()
	for fi in range(food_ids.size()):
		var fid: String = food_ids[fi]
		food_selector.add_item(FoodCatalog.get_label(fid))
		food_selector.set_item_metadata(fi, fid)
		if fid == selected_food_type:
			food_selector.select(fi)
	food_selector.item_selected.connect(func(idx: int) -> void:
		var meta: Variant = food_selector.get_item_metadata(idx)
		if meta != null:
			_select_food_type(String(meta))
	)

	food_chip_btn = UITheme.make_button(hbox, FoodCatalog.get_label(selected_food_type), _toggle_food_popover, "chip", 13)
	food_chip_btn.tooltip_text = "切换投喂饲料"

	UITheme.make_button(hbox, "投喂", func() -> void: _drop_food_pellets(), "pill", 14)

	# Unified primary entry: opens StudioDock (Livestock + Scenery + Sand + Edit + Tank)
	design_btn = UITheme.make_button(hbox, "布置鱼缸", func() -> void: _open_studio("livestock"), "primary", 14)
	design_btn.custom_minimum_size.x = 108

	# --- Floating Food Pill Popover (Zero Dropdown!) ---
	food_popover = PanelContainer.new()
	food_popover.anchor_left = 0.5; food_popover.anchor_right = 0.5
	food_popover.anchor_top = 1.0; food_popover.anchor_bottom = 1.0
	food_popover.grow_horizontal = Control.GROW_DIRECTION_BOTH
	food_popover.offset_top = -138; food_popover.offset_bottom = -88
	food_popover.add_theme_stylebox_override("panel", UITheme.glass_panel(14, 8, 22))
	food_popover.visible = false
	food_popover.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_root.add_child(food_popover)

	var food_row := HBoxContainer.new()
	food_row.add_theme_constant_override("separation", 8)
	food_popover.add_child(food_row)
	food_pill_btns.clear()
	for fid in food_ids:
		var f_id: String = fid
		var fb := UITheme.make_button(food_row, FoodCatalog.get_label(f_id), func() -> void:
			_select_food_type(f_id)
			food_popover.hide()
		, "chip", 13)
		fb.toggle_mode = true
		fb.button_pressed = (f_id == selected_food_type)
		food_pill_btns[f_id] = fb

	# --- Zen mode restore pill (shown only when HUD is hidden) ---
	zen_restore_btn = Button.new()
	zen_restore_btn.text = "显示界面"
	zen_restore_btn.theme = hud_root.theme
	UITheme.style_button(zen_restore_btn, "pill", 18, 16, 8)
	zen_restore_btn.anchor_left = 1.0; zen_restore_btn.anchor_right = 1.0
	zen_restore_btn.anchor_top = 1.0; zen_restore_btn.anchor_bottom = 1.0
	zen_restore_btn.offset_left = -124; zen_restore_btn.offset_right = -24
	zen_restore_btn.offset_top = -56; zen_restore_btn.offset_bottom = -20
	zen_restore_btn.visible = false
	zen_restore_btn.pressed.connect(_toggle_hud_visibility)
	canvas.add_child(zen_restore_btn)

	add_child(designer)
	designer.apply_requested.connect(_toggle_design_mode)
	designer.plant_created.connect(_apply_caustics_recursive)
	styles.changed.connect(_apply_style)
	designer.setup(self, shader_caustics, orig_sand_inst, ui_canvas, tank_hide_list, default_scape_list)
	for group in default_scape_list:
		if "rocks" in group.scene_file_path:
			for rock in group.get_children():
				var form := Designer.Template.ROCK_IDS.find(str(rock.name))
				if form<0: continue
				var preset := Designer.Template.new()
				preset.rock_form=form
				preset.rock_variation=0.
				preset.rock_yaw=fposmod(rock.rotation.y,TAU)
				designer.register_preset(rock,1,preset,Designer.Template.ROCK_NAMES[form])
		elif "driftwood" in group.scene_file_path:
			designer.register_preset(group,2,null,"沉木组合",Vector3(-1.08,.1,-.26))
		elif "corals" in group.scene_file_path:
			designer.register_preset(group,3,null,"珊瑚组合",Vector3(.95,.12,.1))
		else:
			for plant in group.get_children():
				var preset := Designer.Template.new()
				preset.plant_index=plant.get_meta("plant_index")
				preset.plant_scale=plant.scale.x
				plant.position.y=designer.get_sand_height_at(plant.position.x,plant.position.z)-.01
				designer.register_preset(plant,3,preset,Designer.PLANT_ASSETS[preset.plant_index].name.get_slice(" ",0))
	designer._relist()
	caustics_mats.append(designer.live_sand_mi.material_override as ShaderMaterial)
	designer.generator.closed.connect(_on_generator_closed)
	var config := ConfigFile.new()
	config.load("user://model_style.cfg")
	styles.set_style(detailed_fish and detailed_plants and config.get_value("models","detailed",true))
	styles.changed.connect(_save_style)
	tidal_tank = TidalTank.new()
	add_child(tidal_tank)
	tidal_tank.setup(shader_water, shader_caustics, glass_pane_mat, glass_edge_mat)
	filter_sys = FilterSystem.new()
	add_child(filter_sys)
	filter_sys.setup()
	_sync_filter_params()
	designer.filter_mode_changed.connect(_on_filter_mode_changed)
	var spawn_defaults_now: bool = not _is_main_app
	shrimp_colony = ShrimpColony.new()
	add_child(shrimp_colony)
	shrimp_colony.setup(self, shader_caustics, styles.detailed, spawn_defaults_now)
	crab_colony = CrabColony.new()
	add_child(crab_colony)
	crab_colony.setup(self, shader_caustics, styles.detailed, spawn_defaults_now)
	bottom_critters = BottomCritters.new()
	add_child(bottom_critters)
	bottom_critters.setup(self, shader_caustics, styles.detailed, spawn_defaults_now)
	wall_algae = WallAlgae.new()
	add_child(wall_algae)
	wall_algae.setup(self)
	if ExoticFaunaPack:
		exotic_fauna = ExoticFaunaPack.new()
		add_child(exotic_fauna)
		exotic_fauna.setup(self, shader_caustics, styles.detailed, spawn_defaults_now)
	_refresh_school_description()
	designer.tank_mode_changed.connect(_on_tank_mode_changed)
	if designer.tide_test_btn:
		for conn in designer.tide_test_btn.pressed.get_connections():
			designer.tide_test_btn.pressed.disconnect(conn.callable)
		designer.tide_test_btn.pressed.connect(_toggle_tidal_test)
	if designer.tide_auto_chk:
		designer.tide_auto_chk.toggled.connect(func(on): tidal_tank.auto_cycle = on)
	designer.start_blank_empty_scene()
	designer.save_requested.connect(func() -> void: save_tank())
	designer.load_requested.connect(func() -> void: load_tank())
	designer.clear_livestock_requested.connect(func() -> void: clear_all_livestock())
	designer.default_livestock_requested.connect(func() -> void: populate_default_livestock())
	_record_initial_stock()
	designer.refresh_save_buttons(TankStorage.has_save())
	if _is_main_app and TankStorage.has_save():
		load_tank()
	studio_dock = StudioDock.new()
	ui_canvas.add_child(studio_dock)
	studio_dock.setup(self, designer)
	studio_dock.close_requested.connect(_close_studio)
	studio_dock.save_requested.connect(func() -> void: save_tank())
	studio_dock.showroom_requested.connect(_open_showroom_at)
	studio_dock.generator_requested.connect(_open_generator_tool)
	studio_dock.tab_changed.connect(_on_studio_tab_changed)
	designer.ui_state_changed.connect(func() -> void:
		if studio_dock and studio_dock.is_open:
			studio_dock.refresh_edit_panel()
	)
	_sync_style_buttons()
	_refresh_obstacles()
	get_viewport().size_changed.connect(_update_camera_transform)

func _record_initial_stock() -> void:
	_initial_stock.clear()
	for sid_v: Variant in stock_specs:
		var sid: String = String(sid_v)
		_initial_stock[sid] = stock_count(sid)
	for cid_v: Variant in CRITTER_GROUPS:
		var cid: String = String(cid_v)
		if not _initial_stock.has(cid):
			_initial_stock[cid] = stock_count(cid)

func save_tank(path: String = TankStorage.DEFAULT_PATH) -> bool:
	var ok: bool = TankStorage.save_tank(self, path)
	if ok:
		if designer != null:
			designer.refresh_save_buttons(TankStorage.has_save())
			if designer.active:
				designer._update_status("已持久化保存当前鱼缸！")
		if save_nav_btn != null:
			save_nav_btn.text = "已保存 ✓"
			get_tree().create_timer(1.8).timeout.connect(func() -> void:
				if is_instance_valid(save_nav_btn):
					save_nav_btn.text = "保存"
			)
	return ok

func load_tank(path: String = TankStorage.DEFAULT_PATH) -> bool:
	var ok: bool = TankStorage.load_tank(self, path)
	if ok and designer != null:
		designer.refresh_save_buttons(TankStorage.has_save())
		if designer.active:
			designer._update_status("已读取鱼缸存档！")
	return ok

func _on_tank_mode_changed(mode: int) -> void:
	var is_tidal := (mode == 2)
	if is_tidal:
		# 切回标准台面尺寸，让 7 字形潮汐缸严丝合缝落在日光桌面与防震垫上
		designer.sand.sand_w = DEFAULT_HALF.x * 2.0
		designer.sand.sand_d = DEFAULT_HALF.y * 2.0
		designer.tank_h = DEFAULT_HEIGHT
		_fit_tank_to_sand()
	if tidal_tank:
		tidal_tank.set_active(is_tidal)
		tidal_tank.set_edit_mode(designer.active)
		if is_tidal:
			tidal_tank.reset_tide()
	if is_tidal and filter_sys and filter_sys.mode == FilterSystem.Mode.LILY_PIPE:
		designer.set_filter_mode(FilterSystem.Mode.TIDAL_PUMP)
	for n in tank_hide_list:
		if is_instance_valid(n):
			n.visible = not designer.active
	_apply_filter_visibility()
	for w in rect_water_nodes:
		if is_instance_valid(w):
			w.visible = (not is_tidal) and (not designer.active)
	for g in rect_glass_nodes:
		if is_instance_valid(g):
			g.visible = not is_tidal
	if tide_btn:
		tide_btn.visible = is_tidal
		var dock := tide_btn.get_parent().get_parent() as Control
		if dock:
			dock.offset_left = -520 if is_tidal else -415
			dock.offset_right = 520 if is_tidal else 415
	_sync_filter_params()
	_refresh_tide_buttons()
	food_registry.clear_all()
	nav_cache.invalidate()
	if shrimp_colony and shrimp_colony.has_method("clear_foraging"):
		shrimp_colony.clear_foraging()
	if crab_colony and crab_colony.has_method("clear_foraging"):
		crab_colony.clear_foraging()
	if bottom_critters and bottom_critters.has_method("clear_foraging"):
		bottom_critters.clear_foraging()

func _on_filter_mode_changed(fmode: int) -> void:
	if filter_sys == null:
		return
	filter_sys.set_mode(fmode)
	_apply_filter_visibility()
	_sync_filter_params()
	if filter_btn:
		var state := "强" if filter_flow_enabled else "柔"
		filter_btn.text = "🌊 %s: %s (F)" % [FilterSystem.NAMES[fmode], state]

func _apply_filter_visibility() -> void:
	if filter_sys == null:
		return
	var show_lily := (not designer.active) and (filter_sys.mode == FilterSystem.Mode.LILY_PIPE)
	for fp in filter_parts:
		if is_instance_valid(fp):
			fp.visible = show_lily
	filter_sys.set_edit_mode(designer.active)

func _sync_filter_params() -> void:
	if filter_sys == null:
		return
	filter_sys.flow_enabled = filter_flow_enabled
	var is_tidal := tidal_tank != null and tidal_tank.active
	var wy: float = tidal_tank.water_y if is_tidal else water_level
	var previous_origin := flow_origin
	flow_origin = filter_sys.get_flow_origin(tank_half_x, wy, is_tidal)
	var fdir: Vector3 = filter_sys.get_flow_dir()
	var fs: float = filter_sys.get_flow_strength()
	var ws: float = filter_sys.get_wave_speed()
	var wh: float = filter_sys.get_wave_height()
	for wm in [water_mat, tidal_tank.water_mat if tidal_tank else null]:
		if wm:
			wm.set_shader_parameter("flow_origin", Vector2(flow_origin.x, flow_origin.z))
			wm.set_shader_parameter("flow_dir", Vector2(fdir.x, fdir.z).normalized())
			wm.set_shader_parameter("flow_strength", fs)
			wm.set_shader_parameter("wave_speed", ws)
			wm.set_shader_parameter("wave_height", wh)
	# Pulsing pumps vary strength every frame but keep the same direction.
	var changed := synced_flow_materials != caustics_mats.size()
	if changed or previous_origin != flow_origin:
		for cm in caustics_mats:
			cm.set_shader_parameter("flow_origin", flow_origin)
	if changed or _last_flow_dir != fdir:
		for cm in caustics_mats:
			cm.set_shader_parameter("flow_dir", fdir)
	if changed or _last_flow_strength != fs:
		for cm in caustics_mats:
			cm.set_shader_parameter("flow_strength", fs)
	_last_flow_dir = fdir
	_last_flow_strength = fs
	synced_flow_materials = caustics_mats.size()
	if pipe_glass_mat:
		pipe_glass_mat.set_shader_parameter("flow_speed", 3.2 if filter_flow_enabled else 0.6)

func _toggle_tidal_test() -> void:
	if tidal_tank == null or not tidal_tank.active:
		return
	tidal_tank.toggle_tide()
	if designer and designer.tide_auto_chk:
		designer.tide_auto_chk.set_pressed_no_signal(false)
	_refresh_tide_buttons()

func _refresh_tide_buttons() -> void:
	if tidal_tank == null or not tidal_tank.active:
		return
	var is_high := tidal_tank.target_tide > 0.5
	var next_label := "退潮" if is_high else "涨潮"
	var status := tidal_tank.get_tide_status_text()
	if tide_btn:
		tide_btn.text = "%s · %s" % [next_label, status]
	if designer and designer.tide_test_btn:
		designer.tide_test_btn.text = next_label
	if designer and designer.tide_status_lbl:
		designer.tide_status_lbl.text = "潮汐状态：" + status
	if studio_dock:
		studio_dock.sync_from_world()

func _save_style(value: bool) -> void:
	var config := ConfigFile.new()
	config.set_value("models","detailed",value)
	config.save("user://model_style.cfg")

func _apply_style(value: bool) -> void:
	water_grid.subdivide_width = 104 if value else 32
	water_grid.subdivide_depth = 58 if value else 18
	for glass in [glass_pane_mat,glass_edge_mat]:
		glass.set_shader_parameter("faceted",not value)
	for i in range(room_models.size()):
		room_models[i].visible = i == int(value)
	for model in equipment:
		styles.apply(model,"hardware")
	for fish in fishes:
		# The procedural packs provide both meshes without subdivision.
		if not fish.node.has_meta("uses_freshwater_mesh") and not fish.node.has_meta("uses_marine_mesh"):
			styles.apply(fish.node,"fish")
	for fn in freshwater_nodes:
		FreshwaterPack.set_detailed(fn, value)
	for mn in marine_nodes:
		MarinePack.set_detailed(mn, value)
	if tidal_tank:
		tidal_tank.set_detailed(value)
	if shrimp_colony:
		shrimp_colony.set_detailed(value)
	if crab_colony:
		crab_colony.set_detailed(value)
	if bottom_critters:
		bottom_critters.set_detailed(value)
	if exotic_fauna:
		exotic_fauna.set_detailed(value)
	for model in default_scape_list:
		var kind := "plant"
		if "rocks" in model.scene_file_path: kind = "stone"
		if "driftwood" in model.scene_file_path: kind = "wood"
		styles.apply(model,kind)
	designer.apply_style(value)
	_sync_style_buttons()

func _sync_style_buttons() -> void:
	if style_fine_btn:
		style_fine_btn.set_pressed_no_signal(styles.detailed)
	if style_low_btn:
		style_low_btn.set_pressed_no_signal(not styles.detailed)

func _select_food_type(fid: String) -> void:
	selected_food_type = fid
	if food_chip_btn:
		food_chip_btn.text = FoodCatalog.get_label(fid)
	for k in food_pill_btns:
		food_pill_btns[k].set_pressed_no_signal(k == fid)
	if food_selector:
		for i in range(food_selector.item_count):
			if String(food_selector.get_item_metadata(i)) == fid:
				food_selector.select(i)
				break

func _toggle_food_popover() -> void:
	if food_popover == null:
		return
	food_popover.visible = not food_popover.visible
	if food_popover.visible and settings_popover:
		settings_popover.hide()

func _toggle_settings_popover() -> void:
	if settings_popover == null:
		return
	settings_popover.visible = not settings_popover.visible
	if settings_popover.visible and food_popover:
		food_popover.hide()

func _toggle_hud_visibility() -> void:
	if hud_root == null:
		return
	hud_root.visible = not hud_root.visible
	if not hud_root.visible:
		if settings_popover: settings_popover.hide()
		if food_popover: food_popover.hide()
	if zen_restore_btn:
		zen_restore_btn.visible = not hud_root.visible and (studio_dock == null or not studio_dock.is_open)

func _open_studio(tab_id: String = "livestock") -> void:
	focus.stop(self)
	if studio_dock == null:
		return
	if food_popover: food_popover.hide()
	if settings_popover: settings_popover.hide()
	if watch_dock: watch_dock.hide()
	if zen_restore_btn: zen_restore_btn.hide()
	hud_root.visible = true
	studio_dock.open_on_tab(tab_id)
	_update_camera_transform()

func _close_studio() -> void:
	if studio_dock != null:
		studio_dock.close_dock()
	if designer != null and designer.active:
		_set_workbench_active(false)
	if watch_dock: watch_dock.show()
	hud_root.visible = true
	if zen_restore_btn: zen_restore_btn.hide()
	_update_camera_transform()

func _on_studio_tab_changed(_tab_id: String, needs_workbench: bool) -> void:
	if designer != null and designer.active != needs_workbench:
		_set_workbench_active(needs_workbench)
	_update_camera_transform()

func _open_showroom_at(species_id: String = "") -> void:
	if studio_dock != null and studio_dock.is_open and designer != null and designer.active:
		_set_workbench_active(false)
	_open_showroom()
	if is_instance_valid(showroom) and not species_id.is_empty():
		showroom.inspect(species_id)

func _open_generator_tool(tool_idx: int) -> void:
	focus.stop(self)
	if designer == null or designer.generator.visible:
		return
	is_dragging = false
	if studio_dock != null and studio_dock.is_open:
		studio_dock.hide()
	if not designer.active:
		restore_hud = hud_root.visible
		hud_root.hide()
	designer.open_generator(tool_idx)

func _open_showroom() -> void:
	focus.stop(self)
	if is_instance_valid(showroom) or is_instance_valid(creek) or is_instance_valid(ocean) or designer.active or designer.generator.visible: return
	is_dragging = false
	var panel := preload("res://scripts/fish_showroom.gd").new()
	showroom = panel
	ui_canvas.add_child(panel)
	panel.setup(self)

func _open_creek() -> void:
	focus.stop(self)
	if is_instance_valid(creek) or is_instance_valid(ocean) or is_instance_valid(showroom) or designer.generator.visible:
		return
	is_dragging = false
	if food_popover: food_popover.hide()
	if settings_popover: settings_popover.hide()
	if studio_dock != null and studio_dock.is_open:
		_close_studio()
	var scene := CreekForaging.new()
	creek = scene
	ui_canvas.add_child(scene)
	scene.finished.connect(_on_creek_finished)
	scene.setup(self)

func _open_ocean() -> void:
	focus.stop(self)
	if is_instance_valid(ocean) or is_instance_valid(creek) or is_instance_valid(showroom) or designer.generator.visible:
		return
	is_dragging = false
	if food_popover: food_popover.hide()
	if settings_popover: settings_popover.hide()
	if studio_dock != null and studio_dock.is_open:
		_close_studio()
	var scene := OceanWorld.new()
	ocean = scene
	ui_canvas.add_child(scene)
	scene.finished.connect(_on_ocean_finished)
	scene.setup(self)

func _on_ocean_finished(catches: Dictionary) -> void:
	if catches.is_empty():
		return
	var summary_parts: Array[String] = []
	var name_map := {}
	var sr := preload("res://scripts/fish_showroom.gd")
	name_map.merge(sr.CLASSICS)
	name_map.merge(sr.INVERTEBRATES)
	name_map.merge(sr.EXOTICS)
	for entry in sr.Collection.ENTRIES:
		name_map[String(entry[0])] = String(entry[1])
	for entry in sr.Pack.ENTRIES:
		name_map[String(entry.id)] = String(entry.name)
	for entry: Dictionary in MarinePack.ENTRIES:
		name_map[String(entry["id"])] = String(entry["name"])
	for sid_v in catches:
		var sid: String = String(sid_v)
		var cnt: int = int(catches[sid])
		if cnt <= 0:
			continue
		var err := release_fish(sid, cnt)
		if err.is_empty():
			summary_parts.append("%s ×%d" % [String(name_map.get(sid, sid)), cnt])
	if studio_dock:
		studio_dock.refresh_bio_counts()
	_refresh_school_description()
	if _is_main_app:
		save_tank()
	if not summary_parts.is_empty() and home_toast_panel and home_toast_lbl:
		home_toast_lbl.text = "深海归来 · 已放入 " + "、".join(summary_parts)
		home_toast_panel.show()
		_home_toast_t = 4.0

func _on_creek_finished(catches: Dictionary) -> void:
	if catches.is_empty():
		return
	var summary_parts: Array[String] = []
	var name_map := {}
	var sr := preload("res://scripts/fish_showroom.gd")
	name_map.merge(sr.CLASSICS)
	name_map.merge(sr.INVERTEBRATES)
	name_map.merge(sr.EXOTICS)
	for entry in sr.Collection.ENTRIES:
		name_map[String(entry[0])] = String(entry[1])
	for entry in sr.Pack.ENTRIES:
		name_map[String(entry.id)] = String(entry.name)
	name_map["pleco"] = "胡子异形"
	for sid_v in catches:
		var sid: String = String(sid_v)
		var cnt: int = int(catches[sid])
		if cnt <= 0:
			continue
		var err := release_fish(sid, cnt)
		if err.is_empty():
			summary_parts.append("%s ×%d" % [String(name_map.get(sid, sid)), cnt])
	if studio_dock:
		studio_dock.refresh_bio_counts()
	_refresh_school_description()
	if _is_main_app:
		save_tank()
	if not summary_parts.is_empty() and home_toast_panel and home_toast_lbl:
		home_toast_lbl.text = "野采满载而归 · 已放入 " + "、".join(summary_parts)
		home_toast_panel.show()
		_home_toast_t = 4.0

func critter_colony(id: String) -> Node3D:
	match CRITTER_GROUPS.get(id, ""):
		"shrimp": return shrimp_colony
		"crab": return crab_colony
		"snail": return bottom_critters
		"exotic": return exotic_fauna
	return null

func stock_count(id: String) -> int:
	if id == "ray": return int(designer.burrow.visible)
	if id == "pleco": return bottom_critters._plecos.size()
	if CRITTER_GROUPS.has(id):
		var colony = critter_colony(id)
		if colony == null or not colony.has_method("count_species"): return 0
		return int(colony.count_species(id))
	var n := 0
	for fish in fishes:
		if fish.species == id: n += 1
	return n

func release_fish(id: String, count: int) -> String:
	if count <= 0: return "数量无效"
	_refresh_obstacles()
	if id == "ray":
		if tidal_tank.active: return "魟鱼需要普通缸的连续砂面"
		if designer.burrow.visible: return "缸里已有魟鱼"
		designer.demo_burrow()
		if not designer.burrow.visible: return "请先在前景留出一片空砂面"
		if _is_main_app and not _loading_save:
			save_tank()
		return ""
	if CRITTER_GROUPS.has(id) and id != "pleco":
		return release_critter(id, count)
	if not stock_specs.has(id) and id != "pleco": return "未找到鱼种"
	var tidal: bool = tidal_tank.active
	var top := habitat.water_y - 0.14
	var right := minf(tank_half_x - 0.20, tidal_tank.DROP_X - 0.24) if tidal else tank_half_x - 0.20
	var points: Array[Vector3] = []
	for i in count:
		var chosen := false
		# Tier 1: spacious placement away from new batch peers and hardscape.
		for attempt in 30:
			var x := rng.randf_range(-tank_half_x + 0.20, right)
			var z := rng.randf_range(-tank_half_z * 0.45, tank_half_z * 0.72)
			var floor_y := habitat.sand_y(x, z)
			var low := maxf(0.24, floor_y + 0.13)
			if low > top: continue
			var pos := Vector3(x, clampf(top * 0.8, low, top), z)
			if id == "pleco": pos.y = floor_y
			if id in ["corydoras", "mandarin"]: pos.y = low
			var clear := true
			for p in points:
				if p.distance_to(pos) < 0.12:
					clear = false
					break
			if clear and not hardscape.push(pos, 0.09).is_zero_approx(): clear = false
			if clear:
				points.append(pos)
				chosen = true
				break
		# Tier 2: tighter spacing for large batches.
		if not chosen:
			for attempt in 25:
				var x := rng.randf_range(-tank_half_x + 0.16, right)
				var z := rng.randf_range(-tank_half_z * 0.65, tank_half_z * 0.78)
				var floor_y := habitat.sand_y(x, z)
				var low := maxf(0.24, floor_y + 0.13)
				if low > top: continue
				var pos := Vector3(x, clampf(rng.randf_range(low, top), low, top), z)
				if id == "pleco": pos.y = floor_y
				if id in ["corydoras", "mandarin"]: pos.y = low
				var clear := true
				for p in points:
					if p.distance_to(pos) < 0.04:
						clear = false
						break
				if clear and not hardscape.push(pos, 0.05).is_zero_approx(): clear = false
				if clear:
					points.append(pos)
					chosen = true
					break
		# Tier 3: allow overlapping placement, still respecting hardscape and water bounds.
		if not chosen:
			for attempt in 20:
				var x := rng.randf_range(-tank_half_x + 0.16, right)
				var z := rng.randf_range(-tank_half_z * 0.65, tank_half_z * 0.78)
				var floor_y := habitat.sand_y(x, z)
				var low := maxf(0.24, floor_y + 0.13)
				if low > top: continue
				var pos := Vector3(x, clampf(rng.randf_range(low, top), low, top), z)
				pos += hardscape.push(pos, 0.06)
				pos.x = clampf(pos.x, -tank_half_x + 0.16, right)
				pos.z = clampf(pos.z, -tank_half_z * 0.65, tank_half_z * 0.78)
				floor_y = habitat.sand_y(pos.x, pos.z)
				low = maxf(0.24, floor_y + 0.13)
				if low > top: continue
				pos.y = floor_y if id == "pleco" else (low if id in ["corydoras", "mandarin"] else clampf(pos.y, low, top))
				points.append(pos)
				chosen = true
				break
		if not chosen: return "当前水位过低，暂无可用空间"
	for pos in points:
		if id == "pleco":
			bottom_critters.add_pleco({"x":pos.x,"z":pos.z,"yaw":rng.randf_range(-PI,PI),"scale":1.0,"rest":2.0})
			continue
		var spec: Dictionary = stock_specs[id]
		var zmin: Vector3 = spec.zone_min
		var zmax: Vector3 = spec.zone_max
		if spec.scene:
			_spawn_fish_one(id, spec.scene, pos, spec.length, spec.speed, spec.freq, spec.amp, zmin, zmax, spec.emit)
			styles.apply(fishes.back().node,"fish")
		else:
			_spawn_procedural_fish(id, pos, spec.length, spec.speed, spec.freq, spec.amp, zmin, zmax, spec.emit)
			if MarinePack.has_species(id):
				MarinePack.set_detailed(marine_nodes.back(), styles.detailed)
			else:
				FreshwaterPack.set_detailed(freshwater_nodes.back(), styles.detailed)
		if designer != null and designer.active:
			fishes.back().node.visible = false
		_add_ripple(pos.x, pos.z, 0.72)
	if id == "pleco" and bottom_critters != null:
		bottom_critters.set_detailed(styles.detailed)
		bottom_critters.set_edit_mode(designer.active)
	_refresh_school_description()
	_apply_mood(current_mood)
	if _is_main_app and not _loading_save:
		save_tank()
	return ""

# Shrimp, crabs, snails and exotic fauna choose their own sand or water positions.
func release_critter(id: String, count: int) -> String:
	if count <= 0: return "数量无效"
	var colony = critter_colony(id)
	if colony == null: return "该生物暂未加入鱼缸"
	var added := 0
	for i in count:
		var ok := false
		match CRITTER_GROUPS[id]:
			"shrimp":
				if colony.has_method("add_shrimp"): ok = colony.add_shrimp(id, self)
			"crab":
				if colony.has_method("add_crab"): ok = colony.add_crab(id, self)
			"exotic":
				if colony.has_method("add_creature"): ok = colony.add_creature(id, self)
			"snail":
				if colony.has_method("add_snail"):
					var before := stock_count(id)
					colony.add_snail(id, {})
					ok = stock_count(id) > before
		if ok: added += 1
	if added == 0: return "空间不足，请调整造景或稍后再试"
	if colony.has_method("set_detailed"): colony.set_detailed(styles.detailed)
	if colony.has_method("set_edit_mode"): colony.set_edit_mode(designer.active)
	_refresh_school_description()
	_apply_mood(current_mood)
	if _is_main_app and not _loading_save:
		save_tank()
	return "" if added == count else "空间有限，仅放入 %d 只" % added

func remove_fish(id: String, count: int) -> String:
	if count <= 0: return "数量无效"
	if focus != null:
		focus.stop(self)
	if id == "ray":
		if designer == null or designer.burrow == null or not designer.burrow.visible:
			return "缸内暂无魟鱼"
		designer.burrow.stop()
		_refresh_school_description()
		_apply_mood(current_mood)
		if _is_main_app and not _loading_save:
			save_tank()
		return ""
	if id == "pleco":
		if bottom_critters == null:
			return "缸内暂无该生物"
		var removed_pleco: int = bottom_critters.remove_species("pleco", count)
		if removed_pleco == 0:
			return "缸内暂无该生物"
		_refresh_school_description()
		_apply_mood(current_mood)
		if _is_main_app and not _loading_save:
			save_tank()
		return ""
	if CRITTER_GROUPS.has(id):
		var colony = critter_colony(id)
		if colony == null or not colony.has_method("remove_species"):
			return "该生物暂不支持移出"
		var removed_c: int = colony.remove_species(id, count)
		if removed_c == 0:
			return "缸内暂无该生物"
		_refresh_school_description()
		_apply_mood(current_mood)
		if _is_main_app and not _loading_save:
			save_tank()
		return ""
	var removed := 0
	for i in range(fishes.size() - 1, -1, -1):
		if fishes[i].species == id:
			var node: Node3D = fishes[i].get("node") as Node3D
			if is_instance_valid(node):
				tank_hide_list.erase(node)
				for child in node.get_children():
					freshwater_nodes.erase(child)
					marine_nodes.erase(child)
				node.queue_free()
			fishes.remove_at(i)
			removed += 1
			if removed >= count:
				break
	if removed == 0:
		return "缸内暂无该生物"
	_refresh_school_description()
	_apply_mood(current_mood)
	if _is_main_app and not _loading_save:
		save_tank()
	return ""

func _open_generator() -> void:
	_open_generator_tool(2 if designer.current_tool == 2 else 1)

func _on_generator_closed(result: Resource, tool: int) -> void:
	if studio_dock != null and studio_dock.is_open:
		studio_dock.show()
		hud_root.visible = true
		if result:
			studio_dock.select_tab("scenery")
			designer._select_tool(tool)
		return
	if not designer.active:
		hud_root.visible = restore_hud
		if result:
			_open_studio("scenery")
			designer._select_tool(tool)

func _set_workbench_active(next_on: bool) -> void:
	focus.stop(self)
	if designer == null: return
	is_dragging = false
	if not next_on:
		_fit_tank_to_sand()
		if get_tree().current_scene == self:
			save_tank()
	designer.set_active(next_on)
	if tidal_tank:
		tidal_tank.set_edit_mode(next_on)
	if shrimp_colony:
		shrimp_colony.set_edit_mode(next_on)
	if crab_colony:
		crab_colony.set_edit_mode(next_on)
	if bottom_critters:
		bottom_critters.set_edit_mode(next_on)
	if exotic_fauna:
		exotic_fauna.set_edit_mode(next_on)
	food_registry.set_edit_mode(next_on)
	var is_tidal := tidal_tank != null and tidal_tank.active
	for n in tank_hide_list:
		if is_instance_valid(n):
			n.visible = not next_on
	_apply_filter_visibility()
	for w in rect_water_nodes:
		if is_instance_valid(w):
			w.visible = (not is_tidal) and (not next_on)
	for g in rect_glass_nodes:
		if is_instance_valid(g):
			g.visible = not is_tidal
	_update_camera_transform()

func _toggle_design_mode() -> void:
	if designer == null: return
	if studio_dock != null and studio_dock.is_open:
		_close_studio()
	elif designer.active:
		_set_workbench_active(false)
		hud_root.visible = restore_hud
		if watch_dock: watch_dock.show()
	else:
		_open_studio("scenery")

func _toggle_filter_flow() -> void:
	filter_flow_enabled = not filter_flow_enabled
	_sync_filter_params()
	var fname: String = FilterSystem.NAMES[filter_sys.mode] if filter_sys else "水流"
	if filter_btn:
		filter_btn.text = "%s · %s" % [fname.get_slice(" ", 0), "强" if filter_flow_enabled else "柔"]

func _apply_mood(idx: int) -> void:
	current_mood = idx
	var strength: float = [1.0, 0.72, 0.0][idx]
	for mat in [sky_backdrop_mat, table_mat, shaft_mat]:
		mat.set_shader_parameter("sunlight", strength)
	var env := world_env.environment
	env.volumetric_fog_density = [0.003, 0.003, 0.0][idx]
	_update_sun()
	if idx == 0:
		# 1. 清透日光 (Museum Nature-Aquarium Daylight — balanced sand contrast & thick jade-aqua glass!)
		env.background_color = Color(0.052, 0.070, 0.095)
		env.ambient_light_color = Color(0.93, 0.93, 0.97)
		env.ambient_light_energy = 0.40
		env.glow_intensity = 0.36
		sun_light.light_color = Color(1.0, 0.89, 0.70)
		sun_light.light_energy = 2.5
		room_fill.light_color = Color(1.0, 0.93, 0.85); room_fill.light_energy = 0.66
		if room_fill_south: room_fill_south.light_color = Color(1.0, 0.95, 0.88); room_fill_south.light_energy = 0.44
		sky_backdrop_mat.set_shader_parameter("sky_color", Color(0.36, 0.68, 0.94))
		if window_light: window_light.light_color = Color(1.0, 0.96, 0.88); window_light.light_energy = 0.55
		if east_window_light: east_window_light.light_color = Color(1.0, 0.96, 0.88); east_window_light.light_energy = 0.55
		if lamp_glow_mat: lamp_glow_mat.emission = Color(1.0, 0.92, 0.78); lamp_glow_mat.emission_energy_multiplier = 0.25
		spot_l.light_color = Color(0.90, 0.98, 1.0); spot_l.light_energy = 1.08
		spot_r.light_color = Color(0.95, 0.99, 1.0); spot_r.light_energy = 1.08
		bounce_light.light_color = Color(0.28, 0.82, 0.92); bounce_light.light_energy = 0.52
		led_strip_mat.emission = Color(0.92, 0.98, 1.0)
		water_mat.set_shader_parameter("shallow_color", Color(0.14, 0.72, 0.82))
		water_mat.set_shader_parameter("deep_color", Color(0.04, 0.24, 0.40))
		water_mat.set_shader_parameter("specular_tint", Color(0.94, 0.99, 1.0))
		glass_pane_mat.set_shader_parameter("cut_edge_color", Color(0.26, 0.78, 0.74))
		glass_edge_mat.set_shader_parameter("cut_edge_color", Color(0.24, 0.74, 0.70))
		volume_mat.albedo_color = Color(0.10, 0.56, 0.70, 0.026)
		volume_mat.emission = Color(0.08, 0.44, 0.60)
		water_fog_mat.density = 0.13
		water_fog_mat.albedo = Color(0.32, 0.82, 0.92)
		water_fog_mat.emission = Color(0.012, 0.048, 0.068)
		spot_l.light_volumetric_fog_energy = 2.6
		spot_r.light_volumetric_fog_energy = 2.6
		for cm in caustics_mats:
			cm.set_shader_parameter("caustic_color", Color(0.56, 0.96, 1.0))
			cm.set_shader_parameter("water_tint", Color(0.10, 0.42, 0.58))
			cm.set_shader_parameter("caustic_strength", 0.46)
		for fm in fish_mats:
			fm.set_shader_parameter("caustic_color", Color(0.56, 0.96, 1.0))
			fm.set_shader_parameter("caustic_strength", 0.30)
		mood_label.text = "清透日光 · %s" % school_description
	elif idx == 1:
		# 2. 暖金暮光 (Golden Hour Gallery Sunbeams)
		env.background_color = Color(0.072, 0.052, 0.048)
		env.ambient_light_color = Color(0.48, 0.34, 0.28)
		env.ambient_light_energy = 0.40
		env.glow_intensity = 0.42
		sun_light.light_color = Color(1.0, 0.80, 0.54)
		sun_light.light_energy = 2.3
		room_fill.light_color = Color(1.0, 0.82, 0.62); room_fill.light_energy = 1.10
		if room_fill_south: room_fill_south.light_color = Color(1.0, 0.80, 0.56); room_fill_south.light_energy = 0.78
		sky_backdrop_mat.set_shader_parameter("sky_color", Color(0.94, 0.62, 0.36))
		if window_light: window_light.light_color = Color(1.0, 0.72, 0.42); window_light.light_energy = 1.75
		if east_window_light: east_window_light.light_color = Color(1.0, 0.74, 0.44); east_window_light.light_energy = 1.45
		if lamp_glow_mat: lamp_glow_mat.emission = Color(1.0, 0.78, 0.46); lamp_glow_mat.emission_energy_multiplier = 1.55
		spot_l.light_color = Color(1.0, 0.82, 0.54); spot_l.light_energy = 1.65
		spot_r.light_color = Color(1.0, 0.76, 0.48); spot_r.light_energy = 1.08
		bounce_light.light_color = Color(0.84, 0.60, 0.34); bounce_light.light_energy = 0.50
		led_strip_mat.emission = Color(1.0, 0.84, 0.60)
		water_mat.set_shader_parameter("shallow_color", Color(0.84, 0.64, 0.38))
		water_mat.set_shader_parameter("deep_color", Color(0.12, 0.28, 0.36))
		water_mat.set_shader_parameter("specular_tint", Color(1.0, 0.90, 0.72))
		glass_pane_mat.set_shader_parameter("cut_edge_color", Color(0.88, 0.72, 0.46))
		glass_edge_mat.set_shader_parameter("cut_edge_color", Color(0.76, 0.62, 0.38))
		volume_mat.albedo_color = Color(0.40, 0.44, 0.38, 0.028)
		volume_mat.emission = Color(0.44, 0.32, 0.18)
		water_fog_mat.density = 0.21
		water_fog_mat.albedo = Color(0.95, 0.78, 0.50)
		water_fog_mat.emission = Color(0.036, 0.024, 0.010)
		spot_l.light_volumetric_fog_energy = 3.1
		spot_r.light_volumetric_fog_energy = 2.8
		for cm in caustics_mats:
			cm.set_shader_parameter("caustic_color", Color(1.0, 0.82, 0.48))
			cm.set_shader_parameter("water_tint", Color(0.30, 0.36, 0.36))
			cm.set_shader_parameter("caustic_strength", 0.52)
		for fm in fish_mats:
			fm.set_shader_parameter("caustic_color", Color(1.0, 0.82, 0.48))
			fm.set_shader_parameter("caustic_strength", 0.34)
		mood_label.text = "暖金暮光 · %s · 金色体积散射 · Tab 设计模式" % school_description
	else:
		# 3. 深海荧光 (Deep Reef Actinic Neon Glow!)
		env.background_color = Color(0.018, 0.028, 0.058)
		env.ambient_light_color = Color(0.10, 0.22, 0.52)
		env.ambient_light_energy = 0.42
		env.glow_intensity = 0.76
		sun_light.light_color = Color(0.38, 0.68, 1.0)
		sun_light.light_energy = 0.24
		room_fill.light_color = Color(0.32, 0.52, 0.85); room_fill.light_energy = 0.65
		if room_fill_south: room_fill_south.light_color = Color(0.36, 0.48, 0.78); room_fill_south.light_energy = 0.38
		sky_backdrop_mat.set_shader_parameter("sky_color", Color(0.05, 0.08, 0.22))
		if window_light: window_light.light_color = Color(0.32, 0.52, 0.95); window_light.light_energy = 1.0
		if east_window_light: east_window_light.light_color = Color(0.28, 0.48, 0.90); east_window_light.light_energy = 0.55
		if lamp_glow_mat: lamp_glow_mat.emission = Color(1.0, 0.76, 0.48); lamp_glow_mat.emission_energy_multiplier = 0.45
		spot_l.light_color = Color(0.24, 0.68, 1.0); spot_l.light_energy = 2.05
		spot_r.light_color = Color(0.48, 0.42, 1.0); spot_r.light_energy = 1.95
		bounce_light.light_color = Color(0.16, 0.50, 1.0); bounce_light.light_energy = 0.85
		led_strip_mat.emission = Color(0.32, 0.72, 1.0)
		water_mat.set_shader_parameter("shallow_color", Color(0.16, 0.60, 1.0))
		water_mat.set_shader_parameter("deep_color", Color(0.03, 0.11, 0.32))
		water_mat.set_shader_parameter("specular_tint", Color(0.68, 0.90, 1.0))
		glass_pane_mat.set_shader_parameter("cut_edge_color", Color(0.24, 0.68, 0.98))
		glass_edge_mat.set_shader_parameter("cut_edge_color", Color(0.20, 0.62, 0.94))
		volume_mat.albedo_color = Color(0.07, 0.22, 0.58, 0.048)
		volume_mat.emission = Color(0.06, 0.24, 0.68)
		water_fog_mat.density = 0.26
		water_fog_mat.albedo = Color(0.24, 0.62, 1.0)
		water_fog_mat.emission = Color(0.012, 0.032, 0.092)
		spot_l.light_volumetric_fog_energy = 3.4
		spot_r.light_volumetric_fog_energy = 3.2
		for cm in caustics_mats:
			cm.set_shader_parameter("caustic_color", Color(0.32, 0.82, 1.0))
			cm.set_shader_parameter("water_tint", Color(0.08, 0.20, 0.52))
			cm.set_shader_parameter("caustic_strength", 0.50)
		for fm in fish_mats:
			fm.set_shader_parameter("caustic_color", Color(0.32, 0.82, 1.0))
			fm.set_shader_parameter("caustic_strength", 0.28)
		mood_label.text = "深海荧光 · %s" % school_description
	for i in range(mood_buttons.size()):
		mood_buttons[i].set_pressed_no_signal(i == idx)

func _drop_food_pellets(food_type: String = "") -> void:
	var ftype: String = food_type if not food_type.is_empty() else selected_food_type
	var cfg: Dictionary = FoodCatalog.get_food(ftype)
	if cfg.is_empty():
		ftype = "general_pellet"
		cfg = FoodCatalog.get_food(ftype)
	var radius: float = float(cfg.get("radius", 0.014))
	var visual_kind: String = String(cfg.get("visual", "pellet"))
	var pm: PrimitiveMesh
	if visual_kind == "flake":
		var cm := CylinderMesh.new()
		cm.top_radius = radius
		cm.bottom_radius = radius * 0.92
		cm.height = 0.004
		cm.radial_segments = 8
		pm = cm
	elif visual_kind == "wafer":
		var cm := CylinderMesh.new()
		cm.top_radius = radius
		cm.bottom_radius = radius * 1.06
		cm.height = 0.010
		cm.radial_segments = 10
		pm = cm
	else:
		var sm := SphereMesh.new()
		sm.radial_segments = 6
		sm.rings = 3
		sm.radius = radius
		sm.height = radius * 2.0
		pm = sm
	var mat := StandardMaterial3D.new()
	var col: Color = FoodCatalog.get_color(ftype)
	mat.albedo_color = col
	if bool(cfg.get("emission", false)):
		mat.emission_enabled = true
		mat.emission = col * 0.95
		mat.emission_energy_multiplier = 0.8
	else:
		mat.roughness = 0.72
		mat.metallic = 0.02
	var drop_count: int = int(cfg.get("drop_count", 7))
	var sink_speed: float = float(cfg.get("sink_speed", 0.058))
	var drift_scale: float = float(cfg.get("drift_scale", 0.72))
	var max_sink_depth: float = float(cfg.get("max_sink_depth", 0.0))
	var ttl: float = float(cfg.get("ttl", 14.0))
	var settles_to_benthic: bool = bool(cfg.get("settles_to_benthic", false))
	var benthic_portions: int = int(cfg.get("benthic_portions", 3))
	var benthic_ttl: float = float(cfg.get("benthic_ttl", 45.0))
	var wy: float = tidal_tank.water_y if (tidal_tank and tidal_tank.active) else water_level
	for i in range(drop_count):
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.material_override = mat
		var pos := Vector3(rng.randf_range(-0.85, 0.85), wy - 0.03, rng.randf_range(-0.38, 0.38))
		mi.position = pos
		add_child(mi)
		pellets.append({
			"node": mi,
			"pos": pos,
			"age": 0.0,
			"food_type": ftype,
			"sink_speed": sink_speed,
			"drift_scale": drift_scale,
			"max_sink_depth": max_sink_depth,
			"ttl": ttl,
			"settles_to_benthic": settles_to_benthic,
			"benthic_portions": benthic_portions,
			"benthic_ttl": benthic_ttl,
		})
		_add_ripple(pos.x, pos.z, 1.0)

func _input(event: InputEvent) -> void:
	if focus.active and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		focus.stop(self)
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(showroom) or is_instance_valid(creek) or is_instance_valid(ocean): return
	if event is InputEventKey and get_viewport().gui_get_focus_owner() is LineEdit:
		if event.pressed and event.keycode == KEY_ESCAPE:
			get_viewport().gui_get_focus_owner().release_focus()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_I and not event.is_command_or_control_pressed():
		if designer and not designer.active and not designer.generator.visible:
			get_viewport().set_input_as_handled()
			_open_showroom()
			return
	if designer!=null and designer.generator.library.visible: return
	if designer != null and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V and not event.ctrl_pressed:
		get_viewport().set_input_as_handled()
		styles.toggle()
		return
	if designer == null or designer.generator.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if designer.active and designer.handle_key(event):
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_B:
			get_viewport().set_input_as_handled()
			if designer.active:
				designer._select_tool(4)
			if designer.burrow.can_wake():
				designer.burrow.wake()
			else:
				designer.demo_burrow()
		elif event.keycode == KEY_G:
			get_viewport().set_input_as_handled()
			_open_generator()
		elif event.keycode == KEY_TAB:
			get_viewport().set_input_as_handled()
			_toggle_design_mode()

func _orbit_camera(delta: Vector2) -> void:
	cam_yaw -= delta.x * 0.0065
	cam_pitch = clampf(cam_pitch - delta.y * 0.0055, -1.15, 0.45)
	if focus.active: focus.manual_pitch(cam_pitch)
	_update_camera_transform()

func _pan_camera(delta: Vector2) -> void:
	var height := maxf(get_viewport().get_visible_rect().size.y, 1.0)
	var units := 2.0 * camera.position.z * tan(deg_to_rad(camera.fov * 0.5)) / height
	cam_target += cam_pivot.basis * Vector3(-delta.x, delta.y, 0) * units
	# Keep the orbit center inside the tank for the glass clearance calculation.
	cam_target = cam_target.clamp(Vector3(-tank_half_x, 0, -tank_half_z),
			Vector3(tank_half_x, tank_height, tank_half_z))
	_update_camera_transform()

func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(showroom) or is_instance_valid(creek) or is_instance_valid(ocean): return
	if designer != null and designer.generator.visible:
		is_dragging = false
		return
	if event is InputEventPanGesture or event is InputEventMagnifyGesture:
		if designer != null and designer.generator.library.visible:
			return
		if studio_dock != null and studio_dock.covers_point(event.position):
			return
		if settings_popover != null and settings_popover.visible and settings_popover.get_global_rect().has_point(event.position):
			return
		if food_popover != null and food_popover.visible and food_popover.get_global_rect().has_point(event.position):
			return
		if designer != null and designer.active and designer.use_legacy_panel:
			var panel_left := get_viewport().get_visible_rect().size.x - Designer.PANEL_WIDTH
			if event.position.x >= panel_left or event.position.y < Designer.HEADER_HEIGHT:
				return
		get_viewport().set_input_as_handled()
		if is_dragging:
			return
		if event is InputEventMagnifyGesture:
			if event.factor > 0.0:
				if focus.active:
					focus.zoom = clampf(focus.zoom * event.factor,0.45,2.8)
					return
				var min_distance := 1.18 if "--burrow" in OS.get_cmdline_user_args() else 1.55
				cam_dist = clampf(cam_dist / event.factor, min_distance, 12.0)
				_update_camera_transform()
		elif event.shift_pressed and not focus.active:
			_pan_camera(-event.delta)
		else:
			_orbit_camera(-event.delta)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var in_design: bool = designer != null and designer.active
		if focus.active and mb.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			if mb.pressed:
				focus.zoom = clampf(focus.zoom * (1.12 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0/1.12),0.45,2.8)
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if in_design:
				is_dragging = mb.pressed
				last_mouse = mb.position
				if mb.pressed:
					designer.handle_viewport_click(camera, mb.position, false, 0.05)
				else:
					designer.handle_viewport_release()
			else:
				if mb.pressed: focus.press(self,mb.position)
				elif is_dragging: focus.release(self,mb.position)
				is_dragging = mb.pressed
				last_mouse = mb.position
		elif mb.button_index == MOUSE_BUTTON_RIGHT and in_design:
			is_dragging = mb.pressed
			last_mouse = mb.position
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_dist = clamp(cam_dist - 0.26, 1.55, 12.0)
			_update_camera_transform()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_dist = clamp(cam_dist + 0.26, 1.55, 12.0)
			_update_camera_transform()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var in_design: bool = designer != null and designer.active
		if in_design:
			designer.update_cursor_preview(camera, mm.position)
		if is_dragging:
			if not in_design and not focus.dragging(mm.position): return
			if in_design and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) == 0:
				if designer.current_tool >= 0 and (designer.gizmo.is_dragging() or designer.current_tool == 0):
					designer.handle_viewport_click(camera, mm.position, true, 0.04)
					return
				if designer.current_tool == 5:
					return
			var delta := mm.position - last_mouse
			last_mouse = mm.position
			_orbit_camera(delta)
	elif event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_1: _apply_mood(0)
		elif kc == KEY_2: _apply_mood(1)
		elif kc == KEY_3: _apply_mood(2)
		elif kc == KEY_SPACE: _drop_food_pellets()
		elif kc == KEY_F: _toggle_filter_flow()
		elif kc == KEY_R:
			focus.stop(self)
			cam_yaw = -0.34; cam_pitch = -0.155; cam_dist = 5.95; cam_target = Vector3(0.20, 0.52, -0.10)
			_update_camera_transform()
		elif kc == KEY_H and not designer.active and not focus.active:
			_toggle_hud_visibility()

func _init_ripples() -> void:
	surface_ripples.clear()
	for i in range(8):
		surface_ripples.append(Vector4(0.0, 0.0, 10.0, 0.0))
	# Seed 2 gentle initial ripples so frame 1 already feels alive!
	_add_ripple(-0.32, 0.08, 0.72)
	_add_ripple(0.48, -0.14, 0.65)
	_upload_ripples()

# Compute wave radius and decay once per ring for the water and desk.
var _wave_data := PackedVector4Array()

func _upload_ripples() -> void:
	_wave_data.resize(surface_ripples.size())
	for i in surface_ripples.size():
		var r := surface_ripples[i]
		_wave_data[i] = Vector4(r.x, r.y, r.z * 0.78, r.w * exp(-r.z * 1.35) if r.w > 0.001 else 0.0)
	if water_mat:
		water_mat.set_shader_parameter("fish_ripples", _wave_data)
		table_mat.set_shader_parameter("fish_ripples", _wave_data)
	if tidal_tank and tidal_tank.water_mat:
		tidal_tank.water_mat.set_shader_parameter("fish_ripples", _wave_data)

func _add_ripple(lx: float, lz: float, amp: float) -> void:
	if surface_ripples.size() < 8:
		return
	surface_ripples[ripple_cursor] = Vector4(lx, lz, 0.0, amp)
	ripple_cursor = (ripple_cursor + 1) % 8

func _update_ripples(dt: float) -> void:
	for i in range(surface_ripples.size()):
		var r: Vector4 = surface_ripples[i]
		if r.w > 0.001:
			r.z += dt
			if r.z > 3.6:
				r.w = 0.0
			surface_ripples[i] = r
	# Subtle ripples whenever upper-zone fish (guppies/betta) cruise near the surface
	ripple_spawn_t -= dt
	if ripple_spawn_t <= 0.0:
		ripple_spawn_t = rng.randf_range(0.42, 0.88)
		for f in fishes:
			var fp: Vector3 = f["pos"]
			var wy := tidal_tank.water_y if (tidal_tank and tidal_tank.active) else water_level
			if fp.y > wy - 0.24 and rng.randf() < 0.48:
				_add_ripple(fp.x, fp.z, rng.randf_range(0.45, 0.78))
				break
	_upload_ripples()

func get_water_current(pos: Vector3) -> Vector3:
	if filter_sys:
		var wy: float = tidal_tank.water_y if (tidal_tank and tidal_tank.active) else water_level
		return filter_sys.compute_water_current(pos, flow_origin, filter_sys.get_flow_dir(), wy)
	return Vector3.ZERO

func _reset_jet_bubble(b: Dictionary, pre_age: float = 0.0) -> void:
	var spread: Vector3 = b["spread"]
	var base_vel: Vector3 = FLOW_DIR.normalized() * rng.randf_range(0.72, 1.18) + spread * 0.45
	var pos: Vector3 = flow_origin + Vector3(rng.randf_range(-0.02, 0.02), rng.randf_range(-0.02, 0.02), rng.randf_range(-0.03, 0.03))
	if pre_age > 0.0:
		pos += base_vel * (pre_age * 0.65)
		var wy: float = tidal_tank.water_y if (tidal_tank and tidal_tank.active) else water_level
		pos.y = clampf(pos.y, 0.24, wy - 0.02)
		pos.x = clampf(pos.x, -tank_half_x + 0.08, tank_half_x - 0.08)
		pos.z = clampf(pos.z, -tank_half_z + 0.08, tank_half_z - 0.08)
	b["pos"] = pos
	b["vel"] = base_vel
	b["age"] = pre_age
	b["life"] = rng.randf_range(1.6, 2.9)

func _update_sun() -> void:
	const ALTITUDES := [0.73, 0.49, 0.80]
	var altitude: float = ALTITUDES[current_mood]
	var direction := Vector3(1.14 + 0.12 * sin(school_time * 0.045), altitude, -1.0).normalized()
	sun_light.look_at(sun_light.global_position - direction, Vector3.UP)
	for mat in [sky_backdrop_mat, table_mat, shaft_mat]:
		mat.set_shader_parameter("to_sun", direction)

func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	school_time += dt
	_update_sun()

	var zone_scale := Vector3(tank_half_x/DEFAULT_HALF.x,water_level/1.32,tank_half_z/DEFAULT_HALF.y)
	school_anchor = midwater_route.advance(dt, rng, false, zone_scale, hardscape, habitat) * zone_scale
	guppy_anchor = upper_route.advance(dt, rng, true, zone_scale, hardscape, habitat) * zone_scale
	_update_pellets(dt)
	food_registry.step(dt)
	if filter_sys:
		var is_tidal := tidal_tank != null and tidal_tank.active
		var wy: float = tidal_tank.water_y if is_tidal else water_level
		filter_sys.update_layout(tank_half_x, tank_half_z, wy, is_tidal, dt)
		# Static filters already sync on resize, mode and flow changes.
		if is_tidal or filter_sys.mode == FilterSystem.Mode.TIDAL_PUMP or synced_flow_materials != caustics_mats.size():
			_sync_filter_params()
	_update_bubbles(dt)
	# Fish are hidden while editing. Rebuild once when the edited scene resumes.
	if not designer.active: _update_fish(dt)
	if shrimp_colony:
		shrimp_colony.step(self, dt)
	if crab_colony:
		crab_colony.step(self, dt)
	if bottom_critters:
		bottom_critters.step(self, dt)
	if wall_algae:
		wall_algae.step(dt, designer != null and designer.active)
	if exotic_fauna:
		exotic_fauna.step(self, dt)
	if focus.active: focus.step(self,dt)
	if _home_toast_t > 0.0:
		_home_toast_t -= dt
		if _home_toast_t <= 0.0 and home_toast_panel:
			home_toast_panel.hide()
	_update_ripples(dt)
	if tidal_tank and tidal_tank.active:
		_refresh_tide_buttons()

	if verify_mode:
		_step_verify_screenshots(dt)

func _update_pellets(dt: float) -> void:
	var wy: float = habitat.water_y
	for i in range(pellets.size() - 1, -1, -1):
		var p: Dictionary = pellets[i]
		if bool(p.get("shrinking", false)):
			var st: float = float(p.get("shrink_t", 0.0)) - dt
			p["shrink_t"] = st
			var dur: float = maxf(0.05, float(p.get("shrink_dur", 0.28)))
			var pnode_s: Node3D = p["node"] as Node3D
			if st <= 0.0 or not is_instance_valid(pnode_s):
				if is_instance_valid(pnode_s):
					pnode_s.queue_free()
				pellets.remove_at(i)
			else:
				var frac: float = clampf(st / dur, 0.0, 1.0)
				pnode_s.scale = Vector3.ONE * maxf(0.05, frac)
				var mp: Vector3 = p.get("mouth_pos", p["pos"])
				p["pos"] = (p["pos"] as Vector3).lerp(mp, clampf(dt * 12.0, 0.0, 1.0))
				pnode_s.position = p["pos"]
			continue
		p["age"] = float(p["age"]) + dt
		var ppos: Vector3 = p["pos"]
		var cur: Vector3 = get_water_current(ppos)
		var drift_scale: float = float(p.get("drift_scale", 0.72))
		var sink_speed: float = float(p.get("sink_speed", 0.058))
		var max_sink_depth: float = float(p.get("max_sink_depth", 0.0))
		var ttl: float = float(p.get("ttl", 14.0))
		ppos += cur * dt * drift_scale
		ppos.x = clampf(ppos.x, -tank_half_x + 0.08, tank_half_x - 0.08)
		ppos.z = clampf(ppos.z, -tank_half_z + 0.08, tank_half_z - 0.08)
		var sand_y: float = habitat.sand_y(ppos.x, ppos.z)
		var floor_y: float = maxf(0.16, sand_y + 0.015)
		if max_sink_depth > 0.0:
			ppos.y = maxf(maxf(floor_y, wy - max_sink_depth), ppos.y - sink_speed * dt)
		else:
			ppos.y = maxf(floor_y, ppos.y - sink_speed * dt)
		if bool(p.get("settles_to_benthic", false)) and ppos.y <= floor_y + 0.012:
			var pnode: Node3D = p["node"] as Node3D
			if is_instance_valid(pnode):
				pnode.queue_free()
			pellets.remove_at(i)
			food_registry.place_food(
				self,
				Vector2(ppos.x, ppos.z),
				String(p.get("food_type", "algae_wafer")),
				int(p.get("benthic_portions", 3)),
				float(p.get("benthic_ttl", 45.0))
			)
			continue
		p["pos"] = ppos
		(p["node"] as Node3D).position = ppos
		if float(p["age"]) > ttl:
			(p["node"] as Node3D).queue_free()
			pellets.remove_at(i)

func _update_bubbles(dt: float) -> void:
	# 1. Fine optical airstone curtain rising behind driftwood/rocks (MultiMesh!)
	var surface_y: float = tidal_tank.water_y if (tidal_tank and tidal_tank.active) else water_level
	for i in range(bubbles.size()):
		var b := bubbles[i]
		var pos: Vector3 = b["pos"]
		var org: Vector3 = b["origin"]
		var floor_y: float = (tidal_tank.sand_height_at(org.x, org.z) + 0.04) if (tidal_tank and tidal_tank.active) else 0.16
		var b_spd: float = float(b["speed"])
		var b_ph: float = float(b["phase"])
		var b_wob: float = float(b["wobble"])
		var b_r: float = float(b["radius"])
		var cur: Vector3 = get_water_current(pos)
		pos.y += b_spd * dt
		var t: float = school_time * 2.6 + b_ph
		pos.x += (sin(t) * b_wob * 2.8 + cur.x * 0.58) * dt
		pos.z += (cos(t * 0.85) * b_wob * 2.8 + cur.z * 0.58) * dt
		if pos.y >= surface_y - 0.015 or pos.y < floor_y:
			pos = Vector3(org.x + rng.randf_range(-0.075, 0.075), floor_y, org.z + rng.randf_range(-0.065, 0.065))
		b["pos"] = pos
		var span: float = maxf(0.05, surface_y - floor_y)
		var rise_frac: float = clampf((pos.y - floor_y) / span, 0.0, 1.0)
		var r_now: float = b_r * (0.72 + rise_frac * 0.52)
		var dry_hide: float = 0.0 if (surface_y - floor_y < 0.06) else 1.0
		var alpha: float = smoothstep(0.0, 0.08, rise_frac) * smoothstep(1.0, 0.90, rise_frac) * 0.92 * dry_hide
		var xform := Transform3D(Basis.IDENTITY.scaled(Vector3(r_now * 1.06, r_now * 0.90, r_now * 1.06)), pos)
		mm_airstone.set_instance_transform(i, xform)
		mm_airstone.set_instance_color(i, Color(1.0, 1.0, 1.0, alpha))

	# 2. Delicate misty micro-bubble jet dispersing organically from the flared Lily-Pipe mouth!
	var flow_mult: float = 1.0 if filter_flow_enabled else 0.22
	var drag := clampf(dt * 1.95, 0.0, 1.0)
	for i in range(jet_bubbles.size()):
		var jb := jet_bubbles[i]
		var jage: float = float(jb["age"]) + dt * (0.55 + 0.45 * flow_mult)
		var jlife: float = float(jb["life"])
		var jpos: Vector3 = jb["pos"]
		var jvel: Vector3 = jb["vel"]
		var jph: float = float(jb["phase"])
		var jr: float = float(jb["radius"])
		var target_vel := Vector3(0.07 * flow_mult, 0.12, sin(school_time * 3.1 + jph) * 0.045)
		jvel = jvel.lerp(target_vel, drag)
		jpos += jvel * dt * (0.38 + 0.62 * flow_mult)
		jpos.x += sin(school_time * 5.2 + jph * 1.3) * 0.012 * dt
		jpos.y += cos(school_time * 4.4 + jph) * 0.012 * dt
		jb["pos"] = jpos
		jb["vel"] = jvel
		jb["age"] = jage
		var frac: float = clampf(jage / maxf(jlife, 0.01), 0.0, 1.0)
		var alpha: float = smoothstep(0.0, 0.07, frac) * (1.0 - smoothstep(0.45, 1.0, frac)) * (0.95 if filter_flow_enabled else 0.45)
		var r_now: float = jr * (0.78 + frac * 0.45)
		var xform := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * r_now), jpos)
		mm_jet.set_instance_transform(i, xform)
		mm_jet.set_instance_color(i, Color(1.0, 1.0, 1.0, alpha))
		if jage >= jlife or jpos.y >= surface_y - 0.012 or jpos.x >= tank_half_x - 0.06:
			_reset_jet_bubble(jb, 0.0)

# Shared world-space snapshot. Hidden presets and editor ghosts have no
# collision footprint. Replacements are ordinary placed meshes.
func bottom_target_clear(point: Vector2, clearance: float) -> bool:
	return habitat.bottom_clear(point,clearance)

func place_food(pos_xz: Vector2, food_type := "algae_wafer", portions := 3, ttl := -1.0) -> int:
	return food_registry.place_food(self, pos_xz, food_type, portions, ttl)

func remove_food(food_id: int) -> bool:
	return food_registry.remove_food(food_id)

func clear_food() -> void:
	food_registry.clear_all()


func _refresh_obstacles() -> void:
	hardscape.begin()
	var local := global_transform.affine_inverse()
	if designer:
		for item in designer.preset_items:
			var tool: int = item.get_meta("tool",0)
			if tool in [1,2]: hardscape.add(item,local,tool==1,item.get_instance_id())
		for item in designer.placed_nodes:
			if not is_instance_valid(item): continue
			var kind: String = item.get_meta("model_kind","")
			if kind in ["stone","wood"]: hardscape.add(item,local,kind=="stone",item.get_instance_id())
	if tidal_tank and tidal_tank.active:
		for rock in tidal_tank.rock_nodes: hardscape.add(rock,local,true,rock.get_instance_id())
	var pipe := AABB()
	if filter_sys and filter_sys.mode == FilterSystem.Mode.LILY_PIPE:
		pipe = AABB(pipe_position,Vector3.ZERO).grow(0.10)
	hardscape.rebuild(obstacles,pipe)


func _update_fish(dt: float) -> void:
	_refresh_obstacles()
	fish_ai.step(self, dt)

func _step_verify_screenshots(dt: float) -> void:
	verify_timer += dt
	if verify_stage == 0 and verify_timer >= 1.2:
		get_viewport().get_texture().get_image().save_png(verify_dir + "/shot_daylight.png")
		_apply_mood(1)
		verify_stage = 1; verify_timer = 0.0
	elif verify_stage == 1 and verify_timer >= 0.6:
		get_viewport().get_texture().get_image().save_png(verify_dir + "/shot_golden.png")
		_apply_mood(2)
		verify_stage = 2; verify_timer = 0.0
	elif verify_stage == 2 and verify_timer >= 0.6:
		get_viewport().get_texture().get_image().save_png(verify_dir + "/shot_deepreef.png")
		_apply_mood(0)
		cam_yaw = 0.18; cam_pitch = -0.10; cam_dist = 2.05; cam_target = Vector3(0.15, 0.72, 0.05)
		_update_camera_transform()
		verify_stage = 3; verify_timer = 0.0
	elif verify_stage == 3 and verify_timer >= 0.6:
		get_viewport().get_texture().get_image().save_png(verify_dir + "/shot_closeup.png")
		cam_yaw = -0.22; cam_pitch = -0.94; cam_dist = 3.15; cam_target = Vector3(0.0, 0.95, 0.0)
		_update_camera_transform()
		verify_stage = 4; verify_timer = 0.0
	elif verify_stage == 4 and verify_timer >= 0.6:
		get_viewport().get_texture().get_image().save_png(verify_dir + "/shot_topdown.png")
		_toggle_design_mode()
		cam_yaw = -0.32; cam_pitch = -0.22; cam_dist = 4.15; cam_target = Vector3(0.0, 0.72, 0.0)
		_update_camera_transform()
		verify_stage = 5; verify_timer = 0.0
	elif verify_stage == 5 and verify_timer >= 0.4:
		get_viewport().get_texture().get_image().save_png(verify_dir + "/shot_design.png")
		print("GODOT_VERIFY_SHOTS_SAVED")
		get_tree().quit()
